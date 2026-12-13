import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../backend.dart' show institution;
import '../session.dart';
import '../staff/data.dart' show Doc, ms;

// Öğrencinin kendi verisi (kurallar öğrenciye yalnızca kendisininkini verir):
//   ders kayıtları   collectionGroup enrollments (instId, studentId)
//   dersler          courses/{id} (kayıtlı olduğu)
//   devam özeti      students/{sid}/courses/{courseId} (summarize yazar)
//   oturumlar        events (roster array-contains sid)
//   yoklamaları      collectionGroup attendance (instId, studentId)
//   öğretmene bildir events/{id}/requests/{sid}

FirebaseFirestore get _db => FirebaseFirestore.instance;
DocumentReference<Doc> get _inst =>
    _db.collection('institutions').doc(institution);
String get _sid => Session.instance.sid!;

/// Kayıtlı olduğu dersler: kaydın (enrollment) alanları ve dersin kendisi (`course`).
Stream<List<Doc>> watchMyCourses() => _db
    .collectionGroup('enrollments')
    .where('instId', isEqualTo: institution)
    .where('studentId', isEqualTo: _sid)
    .snapshots()
    .asyncMap((s) async {
      final out = <Doc>[];
      for (final d in s.docs) {
        final courseId = d.reference.parent.parent!.id;
        Doc? course;
        try {
          final c = await _inst.collection('courses').doc(courseId).get();
          course = c.data();
        } catch (_) {}
        out.add({
          'id': courseId,
          'enrollment': d.data(),
          'course': course ?? const {},
        });
      }
      out.sort(
        (a, b) => _firstSlot(
          a['course'] as Doc,
        ).compareTo(_firstSlot(b['course'] as Doc)),
      );
      return out;
    });

/// Haftanın ilk dersi (sıralama için): "2-10:00".
String _firstSlot(Doc c) {
  final s = (c['schedule'] as List? ?? const []).cast<Map>();
  if (s.isEmpty) return '9';
  final f = s.reduce(
    (a, b) =>
        '${a['day']}-${a['start']}'.compareTo('${b['day']}-${b['start']}') <= 0
        ? a
        : b,
  );
  return '${f['day']}-${f['start']}';
}

Stream<Map<String, Doc>> watchMySummaries() => _inst
    .collection('students')
    .doc(_sid)
    .collection('courses')
    .snapshots()
    .map((s) => {for (final d in s.docs) d.id: d.data()});

/// Listesinde olduğu oturumlar (bütün dersler), başlangıca göre.
Stream<List<Doc>> watchMyEvents() => _inst
    .collection('events')
    .where('roster', arrayContains: _sid)
    .orderBy('startAt')
    .snapshots()
    .map(
      (s) => [
        for (final d in s.docs) {'id': d.id, ...d.data()},
      ],
    );

/// Yoklama kayıtları: oturum kimliği → kayıt.
Stream<Map<String, Doc>> watchMyAttendance() => _db
    .collectionGroup('attendance')
    .where('instId', isEqualTo: institution)
    .where('studentId', isEqualTo: _sid)
    .snapshots()
    .map(
      (s) => {for (final d in s.docs) d.reference.parent.parent!.id: d.data()},
    );

/// Öğrencinin kendi belgesi: numara, telefonlar (phones: keyId, label, pairedAt, removedAt).
Stream<Doc?> watchMyStudent() =>
    _inst.collection('students').doc(_sid).snapshots().map((s) => s.data());

/// Öğretmene bildir: isteği oturumun requests'ine yazar. İnternet yoksa Firestore telefonda bekletir.
Future<void> sendRequest(String eventId, String reason, String? note) => _inst
    .collection('events')
    .doc(eventId)
    .collection('requests')
    .doc(_sid)
    .set({
      'reason': reason,
      'note': (note ?? '').trim().isEmpty ? null : note!.trim(),
      'createdAt': FieldValue.serverTimestamp(),
      'status': 'open',
    });

/// Bu derse gönderilmiş istek (yoksa null). İnternet yoksa telefondaki kopyadan okunur.
Future<Doc?> myRequest(String eventId) async {
  final d = await _inst
      .collection('events')
      .doc(eventId)
      .collection('requests')
      .doc(_sid)
      .get();
  return d.data();
}

const requestReasons = [
  (
    'cannot-connect',
    'Sınıftayım, bağlanamadım',
    'Öğretmen seni listede görür, elle ekler',
  ),
  ('wrong-record', 'Kaydım yanlış görünüyor', 'ör. Burda yerine Geç'),
  ('excuse', 'Mazeretim var', 'Belgeni bölümüne ver, burda belge almaz'),
];

/// Üç akışı birlikte dinler: dersler, oturumlar, yoklamalar, özetler.
class MyData {
  MyData(this.courses, this.events, this.attendance, this.summaries);
  final List<Doc> courses;
  final List<Doc> events;
  final Map<String, Doc> attendance;
  final Map<String, Doc> summaries;

  List<Doc> eventsOf(String courseId) =>
      events.where((e) => e['courseId'] == courseId).toList();
}

Stream<MyData> watchMyData() {
  late final StreamController<MyData> c;
  List<Doc>? courses;
  var events = <Doc>[];
  var att = <String, Doc>{};
  var sums = <String, Doc>{};
  final subs = <StreamSubscription>[];
  void emit() {
    if (courses != null) c.add(MyData(courses!, events, att, sums));
  }

  c = StreamController<MyData>(
    onListen: () {
      subs
        ..add(
          watchMyCourses().listen((v) {
            courses = v;
            emit();
          }, onError: c.addError),
        )
        ..add(
          watchMyEvents().listen((v) {
            events = v;
            emit();
          }, onError: (_) {}),
        )
        ..add(
          watchMyAttendance().listen((v) {
            att = v;
            emit();
          }, onError: (_) {}),
        )
        ..add(
          watchMySummaries().listen((v) {
            sums = v;
            emit();
          }, onError: (_) {}),
        );
    },
    onCancel: () async {
      for (final s in subs) {
        await s.cancel();
      }
    },
  );
  return c.stream;
}

int startOf(Doc e) => ms(e['startAt']);
