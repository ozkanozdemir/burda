import 'package:flutter/material.dart';

import '../dev_page.dart';
import '../session.dart';
import '../student/notices.dart';
import '../student/notices_screen.dart';
import '../student/phones.dart';
import '../ui/reasons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'welcome.dart' show showServerSheet;

// Profil: hesap, roller, öğrenci numarası, bu telefon, çıkış; deneme için sunucu ve Geliştirici ekranı.

const roleNames = {
  'inst_admin': 'Kurum yöneticisi',
  'dept_admin': 'Bölüm yöneticisi',
  'instructor': 'Öğretmen',
  'advisor': 'Danışman',
  'student': 'Öğrenci',
};

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _busy = false;

  Future<void> _do(Future<void> Function() job, String done) async {
    setState(() => _busy = true);
    try {
      await job();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(done)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Olmadı: ${errorText(e)}')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(String title, String text, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Vazgeç'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    final s = Session.instance;
    final roles = s.roles.map((r) => roleNames[r] ?? r).join(' · ');
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 120),
        children: [
          Text('Profil', style: t(28, w: FontWeight.w800, ls: -.035)),
          const SizedBox(height: 16),
          _Card(
            child: Row(
              children: [
                Av(s.name, size: 60),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.name, style: t(18, w: FontWeight.w800, ls: -.015)),
                      Text(s.email, style: t(13.5, c: C.muted)),
                      if (roles.isNotEmpty)
                        Text(
                          roles,
                          style: t(13, w: FontWeight.w700, c: C.brandD),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (s.sid != null) ...[
            const SizedBox(height: 10),
            _Card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Öğrenci',
                    style: t(13, w: FontWeight.w700, c: C.muted),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Numara bağlı · ${s.sid}',
                    style: t(15, w: FontWeight.w700, num: true),
                  ),
                  const SizedBox(height: 12),
                  CheckRow(
                    s.paired ? 'Bu telefon eşleşti' : 'Bu telefon eşleşmedi',
                    sub: s.paired ? 'Yoklamayı bu telefon verir' : null,
                    kind: s.paired ? CheckKind.ok : CheckKind.todo,
                    icon: 'phone',
                  ),
                  const SizedBox(height: 8),
                  ListenableBuilder(
                    listenable: NoticeCenter.instance..ensure(),
                    builder: (context, _) {
                      final n = NoticeCenter.instance;
                      final phones = (n.student?['phones'] as List? ?? const [])
                          .whereType<Map>()
                          .where((p) => p['removedAt'] == null)
                          .length;
                      return Column(
                        children: [
                          _NavRow(
                            'bell',
                            'Bildirimler',
                            n.unread > 0 ? '${n.unread} yeni' : '',
                            () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const NoticesScreen(),
                              ),
                            ),
                          ),
                          _NavRow(
                            'phone',
                            'Telefonlarım',
                            n.student == null ? '' : '$phones',
                            () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const PhonesScreen(),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (s.paired)
                        BButton(
                          'Bu telefonu kaldır',
                          kind: BKind.ghost,
                          small: true,
                          onPressed: _busy
                              ? null
                              : () async {
                                  if (await _confirm(
                                    'Bu telefon kaldırılsın mı?',
                                    'Bu telefondan yoklama verilemez; yeniden eşleştirmen gerekir.',
                                    'Kaldır',
                                  )) {
                                    await _do(s.unpair, 'Telefon kaldırıldı');
                                  }
                                },
                        ),
                      BButton(
                        'Numarayı ayır',
                        kind: BKind.ghost,
                        small: true,
                        onPressed: _busy
                            ? null
                            : () async {
                                if (await _confirm(
                                  'Numara ayrılsın mı?',
                                  'Yanlış numara yazdıysan ayır ve doğrusunu yaz. Bu telefon da kaldırılır.',
                                  'Ayır',
                                )) {
                                  await _do(s.unlinkNo, 'Numara ayrıldı');
                                }
                              },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          _Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Deneme',
                  style: t(13, w: FontWeight.w700, c: C.muted),
                ),
                const SizedBox(height: 6),
                Text(
                  'Sunucu: ${s.serverName}',
                  style: t(14.5, w: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    BButton(
                      'Sunucu',
                      kind: BKind.ghost,
                      small: true,
                      icon: 'gear',
                      onPressed: () => showServerSheet(context),
                    ),
                    BButton(
                      'Geliştirici',
                      kind: BKind.ghost,
                      small: true,
                      icon: 'grid',
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const TestPage()),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          BButton(
            'Çıkış yap',
            kind: BKind.ghost,
            icon: 'logout',
            onPressed: () => s.signOut(),
          ),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(26),
      boxShadow: shadow,
    ),
    child: child,
  );
}

/// Profil satırı: ikon, ad, sağda değer ve ok.
class _NavRow extends StatelessWidget {
  const _NavRow(this.icon, this.label, this.value, this.onTap);
  final String icon;
  final String label;
  final String value;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(14),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 2),
      child: Row(
        children: [
          BIcon(icon, size: 19, color: C.ink2),
          const SizedBox(width: 12),
          Expanded(
            child: Text(label, style: t(15, w: FontWeight.w700)),
          ),
          if (value.isNotEmpty)
            Text(
              value,
              style: t(
                13.5,
                w: FontWeight.w700,
                c: value.endsWith('yeni') ? C.brandD : C.muted,
                num: true,
              ),
            ),
          const SizedBox(width: 6),
          const BIcon('chev', size: 16, color: C.muted),
        ],
      ),
    ),
  );
}
