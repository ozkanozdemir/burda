import 'dart:io' show exit;
import 'dart:math' as math;

import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show TextInput;
import 'package:flutter_svg/flutter_svg.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../email_hint.dart';
import '../session.dart';
import '../ui/reasons.dart';
import '../ui/sheet.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

// İlk açılış: karşılama (ürünün anı, giriş yolu) ve e-postayla giriş (design/index.html 1, 1b).

class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});
  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  /// Bu telefonda daha önce hiç girilmemiş: e-posta formu "Hesap aç" seçili açılır.
  bool _new = false;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then(
      (p) => _new = !p.getKeys().any((k) => k.startsWith('claims.')),
      onError: (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = Session.instance;
    final safe = MediaQuery.viewPaddingOf(context);
    final emulator = s.serverName.startsWith('emulator');
    // Deneme sunucusundayken ya da bağlantı kurulamadıysa; öğrenci gerçek sunucunun adını görmez.
    final server = emulator || s.error != null;
    return Scaffold(
      backgroundColor: Colors.white,
      body: DecoratedBox(
        decoration: const BoxDecoration(gradient: screenGradient),
        child: Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Yazı kendi boyunu alır (sığmazsa kayar), sahne artan yere göre çizilir; düğmeler hep görünür.
                Expanded(
                  child: LayoutBuilder(
                    builder: (_, c) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(
                              top: safe.top + (server ? 34 : 0),
                            ),
                            child: const _Stage(),
                          ),
                        ),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: c.maxHeight - safe.top,
                          ),
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(18, 6, 18, 20),
                            child: _Promise(kick: s.kickReason),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    18,
                    0,
                    18,
                    math.max(18, safe.bottom),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const _GoogleButton(),
                      const SizedBox(height: 10),
                      BButton(
                        'E-postayla devam et',
                        kind: BKind.ghost,
                        icon: 'mail',
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => LoginScreen(create: _new),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (server)
              Positioned(
                top: safe.top + 4,
                right: 18,
                left: 90,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Tappable(
                    hit: true,
                    radius: R.pill,
                    onTap: () => showServerSheet(context),
                    child: Chip2(
                      emulator ? s.serverName : 'Sunucuya bağlanılamadı',
                      bg: C.warnS,
                      fg: C.warnInk,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Ad ve vaat. Oturum kendiliğinden kapandıysa vaadin yerinde nedeni durur.
class _Promise extends StatelessWidget {
  const _Promise({this.kick});
  final String? kick;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      // Uzun basınca sunucu seçimi (emulator); deneme içindir.
      _in(
        GestureDetector(
          onLongPress: () => showServerSheet(context),
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.1,
            child: const Logo(size: 54),
          ),
        ),
      ),
      const SizedBox(height: 8),
      if (kick case final r?)
        BoxCard(
          padding: const EdgeInsets.all(16),
          child: Semantics(
            liveRegion: true,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const IconDisc('alert', bg: C.badS, fg: C.bad),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Oturumun kapandı', style: T.title),
                      const SizedBox(height: 4),
                      Text(
                        [
                          '${reasonText(r)}.',
                          if (r == 'account')
                            'Sen yapmadıysan bölümüne başvur.'
                          else if (r == 'phone')
                            'Yeniden girince bu telefonu eşleştirebilirsin.',
                        ].join(' '),
                        style: T.body,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        )
      else ...[
        _in(
          Semantics(
            header: true,
            child: Text('Derse gir, yoklamanı tek dokunuşla ver.', style: T.h1),
          ),
        ),
        const SizedBox(height: 10),
        _in(
          Text(
            'Telefonun sınıftaki cihaza birkaç saniye bağlanır. O an internetin olmasa da olur.',
            style: T.body,
          ),
        ),
      ],
      const SizedBox(height: 14),
      _in(
        Row(
          children: [
            const BIcon('school', size: 18, color: C.brandD),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Kütahya Dumlupınar Üniversitesi',
                style: t(14, w: FontWeight.w700, c: C.ink2, h: 1.3),
              ),
            ),
          ],
        ),
      ),
    ],
  );

  /// Yazılar hap düğmelerin yuvarlak köşesinden biraz içeride, kart düğmelerle aynı hizada durur.
  static Widget _in(Widget child) =>
      Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: child);
}

/// Sahnenin yeri: 200 px ve üstünde cihaz ile telefon, 110-200 arasında yalnızca cihaz, daha azında hiçbir şey.
class _Stage extends StatelessWidget {
  const _Stage();
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, c) => c.maxHeight >= 200
        ? const FittedBox(child: _Scene())
        : c.maxHeight >= 110
        ? Center(
            child: CustomPaint(
              painter: Rings(
                const AlwaysStoppedAnimation(.2),
                from: c.maxHeight * .4,
                to: c.maxHeight * 1.5,
              ),
              child: DeviceArt(size: c.maxHeight),
            ),
          )
        : const SizedBox.shrink(),
  );
}

/// Ürünün anı: telefonda "burda!" düğmesine basılır, cihazın halkaları telefona ulaşır, ekranda "Burda!" belirir.
/// Açılışta bir kez oynar ve durur; Hareketi Azalt açıksa son hâliyle çizilir.
class _Scene extends StatefulWidget {
  const _Scene();
  @override
  State<_Scene> createState() => _SceneState();
}

class _SceneState extends State<_Scene> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2000),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (still(context)) {
      _c.value = 1;
    } else if (_c.value == 0) {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Animation<double> _at(double a, double b, [Curve c = Curves.easeOutCubic]) =>
      CurvedAnimation(
        parent: _c,
        curve: Interval(a, b, curve: c),
      );

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Sınıftaki burda cihazı ve ekranında "Burda!" yazan telefon',
    image: true,
    excludeSemantics: true,
    child: MediaQuery.withNoTextScaling(
      child: SizedBox(
        width: 390,
        height: 360,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: 6,
              top: 176,
              child: CustomPaint(
                painter: Rings(
                  Tween(begin: 0.0, end: 1.1).animate(_at(.16, 1)),
                  from: 64,
                  to: 330,
                  n: 5,
                ),
                child: const SizedBox.square(dimension: 172),
              ),
            ),
            // Telefonun altı zemine söner: sahne kesilmiş durmasın.
            ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (r) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black,
                  Colors.black,
                  Color(0x52000000),
                  Colors.transparent,
                ],
                stops: [0, .74, .89, 1],
              ).createShader(r),
              // Alttaki 1 birim boş: telefon tam maskenin kenarında kesilirse cihazda kıl kadar bir çizgi kalır.
              child: Container(
                width: 390,
                height: 360,
                padding: const EdgeInsets.only(bottom: 1),
                child: Stack(
                  children: [
                    Positioned(
                      left: 142,
                      top: 14,
                      child: PhoneArt(
                        child: AnimatedBuilder(
                          animation: _c,
                          builder: (_, _) => _c.value < .56
                              ? _Before(press: _at(.12, .24, Curves.easeInOut))
                              : _After(
                                  pop: _at(.56, .82, Curves.easeOutBack),
                                  word: _at(.62, .84),
                                ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const Positioned(left: 6, top: 176, child: DeviceArt(size: 172)),
          ],
        ),
      ),
    ),
  );
}

/// Cihazın yaydığı halkalar; çocuğun ortasından dışa. [a] ilerledikçe akar, durunca olduğu yerde kalır.
class Rings extends CustomPainter {
  Rings(this.a, {required this.from, required this.to, this.n = 3})
    : super(repaint: a);
  final Animation<double> a;
  final double from;
  final double to;
  final int n;
  @override
  void paint(Canvas canvas, Size size) {
    // Cihaz çiziminin ışığı ortanın biraz üstünde.
    final c = Offset(size.width / 2, size.height * .46);
    for (var i = 0; i < n; i++) {
      final p = (a.value + i / n) % 1;
      canvas.drawCircle(
        c,
        from + (to - from) * p,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = C.brand.withValues(
            alpha: .34 * (1 - p) * math.min(1, p * 6),
          ),
      );
    }
  }

  @override
  bool shouldRepaint(Rings o) => o.a != a || o.to != to;
}

/// Çizim telefon: mürekkep çerçeve, buz mavisi ekran. Boyu sabittir, sahne ölçekler.
class PhoneArt extends StatelessWidget {
  const PhoneArt({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    width: 216,
    height: 440,
    padding: const EdgeInsets.all(8),
    decoration: BoxDecoration(
      color: C.ink,
      borderRadius: BorderRadius.circular(42),
      boxShadow: const [
        BoxShadow(
          color: Color(0x400F1729),
          blurRadius: 40,
          spreadRadius: -8,
          offset: Offset(0, 16),
        ),
      ],
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(34),
      child: DecoratedBox(
        decoration: const BoxDecoration(gradient: screenGradient),
        child: Stack(
          children: [
            Positioned.fill(child: child),
            Positioned(
              top: 9,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  width: 58,
                  height: 16,
                  decoration: BoxDecoration(
                    color: C.ink,
                    borderRadius: BorderRadius.circular(R.pill),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Dokunmadan önce: Bugün ekranının kahraman kartı.
class _Before extends StatelessWidget {
  const _Before({required this.press});
  final Animation<double> press;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(10, 40, 10, 0),
    child: Column(
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: heroGradient,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Nesnelerin İnterneti',
                style: t(
                  19,
                  w: FontWeight.w800,
                  c: Colors.white,
                  ls: -.03,
                  h: 1.12,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'BM305 · B204',
                style: t(11, w: FontWeight.w600, c: Colors.white),
              ),
              const SizedBox(height: 14),
              Text(
                '10:02',
                style: t(
                  34,
                  w: FontWeight.w800,
                  c: Colors.white,
                  ls: -.045,
                  h: 1,
                ),
              ),
              const SizedBox(height: 16),
              ScaleTransition(
                scale: TweenSequence([
                  TweenSequenceItem(
                    tween: Tween(begin: 1.0, end: .9),
                    weight: 1,
                  ),
                  TweenSequenceItem(
                    tween: Tween(begin: .9, end: 1.0),
                    weight: 1,
                  ),
                ]).animate(press),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(R.pill),
                  ),
                  child: const Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(child: FittedBox(child: Logo(size: 26))),
                      IconDisc(
                        'arrow',
                        size: 34,
                        icon: 16,
                        bg: C.brand,
                        fg: Colors.white,
                        stroke: 2.4,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Dokunduktan sonra: "Burda!" anı.
class _After extends StatelessWidget {
  const _After({required this.pop, required this.word});
  final Animation<double> pop;
  final Animation<double> word;
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.white,
    child: Column(
      children: [
        const SizedBox(height: 54),
        ScaleTransition(
          scale: pop,
          child: Container(
            padding: const EdgeInsets.all(9),
            decoration: const BoxDecoration(
              color: C.okS,
              shape: BoxShape.circle,
            ),
            child: const IconDisc(
              'check',
              size: 72,
              icon: 36,
              bg: C.ok,
              fg: C.ink,
              stroke: 2.8,
            ),
          ),
        ),
        const SizedBox(height: 10),
        FadeTransition(
          opacity: word,
          child: Column(
            children: [
              Text('Burda!', style: script(54)),
              const SizedBox(height: 4),
              Text('Nesnelerin İnterneti', style: t(13, w: FontWeight.w700)),
              Text(
                'B204 · 10:02',
                style: t(11.5, w: FontWeight.w500, c: C.muted),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Google'ın dört renkli işareti (marka kuralı: renkleri değişmez, beyaz zeminde durur).
const _googleG =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 48 48">'
    '<path fill="#EA4335" d="M24 9.5c3.54 0 6.71 1.22 9.21 3.6l6.85-6.85C35.9 2.38 30.47 0 24 0 14.62 0 6.51 5.38 2.56 13.22l7.98 6.19C12.43 13.72 17.74 9.5 24 9.5z"/>'
    '<path fill="#4285F4" d="M46.98 24.55c0-1.57-.15-3.09-.38-4.55H24v9.02h12.94c-.58 2.96-2.26 5.48-4.78 7.18l7.73 6c4.51-4.18 7.09-10.36 7.09-17.65z"/>'
    '<path fill="#FBBC05" d="M10.53 28.59c-.48-1.45-.76-2.99-.76-4.59s.27-3.14.76-4.59l-7.98-6.19C.92 16.46 0 20.12 0 24c0 3.88.92 7.54 2.56 10.78l7.97-6.19z"/>'
    '<path fill="#34A853" d="M24 48c6.48 0 11.93-2.13 15.89-5.81l-7.73-6c-2.15 1.45-4.92 2.3-8.16 2.3-6.26 0-11.57-4.22-13.47-9.91l-7.98 6.19C6.51 42.62 14.62 48 24 48z"/>'
    '</svg>';

/// Google hesabıyla giriş; hesap yoksa açılır. Öğrenci numarası sonra bağlanır (studentNo adımı).
class _GoogleButton extends StatefulWidget {
  const _GoogleButton();
  @override
  State<_GoogleButton> createState() => _GoogleButtonState();
}

class _GoogleButtonState extends State<_GoogleButton> {
  bool _busy = false;
  String? _error;

  Future<void> _go() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Session.instance.signInWithGoogle();
    } catch (e) {
      Feel.fail();
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_error case final e?) ...[FailRow(e), const SizedBox(height: 10)],
      BButton(
        'Google ile devam et',
        leading: Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
          ),
          child: SvgPicture.string(
            _googleG,
            width: 17,
            height: 17,
            excludeFromSemantics: true,
          ),
        ),
        busy: _busy,
        onPressed: _go,
      ),
    ],
  );
}

/// E-postayla giriş ve hesap açma (aynı ekranda), şifre sıfırlama.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.create = false});

  /// "Hesap aç" seçili gelir.
  final bool create;
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _email = TextEditingController();
  final _pass = TextEditingController();
  late bool _create = widget.create;
  bool _busy = false;
  String? _emailError;
  String? _passError;

  /// Alanla ilgisi olmayan hata (internet) ya da sıfırlama sonucu; düğmenin üstünde durur.
  ({String text, bool bad})? _note;

  /// Hatanın çaresi öteki sekme: hesap yok ya da zaten var.
  bool _other = false;

  /// Bu adresle hesap olduğu biliniyor (email-already-in-use döndü).
  String? _taken;
  bool _resetting = false;

  @override
  void dispose() {
    _email.dispose();
    _pass.dispose();
    super.dispose();
  }

  void _clear() {
    _emailError = _passError = _note = null;
    _other = false;
  }

  void _mode(bool create) => setState(() {
    _create = create;
    _clear();
  });

  Future<void> _go() async {
    if (_busy || _email.text.trim().isEmpty || _pass.text.isEmpty) return;
    setState(() {
      _clear();
      if (!RegExp(r'^\S+@\S+\.\S+$').hasMatch(_email.text.trim())) {
        _emailError = 'E-posta adresi eksik ya da yanlış';
      } else if (_create && _pass.text.length < 6) {
        _passError = 'Şifre en az 6 karakter olmalı';
      } else {
        _busy = true;
      }
    });
    if (!_busy) return Feel.fail();
    try {
      await Session.instance.signIn(_email.text, _pass.text, create: _create);
      TextInput.finishAutofillContext();
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    } catch (e) {
      if (!mounted) return;
      Feel.fail();
      final code = e is FirebaseAuthException ? e.code : '';
      final mail = _email.text.trim();
      if (code == 'email-already-in-use') _taken = mail;
      final known = _taken == mail;
      setState(() {
        switch (code) {
          case 'invalid-email' || 'user-not-found' || 'email-already-in-use':
            _emailError = errorText(e);
          case 'invalid-credential' || 'wrong-password' || 'weak-password':
            _passError = known && code == 'invalid-credential'
                ? 'Şifre yanlış. Hesabı Google\'la açtıysan geri dön, Google ile devam et.'
                : errorText(e);
          default:
            _note = (text: errorText(e), bad: true);
        }
        // Hesabı olmayan öğrenciye de "şifre yanlış" gelir: Firebase hesabın olmadığını söylemez.
        _other = _create
            ? code == 'email-already-in-use'
            : !known &&
                  (code == 'invalid-credential' || code == 'user-not-found');
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reset() async {
    if (_busy || _resetting) return;
    setState(_clear);
    if (_email.text.trim().isEmpty) {
      return setState(() => _emailError = 'Önce e-postanı yaz');
    }
    setState(() => _resetting = true);
    try {
      await Session.instance.resetPassword(_email.text);
      _note = (
        text:
            'Bu adresle bir hesap varsa şifre sıfırlama bağlantısı gönderildi. E-postana bak.',
        bad: false,
      );
    } catch (e) {
      _note = (text: errorText(e), bad: true);
    }
    _resetting = false;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => AutofillGroup(
    child: AppPage(
      bottom: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_note case final n?) ...[
            n.bad
                ? FailRow(n.text)
                : Semantics(
                    liveRegion: true,
                    child: AppNote(n.text, icon: 'mail', warn: false),
                  ),
            const SizedBox(height: 10),
          ],
          BButton(
            _create ? 'Hesap aç' : 'Giriş yap',
            busy: _busy,
            busyLabel: _create ? 'Hesap açılıyor' : 'Giriş yapılıyor',
            onPressed: _email.text.trim().isEmpty || _pass.text.isEmpty
                ? null
                : _go,
          ),
        ],
      ),
      children: [
        const BackRow(trailing: StepDots(1)),
        Lead(
          _create ? 'Hesabını aç' : 'E-postayla giriş',
          _create
              ? 'Üniversite e-postanı kullanman iyi olur. Şifreni sen belirlersin.'
              : 'Daha önce açtığın hesabın adresi ve şifresi.',
        ),
        Seg(
          items: const ['Giriş yap', 'Hesap aç'],
          selected: _create ? 1 : 0,
          onChanged: (i) => _mode(i == 1),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppField(
              label: 'E-posta',
              below: 104,
              controller: _email,
              icon: 'mail',
              hint: 'Üniversite e-postan',
              keyboard: TextInputType.emailAddress,
              // iOS kayıtlı şifreyi ancak kullanıcı adı alanına önerir.
              autofill: const [AutofillHints.username, AutofillHints.email],
              action: TextInputAction.next,
              autofocus: true,
              error: _emailError,
              onChanged: (_) => setState(_clear),
            ),
            if (emailSuggestion(_email.text) case final fix?)
              LinkText(
                '$fix mi demek istedin?',
                onTap: () => setState(() {
                  _email.text = fix;
                  _clear();
                }),
              ),
            if (_other && _emailError != null) _swap(),
            const SizedBox(height: 14),
            AppField(
              label: 'Şifre',
              controller: _pass,
              icon: 'lock',
              hint: _create ? 'En az 6 karakter' : null,
              obscure: true,
              autofill: [
                _create ? AutofillHints.newPassword : AutofillHints.password,
              ],
              action: TextInputAction.done,
              error: _passError,
              onChanged: (_) => setState(_clear),
              onSubmitted: (_) => _go(),
            ),
            if (_other && _passError != null) _swap(),
            if (!_create)
              LinkText(
                _resetting ? 'Bağlantı gönderiliyor…' : 'Şifremi unuttum',
                onTap: _reset,
              ),
          ],
        ),
      ],
    ),
  );

  Widget _swap() => LinkText(
    _create
        ? 'Bu e-postayla giriş yap'
        : 'Hesabın yok mu? Bu e-postayla hesap aç',
    onTap: () => _mode(!_create),
  );
}

/// Sunucu seçimi (deneme): gerçek proje ya da aynı WiFi'deki Mac'te çalışan emulator.
Future<void> showServerSheet(BuildContext context) =>
    showBSheet<void>(context, (_) => const _ServerSheet());

class _ServerSheet extends StatefulWidget {
  const _ServerSheet();
  @override
  State<_ServerSheet> createState() => _ServerSheetState();
}

class _ServerSheetState extends State<_ServerSheet> {
  bool _emu = Session.instance.emulator;
  final _host = TextEditingController(text: Session.instance.host);

  @override
  void dispose() {
    _host.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SheetFrame(
    title: 'Sunucu',
    text:
        'Şu an: ${Session.instance.serverName}. Kaydedince uygulama kapanır; yeniden açınca seçtiğin sunucuya bağlanır.',
    close: true,
    actions: [
      BButton(
        'Kaydet ve kapat',
        onPressed: () async {
          await Session.instance.saveServer(emulator: _emu, host: _host.text);
          // Firebase bir kez başlatılır: yeni sunucu ancak uygulama yeniden açılınca geçerli olur.
          exit(0);
        },
      ),
    ],
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Seg(
          items: const ['Gerçek proje', 'Emulator (Mac)'],
          selected: _emu ? 1 : 0,
          onChanged: (i) => setState(() => _emu = i == 1),
        ),
        if (_emu) ...[
          const SizedBox(height: 16),
          AppField(
            label: 'Mac\'in adresi (aynı WiFi)',
            controller: _host,
            keyboard: TextInputType.url,
            action: TextInputAction.done,
          ),
        ],
      ],
    ),
  );
}
