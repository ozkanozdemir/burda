import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../device.dart' show Receipts;
import '../screens/student_today.dart'
    show Header, NextLesson, NoticeBell, StudentToday;
import '../session.dart';
import '../student/data.dart' show requestReasons;
import '../student/notices.dart';
import '../student/progress.dart';
import '../ui/reasons.dart';
import '../ui/sheet.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'data.dart';
import 'event.dart';
import 'load.dart';
import 'parts.dart';

export 'load.dart' show pickDevice;

// Öğretmenin Bugün ekranı. Telefon masada dururken bir bakışta: kaç kişi geldi, kim yok, bir şey yapmam gerekiyor mu.
// Üstte günün dersleri; altında seçili dersin tek kahraman kartı (yükle, hazır, canlı, özet, iptal), sonra öğretmenden
// iş bekleyenler (listede olmayanlar, bildirimler), gelmeyenler ve son gelenler. Veri panelle aynı sorgulardan gelir.

class StaffToday extends StatefulWidget {
  const StaffToday({super.key});
  @override
  State<StaffToday> createState() => _StaffTodayState();
}

class _StaffTodayState extends State<StaffToday> with WidgetsBindingObserver {
  late Stream<List<Doc>> _events;
  late int _day;
  int _try = 0;
  String? _chosen;

  /// Öğretmen de olan öğrenci: 0 verdiği, 1 aldığı dersler. İlk veride seçilir, sonra kullanıcınındır.
  int? _side;
  int _now = DateTime.now().millisecondsSinceEpoch;
  Timer? _tick;

  /// Cihaza yüklenmiş, onayı telefonda internet bekleyen dersler: oturum → cihaz.
  var _waiting = <String, String>{};

  /// Makbuzu telefonda bekleyen, öğrenci olarak aldığı dersler.
  var _held = <String>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    NoticeCenter.instance.ensure();
    Session.instance.addListener(_readLoads);
    _subscribe();
    _readLoads();
    _tick = Timer.periodic(const Duration(seconds: 15), (_) => _refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    Session.instance.removeListener(_readLoads);
    _tick?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _refresh();
  }

  void _subscribe() {
    final (from, to) = todayBounds();
    _day = from;
    _events = watchEventsBetween(from, to);
    _chosen = null;
  }

  /// Saat ilerler; gece açık kalan ekran sabah yeni güne geçer.
  void _refresh() {
    setState(() {
      _now = DateTime.now().millisecondsSinceEpoch;
      if (todayBounds().$1 != _day) {
        _subscribe();
        _side = null;
      }
    });
    _readLoads();
  }

  Future<void> _readLoads() async {
    final l = await Session.instance.pendingLoads();
    // Gönderilen makbuzun kaydı gelene kadar ders verilmemiş görünmesin.
    final receipts = [...await Receipts.all(), ...await Receipts.sent()];
    if (!mounted) return;
    setState(() {
      _waiting = {for (final x in l) '${x['eventId']}': '${x['deviceId']}'};
      _held = {for (final r in receipts) '${r['eventId']}'};
    });
  }

  /// Kartta duran ders: seçilen, yoksa süren, sıradaki, günün son biteni.
  Doc? _focus(List<Doc> l) {
    Iterable<Doc> of(Phase p) => l.where((e) => phase(e, _now) == p);
    return l.where((e) => e['id'] == _chosen).firstOrNull ??
        of(Phase.live).firstOrNull ??
        of(Phase.soon).firstOrNull ??
        of(Phase.done).lastOrNull ??
        l.firstOrNull;
  }

  Future<void> _load(Doc e) async {
    final last = await lastDevice();
    if (!mounted) return;
    await pickDevice(context, event: e, loaded: _devicesOf(e), last: last);
    await _readLoads();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: NoticeCenter.instance,
    builder: (context, _) => StreamBuilder<List<Doc>>(
      // Anahtar değişince eski günün dersleri yenisi gelene kadar ekranda kalmaz.
      key: ValueKey((_day, _try)),
      stream: _events,
      builder: (context, snap) => AppList(children: _children(snap)),
    ),
  );

  List<Widget> _children(AsyncSnapshot<List<Doc>> snap) {
    final events = snap.data;
    final focus = events == null ? null : _focus(events);
    final mine = _mine();
    final open = _openMine(mine);
    // Bugün aldığı ders olmasa da: listesinde olmadığı derse yoklama verebilir, reddedilen makbuzunu görür.
    final student = Session.instance.sid != null;
    final both = student && focus != null;
    // Aldığı dersler henüz okunmadıysa seçim verilmiş sayılmaz: açık yoklaması sonradan görünebilir.
    if (both && NoticeCenter.instance.data != null) {
      _side ??= open != null && phase(focus, _now) != Phase.live ? 1 : 0;
    }
    final side = both ? _side ?? 0 : 0;
    return [
      Header(
        name: Session.instance.name,
        sub: _count(events ?? const []),
        trailing: Session.instance.sid == null ? null : const NoticeBell(),
      ),
      if (both)
        Seg(
          items: const ['Verdiğim dersler', 'Aldığım dersler'],
          selected: side,
          onChanged: (i) => setState(() => _side = i),
        ),
      if (both && side == 0 && open != null)
        _OpenMine(open, onTap: () => setState(() => _side = 1)),
      if (student && (!both || side == 1)) ...[
        const StudentToday(embedded: true),
        Center(
          child: BButton(
            'Devamım',
            icon: 'chart',
            kind: BKind.ghost,
            small: true,
            onPressed: _progress,
          ),
        ),
      ],
      if (side == 0) ..._teach(snap, focus, student),
    ];
  }

  List<Widget> _teach(AsyncSnapshot<List<Doc>> snap, Doc? focus, bool also) {
    if (snap.hasError) {
      return [
        StateCard.error(
          errorText(snap.error!),
          title: 'Derslerin yüklenemedi',
          onRetry: () => setState(() {
            _try++;
            _subscribe();
          }),
        ),
      ];
    }
    final events = snap.data;
    if (events == null) {
      return [Skeleton.hero(height: 360, dark: true), Skeleton.rows(2)];
    }
    if (focus == null) {
      return [
        _Next(
          title: also ? 'Bugün verdiğin ders yok' : 'Bugün dersin yok',
          from: _day + _dayMs,
        ),
      ];
    }
    final id = focus['id'] as String;
    final over = events.every(
      (e) => const {Phase.done, Phase.cancelled}.contains(phase(e, _now)),
    );
    return [
      if (events.length > 1)
        _Strip(
          events: events,
          now: _now,
          selected: id,
          waiting: _waiting.keys.toSet(),
          onPick: (id) => setState(() => _chosen = id),
        ),
      _Live(
        key: ValueKey(id),
        eventId: id,
        now: _now,
        waiting: _waiting[id],
        onLoad: () => _load(focus),
      ),
      if (over) _Next(title: 'Bugünkü derslerin bitti', from: _day + _dayMs),
    ];
  }

  /// "3 ders", "2 ders, 1 iptal"; sayı satır sonunda sözünden ayrılmaz.
  static String? _count(List<Doc> l) {
    final off = l.where((e) => e['status'] == 'cancelled').length;
    final on = l.length - off;
    return l.isEmpty
        ? null
        : [
            if (on > 0) '$on\u00a0ders',
            if (off > 0) '$off\u00a0iptal',
          ].join(', ');
  }

  /// Öğretmenin öğrenci olarak bugün aldığı dersler.
  List<Doc> _mine() {
    if (Session.instance.sid == null) return const [];
    return [
      for (final e in NoticeCenter.instance.data?.events ?? const <Doc>[])
        if (ms(e['startAt']) >= _day &&
            ms(e['startAt']) < _day + _dayMs &&
            e['status'] != 'cancelled')
          e,
    ];
  }

  /// Aldığı derslerden yoklaması açık olan ve henüz vermediği.
  Doc? _openMine(List<Doc> mine) => mine
      .where(
        (e) =>
            phase(e, _now) == Phase.live &&
            taken(e) &&
            !_held.contains(e['id']) &&
            NoticeCenter.instance.data?.attendance[e['id']] == null,
      )
      .firstOrNull;

  void _progress() => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => const Scaffold(
        backgroundColor: Colors.white,
        body: DecoratedBox(
          decoration: BoxDecoration(gradient: screenGradient),
          child: ProgressScreen(),
        ),
      ),
    ),
  );
}

const _dayMs = 86400000;

List<String> _devicesOf(Doc e) =>
    (e['deviceIds'] as List? ?? const []).cast<String>();

/// Günün dersleri, saate göre. Seçili karo sola hizalanır; açılışta da görünür olan odur.
class _Strip extends StatefulWidget {
  const _Strip({
    required this.events,
    required this.now,
    required this.selected,
    required this.waiting,
    required this.onPick,
  });
  final List<Doc> events;
  final int now;
  final String selected;
  final Set<String> waiting;
  final ValueChanged<String> onPick;
  @override
  State<_Strip> createState() => _StripState();
}

class _StripState extends State<_Strip> {
  static const _gap = 10.0;
  ScrollController? _c;

  double get _avail => MediaQuery.sizeOf(context).width - 36;

  /// İki ders yan yana sığar; fazlasında komşu karo kenardan görünür. Yazı büyüdükçe karo da genişler.
  double get _tile => math.max(
    widget.events.length == 2 ? (_avail - _gap) / 2 : 168,
    MediaQuery.textScalerOf(context).scale(157),
  );

  double get _offset {
    final n = widget.events.length;
    final i = widget.events.indexWhere((e) => e['id'] == widget.selected);
    final max = n * _tile + (n - 1) * _gap - _avail;
    return math.max(0, math.min(i * (_tile + _gap), max));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _c ??= ScrollController(initialScrollOffset: _offset);
  }

  @override
  void didUpdateWidget(_Strip old) {
    super.didUpdateWidget(old);
    if (old.selected == widget.selected || !_c!.hasClients) return;
    _c!.animateTo(
      _offset,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    controller: _c,
    scrollDirection: Axis.horizontal,
    clipBehavior: Clip.none,
    child: Row(
      children: [
        for (final (i, e) in widget.events.indexed) ...[
          if (i > 0) const SizedBox(width: _gap),
          LessonTile(
            event: e,
            now: widget.now,
            on: e['id'] == widget.selected,
            waiting: widget.waiting.contains(e['id']),
            width: _tile,
            onTap: () => widget.onPick(e['id'] as String),
          ),
        ],
      ],
    ),
  );
}

/// Seçili ders: kahraman kart ve altındaki bölümler.
class _Live extends StatefulWidget {
  const _Live({
    super.key,
    required this.eventId,
    required this.now,
    required this.waiting,
    required this.onLoad,
  });
  final String eventId;
  final int now;

  /// Yüklendi ama onayı telefonda bekliyor: cihazın adı.
  final String? waiting;
  final VoidCallback onLoad;
  @override
  State<_Live> createState() => _LiveState();
}

class _LiveState extends State<_Live> {
  late Stream<EventView?> _view = watchEventView(widget.eventId);
  final _adding = <String>{};

  void _list({Status? filter, String? sid}) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => EventScreen(
        eventId: widget.eventId,
        initialFilter: filter,
        focusSid: sid,
      ),
    ),
  );

  Future<void> _add(Doc event, EventRow r) async {
    final root = Navigator.of(context, rootNavigator: true).context;
    setState(() => _adding.add(r.sid));
    try {
      final job = addToCourse(event, r.att!);
      // İnternetsiz telefonda yazım sunucuya varana kadar bitmez; öğretmen 3 sn'den fazla bekletilmez.
      final sent = await Future.any([
        job.then((_) => true),
        Future.delayed(const Duration(seconds: 3), () => false),
      ]);
      if (mounted) {
        toast(
          context,
          sent
              ? '${r.name} derse eklendi'
              : '${r.name} eklendi; internet gelince kaydedilir',
          kind: sent ? ToastKind.ok : ToastKind.info,
        );
        setState(() => _adding.remove(r.sid));
      }
      await job; // sunucu sonradan reddederse aşağıda söylenir
    } catch (e) {
      if (mounted) setState(() => _adding.remove(r.sid));
      if (!root.mounted) return;
      toast(
        mounted ? context : root,
        '${r.name} eklenemedi. ${errorText(e)}',
        kind: ToastKind.bad,
      );
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: closingRequests,
    builder: (_, _, _) => StreamBuilder(stream: _view, builder: _card),
  );

  Widget _card(BuildContext context, AsyncSnapshot<EventView?> snap) {
    if (snap.hasError) {
      return StateCard.error(
        errorText(snap.error!),
        title: 'Yoklama yüklenemedi',
        onRetry: () => setState(() => _view = watchEventView(widget.eventId)),
      );
    }
    if (snap.connectionState == ConnectionState.waiting) {
      return Skeleton.hero(height: 360, dark: true);
    }
    final v = snap.data;
    if (v == null) {
      return const StateCard(
        title: 'Bu ders artık yok',
        text: 'Ders programdan kaldırılmış.',
        icon: 'cal',
      );
    }
    final children = _sections(v);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, c) in children.indexed) ...[
          if (i > 0) const SizedBox(height: 16),
          c,
        ],
      ],
    );
  }

  List<Widget> _sections(EventView v) {
    final e = v.event;
    final p = phase(e, widget.now);
    if (p == Phase.cancelled) return [_Cancelled(v, onList: _list)];
    final done = p == Phase.done;
    final loaded = _devicesOf(e).isNotEmpty;
    // Kayıt varsa (öğretmen elle işlemiş) sayaç, cihaz yüklü olmasa da gösterilir.
    final counting = v.attendance.isNotEmpty || (loaded && p != Phase.soon);
    final arrived =
        v.rows
            .where((r) => r.status == Status.present || r.status == Status.late)
            .toList()
          ..sort((a, b) => (b.at ?? 0) - (a.at ?? 0));
    final device = _DeviceRow(
      devices: _devicesOf(e),
      waiting: widget.waiting,
      onLoad: widget.onLoad,
    );
    // Listede kapatılan istek "Geri al" süresince burada da görünmez.
    final asks = v.requestRows
        .where(
          (q) =>
              q.open &&
              !closingRequests.value.containsKey('${widget.eventId}/${q.sid}'),
        )
        .toList();
    return [
      if (counting)
        LiveCard(view: v, now: widget.now, onList: _list)
      else if (done)
        _Untaken(e, onList: _list)
      else if (loaded)
        _Ready(v, now: widget.now, onList: _list)
      else
        _LoadCard(
          event: e,
          now: widget.now,
          waiting: widget.waiting,
          onLoad: widget.onLoad,
          onList: _list,
        ),
      // Elle başlanmış ama cihaza yüklenmemiş ders: asıl iş hâlâ yükleme, sayacın hemen altında durur.
      if (!done && counting && !loaded) device,
      if (v.unlisted.isNotEmpty || asks.isNotEmpty)
        _Todo(
          view: v,
          asks: asks,
          adding: _adding,
          onAdd: (r) => _add(e, r),
          onOpen: (sid) => _list(sid: sid),
          onAll: _list,
        ),
      if (counting)
        _Unseen(
          view: v,
          done: done,
          onOpen: (sid) => _list(sid: sid),
          onAll: () => _list(filter: Status.absent),
        ),
      // Eylem değil bilgi; biten derste listede zaten var.
      if (arrived.isNotEmpty && !done) _Feed(arrived, onAll: _list),
      if (!done && loaded) device,
    ];
  }
}

// ---------- kahraman kartlar ----------

/// Ders henüz cihazda değil: dersten önceki tek zorunlu iş. Düğme küçük telefonda da ilk ekranda kalsın diye
/// açıklamalar düğmenin altındadır.
class _LoadCard extends StatelessWidget {
  const _LoadCard({
    required this.event,
    required this.now,
    required this.waiting,
    required this.onLoad,
    required this.onList,
  });
  final Doc event;
  final int now;
  final String? waiting;
  final VoidCallback onLoad;
  final VoidCallback onList;

  @override
  Widget build(BuildContext context) {
    final live = phase(event, now) == Phase.live;
    final small = bigText(context);
    return DarkCard(
      children: [
        Text(
          '${lessonName(event)}\n${lessonMeta(event)}',
          style: T.meta.on(C.darkMuted),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  waiting == null
                      ? 'Cihaza yüklenmedi'
                      : 'Yüklendi, internet bekliyor',
                  style: (small ? T.h2 : T.h1).on(Colors.white),
                ),
              ),
            ),
            if (!small) ...[
              const SizedBox(width: 12),
              waiting == null
                  ? const Opacity(opacity: .75, child: DeviceArt(size: 88))
                  : const DeviceMark(
                      icon: 'clock',
                      bg: C.warn,
                      ring: C.ink,
                      size: 88,
                    ),
            ],
          ],
        ),
        const SizedBox(height: 14),
        if (waiting == null) ...[
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: BButton('Cihaza yükle', icon: 'download', onPressed: onLoad),
          ),
          const SizedBox(height: 14),
        ],
        Text(
          waiting != null
              ? '$waiting dersi aldı. İnternet gelince burda\'yı bir kez aç; kayıt o zaman tamamlanır, öğrencilerin düğmesi açılır.'
              : live
              ? 'Yoklama saati geldi ama öğrenciler ders cihaza yüklenmeden yoklama veremez.'
              : 'Öğrenciler ders cihaza yüklenince yoklama verebilir. Açılış ${hm(openAt(event))}.',
          style: darkNote,
        ),
        const SizedBox(height: 14),
        const SizedBox(height: 1, child: ColoredBox(color: C.darkLine)),
        const SizedBox(height: 6),
        Center(
          child: LinkText(
            'Elle yoklama al',
            color: Colors.white,
            onTap: onList,
          ),
        ),
      ],
    );
  }
}

/// Cihaz hazır, yoklama saati gelmedi: canlı kartla aynı düzen, büyük değeri açılış saati.
class _Ready extends StatelessWidget {
  const _Ready(this.view, {required this.now, required this.onList});
  final EventView view;
  final int now;
  final VoidCallback onList;
  @override
  Widget build(BuildContext context) {
    final open = openAt(view.event);
    return DarkCard(
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            const DarkPill('Cihaz hazır', dot: C.darkOk),
            Text('${view.roster} öğrenci', style: T.meta.on(C.darkMuted)),
          ],
        ),
        const SizedBox(height: 14),
        DarkLesson(view.event),
        const SizedBox(height: 14),
        MediaQuery.withNoTextScaling(
          child: Text(
            hm(open),
            style: T.display.copyWith(
              color: Colors.white,
              fontFeatures: const [],
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Yoklama ${leftText(open - now)} sonra açılır',
          style: T.item.on(Colors.white),
        ),
        const SizedBox(height: 18),
        BButton(
          'Yoklama listesi',
          kind: BKind.ghost,
          trailing: 'chev',
          onPressed: onList,
        ),
      ],
    );
  }
}

class _Cancelled extends StatelessWidget {
  const _Cancelled(this.view, {required this.onList});
  final EventView view;
  final VoidCallback onList;
  @override
  Widget build(BuildContext context) {
    final event = view.event;
    // İptalden önce alınmış kayıt varsa listesi hâlâ görülebilir.
    final records = view.attendance.isNotEmpty;
    final why = '${event['cancelReason'] ?? ''}'.trim();
    return StateCard(
      icon: 'x',
      title: 'Bu ders iptal edildi',
      text: [
        lessonName(event),
        lessonMeta(event),
        if (why == 'schedule')
          'Programdan çıktı'
        else if (why.isNotEmpty)
          'Neden: $why',
        'Kimsenin devamına işlenmez',
      ].join('\n'),
      second: records ? 'Yoklama listesi' : null,
      onSecond: records ? onList : null,
    );
  }
}

/// Cihaza hiç yüklenmemiş, tek kaydı olmayan bitmiş ders (functions/src/summarize.ts untaken).
class _Untaken extends StatelessWidget {
  const _Untaken(this.event, {required this.onList});
  final Doc event;
  final VoidCallback onList;
  @override
  Widget build(BuildContext context) => StateCard(
    icon: 'minus',
    title: 'Yoklama alınmadı',
    text:
        '${lessonName(event)}\n${lessonMeta(event)}\nDers cihaza yüklenmedi, kimse Gelmedi sayılmaz. '
        'Bir öğrenciyi elle işlersen kaydı olmayan herkes Gelmedi olur.',
    second: 'Elle yoklama al',
    onSecond: onList,
  );
}

// ---------- bölümler ----------

/// Öğretmenden iş bekleyenler: listede olmayan ama yoklama verenler ve öğrencilerin bildirimleri.
class _Todo extends StatelessWidget {
  const _Todo({
    required this.view,
    required this.asks,
    required this.adding,
    required this.onAdd,
    required this.onOpen,
    required this.onAll,
  });
  final EventView view;
  final List<RequestRow> asks;
  final Set<String> adding;
  final ValueChanged<EventRow> onAdd;
  final ValueChanged<String> onOpen;
  final VoidCallback onAll;

  static const _most = 4;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[
      for (final r in view.unlisted)
        _UnlistedRow(r, busy: adding.contains(r.sid), onAdd: () => onAdd(r)),
      for (final q in asks) _RequestLine(q, onTap: () => onOpen(q.sid)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          'Senden beklenen',
          trailing: rows.length > _most
              ? LinkText('Tümü (${rows.length})', onTap: onAll)
              : null,
        ),
        const SizedBox(height: 10),
        ListCard(indent: 64, children: rows.take(_most).toList()),
      ],
    );
  }
}

class _UnlistedRow extends StatelessWidget {
  const _UnlistedRow(this.row, {required this.busy, required this.onAdd});
  final EventRow row;
  final bool busy;
  final VoidCallback onAdd;
  @override
  Widget build(BuildContext context) {
    final below = bigText(context);
    final add = AddPill(added: false, busy: busy, onTap: onAdd);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Row(
        crossAxisAlignment: below
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        children: [
          ToneAv(row.name),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(row.name, style: T.item),
                Text('Listede yok · ${maskNo(row.no)}', style: T.meta),
                if (below) add,
              ],
            ),
          ),
          if (!below) ...[const SizedBox(width: 8), add],
        ],
      ),
    );
  }
}

class _RequestLine extends StatelessWidget {
  const _RequestLine(this.request, {required this.onTap});
  final RequestRow request;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final q = request;
    final note = '${q.req['note'] ?? ''}'.trim();
    return Tappable(
      onTap: onTap,
      radius: R.row,
      scale: 1,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        child: Row(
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
                      requestReasons
                              .where((x) => x.$1 == q.req['reason'])
                              .firstOrNull
                              ?.$2 ??
                          'İstek',
                      if (q.at != null) hm(q.at!),
                    ].join(' · '),
                    style: T.meta.on(C.ink2),
                  ),
                  if (note.isNotEmpty)
                    Text(
                      '“$note”',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: T.meta,
                    ),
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

/// Kim yok: adlar dokunulur, listede o öğrenci açılır. Kalabalıkta adların çoğu gürültüdür, yalnız sayı durur.
class _Unseen extends StatelessWidget {
  const _Unseen({
    required this.view,
    required this.done,
    required this.onOpen,
    required this.onAll,
  });
  final EventView view;
  final bool done;
  final ValueChanged<String> onOpen;
  final VoidCallback onAll;

  static const _crowd = 60;
  static const _names = 10;

  @override
  Widget build(BuildContext context) {
    final list = view.unseen;
    if (view.roster == 0) {
      return const AppNote(
        'Bu dersin öğrenci listesi boş. Yoklama verenler Listede yok görünür; buradan derse ekleyebilirsin.',
        icon: 'users',
        warn: false,
      );
    }
    if (list.isEmpty) {
      return BoxCard(
        child: Row(
          children: [
            const IconDisc('check', bg: C.ok, fg: C.ink, stroke: 2.6),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                view.excused == 0
                    ? 'Listedeki herkes geldi.'
                    : 'Mazeretliler dışında herkes geldi.',
                style: T.title,
              ),
            ),
          ],
        ),
      );
    }
    final n = list.length;
    final waiting = view.waiting;
    final few = n <= _crowd;
    // Tek kişi fazlaysa "+1 kişi daha" yerine adı yazılır.
    final shown = n <= _names + 1 ? list : list.take(_names).toList();
    return BoxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              waiting > 0
                  ? '$n kişinin kaydı yok'
                  : done
                  ? '$n kişi gelmedi'
                  : '$n kişi henüz yok',
              style: T.title,
            ),
          ),
          if (waiting > 0) ...[
            const SizedBox(height: 12),
            StripeNote(
              '$waiting kişi yolda: makbuzunu aldı, kaydı telefonundan gelecek.',
            ),
          ],
          const SizedBox(height: 12),
          if (few)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final r in shown)
                  _NameChip(r.name, onTap: () => onOpen(r.sid)),
                if (shown.length < n)
                  Tappable(
                    onTap: onAll,
                    radius: R.pill,
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 44),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 11,
                      ),
                      decoration: BoxDecoration(
                        color: C.brandS,
                        borderRadius: BorderRadius.circular(R.pill),
                      ),
                      child: Text(
                        '+${n - shown.length} kişi daha',
                        style: t(14, w: FontWeight.w800, c: C.brandD),
                      ),
                    ),
                  ),
              ],
            )
          else
            BButton('Kim yok?', kind: BKind.ghost, onPressed: onAll),
        ],
      ),
    );
  }
}

class _NameChip extends StatelessWidget {
  const _NameChip(this.name, {required this.onTap});
  final String name;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Tappable(
    label: '$name, yoklama listesinde aç',
    onTap: onTap,
    radius: 22,
    child: Container(
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsets.fromLTRB(6, 6, 14, 6),
      decoration: BoxDecoration(
        color: C.soft,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ToneAv(name, size: 32),
          const SizedBox(width: 8),
          Flexible(
            child: Text(name, style: t(14, w: FontWeight.w600, h: 1.3)),
          ),
        ],
      ),
    ),
  );
}

/// Son gelenler, en yeni üstte. Ekran açıkken gelen satır yumuşakça girer; açılışta duranlar girmez.
class _Feed extends StatefulWidget {
  const _Feed(this.rows, {required this.onAll});
  final List<EventRow> rows;
  final VoidCallback onAll;
  @override
  State<_Feed> createState() => _FeedState();
}

class _FeedState extends State<_Feed> {
  late final _old = {for (final r in widget.rows) r.sid};

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionTitle(
        'Son gelenler',
        trailing: LinkText('Tümü', onTap: widget.onAll),
      ),
      const SizedBox(height: 6),
      ListCard(
        indent: 64,
        children: [
          for (final r in widget.rows.take(5))
            TweenAnimationBuilder<double>(
              key: ValueKey(r.sid),
              tween: Tween(begin: _old.contains(r.sid) ? 1 : 0, end: 1),
              duration: dur(context, 600),
              curve: Curves.easeOutCubic,
              builder: (_, v, child) => ClipRect(
                child: Align(
                  heightFactor: v,
                  child: ColoredBox(
                    color: C.brandS.withValues(alpha: 1 - v),
                    child: Opacity(opacity: v, child: child),
                  ),
                ),
              ),
              child: FeedRow(row: r),
            ),
        ],
      ),
    ],
  );
}

/// Dersin cihazı: tek satır. Yüklüyse başka cihaza yüklemenin yolu, değilse eksik kalan iş.
class _DeviceRow extends StatelessWidget {
  const _DeviceRow({
    required this.devices,
    required this.waiting,
    required this.onLoad,
  });
  final List<String> devices;
  final String? waiting;
  final VoidCallback onLoad;
  @override
  Widget build(BuildContext context) {
    final none = devices.isEmpty;
    final pending = waiting != null && !devices.contains(waiting);
    final below = none && !pending && bigText(context);
    final action = none && !pending
        ? BButton('Cihaza yükle', small: true, onPressed: onLoad)
        : LinkText('Başka cihaz', onTap: onLoad);
    return BoxCard(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Row(
        children: [
          const DeviceArt(size: 44),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  pending
                      ? waiting!
                      : none
                      ? 'Cihaza yüklenmedi'
                      : devices.join(', '),
                  style: T.item,
                ),
                Text(
                  pending
                      ? 'Yüklendi, internet bekliyor'
                      : none
                      ? 'Öğrenciler yoklama veremez'
                      : 'Ders yüklü',
                  style: T.meta,
                ),
                if (below) ...[const SizedBox(height: 8), action],
              ],
            ),
          ),
          if (!below) ...[const SizedBox(width: 8), action],
        ],
      ),
    );
  }
}

/// Öğretmenin öğrenci olduğu bir derste yoklama açık.
class _OpenMine extends StatelessWidget {
  const _OpenMine(this.event, {required this.onTap});
  final Doc event;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => BoxCard(
    onTap: onTap,
    radius: R.row,
    padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
    child: Row(
      children: [
        const IconDisc('hand', bg: C.brandS, fg: C.brandD),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Aldığın derste yoklama açık', style: T.item),
              Text(
                '${lessonCode(event)} · ${lessonName(event)}',
                style: T.meta,
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        const BIcon('chev', size: 18, color: C.ctl),
      ],
    ),
  );
}

/// Boş gün ya da biten gün: iki hafta içindeki ilk ders.
class _Next extends StatefulWidget {
  const _Next({required this.title, required this.from});
  final String title;
  final int from;
  @override
  State<_Next> createState() => _NextState();
}

class _NextState extends State<_Next> {
  late final _events = watchEventsBetween(
    widget.from,
    widget.from + 14 * _dayMs,
  );

  @override
  Widget build(BuildContext context) => StreamBuilder<List<Doc>>(
    stream: _events,
    builder: (context, snap) {
      final next = snap.data
          ?.where((e) => e['status'] != 'cancelled')
          .firstOrNull;
      return BoxCard(
        padding: const EdgeInsets.all(20),
        radius: R.hero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.title, style: T.h2),
            if (next != null) ...[
              const SizedBox(height: 16),
              NextLesson(next),
            ] else if (snap.hasData) ...[
              const SizedBox(height: 6),
              Text(
                'Önümüzdeki iki haftada ders görünmüyor.',
                style: T.body.on(C.muted),
              ),
            ],
          ],
        ),
      );
    },
  );
}
