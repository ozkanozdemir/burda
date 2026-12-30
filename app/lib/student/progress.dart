import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../staff/data.dart' show Doc, Status;
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'courses.dart' show openCourse;
import 'data.dart';
import 'parts.dart';
import 'tally.dart';

// Devamım: önce sınırdaki ders (varsa), sonra dönemin devam oranı ve haftalar, sonra kalan hakka göre dersler.
// Oran = (Burda + Geç) / (işlenen − Mazeretli); sayım tally.dart'tadır.

class ProgressScreen extends StatelessWidget {
  const ProgressScreen({super.key});

  @override
  Widget build(BuildContext context) => MyDataBuilder(
    builder: (context, d, onWay) => AppList(
      children: [
        const PageHead('Devamım'),
        ...dataStates(
          d,
          title: 'Devam bilgin yüklenemedi',
          skeleton: [Skeleton.hero(height: 320, dark: true), Skeleton.rows(3)],
          body: (d) => _body(d, onWay),
        ),
      ],
    ),
  );

  List<Widget> _body(MyData d, OnWay onWay) {
    if (d.active.isEmpty) {
      return const [
        StateCard(
          title: 'Henüz devam bilgin yok',
          text:
              'Öğretmenin seni bir dersin listesine ekleyince ve ilk ders işlenince devamın burada görünür.',
          icon: 'chart',
        ),
      ];
    }
    final rows = [
      for (final c in d.active)
        (
          id: c['id'] as String,
          quota: d.quotaOf(c['id'] as String),
          tally: d.tally(d.eventsOf(c['id'] as String), onWay),
        ),
    ];
    // Hakkı en az kalan üstte; hakkı bilinmeyen sonda. Eşitlikte haftalık sıra bozulmaz.
    int left(int i) => rows[i].quota?.left ?? 1 << 20;
    final order = [for (var i = 0; i < rows.length; i++) i]
      ..sort((a, b) => left(a) != left(b) ? left(a) - left(b) : a - b);
    final sorted = [for (final i in order) rows[i]];
    final risky = [
      for (final r in sorted)
        if (r.quota case final q? when q.left <= 1) (r.id, q),
    ];
    final ids = {for (final r in rows) r.id};
    return [
      if (risky.isNotEmpty) _LimitCard(d, risky),
      _RateCard(
        d: d,
        onWay: onWay,
        events: [
          for (final e in d.events)
            if (ids.contains(e['courseId'])) e,
        ],
        // Hüküm yalnızca bütün derslerin hakkı biliniyorsa verilir.
        safe: risky.isEmpty && rows.every((r) => r.quota != null),
      ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle('Derslerin'),
          const SizedBox(height: 10),
          ListCard(
            children: [
              for (final r in sorted) _CourseRow(d, r.id, r.quota, r.tally),
            ],
          ),
        ],
      ),
    ];
  }
}

/// Devamsızlık sınırındaki dersler: kırmızı çizgili kart (DESIGN.md, Çizgili Bekleme Kuralı).
class _LimitCard extends StatelessWidget {
  const _LimitCard(this.d, this.items);
  final MyData d;
  final List<(String, Quota)> items;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(R.card),
      boxShadow: shadow,
    ),
    child: Stripes(
      kind: StripeKind.limit,
      radius: R.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, (id, q)) in items.indexed) ...[
            if (i > 0)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 18),
                child: SizedBox(
                  height: 1,
                  child: ColoredBox(color: Color(0x33B91C1C)),
                ),
              ),
            _row(context, id, q),
          ],
        ],
      ),
    ),
  );

  Widget _row(BuildContext context, String id, Quota q) => Tappable(
    radius: R.card,
    scale: 1,
    onTap: () => openCourse(context, id),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 14, 18),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (q.left > 0)
                  Text.rich(
                    TextSpan(
                      text: '${q.left}',
                      style: T.numeral.copyWith(
                        color: C.bad,
                        fontFeatures: const [],
                      ),
                      children: [
                        TextSpan(text: ' hak kaldı', style: T.title.on(C.bad)),
                      ],
                    ),
                  )
                else
                  Text(
                    q.left == 0 ? 'Hakkın bitti' : 'Sınırı aştın',
                    style: T.h2.on(C.bad),
                  ),
                const SizedBox(height: 6),
                Text(d.nameOf(id), style: T.title),
                const SizedBox(height: 4),
                Text(
                  '${quotaText(q)} ${switch (q.left) {
                    < 0 => 'Ne yapabileceğini öğretmeninle konuş.',
                    0 => 'Bir dersi daha kaçırırsan sınırı aşarsın.',
                    _ => 'Bir dersi daha kaçırırsan hakkın biter.',
                  }}',
                  style: T.meta.on(C.ink2),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          const BIcon('chev', size: 18, color: C.bad),
        ],
      ),
    ),
  );
}

/// Koyu kart: devam oranı, nasıl hesaplandığı ve haftalar.
class _RateCard extends StatelessWidget {
  const _RateCard({
    required this.d,
    required this.onWay,
    required this.events,
    required this.safe,
  });
  final MyData d;
  final OnWay onWay;
  final List<Doc> events;
  final bool safe;
  @override
  Widget build(BuildContext context) {
    final tally = d.tally(events, onWay);
    final text = t(15, w: FontWeight.w600, c: Colors.white, h: 1.4);
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: C.ink,
        borderRadius: BorderRadius.circular(R.hero),
        boxShadow: liftShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Devam oranın', style: T.label.on(C.darkMuted)),
          const SizedBox(height: 8),
          if (tally.counted == 0) ...[
            Text('Henüz hesaplanmadı', style: T.h2.on(Colors.white)),
            const SizedBox(height: 6),
            Text(
              'Yoklaması alınan ilk dersin bitince oranın burada görünür.',
              style: text.on(C.darkMuted),
            ),
          ] else ...[
            Text(
              '%${(tally.came / tally.counted * 100).round()}',
              style: T.display.on(Colors.white),
            ),
            const SizedBox(height: 12),
            Text(
              '${tally.counted} dersin ${tally.came} tanesinde burdaydın.${safe ? ' Bütün derslerinde hakkın var.' : ''}',
              style: text,
            ),
            const SizedBox(height: 20),
            _Weeks(d: d, onWay: onWay, events: events, spoken: tally.spoken),
            const SizedBox(height: 16),
            TallyLegend(tally, dark: true),
            const SizedBox(height: 12),
            Text(
              tally.of(Status.excused) > 0
                  ? 'Geç burda sayılır, mazeretli hesaba katılmaz.'
                  : 'Geç de burda sayılır.',
              style: T.meta.on(C.darkMuted),
            ),
          ],
        ],
      ),
    );
  }
}

/// Hafta hafta dersler: her ders bir parça. Altta gelinenler, üstte kaçırılanlar durur; parçanın rengi ve biçimi
/// durumunu söyler.
class _Weeks extends StatelessWidget {
  const _Weeks({
    required this.d,
    required this.onWay,
    required this.events,
    required this.spoken,
  });
  final MyData d;
  final OnWay onWay;
  final List<Doc> events;
  final String spoken;

  /// Dar ekranda parçalar seçilir kalsın diye en çok bu kadar son hafta çizilir.
  static const _max = 16;

  @override
  Widget build(BuildContext context) {
    final weeks = <int, Tally>{};
    // Hafta numarası her dönem baştan başlar: yalnızca son dönem çizilir.
    Object? term;
    for (final e in events.reversed) {
      final one = d.tally([e], onWay);
      final s = one.counts.entries.where((x) => x.value > 0).firstOrNull?.key;
      if (s == null) continue;
      if (weeks.isEmpty) term = e['termId'];
      if (e['termId'] != term) continue;
      weeks.putIfAbsent(d.weekOf(e), Tally.new).add(s);
    }
    final last = weeks.keys.reduce(math.max);
    final first = math.max(1, last - _max + 1);
    final most = weeks.values
        .map((w) => w.counted + w.of(Status.excused))
        .reduce(math.max);
    final h = (92 / most - 4).clamp(8.0, 18.0);
    return Semantics(
      label: '${last - first + 1} hafta: $spoken',
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, c) {
          final n = last - first + 1;
          final wide = c.maxWidth / n;
          // Hafta numarası sığmıyorsa aralıklı yazılır.
          final label = MediaQuery.textScalerOf(context).scale(22);
          final step = (label / wide).ceil();
          return Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = first; i <= last; i++)
                SizedBox(
                  width: wide,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final s in const [
                        Status.excused,
                        Status.absent,
                        Status.late,
                        Status.present,
                      ])
                        for (var k = 0; k < (weeks[i]?.of(s) ?? 0); k++)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(2, 0, 2, 4),
                            child: StatusMark(s, height: h, dark: true),
                          ),
                      const SizedBox(height: 2),
                      SizedBox(
                        height: MediaQuery.textScalerOf(context).scale(17),
                        child: (i - first) % step == 0
                            ? OverflowBox(
                                maxWidth: label * 1.5,
                                child: Text(
                                  '$i',
                                  style: T.label.on(C.darkMuted),
                                ),
                              )
                            : null,
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Dersin devamı ve kalan hakkı.
class _CourseRow extends StatelessWidget {
  const _CourseRow(this.d, this.id, this.quota, this.tally);
  final MyData d;
  final String id;
  final Quota? quota;
  final Tally tally;
  @override
  Widget build(BuildContext context) {
    final code = d.courseOf(id)['code'];
    return Tappable(
      radius: R.row,
      scale: 1,
      onTap: () => openCourse(context, id),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      Text(d.nameOf(id), style: T.item),
                      if (quota case final q?) QuotaChip(q),
                    ],
                  ),
                  if (tally.counted > 0) ...[
                    const SizedBox(height: 8),
                    TallyBar(tally),
                    const SizedBox(height: 6),
                  ],
                  Text(
                    [
                      ?code,
                      tally.counted == 0
                          ? 'henüz işlenen ders yok'
                          : '${tally.came} / ${tally.counted} ders',
                      if (quota == null && tally.counted > 0)
                        'hakkın henüz hesaplanmadı',
                    ].join(' · '),
                    style: T.meta,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            const BIcon('chev', size: 18, color: C.ctl),
          ],
        ),
      ),
    );
  }
}
