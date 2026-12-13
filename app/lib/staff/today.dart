import 'dart:async';

import 'package:flutter/material.dart';

import '../backend.dart' as backend;
import '../device.dart';
import '../screens/student_today.dart' show Header, StripeNote, StudentToday;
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

  /// Cihaza yükle: listeden cihaz (veritabanındaki burda-### cihazları), taze bilet (cihaz oturuma eklenir),
  /// cihazın ağında POST /api/event. Ağ adı ve şifre veritabanından gelir; öğretmen bir şey yazmaz.
  Future<void> _load(Doc e) async {
    final id = e['id'] as String;
    final no = await pickDevice(
      context,
      loaded: (e['deviceIds'] as List? ?? const []).cast<String>(),
      last: _lastNo,
    );
    if (no == null || !mounted) return;
    _lastNo = no;
    setState(() => _loading = id);
    ({bool ok, String text}) out;
    try {
      Map<String, dynamic> t;
      try {
        t = await backend.deviceTicket(id, no);
      } on backend.CallError catch (err) {
        // Cihaz bitmemiş başka bir dersi tutuyor: öğretmen onaylarsa yerine geçer.
        if (err.reason != 'busy' || !mounted) rethrow;
        if (!await _confirmReplace(err.details)) {
          if (mounted) setState(() => _loading = null);
          return;
        }
        t = await backend.deviceTicket(id, no, force: true);
      }
      final d = Map<String, dynamic>.from(t['device'] as Map);
      final name =
          (d['ssid'] as String?) ?? 'burda-${no.toString().padLeft(3, '0')}';
      final r = await loadEvent(
        ssid: name,
        pass: (d['psk'] as String?) ?? '',
        ticket: Map<String, dynamic>.from(t['ticket'] as Map),
      );
      if (!r.ok) {
        out = (
          ok: false,
          text: '$name: ${r.reason != null ? reasonText(r.reason!) : r.error}',
        );
      } else if (r.device?['proof'] is! String) {
        out = (
          ok: false,
          text: '$name onay vermedi; cihazın yazılımı eski olabilir.',
        );
      } else {
        // Cihaz kabul etti. Onay backend'e verilince cihaz oturuma eklenir ve öğrencinin düğmesi açılır.
        // Telefon cihazın ağından birkaç saniyede döner; olmazsa onay telefonda bekler, internet gelince gider.
        if (mounted) {
          setState(
            () => _loadNote[id] = (
              ok: true,
              text: '$name cihazına yüklendi. Kaydediliyor…',
            ),
          );
        }
        final load = {
          'eventId': id,
          'deviceId': r.device!['deviceId'],
          'issuedAt': r.device!['issuedAt'],
          'proof': r.device!['proof'],
        };
        // Önce telefona yazılır: uygulama kapanırsa da onay kaybolmaz, internet gelince gider.
        await Session.instance.rememberLoad(load);
        var saved = false;
        for (final sec in [1, 2, 3, 5, 8]) {
          await Future.delayed(Duration(seconds: sec));
          saved = await Session.instance.confirmLoad(load);
          if (saved) break;
        }
        out = saved
            ? (
                ok: true,
                text:
                    '$name cihazına yüklendi ve kaydedildi. Ders saati gelince öğrenciler bağlanabilir.',
              )
            : (
                ok: true,
                text:
                    '$name cihazına yüklendi. İnternet gelince kaydedilecek; öğrenciler o zaman bağlanabilir.',
              );
      }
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

  /// Cihazdaki öteki dersin yerine bu ders yüklensin mi? details: deviceTicket'ın busy cevabı.
  Future<bool> _confirmReplace(Map<String, dynamic> o) async {
    final title = '${o['title'] ?? o['eventId'] ?? 'başka bir ders'}'
        .split(' · ')
        .first;
    final start = o['startAt'] is int ? hm(o['startAt'] as int) : '';
    final end = o['endAt'] is int ? hm(o['endAt'] as int) : '';
    final open = o['open'] == true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Cihazda başka ders var'),
        content: Text(
          open
              ? 'Bu cihazda $title dersi sürüyor ($start–$end). Bu dersi yüklersen o dersin öğrencileri bu cihazdan artık yoklama veremez.'
              : 'Bu cihaza $title dersi ($start–$end) yüklenmiş. Bu dersi yüklersen o dersin öğretmeni cihazı yeniden yüklemeli.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Vazgeç'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Yine de yükle'),
          ),
        ],
      ),
    );
    return ok == true;
  }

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
          if (v.openRequests > 0) ...[
            const SizedBox(height: 10),
            RequestsCard(
              view: v,
              canEdit: e['status'] != 'cancelled',
              onlyOpen: true,
            ),
          ],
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

/// Cihaz seçimi: kurumun cihazları listelenir (burda-###); öğretmen yanındaki cihaza dokunur.
Future<int?> pickDevice(
  BuildContext context, {
  List<String> loaded = const [],
  int? last,
}) => showModalBottomSheet<int>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.white,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(38)),
  ),
  builder: (ctx) => ConstrainedBox(
    constraints: BoxConstraints(
      maxHeight: MediaQuery.of(ctx).size.height * .75,
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(22, 10, 22, 22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 42,
              height: 5,
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(
                color: C.line2,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
          Text('Hangi cihaz?', style: t(22, w: FontWeight.w800, ls: -.025)),
          const SizedBox(height: 6),
          Text(
            'IT\'den aldığın cihazı aç ve yanında dur. Etiketindeki adı listeden seç.',
            style: t(14, c: C.muted),
          ),
          const SizedBox(height: 14),
          Flexible(
            child: StreamBuilder<List<Doc>>(
              stream: watchDevices(),
              builder: (ctx, snap) {
                if (snap.hasError) {
                  return Text(
                    errorText(snap.error!),
                    style: t(14, w: FontWeight.w700, c: C.bad),
                  );
                }
                final list = snap.data;
                if (list == null) {
                  return const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                if (list.isEmpty) {
                  return Text(
                    'Kurumda kurulu cihaz yok. Cihazları IT, panelin Cihazlar sayfasından kurar.',
                    style: t(14, c: C.muted),
                  );
                }
                return ListView.separated(
                  shrinkWrap: true,
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final d = list[i];
                    final no = (d['no'] as num).toInt();
                    final here = loaded.contains(d['id']);
                    return GestureDetector(
                      onTap: () => Navigator.pop(ctx, no),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(10, 10, 14, 10),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(18),
                          boxShadow: shadow,
                          border: Border.all(
                            color: no == last ? C.brand : Colors.transparent,
                            width: 2,
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 46,
                              height: 46,
                              decoration: BoxDecoration(
                                color: C.brandS,
                                borderRadius: BorderRadius.circular(15),
                              ),
                              child: const Center(child: DeviceArt(size: 34)),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${d['ssid']}',
                                    style: t(16, w: FontWeight.w800, num: true),
                                  ),
                                  Text(
                                    here
                                        ? 'Bu derse yüklü'
                                        : '${no.toString().padLeft(3, '0')} numaralı cihaz',
                                    style: t(
                                      12.5,
                                      w: FontWeight.w600,
                                      c: here ? C.okInk : C.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const BIcon('chev', color: C.muted),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    ),
  ),
);
