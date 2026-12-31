import 'dart:convert';

import 'package:burda/backend.dart' as backend;
import 'package:burda/device.dart';
import 'package:burda/screens/home.dart';
import 'package:burda/session.dart';
import 'package:burda/student/notices.dart';
import 'package:burda/ui/widgets.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ekran.dart';

// Bugün ekranının seyrek hâlleri: geç, düzeltilmiş kayıt, reddedilen makbuz, çakışan dersler, biten gün.

void main() {
  loadFonts();

  DocumentReference<Map<String, dynamic>> ev(World w, String id) =>
      w.inst.collection('events').doc(id);
  Future<void> att(World w, String id, Map<String, dynamic> a) => ev(w, id)
      .collection('attendance')
      .doc(me)
      .set({
        'instId': 'dpu',
        'studentId': me,
        'source': 'app',
        'listed': true,
        ...a,
      })
      // Sahte veritabanı yeni belgeyi grup sorgusuna haber vermez.
      .then((_) => NoticeCenter.instance.retry());

  screen(
    '18a-gec',
    () => const HomeShell(),
    world: () async {
      final w = await setUpWorld();
      await att(w, 'bugun-1', {'deviceTime': ts(liveStart + 22 * min)});
      return w;
    },
  );
  screen(
    '18b-gelmedi-yapildi',
    () => const HomeShell(),
    world: () async {
      final w = await setUpWorld();
      await att(w, 'bugun-1', {
        'deviceTime': ts(liveStart),
        'status': 'absent',
        'reason': 'Derste değildi',
        'editedAt': ts(now),
      });
      return w;
    },
  );
  screen(
    '18c-reddedildi',
    () => const HomeShell(),
    world: () async {
      final w = await setUpWorld();
      Session.instance.rejected = {
        'bm311-h6': {
          'nonce': 'x',
          'eventId': 'bm311-h6',
          'reason': 'expired',
          'deviceTime': liveStart - 3 * day,
        },
      };
      return w;
    },
  );
  screen(
    '18d-iki-ders-acik',
    () => const HomeShell(),
    world: () async {
      final w = await setUpWorld();
      await ev(w, 'bugun-2').update({
        'startAt': ts(now + 4 * min),
        'endAt': ts(now + 100 * min),
        'deviceIds': ['burda-012'],
      });
      return w;
    },
  );
  screen(
    '18e-gun-bitti',
    () => const HomeShell(),
    world: () async {
      final w = await setUpWorld(taken: true);
      for (final (i, id) in ['bugun-1', 'bugun-2'].indexed) {
        await ev(w, id).update({
          'startAt': ts(now - (110 - i) * min),
          'endAt': ts(now - (10 - i) * min),
          'status': 'closed',
          'deviceIds': ['burda-007'],
        });
      }
      return w;
    },
  );
  screen(
    '18f-internet-yok-cihaz-belirsiz',
    () => const HomeShell(),
    world: () => setUpWorld(lesson: Lesson.waiting, offline: true),
  );
  screen(
    '18g-hicbir-sey-yok',
    () => const HomeShell(),
    world: () => setUpWorld(empty: true, offline: true),
  );
  screen(
    '18h-yoklama-bildirildi',
    () => const HomeShell(),
    world: () async {
      final w = await setUpWorld(lesson: Lesson.waiting);
      await ev(w, 'bugun-1').collection('requests').doc(me).set({
        'reason': 'cannot-connect',
        'status': 'open',
        'createdAt': ts(now - 2 * min),
      });
      return w;
    },
  );

  /// Günün iki dersi bitti: biri alındı, birinin makbuzu telefonda; üçüncüsü iptal.
  Future<World> doneOneWaiting() async {
    final w = await setUpWorld(pending: 1);
    await ev(w, 'bugun-1').update({
      'startAt': ts(now - 110 * min),
      'endAt': ts(now - 10 * min),
      'status': 'closed',
      'deviceIds': ['burda-007'],
    });
    await ev(w, 'bugun-2').update({'status': 'cancelled'});
    return w;
  }

  /// Sunucu makbuzu aldı, kaydı Firestore'dan henüz gelmedi.
  Future<World> sent() async {
    final w = await setUpWorld(pending: 1);
    await Session.instance.flush();
    return w;
  }

  /// Telefonda bugünün derslerinden olmayan bir makbuz var.
  Future<World> stray({bool offline = false, bool empty = false}) async {
    final w = await setUpWorld(offline: offline, empty: empty);
    await Receipts.add({
      'eventId': 'listede-olmayan',
      'nonce': 'x',
      'deviceTime': now - 20 * hour,
    });
    return w;
  }

  /// Öğretmen bir gün önce mazeretli işledi.
  Future<World> excused() async {
    final w = await setUpWorld();
    await att(w, 'bugun-1', {
      'source': 'manual',
      'status': 'excused',
      'editedAt': ts(now - day),
    });
    return w;
  }

  screen('18i-gun-bitti-yolda', () => const HomeShell(), world: doneOneWaiting);
  screen('18j-gonderildi', () => const HomeShell(), world: sent);
  screen(
    '18k-baska-makbuz',
    () => const HomeShell(),
    world: () => stray(offline: true),
  );
  screen(
    '18l-baska-makbuz-ders-yok',
    () => const HomeShell(),
    world: () => stray(offline: true, empty: true),
  );

  /// Öğretmen makbuz panele varmadan elle "Gelmedi" işledi.
  Future<World> absentByHand({int pending = 1}) async {
    final w = await setUpWorld(pending: pending);
    await att(w, 'bugun-1', {
      'source': 'manual',
      'status': 'absent',
      'editedAt': ts(now),
    });
    return w;
  }

  /// Makbuzla gelen kaydı öğretmen Geç yaptı.
  Future<World> madeLate() async {
    final w = await setUpWorld();
    await att(w, 'bugun-1', {
      'deviceTime': ts(liveStart),
      'status': 'late',
      'editedAt': ts(now),
    });
    return w;
  }

  screen('18m-elle-mazeretli', () => const HomeShell(), world: excused);
  screen(
    '18n-makbuz-varken-gelmedi',
    () => const HomeShell(),
    world: absentByHand,
  );
  screen('18o-elle-gec', () => const HomeShell(), world: madeLate);

  // ---------- davranış ----------

  Future<void> start(WidgetTester t, Future<void> Function() world) async {
    t.view.physicalSize = const Size(780, 2800);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.runAsync(world);
    await t.pumpWidget(const MaterialApp(home: HomeShell()));
    await settle(t);
  }

  Future<void> end(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    tearDownWorld();
    await t.pump(const Duration(seconds: 15));
  }

  /// Telefonun titreşimleri.
  List<Object?> haptics(WidgetTester t) {
    final out = <Object?>[];
    final m = t.binding.defaultBinaryMessenger;
    m.setMockMethodCallHandler(SystemChannels.platform, (c) async {
      if (c.method == 'HapticFeedback.vibrate') out.add(c.arguments);
      return null;
    });
    addTearDown(
      () => m.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    return out;
  }

  Finder checkin() => find.bySemanticsLabel('burda! Yoklama ver');
  String until(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms + 48 * hour);
    return 'Son gönderim: ${dayLabel(d)} ${hm(ms + 48 * hour)}.';
  }

  testWidgets('bekleyen makbuz: kart ne yapılacağını ve süreyi söyler', (
    t,
  ) async {
    await start(t, () => setUpWorld(pending: 1));
    expect(find.text('Makbuzun telefonda'), findsOneWidget);
    expect(find.textContaining('kendiliğinden'), findsNothing);
    expect(find.textContaining(until(liveStart - 2 * min)), findsOneWidget);
    expect(find.textContaining('1 makbuzun'), findsNothing); // kartta zaten var
    await end(t);
  });

  testWidgets('makbuz arka planda gidince kart düğmeye dönmez', (t) async {
    final buzz = haptics(t);
    await start(t, () => setUpWorld(pending: 1));
    await t.runAsync(Session.instance.flush);
    await settle(t);
    expect(Session.instance.pending, 0);
    expect(checkin(), findsNothing);
    expect(find.text('Kaydın gönderildi'), findsOneWidget);
    expect(find.textContaining('henüz düşmedi'), findsNothing);
    expect(buzz, isEmpty);
    await end(t);
  });

  testWidgets('gün özeti yoldaki kaydı burdaydın saymaz', (t) async {
    await start(t, doneOneWaiting);
    expect(find.text('1'), findsOneWidget);
    expect(find.text(' / 1'), findsOneWidget);
    expect(find.text('Hepsinde burdaydın'), findsNothing);
    // Ders bitse de ne yapılacağı ve son an yazılı kalır.
    expect(find.textContaining('1 makbuzun telefonda.'), findsOneWidget);
    expect(find.textContaining('Son gönderim'), findsOneWidget);
    await end(t);
  });

  testWidgets('bugünün dersine ait olmayan makbuz da görünür', (t) async {
    await start(t, () => stray(offline: true));
    expect(find.textContaining('1 makbuzun telefonda.'), findsOneWidget);
    expect(find.textContaining(until(now - 20 * hour)), findsOneWidget);
    await end(t);
    await start(t, () => stray(offline: true, empty: true));
    expect(find.text('Derslerin yüklenemedi'), findsOneWidget);
    expect(find.textContaining('1 makbuzun telefonda.'), findsOneWidget);
    await end(t);
  });

  testWidgets('makbuzsuz Gelmedi, telefondaki makbuzu gizlemez', (t) async {
    final buzz = haptics(t);
    await start(t, absentByHand);
    expect(find.text('Makbuzun telefonda'), findsOneWidget);
    expect(checkin(), findsNothing);
    await t.runAsync(Session.instance.flush);
    await settle(t);
    expect(find.text('Kaydın gönderildi'), findsOneWidget);
    expect(checkin(), findsNothing);
    expect(buzz, isEmpty);
    await end(t);
  });

  testWidgets('makbuzsuz Gelmedi varken makbuz reddedilirse söylenir', (
    t,
  ) async {
    final buzz = haptics(t);
    await start(t, () async {
      final w = await absentByHand();
      w.submit = backend.SubmitResult(reason: 'device');
    });
    await t.runAsync(Session.instance.flush);
    await settle(t);
    expect(find.text('Yoklaman kaydedilmedi'), findsOneWidget);
    expect(checkin(), findsOneWidget);
    expect(buzz, isEmpty, reason: '"yoklama açıldı" titreşimi olmamalı');
    await end(t);
  });

  testWidgets('sonraki makbuz geçtiyse eski ret gösterilmez', (t) async {
    await start(t, () async {
      await setUpWorld(pending: 1);
      await Receipts.settle({
        'eventId': 'bugun-1',
        'nonce': 'ilk',
        'deviceTime': liveStart,
      }, reason: 'device');
      await Session.instance.flush();
    });
    expect(Session.instance.rejected, isNotEmpty);
    expect(find.text('Kaydın gönderildi'), findsOneWidget);
    expect(find.text('Yoklaman kaydedilmedi'), findsNothing);
    await end(t);
  });

  testWidgets('öğretmenin Geç yaptığı kayıtta saat ilk kayıttır', (t) async {
    await start(t, madeLate);
    expect(find.text('Geç'), findsOneWidget);
    expect(find.text('İlk kaydın'), findsOneWidget);
    expect(find.textContaining('Öğretmenin işaretledi'), findsOneWidget);
    expect(find.textContaining('Geç sayılma'), findsNothing);
    await end(t);
  });

  testWidgets('süresi dolan makbuz ötekinin son gününü göstermez', (t) async {
    Future<void> add(String id, int ago) => Receipts.add({
      'eventId': id,
      'nonce': id,
      'deviceTime': now - ago * hour,
    });
    await start(t, () async {
      await setUpWorld(offline: true);
      await add('eski', 50);
      await add('yeni', 10);
    });
    expect(find.textContaining('2 makbuzun telefonda.'), findsOneWidget);
    expect(find.textContaining(until(now - 10 * hour)), findsOneWidget);
    await end(t);
    await start(t, () async {
      await setUpWorld(offline: true);
      await add('eski', 50);
    });
    expect(find.textContaining('Son gönderim anı geçti'), findsOneWidget);
    await end(t);
  });

  testWidgets('internet gelince uyarı kendiliğinden kalkar', (t) async {
    late World w;
    await start(
      t,
      () async => w = await setUpWorld(lesson: Lesson.waiting, offline: true),
    );
    expect(find.text('İnternet yok'), findsOneWidget);
    w.todayError = null;
    await t.pump(const Duration(seconds: 30));
    await settle(t);
    expect(find.text('İnternet yok'), findsNothing);
    expect(find.text('Yoklama henüz açılmadı'), findsOneWidget);
    await end(t);
  });

  testWidgets('sunucu hatası internet yok diye yazılmaz', (t) async {
    await start(t, () async {
      final w = await setUpWorld();
      w.todayError = backend.CallError('INTERNAL: hata', retry: true);
    });
    expect(checkin(), findsOneWidget);
    expect(find.textContaining('İnternet yok'), findsNothing);
    await end(t);
  });

  testWidgets('selam, öğrenci belgesindeki ada döner', (t) async {
    late World w;
    await start(t, () async => w = await setUpWorld());
    expect(find.textContaining(', Elif'), findsOneWidget);
    await t.runAsync(
      () =>
          w.inst.collection('students').doc(me).update({'name': 'Zehra Demir'}),
    );
    await settle(t);
    expect(find.textContaining(', Zehra'), findsOneWidget);
    await end(t);
    Session.instance.studentName = null;
  });

  /// Telefonda saklanan `today` listesi; [at] anında alınmış, cihazı henüz yüklenmemiş.
  Future<void> cached(World w, int at) async =>
      (await SharedPreferences.getInstance()).setString(
        'today.u-elif',
        jsonEncode({
          'at': at,
          'attend': [
            for (final l in w.attend) {...l, 'devices': []},
          ],
        }),
      );

  testWidgets('dünün telefondaki listesi bugün çizilmez', (t) async {
    late World w;
    await start(t, () async {
      w = await setUpWorld(empty: true);
      w.attend = [
        {
          'id': 'dunku',
          'title': 'Dünkü ders',
          'courseId': 'bm305',
          'roomId': 'B204',
          'kind': 'weekly',
          'startAt': now - 26 * hour,
          'endAt': now - 24 * hour,
          'openAt': now - 26 * hour,
          'devices': [],
        },
      ];
      await cached(w, now - day);
      w.todayError = backend.CallError('ağ: yok', retry: true);
    });
    expect(find.text('Dünkü ders'), findsNothing);
    expect(find.text('Bugün dersin yok'), findsNothing);
    expect(find.text('Derslerin yüklenemedi'), findsOneWidget);
    await end(t);
  });

  testWidgets('today listesinde ders kodu alandan, eski kopyada kimlikten', (
    t,
  ) async {
    await start(t, () async {
      final w = await setUpWorld(empty: true, offline: true);
      Map<String, dynamic> lesson(String id, int start) => {
        'id': id,
        'title': 'Türk Dili · bugün',
        'courseId': 'tur-101-2027-bahar',
        'roomId': 'B204',
        'kind': 'weekly',
        'startAt': start,
        'endAt': start + 50 * min,
        'openAt': start - 10 * min,
        'devices': [],
      };
      w.attend = [
        {...lesson('yeni', liveStart), 'code': 'TÜR 101'},
        lesson('eski', liveStart + min),
      ];
      await cached(w, now);
    });
    expect(find.textContaining('TÜR 101 · B204'), findsOneWidget);
    expect(find.textContaining('TUR-101 · B204'), findsOneWidget);
    await end(t);
  });

  testWidgets('zaten açık olan ders açılışta titretmez', (t) async {
    final buzz = haptics(t);
    await start(t, () async {
      // Telefondaki liste, ders cihaza yüklenmeden önce alınmış.
      await cached(await setUpWorld(), now);
      NoticeCenter.instance.retry();
    });
    expect(checkin(), findsOneWidget);
    expect(buzz, isEmpty);
    await end(t);
  });

  testWidgets('öğretmenin işlediği kayıtta düzeltme anı geliş saati değildir', (
    t,
  ) async {
    await start(t, excused);
    expect(find.text('Mazeretli'), findsOneWidget);
    expect(find.text(hm(now - day)), findsNothing);
    final d = DateTime.fromMillisecondsSinceEpoch(now - day);
    expect(
      find.text('Öğretmenin işaretledi · ${dayMonth(d)} ${hm(now - day)}.'),
      findsOneWidget,
    );
    await end(t);
  });

  testWidgets('elle Gelmedi sonrası gelen makbuz öğretmenin işareti değildir', (
    t,
  ) async {
    await start(t, () async {
      final w = await setUpWorld();
      await att(w, 'bugun-1', {
        'deviceTime': ts(liveStart),
        'status': null,
        'reason': 'Diğer',
        'editedAt': ts(now),
      });
    });
    expect(find.textContaining('Kaydın panelde'), findsOneWidget);
    expect(find.textContaining('Öğretmenin işaretledi'), findsNothing);
    await end(t);
  });

  testWidgets('öğretmen cihaza yükleyince düğme kendiliğinden açılır', (
    t,
  ) async {
    late World w;
    await t.runAsync(() async {
      w = await setUpWorld(lesson: Lesson.waiting);
    });
    await t.pumpWidget(MaterialApp(home: const HomeShell()));
    await settle(t);
    expect(find.text('Öğretmen bekleniyor'), findsOneWidget);
    await t.runAsync(
      () => ev(w, 'bugun-1').update({
        'deviceIds': ['burda-007'],
      }),
    );
    await settle(t);
    expect(find.text('Öğretmen bekleniyor'), findsNothing);
    expect(find.bySemanticsLabel('burda! Yoklama ver'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    tearDownWorld();
    await t.pump(const Duration(seconds: 15));
  });

  testWidgets('reddedilen makbuz görülünce bir daha gösterilmez', (t) async {
    await t.runAsync(() async {
      await setUpWorld();
      await Receipts.settle({
        'eventId': 'bm311-h6',
        'nonce': 'eski-makbuz',
        'deviceTime': now - 3 * day,
      }, reason: 'expired');
      await Session.instance.refreshPending();
    });
    expect(Session.instance.rejected.keys, ['bm311-h6']);
    await t.runAsync(() => Session.instance.dismissRejected('bm311-h6'));
    expect(Session.instance.rejected, isEmpty);
    tearDownWorld();
    await t.pump(const Duration(seconds: 15));
  });

  test('kalan süre', () {
    expect(leftText(1), '1 dk');
    expect(leftText(8 * min), '8 dk');
    expect(leftText(60 * min), '1 sa');
    expect(leftText(95 * min), '1 sa 35 dk');
  });
}
