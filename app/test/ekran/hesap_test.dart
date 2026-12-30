import 'package:burda/screens/home.dart';
import 'package:burda/student/courses.dart';
import 'package:burda/student/notices_screen.dart';
import 'package:burda/student/phones.dart';
import 'package:burda/student/request.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ekran.dart';

void main() {
  loadFonts();

  group('öğrenci dersler ve hesap', () {
    screen('30-derslerim', () => const HomeShell(), act: tab('Dersler'));
    screen(
      '31-ders-detay',
      () => const MyCourseScreen(courseId: 'bm305'),
      tall: 1300,
    );
    screen('32-devamim', () => const HomeShell(), act: tab('Devamım'));
    screen(
      '33-profil',
      () => const HomeShell(),
      act: tab('Profil'),
      tall: 1000,
    );
    screen('34-bildirimler', () => const NoticesScreen(), tall: 1100);
    screen('35-telefonlarim', () => const PhonesScreen());
    screen(
      '36-bildir',
      () => RequestScreen(
        event: {
          'id': 'bugun-1',
          'courseId': 'bm305',
          'title': 'Nesnelerin İnterneti',
          'startAt': liveStart,
          'roomId': 'B204',
        },
      ),
    );
  });
}
