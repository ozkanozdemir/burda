import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../session.dart';
import '../staff/data.dart' show Doc, Status, ms;
import '../ui/widgets.dart' show dayMonth, hm;
import 'data.dart';
import 'tally.dart';

// Bildirimler (design/index.html 6b, DESIGN.md "Bildirim listesi"): öğrencinin kaydına ve derslerine olan her değişiklik.
// Ayrı bir koleksiyon yok; liste öğrencinin zaten okuduğu veriden türetilir: yoklama kayıtları (panele geçti, düzeltildi),
// oturumlar (telafi, iptal, saat değişikliği), devam özetleri (sınır uyarısı) ve telefonlar (eşleşti, kaldırıldı).
// Okunmamış: son açılıştan sonraki bildirimler (telefonda saklanır). Panele geçen kayıt okunmamış sayılmaz: öğrenci onu
// yoklamayı verirken gördü. Telefona bildirim (push) sonraki aşamada.

enum NoticeTone { ok, brand, bad, soft }

class Notice {
  const Notice(
    this.title,
    this.body,
    this.at,
    this.icon,
    this.tone, {
    this.short,
    this.courseId,
    this.phone = false,
  });
  final String title;
  final String body;
  final int at;
  final String icon;
  final NoticeTone tone;

  /// Listede [body] yerine yazılan kısa satır.
  final String? short;

  /// Dokununca açılan ders; yoksa null.
  final String? courseId;

  /// Dokununca Telefonlarım açılır.
  final bool phone;
}

const _statusText = {
  'present': 'Burda',
  'late': 'Geç',
  'absent': 'Gelmedi',
  'excused': 'Mazeretli',
};
const _keepDays = 45;

/// Öğrencinin bildirimleri ve telefonları; ekranlar dinler. Oturum kapanınca bırakır, açılınca yeniden abone olur:
/// aynı öğrenci yeniden girerse eski veride kalmasın.
class NoticeCenter extends ChangeNotifier {
  NoticeCenter._() {
    Session.instance.addListener(ensure);
  }
  static final instance = NoticeCenter._();

  String? _sid;
  StreamSubscription? _data;
  StreamSubscription? _student;
  MyData? data;
  Doc? student;

  /// Veri gelmedi; ekranlar "Yüklenemedi" ve "Tekrar dene" gösterir.
  Object? error;
  List<Notice> items = const [];

  /// Buraya kadarkiler okundu. null: telefondan henüz okunmadı, o ana kadar hiçbir şey yeni sayılmaz.
  int? _seenAt;

  /// Liste bu telefonda hiç açılmadı: eski kayıtlar yeni sayılmaz ama kötü haber (sınır) görülene kadar yeni kalır.
  bool _never = false;

  bool isNew(Notice n) {
    final seen = _seenAt;
    if (seen == null || n.tone == NoticeTone.ok) return false;
    return n.at > seen || (_never && n.tone == NoticeTone.bad);
  }

  int get unread => items.where(isNew).length;

  /// Öğrenci oturumu varsa dinlemeye başlar (ya da öğrenci değiştiyse yeniden).
  void ensure() {
    final sid = Session.instance.sid;
    if (sid == _sid) return;
    _listen(sid);
  }

  /// Hatadan sonra yeniden abone olur.
  void retry() => _listen(Session.instance.sid);

  void _listen(String? sid) {
    _data?.cancel();
    _student?.cancel();
    _sid = sid;
    data = null;
    student = null;
    error = null;
    items = const [];
    _seenAt = null;
    if (sid == null) return notifyListeners();
    SharedPreferences.getInstance().then((p) {
      if (sid != _sid) return;
      final seen = p.getInt('noticesSeen.$sid');
      _never = seen == null;
      _seenAt = seen ?? p.getInt('noticesFrom.$sid');
      if (_seenAt == null) {
        _seenAt = DateTime.now().millisecondsSinceEpoch;
        p.setInt('noticesFrom.$sid', _seenAt!);
      }
      notifyListeners();
    });
    _data = watchMyData().listen(
      (d) {
        data = d;
        error = null;
        _rebuild();
      },
      onError: (Object e) {
        error = e;
        notifyListeners();
      },
    );
    _student = watchMyStudent().listen((s) {
      student = s;
      Session.instance.studentName = s?['name'] as String?;
      Session.instance.syncPaired(s?['phones'] as List? ?? const []);
      _rebuild();
    }, onError: (_) {});
  }

  /// Liste açıldı: buraya kadarkiler okundu.
  Future<void> markSeen() async {
    final sid = _sid;
    if (sid == null) return;
    // Sunucunun saati telefonunkinden ileriyse en yeni kayıt da okunmuş olsun.
    final seen = math.max(
      DateTime.now().millisecondsSinceEpoch,
      items.firstOrNull?.at ?? 0,
    );
    _seenAt = seen;
    _never = false;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setInt('noticesSeen.$sid', seen);
  }

  void _rebuild() {
    items = buildNotices(data, student, DateTime.now().millisecondsSinceEpoch);
    notifyListeners();
  }
}

/// Bildirimleri veriden türetir, yeniden eskiye.
List<Notice> buildNotices(MyData? d, Doc? student, int now) {
  final out = <Notice>[];
  final from = now - _keepDays * 86400000;
  final names = <String, String>{
    for (final c in d?.courses ?? const <Doc>[])
      c['id'] as String:
          '${(c['course'] as Doc?)?['name'] ?? (c['course'] as Doc?)?['code'] ?? c['id']}',
  };
  final events = {
    for (final e in d?.events ?? const <Doc>[]) e['id'] as String: e,
  };
  String course(Doc? e, [String? id]) =>
      // Dersin verisi hiç yoksa (listesinde olmadığı ders) cümle adsız başlamasın.
      names[e?['courseId'] ?? id] ??
      '${e?['title'] ?? 'Ders'}'.split(' · ').first;
  // Kayıtlı olmadığı dersin ekranı yoktur.
  String? link(Object? id) => names.containsKey(id) ? id as String : null;
  String when(Doc e) {
    final s = DateTime.fromMillisecondsSinceEpoch(ms(e['startAt']));
    return '${dayMonth(s)} ${hm(ms(e['startAt']))}'.replaceAll(' ', '\u00A0');
  }

  // Yoklama kayıtları: makbuz panele geçti; öğretmen düzeltti ya da elle işledi.
  for (final MapEntry(key: eventId, value: a)
      in (d?.attendance ?? const <String, Doc>{}).entries) {
    final e = events[eventId];
    final name = course(e, eventId.split('-').first);
    final app = a['source'] == 'app';
    final got = a['receivedAt'] != null
        ? ms(a['receivedAt'])
        : ms(a['deviceTime']);
    if (app && got > from) {
      final t = hm(ms(a['deviceTime']));
      out.add(
        a['listed'] == false
            ? Notice(
                'Kaydın alındı, listede değilsin',
                '$name, $t. Öğretmenin onaylayınca derse eklenirsin.',
                got,
                'alert',
                NoticeTone.soft,
                courseId: link(e?['courseId']),
              )
            : Notice(
                'Kaydın panelde',
                '$name, $t. Öğretmenin seni listede görüyor.',
                got,
                'check',
                NoticeTone.ok,
                short: name,
                courseId: link(e?['courseId']),
              ),
      );
    }
    final edited = a['editedAt'] != null ? ms(a['editedAt']) : 0;
    final status = _statusText[a['status']];
    if (edited > from && status != null) {
      final date = e == null
          ? ''
          : '${dayMonth(DateTime.fromMillisecondsSinceEpoch(ms(e['startAt']))).replaceAll(' ', '\u00A0')}: ';
      final reason = reasonForStudent(a['reason']);
      out.add(
        Notice(
          app ? 'Yoklaman düzeltildi' : 'Yoklaman işlendi',
          '$name, $date$status${reason == null ? '' : ', $reason'}.',
          edited,
          'sync',
          NoticeTone.soft,
          courseId: link(e?['courseId']),
        ),
      );
    }
  }

  // Oturumlar: telafi, iptal, saat ya da sınıf değişikliği (panelde elle; programdan düşenler hariç).
  for (final e in d?.events ?? const <Doc>[]) {
    final changed = e['updatedAt'] != null ? ms(e['updatedAt']) : 0;
    if (changed <= from || ms(e['startAt']) < now - 7 * 86400000) continue;
    final name = course(e);
    final room = e['roomId'] == null ? '' : ' · ${e['roomId']}';
    if (e['status'] == 'cancelled') {
      if (e['cancelReason'] == 'schedule') continue;
      final why = '${e['cancelReason'] ?? ''}'.trim();
      out.add(
        Notice(
          'Ders iptal edildi',
          '$name · ${when(e)}${why.isEmpty ? '' : ' · $why'}',
          changed,
          'x',
          NoticeTone.soft,
          courseId: link(e['courseId']),
        ),
      );
    } else if (e['kind'] == 'makeup') {
      out.add(
        Notice(
          'Telafi dersi eklendi',
          '$name · ${when(e)}$room',
          changed,
          'cal',
          NoticeTone.soft,
          courseId: link(e['courseId']),
        ),
      );
    } else if (e['edited'] == true) {
      out.add(
        Notice(
          'Ders saati değişti',
          '$name · yeni saat ${when(e)}$room',
          changed,
          'clock',
          NoticeTone.soft,
          courseId: link(e['courseId']),
        ),
      );
    }
  }

  // Devamsızlık sınırı: son hak, hak bitti, sınır aşıldı.
  for (final MapEntry(key: courseId, value: s)
      in (d?.summaries ?? const <String, Doc>{}).entries) {
    final q = d!.quotaOf(courseId);
    if (q == null || q.left > 1) continue;
    // Zamanı son devamsızlıktır: özet her kapanan derste yeniden yazılır, öğrenci gelse de bildirim yenilenirdi.
    var at = 0;
    for (final e in d.eventsOf(courseId)) {
      if (e['status'] != 'closed' || d.statusOf(e) != Status.absent) continue;
      at = math.max(at, ms(e['closedAt'] ?? e['endAt']));
      // Cihazsız ders öğretmen ilk kaydı elle girince sayılır; "Gelmedi" kapanışta değil o an oluşur. Oturumun özeti
      // başkasının düzeltmesinde, dersinki sonraki derste yenilenir: ikisinin eskisi alınır.
      if ((e['deviceIds'] as List? ?? const []).isEmpty) {
        at = math.max(at, math.min(ms(e['summarizedAt']), ms(s['updatedAt'])));
      }
      at = math.max(at, ms(d.attendance[e['id']]?['editedAt']));
    }
    if (at == 0) at = ms(s['updatedAt']);
    if (at <= from) continue;
    final name = names[courseId] ?? courseId;
    final title = q.left < 0
        ? 'Devamsızlık sınırını aştın'
        : q.left == 0
        ? 'Devamsızlık hakkın bitti'
        : '1 hakkın kaldı';
    out.add(
      Notice(
        title,
        '$name · ${q.limit} devamsızlık hakkının ${q.used}\'ini kullandın.',
        at,
        'alert',
        NoticeTone.bad,
        short: '$name · ${quotaText(q)}',
        courseId: link(courseId),
      ),
    );
  }

  // Telefonlar: eşleşme ve kaldırma (başkası numaranı kullanıyorsa öğrenci böyle fark eder).
  for (final p in (student?['phones'] as List? ?? const []).whereType<Map>()) {
    final label = phoneLabel(p);
    final paired = p['pairedAt'] != null ? ms(p['pairedAt']) : 0;
    final removed = p['removedAt'] != null ? ms(p['removedAt']) : 0;
    if (paired > from) {
      out.add(
        Notice(
          'Telefon eşleşti',
          '$label. Sen değilsen Telefonlarım\'dan kaldır.',
          paired,
          'phone',
          NoticeTone.soft,
          phone: true,
        ),
      );
    }
    if (removed > from) {
      out.add(
        Notice(
          'Telefon kaldırıldı',
          '$label artık yoklama veremez.',
          removed,
          'phone',
          NoticeTone.soft,
          phone: true,
        ),
      );
    }
  }

  out.sort((a, b) => b.at - a.at);
  return out.take(60).toList();
}

/// Telefonun görünen adı: eşleşirken yazılan (iPhone, Android telefon), yoksa "Telefon".
String phoneLabel(Map p) {
  final l = '${p['label'] ?? ''}'.trim();
  return l.isEmpty || l == 'telefon' ? 'Telefon' : l;
}
