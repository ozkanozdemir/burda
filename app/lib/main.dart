import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'screens/home.dart';
import 'screens/onboarding.dart';
import 'screens/welcome.dart';
import 'session.dart';
import 'ui/theme.dart';
import 'ui/widgets.dart';

// burda uygulaması (PROJE.md §3.3, design/index.html "Öğrenci uygulaması"). Tek uygulama: hesabın rolleri
// hangi işlerin görüneceğini belirler. Öğrenci yoklama verir; öğretmen web panelindekileri görür ve dersi cihaza yükler.

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Ekranlar dik kullanıma göre çizildi: kapıda, ayakta, tek elle.
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  Session.instance.start();
  runApp(const BurdaApp());
}

final _nav = GlobalKey<NavigatorState>();

class BurdaApp extends StatelessWidget {
  const BurdaApp({super.key, this.home = const Gate()});

  /// Testler tek bir ekranı da bu kabukla açar.
  final Widget home;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'burda',
    debugShowCheckedModeBanner: false,
    navigatorKey: _nav,
    theme: burdaTheme(),
    themeMode: ThemeMode.light, // tasarım açık temalı
    locale: const Locale('tr', 'TR'),
    supportedLocales: const [Locale('tr', 'TR')],
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.dark,
        systemNavigationBarContrastEnforced: false,
      ),
      child: child!,
    ),
    home: home,
  );
}

/// Hangi ekranın açılacağını oturumun aşaması belirler.
class Gate extends StatefulWidget {
  const Gate({super.key});
  @override
  State<Gate> createState() => _GateState();
}

class _GateState extends State<Gate> {
  Stage? _last;

  @override
  void initState() {
    super.initState();
    _last = Session.instance.stage;
    Session.instance.addListener(_changed);
  }

  @override
  void dispose() {
    Session.instance.removeListener(_changed);
    super.dispose();
  }

  // Oturum kapanınca ya da eşleşme düşünce üstte açık kalan sayfalar da kapanır; altta değişen ekran görünür.
  void _changed() {
    final s = Session.instance.stage;
    if (s != _last && (_last == Stage.home || _last == Stage.welcome)) {
      _nav.currentState?.popUntil((r) => r.isFirst);
    }
    _last = s;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Session.instance,
    builder: (context, _) => AnimatedSwitcher(
      duration: dur(context, 300),
      child: switch (Session.instance.stage) {
        Stage.loading => const _Splash(key: ValueKey('loading')),
        Stage.welcome => const WelcomeScreen(key: ValueKey('welcome')),
        Stage.consent => const ConsentScreen(key: ValueKey('consent')),
        Stage.studentNo => const StudentNoScreen(key: ValueKey('no')),
        Stage.pair => const PairScreen(key: ValueKey('pair')),
        Stage.home => HomeShell(
          key: ValueKey('home-${Session.instance.staff}'),
        ),
      },
    ),
  );
}

/// Açılış: yerel açılış ekranıyla aynı düz zemin, ortada ad. Uzarsa altında ne beklendiği yazar.
class _Splash extends StatelessWidget {
  const _Splash({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFD9E6FF),
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Logo(size: 56),
          const SizedBox(height: 14),
          // 2 sn'den uzun sürerse görünür.
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 2600),
            curve: const Interval(.8, 1),
            builder: (_, v, child) => Opacity(opacity: v, child: child),
            child: Text('Hazırlanıyor…', style: T.body.on(C.ink2)),
          ),
        ],
      ),
    ),
  );
}
