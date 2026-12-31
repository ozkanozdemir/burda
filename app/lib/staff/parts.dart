import 'package:flutter/material.dart';

import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'data.dart';

// Öğretmen ekranlarının ortak parçaları (panelin design.css bileşenleri).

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

/// Dersin adı; oturum başlığındaki tarih eki atılır.
String lessonName(Doc e) => '${e['title'] ?? e['courseId']}'.split(' · ').first;

/// Ders kodu: "TÜR 101". Oturumun kendi alanı; eski oturumlarda ve telefonda kalmış listede yoktur, kimlikten
/// türetilir. Kimlikteki dönem ("bm305-2027-bahar") atılır.
String lessonCode(Doc e) {
  if ('${e['code'] ?? ''}' case final code when code.isNotEmpty) return code;
  final id = '${e['courseId'] ?? ''}';
  final term = '-${e['termId']}';
  // `today` cevabında dönem yoktur; ek yıl biçiminden tanınır.
  return trUpper(
    id.endsWith(term)
        ? id.substring(0, id.length - term.length)
        : id.replaceFirst(RegExp(r'-\d{4}-\w+$'), ''),
  );
}

/// "11:10–12:50"
String lessonHours(Doc e) => '${hm(ms(e['startAt']))}–${hm(ms(e['endAt']))}';

/// "BM305 · B204 · 11:10–12:50"
String lessonMeta(Doc e) => [
  lessonCode(e),
  '${e['roomId'] ?? ''}',
  lessonHours(e),
  if (e['kind'] == 'makeup') 'telafi',
].where((x) => x.isNotEmpty).join(' · ');

/// Yoklamanın açıldığı an (ms).
int openAt(Doc e) =>
    ms(e['startAt']) - ((e['openBeforeMin'] as num?) ?? 10).toInt() * 60000;

/// Ders şeridinin karosu: saat, hâl, "BM305 · Ad". Seçili karo mavi.
class LessonTile extends StatelessWidget {
  const LessonTile({
    super.key,
    required this.event,
    required this.now,
    required this.on,
    required this.onTap,
    this.width = 168,
    this.waiting = false,
  });
  final Doc event;
  final int now;
  final bool on;
  final VoidCallback onTap;
  final double width;

  /// Cihaza yüklendi, onayı telefonda internet bekliyor.
  final bool waiting;

  @override
  Widget build(BuildContext context) {
    final p = phase(event, now);
    final (state, color) = switch (p) {
      Phase.live when taken(event) => ('Canlı', C.brandD),
      Phase.live when waiting => ('Bekliyor', C.warnInk),
      Phase.live => ('Yüklenmedi', C.warnInk),
      Phase.soon => ('Sırada', C.muted),
      // Alınmadı kararını sunucu dersi kapatırken verir; o âna kadar elle alınmış yoklama buradan bilinmez.
      Phase.done => (
        event['status'] == 'closed' && !taken(event) ? 'Alınmadı' : 'Bitti',
        C.muted,
      ),
      Phase.cancelled => ('İptal', C.muted),
    };
    final over = p == Phase.done || p == Phase.cancelled;
    final fg = on
        ? Colors.white
        : over
        ? C.muted
        : C.ink;
    final name = '${lessonCode(event)} · ${lessonName(event)}';
    return Tappable(
      label: '${hm(ms(event['startAt']))}, $name, $state',
      selected: on,
      radius: R.row,
      onTap: onTap,
      child: AnimatedContainer(
        duration: dur(context, 220),
        width: width,
        constraints: const BoxConstraints(minHeight: 72),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: on ? C.brand : Colors.white,
          borderRadius: BorderRadius.circular(R.row),
          boxShadow: on ? liftShadow : shadow,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  hm(ms(event['startAt'])),
                  style: t(16, w: FontWeight.w800, c: fg, h: 1.25, num: true),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (p == Phase.live && taken(event)) ...[
                        _Dot(on ? Colors.white : C.brand, size: 7),
                        const SizedBox(width: 5),
                      ],
                      Flexible(
                        child: Text(
                          state,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: T.label.on(on ? Colors.white : color),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t(13, w: FontWeight.w700, c: fg, h: 1.38).copyWith(
                decoration: p == Phase.cancelled
                    ? TextDecoration.lineThrough
                    : null,
                decorationColor: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot(this.color, {this.size = 8});
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

/// Koyu kartın üst satırındaki hap: dersin ya da yoklamanın hâli.
class DarkPill extends StatelessWidget {
  const DarkPill(this.text, {super.key, this.dot});
  final String text;
  final Color? dot;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    decoration: BoxDecoration(
      color: C.darkLine,
      borderRadius: BorderRadius.circular(R.pill),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (dot != null) ...[_Dot(dot!, size: 7), const SizedBox(width: 7)],
        Text(
          text,
          style: t(13, w: FontWeight.w700, c: Colors.white, h: 1.3),
        ),
      ],
    ),
  );
}

/// Koyu kahraman kartın kabı: canlı sayaç, yükleme, hazır cihaz.
class DarkCard extends StatelessWidget {
  const DarkCard({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: C.ink,
      borderRadius: BorderRadius.circular(R.hero),
      boxShadow: liftShadow,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}

/// Koyu kartta dersin adı ve künyesi.
class DarkLesson extends StatelessWidget {
  const DarkLesson(this.event, {super.key});
  final Doc event;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Semantics(
        header: true,
        child: Text(lessonName(event), style: T.h2.on(Colors.white)),
      ),
      const SizedBox(height: 4),
      Text(lessonMeta(event), style: T.meta.on(C.darkMuted)),
    ],
  );
}

/// Koyu karttaki açıklama cümlesi.
final darkNote = t(14, w: FontWeight.w500, c: const Color(0xFFCBD3E1), h: 1.45);

/// Canlı kart: kaç kişi geldi, çubukta kimler nerede, "Yoklama listesi". Biten derste aynı kart özettir.
class LiveCard extends StatelessWidget {
  const LiveCard({
    super.key,
    required this.view,
    required this.now,
    required this.onList,
  });
  final EventView view;
  final int now;
  final VoidCallback onList;

  @override
  Widget build(BuildContext context) {
    final e = view.event;
    final p = phase(e, now);
    final done = p == Phase.done;
    final offline = done ? null : view.offlineSince;
    // Makbuzu verilenler listede kimin olduğunu söylemez: sayıları gelmeyenlerden düşülür (Yolda, Gelmedi değildir).
    final waiting = view.waiting;
    final parts = <_Part>[
      _Part('Burda', view.count(Status.present), C.ok),
      _Part('Geç', view.count(Status.late), C.warn),
      _Part('Mazeretli', view.excused, C.darkNone),
      _Part('Yolda', waiting, null),
      _Part(
        done ? 'Gelmedi' : 'Henüz yok',
        view.unseen.length - waiting,
        done ? C.darkBad : Colors.transparent,
      ),
    ];
    final (state, dot) = done
        ? ('Bitti', null)
        : offline != null
        ? ('İnternet yok', C.darkMuted)
        : !taken(e)
        ? ('Elle yoklama', null)
        : p == Phase.live
        ? ('Canlı', C.darkOk)
        : ('Sırada', null);
    final side = done
        ? null
        : offline != null
        ? 'Son güncelleme ${hm(offline)}'
        : !taken(e)
        ? null
        : p == Phase.soon
        ? 'Açılış ${hm(openAt(e))}'
        : 'Geç sayılma ${hm(ms(e['startAt']) + ((e['lateAfterMin'] as num?) ?? 15).toInt() * 60000)}';
    // Kısa ekranda sayı ve boşluklar küçülür: "Yoklama listesi" ilk ekranda kalsın.
    final roomy = MediaQuery.sizeOf(context).height > 750;
    final gap = SizedBox(height: roomy ? 14 : 10);
    return DarkCard(
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            DarkPill(state, dot: dot),
            if (side != null)
              Text(
                side,
                style: t(13, w: FontWeight.w600, c: C.darkMuted, num: true),
              ),
          ],
        ),
        gap,
        DarkLesson(e),
        gap,
        Semantics(
          label:
              '${view.roster} öğrenciden ${view.came} kişi geldi. '
              '${[for (final x in parts)
                if (x.n > 0) '${x.label} ${x.n}'].join(', ')}',
          excludeSemantics: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Count(came: view.came, total: view.roster, roomy: roomy),
              gap,
              _Bar(parts),
              gap,
              Wrap(
                spacing: 22,
                runSpacing: 10,
                children: [
                  for (final (i, x) in parts.indexed)
                    // Burda ve gelmeyen hep görünür; ötekiler ancak varsa.
                    if (x.n > 0 || i == 0 || i == parts.length - 1) _Legend(x),
                ],
              ),
            ],
          ),
        ),
        SizedBox(height: roomy ? 18 : 12),
        BButton(
          'Yoklama listesi',
          kind: BKind.ghost,
          trailing: 'chev',
          onPressed: onList,
        ),
      ],
    );
  }
}

/// Çubuğun bir dilimi. Rengi yoksa çizgilidir (Yolda); saydamsa çubuğun yatağıdır.
class _Part {
  _Part(this.label, this.n, this.color);
  final String label;
  final int n;
  final Color? color;
}

/// "12 / 14 geldi": masadaki telefondan okunacak kadar büyük, bu yüzden T.display'den iri.
class _Count extends StatelessWidget {
  const _Count({required this.came, required this.total, required this.roomy});
  final int came;
  final int total;
  final bool roomy;
  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: Alignment.centerLeft,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        // Zaten ekranın en iri yazısı; yazı büyütülünce o da büyürse düğme küçük telefonda ekrandan taşar.
        MediaQuery.withNoTextScaling(
          child: RollNum(
            '$came',
            style: t(
              roomy ? 88 : 64,
              w: FontWeight.w800,
              c: Colors.white,
              ls: -.055,
              h: 1,
              num: true,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          '/ $total',
          style: t(28, w: FontWeight.w800, c: C.darkMuted, num: true),
        ),
        const SizedBox(width: 10),
        Text(
          'geldi',
          style: t(18, w: FontWeight.w700, c: Colors.white),
        ),
      ],
    ),
  );
}

class _Bar extends StatelessWidget {
  const _Bar(this.parts);
  final List<_Part> parts;
  @override
  Widget build(BuildContext context) {
    final total = parts.fold(0, (a, x) => a + x.n);
    // 200 kişide 1 kişi de görünür: dolu her dilim önce en az payını alır, kalan yer sayıya göre bölünür.
    const least = 7.0;
    final full = parts.where((x) => x.n > 0).length;
    final first = parts.where((x) => x.n > 0).firstOrNull;
    return ClipRRect(
      borderRadius: BorderRadius.circular(R.pill),
      child: Container(
        height: 14,
        color: C.darkLine,
        child: LayoutBuilder(
          builder: (context, c) => Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final x in parts)
                AnimatedContainer(
                  duration: dur(context, 800),
                  curve: Curves.easeOutCubic,
                  width: x.n == 0 || x.color == Colors.transparent
                      ? 0
                      : least + (c.maxWidth - least * full) * x.n / total,
                  // Dilimler arası ince boşluk; çubuğun başında ve olmayan dilimde boşluk yok.
                  padding: EdgeInsets.only(
                    left: x.n == 0 || identical(x, first) ? 0 : 2,
                  ),
                  child: x.color == null
                      ? const Stripes(
                          kind: StripeKind.hot,
                          radius: 0,
                          child: SizedBox.expand(),
                        )
                      : ColoredBox(color: x.color!),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Çubuğun anahtarı: işaret ve sayı üstte, adı altta.
class _Legend extends StatelessWidget {
  const _Legend(this.part);
  final _Part part;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          part.color == null
              ? const Stripes(
                  kind: StripeKind.hot,
                  radius: 3,
                  child: SizedBox.square(dimension: 10),
                )
              : Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: part.color,
                    borderRadius: BorderRadius.circular(3),
                    border: part.color == Colors.transparent
                        ? Border.all(color: C.darkNone, width: 1.5)
                        : null,
                  ),
                ),
          const SizedBox(width: 6),
          Text(
            '${part.n}',
            style: t(
              18,
              w: FontWeight.w800,
              c: Colors.white,
              h: 1.25,
              num: true,
            ),
          ),
        ],
      ),
      Text(part.label, style: T.label.on(C.darkMuted)),
    ],
  );
}

/// Akış satırı: avatar, ad, maskeli numara, sağda saniyeli saat ya da [trailing].
class FeedRow extends StatelessWidget {
  const FeedRow({super.key, required this.row, this.trailing});
  final EventRow row;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    final reason = row.att?['reason'];
    final below = bigText(context);
    final late = row.status == Status.late;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 16, 10),
      child: Row(
        children: [
          ToneAv(row.name),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(row.name, style: T.item),
                Text(
                  [
                    maskNo(row.no),
                    // Yol yalnızca telefondan gelmeyen kayıtta yazılır.
                    if (row.manual)
                      reason == null ? 'Elle' : 'Elle · ${trLower('$reason')}',
                  ].where((x) => x.isNotEmpty).join(' · '),
                  style: T.meta,
                ),
                if (late && below) ...[
                  const SizedBox(height: 6),
                  const StatusChip(Status.late),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (late && !below) ...[
            const StatusChip(Status.late),
            const SizedBox(width: 10),
          ],
          trailing ??
              Text(
                row.at == null ? '' : _hms(row.at!),
                style: t(13, w: FontWeight.w700, c: C.ink2, num: true),
              ),
        ],
      ),
    );
  }
}

/// Yazı büyütülmüş: satırın sağındaki çip ve düğme adın altına iner.
bool bigText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(10) > 11.5;

String _hms(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${hm(ms)}:${d.second.toString().padLeft(2, '0')}';
}

/// "Derse ekle" koyu küçük hap; eklenince nane "Eklendi". Beklerken eni değişmez.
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
  Widget build(BuildContext context) => Tappable(
    hit: true,
    radius: R.pill,
    onTap: added || busy ? null : onTap,
    child: Container(
      constraints: const BoxConstraints(minHeight: 36),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: added ? C.okS : C.ink,
        borderRadius: BorderRadius.circular(R.pill),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Opacity(
            opacity: busy ? 0 : 1,
            child: Text(
              added ? 'Eklendi' : 'Derse ekle',
              style: t(
                13,
                w: FontWeight.w800,
                c: added ? C.okInk : Colors.white,
              ),
            ),
          ),
          if (busy)
            const SizedBox.square(
              dimension: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            ),
        ],
      ),
    ),
  );
}

/// Cihazın çizimi ve köşesinde sonucu: hazır (tik), internet bekliyor (saat), olmadı (çarpı).
class DeviceMark extends StatelessWidget {
  const DeviceMark({
    super.key,
    required this.icon,
    required this.bg,
    this.fg = C.ink,
    this.ring = Colors.white,
    this.size = 116,
  });
  final String icon;
  final Color bg;
  final Color fg;

  /// Rozetin çevresi: durduğu zeminin rengi.
  final Color ring;
  final double size;
  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: Stack(
      children: [
        DeviceArt(size: size),
        Positioned(
          right: size * .04,
          bottom: size * .1,
          child: Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(color: ring, shape: BoxShape.circle),
            child: IconDisc(
              icon,
              size: size * .33,
              icon: size * .18,
              bg: bg,
              fg: fg,
              stroke: 3,
            ),
          ),
        ),
      ],
    ),
  );
}
