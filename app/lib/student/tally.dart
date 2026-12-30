import '../staff/data.dart' show Doc, Phase, Status, classify, ms, phase;
import '../ui/widgets.dart' show trLower;
import 'data.dart';

// Öğrencinin devam sayıları. Derslerim, Ders, Devamım ve Bildirimler aynı sayımı kullanır: aynı ders iki ekranda farklı
// sayı göstermesin. Kural functions/src/summarize.ts summaryFrom ile aynıdır.

/// Devamsızlık hakkı (summarize özeti). [left] eksiyse sınır aşılmıştır.
typedef Quota = ({int limit, int left, int used});

/// "4 hakkın vardı, 3 kullandın": sayıya ek getirmeden (3'ünü, 4'ünü) söylenir. Sayı satır sonunda yalnız kalmaz.
String quotaText(Quota q) =>
    '${q.limit}\u00A0hakkın vardı, ${q.used}\u00A0kullandın.';

/// Öğretmenin düzeltme sebebi, öğrenciye söylenişiyle. "Diğer" bir şey anlatmaz: sebep yok sayılır.
String? reasonForStudent(Object? reason) => switch ('${reason ?? ''}'.trim()) {
  '' || 'Diğer' => null,
  'Telefonu yanında değildi' => 'telefonun yanında değildi',
  final r => trLower(r),
};

/// Bitmiş ve yoklaması alınmış oturumların sayımı.
class Tally {
  final counts = {
    Status.present: 0,
    Status.late: 0,
    Status.absent: 0,
    Status.excused: 0,
  };

  void add(Status s) => counts[s] = (counts[s] ?? 0) + 1;
  int of(Status s) => counts[s] ?? 0;

  /// Geç de burda sayılır.
  int get came => of(Status.present) + of(Status.late);

  /// Oranın paydası: Mazeretli katılmaz.
  int get counted => came + of(Status.absent);

  /// "19 burda, 2 geç, 5 gelmedi" (ekran okuyucu).
  String get spoken => [
    for (final (s, word) in const [
      (Status.present, 'burda'),
      (Status.late, 'geç'),
      (Status.absent, 'gelmedi'),
      (Status.excused, 'mazeretli'),
    ])
      if (of(s) > 0) '${of(s)} $word',
  ].join(', ');
}

extension MyDataView on MyData {
  /// Bırakmadığı dersler.
  List<Doc> get active => [
    for (final c in courses)
      if ((c['enrollment'] as Doc)['status'] == 'active') c,
  ];

  Doc courseOf(String id) =>
      courses.where((c) => c['id'] == id).firstOrNull?['course'] as Doc? ??
      const {};

  String nameOf(String id) {
    final c = courseOf(id);
    return '${c['name'] ?? c['code'] ?? id.toUpperCase()}';
  }

  Status? statusOf(Doc e) => classify(attendance[e['id']], e, true);

  /// Özet yoksa ya da hak hesaplanmamışsa null; ekran 0 yerine bunu söyler.
  Quota? quotaOf(String id) {
    final s = summaries[id];
    final limit = (s?['limit'] as num?)?.toInt() ?? 0;
    final left = (s?['absencesLeft'] as num?)?.toInt();
    if (limit <= 0 || left == null) return null;
    return (
      limit: limit,
      left: left,
      used: (s?['absent'] as num?)?.toInt() ?? limit - left,
    );
  }

  /// Süren ders, iptal ve yoklaması alınmamış oturum sayılmaz. [onWay]: makbuzu alınmış, kaydı yolda olan
  /// oturum da sayılmaz; "Gelmedi" değildir.
  Tally tally(Iterable<Doc> events, OnWay onWay) {
    final t = Tally();
    for (final e in events) {
      if (phase(e) != Phase.done) continue;
      if (onWay.containsKey(e['id'])) continue;
      if (statusOf(e) case final s?) t.add(s);
    }
    return t;
  }

  /// Oturumun dönemdeki haftası. Bütün derslerde aynı haftadan sayılır: ilk haftası tatile gelen ya da geç açılan ders
  /// başka ekranda başka hafta görünmesin.
  int weekOf(Doc e) => weekNo(
    startOf(e),
    startOf(
      events.firstWhere(
        (x) => x['termId'] == e['termId'] && x['cancelReason'] != 'schedule',
        orElse: () => e,
      ),
    ),
  );

  /// Dersin süren ya da sıradaki oturumu.
  Doc? nextOf(String id, int now) => events
      .where(
        (e) =>
            e['courseId'] == id &&
            e['status'] != 'cancelled' &&
            e['status'] != 'closed' &&
            ms(e['endAt']) > now,
      )
      .firstOrNull;
}

/// Makbuzu alınmış, kaydı henüz panelden gelmemiş oturumlar → makbuzu sunucu aldı mı (almadıysa telefonda bekliyor).
typedef OnWay = Map<Object?, bool>;

/// Kayıt son söz mü? Makbuzsuz "Gelmedi" değildir: makbuz varınca sunucu onu günceller (checkin.ts
/// receipt-after-absent).
bool settled(Doc? att) =>
    att != null && (att['status'] != 'absent' || att['deviceTime'] != null);

/// Sunucunun aldığı [sent] makbuzunun kaydı daha gelecek mi? "Zaten kayıtlı" cevabı var olan kaydı değiştirmez.
bool awaits(Map sent, Doc? att) =>
    !settled(att) && (att == null || sent['status'] != 'already');

/// [first] oturumunun haftasından beri kaçıncı hafta (1'den). Hafta Pazartesi başlar.
int weekNo(int start, int first) {
  DateTime monday(int t) {
    final d = DateTime.fromMillisecondsSinceEpoch(t);
    return DateTime(d.year, d.month, d.day - d.weekday + 1);
  }

  return (monday(start).difference(monday(first)).inHours / 168).round() + 1;
}
