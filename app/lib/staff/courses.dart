import 'dart:async';

import 'package:flutter/material.dart';

import '../ui/reasons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'data.dart';
import 'event.dart';
import 'lists.dart';

// Dersler (panelin Dersler sayfası): sıradaki derse göre kartlar. Ders: ortalama devam, haftalar, öğrenci listesi.

/// "Çarşamba 10:00–12:40"; sınıfı dersinkinden farklı olan saatte sınıf da yazar.
String schedule(Doc c) => (c['schedule'] as List? ?? const [])
    .map(
      (s) =>
          '${dayName((s['day'] as num).toInt())} ${s['start']}–${s['end']}${s['roomId'] != null && s['roomId'] != c['roomId'] ? ' (${s['roomId']})' : ''}',
    )
    .join(', ');

String _hours(Doc e) => '${hm(ms(e['startAt']))}–${hm(ms(e['endAt']))}';

DateTime _day(Doc e) => DateTime.fromMillisecondsSinceEpoch(ms(e['startAt']));

/// Sürüyor ya da sırada.
bool _ahead(Doc e) => const [Phase.live, Phase.soon].contains(phase(e));

class CoursesScreen extends StatefulWidget {
  const CoursesScreen({super.key});
  @override
  State<CoursesScreen> createState() => _CoursesScreenState();
}

class _CoursesScreenState extends State<CoursesScreen> {
  /// Haftalık dersin bir sonraki saati hep bu aralıktadır.
  static const _days = 8;
  late final _courses = Feed(watchCourses)..addListener(_changed);
  late final _week = Feed(() {
    final (from, _) = todayBounds();
    return watchEventsBetween(from, from + _days * 86400000);
  })..addListener(_changed);
  final _search = TextEditingController();
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // Ders başlayınca ve bitince kart kendiliğinden değişir.
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => _changed());
  }

  @override
  void dispose() {
    _tick?.cancel();
    _courses.dispose();
    _week.dispose();
    _search.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final all = _courses.data;
    // Sıra sonradan değişmesin diye haftanın dersleri de beklenir; o okunamazsa liste yine gelir.
    final waiting = _week.busy && _week.data == null;
    return AppList(
      children: [
        PageHead(
          'Dersler',
          // Yüklenirken satırın yeri boş durur: veri gelince kartlar aşağı kaymasın.
          sub: (all == null ? _courses.error == null : waiting)
              ? '\u00a0'
              : all == null || all.isEmpty
              ? null
              : '${all.length} ders',
        ),
        if (all == null && _courses.error != null)
          StateCard.error(
            errorText(_courses.error!),
            title: 'Derslerin yüklenemedi',
            onRetry: _courses.retry,
            busy: _courses.busy,
          )
        else if (all == null || waiting)
          Skeleton.rows(4)
        else if (all.isEmpty)
          const StateCard(
            icon: 'book',
            title: 'Henüz dersin yok',
            text:
                'Öğretmeni olduğun ya da yönettiğin bölümde açılan dersler burada görünür.',
          )
        else
          ..._list(all),
      ],
    );
  }

  List<Widget> _list(List<Doc> all) {
    final next = <String, Doc>{};
    for (final e in _week.data ?? const <Doc>[]) {
      if (_ahead(e)) next.putIfAbsent('${e['courseId']}', () => e);
    }
    int at(Doc c) => ms(next[c['id']]?['startAt'] ?? (1 << 52));
    final shown =
        all
            .where(
              (c) =>
                  matchesSearch(_search.text, ['${c['name']}', '${c['code']}']),
            )
            .toList()
          ..sort((a, b) {
            final d = at(a).compareTo(at(b));
            return d != 0 ? d : trCompare('${a['code']}', '${b['code']}');
          });
    return [
      if (all.length > 6)
        SearchBox(
          controller: _search,
          hint: 'Ders adı ya da kodu',
          onChanged: _changed,
        ),
      if (shown.isEmpty)
        StateCard(
          icon: 'search',
          title: '“${_search.text.trim()}” bulunamadı',
          text: 'Adı ya da kodu uyan dersin yok.',
          action: 'Aramayı temizle',
          onAction: () {
            _search.clear();
            _changed();
          },
        ),
      Column(
        children: [
          for (final (i, c) in shown.indexed) ...[
            if (i > 0) const SizedBox(height: 10),
            _CourseCard(course: c, next: next[c['id']]),
          ],
        ],
      ),
    ];
  }
}

/// Ders kartı: kod, ad, sınıf, saatler, öğrenci sayısı; altta varsa sıradaki ders. Süren derste şerit mavidir.
class _CourseCard extends StatelessWidget {
  const _CourseCard({required this.course, this.next});
  final Doc course;
  final Doc? next;

  @override
  Widget build(BuildContext context) {
    final c = course;
    final e = next;
    final live = e != null && phase(e) == Phase.live;
    final n = c['activeCount'];
    return BoxCard(
      padding: const EdgeInsets.all(14),
      onTap: () => Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => CourseScreen(course: c))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CodeBox('${c['code'] ?? c['id']}', on: live),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${c['name'] ?? ''}', style: T.item),
                    const SizedBox(height: 2),
                    Text(
                      dots([
                        '${c['roomId'] ?? ''}',
                        if (n != null) '$n öğrenci',
                      ]),
                      style: T.meta,
                    ),
                    if (schedule(c).isNotEmpty)
                      Text(schedule(c), style: T.meta),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const BIcon('chev', size: 18, color: C.ctl),
            ],
          ),
          if (e != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: live ? C.brandS : C.soft,
                borderRadius: BorderRadius.circular(R.inner),
              ),
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: live ? 'Şimdi ' : 'Sıradaki ',
                      style: TextStyle(color: live ? C.brandD : C.muted),
                    ),
                    TextSpan(
                      text: dots([
                        live
                            ? _hours(e)
                            : '${relDay(_day(e))} ${hm(ms(e['startAt']))}',
                        if (e['roomId'] != c['roomId']) '${e['roomId']}',
                        if (e['kind'] == 'makeup') 'telafi',
                      ]),
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: live ? C.brandD : C.ink,
                      ),
                    ),
                  ],
                ),
                style: t(13.5, w: FontWeight.w600, h: 1.35, num: true),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class CourseScreen extends StatefulWidget {
  const CourseScreen({super.key, required this.course});
  final Doc course;
  @override
  State<CourseScreen> createState() => _CourseScreenState();
}

class _CourseScreenState extends State<CourseScreen> {
  late final _id = widget.course['id'] as String;
  late final _roster = Feed(() => watchEnrollments(_id))..addListener(_changed);
  late final _sessions = Feed(() => watchCourseEvents(_id))
    ..addListener(_changed);
  final _search = TextEditingController();
  Map<String, String> _teachers = {};
  int _tab = 0;

  static const _kind = {
    'alttan': 'Alttan',
    'erasmus': 'Erasmus',
    'diger': 'Diğer',
  };
  static const _left = {'dropped': 'Bıraktı', 'frozen': 'Dondurdu'};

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
  void dispose() {
    _roster.dispose();
    _sessions.dispose();
    _search.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _open(Doc e) => Navigator.of(context).push(
    MaterialPageRoute(builder: (_) => EventScreen(eventId: e['id'] as String)),
  );

  @override
  Widget build(BuildContext context) {
    final c = widget.course;
    final all = _sessions.data;
    final next = all?.where(_ahead).firstOrNull;
    final active = _roster.data?.where((r) => _left[r['status']] == null);
    final long = (_roster.data?.length ?? 0) > 10;
    final teachers = (c['instructorUids'] as List? ?? const []).isEmpty
        ? 'öğretmen atanmadı'
        : _teachers.values.join(', ');
    return ListPage(
      head: [
        const BackRow(),
        Lead(
          '${c['name'] ?? ''}',
          dots([
            '${c['code'] ?? ''}',
            '${c['roomId'] ?? ''}',
            schedule(c),
            teachers,
          ]),
        ),
        if (next != null) _Next(next, onTap: () => _open(next)),
        if (all != null)
          ?_average(all)
        else if (_sessions.error == null)
          Skeleton(
            child: Column(
              children: [
                Bone(h: 84, r: R.hero, color: Colors.white),
                SizedBox(height: 16),
                Bone(h: 155, r: R.hero, color: Colors.white),
              ],
            ),
          ),
        Seg(
          items: [
            'Haftalar',
            active == null ? 'Öğrenciler' : 'Öğrenciler ${active.length}',
          ],
          selected: _tab,
          onChanged: (i) => setState(() => _tab = i),
        ),
      ],
      pinned: _tab == 1 && long
          ? (stuck) => PinnedSearch(
              stuck: stuck,
              child: SearchBox(
                controller: _search,
                hint: 'Ad ya da numara',
                onChanged: _changed,
              ),
            )
          : null,
      slivers: _tab == 0 ? _weeks(next) : _students(),
    );
  }

  /// Ortalama devam. Yoklaması alınmamış ve iptal edilen haftalar girmez.
  Widget? _average(List<Doc> all) {
    var came = 0, base = 0, held = 0;
    for (final s in all) {
      final k = s['counts'] as Map?;
      if (k == null || phase(s) != Phase.done || !taken(s)) continue;
      int n(String key) => ((k[key] ?? 0) as num).toInt();
      held++;
      came += n('present') + n('late');
      base += n('present') + n('late') + n('absent');
    }
    if (base <= 0) return null;
    return BoxCard(
      padding: const EdgeInsets.all(20),
      radius: R.hero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MergeSemantics(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text('%${(came / base * 100).round()}', style: T.display),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'ortalama devam',
                    style: t(17, w: FontWeight.w700, h: 1.25),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          CameBar(present: came, total: base),
          const SizedBox(height: 10),
          Text('$held dersin yoklaması, mazeretliler hariç', style: T.meta),
        ],
      ),
    );
  }

  List<Widget> _weeks(Doc? next) {
    final all = _sessions.data;
    if (all == null) return [_state(_sessions, 'Haftalar yüklenemedi')];
    final past = all.where((s) => !_ahead(s) && !_future(s)).toList().reversed;
    final later = all
        .where((s) => s['id'] != next?['id'] && (_ahead(s) || _future(s)))
        .toList();
    if (past.isEmpty && later.isEmpty) {
      return [
        _box(
          StateCard(
            icon: 'cal',
            title: next == null
                ? 'Henüz hafta yok'
                : 'İlk ders henüz işlenmedi',
            text: next == null
                ? 'Haftalar dersin programından kendiliğinden oluşur; program web panelinden girilir.'
                : 'Ders bitince geldi sayısı burada görünür.',
          ),
        ),
      ];
    }
    final rows = past.toList();
    return [
      if (rows.isNotEmpty)
        SliverListCard(
          count: rows.length,
          indent: 16,
          row: (i) => _WeekRow(rows[i], onTap: () => _open(rows[i])),
        ),
      if (later.isNotEmpty) ...[
        _box(
          Padding(
            padding: EdgeInsets.only(top: rows.isEmpty ? 0 : 24, bottom: 10),
            child: const SectionTitle('Gelecek haftalar'),
          ),
        ),
        SliverListCard(
          count: later.length,
          indent: 16,
          row: (i) => _WeekRow(later[i], onTap: () => _open(later[i])),
        ),
      ],
    ];
  }

  List<Widget> _students() {
    final data = _roster.data;
    if (data == null) return [_state(_roster, 'Öğrenciler yüklenemedi')];
    if (data.isEmpty) {
      return [
        _box(
          const StateCard(
            icon: 'users',
            title: 'Listede öğrenci yok',
            text: 'Dersin öğrenci listesi web panelinden eklenir.',
          ),
        ),
      ];
    }
    String name(Doc r) => '${r['name'] ?? noName}';
    String no(Doc r) =>
        '${r['no'] ?? '${r['id']}'.replaceFirst(RegExp('^n-'), '')}';
    // Dersi bırakan ve donduran en altta.
    int left(Doc r) => _left[r['status']] == null ? 0 : 1;
    final rows =
        data
            .where((r) => matchesSearch(_search.text, [name(r), no(r)]))
            .toList()
          ..sort((a, b) {
            final d = left(a) - left(b);
            return d != 0 ? d : trCompare(name(a), name(b));
          });
    if (rows.isEmpty) {
      return [
        _box(
          StateCard(
            icon: 'search',
            title: '“${_search.text.trim()}” bulunamadı',
            text: 'Bu derste adı ya da numarası uyan öğrenci yok.',
            action: 'Aramayı temizle',
            onAction: () {
              _search.clear();
              _changed();
            },
          ),
        ),
      ];
    }
    return [
      SliverListCard(
        count: rows.length,
        row: (i) {
          final r = rows[i];
          final chip = _left[r['status']] ?? _kind[r['kind']];
          return PersonRow(
            key: ValueKey(r['id']),
            name: name(r),
            meta: maskNo(no(r)),
            trailing: chip == null ? null : Chip2(chip),
          );
        },
      ),
    ];
  }

  Widget _box(Widget child) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: child,
    ),
  );

  Widget _state(Feed feed, String title) => _box(
    feed.error == null
        ? ListSkeleton(avatar: _tab == 1)
        : StateCard.error(
            errorText(feed.error!),
            title: title,
            onRetry: feed.retry,
            busy: feed.busy,
          ),
  );
}

/// Gelecekte iptal edilmiş ders de gelecektedir.
bool _future(Doc e) =>
    phase(e) == Phase.cancelled &&
    ms(e['endAt']) > DateTime.now().millisecondsSinceEpoch;

/// Süren ya da sıradaki ders: sürüyorsa mavi kart, yoklama listesini açar.
class _Next extends StatelessWidget {
  const _Next(this.event, {required this.onTap});
  final Doc event;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final e = event;
    final live = phase(e) == Phase.live;
    final when = dots([
      _hours(e),
      '${e['roomId'] ?? ''}',
      if (e['kind'] == 'makeup') 'telafi',
    ]);
    if (!live) {
      return BoxCard(
        padding: const EdgeInsets.all(14),
        onTap: onTap,
        child: Row(
          children: [
            CodeBox(hm(ms(e['startAt'])), bottom: dayShort(_day(e).weekday)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Sıradaki ders · ${relDay(_day(e))}', style: T.item),
                  Text(when, style: T.meta),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const BIcon('chev', size: 18, color: C.ctl),
          ],
        ),
      );
    }
    return Tappable(
      onTap: onTap,
      radius: R.hero,
      scale: .985,
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 18, 16, 18),
        decoration: BoxDecoration(
          gradient: heroGradient,
          borderRadius: BorderRadius.circular(R.hero),
          boxShadow: liftShadow,
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Şimdi $when',
                    style: t(
                      14,
                      w: FontWeight.w600,
                      c: Colors.white,
                      h: 1.35,
                      num: true,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text('Yoklama listesi', style: T.h2.on(Colors.white)),
                ],
              ),
            ),
            const SizedBox(width: 12),
            const IconDisc(
              'arrow',
              size: 48,
              icon: 22,
              bg: Colors.white,
              fg: C.brandD,
              stroke: 2.4,
            ),
          ],
        ),
      ),
    );
  }
}

/// Bir hafta: gün, saat ve sınıf; sağda geldi sayısı ve oran çubuğu ya da ne olduğu (iptal, yoklama alınmadı).
class _WeekRow extends StatelessWidget {
  const _WeekRow(this.event, {required this.onTap});
  final Doc event;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final e = event;
    final p = phase(e);
    final k = e['counts'] as Map?;
    final cancelled = p == Phase.cancelled;
    final done = p == Phase.done;
    final why = e['cancelReason'];
    int n(String key) => ((k?[key] ?? 0) as num).toInt();
    final came = n('present') + n('late');
    // Sayılardaki roster eski oturumlarda derse sonradan eklenenleri bilmez.
    final total = came + n('absent') + n('excused');
    final chip = cancelled
        ? const Chip2('İptal edildi')
        // Alınmadı kararını sunucu dersi kapatırken verir.
        : done && e['status'] == 'closed' && !taken(e)
        ? const Chip2('Yoklama alınmadı')
        : null;
    final big = bigText(context);
    return Tappable(
      onTap: onTap,
      radius: 0,
      scale: 1,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 11, 14, 11),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    dayMonth(_day(e)),
                    style: cancelled
                        ? T.item.copyWith(
                            color: C.muted,
                            decoration: TextDecoration.lineThrough,
                          )
                        : T.item,
                  ),
                  const SizedBox(height: 1),
                  Text(
                    dots([
                      '${dayShort(_day(e).weekday)} ${_hours(e)}',
                      '${e['roomId'] ?? ''}',
                      if (e['kind'] == 'makeup') 'telafi',
                    ]),
                    style: T.meta,
                  ),
                  if (cancelled && why != null)
                    Text(
                      why == 'schedule' ? 'Programdan çıktı' : '$why',
                      style: T.meta,
                    ),
                  if (chip != null && big)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: chip,
                    ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            if (chip != null && !big)
              chip
            else if (chip == null && done)
              k == null
                  ? Text('Sayılıyor', style: T.meta)
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text.rich(
                          TextSpan(
                            text: '$came',
                            style: t(
                              19,
                              w: FontWeight.w800,
                              ls: -.02,
                              num: true,
                            ),
                            children: [
                              TextSpan(
                                text: ' / $total',
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: C.muted,
                                ),
                              ),
                            ],
                          ),
                          semanticsLabel: '$total öğrenciden $came geldi',
                        ),
                        const SizedBox(height: 5),
                        SizedBox(
                          width: 76,
                          child: CameBar(
                            present: came,
                            total: total,
                            height: 5,
                          ),
                        ),
                      ],
                    ),
            const SizedBox(width: 8),
            const BIcon('chev', size: 16, color: C.ctl),
          ],
        ),
      ),
    );
  }
}
