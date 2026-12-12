import 'package:flutter/material.dart';

import '../ui/reasons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'data.dart';
import 'event.dart';
import 'parts.dart';

// Dersler (panelin Dersler sayfası): kod kutulu liste; ayrıntıda öğrenci, ortalama devam, oturumlar, öğrenci listesi.

const _days = [
  '',
  'Pazartesi',
  'Salı',
  'Çarşamba',
  'Perşembe',
  'Cuma',
  'Cumartesi',
  'Pazar',
];

String schedule(Doc c) => (c['schedule'] as List? ?? const [])
    .map(
      (s) =>
          '${_days[(s['day'] as num).toInt()]} ${s['start']}–${s['end']}${s['roomId'] != null && s['roomId'] != c['roomId'] ? ' (${s['roomId']})' : ''}',
    )
    .join(', ');

class CoursesScreen extends StatefulWidget {
  const CoursesScreen({super.key});
  @override
  State<CoursesScreen> createState() => _CoursesScreenState();
}

class _CoursesScreenState extends State<CoursesScreen> {
  late final Stream<List<Doc>> _courses = watchCourses();

  @override
  Widget build(BuildContext context) => StreamBuilder<List<Doc>>(
    stream: _courses,
    builder: (context, snap) {
      final list = snap.data ?? const [];
      return ListView(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 120),
        children: [
          Text('Dersler', style: t(28, w: FontWeight.w800, ls: -.035)),
          Text(
            '${list.length} ders',
            style: t(13.5, w: FontWeight.w500, c: C.muted),
          ),
          const SizedBox(height: 16),
          if (snap.hasError)
            Text(
              errorText(snap.error!),
              style: t(14, w: FontWeight.w700, c: C.bad),
            ),
          if (!snap.hasData && !snap.hasError)
            const Padding(
              padding: EdgeInsets.all(30),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (snap.hasData && list.isEmpty)
            const EmptyCard(
              'Görebildiğin ders yok',
              'Ders öğretmen olarak eklendiğin ya da yönettiğin bölümde olduğunda burada görünür.',
            ),
          for (final c in list)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: GestureDetector(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => CourseScreen(course: c)),
                ),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(10, 10, 14, 10),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: shadow,
                  ),
                  child: Row(
                    children: [
                      CodeBox('${c['code'] ?? c['id']}'),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${c['name'] ?? ''}',
                              style: t(14.5, w: FontWeight.w700),
                            ),
                            Text(
                              '${c['roomId'] ?? ''} · ${schedule(c)}',
                              maxLines: 2,
                              style: t(12.5, w: FontWeight.w500, c: C.muted),
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '${c['activeCount'] ?? '—'}',
                            style: t(18, w: FontWeight.w800, num: true),
                          ),
                          Text(
                            'öğrenci',
                            style: t(11.5, w: FontWeight.w600, c: C.muted),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

/// Ders kodu kutusu: buz mavisi zemin, derin mavi 800 yazı.
class CodeBox extends StatelessWidget {
  const CodeBox(this.code, {super.key});
  final String code;
  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 46),
    height: 46,
    padding: const EdgeInsets.symmetric(horizontal: 9),
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: C.brandS,
      borderRadius: BorderRadius.circular(15),
    ),
    child: Text(
      code,
      style: t(13.5, w: FontWeight.w800, c: C.brandD),
    ),
  );
}

class CourseScreen extends StatefulWidget {
  const CourseScreen({super.key, required this.course});
  final Doc course;
  @override
  State<CourseScreen> createState() => _CourseScreenState();
}

class _CourseScreenState extends State<CourseScreen> {
  late final _roster = watchEnrollments(widget.course['id'] as String);
  late final _sessions = watchCourseEvents(widget.course['id'] as String);
  Map<String, String> _teachers = {};

  static const _kind = {
    'alttan': 'Alttan',
    'erasmus': 'Erasmus',
    'diger': 'Diğer',
  };
  static const _st = {
    'active': (C.okS, C.okInk, 'Aktif'),
    'dropped': (C.soft, C.ink2, 'Bıraktı'),
    'frozen': (C.warnS, C.warnInk, 'Dondurdu'),
  };

  @override
  void initState() {
    super.initState();
    memberNames(
      (widget.course['instructorUids'] as List? ?? const []).cast<String>(),
    ).then((m) {
      if (mounted) setState(() => _teachers = m);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.course;
    return Scaffold(
      body: AppScreen(
        plain: true,
        padding: EdgeInsets.zero,
        child: StreamBuilder<List<Doc>>(
          stream: _sessions,
          builder: (context, ss) => StreamBuilder<List<Doc>>(
            stream: _roster,
            builder: (context, rs) {
              final sessions = ss.data ?? const [];
              final roster = [...?rs.data]
                ..sort((a, b) => '${a['name']}'.compareTo('${b['name']}'));
              final active = roster
                  .where((r) => r['status'] == 'active')
                  .length;
              final held = sessions
                  .where(
                    (s) => phase(s) == Phase.done && s['status'] != 'cancelled',
                  )
                  .toList();
              final planned = sessions
                  .where((s) => s['status'] != 'cancelled')
                  .length;
              var came = 0, base = 0;
              for (final s in held) {
                final k = s['counts'] as Map?;
                if (k == null) continue;
                came +=
                    ((k['present'] ?? 0) as num).toInt() +
                    ((k['late'] ?? 0) as num).toInt();
                base +=
                    ((k['roster'] ?? 0) as num).toInt() -
                    ((k['excused'] ?? 0) as num).toInt();
              }
              final avg = base > 0 ? '%${(came / base * 100).round()}' : '—';
              final next = sessions
                  .where(
                    (s) => const [Phase.live, Phase.soon].contains(phase(s)),
                  )
                  .firstOrNull;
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
                      const Spacer(),
                      Chip2('${c['roomId'] ?? ''}', bg: C.brandS, fg: C.brandD),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '${c['code']} · ${c['name']}',
                    style: t(22, w: FontWeight.w800, ls: -.025, h: 1.15),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${_teachers.values.join(', ').isEmpty ? 'Öğretmen atanmadı' : _teachers.values.join(', ')} · ${schedule(c)}',
                    style: t(13.5, w: FontWeight.w600, c: C.muted),
                  ),
                  const SizedBox(height: 16),
                  BoxCard(
                    child: Wrap(
                      runSpacing: 14,
                      children: [
                        _fact('$active', 'Öğrenci'),
                        _fact(avg, 'Ortalama devam'),
                        _fact('${held.length} / $planned', 'İşlenen oturum'),
                        if (next != null)
                          _fact(
                            dayMonth(
                              DateTime.fromMillisecondsSinceEpoch(
                                ms(next['startAt']),
                              ),
                            ),
                            'Sıradaki oturum',
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text('Oturumlar', style: t(17, w: FontWeight.w800)),
                  const SizedBox(height: 10),
                  if (sessions.isEmpty)
                    Text('Henüz oturum yok.', style: t(14, c: C.muted)),
                  for (final s in sessions)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: GestureDetector(
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                EventScreen(eventId: s['id'] as String),
                          ),
                        ),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(18),
                            boxShadow: shadow,
                          ),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 74,
                                child: Text(
                                  dayMonth(
                                    DateTime.fromMillisecondsSinceEpoch(
                                      ms(s['startAt']),
                                    ),
                                  ),
                                  style: t(14, w: FontWeight.w800, num: true),
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  '${hm(ms(s['startAt']))}–${hm(ms(s['endAt']))} · ${s['roomId'] ?? ''}${s['kind'] == 'makeup' ? ' · telafi' : ''}${s['cancelReason'] != null ? ' · ${s['cancelReason'] == 'schedule' ? 'programdan çıktı' : s['cancelReason']}' : ''}',
                                  style: t(
                                    12.5,
                                    w: FontWeight.w600,
                                    c: C.muted,
                                    num: true,
                                  ),
                                ),
                              ),
                              if (s['counts'] != null) ...[
                                Text(
                                  '${(s['counts']['present'] ?? 0) + (s['counts']['late'] ?? 0)} / ${s['counts']['roster'] ?? 0}',
                                  style: t(13, w: FontWeight.w800, num: true),
                                ),
                                const SizedBox(width: 8),
                              ],
                              phaseChip(phase(s)),
                            ],
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: 20),
                  Text('Öğrenci listesi', style: t(17, w: FontWeight.w800)),
                  const SizedBox(height: 10),
                  if (roster.isEmpty)
                    Text('Listede öğrenci yok.', style: t(14, c: C.muted)),
                  if (roster.isNotEmpty)
                    BoxCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      child: Column(
                        children: [
                          for (final (i, r) in roster.indexed) ...[
                            if (i > 0)
                              const Divider(
                                height: 1,
                                color: C.line,
                                indent: 52,
                              ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 10,
                              ),
                              child: Row(
                                children: [
                                  ToneAv('${r['name'] ?? r['id']}', size: 32),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Flexible(
                                              child: Text(
                                                '${r['name'] ?? r['id']}',
                                                style: t(
                                                  14,
                                                  w: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                            if (_kind[r['kind']] != null) ...[
                                              const SizedBox(width: 6),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 2,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: C.brandS,
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                ),
                                                child: Text(
                                                  _kind[r['kind']]!,
                                                  style: t(
                                                    11.5,
                                                    w: FontWeight.w700,
                                                    c: C.brandD,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                        Text(
                                          '${maskNo('${r['no'] ?? ''}')} · ${r['source'] == 'obs' ? 'OBS' : 'Elle'}',
                                          style: t(
                                            12,
                                            w: FontWeight.w500,
                                            c: C.muted,
                                            num: true,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Builder(
                                    builder: (_) {
                                      final st = _st[r['status']];
                                      return Chip2(
                                        st?.$3 ?? '${r['status']}',
                                        bg: st?.$1 ?? C.soft,
                                        fg: st?.$2 ?? C.ink2,
                                      );
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _fact(String v, String label) => SizedBox(
    width: 150,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(v, style: t(22, w: FontWeight.w800, ls: -.03, num: true)),
        Text(
          label,
          style: t(12.5, w: FontWeight.w600, c: C.muted),
        ),
      ],
    ),
  );
}
