import 'package:burda/screens/home.dart';
import 'package:burda/screens/onboarding.dart';
import 'package:burda/screens/student_today.dart';
import 'package:burda/screens/welcome.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ekran.dart';

void main() {
  loadFonts();

  group('ilk açılış', () {
    screen('01-karsilama', () => const WelcomeScreen());
    screen('02-giris', () => const LoginScreen());
    screen('03-aydinlatma', () => const ConsentScreen());
    screen('04-numara', () => const StudentNoScreen());
    screen(
      '05-eslestir',
      () => const PairScreen(),
      world: () => setUpWorld(paired: false),
    );
  });

  group('öğrenci bugün', () {
    screen('10-bugun-acik', () => const HomeShell());
    screen(
      '11-bugun-cihaz-bekleniyor',
      () => const HomeShell(),
      world: () => setUpWorld(lesson: Lesson.waiting),
    );
    screen(
      '12-bugun-alindi',
      () => const HomeShell(),
      world: () => setUpWorld(taken: true),
    );
    screen(
      '13-bugun-makbuz-telefonda',
      () => const HomeShell(),
      world: () => setUpWorld(pending: 1),
    );
    screen(
      '14-bugun-sirada',
      () => const HomeShell(),
      world: () => setUpWorld(lesson: Lesson.soon),
    );
    screen(
      '15-bugun-bos',
      () => const HomeShell(),
      world: () => setUpWorld(lesson: Lesson.none),
    );
    screen(
      '16-bugun-hata',
      () => const HomeShell(),
      world: () => setUpWorld(offline: true),
    );
    screen(
      '17-cihaz-sec',
      () => const HomeShell(),
      act: (t, c) async => pickNetwork(c).ignore(),
    );
  });
}
