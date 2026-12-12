import 'dart:async';

import 'package:flutter/material.dart';

import '../backend.dart' as backend;
import '../device.dart';
import '../screens/student_today.dart'
    show Header, StripeNote, StudentToday, askDeviceNo;
import '../session.dart';
import '../ui/reasons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'data.dart';
import 'event.dart';
import 'parts.dart';

// Öğretmenin Bugün ekranı: web panelinin Bugün sayfasıyla aynı (bugünkü dersler, açık dersin canlı yoklaması,
// Burda / Yolda / Henüz yok, canlı akış, Derse ekle, henüz görünmeyenler) ve Cihaza yükle.

class StaffToday extends StatefulWidget {
  const StaffToday({super.key});
  @override
  State<StaffToday> createState() => _StaffTodayState();
}

class _StaffTodayState extends State<StaffToday> {
  late Stream<List<Doc>> _events;
  String? _chosen;
  int _now = DateTime.now().millisecondsSinceEpoch;
  Timer? _tick;
  String? _loading;
  final _loadNote = <String, ({bool ok, String text})>{};

  @override
  void initState() {
    super.initState();
    final (from, to) = todayBounds();
    _events = watchEventsBetween(from, to);
    _tick = Timer.periodic(
      const Duration(seconds: 15),
      (_) => setState(() => _now = DateTime.now().millisecondsSinceEpoch),
    );
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Doc? _focus(List<Doc> events) =>
      events.where((e) => e['id'] == _chosen).firstOrNull ??
      events.where((e) => phase(e, _now) == Phase.live).firstOrNull ??
      events.where((e) => phase(e, _now) == Phase.soon).firstOrNull;

  /// Cihaza yükle: etiketteki numara, taze bilet (cihaz oturuma eklenir), cihazın ağında POST /api/event.
  Future<void> _load(Doc e) async {
    final id = e['id'] as String;
    final no = await askDeviceNo(
      context,
      title: 'Hangi cihaz?',
      text:
          'IT\'den aldığın cihazı aç ve yanında dur. Etiketindeki numarayı yaz: burda-007 → 7.',
      initial: _lastNo,
    );
    if (no == null || !mounted) return;
    _lastNo = no;
    setState(() => _loading = id);
    ({bool ok, String text}) out;
    try {
      final t = await backend.deviceTicket(id, no);
      final d = Map<String, dynamic>.from(t['device'] as Map);
      final name =
          (d['ssid'] as String?) ?? 'burda-${no.toString().padLeft(3, '0')}';
      final r = await loadEvent(
        ssid: name,
        pass: (d['psk'] as String?) ?? '',
        ticket: Map<String, dynamic>.from(t['ticket'] as Map),
      );
      out = r.ok
          ? (
              ok: true,
              text: '$name cihazına yüklendi. Öğrenciler bu cihaza bağlanacak.',
            )
          : (
              ok: false,
              text:
                  '$name: ${r.reason != null ? reasonText(r.reason!) : r.error}',
            );
    } catch (err) {
      out = (ok: false, text: errorText(err));
    }
    if (!mounted) return;
    setState(() {
      _loading = null;
      _loadNote[id] = out;
    });
  }

  int? _lastNo;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Doc>>(
      stream: _events,
      builder: (context, snap) {
        final events = snap.data ?? const [];
        final focus = _focus(events);
        return ListView(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 120),
          children: [
            Header(name: Session.instance.name),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.only(left: 56),
              child: Text(
                'bugün ${events.length} ders',
                style: t(13, w: FontWeight.w500, c: C.muted),
              ),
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
            if (snap.hasData && events.isEmpty)
              const EmptyCard(
                'Bugün dersin yok',
                'Oturumlar dersin haftalık programından kendiliğinden oluşur; Dersler sekmesinde görünür.',
              ),
            if (events.isNotEmpty)
              SizedBox(
                height: 112,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  clipBehavior: Clip.none,
                  itemCount: events.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                  itemBuilder: (_, i) => LessonTile(
                    event: events[i],
                    now: _now,
                    on: events[i]['id'] == focus?['id'],
                    onTap: () =>
                        setState(() => _chosen = events[i]['id'] as String),
                  ),
                ),
              ),
            if (focus != null) ...[
              const SizedBox(height: 16),
              _Live(
                eventId: focus['id'] as String,
                now: _now,
                loading: _loading == focus['id'],
                note: _loadNote[focus['id']],
                onLoad: () => _load(focus),
              ),
            ],
            if (Session.instance.sid != null) ...[
              const SizedBox(height: 24),
              Text('Öğrenci olarak', style: t(15, w: FontWeight.w800)),
              const SizedBox(height: 10),
              const StudentToday(embedded: true),
            ],
          ],
        );
      },
    );
  }
}

/// Açık dersin canlı bölümü: canlı kart, karolar, akış, henüz görünmeyenler.
class _Live extends StatefulWidget {
  const _Live({
    required this.eventId,
    required this.now,
    required this.loading,
    required this.note,
    required this.onLoad,
  });
  final String eventId;
  final int now;
  final bool loading;
  final ({bool ok, String text})? note;
  final VoidCallback onLoad;
  @override
  State<_Live> createState() => _LiveState();
}

class _LiveState extends State<_Live> {
  late Stream<EventView?> _view = watchEventView(widget.eventId);
  final _adding = <String>{};
  final _added = <String>{};

  @override
  void didUpdateWidget(covariant _Live old) {
    super.didUpdateWidget(old);
    if (old.eventId != widget.eventId) _view = watchEventView(widget.eventId);
  }

  Future<void> _add(Doc event, EventRow r) async {
    setState(() => _adding.add(r.sid));
    try {
      await addToCourse(event, r.att!);
      setState(() => _added.add(r.sid));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Derse eklenemedi: ${errorText(e)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _adding.remove(r.sid));
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<EventView?>(
    stream: _view,
    builder: (context, snap) {
      final v = snap.data;
      if (snap.hasError) {
        return Text(
          errorText(snap.error!),
          style: t(14, w: FontWeight.w700, c: C.bad),
        );
      }
      if (v == null) {
        return const Padding(
          padding: EdgeInsets.all(30),
          child: Center(child: CircularProgressIndicator()),
        );
      }
      final e = v.event;
      final live = phase(e, widget.now) == Phase.live;
      final total = v.roster;
      final came = v.came;
      final waiting = v.waiting;
      final absentNow = (total - came - v.count(Status.excused) - waiting)
          .clamp(0, 9999);
      final feed = v.rows.where((r) => r.att != null).toList()
        ..sort((a, b) => (b.at ?? 0) - (a.at ?? 0));
      final unseen =
          v.rows
              .where((r) => r.att == null && r.status == Status.absent)
              .toList()
            ..sort((a, b) => a.name.compareTo(b.name));
      final devices = (e['deviceIds'] as List? ?? const []).cast<String>();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LiveCard(
            event: e,
            now: widget.now,
            came: came,
            total: total,
            waiting: waiting,
            absent: absentNow,
            live: live,
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: StatTile(
                  'Burda',
                  came,
                  v.count(Status.late) > 0
                      ? '${v.count(Status.late)}\'i geç'
                      : 'Telefondan gelen',
                  tone: StatTone.ok,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: StatTile(
                  'Yolda',
                  waiting,
                  'Makbuzu aldı',
                  tone: StatTone.wait,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: StatTile(
                  'Henüz yok',
                  absentNow,
                  v.count(Status.excused) > 0
                      ? '${v.count(Status.excused)} mazeretli hariç'
                      : 'Listede olup gelmeyen',
                  tone: StatTone.bad,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Cihaza yükle
          BoxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const BIcon('device', color: C.brandD),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        devices.isEmpty
                            ? 'Ders henüz bir cihaza yüklenmedi'
                            : 'Cihaz: ${devices.join(', ')}',
                        style: t(14.5, w: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Derse girmeden önce IT\'den aldığın cihazı aç, yanındayken dersi ona yükle.',
                  style: t(13, c: C.muted),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    BButton(
                      devices.isEmpty ? 'Cihaza yükle' : 'Başka cihaza yükle',
                      icon: 'download',
                      small: true,
                      busy: widget.loading,
                      onPressed: phase(e, widget.now) == Phase.done
                          ? null
                          : widget.onLoad,
                    ),
                    const Spacer(),
                    BButton(
                      'Yoklama listesi',
                      kind: BKind.ghost,
                      small: true,
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) =>
                              EventScreen(eventId: e['id'] as String),
                        ),
                      ),
                    ),
                  ],
                ),
                if (widget.note != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      widget.note!.text,
                      style: t(
                        13,
                        w: FontWeight.w700,
                        c: widget.note!.ok ? C.okInk : C.bad,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          BoxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Canlı akış',
                        style: t(17, w: FontWeight.w800, ls: -.015),
                      ),
                    ),
                    const Chip2('Son gelenler'),
                  ],
                ),
                const SizedBox(height: 10),
                if (feed.isEmpty)
                  Text(
                    'Henüz kimse gelmedi. Öğrenci makbuzu gönderince burada belirir.',
                    style: t(13.5, c: C.muted),
                  ),
                for (final r in feed.take(12))
                  FeedRow(
                    row: r,
                    trailing:
                        r.status == Status.unlisted || _added.contains(r.sid)
                        ? AddPill(
                            added: _added.contains(r.sid),
                            busy: _adding.contains(r.sid),
                            onTap: () => _add(e, r),
                          )
                        : null,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          BoxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Henüz görünmeyen ${unseen.length}',
                  style: t(17, w: FontWeight.w800, ls: -.015, num: true),
                ),
                if (waiting > 0) ...[
                  const SizedBox(height: 10),
                  StripeNote(
                    '$waiting öğrenci makbuzunu aldı, telefonundan henüz göndermedi.',
                  ),
                ],
                const SizedBox(height: 10),
                if (unseen.isEmpty)
                  Text('Listedeki herkes geldi.', style: t(13.5, c: C.muted)),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final r in unseen)
                      Container(
                        padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
                        decoration: BoxDecoration(
                          color: C.soft,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ToneAv(r.name, size: 28),
                            const SizedBox(width: 8),
                            Text(r.name, style: t(13.5, w: FontWeight.w600)),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      );
    },
  );
}
