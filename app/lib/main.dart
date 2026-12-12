import 'dart:async';
import 'dart:convert';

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
  final _host = TextEditingController(text: '192.168.5.102');
  final _email = TextEditingController(text: 'ogrenci@burda.test');
  final _password = TextEditingController(text: 'burda-test-1234');
  bool _busy = false;
  int _pending = 0;
  String? _backendState;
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
    if (state == AppLifecycleState.resumed) _flush();
  }

  Future<void> _refreshPending() async {
    final n = (await Receipts.all()).length;
    if (mounted) setState(() => _pending = n);
  }

  Future<void> _signIn() async {
    setState(() => _backendState = 'bağlanıyor…');
    try {
      await backend.connectEmulator(_host.text.trim());
      await backend.signIn(_email.text.trim(), _password.text);
      setState(() => _backendState = 'giriş yapıldı: ${backend.user?.email}');
    } catch (e) {
      setState(() => _backendState = 'giriş olmadı: $e');
    }
  }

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
  }

  /// Bekleyen makbuzları gönderir. Ağ yoksa ilk geçici hatada durur, makbuzlar telefonda kalır.
  /// Zamanlayıcı, uygulamanın öne gelmesi, yeni makbuz sonrası kısa aralıklar ve Gönder düğmesi çağırır.
  Future<void> _flush({bool manual = false}) async {
    if (_flushing || backend.user == null) return;
    final pending = await Receipts.all();
    if (pending.isEmpty) {
      if (manual) _toast('Bekleyen makbuz yok');
      return;
    }
    _flushing = true;
    var sent = 0, rejected = 0, kept = 0;
    String? lastReason;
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
    if (a.receipt.ok && backend.user != null) await _send(a);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _history.insert(0, a);
    });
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
        padding: const EdgeInsets.all(16),
        children: [
          ExpansionTile(
            title: const Text('Cihaz'),
            tilePadding: EdgeInsets.zero,
            children: [
              TextField(
                controller: _ssid,
                decoration: const InputDecoration(labelText: 'Ağ adı'),
              ),
              TextField(
                controller: _pass,
                decoration: const InputDecoration(labelText: 'Şifre'),
              ),
            ],
          ),
          ExpansionTile(
            title: const Text('Sunucu (emulator)'),
            subtitle: Text(
              _backendState ?? 'giriş yok: makbuz telefonda bekler',
            ),
            tilePadding: EdgeInsets.zero,
            initiallyExpanded: !signedIn,
            children: [
              TextField(
                controller: _host,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Mac\'in adresi (aynı WiFi)',
                ),
              ),
              TextField(
                controller: _email,
                decoration: const InputDecoration(labelText: 'E-posta'),
              ),
              TextField(
                controller: _password,
                decoration: const InputDecoration(labelText: 'Şifre'),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton(
                  onPressed: signedIn ? null : _signIn,
                  child: const Text('Bağlan ve giriş yap'),
                ),
              ),
            ],
          ),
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
  'phone': 'Bu telefon hesabına kayıtlı değil',
  'sig': 'Telefon imzası tutmuyor',
  'window': 'Yoklama penceresi dışında',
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
