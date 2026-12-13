import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../backend.dart' show institution;
import '../session.dart';

// Öğretmen ekranlarının verisi: web panelinin src/data.js ve src/format.js'iyle aynı sorgular ve kurallar.
// Kurallar listeyi ancak sorgu yetkiyi kanıtlıyorsa verir: kurum yöneticisi her şeyi, öğretmen instructorUids'inde
// olduklarını, bölüm yöneticisi bölümlerininkini sorgular.

typedef Doc = Map<String, dynamic>;

FirebaseFirestore get _db => FirebaseFirestore.instance;
DocumentReference<Doc> get _inst =>
    _db.collection('institutions').doc(institution);
String get _uid => FirebaseAuth.instance.currentUser!.uid;

Doc _doc(DocumentSnapshot<Doc> d) => {'id': d.id, ...?d.data()};

bool get _instAdmin =>
    Session.instance.claims['admin'] == true ||
    Session.instance.roles.contains('inst_admin');

/// Rolüne göre sorgular; birden çok rolün sonuçları kimliğe göre birleşir.
List<Query<Doc>> _scoped(String name, Query<Doc> Function(Query<Doc>) extra) {
  final col = _inst.collection(name);
  if (_instAdmin) return [extra(col)];
  final roles = Session.instance.roles;
  final qs = <Query<Doc>>[];
  if (roles.contains('instructor')) {
    qs.add(extra(col.where('instructorUids', arrayContains: _uid)));
  }
  final depts = (Session.instance.claims['depts'] as List? ?? const [])
      .whereType<String>()
      .take(30)
      .toList();
  if (roles.contains('dept_admin') && depts.isNotEmpty) {
    qs.add(extra(col.where('departmentId', whereIn: depts)));
  }
  return qs;
}

/// Birden çok sorguyu dinler; birleşik ve sıralı liste akar.
Stream<List<Doc>> _watchMany(List<Query<Doc>> qs, int Function(Doc, Doc) sort) {
  if (qs.isEmpty) return Stream.value(const []);
  late final StreamController<List<Doc>> c;
  final parts = List<Map<String, Doc>>.generate(qs.length, (_) => {});
  final subs = <StreamSubscription>[];
  c = StreamController<List<Doc>>(
    onListen: () {
      for (var i = 0; i < qs.length; i++) {
        subs.add(
          qs[i].snapshots().listen((s) {
            parts[i] = {for (final d in s.docs) d.id: _doc(d)};
            final all = <String, Doc>{for (final p in parts) ...p};
            c.add(all.values.toList()..sort(sort));
          }, onError: c.addError),
        );
      }
    },
    onCancel: () async {
      for (final s in subs) {
        await s.cancel();
      }
    },
  );
  return c.stream;
}

int ms(Object? t) =>
    t is Timestamp ? t.millisecondsSinceEpoch : (t is int ? t : 0);
int _byStart(Doc a, Doc b) => ms(a['startAt']) - ms(b['startAt']);

Stream<List<Doc>> watchEventsBetween(int from, int to) => _watchMany(
  _scoped(
    'events',
    (q) => q
        .where(
          'startAt',
          isGreaterThanOrEqualTo: Timestamp.fromMillisecondsSinceEpoch(from),
        )
        .where('startAt', isLessThan: Timestamp.fromMillisecondsSinceEpoch(to)),
  ),
  _byStart,
);

Stream<List<Doc>> watchCourses() => _watchMany(
  _scoped('courses', (q) => q),
  (a, b) => '${a['code']}'.compareTo('${b['code']}'),
);

/// Yalnızca courseId süzgeci kurallarda öğretmenin yetkisini kanıtlamaz; rol süzgeci de eklenir, sıralama istemcide.
Stream<List<Doc>> watchCourseEvents(String courseId) => _watchMany(
  _scoped('events', (q) => q.where('courseId', isEqualTo: courseId)),
  _byStart,
);

Stream<Doc?> watchEvent(String id) => _inst
    .collection('events')
    .doc(id)
    .snapshots()
    .map((s) => s.exists ? _doc(s) : null);

Stream<List<Doc>> watchAttendance(String eventId) => _inst
    .collection('events')
    .doc(eventId)
    .collection('attendance')
    .snapshots()
    .map((s) => s.docs.map(_doc).toList());

/// Cihazın makbuz kaydı (cihaz internete çıkınca yüklenir): Yolda sayısı için. Okunamazsa boş.
Stream<List<String>> watchIssued(String eventId) => _inst
    .collection('events')
    .doc(eventId)
    .collection('issued')
    .snapshots()
    .map((s) => s.docs.map((d) => d.id).toList())
    .handleError((_) {});

/// Öğretmene bildir istekleri (PROJE.md §3.5): öğrenci başına bir istek, belge kimliği öğrencinin kimliği. Okunamazsa boş.
Stream<List<Doc>> watchRequests(String eventId) => _inst
    .collection('events')
    .doc(eventId)
    .collection('requests')
    .snapshots()
    .map((s) => s.docs.map(_doc).toList())
    .handleError((_) {});

/// İsteği kapatır: "closed" (Kapat) ya da "fixed" (öğrencinin kaydı düzeltildi).
Future<void> closeRequest(
  String eventId,
  String sid, {
  String status = 'closed',
}) => _requestRef(eventId, sid).update(_closed(status));

DocumentReference<Doc> _requestRef(String eventId, String sid) =>
    _inst.collection('events').doc(eventId).collection('requests').doc(sid);

Map<String, Object> _closed(String status) => {
  'status': status,
  'closedBy': _uid,
  'closedAt': FieldValue.serverTimestamp(),
};

Stream<List<Doc>> watchEnrollments(String courseId) => _inst
    .collection('courses')
    .doc(courseId)
    .collection('enrollments')
    .snapshots()
    .map((s) => s.docs.map(_doc).toList());

Future<Map<String, String>> memberNames(List<String> uids) async {
  if (uids.isEmpty) return {};
  try {
    final s = await _inst
        .collection('members')
        .where(FieldPath.documentId, whereIn: uids.take(30).toList())
        .get();
    return {
      for (final d in s.docs)
        d.id: '${d.data()['name'] ?? d.data()['email'] ?? d.id}',
    };
  } catch (_) {
    return {};
  }
}

/// Elle düzeltme (PROJE.md §4.1): kayıt silinmez; durum, gerekçe ve not yazılır, edits'e değişmez bir satır eklenir.
/// Kaydı olmayan öğrenci için source: "manual" kayıt açılır.
Future<void> correct(
  Doc event,
  String sid,
  Doc? att, {
  required String to,
  String? from,
  required String reason,
  String? note,
  String? no,
  String? name,
  bool fixRequest = false,
}) async {
  final ref = _inst
      .collection('events')
      .doc(event['id'] as String)
      .collection('attendance')
      .doc(sid);
  final b = _db.batch();
  final n = (note ?? '').trim().isEmpty ? null : note!.trim();
  final fields = {
    'status': to,
    'reason': reason,
    'note': n,
    'editedBy': _uid,
    'editedAt': FieldValue.serverTimestamp(),
  };
  if (att != null) {
    b.update(ref, fields);
  } else {
    b.set(ref, {
      'instId': institution,
      'studentId': sid,
      'source': 'manual',
      'listed': true,
      'flags': [],
      'no': no,
      'name': name,
      ...fields,
    });
  }
  b.set(ref.collection('edits').doc(), {
    'from': from,
    'to': to,
    'reason': reason,
    'note': n,
    'by': _uid,
    'at': FieldValue.serverTimestamp(),
  });
  // Öğrencinin açık "Öğretmene bildir" isteği aynı yazımda "Düzeltildi" olarak kapanır.
  if (fixRequest) {
    b.update(_requestRef(event['id'] as String, sid), _closed('fixed'));
  }
  await b.commit();
}

/// Derse ekle: Listede yok kaydındaki öğrenciyi dersin listesine ekler ve kaydı listeye alır.
Future<void> addToCourse(Doc event, Doc att) async {
  final b = _db.batch();
  b.set(
    _inst
        .collection('courses')
        .doc(event['courseId'] as String)
        .collection('enrollments')
        .doc(att['id'] as String),
    {
      'instId': institution,
      'studentId': att['id'],
      'no': att['no'],
      'name': att['name'],
      'departmentId': event['departmentId'],
      'status': 'active',
      'kind': null,
      'source': 'manual',
      'addedBy': _uid,
      'updatedAt': FieldValue.serverTimestamp(),
    },
  );
  b.update(
    _inst
        .collection('events')
        .doc(event['id'] as String)
        .collection('attendance')
        .doc(att['id'] as String),
    {
      'listed': true,
      'editedBy': _uid,
      'editedAt': FieldValue.serverTimestamp(),
    },
  );
  await b.commit();
}

// ---------- yoklama durumu (functions/src/summarize.ts classify ile aynı kural) ----------

enum Status { present, late, absent, excused, unlisted }

const statusLabel = {
  Status.present: 'Burda',
  Status.late: 'Geç',
  Status.absent: 'Gelmedi',
  Status.excused: 'Mazeretli',
  Status.unlisted: 'Listede yok',
};

/// Oturumda yoklama alındı mı (functions/src/summarize.ts untaken): kapanmışsa backend'in kararı, değilse oturuma
/// cihaz yüklenmiş mi. Alınmamış oturumda kaydı olmayan "Gelmedi" sayılmaz.
bool taken(Doc e) => e['status'] == 'closed'
    ? e['untaken'] != true
    : ((e['deviceIds'] as List?)?.isNotEmpty ?? false);

/// Bir öğrencinin bu oturumdaki durumu. inRoster: oturumun listesinde mi. Kaydı yoksa ve yoklama alınmamışsa null.
Status? classify(Doc? att, Doc event, bool inRoster) {
  if (att == null) return inRoster && taken(event) ? Status.absent : null;
  if (!inRoster && att['listed'] != true) return Status.unlisted;
  switch (att['status']) {
    case 'present':
      return Status.present;
    case 'late':
      return Status.late;
    case 'absent':
      return Status.absent;
    case 'excused':
      return Status.excused;
  }
  final t = att['deviceTime'];
  final start = event['startAt'];
  if (t is! Timestamp || start is! Timestamp) return Status.present;
  final late = ((event['lateAfterMin'] as num?) ?? 15) * 60000;
  return ms(t) <= ms(start) + late ? Status.present : Status.late;
}

enum Phase { cancelled, done, live, soon }

/// Oturumun şu anki hâli.
Phase phase(Doc e, [int? now]) {
  final n = now ?? DateTime.now().millisecondsSinceEpoch;
  if (e['status'] == 'cancelled') return Phase.cancelled;
  if (e['status'] == 'closed' || ms(e['endAt']) <= n) return Phase.done;
  final open = ms(e['startAt']) - ((e['openBeforeMin'] as num?) ?? 10) * 60000;
  return n >= open ? Phase.live : Phase.soon;
}

const correctionReasons = [
  'Telefonu yanında değildi',
  'Cihaz sorunu',
  'Belgeli mazeret',
  'Diğer',
];

/// İstanbul'da bugünün başlangıcı ve bitişi (UTC+3, yaz saati yok).
(int, int) todayBounds([int? now]) {
  const off = 3 * 3600 * 1000;
  const day = 86400000;
  final n = now ?? DateTime.now().millisecondsSinceEpoch;
  final start = ((n + off) ~/ day) * day - off;
  return (start, start + day);
}

String minutesText(int m) {
  if (m < 60) return '$m dk';
  final h = m ~/ 60;
  return m % 60 == 0 ? '$h sa' : '$h sa ${m % 60} dk';
}

/// Bir oturumun satırları ve sayıları (panelin useEvent'i).
class EventRow {
  EventRow({
    required this.sid,
    this.att,
    required this.name,
    required this.no,
    this.kind,
    this.status,
    this.at,
  });
  final String sid;
  final Doc? att;
  final String name;
  final String no;
  final String? kind;
  final Status? status;
  final int? at;
}

class EventView {
  EventView(
    this.event,
    this.attendance,
    this.enrollments,
    this.issued, [
    this.requests = const [],
  ]);
  final Doc event;
  final List<Doc> attendance;
  final List<Doc> enrollments;
  final List<String> issued;
  final List<Doc> requests;

  late final List<EventRow> rows = () {
    final roster = {
      ...(event['roster'] as List? ?? const []).whereType<String>(),
    };
    final byAtt = {for (final a in attendance) a['id'] as String: a};
    final byEnr = {for (final e in enrollments) e['id'] as String: e};
    return [
      for (final sid in {...roster, ...byAtt.keys})
        EventRow(
          sid: sid,
          att: byAtt[sid],
          name: '${byEnr[sid]?['name'] ?? byAtt[sid]?['name'] ?? sid}',
          no: '${byEnr[sid]?['no'] ?? byAtt[sid]?['no'] ?? ''}',
          kind: byEnr[sid]?['kind'] as String?,
          status: classify(byAtt[sid], event, roster.contains(sid)),
          at: byAtt[sid]?['deviceTime'] != null
              ? ms(byAtt[sid]!['deviceTime'])
              : (byAtt[sid]?['editedAt'] != null
                    ? ms(byAtt[sid]!['editedAt'])
                    : null),
        ),
    ];
  }();

  int get roster => (event['roster'] as List? ?? const []).length;
  int count(Status s) => rows.where((r) => r.status == s).length;
  int get came => count(Status.present) + count(Status.late);
  int get manual => rows
      .where((r) => r.att?['reason'] != null || r.att?['source'] == 'manual')
      .length;

  /// Öğretmene bildir istekleri: açıklar önce, sonra kapananlar; aynı grupta eskisi üstte.
  late final List<RequestRow> requestRows = () {
    final byId = {for (final r in rows) r.sid: r};
    return [for (final q in requests) RequestRow(q, byId[q['id']])]..sort(
      (a, b) => a.open != b.open
          ? (a.open ? -1 : 1)
          : (a.at ?? 1 << 52) - (b.at ?? 1 << 52),
    );
  }();
  int get openRequests => requestRows.where((q) => q.open).length;
  Doc? openRequestOf(String sid) {
    for (final q in requestRows) {
      if (q.sid == sid && q.open) return q.req;
    }
    return null;
  }

  /// Yolda: cihaz makbuz verdi (issued), telefon henüz göndermedi.
  int get waiting {
    final sent = attendance
        .map((a) => a['phoneKeyId'])
        .whereType<String>()
        .toSet();
    return issued.where((k) => !sent.contains(k)).length;
  }
}

/// Öğretmene bildir isteği ve öğrencinin yoklama listesindeki satırı (listede ve kaydı yoksa null).
class RequestRow {
  RequestRow(this.req, this.row);
  final Doc req;
  final EventRow? row;
  String get sid => req['id'] as String;
  bool get open => req['status'] == 'open';

  /// Ad listeden; listede yoksa numara (öğrenci belgesinin kimliği `n-<numara>`).
  String get name =>
      row?.name ?? (sid.startsWith('n-') ? sid.substring(2) : sid);
  int? get at => req['createdAt'] == null ? null : ms(req['createdAt']);
}

/// Oturumu, kayıtlarını, dersin listesini ve makbuz kaydını birlikte dinler.
Stream<EventView?> watchEventView(String id) {
  late final StreamController<EventView?> c;
  Doc? event;
  var att = <Doc>[];
  var enr = <Doc>[];
  var iss = <String>[];
  var req = <Doc>[];
  String? course;
  final subs = <StreamSubscription>[];
  StreamSubscription? enrSub;
  void emit() =>
      c.add(event == null ? null : EventView(event!, att, enr, iss, req));
  c = StreamController<EventView?>(
    onListen: () {
      subs.add(
        watchEvent(id).listen((e) {
          event = e;
          final cid = e?['courseId'] as String?;
          if (cid != null && cid != course) {
            course = cid;
            enrSub?.cancel();
            enrSub = watchEnrollments(cid).listen((v) {
              enr = v;
              emit();
            }, onError: (_) {});
          }
          emit();
        }, onError: c.addError),
      );
      subs.add(
        watchAttendance(id).listen((v) {
          att = v;
          emit();
        }, onError: c.addError),
      );
      subs.add(
        watchIssued(id).listen((v) {
          iss = v;
          emit();
        }),
      );
      subs.add(
        watchRequests(id).listen((v) {
          req = v;
          emit();
        }),
      );
    },
    onCancel: () async {
      await enrSub?.cancel();
      for (final s in subs) {
        await s.cancel();
      }
    },
  );
  return c.stream;
}

/// Kurumun cihazları (bizim standart: burda-###), numaraya göre. Devre dışı olanlar listelenmez.
/// Ağ adı ve sabit şifre veritabanındadır; şifreyi bilet (deviceTicket) getirir.
Stream<List<Doc>> watchDevices() => _inst
    .collection('devices')
    .orderBy('no')
    .snapshots()
    .map(
      (s) => s.docs
          .map(_doc)
          .where(
            (d) =>
                d['enabled'] != false &&
                RegExp(r'^burda-\d{3}$').hasMatch('${d['ssid']}'),
          )
          .toList(),
    );
