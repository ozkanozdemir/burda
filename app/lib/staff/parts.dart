import 'package:flutter/material.dart';

import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'data.dart';

// Öğretmen ekranlarının ortak parçaları (panelin design.css bileşenleri).

/// Beyaz uygulama kartı: 26px, ortam gölgesi, 16px iç boşluk.
class BoxCard extends StatelessWidget {
  const BoxCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });
  final Widget child;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(26),
      boxShadow: shadow,
    ),
    child: child,
  );
}

class EmptyCard extends StatelessWidget {
  const EmptyCard(this.title, this.text, {super.key});
  final String title;
  final String text;
  @override
  Widget build(BuildContext context) => BoxCard(
    padding: const EdgeInsets.all(18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: t(18, w: FontWeight.w800, ls: -.02)),
        const SizedBox(height: 6),
        Text(text, style: t(14, c: C.muted)),
      ],
    ),
  );
}

/// Nötr çip.
class Chip2 extends StatelessWidget {
  const Chip2(
    this.text, {
    super.key,
    this.bg = C.soft,
    this.fg = C.ink2,
    this.dot = false,
  });
  final String text;
  final Color bg;
  final Color fg;
  final bool dot;
  @override
  Widget build(BuildContext context) => Container(
    height: 28,
    padding: const EdgeInsets.symmetric(horizontal: 11),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (dot)
          Container(
            width: 7,
            height: 7,
            margin: const EdgeInsets.only(right: 6),
            decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
          ),
        Text(
          text,
          style: t(12.5, w: FontWeight.w700, c: fg),
        ),
      ],
    ),
  );
}

/// Yoklama durumu çipi: Burda, Geç, Gelmedi, Mazeretli, Listede yok.
class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key});
  final Status? status;
  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (status) {
      Status.present => (C.okS, C.okInk),
      Status.late => (C.warnS, C.warnInk),
      Status.absent => (C.badS, C.bad),
      _ => (C.soft, C.ink2),
    };
    return Chip2(
      status == null ? '—' : statusLabel[status]!,
      bg: bg,
      fg: fg,
      dot:
          status == Status.present ||
          status == Status.late ||
          status == Status.absent,
    );
  }
}

/// Oturumun hâli çipi: Canlı, Sırada, Bitti, İptal.
Widget phaseChip(Phase p) => switch (p) {
  Phase.live => const Chip2('Canlı', bg: C.brandS, fg: C.brandD, dot: true),
  Phase.soon => const Chip2('Sırada', bg: C.brandS, fg: C.brandD),
  Phase.done => const Chip2('Bitti', bg: C.okS, fg: C.okInk),
  Phase.cancelled => const Chip2('İptal'),
};

/// Adın karmasıyla altı ton çiftinden biri (DESIGN.md Avatar).
class ToneAv extends StatelessWidget {
  const ToneAv(this.name, {super.key, this.size = 38});
  final String name;
  final double size;
  static const _tones = [
    (C.brandS, C.brandD),
    (C.okS, C.okInk),
    (C.warnS, C.warnInk),
    (C.badS, C.bad),
    (Color(0xFFEEE9FF), Color(0xFF5B3CC4)),
    (Color(0xFFE0F4F7), Color(0xFF0E6A80)),
  ];
  @override
  Widget build(BuildContext context) {
    var h = 0;
    for (final c in name.runes) {
      h = (h * 31 + c) & 0xFFFFFFFF;
    }
    final (bg, fg) = _tones[h % _tones.length];
    final parts = name.trim().split(RegExp(r'\s+'));
    final ini = parts.length > 1
        ? parts.first[0] + parts.last[0]
        : (name.length >= 2 ? name.substring(0, 2) : name);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
      child: Text(
        ini.replaceAll('i', 'İ').replaceAll('ı', 'I').toUpperCase(),
        style: t(size * .36, w: FontWeight.w800, c: fg),
      ),
    );
  }
}

/// Bugünkü ders karosu: saat, hâl çipi, ad, kod · sınıf · sayı.
class LessonTile extends StatelessWidget {
  const LessonTile({
    super.key,
    required this.event,
    required this.now,
    required this.on,
    required this.onTap,
  });
  final Doc event;
  final int now;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final p = phase(event, now);
    final counts = event['counts'] as Map?;
    final fg = on ? Colors.white : C.ink;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        width: 190,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: on ? C.brand : Colors.white,
          borderRadius: BorderRadius.circular(24),
          boxShadow: on
              ? const [
                  BoxShadow(
                    color: Color(0x8C0F1729),
                    blurRadius: 26,
                    spreadRadius: -16,
                    offset: Offset(0, 14),
                  ),
                ]
              : shadow,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  hm(ms(event['startAt'])),
                  style: t(14, w: FontWeight.w800, c: fg, num: true),
                ),
                const Spacer(),
                if (on && p == Phase.live)
                  const Chip2(
                    'Canlı',
                    bg: Color(0x400F1729),
                    fg: Colors.white,
                    dot: true,
                  )
                else
                  phaseChip(p),
              ],
            ),
            const Spacer(),
            Text(
              '${event['title'] ?? event['courseId']}'.split(' · ').first,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t(15, w: FontWeight.w800, c: fg),
            ),
            Text(
              '${'${event['courseId'] ?? ''}'.toUpperCase()} · ${event['roomId'] ?? ''}${counts != null ? ' · ${(counts['present'] ?? 0) + (counts['late'] ?? 0)} / ${counts['roster'] ?? 0}' : ''}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t(
                12.5,
                w: FontWeight.w600,
                c: on ? Colors.white.withValues(alpha: .85) : C.muted,
                num: true,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Koyu canlı kart: ders, pencere, geldi sayısı, yığılmış çubuk ve lejant.
class LiveCard extends StatelessWidget {
  const LiveCard({
    super.key,
    required this.event,
    required this.now,
    required this.came,
    required this.total,
    required this.waiting,
    required this.absent,
    required this.live,
  });
  final Doc event;
  final int now;
  final int came;
  final int total;
  final int waiting;
  final int absent;
  final bool live;

  static const _darkMuted = Color(0xFF9AA6BA);
  static const _darkLine = Color(0xFF243049);
  static const _darkOk = Color(0xFF4ADE80);

  @override
  Widget build(BuildContext context) {
    final start = ms(event['startAt']);
    final end = ms(event['endAt']);
    final lateAt =
        start + ((event['lateAfterMin'] as num?) ?? 15).toInt() * 60000;
    final (label, left, at) = now < start
        ? ('Ders başlıyor', start - now, start)
        : now < lateAt
        ? ('Geç sayılmaya', lateAt - now, lateAt)
        : ('Ders bitiyor', (end - now).clamp(0, 1 << 40), end);
    final a = total == 0 ? 0.0 : (came / total).clamp(0.0, 1.0);
    final b = total == 0 ? 0.0 : ((came + waiting) / total).clamp(0.0, 1.0);
    final title = '${event['title'] ?? event['courseId']}'.split(' · ').first;
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
      decoration: BoxDecoration(
        color: C.ink,
        borderRadius: BorderRadius.circular(30),
        boxShadow: liftShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$title${event['kind'] == 'makeup' ? ' · telafi' : ''}',
                      style: t(
                        20,
                        w: FontWeight.w800,
                        c: Colors.white,
                        ls: -.02,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        if (live)
                          Container(
                            width: 8,
                            height: 8,
                            margin: const EdgeInsets.only(right: 7),
                            decoration: const BoxDecoration(
                              color: _darkOk,
                              shape: BoxShape.circle,
                            ),
                          ),
                        Flexible(
                          child: Text(
                            '${hm(start)}–${hm(end)} · ${event['roomId'] ?? ''} · $total kayıtlı',
                            style: t(
                              13,
                              w: FontWeight.w600,
                              c: _darkMuted,
                              num: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (live)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      label,
                      style: t(11.5, w: FontWeight.w700, c: _darkMuted),
                    ),
                    Text(
                      minutesText((left / 60000).ceil()),
                      style: t(
                        17,
                        w: FontWeight.w800,
                        c: Colors.white,
                        num: true,
                      ),
                    ),
                    Text(
                      '${hm(at)}\'de',
                      style: t(
                        11.5,
                        w: FontWeight.w700,
                        c: _darkMuted,
                        num: true,
                      ),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '$came',
                style: t(
                  80,
                  w: FontWeight.w800,
                  c: Colors.white,
                  ls: -.055,
                  h: .9,
                  num: true,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '/ $total',
                style: t(
                  32,
                  w: FontWeight.w800,
                  c: const Color(0xFF7E8BA3),
                  num: true,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                'geldi',
                style: t(18, w: FontWeight.w700, c: Colors.white),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Semantics(
            label:
                '$total öğrenciden $came\'i burda, $waiting\'i yolda, $absent\'i henüz yok',
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: SizedBox(
                height: 16,
                child: LayoutBuilder(
                  builder: (_, c) => Stack(
                    children: [
                      Container(color: _darkLine),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 900),
                        curve: Curves.easeOutExpo,
                        width: c.maxWidth * b,
                        color: C.warn,
                      ),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 900),
                        curve: Curves.easeOutExpo,
                        width: c.maxWidth * a,
                        color: C.ok,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 14,
            children: [
              _legend(C.ok, 'Burda', came),
              _legend(C.warn, 'Yolda', waiting),
              _legend(_darkLine, 'Henüz yok', absent),
            ],
          ),
          const SizedBox(height: 14),
          Container(height: 1, color: _darkLine),
          const SizedBox(height: 12),
          Row(
            children: [
              const BIcon('wave', size: 16, color: _darkMuted),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${live
                      ? 'Yoklama açık'
                      : phase(event, now) == Phase.soon
                      ? '${hm(start - ((event['openBeforeMin'] as num?) ?? 10).toInt() * 60000)}\'de açılır'
                      : 'Yoklama kapandı'} · geç sayılma ${event['lateAfterMin'] ?? 15}. dakikadan sonra',
                  style: t(12.5, w: FontWeight.w600, c: _darkMuted),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _legend(Color c, String label, int n) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          color: c,
          borderRadius: BorderRadius.circular(3),
        ),
      ),
      const SizedBox(width: 6),
      Text(
        '$label ',
        style: t(13, w: FontWeight.w600, c: const Color(0xFFC9D2E0)),
      ),
      Text(
        '$n',
        style: t(13, w: FontWeight.w800, c: Colors.white, num: true),
      ),
    ],
  );
}

enum StatTone { ok, wait, bad }

/// Durum karosu: Burda (yeşil sayı), Yolda (çizgili zemin), Henüz yok (kırmızı sayı).
class StatTile extends StatelessWidget {
  const StatTile(
    this.label,
    this.value,
    this.sub, {
    super.key,
    required this.tone,
  });
  final String label;
  final int value;
  final String sub;
  final StatTone tone;
  @override
  Widget build(BuildContext context) {
    final fg = switch (tone) {
      StatTone.ok => C.okInk,
      StatTone.wait => C.warnInk,
      StatTone.bad => C.bad,
    };
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: shadow,
        gradient: tone == StatTone.wait
            ? const LinearGradient(
                begin: Alignment(-1, -1),
                end: Alignment(-.8, -.8),
                colors: [
                  Color(0xFFFDECC4),
                  Color(0xFFFDECC4),
                  Color(0xFFF9D98C),
                  Color(0xFFF9D98C),
                ],
                stops: [0, .5, .5, 1],
                tileMode: TileMode.repeated,
              )
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: t(13, w: FontWeight.w800)),
          Text(
            '$value',
            style: t(
              34,
              w: FontWeight.w800,
              c: fg,
              ls: -.045,
              h: 1.1,
              num: true,
            ),
          ),
          Text(
            sub,
            maxLines: 2,
            style: t(
              11.5,
              w: FontWeight.w600,
              c: tone == StatTone.wait ? C.ink2 : C.muted,
            ),
          ),
        ],
      ),
    );
  }
}

/// Akış satırı: avatar, ad, maskeli numara ve yol, sağda saat ya da düğme.
class FeedRow extends StatelessWidget {
  const FeedRow({super.key, required this.row, this.trailing});
  final EventRow row;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    final unlisted = row.status == Status.unlisted;
    final att = row.att;
    final via = att?['source'] == 'manual'
        ? 'Elle · ${'${att?['reason'] ?? 'düzeltme'}'.toLowerCase()}'
        : 'eşleşmiş telefon';
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: unlisted ? C.warnS : Colors.transparent,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          ToneAv(row.name),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(row.name, style: t(14.5, w: FontWeight.w700)),
                Text(
                  unlisted
                      ? 'Listede yok · ${maskNo(row.no)}'
                      : '${maskNo(row.no)} · $via',
                  style: t(12.5, w: FontWeight.w500, c: C.muted, num: true),
                ),
              ],
            ),
          ),
          trailing ??
              Text(
                row.at == null ? '' : _hms(row.at!),
                style: t(13, w: FontWeight.w700, num: true),
              ),
        ],
      ),
    );
  }
}

String _hms(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  String p(int x) => x.toString().padLeft(2, '0');
  return '${p(d.hour)}:${p(d.minute)}:${p(d.second)}';
}

/// "Derse ekle" koyu küçük hap; eklenince nane "Eklendi".
class AddPill extends StatelessWidget {
  const AddPill({
    super.key,
    required this.added,
    required this.busy,
    required this.onTap,
  });
  final bool added;
  final bool busy;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: added || busy ? null : onTap,
    child: Container(
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: added ? C.okS : C.ink,
        borderRadius: BorderRadius.circular(999),
      ),
      child: busy
          ? const SizedBox.square(
              dimension: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            )
          : Text(
              added ? 'Eklendi' : 'Derse ekle',
              style: t(
                12.5,
                w: FontWeight.w800,
                c: added ? C.okInk : Colors.white,
              ),
            ),
    ),
  );
}
