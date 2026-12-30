import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../backend.dart' as backend;
import '../device.dart';
import '../session.dart';
import '../staff/data.dart' show Doc, Status, classify, ms;
import '../staff/parts.dart' show lessonCode;
import '../student/notices.dart';
import '../student/phones.dart';
import '../student/request.dart';
import '../ui/reasons.dart';
import '../ui/sheet.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

// Yoklama anı (DESIGN.md "Bottom Sheet" ve "Burda! anı"): alt sayfada bağlanma, sonra sonuç ekranın üstüne kadar.
// Cihaz makbuzu verir, telefon saklar ve gönderir, backend panele yazar (K17). Makbuz alınınca öğrencinin işi biter:
// sonuç hemen açılır, sunucunun cevabı aynı ekranda işlenir. Sayfa kapansa da kayıt ve gönderim sürer.

/// Bağlanılacak cihaz: oturuma öğretmenin yüklediği cihaz ya da öğrencinin sınıfta seçtiği cihaz.
class Target {
  Target({
    required this.ssid,
    required this.pass,
    required this.title,
    this.room,
    this.event,
    this.more = const [],
  });
  final String ssid;
  final String pass;

  /// Aynı oturuma yüklenmiş öteki cihazlar: ilki bulunamaz ya da cevap vermezse sırayla denenir.
  final List<({String ssid, String pass})> more;
  final String title;
  final String? room;

  /// Dersin oturumu; varsa sorunda Öğretmene bildir açılır.
  final Map<String, dynamic>? event;
}

/// Sonuç: ders kimliği ve kaydın saati.
typedef CheckinResult = ({String eventId, int at, bool sent});

Future<CheckinResult?> showCheckin(BuildContext context, Target target) =>
    showBSheet<CheckinResult>(
      context,
      (_) => _CheckinSheet(target),
      locked: true,
    );

enum _Phase { pair, work, result, struck, error, kicked }

/// Makbuzun panele yolculuğu.
enum _Sent { sending, slow, offline, listed, already, unlisted, rejected }

/// Kısa ekranda çizim ve yazı küçülür; adımlar ve düğme kaydırmadan görünsün.
bool _short(BuildContext context) => MediaQuery.sizeOf(context).height < 700;

String _sentence(String s) => s.endsWith('.') ? s : '$s.';

class _CheckinSheet extends StatefulWidget {
  const _CheckinSheet(this.target);
  final Target target;
  @override
  State<_CheckinSheet> createState() => _CheckinSheetState();
}

class _CheckinSheetState extends State<_CheckinSheet> {
  // Öğretmen de olan öğrenci telefonunu ilk yoklamasında eşleştirir (Session.stage).
  _Phase _phase = Session.instance.paired ? _Phase.work : _Phase.pair;
  bool _pairing = false;
  String? _pairError;

  /// Telefon başka öğrenciye kayıtlı: öteki kaldırana dek yeniden denemek işe yaramaz.
  bool _taken = false;

  /// Bu telefonun anahtarı: kaldırılacak öteki telefonu ayırmak için.
  String? _myKey;

  late final _nets = [
    (ssid: widget.target.ssid, pass: widget.target.pass),
    ...widget.target.more,
  ];

  /// Denenen cihazın sırası ve biten adımları (ad → baştan beri ms).
  int _net = 0;
  final _steps = <String, int>{};
  var _cancel = Completer<void>();
  ReceiptResult? _failed;

  Map<String, dynamic>? _receipt;
  _Sent _sent = _Sent.sending;
  Timer? _slow;

  /// İki gönderme denemesi arasında.
  bool _resting = false;

  /// "already": ilk kaydın saati ve panelde bilinen durumu.
  int? _first;
  Status? _known;

  /// Sunucunun ret sebebi; hesap ya da telefon düştüyse sayfa kapanınca oturum da kapanır.
  String? _refused;

  String get _ssid => _nets[_net].ssid;

  /// Makbuz istendi: artık vazgeçilemez, sayfa kapansa da iş sürer.
  bool get _asked => _steps.containsKey('imza');

  @override
  void initState() {
    super.initState();
    if (_phase == _Phase.work) {
      _run();
    } else {
      phoneKey().then((k) {
        if (mounted) setState(() => _myKey = k.id);
      }, onError: (_) {});
    }
  }

  @override
  void dispose() {
    _slow?.cancel();
    // Yeniden denemeler arasında kapandı: makbuzu bundan sonra Session gönderir.
    if (_resting) Session.instance.sending = null;
    super.dispose();
  }

  Future<void> _pair() async {
    setState(() {
      _pairing = true;
      _pairError = null;
      _taken = false;
    });
    try {
      await Session.instance.pair();
    } catch (e) {
      if (!mounted) return;
      Feel.fail();
      setState(() {
        _pairing = false;
        _taken = e is backend.CallError && e.reason == 'taken';
        _pairError = errorText(e);
      });
      return;
    }
    if (mounted) await _run();
  }

  Future<void> _run() async {
    final cancel = _cancel = Completer<void>();
    late ReceiptResult r;
    for (final (i, n) in _nets.indexed) {
      if (mounted) {
        setState(() {
          _phase = _Phase.work;
          _receipt = null;
          _net = i;
          _steps.clear();
        });
      }
      r = await getReceipt(
        ssid: n.ssid,
        pass: n.pass,
        eventId: widget.target.event?['id'] as String?,
        cancel: cancel,
        onStep: (step, ms) {
          if (mounted) setState(() => _steps[step] = ms);
        },
      );
      // Cihaz cevap verdiyse (makbuz ya da ret) başka cihaz denenmez; bulunamadı ya da cevapsızsa sıradaki.
      if (r.ok || r.reason != null || cancel.isCompleted) break;
    }
    if (r.ok) return _deliver(r.receipt!);
    if (!mounted || cancel.isCompleted) return;
    Feel.fail();
    setState(() {
      _phase = _Phase.error;
      _failed = r;
      _refused = null;
    });
  }

  /// Makbuz telefonda: sonucu göster, panele gönder. İnternet yoksa sayfa açık kaldıkça yeniden dener.
  Future<void> _deliver(Map<String, dynamic> rc) async {
    final session = Session.instance..sending = rc['nonce'] as String?;
    if (mounted) {
      Feel.got();
      setState(() {
        _phase = _Phase.result;
        _receipt = rc;
        _sent = _Sent.sending;
      });
      _slow = Timer(const Duration(seconds: 4), () {
        setState(() => _sent = _Sent.slow);
      });
    }
    late backend.SubmitResult s;
    try {
      await session.refreshPending();
      s = await backend.submit(rc);
      for (var wait = 2; s.retry; wait = math.min(wait + 3, 13)) {
        _slow?.cancel();
        if (!mounted) return;
        // Sunucu hatası internet yokluğu değildir.
        final to = '${s.reason}'.startsWith('ağ') ? _Sent.offline : _Sent.slow;
        if (_sent != to) {
          Feel.warn();
          setState(() => _sent = to);
        }
        _resting = true;
        await Future.delayed(Duration(seconds: wait));
        if (!mounted) return;
        _resting = false;
        s = await backend.submit(rc);
      }
      await Receipts.settle(rc, status: s.status, reason: s.reason);
    } finally {
      _slow?.cancel();
      if (session.sending == rc['nonce']) session.sending = null;
    }
    await session.refreshPending();
    if (mounted) return _settled(s, rc);
    // Öğrenci sayfayı erken kapattı: ret yine de işlenir.
    if (_kicks(s.reason)) await session.kicked(s.reason!);
  }

  static bool _kicks(String? reason) =>
      const {'account', 'phone'}.contains(reason);

  void _settled(backend.SubmitResult s, Map<String, dynamic> rc) {
    if (s.reason != null) {
      // Ret burada görüldü; Bugün ekranında ikinci kez çıkmasın.
      Session.instance.dismissRejected(rc['eventId'] as String).ignore();
      Feel.fail();
      setState(() {
        _refused = s.reason;
        _sent = _Sent.rejected;
        _phase = _kicks(s.reason) ? _Phase.kicked : _Phase.error;
      });
      return;
    }
    final data = NoticeCenter.instance.data;
    final id = rc['eventId'];
    final att = data?.attendance[id];
    if (s.status == 'already' && att != null) {
      final event = data!.events.where((e) => e['id'] == id).firstOrNull;
      _known = classify(att, event ?? const {}, event != null);
    }
    // Aynı makbuz iki kez gittiyse "ilk kayıt" kendisidir.
    if (s.status == 'already' && s.recordedAt != rc['deviceTime']) {
      _first = s.recordedAt;
    }
    setState(() {
      if (_known == Status.absent) _phase = _Phase.struck;
      _sent = s.status == 'unlisted' || _known == Status.unlisted
          ? _Sent.unlisted
          : _first != null
          ? _Sent.already
          : _Sent.listed;
    });
    _phase == _Phase.struck || _sent == _Sent.unlisted
        ? Feel.warn()
        : Feel.done();
  }

  void _giveUp() {
    if (!_cancel.isCompleted) _cancel.complete();
    Navigator.pop(context);
  }

  void _close() => Navigator.pop<CheckinResult>(
    context,
    _receipt == null
        ? null
        : (
            eventId: _receipt!['eventId'] as String,
            at: _at,
            sent: const {
              _Sent.listed,
              _Sent.already,
              _Sent.unlisted,
            }.contains(_sent),
          ),
  );

  void _report(String reason) {
    final event = _event!;
    Navigator.of(context)
      ..pop()
      ..push(
        MaterialPageRoute(
          builder: (_) => RequestScreen(event: event, initial: reason),
        ),
      );
  }

  void _phones() => Navigator.of(context)
    ..pop()
    ..push(MaterialPageRoute(builder: (_) => const PhonesScreen()));

  // ---------- ders ----------

  /// Dersin oturumu. Cihaz elle seçildiyse makbuzdaki ders, öğrencinin derslerindense.
  Doc? get _event =>
      widget.target.event ??
      NoticeCenter.instance.data?.events
          .where((e) => e['id'] == _receipt?['eventId'])
          .firstOrNull;

  Doc? get _course =>
      NoticeCenter.instance.data?.courses
              .where((c) => c['id'] == _event?['courseId'])
              .firstOrNull?['course']
          as Doc?;

  String get _name {
    if (widget.target.event != null) return widget.target.title;
    final e = _event;
    if (e == null) return '$_ssid cihazındaki ders';
    return '${_course?['name'] ?? e['title'] ?? e['courseId']}'
        .split(' · ')
        .first;
  }

  int get _at => _first ?? _receipt!['deviceTime'] as int;

  bool get _late {
    if (_known != null) return _known == Status.late;
    final e = _event;
    if (e == null) return false;
    final after = ((e['lateAfterMin'] as num?) ?? 15) * 60000;
    return _at > ms(e['startAt']) + after;
  }

  _Slip _slip({bool journey = true, String? note}) {
    final day = DateTime.fromMillisecondsSinceEpoch(_at);
    final code = '${_course?['code'] ?? lessonCode(_event ?? const {})}';
    final room = '${widget.target.room ?? _event?['roomId'] ?? ''}';
    return _Slip(
      at: _at,
      first: _first != null,
      name: _name,
      meta: [
        code,
        room,
        // Kısa ekranda tek satırda kalsın; durum satırı düğmenin arkasına inmesin.
        _short(context) ? dayMonth(day) : dayLabel(day),
      ].where((x) => x.isNotEmpty).join(' · '),
      late: _late,
      sent: journey ? _sent : null,
      note: note,
    );
  }

  // ---------- çizim ----------

  @override
  Widget build(BuildContext context) {
    final view = switch (_phase) {
      _Phase.pair => _pairView(),
      _Phase.work => _workView(),
      _Phase.result => _resultView(),
      _Phase.struck => _struckView(),
      _Phase.error => _refused == null ? _failView() : _refusedView(),
      _Phase.kicked => _kickedView(),
    };
    return PopScope<CheckinResult>(
      canPop: _phase != _Phase.work || _asked,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) {
          _giveUp();
        } else if (_phase == _Phase.kicked) {
          Session.instance.kicked(_refused!);
        }
      },
      // AnimatedSize sıfır süreyle yerleşim sırasında hata verir; hareket azaltılmışsa hiç kullanılmaz.
      child: still(context)
          ? view
          : AnimatedSize(
              duration: const Duration(milliseconds: 420),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: view,
            ),
    );
  }

  Widget _pairView() {
    final s = Session.instance;
    final student = NoticeCenter.instance.student;
    final known = student != null && _myKey != null;
    final other = (student?['phones'] as List? ?? const [])
        .whereType<Map>()
        .where((p) => p['removedAt'] == null && p['keyId'] != _myKey)
        .firstOrNull;
    return SheetFrame(
      handle: false,
      title: 'Bu telefonu eşleştir',
      text: _taken
          ? 'Yoklamayı eşleşmiş telefon verir.'
          : 'Yoklamayı eşleşmiş telefon verir. Eşleşince cihaza bağlanma kendiliğinden başlar.',
      actions: [
        if (!_taken)
          BButton(
            'Eşleştir ve yoklama ver',
            busy: _pairing,
            busyLabel: 'Eşleştiriliyor',
            onPressed: _pair,
          )
        else if (_event != null)
          BButton(
            'Öğretmene bildir',
            onPressed: () => _report('cannot-connect'),
          ),
        BButton('Vazgeç', kind: BKind.ghost, onPressed: _close),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Scene(
            left: Center(child: Av(s.name, size: 68)),
            leftLabel: student?['no'] == null
                ? 'Numaran'
                : maskNo('${student!['no']}'),
            rightLabel: 'Bu telefon',
            link: _pairing ? _Link.searching : _Link.idle,
          ),
          if (_pairError != null) ...[
            const SizedBox(height: 12),
            FailRow(_sentence(_pairError!)),
          ] else if (other != null || !known) ...[
            const SizedBox(height: 12),
            AppNote(
              known
                  ? 'Eski telefonun (${phoneLabel(other!)}) kaldırılır, artık yoklama veremez.'
                  : 'Başka telefonun eşleşmişse o kaldırılır.',
              icon: 'phone',
              warn: false,
            ),
          ],
        ],
      ),
    );
  }

  Widget _workView() {
    final joined = _steps['ağ'];
    final got = _steps['makbuz'];
    return SheetFrame(
      handle: false,
      live: true,
      title: joined == null ? 'Cihaza bağlanıyor' : 'Makbuzun alınıyor',
      text:
          'Telefonun sorarsa $joinWord\'a dokun. Bitene kadar uygulamada kal.',
      actions: [
        BButton(
          'Vazgeç',
          kind: BKind.ghost,
          onPressed: _asked ? null : _giveUp,
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Scene(
            leftLabel: _ssid,
            link: joined == null ? _Link.searching : _Link.receiving,
          ),
          const SizedBox(height: 14),
          StepRow(
            '$_ssid ağına ${joined == null ? 'bağlan' : 'bağlandın'}',
            sub: _net == 0 ? null : '${_nets[_net - 1].ssid} cevap vermedi',
            on: joined == null,
            ms: joined,
          ),
          const SizedBox(height: 8),
          StepRow(
            'Makbuzu al',
            on: joined != null && got == null,
            ms: got == null ? null : got - (joined ?? 0),
          ),
        ],
      ),
    );
  }

  Widget _resultView() {
    final until = DateTime.fromMillisecondsSinceEpoch(
      _receipt!['deviceTime'] as int,
    ).add(const Duration(hours: 48));
    return SheetFrame(
      handle: false,
      fill: true,
      actions: [BButton('Tamam', kind: BKind.dark, onPressed: _close)],
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox.shrink(),
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: AnimatedSwitcher(
              duration: dur(context, 300),
              child: switch (_sent) {
                // "Burda!" yalnızca kayıt panele varınca yazılır; o ana kadar elde olan makbuzdur.
                _Sent.sending || _Sent.slow || _Sent.offline => _Headline(
                  key: const ValueKey('saved'),
                  icon: 'phone',
                  striped: true,
                  title: 'Makbuzun alındı',
                  text: switch (_sent) {
                    _Sent.offline =>
                      'Öğretmeninin listesinde henüz yok. İnternet gelince burda\'yı bir kez aç; uygulama kapalıyken kendiliğinden gönderilmez.',
                    _Sent.slow => 'Henüz gönderilemedi, gönderim sürüyor.',
                    _ =>
                      'Yoklaman telefonunda, öğretmeninin listesine gönderiliyor.',
                  },
                  foot: _sent == _Sent.offline
                      ? StripeNote(
                          'Son gönderim: ${dayLabel(until)} ${hm(until.millisecondsSinceEpoch)}',
                          icon: 'clock',
                        )
                      : null,
                ),
                _Sent.unlisted => _Headline(
                  key: const ValueKey('unlisted'),
                  icon: 'hand',
                  title: 'Kaydın alındı,\nadın listede yok',
                  text:
                      'Öğretmenine söyle; seni derse ekleyince bu kayıt sayılır.',
                ),
                _ => _Burda(again: _sent == _Sent.already),
              },
            ),
          ),
          _slip(
            note: switch (_sent) {
              _Sent.slow => 'Henüz gönderilemedi, deneniyor',
              _Sent.offline => 'İnternet yok, yeniden deneniyor',
              _Sent.listed => 'Öğretmenin seni listede görüyor',
              _Sent.already =>
                _known == null
                    ? 'Bu dersteki yoklaman daha önce alınmış'
                    : 'Öğretmenin seni listede görüyor',
              _Sent.unlisted => null,
              _ => 'Öğretmenine gönderiliyor',
            },
          ),
        ],
      ),
    );
  }

  /// Makbuzlu kaydı öğretmen "Gelmedi" yapmış: yeniden yoklama verilemez, düzeltme istenir.
  Widget _struckView() => SheetFrame(
    handle: false,
    live: true,
    close: true,
    title: 'Öğretmenin kaydını değiştirmiş',
    text:
        'Bu derste yoklaman vardı, öğretmenin onu Gelmedi yaptı. Yanlışsa ona bildir.',
    actions: [
      if (_event != null)
        BButton('Öğretmene bildir', onPressed: () => _report('wrong-record'))
      else
        BButton('Tamam', kind: BKind.dark, onPressed: _close),
    ],
    child: _slip(journey: false),
  );

  Widget _refusedView() => _problem(
    title: 'Yoklaman kaydedilmedi',
    text: _sentence(reasonText(_refused!)),
    reason: _refused,
    child: _slip(),
  );

  Widget _failView() {
    final r = _failed!;
    final joined = _steps['ağ'];
    final tried = _nets.map((n) => n.ssid).join(' ve ');
    final ok = StepRow('$_ssid ağına bağlandın', ms: joined);
    return switch (r.fail!) {
      LinkFail.denied => _problem(
        title: 'Ağa katılma izni verilmedi',
        text:
            'Yoklama için telefonun birkaç saniyeliğine $_ssid ağına geçer. Tekrar dene, çıkan pencerede $joinWord\'a dokun.',
        child: _Scene(leftLabel: _ssid, link: _Link.idle, badge: 'lock'),
      ),
      LinkFail.refused => _problem(
        title: 'Cihaz makbuz vermedi',
        text: _sentence(reasonText(r.reason!)),
        reason: r.reason,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Scene(leftLabel: _ssid, link: _Link.joined, badge: 'alert'),
            const SizedBox(height: 14),
            ok,
          ],
        ),
      ),
      LinkFail.noAnswer => _problem(
        title: 'Cihaz cevap vermedi',
        text: 'Telefonun ağa geçti ama makbuz alamadı.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!_short(context)) ...[
              _Scene(leftLabel: _ssid, link: _Link.joined, badge: 'x'),
              const SizedBox(height: 14),
            ],
            ok,
            const SizedBox(height: 8),
            _Checks([
              ('device', 'Cihaza biraz yaklaş'),
              ('phone', 'Bitene kadar uygulamada kal'),
              if (defaultTargetPlatform == TargetPlatform.iOS)
                ('gear', 'Ayarlar, burda: Yerel Ağ açık olsun'),
            ]),
          ],
        ),
      ),
      _ => _problem(
        title: 'Cihaz bulunamadı',
        text: '$tried ağına geçilemedi. Telefonun sorarsa $joinWord\'a dokun.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!_short(context)) ...[
              _Scene(leftLabel: _ssid, link: _Link.idle, badge: 'x'),
              const SizedBox(height: 14),
            ],
            const _Checks([
              ('signal', 'Cihazın yanında mısın?'),
              ('device', 'Cihazın ışığı yanıyor mu?'),
              ('wifi', 'Telefonunun WiFi\'si açık mı?'),
            ]),
          ],
        ),
      ),
    };
  }

  /// Sorun: ne oldu, ne yapılacak. Yeniden denemenin çözmeyeceği redde bildirmek öne çıkar.
  Widget _problem({
    required String title,
    required String text,
    String? reason,
    required Widget child,
  }) {
    final tell = _event == null
        ? null
        : () => _report(_receipt == null ? 'cannot-connect' : 'wrong-record');
    final first =
        tell != null &&
        const {
          'event-other',
          'event',
          'clock',
          'window',
          'device',
          'tag',
          'key',
        }.contains(reason);
    final buttons = [
      if (const {'sig', 'phoneSig', 'phoneKeyId'}.contains(reason))
        BButton('Telefonlarım', onPressed: _phones)
      else
        BButton(
          'Tekrar dene',
          kind: first ? BKind.ghost : BKind.blue,
          onPressed: _run,
        ),
      if (tell != null)
        BButton(
          'Öğretmene bildir',
          kind: first ? BKind.blue : BKind.ghost,
          onPressed: tell,
        ),
    ];
    return SheetFrame(
      handle: false,
      live: true,
      close: true,
      title: title,
      text: text,
      actions: first ? buttons.reversed.toList() : buttons,
      child: child,
    );
  }

  Widget _kickedView() => SheetFrame(
    handle: false,
    live: true,
    title: 'Yoklaman kaydedilmedi',
    text: _refused == 'phone'
        ? 'Bu telefon artık hesabına bağlı değil. Yeniden giriş yapıp eşleştir.'
        : 'Numaran başka bir hesaba bağlandı. Sen yapmadıysan bölümüne başvur.',
    actions: [BButton('Devam', onPressed: _close)],
    child: _Scene(
      left: Center(child: Av(Session.instance.name, size: 68)),
      leftLabel: 'Hesabın',
      rightLabel: 'Bu telefon',
      link: _Link.idle,
      badge: 'x',
    ),
  );
}

// ---------- bağ: cihaz ve telefon ----------

/// Aradaki hat: kopuk (idle), aranıyor, bağlı, bağlı ve makbuz geliyor.
enum _Link { idle, searching, joined, receiving }

/// Cihaz ile telefon arasındaki bağ. İş sürerken mavi zeminde cihaz ağını yayar; sorun varsa zemin söner ve hattın
/// ortasında nedeni durur.
class _Scene extends StatefulWidget {
  const _Scene({
    this.left,
    required this.leftLabel,
    this.rightLabel = 'Telefonun',
    required this.link,
    this.badge,
  });

  /// Cihaz yerine (eşleştirmede öğrenci).
  final Widget? left;
  final String leftLabel;
  final String rightLabel;
  final _Link link;

  /// Hattın ortasındaki sorun işareti.
  final String? badge;
  @override
  State<_Scene> createState() => _SceneState();
}

class _SceneState extends State<_Scene> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2700),
  );

  bool get _live =>
      widget.link == _Link.searching || widget.link == _Link.receiving;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_Scene old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final run = _live && !still(context);
    if (run && !_c.isAnimating) _c.repeat();
    if (!run) _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Widget _side(Widget art, String label, double size, Color c) => SizedBox(
    width: 104,
    child: Column(
      children: [
        SizedBox(height: size, child: art),
        const SizedBox(height: 8),
        MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.15,
          child: Text(
            label,
            maxLines: 1,
            style: t(13, w: FontWeight.w700, c: c, num: true),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final size = _short(context) ? 84.0 : 112.0;
    // Eşleştirmede de zemin mavidir: sorun değil, sıradaki iş.
    final blue = widget.badge == null;
    final fg = blue ? Colors.white : C.ink2;
    final device = widget.left == null;
    final (bg, badgeFg) = switch (widget.badge) {
      'x' => (C.bad, Colors.white),
      'alert' => (C.warn, C.ink),
      _ => (C.ink, Colors.white),
    };
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(R.card),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: C.soft,
            gradient: blue ? heroGradient : null,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 18, 14, 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CustomPaint(
                  painter: device && _live ? _Rings(_c, size) : null,
                  child: _side(
                    widget.left ??
                        Opacity(
                          // Ulaşılamayan cihaz soluk.
                          opacity: widget.link == _Link.idle ? .45 : 1,
                          child: DeviceArt(size: size),
                        ),
                    widget.leftLabel,
                    size,
                    fg,
                  ),
                ),
                Expanded(
                  child: SizedBox(
                    height: size,
                    child: CustomPaint(
                      painter: _LinkPainter(_c, widget.link, fg),
                      child: widget.badge == null
                          ? null
                          : Center(
                              child: IconDisc(
                                widget.badge!,
                                size: 40,
                                icon: 20,
                                stroke: 2.4,
                                bg: bg,
                                fg: badgeFg,
                              ),
                            ),
                    ),
                  ),
                ),
                _side(
                  Center(child: _PhoneArt(height: size * .84)),
                  widget.rightLabel,
                  size,
                  fg,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Telefon çizimi; DeviceArt ile aynı gövde dili, ekranında uygulamanın adı.
class _PhoneArt extends StatelessWidget {
  const _PhoneArt({required this.height});
  final double height;
  @override
  Widget build(BuildContext context) => Container(
    width: height * .54,
    height: height,
    padding: EdgeInsets.all(height * .05),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(height * .15),
      gradient: const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Colors.white, Color(0xFFE4ECF8)],
      ),
      boxShadow: [
        BoxShadow(
          color: const Color(0xFFB5C3D9),
          offset: Offset(0, height * .06),
        ),
      ],
    ),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: C.brandS,
        borderRadius: BorderRadius.circular(height * .11),
      ),
      child: MediaQuery.withNoTextScaling(
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 3),
          child: FittedBox(child: Logo(size: 20)),
        ),
      ),
    ),
  );
}

/// Cihazın yaydığı ağ: telefona uzanan üç halka.
class _Rings extends CustomPainter {
  _Rings(this.a, this.size) : super(repaint: a);
  final Animation<double> a;
  final double size;
  @override
  void paint(Canvas canvas, Size box) {
    final c = Offset(box.width / 2, size * .47);
    // Halka cihazın adının üstünden geçmez; yazının yerinde kesilir.
    canvas.clipRect(
      Rect.fromLTRB(8, size + 6, box.width - 8, box.height + 2),
      clipOp: ui.ClipOp.difference,
    );
    for (var i = 0; i < 3; i++) {
      final p = (a.value + i / 3) % 1;
      canvas.drawCircle(
        c,
        size * (.44 + p * 1.7),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = Colors.white.withValues(
            alpha: .42 * (1 - p) * math.min(1, p * 6),
          ),
      );
    }
  }

  @override
  bool shouldRepaint(_Rings o) => o.size != size;
}

class _LinkPainter extends CustomPainter {
  _LinkPainter(this.a, this.link, this.color) : super(repaint: a);
  final Animation<double> a;
  final _Link link;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height * .47;
    if (link == _Link.idle || link == _Link.searching) {
      const n = 6;
      for (var i = 0; i < n; i++) {
        final wave = link == _Link.searching
            ? .5 + .5 * math.sin(2 * math.pi * (a.value * 2 + i / n))
            : 0.0;
        canvas.drawCircle(
          Offset(size.width * (i + .5) / n, y),
          2.5 + wave,
          Paint()..color = color.withValues(alpha: .35 + .65 * wave),
        );
      }
      return;
    }
    final line = Paint()
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(3, y),
      Offset(size.width - 3, y),
      line..color = color.withValues(alpha: .35),
    );
    if (link != _Link.receiving) return;
    // Makbuz cihazdan telefona akar.
    final p = a.value * 2 % 1;
    canvas.drawLine(
      Offset(3 + (size.width - 6) * math.max(0, p * 1.4 - .4), y),
      Offset(3 + (size.width - 6) * math.min(1, p * 1.4), y),
      line..color = color,
    );
  }

  @override
  bool shouldRepaint(_LinkPainter o) => o.link != link || o.color != color;
}

/// Öğrencinin bakacağı şeyler: soru ve ikonu.
class _Checks extends StatelessWidget {
  const _Checks(this.items);
  final List<(String, String)> items;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    decoration: BoxDecoration(
      color: C.soft,
      borderRadius: BorderRadius.circular(18),
    ),
    child: Column(
      children: [
        for (final (i, (icon, text)) in items.indexed) ...[
          if (i > 0) const SizedBox(height: 12),
          Row(
            children: [
              BIcon(icon, color: C.brandD),
              const SizedBox(width: 14),
              Expanded(child: Text(text, style: T.item)),
            ],
          ),
        ],
      ],
    ),
  );
}

// ---------- sonuç ----------

/// "Burda!" anı: ekranın tek düzenlenmiş hareketi (yazının gelişi ve altındaki hattın dolması). Kayıt panele varınca
/// gelir.
class _Burda extends StatelessWidget {
  const _Burda({required this.again});

  /// Bu derste yoklaması zaten varmış.
  final bool again;

  @override
  Widget build(BuildContext context) {
    final size = _short(context) ? 96.0 : 128.0;
    final halo = size * (_short(context) ? 1.15 : 1.8);
    return Semantics(
      header: true,
      liveRegion: true,
      label: again ? 'Zaten burdasın' : 'Burda!',
      excludeSemantics: true,
      child: Column(
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: dur(context, 620),
            curve: Curves.easeOutBack,
            builder: (_, v, child) => Opacity(
              opacity: (v * 2).clamp(0, 1),
              child: Transform.scale(scale: .6 + .4 * v, child: child),
            ),
            child: SizedBox(
              height: _short(context) ? size : halo,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  OverflowBox(
                    maxHeight: halo,
                    child: Container(
                      width: halo,
                      height: halo,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: C.okS,
                      ),
                    ),
                  ),
                  // El yazısının eğik ünlemi kutusundan sağa taşar; göz ortasına çekilir.
                  Transform.translate(
                    offset: Offset(size * -.13, 0),
                    child: MediaQuery.withNoTextScaling(
                      child: Text('Burda!', style: script(size)),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (again) ...[
            const SizedBox(height: 8),
            Text('Zaten burdasın', style: T.h2),
          ],
        ],
      ),
    );
  }
}

/// Öteki sonuçlar: işaret, başlık, ne yapılacağı.
class _Headline extends StatelessWidget {
  const _Headline({
    super.key,
    required this.icon,
    this.striped = false,
    required this.title,
    required this.text,
    this.foot,
  });
  final String icon;

  /// Kayıt yolda: çizgili amber daire.
  final bool striped;
  final String title;
  final String text;
  final Widget? foot;
  @override
  Widget build(BuildContext context) {
    final short = _short(context);
    final disc = IconDisc(
      icon,
      size: short ? 60 : 88,
      icon: short ? 28 : 40,
      bg: striped ? Colors.transparent : C.warnS,
      fg: striped ? C.ink : C.warnInk,
    );
    return Column(
      children: [
        striped ? Stripes(kind: StripeKind.hot, radius: 44, child: disc) : disc,
        SizedBox(height: short ? 10 : 16),
        Semantics(
          header: true,
          liveRegion: true,
          child: Text(
            title,
            textAlign: TextAlign.center,
            style: short ? T.h2 : T.h1,
          ),
        ),
        const SizedBox(height: 6),
        Text(text, textAlign: TextAlign.center, style: T.body),
        if (foot != null) ...[const SizedBox(height: 14), foot!],
      ],
    );
  }
}

/// Kaydın kendisi: saat, ders ve nerede olduğu. Bugün ekranındaki alınmış yoklama kartıyla aynı koyu kart.
class _Slip extends StatelessWidget {
  const _Slip({
    required this.at,
    required this.first,
    required this.name,
    required this.meta,
    required this.late,
    this.sent,
    this.note,
  });
  final int at;

  /// Saat, daha önce alınmış kaydın.
  final bool first;
  final String name;
  final String meta;
  final bool late;

  /// Yolculuk; null ise çizilmez.
  final _Sent? sent;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final (icon, tint) = switch (sent) {
      _Sent.listed || _Sent.already => ('check', C.darkOk),
      _Sent.offline => ('cloudoff', C.warn),
      _ => ('clock', C.warn),
    };
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: C.ink,
        borderRadius: BorderRadius.circular(R.hero),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (first) Text('İlk kaydın', style: T.label.on(C.darkMuted)),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              hm(at),
              style: T.display.copyWith(
                color: Colors.white,
                fontSize: _short(context) ? 48 : null,
                fontFeatures: const [],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(name, style: T.title.on(Colors.white)),
          const SizedBox(height: 2),
          Text(meta, style: T.meta.on(C.darkMuted)),
          if (late) ...[
            const SizedBox(height: 10),
            const Align(
              alignment: Alignment.centerLeft,
              child: Chip2(
                'Geç sayıldın',
                icon: 'clock',
                bg: C.warn,
                fg: C.ink,
              ),
            ),
          ],
          if (sent != null) ...[
            const SizedBox(height: 16),
            const SizedBox(height: 1, child: ColoredBox(color: C.darkLine)),
            const SizedBox(height: 16),
            _Journey(sent!),
          ],
          if (note != null) ...[
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: MediaQuery.textScalerOf(context).scale(14) * 1.4,
                  child: BIcon(icon, size: 18, color: tint, stroke: 2.2),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      note!,
                      style: t(14, w: FontWeight.w600, c: Colors.white, h: 1.4),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Kaydın yolculuğu: Cihaz → Telefon → Panel. Yolda olan düğüm ve hat çizgilidir; gönderilirken çizgi akar.
class _Journey extends StatefulWidget {
  const _Journey(this.sent);
  final _Sent sent;
  @override
  State<_Journey> createState() => _JourneyState();
}

class _JourneyState extends State<_Journey>
    with SingleTickerProviderStateMixin {
  late final _flow = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );

  bool get _going => widget.sent == _Sent.sending || widget.sent == _Sent.slow;
  bool get _there =>
      !_going && widget.sent != _Sent.offline && widget.sent != _Sent.rejected;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_Journey old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final run = _going && !still(context);
    if (run && !_flow.isAnimating) _flow.repeat();
    if (!run) _flow.stop();
  }

  @override
  void dispose() {
    _flow.dispose();
    super.dispose();
  }

  static Widget _ok(String icon) =>
      IconDisc(icon, bg: C.ok, fg: C.ink, stroke: 2.2);

  /// Soldan dolan yeşil hat; [under]: dolmadan önceki hâli.
  Widget _line(bool full, Widget under) => Expanded(
    child: ClipRRect(
      borderRadius: BorderRadius.circular(3),
      child: SizedBox(
        height: 6,
        child: Stack(
          fit: StackFit.expand,
          children: [
            under,
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: full ? 1 : 0),
              duration: dur(context, 480),
              curve: Curves.easeInOut,
              builder: (_, v, _) => FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: v,
                child: const ColoredBox(color: C.ok),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _swap(Widget node, String key) => AnimatedSwitcher(
    duration: dur(context, 560),
    // Panel, hat dolunca yanar; eski daire yenisi üstünü örtene dek durur.
    switchInCurve: const Interval(.6, 1),
    switchOutCurve: const Threshold(0),
    child: KeyedSubtree(key: ValueKey(key), child: node),
  );

  @override
  Widget build(BuildContext context) {
    final rejected = widget.sent == _Sent.rejected;
    const empty = ColoredBox(color: C.darkLine);
    Widget label(String s, TextAlign a) => Expanded(
      child: Text(s, textAlign: a, style: T.label.on(Colors.white)),
    );
    return Semantics(
      label:
          'Kaydının yolu. Cihaz: tamam. Telefon: tamam. Panel: ${_there
              ? 'tamam'
              : rejected
              ? 'kabul edilmedi'
              : 'bekliyor'}.',
      excludeSemantics: true,
      child: Column(
        children: [
          Row(
            spacing: 6,
            children: [
              _ok('device'),
              _line(true, empty),
              _swap(
                _there || rejected
                    ? _ok('phone')
                    : const Stripes(
                        kind: StripeKind.hot,
                        radius: 22,
                        child: IconDisc(
                          'phone',
                          bg: Colors.transparent,
                          fg: C.ink,
                          stroke: 2.2,
                        ),
                      ),
                '${_there || rejected}',
              ),
              _line(
                _there,
                rejected
                    ? empty
                    : AnimatedBuilder(
                        animation: _flow,
                        builder: (_, _) => Stripes(
                          kind: StripeKind.hot,
                          radius: 3,
                          shift: _flow.value,
                        ),
                      ),
              ),
              _swap(
                _there
                    ? _ok('check')
                    : rejected
                    ? const IconDisc(
                        'x',
                        bg: C.bad,
                        fg: Colors.white,
                        stroke: 2.6,
                      )
                    : const IconDisc('cloud', bg: C.darkLine, fg: C.darkMuted),
                widget.sent == _Sent.offline ? 'bekliyor' : '$_there$rejected',
              ),
            ],
          ),
          const SizedBox(height: 7),
          Row(
            children: [
              label('Cihaz', TextAlign.left),
              label('Telefon', TextAlign.center),
              label('Panel', TextAlign.right),
            ],
          ),
        ],
      ),
    );
  }
}
