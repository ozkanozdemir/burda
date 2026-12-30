import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../backend.dart' as backend;
import '../dev_page.dart';
import '../session.dart';
import '../staff/data.dart' show Doc;
import '../student/notices.dart';
import '../student/notices_screen.dart';
import '../student/phones.dart';
import '../ui/reasons.dart';
import '../ui/sheet.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'welcome.dart' show showServerSheet;

// Profil: üstte kimlik kartı (kim, hangi numara, hangi hesap), altında role göre satırlar, çıkış ve en altta deneme
// araçları (sunucu, Geliştirici ekranı).

const roleNames = {
  'inst_admin': 'Kurum yöneticisi',
  'dept_admin': 'Bölüm yöneticisi',
  'instructor': 'Öğretmen',
  'advisor': 'Danışman',
  'student': 'Öğrenci',
};

/// pubspec.yaml'daki sürüm; tutmazsa test/ekran/profil_test.dart düşer.
const appVersion = '1.0.0';

/// Şimdilik tek kurum (backend.institution).
const _school = 'Kütahya Dumlupınar Üniversitesi';
const _panel = 'burda-yoklama.web.app';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _center = NoticeCenter.instance;
  bool _busy = false;

  /// Bölümün adı: öğrenci belgesinde yalnızca kimliği durur.
  String? _deptId;
  String? _dept;

  @override
  void initState() {
    super.initState();
    _center
      ..ensure()
      ..addListener(_loadDept);
    _loadDept();
  }

  @override
  void dispose() {
    _center.removeListener(_loadDept);
    super.dispose();
  }

  Future<void> _loadDept() async {
    final id = _center.student?['departmentId'] as String?;
    if (id == _deptId) return;
    _deptId = id;
    _dept = null;
    if (id == null) return;
    try {
      final d = await backend.db
          .collection('institutions')
          .doc(backend.institution)
          .collection('departments')
          .doc(id)
          .get();
      if (mounted) setState(() => _dept = d.data()?['name'] as String?);
    } catch (_) {
      _deptId = null; // internet yok: sonraki değişiklikte yeniden denenir
    }
  }

  void _open(Widget page) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

  String get _pendingText =>
      '${Session.instance.pending} yoklaman henüz panele gitmedi.';

  Future<void> _signOut() async {
    final s = Session.instance;
    final ok = await confirmSheet(
      context,
      title: 'Çıkış yapılsın mı?',
      text: s.pending > 0
          ? '$_pendingText Yeniden girersen gönderilir; süresi dolarsa sayılmaz.'
          : s.paired
          ? 'Telefonun eşleşmiş kalır; aynı hesapla girince kaldığın yerden devam edersin.'
          : 'Aynı hesapla yeniden girebilirsin.',
      action: 'Çıkış yap',
      danger: true,
    );
    if (ok) await s.signOut();
  }

  Future<void> _unlink() async {
    final s = Session.instance;
    final ok = await confirmSheet(
      context,
      title: 'Numara ayrılsın mı?',
      text: [
        'Numaran bu hesaptan ayrılır, bu telefon da kaldırılır.',
        if (!s.staff) 'Sonra doğru numaranı yazarsın.',
        if (s.pending > 0) '$_pendingText Ayırırsan sayılmaz.',
      ].join(' '),
      action: 'Numarayı ayır',
      danger: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await s.unlinkNo();
      if (mounted) toast(context, 'Numara ayrıldı', kind: ToastKind.ok);
    } catch (e) {
      if (mounted) {
        toast(
          context,
          'Numara ayrılamadı. ${errorText(e)}',
          kind: ToastKind.bad,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copyPanel() async {
    await Clipboard.setData(const ClipboardData(text: 'https://$_panel'));
    if (mounted) toast(context, 'Panel adresi kopyalandı', kind: ToastKind.ok);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([Session.instance, _center]),
    builder: (context, _) {
      final s = Session.instance;
      return AppList(
        children: [
          _IdCard(student: _center.student, dept: _dept),
          if (s.sid != null)
            ListCard(
              indent: _Row.indent,
              children: [
                _Row(
                  icon: 'phone',
                  title: 'Telefonlarım',
                  sub: s.paired
                      ? 'Yoklamayı bu telefon veriyor'
                      : 'Bu telefon eşleşmedi',
                  bg: s.paired ? C.ok : C.soft,
                  fg: s.paired ? C.ink : C.ink2,
                  onTap: () => _open(const PhonesScreen()),
                ),
                _Row(
                  icon: 'bell',
                  title: 'Bildirimler',
                  sub: _center.unread > 0
                      ? '${_center.unread} yeni bildirim'
                      : 'Yeni bildirim yok',
                  bg: _center.unread > 0 ? C.brandS : C.soft,
                  fg: _center.unread > 0 ? C.brandD : C.ink2,
                  onTap: () => _open(const NoticesScreen()),
                ),
              ],
            ),
          ListCard(
            indent: _Row.indent,
            children: [
              if (s.staff)
                _Row(
                  icon: 'grid',
                  title: 'Web paneli',
                  sub: _panel,
                  action: 'Kopyala',
                  onTap: _copyPanel,
                ),
              _Row(
                icon: 'shield',
                title: 'Gizlilik',
                sub: s.sid == null
                    ? 'Öğrenci verisi ve düzeltmelerin'
                    : 'Ne tutulur, ne zaman silinir',
                onTap: () => _showPrivacy(context, student: s.sid != null),
              ),
              if (s.sid != null)
                _Row(
                  icon: 'user',
                  title: 'Numaram yanlış',
                  sub: _busy ? 'Numara ayrılıyor…' : 'Ayır, doğrusunu yaz',
                  onTap: _busy ? null : _unlink,
                ),
            ],
          ),
          ListCard(
            children: [
              _Row(
                icon: 'logout',
                title: 'Çıkış yap',
                bg: C.badS,
                fg: C.bad,
                ink: C.bad,
                chev: false,
                onTap: _signOut,
              ),
            ],
          ),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Sürüm $appVersion', style: T.meta),
              Tappable(
                hit: true,
                radius: 10,
                onTap: () => _showDev(context),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Text(
                    'Deneme araçları',
                    style: T.meta.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ],
      );
    },
  );
}

/// Kimlik kartı: ekranın odağı. Koyu zeminde ad, tek büyük değer olarak maskeli numara, altında kurum ve hesap.
class _IdCard extends StatelessWidget {
  const _IdCard({this.student, this.dept});
  final Doc? student;
  final String? dept;
  @override
  Widget build(BuildContext context) {
    final s = Session.instance;
    final sid = s.sid;
    final no =
        student?['no'] as String? ??
        (sid != null && sid.startsWith('n-') ? sid.substring(2) : null);
    final roles = s.roles.map((r) => roleNames[r] ?? r).join(' · ');
    // E-postası numarayla başlayan hesabın adı bilinmez: rolü ad yerine geçer.
    final named = s.name.isNotEmpty;
    final sub = [if (named) roles, ?dept].where((x) => x.isNotEmpty);
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: C.ink,
        borderRadius: BorderRadius.circular(R.hero),
        boxShadow: liftShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Av(s.name, size: 60),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        named ? s.name : roles,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: T.h2.on(Colors.white),
                      ),
                    ),
                    if (sub.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(sub.join(' · '), style: T.meta.on(C.darkMuted)),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (no != null) ...[
            const SizedBox(height: 20),
            Semantics(
              label:
                  'Öğrenci numarası, sonu ${no.substring(no.length > 3 ? no.length - 3 : 0).split('').join(' ')}',
              excludeSemantics: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Öğrenci numarası', style: T.meta.on(C.darkMuted)),
                  const SizedBox(height: 4),
                  // Noktalar kendi aralarında sık, rakamlardan ayrı: numara üç parça okunur.
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text.rich(
                      TextSpan(
                        children: [
                          for (final (i, part) in maskNo(
                            no,
                          ).split('•••').indexed) ...[
                            if (i > 0) ...const [
                              TextSpan(
                                text: ' ••',
                                style: TextStyle(letterSpacing: -5),
                              ),
                              TextSpan(text: '• '),
                            ],
                            TextSpan(text: part),
                          ],
                        ],
                      ),
                      style: T.numeral.on(Colors.white),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 18),
          const SizedBox(height: 1, child: ColoredBox(color: C.darkLine)),
          const SizedBox(height: 14),
          Text(
            _school,
            style: t(15, w: FontWeight.w700, c: Colors.white, h: 1.35),
          ),
          if (s.email.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              s.email,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: T.meta.on(C.darkMuted),
            ),
          ],
        ],
      ),
    );
  }
}

/// Grup satırı: ikon dairesi, ad ve kısa bilgi. Dokunulursa sağda ok ya da eylemin adı ([action]) durur.
class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.title,
    this.sub,
    this.action,
    this.onTap,
    this.bg = C.soft,
    this.fg = C.ink2,
    this.ink = C.ink,
    this.chev = true,
  });
  final String icon;
  final String title;
  final String? sub;
  final String? action;
  final VoidCallback? onTap;
  final Color bg;
  final Color fg;
  final Color ink;
  final bool chev;

  /// Ayırıcı yazının hizasından başlar.
  static const indent = 68.0;

  @override
  Widget build(BuildContext context) {
    final row = Container(
      constraints: const BoxConstraints(minHeight: 60),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      child: Row(
        children: [
          IconDisc(icon, size: 40, icon: 19, bg: bg, fg: fg),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Eylem başlığın yanında durur; alt satır (adres) büyük yazıda da bölünmez.
                Row(
                  children: [
                    Expanded(child: Text(title, style: T.item.on(ink))),
                    if (action != null)
                      Text(
                        action!,
                        style: t(14, w: FontWeight.w800, c: C.brandD),
                      ),
                  ],
                ),
                if (sub != null) Text(sub!, style: T.meta),
              ],
            ),
          ),
          if (action == null && onTap != null && chev) ...[
            const SizedBox(width: 6),
            const BIcon('chev', size: 18, color: C.ctl),
          ],
        ],
      ),
    );
    return onTap == null
        ? MergeSemantics(child: row)
        : Tappable(onTap: onTap, radius: R.row, scale: 1, child: row);
  }
}

/// Aydınlatmanın özeti. Tam metin yayında değil; olmayan yere bağlantı verilmez.
Future<void> _showPrivacy(
  BuildContext context, {
  required bool student,
}) => showBSheet<void>(
  context,
  (_) => SheetFrame(
    title: 'Gizlilik',
    text: 'Veriler yalnızca yoklama için kullanılır.',
    close: true,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, (title, text))
            in (student
                    ? const [
                        (
                          'Tutulur',
                          'Adın, numaran, bölümün ve e-\u2060postan; ders kayıtların, yoklamaların, öğretmenine gönderdiğin istekler ve telefonunun anahtarı.',
                        ),
                        (
                          'Tutulmaz',
                          'Konumun, telefonunun ağ kimliği (MAC), rehberin ve fotoğrafların.',
                        ),
                        ('Ne zaman silinir', 'Dönem sonundan bir yıl sonra.'),
                        (
                          'Kim sorumlu',
                          'Verinin sorumlusu üniversiten; burda onun adına işler.',
                        ),
                      ]
                    : const [
                        (
                          'Öğrenci numaraları',
                          'Listelerde maskeli görünür: ilk dört ve son üç hane.',
                        ),
                        (
                          'Düzeltmelerin',
                          'Her düzeltme adınla ve saatiyle kaydedilir; öğrenci değişikliği uygulamasında görür.',
                        ),
                        (
                          'Mazeretler',
                          'Rapor ve sağlık ayrıntısı tutulmaz; nota da yazma.',
                        ),
                        (
                          'Ne zaman silinir',
                          'Yoklama verisi dönem sonundan bir yıl sonra silinir.',
                        ),
                      ])
                .indexed) ...[
          if (i > 0) ...[
            const SizedBox(height: 14),
            const SizedBox(height: 1, child: ColoredBox(color: C.line)),
            const SizedBox(height: 14),
          ],
          Text(title, style: T.item),
          const SizedBox(height: 2),
          Text(text, style: T.body),
        ],
        const SizedBox(height: 8),
      ],
    ),
  ),
);

/// Deneme araçları: sunucu seçimi ve Geliştirici ekranı.
Future<void> _showDev(BuildContext context) => showBSheet<void>(
  context,
  (c) => SheetFrame(
    title: 'Deneme araçları',
    text: 'Uygulamayı sınayanlar için. Yoklama vermek için gerekmez.',
    close: true,
    child: Column(
      children: [
        for (final (i, (icon, title, sub, open)) in [
          (
            'cloud',
            'Sunucu',
            Session.instance.serverName,
            () => showServerSheet(context),
          ),
          (
            'device',
            'Geliştirici ekranı',
            'Adım süreleri, elle cihaz ayarı, bekleyen makbuzlar',
            () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const TestPage())),
          ),
        ].indexed) ...[
          if (i > 0) const SizedBox(height: 8),
          DecoratedBox(
            decoration: BoxDecoration(
              color: C.soft,
              borderRadius: BorderRadius.circular(R.row),
            ),
            child: _Row(
              icon: icon,
              title: title,
              sub: sub,
              bg: Colors.white,
              onTap: () {
                Navigator.pop(c);
                open();
              },
            ),
          ),
        ],
      ],
    ),
  ),
);
