import 'dart:async';
import 'dart:math' show min;

import 'package:cloud_firestore/cloud_firestore.dart';

import '../backend.dart' show db, institution, user;
import '../session.dart';
import '../ui/widgets.dart' show trLower;

// Öğretmen ekranlarının verisi: web panelinin src/data.js ve src/format.js'iyle aynı sorgular ve kurallar.
// Kurallar listeyi ancak sorgu yetkiyi kanıtlıyorsa verir: kurum yöneticisi her şeyi, öğretmen instructorUids'inde
// olduklarını, bölüm yöneticisi bölümlerininkini sorgular.

typedef Doc = Map<String, dynamic>;

FirebaseFirestore get _db => db;
DocumentReference<Doc> get _inst =>
    _db.collection('institutions').doc(institution);
String get _uid => user!.uid;

/// Belge ve kimliği. `_pending`: telefonda yazıldı, sunucu henüz onaylamadı (internet yok).
Doc _doc(DocumentSnapshot<Doc> d) => {
  'id': d.id,
  ...?d.data(),
  if (d.metadata.hasPendingWrites) '_pending': true,
};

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

/// Birden çok sorguyu dinler; birleşik ve sıralı liste akar. [sure]: internet yokken kopyası olmayan sorgu boş döner;
/// "ders yok" demek yalan olmasın diye 4 sn sunucu beklenir, cevap gelmezse hata akar (internet gelince liste).
Stream<List<Doc>> _watchMany(
  List<Query<Doc>> qs,
  int Function(Doc, Doc) sort, {
  bool sure = false,
}) {
  if (qs.isEmpty) return Stream.value(const []);
  late final StreamController<List<Doc>> c;
  final parts = List<Map<String, Doc>?>.filled(qs.length, null);
  final subs = <StreamSubscription>[];
  Timer? unsure;
  Object? failed;
  void emit(bool fromCache) {
    // İlk sorgu tek başına yarım liste gösterir (öğretmen ve bölüm yöneticisi olan kişide).
    if (parts.contains(null)) return;
    final all = <String, Doc>{for (final p in parts) ...?p};
    unsure?.cancel();
    if (sure && all.isEmpty && fromCache) {
      unsure = Timer(
        const Duration(seconds: 4),
        () => c.addError(TimeoutException('internet yok')),
      );
      return;
    }
    // Bir sorgu düştüyse boş liste "yok" demek değildir.
    if (all.isEmpty && failed != null) return c.addError(failed!);
    c.add(all.values.toList()..sort(sort));
  }

  c = StreamController<List<Doc>>(
    onListen: () {
      for (var i = 0; i < qs.length; i++) {
        subs.add(
          qs[i]
              .snapshots(includeMetadataChanges: sure)
              .listen(
                (s) {
                  parts[i] = {for (final d in s.docs) d.id: _doc(d)};
                  emit(s.metadata.isFromCache);
                },
                onError: (Object e) {
                  failed = e;
                  c.addError(e);
                  if (parts[i] != null) return;
                  // Öteki sorgunun bildikleri yine görünür.
                  parts[i] = const {};
                  if (parts.any((p) => p?.isNotEmpty ?? false)) emit(false);
                },
              ),
        );
      }
    },
    onCancel: () async {
      unsure?.cancel();
      for (final s in subs) {
        await s.cancel();
      }
    },
  );
  return c.stream;
}

int ms(Object? t) =>
    t is Timestamp ? t.millisecondsSinceEpoch : (t is int ? t : 0);

/// Türk alfabesine göre karşılaştırma: Can, Çağrı, Işık, İrem, Ömer, Zeynep.
int trCompare(String a, String b) {
  const abc = 'abcçdefgğhıijklmnoöpqrsştuüvwxyz';
  final x = trLower(a), y = trLower(b);
  for (var i = 0; i < x.length && i < y.length; i++) {
    if (x[i] == y[i]) continue;
    final p = abc.indexOf(x[i]), q = abc.indexOf(y[i]);
    if (p < 0 || q < 0) return x.codeUnitAt(i) - y.codeUnitAt(i);
    return p - q;
  }
  return x.length - y.length;
}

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
  sure: true,
);

Stream<List<Doc>> watchCourses() => _watchMany(
  _scoped('courses', (q) => q),
  (a, b) => trCompare('${a['code']}', '${b['code']}'),
  sure: true,
);

/// Yalnızca courseId süzgeci kurallarda öğretmenin yetkisini kanıtlamaz; rol süzgeci de eklenir, sıralama istemcide.
Stream<List<Doc>> watchCourseEvents(String courseId) => _watchMany(
  _scoped('events', (q) => q.where('courseId', isEqualTo: courseId)),
  _byStart,
  sure: true,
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
    .snapshots(includeMetadataChanges: true)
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
  // Kutu açıkken öğrencinin makbuzu gelmiş olabilir: var olan kaydın üstüne yenisi yazılmaz (kurallar reddeder).
  if (att == null) {
    try {
      att = (await ref.get(const GetOptions(source: Source.cache))).data();
      final roster = event['roster'] as List? ?? const [];
      if (att != null) from = classify(att, event, roster.contains(sid))?.name;
    } catch (_) {
      // telefonda kopyası yok: kayıt da yok
    }
  }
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

/// Derse ekle: Listede yok kaydındaki öğrenciyi dersin listesine ekler ve kaydı listeye alır. Dersi bırakmış ya da
/// dondurmuş öğrencinin kaydı zaten vardır; adı, bölümü ve türü (Alttan, Erasmus) korunur.
Future<void> addToCourse(Doc event, Doc att) async {
  final ref = _inst
      .collection('courses')
      .doc(event['courseId'] as String)
      .collection('enrollments')
      .doc(att['id'] as String);
  Doc? old;
  try {
    // Dersin listesi iki ekranda da dinleniyor: kaydı varsa telefondadır.
    old = (await ref.get(const GetOptions(source: Source.cache))).data();
  } catch (_) {
    // telefonda kopyası yok: kayıt da yok
  }
  final b = _db.batch();
  b.set(ref, {
    'instId': institution,
    'studentId': att['id'],
    'no': old?['no'] ?? att['no'],
    'name': old?['name'] ?? att['name'],
    'departmentId': old?['departmentId'] ?? event['departmentId'],
    'status': 'active',
    'kind': old?['kind'],
    'source': 'manual',
    'addedBy': _uid,
    'updatedAt': FieldValue.serverTimestamp(),
  });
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

/// Kaydı öğretmen mi işledi (düzeltme ya da makbuzsuz kayıt). Elle "Gelmedi"den sonra makbuzu gelen kayıtta eski sebep
/// durabilir ama durum boştur: kayıt telefondandır.
bool byHand(Doc? att) =>
    att?['source'] == 'manual' ||
    (att?['reason'] != null && att?['status'] != null);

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

  /// Telefonda yazıldı, sunucu henüz onaylamadı.
  bool get pending => att?['_pending'] == true;

  bool get manual => byHand(att);
}

/// Kimliği `n-<numara>` olan öğrencinin numarası (listede numarası yoksa).
String _noOf(String sid) => sid.startsWith('n-') ? sid.substring(2) : '';

const noName = 'Adı yok';

class EventView {
  EventView(
    this.event,
    this.attendance,
    this.enrollments,
    this.issued, [
    this.requests = const [],
    this.offlineSince,
  ]);

  /// İnternet yok: sayılar bu andan beri tazelenmiyor (ms). Canlıysa null.
  final int? offlineSince;
  final Doc event;
  final List<Doc> attendance;
  final List<Doc> enrollments;
  final List<String> issued;
  final List<Doc> requests;

  /// Yoklama alınmış sayılır mı: cihaz yüklü ya da en az bir kayıt var. Sunucu da kapanışta böyle sayar (summarize.ts
  /// untaken); ders bitişten en geç 10 dakika sonra kapanır, o ana kadar ekranlar ayrı söz söylemesin.
  bool get held => taken(event) || attendance.isNotEmpty;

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
          name: '${byEnr[sid]?['name'] ?? byAtt[sid]?['name'] ?? noName}',
          no: '${byEnr[sid]?['no'] ?? byAtt[sid]?['no'] ?? _noOf(sid)}',
          kind: byEnr[sid]?['kind'] as String?,
          status: byAtt[sid] == null
              ? (held && roster.contains(sid) ? Status.absent : null)
              : classify(byAtt[sid], event, roster.contains(sid)),
          at: byAtt[sid]?['deviceTime'] != null
              ? ms(byAtt[sid]!['deviceTime'])
              : (byAtt[sid]?['editedAt'] != null
                    ? ms(byAtt[sid]!['editedAt'])
                    : null),
        ),
    ];
  }();

  /// Oturumun listesi ve ders sürerken derse eklenenler: sunucu başlamış oturumun listesini yenilemez.
  int get roster => rows.length - unlisted.length;
  int count(Status s) => rows.where((r) => r.status == s).length;
  int get came => count(Status.present) + count(Status.late);
  int get manual => rows.where((r) => r.manual).length;
  int get excused => count(Status.excused);

  /// Listede olup burada görünmeyenler (kaydı yok ya da elle "Gelmedi"), ada göre.
  late final List<EventRow> unseen =
      rows.where((r) => r.status == null || r.status == Status.absent).toList()
        ..sort((a, b) => trCompare(a.name, b.name));

  /// Kaydı alınan ama ders listesinde olmayanlar; "Derse ekle" bekler.
  late final List<EventRow> unlisted = rows
      .where((r) => r.status == Status.unlisted)
      .toList();

  /// Öğretmene bildir istekleri: açıklar önce, sonra kapananlar; aynı grupta eskisi üstte.
  late final List<RequestRow> requestRows = () {
    final byId = {for (final r in rows) r.sid: r};
    return [for (final q in requests) RequestRow(q, byId[q['id']])]..sort(
      (a, b) => a.open != b.open
          ? (a.open ? -1 : 1)
          : (a.at ?? 1 << 52) - (b.at ?? 1 << 52),
    );
  }();
  Doc? openRequestOf(String sid) {
    for (final q in requestRows) {
      if (q.sid == sid && q.open) return q.req;
    }
    return null;
  }

  /// Yolda: cihaz makbuz verdi (issued), telefon henüz göndermedi. Kimin olduğu bilinmez; kaydı olmayanlardan çok
  /// olamaz. Makbuz 48 saat geçerlidir (functions/src/checkin.ts), sonrasında artık gelmez.
  int get waiting {
    final ttl = ms(event['endAt']) + 48 * 3600000;
    if (DateTime.now().millisecondsSinceEpoch > ttl) return 0;
    final sent = attendance
        .map((a) => a['phoneKeyId'])
        .whereType<String>()
        .toSet();
    return min(
      issued.where((k) => !sent.contains(k)).length,
      unseen.where((r) => r.att == null).length,
    );
  }
}

/// Öğretmene bildir isteği ve öğrencinin yoklama listesindeki satırı (listede ve kaydı yoksa null).
class RequestRow {
  RequestRow(this.req, this.row);
  final Doc req;
  final EventRow? row;
  String get sid => req['id'] as String;
  bool get open => req['status'] == 'open';

  String get name => row?.name ?? noName;
  String get no => row?.no ?? _noOf(sid);
  int? get at => req['createdAt'] == null ? null : ms(req['createdAt']);
}

/// Oturumu, kayıtlarını, dersin listesini ve makbuz kaydını birlikte dinler. Hepsinin ilk cevabı (ya da hatası)
/// gelmeden yaymaz: yarım veriyle "0 / 14" ya da adsız satır görünmesin. null: oturum silinmiş.
Stream<EventView?> watchEventView(String id) {
  late final StreamController<EventView?> c;
  Doc? event;
  var att = <Doc>[];
  var enr = <Doc>[];
  var iss = <String>[];
  var req = <Doc>[];
  String? course;
  var gotEvent = false, gotAtt = false, gotEnr = false;
  int? offlineSince;
  Timer? offlineWait;
  final subs = <StreamSubscription>[];
  StreamSubscription? enrSub;
  void emit() {
    if (!gotEvent) return;
    if (event == null) return c.add(null);
    if (!gotAtt || !gotEnr) return;
    c.add(EventView(event!, att, enr, iss, req, offlineSince));
  }

  // İlk anlık görüntü çevrimiçiyken de telefondan gelebilir; 4 sn telefonda kalırsa internet yok sayılır.
  void cache(bool from) {
    if (!from) {
      offlineWait?.cancel();
      offlineWait = null;
      if (offlineSince != null) {
        offlineSince = null;
        emit();
      }
    } else if (offlineSince == null && offlineWait == null) {
      final at = DateTime.now().millisecondsSinceEpoch;
      offlineWait = Timer(const Duration(seconds: 4), () {
        offlineWait = null;
        offlineSince = at;
        emit();
      });
    }
  }

  c = StreamController<EventView?>(
    onListen: () {
      subs.add(
        _inst
            .collection('events')
            .doc(id)
            .snapshots(includeMetadataChanges: true)
            .listen((s) {
              // Telefonda kopyası olmayan ders silinmiş sayılmaz: internet yok.
              if (!s.exists && s.metadata.isFromCache) {
                return c.addError(TimeoutException(null));
              }
              gotEvent = true;
              event = s.exists ? _doc(s) : null;
              cache(s.metadata.isFromCache);
              final cid = event?['courseId'] as String?;
              if (cid == null) gotEnr = true;
              if (cid != null && cid != course) {
                course = cid;
                enrSub?.cancel();
                enrSub = watchEnrollments(cid).listen(
                  (v) {
                    enr = v;
                    gotEnr = true;
                    emit();
                  },
                  onError: (_) {
                    gotEnr = true;
                    emit();
                  },
                );
              }
              emit();
            }, onError: c.addError),
      );
      subs.add(
        watchAttendance(id).listen((v) {
          att = v;
          gotAtt = true;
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
      offlineWait?.cancel();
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
