import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException;
import 'package:firebase_core/firebase_core.dart' show FirebaseException;
import 'package:google_sign_in/google_sign_in.dart'
    show GoogleSignInException, GoogleSignInExceptionCode;

import '../backend.dart' show CallError;

// Backend ve cihazın ret sebeplerinin Türkçesi (details.reason, cihazın "reason"ı).
const reasons = {
  // cihaz
  'key': 'Cihazın anahtarı yok ya da yenilenmiş',
  'clock': 'Cihazın saati yok; öğretmen dersi cihaza yeniden yüklemeli',
  'nonce': 'Süre doldu, tekrar dene',
  'event': 'Cihazda bu ders yok; öğretmen dersi cihaza yüklemeli',
  'event-other': 'Cihazda şu an başka bir ders yüklü; öğretmenine söyle',
  'phoneKeyId': 'Telefon anahtarı geçersiz',
  'phoneSig': 'İmza geçersiz',
  // backend
  'auth': 'Giriş yapılmamış',
  'role': 'Bu hesabın bu işe yetkisi yok',
  'expired': 'Makbuzun süresi doldu (48 saat)',
  'device': 'Cihaz bu derste değil ya da devre dışı',
  'tag': 'Makbuz bu cihazdan değil',
  'phone': 'Bu telefon artık hesabına bağlı değil',
  'sig': 'Telefon imzası tutmuyor',
  'window': 'Yoklama saati dışında',
  'account': 'Numaran başka bir hesaba bağlandı',
  // hesap ve telefon
  'already-linked': 'Bu hesap başka bir öğrenci numarasına bağlı',
  'format:no': 'Numara geçerli değil',
  'duplicate': 'Bu numarada iki öğrenci var; bölümüne başvur',
  'inst': 'Hesap başka bir üniversiteye bağlı',
  'taken': 'Bu telefon başka bir öğrenciye kayıtlı',
  'removed': 'Bu telefonun anahtarı kaldırılmış',
  'student': 'Öğrenci kaydı bulunamadı',
  // cihaza yükle
  'ended': 'Ders bitmiş ya da iptal edilmiş',
  'stale': 'Bilet eskidi ya da daha yenisi yüklenmiş; tekrar dene',
  'kv': 'Cihazın anahtarı yenilenmiş; cihaz yeniden kurulmalı',
  'device-no': 'Bu numarada cihaz yok; etiketteki numarayı kontrol et',
  'proof': 'Cihazın onayı tutmuyor; tekrar yükle',
  'format:deviceNo': 'Cihaz numarası 1 ile 999 arasında olmalı',
  'busy': 'Cihazda bitmemiş başka bir ders yüklü',
};

/// Sebebin Türkçesi. Bilinmeyen sebep ham hâliyle değil, anlaşılır bir cümleyle ve kısa koduyla gösterilir.
String reasonText(String r) {
  if (reasons[r] case final t?) return t;
  if (r.startsWith('ağ')) {
    return 'İnternete ya da sunucuya ulaşılamadı; biraz sonra tekrar dene';
  }
  if (r.startsWith('format:')) return 'İstek geçersiz (${r.substring(7)})';
  if (r.startsWith('giriş')) return 'Giriş yapılmamış';
  return 'Bir sorun oldu (${r.length > 40 ? r.substring(0, 40) : r})';
}

const _auth = {
  'invalid-email': 'E-posta geçersiz',
  'invalid-credential': 'E-posta ya da şifre yanlış',
  'wrong-password': 'E-posta ya da şifre yanlış',
  'user-not-found': 'Bu e-postayla hesap yok; Hesap aç\'ı seç',
  'email-already-in-use': 'Bu e-postayla hesap var; Giriş yap\'ı seç',
  'weak-password': 'Şifre en az 6 karakter olmalı',
  'network-request-failed': 'İnternet yok',
  'too-many-requests': 'Çok fazla deneme; biraz sonra tekrar dene',
  'operation-not-allowed': 'Bu giriş yolu kapalı',
  'account-exists-with-different-credential':
      'Bu e-postayla başka yolla açılmış hesap var; e-postayla giriş yap',
  'user-disabled': 'Bu hesap kapatılmış',
  'missing-id-token': 'Google girişi tamamlanamadı; tekrar dene',
};

/// Her hatayı kullanıcının okuyacağı bir cümleye çevirir.
String errorText(Object e) => switch (e) {
  FirebaseAuthException(:final code) =>
    _auth[code] ?? 'Giriş yapılamadı ($code)',
  CallError(:final reason) => reasonText(reason),
  GoogleSignInException(:final code) => switch (code) {
    GoogleSignInExceptionCode.interrupted =>
      'Google girişi yarıda kaldı; tekrar dene',
    GoogleSignInExceptionCode.clientConfigurationError ||
    GoogleSignInExceptionCode.providerConfigurationError =>
      'Google girişi bu telefonda ayarlı değil',
    _ => 'Google girişi yapılamadı (${code.name})',
  },
  FirebaseException(code: 'permission-denied') =>
    'Bu bilgiyi görmeye yetkin yok',
  FirebaseException(code: 'unavailable') =>
    'İnternete ya da sunucuya ulaşılamadı; biraz sonra tekrar dene',
  FirebaseException(:final code) => 'Bir sorun oldu ($code)',
  _ => 'Bir sorun oldu (${e.runtimeType})',
};
