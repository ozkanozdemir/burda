import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:burda/student/data.dart';
import 'package:burda/student/notices.dart';

void main() {
  final now = DateTime(2026, 12, 13, 12).millisecondsSinceEpoch;
  Timestamp ts(int minutesAgo) =>
      Timestamp.fromMillisecondsSinceEpoch(now - minutesAgo * 60000);

  test(
    'kayıt, düzeltme, telafi, iptal, sınır ve telefon bildirim olur; eskiler ve programdan düşenler olmaz',
    () {
      final d = MyData(
        [
          {
            'id': 'bm305',
            'enrollment': {},
            'course': {'name': 'Nesnelerin İnterneti'},
          },
        ],
        [
          {
            'id': 'e1',
            'courseId': 'bm305',
            'startAt': ts(120),
            'status': 'closed',
          },
          {
            'id': 'e2',
            'courseId': 'bm305',
            'startAt': ts(-2880),
            'kind': 'makeup',
            'status': 'planned',
            'updatedAt': ts(30),
            'roomId': 'B204',
          },
          {
            'id': 'e3',
            'courseId': 'bm305',
            'startAt': ts(-1440),
            'status': 'cancelled',
            'cancelReason': 'Bölüm toplantısı',
            'updatedAt': ts(40),
          },
          {
            'id': 'e4',
            'courseId': 'bm305',
            'startAt': ts(-1440),
            'status': 'cancelled',
            'cancelReason': 'schedule',
            'updatedAt': ts(40),
          },
        ],
        {
          'e1': {
            'source': 'app',
            'listed': true,
            'deviceTime': ts(118),
            'receivedAt': ts(117),
          },
          'old': {
            'source': 'app',
            'listed': true,
            'deviceTime': ts(60 * 24 * 60),
            'receivedAt': ts(60 * 24 * 60),
          },
          'e3': {
            'source': 'manual',
            'status': 'excused',
            'reason': 'Belgeli mazeret',
            'editedAt': ts(10),
          },
        },
        {
          'bm305': {
            'absencesLeft': 1,
            'limit': 4,
            'absent': 3,
            'updatedAt': ts(50),
          },
        },
      );
      final student = {
        'phones': [
          {'keyId': 'a', 'label': 'iPhone', 'pairedAt': ts(200)},
          {
            'keyId': 'b',
            'label': 'telefon',
            'pairedAt': ts(90 * 24 * 60),
            'removedAt': ts(200),
          },
        ],
      };
      final n = buildNotices(d, student, now);
      expect(n.map((x) => x.title).toList(), [
        'Yoklaman işlendi', // 10 dk önce
        'Telafi dersi eklendi', // 30
        'Ders iptal edildi', // 40
        '1 hakkın kaldı', // 50
        'Kaydın panelde', // 117
        'Telefon eşleşti', // 200
        'Telefon kaldırıldı', // 200
      ]);
      expect(n[0].body, contains('Mazeretli, belgeli mazeret'));
      expect(n[1].body, contains('B204'));
      expect(n[2].body, contains('Bölüm toplantısı'));
      expect(
        n[3].body,
        'Nesnelerin İnterneti · 4 devamsızlık hakkının 3\'ini kullandın.',
      );
      expect(n.last.body, startsWith('Telefon artık'));
    },
  );

  test(
    'listede olmayan kayıt ayrı söylenir; sınırda olmayan özet bildirim olmaz',
    () {
      final d = MyData(
        const [],
        const [],
        {
          'x': {
            'source': 'app',
            'listed': false,
            'deviceTime': ts(5),
            'receivedAt': ts(5),
          },
        },
        {
          'c': {'absencesLeft': 3, 'limit': 4, 'updatedAt': ts(5)},
        },
      );
      final n = buildNotices(d, null, now);
      expect(n.map((x) => x.title), ['Kaydın alındı, listede değilsin']);
    },
  );
}
