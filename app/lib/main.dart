import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'device.dart';

// Faz 1 test uygulaması: tek dokunuşla cihaza bağlan, makbuz al, telefonda sakla, süreleri göster.
// Makbuzu backend'e gönderme Faz 2'de (submitCheckin). Asıl ekranlar Faz 4'te (design/index.html).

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

class TestPage extends StatefulWidget {
  const TestPage({super.key});

  @override
  State<TestPage> createState() => _TestPageState();
}

class _TestPageState extends State<TestPage> {
  final _ssid = TextEditingController(text: 'burda-TEST');
  final _pass = TextEditingController(text: 'burda-faz0');
  bool _busy = false;
  int _pending = 0;
  final _history = <ReceiptResult>[];

  @override
  void initState() {
    super.initState();
    _refreshPending();
  }

  Future<void> _refreshPending() async {
    final n = (await Receipts.all()).length;
    if (mounted) setState(() => _pending = n);
  }

  Future<void> _run() async {
    setState(() => _busy = true);
    final r = await getReceipt(ssid: _ssid.text.trim(), pass: _pass.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _history.insert(0, r);
    });
    _refreshPending();
  }

  String _line(ReceiptResult r) {
    final steps = r.steps.entries.map((e) => '${e.key} ${e.value}').join(', ');
    final outcome = r.ok
        ? 'makbuz ${(r.receipt!['tag'] as String).substring(0, 8)}'
        : (r.error ?? '');
    final hello = r.helloAttempts > 0 ? ' | hello ${_attempts(r)}' : '';
    return '$outcome | $steps ms$hello';
  }

  void _toast(String s) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));

  void _copyHistory() {
    Clipboard.setData(
      ClipboardData(text: _history.reversed.map(_line).join('\n')),
    );
    _toast('Denemeler kopyalandı');
  }

  // Makbuzları telefonun açık anahtarıyla birlikte dışa ver: backend doğrulamasını elle denemek için.
  Future<void> _copyReceipts() async {
    final key = await phoneKey();
    final data = {
      'pubKey': base64.encode(key.point),
      'phoneKeyId': key.id,
      'receipts': await Receipts.all(),
    };
    await Clipboard.setData(ClipboardData(text: jsonEncode(data)));
    _toast('Makbuzlar ve açık anahtar kopyalandı');
  }

  Future<void> _clearReceipts() async {
    await Receipts.clear();
    _refreshPending();
  }

  @override
  Widget build(BuildContext context) {
    final last = _history.isEmpty ? null : _history.first;
    return Scaffold(
      appBar: AppBar(
        title: const Text('burda · Faz 1'),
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
            _ResultCard(result: last),
          ],
          const SizedBox(height: 16),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.receipt_long),
            title: Text('Telefonda bekleyen makbuz: $_pending'),
            subtitle: const Text('Backend\'e gönderme Faz 2\'de'),
            trailing: _pending == 0
                ? null
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        onPressed: _copyReceipts,
                        icon: const Icon(Icons.copy_all),
                        tooltip: 'Makbuzları kopyala',
                      ),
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
            for (final r in _history.skip(1))
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  _line(r),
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
  'key': 'Cihazın anahtarı yok',
  'clock': 'Cihazın saati ayarlı değil',
  'nonce': 'Süre doldu, tekrar dene',
  'event': 'Ders değişti, tekrar dene',
  'phoneKeyId': 'Telefon anahtarı geçersiz',
  'phoneSig': 'İmza geçersiz',
};

class _ResultCard extends StatelessWidget {
  const _ResultCard({required this.result});
  final ReceiptResult result;

  @override
  Widget build(BuildContext context) {
    final r = result;
    final scheme = Theme.of(context).colorScheme;
    final small = Theme.of(context).textTheme.bodySmall;
    // Her adımın kendi süresi.
    final deltas = <(String, int)>[];
    var prev = 0;
    for (final e in r.steps.entries) {
      deltas.add((e.key, e.value - prev));
      prev = e.value;
    }
    final rc = r.receipt;
    final at = rc == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(rc['deviceTime'] as int);
    return Card(
      color: r.ok ? scheme.primaryContainer : scheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              r.ok ? 'Makbuz alındı' : 'Bağlanamadı',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            if (rc != null) ...[
              Text('${rc['eventId']} · ${_hm(at!)} · ${rc['timeSource']}'),
              Text(
                'Telefonda bekliyor. Etiket ${(rc['tag'] as String).substring(0, 8)}…, anahtar kv${rc['kv']}',
                style: small,
              ),
            ],
            if (r.reason != null) Text(_reasons[r.reason] ?? r.reason!),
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
                Text('${r.totalMs} ms'),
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
