import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../backend.dart' as backend;
import '../device.dart' show Receipts;
import '../session.dart';
import '../student/data.dart' show watchMyAttendance;
import '../student/notices.dart';
import '../student/notices_screen.dart';
import '../ui/reasons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'checkin.dart';

// Öğrencinin Bugün ekranı (design/index.html 2): açık ders en üstte, Yoklama ver tek dokunuş.
// Dersin cihazı öğretmenin yüklediği cihazdır (today); yüklenmeden yoklama verilmez, yüklenince düğme kendiliğinden
// açılır (oturum Firestore'dan dinlenir). Listede olmayan öğrenci cihazı kurumun cihaz listesinden seçer.

class StudentToday extends StatefulWidget {
  const StudentToday({super.key, this.embedded = false});

  /// Öğretmen ekranının altında (hem öğretmen hem öğrenci olan hesap).
  final bool embedded;
  @override
  State<StudentToday> createState() => _StudentTodayState();
}

/// Bu derste yoklama durumu: Firebase'deki kayıttan ya da telefonda bekleyen makbuzdan.
typedef Taken = ({int at, bool sent, String label});

class _StudentTodayState extends State<StudentToday>
    with WidgetsBindingObserver {
  List<Map<String, dynamic>>? _lessons;
  String? _error;
  // Kendi yoklama kayıtları (oturum → kayıt), Firestore'dan anlık; öğretmen düzeltirse de görünür.
  var _att = <String, Map<String, dynamic>>{};
  StreamSubscription? _attSub;
  // Gönderilmemiş makbuzlar (internet yokken alınmış).
  var _pendingRc = <Map<String, dynamic>>[];
  Timer? _tick;
  StreamSubscription? _watch;
  String? _watching;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    NoticeCenter.instance.ensure();
    _load();
    _attSub = watchMyAttendance().listen((v) {
      if (mounted) setState(() => _att = v);
    }, onError: (_) {});
    _tick = Timer.periodic(
      const Duration(seconds: 60),
      (_) => _load(quiet: true),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tick?.cancel();
    _watch?.cancel();
    _attSub?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _load(quiet: true);
  }

  // Son alınan liste telefonda saklanır: sınıfta internet yoksa da ders ve cihazın ağı görünür, yoklama verilir
  // (makbuz telefonda bekler). Yalnızca bugünün listesi kullanılır.
  String get _cacheKey => 'today.${backend.user?.uid}';
  int? _offlineAt; // liste telefondan geldiyse alındığı an

  String _day(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${d.year}-${d.month}-${d.day}';
  }

  Future<void> _load({bool quiet = false}) async {
    _pendingRc = await Receipts.all();
    try {
      final r = await backend.today();
      final now = DateTime.now().millisecondsSinceEpoch;
      (await SharedPreferences.getInstance()).setString(
        _cacheKey,
        jsonEncode({'at': now, 'attend': r.attend}),
      );
      if (!mounted) return;
      setState(() {
        _lessons = r.attend;
        _error = null;
        _offlineAt = null;
      });
      _follow(_hero);
    } catch (e) {
      if (!mounted) return;
      final cached = (await SharedPreferences.getInstance()).getString(
        _cacheKey,
      );
      final c = cached == null ? null : jsonDecode(cached) as Map;
      final now = DateTime.now().millisecondsSinceEpoch;
      if (c != null && _day(c['at'] as int) == _day(now)) {
        if (!mounted) return;
        setState(() {
          _lessons = (c['attend'] as List)
              .map((x) => Map<String, dynamic>.from(x as Map))
              .toList();
          _offlineAt = c['at'] as int;
          _error = null;
        });
      } else if (!quiet) {
        setState(() => _error = errorText(e));
      }
    }
  }

  /// Açık dersin oturumunu dinler: öğretmen cihaza yükleyince (deviceIds) liste yenilenir, düğme açılır.
  void _follow(Map<String, dynamic>? hero) {
    final id = hero?['id'] as String?;
    if (id == _watching) return;
    _watch?.cancel();
    _watching = id;
    if (id == null) return;
    var first = true;
    _watch = FirebaseFirestore.instance
        .collection('institutions')
        .doc(backend.institution)
        .collection('events')
        .doc(id)
        .snapshots()
        .listen((d) {
          final now = (d.data()?['deviceIds'] as List? ?? const []).join(',');
          final had = ((_hero?['devices'] as List?) ?? const [])
              .map((x) => x['deviceId'])
              .join(',');
          if (!first && now != had) _load(quiet: true);
          first = false;
        }, onError: (_) {});
  }

  int _ms(Object? t) =>
      t is Timestamp ? t.millisecondsSinceEpoch : (t is int ? t : 0);

  /// Kayıt makbuzla geldiyse "alındı"; öğretmen elle Burda/Geç/Mazeretli yaptıysa "öğretmen işaretledi";
  /// Gelmedi ise yok. Kayıt yoksa ama makbuz telefondaysa "telefonda".
  Taken? _takenOf(String eventId) {
    final a = _att[eventId];
    if (a != null) {
      final st = a['status'];
      if (st == 'absent') return null;
      if (a['deviceTime'] != null) {
        return (
          at: _ms(a['deviceTime']),
          sent: true,
          label: st == 'late' ? 'Yoklaman alındı (geç)' : 'Yoklaman alındı',
        );
      }
      if (st == 'present' || st == 'late' || st == 'excused') {
        return (
          at: _ms(a['editedAt']),
          sent: true,
          label: st == 'excused'
              ? 'Mazeretli işaretlendi'
              : 'Öğretmen işaretledi',
        );
      }
    }
    final rc = _pendingRc.where((r) => r['eventId'] == eventId).firstOrNull;
    if (rc != null) {
      return (
        at: rc['deviceTime'] as int,
        sent: false,
        label: 'Makbuzun telefonda',
      );
    }
    return null;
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
    if (devices.isEmpty) return; // öğretmen yükleyene kadar düğme kapalı
    final d = devices.first;
    await _run(
      Target(
        ssid: d['ssid'] as String,
        pass: (d['psk'] as String?) ?? '',
        title: _title(e),
        room: e['roomId'] as String?,
        event: e,
        // Kalabalık sınıfta ikinci cihaz: ilki bulunamaz ya da cevap vermezse sıradaki denenir.
        more: [
          for (final x in devices.skip(1))
            (ssid: x['ssid'] as String, pass: (x['psk'] as String?) ?? ''),
        ],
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
    // Öğretmen de olan öğrenci telefonu eşleştirmeden öğretmen ekranlarına geçer; yoklamadan önce eşleştirir.
    if (!Session.instance.paired && !await _pairFirst()) return;
    if (!mounted) return;
    await showCheckin(context, target);
    // Kayıt Firestore'dan gelir; gönderilemediyse makbuz telefonda bekler.
    final rc = await Receipts.all();
    if (mounted) setState(() => _pendingRc = rc);
  }

  Future<bool> _pairFirst() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Bu telefonu eşleştir'),
        content: const Text(
          'Yoklamayı eşleşmiş telefon verir. Bu telefon öğrenci numarana eşleştirilecek; başka telefonun varsa o kaldırılır.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Vazgeç'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Eşleştir'),
          ),
        ],
      ),
    );
    if (ok != true) return false;
    try {
      await Session.instance.pair();
      return true;
    } catch (e) {
      _toast(errorText(e));
      return false;
    }
  }

  void _toast(String s) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));

  @override
  Widget build(BuildContext context) {
    final s = Session.instance;
    final hero = _hero;
    final others = (_lessons ?? const []).where((e) => e != hero).toList();
    final children = <Widget>[
      if (!widget.embedded)
        Header(
          name: s.name,
          trailing: s.sid == null
              ? null
              : ListenableBuilder(
                  listenable: NoticeCenter.instance,
                  builder: (context, _) => RoundButton(
                    'bell',
                    label: 'Bildirimler',
                    dot: NoticeCenter.instance.unread > 0,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const NoticesScreen()),
                    ),
                  ),
                ),
        ),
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
            final no = await pickNetwork(context);
            if (no != null) await _byNumber(no);
          },
        ),
      if (hero != null)
        _Hero(
          lesson: hero,
          taken: _takenOf(hero['id'] as String),
          onCheckin: () => _checkin(hero),
        ),
      if (_offlineAt != null)
        StripeNote(
          'İnternet yok: liste ${hm(_offlineAt!)} itibarıyla. Yoklama verebilirsin, makbuz telefonda bekler.',
        ),
      if (s.pending > 0)
        StripeNote(
          '${s.pending} makbuz telefonda. İnternet gelince kendiliğinden gönderilir.',
        ),
      if (others.isNotEmpty) ...[
        Text('Bugün', style: t(15, w: FontWeight.w800, ls: -.01)),
        for (final e in others)
          _LessonRow(lesson: e, taken: _takenOf(e['id'] as String)),
      ],
      if (hero != null)
        Center(
          child: TextButton(
            onPressed: () async {
              final no = await pickNetwork(context);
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
  const Header({super.key, required this.name, this.trailing});
  final String name;
  final Widget? trailing;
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
        ?trailing,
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
  final Taken? taken;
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
                    BIcon(
                      taken == null
                          ? 'wave'
                          : (taken!.sent ? 'cloud' : 'cloudoff'),
                      size: 18,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        taken != null
                            ? (taken!.sent
                                  ? 'Kaydın panelde; öğretmen seni listede görüyor'
                                  : 'İnternet gelince kendiliğinden gönderilir')
                            : devices.isEmpty
                            ? 'Öğretmen dersi cihaza yükleyince açılır'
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
                          decoration: BoxDecoration(
                            color: taken!.sent ? C.ok : C.warn,
                            shape: BoxShape.circle,
                          ),
                          child: BIcon(
                            taken!.sent ? 'check' : 'phone',
                            size: 20,
                            stroke: 2.6,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          '${taken!.label} · ${hm(taken!.at)}',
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
                    enabled: open && devices.isNotEmpty,
                    onTap: onCheckin,
                    label: open
                        ? Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: 'burda',
                                  style: script(34, c: C.brandD),
                                ),
                                TextSpan(
                                  text: '!',
                                  style: script(34, c: C.bad),
                                ),
                              ],
                            ),
                            semanticsLabel: 'burda! Yoklama ver',
                          )
                        : Text(
                            '${hm(lesson['openAt'] as int)}\'de açılır',
                            style: t(
                              17,
                              w: FontWeight.w800,
                              c: C.brandD,
                              ls: -.01,
                              num: true,
                            ),
                          ),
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
  final Widget label;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: enabled,
    child: GestureDetector(
      onTap: enabled ? onTap : null,
      child: Opacity(
        opacity: enabled ? 1 : .55,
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
                child: Align(alignment: Alignment.centerLeft, child: label),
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
          'Sınıftaki cihazı seç',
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
  final Taken? taken;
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

/// Listede olmayan öğrenci için cihaz seçimi: kurumun cihazları (network/current, bizim standart burda-###).
/// Seçilen cihazın numarası döner; ağ adı ve şifresi veritabanından gelir, öğrenci bir şey yazmaz.
Future<int?> pickNetwork(BuildContext context) => showModalBottomSheet<int>(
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
          Text('Sınıftaki cihaz', style: t(22, w: FontWeight.w800, ls: -.025)),
          const SizedBox(height: 6),
          Text(
            'Listende olmadığın bir derse girdiysen sınıftaki cihazı seç. Adı cihazın etiketinde yazar.',
            style: t(14, c: C.muted),
          ),
          const SizedBox(height: 14),
          Flexible(
            child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
              stream: FirebaseFirestore.instance
                  .collection('institutions')
                  .doc(backend.institution)
                  .collection('network')
                  .doc('current')
                  .snapshots(),
              builder: (ctx, snap) {
                if (snap.hasError) {
                  return Text(
                    errorText(snap.error!),
                    style: t(14, w: FontWeight.w700, c: C.bad),
                  );
                }
                if (!snap.hasData) {
                  return const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                final aps =
                    ((snap.data!.data()?['aps'] as List?) ?? const [])
                        .cast<Map>()
                        .where(
                          (a) =>
                              a['no'] is num &&
                              RegExp(r'^burda-\d{3}$').hasMatch('${a['ssid']}'),
                        )
                        .toList()
                      ..sort(
                        (a, b) => (a['no'] as num).compareTo(b['no'] as num),
                      );
                if (aps.isEmpty) {
                  return Text(
                    'Kurumda kurulu cihaz yok.',
                    style: t(14, c: C.muted),
                  );
                }
                return ListView.separated(
                  shrinkWrap: true,
                  itemCount: aps.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final a = aps[i];
                    return GestureDetector(
                      onTap: () => Navigator.pop(ctx, (a['no'] as num).toInt()),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(10, 10, 14, 10),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(18),
                          boxShadow: shadow,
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
                              child: Text(
                                '${a['ssid']}',
                                style: t(16, w: FontWeight.w800, num: true),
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
