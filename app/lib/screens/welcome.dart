import 'dart:io' show exit;

import 'package:flutter/material.dart';

import '../email_hint.dart';
import '../session.dart';
import '../ui/reasons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

// İlk açılış: karşılama (üniversite, giriş yolu) ve e-postayla giriş (design/index.html 1, 1b).

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = Session.instance;
    return Scaffold(
      body: AppScreen(
        padding: const EdgeInsets.fromLTRB(22, 8, 22, 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                // Uzun basınca sunucu seçimi (emulator); deneme içindir.
                GestureDetector(
                  onLongPress: () => showServerSheet(context),
                  child: const Logo(size: 44),
                ),
                const Spacer(),
                // Bağlı olunan sunucu (deneme): dokununca değiştirilir.
                Flexible(
                  child: _Pill(
                    s.serverName,
                    warn: s.serverName.startsWith('emulator'),
                    onTap: () => showServerSheet(context),
                  ),
                ),
              ],
            ),
            const Expanded(child: _Stage()),
            Text(
              'Derse gir, yoklamanı tek dokunuşla ver.',
              style: t(30, w: FontWeight.w800, ls: -.035, h: 1.05),
            ),
            const SizedBox(height: 10),
            Text(
              'Telefonun sınıftaki burda cihazına birkaç saniye bağlanır, yoklamanı bırakır ve ayrılır.',
              style: t(15, w: FontWeight.w500, c: C.ink2, h: 1.45),
            ),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                boxShadow: shadow,
              ),
              child: Row(
                children: [
                  const BIcon('school', color: C.brandD),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Üniversiten',
                          style: t(12, w: FontWeight.w700, c: C.muted),
                        ),
                        Text(
                          'Kütahya Dumlupınar Üniversitesi',
                          style: t(15, w: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            const SizedBox(width: double.infinity, child: _GoogleButton()),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: BButton(
                'E-postayla devam et',
                kind: BKind.ghost,
                icon: 'mail',
                onPressed: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute(builder: (_) => const LoginScreen())),
              ),
            ),
            if (s.kickReason != null) ...[
              const SizedBox(height: 12),
              Text(
                'Oturum kapandı: ${reasonText(s.kickReason!)}',
                style: t(13, c: C.bad),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Karşılamadaki sahne: cihaz, halkalar ve iki yüzen not.
class _Stage extends StatelessWidget {
  const _Stage();
  @override
  Widget build(BuildContext context) => Center(
    child: SizedBox(
      width: 300,
      height: 230,
      child: Stack(
        alignment: Alignment.center,
        children: [
          for (final (d, o) in [(196.0, 1.0), (270.0, .6)])
            Container(
              width: d,
              height: d,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: C.brand.withValues(alpha: .22 * o),
                  width: 1.5,
                ),
              ),
            ),
          const DeviceArt(size: 178),
          const Positioned(
            left: 0,
            top: 34,
            child: _Float('check', 'Burda · 10:02', green: true),
          ),
          const Positioned(
            right: 0,
            bottom: 30,
            child: _Float('cloudoff', 'İnternet gerekmez'),
          ),
        ],
      ),
    ),
  );
}

class _Float extends StatelessWidget {
  const _Float(this.icon, this.text, {this.green = false});
  final String icon;
  final String text;
  final bool green;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(8, 8, 13, 8),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(999),
      boxShadow: shadow,
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: green ? C.ok : C.brandS,
            shape: BoxShape.circle,
          ),
          child: BIcon(
            icon,
            size: 14,
            stroke: 2.6,
            color: green ? C.ink : C.brandD,
          ),
        ),
        const SizedBox(width: 8),
        Text(text, style: t(13, w: FontWeight.w700, num: true)),
      ],
    ),
  );
}

class _Pill extends StatelessWidget {
  const _Pill(this.text, {this.onTap, this.warn = false});
  final String text;
  final VoidCallback? onTap;
  final bool warn;
  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
      decoration: BoxDecoration(
        color: warn ? C.warnS : Colors.white,
        borderRadius: BorderRadius.circular(999),
        boxShadow: warn ? null : shadow,
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: t(12.5, w: FontWeight.w700, c: warn ? C.warnInk : C.muted),
      ),
    ),
  );
}

/// Google hesabıyla giriş; hesap yoksa açılır. Öğrenci numarası sonra bağlanır (studentNo adımı).
class _GoogleButton extends StatefulWidget {
  const _GoogleButton();
  @override
  State<_GoogleButton> createState() => _GoogleButtonState();
}

class _GoogleButtonState extends State<_GoogleButton> {
  bool _busy = false;

  Future<void> _go() async {
    setState(() => _busy = true);
    try {
      await Session.instance.signInWithGoogle();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(errorText(e))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) =>
      BButton('Google ile devam et', busy: _busy, onPressed: _go);
}

/// E-postayla giriş ve hesap açma (aynı ekranda), şifre sıfırlama.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _email = TextEditingController();
  final _pass = TextEditingController();
  int _mode = 0; // 0 giriş, 1 hesap aç
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _email.addListener(
      () => setState(() {}),
    ); // yazım önerisi yazdıkça güncellenir
  }

  Future<void> _go() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Session.instance.signIn(
        _email.text,
        _pass.text,
        create: _mode == 1,
      );
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reset() async {
    if (_email.text.trim().isEmpty) {
      setState(() => _error = 'Önce e-postanı yaz.');
      return;
    }
    try {
      await Session.instance.resetPassword(_email.text);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Şifre sıfırlama bağlantısı e-postana gönderildi.'),
          ),
        );
      }
    } catch (e) {
      setState(() => _error = errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: AppScreen(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                RoundButton(
                  'back',
                  label: 'Geri',
                  onTap: () => Navigator.pop(context),
                ),
                const Spacer(),
                const StepDots(1),
              ],
            ),
            const SizedBox(height: 22),
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                children: [
                  Lead(
                    _mode == 0 ? 'E-postayla giriş' : 'Hesap aç',
                    _mode == 0
                        ? 'İlk kez geliyorsan Hesap aç\'ı seç.'
                        : 'Üniversite e-postanı kullanman önerilir.',
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Sunucu: ${Session.instance.serverName}',
                    style: t(12.5, w: FontWeight.w700, c: C.muted),
                  ),
                  const SizedBox(height: 18),
                  Seg(
                    items: const ['Giriş yap', 'Hesap aç'],
                    selected: _mode,
                    onChanged: (i) => setState(() => _mode = i),
                  ),
                  const SizedBox(height: 18),
                  AppField(
                    label: 'E-posta',
                    controller: _email,
                    icon: 'mail',
                    keyboard: TextInputType.emailAddress,
                    autofill: const [AutofillHints.email],
                  ),
                  if (emailSuggestion(_email.text) case final fix?)
                    Padding(
                      padding: const EdgeInsets.only(top: 8, left: 4),
                      child: GestureDetector(
                        onTap: () => _email.text = fix,
                        child: Text.rich(
                          TextSpan(
                            style: t(13.5, w: FontWeight.w600, c: C.muted),
                            children: [
                              TextSpan(
                                text: fix,
                                style: t(13.5, w: FontWeight.w800, c: C.brandD),
                              ),
                              const TextSpan(text: ' mi demek istedin?'),
                            ],
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: 14),
                  AppField(
                    label: 'Şifre',
                    controller: _pass,
                    icon: 'lock',
                    obscure: true,
                    autofill: const [AutofillHints.password],
                    onSubmitted: (_) => _go(),
                  ),
                  if (_mode == 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 12, left: 4),
                      child: Wrap(
                        children: [
                          Text(
                            'Şifreni mi unuttun? ',
                            style: t(13.5, w: FontWeight.w600, c: C.muted),
                          ),
                          GestureDetector(
                            onTap: _reset,
                            child: Text(
                              'Sıfırla',
                              style: t(13.5, w: FontWeight.w800, c: C.brandD),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 14, left: 4),
                      child: Text(
                        _error!,
                        style: t(14, w: FontWeight.w700, c: C.bad),
                      ),
                    ),
                ],
              ),
            ),
            SizedBox(
              width: double.infinity,
              child: BButton(
                _mode == 0 ? 'Giriş yap' : 'Hesap aç',
                trailing: 'arrow',
                busy: _busy,
                onPressed: _go,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Sunucu seçimi (deneme): gerçek proje ya da aynı WiFi'deki Mac'te çalışan emulator.
Future<void> showServerSheet(BuildContext context) async {
  final s = Session.instance;
  var emu = s.emulator;
  final host = TextEditingController(text: s.host);
  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(38)),
    ),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => Padding(
        padding: EdgeInsets.fromLTRB(
          22,
          18,
          22,
          22 + MediaQuery.of(ctx).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Sunucu', style: t(22, w: FontWeight.w800, ls: -.025)),
            const SizedBox(height: 4),
            Text(
              'Şu an: ${s.serverName}. Değişiklik uygulama yeniden açılınca geçerli olur.',
              style: t(13.5, c: C.muted),
            ),
            const SizedBox(height: 14),
            Seg(
              items: const ['Gerçek proje', 'Emulator (Mac)'],
              selected: emu ? 1 : 0,
              onChanged: (i) => set(() => emu = i == 1),
            ),
            if (emu) ...[
              const SizedBox(height: 14),
              AppField(
                label: 'Mac\'in adresi (aynı WiFi)',
                controller: host,
                keyboard: TextInputType.url,
              ),
            ],
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: BButton(
                'Kaydet',
                onPressed: () async {
                  await s.saveServer(emulator: emu, host: host.text);
                  if (!ctx.mounted) return;
                  // Firebase bir kez başlatılır: yeni sunucu uygulama yeniden açılınca geçerli olur.
                  await showDialog<void>(
                    context: ctx,
                    barrierDismissible: false,
                    builder: (d) => AlertDialog(
                      title: const Text('Uygulama kapanacak'),
                      content: Text(
                        'Yeni sunucu: ${emu ? 'emulator (${host.text.trim()})' : 'burda-yoklama'}. '
                        'Uygulama şimdi kapanacak; yeniden açınca bu sunucuya bağlanır.',
                      ),
                      actions: [
                        FilledButton(
                          onPressed: () => exit(0),
                          child: const Text('Tamam'),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
