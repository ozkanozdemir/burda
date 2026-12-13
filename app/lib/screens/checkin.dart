import 'dart:async';

import 'package:flutter/material.dart';

import '../backend.dart' as backend;
import '../device.dart';
import '../session.dart';
import '../student/request.dart';
import '../ui/reasons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

// Yoklama anı (design/index.html 2–6): alt sayfada bağlanma adımları, sonra sonucun kendi ekranı.
// Cihaz makbuzu verir, telefon saklar ve gönderir, backend panele yazar (K17).

/// Bağlanılacak cihaz: oturuma öğretmenin yüklediği cihaz ya da öğrencinin yazdığı numaradaki cihaz.
class Target {
  Target({
    required this.ssid,
    required this.pass,
    required this.title,
    this.room,
    this.event,
    this.more = const [],
  });
  final String ssid;
  final String pass;

  /// Aynı oturuma yüklenmiş öteki cihazlar: ilki bulunamaz ya da cevap vermezse sırayla denenir.
  final List<({String ssid, String pass})> more;
  final String title;
  final String? room;

  /// Dersin oturumu (today); varsa Bağlanamadı ekranında Öğretmene bildir açılır.
  final Map<String, dynamic>? event;
}

enum _Phase { work, done, saved, unlisted, error }

/// Sonuç: ders kimliği ve kaydın saati (Bugün ekranı "Yoklaman alındı" der).
typedef CheckinResult = ({String eventId, int at, bool sent});

Future<CheckinResult?> showCheckin(BuildContext context, Target target) =>
    showModalBottomSheet<CheckinResult>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      barrierColor: const Color(0x730F1729),
      builder: (_) => _CheckinSheet(target),
    );

class _CheckinSheet extends StatefulWidget {
  const _CheckinSheet(this.target);
  final Target target;
  @override
  State<_CheckinSheet> createState() => _CheckinSheetState();
}

class _CheckinSheetState extends State<_CheckinSheet> {
  _Phase _phase = _Phase.work;
  final _ms = <int, int>{}; // biten adım → süresi (ms)
  int _active = 0;
  String? _errTitle;
  String? _errText;
  Map<String, dynamic>? _receipt;
  int _total = 0;
  bool _sent = false;
  bool _already = false;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    setState(() {
      _phase = _Phase.work;
      _ms.clear();
      _active = 0;
    });
    final nets = [
      (ssid: widget.target.ssid, pass: widget.target.pass),
      ...widget.target.more,
    ];
    late ReceiptResult r;
    for (final n in nets) {
      var last = 0;
      if (mounted) {
        setState(() {
          _ms.clear();
          _active = 0;
        });
      }
      r = await getReceipt(
        ssid: n.ssid,
        pass: n.pass,
        eventId: widget.target.event?['id'] as String?,
        onStep: (step, ms) {
          if (!mounted) return;
          final i = switch (step) {
            'ağ' => 0,
            'makbuz' => 1,
            _ => -1,
          };
          if (i < 0) return;
          setState(() {
            _ms[i] = ms - last;
            last = ms;
            _active = i + 1;
          });
        },
      );
      // Cihaz cevap verdiyse (makbuz ya da ret) başka cihaz denenmez; bulunamadı ya da cevapsızsa sıradaki.
      if (r.ok || r.reason != null) break;
    }
    if (!mounted) return;
    if (!r.ok) {
      setState(() {
        _phase = _Phase.error;
        if (r.reason != null) {
          _errTitle = 'Cihaz makbuz vermedi';
          _errText = reasonText(r.reason!);
        } else if (!r.steps.containsKey('ağ')) {
          _errTitle = '${widget.target.ssid} bulunamadı';
          _errText =
              'Cihaz açık ve yakında mı? WiFi açık olmalı ve telefon cihazın ağına katılmaya izin vermeli.';
        } else {
          _errTitle = 'Cihaz cevap vermedi';
          _errText = 'Bağlandı ama makbuz alınamadı. Tekrar dene.';
        }
      });
      return;
    }
    setState(() {
      _ms[2] = 300;
      _active = 3;
      _receipt = r.receipt;
      _total = r.totalMs;
    });
    await Session.instance.refreshPending();
    // Gönder: internet yoksa makbuz telefonda kalır, sonra kendiliğinden gönderilir.
    final s = await backend.submit(r.receipt!);
    if (!s.retry) {
      await Receipts.settle(r.receipt!, status: s.status, reason: s.reason);
    }
    if (!mounted) return;
    await Session.instance.refreshPending();
    if (!mounted) return;
    if (const {'account', 'phone'}.contains(s.reason)) {
      Navigator.pop(context);
      await Session.instance.kicked(s.reason!);
      return;
    }
    setState(() {
      if (s.ok) {
        _sent = true;
        _already = s.status == 'already';
        _phase = s.status == 'unlisted' ? _Phase.unlisted : _Phase.done;
      } else if (s.retry) {
        _phase = _Phase.saved;
      } else {
        _phase = _Phase.error;
        _errTitle = 'Yoklama kaydedilmedi';
        _errText = reasonText(s.reason!);
      }
    });
    if (s.retry) _waitAndSend(r.receipt!);
  }

  // Makbuz telefonda: internet gelince sonucunu (kabul ya da ret) bu ekranda da göster.
  Future<void> _waitAndSend(Map<String, dynamic> rc) async {
    for (final sec in [2, 3, 5, 8, 13]) {
      await Future.delayed(Duration(seconds: sec));
      if (!mounted || _phase != _Phase.saved) return;
      await Session.instance.flush();
      final out = (await Receipts.outcomes())[rc['nonce']];
      if (out == null || !mounted) continue;
      final status = out['status'] as String?;
      setState(() {
        if (status != null) {
          _sent = true;
          _already = status == 'already';
          _phase = status == 'unlisted' ? _Phase.unlisted : _Phase.done;
        } else {
          _phase = _Phase.error;
          _errTitle = 'Yoklama kaydedilmedi';
          _errText = reasonText('${out['reason']}');
        }
      });
      return;
    }
  }

  void _close() => Navigator.pop<CheckinResult>(
    context,
    _receipt == null
        ? null
        : (
            eventId: _receipt!['eventId'] as String,
            at: _receipt!['deviceTime'] as int,
            sent: _sent,
          ),
  );

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.of(context).size.height;
    final tall = _phase == _Phase.done || _phase == _Phase.saved;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeOutBack,
      height: tall ? h - 60 : (_phase == _Phase.work ? 470 : 520),
      margin: const EdgeInsets.all(8),
      padding: const EdgeInsets.fromLTRB(22, 10, 22, 22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(38),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            Container(
              width: 42,
              height: 5,
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                color: C.line2,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: switch (_phase) {
                  _Phase.work => _work(),
                  _Phase.done || _Phase.saved => _done(),
                  _Phase.unlisted => _unlisted(),
                  _Phase.error => _error(),
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _work() {
    final ssid = widget.target.ssid;
    final titles = ['$ssid ağına bağlan', 'Makbuzu al', 'Ağdan ayrıl'];
    return Column(
      key: const ValueKey('work'),
      children: [
        const SizedBox(height: 6),
        const _Radar(),
        Text(
          _active == 0
              ? 'Cihaza bağlanıyor'
              : _active == 1
              ? 'Makbuzun alınıyor'
              : 'Gönderiliyor',
          style: t(22, w: FontWeight.w800, ls: -.025),
        ),
        const SizedBox(height: 6),
        Text(
          'Telefonun birkaç saniyeliğine $ssid ağına geçiyor.',
          textAlign: TextAlign.center,
          style: t(14, c: C.muted),
        ),
        const SizedBox(height: 16),
        for (var i = 0; i < 3; i++) ...[
          _StepRow(
            titles[i],
            state: _ms.containsKey(i) ? 2 : (i == _active ? 1 : 0),
            ms: _ms[i],
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  Widget _done() {
    final at = _receipt == null
        ? DateTime.now()
        : DateTime.fromMillisecondsSinceEpoch(_receipt!['deviceTime'] as int);
    final saved = _phase == _Phase.saved;
    return Column(
      key: const ValueKey('done'),
      children: [
        const SizedBox(height: 28),
        const _Check(),
        const SizedBox(height: 26),
        if (saved)
          Text('Makbuzun alındı', style: t(22, w: FontWeight.w800, ls: -.025))
        else
          Text(
            _already ? 'Zaten burdasın!' : 'Burda!',
            style: script(_already ? 54 : 72),
          ),
        const SizedBox(height: 6),
        Text(widget.target.title, style: t(15, w: FontWeight.w700)),
        Text(
          '${widget.target.room != null ? '${widget.target.room} · ' : ''}${dayMonth(at)}, ${hm(at.millisecondsSinceEpoch)} · ${(_total / 1000).toStringAsFixed(1).replaceAll('.', ',')} sn',
          style: t(13.5, c: C.muted, num: true),
        ),
        const SizedBox(height: 26),
        _Journey(sent: !saved),
        const Spacer(),
        Text(
          saved
              ? 'Derste olduğun kanıtlandı. Uygulamayı kapatabilirsin.'
              : 'Bu derste tekrar bağlanman gerekmiyor.',
          textAlign: TextAlign.center,
          style: t(14, c: C.muted),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: BButton('Tamam', kind: BKind.dark, onPressed: _close),
        ),
      ],
    );
  }

  Widget _unlisted() => Column(
    key: const ValueKey('unlisted'),
    children: [
      const SizedBox(height: 8),
      Container(
        width: 76,
        height: 76,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            colors: [Color(0xFFFDECC4), Color(0xFFF9D98C)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: const Center(child: BIcon('hand', size: 34, color: C.warnInk)),
      ),
      const SizedBox(height: 14),
      Text(
        'Kaydın alındı, listede yoksun',
        textAlign: TextAlign.center,
        style: t(22, w: FontWeight.w800, ls: -.025),
      ),
      const SizedBox(height: 6),
      Text(
        'Bu dersin öğrenci listesinde değilsin. Öğretmenin seni eklerse devamına işlenir.',
        textAlign: TextAlign.center,
        style: t(14, c: C.muted),
      ),
      const SizedBox(height: 16),
      CheckRow(
        'Makbuz alındı, kaydın panelde · ${_receipt == null ? '' : hm(_receipt!['deviceTime'] as int)}',
      ),
      const SizedBox(height: 8),
      CheckRow(widget.target.title, kind: CheckKind.todo, icon: 'book'),
      const SizedBox(height: 8),
      const CheckRow('Öğretmen onayı bekleniyor', kind: CheckKind.wait),
      const Spacer(),
      SizedBox(
        width: double.infinity,
        child: BButton('Tamam', kind: BKind.dark, onPressed: _close),
      ),
    ],
  );

  Widget _error() => Column(
    key: const ValueKey('error'),
    children: [
      const SizedBox(height: 8),
      Container(
        width: 76,
        height: 76,
        decoration: const BoxDecoration(color: C.badS, shape: BoxShape.circle),
        child: const Center(child: BIcon('wifioff', size: 34, color: C.bad)),
      ),
      const SizedBox(height: 14),
      Text(
        _errTitle ?? 'Bağlanamadı',
        textAlign: TextAlign.center,
        style: t(22, w: FontWeight.w800, ls: -.025),
      ),
      const SizedBox(height: 6),
      Text(
        _errText ?? '',
        textAlign: TextAlign.center,
        style: t(14, c: C.muted),
      ),
      const SizedBox(height: 16),
      CheckRow(
        'Cihaz: ${widget.target.ssid}',
        kind: CheckKind.todo,
        icon: 'device',
      ),
      const SizedBox(height: 8),
      const CheckRow('WiFi açık olmalı', kind: CheckKind.todo, icon: 'wifi'),
      const Spacer(),
      SizedBox(
        width: double.infinity,
        child: BButton('Tekrar dene', onPressed: _run),
      ),
      const SizedBox(height: 10),
      SizedBox(
        width: double.infinity,
        child: widget.target.event == null
            ? BButton('Kapat', kind: BKind.ghost, onPressed: _close)
            : BButton(
                'Öğretmene bildir',
                kind: BKind.ghost,
                onPressed: () {
                  final nav = Navigator.of(context);
                  nav.pop();
                  nav.push(
                    MaterialPageRoute(
                      builder: (_) =>
                          RequestScreen(event: widget.target.event!),
                    ),
                  );
                },
              ),
      ),
      if (widget.target.event != null)
        TextButton(
          onPressed: _close,
          child: Text(
            'Kapat',
            style: t(14, w: FontWeight.w700, c: C.muted),
          ),
        ),
    ],
  );
}

/// Cihaz çizimi ve çevresinde genişleyip sönen üç radar halkası.
class _Radar extends StatefulWidget {
  const _Radar();
  @override
  State<_Radar> createState() => _RadarState();
}

class _RadarState extends State<_Radar> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.of(context).disableAnimations;
    return SizedBox(
      width: 124,
      height: 124,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (!still)
            AnimatedBuilder(
              animation: _c,
              builder: (_, _) => Stack(
                alignment: Alignment.center,
                children: [
                  for (var i = 0; i < 3; i++)
                    Builder(
                      builder: (_) {
                        final p = (_c.value + i / 3) % 1;
                        return Opacity(
                          opacity: (1 - p) * .9,
                          child: Container(
                            width: 60 + 64 * p,
                            height: 60 + 64 * p,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: C.brand, width: 2),
                            ),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
          const DeviceArt(size: 80),
        ],
      ),
    );
  }
}

/// Adım satırı: bekleyen boş halka, etkin dönen marka halkası, biten yeşil dolgu ve süre.
class _StepRow extends StatelessWidget {
  const _StepRow(this.title, {required this.state, this.ms});
  final String title;
  final int state; // 0 bekliyor, 1 etkin, 2 bitti
  final int? ms;
  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: const Duration(milliseconds: 300),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
    decoration: BoxDecoration(
      color: state == 1 ? C.brandS : C.soft,
      borderRadius: BorderRadius.circular(18),
    ),
    child: Row(
      children: [
        SizedBox.square(
          dimension: 26,
          child: switch (state) {
            2 => Container(
              decoration: const BoxDecoration(
                color: C.ok,
                shape: BoxShape.circle,
              ),
              child: const BIcon('check', size: 14, stroke: 3),
            ),
            1 => const CircularProgressIndicator(
              strokeWidth: 2.4,
              color: C.brand,
            ),
            _ => Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: C.line2, width: 2),
              ),
            ),
          },
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            title,
            style: t(14.5, w: FontWeight.w600, c: state == 0 ? C.muted : C.ink),
          ),
        ),
        if (ms != null)
          Text(
            '${(ms! / 1000).toStringAsFixed(1).replaceAll('.', ',')} sn',
            style: t(12.5, c: C.muted, num: true),
          ),
      ],
    ),
  );
}

/// "Burda!" tik dairesi: büyüyerek gelir.
class _Check extends StatelessWidget {
  const _Check();
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: .4, end: 1),
    duration: const Duration(milliseconds: 700),
    curve: Curves.easeOutBack,
    builder: (_, v, child) => Transform.scale(
      scale: v,
      child: Opacity(opacity: (v * 1.5 - .5).clamp(0.0, 1.0), child: child),
    ),
    child: Container(
      width: 96,
      height: 96,
      decoration: const BoxDecoration(
        color: C.ok,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(color: C.okS, spreadRadius: 12),
          BoxShadow(
            color: Color(0x590F1729),
            blurRadius: 26,
            spreadRadius: -12,
            offset: Offset(0, 16),
          ),
        ],
      ),
      child: const Center(child: BIcon('check', size: 48, stroke: 3.4)),
    ),
  );
}

/// Kaydın yolculuğu: Cihaz → Telefon → Panel.
class _Journey extends StatelessWidget {
  const _Journey({required this.sent});
  final bool sent;

  Widget _node(String icon, String label, int state) => SizedBox(
    width: 58,
    child: Column(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: state == 2 ? C.ok : Colors.white,
            gradient: state == 1
                ? const LinearGradient(colors: [C.warn, Color(0xFFFBBF24)])
                : null,
            boxShadow: state == 0 ? shadow : null,
          ),
          child: Center(
            child: BIcon(icon, size: 18, color: state == 0 ? C.muted : C.ink),
          ),
        ),
        const SizedBox(height: 6),
        Text(label, style: t(12, w: FontWeight.w700)),
      ],
    ),
  );

  Widget _line(int state) => Expanded(
    child: Container(
      height: 6,
      margin: const EdgeInsets.only(bottom: 20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(3),
        color: state == 2 ? C.ok : C.line2,
        gradient: state == 1
            ? const LinearGradient(colors: [C.warn, Color(0xFFFBBF24)])
            : null,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
    decoration: BoxDecoration(
      color: C.soft,
      borderRadius: BorderRadius.circular(26),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Kaydın nerede',
          style: t(13, w: FontWeight.w700, c: C.muted),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            _node('device', 'Cihaz', 2),
            _line(2),
            _node('phone', 'Telefon', sent ? 2 : 1),
            _line(sent ? 2 : 1),
            _node('cloud', 'Panel', sent ? 2 : 0),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            BIcon(
              sent ? 'check' : 'cloudoff',
              size: 16,
              color: sent ? C.okInk : C.warnInk,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                sent
                    ? 'Kaydın panelde. Öğretmen seni listede görüyor.'
                    : 'İnternet yok. Makbuzun telefonda saklı, internet gelince kendiliğinden gönderilir (48 saat içinde).',
                style: t(13, w: FontWeight.w600, c: C.ink2),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}
