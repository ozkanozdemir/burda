import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseException;
import 'package:flutter/material.dart';

import '../backend.dart' show db, institution;
import '../session.dart';
import '../student/data.dart' show requestReasons;
import '../ui/reasons.dart';
import '../ui/sheet.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'data.dart';
import 'lists.dart';
import 'parts.dart';

// Yoklama listesi (panelin oturum sayfası): özet, öğrenci istekleri, arama ve sayılı süzgeç, bütün liste, elle
// düzeltme, Derse ekle. Kayıt silinmez; her düzeltme kim, ne zaman ve neden bilgisiyle saklanır (PROJE.md §4.1).

class EventScreen extends StatefulWidget {
  const EventScreen({
    super.key,
    required this.eventId,
    this.initialFilter,
    this.focusSid,
  });
  final String eventId;

  /// Liste bu süzgeçle açılır. [Status.absent]: kaydı olmayan ve Gelmedi.
  final Status? initialFilter;

  /// Liste bu öğrencinin satırına kayar; satır kısa süre vurgulanır.
  final String? focusSid;
  @override
  State<EventScreen> createState() => _EventScreenState();
}

class _EventScreenState extends State<EventScreen> {
  late final Feed<EventView?> _feed;
  final _search = TextEditingController();
  final _scroll = ScrollController();
  final _focusRow = GlobalKey();
  late Status? _filter = widget.initialFilter; // null: Tümü
  int? _editWindowDays = 14;
  bool _windowLoaded = false;
  final _adding = <String>{};
  String? _flash;
  Timer? _flashOff;
  Timer? _edge;
  bool _revealed = false;

  /// Cihaz dersi aldı, onayı telefonda internet bekliyor (Bugün'deki "Yüklendi, internet bekliyor").
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _feed = Feed(() => watchEventView(widget.eventId))..addListener(_changed);
    Session.instance.pendingLoads().then((l) {
      if (mounted && l.any((x) => x['eventId'] == widget.eventId)) {
        setState(() => _loaded = true);
      }
    });
    db
        .collection('institutions')
        .doc(institution)
        .get()
        .then((d) {
          if (mounted) {
            setState(() {
              // Alan yoksa 14 gün (PROJE.md), null sınırsız.
              final data = d.data() ?? const {};
              _editWindowDays = data.containsKey('editWindowDays')
                  ? (data['editWindowDays'] as num?)?.toInt()
                  : 14;
              _windowLoaded = true;
            });
          }
        })
        .catchError((_) {
          if (mounted) setState(() => _windowLoaded = true);
        });
  }

  @override
  void dispose() {
    _feed.dispose();
    _search.dispose();
    _scroll.dispose();
    _flashOff?.cancel();
    _edge?.cancel();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    final v = _feed.data;
    if (v == null) return;
    _arm(v.event);
    if (widget.focusSid case final sid? when !_revealed) {
      _revealed = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(sid));
    }
  }

  /// Açılışta ve bitişte sözler değişir (Henüz yok → Gelmedi); veri gelmese de o an yeniden çizilir.
  void _arm(Doc e) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final next = [_openAt(e), ms(e['endAt'])].where((x) => x > now).firstOrNull;
    _edge?.cancel();
    if (next != null) {
      _edge = Timer(Duration(milliseconds: next - now + 50), _changed);
    }
  }

  /// Satırlar tembel çizilir: önce listedeki payına göre yaklaşır (satır kurulsun), sonra tam yerine kayar.
  Future<void> _reveal(String sid) async {
    final v = _feed.data;
    if (!mounted || v == null) return;
    final rows = _listed(v);
    final i = rows.indexWhere((r) => r.sid == sid);
    for (var k = 0; k < 4 && _focusRow.currentContext == null; k++) {
      if (i < 0 || !_scroll.hasClients) return;
      _scroll.jumpTo(_scroll.position.maxScrollExtent * i / rows.length);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
    }
    final c = _focusRow.currentContext;
    if (c == null || !c.mounted) return;
    _highlight(sid);
    await Scrollable.ensureVisible(
      c,
      alignment: .4,
      duration: dur(context, 350),
      curve: Curves.easeOutCubic,
    );
  }

  void _highlight(String sid) {
    setState(() => _flash = sid);
    _flashOff?.cancel();
    _flashOff = Timer(const Duration(milliseconds: 2400), () {
      setState(() => _flash = null);
    });
  }

  /// Düzeltme süresi: öğretmen bitişten sonra editWindowDays gün; dersin bölümünün ve kurumun yöneticisi her zaman.
  bool _canEdit(Doc e) {
    if (e['status'] == 'cancelled') return false;
    final s = Session.instance;
    if (s.claims['admin'] == true ||
        s.roles.contains('inst_admin') ||
        (s.roles.contains('dept_admin') &&
            (s.claims['depts'] as List? ?? const []).contains(
              e['departmentId'],
            ))) {
      return true;
    }
    if (!_windowLoaded) return false;
    final days = _editWindowDays;
    return days == null ||
        DateTime.now().millisecondsSinceEpoch <
            ms(e['endAt']) + days * 86400000;
  }

  bool _found(EventRow r) => matchesSearch(_search.text, [r.name, r.no]);

  /// Süzgece ve aramaya uyan satırlar, ada göre. Listede olmayanlar ayrı karttadır ([_unlisted]).
  List<EventRow> _listed(EventView v) =>
      v.rows
          .where(
            (r) =>
                r.status != Status.unlisted &&
                (_filter == null || _inFilter(r, _filter!)) &&
                _found(r),
          )
          .toList()
        ..sort((a, b) => trCompare(a.name, b.name));

  List<EventRow> _unlisted(EventView v) =>
      _filter == null || _filter == Status.unlisted
      ? (v.unlisted.where(_found).toList()
          ..sort((a, b) => trCompare(a.name, b.name)))
      : const [];

  Future<void> _fix(EventView v, EventRow r) async {
    if (await showCorrectSheet(context, v, r) && mounted) _highlight(r.sid);
  }

  Future<void> _add(Doc e, EventRow r) async {
    final root = Navigator.of(context, rootNavigator: true).context;
    void failed(Object err) => toast(
      mounted ? context : root,
      '${r.name} derse eklenemedi: ${_writeError(err)}',
      kind: ToastKind.bad,
    );
    setState(() => _adding.add(r.sid));
    try {
      final sent = await _reached(addToCourse(e, r.att!), failed);
      if (!mounted) return;
      if (sent) Feel.done();
      toast(
        context,
        sent ? '${r.name} derse eklendi' : '${r.name}: $_queuedText',
        kind: sent ? ToastKind.ok : ToastKind.info,
      );
    } catch (err) {
      failed(err);
    } finally {
      if (mounted) setState(() => _adding.remove(r.sid));
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = _feed.data;
    if (v == null) {
      return ListPage(
        head: [
          const BackRow(),
          if (_feed.error case final e?)
            StateCard.error(
              errorText(e),
              title: 'Liste yüklenemedi',
              onRetry: _feed.retry,
              busy: _feed.busy,
            )
          else if (_feed.busy) ...const [
            _Loading(),
            ListSkeleton(avatar: true),
          ] else
            StateCard(
              icon: 'cal',
              title: 'Bu ders artık yok',
              text: 'Ders programı değişmiş olabilir.',
              action: 'Geri dön',
              onAction: () => Navigator.maybePop(context),
            ),
        ],
      );
    }
    final e = v.event;
    final p = phase(e);
    final can = _canEdit(e);
    final listed = _listed(v);
    final unlisted = _unlisted(v);
    return ListPage(
      controller: _scroll,
      head: [
        BackRow(
          trailing: switch (p) {
            Phase.live when taken(e) => const Chip2(
              'Canlı',
              bg: Colors.white,
              fg: C.brandD,
              dot: true,
            ),
            Phase.live => Chip2(
              _loaded ? 'Bekliyor' : 'Yüklenmedi',
              bg: Colors.white,
              fg: C.warnInk,
            ),
            Phase.soon => const Chip2('Sırada', bg: Colors.white, fg: C.brandD),
            Phase.done => const Chip2('Bitti', bg: Colors.white),
            Phase.cancelled => null,
          },
        ),
        _Title(e),
        if (_feed.error != null)
          StateCard.error(
            errorText(_feed.error!),
            title: 'Liste yenilenemiyor',
            onRetry: _feed.retry,
            busy: _feed.busy,
          )
        else if (v.offlineSince case final at?)
          AppNote(
            'İnternet yok. Liste ${hm(at)} hâliyle; yeni gelenler görünmez.'
            '${can ? ' Düzeltmelerin internet gelince gider.' : ''}',
            icon: 'cloudoff',
            warn: false,
          ),
        _Summary(v, p, can: can, loaded: _loaded),
        if (!can && _windowLoaded && p == Phase.done)
          const AppNote(
            'Düzeltme süresi doldu. Değişiklik gerekiyorsa bölüm yöneticine söyle.',
            icon: 'lock',
            warn: false,
          ),
      ],
      pinned: v.rows.isEmpty
          ? null
          : (stuck) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PinnedSearch(
                  stuck: stuck,
                  child: SearchBox(
                    controller: _search,
                    hint: 'Ad ya da numara',
                    onChanged: () => setState(() {}),
                  ),
                ),
                _Filters(
                  view: v,
                  phase: p,
                  selected: _filter,
                  onChanged: (f) => setState(() => _filter = f),
                ),
              ],
            ),
      slivers: [
        // Süzülmüş ya da aranan listede yalnızca bulunanlar durur.
        if (v.requests.isNotEmpty && _filter == null && _search.text.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
              child: RequestsCard(view: v, canEdit: can),
            ),
          ),
        if (unlisted.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(18, 0, 18, listed.isEmpty ? 0 : 12),
              child: _UnlistedCard(
                rows: unlisted,
                total: v.unlisted.length,
                focus: widget.focusSid,
                focusKey: _focusRow,
                flash: _flash,
                adding: _adding,
                onAdd: can ? (r) => _add(e, r) : null,
              ),
            ),
          ),
        if (listed.isNotEmpty)
          SliverListCard(
            count: listed.length,
            row: (i) => _row(v, listed[i], p, can),
          )
        else if (unlisted.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: _empty(v, p),
            ),
          ),
        if (can && listed.isNotEmpty)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(22, 18, 22, 0),
              child: _AuditNote(),
            ),
          ),
      ],
    );
  }

  Widget _row(EventView v, EventRow r, Phase p, bool can) {
    final word = _word(v, r, p);
    final at = _seenAt(r);
    return PersonRow(
      key: r.sid == widget.focusSid ? _focusRow : ValueKey(r.sid),
      name: r.name,
      meta: _meta(r),
      note: r.pending ? 'Telefonda, internet gelince gidecek' : null,
      trailing: _chip(word, r),
      flash: _flash == r.sid,
      onTap: can ? () => _fix(v, r) : null,
      label: [
        r.name,
        ?word,
        if (at != null) 'saat ${hm(at)}',
        if (r.pending) 'telefonda bekliyor',
        'düzelt',
      ].join(', '),
    );
  }

  Widget _empty(EventView v, Phase p) {
    final q = _search.text.trim();
    if (v.rows.isEmpty) {
      return const StateCard(
        icon: 'users',
        title: 'Listede öğrenci yok',
        text: 'Dersin öğrenci listesi web panelinden eklenir.',
      );
    }
    void showAll({bool clear = false}) => setState(() {
      _filter = null;
      if (clear) _search.clear();
    });
    if (q.isEmpty) {
      return StateCard(
        icon: 'users',
        title: 'Burada kimse yok',
        text: '${_filterLabel(_filter!, v, p)} olan öğrenci kalmadı.',
        action: 'Bütün listeyi göster',
        onAction: showAll,
      );
    }
    final elsewhere = _filter != null && v.rows.any(_found);
    return StateCard(
      icon: 'search',
      title: '“$q” bulunamadı',
      text: elsewhere
          ? '${_filterLabel(_filter!, v, p)} olanların arasında yok, ama listenin geri kalanında var.'
          : 'Bu derste adı ya da numarası uyan öğrenci yok.',
      action: elsewhere ? 'Bütün listede göster' : 'Aramayı temizle',
      onAction: () => showAll(clear: !elsewhere),
    );
  }
}

int _openAt(Doc e) =>
    ms(e['startAt']) - ((e['openBeforeMin'] as num?) ?? 10).toInt() * 60000;

/// [Status.absent] süzgeci kaydı olmayanı da kapsar.
bool _inFilter(EventRow r, Status f) =>
    r.status == f || (f == Status.absent && r.att == null);

String _filterLabel(Status f, EventView v, Phase p) => f != Status.absent
    ? statusLabel[f]!
    : v.waiting > 0 || (p == Phase.done && !v.held)
    ? 'Kayıt yok'
    : p == Phase.done
    ? 'Gelmedi'
    : 'Henüz yok';

/// Satırın durumu: ders sürerken kaydı olmayan "Henüz yok", bitince "Gelmedi". Yolda makbuz varken kimin olduğu
/// bilinmez: "Kayıt yok". Başlamamış ve iptal edilen derste kaydı olmayana söz yazılmaz.
String? _word(EventView v, EventRow r, Phase p) => switch ((r.att, p)) {
  (null, Phase.cancelled || Phase.soon) => null,
  (null, _) when v.waiting > 0 => 'Kayıt yok',
  (null, Phase.live) => 'Henüz yok',
  _ => r.status == null ? 'Kayıt yok' : statusLabel[r.status]!,
};

/// [_word]'ün çipi. Kesin olmayan durum (Henüz yok, Kayıt yok) renksizdir.
Widget? _chip(String? word, EventRow r) => word == null
    ? null
    : word == statusLabel[r.status]
    ? StatusChip(r.status)
    : Chip2(word);

/// Cihazın kaydettiği an. Elle açılan kayıtta geliş saati yoktur.
int? _seenAt(EventRow r) => r.att?['deviceTime'] == null ? null : r.at;

/// "2023•••045 · 11:08:12 · Elle · cihaz sorunu"
String _meta(EventRow r) => [
  if (r.no.isNotEmpty) maskNo(r.no),
  if (_seenAt(r) case final at?)
    '${hm(at)}:${(at ~/ 1000 % 60).toString().padLeft(2, '0')}',
  if (r.manual) ...['Elle', if (r.att?['reason'] case final x?) trLower('$x')],
].join(' · ');

/// Yazımın sunucuya varmasını kısa süre bekler. false: internet yok; yazım telefonda sırada durur, internet gelince
/// kendiliğinden gider ve satırında işareti görünür. Sunucu sonradan reddederse (kayıt eski hâline döner) [onLate].
Future<bool> _reached(Future<void> write, void Function(Object) onLate) {
  var late = false;
  return write
      .then(
        (_) => true,
        onError: (Object e) {
          if (!late) throw e;
          onLate(e);
          return false;
        },
      )
      .timeout(
        const Duration(seconds: 3),
        onTimeout: () {
          late = true;
          return false;
        },
      );
}

const _queuedText = 'telefonda bekliyor, internet gelince gidecek';

String _writeError(Object e) =>
    e is FirebaseException && e.code == 'permission-denied'
    ? 'düzeltme süresi geçmiş ya da yetkin yok.'
    : errorText(e);

/// Dersin adı, altında kod, sınıf, gün ve saat.
class _Title extends StatelessWidget {
  const _Title(this.event);
  final Doc event;
  @override
  Widget build(BuildContext context) {
    final e = event;
    final start = DateTime.fromMillisecondsSinceEpoch(ms(e['startAt']));
    return Lead(
      '${e['title'] ?? e['courseId'] ?? 'Ders'}'.split(' · ').first,
      dots([
        lessonCode(e),
        '${e['roomId'] ?? ''}',
        dayLabel(start).replaceAll(' ', '\u00a0'), // tarih bölünmesin
        '${hm(ms(e['startAt']))}–${hm(ms(e['endAt']))}',
        if (e['kind'] == 'makeup') 'telafi',
      ]),
    );
  }
}

/// Özet: tek büyük sayı (kaç kişi geldi), çubuğu ve oranı. Yoklama yapılmamışsa sayı yerine ne olduğu yazar.
class _Summary extends StatelessWidget {
  const _Summary(
    this.view,
    this.phase, {
    required this.can,
    required this.loaded,
  });
  final EventView view;
  final Phase phase;
  final bool can;

  /// Yüklendi, onayı internet bekliyor.
  final bool loaded;

  @override
  Widget build(BuildContext context) {
    final v = view;
    final e = v.event;
    if (phase == Phase.cancelled) {
      final why = e['cancelReason'];
      return StateCard(
        icon: 'x',
        title: 'Bu ders iptal edildi',
        text: why == null
            ? 'Yoklama alınmadı, kimsenin devamına sayılmaz.'
            : '${why == 'schedule' ? 'Programdan çıktı' : why}. Kimsenin devamına sayılmaz.',
      );
    }
    if (phase == Phase.done && !taken(e) && v.attendance.isEmpty) {
      return StateCard(
        icon: 'device',
        title: 'Yoklama alınmadı',
        text:
            'Ders cihaza yüklenmemiş; kimse Gelmedi sayılmadı.'
            '${can ? ' Bir öğrenciyi elle işlersen kaydı olmayan herkes Gelmedi sayılır.' : ''}',
      );
    }
    final soon = phase == Phase.soon;
    final late = v.count(Status.late);
    final base = v.roster - v.excused;
    final lateAt =
        ms(e['startAt']) + ((e['lateAfterMin'] as num?) ?? 15).toInt() * 60000;
    // Oran ders bitince ve yolda makbuz kalmayınca anlamlı; o ana kadar büyük sayı yeter.
    final facts = [
      if (phase == Phase.done && base > 0 && v.waiting == 0)
        'Devam %${(v.came / base * 100).round()}'
            '${v.excused > 0 ? ', mazeretliler hariç' : ''}',
      if (v.manual > 0) '${v.manual} elle işlendi',
    ].join(' · ');
    return BoxCard(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
      radius: R.hero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Büyük yazıda "yolda" çipi sayının altına iner.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 10,
            children: [
              MergeSemantics(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    RollNum('${soon ? v.roster : v.came}', style: T.display),
                    if (!soon)
                      Text(
                        ' / ${v.roster}',
                        style: t(28, w: FontWeight.w800, c: C.muted, num: true),
                      ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        soon ? 'öğrenci listede' : 'geldi',
                        style: t(17, w: FontWeight.w700, h: 1.25),
                      ),
                    ),
                  ],
                ),
              ),
              if (!soon && v.waiting > 0) Chip2.waiting('${v.waiting} yolda'),
            ],
          ),
          const SizedBox(height: 14),
          if (soon)
            Text(
              'Açılış ${hm(_openAt(e))} · geç sayılma ${hm(lateAt)}',
              style: T.body,
            )
          else ...[
            CameBar(
              present: v.count(Status.present),
              late: late,
              waiting: v.waiting,
              total: v.roster,
            ),
            if (facts.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(facts, style: T.meta),
              ),
            if (phase == Phase.live && !taken(e)) ...[
              const SizedBox(height: 14),
              AppNote(
                loaded
                    ? 'Cihaz dersi aldı. İnternet gelince burda\'yı bir kez aç; öğrencilerin düğmesi açılır.'
                    : 'Ders henüz cihaza yüklenmedi; öğrenciler yoklama veremez.',
                icon: 'device',
                warn: false,
              ),
            ],
          ],
        ],
      ),
    );
  }
}

/// Sayılı süzgeçler. Renkli nokta özet çubuğunun lejantıdır. Sayısı sıfır olan görünmez.
class _Filters extends StatefulWidget {
  const _Filters({
    required this.view,
    required this.phase,
    required this.selected,
    required this.onChanged,
  });
  final EventView view;
  final Phase phase;
  final Status? selected;
  final ValueChanged<Status?> onChanged;
  @override
  State<_Filters> createState() => _FiltersState();
}

class _FiltersState extends State<_Filters> {
  /// "Kim yok" derste en çok sorulan soru: kaydırmadan görünsün.
  static const _all = [
    null,
    Status.absent,
    Status.unlisted,
    Status.present,
    Status.late,
    Status.excused,
  ];
  final _keys = {for (final s in _all) s: GlobalKey()};
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    if (widget.selected != null) _center();
  }

  @override
  void didUpdateWidget(_Filters old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) _center();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Seçili süzgeç şeridin dışında kalmasın.
  void _center() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final box = _keys[widget.selected]?.currentContext?.findRenderObject();
    if (!mounted || box == null || !_scroll.hasClients) return;
    _scroll.position.ensureVisible(
      box,
      alignment: .5,
      duration: dur(context, 250),
      curve: Curves.easeOutCubic,
    );
  });

  @override
  Widget build(BuildContext context) {
    final v = widget.view;
    final counts = {
      for (final s in _all)
        s: s == null
            ? v.rows.length
            : v.rows.where((r) => _inFilter(r, s)).length,
    };
    final shown = [
      for (final s in _all)
        if (s == null || counts[s]! > 0 || s == widget.selected) s,
    ];
    // Herkes aynı durumdaysa süzecek bir şey yok.
    if (shown.length < 3 && widget.selected == null) {
      return const SizedBox.shrink();
    }
    return SingleChildScrollView(
      controller: _scroll,
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
      child: Row(
        children: [
          for (final (i, s) in shown.indexed) ...[
            if (i > 0) const SizedBox(width: 6),
            _FilterPill(
              key: _keys[s],
              label: s == null ? 'Tümü' : _filterLabel(s, v, widget.phase),
              count: counts[s]!,
              on: s == widget.selected,
              dot: switch (s) {
                Status.present => C.ok,
                Status.late => C.warn,
                Status.absent
                    when widget.phase == Phase.done &&
                        v.held &&
                        v.waiting == 0 =>
                  C.bad,
                _ => null,
              },
              onTap: () => widget.onChanged(s),
            ),
          ],
        ],
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    super.key,
    required this.label,
    required this.count,
    required this.on,
    required this.onTap,
    this.dot,
  });
  final String label;
  final int count;
  final bool on;
  final Color? dot;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Tappable(
    label: '$label, $count öğrenci',
    selected: on,
    hit: true,
    radius: R.pill,
    onTap: onTap,
    child: AnimatedContainer(
      duration: dur(context, 200),
      constraints: const BoxConstraints(minHeight: 40),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: on ? C.ink : Colors.white,
        borderRadius: BorderRadius.circular(R.pill),
        boxShadow: on ? null : shadow,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot != null)
            Container(
              width: 8,
              height: 8,
              margin: const EdgeInsets.only(right: 7),
              decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
            ),
          Text(
            label,
            style: t(14, w: FontWeight.w700, c: on ? Colors.white : C.ink2),
          ),
          const SizedBox(width: 6),
          Text(
            '$count',
            style: t(
              14,
              w: FontWeight.w800,
              c: on ? C.darkMuted : C.muted,
              num: true,
            ),
          ),
        ],
      ),
    ),
  );
}

/// Yoklama verip dersin listesinde olmayanlar: öğretmenin kararını bekler, onun için listenin üstünde.
class _UnlistedCard extends StatelessWidget {
  const _UnlistedCard({
    required this.rows,
    required this.total,
    required this.focus,
    required this.focusKey,
    required this.flash,
    required this.adding,
    this.onAdd,
  });
  final List<EventRow> rows;
  final int total;
  final String? focus;
  final Key focusKey;
  final String? flash;
  final Set<String> adding;
  final ValueChanged<EventRow>? onAdd;
  @override
  Widget build(BuildContext context) => BoxCard(
    padding: const EdgeInsets.only(top: 18, bottom: 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Semantics(
            header: true,
            child: Text('$total öğrenci listede yok', style: T.title),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 2, 18, 4),
          child: Text(
            'Yoklama verdi ama dersin öğrenci listesinde değil.',
            style: T.meta,
          ),
        ),
        for (final r in rows)
          // Satırın kendi payı 14; başlığın 18'iyle hizalanır.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: PersonRow(
              key: r.sid == focus ? focusKey : ValueKey(r.sid),
              name: r.name,
              meta: _meta(r),
              note: r.pending ? 'Telefonda, internet gelince gidecek' : null,
              flash: flash == r.sid,
              trailing: onAdd == null
                  ? StatusChip(r.status)
                  : AddPill(
                      added: false,
                      busy: adding.contains(r.sid),
                      onTap: () => onAdd!(r),
                    ),
            ),
          ),
      ],
    ),
  );
}

class _AuditNote extends StatelessWidget {
  const _AuditNote();
  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const BIcon('shield', size: 18, color: C.muted),
      const SizedBox(width: 10),
      Expanded(
        child: Text(
          'Düzeltmek için öğrenciye dokun. Kayıt silinmez; kimin, ne zaman ve neden düzelttiği saklanır.',
          style: T.meta,
        ),
      ),
    ],
  );
}

/// Başlığın ve özetin yeri; altına [ListSkeleton] gelir.
class _Loading extends StatelessWidget {
  const _Loading();
  @override
  Widget build(BuildContext context) => Skeleton(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Bone(w: 230, h: 24, r: 12, color: C.line2),
        const SizedBox(height: 12),
        const Bone(w: 280, color: C.line2),
        const SizedBox(height: 20),
        const BoxCard(
          padding: EdgeInsets.all(20),
          radius: R.hero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Bone(w: 150, h: 48, r: 16),
              SizedBox(height: 20),
              Bone(h: 10),
              SizedBox(height: 14),
              Bone(w: 110, h: 12),
            ],
          ),
        ),
      ],
    ),
  );
}

// ---------- öğrenci istekleri ----------

String requestLabel(Object? reason) => requestReasons
    .firstWhere((x) => x.$1 == reason, orElse: () => ('', '$reason', ''))
    .$2;

/// İstekteki seçeneğe göre düzeltme kutusunun ilk değerleri: yeni durum (null: varsayılan) ve sebep.
const _fromRequest = {
  'cannot-connect': ('present', 'Cihaz sorunu'),
  'excuse': ('excused', 'Belgeli mazeret'),
  'wrong-record': (null, 'Diğer'),
};

/// Kapatılmak üzere olan istekler ("oturum/öğrenci"). Kurallar kapanan isteği yeniden açtırmaz; "Geri al" çalışsın
/// diye yazım [_undo] kadar bekler. Ekran kapansa da yazım gider, uygulama arkaya atılırsa hemen gider.
final closingRequests = ValueNotifier<Map<String, void Function()>>(const {});
const _undo = Duration(seconds: 5);
AppLifecycleListener? _hide;

void _closeRequest(BuildContext context, String eventId, RequestRow q) {
  final key = '$eventId/${q.sid}';
  if (closingRequests.value.containsKey(key)) return;
  final root = Navigator.of(context, rootNavigator: true).context;
  void forget() =>
      closingRequests.value = {...closingRequests.value}..remove(key);
  late final Timer timer;
  var sent = false;
  void write() {
    if (sent) return;
    sent = true;
    timer.cancel();
    closeRequest(eventId, q.sid).then((_) => forget()).catchError((Object e) {
      forget(); // istek açık olarak geri gelir
      if (root.mounted) {
        toast(
          context.mounted ? context : root,
          'İstek kapatılamadı: ${_writeError(e)}',
          kind: ToastKind.bad,
        );
      }
    });
  }

  timer = Timer(_undo, write);
  closingRequests.value = {...closingRequests.value, key: write};
  _hide ??= AppLifecycleListener(
    onHide: () {
      for (final w in [...closingRequests.value.values]) {
        w();
      }
    },
  );
  toast(
    context,
    '${q.name}: istek kapatıldı',
    action: 'Geri al',
    duration: _undo,
    onAction: () {
      if (sent) return;
      timer.cancel();
      forget();
    },
  );
}

/// Öğretmene bildir (DESIGN.md): öğrencilerin uygulamadan gönderdiği istekler: kim, neden, not. Düzelt, düzeltme
/// kutusunu istekteki sebeple açar; Kapat isteği kapatır. [onlyOpen]: kapananlar gösterilmez.
class RequestsCard extends StatefulWidget {
  const RequestsCard({
    super.key,
    required this.view,
    required this.canEdit,
    this.onlyOpen = false,
  });
  final EventView view;
  final bool canEdit;
  final bool onlyOpen;
  @override
  State<RequestsCard> createState() => _RequestsCardState();
}

class _RequestsCardState extends State<RequestsCard> {
  /// Çok istek listeyi aşağı itmesin: ilk ikisi açık durur.
  static const _few = 2;
  bool _all = false;
  bool _old = false;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: closingRequests,
    builder: (context, closing, _) {
      final v = widget.view;
      final id = v.event['id'] as String;
      final open = v.requestRows
          .where((q) => q.open && !closing.containsKey('$id/${q.sid}'))
          .toList();
      final closed = widget.onlyOpen
          ? const <RequestRow>[]
          : v.requestRows.where((q) => !q.open).toList();
      if (open.isEmpty && closed.isEmpty) return const SizedBox.shrink();
      final shown = _all ? open : open.take(_few).toList();
      return BoxCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                open.isEmpty
                    ? 'Açık istek kalmadı'
                    : '${open.length} öğrenci isteği',
                style: T.title,
              ),
            ),
            for (final (i, q) in shown.indexed) ...[
              SizedBox(height: i == 0 ? 12 : 16),
              if (i > 0) ...[
                const SizedBox(height: 1, child: ColoredBox(color: C.line)),
                const SizedBox(height: 16),
              ],
              _open(v, id, q),
            ],
            if (open.length > shown.length)
              _more('${open.length - shown.length} istek daha', () {
                setState(() => _all = true);
              }),
            if (closed.isNotEmpty && !_old)
              _more('Kapanan ${closed.length} istek', () {
                setState(() => _old = true);
              }),
            if (_old)
              for (final q in closed) ...[
                const SizedBox(height: 14),
                _closedRow(q),
              ],
          ],
        ),
      );
    },
  );

  Widget _more(String text, VoidCallback onTap) => Align(
    alignment: Alignment.centerLeft,
    child: Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Transform.translate(
        offset: const Offset(-6, 0),
        child: LinkText(text, onTap: onTap),
      ),
    ),
  );

  Widget _who(RequestRow q, {Widget? trailing, String? sub}) => Row(
    children: [
      ToneAv(q.name),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(q.name, style: T.item),
            Text(
              [
                if (q.no.isNotEmpty) maskNo(q.no),
                if (q.at != null) hm(q.at!),
              ].join(' · '),
              style: T.meta,
            ),
            if (sub != null) Text(sub, style: T.meta),
          ],
        ),
      ),
      if (trailing != null) ...[const SizedBox(width: 8), trailing],
    ],
  );

  Widget _open(EventView v, String id, RequestRow q) {
    final note = '${q.req['note'] ?? ''}'.trim();
    final r = q.row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _who(q),
              const SizedBox(height: 10),
              Text(requestLabel(q.req['reason']), style: T.item),
              if (note.isNotEmpty) Text('“$note”', style: T.body),
            ],
          ),
        ),
        if (widget.canEdit) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              if (r != null && r.status != Status.unlisted) ...[
                Expanded(
                  child: BButton(
                    'Düzelt',
                    small: true,
                    wide: true,
                    onPressed: () => showCorrectSheet(context, v, r),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: BButton(
                  'Kapat',
                  kind: BKind.ghost,
                  small: true,
                  wide: true,
                  onPressed: () => _closeRequest(context, id, q),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _closedRow(RequestRow q) => MergeSemantics(
    child: _who(
      q,
      sub: requestLabel(q.req['reason']),
      trailing: Chip2(q.req['status'] == 'fixed' ? 'Düzeltildi' : 'Kapatıldı'),
    ),
  );
}

// ---------- düzeltme kutusu ----------

/// Düzeltme kutusunu açar; kaydedildiyse true. Öğrencinin açık "Öğretmene bildir" isteği varsa kutuda görünür ve
/// kutu istekteki seçeneğe göre dolu gelir; kayıt Gelmedi dışında bir duruma düzeltilince istek "Düzeltildi" olur.
Future<bool> showCorrectSheet(
  BuildContext context,
  EventView v,
  EventRow r,
) async {
  final root = Navigator.of(context, rootNavigator: true).context;
  final saved = await showBSheet<({String label, bool sent})>(
    context,
    (_) => _CorrectSheet(
      view: v,
      row: r,
      // Kapatılmak üzere olan istek kapanmış sayılır: sunucu onu bir daha değiştirtmez, düzeltme de reddedilirdi.
      request: closingRequests.value.containsKey('${v.event['id']}/${r.sid}')
          ? null
          : v.openRequestOf(r.sid),
      onLate: (e) {
        if (!root.mounted) return;
        toast(
          context.mounted ? context : root,
          '${r.name} kaydedilemedi: ${_writeError(e)}',
          kind: ToastKind.bad,
        );
      },
    ),
  );
  if (saved == null) return false;
  if (context.mounted) {
    toast(
      context,
      saved.sent
          ? '${r.name}: ${saved.label}'
          : '${r.name}: ${saved.label}, $_queuedText',
      kind: saved.sent ? ToastKind.ok : ToastKind.info,
    );
  }
  return true;
}

class _CorrectSheet extends StatefulWidget {
  const _CorrectSheet({
    required this.view,
    required this.row,
    required this.onLate,
    this.request,
  });
  final EventView view;
  final EventRow row;
  final Doc? request;
  final void Function(Object) onLate;
  @override
  State<_CorrectSheet> createState() => _CorrectSheetState();
}

class _CorrectSheetState extends State<_CorrectSheet> {
  static const _excuse = 'Belgeli mazeret';
  static const _choices = [
    ('present', 'Burda', 'check', C.ok, C.ink),
    ('late', 'Geç', 'clock', C.warn, C.ink),
    ('excused', 'Mazeretli', 'mail', C.line2, C.ink),
    ('absent', 'Gelmedi', 'x', C.bad, Colors.white),
  ];

  late final _preset = _fromRequest[widget.request?['reason']];
  late final _phase = phase(widget.view.event);

  /// Zaten Burda olan öğrencide yeni durum seçili gelmez.
  late String? _to =
      _preset?.$1 ?? (widget.row.status == Status.present ? null : 'present');

  /// Silinmeyen kayda yazılır; tahminle seçili gelmez. Yalnızca istekten ve Mazeretli seçilince dolar.
  late String? _reason = _preset?.$2;
  bool _picked = false;
  final _note = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  /// Şimdiki durumun kodu; "Henüz yok" ve "Kayıt yok" elle Gelmedi yapılabilir.
  String? get _now =>
      widget.row.att == null &&
          (_phase != Phase.done || widget.view.waiting > 0)
      ? null
      : widget.row.status?.name;

  String? get _missing => switch ((_to, _reason)) {
    (null, null) => 'Yeni durumu ve sebebi seç.',
    (null, _) => 'Yeni durumu seç.',
    (final to, _) when to == _now => 'Kaydı zaten bu durumda.',
    (_, null) => 'Kaydetmek için sebebi seç.',
    _ => null,
  };

  /// Gelmedi dışında bir duruma düzeltmek öğrencinin isteğini de kapatır.
  bool get _fixes => widget.request != null && _to != 'absent';

  void _status(String to) => setState(() {
    _to = to;
    if (_picked) return;
    final asked = _preset?.$2;
    _reason = to == 'excused'
        ? _excuse
        : asked == _excuse
        ? null
        : asked;
  });

  /// Kapanırken canlandırma bitene kadar kutu hâlâ ağaçtadır; o arada pop alttaki listeyi kapatırdı.
  bool get _open => mounted && ModalRoute.of(context)!.isCurrent;

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final r = widget.row;
    final to = _to!;
    try {
      final sent = await _reached(
        correct(
          widget.view.event,
          r.sid,
          r.att,
          to: to,
          from: r.status?.name,
          reason: _reason!,
          note: _note.text,
          no: r.no.isEmpty ? null : r.no,
          name: r.name == noName ? null : r.name,
          fixRequest: _fixes,
        ),
        widget.onLate,
      );
      if (sent) Feel.done();
      if (!mounted || !_open) return;
      Navigator.pop(context, (
        label: _choices.firstWhere((c) => c.$1 == to).$2,
        sent: sent,
      ));
    } catch (e) {
      // Kutu kaydederken kapatıldı: ret bildirimle söylenir.
      if (!_open) return widget.onLate(e);
      Feel.fail();
      setState(() {
        _saving = false;
        _error = 'Kaydedilemedi: ${_writeError(e)}';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.row;
    final word = _word(widget.view, r, _phase);
    final missing = _missing;
    return SheetFrame(
      title: r.name,
      leading: ToneAv(r.name, size: 44),
      close: true,
      gap: 12,
      actions: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: FailRow(_error!),
                  ),
                BButton(
                  'Kaydet',
                  busy: _saving,
                  onPressed: missing == null ? _save : null,
                ),
              ],
            ),
            // Küçük ekranda gövde kayar: düğmenin üstünde satır yarım kesilmez, söner.
            const Positioned(
              left: 0,
              right: 0,
              top: -24,
              height: 16,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [Colors.white, Color(0x00FFFFFF)],
                  ),
                ),
              ),
            ),
          ],
        ),
        // Klavye açıkken yer not alanınındır.
        if (MediaQuery.viewInsetsOf(context).bottom == 0)
          Text(
            missing ??
                [
                  // Kendiliğinden gelen sebep küçük ekranda düğmenin altında kalabilir; kaydedilmeden söylenir.
                  if (!_picked) 'Sebep: $_reason.',
                  _fixes
                      ? 'Kaydedince istek de kapanır.'
                      : 'Düzeltme adınla saklanır, silinmez.',
                ].join(' '),
            textAlign: TextAlign.center,
            style: T.meta,
          ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MergeSemantics(
            child: Wrap(
              spacing: 10,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ?_chip(word, r),
                if (_meta(r).isNotEmpty) Text(_meta(r), style: T.meta),
              ],
            ),
          ),
          if (widget.request case final q?) ...[
            const SizedBox(height: 16),
            _RequestNote(q),
          ],
          const SizedBox(height: 20),
          Text('Yeni durum', style: T.item),
          const SizedBox(height: 10),
          for (final (i, pair) in [
            _choices.sublist(0, 2),
            _choices.sublist(2),
          ].indexed) ...[
            if (i > 0) const SizedBox(height: 8),
            Row(
              children: [
                for (final (k, (v, label, icon, bg, fg)) in pair.indexed) ...[
                  if (k > 0) const SizedBox(width: 8),
                  Expanded(
                    child: _StatusTile(
                      label: label,
                      disc: IconDisc(
                        icon,
                        size: 32,
                        icon: 17,
                        bg: bg,
                        fg: fg,
                        stroke: 2.6,
                      ),
                      on: _to == v,
                      onTap: () => _status(v),
                    ),
                  ),
                ],
              ],
            ),
          ],
          const SizedBox(height: 20),
          Text('Sebep', style: T.item),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 8,
            children: [
              for (final g in correctionReasons)
                _ReasonChip(
                  g,
                  on: _reason == g,
                  onTap: () => setState(() {
                    _reason = g;
                    _picked = true;
                  }),
                ),
            ],
          ),
          const SizedBox(height: 20),
          AppField(
            label: 'Not (isteğe bağlı)',
            hint: 'Örneğin: raporunu gösterdi',
            controller: _note,
            lines: 3,
            keyboard: TextInputType.multiline,
          ),
          const SizedBox(height: 10),
        ],
      ),
    );
  }
}

/// Öğrencinin isteği kutunun içinde: ne dedi, ne zaman.
class _RequestNote extends StatelessWidget {
  const _RequestNote(this.request);
  final Doc request;
  @override
  Widget build(BuildContext context) {
    final note = '${request['note'] ?? ''}'.trim();
    final at = request['createdAt'];
    return MergeSemantics(
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: C.soft,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              ['Öğrenci bildirdi', if (at != null) hm(ms(at))].join(' · '),
              style: T.label,
            ),
            const SizedBox(height: 4),
            Text(requestLabel(request['reason']), style: T.item),
            if (note.isNotEmpty) Text('“$note”', style: T.body),
          ],
        ),
      ),
    );
  }
}

class _StatusTile extends StatelessWidget {
  const _StatusTile({
    required this.label,
    required this.disc,
    required this.on,
    required this.onTap,
  });
  final String label;
  final Widget disc;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Tappable(
    label: label,
    checked: on,
    radius: 18,
    onTap: onTap,
    child: AnimatedContainer(
      duration: dur(context, 180),
      constraints: const BoxConstraints(minHeight: 60),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: on ? C.brandS : C.soft,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: on ? C.brand : Colors.transparent, width: 2),
      ),
      child: Row(
        children: [
          disc,
          const SizedBox(width: 10),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                label,
                maxLines: 1,
                style: t(16, w: FontWeight.w800, c: on ? C.brandD : C.ink),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _ReasonChip extends StatelessWidget {
  const _ReasonChip(this.text, {required this.on, required this.onTap});
  final String text;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Tappable(
    checked: on,
    radius: R.pill,
    onTap: onTap,
    child: AnimatedContainer(
      duration: dur(context, 180),
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: on ? C.brandS : C.soft,
        borderRadius: BorderRadius.circular(R.pill),
        border: Border.all(color: on ? C.brand : Colors.transparent, width: 2),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              text,
              style: t(
                14,
                w: FontWeight.w700,
                c: on ? C.brandD : C.ink2,
                h: 1.3,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
