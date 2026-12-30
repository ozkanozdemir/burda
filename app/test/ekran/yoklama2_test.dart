import 'dart:async';

import 'package:burda/backend.dart' as backend;
import 'package:burda/device.dart';
import 'package:burda/main.dart';
import 'package:burda/screens/checkin.dart';
import 'package:burda/screens/home.dart';
import 'package:burda/session.dart';
import 'package:burda/student/notices.dart';
import 'package:burda/student/phones.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ekran.dart';

// Yoklama anının seyrek hâlleri: eşleştirme, ikinci cihaz, geciken gönderim, geç, zaten burda, öğretmenin "Gelmedi"
// yaptığı kayıt, ağ sorunları, sunucunun reddi, düşen telefon. Ardından davranış testleri.

void main() {
  loadFonts();

  Target target({bool event = true, int? startAt, bool second = false}) =>
      Target(
        ssid: 'burda-007',
        pass: 'x',
        title: event ? 'Nesnelerin İnterneti' : 'burda-007',
        room: event ? 'B204' : null,
        event: event
            ? {
                'id': 'bugun-1',
                'courseId': 'bm305',
                'title': 'Nesnelerin İnterneti',
                'startAt': startAt ?? liveStart,
                'roomId': 'B204',
              }
            : null,
        more: [if (second) (ssid: 'burda-008', pass: 'x')],
      );

  Future<void> Function(WidgetTester, BuildContext) open([Target? to]) =>
      (t, c) async => showCheckin(c, to ?? target()).ignore();

  Future<World> world({
    void Function() device = deviceGives,
    backend.SubmitResult? submit,
    bool paired = true,
    bool taken = false,
  }) async {
    final w = await setUpWorld(paired: paired, taken: taken);
    device();
    if (submit != null) w.submit = submit;
    return w;
  }

  /// Sunucunun cevabını testin verdiği işe bağlar; öteki çağrılar sahte kurumda kalır.
  void server(Future<Map<String, dynamic>> Function() reply) {
    final other = backend.fakeCall!;
    backend.fakeCall = (name, data) =>
        name == 'submitCheckin' ? reply() : other(name, data);
  }

  void link(ReceiptResult Function() r, {bool joined = false}) =>
      fakeReceipt = (onStep) async {
        if (joined) onStep?.call('ağ', 1400);
        return r();
      };

  /// Yoklaması varken öğretmenin "Gelmedi" yaptığı öğrenci yeniden yoklama verir.
  Future<World> struck() async {
    final w = await world();
    await w.inst
        .collection('events')
        .doc('bugun-1')
        .collection('attendance')
        .doc(me)
        .set({
          'instId': 'dpu',
          'studentId': me,
          'source': 'app',
          'listed': true,
          'deviceTime': ts(liveStart - 2 * min),
          'status': 'absent',
          'editedAt': ts(now),
        });
    // Sahte veritabanının grup sorgusu sonradan yazılanı yaymaz; yeniden abone ol.
    NoticeCenter.instance.retry();
    server(
      () async => {'status': 'already', 'recordedAt': liveStart - 2 * min},
    );
    return w;
  }

  /// Telefon başka öğrenciye kayıtlı.
  Future<World> taken() async {
    final w = await world(paired: false);
    final other = backend.fakeCall!;
    backend.fakeCall = (name, data) => name == 'registerPhone'
        ? throw backend.CallError('taken')
        : other(name, data);
    return w;
  }

  group('eşleştirme', () {
    screen(
      '26a-once-eslestir',
      () => const HomeShell(),
      world: () async {
        final w = await world(paired: false);
        await w.inst.collection('students').doc(me).update({
          'phones': [
            {
              'keyId': 'eski',
              'label': 'Android telefon',
              'pairedAt': ts(now - 40 * day),
            },
          ],
        });
        return w;
      },
      act: open(),
    );
    screen(
      '26b-eslestirme-hatasi',
      () => const HomeShell(),
      world: taken,
      act: (t, c) async {
        await open()(t, c);
        await settle(t);
        await t.tap(find.text('Eşleştir ve yoklama ver'));
      },
    );
  });

  group('bağlanıyor', () {
    screen(
      '26c-ikinci-cihaz',
      () => const HomeShell(),
      world: () => world(
        device: () {
          var n = 0;
          final hold = Completer<ReceiptResult>();
          fakeReceipt = (onStep) async {
            if (n++ == 0) return ReceiptResult(steps: {}, error: 'ağ: yok');
            onStep?.call('ağ', 1400);
            return hold.future;
          };
        },
      ),
      act: open(target(second: true)),
    );
  });

  group('sonuç', () {
    screen(
      '27a-gonderiliyor',
      () => const HomeShell(),
      world: () async {
        final w = await world();
        server(() => Completer<Map<String, dynamic>>().future);
        return w;
      },
      act: open(),
    );
    screen(
      '27b-gecikiyor',
      () => const HomeShell(),
      world: () async {
        final w = await world();
        server(() => Completer<Map<String, dynamic>>().future);
        return w;
      },
      act: (t, c) async {
        await open()(t, c);
        await settle(t);
        await t.pump(const Duration(seconds: 4));
      },
    );
    screen(
      '27c-gec',
      () => const HomeShell(),
      world: world,
      act: open(target(startAt: now - 32 * min)),
    );
    screen(
      '27d-zaten-burda',
      () => const HomeShell(),
      world: () async {
        final w = await world(taken: true);
        server(
          () async => {'status': 'already', 'recordedAt': liveStart - 2 * min},
        );
        return w;
      },
      act: open(),
    );
    screen(
      '27e-gelmedi-yapilmis',
      () => const HomeShell(),
      world: struck,
      act: open(),
    );
    screen(
      '27f-listede-yok-cihaz-secilmis',
      () => const HomeShell(),
      world: () async {
        final w = await world(submit: backend.SubmitResult(status: 'unlisted'));
        link(
          () => ReceiptResult(
            steps: {'ağ': 1400, 'makbuz': 1900},
            receipt: {
              'eventId': 'baska-ders',
              'nonce': 'n1',
              'deviceTime': now,
            },
          ),
        );
        return w;
      },
      act: open(target(event: false)),
    );
  });

  group('sorun', () {
    screen(
      '28a-izin-yok',
      () => const HomeShell(),
      world: () => world(
        device: () => link(
          () => ReceiptResult(steps: {}, error: 'ağ: join7: user denied'),
        ),
      ),
      act: open(),
    );
    screen(
      '28b-cevap-yok',
      () => const HomeShell(),
      world: () => world(
        device: () => link(
          joined: true,
          () => ReceiptResult(steps: {'ağ': 1400}, error: 'hello: zaman'),
        ),
      ),
      act: open(),
    );
    screen(
      '28c-sure-doldu',
      () => const HomeShell(),
      world: () => world(device: () => deviceGives(reason: 'nonce')),
      act: open(),
    );
    screen(
      '28d-sunucu-reddetti',
      () => const HomeShell(),
      world: () => world(submit: backend.SubmitResult(reason: 'window')),
      act: open(),
    );
    screen(
      '28f-telefon-taninmadi',
      () => const HomeShell(),
      world: () => world(submit: backend.SubmitResult(reason: 'sig')),
      act: open(),
    );
    screen(
      '28e-telefon-dusmus',
      () => const HomeShell(),
      world: () => world(submit: backend.SubmitResult(reason: 'phone')),
      act: open(),
    );
  });

  // ---------- davranış ----------

  Future<void> start(
    WidgetTester t,
    Future<World> Function() w,
    Target to, {
    Widget home = const HomeShell(),
  }) async {
    t.view.physicalSize = const Size(780, 1688);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.runAsync(w);
    await t.pumpWidget(BurdaApp(home: home));
    await settle(t);
    showCheckin(t.element(find.byType(Scaffold).first), to).ignore();
    await settle(t);
  }

  Future<void> end(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    tearDownWorld();
    await t.pump(const Duration(seconds: 15));
    await settle(t, rounds: 2);
  }

  testWidgets('gönderim bekler, sonra panele geçer', (t) async {
    final reply = Completer<Map<String, dynamic>>();
    await start(t, () async {
      final w = await world();
      server(() => reply.future);
      return w;
    }, target());
    expect(find.text('Öğretmenine gönderiliyor'), findsOneWidget);
    expect(find.text('Öğretmenin seni listede görüyor'), findsNothing);
    await t.pump(const Duration(seconds: 4));
    expect(find.text('Henüz gönderilemedi, deneniyor'), findsOneWidget);
    expect(find.textContaining('gönderim sürüyor'), findsOneWidget);
    expect(find.textContaining('İnternet yok'), findsNothing);
    expect(await t.runAsync(Receipts.all), hasLength(0)); // sahte cihaz yazmaz
    reply.complete({'status': 'ok', 'recordedAt': now});
    await settle(t);
    expect(find.text('Öğretmenin seni listede görüyor'), findsOneWidget);
    final out = await t.runAsync(Receipts.outcomes);
    expect(out!['n1']!['status'], 'ok');
    await t.tap(find.text('Tamam'));
    await settle(t);
    expect(find.text('Öğretmenin seni listede görüyor'), findsNothing);
    await end(t);
  });

  testWidgets('internet yokken makbuz telefonda, gelince Burda!', (t) async {
    late World w;
    await start(t, () async {
      w = await world(submit: backend.SubmitResult(reason: 'ağ', retry: true));
      return w;
    }, target());
    expect(find.text('Makbuzun alındı'), findsOneWidget);
    expect(find.textContaining('Son gönderim'), findsOneWidget);
    w.submit = backend.SubmitResult(status: 'ok');
    await t.pump(const Duration(seconds: 2));
    await settle(t);
    expect(find.text('Makbuzun alındı'), findsNothing);
    expect(find.bySemanticsLabel('Burda!'), findsOneWidget);
    await end(t);
  });

  testWidgets('sunucu hatasında internet yok denmez', (t) async {
    late World w;
    await start(t, () async {
      w = await world(
        submit: backend.SubmitResult(reason: 'INTERNAL: hata', retry: true),
      );
      return w;
    }, target());
    expect(find.text('Henüz gönderilemedi, deneniyor'), findsOneWidget);
    expect(find.textContaining('İnternet yok'), findsNothing);
    w.submit = backend.SubmitResult(status: 'ok');
    await t.pump(const Duration(seconds: 2));
    await settle(t);
    expect(find.bySemanticsLabel('Burda!'), findsOneWidget);
    await end(t);
  });

  testWidgets('öğretmen Gelmedi yaptıysa Burda! denmez', (t) async {
    await start(t, struck, target());
    expect(find.text('Öğretmenin kaydını değiştirmiş'), findsOneWidget);
    expect(find.bySemanticsLabel('Zaten burdasın'), findsNothing);
    expect(find.text('Öğretmenin seni listede görüyor'), findsNothing);
    await end(t);
  });

  testWidgets('hareket azaltılmışken sonuç hatasız ve anında açılır', (
    t,
  ) async {
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await start(t, world, target(), home: const Scaffold());
    expect(find.bySemanticsLabel('Burda!'), findsOneWidget);
    await end(t);
  });

  testWidgets('Vazgeç ağ isteğini bırakır', (t) async {
    final join = Completer<void>();
    final calls = <String>[];
    await start(t, () async {
      final w = await world(device: () => fakeReceipt = null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('burda/wifi'), (
            c,
          ) async {
            calls.add(c.method);
            if (c.method == 'connect') await join.future;
            return null;
          });
      return w;
    }, target(second: true));
    expect(find.text('Cihaza bağlanıyor'), findsOneWidget);
    await t.tap(find.text('Vazgeç'));
    await settle(t);
    expect(find.text('Cihaza bağlanıyor'), findsNothing);
    // İkinci cihaz denenmez; telefon sonradan katılırsa ağ bırakılır.
    expect(calls.where((c) => c == 'connect'), hasLength(1));
    final before = calls.where((c) => c == 'release').length;
    join.complete();
    await settle(t);
    expect(calls.where((c) => c == 'release').length, before + 1);
    await end(t);
  });

  testWidgets('Android geri tuşu bağlanırken vazgeçer', (t) async {
    await start(
      t,
      () => world(device: () => deviceGives(hold: true)),
      target(),
    );
    await t.binding.handlePopRoute();
    await settle(t);
    expect(find.text('Cihaza bağlanıyor'), findsNothing);
    await end(t);
  });

  testWidgets('eşleşmemiş telefon önce eşleşir, sonra kendiliğinden bağlanır', (
    t,
  ) async {
    await start(t, () async {
      final w = await world(paired: false);
      final other = backend.fakeCall!;
      backend.fakeCall = (name, data) async => name == 'registerPhone'
          ? {'status': 'registered', 'keyId': myKey}
          : other(name, data);
      return w;
    }, target());
    expect(find.text('Bu telefonu eşleştir'), findsOneWidget);
    expect(find.text('Cihaza bağlanıyor'), findsNothing);
    await t.tap(find.text('Eşleştir ve yoklama ver'));
    await settle(t);
    expect(Session.instance.paired, isTrue);
    expect(find.text('Öğretmenin seni listede görüyor'), findsOneWidget);
    await end(t);
  });

  testWidgets('düşen telefon: oturum, öğrenci Devam demeden kapanmaz', (
    t,
  ) async {
    await start(
      t,
      () => world(submit: backend.SubmitResult(reason: 'phone')),
      target(),
    );
    expect(find.textContaining('Yeniden giriş yapıp eşleştir'), findsOneWidget);
    expect(find.text('Devam'), findsOneWidget);
    expect(Session.instance.kickReason, isNull);
    await end(t);
  });

  testWidgets('başka ders yüklüyse öne çıkan düğme Öğretmene bildir', (
    t,
  ) async {
    await start(
      t,
      () => world(device: () => deviceGives(reason: 'event-other')),
      target(),
    );
    expect(
      t.getTopLeft(find.text('Öğretmene bildir').last).dy,
      lessThan(t.getTopLeft(find.text('Tekrar dene')).dy),
    );
    await t.tap(find.text('Öğretmene bildir').last);
    await settle(t);
    expect(find.text('Ne oldu?'), findsOneWidget);
    await end(t);
  });

  testWidgets('telefon başkasınınsa çıkış yolu Öğretmene bildir', (t) async {
    await start(t, taken, target());
    await t.tap(find.text('Eşleştir ve yoklama ver'));
    await settle(t);
    expect(find.textContaining('başka bir öğrenciye kayıtlı'), findsOneWidget);
    expect(find.text('Eşleştir ve yoklama ver'), findsNothing);
    await t.tap(find.text('Öğretmene bildir').last);
    await settle(t);
    expect(find.text('Ne oldu?'), findsOneWidget);
    await end(t);
  });

  testWidgets('yeniden denemenin çözmediği rette bildirmek öne çıkar', (
    t,
  ) async {
    await start(
      t,
      () => world(submit: backend.SubmitResult(reason: 'window')),
      target(),
    );
    expect(
      t.getTopLeft(find.text('Öğretmene bildir').last).dy,
      lessThan(t.getTopLeft(find.text('Tekrar dene')).dy),
    );
    await end(t);
  });

  testWidgets('tanınmayan telefon Telefonlarım\'a gider', (t) async {
    await start(
      t,
      () => world(submit: backend.SubmitResult(reason: 'sig')),
      target(),
    );
    expect(find.text('Tekrar dene'), findsNothing);
    await t.tap(find.text('Telefonlarım'));
    await settle(t);
    expect(find.byType(PhonesScreen), findsOneWidget);
    await end(t);
  });

  testWidgets('sayfada görülen ret Bugün ekranında yeniden çıkmaz', (t) async {
    await start(
      t,
      () => world(submit: backend.SubmitResult(reason: 'window')),
      target(),
    );
    expect(find.text('Yoklaman kaydedilmedi'), findsOneWidget);
    await t.tap(find.bySemanticsLabel('Kapat').last);
    await settle(t);
    expect(find.text('Yoklaman kaydedilmedi'), findsNothing);
    await end(t);
  });

  testWidgets('iOS düğmenin adını Katıl diye söyler', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await start(
      t,
      () => world(device: () => deviceGives(hold: true)),
      target(),
    );
    expect(find.textContaining('Katıl\'a dokun'), findsOneWidget);
    await end(t);
    debugDefaultTargetPlatformOverride = null;
  });
}
