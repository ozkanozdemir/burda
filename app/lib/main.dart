import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'backend.dart' as backend;
import 'device.dart';

// Faz 2 test uygulaması: cihazdan makbuz al, telefonda sakla, submitCheckin'e gönder, süreleri göster.
// Backend şimdilik Mac'teki Firebase emulator'ü. Asıl ekranlar Faz 4'te (design/index.html).

void main() => runApp(const BurdaApp());

class BurdaApp extends StatelessWidget {
  const BurdaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'burda',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF1F6F5C),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorSchemeSeed: const Color(0xFF1F6F5C),
        brightness: Brightness.dark,
        useMaterial3: true,
      ),
      home: const TestPage(),
    );
  }
}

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
  final _host = TextEditingController(text: '192.168.5.102');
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
  final _history = <_Attempt>[];
  Timer? _timer;
  bool _flushing = false;
  String? _autoNote;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshPending();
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
      if (_sid != null && c['sid'] != _sid) await _signedOutBy('account');
    } catch (_) {
      await _signedOutBy('account');
    }
  }

  /// Başka hesap ya da başka telefon bağlandı: bu telefondaki oturumu kapat (K18).
  Future<void> _signedOutBy(String reason) async {
    await backend.signOut();
    if (!mounted) return;
    setState(() {
      _sid = null;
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
    setState(() => _sid = c['sid'] as String?);
    if (_sid != null) await _pair();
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
    final a = _Attempt(
      await getReceipt(ssid: _ssid.text.trim(), pass: _pass.text),
    );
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

  void _toast(String s) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));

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

  // Klavye, alanın dışına dokununca (düğmeler dahil) ya da liste kaydırılınca kapanır.
  void _hideKeyboard(PointerDownEvent _) =>
      FocusManager.instance.primaryFocus?.unfocus();

  @override
  Widget build(BuildContext context) {
    final last = _history.isEmpty ? null : _history.first;
    final signedIn = backend.user != null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('burda · Faz 2'),
        actions: [
          if (_history.isNotEmpty)
            IconButton(
              onPressed: _copyHistory,
              icon: const Icon(Icons.copy),
              tooltip: 'Denemeleri kopyala',
            ),
        ],
      ),
      body: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.all(16),
        children: [
          ExpansionTile(
            title: const Text('Cihaz'),
            tilePadding: EdgeInsets.zero,
            children: [
              TextField(
                onTapOutside: _hideKeyboard,
                controller: _ssid,
                decoration: const InputDecoration(labelText: 'Ağ adı'),
              ),
              TextField(
                onTapOutside: _hideKeyboard,
                controller: _pass,
                decoration: const InputDecoration(labelText: 'Şifre'),
              ),
            ],
          ),
          ExpansionTile(
            title: const Text('Sunucu ve giriş'),
            subtitle: Text(
              _backendState ?? 'giriş yok: makbuz telefonda bekler',
            ),
            tilePadding: EdgeInsets.zero,
            initiallyExpanded: !signedIn,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Emulator (Mac)'),
                subtitle: Text(
                  _emulator
                      ? 'demo-burda, aynı WiFi'
                      : 'Gerçek proje: burda-yoklama',
                ),
                value: _emulator,
                onChanged: signedIn
                    ? null
                    : (v) => setState(() {
                        _emulator = v;
                        // Emulator'ün test hesabı; gerçek projede kendi hesabını aç.
                        _email.text = v ? 'ogrenci@burda.test' : '';
                        _password.text = v ? 'burda-test-1234' : '';
                      }),
              ),
              if (_emulator)
                TextField(
                  onTapOutside: _hideKeyboard,
                  controller: _host,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'Mac\'in adresi (aynı WiFi)',
                  ),
                ),
              TextField(
                onTapOutside: _hideKeyboard,
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                decoration: const InputDecoration(labelText: 'E-posta'),
              ),
              TextField(
                onTapOutside: _hideKeyboard,
                controller: _password,
                obscureText: !_emulator,
                decoration: const InputDecoration(
                  labelText: 'Şifre (en az 6 karakter)',
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: signedIn ? null : _signIn,
                    child: const Text('Giriş yap'),
                  ),
                  OutlinedButton(
                    onPressed: signedIn ? null : () => _signIn(create: true),
                    child: const Text('Hesap aç'),
                  ),
                ],
              ),
            ],
          ),
          if (signedIn) ...[
            const SizedBox(height: 8),
            Text('Hesap', style: Theme.of(context).textTheme.titleSmall),
            if (_sid == null) ...[
              TextField(
                onTapOutside: _hideKeyboard,
                controller: _no,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Öğrenci numarası',
                ),
              ),
              const SizedBox(height: 8),
              FilledButton.tonal(
                onPressed: _accountBusy ? null : _claimNo,
                child: const Text('Numarayı bağla'),
              ),
            ] else ...[
              Text('Öğrenci: $_sid'),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: _accountBusy ? null : _pair,
                    child: const Text('Telefonu eşleştir'),
                  ),
                  OutlinedButton(
                    onPressed: _accountBusy ? null : _unpair,
                    child: const Text('Bu telefonu kaldır'),
                  ),
                  OutlinedButton(
                    onPressed: _accountBusy ? null : _unlink,
                    child: const Text('Numarayı ayır'),
                  ),
                ],
              ),
            ],
            if (_accountNote != null)
              Text(_accountNote!, style: Theme.of(context).textTheme.bodySmall),
            TextButton(
              onPressed: () => _signedOutBy('signout'),
              child: const Text('Çıkış yap'),
            ),
          ],
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _busy ? null : _run,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(64),
            ),
            child: _busy
                ? const SizedBox.square(
                    dimension: 24,
                    child: CircularProgressIndicator(strokeWidth: 3),
                  )
                : const Text('Yoklama ver', style: TextStyle(fontSize: 20)),
          ),
          if (last != null) ...[
            const SizedBox(height: 16),
            _ResultCard(attempt: last),
          ],
          const SizedBox(height: 16),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.receipt_long),
            title: Text('Telefonda bekleyen makbuz: $_pending'),
            subtitle: Text(
              _autoNote ??
                  'Bağlantı gelince kendiliğinden gönderilir (48 saat geçerli)',
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_pending > 0 && signedIn)
                  IconButton(
                    onPressed: () => _flush(manual: true),
                    icon: const Icon(Icons.send),
                    tooltip: 'Gönder',
                  ),
                IconButton(
                  onPressed: _copyKey,
                  icon: const Icon(Icons.copy_all),
                  tooltip: 'Anahtarı ve makbuzları kopyala',
                ),
                if (_pending > 0)
                  IconButton(
                    onPressed: _clearReceipts,
                    icon: const Icon(Icons.delete_outline),
                    tooltip: 'Makbuzları sil',
                  ),
              ],
            ),
          ),
          if (_history.length > 1) ...[
            const SizedBox(height: 8),
            Text(
              'Önceki denemeler',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            for (final a in _history.skip(1))
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  _line(a),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
        ],
      ),
    );
  }
}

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
};

String _reason(String r) => _reasons[r] ?? r;

class _ResultCard extends StatelessWidget {
  const _ResultCard({required this.attempt});
  final _Attempt attempt;

  @override
  Widget build(BuildContext context) {
    final r = attempt.receipt;
    final s = attempt.submit;
    final scheme = Theme.of(context).colorScheme;
    final small = Theme.of(context).textTheme.bodySmall;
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
    return Card(
      color: !r.ok || rejected
          ? scheme.errorContainer
          : scheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.headlineSmall),
            if (rc != null)
              Text('${rc['eventId']} · ${_hm(at!)} · ${rc['timeSource']}'),
            if (rc != null && s == null)
              Text('Makbuz telefonda bekliyor (giriş yok).', style: small),
            if (s != null && s.ok) Text('Kaydın panelde.', style: small),
            if (s != null && s.retry)
              Text(
                'Gönderilemedi, telefonda bekliyor: ${_reason(s.reason!)}',
                style: small,
              ),
            if (rejected) Text('Reddedildi: ${_reason(s.reason!)}'),
            if (r.reason != null) Text(_reason(r.reason!)),
            if (r.error != null) Text(r.error!, style: small),
            const SizedBox(height: 12),
            for (final (name, ms) in deltas)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      name == 'hello' && r.helloAttempts > 1
                          ? 'hello (${r.helloAttempts} deneme)'
                          : name,
                    ),
                  ),
                  Text('+$ms ms'),
                ],
              ),
            // hello hiç cevap almadıysa satırı yoktur; deneme sayısı burada görünür.
            if (r.helloAttempts > 0 && !r.steps.containsKey('hello'))
              Text('hello: ${r.helloAttempts} denemede cevap gelmedi'),
            if (r.helloAttempts > 1)
              Text('İlk hello hatası: ${r.helloFirstError}', style: small),
            const Divider(),
            Row(
              children: [
                const Expanded(child: Text('Toplam')),
                Text('${r.totalMs + (attempt.submitMs ?? 0)} ms'),
              ],
            ),
          ],
        ),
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
