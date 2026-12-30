import 'package:flutter/material.dart';

import '../staff/data.dart' show ms;
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'courses.dart' show openCourse;
import 'data.dart';
import 'notices.dart';
import 'parts.dart';
import 'phones.dart';
import 'tally.dart';

// Bildirimler: gün gün, yeniden eskiye. Panele geçen kayıtlar gün başına tek satırda toplanır; düzeltme, iptal, telafi,
// sınır ve telefon tek tek durur ve dokununca ilgili ders ya da Telefonlarım açılır.

class NoticesScreen extends StatefulWidget {
  const NoticesScreen({super.key});
  @override
  State<NoticesScreen> createState() => _NoticesScreenState();
}

class _NoticesScreenState extends State<NoticesScreen> {
  final _center = NoticeCenter.instance;

  /// Bu açılışta yeni olanlar: liste açılınca okundu sayılır ama noktaları ekran kapanana kadar durur.
  final _fresh = <int>{};

  void _see() {
    final news = _center.items.where(_center.isNew);
    if (_center.data == null || news.isEmpty) return;
    _fresh.addAll(news.map((n) => n.at));
    WidgetsBinding.instance.addPostFrameCallback((_) => _center.markSeen());
  }

  /// Bir saat içinde başlayacak ders; okunmamışa sayılmaz, liste açıkken hesaplanır.
  Notice? _reminder(MyData d) {
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final e in d.events) {
      final start = ms(e['startAt']);
      if (e['status'] == 'cancelled' ||
          start < now ||
          start > now + 3600000 ||
          d.attendance.containsKey(e['id'])) {
        continue;
      }
      final open = start - ((e['openBeforeMin'] as num?) ?? 10).toInt() * 60000;
      final id = e['courseId'] as String;
      return Notice(
        'Sıradaki dersin ${hm(start)}',
        [
          d.nameOf(id),
          if (e['roomId'] != null) '${e['roomId']}',
          if (open > now) 'yoklama açılışı ${hm(open)}',
        ].join(' · '),
        now,
        'clock',
        NoticeTone.brand,
        courseId: id,
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => MyDataBuilder(
    builder: (context, d, _) {
      _see();
      return AppPage(
        children: [
          const BackRow(),
          const Lead('Bildirimler', ''),
          ...dataStates(
            d,
            title: 'Bildirimlerin yüklenemedi',
            skeleton: [Skeleton.rows(5)],
            body: _body,
          ),
        ],
      );
    },
  );

  List<Widget> _body(MyData d) {
    final days = <DateTime, List<Notice>>{};
    for (final n in [?_reminder(d), ..._center.items]) {
      final t = DateTime.fromMillisecondsSinceEpoch(n.at);
      days.putIfAbsent(DateTime(t.year, t.month, t.day), () => []).add(n);
    }
    if (days.isEmpty) {
      return const [
        StateCard(
          title: 'Henüz bildirim yok',
          text:
              'Kaydın düzeltilince, dersin iptal olunca, telafi eklenince ya da devamsızlık hakkın azalınca burada görürsün.',
          icon: 'bell',
        ),
      ];
    }
    return [
      for (final MapEntry(key: day, value: list) in days.entries)
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Text(relDay(day), style: T.label),
              ),
            ),
            const SizedBox(height: 8),
            ListCard(
              indent: 66,
              children: [
                for (final n in list)
                  if (n.tone != NoticeTone.ok)
                    _NoticeRow(
                      n,
                      fresh: _fresh.contains(n.at),
                      time:
                          relDay(day) == 'Bugün' && n.tone != NoticeTone.brand,
                    ),
                if (list.where((n) => n.tone == NoticeTone.ok).toList()
                    case final ok when ok.isNotEmpty)
                  _NoticeRow(_together(ok)),
              ],
            ),
          ],
        ),
    ];
  }

  /// Günün panele geçen kayıtları tek satırda; hepsi aynı derstense satır o dersi açar.
  static Notice _together(List<Notice> ok) {
    final names = {for (final n in ok.reversed) n.short ?? n.body};
    final ids = {for (final n in ok) n.courseId};
    return Notice(
      ok.length == 1 ? 'Kaydın panelde' : '${ok.length} kaydın panelde',
      names.join(', '),
      ok.first.at,
      'check',
      NoticeTone.ok,
      courseId: ids.length == 1 ? ids.first : null,
    );
  }
}

class _NoticeRow extends StatelessWidget {
  const _NoticeRow(this.n, {this.fresh = false, this.time = false});
  final Notice n;
  final bool fresh;

  /// Saat yalnızca bugünkü satırda yazılır; eskilerde gün yeter.
  final bool time;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (n.tone) {
      NoticeTone.ok => (C.ok, C.ink),
      NoticeTone.brand => (C.brandS, C.brandD),
      NoticeTone.bad => (C.badS, C.bad),
      NoticeTone.soft => (C.soft, C.ink2),
    };
    final open = n.courseId != null
        ? () => openCourse(context, n.courseId!)
        : n.phone
        ? () => Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (_) => const PhonesScreen()))
        : null;
    final row = Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox.square(
            dimension: 40,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // Panele geçen kayıt olağandır: işareti küçük durur, önemli olanlar öne çıkar.
                n.tone == NoticeTone.ok
                    ? IconDisc(
                        n.icon,
                        size: 28,
                        icon: 15,
                        bg: bg,
                        fg: fg,
                        stroke: 2.8,
                      )
                    : IconDisc(n.icon, size: 40, icon: 19, bg: bg, fg: fg),
                if (fresh)
                  Positioned(
                    top: -1,
                    right: -1,
                    child: Semantics(
                      label: 'Yeni',
                      child: Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          color: C.brand,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2.5),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: Text(n.title, style: T.item)),
                    if (time)
                      Padding(
                        padding: const EdgeInsets.only(left: 8, top: 1),
                        child: Text(
                          hm(n.at),
                          style: T.meta.on(fresh ? C.brandD : C.muted),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(n.short ?? n.body, style: T.meta),
              ],
            ),
          ),
          if (open != null)
            const Padding(
              padding: EdgeInsets.only(left: 8),
              child: SizedBox(
                height: 40,
                child: BIcon('chev', size: 18, color: C.ctl),
              ),
            ),
        ],
      ),
    );
    if (open == null) return MergeSemantics(child: row);
    return Tappable(radius: R.row, scale: 1, onTap: open, child: row);
  }
}
