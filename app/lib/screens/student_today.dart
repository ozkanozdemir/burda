import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../backend.dart' as backend;
import '../device.dart' show Receipts;
import '../session.dart';
import '../staff/data.dart' show Doc, Status, classify, ms;
import '../staff/data.dart' as staff show taken;
import '../staff/parts.dart' show StatusChip, lessonCode;
import '../student/courses.dart' show MyCourseScreen;
import '../student/data.dart';
import '../student/notices.dart';
import '../student/notices_screen.dart';
import '../student/request.dart';
import '../student/tally.dart';
import '../ui/reasons.dart';
import '../ui/sheet.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'checkin.dart';

// Öğrencinin Bugün ekranı (DESIGN.md "Kahraman kart"): açık ders en üstte, "burda!" tek dokunuş.
//
// Dersler Firestore'un telefondaki kopyasından çizilir (NoticeCenter.data): ekran sunucuyu beklemeden dolar, öğretmen
// dersi cihaza yükleyince düğme kendiliğinden açılır, internetsiz sınıfta da ders görünür. O kopya henüz yoksa
// `today` çağrısının cevabı ya da telefonda saklanan bugünkü listesi kullanılır. Cihazın ağ adı ve şifresi
// network/current'tan gelir. Öğretmen dersi cihaza yüklemeden yoklama verilmez.

class StudentToday extends StatefulWidget {
  const StudentToday({super.key, this.embedded = false});

  /// Öğretmen ekranının içinde (hem öğretmen hem öğrenci olan hesap): başlık ve kaydırma dışarıdadır.
  final bool embedded;
  @override
  State<StudentToday> createState() => _StudentTodayState();
}

typedef _Dev = ({String ssid, String psk});

/// Bugünün bir dersi; kaynağı Firestore ya da `today` olabilir. Zamanlar ms.
class _Lesson {
  _Lesson({
    required this.id,
    required this.name,
    required this.code,
    required this.room,
    required this.start,
    required this.end,
    required this.open,
    required this.late,
    required this.devices,
    required this.makeup,
    required this.cancelled,
    required this.event,
    required this.att,
    required this.receipt,
    required this.sent,
  });
  final String id;
  final String name;
  final String code;
  final String room;
  final int start;
  final int end;
  final int open;

  /// Bundan sonra gelen geç sayılır. Bilinmiyorsa null (yalnızca `today` cevabı varken).
  final int? late;
  final List<_Dev> devices;
  final bool makeup;
  final bool cancelled;

  /// Oturum: Öğretmene bildir ve sınıflama için.
  final Doc event;
  final Doc? att;

  /// Kaydı henüz gelmemiş makbuzun anı.
  final int? receipt;

  /// O makbuzu sunucu aldı; değilse telefonda bekliyor.
  final bool sent;

  String get meta => [code, room].where((x) => x.isNotEmpty).join(' · ');
  bool isOpen(int now) => !cancelled && open <= now && now < end;
  bool over(int now) => end <= now;

  /// Kayıttaki durum; kayıt yoksa null.
  Status? get status => att == null ? null : classify(att, event, true);

  /// Makbuzun cihaz saati. Öğretmenin elle işlediği kayıtta yoktur: düzeltme anı geliş saati değildir.
  int? get at {
    final v = att == null ? receipt : att!['deviceTime'];
    return v == null ? null : ms(v);
  }

  /// Makbuzla gelen kaydı öğretmen "Gelmedi" yapmış: yeniden yoklama verilemez, düzeltme istenir.
  bool get struck => status == Status.absent && att?['deviceTime'] != null;

  /// Yoklama verilmiş (panelde ya da telefonda) ya da öğretmen işlemiş. Makbuzsuz "Gelmedi" sayılmaz: geç gelen
  /// öğrenci yoklama verebilir (functions/src/checkin.ts receipt-after-absent).
  bool get done =>
      struck || (status != null && status != Status.absent) || receipt != null;
}

class _StudentTodayState extends State<StudentToday>
    with WidgetsBindingObserver {
  final _center = NoticeCenter.instance;

  /// `today` cevabı ya da telefondaki kopyası; yalnızca Firestore'un kopyası yokken çizilir.
  List<Map<String, dynamic>>? _lessons;

  /// [_lessons] ne zaman alındı: dünün listesi bugün çizilmez.
  int _lessonsAt = 0;
  Object? _error;
  bool _loading = false;
  Timer? _retry;
  var _pendingRc = <Map<String, dynamic>>[];

  /// Sunucunun aldığı makbuzlar: kaydı Firestore'dan gelene dek ders yeniden "burda!" düğmesine dönmesin.
  var _sentRc = <Map<String, dynamic>>[];
  var _nets = <Net>[];
  StreamSubscription? _netSub;
  StreamSubscription? _reqSub;
  String? _reqFor;
  MyRequest? _req;
  Timer? _edge;

  /// Son çizimde düğmesi açık olan ders: açıldığı an telefon titrer.
  String? _ready;
  bool _seen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _center
      ..ensure()
      ..addListener(_changed);
    Session.instance.addListener(_receipts);
    _netSub = watchNetwork().listen((v) {
      _nets = v;
      _changed();
    }, onError: (_) {});
    _receipts();
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _center.removeListener(_changed);
    Session.instance.removeListener(_receipts);
    _edge?.cancel();
    _retry?.cancel();
    _netSub?.cancel();
    _reqSub?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s != AppLifecycleState.resumed) return;
    _changed();
    _load();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  /// Telefonda bekleyen makbuzlar değişmiş olabilir (gönderildi, reddedildi, yenisi alındı).
  Future<void> _receipts() async {
    final rc = await Receipts.all();
    final sent = await Receipts.sent();
    if (!mounted) return;
    setState(() {
      _pendingRc = rc;
      _sentRc = sent;
    });
  }

  String get _cacheKey => 'today.${backend.user?.uid}';

  Future<void> _load() async {
    if (_loading) return;
    _loading = true;
    final p = await SharedPreferences.getInstance();
    if (_lessons == null) {
      final raw = p.getString(_cacheKey);
      final c = raw == null ? null : jsonDecode(raw) as Map;
      if (c != null) {
        _lessons = [
          for (final x in c['attend'] as List)
            Map<String, dynamic>.from(x as Map),
        ];
        _lessonsAt = c['at'] as int;
        _changed();
      }
    }
    try {
      final r = await backend.today();
      await p.setString(
        _cacheKey,
        jsonEncode({'at': _now, 'attend': r.attend}),
      );
      _lessons = r.attend;
      _lessonsAt = _now;
      _error = null;
    } catch (e) {
      _error = e;
    } finally {
      _loading = false;
      _retry?.cancel();
      if (mounted && _error != null) {
        _retry = Timer(const Duration(seconds: 30), _load);
      }
      _changed();
    }
  }

  Future<void> _refresh() async {
    if (_center.error != null) _center.retry();
    await _load();
  }

  int get _now => DateTime.now().millisecondsSinceEpoch;

  static bool _sameDay(int a, int b) {
    final x = DateTime.fromMillisecondsSinceEpoch(a);
    final y = DateTime.fromMillisecondsSinceEpoch(b);
    return x.year == y.year && x.month == y.month && x.day == y.day;
  }

  /// Bugünün dersleri, saate göre. null: hiçbir kaynaktan gelmedi.
  List<_Lesson>? _build(int now) {
    final d = _center.data;
    final l = _sameDay(_lessonsAt, now) ? _lessons : null;
    if (d != null && (d.events.isNotEmpty || l == null)) {
      // Telefonda hiçbir şey yokken Firestore da boş liste verir; "dersin yok" demek yalan olur.
      if (d.events.isEmpty &&
          d.courses.isEmpty &&
          (_error != null || _loading)) {
        return null;
      }
      return [
        for (final e in d.events)
          if (_sameDay(ms(e['startAt']), now))
            _fromEvent(e, d.attendance[e['id']]),
      ]..sort((a, b) => a.start - b.start);
    }
    if (l == null) return null;
    return [
      for (final e in l)
        _Lesson(
          id: e['id'] as String,
          name: _plain(e['title'], e['courseId']),
          code: lessonCode(e),
          room: '${e['roomId'] ?? ''}',
          start: e['startAt'] as int,
          end: e['endAt'] as int,
          open: e['openAt'] as int,
          late: null,
          devices: [
            for (final x in (e['devices'] as List).cast<Map>())
              (ssid: '${x['ssid']}', psk: '${x['psk'] ?? ''}'),
          ],
          makeup: e['kind'] == 'makeup',
          cancelled: false,
          event: e,
          att: null,
          receipt: _receipt(e['id'])?.at,
          sent: _receipt(e['id'])?.sent ?? false,
        ),
    ];
  }

  /// Dersin, kaydı henüz gelmemiş makbuzu. [att]: panelden gelen kayıt.
  ({int at, bool sent})? _receipt(Object? eventId, [Doc? att]) {
    if (settled(att)) return null;
    bool mine(Map r) => r['eventId'] == eventId;
    final wait = _pendingRc.where(mine).firstOrNull;
    final rc =
        wait ?? _sentRc.where((r) => mine(r) && awaits(r, att)).firstOrNull;
    return rc == null
        ? null
        : (at: rc['deviceTime'] as int, sent: wait == null);
  }

  static String _plain(Object? title, Object? id) =>
      '${title ?? id ?? 'Ders'}'.split(' · ').first;

  _Lesson _fromEvent(Doc e, Doc? att) {
    final rc = _receipt(e['id'], att);
    final cid = e['courseId'] as String?;
    final c =
        _center.data?.courses
                .where((x) => x['id'] == cid)
                .firstOrNull?['course']
            as Doc?;
    final start = ms(e['startAt']);
    int min(String k, int or) => ((e[k] as num?)?.toInt() ?? or) * 60000;
    // Ağ bilgisi network/current'tan; orada yoksa `today` cevabından.
    final remote =
        (_lessons?.where((x) => x['id'] == e['id']).firstOrNull?['devices']
                as List?)
            ?.cast<Map>() ??
        const <Map>[];
    return _Lesson(
      id: e['id'] as String,
      name: '${c?['name'] ?? _plain(e['title'], cid)}',
      code: '${c?['code'] ?? lessonCode(e)}',
      room: '${e['roomId'] ?? ''}',
      start: start,
      end: ms(e['endAt']),
      open: start - min('openBeforeMin', 10),
      late: start + min('lateAfterMin', 15),
      devices: [
        for (final id in (e['deviceIds'] as List? ?? const []))
          if (_nets.where((n) => n.id == id).firstOrNull case final n?)
            (ssid: n.ssid, psk: n.psk)
          else if (remote.where((x) => x['deviceId'] == id).firstOrNull
              case final x?)
            (ssid: '${x['ssid']}', psk: '${x['psk'] ?? ''}'),
      ],
      makeup: e['kind'] == 'makeup',
      cancelled: e['status'] == 'cancelled',
      event: e,
      att: rc == null ? att : null,
      receipt: rc?.at,
      sent: rc?.sent ?? false,
    );
  }

  /// Karttaki ders: penceresi açık olanlardan başlangıcı en geç olan; yoklaması alınmış olsa da kartta kalır. Yalnızca
  /// onun cihazı hazır değilken öncekininki hazırsa ve yoklaması verilmemişse önceki. Açık ders yoksa sıradaki.
  static _Lesson? _pick(List<_Lesson> l, int now) {
    final open = l.where((e) => e.isOpen(now)).toList();
    if (open.isEmpty) {
      return l.where((e) => !e.cancelled && e.open > now).firstOrNull;
    }
    final last = open.last;
    if (last.devices.isEmpty && !last.done) {
      final prev = open
          .where((e) => e != last && e.devices.isNotEmpty && !e.done)
          .lastOrNull;
      if (prev != null) return prev;
    }
    return last;
  }

  /// Bir sonraki sınırda (açılış, geç sayılma, bitiş) ve kalan süre dakika değiştirince ağ beklemeden yeniden çizer.
  void _arm(List<_Lesson> l, _Lesson? hero, int now) {
    final edges = [
      for (final e in l) ...[e.open, ?e.late, e.end],
    ].where((x) => x > now);
    var wait = edges.isEmpty ? 3600000 : edges.reduce(math.min) - now;
    final to = hero == null ? null : _target(hero, now)?.at;
    if (to != null) wait = math.min(wait, (to - now) % 60000);
    _edge?.cancel();
    _edge = Timer(Duration(milliseconds: wait + 40), _changed);
  }

  void _followRequest(_Lesson? hero, int now) {
    final id = hero != null && hero.isOpen(now) ? hero.id : null;
    if (id == _reqFor) return;
    _reqFor = id;
    _req = null;
    _reqSub?.cancel();
    _reqSub = id == null
        ? null
        : watchMyRequest(id).listen((r) {
            _req = r;
            _changed();
          }, onError: (_) {});
  }

  void _buzz(_Lesson? hero, int now) {
    final ready =
        hero != null &&
            hero.isOpen(now) &&
            // Cihazların ağı derslerden sonra gelebilir; ders o an açılmış sayılmaz.
            (hero.devices.isNotEmpty || staff.taken(hero.event))
        ? hero.id
        : null;
    // Yoklama verilmiş ders de açılmış sayılır: makbuz sonradan reddedilince "açıldı" diye titremesin.
    if (_seen && ready != null && ready != _ready && !hero!.done) Feel.got();
    _ready = ready;
    _seen = true;
  }

  Future<void> _checkin(_Lesson e, [Net? net]) async {
    final all = net == null ? e.devices : [(ssid: net.ssid, psk: net.psk)];
    if (all.isEmpty) return;
    await showCheckin(
      context,
      Target(
        ssid: all.first.ssid,
        pass: all.first.psk,
        title: e.name,
        room: e.room,
        event: {
          ...e.event,
          'id': e.id,
          'startAt': e.start,
          'title': e.name,
          'roomId': e.room,
        },
        // Kalabalık sınıfta ikinci cihaz: ilki bulunamaz ya da cevap vermezse sıradaki denenir.
        more: [for (final d in all.skip(1)) (ssid: d.ssid, pass: d.psk)],
      ),
    );
    await _left();
  }

  /// Yoklama sayfası kapandı. Telefon cihazın internetsiz ağındayken düşen liste hemen yeniden istenir.
  Future<void> _left() async {
    await _receipts();
    if (mounted && _error != null) unawaited(_load());
  }

  /// Sınıftaki cihazı elle seçme. [lesson]: internetsiz telefonda cihazı bilinmeyen ders için; yoksa listesinde
  /// olmadığı ders.
  Future<void> _choose([_Lesson? lesson]) async {
    final n = await pickNetwork(context);
    if (n == null || !mounted) return;
    if (lesson != null) return _checkin(lesson, n);
    await showCheckin(
      context,
      Target(ssid: n.ssid, pass: n.psk, title: n.ssid),
    );
    await _left();
  }

  void _report(_Lesson e, String reason) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => RequestScreen(
        event: {
          ...e.event,
          'id': e.id,
          'startAt': e.start,
          'title': e.name,
          'roomId': e.room,
        },
        initial: reason,
      ),
    ),
  );

  void _course(_Lesson e) {
    final id = e.event['courseId'] as String?;
    if (id == null) return;
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => MyCourseScreen(courseId: id)));
  }

  @override
  Widget build(BuildContext context) {
    final now = _now;
    final all = _build(now);
    final hero = all == null ? null : _pick(all, now);
    _arm(all ?? const [], hero, now);
    _followRequest(hero, now);
    // Açılışta zaten açık olan ders titretmez: telefondaki eski liste değil, dersin kendisi beklenir.
    if (all != null && _center.data != null) _buzz(hero, now);
    final rejected = _rejected(all ?? const []);
    final body = _body(all, hero, now);
    // Yoklama verilebilirken kart en üstte kalır; ret haberi onun altına iner.
    final urgent = hero != null && hero.isOpen(now) && !hero.done;
    final children = [
      if (!widget.embedded)
        Header(
          name: Session.instance.name,
          trailing: Session.instance.sid == null ? null : const NoticeBell(),
        ),
      if (!urgent) ...rejected,
      ...body.take(urgent ? 1 : 0),
      if (urgent) ...rejected,
      ...body.skip(urgent ? 1 : 0),
    ];
    if (widget.embedded) {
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
    return AppList(onRefresh: _refresh, children: children);
  }

  List<Widget> _body(List<_Lesson>? all, _Lesson? hero, int now) {
    // Karttaki dersin dışında kalan bekleyen makbuzlar: günün öteki dersi, elle seçilen cihaz, dünkü ders.
    final stray = [
      for (final r in _pendingRc)
        if (hero?.receipt == null || hero!.id != r['eventId'])
          r['deviceTime'] as int,
    ];
    // Süresi dolmuş makbuz ötekilerin son anını göstermesin.
    final fresh = stray.where((x) => x + _keep.inMilliseconds > now);
    final strayNote = stray.isEmpty
        ? null
        : StripeNote(
            '${stray.length} makbuzun telefonda. ${fresh.isEmpty ? 'Son gönderim anı geçti; öğretmenine söyle.' : _sendBy(fresh.reduce(math.min))}',
          );
    if (all == null) {
      if (_error == null && _center.error == null) {
        return [Skeleton.hero(height: 330), Skeleton.rows(2)];
      }
      final can = _nets.isNotEmpty;
      return [
        StateCard(
          title: 'Derslerin yüklenemedi',
          text: can
              ? 'İnternetini kontrol et. Sınıftaysan cihazı seçip yine de yoklama verebilirsin.'
              : errorText(_error ?? _center.error!),
          icon: 'cloudoff',
          bad: true,
          action: 'Tekrar dene',
          busy: _loading,
          onAction: () {
            _refresh();
            _changed();
          },
          second: can ? 'Sınıftaki cihazı seç' : null,
          onSecond: _choose,
        ),
        ?strayNote,
      ];
    }
    final err = _error;
    final offline = err is backend.CallError && err.reason.startsWith('ağ');
    final blind =
        offline &&
        hero != null &&
        hero.isOpen(now) &&
        !hero.done &&
        hero.devices.isEmpty &&
        _nets.isNotEmpty;
    final others = all.where((e) => e != hero).toList();
    return [
      if (hero != null)
        AnimatedSwitcher(
          duration: dur(context, 350),
          child: hero.done
              ? _DoneCard(
                  key: ValueKey('${hero.id}-done'),
                  lesson: hero,
                  onReport: () => _report(hero, 'wrong-record'),
                )
              : _Hero(
                  key: ValueKey(hero.id),
                  lesson: hero,
                  now: now,
                  roomy:
                      !widget.embedded &&
                      MediaQuery.sizeOf(context).height > 750,
                  onCheckin: () => _checkin(hero),
                  onReport: _req == null
                      ? () => _report(hero, 'cannot-connect')
                      : null,
                  onChoose: blind ? () => _choose(hero) : null,
                ),
        )
      else if (all.any((e) => !e.cancelled))
        _DayDone(lessons: all, next: _next(now))
      else
        _FreeDay(next: _next(now)),
      ?strayNote,
      if (_req case final r? when hero != null)
        AppNote(
          r.pending
              ? 'İsteğin telefonda. İnternet gelince burda\'yı bir kez aç, öğretmenine gitsin.'
              : switch (r.req['status']) {
                  'fixed' => 'Öğretmenin isteğine bakıp kaydını düzeltti.',
                  'closed' => 'Öğretmenin isteğini kapattı.',
                  _ =>
                    'Öğretmenine bildirdin · ${hm(ms(r.req['createdAt'] ?? now))}',
                },
          icon: 'mail',
          warn: false,
        ),
      if (offline && !blind)
        AppNote(
          hero != null && hero.isOpen(now) && !hero.done
              ? 'İnternet yok. Yine de yoklama verebilirsin; makbuzun telefonda bekler.'
              : 'İnternet yok. Dersler telefondaki son hâliyle görünüyor.',
          icon: 'cloudoff',
          warn: false,
        ),
      if (others.isNotEmpty)
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionTitle(hero == null ? 'Bugünkü dersler' : 'Bugün'),
            const SizedBox(height: 10),
            ListCard(
              indent: 86,
              children: [
                for (final e in others)
                  _LessonRow(
                    lesson: e,
                    now: now,
                    onTap: () => _course(e),
                    onCheckin: e.isOpen(now) && e.devices.isNotEmpty && !e.done
                        ? () => _checkin(e)
                        : null,
                  ),
              ],
            ),
          ],
        ),
      if (!blind)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Column(
            children: [
              Text(
                'Listesinde olmadığın bir derse mi girdin?',
                textAlign: TextAlign.center,
                style: t(14, w: FontWeight.w500, c: C.muted),
              ),
              const SizedBox(height: 10),
              BButton(
                'Sınıftaki cihazı seç',
                kind: BKind.ghost,
                icon: 'device',
                small: true,
                onPressed: _choose,
              ),
            ],
          ),
        ),
    ];
  }

  /// Bugünden sonraki ilk ders.
  Doc? _next(int now) => _center.data?.events
      .where(
        (e) =>
            ms(e['startAt']) > now &&
            !_sameDay(ms(e['startAt']), now) &&
            e['status'] != 'cancelled',
      )
      .firstOrNull;

  bool _passed(String id) {
    final att = _center.data?.attendance[id];
    return settled(att) || (_receipt(id, att)?.sent ?? false);
  }

  /// Sonradan reddedilen makbuzlar: öğrenci yoklamasının sayılmadığını buradan öğrenir, görene kadar durur.
  List<Widget> _rejected(List<_Lesson> all) => [
    for (final MapEntry(key: id, value: o) in Session.instance.rejected.entries)
      // Aynı derse sonradan geçen bir kayıt ya da makbuz varsa ret önemsizdir.
      if (!_passed(id))
        _RejectedCard(
          name: switch (_center.data?.events
              .where((e) => e['id'] == id)
              .firstOrNull) {
            final e? => _fromEvent(e, null).name,
            _ => all.where((e) => e.id == id).firstOrNull?.name,
          },
          at: o['deviceTime'] as int?,
          reason: reasonText('${o['reason']}'),
          onDismiss: () => Session.instance.dismissRejected(id),
          onReport: switch (_center.data?.events
              .where((e) => e['id'] == id)
              .firstOrNull) {
            final e? => () => _report(_fromEvent(e, null), 'wrong-record'),
            _ => null,
          },
        ),
  ];
}

/// Sunucu makbuzu bu süre içinde kabul eder.
const _keep = Duration(hours: 48);

/// Telefondaki makbuz için ne yapılacağı ve son gönderim anı: arka planda gönderim yoktur, 48 saat sonra geçmez.
String _sendBy(int receipt) {
  final until = DateTime.fromMillisecondsSinceEpoch(receipt).add(_keep);
  return 'İnternet gelince burda\'yı bir kez aç. Son gönderim: ${dayLabel(until)} ${hm(until.millisecondsSinceEpoch)}.';
}

/// Karttaki büyük sayının hedefi ve altındaki söz.
({int at, String label})? _target(_Lesson e, int now) {
  if (e.done) return null;
  if (e.open > now) return (at: e.open, label: 'sonra yoklama açılır');
  if (e.devices.isEmpty) return null;
  final late = e.late;
  if (late != null && late > now) {
    return (at: late, label: 'geç sayılmana kaldı');
  }
  return (
    at: e.end,
    label: late == null ? 'dersin bitimine' : 'bitime kaldı, geç sayılırsın',
  );
}

/// Bildirimler zili; okunmamış varsa noktalı.
class NoticeBell extends StatelessWidget {
  const NoticeBell({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: NoticeCenter.instance,
    builder: (context, _) {
      final n = NoticeCenter.instance.unread;
      return RoundButton(
        'bell',
        label: n > 0 ? 'Bildirimler, $n yeni' : 'Bildirimler',
        dot: n > 0,
        onTap: () => Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const NoticesScreen())),
      );
    },
  );
}

/// Selamlama satırı: avatar, "Günaydın, Elif", tarih ([sub] verilirse yanına eklenir).
class Header extends StatelessWidget {
  const Header({super.key, required this.name, this.sub, this.trailing});
  final String name;
  final String? sub;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final hello = switch (now.hour) {
      >= 5 && < 12 => 'Günaydın',
      >= 12 && < 18 => 'İyi günler',
      _ => 'İyi akşamlar',
    };
    final first = personWords(name).firstOrNull ?? '';
    return Row(
      children: [
        Av(name),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  first.isEmpty ? hello : '$hello, $first',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t(18, w: FontWeight.w800, ls: -.015, h: 1.25),
                ),
              ),
              Text([dayLabel(now), ?sub].join(' · '), style: T.meta),
            ],
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 12), trailing!],
      ],
    );
  }
}

/// Kahraman kart: ders, kalan süre, sınıftaki cihaz ve "burda!".
class _Hero extends StatelessWidget {
  const _Hero({
    super.key,
    required this.lesson,
    required this.now,
    required this.roomy,
    required this.onCheckin,
    this.onReport,
    this.onChoose,
  });
  final _Lesson lesson;
  final int now;

  /// Uzun ekranda kart ferahlar; düğme başparmağa yaklaşır.
  final bool roomy;
  final VoidCallback onCheckin;
  final VoidCallback? onReport;

  /// İnternet yok ve dersin cihazı bilinmiyor: öğrenci cihazı kendisi seçer.
  final VoidCallback? onChoose;

  @override
  Widget build(BuildContext context) {
    final e = lesson;
    final open = e.isOpen(now);
    final ready = open && e.devices.isNotEmpty;
    final target = _target(e, now);
    final late = open && !ready && now > e.start + 5 * 60000;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(R.hero),
        gradient: heroGradient,
        boxShadow: liftShadow,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(R.hero),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _PillW(
                    open
                        ? 'Şimdi'
                        : e.makeup
                        ? 'Sırada · telafi'
                        : 'Sırada',
                    dot: open,
                  ),
                  const SizedBox(width: 8),
                  Flexible(child: _PillW('${hm(e.start)}–${hm(e.end)}')),
                ],
              ),
              SizedBox(height: roomy ? 20 : 14),
              Semantics(
                header: true,
                child: Text(
                  e.name,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: t(
                    28,
                    w: FontWeight.w800,
                    c: Colors.white,
                    ls: -.032,
                    h: 1.12,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                [e.meta, if (open && e.makeup) 'telafi'].join(' · '),
                style: t(15, w: FontWeight.w600, c: Colors.white, h: 1.3),
              ),
              SizedBox(height: roomy ? 18 : 12),
              Row(
                children: [
                  Expanded(
                    child: target != null
                        ? _Countdown(ms: target.at - now, label: target.label)
                        : _Waiting(blind: onChoose != null),
                  ),
                  const SizedBox(width: 8),
                  _Beacon(
                    ssid: ready ? e.devices.first.ssid : null,
                    on: ready,
                    size: roomy ? 116 : 92,
                  ),
                ],
              ),
              SizedBox(height: roomy ? 20 : 12),
              _Cta(
                state: ready
                    ? _CtaState.ready
                    : onChoose != null
                    ? _CtaState.choose
                    : open
                    ? _CtaState.waiting
                    : _CtaState.locked,
                opens: e.open,
                onTap: onChoose ?? onCheckin,
              ),
              if (late && onReport != null && onChoose == null)
                Center(
                  child: LinkText(
                    'Açılmadı mı? Öğretmene bildir',
                    color: Colors.white,
                    onTap: onReport,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Büyük kalan süre: "14 dk", "1 sa 35 dk". Dakika değişince sayı yuvarlanır.
class _Countdown extends StatelessWidget {
  const _Countdown({required this.ms, required this.label});
  final int ms;
  final String label;
  @override
  Widget build(BuildContext context) {
    final text = leftText(ms);
    return Semantics(
      label: '$text $label',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                for (final (i, w) in text.split(' ').indexed)
                  if (i.isEven)
                    RollNum(
                      w,
                      style: t(
                        56,
                        w: FontWeight.w800,
                        c: Colors.white,
                        ls: -.05,
                        h: 1.05,
                      ),
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.only(left: 5, right: 10),
                      child: Text(
                        w,
                        style: t(20, w: FontWeight.w700, c: Colors.white),
                      ),
                    ),
              ],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: t(14, w: FontWeight.w600, c: Colors.white, h: 1.3),
          ),
        ],
      ),
    );
  }
}

/// Ders açık ama öğretmen dersi cihaza yüklememiş. [blind]: internet yok, yüklendi mi bilinmiyor.
class _Waiting extends StatelessWidget {
  const _Waiting({required this.blind});
  final bool blind;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        blind ? 'İnternet yok' : 'Yoklama henüz açılmadı',
        style: t(18, w: FontWeight.w800, c: Colors.white, ls: -.015, h: 1.25),
      ),
      const SizedBox(height: 4),
      Text(
        blind
            ? 'Yoklama açıldı mı göremiyoruz. Açıldıysa sınıftaki cihazı seç.'
            : 'Öğretmenin açınca düğme bu ekranda kendiliğinden belirir.',
        style: t(14, w: FontWeight.w500, c: Colors.white, h: 1.4),
      ),
    ],
  );
}

/// Sınıftaki cihaz: çizimi, adı ve hazırken yaydığı ağ. Hazır değilken soluk durur, halkası yoktur.
class _Beacon extends StatefulWidget {
  const _Beacon({required this.ssid, required this.on, required this.size});
  final String? ssid;
  final bool on;
  final double size;
  @override
  State<_Beacon> createState() => _BeaconState();
}

class _BeaconState extends State<_Beacon> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_Beacon old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final run = widget.on && !still(context);
    if (run && !_c.isAnimating) _c.repeat();
    if (!run) _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      painter: widget.on ? _Rings(_c) : null,
      child: SizedBox(
        width: widget.size,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedOpacity(
              opacity: widget.on ? 1 : .5,
              duration: dur(context, 300),
              child: DeviceArt(size: widget.size),
            ),
            if (widget.ssid != null)
              MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.15,
                child: Text(
                  widget.ssid!,
                  maxLines: 1,
                  style: t(13, w: FontWeight.w700, c: Colors.white, num: true),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Cihazın çevresine yayılan üç halka.
class _Rings extends CustomPainter {
  _Rings(this.a) : super(repaint: a);
  final Animation<double> a;
  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.width / 2);
    for (var i = 0; i < 3; i++) {
      final p = (a.value + i / 3) % 1;
      canvas.drawCircle(
        c,
        size.width * (.42 + p * .95),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = Colors.white.withValues(
            alpha: .34 * (1 - p) * math.min(1, p * 6),
          ),
      );
    }
  }

  @override
  bool shouldRepaint(_Rings o) => o.a != a;
}

class _PillW extends StatelessWidget {
  const _PillW(this.text, {this.dot = false});
  final String text;
  final bool dot;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    decoration: BoxDecoration(
      color: const Color(0x380F1729),
      borderRadius: BorderRadius.circular(R.pill),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (dot)
          Container(
            width: 7,
            height: 7,
            margin: const EdgeInsets.only(right: 7),
            decoration: const BoxDecoration(
              color: C.darkOk,
              shape: BoxShape.circle,
            ),
          ),
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t(13, w: FontWeight.w700, c: Colors.white, num: true),
          ),
        ),
      ],
    ),
  );
}

enum _CtaState { ready, choose, waiting, locked }

/// Kartın düğmesi: hazırken beyaz "burda!" hapı; değilken basılmaz görünen saydam şerit.
class _Cta extends StatelessWidget {
  const _Cta({required this.state, required this.opens, required this.onTap});
  final _CtaState state;
  final int opens;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: dur(context, 300),
    child: state == _CtaState.ready || state == _CtaState.choose
        ? Tappable(
            key: ValueKey(state),
            label: state == _CtaState.ready
                ? 'burda! Yoklama ver'
                : 'Sınıftaki cihazı seç',
            radius: R.pill,
            feel: Feel.press,
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 64),
              padding: const EdgeInsets.fromLTRB(26, 7, 7, 7),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(R.pill),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: state == _CtaState.choose
                        ? Text(
                            'Sınıftaki cihazı seç',
                            style: t(17, w: FontWeight.w800, ls: -.01),
                          )
                        : MediaQuery.withClampedTextScaling(
                            maxScaleFactor: 1.2,
                            child: Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: 'burda',
                                    style: script(38, c: C.brandD),
                                  ),
                                  TextSpan(
                                    text: '!',
                                    style: script(38, c: C.bad),
                                  ),
                                ],
                              ),
                            ),
                          ),
                  ),
                  const IconDisc(
                    'arrow',
                    size: 50,
                    icon: 22,
                    bg: C.brand,
                    fg: Colors.white,
                    stroke: 2.4,
                  ),
                ],
              ),
            ),
          )
        : Container(
            key: ValueKey(state),
            constraints: const BoxConstraints(minHeight: 64),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0x380F1729),
              borderRadius: BorderRadius.circular(32),
            ),
            child: Row(
              children: [
                if (state == _CtaState.waiting)
                  const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      color: Colors.white,
                    ),
                  )
                else
                  const BIcon('clock', color: Colors.white),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    state == _CtaState.waiting
                        ? 'Öğretmen bekleniyor'
                        : 'Açılış ${hm(opens)}',
                    style: t(
                      16,
                      w: FontWeight.w700,
                      c: Colors.white,
                      num: true,
                    ),
                  ),
                ),
              ],
            ),
          ),
  );
}

/// Yoklaması verilmiş ders: koyu kart, tek büyük değer kaydın saati.
class _DoneCard extends StatelessWidget {
  const _DoneCard({super.key, required this.lesson, required this.onReport});
  final _Lesson lesson;
  final VoidCallback onReport;

  @override
  Widget build(BuildContext context) {
    final e = lesson;
    final waiting = e.receipt != null && !e.sent;
    final st = e.status;
    final edited = e.att?['editedAt'];
    final marked = edited == null
        ? 'Öğretmenin işaretledi.'
        : 'Öğretmenin işaretledi · ${dayMonth(DateTime.fromMillisecondsSinceEpoch(ms(edited)))} ${hm(ms(edited))}.';
    // Sunucu makbuzlu kaydı durumsuz yazar; dolu durum öğretmenin kararıdır.
    final set = e.att?['status'] != null;
    final manual = set || e.att?['deviceTime'] == null;
    final (word, note, icon, bg, fg) = waiting
        ? (
            'Makbuzun telefonda',
            'Öğretmeninin listesine henüz düşmedi. ${_sendBy(e.receipt!)}',
            'phone',
            Colors.transparent,
            C.ink,
          )
        : e.sent
        ? ('Kaydın gönderildi', 'Sunucu kaydını aldı.', 'check', C.ok, C.ink)
        : switch (st) {
            Status.late => (
              'Geç',
              manual
                  ? marked
                  : 'Kaydın panelde. ${e.late == null ? '' : 'Geç sayılma ${hm(e.late!)}.'}',
              'clock',
              C.warn,
              C.ink,
            ),
            Status.excused => (
              'Mazeretli',
              marked,
              'check',
              C.darkNone,
              Colors.white,
            ),
            Status.absent => (
              'Gelmedi',
              'Öğretmenin yoklamanı değiştirdi. Yanlışsa ona bildir.',
              'x',
              C.bad,
              Colors.white,
            ),
            _ => (
              'Burda',
              manual
                  ? marked
                  : 'Kaydın panelde; öğretmenin seni listede görüyor.',
              'check',
              C.ok,
              C.ink,
            ),
          };
    final disc = IconDisc(
      icon,
      size: 52,
      icon: 25,
      bg: bg,
      fg: fg,
      stroke: 2.8,
    );
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: C.ink,
        borderRadius: BorderRadius.circular(R.hero),
        boxShadow: liftShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              waiting
                  ? Stripes(kind: StripeKind.hot, radius: 26, child: disc)
                  : disc,
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  word,
                  style: t(
                    22,
                    w: FontWeight.w800,
                    c: Colors.white,
                    ls: -.025,
                    h: 1.18,
                  ),
                ),
              ),
            ],
          ),
          if (e.at != null) ...[
            const SizedBox(height: 18),
            // Öğretmenin değiştirdiği kayıtta saat, durumun değil makbuzun saatidir.
            if (set) Text('İlk kaydın', style: T.label.on(C.darkMuted)),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                hm(e.at!),
                // Tek başına duran saat hizalı rakam istemez; "1" soldan boşluklu durmasın.
                style: T.display.copyWith(
                  color: Colors.white,
                  fontFeatures: const [],
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Text(
            e.name,
            style: t(17, w: FontWeight.w700, c: Colors.white, h: 1.25),
          ),
          const SizedBox(height: 2),
          Text(
            '${e.meta} · ${hm(e.start)}–${hm(e.end)}',
            style: T.meta.on(C.darkMuted),
          ),
          const SizedBox(height: 16),
          const SizedBox(height: 1, child: ColoredBox(color: C.darkLine)),
          const SizedBox(height: 14),
          Text(
            note,
            style: t(
              14,
              w: FontWeight.w500,
              c: const Color(0xFFCBD3E1),
              h: 1.45,
            ),
          ),
          if (e.struck) ...[
            const SizedBox(height: 16),
            BButton('Öğretmene bildir', kind: BKind.ghost, onPressed: onReport),
          ],
        ],
      ),
    );
  }
}

/// Günün dersleri bitti: kaç derste burdaydın ve sıradaki ders.
class _DayDone extends StatelessWidget {
  const _DayDone({required this.lessons, this.next});
  final List<_Lesson> lessons;
  final Doc? next;
  @override
  Widget build(BuildContext context) {
    // Yoklama alınmamış ders ve kaydı henüz gelmemiş makbuz sayıya girmez.
    final onWay = lessons.where((e) => e.receipt != null);
    final held = lessons
        .where(
          (e) =>
              !e.cancelled &&
              e.receipt == null &&
              (e.done || staff.taken(e.event)),
        )
        .toList();
    final here = held
        .where((e) => e.status == Status.present || e.status == Status.late)
        .length;
    return BoxCard(
      padding: const EdgeInsets.all(20),
      radius: R.hero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Bugünkü derslerin bitti', style: T.h2),
          if (held.isNotEmpty) ...[
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text('$here', style: T.display),
                Text(
                  ' / ${held.length}',
                  style: t(28, w: FontWeight.w800, c: C.muted, num: true),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    here == held.length && onWay.isEmpty
                        ? 'Hepsinde burdaydın'
                        : 'derste burdaydın',
                    style: T.body,
                  ),
                ),
              ],
            ),
          ],
          if (next != null) ...[const SizedBox(height: 18), NextLesson(next!)],
        ],
      ),
    );
  }
}

class _FreeDay extends StatelessWidget {
  const _FreeDay({this.next});
  final Doc? next;
  @override
  Widget build(BuildContext context) => BoxCard(
    padding: const EdgeInsets.all(20),
    radius: R.hero,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Bugün dersin yok', style: T.h2),
        const SizedBox(height: 6),
        Text(
          'Dersinin saati gelince yoklama düğmesi burada açılır.',
          style: T.body.on(C.muted),
        ),
        if (next != null) ...[const SizedBox(height: 18), NextLesson(next!)],
      ],
    ),
  );
}

/// "Sıradaki dersin": gün, saat, ad.
class NextLesson extends StatelessWidget {
  const NextLesson(this.event, {super.key});
  final Doc event;
  @override
  Widget build(BuildContext context) {
    final at = ms(event['startAt']);
    final day = DateTime.fromMillisecondsSinceEpoch(at);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: C.soft,
        borderRadius: BorderRadius.circular(R.row),
      ),
      child: Row(
        children: [
          CodeBox(hm(at), bottom: dayShort(day.weekday)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Sıradaki dersin · ${relDay(day)}', style: T.meta),
                Text(
                  _StudentTodayState._plain(event['title'], event['courseId']),
                  style: T.item,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Günün öteki dersi: saat, ad, kod ve sınıf; biten derste durum. Açık ikinci derste "burda!" düğmesi.
class _LessonRow extends StatelessWidget {
  const _LessonRow({
    required this.lesson,
    required this.now,
    required this.onTap,
    this.onCheckin,
  });
  final _Lesson lesson;
  final int now;
  final VoidCallback onTap;
  final VoidCallback? onCheckin;

  Widget? _chip() {
    final e = lesson;
    if (e.cancelled) return const Chip2('İptal edildi');
    if (e.sent) return const Chip2('Gönderildi');
    if (e.receipt != null) return Chip2.waiting('Yolda');
    if (e.att != null) return StatusChip(e.status);
    if (!e.over(now)) return null;
    if (!staff.taken(e.event)) return const Chip2('Yoklama alınmadı');
    return const StatusChip(Status.absent);
  }

  @override
  Widget build(BuildContext context) {
    final e = lesson;
    final chip = _chip();
    return Tappable(
      onTap: onTap,
      radius: R.row,
      scale: 1,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        child: Row(
          children: [
            CodeBox(hm(e.start), mute: e.cancelled || e.over(now)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    e.name,
                    style: e.cancelled
                        ? T.item.copyWith(
                            color: C.muted,
                            decoration: TextDecoration.lineThrough,
                          )
                        : T.item,
                  ),
                  const SizedBox(height: 2),
                  Text(e.makeup ? '${e.meta} · telafi' : e.meta, style: T.meta),
                  if (chip != null &&
                      MediaQuery.textScalerOf(context).scale(10) > 11.5)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: chip,
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (onCheckin != null)
              Tappable(
                label: 'burda! ${e.name}, yoklama ver',
                radius: R.pill,
                feel: Feel.press,
                onTap: onCheckin,
                child: Container(
                  height: 44,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: C.brand,
                    borderRadius: BorderRadius.circular(R.pill),
                  ),
                  child: Text('burda!', style: script(26, c: Colors.white)),
                ),
              )
            else if (chip != null &&
                MediaQuery.textScalerOf(context).scale(10) <= 11.5)
              chip
            else
              const BIcon('chev', size: 18, color: C.ctl),
          ],
        ),
      ),
    );
  }
}

/// Telefondaki makbuz sonradan reddedildi: yoklama sayılmadı.
class _RejectedCard extends StatelessWidget {
  const _RejectedCard({
    required this.name,
    required this.at,
    required this.reason,
    required this.onDismiss,
    this.onReport,
  });
  final String? name;
  final int? at;
  final String reason;
  final VoidCallback onDismiss;
  final VoidCallback? onReport;
  @override
  Widget build(BuildContext context) => BoxCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const IconDisc('alert', bg: C.badS, fg: C.bad),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Yoklaman kaydedilmedi', style: T.title),
                  const SizedBox(height: 2),
                  Text(
                    [
                      ?name,
                      if (at != null)
                        '${relDay(DateTime.fromMillisecondsSinceEpoch(at!))} ${hm(at!)}',
                    ].join(' · '),
                    style: T.meta,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text('$reason.', style: T.body),
        const SizedBox(height: 14),
        Row(
          children: [
            if (onReport != null) ...[
              Expanded(
                child: BButton(
                  'Öğretmene bildir',
                  small: true,
                  wide: true,
                  onPressed: onReport,
                ),
              ),
              const SizedBox(width: 8),
            ],
            BButton(
              'Tamam',
              kind: BKind.ghost,
              small: true,
              onPressed: onDismiss,
            ),
          ],
        ),
      ],
    ),
  );
}

/// Sınıftaki cihazın seçimi: kurumun cihazları (network/current, bizim standart burda-###). Ağ adı ve şifre
/// telefondaki kopyadan gelir; öğrenci bir şey yazmaz, internet gerekmez.
Future<Net?> pickNetwork(BuildContext context) => showBSheet<Net>(
  context,
  (c) => SheetFrame(
    title: 'Sınıftaki cihaz',
    text: 'Hangisinin yanındasın? Adı cihazın etiketinde yazar.',
    close: true,
    child: StreamBuilder<List<Net>>(
      stream: watchNetwork(),
      builder: (_, snap) {
        if (snap.hasError) {
          return AppNote(errorText(snap.error!), icon: 'cloudoff');
        }
        final nets = snap.data;
        if (nets == null) return Skeleton.rows(3);
        if (nets.isEmpty) {
          return const AppNote(
            'Seçilebilecek cihaz yok. Liste telefonuna inmediyse internete bir kez bağlan; sonra internetsiz de seçebilirsin.',
            icon: 'cloudoff',
            warn: false,
          );
        }
        return Column(
          children: [
            for (final (i, n) in nets.indexed) ...[
              if (i > 0) const SizedBox(height: 8),
              DeviceTile(n.ssid, onTap: () => Navigator.pop(c, n)),
            ],
          ],
        );
      },
    ),
  ),
);
