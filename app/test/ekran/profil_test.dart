import 'dart:async';
import 'dart:io';

import 'package:burda/backend.dart' as backend;
import 'package:burda/dev_page.dart';
import 'package:burda/device.dart';
import 'package:burda/screens/profile.dart';
import 'package:burda/session.dart';
import 'package:burda/student/notices.dart';
import 'package:burda/student/phones.dart';
import 'package:burda/student/request.dart';
import 'package:burda/ui/theme.dart';
import 'package:burda/ui/widgets.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' show IdTokenResult;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ekran.dart';

typedef _Map = Map<String, dynamic>;

/// Sunucusu olmayan veritabanı: her belge [data] ile gelir ([pending]: henüz telefonda), [fail] varsa okuma düşer,
/// yazma [write] bitince biter.
class _Db extends Fake implements FirebaseFirestore {
  _Db({this.data, this.pending = false, this.fail, this.write});
  final _Map? data;
  final bool pending;
  final Object? fail;
  final Future<void> Function()? write;
  Stream<X> stream<X>(X v) =>
      fail == null ? Stream.value(v) : Stream.error(fail!);
  @override
  CollectionReference<_Map> collection(String path) => _Col(this);
  @override
  Query<_Map> collectionGroup(String path) => _Col(this);
}

// ignore: subtype_of_sealed_class
class _Col extends Fake implements CollectionReference<_Map> {
  _Col(this.db);
  final _Db db;
  @override
  DocumentReference<_Map> doc([String? path]) => _Ref(db);
  @override
  Query<_Map> where(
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
  Query<_Map> orderBy(Object field, {bool descending = false}) => this;
  @override
  Stream<QuerySnapshot<_Map>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) => db.fail == null ? const Stream.empty() : Stream.error(db.fail!);
}

// ignore: subtype_of_sealed_class
class _Ref extends Fake implements DocumentReference<_Map> {
  _Ref(this.db);
  final _Db db;
  @override
  CollectionReference<_Map> collection(String path) => _Col(db);
  @override
  Future<void> set(_Map data, [SetOptions? options]) => db.write!();
  @override
  Stream<DocumentSnapshot<_Map>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) => db.stream(_Snap(db));
}

// ignore: subtype_of_sealed_class
class _Snap extends Fake implements DocumentSnapshot<_Map>, SnapshotMetadata {
  _Snap(this.db);
  final _Db db;
  @override
  bool get exists => db.data != null;
  @override
  _Map? data() => db.data;
  @override
  SnapshotMetadata get metadata => this;
  @override
  bool get hasPendingWrites => db.pending;
}

class _Teacher extends FakeUser {
  _Teacher() : super('u1', 'Dr. Murat Kaya', 'murat.kaya@ornek.edu.tr');
  @override
  Future<IdTokenResult> getIdTokenResult([bool force = false]) async =>
      _Claims();
}

class _Claims extends Fake implements IdTokenResult {
  _Claims([
    this.claims = const {
      'roles': ['instructor'],
    },
  ]);
  @override
  final _Map claims;
}

/// Yetkileri [reply] ile gelen hesap.
class _Account extends FakeUser {
  _Account(String id, this.reply) : super(id, null, '$id@ornek.edu.tr');
  final Future<_Map> Function() reply;
  @override
  Future<String> getIdToken([bool force = false]) async => '';
  @override
  Future<IdTokenResult> getIdTokenResult([bool force = false]) async =>
      _Claims(await reply());
}

/// Numarası bağlı öğrenci.
Future<World> _linked() async {
  final w = await setUpWorld();
  backend.fakeUser = _Account(
    'elif.yildiz',
    () async => {
      'sid': me,
      'roles': ['student'],
    },
  );
  return w;
}

final _denied = FirebaseException(
  plugin: 'cloud_firestore',
  code: 'permission-denied',
);

/// Sekmeyi kabuksuz açar: öteki sekmeler çizilmez.
Widget _tab(Widget child) => Scaffold(
  body: DecoratedBox(
    decoration: const BoxDecoration(gradient: screenGradient),
    child: UnderNav(child: child),
  ),
);

final _event = {
  'id': 'bugun-1',
  'courseId': 'bm305',
  'title': 'Nesnelerin İnterneti',
  'startAt': liveStart,
  'roomId': 'B204',
};
Widget _request() => RequestScreen(event: _event);

/// Öğretmene bildir'i altında başka bir ekran varken açar.
Widget _under(BuildContext c) => Scaffold(
  body: Center(
    child: BButton(
      'aç',
      onPressed: () =>
          Navigator.push(c, MaterialPageRoute(builder: (_) => _request())),
    ),
  ),
);

Future<World> Function() _with(_Db db) => () async {
  final w = await setUpWorld();
  backend.fakeDb = db;
  return w;
};

/// Öğrencinin telefonları: [mine] bu telefon, [other] başka bir etkin telefon.
Future<World> _phones({bool mine = true, bool other = false}) async {
  final w = await setUpWorld();
  await w.inst.collection('departments').doc('bm').set({
    'name': 'Bilgisayar Mühendisliği',
  });
  final ref = w.inst.collection('students').doc(me);
  final phones = ((await ref.get()).data()!['phones'] as List).cast<Map>();
  await ref.update({
    'departmentId': 'bm',
    'phones': [
      if (mine) phones.first,
      if (other)
        {
          'keyId': 'baska',
          'label': 'Android telefon',
          'pairedAt': ts(now - 3 * day),
        },
    ],
  });
  if (mine) {
    await w.inst
        .collection('events')
        .doc('bugun-0')
        .collection('attendance')
        .doc(me)
        .update({'phoneKeyId': phones.first['keyId']});
  }
  // Tekil: önceki testin dünyasını dinliyor olabilir.
  NoticeCenter.instance.retry();
  return w;
}

Future<void> _tap(WidgetTester t, Finder f) async {
  if (f.evaluate().isEmpty) {
    await t.scrollUntilVisible(
      f,
      150,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await t.ensureVisible(f);
  await settle(t, rounds: 2);
  await t.tap(f);
  await settle(t);
}

void main() {
  loadFonts();

  group('profil', () {
    screen(
      '51-profil-bolum',
      () => _tab(const ProfileScreen()),
      world: () => _phones(),
    );
    screen(
      '52-profil-ogretmen',
      () => _tab(const ProfileScreen()),
      world: () => setUpWorld(staff: true),
    );
    screen(
      '53-profil-iki-rol',
      () => _tab(const ProfileScreen()),
      world: () => setUpWorld(staff: true, alsoStudent: true, paired: false),
      tall: 1000,
    );
    screen(
      '54-cikis-bekleyen-makbuz',
      () => _tab(const ProfileScreen()),
      world: () => setUpWorld(pending: 1),
      act: (t, _) => _tap(t, find.text('Çıkış yap')),
    );
    screen(
      '55-gizlilik',
      () => _tab(const ProfileScreen()),
      act: (t, _) => _tap(t, find.text('Gizlilik')),
    );
    screen(
      '56-gizlilik-ogretmen',
      () => _tab(const ProfileScreen()),
      world: () => setUpWorld(staff: true),
      act: (t, _) => _tap(t, find.text('Gizlilik')),
    );
    screen(
      '57-deneme-araclari',
      () => _tab(const ProfileScreen()),
      act: (t, _) => _tap(t, find.text('Deneme araçları')),
    );
    screen(
      '58-gelistirici',
      () => const TestPage(),
      world: _linked,
      tall: 1100,
    );
    screen(
      '58b-gelistirici-ogretmen',
      () => const TestPage(),
      world: () async {
        final w = await setUpWorld(staff: true);
        backend.fakeUser = _Teacher();
        final call = backend.fakeCall!;
        backend.fakeCall = (name, data) async => name == 'today'
            ? {
                'teach': [
                  {..._event, 'endAt': liveStart + 45 * min, 'devices': []},
                ],
                'attend': [],
                'device': null,
              }
            : await call(name, data);
        return w;
      },
      tall: 1300,
    );
    screen(
      '58c-gelistirici-deneme',
      () => const TestPage(),
      tall: 1300,
      act: (t, _) async {
        deviceGives();
        await _tap(t, find.text('Yoklama ver'));
      },
    );
    screen(
      '59-numara-ayir',
      () => _tab(const ProfileScreen()),
      act: (t, _) => _tap(t, find.text('Numaram yanlış')),
    );
  });

  group('telefonlarım', () {
    screen(
      '60-tek-telefon',
      () => const PhonesScreen(),
      world: () => _phones(),
      tall: 1000,
    );
    screen(
      '61-baska-telefon',
      () => const PhonesScreen(),
      world: () => _phones(mine: false, other: true),
    );
    screen(
      '62-telefon-gecisi',
      () => const PhonesScreen(),
      world: () => _phones(mine: false, other: true),
      act: (t, _) => _tap(t, find.text('Bu telefona geç')),
    );
    screen(
      '63-iki-telefon',
      () => const PhonesScreen(),
      world: () => _phones(other: true),
      tall: 1000,
    );
    screen(
      '64-telefon-yok',
      () => const PhonesScreen(),
      world: () => _phones(mine: false),
    );
    screen(
      '65-telefon-kaldir',
      () => const PhonesScreen(),
      act: (t, _) => _tap(t, find.text('Bu telefonu kaldır')),
    );
    screen(
      '66-telefon-hata',
      () => const PhonesScreen(),
      world: () async {
        final w = await _with(_Db(fail: _denied))();
        NoticeCenter.instance.retry();
        return w;
      },
    );
    screen(
      '67-telefon-yukleniyor',
      () => const PhonesScreen(),
      world: () async {
        final w = await setUpWorld();
        backend.fakeDb = _Db(data: null);
        NoticeCenter.instance.retry();
        return w;
      },
    );
  });

  group('öğretmene bildir', () {
    _Map req(String status, {bool closed = false}) => {
      'reason': 'cannot-connect',
      'note': 'Telefonum ağı görmüyor, iki kez denedim.',
      'status': status,
      'createdAt': ts(liveStart + 2 * min),
      if (closed) 'closedAt': ts(liveStart + 5 * min),
    };
    screen(
      '70-bildir-gonderildi',
      _request,
      world: _with(_Db(data: req('open'))),
    );
    screen(
      '71-bildir-bekliyor',
      _request,
      world: _with(
        _Db(data: {...req('open'), 'createdAt': null}, pending: true),
      ),
    );
    screen(
      '72-bildir-duzeltildi',
      _request,
      world: _with(_Db(data: req('fixed', closed: true))),
    );
    screen(
      '73-bildir-kapandi',
      _request,
      world: _with(_Db(data: req('closed', closed: true))),
    );
    screen(
      '74-bildir-reddedildi',
      _request,
      world: _with(_Db(write: () async => throw _denied)),
      act: (t, _) => _tap(t, find.text('Gönder')),
    );
    screen(
      '75-bildir-klavye',
      _request,
      act: (t, _) async {
        t.view.viewInsets = const FakeViewPadding(bottom: 300 * 2);
        await settle(t, rounds: 1);
        await t.scrollUntilVisible(
          find.byType(TextField),
          120,
          scrollable: find.byType(Scrollable).first,
        );
        await t.enterText(
          find.byType(TextField),
          'Cihazın ağı listede çıkmadı, telefonu kapatıp açtım.',
        );
        await settle(t);
      },
    );
    Future<void> send(WidgetTester t, Object _) async {
      await _tap(t, find.text('aç'));
      await t.tap(find.text('Gönder'));
      await t.pump(const Duration(milliseconds: 4100));
      await settle(t);
    }

    screen('77-bildir-gitti', () => Builder(builder: _under), act: send);
    screen(
      '78-bildir-bekleyecek',
      () => Builder(builder: _under),
      world: _with(_Db(write: () => Completer<void>().future)),
      act: send,
    );
    screen(
      '76-bildir-mazeret',
      _request,
      act: (t, _) => _tap(t, find.text('Mazeretim var')),
    );
  });

  group('davranış', () {
    Future<void> open(
      WidgetTester t,
      Widget home,
      Future<World> Function() world,
    ) async {
      t.view.physicalSize = const Size(390, 844) * 2;
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.runAsync(world);
      await t.pumpWidget(MaterialApp(theme: burdaTheme(), home: home));
      await settle(t);
    }

    Future<void> close(WidgetTester t) async {
      await t.pumpWidget(const SizedBox());
      tearDownWorld();
      await t.pump(const Duration(seconds: 15));
      await settle(t, rounds: 2);
    }

    test('sürüm pubspec ile aynı', () {
      final v = RegExp(
        r'^version: ([\d.]+)',
        multiLine: true,
      ).firstMatch(File('pubspec.yaml').readAsStringSync())!.group(1);
      expect(appVersion, v);
    });

    testWidgets('geliştirici ekranı açılınca hesabı okur', (t) async {
      await open(t, const TestPage(), _linked);
      expect(find.text('Numarayı bağla'), findsNothing);
      await close(t);
    });

    test('hesap değişince eski hesabın geç cevabı yazılmaz', () async {
      await setUpWorld();
      final s = Session.instance;
      _Account waits(String id, Completer<_Map> c) =>
          _Account(id, () => c.future);

      final a = Completer<_Map>();
      backend.fakeUser = waits('a', a);
      final old = s.claimNo('1');
      await pumpEventQueue();
      backend.fakeUser = _Account('b', () async => {'sid': 'n-B'});
      await s.claimNo('2');
      a.complete({'sid': 'n-A'});
      await old;
      expect((s.sid, Receipts.owner), ('n-B', 'n-B'));

      // Uygulama öne gelince yapılan denetim de yeni hesabı atmaz.
      final b = Completer<_Map>();
      backend.fakeUser = waits('b', b);
      s.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await pumpEventQueue();
      backend.fakeUser = _Account('c', () async => {'sid': 'n-C'});
      await s.claimNo('3');
      b.complete({'sid': 'n-B'});
      await pumpEventQueue();
      expect((s.sid, s.kickReason), ('n-C', null));
      tearDownWorld();
    });

    test(
      'hesap silinince ya da iptal edilince girişe dönülür; internet yoksa oturum kalır',
      () async {
        await setUpWorld();
        final s = Session.instance;
        backend.fakeUser = _Account('a', () async => {'sid': 'n-A'});
        await s.claimNo('1');
        var draws = 0;
        void drawn() => draws++;
        s.addListener(drawn);
        addTearDown(() => s.removeListener(drawn));

        backend.fakeUser = _Account('a', () async => throw Exception('ağ yok'));
        s.didChangeAppLifecycleState(AppLifecycleState.resumed);
        await pumpEventQueue();
        expect(s.sid, 'n-A');

        // SDK, sunucu hesabı tanımayınca kullanıcıyı kendisi çıkarır.
        draws = 0;
        backend.fakeUser = _Account('a', () async {
          backend.fakeUser = null;
          throw Exception('user-not-found');
        });
        s.didChangeAppLifecycleState(AppLifecycleState.resumed);
        await pumpEventQueue();
        expect((s.sid, s.stage), (null, Stage.welcome));
        expect(draws, isPositive);
        tearDownWorld();
      },
    );

    testWidgets('çıkışta vazgeçince oturum açık kalır', (t) async {
      await open(t, _tab(const ProfileScreen()), () => setUpWorld(pending: 2));
      await _tap(t, find.text('Çıkış yap'));
      expect(
        find.textContaining('2 yoklaman henüz panele gitmedi.'),
        findsOneWidget,
      );
      await _tap(t, find.text('Vazgeç'));
      expect(Session.instance.sid, me);
      expect(find.text('Vazgeç'), findsNothing);
      await close(t);
    });

    testWidgets('kaybolan telefon kaldırılır', (t) async {
      final calls = <String>[];
      await open(t, const PhonesScreen(), () async {
        final w = await _phones(other: true);
        backend.fakeCall = (name, data) async {
          calls.add('$name ${data['keyId']}');
          return {'status': 'removed'};
        };
        return w;
      });
      await _tap(t, find.text('Telefonu kaldır'));
      expect(calls, isEmpty); // önce onay
      await _tap(t, find.text('Telefonu kaldır').last);
      expect(calls, ['removePhone baska']);
      expect(find.text('Telefon kaldırıldı'), findsOneWidget);
      await close(t);
    });

    testWidgets('sayfa kaydıkça üst geçiş açılır, başa dönünce kapanır', (
      t,
    ) async {
      await open(t, _tab(const ProfileScreen()), setUpWorld);
      t.view.physicalSize = const Size(360, 480) * 2;
      await _tap(t, find.text('Gizlilik'));
      double top() => t
          .widgetList<EdgeFade>(find.byType(EdgeFade))
          .lastWhere((f) => !f.up)
          .height;
      final body = find.byType(SingleChildScrollView);
      expect(top(), 0);
      await t.drag(body, const Offset(0, -120));
      await settle(t, rounds: 2);
      expect(top(), 14);
      // Ekran büyüyünce içerik sığar ve kaydırmadan başa döner.
      t.view.physicalSize = const Size(360, 1000) * 2;
      await settle(t, rounds: 2);
      expect(top(), 0);
      await close(t);
    });

    testWidgets('bildirim gidince ekran kapanır', (t) async {
      late World w;
      await open(
        t,
        Builder(builder: _under),
        () async => w = await setUpWorld(),
      );
      await _tap(t, find.text('aç'));
      await _tap(t, find.text('Kaydım yanlış görünüyor'));
      await _tap(t, find.text('Gönder'));
      expect(find.byType(RequestScreen), findsNothing);
      expect(find.text('Öğretmenine gönderildi'), findsOneWidget);
      final r = await t.runAsync(
        () => w.inst.collection('events/bugun-1/requests').doc(me).get(),
      );
      expect(r!.data()!['reason'], 'wrong-record');
      await close(t);
    });

    testWidgets('internet yokken bekler, sonradan reddedilirse söylenir', (
      t,
    ) async {
      final server = Completer<void>();
      await open(
        t,
        Builder(builder: _under),
        _with(_Db(write: () => server.future)),
      );
      await _tap(t, find.text('aç'));
      await t.tap(find.text('Gönder'));
      await t.pump(const Duration(seconds: 1));
      expect(find.text('Gönderiliyor…'), findsOneWidget);
      await t.pump(const Duration(seconds: 4));
      await settle(t);
      expect(find.byType(RequestScreen), findsNothing);
      expect(find.text('İnternet gelince gönderilecek'), findsOneWidget);
      server.completeError(_denied);
      await settle(t);
      expect(find.textContaining('Gönderilemedi.'), findsOneWidget);
      await close(t);
    });

    testWidgets('küçük ekranda ret düğmenin üstünde görünür', (t) async {
      await open(t, _request(), _with(_Db(write: () async => throw _denied)));
      t.view.physicalSize = const Size(360, 520) * 2;
      await t.pump();
      await t.tap(find.text('Gönder'));
      await settle(t);
      expect(
        t.getBottomLeft(find.textContaining('Gönderilemedi.')).dy,
        lessThan(t.getTopLeft(find.byType(BButton)).dy),
      );
      await close(t);
    });

    testWidgets('reddedilince ekran açık kalır, not silinmez', (t) async {
      await open(
        t,
        Builder(builder: _under),
        _with(_Db(write: () async => throw _denied)),
      );
      await _tap(t, find.text('aç'));
      await t.enterText(find.byType(TextField), 'ağ yok');
      await _tap(t, find.text('Gönder'));
      expect(find.byType(RequestScreen), findsOneWidget);
      expect(find.textContaining('Gönderilemedi.'), findsOneWidget);
      expect(find.text('ağ yok'), findsOneWidget);
      // Sorun notta değil: alan kızarmaz.
      expect(t.widget<AppField>(find.byType(AppField)).error, isNull);
      await close(t);
    });
  });
}
