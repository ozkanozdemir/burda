import 'package:flutter/material.dart';

import '../staff/data.dart' show Doc, Phase, Status, ms, phase, taken;
import '../staff/parts.dart' show StatusChip;
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'data.dart';
import 'parts.dart';
import 'request.dart';
import 'tally.dart';

// Derslerim: dersler sıradaki oturuma göre; en yakını büyük kartta, bırakılanlar altta.
// Ders: kalan devamsızlık hakkı, devam sayıları ve hafta hafta kayıtlar. Yanlış görünen hafta satırından bildirilir.

/// Öğretmenin listeye işlediği geliş yolu; "Diğer" bir şey anlatmadığı için yazılmaz.
const _kinds = {'alttan': 'Alttan', 'erasmus': 'Erasmus'};
const _monthsShort = [
  'Oca', 'Şub', 'Mar', 'Nis', 'May', 'Haz', //
  'Tem', 'Ağu', 'Eyl', 'Eki', 'Kas', 'Ara',
];

DateTime _date(Doc e) => DateTime.fromMillisecondsSinceEpoch(startOf(e));

List<Map> _slots(Doc course) =>
    (course['schedule'] as List? ?? const []).whereType<Map>().toList()..sort(
      (a, b) =>
          '${a['day']}${a['start']}'.compareTo('${b['day']}${b['start']}'),
    );

/// Bütün haftalık saatler: "Çar 10:00, Cum 13:00 (A201)". Sınıf yalnızca dersinkinden farklıysa yazılır; bir saat
/// satır sonunda bölünmez.
String _hours(Doc course, {bool long = false}) => [
  for (final s in _slots(course))
    [
      (long ? dayName : dayShort)((s['day'] as num).toInt()),
      s['start'],
      if (s['roomId'] != null && s['roomId'] != course['roomId'])
        '(${s['roomId']})',
    ].join('\u00A0'),
].join(', ');

/// "BM305 · B204"
String _place(Doc course, [Object? room]) => [
  course['code'],
  room ?? course['roomId'],
].whereType<String>().where((x) => x.isNotEmpty).join(' · ');

void openCourse(BuildContext context, String id) => Navigator.of(
  context,
).push(MaterialPageRoute(builder: (_) => MyCourseScreen(courseId: id)));

class MyCoursesScreen extends StatelessWidget {
  const MyCoursesScreen({super.key});

  @override
  Widget build(BuildContext context) => MyDataBuilder(
    builder: (context, d, _) => AppList(
      children: [
        // Yüklenirken satırın yeri boş durur: veri gelince kartlar aşağı kaymasın.
        PageHead(
          'Derslerim',
          sub: d == null ? '\u00a0' : _count(d.active.length),
        ),
        ...dataStates(
          d,
          title: 'Derslerin yüklenemedi',
          skeleton: [
            if (_strip(context))
              const Skeleton(
                child: Bone(h: 75, r: R.tile, color: Colors.white),
              ),
            Skeleton.hero(height: 200),
            Skeleton.rows(3),
          ],
          body: (d) => _body(context, d),
        ),
      ],
    ),
  );

  static String? _count(int n) => n == 0 ? null : '$n ders';

  /// Hafta şeridi küçük ekranda ve büyük yazıda dersleri aşağı iterdi.
  static bool _strip(BuildContext context) =>
      MediaQuery.sizeOf(context).height > 750 &&
      MediaQuery.textScalerOf(context).scale(10) <= 11.5;

  List<Widget> _body(BuildContext context, MyData d) {
    if (d.courses.isEmpty) {
      return const [
        StateCard(
          title: 'Kayıtlı dersin yok',
          text:
              'Öğretmenin seni dersin listesine ekleyince dersin burada görünür. Bir derse girdiysen Bugün ekranından sınıftaki cihazı seçip yoklama verebilirsin.',
          icon: 'book',
        ),
      ];
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final next = {
      for (final c in d.active) c['id']: d.nextOf(c['id'] as String, now),
    };
    // Sıradaki oturumu olmayan ders sonda, haftalık sırasıyla kalır.
    final soon = d.active.where((c) => next[c['id']] != null).toList()
      ..sort((a, b) => startOf(next[a['id']]!) - startOf(next[b['id']]!));
    final rest = [
      ...soon.skip(1),
      ...d.active.where((c) => next[c['id']] == null),
    ];
    final left = d.courses.where((c) => !d.active.contains(c)).toList();
    return [
      if (_strip(context)) _WeekStrip(d),
      if (soon.firstOrNull case final c?)
        _NextCard(entry: c, next: next[c['id']]!, quota: d.quotaOf(c['id'])),
      if (rest.isNotEmpty)
        Column(
          children: [
            for (final (i, c) in rest.indexed) ...[
              if (i > 0) const SizedBox(height: 10),
              _CourseCard(
                entry: c,
                next: next[c['id']],
                quota: d.quotaOf(c['id']),
              ),
            ],
          ],
        ),
      if (left.isNotEmpty)
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SectionTitle('Bıraktıkların'),
            const SizedBox(height: 10),
            ListCard(children: [for (final c in left) _DroppedRow(c)]),
          ],
        ),
    ];
  }
}

/// Bu hafta hangi gün ders var: günün altında ders başına bir nokta, bugün mavi. Yalnızca bilgi; dokunulmaz.
class _WeekStrip extends StatelessWidget {
  const _WeekStrip(this.d);
  final MyData d;
  @override
  Widget build(BuildContext context) {
    final n = DateTime.now();
    final days = [
      for (var i = 1; i <= 7; i++)
        DateTime(n.year, n.month, n.day - n.weekday + i),
    ];
    final ids = {for (final c in d.active) c['id']};
    final count = [
      for (final day in days)
        d.events
            .where(
              (e) =>
                  ids.contains(e['courseId']) &&
                  e['status'] != 'cancelled' &&
                  DateUtils.isSameDay(_date(e), day),
            )
            .length,
    ];
    return Semantics(
      label:
          'Bu hafta: ${[for (final (i, k) in count.indexed)
            if (k > 0) '${dayName(i + 1)} $k ders'].join(', ')}',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(R.tile),
          boxShadow: shadow,
        ),
        child: Row(
          children: [
            for (final (i, day) in days.indexed)
              Expanded(child: _day(day, count[i], day.weekday == n.weekday)),
          ],
        ),
      ),
    );
  }

  Widget _day(DateTime day, int count, bool today) {
    final fg = today
        ? Colors.white
        : count == 0
        ? C.muted
        : C.ink;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: today ? C.brand : null,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          Text(
            dayShort(day.weekday),
            style: T.label.on(today ? Colors.white : C.muted),
          ),
          Text('${day.day}', style: T.title.on(fg)),
          const SizedBox(height: 5),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var k = 0; k < count.clamp(0, 4); k++)
                Container(
                  width: 5,
                  height: 5,
                  margin: const EdgeInsets.symmetric(horizontal: 1.5),
                  decoration: BoxDecoration(
                    color: today ? Colors.white : C.brand,
                    shape: BoxShape.circle,
                  ),
                ),
              if (count == 0) const SizedBox(height: 5),
            ],
          ),
        ],
      ),
    );
  }
}

/// Sıradaki (ya da süren) ders: ekranın tek büyük değeri günü ve saati.
class _NextCard extends StatelessWidget {
  const _NextCard({required this.entry, required this.next, this.quota});
  final Doc entry;
  final Doc next;
  final Quota? quota;
  @override
  Widget build(BuildContext context) {
    final course = entry['course'] as Doc;
    final live = phase(next) == Phase.live;
    final hours = _hours(course);
    return BoxCard(
      radius: R.hero,
      padding: const EdgeInsets.fromLTRB(20, 18, 18, 18),
      onTap: () => openCourse(context, entry['id'] as String),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            runSpacing: 8,
            children: [
              live
                  ? const Chip2(
                      'Şimdi',
                      bg: C.brand,
                      fg: Colors.white,
                      dot: true,
                    )
                  : const Chip2('Sırada', bg: C.brandS, fg: C.brandD),
              if (quota case final q?) QuotaChip(q),
            ],
          ),
          const SizedBox(height: 16),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              live
                  ? '${hm(startOf(next))}–${hm(ms(next['endAt']))}'
                  : '${relDay(_date(next))} ${hm(startOf(next))}',
              style: T.numeral.copyWith(fontFeatures: const []),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${course['name'] ?? entry['id']}', style: T.title),
                    const SizedBox(height: 2),
                    Text(_place(course, next['roomId']), style: T.meta),
                    if (hours.isNotEmpty)
                      Text('Her hafta $hours', style: T.meta),
                    _Tags(entry, next),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const BIcon('chev', size: 18, color: C.ctl),
            ],
          ),
        ],
      ),
    );
  }
}

/// Dersin ayrıksı yanı: telafi oturumu, alttan ya da Erasmus kaydı. Yoksa yer tutmaz.
class _Tags extends StatelessWidget {
  const _Tags(this.entry, this.next, {this.quota});
  final Doc entry;
  final Doc? next;
  final Quota? quota;
  @override
  Widget build(BuildContext context) {
    final kind = _kinds[(entry['enrollment'] as Doc)['kind']];
    final chips = [
      if (quota case final q?) QuotaChip(q),
      if (next?['kind'] == 'makeup') const Chip2('Telafi'),
      if (kind != null) Chip2(kind),
    ];
    if (chips.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(spacing: 6, runSpacing: 6, children: chips),
    );
  }
}

/// Ders kartı: solda sıradaki oturumun saati ve günü, sağında ad, sınıf, haftalık saatler ve kalan hak.
class _CourseCard extends StatelessWidget {
  const _CourseCard({required this.entry, this.next, this.quota});
  final Doc entry;
  final Doc? next;
  final Quota? quota;

  Widget _box() {
    final e = next;
    if (e == null) {
      // Planlanmış oturum yok: haftalık saat soluk durur, "sıradaki" diye söylenmez.
      final s = _slots(entry['course'] as Doc).firstOrNull;
      return s == null
          ? const CodeBox('–', mute: true)
          : CodeBox(
              '${s['start']}',
              bottom: dayShort((s['day'] as num).toInt()),
              mute: true,
            );
    }
    final day = relDay(_date(e));
    final weekday = _date(e).weekday;
    return CodeBox(
      hm(startOf(e)),
      bottom: day == dayName(weekday) ? dayShort(weekday) : day,
      on: day == 'Bugün',
    );
  }

  @override
  Widget build(BuildContext context) {
    final course = entry['course'] as Doc;
    final hours = _hours(course);
    return BoxCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      radius: R.tile,
      onTap: () => openCourse(context, entry['id'] as String),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _box(),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${course['name'] ?? entry['id']}', style: T.item),
                const SizedBox(height: 2),
                Text(_place(course, next?['roomId']), style: T.meta),
                if (hours.isNotEmpty) Text('Her hafta $hours', style: T.meta),
                _Tags(entry, next, quota: quota),
              ],
            ),
          ),
          const SizedBox(width: 8),
          const SizedBox(
            height: 50,
            child: BIcon('chev', size: 18, color: C.ctl),
          ),
        ],
      ),
    );
  }
}

class _DroppedRow extends StatelessWidget {
  const _DroppedRow(this.entry);
  final Doc entry;
  @override
  Widget build(BuildContext context) {
    final course = entry['course'] as Doc;
    return Tappable(
      radius: R.row,
      scale: 1,
      onTap: () => openCourse(context, entry['id'] as String),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 14, 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${course['name'] ?? entry['id']}',
                    style: T.item.on(C.ink2),
                  ),
                  Text(_place(course), style: T.meta),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const BIcon('chev', size: 18, color: C.ctl),
          ],
        ),
      ),
    );
  }
}

/// Ders: kalan hak, devam sayıları, sıradaki oturum ve hafta hafta kayıtlar.
class MyCourseScreen extends StatelessWidget {
  const MyCourseScreen({super.key, required this.courseId});
  final String courseId;

  @override
  Widget build(BuildContext context) => MyDataBuilder(
    builder: (context, d, onWay) => AppPage(
      children: [
        const BackRow(),
        ...dataStates(
          d,
          title: 'Ders yüklenemedi',
          skeleton: [
            const Skeleton(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Bone(w: 230, h: 26, r: 13, color: C.line2),
                  SizedBox(height: 12),
                  Bone(w: 150, color: C.line2),
                ],
              ),
            ),
            Skeleton.hero(height: 250),
            Skeleton.rows(3),
          ],
          body: (d) => _body(d, onWay),
        ),
      ],
    ),
  );

  List<Widget> _body(MyData d, OnWay onWay) {
    final id = courseId;
    final entry = d.courses.where((c) => c['id'] == id).firstOrNull;
    if (entry == null) {
      return const [
        StateCard(
          title: 'Bu ders listende yok',
          text:
              'Öğretmenin seni dersin listesine ekleyince kayıtların burada görünür.',
          icon: 'book',
        ),
      ];
    }
    final course = entry['course'] as Doc;
    final now = DateTime.now().millisecondsSinceEpoch;
    // Programdan çıkan oturum hiç yapılmayacak bir satırdır; iptal edilen ders ise görünür kalır.
    final events = d
        .eventsOf(id)
        .where((e) => e['cancelReason'] != 'schedule')
        .toList();
    bool ahead(Doc e) => e['status'] == 'cancelled'
        ? startOf(e) > now
        : phase(e, now) == Phase.soon;
    final past = events.where((e) => !ahead(e)).toList().reversed.toList();
    // Sırada: ilk oturum ve programdan ayrılanlar (telafi, iptal, saati değişen).
    final soon = events.where(ahead).toList();
    final first = soon.where((e) => e['status'] != 'cancelled').firstOrNull;
    final next = soon
        .where(
          (e) =>
              e == first ||
              e['status'] == 'cancelled' ||
              e['kind'] == 'makeup' ||
              e['edited'] == true,
        )
        .toList();
    final hours = _hours(course, long: true);
    final dropped = (entry['enrollment'] as Doc)['status'] != 'active';
    final kind = _kinds[(entry['enrollment'] as Doc)['kind']];
    final tally = d.tally(events, onWay);
    return [
      Lead(
        '${course['name'] ?? id}',
        [
          [_place(course), ?kind].join(' · '),
          if (hours.isNotEmpty) hours,
        ].join('\n'),
      ),
      if (dropped && past.isEmpty)
        const StateCard(
          title: 'Bu dersi bıraktın',
          text: 'Bu derste kayıtlı yoklaman yok.',
          icon: 'book',
        )
      else if (dropped)
        const AppNote(
          'Bu dersi bıraktın. Eski kayıtların burada durur.',
          icon: 'book',
          warn: false,
        ),
      if (!dropped || tally.counted > 0)
        _SummaryCard(
          quota: d.quotaOf(id),
          tally: tally,
          dropped: dropped,
          started: past.isNotEmpty,
        ),
      if (next.isNotEmpty && !dropped)
        _section('Sırada', [
          for (final e in next)
            _WeekRow(event: e, week: d.weekOf(e), ahead: true),
        ]),
      if (past.isNotEmpty)
        _section(
          'Haftalar',
          hint: 'Kaydın yanlışsa satırına dokun, öğretmenine bildir.',
          [
            for (final e in past)
              _WeekRow(
                event: e,
                week: d.weekOf(e),
                att: onWay.containsKey(e['id']) ? null : d.attendance[e['id']],
                status: onWay.containsKey(e['id']) ? null : d.statusOf(e),
                sent: onWay[e['id']],
              ),
          ],
        ),
    ];
  }

  Widget _section(String title, List<Widget> rows, {String? hint}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionTitle(title),
      if (hint != null)
        Padding(
          padding: const EdgeInsets.only(left: 2, top: 2),
          child: Text(hint, style: T.meta),
        ),
      const SizedBox(height: 10),
      ListCard(indent: 74, children: rows),
    ],
  );
}

/// Kalan devamsızlık hakkı ve altında devam sayıları. Son hakta kart kırmızı çizgili olur (devamsızlık sınırı).
/// Bırakılan derste hak anlamsızdır, yalnızca devam yazar.
class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.quota,
    required this.tally,
    required this.dropped,
    required this.started,
  });
  final Quota? quota;
  final Tally tally;
  final bool dropped;

  /// En az bir oturum başladı.
  final bool started;

  @override
  Widget build(BuildContext context) {
    final q = quota;
    final risk = !dropped && q != null && q.left <= 1;
    final devam = tally.counted + tally.of(Status.excused) > 0;
    final body = Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!dropped) ..._quota(q, risk),
          if (!dropped && devam)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: SizedBox(
                height: 1,
                child: ColoredBox(
                  color: risk ? const Color(0x33B91C1C) : C.line,
                ),
              ),
            ),
          if (devam) ..._devam(),
        ],
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(R.hero),
        boxShadow: shadow,
      ),
      child: risk
          ? Stripes(kind: StripeKind.limit, radius: R.hero, child: body)
          : body,
    );
  }

  List<Widget> _quota(Quota? q, bool risk) => [
    Text(
      'Kalan devamsızlık hakkın',
      style: T.label.on(risk ? C.ink2 : C.muted),
    ),
    const SizedBox(height: 6),
    if (q == null) ...[
      Text('Henüz hesaplanmadı', style: T.h2),
      const SizedBox(height: 4),
      Text(
        started
            ? 'Bir dersin kapanınca burada yazar.'
            : 'İlk dersin bitince hakkın ve kayıtların burada görünür.',
        style: T.meta,
      ),
    ] else ...[
      Text.rich(
        TextSpan(
          text: '${q.left < 0 ? 0 : q.left}',
          style: T.display.copyWith(
            color: risk ? C.bad : C.ink,
            fontFeatures: const [],
          ),
          children: [
            TextSpan(
              text: ' / ${q.limit}',
              style: t(28, w: FontWeight.w800, c: C.muted, ls: -.02),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      _Pieces(q, risk: risk),
      const SizedBox(height: 10),
      Text(switch (q.left) {
        < 0 => 'Sınırı aştın: ${quotaText(q)}',
        0 => 'Hakkın bitti: ${quotaText(q)}',
        _ => quotaText(q),
      }, style: T.meta.on(C.ink2)),
    ],
  ];

  List<Widget> _devam() => [
    Row(
      children: [
        Expanded(child: Text('Devam', style: T.item)),
        Text(
          '${tally.came} / ${tally.counted} ders',
          style: T.item.copyWith(fontWeight: FontWeight.w800),
        ),
      ],
    ),
    const SizedBox(height: 10),
    TallyLegend(tally),
    if (tally.of(Status.excused) > 0) ...[
      const SizedBox(height: 8),
      Text('Mazeretli ders hesaba katılmaz.', style: T.meta),
    ],
  ];
}

/// Hak kadar parça: kalan dolu, kullanılan boş.
class _Pieces extends StatelessWidget {
  const _Pieces(this.q, {required this.risk});
  final Quota q;
  final bool risk;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Row(
      children: [
        for (var i = 0; i < q.limit; i++) ...[
          if (i > 0) const SizedBox(width: 5),
          Expanded(
            child: Container(
              height: 10,
              decoration: BoxDecoration(
                color: i < q.left ? (risk ? C.bad : C.ink) : Colors.white,
                border: i < q.left
                    ? null
                    : Border.all(color: risk ? C.bad : C.line2, width: 1.5),
                borderRadius: BorderRadius.circular(5),
              ),
            ),
          ),
        ],
      ],
    ),
  );
}

/// Bir oturum: günü, haftası, kaydın ne dediği ve durumu. Yoklaması alınmış ya da süren hafta dokunulur ve o oturumla
/// Öğretmene bildir'i açar.
class _WeekRow extends StatelessWidget {
  const _WeekRow({
    required this.event,
    required this.week,
    this.att,
    this.status,
    this.sent,
    this.ahead = false,
  });
  final Doc event;
  final int week;
  final Doc? att;
  final Status? status;

  /// Makbuz alındı, kaydı henüz panelden gelmedi: true sunucu aldı, false telefonda. Makbuz yoksa null.
  final bool? sent;

  /// Henüz başlamadı.
  final bool ahead;

  bool get _cancelled => event['status'] == 'cancelled';
  bool get _live => phase(event) == Phase.live;

  /// Bildirilecek sebep; null: satır dokunulmaz.
  String? get _reason {
    if (ahead || _cancelled || sent != null) return null;
    if (att == null && _live) return 'cannot-connect';
    return status == null ? null : 'wrong-record';
  }

  String _sub() {
    final e = event;
    final a = att;
    if (_cancelled) {
      final why = '${e['cancelReason'] ?? ''}'.trim();
      return why.isEmpty ? 'Devamına sayılmaz' : why;
    }
    if (ahead) {
      return [
        '${relDay(_date(e))} ${hm(startOf(e))}',
        if (e['roomId'] != null) '${e['roomId']}',
      ].join(' · ');
    }
    if (a == null) {
      if (sent case final s?) {
        return s ? 'Sunucu kaydını aldı' : 'Makbuzun telefonda';
      }
      if (_live) return taken(e) ? 'Yoklama açık' : 'Yoklama henüz açılmadı';
      return status == null
          ? 'Yoklama alınmadı, devamına sayılmaz'
          : 'Kaydın yok';
    }
    final at = a['deviceTime'];
    if (a['source'] == 'manual' || a['reason'] != null || at == null) {
      final why = reasonForStudent(a['reason']);
      return why == null ? 'Elle işlendi' : 'Elle · $why';
    }
    final late =
        startOf(e) + ((e['lateAfterMin'] as num?) ?? 15).toInt() * 60000;
    return status == Status.late
        ? 'Kayıt ${hm(ms(at))}\nGeç sayılma ${hm(late)}'
        : 'Kayıt ${hm(ms(at))}';
  }

  Widget? _chip() {
    if (_cancelled) return const Chip2('İptal edildi');
    if (ahead) {
      return event['edited'] == true && event['kind'] != 'makeup'
          ? const Chip2('Saati değişti')
          : null;
    }
    if (sent case final s?) {
      return s ? const Chip2('Gönderildi') : Chip2.waiting('Yolda');
    }
    if (att == null && _live) return const Chip2('Henüz yok');
    return status == null ? null : StatusChip(status);
  }

  @override
  Widget build(BuildContext context) {
    final d = _date(event);
    final today = DateUtils.isSameDay(d, DateTime.now());
    final chip = _chip();
    final reason = _reason;
    // Büyük yazıda çip yazının altına iner.
    final big = MediaQuery.textScalerOf(context).scale(10) > 11.5;
    final dim =
        _cancelled || (!ahead && status == null && !_live && sent == null);
    final row = Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Row(
        children: [
          SizedBox(
            width: 46,
            child: Column(
              children: [
                Text(
                  '${d.day}',
                  style: T.title.copyWith(
                    color: today
                        ? C.brandD
                        : dim
                        ? C.muted
                        : C.ink,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  _monthsShort[d.month - 1],
                  style: T.label.on(today ? C.brandD : C.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  event['kind'] == 'makeup' ? 'Telafi' : '$week. hafta',
                  style: _cancelled
                      ? T.item.copyWith(
                          color: C.muted,
                          decoration: TextDecoration.lineThrough,
                        )
                      : T.item.on(dim ? C.muted : C.ink),
                ),
                const SizedBox(height: 1),
                Text(_sub(), style: T.meta),
                if (big && chip != null)
                  Padding(padding: const EdgeInsets.only(top: 6), child: chip),
                if (status == Status.absent || status == Status.late)
                  if (reason == 'wrong-record')
                    Padding(
                      padding: EdgeInsets.only(top: big ? 6 : 3),
                      child: Text(
                        'Öğretmene bildir',
                        style: t(13, w: FontWeight.w700, c: C.brandD, h: 1.38),
                      ),
                    ),
              ],
            ),
          ),
          if (!big && chip != null) ...[const SizedBox(width: 8), chip],
          // Dokunulmayan satırda okun yeri boş kalır: çipler aynı hizada durur.
          if (!ahead)
            SizedBox(
              width: 22,
              child: reason == null
                  ? null
                  : const Align(
                      alignment: Alignment.centerRight,
                      child: BIcon('chev', size: 16, color: C.ctl),
                    ),
            ),
        ],
      ),
    );
    if (reason == null) return MergeSemantics(child: row);
    return Tappable(
      radius: R.row,
      scale: 1,
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => RequestScreen(event: event, initial: reason),
        ),
      ),
      child: row,
    );
  }
}
