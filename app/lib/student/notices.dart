import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../session.dart';
import '../staff/data.dart' show Doc, ms;
import '../ui/widgets.dart' show dayMonth, hm;
import 'data.dart';

// Bildirimler (design/index.html 6b, DESIGN.md "Bildirim listesi"): öğrencinin kaydına ve derslerine olan her değişiklik.
// Ayrı bir koleksiyon yok; liste öğrencinin zaten okuduğu veriden türetilir: yoklama kayıtları (panele geçti, düzeltildi),
// oturumlar (telafi, iptal, saat değişikliği), devam özetleri (sınır uyarısı) ve telefonlar (eşleşti, kaldırıldı).
// Okunmamış: son açılıştan sonraki bildirimler (telefonda saklanır). Telefona bildirim (push) sonraki aşamada.

enum NoticeTone { ok, brand, bad, soft }

class Notice {
  const Notice(this.title, this.body, this.at, this.icon, this.tone);
  final String title;
  final String body;
  final int at;
  final String icon;
  final NoticeTone tone;
}

const _statusText = {
  'present': 'Burda',
  'late': 'Geç',
  'absent': 'Gelmedi',
  'excused': 'Mazeretli',
};
const _keepDays = 45;

/// Öğrencinin bildirimleri ve telefonları; ekranlar dinler. Öğrenci değişince yeniden abone olur.
class NoticeCenter extends ChangeNotifier {
  NoticeCenter._();
  static final instance = NoticeCenter._();

  String? _sid;
  StreamSubscription? _data;
  StreamSubscription? _student;
  MyData? data;
  Doc? student;
  int seenAt = 0;
  List<Notice> items = const [];

  int get unread => items.where((n) => n.at > seenAt).length;

  /// Öğrenci oturumu varsa dinlemeye başlar (ya da öğrenci değiştiyse yeniden).
  void ensure() {
    final sid = Session.instance.sid;
    if (sid == _sid) return;
    _data?.cancel();
    _student?.cancel();
    _sid = sid;
    data = null;
    student = null;
    items = const [];
    if (sid == null) return notifyListeners();
    SharedPreferences.getInstance().then((p) {
      seenAt = p.getInt('noticesSeen.$sid') ?? 0;
      notifyListeners();
    });
    _data = watchMyData().listen((d) {
      data = d;
      _rebuild();
    }, onError: (_) {});
    _student = watchMyStudent().listen((s) {
      student = s;
      Session.instance.syncPaired(s?['phones'] as List? ?? const []);
      _rebuild();
    }, onError: (_) {});
  }

  /// Liste açıldı: buraya kadarkiler okundu.
  Future<void> markSeen() async {
    final sid = _sid;
    if (sid == null) return;
    seenAt = DateTime.now().millisecondsSinceEpoch;
    final p = await SharedPreferences.getInstance();
    await p.setInt('noticesSeen.$sid', seenAt);
    notifyListeners();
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
      names[e?['courseId'] ?? id] ?? '${e?['title'] ?? ''}'.split(' · ').first;
  String when(Doc e) {
    final s = DateTime.fromMillisecondsSinceEpoch(ms(e['startAt']));
    return '${dayMonth(s)} ${hm(ms(e['startAt']))}';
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
              )
            : Notice(
                'Kaydın panelde',
                '$name, $t. Öğretmenin seni listede görüyor.',
                got,
                'check',
                NoticeTone.ok,
              ),
      );
    }
    final edited = a['editedAt'] != null ? ms(a['editedAt']) : 0;
    final status = _statusText[a['status']];
    if (edited > from && status != null) {
      final date = e == null
          ? ''
          : '${dayMonth(DateTime.fromMillisecondsSinceEpoch(ms(e['startAt'])))}: ';
      final reason = '${a['reason'] ?? ''}'.trim();
      out.add(
        Notice(
          app ? 'Yoklaman düzeltildi' : 'Yoklaman işlendi',
          '$name, $date$status${reason.isEmpty ? '' : ', ${reason.toLowerCase()}'}.',
          edited,
          'sync',
          NoticeTone.soft,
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
        ),
      );
    }
  }

  // Devamsızlık sınırı: son hak, hak bitti, sınır aşıldı.
  for (final MapEntry(key: courseId, value: s)
      in (d?.summaries ?? const <String, Doc>{}).entries) {
    final left = s['absencesLeft'];
    final limit = s['limit'];
    final at = s['updatedAt'] != null ? ms(s['updatedAt']) : 0;
    if (left is! int || limit is! int || limit <= 0 || left > 1 || at <= from) {
      continue;
    }
    final name = names[courseId] ?? courseId;
    final title = left < 0
        ? 'Devamsızlık sınırını aştın'
        : left == 0
        ? 'Devamsızlık hakkın bitti'
        : '1 hakkın kaldı';
    out.add(
      Notice(
        title,
        '$name · $limit devamsızlık hakkının ${s['absent'] ?? limit - left}\'ini kullandın.',
        at,
        'alert',
        NoticeTone.bad,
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
