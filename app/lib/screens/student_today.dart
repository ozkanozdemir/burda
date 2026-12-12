import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../backend.dart' as backend;
import '../session.dart';
import '../ui/reasons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'checkin.dart';

// Öğrencinin Bugün ekranı (design/index.html 2): açık ders en üstte, Yoklama ver tek dokunuş.
// Dersin cihazı öğretmenin yüklediği cihazdır (today); listede olmayan öğrenci etiketteki numarayı yazar.

class StudentToday extends StatefulWidget {
  const StudentToday({super.key, this.embedded = false});

  /// Öğretmen ekranının altında (hem öğretmen hem öğrenci olan hesap).
  final bool embedded;
  @override
  State<StudentToday> createState() => _StudentTodayState();
}

class _StudentTodayState extends State<StudentToday>
    with WidgetsBindingObserver {
  List<Map<String, dynamic>>? _lessons;
  String? _error;
  final _taken = <String, int>{};
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    _tick = Timer.periodic(
      const Duration(seconds: 60),
      (_) => _load(quiet: true),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tick?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _load(quiet: true);
  }

  Future<void> _load({bool quiet = false}) async {
    final p = await SharedPreferences.getInstance();
    try {
      final r = await backend.today();
      if (!mounted) return;
      setState(() {
        _lessons = r.attend;
        _error = null;
        for (final l in r.attend) {
          final at = p.getInt('taken.${l['id']}');
          if (at != null) _taken[l['id'] as String] = at;
        }
      });
    } catch (e) {
      if (mounted && !quiet) setState(() => _error = errorText(e));
    }
  }

  Map<String, dynamic>? get _hero {
    final now = DateTime.now().millisecondsSinceEpoch;
    final l = _lessons ?? const [];
    return l
            .where(
              (e) => (e['openAt'] as int) <= now && now < (e['endAt'] as int),
            )
            .firstOrNull ??
        l.where((e) => (e['startAt'] as int) > now).firstOrNull;
  }

  String _title(Map<String, dynamic> e) =>
      (e['title'] as String?)?.split(' · ').first ?? '${e['courseId']}';

  Future<void> _checkin(Map<String, dynamic> e) async {
    final devices = (e['devices'] as List).cast<Map>();
    if (devices.isEmpty) {
      final no = await askDeviceNo(
        context,
        title: 'Öğretmen dersi henüz bir cihaza yüklemedi',
        text:
            'Cihazın numarasını biliyorsan yaz (etikette yazar: burda-007 → 7).',
      );
      if (no == null || !mounted) return;
      return _byNumber(no, title: _title(e), room: e['roomId'] as String?);
    }
    final d = devices.first;
    await _run(
      Target(
        ssid: d['ssid'] as String,
        pass: (d['psk'] as String?) ?? '',
        title: _title(e),
        room: e['roomId'] as String?,
        event: e,
      ),
    );
  }

  Future<void> _byNumber(int no, {String? title, String? room}) async {
    try {
      final r = await backend.today(deviceNo: no);
      final d = r.device;
      if (d == null) {
        _toast(reasonText('device-no'));
        return;
      }
      if (!mounted) return;
      await _run(
        Target(
          ssid: d['ssid'] as String,
          pass: (d['psk'] as String?) ?? '',
          title: title ?? '${d['ssid']}',
          room: room,
        ),
      );
    } catch (e) {
      _toast(errorText(e));
    }
  }

  Future<void> _run(Target target) async {
    final r = await showCheckin(context, target);
    if (r == null || !mounted) return;
    final p = await SharedPreferences.getInstance();
    await p.setInt('taken.${r.eventId}', r.at);
    setState(() => _taken[r.eventId] = r.at);
  }

  void _toast(String s) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));

  @override
  Widget build(BuildContext context) {
    final s = Session.instance;
    final hero = _hero;
    final others = (_lessons ?? const []).where((e) => e != hero).toList();
    final children = <Widget>[
      if (!widget.embedded) Header(name: s.name),
      if (_error != null)
        Text(
          _error!,
          style: t(14, w: FontWeight.w700, c: C.bad),
        ),
      if (_lessons == null && _error == null)
        const Padding(
          padding: EdgeInsets.all(30),
          child: Center(child: CircularProgressIndicator()),
        ),
      if (_lessons != null && hero == null)
        _EmptyHero(
          onNumber: () async {
            final no = await askDeviceNo(
              context,
              title: 'Cihaz numarasıyla yoklama ver',
              text:
                  'Bugün listende ders yoksa (başka bölümden geldiysen) sınıftaki cihazın numarasını yaz.',
            );
            if (no != null) await _byNumber(no);
          },
        ),
      if (hero != null)
        _Hero(
          lesson: hero,
          taken: _taken[hero['id']],
          onCheckin: () => _checkin(hero),
        ),
      if (s.pending > 0)
        StripeNote(
          '${s.pending} makbuz telefonda. İnternet gelince kendiliğinden gönderilir.',
        ),
      if (others.isNotEmpty) ...[
        Text('Bugün', style: t(15, w: FontWeight.w800, ls: -.01)),
        for (final e in others) _LessonRow(lesson: e, taken: _taken[e['id']]),
      ],
      if (hero != null)
        Center(
          child: TextButton(
            onPressed: () async {
              final no = await askDeviceNo(
                context,
                title: 'Cihaz numarasıyla yoklama ver',
                text:
                    'Listede olmadığın bir derse girdiysen sınıftaki cihazın numarasını yaz.',
              );
              if (no != null) await _byNumber(no);
            },
            child: Text(
              'Listede olmadığın bir dersteysen',
              style: t(13.5, w: FontWeight.w700, c: C.brandD),
            ),
          ),
        ),
    ];
    if (widget.embedded) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final c in children)
            Padding(padding: const EdgeInsets.only(bottom: 16), child: c),
        ],
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 120),
        itemCount: children.length,
        separatorBuilder: (_, _) => const SizedBox(height: 16),
        itemBuilder: (_, i) => children[i],
      ),
    );
  }
}

/// Selamlama satırı: avatar, "Günaydın, Elif", tarih.
class Header extends StatelessWidget {
  const Header({super.key, required this.name});
  final String name;
  @override
  Widget build(BuildContext context) {
    final h = DateTime.now().hour;
    final hello = h < 12
        ? 'Günaydın'
        : (h < 18 ? 'İyi günler' : 'İyi akşamlar');
    final first =
        name
            .split(' ')
            .where(
              (w) => !RegExp(
                r'^(dr|doç|prof|öğr)\.?$',
                caseSensitive: false,
              ).hasMatch(w),
            )
            .firstOrNull ??
        '';
    return Row(
      children: [
        Av(name),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                first.isEmpty ? hello : '$hello, $first',
                style: t(17, w: FontWeight.w800, ls: -.01),
              ),
              Text(
                dayLabel(DateTime.now()),
                style: t(13, w: FontWeight.w500, c: C.muted),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Kahraman kart: mavi gradyan, ders, saat, cihaz ve Yoklama ver.
class _Hero extends StatelessWidget {
  const _Hero({
    required this.lesson,
    required this.taken,
    required this.onCheckin,
  });
  final Map<String, dynamic> lesson;
  final int? taken;
  final VoidCallback onCheckin;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final open = (lesson['openAt'] as int) <= now;
    final devices = (lesson['devices'] as List).cast<Map>();
    final title =
        (lesson['title'] as String?)?.split(' · ').first ??
        '${lesson['courseId']}';
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [C.brand, Color(0xFF1E58E8), C.brandD],
        ),
        boxShadow: liftShadow,
      ),
      child: Stack(
        children: [
          Positioned(
            right: -46,
            top: -46,
            child: Container(
              width: 170,
              height: 170,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.white.withValues(alpha: .07),
                  width: 26,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _PillW(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (open)
                            Container(
                              width: 7,
                              height: 7,
                              margin: const EdgeInsets.only(right: 6),
                              decoration: const BoxDecoration(
                                color: Color(0xFF4ADE80),
                                shape: BoxShape.circle,
                              ),
                            ),
                          Text(
                            open ? 'Şimdi' : 'Sırada',
                            style: t(12.5, w: FontWeight.w700, c: Colors.white),
                          ),
                        ],
                      ),
                    ),
                    _PillW(
                      child: Text(
                        '${hm(lesson['startAt'] as int)}–${hm(lesson['endAt'] as int)}',
                        style: t(
                          12.5,
                          w: FontWeight.w700,
                          c: Colors.white,
                          num: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  '$title${lesson['kind'] == 'makeup' ? ' · telafi' : ''}',
                  style: t(
                    25,
                    w: FontWeight.w800,
                    c: Colors.white,
                    ls: -.025,
                    h: 1.1,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${'${lesson['courseId'] ?? ''}'.toUpperCase()} · ${lesson['roomId'] ?? ''}',
                  style: t(14, w: FontWeight.w600, c: Colors.white),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    const BIcon('wave', size: 18, color: Colors.white),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        devices.isEmpty
                            ? 'Öğretmen dersi henüz bir cihaza yüklemedi'
                            : '${devices.map((d) => d['ssid']).join(', ')} bu derste',
                        style: t(13.5, w: FontWeight.w600, c: Colors.white),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (taken != null)
                  Container(
                    height: 58,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0x380F1729),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: const BoxDecoration(
                            color: C.ok,
                            shape: BoxShape.circle,
                          ),
                          child: const BIcon('check', size: 20, stroke: 2.6),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          'Yoklaman alındı · ${hm(taken!)}',
                          style: t(
                            15,
                            w: FontWeight.w700,
                            c: Colors.white,
                            num: true,
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  _Cta(
                    enabled: open,
                    onTap: onCheckin,
                    label: open
                        ? 'Yoklama ver'
                        : '${hm(lesson['openAt'] as int)}\'de açılır',
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PillW extends StatelessWidget {
  const _PillW({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: const Color(0x380F1729),
      borderRadius: BorderRadius.circular(999),
    ),
    child: child,
  );
}

/// Kahraman CTA: beyaz hap, sağda mavi daire içinde ok.
class _Cta extends StatelessWidget {
  const _Cta({required this.enabled, required this.onTap, required this.label});
  final bool enabled;
  final VoidCallback onTap;
  final String label;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: enabled,
    child: GestureDetector(
      onTap: enabled ? onTap : null,
      child: Opacity(
        opacity: enabled ? 1 : .75,
        child: Container(
          height: 58,
          padding: const EdgeInsets.fromLTRB(22, 6, 6, 6),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: t(
                    17,
                    w: FontWeight.w800,
                    c: C.brandD,
                    ls: -.01,
                    num: true,
                  ),
                ),
              ),
              Container(
                width: 46,
                height: 46,
                decoration: const BoxDecoration(
                  color: C.brand,
                  shape: BoxShape.circle,
                ),
                child: const BIcon('arrow', color: Colors.white),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _EmptyHero extends StatelessWidget {
  const _EmptyHero({required this.onNumber});
  final VoidCallback onNumber;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(26),
      boxShadow: shadow,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Bugün dersin yok', style: t(20, w: FontWeight.w800, ls: -.02)),
        const SizedBox(height: 6),
        Text(
          'Listende olduğun derslerin saati gelince burada görünür.',
          style: t(14, c: C.muted),
        ),
        const SizedBox(height: 14),
        BButton(
          'Cihaz numarasıyla yoklama ver',
          kind: BKind.ghost,
          icon: 'device',
          small: true,
          onPressed: onNumber,
        ),
      ],
    ),
  );
}

class _LessonRow extends StatelessWidget {
  const _LessonRow({required this.lesson, this.taken});
  final Map<String, dynamic> lesson;
  final int? taken;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      boxShadow: shadow,
    ),
    child: Row(
      children: [
        Container(
          width: 52,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: C.brandS,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(
            hm(lesson['startAt'] as int),
            style: t(14, w: FontWeight.w800, c: C.brandD, num: true),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                (lesson['title'] as String?)?.split(' · ').first ??
                    '${lesson['courseId']}',
                style: t(14.5, w: FontWeight.w700),
              ),
              Text(
                '${'${lesson['courseId'] ?? ''}'.toUpperCase()} · ${lesson['roomId'] ?? ''}',
                style: t(12.5, w: FontWeight.w500, c: C.muted),
              ),
            ],
          ),
        ),
        if (taken != null) const BIcon('check', color: C.okInk),
      ],
    ),
  );
}

/// Çizgili bilgi şeridi (yolda olan kayıt).
class StripeNote extends StatelessWidget {
  const StripeNote(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(14),
      gradient: const LinearGradient(
        begin: Alignment(-1, -1),
        end: Alignment(-.86, -.86),
        colors: [
          Color(0xFFFDECC4),
          Color(0xFFFDECC4),
          Color(0xFFF9D98C),
          Color(0xFFF9D98C),
        ],
        stops: [0, .5, .5, 1],
        tileMode: TileMode.repeated,
      ),
    ),
    child: Row(
      children: [
        const BIcon('phone', size: 16),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text, style: t(13, w: FontWeight.w700)),
        ),
      ],
    ),
  );
}

/// Cihaz numarası sorar (etiket: burda-007 → 7).
Future<int?> askDeviceNo(
  BuildContext context, {
  required String title,
  required String text,
  int? initial,
}) async {
  final c = TextEditingController(text: initial?.toString() ?? '');
  final no = await showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(38)),
    ),
    builder: (ctx) {
      void done() => Navigator.pop(ctx, int.tryParse(c.text.trim()));
      return Padding(
        padding: EdgeInsets.fromLTRB(
          22,
          18,
          22,
          22 + MediaQuery.of(ctx).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: t(22, w: FontWeight.w800, ls: -.025)),
            const SizedBox(height: 6),
            Text(text, style: t(14, c: C.muted)),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 16, right: 8),
                  child: Text(
                    'burda-',
                    style: t(26, w: FontWeight.w800, c: C.muted),
                  ),
                ),
                Expanded(
                  child: AppField(
                    label: 'Cihaz numarası',
                    controller: c,
                    big: true,
                    keyboard: TextInputType.number,
                    onSubmitted: (_) => done(),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: BButton('Devam', trailing: 'arrow', onPressed: done),
            ),
          ],
        ),
      );
    },
  );
  return no != null && no >= 1 && no <= 999 ? no : null;
}
