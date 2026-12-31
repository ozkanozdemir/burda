import 'dart:async';

import 'package:burda/backend.dart' as backend;
import 'package:burda/session.dart';
import 'package:burda/staff/courses.dart';
import 'package:burda/staff/data.dart'
    show
        EventView,
        Status,
        correct,
        noName,
        trCompare,
        watchCourses,
        watchEventsBetween;
import 'package:burda/staff/event.dart';
import 'package:burda/staff/lists.dart';
import 'package:burda/staff/parts.dart' show StatusChip, lessonCode;
import 'package:burda/ui/sheet.dart' show SheetFrame;
import 'package:burda/ui/theme.dart' show screenGradient;
import 'package:burda/ui/widgets.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ekran.dart';

// Yoklama listesi, düzeltme kutusu ve öğretmenin dersleri: bütün hâller ve asıl davranışlar.

// ignore_for_file: subtype_of_sealed_class

/// Her sorgusu [stream]'i veren veritabanı: hiç gelmeyen cevap ya da hata.
class StuckDb extends Fake implements FirebaseFirestore {
  StuckDb(this.stream, {this.query});
  final Stream<Never> Function() stream;

  /// Süzülen alana göre başka sorgu; null dönerse [stream].
  final Query<Map<String, dynamic>>? Function(Object field)? query;
  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      _Col(this);
}

class _Col extends Fake implements CollectionReference<Map<String, dynamic>> {
  _Col(this.db);
  final StuckDb db;
  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) => _Doc(db);
  @override
  Query<Map<String, dynamic>> where(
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
  }) => db.query?.call(field) ?? this;
  @override
  Stream<QuerySnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) => db.stream();
}

class _Doc extends Fake implements DocumentReference<Map<String, dynamic>> {
  _Doc(this.db);
  final StuckDb db;
  @override
  CollectionReference<Map<String, dynamic>> collection(String path) => _Col(db);
  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([GetOptions? o]) async =>
      throw FirebaseException(plugin: 'firestore', code: 'unavailable');
  @override
  Stream<DocumentSnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) => db.stream();
}

/// İnternetsiz telefonda kopyası olmayan sorgu: boş cevap verir.
class _Uncached extends Fake implements Query<Map<String, dynamic>> {
  @override
  Query<Map<String, dynamic>> where(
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
  Stream<QuerySnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) => Stream.value(_Nothing());
}

class _Nothing extends Fake
    implements QuerySnapshot<Map<String, dynamic>>, SnapshotMetadata {
  @override
  final docs = const [];
  @override
  SnapshotMetadata get metadata => this;
  @override
  final isFromCache = true;
}

/// İnternetsiz telefon: veri telefondaki kopyadan gelir, yazım sunucu onayı bekler (`_pending`).
class OfflineDb extends Fake implements FirebaseFirestore {
  OfflineDb(this.real, {this.denied = false, this.after = Duration.zero});
  final FirebaseFirestore real;

  /// Sunucu yazıma [after] kadar sonra cevap verir: [denied] ise ret, değilse onay. Süre yoksa cevap hiç gelmez.
  final bool denied;
  final Duration after;
  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      _OffCol(real.collection(path));
  @override
  WriteBatch batch() => _OffBatch(real.batch(), denied, after);
}

/// Telefonda kurum belgesinin kopyası yok.
class _NoInstDb extends OfflineDb {
  _NoInstDb(super.real);
  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      _NoInstCol(real.collection(path));
}

class _NoInstCol extends _OffCol {
  _NoInstCol(super.real);
  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) =>
      _NoInstDoc(real.doc(path));
}

class _NoInstDoc extends _OffDoc {
  _NoInstDoc(super.real);
  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([GetOptions? o]) async =>
      throw FirebaseException(plugin: 'firestore', code: 'unavailable');
}

class _OffCol extends Fake
    implements CollectionReference<Map<String, dynamic>> {
  _OffCol(this.real);
  final CollectionReference<Map<String, dynamic>> real;
  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) =>
      _OffDoc(real.doc(path));
  @override
  Stream<QuerySnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) => real.snapshots();
}

class _OffDoc extends Fake implements DocumentReference<Map<String, dynamic>> {
  _OffDoc(this.real);
  final DocumentReference<Map<String, dynamic>> real;
  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      path == 'events' || path == 'institutions'
      ? _OffCol(real.collection(path))
      : real.collection(path);
  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([GetOptions? o]) =>
      real.get(o);
  @override
  Stream<DocumentSnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) => real.snapshots().asyncMap(
    (_) => real.get(const GetOptions(source: Source.cache)),
  );
}

class _OffBatch extends Fake implements WriteBatch {
  _OffBatch(this.real, this.denied, this.after);
  final WriteBatch real;
  final bool denied;
  final Duration after;
  @override
  void update<T>(DocumentReference<T> d, T data) => real.update(
    d,
    {...(data as Map<String, dynamic>), '_pending': true} as T,
  );
  @override
  void set<T>(DocumentReference<T> d, T data, [SetOptions? o]) =>
      real.set(d, {...(data as Map<String, dynamic>), '_pending': true} as T);
  @override
  Future<void> commit() async {
    if (denied) {
      await Future.delayed(after);
      throw FirebaseException(plugin: 'firestore', code: 'permission-denied');
    }
    if (after > Duration.zero) {
      await Future.delayed(after);
      return real.commit();
    }
    await real.commit();
    await Completer<void>().future;
  }
}

DocumentReference<Map<String, dynamic>> _event(
  World w, [
  String id = 'bugun-1',
]) => w.inst.collection('events').doc(id);

DocumentReference<Map<String, dynamic>> _enrollment(World w, String sid) =>
    w.inst.collection('courses/bm305/enrollments').doc(sid);

/// Dersler sekmesi: gezinmenin altında, tek başına.
Widget _courses() => const Scaffold(
  body: DecoratedBox(
    decoration: BoxDecoration(gradient: screenGradient),
    child: UnderNav(child: CoursesScreen()),
  ),
);

const _bm305 = {
  'id': 'bm305',
  'code': 'BM305',
  'name': 'Nesnelerin İnterneti',
  'roomId': 'B204',
  'instructorUids': ['u-murat'],
  'schedule': [
    {'day': 2, 'start': '10:00', 'end': '12:40'},
  ],
};

void main() {
  loadFonts();

  Future<World> staff() => setUpWorld(staff: true);

  /// Bitmiş ders: kaydı olmayan Gelmedi.
  Future<World> finished() async {
    final w = await staff();
    await _event(w).update({'endAt': ts(now - 1000), 'status': 'closed'});
    return w;
  }

  /// Süresi geçmiş ders: salt okunur.
  Future<World> old() async {
    final w = await staff();
    await _event(w).update({
      'startAt': ts(now - 20 * day),
      'endAt': ts(now - 20 * day + 100 * min),
      'status': 'closed',
    });
    return w;
  }

  Future<World> big() async {
    final w = await staff();
    const first = [
      'Ali',
      'Ayşe',
      'Çağrı',
      'Işıl',
      'İpek',
      'Ömer',
      'Şule',
      'Ümit',
    ];
    const last = [
      'Yılmaz',
      'Kaya',
      'Çetin',
      'Işık',
      'İnce',
      'Öz',
      'Şen',
      'Uçar',
    ];
    final ids = <String>[];
    for (var i = 0; i < 180; i++) {
      final sid = 'n-20241${'$i'.padLeft(5, '0')}';
      ids.add(sid);
      await w.inst
          .collection('courses')
          .doc('bm305')
          .collection('enrollments')
          .doc(sid)
          .set({
            'instId': 'dpu',
            'studentId': sid,
            'name': '${first[i % 8]} ${last[i ~/ 8 % 8]} ${i ~/ 64 + 1}',
            'no': sid.substring(2),
            'status': 'active',
          });
    }
    await _event(w).update({'roster': FieldValue.arrayUnion(ids)});
    return w;
  }

  Future<World> stuck(Stream<Never> Function() s) async {
    final w = await staff();
    backend.fakeDb = StuckDb(s);
    return w;
  }

  Future<World> hanging() => stuck(() => StreamController<Never>().stream);
  Future<World> failing() => stuck(
    () => Stream.error(
      FirebaseException(plugin: 'firestore', code: 'unavailable'),
    ),
  );

  Future<World> offline() async {
    final w = await staff();
    await _event(w).collection('attendance').doc('n-2023123080').set({
      'instId': 'dpu',
      'studentId': 'n-2023123080',
      'source': 'manual',
      'listed': true,
      'status': 'present',
      'reason': 'Cihaz sorunu',
      'editedAt': ts(now),
      '_pending': true,
    });
    backend.fakeDb = OfflineDb(w.db);
    return w;
  }

  Future<void> type(WidgetTester t, String s) async {
    await t.pump();
    await t.enterText(find.byType(TextField).first, s);
    await settle(t, rounds: 2);
  }

  Future<void> openRow(WidgetTester t, String name) async {
    await type(t, name);
    await t.ensureVisible(find.text(name).last);
    await settle(t, rounds: 2);
    await t.tap(find.text(name).last);
    await settle(t);
  }

  group('yoklama listesi', () {
    Widget list() => const EventScreen(eventId: 'bugun-1');

    screen('45a-liste-ilk-bakis', list, world: staff);
    screen('45b-liste-bitti', list, world: finished, tall: 1500);
    screen('45c-liste-salt-okunur', list, world: old, tall: 1300);
    screen(
      '45d-liste-arama',
      list,
      world: staff,
      act: (t, _) => type(t, 'ışık'),
    );
    screen(
      '45e-liste-arama-bos',
      list,
      world: staff,
      act: (t, _) => type(t, 'Nazlı'),
    );
    screen(
      '45f-liste-suzgec',
      () => const EventScreen(eventId: 'bugun-1', initialFilter: Status.absent),
      world: staff,
    );
    screen(
      '45g-liste-kayinca',
      list,
      world: big,
      act: (t, _) =>
          t.drag(find.byType(CustomScrollView), const Offset(0, -1400)),
    );
    screen(
      '45h-liste-odak',
      () => const EventScreen(eventId: 'bugun-1', focusSid: 'n-2024100101'),
      world: big,
    );
    screen('45i-liste-yukleniyor', list, world: hanging);
    screen('45j-liste-hata', list, world: failing);
    screen(
      '45k-liste-internet-yok',
      list,
      world: offline,
      tall: 1500,
      act: (t, _) => t.pump(const Duration(seconds: 5)),
    );
    screen(
      '45l-liste-alinmadi',
      list,
      world: () async {
        final w = await setUpWorld(staff: true, lesson: Lesson.waiting);
        await _event(w).update({'status': 'closed', 'untaken': true});
        return w;
      },
    );
    screen(
      '45m-liste-iptal',
      () => const EventScreen(eventId: 'bm311-h4'),
      world: staff,
    );
    screen(
      '45n-liste-sirada',
      () => const EventScreen(eventId: 'bugun-2'),
      world: staff,
    );
    screen(
      '45o-liste-yok',
      () => const EventScreen(eventId: 'silinmis'),
      world: staff,
    );
    screen(
      '45p-istekler',
      list,
      world: () async {
        final w = await staff();
        for (final (sid, why, st) in [
          ('n-2023123091', 'wrong-record', 'open'),
          ('n-2023123118', 'excuse', 'open'),
          ('n-2023123011', 'excuse', 'fixed'),
        ]) {
          await _event(w).collection('requests').doc(sid).set({
            'reason': why,
            'status': st,
            'createdAt': ts(now),
          });
        }
        return w;
      },
      act: (t, _) => t.tap(find.text('Kapanan 1 istek')),
    );
  });

  group('düzeltme', () {
    Future<void> Function(WidgetTester, BuildContext) row(String name) =>
        (t, _) => openRow(t, name);
    Widget list() => const EventScreen(eventId: 'bugun-1');
    screen('46a-duzelt-istekten', list, world: staff, act: row('Onur Işık'));
    screen('46b-duzelt-bos', list, world: staff, act: row('Selin Güneş'));
    screen(
      '46c-duzelt-burda-olan',
      list,
      world: staff,
      act: row('Kerem Aydın'),
    );
    screen(
      '46d-duzelt-klavye',
      list,
      world: staff,
      act: (t, c) async {
        await openRow(t, 'Selin Güneş');
        await t.ensureVisible(find.text('Belgeli mazeret'));
        await t.tap(find.text('Belgeli mazeret'));
        t.view.viewInsets = const FakeViewPadding(bottom: 300 * 2);
        await t.showKeyboard(find.byType(TextField).last);
        await settle(t);
        // Not alanının tamamı Kaydet'in, Kaydet de klavyenin üstünde; açıklama satırı yer kaplamaz.
        final top = t.view.physicalSize.height / 2 - 300;
        final save = t.getRect(find.widgetWithText(BButton, 'Kaydet'));
        final note = t.getRect(find.byType(TextField).last);
        expect(note.bottom, lessThan(save.top));
        expect(save.bottom, lessThan(top));
        expect(find.textContaining('Düzeltme adınla saklanır'), findsNothing);
      },
    );
    screen(
      '46e-kaydedildi',
      list,
      world: staff,
      act: (t, _) async {
        await openRow(t, 'Onur Işık');
        await t.tap(find.text('Kaydet'));
      },
    );
  });

  group('dersler', () {
    screen('47a-dersler', _courses, world: staff);
    screen(
      '47b-dersler-cok',
      _courses,
      world: () async {
        final w = await staff();
        for (var i = 1; i <= 9; i++) {
          await w.inst.collection('courses').doc('bm40$i').set({
            'code': 'BM40$i',
            'name': 'Seçmeli Konular $i',
            'roomId': 'A10$i',
            'instructorUids': ['u-murat'],
            'schedule': [],
          });
        }
        return w;
      },
    );
    screen('47c-dersler-yukleniyor', _courses, world: hanging);
    screen('47d-dersler-hata', _courses, world: failing);
    screen(
      '47e-dersler-bos',
      _courses,
      world: () => setUpWorld(staff: true, empty: true),
    );
    screen(
      '48a-ders-ilk-bakis',
      () => const CourseScreen(course: _bm305),
      world: staff,
    );
    screen(
      '48b-ders-ogrenciler',
      () => const CourseScreen(course: _bm305),
      world: staff,
      act: (t, _) => t.tap(find.textContaining('Öğrenciler')),
      tall: 1400,
    );
    screen(
      '48c-ders-iptal-telafi',
      () => const CourseScreen(
        course: {
          'id': 'bm311',
          'code': 'BM311',
          'name': 'İşletim Sistemleri',
          'roomId': 'A201',
          'instructorUids': ['u-murat'],
        },
      ),
      world: () async {
        final w = await staff();
        await _event(w, 'bm311-h2').update({
          'untaken': true,
          'counts': {'present': 0, 'late': 0, 'excused': 0, 'roster': 14},
        });
        return w;
      },
      tall: 1500,
    );
    screen(
      '48d-ders-yukleniyor',
      () => const CourseScreen(course: _bm305),
      world: hanging,
    );
    screen(
      '48e-ders-hata',
      () => const CourseScreen(course: _bm305),
      world: failing,
    );
  });

  group('davranış', () {
    late World w;

    /// Ekranı açar, [body]'yi çalıştırır, bekleyen süreleri bitirir.
    void check(
      String name,
      Widget Function() build,
      Future<void> Function(WidgetTester t) body, {
      Future<World> Function()? world,
    }) => testWidgets(name, (t) async {
      t.view.physicalSize = const Size(390, 844) * 2;
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.runAsync(() async => w = await (world ?? staff)());
      await t.pumpWidget(MaterialApp(home: build()));
      await settle(t);
      await body(t);
      await t.pumpWidget(const SizedBox());
      tearDownWorld();
      await t.pump(const Duration(seconds: 15));
    });

    Future<Map<String, dynamic>> read(
      WidgetTester t,
      DocumentReference<Map<String, dynamic>> d,
    ) async => (await t.runAsync(() async => (await d.get()).data()))!;

    Widget list() => const EventScreen(eventId: 'bugun-1');
    const onur = 'n-2023123080';
    const selin = 'n-2023123091';

    test('arama ve sıra Türkçe', () {
      expect(matchesSearch('ışık', ['Onur Işık']), isTrue);
      expect(matchesSearch('IŞIK', ['Onur Işık']), isTrue);
      expect(matchesSearch('isik', ['Onur Işık']), isTrue);
      expect(matchesSearch('irem', ['İrem Şahin']), isTrue);
      expect(matchesSearch('nur dem', ['Ayşe Nur Demir']), isTrue);
      expect(matchesSearch('045', ['Elif Yıldız', '2023123045']), isTrue);
      expect(matchesSearch('kaya', ['Elif Yıldız', '2023123045']), isFalse);
      expect(
        ['Zeynep', 'İrem', 'Ömer', 'Çağrı', 'Işık', 'Can']..sort(trCompare),
        ['Can', 'Çağrı', 'Işık', 'İrem', 'Ömer', 'Zeynep'],
      );
    });

    test('yolda sayısı kaydı olmayanları aşmaz, makbuz 48 saatte düşer', () {
      EventView view(int end, {List<String> issued = const ['x', 'y', 'z']}) =>
          EventView(
            {
              'startAt': ts(end - 100 * min),
              'endAt': ts(end),
              'status': 'closed',
              'deviceIds': ['burda-007'],
              'roster': ['a', 'b', 'c'],
            },
            [
              {'id': 'a', 'listed': true, 'phoneKeyId': 'k'},
            ],
            const [],
            issued,
          );
      expect(view(now - hour).waiting, 2);
      expect(view(now - hour, issued: ['k', 'x']).waiting, 1);
      expect(view(now - 49 * hour).waiting, 0);
    });

    test('elle alınan ders kapanmadan da alınmış sayılır', () {
      EventView view(int end, [String? status]) => EventView(
        {
          'startAt': ts(end - 100 * min),
          'endAt': ts(end),
          'status': 'scheduled',
          'deviceIds': <String>[],
          'roster': ['a', 'b'],
        },
        [
          if (status != null)
            {'id': 'a', 'listed': true, 'source': 'manual', 'status': status},
        ],
        const [],
        const [],
      );
      Status? b(EventView v) => v.rows.firstWhere((r) => r.sid == 'b').status;
      expect(b(view(now - min, 'excused')), Status.absent);
      expect(b(view(now - min)), isNull);
    });

    test('derse eklenen öğrenci sayının iki yanına da girer', () {
      EventView view(bool listed, [String? status]) => EventView(
        {
          'startAt': ts(now - hour),
          'endAt': ts(now + hour),
          'deviceIds': ['burda-007'],
          'roster': ['a'],
        },
        [
          {'id': 'a', 'listed': true},
          {'id': 'b', 'listed': listed, 'status': ?status},
        ],
        const [],
        const [],
      );
      expect((view(false).came, view(false).roster), (1, 1));
      expect((view(true).came, view(true).roster), (2, 2));
      final gone = view(true, 'absent');
      expect((gone.came, gone.unseen.length, gone.roster), (1, 1, 2));
    });

    test('ders kodunda dönem yazmaz', () {
      expect(lessonCode({'courseId': 'bm305'}), 'BM305');
      expect(
        lessonCode({'courseId': 'bm305-2027-bahar', 'termId': '2027-bahar'}),
        'BM305',
      );
      // `today` cevabında dönem yoktur.
      expect(lessonCode({'courseId': 'bm-305-2027-bahar'}), 'BM-305');
    });

    test('ders kodu önce oturumdan okunur, eski oturumda kimlikten', () {
      const id = {'courseId': 'tur-101-2027-bahar', 'termId': '2027-bahar'};
      expect(lessonCode({...id, 'code': 'TÜR 101'}), 'TÜR 101');
      expect(lessonCode({...id, 'code': null}), 'TUR-101');
      expect(lessonCode(id), 'TUR-101');
    });

    test('makbuzu gelen "Gelmedi" kaydı artık elle sayılmaz', () {
      bool manual(Map<String, dynamic> att) => EventView(
        {
          'startAt': ts(now - hour),
          'endAt': ts(now + hour),
          'deviceIds': ['burda-007'],
          'roster': ['a'],
        },
        [
          {'id': 'a', 'listed': true, ...att},
        ],
        const [],
        const [],
      ).rows.single.manual;
      const old = {'source': 'app', 'reason': 'Diğer'};
      expect(manual({...old, 'status': null}), isFalse);
      expect(manual({...old, 'status': 'late'}), isTrue);
      expect(manual({'source': 'manual', 'status': 'absent'}), isTrue);
    });

    check('yolda makbuz varken kaydı olmayan Gelmedi görünmez', list, (
      t,
    ) async {
      expect(find.text('2 yolda'), findsOneWidget);
      // Sayı kesinleşmeden oran yazılmaz.
      expect(find.textContaining('Devam %'), findsNothing);
      expect(find.bySemanticsLabel('Kayıt yok, 6 öğrenci'), findsOneWidget);
      expect(find.text('Gelmedi'), findsNothing);
      await openRow(t, 'Selin Güneş');
      final sheet = find.byType(SheetFrame);
      expect(
        find.descendant(of: sheet, matching: find.text('Kayıt yok')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.byType(StatusChip)),
        findsNothing,
      );
    }, world: finished);

    check(
      'yolda makbuz kalmayınca kaydı olmayan Gelmedi olur',
      list,
      (t) async {
        expect(find.textContaining('yolda'), findsNothing);
        expect(find.textContaining('Devam %'), findsOneWidget);
        expect(find.bySemanticsLabel('Gelmedi, 6 öğrenci'), findsOneWidget);
      },
      world: () async {
        final w = await finished();
        for (final k in ['y1', 'y2']) {
          await _event(w).collection('issued').doc(k).delete();
        }
        return w;
      },
    );

    check('kim yok süzgeci kaydırmadan görünür', list, (t) async {
      final pill = t.getRect(find.bySemanticsLabel('Kayıt yok, 6 öğrenci'));
      expect(pill.right, lessThan(390));
      expect(find.text('Canlı'), findsOneWidget);
    });

    check(
      'yüklenmemiş derste yoklama açık denmez',
      list,
      (t) async {
        expect(find.text('Yüklenmedi'), findsOneWidget);
        expect(find.text('Canlı'), findsNothing);
      },
      world: () => setUpWorld(staff: true, lesson: Lesson.waiting),
    );

    check(
      'liste kayınca geri düğmesi aramanın yanında kalır',
      () => Builder(
        builder: (c) => TextButton(
          onPressed: () => Navigator.of(
            c,
          ).push(MaterialPageRoute<void>(builder: (_) => list())),
          child: const Text('aç'),
        ),
      ),
      (t) async {
        await t.tap(find.text('aç'));
        await settle(t);
        final back = find.bySemanticsLabel('Geri');
        expect(back, findsOneWidget);
        await t.showKeyboard(find.byType(TextField).first);
        final focus = FocusManager.instance.primaryFocus;
        final scroll = Scrollable.of(
          t.element(find.byType(PersonRow).first),
        ).position;
        // Üst satır kaymış, arama henüz tepeye varmamış: geri düğmesi yine var ve tek.
        scroll.jumpTo(90);
        await settle(t, rounds: 2);
        expect(back.hitTestable(), findsOneWidget);
        scroll.jumpTo(700);
        await settle(t, rounds: 2);
        // Aynı arama alanı: odak ve klavye kaybolmaz.
        expect(FocusManager.instance.primaryFocus, focus);
        expect(back.hitTestable(), findsOneWidget);
        expect(
          t.getCenter(back.hitTestable()).dy,
          closeTo(t.getCenter(find.byType(SearchBox)).dy, 1),
        );
        await t.tap(back.hitTestable());
        await settle(t);
        expect(find.text('aç'), findsOneWidget);
      },
      world: big,
    );

    check(
      'hafta sayısının paydası listede olan herkestir',
      () => const CourseScreen(course: _bm305),
      (t) async {
        // Listesi 14 kişi olan derse iki öğrenci eklenmiş.
        expect(find.bySemanticsLabel(RegExp('16 öğrenciden 16')), findsOne);
      },
      world: () async {
        final w = await staff();
        await _event(w, 'bm305-h1').update({
          'counts': {
            'present': 16,
            'late': 0,
            'absent': 0,
            'excused': 0,
            'roster': 14,
          },
        });
        return w;
      },
    );

    // Alınmadı kararını sunucu dersi kapatırken verir: o âna kadar elle alınmış yoklama buradan bilinmez.
    for (final (status, word) in [
      ('scheduled', 'Sayılıyor'),
      ('closed', 'Yoklama alınmadı'),
    ]) {
      check(
        'biten derste $status iken $word',
        () => const CourseScreen(course: _bm305),
        (t) async {
          expect(find.text(word), findsOneWidget);
        },
        world: () async {
          final w = await setUpWorld(staff: true, lesson: Lesson.waiting);
          await _event(w).update({
            'endAt': ts(now - 1000),
            'status': status,
            if (status == 'closed') 'untaken': true,
          });
          return w;
        },
      );
    }

    check('arama ve süzgeç satırları daraltır', list, (t) async {
      await type(t, 'irem');
      expect(find.text('İrem Şahin'), findsOneWidget);
      expect(find.text('Kerem Aydın'), findsNothing);
      await t.tap(find.bySemanticsLabel('Aramayı temizle'));
      await settle(t, rounds: 2);
      final late = find.bySemanticsLabel('Geç, 1 öğrenci');
      await t.ensureVisible(late);
      await t.tap(late);
      await settle(t, rounds: 2);
      expect(find.text('Emir Kılıç'), findsOneWidget);
      expect(find.text('Kerem Aydın'), findsNothing);
      // Süzgecin dışında kalan öğrenci aranınca öbür yerde olduğu söylenir.
      await type(t, 'kerem');
      await t.tap(find.text('Bütün listede göster'));
      await settle(t, rounds: 2);
      expect(find.text('Kerem Aydın'), findsOneWidget);
    });

    check('sebep seçilmeden kaydedilmez; Mazeretli sebebini getirir', list, (
      t,
    ) async {
      final att = _event(w).collection('attendance').doc('n-2023123091');
      await openRow(t, 'Selin Güneş');
      expect(find.text('Kaydetmek için sebebi seç.'), findsOneWidget);
      await t.tap(find.text('Kaydet'));
      await settle(t, rounds: 2);
      expect((await t.runAsync(att.get))!.exists, isFalse);
      await t.tap(find.text('Mazeretli').last);
      await settle(t, rounds: 2);
      await t.tap(find.text('Kaydet'));
      await settle(t);
      final a = await read(t, att);
      expect(a['status'], 'excused');
      expect(a['reason'], 'Belgeli mazeret');
      expect(a['source'], 'manual');
      expect(a['editedBy'], 'u-murat');
      expect(find.text('Selin Güneş: Mazeretli'), findsOneWidget);
    });

    check('istekten gelen düzeltme isteği de kapatır', list, (t) async {
      await t.tap(find.text('Düzelt'));
      await settle(t);
      // Kendiliğinden gelen sebep, kaydetmeden önce düğmenin altında da yazar.
      expect(
        find.text('Sebep: Cihaz sorunu. Kaydedince istek de kapanır.'),
        findsOneWidget,
      );
      await t.tap(find.text('Kaydet'));
      await settle(t);
      final a = await read(t, _event(w).collection('attendance').doc(onur));
      expect((a['status'], a['reason']), ('present', 'Cihaz sorunu'));
      final q = await read(t, _event(w).collection('requests').doc(onur));
      expect(q['status'], 'fixed');
    });

    check('Kapat geri alınabilir, süre dolunca yazılır', list, (t) async {
      final req = _event(w).collection('requests').doc(onur);
      await t.tap(find.text('Kapat'));
      await settle(t, rounds: 2);
      expect(find.text('Kapat'), findsNothing);
      await t.tap(find.text('Geri al'));
      await settle(t, rounds: 2);
      expect(find.text('Kapat'), findsOneWidget);
      await t.pump(const Duration(seconds: 6));
      expect((await read(t, req))['status'], 'open');
      await t.tap(find.text('Kapat'));
      await t.pump(const Duration(seconds: 6));
      await settle(t, rounds: 2);
      expect((await read(t, req))['status'], 'closed');
    });

    check('kapatılan istek düzeltme kutusunda açık sayılmaz', list, (t) async {
      await t.tap(find.text('Kapat'));
      await settle(t, rounds: 2);
      await openRow(t, 'Onur Işık');
      expect(find.textContaining('istek de kapanır'), findsNothing);
      await t.pump(const Duration(seconds: 6));
      await t.tap(find.text('Diğer'));
      await settle(t, rounds: 1);
      await t.tap(find.text('Kaydet'));
      await settle(t);
      final q = await read(t, _event(w).collection('requests').doc(onur));
      expect(q['status'], 'closed');
      final a = await read(t, _event(w).collection('attendance').doc(onur));
      expect(a['status'], 'present');
    });

    check('kaydederken kapatılan kutunun reddi bildirimle söylenir', list, (
      t,
    ) async {
      backend.fakeDb = OfflineDb(
        w.db,
        denied: true,
        after: const Duration(seconds: 2),
      );
      await openRow(t, 'Selin Güneş');
      await t.tap(find.text('Diğer'));
      await settle(t, rounds: 1);
      await t.tap(find.text('Kaydet'));
      await t.pump(const Duration(milliseconds: 100));
      Navigator.of(t.element(find.byType(SheetFrame))).pop();
      await settle(t, rounds: 2);
      expect(find.text('Kaydet'), findsNothing);
      await t.pump(const Duration(seconds: 2));
      await settle(t, rounds: 2);
      expect(
        find.textContaining('Selin Güneş kaydedilemedi: düzeltme süresi'),
        findsOneWidget,
      );
    });

    // Kutu kapanırken gelen cevap: liste yerinde kalır, ret yine söylenir.
    for (final denied in [false, true]) {
      check(
        'kapanma canlandırması sürerken gelen ${denied ? 'ret' : 'onay'}',
        () => Builder(
          builder: (c) => TextButton(
            onPressed: () => Navigator.of(
              c,
            ).push(MaterialPageRoute<void>(builder: (_) => list())),
            child: const Text('aç'),
          ),
        ),
        (t) async {
          await t.tap(find.text('aç'));
          await settle(t);
          backend.fakeDb = OfflineDb(
            w.db,
            denied: denied,
            after: const Duration(milliseconds: 150),
          );
          await openRow(t, 'Selin Güneş');
          await t.tap(find.text('Diğer'));
          await settle(t, rounds: 1);
          await t.tap(find.text('Kaydet'));
          await t.pump(const Duration(milliseconds: 100));
          Navigator.of(t.element(find.byType(SheetFrame))).pop();
          for (var i = 0; i < 12; i++) {
            await t.pump(const Duration(milliseconds: 25));
          }
          await settle(t);
          expect(find.byType(EventScreen), findsOneWidget);
          expect(find.text('Kaydet'), findsNothing);
          expect(
            find.textContaining('Selin Güneş kaydedilemedi'),
            denied ? findsOneWidget : findsNothing,
          );
        },
      );
    }

    check('kutu açıkken gelen makbuzun kaydı silinmez', list, (t) async {
      await openRow(t, 'Selin Güneş');
      final a = _event(w).collection('attendance').doc(selin);
      await t.runAsync(
        () => a.set({
          'instId': 'dpu',
          'studentId': selin,
          'source': 'app',
          'listed': true,
          'deviceTime': ts(liveStart),
          'phoneKeyId': 'k',
          'receipt': 'r',
        }),
      );
      await settle(t);
      await t.tap(find.text('Diğer'));
      await settle(t, rounds: 1);
      await t.tap(find.text('Kaydet'));
      await settle(t);
      final d = await read(t, a);
      expect((d['receipt'], d['phoneKeyId'], d['source']), ('r', 'k', 'app'));
      expect(d['reason'], 'Diğer');
      // Düzeltme izi, kutunun açıldığı andaki değil yazılan kaydın durumunu söyler.
      final edits = await t.runAsync(() => a.collection('edits').get());
      expect(edits!.docs.single['from'], 'present');
    });

    testWidgets('düzeltme izinin eski durumu listeye bakar', (t) async {
      await t.runAsync(() async {
        w = await staff();
        // Öğrenci listede değil; kaydı, kaydı yok sanılırken gelmiş.
        final a = _event(w).collection('attendance').doc('n-2021120077');
        final e = {'id': 'bugun-1', ...(await _event(w).get()).data()!};
        await correct(e, a.id, null, to: 'present', reason: 'Diğer');
        final edits = await a.collection('edits').get();
        expect(edits.docs.single['from'], 'unlisted');
      });
      tearDownWorld();
    });

    check(
      'adı bilinmeyen öğrencinin kaydına "Adı yok" yazılmaz',
      list,
      (t) async {
        await openRow(t, noName);
        await t.tap(find.text('Diğer'));
        await settle(t, rounds: 1);
        await t.tap(find.text('Kaydet'));
        await settle(t);
        final a = await read(t, _event(w).collection('attendance').doc('s-9'));
        expect((a['status'], a['name'], a['no']), ('present', null, null));
      },
      world: () async {
        final w = await staff();
        await _event(w).update({
          'roster': FieldValue.arrayUnion(['s-9']),
        });
        return w;
      },
    );

    // Başka bölümün yöneticisi kendi dersinde yalnız öğretmendir (kurallar: manages).
    for (final (dept, can) in [('mat', false), ('bm', true)]) {
      check(
        'süresi geçmiş derste $dept bölümünün yöneticisi ${can ? 'düzeltir' : 'düzeltemez'}',
        list,
        (t) async {
          expect(
            find.textContaining('Düzeltme süresi doldu'),
            can ? findsNothing : findsOneWidget,
          );
        },
        world: () async {
          final w = await old();
          Session.instance.claims = {
            'inst': 'dpu',
            'roles': ['instructor', 'dept_admin'],
            'depts': [dept],
          };
          return w;
        },
      );
    }

    check(
      'kurum belgesi okunamazsa düzeltme süresi 14 gündür',
      list,
      (t) async {
        expect(find.textContaining('Düzeltme süresi doldu'), findsOneWidget);
      },
      world: () async {
        final w = await old();
        backend.fakeDb = _NoInstDb(w.db);
        return w;
      },
    );

    test(
      'iki rolün dersleri birlikte gelir, kodlar Türkçe sıralanır',
      () async {
        w = await staff();
        addTearDown(tearDownWorld);
        Session.instance.claims = {
          'inst': 'dpu',
          'roles': ['instructor', 'dept_admin'],
          'depts': ['dil'],
        };
        for (final (id, code) in [('ing', 'İNG 101'), ('tur', 'TÜR 101')]) {
          await w.inst.collection('courses').doc(id).set({
            'code': code,
            'departmentId': 'dil',
            'instructorUids': [],
          });
        }
        await w.inst.collection('events').doc('dil-1').set({
          'courseId': 'ing',
          'departmentId': 'dil',
          'instructorUids': [],
          'startAt': ts(now),
        });
        // İlk cevap yarım liste değildir.
        final l = await watchCourses().first;
        expect(l.map((c) => c['code']), [
          'BM305',
          'BM307',
          'BM311',
          'İNG 101',
          'MAT201',
          'TÜR 101',
        ]);
        final e = await watchEventsBetween(now - hour, now + hour).first;
        expect(e.map((x) => x['id']), containsAll(['bugun-1', 'dil-1']));
      },
    );

    test(
      'iki rolden birinin sorgusu düşerse ötekinin dersleri yine gelir',
      () async {
        w = await staff();
        addTearDown(tearDownWorld);
        Session.instance.claims = {
          'inst': 'dpu',
          'roles': ['instructor', 'dept_admin'],
          'depts': ['bm'],
        };
        final courses = w.inst.collection('courses');
        backend.fakeDb = StuckDb(
          () => Stream.error('ret'),
          query: (f) => f == 'departmentId' ? courses : null,
        );
        expect(watchCourses(), emitsInOrder([emitsError('ret'), hasLength(4)]));
        backend.fakeDb = StuckDb(() => Stream.error('ret'));
        final all = <Object>[];
        final sub = watchCourses().listen(all.add, onError: all.add);
        await pumpEventQueue();
        expect(all, ['ret', 'ret']);
        await sub.cancel();

        // Öteki sorgu boş dönerse "dersin yok" denmez, hata durur.
        final none = w.inst.collection('bos');
        backend.fakeDb = StuckDb(
          () => Stream.error('ret'),
          query: (f) => f == 'departmentId' ? none : null,
        );
        all.clear();
        final empty = watchCourses().listen(all.add, onError: all.add);
        await pumpEventQueue();
        expect(all, isNotEmpty);
        expect(all, everyElement('ret'));
        await empty.cancel();
      },
    );

    for (final (name, build, title, lie) in [
      ('dersler', _courses, 'Derslerin yüklenemedi', 'Henüz dersin yok'),
      (
        'haftalar',
        () => const CourseScreen(course: _bm305),
        'Haftalar yüklenemedi',
        'Henüz hafta yok',
      ),
    ]) {
      check(
        'internet yok, telefonda kopyası da yok: $name yok denmez',
        build,
        (t) async {
          expect(find.text(lie), findsNothing);
          await t.pump(const Duration(seconds: 5));
          await settle(t, rounds: 1);
          expect(find.text(title), findsOneWidget);
          expect(find.text(lie), findsNothing);
        },
        world: () async {
          final w = await staff();
          backend.fakeDb = StuckDb(
            () => StreamController<Never>().stream,
            query: (_) => _Uncached(),
          );
          return w;
        },
      );
    }

    check('internet yokken kaydedince kutu kapanır, satır bekler', list, (
      t,
    ) async {
      backend.fakeDb = OfflineDb(w.db);
      await openRow(t, 'Selin Güneş');
      await t.tap(find.text('Diğer'));
      await settle(t, rounds: 1);
      await t.tap(find.text('Kaydet'));
      await t.pump(const Duration(seconds: 4));
      await settle(t);
      expect(find.text('Kaydet'), findsNothing);
      expect(find.textContaining('telefonda bekliyor'), findsOneWidget);
      expect(find.text('Telefonda, internet gelince gidecek'), findsOneWidget);
    });

    check('yazım reddedilince kutu açık kalır, nedenini söyler', list, (
      t,
    ) async {
      backend.fakeDb = OfflineDb(w.db, denied: true);
      await openRow(t, 'Selin Güneş');
      await t.tap(find.text('Diğer'));
      await settle(t, rounds: 1);
      await t.tap(find.text('Kaydet'));
      await settle(t);
      expect(
        find.text('Kaydedilemedi: düzeltme süresi geçmiş ya da yetkin yok.'),
        findsOneWidget,
      );
      expect(find.text('Kaydet'), findsOneWidget);
    });

    check(
      'adı olmayan öğrenci numarasıyla bulunur',
      list,
      (t) async {
        await type(t, '2024555');
        expect(find.text(noName), findsOneWidget);
      },
      world: () async {
        final w = await staff();
        await w.inst
            .collection('courses')
            .doc('bm305')
            .collection('enrollments')
            .doc('n-2024555001')
            .set({
              'instId': 'dpu',
              'studentId': 'n-2024555001',
              'no': '2024555001',
              'status': 'active',
            });
        await _event(w).update({
          'roster': FieldValue.arrayUnion(['n-2024555001']),
        });
        return w;
      },
    );

    check('Derse ekle', list, (t) async {
      await t.ensureVisible(find.text('Derse ekle'));
      await settle(t, rounds: 1);
      await t.tap(find.text('Derse ekle'));
      await settle(t);
      expect(find.text('Derse ekle'), findsNothing);
      final a = await read(
        t,
        _event(w).collection('attendance').doc('n-2021120077'),
      );
      expect(a['listed'], true);
      final e = await read(t, _enrollment(w, 'n-2021120077'));
      expect(
        (e['status'], e['name'], e['no']),
        ('active', 'Yusuf Tekin', '2021120077'),
      );
      expect((e['departmentId'], e['kind']), ('bm', null));
    });

    check(
      'dersi bırakan yeniden eklenince adı, bölümü ve türü kalır',
      list,
      (t) async {
        await t.ensureVisible(find.text('Derse ekle'));
        await settle(t, rounds: 1);
        await t.tap(find.text('Derse ekle'));
        await settle(t);
        final e = await read(t, _enrollment(w, 'n-2021120077'));
        expect(e['status'], 'active');
        expect(
          (e['name'], e['no'], e['departmentId'], e['kind']),
          ('Yusuf Can Tekin', '2021120077', 'mat', 'erasmus'),
        );
      },
      world: () async {
        final w = await staff();
        await _enrollment(w, 'n-2021120077').set({
          'instId': 'dpu',
          'studentId': 'n-2021120077',
          'name': 'Yusuf Can Tekin',
          'no': '2021120077',
          'departmentId': 'mat',
          'status': 'dropped',
          'kind': 'erasmus',
          'source': 'manual',
        });
        // Kayıtta ad ve numara olmayabilir (öğrenci belgesi eksik).
        await _event(w).collection('attendance').doc('n-2021120077').update({
          'name': null,
          'no': null,
        });
        return w;
      },
    );

    check(
      'odaktaki öğrencinin satırı 180 kişide görünür',
      () => const EventScreen(eventId: 'bugun-1', focusSid: 'n-2024100101'),
      (t) async {
        final name = find.text('Ömer İnce 2');
        expect(name.hitTestable(), findsOneWidget);
      },
      world: big,
    );

    check('hatadan sonra Tekrar dene yeniden abone olur', list, (t) async {
      expect(find.text('Liste yüklenemedi'), findsOneWidget);
      backend.fakeDb = w.db;
      await t.tap(find.text('Tekrar dene'));
      await settle(t);
      expect(find.text('Nesnelerin İnterneti'), findsOneWidget);
    }, world: failing);
  });
}
