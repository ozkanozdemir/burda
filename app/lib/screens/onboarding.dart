import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';

import '../device.dart' show phoneKey;
import '../session.dart';
import '../staff/data.dart' show Doc, ms;
import '../student/data.dart' show watchMyStudent;
import '../ui/reasons.dart';
import '../ui/sheet.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'welcome.dart' show PhoneArt, Rings;

// İlk açılışın kalan adımları: aydınlatma, öğrenci numarası, telefonu eşleştir (design/index.html 1b2, 1c, 1d).

/// Adımların ortak yapısı. Solda geri değil "Başka hesapla gir" durur: önceki adım giriştir, dönmek hesaptan çıkmaktır.
class _Step extends StatelessWidget {
  const _Step({this.step, required this.children, required this.bottom});

  /// null: ilk açılış değil (telefon sonradan eşleşiyor), adım sayılmaz.
  final int? step;
  final List<Widget> children;
  final Widget bottom;

  @override
  Widget build(BuildContext context) => AppPage(
    bottom: bottom,
    children: [
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Bağlantının iç boşluğu kadar sola: yazı başlıkla aynı hizada.
          Flexible(
            child: Transform.translate(
              offset: const Offset(-6, 0),
              child: LinkText(
                'Başka hesapla gir',
                onTap: () => _leave(context),
              ),
            ),
          ),
          if (step case final s?) StepDots(s),
        ],
      ),
      ...children,
    ],
  );
}

Future<void> _leave(BuildContext context) async {
  final email = Session.instance.email;
  final ok = await confirmSheet(
    context,
    title: 'Başka hesapla mı gireceksin?',
    text: email.isEmpty
        ? 'Bu hesaptan çıkılır, giriş ekranı açılır.'
        : '$email hesabından çıkılır, giriş ekranı açılır.',
    action: 'Çıkış yap',
    danger: true,
  );
  if (ok) await Session.instance.signOut();
}

/// Bilgi satırı: ikon, ne olduğu, altında neden.
class _Fact extends StatelessWidget {
  const _Fact(
    this.icon,
    this.title, [
    this.sub,
    this.pad = const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
  ]) : not = false;
  const _Fact.not(this.icon, this.title, this.sub)
    : not = true,
      pad = const EdgeInsets.symmetric(horizontal: 16, vertical: 11);
  final String icon;
  final String title;
  final String? sub;
  final EdgeInsets pad;

  /// Tutulmayan şey: nötr ikon.
  final bool not;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Padding(
      padding: pad,
      child: Row(
        children: [
          IconDisc(
            icon,
            size: 40,
            icon: 19,
            bg: not ? C.soft : C.brandS,
            fg: not ? C.muted : C.brandD,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: T.item),
                if (sub case final s?) ...[
                  const SizedBox(height: 1),
                  Text(s, style: T.meta),
                ],
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// KVKK aydınlatması: ne tutulur, ne tutulmaz, ne zaman silinir. İşaretlenmeden devam edilmez.
class ConsentScreen extends StatefulWidget {
  const ConsentScreen({super.key});
  @override
  State<ConsentScreen> createState() => _ConsentScreenState();
}

class _ConsentScreenState extends State<ConsentScreen> {
  bool _ok = false;

  @override
  Widget build(BuildContext context) => _Step(
    step: 2,
    bottom: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _check(),
        const SizedBox(height: 10),
        BButton(
          'Devam',
          onPressed: _ok ? Session.instance.acceptConsent : null,
        ),
      ],
    ),
    children: const [
      Lead(
        'Verilerin ne için kullanılır?',
        'Yalnızca yoklama için. Veri sorumlusu üniversiten; burda onun adına işler.',
      ),
      ListCard(
        indent: 68,
        children: [
          _Fact(
            'user',
            'Adın, numaran, bölümün, e-postan',
            'Ders listesinde seni bulmak için',
          ),
          _Fact('cal', 'Derslerin ve yoklamaların', 'Devamını hesaplamak için'),
          _Fact('mail', 'Öğretmenine yazdıkların', 'Yoklamanı düzeltmesi için'),
          _Fact(
            'phone',
            'Bu telefonun kimliği',
            'Yoklamanı başka telefon veremesin diye',
          ),
          _Fact.not(
            'x',
            'Konumun ve rehberin tutulmaz',
            'Fotoğrafların ve telefonunun ağ kimliği (MAC) de',
          ),
          _Fact.not(
            'clock',
            'Süresi dolunca silinir',
            'Dönem sonundan bir yıl sonra',
          ),
        ],
      ),
    ],
  );

  /// Onay satırı düğmenin üstünde sabit: liste kaysa da neden ilerlenemediği görünür.
  Widget _check() => Tappable(
    checked: _ok,
    radio: false,
    radius: R.row,
    scale: .985,
    onTap: () => setState(() => _ok = !_ok),
    child: AnimatedContainer(
      duration: dur(context, 200),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: _ok ? C.brandS : C.soft,
        borderRadius: BorderRadius.circular(R.row),
      ),
      child: Row(
        children: [
          AnimatedContainer(
            duration: dur(context, 200),
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: _ok ? C.brand : Colors.white,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: _ok ? C.brand : C.ctl, width: 1.5),
            ),
            child: _ok
                ? const BIcon('check', size: 16, color: Colors.white, stroke: 3)
                : null,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: AnimatedSize(
              duration: dur(context, 200),
              alignment: Alignment.centerLeft,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Yukarıdakileri okudum', style: T.item),
                  if (!_ok) Text('Devam etmek için işaretle', style: T.meta),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Öğrenci numarası: bir kez yazılır; şimdilik doğrulanmaz (K1). Yanlış numara başkasının hesabını düşürebilir (K18),
/// onun için bağlamadan önce büyük rakamlarla sorulur.
class StudentNoScreen extends StatefulWidget {
  const StudentNoScreen({super.key});
  @override
  State<StudentNoScreen> createState() => _StudentNoScreenState();
}

class _StudentNoScreenState extends State<StudentNoScreen> {
  final _no = TextEditingController();
  bool _busy = false;
  String? _error;

  /// Üst sınır ve kalıp kurumun ayarıdır (studentNoPattern); burada yalnızca yarım numara durdurulur.
  bool get _enough => _no.text.length >= 5;

  @override
  void dispose() {
    _no.dispose();
    super.dispose();
  }

  void _changed(String v) {
    final d = v.replaceAll(RegExp(r'\D'), '');
    if (d != v) {
      _no.value = TextEditingValue(
        text: d,
        selection: TextSelection.collapsed(offset: d.length),
      );
    }
    setState(() => _error = null);
  }

  Future<void> _go() async {
    if (_busy || !_enough) return;
    FocusScope.of(context).unfocus();
    if (!await _confirm() || !mounted) return;
    setState(() => _busy = true);
    try {
      await Session.instance.claimNo(_no.text);
    } catch (e) {
      Feel.fail();
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm() async =>
      await showBSheet<bool>(
        context,
        (c) => SheetFrame(
          title: 'Bu numara senin mi?',
          text:
              'Öğrenci kartındakiyle karşılaştır. Yoklamaların bu numaraya yazılır, bir daha sorulmaz.',
          actions: [
            BButton('Evet, benim', onPressed: () => Navigator.pop(c, true)),
            BButton(
              'Düzelt',
              kind: BKind.ghost,
              onPressed: () => Navigator.pop(c, false),
            ),
          ],
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
            decoration: BoxDecoration(
              color: C.soft,
              borderRadius: BorderRadius.circular(R.row),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                _no.text,
                style: T.numeral.copyWith(letterSpacing: 1),
              ),
            ),
          ),
        ),
      ) ??
      false;

  /// Yetkisi olmayan öğretmen ve danışman da buraya düşer; numara yazarsa adına öğrenci kaydı açılırdı.
  void _staff() => showBSheet<void>(
    context,
    (c) => SheetFrame(
      title: 'Öğrenci değil misin?',
      text:
          'Numara yazma. ${Session.instance.email} hesabında öğretmen yetkisi görünmüyor.',
      actions: [
        BButton(
          'Başka hesapla gir',
          onPressed: () {
            Navigator.pop(c);
            _leave(context);
          },
        ),
        BButton('Kapat', kind: BKind.ghost, onPressed: () => Navigator.pop(c)),
      ],
      child: const Column(
        children: [
          _Fact(
            'mail',
            'Öğretmensen',
            'Davetin geldiği e-postayla gir. Yetkin yeni verildiyse çıkıp yeniden gir.',
            EdgeInsets.only(bottom: 14),
          ),
          _Fact(
            'users',
            'Danışmansan',
            'Danışman ekranları web panelinde, bu uygulamada yok.',
            EdgeInsets.only(bottom: 8),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => _Step(
    step: 3,
    bottom: BButton(
      'Devam',
      busy: _busy,
      busyLabel: 'Bağlanıyor',
      onPressed: _enough ? _go : null,
    ),
    children: [
      const Lead(
        'Öğrenci numaran',
        'Öğrenci kartında yazar. Ders listesinde bu numarayla görünürsün.',
      ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppField(
            semanticLabel: 'Öğrenci numarası',
            controller: _no,
            big: true,
            keyboard: TextInputType.number,
            action: TextInputAction.done,
            autofocus: true,
            error: _error,
            onChanged: _changed,
            onSubmitted: (_) => _go(),
          ),
          if (_error == null && !_enough)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
              child: Text('Yalnızca rakam, en az 5 hane', style: T.meta),
            ),
        ],
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: LinkText('Öğretmen ya da danışman mısın?', onTap: _staff),
      ),
    ],
  );
}

/// Telefonu eşleştir: anahtar bu telefonda üretilir, açık anahtarı öğrenciye kaydedilir (registerPhone).
class PairScreen extends StatefulWidget {
  const PairScreen({super.key});
  @override
  State<PairScreen> createState() => _PairScreenState();
}

class _PairScreenState extends State<PairScreen> {
  bool _busy = false;
  String? _error;
  Doc? _student;
  bool _ready = false;

  /// Öğrenci belgesi gelmezse düğme yine açılır; belge sonradan gelirse ekran güncellenir.
  Timer? _wait;

  /// Yoklamayı şu an veren öteki telefon: eşleştirince kaldırılır (K18), hangisi olduğu önceden söylenir.
  Map? _other;

  @override
  void initState() {
    super.initState();
    _wait = Timer(
      const Duration(seconds: 5),
      () => setState(() => _ready = true),
    );
    _load();
  }

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final mine = (await phoneKey()).id;
      // Telefonda kopyası yoksa ilk cevap boş olabilir: belge gelene kadar beklenir.
      final s = await watchMyStudent().firstWhere((s) => s != null);
      if (!mounted) return;
      setState(() {
        _student = s;
        _other = _phones
            .where((p) => p['removedAt'] == null && p['keyId'] != mine)
            .firstOrNull;
      });
    } catch (_) {
      // Bilinmiyorsa genel metin durur; eşleştirme bundan bağımsızdır.
    } finally {
      if (mounted) setState(() => _ready = true);
    }
  }

  Iterable<Map> get _phones =>
      (_student?['phones'] as List? ?? const []).whereType<Map>();

  Future<void> _go() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Session.instance.pair();
      Feel.done();
    } catch (e) {
      Feel.fail();
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final other = _other;
    final ios = defaultTargetPlatform == TargetPlatform.iOS;
    return _Step(
      step: _phones.isEmpty ? 4 : null,
      bottom: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error case final e?) ...[FailRow(e), const SizedBox(height: 10)],
          BButton(
            other == null ? 'Eşleştir ve başla' : 'Bu telefona geçir',
            busy: _busy,
            busyLabel: 'Eşleştiriliyor',
            onPressed: _ready ? _go : null,
          ),
        ],
      ),
      children: [
        _PairArt(
          name: switch (_student?['name']) {
            final String n when n.trim().isNotEmpty => n.trim(),
            _ => Session.instance.name,
          },
          no: maskNo(_student?['no'] as String?),
        ),
        if (other == null)
          const Lead(
            'Bu telefonu eşleştir',
            'Bundan sonra yoklamanı yalnız bu telefon verir.',
            center: true,
          )
        else
          const Lead(
            'Bu telefona geçilsin\u00A0mi?',
            'Geçirince öteki telefonun artık yoklama veremez.',
            center: true,
          ),
        ListCard(
          indent: 68,
          children: [
            if (other != null)
              _Fact(
                'phone',
                '${other['label'] ?? 'Öteki telefonun'}',
                'Yoklamanı şu an bu veriyor\nEşleşti: ${dayMonth(DateTime.fromMillisecondsSinceEpoch(ms(other['pairedAt'])))}',
              )
            else
              const _Fact(
                'lock',
                'Yoklama anahtarın bu telefonda kalır',
                'Telefon değiştirirsen yenisini eşleştirirsin; eskisi kaldırılır.',
              ),
            // İzin ilk yoklamada sorulur; burada yalnızca haber verilir. Reddedilirse yoklama verilemez.
            ios
                ? const _Fact(
                    'wave',
                    'İlk yoklamada telefonun izin ister',
                    'Katıl\'a ve İzin Ver\'e dokun; yoksa cihazı göremez.',
                  )
                : const _Fact(
                    'wave',
                    'İlk yoklamada telefonun onay ister',
                    'Bağlan\'a dokun; yoksa cihaza ulaşamaz.',
                  ),
          ],
        ),
      ],
    );
  }
}

/// Bu telefon artık senin: ekranında öğrencinin adı ve numarası, kenarında kilit. Tik yok, eşleşme henüz olmadı.
class _PairArt extends StatelessWidget {
  const _PairArt({required this.name, required this.no});
  final String name;
  final String no;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: ['Bu telefon', name, no].where((s) => s.isNotEmpty).join(', '),
      image: true,
      excludeSemantics: true,
      child: MediaQuery.withNoTextScaling(
        child: SizedBox(
          height: (MediaQuery.sizeOf(context).height * .22).clamp(120, 184),
          child: FittedBox(
            child: SizedBox(
              width: 354,
              height: 250,
              child: CustomPaint(
                painter: Rings(
                  const AlwaysStoppedAnimation(.12),
                  from: 96,
                  to: 260,
                ),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    ShaderMask(
                      blendMode: BlendMode.dstIn,
                      shaderCallback: (r) => const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black,
                          Colors.black,
                          Colors.transparent,
                        ],
                        stops: [0, .72, 1],
                      ).createShader(r),
                      child: ClipRect(
                        child: OverflowBox(
                          alignment: Alignment.topCenter,
                          maxHeight: double.infinity,
                          child: PhoneArt(
                            child: Padding(
                              padding: const EdgeInsets.only(top: 48),
                              child: Column(
                                children: [
                                  Av(name, size: 76),
                                  const SizedBox(height: 12),
                                  if (name.isNotEmpty)
                                    Text(
                                      name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: T.title,
                                    ),
                                  Text(no, style: T.meta),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 246,
                      top: 118,
                      child: Container(
                        padding: const EdgeInsets.all(5),
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          boxShadow: shadow,
                        ),
                        child: const IconDisc(
                          'lock',
                          size: 50,
                          icon: 24,
                          bg: C.brand,
                          fg: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
