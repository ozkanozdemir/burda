import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:google_sign_in/google_sign_in.dart';

import 'firebase_options.dart';

// Backend çağrıları (PROJE.md §3.3, §3.4; firebase/functions/src/index.ts).
// Varsayılan: gerçek proje (burda-yoklama), Functions HTTPS üzerinden. Deneme için Mac'teki emulator ("demo-burda")
// seçilebilir; seçim uygulama açıkken bir kez yapılır (Firebase bir kez başlatılır).
//
// Callable'lar protokolüyle doğrudan HTTP üzerinden çağrılır: POST {data}, Authorization: Bearer <ID token>.
// iOS'taki cloud_functions istemcisi giriş belirtecini düz HTTP ile telefon dışındaki bir adrese göndermiyor
// ("Refusing to send Auth … tokens over HTTP to non-loopback host"); emulator için bu yol gerekiyor,
// gerçek projede aynı kod HTTPS ile çalışır.

const _demo = FirebaseOptions(
  apiKey: 'demo-key',
  appId: '1:000000000000:ios:0000000000000000',
  messagingSenderId: '000000000000',
  projectId: 'demo-burda',
);
const _region = 'europe-west3';

/// Şimdilik tek kurum. Asıl uygulamada karşılama ekranında üniversite seçilir (Faz 4).
const institution = 'dpu';

String? _base;
String? _emulatorHost;

/// Firebase'i başlatır. emulatorHost verilirse Mac'teki emulator'e (telefon aynı WiFi'de olmalı), yoksa gerçek projeye.
/// İlk çağrı belirler; uygulama kapanana kadar değişmez.
Future<void> connect({String? emulatorHost}) async {
  if (_base != null) return;
  if (emulatorHost == null) {
    final o = DefaultFirebaseOptions.currentPlatform;
    await Firebase.initializeApp(options: o);
    _base = 'https://$_region-${o.projectId}.cloudfunctions.net';
  } else {
    await Firebase.initializeApp(options: _demo);
    await FirebaseAuth.instance.useAuthEmulator(emulatorHost, 9099);
    // Öğretmen ekranları Firestore'u panel gibi doğrudan (kurallardan geçerek) dinler.
    FirebaseFirestore.instance.useFirestoreEmulator(emulatorHost, 8080);
    _base = 'http://$emulatorHost:5001/${_demo.projectId}/$_region';
    _emulatorHost = emulatorHost;
  }
}

bool get connected => _base != null;

/// Bağlanılan sunucu, ekranda göstermek için.
String get serverName => _base == null
    ? 'bağlı değil'
    : _emulatorHost != null
    ? 'emulator ($_emulatorHost)'
    : 'burda-yoklama';
User? get user =>
    fakeUser ?? (connected ? FirebaseAuth.instance.currentUser : null);

/// Ekranların okuduğu veritabanı.
FirebaseFirestore get db => fakeDb ?? FirebaseFirestore.instance;

// Testte sahte veritabanı, kullanıcı ve sunucu (test/fake.dart).
@visibleForTesting
FirebaseFirestore? fakeDb;
@visibleForTesting
User? fakeUser;
@visibleForTesting
Future<Map<String, dynamic>> Function(String name, Map<String, dynamic> data)?
fakeCall;

Future<void> signIn(String email, String password) async {
  final cred = await FirebaseAuth.instance.signInWithEmailAndPassword(
    email: email,
    password: password,
  );
  await cred.user!.getIdToken(true);
}

/// E-posta ve şifreyle yeni hesap açar (K12). Öğrenci numarası ayrıca bağlanır (claimStudentNo).
Future<void> signUp(String email, String password) async {
  final cred = await FirebaseAuth.instance.createUserWithEmailAndPassword(
    email: email,
    password: password,
  );
  await cred.user!.getIdToken(true);
}

bool _googleReady = false;

Future<GoogleSignIn> _google() async {
  final g = GoogleSignIn.instance;
  if (!_googleReady) {
    // İstemci kimlikleri yapılandırmadan gelir: iOS'ta Info.plist (GIDClientID), Android'de google-services.json
    // (default_web_client_id).
    await g.initialize();
    _googleReady = true;
  }
  return g;
}

/// Google hesabıyla giriş; hesap yoksa açılır. Kullanıcı hesap seçmeden vazgeçerse false döner.
Future<bool> signInWithGoogle() async {
  final GoogleSignInAccount account;
  try {
    account = await (await _google()).authenticate();
  } on GoogleSignInException catch (e) {
    if (e.code == GoogleSignInExceptionCode.canceled) return false;
    rethrow;
  }
  final idToken = account.authentication.idToken;
  if (idToken == null) {
    throw FirebaseAuthException(code: 'missing-id-token');
  }
  final cred = await FirebaseAuth.instance.signInWithCredential(
    GoogleAuthProvider.credential(idToken: idToken),
  );
  await cred.user!.getIdToken(true);
  return true;
}

/// Google'la girilmişse Google oturumu da kapanır: telefonu sonra kullanan öğrenci hesap seçebilsin.
Future<void> signOut() async {
  final google =
      FirebaseAuth.instance.currentUser?.providerData.any(
        (p) => p.providerId == 'google.com',
      ) ??
      false;
  await FirebaseAuth.instance.signOut();
  if (google) {
    try {
      await (await _google()).signOut();
    } catch (_) {}
  }
}

/// Şifre sıfırlama e-postası gönderir.
Future<void> resetPassword(String email) =>
    FirebaseAuth.instance.sendPasswordResetEmail(email: email);

/// Hesabın claim'leri: { inst, roles, sid } (setClaims yazar). refresh: belirteci sunucudan tazeler.
Future<Map<String, dynamic>> claims({bool refresh = false}) async {
  final r = await user?.getIdTokenResult(refresh);
  return Map<String, dynamic>.from(r?.claims ?? const {});
}

/// Callable hatası: reason backend'in sebebi (tag, already-linked…) ya da ağ hatası.
class CallError implements Exception {
  CallError(this.reason, {this.retry = false, this.details = const {}});
  final String reason;

  /// Sebebe eşlik eden bilgi (ör. busy: cihazdaki öteki oturum { eventId, title, startAt, endAt, open }).
  final Map<String, dynamic> details;

  /// true: geçici (ağ, sunucu, belirteç); sonra yeniden denenebilir.
  final bool retry;
  @override
  String toString() => reason;
}

// Callable hata durumları; bunlar geçicidir.
const _transient = {
  'UNAVAILABLE',
  'DEADLINE_EXCEEDED',
  'INTERNAL',
  'UNKNOWN',
  'UNAUTHENTICATED',
};

Future<Map<String, dynamic>> _call(
  String name,
  Map<String, dynamic> data,
) async {
  if (fakeCall case final f?) return f(name, data);
  final u = user;
  if (_base == null || u == null) throw CallError('giriş yok', retry: true);
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  try {
    final token = await u.getIdToken();
    final req = await client.postUrl(Uri.parse('$_base/$name'));
    final bytes = utf8.encode(jsonEncode({'data': data}));
    req.headers
      ..contentType = ContentType.json
      ..set(HttpHeaders.authorizationHeader, 'Bearer $token');
    req.contentLength = bytes.length;
    req.add(bytes);
    final res = await req.close().timeout(const Duration(seconds: 10));
    final body =
        jsonDecode(await res.transform(utf8.decoder).join())
            as Map<String, dynamic>;
    final result = body['result'];
    if (result is Map) return Map<String, dynamic>.from(result);
    // { error: { status: "PERMISSION_DENIED", message, details: { reason } } }
    final err = (body['error'] as Map?) ?? const {};
    final status = '${err['status'] ?? 'HTTP ${res.statusCode}'}';
    final details = Map<String, dynamic>.from(
      (err['details'] as Map?) ?? const {},
    );
    throw CallError(
      details['reason'] as String? ?? '$status: ${err['message']}',
      retry: _transient.contains(status) || res.statusCode >= 500,
      details: details,
    );
  } on CallError {
    rethrow;
  } on SocketException catch (e) {
    throw CallError('ağ: ${e.osError?.message ?? e.message}', retry: true);
  } on TimeoutException {
    throw CallError('ağ: zaman aşımı', retry: true);
  } on FirebaseAuthException catch (e) {
    // Belirteç tazelenemedi: çoğunlukla internet yok. Kesin ret değil; iş telefonda bekler.
    throw CallError('ağ: ${e.code}', retry: true);
  } catch (e) {
    // TLS (HandshakeException), HttpException, bozuk cevap…: hepsi geçici sayılır. Yalnızca sunucunun açık reddi kesindir.
    throw CallError('ağ: $e', retry: true);
  } finally {
    client.close(force: true);
  }
}

/// Öğrenci numarasını hesaba bağlar ya da öğrenci açar; ardından belirteci tazeler (claim'ler değişti).
/// Cevap: { status: linked | created | already, sid, otherAccounts }.
Future<Map<String, dynamic>> claimStudentNo(String no) async {
  final r = await _call('claimStudentNo', {'inst': institution, 'no': no});
  await user?.getIdToken(true);
  return r;
}

/// Bu hesabı öğrenciden ayırır (yanlış numara); ardından belirteci tazeler. Cevap: { status, remainingAccounts }.
Future<Map<String, dynamic>> unlinkSelf(String sid) async {
  final r = await _call('unlinkStudentAccount', {
    'inst': institution,
    'sid': sid,
    'uid': user!.uid,
  });
  await user?.getIdToken(true);
  return r;
}

/// Telefonun açık anahtarını öğrenciye kaydeder. Cevap: { status: registered | already, keyId, phones }.
Future<Map<String, dynamic>> registerPhone(String pubKey, String label) =>
    _call('registerPhone', {'pubKey': pubKey, 'label': label});

/// Telefonu kaldırır. Cevap: { status: removed | already, phones }.
Future<Map<String, dynamic>> removePhone(String keyId) =>
    _call('removePhone', {'keyId': keyId});

class SubmitResult {
  SubmitResult({this.status, this.recordedAt, this.reason, this.retry = false});

  /// ok | unlisted | already
  final String? status;
  final int? recordedAt;

  /// Backend'in ret sebebi (tag, phone, window…) ya da ağ hatası.
  final String? reason;

  /// true: makbuz telefonda kalmalı, sonra yeniden denenmeli (ağ yok, sunucu yok).
  final bool retry;

  bool get ok => status != null;
}

/// Makbuzu submitCheckin'e gönderir. Kesin ret (makbuz geçersiz) ile geçici hatayı (ağ) ayırır.
Future<SubmitResult> submit(Map<String, dynamic> receipt) async {
  try {
    final r = await _call('submitCheckin', {'receipt': receipt});
    return SubmitResult(
      status: r['status'] as String,
      recordedAt: r['recordedAt'] as int?,
    );
  } on CallError catch (e) {
    return SubmitResult(reason: e.reason, retry: e.retry);
  }
}

/// Bugünün dersleri: { teach: öğretmenin cihaza yükleyebileceği oturumlar, attend: öğrencinin listesinde olduğu oturumlar }.
/// Her oturum: { id, title, code, courseId, roomId, kind, startAt, endAt, openAt, devices: [{ deviceId, no, ssid, psk }] }.
/// deviceNo verilirse o cihazın ağı da gelir (device; yoksa null): listede olmayan öğrenci etiketteki numarayla bağlanır.
Future<
  ({
    List<Map<String, dynamic>> teach,
    List<Map<String, dynamic>> attend,
    Map<String, dynamic>? device,
  })
>
today({int? deviceNo}) async {
  final r = await _call('today', {'inst': institution, 'deviceNo': ?deviceNo});
  List<Map<String, dynamic>> l(Object? x) =>
      (x as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  final d = r['device'];
  return (
    teach: l(r['teach']),
    attend: l(r['attend']),
    device: d is Map ? Map<String, dynamic>.from(d) : null,
  );
}

/// Öğretmenin "Cihaza yükle"si: etiketteki numaradaki cihaz için imzalı bilet döner (oturuma yazmaz).
/// Cevap: { eventId, device: { deviceId, no, ssid, psk }, ticket }. Bilet yüklemeden hemen önce istenir (15 dk geçerli).
/// Cihaz bitmemiş başka bir oturumu tutuyorsa CallError('busy', details: o oturum); force: öğretmen onayladı.
Future<Map<String, dynamic>> deviceTicket(
  String eventId,
  int deviceNo, {
  bool force = false,
}) => _call('deviceTicket', {
  'inst': institution,
  'eventId': eventId,
  'deviceNo': deviceNo,
  if (force) 'force': true,
});

/// Yükleme onayı: cihazın imzalı onayını (POST /api/event cevabındaki proof) backend'e verir; cihaz ancak bundan
/// sonra oturuma eklenir ve öğrencinin düğmesi açılır. Cevap: { deviceIds }.
Future<Map<String, dynamic>> deviceLoaded({
  required String eventId,
  required String deviceId,
  required int issuedAt,
  required String proof,
}) => _call('deviceLoaded', {
  'inst': institution,
  'eventId': eventId,
  'deviceId': deviceId,
  'issuedAt': issuedAt,
  'proof': proof,
});
