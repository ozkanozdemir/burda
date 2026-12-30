import 'dart:async';

import 'package:burda/backend.dart' as backend;
import 'package:burda/device.dart';
import 'package:burda/session.dart';
import 'package:burda/student/notices.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Sahte kurum: ekran testleri (test/screens_test.dart) bununla çizilir. Bütün ad, numara ve sayılar sentetiktir.
// Saatler "şimdi"ye göredir: BM305 her zaman açık, BM311 birazdan, MAT201 bitmiş.

const min = 60000, hour = 60 * min, day = 24 * hour;
final now = DateTime.now().millisecondsSinceEpoch;
const me = 'n-2023123045';
const myKey = 'anahtar-1';

/// Açık dersin başlangıcı: 6 dakika önce, tam dakikada.
final liveStart = (now - 6 * min) ~/ (5 * min) * (5 * min);

class FakeUser extends Fake implements User {
  FakeUser(this.uid, this.displayName, this.email);
  @override
  final String uid;
  @override
  final String? displayName;
  @override
  final String? email;
}

Timestamp ts(int ms) => Timestamp.fromMillisecondsSinceEpoch(ms);

const people = [
  ('n-2023123045', 'Elif Yıldız'),
  ('n-2023123011', 'Kerem Aydın'),
  ('n-2022123087', 'Zeynep Çelik'),
  ('n-2023123019', 'Mert Koç'),
  ('n-2021123004', 'İrem Şahin'),
  ('n-2023123052', 'Baran Öztürk'),
  ('n-2023123063', 'Defne Arslan'),
  ('n-2022123031', 'Emir Kılıç'),
  ('n-2023123077', 'Ceren Doğan'),
  ('n-2023123080', 'Onur Işık'),
  ('n-2023123091', 'Selin Güneş'),
  ('n-2022123044', 'Abdurrahman Karahasanoğlu'),
  ('n-2023123102', 'Ayşe Nur Demir'),
  ('n-2023123118', 'Tuna Yavuz'),
];

const courses = {
  'bm305': ('BM305', 'Nesnelerin İnterneti', 'B204'),
  'bm311': ('BM311', 'İşletim Sistemleri', 'A201'),
  'mat201': ('MAT201', 'Diferansiyel Denklemler', 'Amfi 1'),
  'bm307': ('BM307', 'Veri Tabanı Yönetim Sistemleri', 'Lab-3'),
};

enum Lesson { ready, waiting, soon, none }

class World {
  World(this.db);
  final FakeFirebaseFirestore db;
  late final inst = db.collection('institutions').doc('dpu');

  /// Telefonun bugünkü listesi (today çağrısı).
  List<Map<String, dynamic>> attend = [];
  Object? todayError;
  backend.SubmitResult submit = backend.SubmitResult(status: 'ok');
}

Map<String, dynamic> _lesson(
  String id,
  String course,
  int start, {
  bool device = false,
  String kind = 'weekly',
}) => {
  'id': id,
  'title': '${courses[course]!.$2} · bugün',
  'courseId': course,
  'roomId': courses[course]!.$3,
  'kind': kind,
  'startAt': start,
  'endAt': start + 100 * min,
  'openAt': start - 10 * min,
  'devices': [
    if (device)
      {'deviceId': 'burda-007', 'no': 7, 'ssid': 'burda-007', 'psk': 'x'},
  ],
};

/// Oturumu açar, veriyi kurar. [taken]: Elif bu derste yoklama verdi. [empty]: hiçbir ders yok.
Future<World> setUpWorld({
  bool staff = false,
  bool alsoStudent = false,
  Lesson lesson = Lesson.ready,
  bool taken = false,
  bool empty = false,
  bool offline = false,
  bool paired = true,
  int pending = 0,
}) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  m.setMockMethodCallHandler(const MethodChannel('burda/key'), (c) async {
    if (c.method != 'publicKey') return null;
    return Uint8List(65)..[0] = 4;
  });
  SharedPreferences.setMockInitialValues({});
  final w = World(FakeFirebaseFirestore());
  final student = !staff || alsoStudent;
  backend.fakeDb = w.db;
  backend.fakeUser = staff
      ? FakeUser('u-murat', 'Dr. Murat Kaya', 'murat.kaya@ornek.edu.tr')
      : FakeUser('u-elif', 'Elif Yıldız', 'elif.yildiz@ornek.edu.tr');
  Session.instance
    ..ready = true
    ..consented = true
    ..paired = paired
    ..pending = pending
    ..kickReason = null
    ..claims = {
      'inst': 'dpu',
      'roles': [if (staff) 'instructor', if (student) 'student'],
      if (student) 'sid': me,
    };
  Receipts.owner = student ? me : null;

  backend.fakeCall = (name, data) async {
    switch (name) {
      case 'today':
        if (w.todayError case final e?) throw e;
        return {
          'teach': [],
          'attend': w.attend,
          'device': data['deviceNo'] == null
              ? null
              : {'deviceId': 'burda-007', 'ssid': 'burda-007', 'psk': 'x'},
        };
      case 'submitCheckin':
        final s = w.submit;
        if (s.status == null) {
          throw backend.CallError(s.reason ?? 'ağ', retry: s.retry);
        }
        return {'status': s.status, 'recordedAt': now};
      default:
        return {'status': 'ok'};
    }
  };

  if (!empty) await _seed(w, lesson, taken);
  if (offline) w.todayError = backend.CallError('ağ: yok', retry: true);
  if (pending > 0) {
    await Receipts.add({
      'eventId': 'bugun-1',
      'nonce': 'bekleyen',
      'deviceTime': liveStart - 2 * min,
    });
  }
  final myPhone = (await phoneKey()).id;
  await w.inst.collection('students').doc(me).set({
    'no': '2023123045',
    'phones': [
      {'keyId': myPhone, 'label': 'iPhone', 'pairedAt': ts(now - 40 * day)},
      {
        'keyId': 'eski',
        'label': 'Android telefon',
        'pairedAt': ts(now - 120 * day),
        'removedAt': ts(now - 40 * day),
      },
    ],
  });
  NoticeCenter.instance.ensure();
  return w;
}

Future<void> _seed(World w, Lesson lesson, bool taken) async {
  final inst = w.inst;
  await inst.set({'editWindowDays': 14});
  final aps = [
    for (final n in [3, 7, 12])
      {
        'no': n,
        'ssid': 'burda-${'$n'.padLeft(3, '0')}',
        'deviceId': 'burda-${'$n'.padLeft(3, '0')}',
        'psk': 'x',
      },
  ];
  await inst.collection('network').doc('current').set({'aps': aps});
  for (final a in aps) {
    await inst.collection('devices').doc('${a['ssid']}').set({
      ...a,
      'enabled': true,
    });
  }
  await inst.collection('members').doc('u-murat').set({
    'name': 'Dr. Murat Kaya',
  });

  final wd = DateTime.now().weekday;
  for (final (i, MapEntry(key: id, value: (code, name, room)))
      in courses.entries.indexed) {
    final hours = ['10:00', '13:00', '09:00', '15:00'][i];
    await inst.collection('courses').doc(id).set({
      'code': code,
      'name': name,
      'roomId': room,
      'departmentId': 'bm',
      'instructorUids': ['u-murat'],
      'activeCount': people.length,
      'schedule': [
        {
          'day': i < 2 ? wd : (wd + i) % 7 + 1,
          'start': hours,
          'end': '${int.parse(hours.substring(0, 2)) + 2}:40',
          'roomId': room,
        },
      ],
    });
    for (final (sid, n) in people) {
      await inst
          .collection('courses')
          .doc(id)
          .collection('enrollments')
          .doc(sid)
          .set({
            'instId': 'dpu',
            'studentId': sid,
            'name': n,
            'no': sid.substring(2),
            'status': sid == 'n-2022123031' || (sid == me && id == 'bm307')
                ? 'dropped'
                : 'active',
            'kind': sid == 'n-2022123087' || (sid == me && id == 'mat201')
                ? 'alttan'
                : null,
            'source': 'manual',
          });
    }
  }
  final roster = [for (final (sid, _) in people) sid];

  Future<void> event(
    String id,
    String course,
    int start, {
    List<String> devices = const [],
    String status = 'scheduled',
    Map<String, dynamic> more = const {},
  }) => inst.collection('events').doc(id).set({
    'courseId': course,
    'title': '${courses[course]!.$2} · 2026',
    'roomId': courses[course]!.$3,
    'departmentId': 'bm',
    'instructorUids': ['u-murat'],
    'kind': 'weekly',
    'startAt': ts(start),
    'endAt': ts(start + 100 * min),
    'openBeforeMin': 10,
    'lateAfterMin': 15,
    'status': status,
    'deviceIds': devices,
    'roster': roster,
    ...more,
  });

  Future<void> att(String ev, String sid, Map<String, dynamic> a) =>
      inst.collection('events').doc(ev).collection('attendance').doc(sid).set({
        'instId': 'dpu',
        'studentId': sid,
        'source': 'app',
        'listed': true,
        'deviceId': 'burda-007',
        'phoneKeyId': 'k-$sid',
        'no': sid.substring(2),
        'name':
            people.where((p) => p.$1 == sid).firstOrNull?.$2 ?? 'Yusuf Tekin',
        ...a,
      });

  // Bugün.
  final start = switch (lesson) {
    Lesson.soon => now + 95 * min,
    _ => liveStart,
  };
  if (lesson != Lesson.none) {
    final dev = lesson == Lesson.ready;
    await event('bugun-1', 'bm305', start, devices: [if (dev) 'burda-007']);
    await event('bugun-2', 'bm311', start + 3 * hour);
    final early = liveStart - 3 * hour;
    await event(
      'bugun-0',
      'mat201',
      early,
      status: 'closed',
      devices: ['burda-003'],
      more: {
        'counts': {
          'present': 10,
          'late': 2,
          'absent': 1,
          'excused': 1,
          'roster': 14,
        },
      },
    );
    w.attend = [
      _lesson('bugun-0', 'mat201', early, device: true),
      _lesson('bugun-1', 'bm305', start, device: dev),
      _lesson('bugun-2', 'bm311', start + 3 * hour),
    ];
    await att('bugun-0', me, {
      'deviceTime': ts(early - 2 * min),
      'receivedAt': ts(early - 2 * min),
    });
    if (dev) {
      for (final (i, (sid, _)) in people.skip(1).take(8).indexed) {
        await att('bugun-1', sid, {
          'deviceTime': ts(start - 4 * min + i * 47000),
          'receivedAt': ts(start - 4 * min + i * 47000),
          if (i == 6) 'status': 'late',
        });
      }
      await att('bugun-1', 'n-2021120077', {
        'listed': false,
        'deviceTime': ts(start + 3 * min),
        'receivedAt': ts(start + 3 * min),
      });
      for (final k in ['y1', 'y2']) {
        await inst
            .collection('events')
            .doc('bugun-1')
            .collection('issued')
            .doc(k)
            .set({'at': ts(start)});
      }
      await inst
          .collection('events')
          .doc('bugun-1')
          .collection('requests')
          .doc('n-2023123080')
          .set({
            'reason': 'cannot-connect',
            'note': 'Telefonum ağı görmüyor',
            'status': 'open',
            'createdAt': ts(start + 2 * min),
          });
    }
    if (taken) {
      await att('bugun-1', me, {
        'deviceTime': ts(start - 2 * min),
        'receivedAt': ts(start - 2 * min),
      });
    }
  }

  // Geçmiş haftalar: üç derste dokuzar hafta.
  for (final (ci, c) in ['bm305', 'bm311', 'mat201'].indexed) {
    for (var k = 1; k <= 9; k++) {
      final id = '$c-h$k';
      final s = liveStart - k * 7 * day + ci * 3 * hour;
      final cancelled = c == 'bm311' && k == 4;
      await event(
        id,
        c,
        s,
        status: cancelled ? 'cancelled' : 'closed',
        devices: ['burda-007'],
        more: {
          if (cancelled) 'cancelReason': 'Öğretmen görevli',
          if (c == 'bm305' && k == 5) 'kind': 'makeup',
          'counts': {
            'present': 9 + k % 4,
            'late': k % 3,
            'absent': 5 - k % 4 - k % 3 - k % 2,
            'excused': k % 2,
            'roster': 14,
          },
        },
      );
      if (cancelled) continue;
      final miss = c == 'mat201' ? k % 3 == 0 : k == 6;
      if (miss) continue;
      await att(id, me, {
        'deviceTime': ts(s + (k == 3 ? 22 : -3) * min),
        'receivedAt': ts(s + (k == 3 ? 22 : -3) * min),
        if (c == 'bm305' && k == 8) ...{
          'status': 'excused',
          'reason': 'Belgeli mazeret',
          'editedAt': ts(s + day),
          'source': 'manual',
        },
        if (c == 'bm305' && k == 2) ...{
          'status': 'present',
          'reason': 'Cihaz sorunu',
          'editedAt': ts(s + day),
        },
      });
    }
  }
  await event(
    'telafi',
    'bm311',
    now + 3 * day,
    more: {'kind': 'makeup', 'updatedAt': ts(now - 2 * hour)},
  );
  final sums = inst.collection('students').doc(me).collection('courses');
  await sums.doc('bm305').set({
    'limit': 4,
    'absent': 1,
    'absencesLeft': 3,
    'updatedAt': ts(now - 7 * day),
  });
  await sums.doc('bm311').set({
    'limit': 4,
    'absent': 1,
    'absencesLeft': 3,
    'updatedAt': ts(now - 7 * day),
  });
  await sums.doc('mat201').set({
    'limit': 4,
    'absent': 3,
    'absencesLeft': 1,
    'updatedAt': ts(now - day),
  });
}

/// Testin sonunda: tekil nesneler sıfırlanır.
void tearDownWorld() {
  Session.instance
    ..claims = const {}
    ..ready = false
    ..rejected = {}
    ..pending = 0;
  Receipts.owner = null;
  NoticeCenter.instance.ensure();
  _hold?.complete();
  _hold = null;
  backend.fakeDb = null;
  backend.fakeUser = null;
  backend.fakeCall = null;
  fakeReceipt = null;
}

Completer<void>? _hold;

/// Sınıftaki cihaz. [hold]: bağlanma adımında bekler (testin sonunda bırakılır). [found]: ağ bulunamaz.
/// [reason]: cihaz bu sebeple makbuz vermez.
void deviceGives({bool hold = false, String? reason, bool found = true}) {
  fakeReceipt = (onStep) async {
    if (hold) await (_hold = Completer<void>()).future;
    if (hold || !found) {
      return ReceiptResult(steps: {}, error: 'ağ: bulunamadı');
    }
    onStep?.call('ağ', 1200);
    if (reason != null) {
      return ReceiptResult(steps: {'ağ': 1200}, reason: reason);
    }
    onStep?.call('makbuz', 1900);
    return ReceiptResult(
      steps: {'ağ': 1200, 'makbuz': 1900},
      receipt: {
        'eventId': 'bugun-1',
        'deviceId': 'burda-007',
        'nonce': 'n1',
        'deviceTime': now,
      },
    );
  };
}
