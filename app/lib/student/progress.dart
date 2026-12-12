import 'package:flutter/material.dart';

import '../staff/data.dart' show Doc, Phase, Status, classify, phase;
import '../staff/parts.dart' show BoxCard, EmptyCard;
import '../ui/reasons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'courses.dart' show MyCourseScreen;
import 'data.dart';

// Devamım (design/index.html 8): dönemin devam oranı, haftalık çubuklar, sınıra yaklaşan ders, ders ders devam.
// Oran = (Burda + Geç) / (işlenen − Mazeretli); Mazeretli orana katılmaz (DESIGN.md).

class ProgressScreen extends StatefulWidget {
  const ProgressScreen({super.key});
  @override
  State<ProgressScreen> createState() => _ProgressScreenState();
}

class _Week {
  int came = 0;
  int held = 0;
  bool late = false;
  bool absent = false;
}

class _ProgressScreenState extends State<ProgressScreen> {
  late final Stream<MyData> _data = watchMyData();

  @override
  Widget build(BuildContext context) => StreamBuilder<MyData>(
    stream: _data,
    builder: (context, snap) {
      final d = snap.data;
      final children = <Widget>[
        Text('Devamım', style: t(28, w: FontWeight.w800, ls: -.035)),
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
      ];
      if (d != null) children.addAll(_body(context, d));
      return ListView(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 120),
        children: children,
      );
    },
  );

  List<Widget> _body(BuildContext context, MyData d) {
    final active = {
      for (final c in d.courses)
        if ((c['enrollment'] as Doc)['status'] == 'active')
          c['id'] as String: c['course'] as Doc,
    };
    final done = d.events
        .where(
          (e) =>
              active.containsKey(e['courseId']) &&
              e['status'] != 'cancelled' &&
              phase(e) == Phase.done,
        )
        .toList();
    if (active.isEmpty) {
      return [
        const EmptyCard(
          'Henüz devam bilgin yok',
          'Bir dersin listesine eklenince ve dersler işlenince burada görünür.',
        ),
      ];
    }

    // Ders ders ve hafta hafta say.
    final per = <String, (int came, int counted)>{};
    final weeks = <int, _Week>{};
    var came = 0, counted = 0;
    final first = done.isEmpty
        ? DateTime.now().millisecondsSinceEpoch
        : startOf(done.first);
    for (final e in done) {
      final s = classify(d.attendance[e['id']], e, true);
      if (s == null || s == Status.excused) continue; // yoklaması alınmamış ya da mazeretli
      final ok = s == Status.present || s == Status.late;
      final cid = e['courseId'] as String;
      final p = per[cid] ?? (0, 0);
      per[cid] = (p.$1 + (ok ? 1 : 0), p.$2 + 1);
      came += ok ? 1 : 0;
      counted++;
      final w = weeks.putIfAbsent(
        (startOf(e) - first) ~/ (7 * 86400000),
        _Week.new,
      );
      w.held++;
      w.came += ok ? 1 : 0;
      w.late |= s == Status.late;
      w.absent |= s == Status.absent;
    }
    final rate = counted == 0 ? null : (came / counted * 100).round();
    final nWeeks = weeks.isEmpty
        ? 0
        : weeks.keys.reduce((a, b) => a > b ? a : b) + 1;

    // Sınırdaki ders: devamsızlık hakkından en çok bir kaldı (summarize özeti).
    final risky = [
      for (final id in active.keys)
        if (d.summaries[id] case final s?
            when (s['limit'] as num? ?? 0) > 0 &&
                (s['absencesLeft'] as num? ?? 99) <= 1)
          (id, s),
    ];

    return [
      Container(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        decoration: BoxDecoration(
          color: C.ink,
          borderRadius: BorderRadius.circular(30),
          boxShadow: liftShadow,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Devam oranın',
                        style: t(
                          13,
                          w: FontWeight.w700,
                          c: const Color(0xFF9AA6BA),
                        ),
                      ),
                      Text(
                        rate == null ? '—' : '%$rate',
                        style: t(
                          64,
                          w: FontWeight.w800,
                          c: Colors.white,
                          ls: -.05,
                          h: .95,
                          num: true,
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '$came / $counted',
                      style: t(
                        20,
                        w: FontWeight.w800,
                        c: Colors.white,
                        num: true,
                      ),
                    ),
                    Text(
                      'ders',
                      style: t(
                        12,
                        w: FontWeight.w600,
                        c: const Color(0xFF9AA6BA),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 64,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < (nWeeks == 0 ? 1 : nWeeks); i++)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: Builder(
                          builder: (_) {
                            final w = weeks[i];
                            final h = w == null || w.held == 0
                                ? .18
                                : (w.came / w.held).clamp(.18, 1.0);
                            final c = w == null
                                ? const Color(0xFF243049)
                                : (w.absent ? C.bad : (w.late ? C.warn : C.ok));
                            return FractionallySizedBox(
                              heightFactor: h,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: c,
                                  borderRadius: BorderRadius.circular(5),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '${nWeeks == 0 ? 'Henüz işlenen ders yok' : '$nWeeks hafta'} · yeşil burda, amber geç, kırmızı gelmedi',
              style: t(11.5, w: FontWeight.w600, c: const Color(0xFF9AA6BA)),
            ),
          ],
        ),
      ),
      for (final (id, s) in risky) ...[
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: C.badS,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: const BoxDecoration(
                  color: C.bad,
                  shape: BoxShape.circle,
                ),
                child: const BIcon('alert', size: 18, color: Colors.white),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${active[id]?['name'] ?? id}: sınırdasın',
                      style: t(14.5, w: FontWeight.w800, c: C.bad),
                    ),
                    Text(
                      '${s['limit']} devamsızlık hakkının ${s['absent']}\'ini kullandın.',
                      style: t(13, w: FontWeight.w600, c: C.ink2),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 20),
      Text('Derslerin', style: t(15, w: FontWeight.w800)),
      const SizedBox(height: 10),
      BoxCard(
        child: Column(
          children: [
            for (final (i, id) in active.keys.indexed) ...[
              if (i > 0) const SizedBox(height: 14),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => MyCourseScreen(courseId: id),
                  ),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${active[id]?['name'] ?? id}',
                            style: t(14, w: FontWeight.w700),
                          ),
                        ),
                        Text(
                          '${per[id]?.$1 ?? 0} / ${per[id]?.$2 ?? 0}',
                          style: t(13, w: FontWeight.w800, num: true),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Builder(
                      builder: (_) {
                        final p = per[id];
                        final v = p == null || p.$2 == 0 ? 0.0 : p.$1 / p.$2;
                        return ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: v,
                            minHeight: 8,
                            color: v < .7 ? C.warn : C.okFill,
                            backgroundColor: C.line,
                          ),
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
    ];
  }
}
