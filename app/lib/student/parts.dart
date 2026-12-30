import 'dart:async';

import 'package:flutter/material.dart';

import '../device.dart' show Receipts;
import '../session.dart';
import '../staff/data.dart' show Doc, Status, ms, statusLabel;
import '../ui/reasons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'data.dart';
import 'notices.dart';
import 'tally.dart';

// Öğrencinin ders, devam ve bildirim ekranlarının ortak parçaları.

/// Öğrencinin verisini dinleyen gövde. Tek kaynak NoticeCenter'dır; ekranlar ayrıca abone olmaz. Oturum açılınca,
/// bitince ve gün dönünce ağ beklemeden yeniden çizer ("Bugün 14:45" ertesi güne kalmasın).
class MyDataBuilder extends StatefulWidget {
  const MyDataBuilder({super.key, required this.builder});

  final Widget Function(BuildContext context, MyData? data, OnWay onWay)
  builder;
  @override
  State<MyDataBuilder> createState() => _MyDataBuilderState();
}

class _MyDataBuilderState extends State<MyDataBuilder>
    with WidgetsBindingObserver {
  final _center = NoticeCenter.instance;
  List<Map> _pending = const [];
  List<Map> _sent = const [];
  Timer? _edge;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _center
      ..ensure()
      ..addListener(_changed);
    Session.instance.addListener(_receipts);
    _receipts();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _center.removeListener(_changed);
    Session.instance.removeListener(_receipts);
    _edge?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _changed();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _receipts() async {
    final pending = await Receipts.all();
    final sent = await Receipts.sent();
    if (!mounted) return;
    setState(() {
      _pending = pending;
      _sent = sent;
    });
  }

  OnWay get _onWay {
    Doc? att(Map r) => _center.data?.attendance[r['eventId']];
    return {
      for (final r in _sent)
        if (awaits(r, att(r))) r['eventId']: true,
      for (final r in _pending)
        if (!settled(att(r))) r['eventId']: false,
    };
  }

  void _arm() {
    final n = DateTime.now();
    final now = n.millisecondsSinceEpoch;
    var next = DateTime(n.year, n.month, n.day + 1).millisecondsSinceEpoch;
    for (final e in _center.data?.events ?? const []) {
      final open =
          startOf(e) - ((e['openBeforeMin'] as num?) ?? 10).toInt() * 60000;
      for (final x in [open, ms(e['endAt'])]) {
        if (x > now && x < next) next = x;
      }
    }
    _edge?.cancel();
    _edge = Timer(Duration(milliseconds: next - now + 40), _changed);
  }

  @override
  Widget build(BuildContext context) {
    _arm();
    return widget.builder(context, _center.data, _onWay);
  }
}

/// Veri gelene kadar [skeleton], gelmezse "Tekrar dene", gelince [body]. Veri gelmişken hata ekranı boşaltmaz.
List<Widget> dataStates(
  MyData? d, {
  required String title,
  required List<Widget> skeleton,
  required List<Widget> Function(MyData d) body,
}) {
  if (d != null) return body(d);
  final e = NoticeCenter.instance.error;
  if (e == null) return skeleton;
  return [
    StateCard.error(
      errorText(e),
      title: title,
      onRetry: NoticeCenter.instance.retry,
    ),
  ];
}

/// Kalan devamsızlık hakkı. Son hakta ve sonrasında kırmızı.
class QuotaChip extends StatelessWidget {
  const QuotaChip(this.q, {super.key});
  final Quota q;
  @override
  Widget build(BuildContext context) {
    final risk = q.left <= 1;
    return Chip2(
      switch (q.left) {
        < 0 => 'Sınırı aştın',
        0 => 'Hakkın bitti',
        _ => '${q.left} hak kaldı',
      },
      bg: risk ? C.badS : C.soft,
      fg: risk ? C.bad : C.ink2,
    );
  }
}

/// Bir oturumun işareti; renk ve biçim birlikte konuşur: Burda dolu, Geç dolu ve noktalı, Gelmedi boş çerçeve,
/// Mazeretli ince çizgi. [dark]: koyu kartın içinde.
class StatusMark extends StatelessWidget {
  const StatusMark(
    this.status, {
    super.key,
    this.height = 12,
    this.dark = false,
  });
  final Status status;
  final double height;
  final bool dark;
  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      Status.present => dark ? C.ok : C.okFill,
      Status.late => dark ? C.warn : C.warnFill,
      Status.absent => dark ? C.darkBad : C.bad,
      _ => dark ? C.darkMuted : C.ctl,
    };
    final r = BorderRadius.circular(height * .3);
    if (status == Status.excused) {
      return SizedBox(
        height: height,
        child: Center(
          child: Container(
            height: 3,
            decoration: BoxDecoration(color: color, borderRadius: r),
          ),
        ),
      );
    }
    final hollow = status == Status.absent;
    return Container(
      height: height,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: hollow ? null : color,
        border: hollow ? Border.all(color: color, width: 2) : null,
        borderRadius: r,
      ),
      child: status != Status.late || height < 8
          ? null
          : Container(
              width: height * .36,
              height: height * .36,
              decoration: const BoxDecoration(
                color: C.ink,
                shape: BoxShape.circle,
              ),
            ),
    );
  }
}

/// İşaretlerin anahtarı ve sayıları: "Burda 19", "Geç 2". Sıfır olan yazılmaz.
class TallyLegend extends StatelessWidget {
  const TallyLegend(this.tally, {super.key, this.dark = false});
  final Tally tally;
  final bool dark;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 16,
    runSpacing: 6,
    children: [
      for (final MapEntry(key: s, value: n) in tally.counts.entries)
        if (n > 0)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(width: 12, child: StatusMark(s, dark: dark)),
              const SizedBox(width: 7),
              Text(
                '${statusLabel[s]} ',
                style: T.meta.on(dark ? C.darkMuted : C.muted),
              ),
              Text(
                '$n',
                style: T.meta.copyWith(
                  color: dark ? Colors.white : C.ink,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
    ],
  );
}

/// Dersin devam çubuğu: gelinen, geç kalınan ve kaçırılan dersler payları kadar yer tutar.
class TallyBar extends StatelessWidget {
  const TallyBar(this.tally, {super.key});
  final Tally tally;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final (i, s) in const [
        Status.present,
        Status.late,
        Status.absent,
      ].where((s) => tally.of(s) > 0).indexed) ...[
        if (i > 0) const SizedBox(width: 3),
        Expanded(flex: tally.of(s), child: StatusMark(s, height: 7)),
      ],
    ],
  );
}
