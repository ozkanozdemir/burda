import 'dart:async';

import 'package:burda/backend.dart' as backend;
import 'package:burda/device.dart' show phoneKey;
import 'package:burda/main.dart';
import 'package:burda/screens/onboarding.dart';
import 'package:burda/screens/welcome.dart';
import 'package:burda/session.dart';
import 'package:burda/ui/widgets.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
// ignore: depend_on_referenced_packages, Firebase'in kendi test sahtesi
import 'package:firebase_core_platform_interface/test.dart'
    show setupFirebaseCoreMocks;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ekran.dart';

// Karşılama ve ilk açılışın öteki hâlleri (ana hâller ogrenci_test.dart 01-05) ve davranışları.

/// Klavye açık: alt düğme klavyenin üstünde görünür kalmalı.
Future<void> _keyboard(WidgetTester t) async {
  t.view.viewInsets = const FakeViewPadding(bottom: 260 * 2);
  await settle(t);
}

/// Oturum açık değil, bu telefonda daha önce girilmemiş.
Future<World> _guest() async {
  final w = await setUpWorld();
  backend.fakeUser = null;
  return w;
}

/// Eşleşmemiş telefon; [other]: yoklamayı şu an başka telefon veriyor. Yoksa ilk kurulum.
Future<World> _unpaired({bool other = false}) async {
  final w = await setUpWorld(paired: false);
  await w.inst.collection('students').doc(me).set({
    'no': '2023123045',
    'phones': [
      if (other)
        {
          'keyId': 'baska',
          'label': 'Android telefon',
          'pairedAt': ts(DateTime(2026, 11, 20).millisecondsSinceEpoch),
        },
    ],
  });
  return w;
}

/// Firebase Auth her çağrıya bu hatayla cevap verir.
Future<void> _authFails(String code) async {
  setupFirebaseCoreMocks();
  await Firebase.initializeApp();
  final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  for (final call in [
    'registerIdTokenListener',
    'registerAuthStateListener',
    'signInWithEmailAndPassword',
    'createUserWithEmailAndPassword',
  ]) {
    m.setMockMessageHandler(
      'dev.flutter.pigeon.firebase_auth_platform_interface.FirebaseAuthHostApi.$call',
      (_) async =>
          const StandardMessageCodec().encodeMessage([code, null, null]),
    );
  }
}

void main() {
  loadFonts();

  group('karşılama', () {
    screen(
      '01b-karsilama-son',
      () => const WelcomeScreen(),
      act: (t, _) => settle(t),
    );
    screen(
      '01c-karsilama-oturum-kapandi',
      () => const WelcomeScreen(),
      world: () async {
        final w = await setUpWorld();
        Session.instance.kickReason = 'phone';
        return w;
      },
      act: (t, _) => settle(t),
    );
    screen(
      '01d-karsilama-baglanti-yok',
      () => const WelcomeScreen(),
      world: () async {
        final w = await setUpWorld();
        Session.instance.error = 'ağ';
        addTearDown(() => Session.instance.error = null);
        return w;
      },
      act: (t, _) => settle(t),
    );
    screen(
      '01e-sunucu',
      () => const WelcomeScreen(),
      act: (t, _) async {
        await t.longPress(find.byType(Logo).last);
        await settle(t);
        await t.tap(find.text('Emulator (Mac)'));
      },
    );
  });

  group('e-posta', () {
    screen('02b-hesap-ac', () => const LoginScreen(create: true));
    screen(
      '02c-giris-klavye-oneri',
      () => const LoginScreen(create: true),
      act: (t, _) async {
        await t.enterText(find.byType(TextField).first, '001@ogr.dpu.edu.te');
        await _keyboard(t);
      },
    );
    screen(
      '02d-giris-hata',
      () => const LoginScreen(create: true),
      world: _guest,
      act: (t, _) async {
        await t.enterText(find.byType(TextField).first, 'elif@ornek.edu.tr');
        await t.enterText(find.byType(TextField).last, '123');
        await t.pump();
        await t.tap(find.text('Hesap aç').last);
      },
    );
    screen(
      '02e-giris-internet-yok',
      () => const LoginScreen(),
      world: () async {
        await _authFails('ERROR_NETWORK_REQUEST_FAILED');
        return _guest();
      },
      act: (t, _) async {
        await t.enterText(find.byType(TextField).first, 'elif@ornek.edu.tr');
        await t.enterText(find.byType(TextField).last, '123456');
        await t.pump();
        await t.tap(find.text('Giriş yap').last);
      },
    );
  });

  group('adımlar', () {
    screen(
      '03b-aydinlatma-okundu',
      () => const ConsentScreen(),
      act: (t, _) => t.tap(find.text('Yukarıdakileri okudum')),
    );
    screen(
      '03c-baska-hesap',
      () => const ConsentScreen(),
      act: (t, _) => t.tap(find.text('Başka hesapla gir')),
    );
    screen(
      '04b-numara-klavye',
      () => const StudentNoScreen(),
      act: (t, _) async {
        await t.enterText(find.byType(TextField), '2023123045');
        await _keyboard(t);
      },
    );
    screen(
      '04c-numara-onay',
      () => const StudentNoScreen(),
      act: (t, _) async {
        await t.enterText(find.byType(TextField), '202312304512');
        await t.pump();
        await t.tap(find.text('Devam'));
      },
    );
    screen(
      '04d-numara-hata',
      () => const StudentNoScreen(),
      world: () async {
        final w = await setUpWorld();
        backend.fakeCall = (_, _) async => throw backend.CallError('duplicate');
        return w;
      },
      act: (t, _) async {
        await t.enterText(find.byType(TextField), '2023123045');
        await t.pump();
        await t.tap(find.text('Devam'));
        await settle(t);
        await t.tap(find.text('Evet, benim'));
      },
    );
    screen(
      '04e-ogretmen-misin',
      () => const StudentNoScreen(),
      act: (t, _) => t.tap(find.text('Öğretmen ya da danışman mısın?')),
    );
    screen('05b-eslestir-ilk', () => const PairScreen(), world: _unpaired);
    screen(
      '05c-eslestir-baska-telefon',
      () => const PairScreen(),
      world: () => _unpaired(other: true),
    );
    screen(
      '05d-eslestir-hata',
      () => const PairScreen(),
      world: () async {
        final w = await _unpaired();
        backend.fakeCall = (_, _) async => throw backend.CallError('taken');
        return w;
      },
      act: (t, _) => t.tap(find.text('Eşleştir ve başla')),
    );
  });

  group('davranış', () {
    Future<void> open(
      WidgetTester t,
      Widget home,
      Future<World> Function() world,
    ) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.runAsync(world);
      await t.pumpWidget(BurdaApp(home: home));
      await settle(t);
      addTearDown(tearDownWorld);
    }

    BButton button(WidgetTester t, String label) =>
        t.widget(find.widgetWithText(BButton, label));

    testWidgets('aydınlatma işaretlenmeden devam edilmez', (t) async {
      await open(t, const ConsentScreen(), setUpWorld);
      Session.instance.consented = false;
      await t.tap(find.text('Devam'));
      await settle(t);
      expect(Session.instance.consented, isFalse);
      await t.tap(find.text('Yukarıdakileri okudum'));
      await t.pump();
      await t.tap(find.text('Devam'));
      await settle(t);
      expect(Session.instance.consented, isTrue);
      final p = await SharedPreferences.getInstance();
      expect(p.getBool('consent.u-elif'), isTrue);
    });

    testWidgets('numara: yalnız rakam, onaylanmadan bağlanmaz', (t) async {
      final sent = <String>[];
      await open(t, const StudentNoScreen(), () async {
        final w = await setUpWorld();
        backend.fakeCall = (name, data) async {
          sent.add('$name ${data['no']}');
          throw backend.CallError('format:no');
        };
        return w;
      });
      await t.enterText(find.byType(TextField), '20 2a3');
      await t.pump();
      expect(find.text('2023'), findsOneWidget);
      expect(button(t, 'Devam').onPressed, isNull);

      await t.enterText(find.byType(TextField), '2023123045');
      await t.pump();
      await t.tap(find.text('Devam'));
      await settle(t);
      await t.tap(find.text('Düzelt'));
      await settle(t);
      expect(sent, isEmpty);

      await t.tap(find.text('Devam'));
      await settle(t);
      await t.tap(find.text('Evet, benim'));
      await settle(t);
      expect(sent, ['claimStudentNo 2023123045']);
      expect(find.text('Numara geçerli değil'), findsOneWidget);
      // Yazmaya devam edince hata kalkar.
      await t.enterText(find.byType(TextField), '20231230455');
      await t.pump();
      expect(find.text('Numara geçerli değil'), findsNothing);
    });

    testWidgets('eşleştirme öteki telefonu söyler ve bu telefonu kaydeder', (
      t,
    ) async {
      await open(t, const PairScreen(), () => _unpaired(other: true));
      expect(find.text('Android telefon'), findsOneWidget);
      expect(find.byType(StepDots), findsNothing);
      late String id;
      await t.runAsync(() async => id = (await phoneKey()).id);
      backend.fakeCall = (name, _) async => {'keyId': id};
      await t.tap(find.text('Bu telefona geçir'));
      await settle(t);
      expect(Session.instance.paired, isTrue);
    });

    testWidgets('daha önce girilmemiş telefonda form Hesap aç ile açılır', (
      t,
    ) async {
      await open(t, const WelcomeScreen(), _guest);
      await t.tap(find.text('E-postayla devam et'));
      await settle(t);
      expect(find.text('Hesabını aç'), findsOneWidget);
    });

    testWidgets('yanlış şifre alanın altında görünür, hesap açmaya geçilir', (
      t,
    ) async {
      await _authFails('ERROR_INVALID_CREDENTIAL');
      await open(t, const LoginScreen(), _guest);
      await t.enterText(find.byType(TextField).first, 'elif@ornek.edu.tr');
      await t.enterText(find.byType(TextField).last, '123456');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await settle(t);
      expect(find.text('E-posta ya da şifre yanlış'), findsOneWidget);
      await t.tap(find.text('Hesabın yok mu? Bu e-postayla hesap aç'));
      await settle(t);
      expect(find.text('Hesabını aç'), findsOneWidget);
      expect(find.text('elif@ornek.edu.tr'), findsOneWidget);
    });

    testWidgets('hesabı olduğu bilinen adres yeniden hesap açmaya yollanmaz', (
      t,
    ) async {
      await open(t, const LoginScreen(create: true), () async {
        await _authFails('ERROR_EMAIL_ALREADY_IN_USE');
        return _guest();
      });
      await t.enterText(find.byType(TextField).first, 'elif@ornek.edu.tr');
      await t.enterText(find.byType(TextField).last, '123456');
      await t.pump();
      await t.tap(find.text('Hesap aç').last);
      await settle(t);
      await t.runAsync(() => _authFails('ERROR_INVALID_CREDENTIAL'));
      await t.tap(find.text('Bu e-postayla giriş yap'));
      await settle(t);
      await t.tap(find.text('Giriş yap').last);
      await settle(t);
      // Hesap Google'la açıldıysa şifresi yoktur; çıkış yolu söylenir.
      expect(find.textContaining('Google ile devam et'), findsOneWidget);
      expect(find.text('Şifremi unuttum'), findsOneWidget);
      expect(find.textContaining('hesap aç'), findsNothing);
    });

    testWidgets('şifre sıfırlama sürerken ikinci istek gitmez', (t) async {
      var n = 0;
      final c = Completer<ByteData?>();
      await open(t, const LoginScreen(), () async {
        await _authFails('x');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMessageHandler(
              'dev.flutter.pigeon.firebase_auth_platform_interface.FirebaseAuthHostApi.sendPasswordResetEmail',
              (_) {
                n++;
                return c.future;
              },
            );
        return _guest();
      });
      await t.enterText(find.byType(TextField).first, 'elif@ornek.edu.tr');
      await t.pump();
      final at = t.getCenter(find.text('Şifremi unuttum'));
      await t.tapAt(at);
      await settle(t, rounds: 2);
      expect(find.text('Bağlantı gönderiliyor…'), findsOneWidget);
      await t.tapAt(at);
      await settle(t, rounds: 2);
      expect(n, 1);
      c.complete(const StandardMessageCodec().encodeMessage([null]));
      await settle(t);
      expect(find.text('Şifremi unuttum'), findsOneWidget);
    });

    testWidgets('Google girişi olmazsa neden düğmenin üstünde kalır', (
      t,
    ) async {
      await open(t, const WelcomeScreen(), _guest);
      await t.tap(find.text('Google ile devam et'));
      await settle(t, rounds: 20);
      expect(find.byType(FailRow), findsOneWidget);
      await t.tap(find.text('E-postayla devam et'));
      await settle(t);
      expect(find.byType(LoginScreen), findsOneWidget);
    });

    testWidgets('giriş bitince üstte açık kalan e-posta formu kapanır', (
      t,
    ) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.runAsync(_guest);
      addTearDown(tearDownWorld);
      Session.instance
        ..claims = const {}
        ..consented = false
        ..paired = false;
      await t.pumpWidget(const BurdaApp());
      await settle(t);
      await t.tap(find.text('E-postayla devam et'));
      await settle(t);
      expect(find.byType(LoginScreen), findsOneWidget);
      backend.fakeUser = FakeUser('u-elif', 'Elif Yıldız', 'elif@ornek.edu.tr');
      // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
      Session.instance.notifyListeners();
      await settle(t);
      expect(find.byType(LoginScreen), findsNothing);
      expect(find.byType(ConsentScreen), findsOneWidget);
    });

    testWidgets('eşleştirme numaranın kayıtlı sahibini gösterir', (t) async {
      await open(t, const PairScreen(), () async {
        final w = await _unpaired();
        await w.inst.collection('students').doc(me).update({
          'name': 'Elif Yıldız',
        });
        backend.fakeUser = FakeUser('u-ahmet', 'Ahmet Kaya', 'ahmet@gmail.com');
        return w;
      });
      expect(find.text('Elif Yıldız'), findsOneWidget);
      expect(find.text('Ahmet Kaya'), findsNothing);
    });

    testWidgets('öteki telefon öğrenilmeden eşleştirilemez', (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.runAsync(() => _unpaired(other: true));
      addTearDown(tearDownWorld);
      await t.pumpWidget(const BurdaApp(home: PairScreen()));
      expect(button(t, 'Eşleştir ve başla').onPressed, isNull);
      await settle(t);
      expect(button(t, 'Bu telefona geçir').onPressed, isNotNull);
    });

    testWidgets('geç gelen öğrenci belgesi öteki telefonu yine söyler', (
      t,
    ) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      late DocumentReference<Map<String, dynamic>> doc;
      late Map<String, dynamic> student;
      await t.runAsync(() async {
        final w = await _unpaired(other: true);
        doc = w.inst.collection('students').doc(me);
        student = (await doc.get()).data()!;
        await doc.delete();
      });
      addTearDown(tearDownWorld);
      await t.pumpWidget(const BurdaApp(home: PairScreen()));
      await settle(t);
      expect(button(t, 'Eşleştir ve başla').onPressed, isNull);
      // Ağ yavaşsa öğrenci bekletilmez.
      await t.pump(const Duration(seconds: 5));
      expect(button(t, 'Eşleştir ve başla').onPressed, isNotNull);
      await t.runAsync(() => doc.set(student));
      await settle(t);
      expect(button(t, 'Bu telefona geçir').onPressed, isNotNull);
    });

    testWidgets('aydınlatma onayı ekran okuyucuya onay kutusudur', (t) async {
      final h = t.ensureSemantics();
      await open(t, const ConsentScreen(), setUpWorld);
      expect(
        t.getSemantics(find.text('Yukarıdakileri okudum')),
        isSemantics(hasCheckedState: true, isInMutuallyExclusiveGroup: false),
      );
      h.dispose();
    });

    for (final (w, k) in [(360.0, 2.0), (390.0, 2.35)]) {
      testWidgets('çok büyük yazıda üst satır taşmaz: $w × $k', (t) async {
        t.platformDispatcher.textScaleFactorTestValue = k;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        t.view.physicalSize = Size(w, 844);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.runAsync(setUpWorld);
        addTearDown(tearDownWorld);
        await t.pumpWidget(const BurdaApp(home: ConsentScreen()));
        expect(t.takeException(), isNull);
      });
    }
  });
}
