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
  CheckinResult({
    required this.steps,
    this.status,
    this.reason,
    this.response,
    this.error,
    this.helloAttempts = 0,
    this.helloFirstError,
  });

  /// Adım adı → başından itibaren geçen ms.
  final Map<String, int> steps;
  final String? status; // ok | already | error
  final String? reason;
  final Map<String, dynamic>? response;
  final String? error;

  /// hello kaçıncı denemede cevap aldı (başarısızsa toplam deneme) ve ilk başarısız denemenin hatası.
  /// Hata türü gecikmenin kaynağını ayırır: arayüz hazır değilse bağlantı/yönlendirme hatası,
  /// yerel ağ izni bekleniyorsa iOS izin verilene dek soketi reddeder.
  final int helloAttempts;
  final String? helloFirstError;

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
  var attempts = 0;
  String? firstError;
  CheckinResult result({
    String? status,
    String? reason,
    Map<String, dynamic>? response,
    String? error,
  }) => CheckinResult(
    steps: steps,
    status: status,
    reason: reason,
    response: response,
    error: error,
    helloAttempts: attempts,
    helloFirstError: firstError,
  );

  try {
    try {
      await _wifi.invokeMethod('connect', {
        'ssid': ssid,
        'pass': pass,
        'timeoutMs': 15000,
      });
    } on PlatformException catch (e) {
      throw CheckinError('ağ', e.message ?? e.code);
    }
    mark('ağ');

    // İlk istekte iOS yerel ağ iznini sorar, DHCP de bitmemiş olabilir: kısa aralıklarla dene.
    Map<String, dynamic>? hello;
    final end = DateTime.now().add(const Duration(seconds: 10));
    Object? last;
    while (hello == null && DateTime.now().isBefore(end)) {
      attempts++;
      try {
        hello = await _get('/api/hello');
      } catch (e) {
        last = e;
        firstError ??= _short(e);
        await Future.delayed(const Duration(milliseconds: 300));
      }
    }
    if (hello == null) throw CheckinError('hello', '$last');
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
        final msg =
            '${hello['deviceId']}|${body['eventId']}|${body['nonce']}|${body['clientTime']}';
        final sig = await _key.invokeMethod<Uint8List>('sign', {
          'data': Uint8List.fromList(utf8.encode(msg)),
        });
        body['pubKey'] = base64.encode(pub!);
        body['sig'] = base64.encode(sig!);
      } on PlatformException catch (e) {
        throw CheckinError('imza', e.message ?? e.code);
      }
      mark('imza');
    }

    final res = await _post('/api/checkin', body);
    mark('checkin');
    return result(status: res['status'], reason: res['reason'], response: res);
  } catch (e) {
    return result(error: e.toString());
  } finally {
    await _wifi.invokeMethod('release');
  }
}

// "SocketException: No route to host (OS Error: No route to host, errno = 65), address = …" → "No route to host (errno 65)"
String _short(Object e) {
  if (e is SocketException) {
    final os = e.osError;
    return os != null ? '${os.message} (errno ${os.errorCode})' : e.message;
  }
  if (e is TimeoutException) return 'zaman aşımı';
  return e.toString();
}

// hello kısa zaman aşımıyla tekrarlanır: sınıfta bağlantı ~50 ms'de kurulur, iOS'ta arayüz
// IP alana kadar bekleyen bir deneme 2 sn boşa gidiyordu.
Future<Map<String, dynamic>> _get(String path) =>
    _send('GET', path, null, connectTimeout: const Duration(milliseconds: 500));

Future<Map<String, dynamic>> _post(
  String path,
  Map<String, dynamic> body,
) async {
  try {
    return await _send('POST', path, body);
  } catch (e) {
    throw CheckinError('checkin', '$e');
  }
}

Future<Map<String, dynamic>> _send(
  String method,
  String path,
  Map<String, dynamic>? body, {
  Duration connectTimeout = const Duration(seconds: 2),
}) async {
  // Her istekte yeni istemci: Android'de ağ bağlandıktan sonra açılan soket o ağdan çıkar.
  final client = HttpClient()..connectionTimeout = connectTimeout;
  try {
    final req = await client.openUrl(method, Uri.parse('$_base$path'));
    if (body != null) {
      // Uzunluk açıkça verilmeli: yoksa Dart parçalı (chunked) gönderir,
      // cihazdaki esp_http_server bunu desteklemez ve gövdeyi boş görür.
      final bytes = utf8.encode(jsonEncode(body));
      req.headers.contentType = ContentType.json;
      req.contentLength = bytes.length;
      req.add(bytes);
    }
    final res = await req.close().timeout(const Duration(seconds: 5));
    final text = await res
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 5));
    return jsonDecode(text) as Map<String, dynamic>;
  } finally {
    client.close(force: true);
  }
}
