import 'package:flutter/material.dart';

import '../device.dart' show phoneKey;
import '../session.dart';
import '../staff/data.dart' show Doc, ms;
import '../ui/reasons.dart';
import '../ui/sheet.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'data.dart';
import 'notices.dart';

// Telefonlarım (design/index.html 9b): yoklamayı veren telefon ve önceki telefonlar. Öğrencinin tek etkin telefonu olur
// (registerPhone): yeni telefonda giriş yapıp eşleştirince eskisi kendiliğinden kaldırılır, kaç kez değiştirildiği
// sınırlı değildir. Kaldırılan telefon bu andan sonra makbuz gönderemez (submitCheckin), önceki makbuzları geçerlidir.

class PhonesScreen extends StatefulWidget {
  const PhonesScreen({super.key});
  @override
  State<PhonesScreen> createState() => _PhonesScreenState();
}

class _PhonesScreenState extends State<PhonesScreen> {
  final c = NoticeCenter.instance;

  /// Kendi aboneliği: gelmezse "Tekrar dene" yalnızca bunu yeniden kurar.
  var _student = watchMyStudent();
  String? _mine;

  /// Bu telefonun anahtarı okunana kadar ekran "başka telefon" demesin.
  bool _known = false;

  /// Üstünde iş süren telefonun anahtarı; eşleştirirken [_pairing].
  String? _busy;
  static const _pairing = '';

  @override
  void initState() {
    super.initState();
    c.ensure();
    phoneKey().then((k) => _mine = k.id).catchError((_) => '').whenComplete(() {
      if (mounted) setState(() => _known = true);
    });
  }

  Future<void> _do(
    String key,
    Future<void> Function() job,
    String done,
    String failed,
  ) async {
    setState(() => _busy = key);
    try {
      await job();
      if (mounted) toast(context, done, kind: ToastKind.ok);
    } catch (e) {
      if (mounted) {
        toast(context, '$failed ${errorText(e)}', kind: ToastKind.bad);
      }
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _remove(Map p) async {
    final mine = p['keyId'] == _mine;
    final ok = await confirmSheet(
      context,
      title: mine
          ? 'Bu telefon kaldırılsın\u00a0mı?'
          : '${phoneLabel(p)} kaldırılsın\u00a0mı?',
      text: mine
          ? 'Yeniden eşleştirene kadar bu telefondan yoklama veremezsin. Daha önce aldığın yoklamalar geçerli kalır.'
          : 'Bu telefon artık yoklama veremez. Daha önce aldığı yoklamalar geçerli kalır.',
      action: 'Telefonu kaldır',
      danger: true,
    );
    if (!ok || !mounted) return;
    final key = p['keyId'] as String;
    final s = Session.instance;
    await _do(
      key,
      mine ? s.unpair : () => s.removePhone(key),
      'Telefon kaldırıldı',
      'Telefon kaldırılamadı.',
    );
  }

  Future<void> _pair(List<Map> active) async {
    if (active.isNotEmpty) {
      final old = active.map(phoneLabel).join(' ve ');
      final ok = await confirmSheet(
        context,
        title: 'Yoklama bu telefona geçsin\u00a0mi?',
        text: '$old kaldırılır ve artık yoklama veremez.',
        action: 'Bu telefona geç',
      );
      if (!ok || !mounted) return;
    }
    await _do(
      _pairing,
      Session.instance.pair,
      'Bu telefon eşleşti',
      'Telefon eşleşmedi.',
    );
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<Doc?>(
    stream: _student,
    builder: (context, snap) => ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final s = snap.data ?? c.student;
        return AppPage(
          children: [
            const BackRow(),
            if (s != null && _known)
              ..._body((s['phones'] as List? ?? const []).whereType<Map>())
            else if (s == null && snap.hasError)
              StateCard.error(
                errorText(snap.error!),
                title: 'Telefonların yüklenemedi',
                onRetry: () => setState(() => _student = watchMyStudent()),
              )
            else ...[
              const Skeleton(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Bone(w: 260, h: 28, r: 14, color: C.line2),
                    SizedBox(height: 14),
                    Bone(w: 190, h: 18, color: C.line2),
                  ],
                ),
              ),
              Skeleton.hero(height: 226),
              Skeleton.rows(1),
            ],
          ],
        );
      },
    ),
  );

  List<Widget> _body(Iterable<Map> all) {
    final phones = all.toList()
      ..sort((a, b) => ms(b['pairedAt']) - ms(a['pairedAt']));
    final active = phones.where((p) => p['removedAt'] == null).toList();
    final old = phones.where((p) => p['removedAt'] != null).toList();
    final mine = active.where((p) => p['keyId'] == _mine).firstOrNull;
    final others = active.where((p) => p != mine).toList();
    // Telefon başına son yoklama: kayıttaki phoneKeyId.
    final last = <String, int>{};
    for (final a in c.data?.attendance.values ?? const <Doc>[]) {
      final k = a['phoneKeyId'];
      final at = ms(a['deviceTime']);
      if (k is String && at > (last[k] ?? 0)) last[k] = at;
    }
    final (title, text) = switch ((mine != null, others.length)) {
      (true, 0) => (
        'Yoklamayı bu telefon veriyor',
        'Aynı anda tek telefon eşleşir.',
      ),
      (false, 0) => (
        'Bu telefon eşleşmedi',
        'Yoklamayı eşleşen telefon verir. Bu telefonu eşleştir, derste hazır olsun.',
      ),
      (false, 1) => (
        'Yoklamayı başka telefonun veriyor',
        'İstersen yoklamayı bu telefona geçir.',
      ),
      _ => (
        '${active.length} telefonun yoklama verebiliyor',
        'Artık kullanmadığını kaldır.',
      ),
    };
    return [
      Lead(title, text),
      for (final p in [?mine, ...others])
        _ActivePhone(
          phone: p,
          mine: p == mine,
          last: last[p['keyId']],
          busy: _busy == p['keyId'],
          onRemove: _busy == null ? () => _remove(p) : null,
        ),
      if (mine == null)
        BButton(
          active.isEmpty ? 'Bu telefonu eşleştir' : 'Bu telefona geç',
          icon: 'phone',
          busy: _busy == _pairing,
          busyLabel: 'Eşleşiyor…',
          onPressed: _mine == null || _busy != null
              ? null
              : () => _pair(active),
        ),
      if (old.isNotEmpty)
        _Section(
          'Önceki telefonların',
          ListCard(
            indent: 68,
            children: [for (final p in old) _OldPhone(p, last[p['keyId']])],
          ),
        ),
      _Section(
        'Telefonun değişirse',
        BoxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Yeni telefon aldın', style: T.item),
              const SizedBox(height: 2),
              Text(
                'Yeni telefonunda hesabınla gir ve eşleştir. Eskisi o anda kaldırılır; istediğin kadar değiştirebilirsin.',
                style: T.body,
              ),
              const SizedBox(height: 14),
              const SizedBox(height: 1, child: ColoredBox(color: C.line)),
              const SizedBox(height: 14),
              Text('Telefonunu kaybettin', style: T.item),
              const SizedBox(height: 2),
              Text(
                'Yenisini eşleştirince kaybolan yoklama veremez. Yeni telefonun yoksa bölümünden kaldırmasını iste, derste de öğretmenine söyle.',
                style: T.body,
              ),
            ],
          ),
        ),
      ),
    ];
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title, this.child);
  final String title;
  final Widget child;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [SectionTitle(title), const SizedBox(height: 10), child],
    ),
  );
}

String _day(Object? at) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms(at));
  return '${dayMonth(d)} ${d.year}';
}

/// Yoklama verebilen telefon: adı, durumu, ne zamandır eşleşmiş ve son yoklaması.
class _ActivePhone extends StatelessWidget {
  const _ActivePhone({
    required this.phone,
    required this.mine,
    required this.last,
    required this.busy,
    required this.onRemove,
  });
  final Map phone;
  final bool mine;
  final int? last;
  final bool busy;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final paired = ms(phone['pairedAt']);
    final facts = [
      if (paired > 0) ('Eşleşti', _day(paired)),
      if (last case final l?)
        (
          'Son yoklama',
          '${relDay(DateTime.fromMillisecondsSinceEpoch(l))} ${hm(l)}',
        ),
    ];
    return BoxCard(
      padding: const EdgeInsets.all(20),
      radius: R.hero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconDisc(
                'phone',
                size: 52,
                icon: 24,
                bg: mine ? C.ok : C.soft,
                fg: mine ? C.ink : C.ink2,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(phoneLabel(phone), style: T.h2),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          mine ? 'Bu telefon' : 'Başka bir telefon',
                          style: T.meta,
                        ),
                        const Chip2('Etkin', bg: C.okS, fg: C.okInk, dot: true),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (facts.isNotEmpty) ...[
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: C.soft,
                borderRadius: BorderRadius.circular(R.row),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, (k, v)) in facts.indexed) ...[
                    if (i > 0) const SizedBox(height: 8),
                    MergeSemantics(
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        children: [
                          Text(k, style: T.meta),
                          Text(
                            v,
                            style: t(15, w: FontWeight.w700, h: 1.3, num: true),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          BButton(
            mine ? 'Bu telefonu kaldır' : 'Telefonu kaldır',
            kind: BKind.ghost,
            busy: busy,
            busyLabel: 'Kaldırılıyor…',
            onPressed: onRemove,
          ),
        ],
      ),
    );
  }
}

class _OldPhone extends StatelessWidget {
  const _OldPhone(this.phone, this.last);
  final Map phone;
  final int? last;
  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          const IconDisc('phone', size: 40, icon: 19),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(phoneLabel(phone), style: T.item),
                Text('Kaldırıldı: ${_day(phone['removedAt'])}', style: T.meta),
                if (last case final l?)
                  Text('Son yoklama: ${_day(l)}', style: T.meta),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
