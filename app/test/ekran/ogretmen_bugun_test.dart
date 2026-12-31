import 'dart:async';
import 'dart:convert';

import 'package:burda/backend.dart' as backend;
import 'package:burda/device.dart';
import 'package:burda/screens/home.dart';
import 'package:burda/session.dart';
import 'package:burda/staff/data.dart';
import 'package:burda/staff/event.dart';
import 'package:burda/staff/parts.dart';
import 'package:burda/student/notices.dart';
import 'package:burda/ui/widgets.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ekran.dart';

// Öğretmenin Bugün ekranının seyrek hâlleri ve Cihaza yükle akışı.

void main() {
  loadFonts();
  tearDown(() => fakeLoad = null);

  Future<World> staff([Lesson lesson = Lesson.ready]) =>
      setUpWorld(staff: true, lesson: lesson);
  DocumentReference<Doc> event(World w, [String id = 'bugun-1']) =>
      w.inst.collection('events').doc(id);

  /// Cihaz ve sunucu: bilet verilir, cihaz dersi alır, onay kaydedilir. [online] false: onay sunucuya varmaz.
  Future<World> loading({
    Lesson lesson = Lesson.waiting,
    Future<LoadResult> Function(void Function(String)? onStep)? device,
    bool online = true,
    bool busy = false,
  }) async {
    final w = await staff(lesson);
    final base = backend.fakeCall!;
    backend.fakeCall = (name, data) async {
      if (name == 'deviceTicket') {
        if (busy && data['force'] != true) {
          throw backend.CallError(
            'busy',
            details: {
              'title': 'İşletim Sistemleri · 2026',
              'startAt': liveStart - hour,
              'endAt': liveStart + 40 * min,
              'open': true,
            },
          );
        }
        final ssid = 'burda-${'${data['deviceNo']}'.padLeft(3, '0')}';
        return {
          'device': {'ssid': ssid, 'psk': 'x'},
          'ticket': {'v': 1, 'deviceId': ssid},
        };
      }
      if (name == 'deviceLoaded') {
        if (!online) throw backend.CallError('ağ: yok', retry: true);
        await event(w, data['eventId'] as String).update({
          'deviceIds': [data['deviceId']],
        });
      }
      return base(name, data);
    };
    fakeLoad =
        device ??
        (onStep) async {
          onStep?.call('ağ');
          return LoadResult(
            device: {'deviceId': 'burda-007', 'issuedAt': now, 'proof': 'p'},
          );
        };
    return w;
  }

  /// Bekleyen yüklemeler hesaba bağlıdır: oturum, yetkileri telefondan okuyarak açılır.
  Future<void> signedIn() async {
    backend.fakeUser = _Murat();
    final p = await SharedPreferences.getInstance();
    await p.setString('claims.u-murat', jsonEncode(Session.instance.claims));
    await Session.instance.claimNo('0');
  }

  Future<void> pick(WidgetTester t, [String ssid = 'burda-007']) async {
    await t.tap(find.text('Cihaza yükle').first);
    await settle(t);
    await t.tap(find.text(ssid));
    await settle(t);
  }

  group('öğretmen bugün', () {
    screen(
      '60-ogretmen-sirada-hazir',
      () => const HomeShell(),
      world: () async {
        final w = await staff(Lesson.soon);
        await event(w).update({
          'deviceIds': ['burda-007'],
        });
        return w;
      },
    );
    screen(
      '61-ogretmen-sirada-yuklenmemis',
      () => const HomeShell(),
      world: () => staff(Lesson.soon),
    );
    screen(
      '62-ogretmen-iptal',
      () => const HomeShell(),
      world: () async {
        final w = await staff();
        await event(
          w,
        ).update({'status': 'cancelled', 'cancelReason': 'Öğretmen görevli'});
        return w;
      },
      act: (t, _) => t.tap(find.bySemanticsLabel(RegExp('BM305.*İptal'))),
    );
    screen(
      '63-ogretmen-gun-bitti',
      () => const HomeShell(),
      world: () async {
        final w = await staff();
        await event(w).update({'status': 'closed'});
        await event(w, 'bugun-2').delete();
        return w;
      },
      tall: 1100,
    );
    screen(
      '64-ogretmen-alinmadi',
      () => const HomeShell(),
      world: () async {
        final w = await staff(Lesson.waiting);
        await event(w).update({'status': 'closed', 'untaken': true});
        await event(w, 'bugun-2').delete();
        return w;
      },
    );
    screen(
      '65-ogretmen-kalabalik',
      () => const HomeShell(),
      world: () async {
        final w = await staff();
        await event(w).update({
          'roster': [
            for (final (sid, _) in people) sid,
            for (var i = 0; i < 180; i++) 'n-20239${10000 + i}',
          ],
        });
        return w;
      },
    );
    screen(
      '66-ogretmen-herkes-geldi',
      () => const HomeShell(),
      world: () async {
        final w = await staff();
        await event(w).update({
          'roster': [for (final (sid, _) in people.skip(1).take(8)) sid],
        });
        return w;
      },
    );
    screen(
      '67-ogretmen-elle',
      () => const HomeShell(),
      world: () async {
        final w = await staff(Lesson.waiting);
        await event(w).collection('attendance').doc('n-2023123011').set({
          'source': 'manual',
          'listed': true,
          'status': 'present',
          'reason': 'Cihaz sorunu',
          'editedAt': ts(now),
        });
        return w;
      },
      tall: 1300,
    );
    screen(
      '68-ogretmen-hata',
      () => const HomeShell(),
      world: () async {
        final w = await staff();
        backend.fakeDb = _Broken();
        return w;
      },
    );
    screen(
      '69-ogretmen-internet-yok',
      () => AppPage(
        children: [
          LiveCard(
            view: EventView(
              {
                'title': 'Nesnelerin İnterneti · 2026',
                'courseId': 'bm305',
                'roomId': 'B204',
                'startAt': ts(liveStart),
                'endAt': ts(liveStart + 100 * min),
                'status': 'scheduled',
                'deviceIds': ['burda-007'],
                'roster': [for (final (sid, _) in people) sid],
              },
              [
                for (final (sid, _) in people.take(9))
                  {'id': sid, 'listed': true, 'status': 'present'},
                {'id': people[9].$1, 'listed': true, 'status': 'excused'},
              ],
              const [],
              const [],
              const [],
              liveStart + 3 * min,
            ),
            now: now,
            onList: () {},
          ),
        ],
      ),
      world: staff,
    );
    screen(
      '70-ogretmen-aldigi-acik',
      () => const HomeShell(),
      world: () => setUpWorld(staff: true, alsoStudent: true),
    );
    screen(
      '71-ogretmen-aldigi-dersler',
      () => const HomeShell(),
      world: () => setUpWorld(staff: true, alsoStudent: true),
      act: tab('Aldığım dersler'),
    );
    // Ekranın altı da büyük yazıda görülsün diye dar telefon uzatılır.
    Future<void> longer(WidgetTester t, BuildContext _) async =>
        t.view.physicalSize = Size(t.view.physicalSize.width, 4400);
    screen(
      '82-ogretmen-bugun-alt',
      () => const HomeShell(),
      world: staff,
      act: longer,
    );
    screen(
      '83-ogretmen-elle-alt',
      () => const HomeShell(),
      world: () async {
        final w = await staff(Lesson.waiting);
        await event(w).collection('attendance').doc('n-2023123011').set({
          'source': 'manual',
          'listed': true,
          'status': 'late',
          'reason': 'Cihaz sorunu',
          'editedAt': ts(now),
        });
        return w;
      },
      act: longer,
    );
    screen(
      '80-ogretmen-iskelet',
      () => const HomeShell(),
      world: () async {
        final w = await staff();
        backend.fakeDb = _Broken(const Stream.empty());
        return w;
      },
    );
    screen(
      '81-ogretmen-yalniz-aldigi',
      () => const HomeShell(),
      world: () async {
        final w = await setUpWorld(staff: true, alsoStudent: true);
        for (final id in ['bugun-0', 'bugun-1', 'bugun-2']) {
          await event(w, id).update({'instructorUids': []});
        }
        return w;
      },
      tall: 1300,
    );
  });

  group('cihaza yükle', () {
    screen(
      '72-yukle-sec',
      () => const HomeShell(),
      world: loading,
      act: (t, _) => t.tap(find.text('Cihaza yükle').first),
    );
    final hold = Completer<LoadResult>();
    screen(
      '73-yukle-baglaniyor',
      () => const HomeShell(),
      world: () => loading(device: (_) => hold.future),
      act: (t, _) => pick(t),
    );
    screen(
      '74-yukle-yukleniyor',
      () => const HomeShell(),
      world: () => loading(
        device: (onStep) {
          onStep?.call('ağ');
          return hold.future;
        },
      ),
      act: (t, _) => pick(t),
    );
    screen(
      '75-yukle-hazir',
      () => const HomeShell(),
      world: loading,
      act: (t, _) async {
        await pick(t);
        await t.pump(const Duration(seconds: 1));
      },
    );
    screen(
      '76-yukle-internet-bekliyor',
      () => const HomeShell(),
      world: () => loading(online: false),
      act: (t, _) async {
        await pick(t);
        for (final s in [1, 2, 3, 5, 8]) {
          await t.pump(Duration(seconds: s));
          await settle(t, rounds: 1);
        }
      },
    );
    screen(
      '77-yukle-hata',
      () => const HomeShell(),
      world: () =>
          loading(device: (_) async => LoadResult(error: 'ağ: unavailable')),
      act: (t, _) => pick(t),
    );
    screen(
      '78-yukle-mesgul',
      () => const HomeShell(),
      world: () => loading(busy: true),
      act: (t, _) => pick(t),
    );
    screen(
      '79-ogretmen-internet-bekliyor',
      () => const HomeShell(),
      world: () async {
        final w = await staff(Lesson.waiting);
        await signedIn();
        await Session.instance.rememberLoad({
          'eventId': 'bugun-1',
          'deviceId': 'burda-007',
          'issuedAt': now,
          'proof': 'p',
        });
        return w;
      },
    );
  });

  /// Ekranı 390×844'te açar, [body]'yi çalıştırır ve temizler.
  void flow(
    String name,
    Future<World> Function() world,
    Future<void> Function(WidgetTester t, World w) body,
  ) => testWidgets(name, (t) async {
    t.view.physicalSize = const Size(390, 1600) * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    late World w;
    await t.runAsync(() async => w = await world());
    await t.pumpWidget(MaterialApp(home: const HomeShell()));
    await settle(t);
    await body(t, w);
    await t.pumpWidget(const SizedBox());
    tearDownWorld();
    await t.pump(const Duration(seconds: 20));
    await settle(t, rounds: 2);
  });

  group('davranış', () {
    flow(
      'biten ders kapanana kadar şeritte Alınmadı yazmaz',
      () async {
        final w = await staff(Lesson.waiting);
        await event(w).update({'endAt': ts(now - min)});
        // Öğretmen elle yoklama almış.
        await event(w).collection('attendance').doc('n-2023123011').set({
          'source': 'manual',
          'listed': true,
          'status': 'present',
          'reason': 'Cihaz sorunu',
          'editedAt': ts(now),
        });
        return w;
      },
      (t, w) async {
        final tile = find.bySemanticsLabel(RegExp('BM305 · Nesnelerin'));
        expect(t.getSemantics(tile).label, endsWith('Bitti'));
        await t.runAsync(
          () => event(w).update({'status': 'closed', 'untaken': true}),
        );
        await settle(t);
        expect(t.getSemantics(tile).label, endsWith('Alınmadı'));
      },
    );

    flow('yükleyince kart canlıya döner ve cihaz hatırlanır', loading, (
      t,
      w,
    ) async {
      expect(find.text('Cihaza yüklenmedi'), findsOneWidget);
      expect(find.text('Listedeki herkes geldi.'), findsNothing);
      await pick(t);
      await t.pump(const Duration(seconds: 1));
      await settle(t);
      expect(find.text('burda-007 hazır'), findsOneWidget);
      await t.tap(find.text('Tamam'));
      await settle(t);
      expect(find.text('Cihaza yüklenmedi'), findsNothing);
      expect(find.text('Ders yüklü'), findsOneWidget);
      await t.tap(find.text('Başka cihaz'));
      await settle(t);
      expect(find.text('Bu derse yüklü'), findsOneWidget);
    });

    flow(
      'cihaz meşgulse sorulur; vazgeçince seçime dönülür',
      () => loading(busy: true),
      (t, w) async {
        await pick(t);
        expect(find.text('Cihazda başka ders var'), findsOneWidget);
        await t.tap(find.text('Vazgeç').last);
        await settle(t);
        expect(find.text('Hangi cihaz?'), findsOneWidget);
        await t.tap(find.text('burda-007'));
        await settle(t);
        await t.tap(find.text('Yine de yükle'));
        await settle(t);
        await t.pump(const Duration(seconds: 1));
        await settle(t);
        expect(find.text('burda-007 hazır'), findsOneWidget);
      },
    );

    final slow = Completer<LoadResult>();
    flow(
      'bağlanırken vazgeçilir; geç gelen cevap seçimi bozmaz',
      () async {
        final w = await loading();
        final good = fakeLoad!;
        var first = true;
        fakeLoad = (s) {
          if (!first) return good(s);
          first = false;
          return slow.future;
        };
        return w;
      },
      (t, w) async {
        await pick(t);
        await t.tap(find.text('Vazgeç'));
        await settle(t);
        expect(find.text('Hangi cihaz?'), findsOneWidget);
        slow.complete(LoadResult(error: 'ağ: unavailable'));
        await settle(t);
        expect(find.text('Hangi cihaz?'), findsOneWidget);
        await t.tap(find.text('burda-003'));
        await settle(t);
        await t.pump(const Duration(seconds: 1));
        await settle(t);
        expect(find.text('burda-003 hazır'), findsOneWidget);
      },
    );

    flow(
      'geri tuşu bağlanırken vazgeçer, ders yüklenirken bir şey yapmaz',
      () async {
        final w = await loading();
        var first = true;
        fakeLoad = (s) {
          if (!first) s?.call('ağ');
          first = false;
          return Completer<LoadResult>().future;
        };
        return w;
      },
      (t, w) async {
        await pick(t);
        await t.binding.handlePopRoute();
        await settle(t);
        expect(find.text('Hangi cihaz?'), findsOneWidget);
        await t.tap(find.text('burda-007'));
        await settle(t);
        // Yüklenirken vazgeçilemez; düğme yerinde durur ama kapalıdır.
        expect(
          t.widget<BButton>(find.widgetWithText(BButton, 'Vazgeç')).onPressed,
          isNull,
        );
        await t.binding.handlePopRoute();
        await settle(t);
        expect(find.text('burda-007 hazırlanıyor'), findsOneWidget);
      },
    );

    testWidgets('vazgeçilen yükleme ağ isteğini bırakır', (t) async {
      final join = Completer<void>();
      final calls = <String>[];
      const wifi = MethodChannel('burda/wifi');
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(wifi, (
        c,
      ) async {
        calls.add(c.method);
        if (c.method == 'connect') await join.future;
        return null;
      });
      addTearDown(
        () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          wifi,
          null,
        ),
      );
      final cancel = Completer<void>();
      final job = loadEvent(
        ssid: 'burda-007',
        pass: 'x',
        ticket: const {},
        cancel: cancel,
      );
      await t.pump();
      cancel.complete();
      expect((await job).fail, LinkFail.cancelled);
      expect(calls, ['connect', 'release']);
      // Telefon ağa sonradan katılırsa ağ hemen bırakılır.
      join.complete();
      await t.pump();
      expect(calls, ['connect', 'release', 'release']);
    });

    testWidgets('hareket azaltılmışken yükleme sayfası hatasız açılır', (
      t,
    ) async {
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await t.runAsync(
        () => loading(device: (_) => Completer<LoadResult>().future),
      );
      await t.pumpWidget(const MaterialApp(home: HomeShell()));
      await settle(t);
      await pick(t);
      expect(find.text('burda-007 hazırlanıyor'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      tearDownWorld();
      await t.pump(const Duration(seconds: 20));
    });

    flow(
      'hata sonrası tekrar dene işler',
      () async {
        final w = await loading();
        final good = fakeLoad!;
        var first = true;
        fakeLoad = (s) async {
          if (!first) return good(s);
          first = false;
          return LoadResult(error: 'ağ: unavailable');
        };
        return w;
      },
      (t, w) async {
        await pick(t);
        expect(find.text('Yüklenemedi'), findsOneWidget);
        expect(find.textContaining('unavailable'), findsNothing);
        await t.tap(find.text('Tekrar dene'));
        await settle(t);
        await t.pump(const Duration(seconds: 1));
        await settle(t);
        expect(find.text('burda-007 hazır'), findsOneWidget);
      },
    );

    flow(
      'onay internet bekliyorsa kart bunu söyler',
      () async {
        final w = await loading(online: false);
        await signedIn();
        return w;
      },
      (t, w) async {
        await pick(t);
        await t.tap(find.text('Kapat'));
        await settle(t);
        expect(find.text('Yüklendi, internet bekliyor'), findsOneWidget);
        expect(find.text('Cihaza yüklenmedi'), findsNothing);
      },
    );

    flow('derse ekle öğrenciyi listeye alır', staff, (t, w) async {
      expect(find.text('Yusuf Tekin'), findsOneWidget);
      expect(find.text('/ 14'), findsOneWidget);
      await t.tap(find.text('Derse ekle'));
      await settle(t);
      expect(find.text('Derse ekle'), findsNothing);
      expect(find.text('Yusuf Tekin derse eklendi'), findsOneWidget);
      expect(find.text('/ 15'), findsOneWidget);
      final e = await t.runAsync(
        () => w.inst
            .collection('courses')
            .doc('bm305')
            .collection('enrollments')
            .doc('n-2021120077')
            .get(),
      );
      expect(e!.exists, isTrue);
    });

    flow('eklerken başka derse geçilse de ret söylenir', staff, (t, w) async {
      backend.fakeDb = _Denying(w.db);
      await t.tap(find.text('Derse ekle'));
      await t.pump(const Duration(milliseconds: 100));
      await t.tap(find.bySemanticsLabel(RegExp('BM311')));
      await settle(t, rounds: 2);
      expect(find.text('Yusuf Tekin'), findsNothing);
      await t.pump(const Duration(seconds: 2));
      await settle(t, rounds: 2);
      expect(find.textContaining('Yusuf Tekin eklenemedi'), findsOneWidget);
    });

    flow('bildirim, ad ve liste düğmesi listeyi doğru yerde açar', staff, (
      t,
      w,
    ) async {
      EventScreen opened() => t.widget(find.byType(EventScreen));
      await t.tap(find.text('Onur Işık').first);
      await settle(t);
      expect(opened().focusSid, 'n-2023123080');
      Navigator.of(t.element(find.byType(EventScreen))).pop();
      await settle(t);
      await t.tap(find.text('Selin Güneş'));
      await settle(t);
      expect(opened().focusSid, 'n-2023123091');
      Navigator.of(t.element(find.byType(EventScreen))).pop();
      await settle(t);
      await t.tap(find.text('Yoklama listesi'));
      await settle(t);
      expect(opened().initialFilter, isNull);
    });

    flow(
      'Tümü, sayısını yazdığı satırların hepsini gösterir',
      () async {
        final w = await staff();
        for (final (sid, _) in people.skip(9)) {
          await event(w).collection('requests').doc(sid).set({
            'reason': 'cannot-connect',
            'status': 'open',
            'createdAt': ts(now),
          });
        }
        return w;
      },
      (t, w) async {
        await t.tap(find.text('Tümü (6)'));
        await settle(t);
        expect(find.text('5 öğrenci isteği'), findsOneWidget);
        expect(find.text('1 öğrenci listede yok'), findsOneWidget);
      },
    );

    flow(
      'aldığı ders olmayan günde de öğrenci tarafı ve ret haberi durur',
      () async {
        final w = await setUpWorld(staff: true, alsoStudent: true);
        for (final id in ['bugun-0', 'bugun-1', 'bugun-2']) {
          await event(w, id).update({
            'roster': FieldValue.arrayRemove([me]),
          });
        }
        NoticeCenter.instance.retry();
        await Receipts.settle({
          'nonce': 'r1',
          'eventId': 'baska-ders',
          'deviceTime': now - hour,
        }, reason: 'window');
        await Session.instance.refreshPending();
        return w;
      },
      (t, w) async {
        await t.tap(find.text('Aldığım dersler'));
        await settle(t);
        expect(find.textContaining('Yoklama saati dışında'), findsOneWidget);
        expect(find.text('Sınıftaki cihazı seç'), findsOneWidget);
        expect(find.text('Devamım'), findsOneWidget);
      },
    );

    flow(
      'verdiği ders sürmüyor, aldığı açıksa öğrenci tarafıyla açılır',
      () async {
        final w = await setUpWorld(staff: true, alsoStudent: true);
        await event(w).update({'instructorUids': []});
        return w;
      },
      (t, w) async => expect(find.text('Devamım'), findsOneWidget),
    );

    flow(
      'internet bekleyen yükleme listede de "Yüklenmedi" değildir',
      () async {
        final w = await staff(Lesson.waiting);
        await signedIn();
        await Session.instance.rememberLoad({
          'eventId': 'bugun-1',
          'deviceId': 'burda-007',
          'issuedAt': now,
          'proof': 'p',
        });
        return w;
      },
      (t, w) async {
        await t.tap(find.text('Elle yoklama al'));
        await settle(t);
        expect(find.text('Bekliyor'), findsOneWidget);
        expect(find.text('Yüklenmedi'), findsNothing);
        expect(find.textContaining('Cihaz dersi aldı'), findsOneWidget);
      },
    );

    flow('listede kapatılan istek Bugün\'den de hemen kalkar', staff, (
      t,
      w,
    ) async {
      final ask = find.textContaining('Sınıftayım, bağlanamadım');
      expect(ask, findsOneWidget);
      await t.tap(find.text('Yoklama listesi'));
      await settle(t);
      await t.tap(find.text('Kapat'));
      await settle(t, rounds: 1);
      await t.tap(find.bySemanticsLabel('Geri'));
      await settle(t);
      expect(ask, findsNothing);
      // Bildirim gezinme hapının altında kalmaz, dokunulur.
      expect(find.text('Geri al').hitTestable(), findsOneWidget);
      await t.tap(find.text('Geri al'));
      await settle(t, rounds: 2);
      expect(ask, findsOneWidget);
    });

    flow(
      'cihazsız biten derste elle kayıt varsa iki ekran da Gelmedi der',
      () async {
        final w = await staff(Lesson.waiting);
        await event(
          w,
        ).update({'startAt': ts(now - 105 * min), 'endAt': ts(now - 5 * min)});
        await event(w).collection('attendance').doc('n-2023123045').set({
          'instId': 'dpu',
          'studentId': 'n-2023123045',
          'source': 'manual',
          'listed': true,
          'status': 'excused',
          'editedAt': ts(now),
        });
        return w;
      },
      (t, w) async {
        await t.tap(find.textContaining('BM305').first);
        await settle(t);
        expect(find.text('Yoklama alınmadı'), findsNothing);
        expect(find.text('13 kişi gelmedi'), findsOneWidget);
        await t.tap(find.text('Yoklama listesi'));
        await settle(t);
        expect(find.text('Kayıt yok'), findsNothing);
        expect(find.bySemanticsLabel('Gelmedi, 13 öğrenci'), findsOneWidget);
      },
    );

    Finder open() => find.text('Aldığın derste yoklama açık');
    flow(
      'aldığı derste yoklama açıksa söylenir, makbuz telefondaysa susar',
      () => setUpWorld(staff: true, alsoStudent: true),
      (t, w) async {
        expect(open(), findsOneWidget);
        await t.runAsync(() async {
          await Receipts.add({
            'eventId': 'bugun-1',
            'nonce': 'yeni',
            'deviceTime': now,
          });
          await Session.instance.refreshPending();
        });
        await settle(t, rounds: 2);
        expect(open(), findsNothing);
        // Sunucu aldı, yoklama kaydı henüz gelmedi.
        await t.runAsync(Session.instance.flush);
        await settle(t, rounds: 2);
        expect(Session.instance.pending, 0);
        expect(open(), findsNothing);
      },
    );

    flow('yeni gelen sayıyı ve akışı değiştirir', staff, (t, w) async {
      expect(find.text('Selin Güneş'), findsOneWidget);
      await t.runAsync(
        () => event(w).collection('attendance').doc('n-2023123091').set({
          'source': 'app',
          'listed': true,
          'name': 'Selin Güneş',
          'deviceTime': ts(now + min),
        }),
      );
      await settle(t);
      expect(find.text('9'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(FeedRow).first,
          matching: find.text('Selin Güneş'),
        ),
        findsOneWidget,
      );
    });

    late World real;
    flow(
      'hatadan sonra yeniden abone olur',
      () async {
        real = await staff();
        backend.fakeDb = _Broken();
        return real;
      },
      (t, w) async {
        expect(find.text('Derslerin yüklenemedi'), findsOneWidget);
        backend.fakeDb = real.db;
        await t.tap(find.text('Tekrar dene'));
        await settle(t);
        expect(find.text('Derslerin yüklenemedi'), findsNothing);
        expect(find.text('Yoklama listesi'), findsOneWidget);
      },
    );
  });
}

class _Murat extends FakeUser {
  _Murat() : super('u-murat', 'Dr. Murat Kaya', 'murat.kaya@ornek.edu.tr');
  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async => 'x';
}

/// Okunan ama her yazımı 2 sn sonra reddeden veritabanı.
class _Denying extends Fake implements FirebaseFirestore {
  _Denying(this.real);
  final FirebaseFirestore real;
  @override
  CollectionReference<Doc> collection(String path) => real.collection(path);
  @override
  WriteBatch batch() => _DeniedBatch();
}

class _DeniedBatch extends Fake implements WriteBatch {
  @override
  void set<T>(DocumentReference<T> d, T data, [SetOptions? o]) {}
  @override
  void update<T>(DocumentReference<T> d, T data) {}
  @override
  Future<void> commit() => Future.delayed(
    const Duration(seconds: 2),
    () => throw FirebaseException(
      plugin: 'cloud_firestore',
      code: 'permission-denied',
    ),
  );
}

/// Hiçbir şey okunamayan ya da [answer] veren veritabanı.
class _Broken extends Fake implements FirebaseFirestore {
  _Broken([this.answer]);
  final Stream<QuerySnapshot<Doc>>? answer;
  @override
  CollectionReference<Doc> collection(String path) => _BrokenCol(answer);
}

// ignore: subtype_of_sealed_class
class _BrokenCol extends Fake implements CollectionReference<Doc> {
  _BrokenCol(this.answer);
  final Stream<QuerySnapshot<Doc>>? answer;
  @override
  DocumentReference<Doc> doc([String? path]) => _BrokenDoc(answer);
  @override
  Query<Doc> where(
    Object field, {
    Object? isEqualTo,
    Object? isNotEqualTo,
    Object? isLessThan,
    Object? isLessThanOrEqualTo,
    Object? isGreaterThan,
    Object? isGreaterThanOrEqualTo,
    Object? arrayContains,
    Iterable<Object?>? arrayContainsAny,
    Iterable<Object?>? whereIn,
    Iterable<Object?>? whereNotIn,
    bool? isNull,
  }) => this;
  @override
  Stream<QuerySnapshot<Doc>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) =>
      answer ??
      Stream.error(
        FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
      );
}

// ignore: subtype_of_sealed_class
class _BrokenDoc extends Fake implements DocumentReference<Doc> {
  _BrokenDoc(this.answer);
  final Stream<QuerySnapshot<Doc>>? answer;
  @override
  CollectionReference<Doc> collection(String path) => _BrokenCol(answer);
}
