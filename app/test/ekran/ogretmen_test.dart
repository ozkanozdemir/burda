import 'package:burda/screens/home.dart';
import 'package:burda/staff/courses.dart';
import 'package:burda/staff/event.dart';
import 'package:burda/staff/lists.dart';
import 'package:burda/staff/today.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ekran.dart';

void main() {
  loadFonts();

  Future<World> staff() => setUpWorld(staff: true);

  group('öğretmen', () {
    screen('40-ogretmen-bugun', () => const HomeShell(), world: staff);
    screen(
      '41-ogretmen-bugun-uzun',
      () => const HomeShell(),
      world: staff,
      tall: 1900,
    );
    screen(
      '42-ogretmen-yuklenmemis',
      () => const HomeShell(),
      world: () => setUpWorld(staff: true, lesson: Lesson.waiting),
      tall: 1200,
    );
    screen(
      '43-ogretmen-bos',
      () => const HomeShell(),
      world: () => setUpWorld(staff: true, lesson: Lesson.none),
    );
    screen(
      '44-cihaz-sec',
      () => const HomeShell(),
      world: staff,
      act: (t, c) async =>
          pickDevice(c, loaded: ['burda-007'], last: 7).ignore(),
    );
    screen(
      '45-yoklama-listesi',
      () => const EventScreen(eventId: 'bugun-1'),
      world: staff,
      tall: 1500,
    );
    screen(
      '46-duzelt',
      () => const EventScreen(eventId: 'bugun-1'),
      world: staff,
      act: (t, _) async {
        // Aynı ad istek kartında da var; listedeki satır aranır.
        final row = find.descendant(
          of: find.byType(PersonRow),
          matching: find.text('Onur Işık'),
        );
        await t.scrollUntilVisible(
          row,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await Scrollable.ensureVisible(t.element(row), alignment: .5);
        await settle(t);
        await t.tap(row);
      },
    );
    screen(
      '47-dersler',
      () => const HomeShell(),
      world: staff,
      act: tab('Dersler'),
    );
    screen(
      '48-ders',
      () => CourseScreen(
        course: const {
          'id': 'bm305',
          'code': 'BM305',
          'name': 'Nesnelerin İnterneti',
          'roomId': 'B204',
          'instructorUids': ['u-murat'],
          'schedule': [
            {'day': 2, 'start': '10:00', 'end': '12:40'},
          ],
        },
      ),
      world: staff,
      tall: 1700,
    );
    screen(
      '49-profil',
      () => const HomeShell(),
      world: staff,
      act: tab('Profil'),
    );
    screen(
      '50-ogretmen-ogrenci',
      () => const HomeShell(),
      world: () => setUpWorld(staff: true, alsoStudent: true),
      tall: 2300,
    );
  });
}
