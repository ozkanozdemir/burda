import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'backend.dart' as backend;
import 'device.dart';
import 'ui/sheet.dart';
import 'ui/theme.dart';
import 'ui/widgets.dart';

// Geliştirici ekranı (eski Faz 2 deneme sayfası): makbuz adımlarının süreleri, elle cihaz ayarı, bekleyen makbuzlar.
// Asıl ekranlar lib/screens/'te. Profil > Deneme araçları'ndan açılır.
// Backend şimdilik Mac'teki Firebase emulator'ü. Asıl ekranlar Faz 4'te (design/index.html).

/// Bir deneme: cihazdan makbuz ve (varsa) backend'e gönderme.
class _Attempt {
  _Attempt(this.receipt);
  final ReceiptResult receipt;
  backend.SubmitResult? submit;
  int? submitMs;

  /// İlk gönderme denemesi; yeniden gönderilince gecikmeyi göstermek için.
  DateTime? firstTry;
  int? retriedAfterMs;
}

class TestPage extends StatefulWidget {
  const TestPage({super.key});

  @override
  State<TestPage> createState() => _TestPageState();
}

class _TestPageState extends State<TestPage> with WidgetsBindingObserver {
  final _ssid = TextEditingController(text: 'burda-TEST');
  final _pass = TextEditingController(text: 'burda-faz0');
  // Emulator test kullanıcısı: firebase/scripts/seed-emulator.mjs oluşturur.
  // Sunucu: varsayılan gerçek proje. Emulator seçilirse test hesabı alanlara dolar
  // (firebase/functions/scripts/seed-emulator.mjs oluşturur).
  bool _emulator = false;
  final _host = TextEditingController(text: '192.168.1.105');
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  int _pending = 0;
  String? _backendState;
  // Hesap: öğrenci numarası ve bu telefonun eşleşmesi (claimStudentNo, registerPhone).
  final _no = TextEditingController();
  String? _sid;
  String? _accountNote;
  bool _accountBusy = false;
  // Roller (claim'ler): öğretmen işleri ve öğrenci işleri ayrı görünür; ikisi birden olabilir.
  List<String> _roles = const [];
  // Öğretmen: bugünkü dersler ve "Cihaza yükle" (today, deviceTicket + POST /api/event).
  int? _lastDeviceNo;
  List<Map<String, dynamic>>? _lessons;
  String? _lessonsNote;
  String? _loadingId;
  final _loaded = <String, ({bool ok, String text})>{};
  final _history = <_Attempt>[];
  Timer? _timer;
  bool _flushing = false;
  String? _autoNote;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshPending();
    _checkSession().then((_) {
      if (mounted && _staff) _loadLessons();
    });
    // Bekleyen makbuz varsa düzenli aralıkla yeniden dene (ağ geri gelmiş olabilir).
    _timer = Timer.periodic(const Duration(seconds: 10), (_) => _flush());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    _checkSession();
    _flush();
  }

  /// Oturum hâlâ geçerli mi? Numara başka hesaba bağlandıysa belirteç iptal edilmiştir (K18).
  Future<void> _checkSession() async {
    if (backend.user == null) return;
    try {
      final c = await backend.claims(refresh: true);
      if (_sid != null && c['sid'] != _sid) {
        return await _signedOutBy('account');
      }
      if (!mounted) return;
      setState(() {
        _sid = c['sid'] as String?;
        _roles = _rolesOf(c);
      });
    } on FirebaseAuthException catch (e) {
      // İnternet yoksa belirteç tazelenemez; bu oturumun bittiği anlamına gelmez.
      if (e.code != 'network-request-failed') await _signedOutBy('account');
    } catch (_) {
      // ağ yok: sonra yeniden denenir
    }
  }

  /// Başka hesap ya da başka telefon bağlandı: bu telefondaki oturumu kapat (K18).
  Future<void> _signedOutBy(String reason) async {
    await backend.signOut();
    if (!mounted) return;
    setState(() {
      _sid = null;
      _roles = const [];
      _lessons = null;
      _lessonsNote = null;
      _loaded.clear();
      _accountNote = null;
      _backendState = 'Oturum kapatıldı: ${_reason(reason)}';
    });
  }

  Future<void> _refreshPending() async {
    final n = (await Receipts.all()).length;
    if (mounted) setState(() => _pending = n);
  }

  /// Giriş yapar ya da (create) hesap açar.
  Future<void> _signIn({bool create = false}) async {
    if (backend.connected &&
        backend.serverName.startsWith('emulator') != _emulator) {
      setState(
        () => _backendState = 'Sunucu değişti: uygulamayı kapatıp yeniden aç.',
      );
      return;
    }
    setState(() => _backendState = 'bağlanıyor…');
    try {
      await backend.connect(emulatorHost: _emulator ? _host.text.trim() : null);
      // Firebase önceki oturumu telefonda saklar ve bağlanınca geri getirir. Yeni giriş onun üstüne yapılır;
      // giriş başarısız olursa eski hesap rolleri okunmadan açık kalıyor, öğretmen öğrenci gibi görünüyordu.
      if (backend.user != null) await backend.signOut();
      setState(() {
        _sid = null;
        _roles = const [];
        _lessons = null;
      });
      final email = _email.text.trim();
      if (create) {
        await backend.signUp(email, _password.text);
      } else {
        await backend.signIn(email, _password.text);
      }
      setState(
        () => _backendState =
            '${create ? 'hesap açıldı' : 'giriş yapıldı'}: ${backend.user?.email} · ${backend.serverName}',
      );
    } on FirebaseAuthException catch (e) {
      setState(() => _backendState = 'olmadı: ${_authError(e.code)}');
      return;
    } catch (e) {
      setState(() => _backendState = 'olmadı: $e');
      return;
    }
    // Hesap bir öğrenciye bağlıysa telefonu eşleştir; değilse numara istenir.
    final c = await backend.claims(refresh: true);
    setState(() {
      _sid = c['sid'] as String?;
      _roles = _rolesOf(c);
    });
    if (_staff) _loadLessons();
    if (_sid != null) await _pair();
  }

  static List<String> _rolesOf(Map<String, dynamic> c) =>
      (c['roles'] as List? ?? const []).whereType<String>().toList();

  static const _staffRoles = {'inst_admin', 'dept_admin', 'instructor'};

  /// Öğretmen ya da yönetici: ders işleri görünür.
  bool get _staff => _roles.any(_staffRoles.contains);

  /// Öğrenci işleri: öğrenciye bağlı hesap ya da henüz numara bağlamamış (öğretmen olmayan) hesap.
  bool get _student => _sid != null || !_staff;

  Future<void> _loadLessons({bool quiet = false}) async {
    if (!quiet) setState(() => _lessonsNote = 'dersler yükleniyor…');
    try {
      final t = await backend.today();
      if (!mounted) return;
      setState(() {
        _lessons = t.teach;
        _lessonsNote = null;
      });
    } on backend.CallError catch (e) {
      if (!mounted) return;
      setState(
        () => _lessonsNote = quiet
            ? 'liste yenileniyor…'
            : 'Dersler alınamadı: ${_reason(e.reason)}',
      );
    }
  }

  /// Etiketteki cihaz numarasını sorar (IT numarası: burda-007 → 7).
  Future<int?> _askDeviceNo() async {
    final c = TextEditingController(text: _lastDeviceNo?.toString() ?? '');
    final no = await showBSheet<int>(context, (ctx) {
      void done() => Navigator.pop(ctx, int.tryParse(c.text.trim()));
      return SheetFrame(
        title: 'Hangi cihaz?',
        text: 'Numarası cihazın etiketinde yazar: burda-007 için 7.',
        actions: [
          BButton('Yükle', onPressed: done),
          BButton(
            'Vazgeç',
            kind: BKind.ghost,
            onPressed: () => Navigator.pop(ctx),
          ),
        ],
        child: AppField(
          label: 'Cihaz numarası',
          controller: c,
          big: true,
          autofocus: true,
          keyboard: TextInputType.number,
          onSubmitted: (_) => done(),
        ),
      );
    });
    return no != null && no >= 1 && no <= 999 ? no : null;
  }

  /// Oturumu yanındaki cihaza kurar: önce internetteyken taze bilet (cihaz oturuma eklenir),
  /// sonra cihazın ağında POST /api/event.
  Future<void> _loadToDevice(Map<String, dynamic> lesson) async {
    final id = lesson['id'] as String;
    final no = await _askDeviceNo();
    if (no == null || !mounted) return;
    _lastDeviceNo = no;
    setState(() => _loadingId = id);
    ({bool ok, String text}) out;
    try {
      final t = await backend.deviceTicket(id, no);
      final d = Map<String, dynamic>.from(t['device'] as Map);
      final name =
          (d['ssid'] as String?) ?? 'burda-${no.toString().padLeft(3, '0')}';
      final r = await loadEvent(
        ssid: name,
        pass: (d['psk'] as String?) ?? _pass.text,
        ticket: Map<String, dynamic>.from(t['ticket'] as Map),
      );
      out = r.ok
          ? (
              ok: true,
              text:
                  '$name cihazına yüklendi (${(r.ms / 1000).toStringAsFixed(1)} sn). Öğrenciler bu cihaza bağlanacak.',
            )
          : (
              ok: false,
              text: '$name: ${r.reason != null ? _reason(r.reason!) : r.error}',
            );
    } on backend.CallError catch (e) {
      out = (ok: false, text: 'Olmadı: ${_reason(e.reason)}');
    } catch (e) {
      out = (ok: false, text: '$e');
    }
    if (!mounted) return;
    setState(() {
      _loadingId = null;
      _loaded[id] = out;
    });
    _refreshAfterHop(); // oturumun cihaz listesi değişti
  }

  /// Telefon cihazın ağından ev/okul ağına birkaç saniyede döner: listeyi aralıklarla yeniden iste.
  Future<void> _refreshAfterHop() async {
    for (final s in [1, 2, 3, 5, 8]) {
      await Future.delayed(Duration(seconds: s));
      if (!mounted) return;
      await _loadLessons(quiet: true);
      if (_lessonsNote == null) return;
    }
    if (!mounted) return;
    setState(
      () =>
          _lessonsNote = 'Liste yenilenemedi; internete dönünce ↻ ile yenile.',
    );
  }

  /// Öğrencinin telefonu hangi ağa geçecek: şu an yoklaması açık dersinin cihazı (öğretmen yükledi).
  /// Ders ya da cihaz yoksa (listede olmayan öğrenci, giriş yok) Cihaz bölümündeki elle ayar kullanılır.
  Future<({String ssid, String pass, String? note})> _target() async {
    final manual = (ssid: _ssid.text.trim(), pass: _pass.text, note: null);
    if (backend.user == null || _sid == null) return manual;
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      final open = (await backend.today()).attend.where(
        (e) => (e['openAt'] as int) <= now && now < (e['endAt'] as int),
      );
      for (final e in open) {
        for (final d in (e['devices'] as List).cast<Map>()) {
          if (d['ssid'] == null) continue;
          return (
            ssid: d['ssid'] as String,
            pass: (d['psk'] as String?) ?? _pass.text,
            note:
                '${(e['title'] as String?)?.split(' · ').first ?? e['courseId']} · ${d['ssid']}',
          );
        }
      }
      return (
        ssid: manual.ssid,
        pass: manual.pass,
        note: open.isEmpty
            ? 'Şu an yoklaması açık dersin yok; elle ayar: ${manual.ssid}'
            : 'Öğretmen dersi henüz bir cihaza yüklemedi; elle ayar: ${manual.ssid}',
      );
    } on backend.CallError {
      return manual; // internet yok: son çare elle ayar
    }
  }

  Future<void> _account(Future<String?> Function() job) async {
    setState(() => _accountBusy = true);
    String? note;
    try {
      note = await job();
    } on backend.CallError catch (e) {
      note = 'Olmadı: ${_reason(e.reason)}';
    } catch (e) {
      note = 'Olmadı: $e';
    }
    if (!mounted) return;
    setState(() {
      _accountBusy = false;
      if (note != null) _accountNote = note;
    });
  }

  /// Öğrenci numarasını hesaba bağlar, ardından telefonu eşleştirir.
  Future<void> _claimNo() => _account(() async {
    final r = await backend.claimStudentNo(_no.text.trim());
    setState(() => _sid = r['sid'] as String);
    final kicked = (r['signedOut'] as int? ?? 0) > 0;
    final paired = await _pairNote();
    return '${r['status'] == 'created' ? 'Yeni öğrenci kaydı açıldı' : 'Numara bağlandı'}'
        '${kicked ? ', önceki hesabın oturumu kapatıldı' : ''}. $paired';
  });

  Future<void> _pair() => _account(_pairNote);

  /// Telefonun anahtarını öğrenciye kaydeder (registerPhone). Önceki telefon kaldırılır (K18).
  /// Bu telefonun anahtarı daha önce kaldırılmışsa yeni anahtar üretilir.
  Future<String> _pairNote() async {
    Future<Map<String, dynamic>> register() async {
      final key = await phoneKey();
      return backend.registerPhone(base64.encode(key.point), 'deneme telefonu');
    }

    Map<String, dynamic> r;
    var fresh = false;
    try {
      r = await register();
    } on backend.CallError catch (e) {
      if (e.reason != 'removed') rethrow;
      await resetPhoneKey();
      fresh = true;
      r = await register();
    }
    final replaced = (r['replaced'] as int? ?? 0) > 0;
    return 'Bu telefon eşleşti (${(r['keyId'] as String).substring(0, 8)}…)'
        '${fresh ? ', yeni anahtarla' : ''}'
        '${replaced ? '; önceki telefon kaldırıldı' : ''}.';
  }

  /// Numarayı bu hesaptan ayırır. Önce bu telefon eski öğrenciden kaldırılır ve anahtarı silinir;
  /// yoksa yeni numarada telefon "başka öğrenciye kayıtlı" diye reddedilirdi.
  Future<void> _unlink() => _account(() async {
    final sid = _sid!;
    try {
      await backend.removePhone((await phoneKey()).id);
    } on backend.CallError catch (e) {
      if (e.reason != 'phone') rethrow; // bu telefon zaten bu öğrencide değil
    }
    await resetPhoneKey();
    await backend.unlinkSelf(sid);
    setState(() => _sid = null);
    return 'Numara ayrıldı. Doğru numarayı yaz.';
  });

  /// Bu telefonu kaldırır ve anahtarını siler; yeniden eşleşmek için yeni anahtar üretilir.
  Future<void> _unpair() => _account(() async {
    final key = await phoneKey();
    await backend.removePhone(key.id);
    await resetPhoneKey();
    return 'Bu telefon kaldırıldı. Makbuz vermek için yeniden eşleştir.';
  });

  // Makbuzu gönderir; gönderilen ya da kesin reddedilen makbuz telefondan çıkar.
  Future<void> _send(_Attempt a) async {
    final rc = a.receipt.receipt!;
    final sw = Stopwatch()..start();
    a.firstTry ??= DateTime.now();
    final s = await backend.submit(rc);
    a
      ..submit = s
      ..submitMs = sw.elapsedMilliseconds;
    if (!s.retry) await Receipts.remove(rc['nonce'] as String);
    if (_kicks.contains(s.reason)) await _signedOutBy(s.reason!);
  }

  // Bu ret sebepleri telefonun ya da hesabın artık bu öğrenciye bağlı olmadığını söyler (K18).
  static const _kicks = {'account', 'phone'};

  /// Bekleyen makbuzları gönderir. Ağ yoksa ilk geçici hatada durur, makbuzlar telefonda kalır.
  /// Zamanlayıcı, uygulamanın öne gelmesi, yeni makbuz sonrası kısa aralıklar ve Gönder düğmesi çağırır.
  Future<void> _flush({bool manual = false}) async {
    // _busy: yeni makbuz alınıp gönderiliyor; aynı makbuz iki yoldan birden gönderilmesin.
    if (_flushing || _busy || backend.user == null) return;
    final pending = await Receipts.all();
    if (pending.isEmpty) {
      if (manual) _toast('Bekleyen makbuz yok');
      return;
    }
    _flushing = true;
    var sent = 0, rejected = 0, kept = 0;
    String? lastReason;
    String? kicked;
    try {
      for (final rc in pending) {
        final sw = Stopwatch()..start();
        final s = await backend.submit(rc);
        // Ekrandaki denemeyi de güncelle.
        for (final a in _history.where(
          (a) => a.receipt.receipt?['nonce'] == rc['nonce'],
        )) {
          a
            ..submit = s
            ..submitMs = sw.elapsedMilliseconds;
          if (s.ok && a.firstTry != null) {
            a.retriedAfterMs = DateTime.now()
                .difference(a.firstTry!)
                .inMilliseconds;
          }
        }
        if (s.retry) {
          kept = pending.length - sent - rejected;
          lastReason = s.reason;
          break;
        }
        await Receipts.remove(rc['nonce'] as String);
        if (s.ok) {
          sent++;
        } else {
          rejected++;
          kicked ??= _kicks.contains(s.reason) ? s.reason : null;
        }
      }
    } finally {
      _flushing = false;
    }
    if (sent + rejected > 0 || manual) {
      final t = TimeOfDay.now();
      _autoNote =
          '${manual ? 'Gönder' : 'Otomatik'} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}: '
          'gönderildi $sent, reddedildi $rejected, bekliyor $kept'
          '${lastReason == null ? '' : ' ($lastReason)'}';
      if (manual) _toast(_autoNote!);
    }
    if (mounted) setState(() {});
    _refreshPending();
    if (kicked != null) await _signedOutBy(kicked);
  }

  // Yeni makbuz gönderilemediyse kısa aralıklarla tekrar dene: telefon ev WiFi'sine birkaç saniyede döner.
  Future<void> _retrySoon() async {
    for (final s in [1, 2, 3, 5, 8]) {
      await Future.delayed(Duration(seconds: s));
      if (!mounted) return;
      await _flush();
      if ((await Receipts.all()).isEmpty) return;
    }
  }

  Future<void> _run() async {
    setState(() => _busy = true);
    final target = await _target();
    if (target.note != null) _autoNote = target.note;
    final a = _Attempt(await getReceipt(ssid: target.ssid, pass: target.pass));
    if (!mounted) return;
    // Kart göndermeden önce listede olsun: sonradan otomatik gönderilirse o da güncellenir.
    setState(() => _history.insert(0, a));
    if (a.receipt.ok && backend.user != null) await _send(a);
    if (!mounted) return;
    setState(() => _busy = false);
    _refreshPending();
    if (a.submit?.retry ?? false) _retrySoon();
  }

  String _line(_Attempt a) {
    final r = a.receipt;
    final steps = r.steps.entries.map((e) => '${e.key} ${e.value}').join(', ');
    final outcome = r.ok
        ? 'makbuz ${(r.receipt!['tag'] as String).substring(0, 8)}'
        : (r.error ?? '');
    final hello = r.helloAttempts > 0 ? ' | hello ${_attempts(r)}' : '';
    final s = a.submit;
    final sent = s == null
        ? ''
        : ' | gönder ${a.submitMs} ms: ${s.status ?? 'red ${s.reason}'}';
    return '$outcome | $steps ms$hello$sent';
  }

  void _toast(String s) {
    if (mounted) toast(context, s);
  }

  void _copyHistory() {
    Clipboard.setData(
      ClipboardData(text: _history.reversed.map(_line).join('\n')),
    );
    _toast('Denemeler kopyalandı');
  }

  // Makbuzları telefonun açık anahtarıyla birlikte dışa ver: seed betiği telefonu öğrenciye bu anahtarla kaydeder.
  Future<void> _copyKey() async {
    final key = await phoneKey();
    final data = {
      'pubKey': base64.encode(key.point),
      'phoneKeyId': key.id,
      'receipts': await Receipts.all(),
    };
    await Clipboard.setData(ClipboardData(text: jsonEncode(data)));
    _toast('Açık anahtar ve makbuzlar kopyalandı');
  }

  Future<void> _clearReceipts() async {
    await Receipts.clear();
    _refreshPending();
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = backend.user != null;
    return AppPage(
      children: [
        BackRow(
          trailing: _history.isEmpty
              ? null
              : LinkText('Denemeleri kopyala', onTap: _copyHistory),
        ),
        const Lead(
          'Geliştirici',
          'Makbuz adımlarını ve cihazı elle dener. Yoklama Bugün ekranından verilir.',
        ),
        if (!signedIn || _student) _receiptCard(signedIn),
        if (_history.firstOrNull case final last?) _ResultCard(attempt: last),
        if (_history.length > 1)
          BoxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Önceki denemeler', style: T.title),
                for (final a in _history.skip(1))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(_line(a), style: T.meta),
                  ),
              ],
            ),
          ),
        if (signedIn && _staff) ..._teacher(),
        _Fold(
          'Cihaz (elle)',
          'Normalde ağ, öğretmenin yüklediği cihazdan gelir',
          children: [
            AppField(label: 'Ağ adı', controller: _ssid, icon: 'wifi'),
            AppField(label: 'Ağ şifresi', controller: _pass, icon: 'lock'),
          ],
        ),
        if (signedIn) _accountFold() else _loginFold(),
      ],
    );
  }

  /// Yoklama ver ve telefonda bekleyen makbuzlar.
  Widget _receiptCard(bool signedIn) => BoxCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text('$_pending', style: T.numeral),
            const SizedBox(width: 10),
            Expanded(child: Text('bekleyen makbuz', style: T.body)),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          _autoNote ??
              'Bağlantı gelince kendiliğinden gönderilir (48 saat geçerli)',
          style: T.meta,
        ),
        const SizedBox(height: 14),
        BButton(
          'Yoklama ver',
          busy: _busy,
          busyLabel: 'Deneniyor…',
          onPressed: _run,
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            if (_pending > 0 && signedIn)
              _small('Gönder', () => _flush(manual: true)),
            _small('Anahtarı kopyala', _copyKey),
            if (_pending > 0) _small('Makbuzları sil', _clearReceipts),
          ],
        ),
      ],
    ),
  );

  Widget _small(String label, VoidCallback? onPressed) => BButton(
    label,
    kind: BKind.ghost,
    small: true,
    onPressed: _accountBusy ? null : onPressed,
  );

  Widget _loginFold() => _Fold(
    'Sunucu ve giriş',
    _backendState ?? 'Giriş yok: makbuz telefonda bekler',
    open: true,
    children: [
      Seg(
        items: const ['Gerçek proje', 'Emulator (Mac)'],
        selected: _emulator ? 1 : 0,
        onChanged: (i) => setState(() {
          _emulator = i == 1;
          // Emulator'ün test hesabı; gerçek projede kendi hesabını aç.
          _email.text = _emulator ? 'ogrenci@burda.test' : '';
          _password.text = _emulator ? 'burda-test-1234' : '';
        }),
      ),
      if (_emulator)
        AppField(
          label: 'Mac\'in adresi (aynı WiFi)',
          controller: _host,
          icon: 'globe',
          keyboard: TextInputType.url,
        ),
      AppField(
        label: 'E-posta',
        controller: _email,
        icon: 'mail',
        keyboard: TextInputType.emailAddress,
      ),
      AppField(
        label: 'Şifre (en az 6 karakter)',
        controller: _password,
        icon: 'lock',
        obscure: !_emulator,
      ),
      BButton('Giriş yap', onPressed: _signIn),
      BButton(
        'Hesap aç',
        kind: BKind.ghost,
        onPressed: () => _signIn(create: true),
      ),
    ],
  );

  Widget _accountFold() => _Fold(
    'Hesap',
    [
      if (_roles.isNotEmpty) _roles.map((r) => _roleNames[r] ?? r).join(' · '),
      if (_sid != null) 'Öğrenci: ${maskNo(_sid!.replaceFirst('n-', ''))}',
      _backendState ?? backend.serverName,
    ].join(' · '),
    open: true,
    children: [
      if (_student && _sid == null) ...[
        AppField(
          label: 'Öğrenci numarası',
          controller: _no,
          big: true,
          keyboard: TextInputType.number,
        ),
        BButton('Numarayı bağla', busy: _accountBusy, onPressed: _claimNo),
      ],
      if (_accountNote != null) Text(_accountNote!, style: T.meta),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          if (_sid != null) ...[
            _small('Telefonu eşleştir', _pair),
            _small('Bu telefonu kaldır', _unpair),
            _small('Numarayı ayır', _unlink),
          ],
          _small('Çıkış yap', () => _signedOutBy('signout')),
        ],
      ),
    ],
  );

  /// Öğretmen bölümü: bugünkü dersler, her birinde "Cihaza yükle".
  List<Widget> _teacher() {
    final lessons = _lessons ?? const [];
    return [
      SectionTitle(
        'Bugünkü derslerim',
        trailing: LinkText(
          'Yenile',
          onTap: _loadingId == null ? _loadLessons : null,
        ),
      ),
      if (_lessonsNote != null) Text(_lessonsNote!, style: T.meta),
      if (_lessons != null && lessons.isEmpty)
        Text('Bugün yüklenecek dersin yok.', style: T.body),
      for (final l in lessons)
        BoxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${(l['title'] as String?)?.split(' · ').first ?? l['courseId']}'
                '${l['kind'] == 'makeup' ? ' · telafi' : ''}',
                style: T.item,
              ),
              Text(
                '${_hmOf(l['startAt'])}–${_hmOf(l['endAt'])} · ${l['roomId'] ?? ''} · '
                '${(l['devices'] as List).map((d) => d['ssid'] ?? d['deviceId']).join(', ').ifEmpty('henüz cihaz yüklenmedi')}',
                style: T.meta,
              ),
              const SizedBox(height: 12),
              BButton(
                'Cihaza yükle',
                kind: BKind.ghost,
                icon: 'download',
                busy: _loadingId == l['id'],
                busyLabel: 'Yükleniyor…',
                onPressed: _loadingId == null ? () => _loadToDevice(l) : null,
              ),
              if (_loaded[l['id']] case final r?)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(r.text, style: T.meta.on(r.ok ? C.okInk : C.bad)),
                ),
            ],
          ),
        ),
    ];
  }
}

/// Açılıp kapanan bölüm: başlık ve özet hep görünür. İçindekiler kartın altında durur (beyaz alan beyaz kartta kaybolur).
class _Fold extends StatefulWidget {
  // Anahtar: rol okununca listeye kart girer, açık/kapalı hâli yanındakine geçmesin.
  _Fold(this.title, this.sub, {required this.children, this.open = false})
    : super(key: ValueKey(title));
  final String title;
  final String sub;
  final List<Widget> children;
  final bool open;
  @override
  State<_Fold> createState() => _FoldState();
}

class _FoldState extends State<_Fold> {
  late bool _open = widget.open;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      BoxCard(
        onTap: () => setState(() => _open = !_open),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(widget.title, style: T.title),
                  const SizedBox(height: 2),
                  Text(widget.sub, style: T.meta),
                ],
              ),
            ),
            const SizedBox(width: 8),
            RotatedBox(
              quarterTurns: _open ? 2 : 0,
              child: const BIcon('down', size: 18, color: C.ctl),
            ),
          ],
        ),
      ),
      if (_open)
        for (final c in widget.children) ...[const SizedBox(height: 12), c],
    ],
  );
}

String _hmOf(Object? ms) {
  final t = DateTime.fromMillisecondsSinceEpoch(ms as int);
  return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

const _roleNames = {
  'inst_admin': 'Kurum yöneticisi',
  'dept_admin': 'Bölüm yöneticisi',
  'instructor': 'Öğretmen',
  'advisor': 'Danışman',
  'student': 'Öğrenci',
};

const _reasons = {
  // cihaz
  'key': 'Cihazın anahtarı yok ya da yenilenmiş',
  'clock': 'Cihazın saati ayarlı değil ya da ileride',
  'nonce': 'Süre doldu, tekrar dene',
  'event': 'Ders yok, değişti ya da iptal',
  'phoneKeyId': 'Telefon anahtarı geçersiz',
  'phoneSig': 'İmza geçersiz',
  // backend
  'auth': 'Giriş yapılmamış',
  'role': 'Hesap öğrenci olarak tanımlı değil',
  'expired': 'Makbuzun süresi doldu (48 sa)',
  'device': 'Cihaz bu derste değil ya da devre dışı',
  'tag': 'Makbuz bu cihazdan değil',
  'phone': 'Bu telefon artık hesabına bağlı değil',
  'sig': 'Telefon imzası tutmuyor',
  'window': 'Yoklama penceresi dışında',
  'account': 'Numara başka bir hesaba bağlandı',
  'signout': 'çıkış yapıldı',
  // hesap ve telefon
  'already-linked': 'Bu hesap başka bir öğrenci numarasına bağlı',
  'format:no': 'Numara geçerli değil',
  'duplicate': 'Bu numarada iki öğrenci var; bölümüne başvur',
  'inst': 'Hesap başka bir üniversiteye bağlı',
  'taken': 'Bu telefon başka bir öğrenciye kayıtlı',
  'removed': 'Bu telefonun anahtarı kaldırılmış',
  'student': 'Öğrenci kaydı bulunamadı',
  // Cihaza yükle (deviceTicket ve cihazın POST /api/event'i)
  'device-no': 'Bu numarada cihaz yok; etiketteki numarayı kontrol et',
  'format:deviceNo': 'Cihaz numarası 1 ile 999 arasında olmalı',
  'ended': 'Ders bitmiş ya da iptal edilmiş',
  'stale': 'Bilet eskidi ya da daha yenisi yüklenmiş; tekrar dene',
  'kv': 'Cihazın anahtarı yenilenmiş; cihaz yeniden kurulmalı',
  'format:eventId': 'Oturum kimliği geçersiz',
};

String _reason(String r) => _reasons[r] ?? r;

class _ResultCard extends StatelessWidget {
  const _ResultCard({required this.attempt});
  final _Attempt attempt;

  @override
  Widget build(BuildContext context) {
    final r = attempt.receipt;
    final s = attempt.submit;
    // Her adımın kendi süresi; gönderme ayrı ölçülür.
    final deltas = <(String, int)>[];
    var prev = 0;
    for (final e in r.steps.entries) {
      deltas.add((e.key, e.value - prev));
      prev = e.value;
    }
    if (attempt.submitMs != null) {
      final later = attempt.retriedAfterMs;
      deltas.add((
        later == null
            ? 'gönder'
            : 'gönder (${(later / 1000).toStringAsFixed(1)} sn sonra yeniden)',
        attempt.submitMs!,
      ));
    }
    final rc = r.receipt;
    final at = rc == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(rc['deviceTime'] as int);
    final title = switch (s?.status) {
      'ok' => 'Burda!',
      'unlisted' => 'Listede yoksun',
      'already' => 'Zaten kayıtlısın',
      _ => r.ok ? 'Makbuz alındı' : 'Bağlanamadı',
    };
    final rejected = s != null && !s.ok && !s.retry;
    Widget row(String name, String value) => Row(
      children: [
        Expanded(child: Text(name, style: T.body)),
        Text(value, style: t(15, w: FontWeight.w700, num: true)),
      ],
    );
    final notes = [
      if (rc != null) '${rc['eventId']} · ${_hm(at!)} · ${rc['timeSource']}',
      if (rc != null && s == null) 'Makbuz telefonda bekliyor (giriş yok).',
      if (s != null && s.ok) 'Kaydın panelde.',
      if (s != null && s.retry)
        'Gönderilemedi, telefonda bekliyor: ${_reason(s.reason!)}',
      if (rejected) 'Reddedildi: ${_reason(s.reason!)}',
      if (r.reason != null) _reason(r.reason!),
      ?r.error,
    ];
    return BoxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: T.h2.on(!r.ok || rejected ? C.bad : C.ink)),
          for (final n in notes) Text(n, style: T.meta),
          const SizedBox(height: 12),
          for (final (name, ms) in deltas)
            row(
              name == 'hello' && r.helloAttempts > 1
                  ? 'hello (${r.helloAttempts} deneme)'
                  : name,
              '+$ms ms',
            ),
          // hello hiç cevap almadıysa satırı yoktur; deneme sayısı burada görünür.
          if (r.helloAttempts > 0 && !r.steps.containsKey('hello'))
            Text(
              'hello: ${r.helloAttempts} denemede cevap gelmedi',
              style: T.meta,
            ),
          if (r.helloAttempts > 1)
            Text('İlk hello hatası: ${r.helloFirstError}', style: T.meta),
          const SizedBox(height: 10),
          const SizedBox(height: 1, child: ColoredBox(color: C.line)),
          const SizedBox(height: 10),
          row('Toplam', '${r.totalMs + (attempt.submitMs ?? 0)} ms'),
        ],
      ),
    );
  }
}

String _hm(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

String _attempts(ReceiptResult r) => r.helloAttempts == 1
    ? '1 deneme'
    : '${r.helloAttempts} deneme, ilk hata: ${r.helloFirstError}';

String _authError(String code) =>
    const {
      'invalid-email': 'E-posta geçersiz',
      'invalid-credential': 'E-posta ya da şifre yanlış',
      'wrong-password': 'E-posta ya da şifre yanlış',
      'user-not-found': 'Bu e-postayla hesap yok; Hesap aç',
      'email-already-in-use': 'Bu e-postayla hesap var; Giriş yap',
      'weak-password': 'Şifre en az 6 karakter olmalı',
      'network-request-failed': 'İnternet yok',
      'operation-not-allowed': 'E-posta ile giriş projede kapalı',
    }[code] ??
    code;
