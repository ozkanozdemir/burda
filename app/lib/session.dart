import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'backend.dart' as backend;
import 'device.dart';

// Uygulamanın durumu: sunucu, giriş, roller, ilk açılış adımları ve bekleyen makbuzlar.
// Ekranlar bunu dinler; hangi ekranın açılacağını [stage] söyler.
//
// Sunucu (gerçek proje ya da Mac'teki emulator) telefonda saklanır; Firebase bir kez başlatıldığı için
// değişince uygulama yeniden açılmalıdır (Geliştirici ekranı).

enum Stage { loading, welcome, consent, studentNo, pair, home }

const _kEmulator = 'server.emulator';
const _kHost = 'server.host';

class Session extends ChangeNotifier with WidgetsBindingObserver {
  Session._();
  static final instance = Session._();

  bool ready = false;
  bool emulator = false;
  String host = '192.168.1.105';
  String? error;

  Map<String, dynamic> claims = const {};
  bool consented = false;
  bool paired = false;
  int pending = 0;
  Timer? _timer;
  bool _flushing = false;

  List<String> get roles =>
      (claims['roles'] as List? ?? const []).whereType<String>().toList();
  String? get sid => claims['sid'] as String?;
  bool get staff =>
      roles.any(const {'inst_admin', 'dept_admin', 'instructor'}.contains);

  /// Öğrenci işleri: öğrenciye bağlı hesap ya da henüz numara bağlamamış (öğretmen olmayan) hesap.
  bool get student => sid != null || !staff;
  String get email => backend.user?.email ?? '';

  /// Öğrenci belgesindeki ad (NoticeCenter yazar): Auth'taki addan ve e-postadan önce gelir.
  String? studentName;

  /// Görünen ad: öğrenci belgesindeki ad, Auth'taki ad, yoksa e-postanın baş kısmı ("elif.yildiz" → "Elif Yildiz").
  /// E-posta numarayla başlıyorsa boş döner: selamda ve avatarda ad yazılmaz.
  String get name {
    for (final d in [studentName, backend.user?.displayName]) {
      if (d != null && d.trim().isNotEmpty) return d.trim();
    }
    final local = email
        .split('@')
        .first
        .replaceAll(RegExp(r'[._-]+'), ' ')
        .trim();
    if (local.startsWith(RegExp(r'\d'))) return '';
    return local
        .split(' ')
        .where((w) => w.isNotEmpty)
        .map((w) => w[0].toUpperCase() + w.substring(1))
        .join(' ');
  }

  Stage get stage {
    if (!ready) return Stage.loading;
    if (backend.user == null) return Stage.welcome;
    if (!staff && !consented) return Stage.consent;
    if (!staff && sid == null) return Stage.studentNo;
    // Öğretmen de olan öğrenci eşleştirmeden öğretmen ekranlarına geçer; yoklama verirken eşleştirir.
    if (sid != null && !paired && !staff) return Stage.pair;
    return Stage.home;
  }

  Future<void> start() async {
    final p = await SharedPreferences.getInstance();
    emulator = p.getBool(_kEmulator) ?? false;
    host = p.getString(_kHost) ?? host;
    try {
      await backend.connect(emulatorHost: emulator ? host : null);
      if (backend.user != null && !await _resume()) await _load(refresh: false);
    } catch (e) {
      error = '$e';
    }
    ready = true;
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (_claimsStale) _checkAccount();
      flush();
    });
    notifyListeners();
    flush();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkAccount();
      flush();
    }
  }

  /// Sunucu seçimi; uygulama yeniden açılınca geçerli olur.
  Future<void> saveServer({
    required bool emulator,
    required String host,
  }) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_kEmulator, emulator);
    await p.setString(_kHost, host.trim());
  }

  String get serverName => backend.serverName;

  // Claim'ler telefonda son bilinen hâliyle saklanır: internet yokken süresi dolmuş belirteç tazelenemez, öğrenci ve
  // öğretmen ilk açılış ekranlarına düşmesin. Sunucu her çağrıda belirteci yine kendisi doğrular.
  bool _claimsStale = false;

  /// Açılış: yetkiler telefonda varsa beklemeden onlarla açılır; belirteç arka planda tazelenir (_checkAccount).
  /// Belirteç bir saatte eskir; zayıf internette onu beklemek kapıdaki öğrenciyi logo ekranında tutardı.
  Future<bool> _resume() async {
    final p = await SharedPreferences.getInstance();
    final uid = backend.user?.uid;
    final raw = p.getString('claims.$uid');
    if (raw == null) return false;
    claims = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    _claimsStale = true;
    await _apply(p, uid);
    unawaited(_checkAccount());
    return true;
  }

  Future<void> _load({bool refresh = true}) async {
    final p = await SharedPreferences.getInstance();
    final uid = backend.user?.uid;
    _uid = uid;
    try {
      final c = await backend
          .claims(refresh: refresh)
          .timeout(const Duration(seconds: 12));
      // Beklerken başka hesaba geçildi: geç gelen cevap onun üstüne yazılmaz.
      if (backend.user?.uid != uid) return;
      claims = c;
      await p.setString('claims.$uid', jsonEncode(claims));
      _claimsStale = false;
    } catch (_) {
      if (backend.user?.uid != uid) return;
      final raw = p.getString('claims.$uid');
      if (raw == null) rethrow;
      claims = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      _claimsStale = true;
    }
    await _apply(p, uid);
  }

  /// Yetkilerden türeyen durum: onay, eşleşme, makbuz kuyruğunun sahibi.
  Future<void> _apply(SharedPreferences p, String? uid) async {
    _uid = uid;
    consented = p.getBool('consent.$uid') ?? false;
    paired = sid != null && p.getString('paired.$sid') != null;
    // Makbuzlar öğrenciye aittir: telefonda başka öğrenci oturum açarsa onunkileri göndermez (gönderse hesabı
    // "account"/"phone" ile reddedilip oturumu kapanırdı). Eski ortak kuyruk ilk öğrenciye geçer.
    Receipts.owner = sid;
    if (sid != null) await Receipts.adoptLegacy();
    await refreshPending();
  }

  Future<void> signIn(
    String email,
    String password, {
    bool create = false,
  }) async {
    if (backend.user != null) await backend.signOut();
    claims = const {};
    kickReason = null;
    if (create) {
      await backend.signUp(email.trim(), password);
    } else {
      await backend.signIn(email.trim(), password);
    }
    await _load();
    notifyListeners();
  }

  /// Google hesabıyla giriş. Kullanıcı vazgeçerse false döner, mevcut durum değişmez.
  Future<bool> signInWithGoogle() async {
    if (backend.user != null) await backend.signOut();
    kickReason = null;
    if (!await backend.signInWithGoogle()) return false;
    claims = const {};
    await _load();
    notifyListeners();
    return true;
  }

  Future<void> resetPassword(String email) =>
      backend.resetPassword(email.trim());

  Future<void> signOut() async {
    if (backend.user != null) await backend.signOut();
    Receipts.owner = null;
    _uid = null;
    claims = const {};
    studentName = null;
    consented = false;
    paired = false;
    pending = 0;
    rejected = const {};
    notifyListeners();
  }

  Future<void> acceptConsent() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('consent.${backend.user?.uid}', true);
    consented = true;
    notifyListeners();
  }

  /// Öğrenci numarasını bağlar (claimStudentNo). Cevap: linked | created | already.
  Future<String> claimNo(String no) async {
    final r = await backend.claimStudentNo(no.trim());
    await _load();
    notifyListeners();
    return r['status'] as String;
  }

  /// Bu telefonu öğrenciye eşleştirir (registerPhone). Anahtarı kaldırılmışsa yenisini üretir.
  Future<void> pair() async {
    Future<Map<String, dynamic>> register() async {
      final key = await phoneKey();
      return backend.registerPhone(
        base64.encode(key.point),
        Platform.isIOS ? 'iPhone' : 'Android telefon',
      );
    }

    Map<String, dynamic> r;
    try {
      r = await register();
    } on backend.CallError catch (e) {
      if (e.reason != 'removed') rethrow;
      await resetPhoneKey();
      r = await register();
    }
    final p = await SharedPreferences.getInstance();
    await p.setString('paired.$sid', r['keyId'] as String);
    paired = true;
    notifyListeners();
  }

  /// Bu telefonu kaldırır; yeniden eşleşmek için yeni anahtar üretilir.
  Future<void> unpair() async {
    final key = await phoneKey();
    await backend.removePhone(key.id);
    await resetPhoneKey();
    final p = await SharedPreferences.getInstance();
    await p.remove('paired.$sid');
    paired = false;
    notifyListeners();
  }

  /// Öğrencinin başka bir telefonunu kaldırır (Telefonlarım; kaybolan telefon).
  Future<void> removePhone(String keyId) => backend.removePhone(keyId);

  /// Öğrenci belgesindeki telefonlarla eşleşmeyi tazeler: bu telefon başka yerden kaldırıldıysa (yeni telefon
  /// eşleşti ya da Telefonlarım'dan kaldırıldı) eşleşme düşer, yoklama vermeden önce yeniden eşleştirilir.
  Future<void> syncPaired(List phones) async {
    if (!paired || sid == null) return;
    final id = (await phoneKey()).id;
    final me = phones
        .whereType<Map>()
        .where((p) => p['keyId'] == id)
        .firstOrNull;
    if (me == null || me['removedAt'] == null) return;
    final p = await SharedPreferences.getInstance();
    await p.remove('paired.$sid');
    paired = false;
    notifyListeners();
  }

  /// Numarayı bu hesaptan ayırır (yanlış numara). Önce bu telefon eski öğrenciden kaldırılır.
  Future<void> unlinkNo() async {
    final s = sid!;
    try {
      await backend.removePhone((await phoneKey()).id);
    } on backend.CallError catch (e) {
      if (e.reason != 'phone') rethrow;
    }
    await resetPhoneKey();
    await backend.unlinkSelf(s);
    final p = await SharedPreferences.getInstance();
    await p.remove('paired.$s');
    await _load();
    notifyListeners();
  }

  /// Numara başka hesaba bağlandıysa (K18) belirteç iptal edilmiştir: oturum kapanır. İptal edilmiş ya da silinmiş hesabı
  /// SDK belirteci tazelerken kendisi çıkarır; ekran da girişe döner.
  Future<void> _checkAccount() async {
    if (_checking) return;
    _checking = true;
    try {
      if (backend.user != null) await _check();
      if (backend.user == null && _uid != null) await signOut();
    } finally {
      _checking = false;
    }
  }

  bool _checking = false;

  Future<void> _check() async {
    final uid = backend.user?.uid;
    if (_claimsStale) {
      // Açılışta internet yoktu: claim'ler telefondakiydi, şimdi sunucudan tazelenir.
      try {
        final old = sid;
        await _load(refresh: false);
        if (backend.user?.uid != uid) return;
        if (!_claimsStale) notifyListeners();
        if (old != null && sid != old) await kicked();
      } catch (_) {}
      return;
    }
    try {
      final c = await backend.claims(refresh: true);
      if (backend.user?.uid != uid) return;
      if (sid != null && c['sid'] != sid) await kicked();
    } catch (_) {
      // ağ yoksa sonra
    }
  }

  /// Telefon ya da hesap artık bu öğrenciye bağlı değil.
  String? kickReason;
  Future<void> kicked([String reason = 'account']) async {
    kickReason = reason;
    // Telefon bu öğrenciden kaldırılmış: eşleşme işareti silinir, yeniden girişte telefon yeniden eşleşir (anahtarı
    // kaldırılmışsa pair yenisini üretir). Silinmezse her girişte aynı ret gelir, giriş-çıkış döngüsü olur.
    final s = sid;
    if (reason == 'phone' && s != null) {
      await (await SharedPreferences.getInstance()).remove('paired.$s');
    }
    await signOut();
  }

  /// Sonradan reddedilen, öğrencinin henüz görmediği makbuzlar (oturum → sebep). Bugün ekranı gösterir.
  var rejected = <String, Map<String, dynamic>>{};

  Future<void> dismissRejected(String eventId) async {
    final nonce = rejected[eventId]?['nonce'] as String?;
    if (nonce != null) await Receipts.markSeen(nonce);
    await refreshPending();
  }

  Future<void> refreshPending() async {
    pending = (await Receipts.all()).length;
    rejected = await Receipts.rejected();
    notifyListeners();
  }

  /// Cihaza yüklenmiş ama backend'e henüz bildirilmemiş onaylar (öğretmen; internet yokken). Hesaba aittir:
  /// başka hesap gönderirse yetkisi olmadığı için kesin ret alır ve onay kaybolurdu.
  String? _uid;
  String get _kLoads => 'pendingLoads.${_uid ?? '-'}';

  Future<List<Map<String, dynamic>>> pendingLoads() async {
    if (_uid == null) return [];
    final raw = (await SharedPreferences.getInstance()).getString(_kLoads);
    return raw == null
        ? []
        : (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
  }

  Future<void> _saveLoads(List<Map<String, dynamic>> l) async {
    if (_uid == null) return;
    await (await SharedPreferences.getInstance()).setString(
      _kLoads,
      jsonEncode(l),
    );
  }

  /// Cihazın onayını telefona yazar; gönderilene kadar kalır (uygulama kapanırsa da kaybolmasın).
  Future<void> rememberLoad(Map<String, dynamic> load) async {
    final l = await pendingLoads();
    if (!l.any((x) => x['proof'] == load['proof'])) {
      await _saveLoads([...l, load]);
    }
  }

  /// Onayı backend'e verir (deviceLoaded). Geçici hatada (ağ) telefonda saklar, sonra [flush] gönderir.
  /// true: kaydedildi; false: bekliyor. Kesin ret (proof, ended…) hata fırlatır.
  Future<bool> confirmLoad(Map<String, dynamic> load) async {
    try {
      await backend.deviceLoaded(
        eventId: load['eventId'] as String,
        deviceId: load['deviceId'] as String,
        issuedAt: load['issuedAt'] as int,
        proof: load['proof'] as String,
      );
      final l = (await pendingLoads())
        ..removeWhere((x) => x['proof'] == load['proof']);
      await _saveLoads(l);
      return true;
    } on backend.CallError catch (e) {
      if (!e.retry) {
        final l = (await pendingLoads())
          ..removeWhere((x) => x['proof'] == load['proof']);
        await _saveLoads(l);
        rethrow;
      }
      final l = await pendingLoads();
      if (!l.any((x) => x['proof'] == load['proof'])) {
        await _saveLoads([...l, load]);
      }
      return false;
    }
  }

  /// Açık yoklama sayfasının kendi gönderdiği makbuz (nonce): aynı anda buradan da gönderilirse sayfa kendi kaydına
  /// "already" alırdı.
  String? sending;

  /// Bekleyen makbuzları ve yükleme onaylarını gönderir. İlk geçici hatada durur, telefonda kalırlar.
  Future<void> flush() async {
    for (final load in await pendingLoads()) {
      try {
        if (!await confirmLoad(load)) break;
      } catch (_) {
        // kesin ret: listeden çıktı
      }
    }
    if (_flushing || backend.user == null) return;
    final list = await Receipts.all();
    if (list.isEmpty) return;
    _flushing = true;
    String? kick;
    try {
      for (final rc in list) {
        if (rc['nonce'] == sending) continue;
        final s = await backend.submit(rc);
        if (s.retry) break;
        await Receipts.settle(rc, status: s.status, reason: s.reason);
        if (const {'account', 'phone'}.contains(s.reason)) kick ??= s.reason;
      }
    } finally {
      _flushing = false;
    }
    await refreshPending();
    if (kick != null) await kicked(kick);
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
