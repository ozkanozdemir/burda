import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show OverflowBoxFit, SliverConstraints;

import '../ui/theme.dart';
import '../ui/widgets.dart';

// Uzun listeli öğretmen ekranlarının ortak parçaları (Yoklama listesi, Dersler, Ders): veri akışı, üstte yapışan
// arama, tembel çizilen liste kartı, öğrenci satırı. Amfide 200 öğrenci olabilir.

/// Bir akışın son değeri ve hatası. Hata gelse de eldeki veri kalır; [retry] yeniden abone olur.
class Feed<D> extends ChangeNotifier {
  Feed(this._open) {
    retry();
  }
  final Stream<D> Function() _open;
  StreamSubscription<D>? _sub;
  D? data;
  Object? error;

  /// İlk cevap ya da yeniden deneme bekleniyor.
  bool busy = true;

  void retry() {
    busy = true;
    _sub?.cancel();
    _sub = _open().listen((d) => _set(d, null), onError: (e) => _set(data, e));
    notifyListeners();
  }

  void _set(D? d, Object? e) {
    data = d;
    error = e;
    busy = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}

/// Aramada harf eşleme: Türkçe küçük harf; "isik" yazan da "Işık"ı bulsun diye noktasız hâline indirilir.
String _fold(String s) {
  const from = 'çğıöşüâîû', to = 'cgiosuaiu';
  final b = StringBuffer();
  for (final c in trLower(s).split('')) {
    final i = from.indexOf(c);
    b.write(i < 0 ? c : to[i]);
  }
  return b.toString();
}

/// Yazılan her sözcük alanlardan birinde geçiyor mu ("nur dem" → Ayşe Nur Demir).
bool matchesSearch(String query, List<String> fields) {
  final f = fields.map(_fold).toList();
  return _fold(query)
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .every((w) => f.any((x) => x.contains(w)));
}

/// Tek satır bilgi: "BM305 · B204 · 11:00–13:40". Boşlar atlanır; nokta satır başına düşmez.
String dots(Iterable<String> parts) =>
    parts.where((x) => x.isNotEmpty).join('\u00a0· ');

/// Arama alanı; yazı varken sağda temizleme düğmesi.
class SearchBox extends StatelessWidget {
  const SearchBox({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
  });
  final TextEditingController controller;
  final String hint;
  final VoidCallback onChanged;
  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.centerRight,
    children: [
      AppField(
        controller: controller,
        icon: 'search',
        hint: hint,
        semanticLabel: 'Ara',
        action: TextInputAction.search,
        onChanged: (_) => onChanged(),
      ),
      if (controller.text.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(right: 6),
          child: Tappable(
            label: 'Aramayı temizle',
            hit: true,
            radius: R.pill,
            onTap: () {
              controller.clear();
              onChanged();
            },
            child: const IconDisc('x', size: 28, icon: 14, fg: C.muted),
          ),
        ),
    ],
  );
}

/// Yapışan arama satırı: başlık kayıp gidince ([stuck]) geri düğmesi aramanın solunda durur.
class PinnedSearch extends StatelessWidget {
  const PinnedSearch({super.key, required this.stuck, required this.child});
  final bool stuck;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final d = dur(context, 180);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Row(
        children: [
          // Kutu hep durur: arama alanı yeniden kurulmasın, klavye kapanmasın. Düğme gelirken alan kayarak daralır.
          AnimatedContainer(
            duration: d,
            curve: Curves.easeOutCubic,
            width: stuck ? 54 : 0,
            child: OverflowBox(
              fit: OverflowBoxFit.deferToChild,
              alignment: Alignment.centerLeft,
              minWidth: 54,
              maxWidth: 54,
              child: IgnorePointer(
                ignoring: !stuck,
                child: ExcludeSemantics(
                  excluding: !stuck,
                  child: AnimatedOpacity(
                    duration: d,
                    opacity: stuck ? 1 : 0,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      heightFactor: 1,
                      child: RoundButton(
                        'back',
                        label: 'Geri',
                        onTap: () => Navigator.maybePop(context),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}

/// Uzun listeli ayrıntı ekranı: [head] kayar, [pinned] üstte yapışır, [slivers] göründükçe çizilir.
class ListPage extends StatelessWidget {
  const ListPage({
    super.key,
    required this.head,
    this.pinned,
    this.slivers = const [],
    this.controller,
  });
  final List<Widget> head;

  /// stuck: başlıktaki geri düğmesi kayıp gitti; bu bölüm kendi geri düğmesini gösterir.
  final Widget Function(bool stuck)? pinned;
  final List<Widget> slivers;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final m = MediaQuery.of(context);
    return Scaffold(
      backgroundColor: Colors.white,
      // Klavye açılınca zemin yerinde kalır; pay listenin altına eklenir.
      resizeToAvoidBottomInset: false,
      body: DecoratedBox(
        decoration: const BoxDecoration(gradient: screenGradient),
        child: Padding(
          padding: EdgeInsets.only(top: m.viewPadding.top),
          child: Stack(
            children: [
              CustomScrollView(
                controller: controller,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final (i, w) in head.indexed) ...[
                            if (i > 0) const SizedBox(height: 16),
                            w,
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (pinned != null)
                    SliverLayoutBuilder(
                      builder: (_, k) => PinnedHeaderSliver(
                        child: Builder(
                          builder: (c) => CustomPaint(
                            painter: _PinBack(c, m.viewPadding.top),
                            child: Padding(
                              padding: const EdgeInsets.only(
                                top: 10,
                                bottom: 6,
                              ),
                              child: pinned!(
                                k.scrollOffset > 0 || _scrolled(k) > 50,
                              ),
                            ),
                          ),
                        ),
                      ),
                    )
                  else
                    const SliverToBoxAdapter(child: SizedBox(height: 10)),
                  const SliverToBoxAdapter(child: SizedBox(height: 6)),
                  ...slivers,
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: 28 + m.viewPadding.bottom + m.viewInsets.bottom,
                    ),
                  ),
                ],
              ),
              EdgeFade(
                height: 10,
                color: _tone(m.viewPadding.top / m.size.height),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bu bölüm daha tepeye varmadan sayfanın ne kadar kaydığı.
double _scrolled(SliverConstraints k) =>
    k.precedingScrollExtent -
    (k.viewportMainAxisExtent - k.remainingPaintExtent);

/// Sayfa gradyanının üst kısmında, ekran boyunun [y] payındaki renk.
Color _tone(double y) => Color.lerp(
  screenGradient.colors[0],
  screenGradient.colors[1],
  (y / screenGradient.stops![1]).clamp(0, 1),
)!;

/// Yapışan başlığın zemini: tepeye gelince sayfa gradyanının tam o parçasını çizer, altından geçen satırlar örtülür
/// ve kenarda yumuşakça söner. Tepeye gelmeden saydamdır.
class _PinBack extends CustomPainter {
  _PinBack(this.context, this.top);
  final BuildContext context;
  final double top;

  @override
  void paint(Canvas canvas, Size size) {
    final box = context.findRenderObject()! as RenderBox;
    if (box.localToGlobal(Offset.zero).dy > top + .5) return;
    final page = Rect.fromLTWH(
      0,
      -top,
      size.width,
      MediaQuery.sizeOf(context).height,
    );
    canvas.drawRect(
      Offset.zero & size,
      Paint()..shader = screenGradient.createShader(page),
    );
    final edge = Rect.fromLTWH(0, size.height, size.width, 14);
    final at = _tone((top + size.height) / page.height);
    canvas.drawRect(
      edge,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [at, at.withValues(alpha: 0)],
        ).createShader(edge),
    );
  }

  @override
  bool shouldRepaint(_PinBack o) => true;
}

/// [ListCard]'ın tembel hâli: kart bütün satırların arkasında durur, satırlar göründükçe kurulur.
class SliverListCard extends StatelessWidget {
  const SliverListCard({
    super.key,
    required this.count,
    required this.row,
    this.indent = 66,
  });
  final int count;
  final Widget Function(int i) row;
  final double indent;
  @override
  Widget build(BuildContext context) => SliverPadding(
    padding: const EdgeInsets.symmetric(horizontal: 18),
    sliver: DecoratedSliver(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(R.card),
        boxShadow: shadow,
      ),
      sliver: SliverPadding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        sliver: SliverList.separated(
          itemCount: count,
          itemBuilder: (_, i) => row(i),
          separatorBuilder: (_, _) => Padding(
            padding: EdgeInsets.only(left: indent, right: 16),
            child: const SizedBox(height: 1, child: ColoredBox(color: C.line)),
          ),
        ),
      ),
    ),
  );
}

/// [SliverListCard]'ın yeri. [avatar]: öğrenci satırı.
class ListSkeleton extends StatelessWidget {
  const ListSkeleton({super.key, this.avatar = false});
  final bool avatar;
  @override
  Widget build(BuildContext context) => Skeleton(
    child: BoxCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: Column(
        children: [
          for (var i = 0; i < 7; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 11),
              child: Row(
                children: [
                  if (avatar) ...[
                    const Bone(w: 38, h: 38, r: 19),
                    const SizedBox(width: 14),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Bone(w: i.isEven ? 140 : 110),
                        const SizedBox(height: 8),
                        const Bone(w: 90, h: 10),
                      ],
                    ),
                  ),
                  const Bone(w: 64, h: 28, r: 14),
                ],
              ),
            ),
        ],
      ),
    ),
  );
}

/// Büyük yazıda çip ve düğme adın yanına sığmaz, altına iner.
bool bigText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(10) > 11.5;

/// Öğrenci satırı: avatar, ad, küçük satır; sağda çip ya da düğme. [onTap] varsa en sağda ok.
class PersonRow extends StatelessWidget {
  const PersonRow({
    super.key,
    required this.name,
    required this.meta,
    this.trailing,
    this.note,
    this.onTap,
    this.label,
    this.flash = false,
  });
  final String name;
  final String meta;
  final Widget? trailing;

  /// Telefonda bekleyen yazım: küçük telefon işareti ve söz.
  final String? note;
  final VoidCallback? onTap;
  final String? label;

  /// Az önce kaydedilen ya da aranan satır: kısa süre buz mavisi.
  final bool flash;

  @override
  Widget build(BuildContext context) {
    final big = bigText(context);
    final row = AnimatedContainer(
      duration: dur(context, 500),
      // Vurgu kartın köşesine değmesin: kenardan 6 içeride, kendi köşesiyle.
      margin: const EdgeInsets.symmetric(horizontal: 6),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      decoration: BoxDecoration(
        color: flash ? C.brandS : C.brandS.withValues(alpha: 0),
        borderRadius: BorderRadius.circular(R.row),
      ),
      child: Row(
        children: [
          ToneAv(name),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: T.item),
                if (meta.isNotEmpty) Text(meta, style: T.meta),
                if (note != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Row(
                      children: [
                        const BIcon('phone', size: 14, color: C.muted),
                        const SizedBox(width: 5),
                        Expanded(child: Text(note!, style: T.label)),
                      ],
                    ),
                  ),
                if (trailing != null && big)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: trailing,
                  ),
              ],
            ),
          ),
          if (trailing != null && !big) ...[
            const SizedBox(width: 8),
            trailing!,
          ],
          if (onTap != null) ...[
            const SizedBox(width: 6),
            const BIcon('chev', size: 16, color: C.ctl),
          ],
        ],
      ),
    );
    return onTap == null
        ? MergeSemantics(child: row)
        : Tappable(onTap: onTap, label: label, radius: 0, scale: 1, child: row);
  }
}

/// Yoklama çubuğu: gelenlerin payı; geç gelen amber, yolda olan çizgili.
class CameBar extends StatelessWidget {
  const CameBar({
    super.key,
    required this.present,
    required this.total,
    this.late = 0,
    this.waiting = 0,
    this.height = 10,
  });
  final int present;
  final int late;
  final int waiting;
  final int total;
  final double height;
  @override
  Widget build(BuildContext context) {
    final rest = total - present - late - waiting;
    final parts = [
      (present, const ColoredBox(color: C.okFill)),
      (late, const ColoredBox(color: C.warnFill)),
      (
        waiting,
        const Stripes(
          kind: StripeKind.hot,
          radius: 0,
          child: SizedBox.expand(),
        ),
      ),
      (rest, const ColoredBox(color: C.line)),
    ].where((p) => p.$1 > 0).toList();
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(R.pill),
        child: SizedBox(
          height: height,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, (n, w)) in parts.indexed) ...[
                if (i > 0) const SizedBox(width: 2),
                Expanded(flex: n, child: w),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
