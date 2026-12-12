import 'package:flutter/material.dart';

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
  Session.instance.start();
  runApp(const BurdaApp());
}

class BurdaApp extends StatelessWidget {
  const BurdaApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'burda',
    debugShowCheckedModeBanner: false,
    theme: burdaTheme(),
    themeMode: ThemeMode.light, // tasarım açık temalı
    home: const Gate(),
  );
}

/// Hangi ekranın açılacağını oturumun aşaması belirler.
class Gate extends StatelessWidget {
  const Gate({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Session.instance,
    builder: (context, _) => AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      child: switch (Session.instance.stage) {
        Stage.loading => const Scaffold(
          key: ValueKey('loading'),
          body: AppScreen(child: Center(child: Logo(size: 56))),
        ),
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
