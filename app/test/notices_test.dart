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
      // Dersin verisi yok; cümle yine adsız başlamaz.
      expect(n.single.body, startsWith('Ders, '));
    },
  );

  test('sınır uyarısının zamanı son devamsızlıktır, özetin yazılışı değil', () {
    Map<String, dynamic> closed(String id, int ago) => {
      'id': id,
      'courseId': 'c',
      'status': 'closed',
      'startAt': ts(ago + 110),
      'endAt': ts(ago + 10),
      'closedAt': ts(ago),
    };
    Notice limit(Map<String, Map<String, dynamic>> attendance) => buildNotices(
      MyData(
        const [],
        [closed('gelmedi', 20000), closed('sonra', 100)],
        {
          'sonra': {'source': 'app', 'deviceTime': ts(205)},
          ...attendance,
        },
        {
          'c': {'absencesLeft': 1, 'limit': 4, 'updatedAt': ts(99)},
        },
      ),
      null,
      now,
    ).firstWhere((n) => n.title == '1 hakkın kaldı');

    expect(limit({}).at, ts(20000).millisecondsSinceEpoch);
    // Öğretmen sonradan Gelmedi yaptı: haber o andan sayılır.
    expect(
      limit({
        'gelmedi': {'source': 'manual', 'status': 'absent', 'editedAt': ts(50)},
      }).at,
      ts(50).millisecondsSinceEpoch,
    );
  });

  test('cihazsız derste Gelmedi, öğretmen elle işleyince haber olur', () {
    Notice limit({required int summarized, required int own}) => buildNotices(
      MyData(
        const [],
        [
          {
            'id': 'gelmedi',
            'courseId': 'c',
            'status': 'closed',
            'startAt': ts(7110),
            'endAt': ts(7010),
            'closedAt': ts(7000),
            'summarizedAt': ts(summarized),
          },
        ],
        const {},
        {
          'c': {'absencesLeft': 1, 'limit': 4, 'updatedAt': ts(own)},
        },
      ),
      null,
      now,
    ).firstWhere((n) => n.title == '1 hakkın kaldı');
    expect(limit(summarized: 5, own: 4).at, ts(5).millisecondsSinceEpoch);
    // Başka öğrencinin düzeltmesi haberi yenilemez.
    expect(limit(summarized: 1, own: 5000).at, ts(5000).millisecondsSinceEpoch);
  });

  test('düzeltme sebebi öğrenciye söylenir, "Diğer" yazılmaz', () {
    String body(String reason) => buildNotices(
      MyData(
        const [
          {
            'id': 'bm305',
            'enrollment': {},
            'course': {'name': 'Nesnelerin İnterneti'},
          },
        ],
        const [],
        {
          'bm305-1': {'status': 'present', 'reason': reason, 'editedAt': ts(5)},
        },
        const {},
      ),
      null,
      now,
    ).single.body;
    expect(body('Diğer'), 'Nesnelerin İnterneti, Burda.');
    expect(
      body('Telefonu yanında değildi'),
      'Nesnelerin İnterneti, Burda, telefonun yanında değildi.',
    );
    expect(body('Cihaz sorunu'), 'Nesnelerin İnterneti, Burda, cihaz sorunu.');
  });
}
