import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'device.dart';

// Faz 0 test uygulaması: tek dokunuşla cihaza bağlan, imzalı yoklama bırak, süreleri göster.
// Asıl öğrenci uygulamasının ekranları Faz 4'te (design/index.html).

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
  final _student = TextEditingController();
  final _ssid = TextEditingController(text: 'burda-TEST');
  final _pass = TextEditingController(text: 'burda-faz0');
  bool _signed = true;
  bool _busy = false;
  final _history = <CheckinResult>[];

  Future<void> _run() async {
    if (_student.text.trim().isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Öğrenci numarasını yaz')));
      return;
    }
    setState(() => _busy = true);
    final r = await checkin(
      ssid: _ssid.text.trim(),
      pass: _pass.text,
      studentId: _student.text.trim(),
      signed: _signed,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _history.insert(0, r);
    });
  }

  String _line(CheckinResult r) {
    final steps = r.steps.entries.map((e) => '${e.key} ${e.value}').join(', ');
    final outcome =
        r.error ?? '${r.status}${r.reason != null ? ' (${r.reason})' : ''}';
    final verify = r.response?['verifyMs'];
    final hello = r.helloAttempts > 0 ? ' | hello ${_attempts(r)}' : '';
    return '$outcome | $steps ms$hello${verify != null ? ' | cihazda doğrulama $verify ms' : ''}';
  }

  void _copy() {
    Clipboard.setData(
      ClipboardData(text: _history.reversed.map(_line).join('\n')),
    );
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Sonuçlar kopyalandı')));
  }

  @override
  Widget build(BuildContext context) {
    final last = _history.isEmpty ? null : _history.first;
    return Scaffold(
      appBar: AppBar(
        title: const Text('burda · Faz 0'),
        actions: [
          if (_history.isNotEmpty)
            IconButton(
              onPressed: _copy,
              icon: const Icon(Icons.copy),
              tooltip: 'Kopyala',
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _student,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Öğrenci numarası',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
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
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('İmzalı gönder'),
                value: _signed,
                onChanged: (v) => setState(() => _signed = v),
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
          if (_history.length > 1) ...[
            const SizedBox(height: 24),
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

class _ResultCard extends StatelessWidget {
  const _ResultCard({required this.result});
  final CheckinResult result;

  @override
  Widget build(BuildContext context) {
    final r = result;
    final scheme = Theme.of(context).colorScheme;
    final title = switch (r.status) {
      'ok' => 'Burda!',
      'already' => 'Zaten kayıtlısın',
      _ => 'Bağlanamadı',
    };
    final detail = r.error ?? r.reason;
    // Her adımın kendi süresi.
    final deltas = <(String, int)>[];
    var prev = 0;
    for (final e in r.steps.entries) {
      deltas.add((e.key, e.value - prev));
      prev = e.value;
    }
    return Card(
      color: r.ok ? scheme.primaryContainer : scheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.headlineSmall),
            if (detail != null) Text(detail),
            if (r.response?['recordNo'] != null)
              Text('Kayıt no ${r.response!['recordNo']}'),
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
              Text(
                'İlk hello hatası: ${r.helloFirstError}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            const Divider(),
            Row(
              children: [
                const Expanded(child: Text('Toplam')),
                Text('${r.totalMs} ms'),
              ],
            ),
            if (r.response?['verifyMs'] != null)
              Text('Cihazda doğrulama ${r.response!['verifyMs']} ms'),
          ],
        ),
      ),
    );
  }
}

String _attempts(CheckinResult r) => r.helloAttempts == 1
    ? '1 deneme'
    : '${r.helloAttempts} deneme, ilk hata: ${r.helloFirstError}';
