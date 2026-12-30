import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../backend.dart' show db, institution;
import '../session.dart';
import '../staff/data.dart' show Doc, ms;

// Öğrencinin kendi verisi (kurallar öğrenciye yalnızca kendisininkini verir):
//   ders kayıtları   collectionGroup enrollments (instId, studentId)
//   dersler          courses/{id} (kayıtlı olduğu)
//   devam özeti      students/{sid}/courses/{courseId} (summarize yazar)
//   oturumlar        events (roster array-contains sid)
//   yoklamaları      collectionGroup attendance (instId, studentId)
//   öğretmene bildir events/{id}/requests/{sid}

FirebaseFirestore get _db => db;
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

DocumentReference<Doc> _request(String eventId) =>
    _inst.collection('events').doc(eventId).collection('requests').doc(_sid);

/// Öğretmene bildir: isteği oturumun requests'ine yazar. true: sunucuya ulaştı. false: internet yok, istek telefonda
/// bekliyor ve internet gelince kendiliğinden gider; sonradan reddedilirse [onLate] çağrılır. Ret hata fırlatır.
Future<bool> sendRequest(
  String eventId,
  String reason,
  String? note, {
  void Function(Object error)? onLate,
}) async {
  final write = _request(eventId).set({
    'reason': reason,
    'note': (note ?? '').trim().isEmpty ? null : note!.trim(),
    'createdAt': FieldValue.serverTimestamp(),
    'status': 'open',
  });
  var late = false;
  final done = write.then((_) => true).catchError((Object e) {
    if (!late) throw e;
    onLate?.call(e);
    return false;
  });
  return done.timeout(
    const Duration(seconds: 4),
    onTimeout: () {
      late = true;
      return false;
    },
  );
}

/// Öğrencinin bu derse gönderdiği istek. pending: henüz telefonda, internet bekliyor.
typedef MyRequest = ({Doc req, bool pending});

/// İstek yoksa null; öğretmen kapatınca ya da düzeltince de gelir (status: open | closed | fixed).
Stream<MyRequest?> watchMyRequest(String eventId) => _request(eventId)
    .snapshots(includeMetadataChanges: true)
    .map(
      (s) => s.exists
          ? (req: s.data()!, pending: s.metadata.hasPendingWrites)
          : null,
    );

/// Kurumun yoklama ağları (network/current): numara, ad ve şifre. Firestore telefonda saklar; öğrenci internetsiz
/// sınıfta da cihazı seçip bağlanabilir. Bir kez okunması yeter, onun için Bugün ekranı açılıştan beri dinler.
typedef Net = ({int no, String ssid, String psk, String id});

Stream<List<Net>> watchNetwork() => _inst
    .collection('network')
    .doc('current')
    .snapshots()
    .map(
      (d) => [
        for (final a
            in (d.data()?['aps'] as List? ?? const []).whereType<Map>())
          if (a['no'] is num &&
              RegExp(r'^burda-\d{3}$').hasMatch('${a['ssid']}'))
            (
              no: (a['no'] as num).toInt(),
              ssid: '${a['ssid']}',
              psk: '${a['psk'] ?? ''}',
              id: '${a['deviceId'] ?? a['ssid']}',
            ),
      ]..sort((a, b) => a.no - b.no),
    );

const requestReasons = [
  (
    'cannot-connect',
    'Sınıftayım, bağlanamadım',
    'Öğretmenin seni sınıfta görüp elle işleyebilir',
  ),
  (
    'wrong-record',
    'Kaydım yanlış görünüyor',
    'Örneğin Burda yerine Geç yazıyor',
  ),
  ('excuse', 'Mazeretim var', 'Belgeni bölümüne ver; buradan belge gitmez'),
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

/// Dersler, oturumlar ve yoklamalar ilk cevabını vermeden yaymaz: eksik veri "Gelmedi" gibi görünmesin.
/// Birinin hatası akışın hatasıdır. Devam özetleri beklenmez (yoksa ekran "henüz hesaplanmadı" der).
Stream<MyData> watchMyData() {
  late final StreamController<MyData> c;
  List<Doc>? courses;
  List<Doc>? events;
  Map<String, Doc>? att;
  var sums = <String, Doc>{};
  final subs = <StreamSubscription>[];
  void emit() {
    if (courses != null && events != null && att != null) {
      c.add(MyData(courses!, events!, att!, sums));
    }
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
          }, onError: c.addError),
        )
        ..add(
          watchMyAttendance().listen((v) {
            att = v;
            emit();
          }, onError: c.addError),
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
