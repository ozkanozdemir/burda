import 'package:burda/backend.dart' as backend;
import 'package:burda/device.dart' show Receipts;
import 'package:burda/screens/home.dart';
import 'package:burda/session.dart';
import 'package:burda/student/courses.dart';
import 'package:burda/student/data.dart';
import 'package:burda/student/notices.dart';
import 'package:burda/student/notices_screen.dart';
import 'package:burda/student/phones.dart';
import 'package:burda/student/request.dart';
import 'package:burda/student/tally.dart';
import 'package:burda/ui/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ekran.dart';

// Derslerim, Ders, Devamım ve Bildirimler'in dolu olmayan ve ayrıksı hâlleri.

final _c = NoticeCenter.instance;

/// Veri henüz gelmemiş ([error] yoksa) ya da gelememiş gibi çizer.
Future<void> _noData(WidgetTester t, {Object? error}) async {
  _c
    ..data = null
    ..error = error;
  // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
  _c.notifyListeners();
  await t.pump();
}

final _offline = backend.CallError('ağ: yok', retry: true);

/// Haftada iki saati olan, telafili, iptalli ve yoklaması alınmamış oturumlu ders (bm311).
Future<World> _busy() async {
  final w = await setUpWorld(lesson: Lesson.none);
  await w.inst.collection('courses').doc('bm311').update({
    'schedule': [
      {'day': 5, 'start': '13:00', 'end': '14:40', 'roomId': 'Lab-3'},
      {'day': 2, 'start': '09:00', 'end': '10:40', 'roomId': 'A201'},
    ],
  });
  final events = w.inst.collection('events');
  await events.doc('bm311-h1').collection('attendance').doc(me).delete();
  await events.doc('bm311-h1').update({'untaken': true, 'deviceIds': []});
  await events.doc('bm311-h2').collection('attendance').doc(me).delete();
  final next = (await events.doc('telafi').get()).data()!;
  await events.doc('yarin').set({
    ...next,
    'kind': 'weekly',
    'startAt': ts(now + day),
    'endAt': ts(now + day + 100 * min),
  });
  await events.doc('iptal').set({
    ...next,
    'kind': 'weekly',
    'status': 'cancelled',
    'cancelReason': 'Bölüm toplantısı',
    'startAt': ts(now + 8 * day),
    'endAt': ts(now + 8 * day + 100 * min),
  });
  // Makbuz telefonda bekliyor.
  await Receipts.add({'eventId': 'bm311-h2', 'nonce': 'n', 'deviceTime': now});
  _c.retry(); // sahte veritabanı silinen kaydı açık aboneliğe bildirmez
  return w;
}

/// Sınır üç derste üç ayrı hâlde.
Future<World> _limits() async {
  final w = await setUpWorld(lesson: Lesson.none);
  final sums = w.inst.collection('students').doc(me).collection('courses');
  await sums.doc('bm305').update({'absent': 4, 'absencesLeft': 0});
  await sums.doc('bm311').update({'absent': 5, 'absencesLeft': -1});
  return w;
}

/// Dönemin ilk günü: ders var, işlenen oturum ve özet yok.
Future<World> _firstDay() async {
  final w = await setUpWorld(lesson: Lesson.soon);
  for (final c in ['bm305', 'bm311', 'mat201']) {
    await w.inst
        .collection('students')
        .doc(me)
        .collection('courses')
        .doc(c)
        .delete();
    for (var k = 1; k <= 9; k++) {
      await w.inst.collection('events').doc('$c-h$k').delete();
    }
  }
  await w.inst.collection('events').doc('bugun-0').delete();
  return w;
}

/// Ekranı açar ve yerleşmesini bekler.
Future<void> _open(
  WidgetTester t,
  Widget home, {
  Future<World> Function()? world,
}) async {
  t.view.physicalSize = const Size(390, 2400) * 2;
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  await t.runAsync(() async => (world ?? setUpWorld)());
  await t.pumpWidget(MaterialApp(home: home));
  await settle(t);
}

Future<void> _close(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  tearDownWorld();
  await t.pump(const Duration(seconds: 15));
  await settle(t, rounds: 2);
}

void main() {
  loadFonts();

  group('hâller', () {
    for (final (name, label) in [
      ('60-derslerim', 'Dersler'),
      ('61-devamim', 'Devamım'),
    ]) {
      screen(
        '$name-yukleniyor',
        () => const HomeShell(),
        act: (t, c) async {
          await tab(label)(t, c);
          await _noData(t);
        },
      );
      screen(
        '$name-hata',
        () => const HomeShell(),
        act: (t, c) async {
          await tab(label)(t, c);
          await _noData(t, error: _offline);
        },
      );
      screen(
        '$name-bos',
        () => const HomeShell(),
        world: () => setUpWorld(empty: true),
        act: tab(label),
      );
    }
    screen(
      '60-derslerim-telafi',
      () => const HomeShell(),
      world: _busy,
      act: tab('Dersler'),
    );
    screen(
      '61-devamim-sinir',
      () => const HomeShell(),
      world: _limits,
      act: tab('Devamım'),
      tall: 1200,
    );
    screen(
      '61-devamim-ilk-gun',
      () => const HomeShell(),
      world: _firstDay,
      act: tab('Devamım'),
    );
    const course = MyCourseScreen(courseId: 'bm311');
    screen('62-ders-yukleniyor', () => course, act: (t, _) => _noData(t));
    screen(
      '62-ders-hata',
      () => course,
      act: (t, _) => _noData(t, error: _offline),
    );
    screen('62-ders-telafi', () => course, world: _busy, tall: 1300);
    screen(
      '62-ders-sinir',
      () => const MyCourseScreen(courseId: 'mat201'),
      tall: 1300,
    );
    screen(
      '62-ders-ilk-gun',
      () => const MyCourseScreen(courseId: 'bm305'),
      world: _firstDay,
    );
    screen('62-ders-biraktin', () => const MyCourseScreen(courseId: 'bm307'));
    screen(
      '63-bildirim-yukleniyor',
      () => const NoticesScreen(),
      act: (t, _) => _noData(t),
    );
    screen(
      '63-bildirim-hata',
      () => const NoticesScreen(),
      act: (t, _) => _noData(t, error: _offline),
    );
    screen(
      '63-bildirim-bos',
      () => const NoticesScreen(),
      world: () async {
        final w = await setUpWorld(empty: true);
        await w.inst.collection('students').doc(me).set({'no': '2023123045'});
        return w;
      },
    );
  });

  group('davranış', () {
    testWidgets('mazeretli ders iki ekranda da hesap dışı', (t) async {
      await _open(t, const MyCourseScreen(courseId: 'bm305'));
      expect(find.text('7 / 8 ders'), findsOneWidget);
      final d = _c.data!;
      final sum = d.tally(d.eventsOf('bm305'), const {});
      expect((sum.came, sum.counted), (7, 8));
      await _close(t);
    });

    testWidgets('Gelmedi haftasına dokununca o hafta bildirilir', (t) async {
      await _open(t, const MyCourseScreen(courseId: 'bm305'));
      await t.tap(find.text('Kaydın yok'));
      await settle(t);
      final r = t.widget<RequestScreen>(find.byType(RequestScreen));
      expect((r.event['id'], r.initial), ('bm305-h6', 'wrong-record'));
      await _close(t);
    });

    testWidgets('Gelmedi yapıldıktan sonra makbuzu gelen kayıt elle değildir', (
      t,
    ) async {
      await _open(
        t,
        const MyCourseScreen(courseId: 'bm305'),
        world: () async {
          final w = await setUpWorld();
          await w.inst.collection('events/bm305-h6/attendance').doc(me).set({
            'instId': 'dpu',
            'studentId': me,
            'source': 'app',
            'listed': true,
            'deviceTime': ts(liveStart - 42 * day - 4 * min),
            'status': null,
            'reason': 'Telefonu yanında değildi',
            'editedAt': ts(liveStart - 42 * day),
          });
          _c.retry(); // sahte veritabanı yeni kaydı açık aboneliğe bildirmez
          return w;
        },
      );
      expect(find.text('Kaydın yok'), findsNothing);
      expect(find.text('Elle · telefonun yanında değildi'), findsNothing);
      expect(find.text('Kayıt ${hm(liveStart - 4 * min)}'), findsOneWidget);
      await _close(t);
    });

    testWidgets('telefondaki makbuz Gelmedi görünmez, dokunulmaz', (t) async {
      await _open(t, const MyCourseScreen(courseId: 'bm311'), world: _busy);
      expect(find.text('Yolda'), findsOneWidget);
      // Dokuz haftanın biri iptal, biri alınmamış, biri yolda; kalan altının biri Gelmedi.
      expect(find.text('5 / 6 ders'), findsOneWidget);
      await t.tap(find.text('Yolda'));
      await settle(t);
      expect(find.byType(RequestScreen), findsNothing);
      await _close(t);
    });

    testWidgets('sunucunun aldığı makbuz da kaydı gelene kadar Gelmedi değil', (
      t,
    ) async {
      await _open(
        t,
        const MyCourseScreen(courseId: 'bm311'),
        world: () async {
          final w = await _busy();
          for (final rc in await Receipts.all()) {
            await Receipts.settle(rc, status: 'present');
          }
          return w;
        },
      );
      expect(await t.runAsync(Receipts.all), isEmpty);
      // Bugün ekranıyla aynı söz: sunucu aldıysa "Yolda" denmez.
      expect(find.text('Gönderildi'), findsOneWidget);
      expect(find.text('Sunucu kaydını aldı'), findsOneWidget);
      expect(find.text('Yolda'), findsNothing);
      expect(find.text('5 / 6 ders'), findsOneWidget);
      await _close(t);
    });

    testWidgets('Tekrar dene yeniden abone olur', (t) async {
      await _open(t, const Scaffold(body: MyCoursesScreen()));
      await _noData(t, error: _offline);
      expect(find.text('Derslerin yüklenemedi'), findsOneWidget);
      await t.tap(find.text('Tekrar dene'));
      await settle(t);
      expect(find.text('3 ders'), findsOneWidget);
      await _close(t);
    });

    testWidgets('aynı öğrenci çıkıp yeniden girince veri tazelenir', (t) async {
      late World w;
      await _open(
        t,
        const MyCourseScreen(courseId: 'bm305'),
        world: () async => w = await setUpWorld(),
      );
      expect(find.text('7 / 8 ders'), findsOneWidget);

      // signOut ve signIn'in Session'da bıraktığı hâl; Firebase Auth testte yok.
      final s = Session.instance;
      final claims = s.claims;
      s
        ..claims = const {}
        ..studentName = null;
      await t.runAsync(s.refreshPending);
      await settle(t);
      expect((_c.data, _c.student, _c.unread), (null, null, 0));

      // Oturum kapalıyken: öğretmen Gelmedi'yi düzeltti, öğrenci belgesine ad yazıldı.
      await t.runAsync(() async {
        await w.inst.collection('events/bm305-h6/attendance').doc(me).set({
          'instId': 'dpu',
          'studentId': me,
          'source': 'manual',
          'status': 'present',
          'reason': 'Diğer',
          'editedAt': ts(now),
        });
        await w.inst.collection('students').doc(me).update({
          'name': 'Elif Naz Yıldız',
        });
      });
      s.claims = claims;
      await t.runAsync(s.refreshPending);
      await settle(t);
      expect(find.text('8 / 8 ders'), findsOneWidget);
      expect(find.text('Elle işlendi'), findsOneWidget);
      expect(s.name, 'Elif Naz Yıldız');
      s.studentName = null;
      await _close(t);
    });

    testWidgets(
      'ilk kurulumda yalnızca kötü haber yenidir; liste açılınca biter',
      (t) async {
        await _open(t, const SizedBox());
        expect(_c.items.length, greaterThan(10));
        expect(_c.items.where(_c.isNew).map((n) => n.title), [
          '1 hakkın kaldı',
        ]);
        await t.pumpWidget(const MaterialApp(home: NoticesScreen()));
        await settle(t);
        expect(_c.unread, 0);
        final p = await SharedPreferences.getInstance();
        expect(p.getInt('noticesSeen.$me'), isNotNull);
        await _close(t);
      },
    );

    testWidgets('bildirim ilgili dersi ve Telefonlarımı açar', (t) async {
      await _open(
        t,
        const NoticesScreen(),
        world: () async {
          final w = await setUpWorld();
          await w.inst.collection('students').doc(me).update({
            'phones': [
              {'keyId': 'yeni', 'label': 'iPhone', 'pairedAt': ts(now - hour)},
            ],
          });
          return w;
        },
      );
      await t.tap(find.text('1 hakkın kaldı'));
      await settle(t);
      expect(
        t.widget<MyCourseScreen>(find.byType(MyCourseScreen)).courseId,
        'mat201',
      );
      await t.tap(find.bySemanticsLabel('Geri').last);
      await settle(t);
      await t.tap(find.text('Telefon eşleşti'));
      await settle(t);
      expect(find.byType(PhonesScreen), findsOneWidget);
      await _close(t);
    });

    test('hafta bütün derslerde dönemin ilk oturumundan sayılır', () {
      Map<String, dynamic> e(String course, String term, DateTime d) => {
        'courseId': course,
        'termId': term,
        'startAt': d.millisecondsSinceEpoch,
      };
      final late = e(
        'b',
        'guz',
        DateTime(2026, 9, 28, 10),
      ); // ilk haftası tatil
      final d = MyData(
        const [],
        [
          e('a', 'bahar', DateTime(2026, 2, 16, 10)), // geçen dönem
          {
            ...e('a', 'guz', DateTime(2026, 9, 14, 10)),
            'cancelReason': 'schedule', // programdan düştü
          },
          e('a', 'guz', DateTime(2026, 9, 21, 10)),
          late,
        ],
        const {},
        const {},
      );
      expect(d.events.map(d.weekOf), [1, 0, 1, 2]);
      expect(d.weekOf(late), 2);
    });

    test('hafta Pazartesi döner', () {
      int at(int d) => DateTime(2026, 9, d, 10).millisecondsSinceEpoch;
      expect(weekNo(at(30), at(23)), 2); // Çarşamba → Çarşamba
      expect(weekNo(at(28), at(27)), 2); // Pazar → Pazartesi
      expect(weekNo(at(27), at(21)), 1); // aynı hafta
      expect(relDay(DateTime(2026, 9, 28), DateTime(2026, 9, 30)), '28 Eylül');
    });
  });
}
