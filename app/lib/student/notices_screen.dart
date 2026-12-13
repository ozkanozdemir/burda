import 'package:flutter/material.dart';

import '../staff/data.dart' show Doc, ms;
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'notices.dart';

// Bildirimler (design/index.html 6b): "Bugün" ve "Daha önce" grupları; okunmamışın saati mavi, önünde nokta.
// Yaklaşan ders hatırlatması liste açıkken hesaplanır, okunmamışa sayılmaz.

class NoticesScreen extends StatefulWidget {
  const NoticesScreen({super.key});
  @override
  State<NoticesScreen> createState() => _NoticesScreenState();
}

class _NoticesScreenState extends State<NoticesScreen> {
  final c = NoticeCenter.instance;
  late final int _prevSeen = c.seenAt;

  @override
  void initState() {
    super.initState();
    c.ensure();
    // Açılınca okundu sayılır; bu açılışta yeniler yine vurgulu görünür.
    WidgetsBinding.instance.addPostFrameCallback((_) => c.markSeen());
  }

  /// Bugün, bir saat içinde başlayacak ders (iptal edilmemiş, kaydı yok).
  Notice? _reminder() {
    final d = c.data;
    if (d == null) return null;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final e in d.events) {
      final start = ms(e['startAt']);
      final skip =
          e['status'] == 'cancelled' ||
          start < now ||
          start > now + 3600000 ||
          d.attendance.containsKey(e['id']);
      if (skip) continue;
      final min = ((start - now) / 60000).ceil();
      final open = start - ((e['openBeforeMin'] as num?) ?? 10).toInt() * 60000;
      final room = e['roomId'] == null ? '' : ' · ${e['roomId']}';
      return Notice(
        'Ders $min dakika sonra',
        '${_courseName(d.courses, e)}$room. Yoklama ${hm(open)}\'de açılır.',
        now,
        'clock',
        NoticeTone.brand,
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: AppScreen(
      plain: true,
      child: ListenableBuilder(
        listenable: c,
        builder: (context, _) {
          final r = _reminder();
          final all = [?r, ...c.items];
          final today = DateTime.now();
          final start = DateTime(
            today.year,
            today.month,
            today.day,
          ).millisecondsSinceEpoch;
          final todays = all.where((n) => n.at >= start).toList();
          final before = all.where((n) => n.at < start).toList();
          return ListView(
            padding: const EdgeInsets.only(bottom: 40),
            children: [
              Row(
                children: [
                  RoundButton(
                    'back',
                    label: 'Geri',
                    onTap: () => Navigator.pop(context),
                  ),
                  Expanded(
                    child: Text(
                      'Bildirimler',
                      textAlign: TextAlign.center,
                      style: t(17, w: FontWeight.w800),
                    ),
                  ),
                  const SizedBox(width: 44),
                ],
              ),
              const SizedBox(height: 18),
              if (c.data == null)
                const Padding(
                  padding: EdgeInsets.all(30),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (all.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 30),
                  child: Text(
                    'Henüz bildirim yok. Kaydın panele geçince, yoklaman düzeltilince ya da dersin değişince burada görünür.',
                    style: t(14, c: C.muted),
                    textAlign: TextAlign.center,
                  ),
                ),
              if (todays.isNotEmpty) ...[
                _group('Bugün'),
                for (final n in todays) _row(n, today: true),
              ],
              if (before.isNotEmpty) ...[
                _group('Daha önce'),
                for (final n in before) _row(n, today: false),
              ],
              const SizedBox(height: 16),
              Text(
                'Bildirimler uygulamayı açınca görünür; telefona bildirim gönderimi sonraki aşamada.',
                style: t(12.5, c: C.muted),
                textAlign: TextAlign.center,
              ),
            ],
          );
        },
      ),
    ),
  );

  Widget _group(String s) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
    child: Text(
      s,
      style: t(13, w: FontWeight.w800, c: C.muted),
    ),
  );

  Widget _row(Notice n, {required bool today}) {
    final unread = n.at > _prevSeen && n.tone != NoticeTone.brand;
    final (bg, fg) = switch (n.tone) {
      NoticeTone.ok => (C.ok, C.ink),
      NoticeTone.brand => (C.brandS, C.brandD),
      NoticeTone.bad => (C.badS, C.bad),
      NoticeTone.soft => (C.soft, C.ink2),
    };
    final d = DateTime.fromMillisecondsSinceEpoch(n.at);
    final days = DateTime.now().difference(d).inDays;
    final time = today
        ? hm(n.at)
        : days < 6
        ? const ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'][d.weekday - 1]
        : dayMonth(d);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: shadow,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
            alignment: Alignment.center,
            child: BIcon(n.icon, size: 17, color: fg),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(n.title, style: t(14, w: FontWeight.w800)),
                    ),
                    if (unread)
                      Container(
                        width: 7,
                        height: 7,
                        margin: const EdgeInsets.only(right: 6),
                        decoration: const BoxDecoration(
                          color: C.brand,
                          shape: BoxShape.circle,
                        ),
                      ),
                    Text(
                      time,
                      style: t(
                        12,
                        w: FontWeight.w700,
                        c: unread ? C.brandD : C.muted,
                        num: true,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(n.body, style: t(12.5, c: C.ink2)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _courseName(List<Doc> courses, Doc e) {
  for (final c in courses) {
    if (c['id'] == e['courseId']) {
      return '${(c['course'] as Doc?)?['name'] ?? c['id']}';
    }
  }
  return '${e['title'] ?? ''}'.split(' · ').first;
}
