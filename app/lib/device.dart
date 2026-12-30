import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Sınıftaki burda cihazından makbuz alma (PROJE.md §3.3, K17; firmware/README.md).
// Bağlanma ve anahtar platform kanalındadır: Android WifiNetworkSpecifier + Keystore,
// iOS NEHotspotConfiguration + Secure Enclave. Öğrenci numarası cihaza gitmez.

const _wifi = MethodChannel('burda/wifi');
const _key = MethodChannel('burda/key');
const _base = 'http://192.168.4.1';

class ReceiptResult {
  ReceiptResult({
    required this.steps,
    this.receipt,
    this.reason,
    this.error,
    this.helloAttempts = 0,
    this.helloFirstError,
  });

  /// Adım adı → başından itibaren geçen ms.
  final Map<String, int> steps;
  final Map<String, dynamic>? receipt;

  /// Cihazın ret sebebi (key, clock, nonce, event…) ya da bağlantı hatası.
  final String? reason;
  final String? error;

  /// hello kaçıncı denemede cevap aldı (başarısızsa toplam deneme) ve ilk başarısız denemenin hatası.
  final int helloAttempts;
  final String? helloFirstError;

  bool get ok => receipt != null;

  /// Alınamadıysa nedeni; alındıysa null.
  LinkFail? get fail => ok ? null : _failOf(steps, reason, error);
  int get totalMs => steps.values.isEmpty ? 0 : steps.values.last;
}

/// Makbuz neden alınamadı: ekran buna göre konuşur (ham hata metni ekrana yazılmaz).
enum LinkFail {
  /// iOS: çıkan pencerede ağa katılmaya izin verilmedi.
  denied,

  /// Ağ bulunamadı ya da Android'de pencere kapatıldı.
  notFound,

  /// Ağa geçildi, cihaz cevap vermedi.
  noAnswer,

  /// Cihaz cevap verdi ve reddetti (reason).
  refused,

  /// Kullanıcı vazgeçti.
  cancelled,
}

LinkFail _failOf(Map<String, int> steps, String? reason, String? error) {
  if (error != null && error.contains(_cancelMark)) return LinkFail.cancelled;
  if (reason != null) return LinkFail.refused;
  if (error != null && error.contains('join7')) return LinkFail.denied;
  return steps.containsKey('ağ') ? LinkFail.noAnswer : LinkFail.notFound;
}

const _cancelMark = 'vazgeçildi';

class _Fail implements Exception {
  _Fail(this.step, this.message, {this.reason});
  final String step;
  final String message;
  final String? reason;
  @override
  String toString() => '$step: $message';
}

/// Telefonun anahtar kimliği: ham açık anahtarın (65 baytlık X9.63 noktası) SHA-256'sının ilk 16 baytı, hex.
/// Android 91 baytlık SPKI verir; son 65 baytı aynı noktadır.
Future<({String id, Uint8List point})> phoneKey() async {
  final pub = await _key.invokeMethod<Uint8List>('publicKey');
  final point = pub!.length == 91 ? Uint8List.sublistView(pub, 26) : pub;
  if (point.length != 65 || point[0] != 0x04) {
    throw StateError('beklenmeyen açık anahtar: ${pub.length} bayt');
  }
  final id = sha256
      .convert(point)
      .bytes
      .sublist(0, 16)
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join();
  return (id: id, point: point);
}

/// Telefonun anahtarını siler; bir sonraki phoneKey() yenisini üretir.
Future<void> resetPhoneKey() => _key.invokeMethod('reset');

// Telefon aynı anda tek cihaz ağına bağlanabilir. Android'de iki bağlanma isteği üst üste gelirse ikincisi hiç
// dönmeyebiliyor: makbuz ve yükleme sırayla yapılır.
Future<void> _wifiQueue = Future.value();

Future<T> _exclusive<T>(Future<T> Function() job) {
  final run = _wifiQueue.then((_) => job());
  _wifiQueue = run.then((_) {}, onError: (_) {});
  return run;
}

/// [onStep]: adım bitince adı ve başından beri geçen ms ('ağ', 'hello', 'imza', 'makbuz'); ekran ilerlemeyi gösterir.
/// [eventId]: öğrencinin dersi; cihaz başka bir dersi tutuyorsa makbuz alınmaz ('event'), yanlış derse yazılmasın.
/// Verilmezse (etiketteki numarayla bağlanan, listede olmayan öğrenci) cihazdaki derse alınır.
Future<ReceiptResult> getReceipt({
  required String ssid,
  required String pass,
  String? eventId,
  void Function(String step, int ms)? onStep,
  Completer<void>? cancel,
}) =>
    fakeReceipt?.call(onStep) ??
    _exclusive(
      () => _getReceipt(
        ssid: ssid,
        pass: pass,
        eventId: eventId,
        onStep: onStep,
        cancel: cancel,
      ),
    );

/// Cihazın ağına geçer. [cancel] tamamlanırsa beklemeyi bırakır; telefon sonradan katılırsa ağ hemen bırakılır.
Future<void> _join(String ssid, String pass, Completer<void>? cancel) async {
  if (cancel?.isCompleted ?? false) throw _Fail('ağ', _cancelMark);
  final join = _wifi.invokeMethod('connect', {
    'ssid': ssid,
    'pass': pass,
    'timeoutMs': 15000,
  });
  if (cancel == null) return await join;
  var gaveUp = false;
  await Future.any([
    join,
    cancel.future.then((_) {
      gaveUp = true;
      throw _Fail('ağ', _cancelMark);
    }),
  ]).catchError((Object e) {
    if (gaveUp) {
      join.then((_) => _wifi.invokeMethod('release'), onError: (_) {});
    }
    throw e;
  });
}

@visibleForTesting
Future<ReceiptResult> Function(void Function(String step, int ms)? onStep)?
fakeReceipt;

Future<ReceiptResult> _getReceipt({
  required String ssid,
  required String pass,
  String? eventId,
  void Function(String step, int ms)? onStep,
  Completer<void>? cancel,
}) async {
  final sw = Stopwatch()..start();
  final steps = <String, int>{};
  void mark(String name) {
    steps[name] = sw.elapsedMilliseconds;
    onStep?.call(name, steps[name]!);
  }

  var attempts = 0;
  String? firstError;
  ReceiptResult result({
    Map<String, dynamic>? receipt,
    String? reason,
    String? error,
  }) => ReceiptResult(
    steps: steps,
    receipt: receipt,
    reason: reason,
    error: error,
    helloAttempts: attempts,
    helloFirstError: firstError,
  );

  try {
    try {
      await _join(ssid, pass, cancel);
    } on PlatformException catch (e) {
      throw _Fail('ağ', '${e.code}: ${e.message ?? ''}');
    }
    mark('ağ');

    // iOS katılmadan sonra arayüze IP'yi ~2 sn'de verir (errno 49): kısa aralıklarla dene.
    Map<String, dynamic>? hello;
    final end = DateTime.now().add(const Duration(seconds: 10));
    Object? last;
    while (hello == null && DateTime.now().isBefore(end)) {
      if (cancel?.isCompleted ?? false) throw _Fail('ağ', _cancelMark);
      attempts++;
      try {
        hello = await _get('/api/hello');
      } catch (e) {
        last = e;
        firstError ??= _short(e);
        await Future.delayed(const Duration(milliseconds: 300));
      }
    }
    if (hello == null) throw _Fail('hello', '$last');
    if (hello['status'] == 'error') {
      throw _Fail('hello', 'cihaz hazır değil', reason: hello['reason']);
    }
    if (eventId != null && hello['eventId'] != eventId) {
      throw _Fail('hello', 'cihazda başka ders var', reason: 'event-other');
    }
    mark('hello');

    final String sig;
    final String keyId;
    try {
      final key = await phoneKey();
      keyId = key.id;
      if (cancel?.isCompleted ?? false) throw _Fail('ağ', _cancelMark);
      final msg =
          '${hello['deviceId']}|${hello['eventId']}|${hello['nonce']}|${hello['deviceTime']}';
      final der = await _key.invokeMethod<Uint8List>('sign', {
        'data': Uint8List.fromList(utf8.encode(msg)),
      });
      sig = base64.encode(der!);
    } on PlatformException catch (e) {
      throw _Fail('imza', e.message ?? e.code);
    }
    mark('imza');

    final Map<String, dynamic> res;
    try {
      res = await _send('POST', '/api/token', {
        'eventId': hello['eventId'],
        'nonce': hello['nonce'],
        'phoneKeyId': keyId,
        'phoneSig': sig,
      });
    } catch (e) {
      throw _Fail('makbuz', '$e');
    }
    if (res['status'] == 'error') {
      throw _Fail('makbuz', 'cihaz reddetti', reason: res['reason']);
    }
    await Receipts.add(res);
    mark('makbuz');
    return result(receipt: res);
  } on _Fail catch (e) {
    return result(reason: e.reason, error: e.toString());
  } catch (e) {
    return result(error: e.toString());
  } finally {
    await _wifi.invokeMethod('release');
  }
}

class LoadResult {
  LoadResult({
    this.device,
    this.reason,
    this.error,
    this.ms = 0,
    this.joined = false,
  });

  /// Cihazın cevabı: { deviceId, eventId, startAt, endAt }.
  final Map<String, dynamic>? device;

  /// Cihazın ret sebebi (tag, stale, ended, device, kv, clock, key…).
  final String? reason;
  final String? error;
  final int ms;

  /// Ağa geçildi mi (geçildiyse sorun cihazın cevabında).
  final bool joined;
  bool get ok => device != null;

  /// Yüklenemediyse nedeni; yüklendiyse null.
  LinkFail? get fail =>
      ok ? null : _failOf({if (joined) 'ağ': 0}, reason, error);
}

/// Öğretmenin "Cihaza yükle"si: cihazın ağına geçer, backend'in imzaladığı bileti POST /api/event ile verir.
/// Bilet internetteyken alınmış olmalı (backend.eventTickets); cihaz onu kendi anahtarıyla doğrular.
/// [onStep]: 'ağ' (ağa geçildi), ardından cevap gelince sonuç döner. [cancel]: yalnız ağa geçene kadar vazgeçilir;
/// sonrasında cihaz dersi almış olabilir.
Future<LoadResult> loadEvent({
  required String ssid,
  required String pass,
  required Map<String, dynamic> ticket,
  void Function(String step)? onStep,
  Completer<void>? cancel,
}) =>
    fakeLoad?.call(onStep) ??
    _exclusive(
      () => _loadEvent(
        ssid: ssid,
        pass: pass,
        ticket: ticket,
        onStep: onStep,
        cancel: cancel,
      ),
    );

// Testte cihaz (test/fake.dart).
@visibleForTesting
Future<LoadResult> Function(void Function(String step)? onStep)? fakeLoad;

Future<LoadResult> _loadEvent({
  required String ssid,
  required String pass,
  required Map<String, dynamic> ticket,
  void Function(String step)? onStep,
  Completer<void>? cancel,
}) async {
  var joined = false;
  final sw = Stopwatch()..start();
  try {
    try {
      await _join(ssid, pass, cancel);
    } on PlatformException catch (e) {
      return LoadResult(
        error: 'ağ: ${e.code}: ${e.message ?? ''}',
        ms: sw.elapsedMilliseconds,
      );
    } on _Fail catch (e) {
      return LoadResult(error: '$e', ms: sw.elapsedMilliseconds);
    }
    joined = true;
    onStep?.call('ağ');
    // iOS arayüze IP'yi katılmadan ~2 sn sonra verir: hello'daki gibi kısa aralıklarla dene.
    Map<String, dynamic>? res;
    Object? last;
    final end = DateTime.now().add(const Duration(seconds: 10));
    while (res == null && DateTime.now().isBefore(end)) {
      try {
        // ageMs: bilet alınalı bu kadar oldu (ağa katılmak 10–60 sn sürer). Cihaz saatini biletin imza anına bu
        // süreyi ekleyerek kurar; yoksa saati o kadar geride kalır. İmzanın dışında; cihaz en çok 2 dk sayar.
        res = await _send('POST', '/api/event', {
          ...ticket,
          'ageMs': sw.elapsedMilliseconds,
        }, connectTimeout: const Duration(milliseconds: 500));
      } catch (e) {
        last = e;
        await Future.delayed(const Duration(milliseconds: 300));
      }
    }
    if (res == null) {
      return LoadResult(
        error: 'cihaz cevap vermedi: ${_short(last ?? 'zaman aşımı')}',
        ms: sw.elapsedMilliseconds,
        joined: joined,
      );
    }
    if (res['status'] != 'ok') {
      return LoadResult(
        reason: '${res['reason']}',
        ms: sw.elapsedMilliseconds,
        joined: joined,
      );
    }
    return LoadResult(device: res, ms: sw.elapsedMilliseconds);
  } finally {
    await _wifi.invokeMethod('release');
  }
}

/// Telefonda bekleyen makbuzlar. Faz 2'de internet gelince submitCheckin'e gönderilecek (48 saat geçerli).
class Receipts {
  /// Makbuzların sahibi öğrenci (Session yazar). Kuyruk öğrenci başınadır.
  static String? owner;
  static const _legacy = 'pendingReceipts';
  static String get _k => '$_legacy.${owner ?? '-'}';

  /// Öğrenci başına kuyruktan önceki ortak kuyruk: ilk açılan öğrenciye geçer.
  static Future<void> adoptLegacy() async {
    final p = await SharedPreferences.getInstance();
    final old = p.getString(_legacy);
    if (old == null) return;
    final mine = await all();
    final moved = (jsonDecode(old) as List).cast<Map<String, dynamic>>();
    await p.setString(_k, jsonEncode([...mine, ...moved]));
    await p.remove(_legacy);
  }

  static Future<List<Map<String, dynamic>>> all() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_k);
    if (raw == null) return [];
    return (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
  }

  static Future<void> add(Map<String, dynamic> r) async {
    final list = await all();
    list.add(r);
    final p = await SharedPreferences.getInstance();
    await p.setString(
      _k,
      jsonEncode(list.length > 50 ? list.sublist(list.length - 50) : list),
    );
  }

  static Future<void> clear() async =>
      (await SharedPreferences.getInstance()).remove(_k);

  /// Gönderilen ya da kesin reddedilen makbuzu çıkarır (nonce makbuzun kimliğidir).
  static Future<void> remove(String nonce) async {
    final list = (await all())..removeWhere((r) => r['nonce'] == nonce);
    final p = await SharedPreferences.getInstance();
    await p.setString(_k, jsonEncode(list));
  }

  static const _kOut = 'receiptOutcomes';

  /// Backend'in cevabı geldi: makbuz bekleyenlerden çıkar, sonucu saklanır (nonce → { eventId, status | reason }).
  /// Ekran sonradan gönderilen makbuzun kabul mü ret mi olduğunu buradan bilir; ret "Burda!" gösterilmez.
  static Future<void> settle(
    Map<String, dynamic> rc, {
    String? status,
    String? reason,
  }) async {
    final nonce = rc['nonce'] as String;
    await remove(nonce);
    final p = await SharedPreferences.getInstance();
    final out = await outcomes();
    out[nonce] = {
      'eventId': rc['eventId'],
      'sid': owner,
      'deviceTime': rc['deviceTime'],
      'status': ?status,
      'reason': ?reason,
    };
    final keep = out.entries.toList();
    await p.setString(
      _kOut,
      jsonEncode(
        Map.fromEntries(
          keep.length > 50 ? keep.sublist(keep.length - 50) : keep,
        ),
      ),
    );
  }

  /// Sonradan reddedilen makbuzlar (bu öğrencinin, henüz görülmemiş): öğrenci kaydının sayılmadığını öğrenmeli.
  /// eventId → { reason, deviceTime, nonce }.
  static Future<Map<String, Map<String, dynamic>>> rejected() async => {
    for (final MapEntry(key: nonce, value: o) in (await outcomes()).entries)
      if (o['reason'] != null &&
          o['sid'] == owner &&
          owner != null &&
          o['seen'] != true)
        '${o['eventId']}': {...o, 'nonce': nonce},
  };

  /// Sunucunun aldığı makbuzlar (bu öğrencinin): yoklama kaydı Firestore'dan gelene kadar ders kayıtsız görünmesin.
  static Future<List<Map<String, dynamic>>> sent() async => [
    for (final o in (await outcomes()).values)
      if (o['status'] != null && o['sid'] == owner) o,
  ];

  /// Öğrenci reddi gördü ve kapattı.
  static Future<void> markSeen(String nonce) async {
    final out = await outcomes();
    if (out[nonce] == null) return;
    out[nonce]!['seen'] = true;
    await (await SharedPreferences.getInstance()).setString(
      _kOut,
      jsonEncode(out),
    );
  }

  static Future<Map<String, Map<String, dynamic>>> outcomes() async {
    final raw = (await SharedPreferences.getInstance()).getString(_kOut);
    if (raw == null) return {};
    return (jsonDecode(raw) as Map).map(
      (k, v) => MapEntry(k as String, Map<String, dynamic>.from(v as Map)),
    );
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
