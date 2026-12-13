import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../backend.dart' show institution;
import '../session.dart';
import '../student/data.dart' show requestReasons;
import '../ui/reasons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'data.dart';
import 'parts.dart';

// Yoklama listesi (panelin oturum sayfası): özet, sayılı süzgeç, bütün liste, elle düzeltme, Derse ekle.
// Kayıt silinmez; her düzeltme kim, ne zaman ve neden bilgisiyle saklanır (PROJE.md §4.1).

class EventScreen extends StatefulWidget {
  const EventScreen({super.key, required this.eventId});
  final String eventId;
  @override
  State<EventScreen> createState() => _EventScreenState();
}

class _EventScreenState extends State<EventScreen> {
  late final Stream<EventView?> _view = watchEventView(widget.eventId);
  Status? _filter; // null: Tümü
  int? _editWindowDays;
  bool _windowLoaded = false;
  final _adding = <String>{};

  static const _order = {
    Status.unlisted: 0,
    Status.absent: 1,
    Status.late: 2,
    Status.excused: 3,
    Status.present: 4,
  };

  @override
  void initState() {
    super.initState();
    FirebaseFirestore.instance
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

  /// Düzeltme süresi: öğretmen bitişten sonra editWindowDays gün; bölüm ve kurum yöneticisi her zaman.
  bool _canEdit(Doc e) {
    if (e['status'] == 'cancelled') return false;
    final s = Session.instance;
    if (s.claims['admin'] == true ||
        s.roles.contains('inst_admin') ||
        s.roles.contains('dept_admin')) {
      return true;
    }
    if (!_windowLoaded) return false;
    final days = _editWindowDays;
    return days == null ||
        DateTime.now().millisecondsSinceEpoch <
            ms(e['endAt']) + days * 86400000;
  }

  String _source(EventRow r) {
    final a = r.att;
    if (a == null) return '—';
    if (a['editedBy'] != null && a['reason'] != null) {
      return 'Elle · ${'${a['reason']}'.toLowerCase()}';
    }
    if (a['source'] == 'manual') return 'Elle';
    return '${a['deviceId'] ?? 'uygulama'}';
  }

  Future<void> _add(Doc e, EventRow r) async {
    setState(() => _adding.add(r.sid));
    try {
      await addToCourse(e, r.att!);
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Derse eklenemedi: ${errorText(err)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _adding.remove(r.sid));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: AppScreen(
      plain: true,
      padding: EdgeInsets.zero,
      child: StreamBuilder<EventView?>(
        stream: _view,
        builder: (context, snap) {
          final v = snap.data;
          if (snap.hasError) {
            return Center(
              child: Text(errorText(snap.error!), style: t(14, c: C.bad)),
            );
          }
          if (v == null) {
            return const Center(child: CircularProgressIndicator());
          }
          final e = v.event;
          final can = _canEdit(e);
          final base = v.roster - v.count(Status.excused);
          final rate = base > 0 ? '%${(v.came / base * 100).round()}' : '—';
          final rows =
              v.rows
                  .where((r) => _filter == null || r.status == _filter)
                  .toList()
                ..sort((a, b) {
                  final o = (_order[a.status] ?? 9) - (_order[b.status] ?? 9);
                  return o != 0 ? o : a.name.compareTo(b.name);
                });
          final p = phase(e);
          final state = switch (p) {
            Phase.live => 'yoklama açık',
            Phase.soon => 'henüz açılmadı',
            Phase.done => 'yoklama kapandı',
            Phase.cancelled => 'iptal edildi',
          };
          final start = DateTime.fromMillisecondsSinceEpoch(ms(e['startAt']));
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
                ],
              ),
              const SizedBox(height: 14),
              Text(
                '${e['title'] ?? e['courseId']}'.split(' · ').first +
                    (e['kind'] == 'makeup' ? ' · telafi' : ''),
                style: t(24, w: FontWeight.w800, ls: -.03, h: 1.1),
              ),
              const SizedBox(height: 4),
              Text(
                '${'${e['courseId'] ?? ''}'.toUpperCase()} · ${dayLabel(start)} ${hm(ms(e['startAt']))}–${hm(ms(e['endAt']))} · ${e['roomId'] ?? ''} · $state',
                style: t(13.5, w: FontWeight.w600, c: C.muted, num: true),
              ),
              const SizedBox(height: 16),
              BoxCard(
                child: Row(
                  children: [
                    _sum('${v.came} / ${v.roster}', 'Geldi'),
                    _sum(rate, 'Devam'),
                    _sum('${v.manual}', 'Elle işlenen'),
                  ],
                ),
              ),
              if (v.requests.isNotEmpty) ...[
                const SizedBox(height: 14),
                RequestsCard(view: v, canEdit: can),
              ],
              const SizedBox(height: 14),
              SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    _seg(null, 'Tümü', v.rows.length),
                    for (final s in const [
                      Status.unlisted,
                      Status.absent,
                      Status.excused,
                      Status.late,
                      Status.present,
                    ])
                      _seg(s, statusLabel[s]!, v.count(s)),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              BoxCard(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Column(
                  children: [
                    if (rows.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          'Bu süzgeçte öğrenci yok.',
                          style: t(14, c: C.muted),
                        ),
                      ),
                    for (final (i, r) in rows.indexed) ...[
                      if (i > 0)
                        const Divider(height: 1, color: C.line, indent: 56),
                      InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: can && r.status != Status.unlisted
                            ? () => showCorrectSheet(context, v, r)
                            : null,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              ToneAv(r.name, size: 36),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      r.name,
                                      style: t(14.5, w: FontWeight.w700),
                                    ),
                                    Text(
                                      '${maskNo(r.no)} · ${r.at == null ? '' : '${hm(r.at!)} · '}${_source(r)}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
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
                              const SizedBox(width: 8),
                              if (r.status == Status.unlisted && can)
                                AddPill(
                                  added: false,
                                  busy: _adding.contains(r.sid),
                                  onTap: () => _add(e, r),
                                )
                              else
                                StatusChip(r.status),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const BIcon('shield', size: 18, color: C.muted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      can
                          ? 'Düzeltmek için öğrenciye dokun. Kayıt silinmez; her düzeltme kim, ne zaman ve neden bilgisiyle saklanır.'
                          : 'Düzeltme süresi doldu; bölüm yöneticisi düzeltebilir.',
                      style: t(13, c: C.muted),
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    ),
  );

  Widget _sum(String value, String label) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value, style: t(24, w: FontWeight.w800, ls: -.03, num: true)),
        Text(
          label,
          style: t(12.5, w: FontWeight.w600, c: C.muted),
        ),
      ],
    ),
  );

  Widget _seg(Status? s, String label, int n) {
    final on = _filter == s;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: GestureDetector(
        onTap: () => setState(() => _filter = s),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? C.ink : Colors.white,
            borderRadius: BorderRadius.circular(999),
            boxShadow: on ? null : shadow,
          ),
          child: Text(
            '$label $n',
            style: t(
              14,
              w: FontWeight.w700,
              c: on ? Colors.white : C.muted,
              num: true,
            ),
          ),
        ),
      ),
    );
  }
}

/// Düzeltme kutusunu açar. Öğrencinin açık "Öğretmene bildir" isteği varsa kutuda görünür; kayıt Gelmedi dışında bir
/// duruma düzeltilince istek "Düzeltildi" olarak kapanır. [fromRequest]: kutu istekteki seçeneğe göre doldurulur.
Future<void> showCorrectSheet(
  BuildContext context,
  EventView v,
  EventRow r, {
  bool fromRequest = false,
}) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(38)),
    ),
    builder: (_) => _CorrectSheet(
      view: v,
      row: r,
      request: v.openRequestOf(r.sid),
      fromRequest: fromRequest,
    ),
  );
  if (saved == true && context.mounted) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('${r.name}: kaydedildi')));
  }
}

String requestLabel(Object? reason) => requestReasons
    .firstWhere((x) => x.$1 == reason, orElse: () => ('', '$reason', ''))
    .$2;

/// İstekteki seçeneğe göre düzeltme kutusunun ilk değerleri: yeni durum (null: varsayılan) ve gerekçe.
const _fromRequest = {
  'cannot-connect': ('present', 'Cihaz sorunu'),
  'excuse': ('excused', 'Belgeli mazeret'),
  'wrong-record': (null, 'Diğer'),
};

/// Öğretmene bildir (DESIGN.md): öğrencilerin uygulamadan gönderdiği istekler, yoklama listesinin üstünde.
/// Düzelt öğrenciyi düzeltme kutusuna gerekçesiyle getirir, Kapat isteği kapatır. [onlyOpen]: kapananlar gösterilmez.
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
  final _closing = <String>{};

  Future<void> _close(RequestRow q) async {
    setState(() => _closing.add(q.sid));
    try {
      await closeRequest(widget.view.event['id'] as String, q.sid);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Kapatılamadı: ${errorText(e)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _closing.remove(q.sid));
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.view;
    final list = v.requestRows
        .where((q) => q.open || !widget.onlyOpen)
        .toList();
    return BoxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Öğretmene bildir · ${v.openRequests} açık istek',
            style: t(17, w: FontWeight.w800, ls: -.015, num: true),
          ),
          const SizedBox(height: 2),
          Text(
            'Öğrenciler uygulamadan gönderdi',
            style: t(12.5, w: FontWeight.w600, c: C.muted),
          ),
          const SizedBox(height: 8),
          for (final (i, q) in list.indexed) ...[
            if (i > 0) const Divider(height: 1, color: C.line, indent: 46),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  ToneAv(q.name, size: 36),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(q.name, style: t(14.5, w: FontWeight.w800)),
                        Text(
                          [
                            requestLabel(q.req['reason']),
                            if ('${q.req['note'] ?? ''}'.isNotEmpty)
                              '“${q.req['note']}”',
                            if (q.at != null) hm(q.at!),
                          ].join(' · '),
                          style: t(
                            13,
                            w: FontWeight.w600,
                            c: q.open ? C.ink2 : C.muted,
                            num: true,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  if (!q.open)
                    Chip2(
                      q.req['status'] == 'fixed' ? 'Düzeltildi' : 'Kapatıldı',
                    )
                  else if (widget.canEdit) ...[
                    if (q.row != null && q.row!.status != Status.unlisted)
                      _LinkButton(
                        'Düzelt',
                        onTap: () => showCorrectSheet(
                          context,
                          v,
                          q.row!,
                          fromRequest: true,
                        ),
                      ),
                    _LinkButton(
                      'Kapat',
                      onTap: _closing.contains(q.sid) ? null : () => _close(q),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Satır içi metin düğmesi (panelin .lbtn'i): 32px, mavi yazı, basınca açık mavi zemin.
class _LinkButton extends StatelessWidget {
  const _LinkButton(this.label, {this.onTap});
  final String label;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(999),
    highlightColor: C.brandS,
    child: Container(
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      alignment: Alignment.center,
      child: Text(
        label,
        style: t(13, w: FontWeight.w700, c: onTap == null ? C.muted : C.brandD),
      ),
    ),
  );
}

/// Düzeltme: şu anki durum, durum seçici (2×2), gerekçe, not.
class _CorrectSheet extends StatefulWidget {
  const _CorrectSheet({
    required this.view,
    required this.row,
    this.request,
    this.fromRequest = false,
  });
  final EventView view;
  final EventRow row;
  final Doc? request;
  final bool fromRequest;
  @override
  State<_CorrectSheet> createState() => _CorrectSheetState();
}

class _CorrectSheetState extends State<_CorrectSheet> {
  late final _preset = widget.fromRequest
      ? _fromRequest[widget.request?['reason']]
      : null;
  late String _to =
      _preset?.$1 ?? (widget.row.status == Status.present ? 'late' : 'present');
  late String _reason =
      _preset?.$2 ??
      (correctionReasons.contains(widget.row.att?['reason'])
          ? widget.row.att!['reason'] as String
          : correctionReasons.first);
  final _note = TextEditingController();
  bool _saving = false;
  String? _error;

  static const _choices = [
    ('present', 'Burda'),
    ('late', 'Geç'),
    ('excused', 'Mazeretli'),
    ('absent', 'Gelmedi'),
  ];

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final r = widget.row;
      await correct(
        widget.view.event,
        r.sid,
        r.att,
        to: _to,
        from: r.status?.name,
        reason: _reason,
        note: _note.text,
        no: r.no,
        name: r.name,
        fixRequest: widget.request != null && _to != 'absent',
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.row;
    final same = r.status?.name == _to;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        22,
        18,
        22,
        22 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ToneAv(r.name, size: 44),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(r.name, style: t(17, w: FontWeight.w800)),
                    Text(maskNo(r.no), style: t(13, c: C.muted, num: true)),
                  ],
                ),
              ),
              StatusChip(r.status),
            ],
          ),
          if (widget.request case final q?) ...[
            const SizedBox(height: 14),
            AppNote(
              'Öğrenci bildirdi: ${requestLabel(q['reason'])}'
              '${'${q['note'] ?? ''}'.isEmpty ? '' : ' · “${q['note']}”'}. '
              'Gelmedi dışında bir duruma düzeltince istek kapanır.',
              icon: 'hand',
            ),
          ],
          const SizedBox(height: 18),
          Text('Yeni durum', style: t(13.5, w: FontWeight.w800)),
          const SizedBox(height: 8),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 3.6,
            children: [
              for (final (v, label) in _choices)
                GestureDetector(
                  onTap: () => setState(() => _to = v),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _to == v ? C.ink : C.soft,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: _to == v ? C.ink : C.line,
                        width: 1.5,
                      ),
                    ),
                    child: Text(
                      label,
                      style: t(
                        14.5,
                        w: FontWeight.w700,
                        c: _to == v ? Colors.white : C.ink,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Text('Gerekçe', style: t(13.5, w: FontWeight.w800)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final g in correctionReasons)
                GestureDetector(
                  onTap: () => setState(() => _reason = g),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: _reason == g ? C.brandS : C.soft,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: _reason == g ? C.brand : Colors.transparent,
                        width: 1.5,
                      ),
                    ),
                    child: Text(
                      g,
                      style: t(
                        13,
                        w: FontWeight.w700,
                        c: _reason == g ? C.brandD : C.ink2,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          AppField(label: 'Not (isteğe bağlı)', controller: _note),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                _error!,
                style: t(13.5, w: FontWeight.w700, c: C.bad),
              ),
            ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: BButton(
                  'Vazgeç',
                  kind: BKind.ghost,
                  onPressed: () => Navigator.pop(context),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: BButton(
                  same ? 'Değişiklik yok' : 'Kaydet',
                  busy: _saving,
                  onPressed: same ? null : _save,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
