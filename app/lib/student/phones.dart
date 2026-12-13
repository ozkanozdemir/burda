import 'package:flutter/material.dart';

import '../device.dart' show phoneKey;
import '../session.dart';
import '../staff/data.dart' show Doc, ms;
import '../ui/reasons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'notices.dart';

// Telefonlarım (design/index.html 9b): yoklamayı veren telefon ve önceki telefonlar. Öğrencinin tek etkin telefonu olur
// (registerPhone): yeni telefonda giriş yapıp eşleştirince eskisi kendiliğinden kaldırılır. Kaybolan telefon buradan
// kaldırılır; kaldırılan telefon bu andan sonra makbuz gönderemez (submitCheckin).

class PhonesScreen extends StatefulWidget {
  const PhonesScreen({super.key});
  @override
  State<PhonesScreen> createState() => _PhonesScreenState();
}

class _PhonesScreenState extends State<PhonesScreen> {
  final c = NoticeCenter.instance;
  String? _mine;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    c.ensure();
    phoneKey().then((k) {
      if (mounted) setState(() => _mine = k.id);
    }, onError: (_) {});
  }

  void _toast(String s) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));

  Future<void> _remove(Map p) async {
    final mine = p['keyId'] == _mine;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          mine
              ? 'Bu telefon kaldırılsın mı?'
              : '${phoneLabel(p)} kaldırılsın mı?',
        ),
        content: Text(
          mine
              ? 'Bu telefondan yoklama verilemez; yeniden eşleştirmen gerekir.'
              : 'Bu telefon bu andan sonra yoklama veremez. Kaybolduysa ya da senin değilse kaldır.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Kaldır'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      if (mine) {
        await Session.instance.unpair();
      } else {
        await Session.instance.removePhone(p['keyId'] as String);
      }
      if (mounted) _toast('Telefon kaldırıldı');
    } catch (e) {
      if (mounted) _toast('Olmadı: ${errorText(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pair() async {
    setState(() => _busy = true);
    try {
      await Session.instance.pair();
    } catch (e) {
      if (mounted) _toast('Olmadı: ${errorText(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: AppScreen(
      plain: true,
      child: ListenableBuilder(
        listenable: Listenable.merge([c, Session.instance]),
        builder: (context, _) {
          final phones =
              (c.student?['phones'] as List? ?? const [])
                  .whereType<Map>()
                  .toList()
                ..sort((a, b) => ms(b['pairedAt']) - ms(a['pairedAt']));
          final active = phones.where((p) => p['removedAt'] == null).toList();
          final old = phones
              .where((p) => p['removedAt'] != null)
              .take(5)
              .toList();
          // Telefon başına son yoklama: kayıttaki phoneKeyId.
          final last = <String, int>{};
          final List<Doc> atts = c.data?.attendance.values.toList() ?? const [];
          for (final a in atts) {
            final k = a['phoneKeyId'];
            final at = ms(a['deviceTime']);
            if (k is String && at > (last[k] ?? 0)) last[k] = at;
          }
          final paired = active.any((p) => p['keyId'] == _mine);
          return ListView(
            padding: const EdgeInsets.only(bottom: 40),
            children: [
              Row(
                children: [
                  RoundButton(
                    'back',
                    label: 'Geri',
                    onTap: () => Navigator.pop(context),
                  ),
                  Expanded(
                    child: Text(
                      'Telefonlarım',
                      textAlign: TextAlign.center,
                      style: t(17, w: FontWeight.w800),
                    ),
                  ),
                  const SizedBox(width: 44),
                ],
              ),
              const SizedBox(height: 18),
              const Lead(
                'Yoklamayı bu telefondan verirsin',
                'Tek telefon eşleşir. Yeni telefonda giriş yapıp eşleştirince eskisi kendiliğinden kaldırılır.',
              ),
              const SizedBox(height: 18),
              if (c.student == null)
                const Padding(
                  padding: EdgeInsets.all(30),
                  child: Center(child: CircularProgressIndicator()),
                )
              else ...[
                _list([for (final p in active) _row(p, last, removable: true)]),
                if (active.isEmpty)
                  Text('Eşleşmiş telefon yok.', style: t(14, c: C.muted)),
                if (!paired) ...[
                  const SizedBox(height: 14),
                  BButton(
                    active.isEmpty
                        ? 'Bu telefonu eşleştir'
                        : 'Bu telefonu eşleştir, öbürünü kaldır',
                    icon: 'phone',
                    busy: _busy,
                    onPressed: _mine == null ? null : _pair,
                  ),
                ],
                if (old.isNotEmpty) ...[
                  const SizedBox(height: 22),
                  Text(
                    'Önceki telefonlar',
                    style: t(13, w: FontWeight.w800, c: C.muted),
                  ),
                  const SizedBox(height: 8),
                  _list([for (final p in old) _row(p, last, removable: false)]),
                ],
              ],
              const SizedBox(height: 22),
              const CheckRow(
                'Kaldırılan telefon yoklama veremez',
                sub:
                    'Kaybolan telefonu buradan kaldır; önce aldığı makbuzlar geçerli kalır',
                kind: CheckKind.todo,
                icon: 'x',
              ),
              const SizedBox(height: 10),
              const CheckRow(
                'Eşleşme bildirimlere düşer',
                sub:
                    'Başkası numaranla telefon eşleştirirse Bildirimler\'de görürsün',
                kind: CheckKind.todo,
                icon: 'bell',
              ),
            ],
          );
        },
      ),
    ),
  );

  Widget _list(List<Widget> rows) => rows.isEmpty
      ? const SizedBox.shrink()
      : Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            boxShadow: shadow,
          ),
          child: Column(
            children: [
              for (final (i, r) in rows.indexed) ...[
                if (i > 0) const Divider(height: 1, color: C.line),
                r,
              ],
            ],
          ),
        );

  Widget _row(Map p, Map<String, int> last, {required bool removable}) {
    final mine = p['keyId'] == _mine;
    final paired = ms(p['pairedAt']);
    final removed = p['removedAt'] != null ? ms(p['removedAt']) : null;
    String day(int v) => dayMonth(DateTime.fromMillisecondsSinceEpoch(v));
    final since = paired > 0 ? '${day(paired)}\'den beri' : '';
    final l = last[p['keyId']];
    final lastText = l == null ? '' : ' · son yoklama ${day(l)}';
    final sub = removed != null
        ? '${day(removed)}\'de kaldırıldı$lastText'
        : '${mine ? 'Bu telefon · ' : ''}$since$lastText';
    final isNew =
        removed == null &&
        DateTime.now().millisecondsSinceEpoch - paired < 14 * 86400000;
    final on = mine && removed == null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: on ? C.ok : C.soft,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: BIcon('phone', size: 18, color: on ? C.ink : C.ink2),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(phoneLabel(p), style: t(14.5, w: FontWeight.w800)),
                Text(sub, style: t(12.5, c: C.muted)),
              ],
            ),
          ),
          if (isNew)
            Container(
              margin: const EdgeInsets.only(right: 6),
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: C.brandS,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                'Yeni',
                style: t(12, w: FontWeight.w800, c: C.brandD),
              ),
            ),
          if (removable)
            GestureDetector(
              onTap: _busy ? null : () => _remove(p),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: C.badS,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  'Kaldır',
                  style: t(13, w: FontWeight.w800, c: C.bad),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
