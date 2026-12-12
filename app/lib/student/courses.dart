import 'package:flutter/material.dart';

import '../staff/data.dart' show Doc, Phase, Status, classify, ms, phase;
import '../staff/parts.dart' show BoxCard, EmptyCard, StatusChip;
import '../ui/reasons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'data.dart';
import 'request.dart';

// Derslerim ve Ders detayı (design/index.html 7, 7b): kayıtlı olduğu dersler; hafta hafta saat, cihaz ve durum.

const _short = ['', 'Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'];
const _long = [
  '',
  'Pazartesi',
  'Salı',
  'Çarşamba',
  'Perşembe',
  'Cuma',
  'Cumartesi',
  'Pazar',
];
const _kind = {'alttan': 'Alttan', 'erasmus': 'Erasmus', 'diger': 'Diğer'};
const _monthsShort = [
  'Oca',
  'Şub',
  'Mar',
  'Nis',
  'May',
  'Haz',
  'Tem',
  'Ağu',
  'Eyl',
  'Eki',
  'Kas',
  'Ara',
];

Map? _slot(Doc c) {
  final s = (c['schedule'] as List? ?? const []).cast<Map>();
  return s.isEmpty ? null : s.first;
}

class MyCoursesScreen extends StatefulWidget {
  const MyCoursesScreen({super.key});
  @override
  State<MyCoursesScreen> createState() => _MyCoursesScreenState();
}

class _MyCoursesScreenState extends State<MyCoursesScreen> {
  late final Stream<MyData> _data = watchMyData();

  @override
  Widget build(BuildContext context) => StreamBuilder<MyData>(
    stream: _data,
    builder: (context, snap) {
      final d = snap.data;
      final list = d?.courses ?? const [];
      final active = list
          .where((c) => (c['enrollment'] as Doc)['status'] == 'active')
          .toList();
      return ListView(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 120),
        children: [
          Text('Derslerim', style: t(28, w: FontWeight.w800, ls: -.035)),
          const SizedBox(height: 4),
          Text(
            '${active.length} ders',
            style: t(13.5, w: FontWeight.w500, c: C.muted),
          ),
          const SizedBox(height: 16),
          if (snap.hasError)
            Text(
              errorText(snap.error!),
              style: t(14, w: FontWeight.w700, c: C.bad),
            ),
          if (d == null && !snap.hasError)
            const Padding(
              padding: EdgeInsets.all(30),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (d != null && list.isEmpty)
            const EmptyCard(
              'Kayıtlı dersin yok',
              'Öğretmenin seni dersin listesine ekleyince dersin burada görünür.',
            ),
          for (final c in list)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: GestureDetector(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => MyCourseScreen(courseId: c['id'] as String),
                  ),
                ),
                child: _CourseRow(c),
              ),
            ),
        ],
      );
    },
  );
}

class _CourseRow extends StatelessWidget {
  const _CourseRow(this.c);
  final Doc c;
  @override
  Widget build(BuildContext context) {
    final course = c['course'] as Doc;
    final enr = c['enrollment'] as Doc;
    final s = _slot(course);
    final dropped = enr['status'] != 'active';
    return Opacity(
      opacity: dropped ? .6 : 1,
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          boxShadow: shadow,
        ),
        child: Row(
          children: [
            Container(
              width: 52,
              height: 48,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: C.brandS,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                s == null
                    ? '—'
                    : '${_short[(s['day'] as num).toInt()]}\n${s['start']}',
                textAlign: TextAlign.center,
                style: t(
                  13,
                  w: FontWeight.w800,
                  c: C.brandD,
                  h: 1.25,
                  num: true,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${course['name'] ?? c['id']}',
                    style: t(14.5, w: FontWeight.w700),
                  ),
                  const SizedBox(height: 2),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    children: [
                      Text(
                        '${course['code'] ?? ''} · ${course['roomId'] ?? ''}${dropped ? ' · bıraktın' : ''}',
                        style: t(12.5, w: FontWeight.w500, c: C.muted),
                      ),
                      if (_kind[enr['kind']] != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: C.brandS,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            _kind[enr['kind']]!,
                            style: t(11.5, w: FontWeight.w700, c: C.brandD),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const BIcon('chev', color: C.muted),
          ],
        ),
      ),
    );
  }
}

/// Ders detayı: devam, devamsızlık hakkı, hafta hafta kayıtlar.
class MyCourseScreen extends StatefulWidget {
  const MyCourseScreen({super.key, required this.courseId});
  final String courseId;
  @override
  State<MyCourseScreen> createState() => _MyCourseScreenState();
}

class _MyCourseScreenState extends State<MyCourseScreen> {
  late final Stream<MyData> _data = watchMyData();

  @override
  Widget build(BuildContext context) => Scaffold(
    body: AppScreen(
      plain: true,
      padding: EdgeInsets.zero,
      child: StreamBuilder<MyData>(
        stream: _data,
        builder: (context, snap) {
          final d = snap.data;
          if (d == null) {
            return const Center(child: CircularProgressIndicator());
          }
          final entry = d.courses
              .where((c) => c['id'] == widget.courseId)
              .firstOrNull;
          final course = (entry?['course'] as Doc?) ?? const {};
          final s = _slot(course);
          final now = DateTime.now().millisecondsSinceEpoch;
          // Başlamış ya da bitmiş, iptal edilmemiş oturumlar: yeniden eskiye.
          final weeks = d
              .eventsOf(widget.courseId)
              .where(
                (e) =>
                    e['status'] != 'cancelled' &&
                    startOf(e) <= now + 15 * 60000,
              )
              .toList()
              .reversed
              .toList();
          final all = d
              .eventsOf(widget.courseId)
              .where((e) => e['status'] != 'cancelled')
              .toList();
          final firstStart = all.isEmpty ? null : startOf(all.first);
          final statuses = [
            for (final e in weeks) classify(d.attendance[e['id']], e, true),
          ];
          // Yoklaması alınmamış oturum (durum null) işlenen sayılmaz.
          final held = [
            for (final (i, e) in weeks.indexed)
              if (phase(e) == Phase.done && statuses[i] != null) e,
          ].length;
          final came = [
            for (final (i, e) in weeks.indexed)
              if (phase(e) != Phase.soon &&
                  (statuses[i] == Status.present || statuses[i] == Status.late))
                e,
          ].length;
          final sum = d.summaries[widget.courseId];
          final limit = (sum?['limit'] as num?)?.toInt();
          final absent =
              (sum?['absent'] as num?)?.toInt() ??
              statuses.where((x) => x == Status.absent).length;
          final pct = held == 0 ? 0.0 : came / held;
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 40),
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
                      'Ders',
                      textAlign: TextAlign.center,
                      style: t(18, w: FontWeight.w800),
                    ),
                  ),
                  RoundButton(
                    'hand',
                    label: 'Öğretmene bildir',
                    onTap: weeks.isEmpty
                        ? null
                        : () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => RequestScreen(
                                event: weeks.first,
                                initial: 'wrong-record',
                              ),
                            ),
                          ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                '${course['name'] ?? widget.courseId}',
                style: t(22, w: FontWeight.w800, ls: -.025),
              ),
              const SizedBox(height: 4),
              Text(
                '${course['code'] ?? ''}${s != null ? ' · ${_long[(s['day'] as num).toInt()]} ${s['start']}' : ''} · ${course['roomId'] ?? ''} sınıfı',
                style: t(13.5, w: FontWeight.w600, c: C.muted, num: true),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: _Tile(
                      'Devam',
                      '$came',
                      '/$held',
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: pct,
                          minHeight: 8,
                          color: pct < .7 ? C.warn : C.okFill,
                          backgroundColor: C.line,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _Tile(
                      'Devamsızlık hakkı',
                      '$absent',
                      limit == null ? '' : '/$limit',
                      limit == null || limit == 0
                          ? Text(
                              'henüz hesaplanmadı',
                              style: t(11.5, c: C.muted),
                            )
                          : Row(
                              children: [
                                for (var i = 0; i < limit.clamp(0, 12); i++)
                                  Container(
                                    width: 16,
                                    height: 8,
                                    margin: const EdgeInsets.only(right: 5),
                                    decoration: BoxDecoration(
                                      color: i < absent ? C.bad : C.line,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                  ),
                              ],
                            ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Text('Haftalar', style: t(15, w: FontWeight.w800)),
              const SizedBox(height: 10),
              if (weeks.isEmpty)
                Text('Henüz işlenen oturum yok.', style: t(14, c: C.muted)),
              for (final (i, e) in weeks.indexed)
                _WeekRow(
                  event: e,
                  att: d.attendance[e['id']],
                  status: statuses[i],
                  week: firstStart == null
                      ? null
                      : ((startOf(e) - firstStart) ~/ (7 * 86400000)) + 1,
                ),
            ],
          );
        },
      ),
    ),
  );
}

class _Tile extends StatelessWidget {
  const _Tile(this.label, this.big, this.sub, this.bottom);
  final String label;
  final String big;
  final String sub;
  final Widget bottom;
  @override
  Widget build(BuildContext context) => BoxCard(
    padding: const EdgeInsets.fromLTRB(14, 14, 14, 13),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: t(12.5, w: FontWeight.w700, c: C.muted),
        ),
        const SizedBox(height: 4),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: big,
                style: t(34, w: FontWeight.w800, ls: -.04, h: 1.05, num: true),
              ),
              TextSpan(
                text: sub,
                style: t(15, w: FontWeight.w700, c: C.muted, num: true),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        bottom,
      ],
    ),
  );
}

class _WeekRow extends StatelessWidget {
  const _WeekRow({
    required this.event,
    required this.att,
    required this.status,
    required this.week,
  });
  final Doc event;
  final Doc? att;
  final Status? status;
  final int? week;
  @override
  Widget build(BuildContext context) {
    final d = DateTime.fromMillisecondsSinceEpoch(startOf(event));
    final live = phase(event) == Phase.live;
    final a = att;
    final sub = a == null
        ? (live ? 'Yoklama açık' : 'Kayıt yok')
        : a['source'] == 'manual' || a['reason'] != null
        ? 'Elle · ${'${a['reason'] ?? 'düzeltme'}'.toLowerCase()}'
        : '${hm(ms(a['deviceTime']))} · ${a['deviceId'] ?? ''}';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: shadow,
      ),
      child: Row(
        children: [
          SizedBox(
            width: 46,
            child: Column(
              children: [
                Text(
                  '${d.day}',
                  style: t(18, w: FontWeight.w800, h: 1, num: true),
                ),
                Text(
                  _monthsShort[d.month - 1],
                  style: t(12, w: FontWeight.w600, c: C.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  event['kind'] == 'makeup'
                      ? 'Telafi'
                      : (week == null ? 'Oturum' : '$week. hafta'),
                  style: t(14.5, w: FontWeight.w700),
                ),
                Text(
                  sub,
                  style: t(12.5, w: FontWeight.w500, c: C.muted, num: true),
                ),
              ],
            ),
          ),
          if (live && a == null) const SizedBox() else StatusChip(status),
        ],
      ),
    );
  }
}
