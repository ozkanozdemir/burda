import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../backend.dart' as backend;
import '../device.dart';
import '../session.dart';
import '../ui/reasons.dart';
import '../ui/sheet.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'data.dart';
import 'parts.dart';

// Cihaza yükle: cihaz seçimi, adımlar ve sonuç aynı alt sayfada. Taze bilet alınır, cihazın ağında POST /api/event ile
// verilir, cihazın onayı backend'e bildirilir; cihaz ancak o zaman oturuma eklenir ve öğrencinin düğmesi açılır.
// Ağ adı ve şifre veritabanından gelir; öğretmen bir şey yazmaz.

String get _kLast => 'lastDevice.${backend.user?.uid}';

/// Bu hesabın bu telefonda en son yüklediği cihaz.
Future<int?> lastDevice() async =>
    (await SharedPreferences.getInstance()).getInt(_kLast);

/// Kurumun cihazlarını (burda-###) listeler; dokunulan cihaza [event] yüklenir. [loaded]: dersin yüklü olduğu cihazlar.
Future<void> pickDevice(
  BuildContext context, {
  Doc? event,
  List<String> loaded = const [],
  int? last,
}) => showBSheet(
  context,
  (_) => _LoadSheet(event: event, loaded: loaded, last: last),
  // Yükleme sürerken yanlışlıkla çekilip kapanmasın; kapatma düğmesi var.
  locked: true,
);

enum _Step { pick, join, load, save, saved, waiting, failed }

class _LoadSheet extends StatefulWidget {
  const _LoadSheet({this.event, required this.loaded, this.last});
  final Doc? event;
  final List<String> loaded;
  final int? last;
  @override
  State<_LoadSheet> createState() => _LoadSheetState();
}

class _LoadSheetState extends State<_LoadSheet> {
  late Stream<List<Doc>> _devices = watchDevices();
  final _query = TextEditingController();
  var _step = _Step.pick;
  int _no = 0;
  String _ssid = '';
  String _error = '';

  /// Süren denemenin vazgeçme işareti; her deneme kendininkini kurar.
  var _cancel = Completer<void>();

  /// Biten adımların süresi (ms).
  final _ms = <_Step, int>{};
  final _sw = Stopwatch();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _go(_Step s) {
    if (!mounted) return;
    setState(() {
      _ms[_step] = _sw.elapsedMilliseconds;
      _sw.reset();
      _step = s;
    });
  }

  /// Ağa bağlanırken vazgeç: seçime döner. Sonraki adımda cihaz dersi almış olabilir, orada vazgeçilmez.
  void _giveUp() {
    if (_step != _Step.join) return;
    _cancel.complete();
    _go(_Step.pick);
  }

  void _fail(String text) {
    _error = text.endsWith('.') ? text : '$text.';
    if (mounted) Feel.fail();
    _go(_Step.failed);
  }

  Future<void> _load(int no, String ssid) async {
    final id = widget.event?['id'] as String?;
    if (id == null) return Navigator.pop(context);
    _no = no;
    _ssid = ssid;
    final cancel = _cancel = Completer<void>();
    _go(_Step.join);
    _ms.clear();
    _sw.start();
    try {
      Map<String, dynamic> t;
      try {
        t = await backend.deviceTicket(id, no);
      } on backend.CallError catch (err) {
        if (cancel.isCompleted) return;
        // Cihaz bitmemiş başka bir dersi tutuyor: öğretmen onaylarsa yerine geçer.
        if (err.reason != 'busy' || !mounted) rethrow;
        if (!await _replace(err.details)) return _go(_Step.pick);
        t = await backend.deviceTicket(id, no, force: true);
      }
      if (cancel.isCompleted) return;
      final d = Map<String, dynamic>.from(t['device'] as Map);
      final r = await loadEvent(
        ssid: (d['ssid'] as String?) ?? ssid,
        pass: (d['psk'] as String?) ?? '',
        ticket: Map<String, dynamic>.from(t['ticket'] as Map),
        cancel: cancel,
        onStep: (_) {
          if (!cancel.isCompleted) _go(_Step.load);
        },
      );
      if (cancel.isCompleted) return;
      if (r.fail case final f?) {
        return _fail(loadFailText(f, ssid, reason: r.reason));
      }
      if (r.device?['proof'] is! String) {
        return _fail(
          '$ssid dersi aldı ama onay vermedi; yazılımı eski olabilir. Bilgi İşlem\'e haber ver.',
        );
      }
      // Telefon cihazın ağından birkaç saniyede döner. Onay önce telefona yazılır: uygulama kapanırsa da kaybolmaz,
      // internet gelince gider.
      _go(_Step.save);
      final load = {
        'eventId': id,
        'deviceId': r.device!['deviceId'],
        'issuedAt': r.device!['issuedAt'],
        'proof': r.device!['proof'],
      };
      await Session.instance.rememberLoad(load);
      await (await SharedPreferences.getInstance()).setInt(_kLast, no);
      var saved = false;
      for (final sec in [1, 2, 3, 5, 8]) {
        await Future.delayed(Duration(seconds: sec));
        saved = await Session.instance.confirmLoad(load);
        if (saved) break;
      }
      if (mounted) saved ? Feel.done() : Feel.got();
      _go(saved ? _Step.saved : _Step.waiting);
    } catch (err) {
      if (!cancel.isCompleted) _fail(errorText(err));
    }
  }

  /// Cihazdaki öteki dersin yerine bu ders yüklensin mi? [o]: deviceTicket'ın busy cevabı.
  Future<bool> _replace(Map<String, dynamic> o) {
    final open = o['open'] == true;
    final title = '${o['title'] ?? 'başka bir ders'}'.split(' · ').first;
    final hours = o['startAt'] is int ? ' (${hm(o['startAt'] as int)})' : '';
    return confirmSheet(
      context,
      title: 'Cihazda başka ders var',
      text: open
          ? '$_ssid şu an $title$hours yoklamasını alıyor. Yerine bu dersi yüklersen o dersin öğrencileri bu cihazdan artık yoklama veremez.'
          : '$_ssid cihazında $title$hours yüklü. Yerine bu dersi yüklersen o dersin öğretmeninin cihazı yeniden yüklemesi gerekir.',
      action: 'Yine de yükle',
      danger: open,
    );
  }

  @override
  Widget build(BuildContext context) {
    final view = switch (_step) {
      _Step.pick => _picker(),
      _Step.join || _Step.load || _Step.save => _work(),
      _ => _result(),
    };
    return PopScope(
      canPop: _step != _Step.join && _step != _Step.load,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _giveUp();
      },
      // AnimatedSize sıfır süreyle yerleşim sırasında hata verir; hareket azaltılmışsa hiç kullanılmaz.
      child: still(context)
          ? view
          : AnimatedSize(
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              alignment: Alignment.bottomCenter,
              child: view,
            ),
    );
  }

  Widget _picker() => StreamBuilder<List<Doc>>(
    stream: _devices,
    builder: (context, snap) => SheetFrame(
      title: 'Hangi cihaz?',
      text: 'Cihazı aç ve yanında dur. Adı etiketinde yazar.',
      close: true,
      handle: false,
      actions: [
        if (snap.hasError)
          BButton(
            'Tekrar dene',
            onPressed: () => setState(() => _devices = watchDevices()),
          ),
      ],
      child: snap.hasError
          ? AppNote(errorText(snap.error!), icon: 'cloudoff')
          : switch (snap.data) {
              null => Skeleton.rows(3),
              [] => const AppNote(
                'Kurumda kurulu cihaz yok. Cihazları Bilgi İşlem kurar.',
                icon: 'device',
                warn: false,
              ),
              final list => _list(list),
            },
    ),
  );

  Widget _list(List<Doc> all) {
    final q = int.tryParse(_query.text.trim());
    final list = [
      for (final d in all)
        if (q == null || '${d['no']}'.contains('$q')) d,
    ];
    // En son yüklenen cihaz üstte; sıranın kalanı numaraya göre.
    final i = list.indexWhere((d) => d['no'] == widget.last);
    if (i > 0) list.insert(0, list.removeAt(i));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (all.length > 8) ...[
          AppField(
            controller: _query,
            semanticLabel: 'Etiketteki numara',
            hint: 'Etiketteki numara',
            icon: 'search',
            keyboard: TextInputType.number,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
        ],
        if (list.isEmpty)
          const AppNote(
            'Bu numarada cihaz yok. Etiketteki numarayı kontrol et.',
            icon: 'device',
            warn: false,
          ),
        for (final (k, d) in list.indexed) ...[
          if (k > 0) const SizedBox(height: 8),
          DeviceTile(
            '${d['ssid']}',
            chip: widget.loaded.contains(d['id'])
                ? const Chip2('Bu derse yüklü', bg: C.okS, fg: C.okInk)
                : d['no'] == widget.last
                ? const Chip2('Son kullandığın', bg: C.brandS, fg: C.brandD)
                : null,
            onTap: () => _load((d['no'] as num).toInt(), '${d['ssid']}'),
          ),
        ],
      ],
    );
  }

  Widget _work() {
    final saving = _step == _Step.save;
    Widget row(String title, _Step s) =>
        StepRow(title, on: _step == s, ms: _ms[s]);

    return SheetFrame(
      handle: false,
      actions: [
        if (saving)
          BButton(
            'Kapat',
            kind: BKind.ghost,
            onPressed: () => Navigator.pop(context),
          )
        else
          // Ders yüklenirken vazgeçilemez; düğme yerinde kalır ki sayfa alçalıp yükselmesin.
          BButton(
            'Vazgeç',
            kind: BKind.ghost,
            onPressed: _step == _Step.join ? _giveUp : null,
          ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Center(child: DeviceArt(size: 116)),
          const SizedBox(height: 10),
          _Say(
            saving ? 'Kaydediliyor' : '$_ssid hazırlanıyor',
            saving
                ? 'Cihaz dersi aldı. Kapatsan da kayıt arka planda tamamlanır.'
                : 'Telefonunu cihazın yanında tut. Telefonun sorarsa $joinWord\'a dokun.',
          ),
          const SizedBox(height: 20),
          row('Ağa bağlan', _Step.join),
          const SizedBox(height: 8),
          row('Dersi yükle', _Step.load),
          const SizedBox(height: 8),
          row('Kaydet', _Step.save),
        ],
      ),
    );
  }

  Widget _result() {
    void close() => Navigator.pop(context);
    final e = widget.event!;
    final open = openAt(e);
    final (mark, title, text) = switch (_step) {
      _Step.saved => (
        const DeviceMark(icon: 'check', bg: C.ok),
        '$_ssid hazır',
        open <= DateTime.now().millisecondsSinceEpoch
            ? 'Öğrenciler şimdi yoklama verebilir.'
            : 'Öğrenciler yoklama verebilir. Açılış ${hm(open)}.',
      ),
      _Step.waiting => (
        const DeviceMark(icon: 'clock', bg: C.warn),
        'Yüklendi, internet bekliyor',
        '$_ssid dersi aldı. İnternet gelince burda\'yı bir kez aç; kayıt o zaman tamamlanır, öğrencilerin düğmesi açılır.',
      ),
      _ => (
        const DeviceMark(icon: 'x', bg: C.bad, fg: Colors.white),
        'Yüklenemedi',
        _error,
      ),
    };
    final failed = _step == _Step.failed;
    return SheetFrame(
      handle: false,
      actions: failed
          ? [
              BButton('Tekrar dene', onPressed: () => _load(_no, _ssid)),
              BButton(
                'Başka cihaz seç',
                kind: BKind.ghost,
                onPressed: () => _go(_Step.pick),
              ),
            ]
          : [BButton('Tamam', kind: BKind.dark, onPressed: close)],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Stack(
            alignment: Alignment.topCenter,
            children: [
              mark,
              if (failed)
                Positioned(
                  top: 0,
                  right: 0,
                  child: RoundButton(
                    'x',
                    label: 'Kapat',
                    flat: true,
                    onTap: close,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Semantics(liveRegion: true, child: _Say(title, text)),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

/// Ortalanmış başlık ve açıklama.
class _Say extends StatelessWidget {
  const _Say(this.title, this.text);
  final String title;
  final String text;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text(title, textAlign: TextAlign.center, style: T.h2),
      const SizedBox(height: 6),
      Text(text, textAlign: TextAlign.center, style: T.body.on(C.muted)),
    ],
  );
}
