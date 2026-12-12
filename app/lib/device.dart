import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

// Sınıftaki burda cihazıyla Faz 0 yoklama protokolü (firmware/README.md).
// Bağlanma ve anahtar platform kanalındadır: Android WifiNetworkSpecifier + Keystore,
// iOS NEHotspotConfiguration + Secure Enclave.

const _wifi = MethodChannel('burda/wifi');
const _key = MethodChannel('burda/key');
const _base = 'http://192.168.4.1';

class CheckinResult {
  CheckinResult({required this.steps, this.status, this.reason, this.response, this.error});

  /// Adım adı → başından itibaren geçen ms.
  final Map<String, int> steps;
  final String? status; // ok | already | error
  final String? reason;
  final Map<String, dynamic>? response;
  final String? error;

  bool get ok => status == 'ok' || status == 'already';
  int get totalMs => steps.values.isEmpty ? 0 : steps.values.last;
}

class CheckinError implements Exception {
  CheckinError(this.step, this.message);
  final String step;
  final String message;
  @override
  String toString() => '$step: $message';
}

Future<CheckinResult> checkin({
  required String ssid,
  required String pass,
  required String studentId,
  bool signed = true,
}) async {
  final sw = Stopwatch()..start();
  final steps = <String, int>{};
  void mark(String name) => steps[name] = sw.elapsedMilliseconds;

  try {
    try {
      await _wifi.invokeMethod('connect', {'ssid': ssid, 'pass': pass, 'timeoutMs': 15000});
    } on PlatformException catch (e) {
      throw CheckinError('ağ', e.message ?? e.code);
    }
    mark('ağ');

    // İlk istekte iOS yerel ağ iznini sorar, DHCP de bitmemiş olabilir: kısa aralıklarla dene.
    final hello = await _retry(const Duration(seconds: 10), () => _get('/api/hello'));
    mark('hello');

    final body = <String, dynamic>{
      'studentId': studentId,
      'eventId': hello['eventId'],
      'nonce': hello['nonce'],
      'clientTime': DateTime.now().millisecondsSinceEpoch,
    };
    if (signed) {
      try {
        final pub = await _key.invokeMethod<Uint8List>('publicKey');
        final msg = '${hello['deviceId']}|${body['eventId']}|${body['nonce']}|${body['clientTime']}';
        final sig = await _key.invokeMethod<Uint8List>('sign', {'data': Uint8List.fromList(utf8.encode(msg))});
        body['pubKey'] = base64.encode(pub!);
        body['sig'] = base64.encode(sig!);
      } on PlatformException catch (e) {
        throw CheckinError('imza', e.message ?? e.code);
      }
      mark('imza');
    }

    final res = await _post('/api/checkin', body);
    mark('checkin');
    return CheckinResult(steps: steps, status: res['status'], reason: res['reason'], response: res);
  } on CheckinError catch (e) {
    return CheckinResult(steps: steps, error: e.toString());
  } catch (e) {
    return CheckinResult(steps: steps, error: e.toString());
  } finally {
    await _wifi.invokeMethod('release');
  }
}

Future<Map<String, dynamic>> _retry(Duration limit, Future<Map<String, dynamic>> Function() f) async {
  final end = DateTime.now().add(limit);
  Object? last;
  while (DateTime.now().isBefore(end)) {
    try {
      return await f();
    } catch (e) {
      last = e;
      await Future.delayed(const Duration(milliseconds: 300));
    }
  }
  throw CheckinError('hello', '$last');
}

Future<Map<String, dynamic>> _get(String path) => _send('GET', path, null);

Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body) async {
  try {
    return await _send('POST', path, body);
  } catch (e) {
    throw CheckinError('checkin', '$e');
  }
}

Future<Map<String, dynamic>> _send(String method, String path, Map<String, dynamic>? body) async {
  // Her istekte yeni istemci: Android'de ağ bağlandıktan sonra açılan soket o ağdan çıkar.
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
  try {
    final req = await client.openUrl(method, Uri.parse('$_base$path'));
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
    }
    final res = await req.close().timeout(const Duration(seconds: 5));
    final text = await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 5));
    return jsonDecode(text) as Map<String, dynamic>;
  } finally {
    client.close(force: true);
  }
}
