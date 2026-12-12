import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

// Makbuzu backend'e gönderme (PROJE.md §3.3, K17; firebase/functions/src/index.ts).
// Şimdilik yalnızca Mac'teki Firebase emulator'üne bağlanır: proje "demo-burda", gerçek projeye dokunmaz.
// Gerçek proje için `flutterfire configure` ile üretilen ayarlar gerekir (sonraki iş).
//
// submitCheckin callable protokolüyle doğrudan HTTP üzerinden çağrılır: POST {data}, Authorization: Bearer <ID token>.
// iOS'taki cloud_functions istemcisi giriş belirtecini düz HTTP ile telefon dışındaki bir adrese göndermiyor
// ("Refusing to send Auth … tokens over HTTP to non-loopback host"); emulator Mac'te olduğu için bu yol gerekiyor.
// Gerçek projede adres HTTPS olur, aynı kod çalışır.

const _demo = FirebaseOptions(
  apiKey: 'demo-key',
  appId: '1:000000000000:ios:0000000000000000',
  messagingSenderId: '000000000000',
  projectId: 'demo-burda',
);
const _region = 'europe-west3';

Uri? _submitUrl;

/// Emulator'e bağlanır. host: Mac'in yerel ağ adresi (telefon aynı WiFi'de olmalı).
Future<void> connectEmulator(String host) async {
  if (_submitUrl != null) return;
  await Firebase.initializeApp(options: _demo);
  await FirebaseAuth.instance.useAuthEmulator(host, 9099);
  _submitUrl = Uri.parse(
    'http://$host:5001/${_demo.projectId}/$_region/submitCheckin',
  );
}

bool get connected => _submitUrl != null;
User? get user => connected ? FirebaseAuth.instance.currentUser : null;

Future<void> signIn(String email, String password) async {
  final cred = await FirebaseAuth.instance.signInWithEmailAndPassword(
    email: email,
    password: password,
  );
  // custom claim'ler (inst, sid, roles) tokene yeni girdiyse tazele.
  await cred.user!.getIdToken(true);
}

Future<void> signOut() => FirebaseAuth.instance.signOut();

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

// Callable hata durumları; bunlar geçicidir, makbuz telefonda kalır.
const _transient = {
  'UNAVAILABLE',
  'DEADLINE_EXCEEDED',
  'INTERNAL',
  'UNKNOWN',
  'UNAUTHENTICATED',
};

/// Makbuzu submitCheckin'e gönderir. Kesin ret (makbuz geçersiz) ile geçici hatayı (ağ) ayırır.
Future<SubmitResult> submit(Map<String, dynamic> receipt) async {
  final u = user;
  if (_submitUrl == null || u == null) {
    return SubmitResult(reason: 'giriş yok', retry: true);
  }
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  try {
    final token = await u.getIdToken();
    final req = await client.postUrl(_submitUrl!);
    final bytes = utf8.encode(
      jsonEncode({
        'data': {'receipt': receipt},
      }),
    );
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
    if (result is Map) {
      return SubmitResult(
        status: result['status'] as String,
        recordedAt: result['recordedAt'] as int?,
      );
    }
    // { error: { status: "PERMISSION_DENIED", message, details: { reason } } }
    final err = (body['error'] as Map?) ?? const {};
    final status = '${err['status'] ?? 'HTTP ${res.statusCode}'}';
    final reason =
        (err['details'] as Map?)?['reason'] as String? ??
        '$status: ${err['message']}';
    return SubmitResult(
      reason: reason,
      retry: _transient.contains(status) || res.statusCode >= 500,
    );
  } on SocketException catch (e) {
    return SubmitResult(
      reason: 'ağ: ${e.osError?.message ?? e.message}',
      retry: true,
    );
  } on TimeoutException {
    return SubmitResult(reason: 'ağ: zaman aşımı', retry: true);
  } catch (e) {
    return SubmitResult(reason: '$e', retry: true);
  } finally {
    client.close(force: true);
  }
}
