import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'feel.dart';
import 'icons_data.dart';
import 'stripes.dart';
import 'theme.dart';

export 'feel.dart';
export 'stripes.dart';

/// Tasarımın çizgi ikonu (24px ızgara, 1.9 çizgi). [name]: icons_data.dart'taki ad.
class BIcon extends StatelessWidget {
  const BIcon(
    this.name, {
    super.key,
    this.size = 20,
    this.color,
    this.stroke = 1.9,
  });
  final String name;
  final double size;
  final Color? color;
  final double stroke;

  @override
  Widget build(BuildContext context) {
    final c = color ?? IconTheme.of(context).color ?? C.ink;
    final hex =
        '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
    final svg =
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="$hex" '
        'stroke-opacity="${c.a.toStringAsFixed(3)}" stroke-width="$stroke" stroke-linecap="round" '
        'stroke-linejoin="round">${iconPaths[name] ?? ''}</svg>';
    // Sabit boylu bir dairenin içinde de kendi boyunda kalır ve ortalanır; daireyi doldurmaz.
    return Align(
      widthFactor: 1,
      heightFactor: 1,
      child: SvgPicture.string(
        svg,
        width: size,
        height: size,
        excludeFromSemantics: true,
      ),
    );
  }
}

/// Cihaz illüstrasyonu: yastık gövde, buz mavisi yüz, mavi LED.
class DeviceArt extends StatelessWidget {
  const DeviceArt({super.key, this.size = 80});
  final double size;
  @override
  Widget build(BuildContext context) => SvgPicture.string(
    deviceSvg,
    width: size,
    height: size,
    excludeFromSemantics: true,
  );
}

/// "burda" adı: Caveat ve kırmızı ünlem (Kırmızı Ünlem Kuralı).
class Logo extends StatelessWidget {
  const Logo({super.key, this.size = 40});
  final double size;
  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: [
        TextSpan(text: 'burda', style: script(size)),
        TextSpan(
          text: '!',
          style: script(size, c: C.bad),
        ),
      ],
    ),
    semanticsLabel: 'burda',
  );
}

enum BKind { blue, dark, ghost, danger }

/// Hap düğme: 52px (küçük 40px görünür, 44px dokunulur), 15.5px/800; basınca hafifçe çöker.
/// Meşgulken boyunu ve yazısını korur: ikonun yerine halka döner, [busyLabel] varsa yazı ona döner.
class BButton extends StatelessWidget {
  const BButton(
    this.label, {
    super.key,
    this.onPressed,
    this.kind = BKind.blue,
    this.icon,
    this.leading,
    this.trailing,
    this.busy = false,
    this.busyLabel,
    this.small = false,
    this.wide = false,
  });
  final String label;
  final VoidCallback? onPressed;
  final BKind kind;
  final String? icon;

  /// Çizgi ikonun yerine kendi renkleri olan işaret (Google "G").
  final Widget? leading;
  final String? trailing;
  final bool busy;
  final String? busyLabel;
  final bool small;

  /// Bulunduğu yerin genişliğini doldurur.
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !busy;
    final (bg, fg) = !enabled && !busy
        ? (C.line, C.muted)
        : switch (kind) {
            BKind.blue => (C.brand, Colors.white),
            BKind.dark => (C.ink, Colors.white),
            BKind.danger => (C.bad, Colors.white),
            BKind.ghost => (Colors.white, C.ink),
          };
    final text = busy ? busyLabel ?? label : label;
    final iconSize = small ? 18.0 : 20.0;
    final button = Tappable(
      label: text,
      radius: R.pill,
      hit: small && !wide,
      feel: kind == BKind.ghost ? Feel.tap : Feel.press,
      onTap: enabled ? onPressed : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        constraints: BoxConstraints(minHeight: small ? 40 : 52),
        padding: EdgeInsets.symmetric(horizontal: small ? 16 : 20, vertical: 8),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(R.pill),
          border: Border.all(
            color: kind == BKind.ghost && (enabled || busy)
                ? C.line2
                : Colors.transparent,
            width: 1.5,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (busy) ...[
              SizedBox.square(
                dimension: iconSize - 2,
                child: CircularProgressIndicator(strokeWidth: 2.4, color: fg),
              ),
              const SizedBox(width: 9),
            ] else if (leading != null) ...[
              leading!,
              const SizedBox(width: 10),
            ] else if (icon != null) ...[
              BIcon(icon!, color: fg, size: iconSize),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(
                text,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: t(
                  small ? 14 : 15.5,
                  w: FontWeight.w800,
                  c: fg,
                  ls: -.01,
                  h: 1.2,
                ),
              ),
            ),
            if (trailing != null && !busy) ...[
              const SizedBox(width: 8),
              BIcon(trailing!, color: fg, size: iconSize),
            ],
          ],
        ),
      ),
    );
    return wide ? SizedBox(width: double.infinity, child: button) : button;
  }
}

/// Mavi yazılı bağlantı: görünen boy yazı kadar, dokunma alanı en az 44px.
class LinkText extends StatelessWidget {
  const LinkText(this.text, {super.key, this.onTap, this.color = C.brandD});
  final String text;
  final VoidCallback? onTap;
  final Color color;
  @override
  Widget build(BuildContext context) => Tappable(
    onTap: onTap,
    hit: true,
    radius: 10,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: Text(
        text,
        style: t(14, w: FontWeight.w800, c: color),
      ),
    ),
  );
}

/// Uygulama giriş alanı: üstte etiket, en az 54px beyaz kutu, 18px yarıçap, solda ikon; odakta 2px marka halkası.
/// Kutunun her yeri alana dokunur. [error]: kırmızı halka ve altında sebep.
class AppField extends StatefulWidget {
  const AppField({
    super.key,
    this.label,
    required this.controller,
    this.icon,
    this.obscure = false,
    this.big = false,
    this.keyboard,
    this.autofill,
    this.onSubmitted,
    this.onChanged,
    this.hint,
    this.error,
    this.action,
    this.autofocus = false,
    this.below = 72,
    this.lines = 1,
    this.maxLength,
    this.semanticLabel,
  });
  final String? label;

  /// Görünen etiket yoksa ekran okuyucuya okunan ad (arama alanı).
  final String? semanticLabel;
  final TextEditingController controller;
  final String? icon;
  final bool obscure;
  final bool big;
  final TextInputType? keyboard;
  final Iterable<String>? autofill;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final String? hint;
  final String? error;
  final TextInputAction? action;
  final bool autofocus;
  final double below;
  final int lines;
  final int? maxLength;

  @override
  State<AppField> createState() => _AppFieldState();
}

class _AppFieldState extends State<AppField> {
  final _focus = FocusNode();
  bool _show = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final on = _focus.hasFocus;
    final bad = widget.error != null;
    final style = widget.big
        ? t(26, w: FontWeight.w800, num: true, ls: -.01)
        : t(15.5, w: FontWeight.w700);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.label != null)
          ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 8),
              child: Text(
                widget.label!,
                style: t(13, w: FontWeight.w700, c: C.ink2),
              ),
            ),
          ),
        AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            boxShadow: shadow,
            border: Border.all(
              color: bad
                  ? C.bad
                  : on
                  ? C.brand
                  : Colors.transparent,
              width: 2,
            ),
          ),
          child: Semantics(
            label: widget.semanticLabel ?? widget.label,
            child: TextField(
              controller: widget.controller,
              focusNode: _focus,
              autofocus: widget.autofocus,
              obscureText: widget.obscure && !_show,
              keyboardType: widget.keyboard,
              autofillHints: widget.autofill,
              textInputAction: widget.action,
              autocorrect: false,
              enableSuggestions: !widget.obscure,
              smartDashesType: SmartDashesType.disabled,
              smartQuotesType: SmartQuotesType.disabled,
              textCapitalization: TextCapitalization.none,
              minLines: 1,
              maxLines: widget.lines,
              maxLength: widget.maxLength,
              onSubmitted: widget.onSubmitted,
              onChanged: widget.onChanged,
              onTapOutside: (_) => _focus.unfocus(),
              // Klavye açıkken alanın altındaki hata ve öneri de görünsün.
              scrollPadding: EdgeInsets.fromLTRB(20, 20, 20, widget.below),
              style: style,
              decoration: InputDecoration(
                isDense: true,
                counterText: '',
                border: InputBorder.none,
                contentPadding: EdgeInsets.fromLTRB(
                  widget.icon == null ? 16 : 0,
                  widget.big ? 14 : 16,
                  16,
                  widget.big ? 14 : 16,
                ),
                prefixIconConstraints: const BoxConstraints(minWidth: 46),
                prefixIcon: widget.icon == null
                    ? null
                    : Padding(
                        padding: const EdgeInsets.only(left: 14, right: 11),
                        child: BIcon(
                          widget.icon!,
                          color: on ? C.brandD : C.muted,
                        ),
                      ),
                suffixIconConstraints: const BoxConstraints(minHeight: 44),
                suffixIcon: widget.obscure
                    ? Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: LinkText(
                          _show ? 'Gizle' : 'Göster',
                          onTap: () => setState(() => _show = !_show),
                        ),
                      )
                    : null,
                hintText: widget.hint,
                hintStyle: style.copyWith(
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFF6B7586),
                ),
              ),
            ),
          ),
        ),
        if (bad)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
            child: Semantics(
              liveRegion: true,
              child: Text(
                widget.error!,
                style: t(13, w: FontWeight.w600, c: C.bad),
              ),
            ),
          ),
      ],
    );
  }
}

/// İlk açılışın adım noktaları: 22×6px çubuklar (e-posta, aydınlatma, numara, telefon).
class StepDots extends StatelessWidget {
  const StepDots(this.done, {super.key, this.total = 4});
  final int done;
  final int total;
  @override
  Widget build(BuildContext context) => Semantics(
    label: '$total adımın $done. adımı',
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < total; i++)
          Container(
            width: 22,
            height: 6,
            margin: const EdgeInsets.only(left: 5),
            decoration: BoxDecoration(
              color: i < done ? C.brand : C.line2,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
      ],
    ),
  );
}

/// 44px beyaz yuvarlak ikon düğmesi. [dot]: okunmamış işareti. [flat]: gölgesiz, yumuşak zemin (alt sayfa içinde).
class RoundButton extends StatelessWidget {
  const RoundButton(
    this.icon, {
    super.key,
    this.onTap,
    this.label,
    this.dot = false,
    this.flat = false,
  });
  final String icon;
  final VoidCallback? onTap;
  final String? label;
  final bool dot;
  final bool flat;
  @override
  Widget build(BuildContext context) => Tappable(
    label: label ?? '',
    radius: R.pill,
    scale: .94,
    onTap: onTap,
    child: Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: flat ? C.soft : Colors.white,
        shape: BoxShape.circle,
        boxShadow: flat ? null : shadow,
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          BIcon(icon),
          if (dot)
            Positioned(
              top: 8,
              right: 9,
              child: Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  color: C.bad,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

/// Daire içinde ikon (durum, başlık, satır). [icon]: ikonun boyu.
class IconDisc extends StatelessWidget {
  const IconDisc(
    this.name, {
    super.key,
    this.size = 44,
    this.icon = 20,
    this.bg = C.soft,
    this.fg = C.ink2,
    this.stroke = 2,
  });
  final String name;
  final double size;
  final double icon;
  final Color bg;
  final Color fg;
  final double stroke;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
    child: BIcon(name, size: icon, color: fg, stroke: stroke),
  );
}

// ---------- kişi ----------

const _titles = {
  'dr', 'doç', 'prof', 'öğr', 'gör', 'üyesi', 'üye', 'görevlisi', 'arş', //
  'araş', 'uzm', 'yrd', 'yard', 'av', 'müh', 'öğretim',
};

/// Adın sözcükleri, akademik unvanlar atılmış: "Dr. Öğr. Üyesi Murat Kaya" → [Murat, Kaya].
List<String> personWords(String name) => name
    .trim()
    .split(RegExp(r'\s+'))
    .where(
      (w) =>
          w.isNotEmpty &&
          !_titles.contains(trLower(w).replaceAll(RegExp(r'[.,]'), '')),
    )
    .toList();

String _initials(String name) {
  final p = personWords(name);
  if (p.isEmpty || !RegExp(r'\p{L}', unicode: true).hasMatch(p.first[0])) {
    return '';
  }
  return trUpper(p.first[0] + (p.length > 1 ? p.last[0] : ''));
}

/// Türkçe büyük ve küçük harf: i ↔ İ, ı ↔ I (Türkçe Büyük Harf Kuralı).
String trUpper(String s) =>
    s.replaceAll('i', 'İ').replaceAll('ı', 'I').toUpperCase();
String trLower(String s) =>
    s.replaceAll('İ', 'i').replaceAll('I', 'ı').toLowerCase();

/// Kullanıcının kendi avatarı: beyaz daire, baş harfler. Adı yoksa kişi ikonu.
class Av extends StatelessWidget {
  const Av(this.name, {super.key, this.size = 44});
  final String name;
  final double size;
  @override
  Widget build(BuildContext context) {
    final ini = _initials(name);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: const BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          boxShadow: shadow,
        ),
        child: ini.isEmpty
            ? BIcon('user', size: size * .45, color: C.brandD)
            : MediaQuery.withNoTextScaling(
                child: Text(
                  ini,
                  style: t(size * .34, w: FontWeight.w800, c: C.brandD),
                ),
              ),
      ),
    );
  }
}

/// Başkasının avatarı: adın karmasıyla altı ton çiftinden biri (DESIGN.md Avatar).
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
    final ini = _initials(name);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
        child: ini.isEmpty
            ? BIcon('user', size: size * .45, color: fg)
            : MediaQuery.withNoTextScaling(
                child: Text(
                  ini,
                  style: t(size * .36, w: FontWeight.w800, c: fg),
                ),
              ),
      ),
    );
  }
}

// ---------- kartlar ve satırlar ----------

/// Beyaz uygulama kartı: 26px yarıçap, ortam gölgesi. [onTap] verilirse kartın tamamı dokunulur.
class BoxCard extends StatelessWidget {
  const BoxCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.radius = R.card,
    this.onTap,
    this.label,
  });
  final Widget child;
  final EdgeInsets padding;
  final double radius;
  final VoidCallback? onTap;
  final String? label;
  @override
  Widget build(BuildContext context) {
    final card = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(radius),
        boxShadow: shadow,
      ),
      child: child,
    );
    return onTap == null
        ? card
        : Tappable(
            onTap: onTap,
            radius: radius,
            scale: .985,
            label: label,
            child: card,
          );
  }
}

/// Kayıt listesi: tek beyaz kart, satırlar arasında ince ayırıcı. Az sayıda eylem açan öğe için ayrı kartlar
/// kullanılır; geçmiş, haftalar, öğrenciler ve bildirimler bu kartta durur.
class ListCard extends StatelessWidget {
  const ListCard({
    super.key,
    required this.children,
    this.indent = 16,
    this.padding = const EdgeInsets.symmetric(vertical: 6),
  });
  final List<Widget> children;

  /// Ayırıcının soldan boşluğu (satırda avatar varsa yazının hizası).
  final double indent;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(R.card),
      boxShadow: shadow,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, c) in children.indexed) ...[
          if (i > 0)
            Padding(
              padding: EdgeInsets.only(left: indent, right: 16),
              child: const SizedBox(
                height: 1,
                child: ColoredBox(color: C.line),
              ),
            ),
          c,
        ],
      ],
    ),
  );
}

/// Bölüm başlığı: 17px/800; sağda isteğe bağlı bağlantı ya da çip.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Semantics(
          header: true,
          child: Padding(
            padding: const EdgeInsets.only(left: 2),
            child: Text(text, style: T.title),
          ),
        ),
      ),
      ?trailing,
    ],
  );
}

/// Çip: 28px, 12.5px/700. Durum çiplerinde solda nokta.
class Chip2 extends StatelessWidget {
  const Chip2(
    this.text, {
    super.key,
    this.bg = C.soft,
    this.fg = C.ink2,
    this.dot = false,
    this.icon,
  });
  final String text;
  final Color bg;
  final Color fg;
  final bool dot;
  final String? icon;

  /// Yolda olan kayıt: çizgili zemin.
  static Widget waiting(String text) => Stripes(
    radius: R.pill,
    child: Chip2(text, bg: Colors.transparent, fg: C.warnInk, icon: 'phone'),
  );

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 28),
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(R.pill),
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
        if (icon != null) ...[
          BIcon(icon!, size: 14, color: fg, stroke: 2.2),
          const SizedBox(width: 5),
        ],
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t(12.5, w: FontWeight.w700, c: fg, h: 1.3, num: true),
          ),
        ),
      ],
    ),
  );
}

/// Saat ya da ders kodu kutusu: 56px, buz mavisi (ya da [on]: marka mavisi, "şimdi/bugün").
/// Yazı kutuya sığmazsa küçülür, bölünmez.
class CodeBox extends StatelessWidget {
  const CodeBox(
    this.top, {
    super.key,
    this.bottom,
    this.on = false,
    this.mute = false,
  });
  final String top;
  final String? bottom;
  final bool on;
  final bool mute;
  @override
  Widget build(BuildContext context) {
    final fg = on
        ? Colors.white
        : mute
        ? C.muted
        : C.brandD;
    return Container(
      width: 58,
      constraints: const BoxConstraints(minHeight: 50),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: on
            ? C.brand
            : mute
            ? C.soft
            : C.brandS,
        borderRadius: BorderRadius.circular(16),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              top,
              maxLines: 1,
              style: t(
                bottom == null ? 15 : 14.5,
                w: FontWeight.w800,
                c: fg,
                h: 1.2,
                num: true,
              ),
            ),
            if (bottom != null)
              Text(
                bottom!,
                maxLines: 1,
                style: t(12, w: FontWeight.w700, c: fg, h: 1.2, num: true),
              ),
          ],
        ),
      ),
    );
  }
}

/// Cihaza bağlanırken tek adım: sırada (boş halka), sürüyor ([on], dönen halka), bitti ([ms] süresiyle).
class StepRow extends StatelessWidget {
  const StepRow(this.title, {super.key, this.sub, this.on = false, this.ms});
  final String title;
  final String? sub;
  final bool on;
  final int? ms;
  @override
  Widget build(BuildContext context) {
    final time = ms == null
        ? null
        : '${(ms! / 1000).toStringAsFixed(1).replaceAll('.', ',')} sn';
    return Semantics(
      label: [
        title,
        ?sub,
        if (on) 'sürüyor' else if (time != null) 'bitti, $time' else 'sırada',
      ].join(', '),
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: dur(context, 250),
        constraints: const BoxConstraints(minHeight: 50),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: on ? C.brandS : C.soft,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: [
            SizedBox.square(
              dimension: 26,
              child: time != null
                  ? const IconDisc(
                      'check',
                      size: 26,
                      icon: 14,
                      bg: C.ok,
                      fg: C.ink,
                      stroke: 3,
                    )
                  : on
                  ? const Padding(
                      padding: EdgeInsets.all(2),
                      child: CircularProgressIndicator(
                        strokeWidth: 2.6,
                        color: C.brand,
                      ),
                    )
                  : DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: C.line2, width: 2),
                      ),
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: T.item.on(on || time != null ? C.ink : C.muted),
                  ),
                  if (sub != null) Text(sub!, style: T.meta),
                ],
              ),
            ),
            if (time != null) ...[
              const SizedBox(width: 8),
              Text(time, style: T.meta),
            ],
          ],
        ),
      ),
    );
  }
}

/// İşin neden olmadığı: düğmenin üstünde kalan kırmızı satır. Ekran okuyucu kendiliğinden okur.
class FailRow extends StatelessWidget {
  const FailRow(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: C.badS,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          const IconDisc(
            'x',
            size: 26,
            icon: 14,
            stroke: 3,
            bg: C.bad,
            fg: Colors.white,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text, style: t(14.5, w: FontWeight.w700, h: 1.3)),
          ),
        ],
      ),
    ),
  );
}

/// Segmentli kontrol: beyaz hap kap, altta kayan tek mürekkep gösterge. Dokunma yüksekliği kabın tamamı (46px).
class Seg extends StatelessWidget {
  const Seg({
    super.key,
    required this.items,
    required this.selected,
    required this.onChanged,
  });
  final List<String> items;
  final int selected;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) => Container(
    height: 46,
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(R.pill),
      boxShadow: shadow,
    ),
    child: Stack(
      children: [
        AnimatedAlign(
          duration: dur(context, 300),
          curve: Curves.easeOutCubic,
          alignment: Alignment(
            items.length < 2 ? 0 : -1 + 2 * selected / (items.length - 1),
            0,
          ),
          child: FractionallySizedBox(
            widthFactor: 1 / items.length,
            child: Container(
              margin: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: C.ink,
                borderRadius: BorderRadius.circular(R.pill),
              ),
            ),
          ),
        ),
        Row(
          children: [
            for (var i = 0; i < items.length; i++)
              Expanded(
                child: Tappable(
                  dim: false,
                  selected: i == selected,
                  label: items[i],
                  onTap: () => onChanged(i),
                  child: Container(
                    height: 46,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: AnimatedDefaultTextStyle(
                        duration: dur(context, 200),
                        style: t(
                          14.5,
                          w: FontWeight.w700,
                          c: i == selected ? Colors.white : C.muted,
                        ),
                        child: Text(items[i], maxLines: 1),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    ),
  );
}

/// Bilgi notu. Uyarıysa ([warn]) amber zemin; değilse nötr yumuşak zemin.
class AppNote extends StatelessWidget {
  const AppNote(this.text, {super.key, this.icon = 'alert', this.warn = true});
  final String text;
  final String icon;
  final bool warn;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: warn ? C.warnS : C.soft,
      borderRadius: BorderRadius.circular(18),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        BIcon(icon, size: 18, color: warn ? C.warnInk : C.muted),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: t(
              13.5,
              w: FontWeight.w600,
              c: warn ? C.warnInk : C.ink2,
              h: 1.4,
            ),
          ),
        ),
      ],
    ),
  );
}

/// Çizgili bilgi şeridi: kayıt alındı, henüz panele varmadı (Çizgili Bekleme Kuralı). Başka anlamda kullanılmaz.
class StripeNote extends StatelessWidget {
  const StripeNote(this.text, {super.key, this.icon = 'phone'});
  final String text;
  final String icon;
  @override
  Widget build(BuildContext context) => Stripes(
    radius: 18,
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BIcon(icon, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text, style: t(13.5, w: FontWeight.w700, h: 1.4)),
          ),
        ],
      ),
    ),
  );
}

/// Cihaz seçim satırı: çizim, "burda-007", alt satır ve isteğe bağlı çip. [busy]: seçildi, iş sürüyor.
class DeviceTile extends StatelessWidget {
  const DeviceTile(
    this.ssid, {
    super.key,
    this.sub,
    this.chip,
    this.onTap,
    this.busy = false,
  });
  final String ssid;
  final String? sub;
  final Widget? chip;
  final VoidCallback? onTap;
  final bool busy;
  @override
  Widget build(BuildContext context) => Tappable(
    onTap: onTap,
    radius: R.row,
    scale: .985,
    child: Container(
      padding: const EdgeInsets.fromLTRB(10, 10, 14, 10),
      decoration: BoxDecoration(
        color: C.soft,
        borderRadius: BorderRadius.circular(R.row),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(R.inner),
            ),
            child: const Center(child: DeviceArt(size: 36)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ssid,
                  style: t(16, w: FontWeight.w800, ls: -.01, num: true),
                ),
                if (sub != null) Text(sub!, style: T.meta),
                if (chip != null)
                  Padding(padding: const EdgeInsets.only(top: 4), child: chip),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (busy)
            const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2.4,
                color: C.brand,
              ),
            )
          else
            const BIcon('chev', size: 18, color: C.muted),
        ],
      ),
    ),
  );
}

// ---------- hâller: yükleniyor, boş, hata ----------

/// Boş ya da hata hâli: ikon dairesi, başlık, açıklama, eylem. Hatada [bad] ve "Tekrar dene".
class StateCard extends StatelessWidget {
  const StateCard({
    super.key,
    required this.title,
    required this.text,
    this.icon,
    this.art,
    this.bad = false,
    this.action,
    this.onAction,
    this.busy = false,
    this.second,
    this.onSecond,
  });

  /// Veri gelmedi: aynı cümle ve düğme her listede.
  factory StateCard.error(
    String text, {
    String title = 'Yüklenemedi',
    required VoidCallback onRetry,
    bool busy = false,
  }) => StateCard(
    title: title,
    text: text,
    icon: 'cloudoff',
    bad: true,
    action: 'Tekrar dene',
    onAction: onRetry,
    busy: busy,
  );
  final String title;
  final String text;
  final String? icon;

  /// İkon yerine çizim (cihaz).
  final Widget? art;
  final bool bad;
  final String? action;
  final VoidCallback? onAction;
  final bool busy;
  final String? second;
  final VoidCallback? onSecond;

  @override
  Widget build(BuildContext context) => BoxCard(
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (art != null || icon != null) ...[
          Align(
            alignment: Alignment.centerLeft,
            child:
                art ??
                IconDisc(
                  icon!,
                  size: 48,
                  icon: 22,
                  bg: bad ? C.badS : C.brandS,
                  fg: bad ? C.bad : C.brandD,
                ),
          ),
          const SizedBox(height: 14),
        ],
        Semantics(
          header: true,
          liveRegion: bad,
          child: Text(title, style: t(20, w: FontWeight.w800, ls: -.02)),
        ),
        const SizedBox(height: 6),
        Text(text, style: T.body.on(C.muted)),
        if (action != null) ...[
          const SizedBox(height: 18),
          BButton(action!, onPressed: onAction, busy: busy),
        ],
        if (second != null) ...[
          SizedBox(height: action == null ? 18 : 8),
          BButton(second!, kind: BKind.ghost, onPressed: onSecond),
        ],
      ],
    ),
  );
}

/// Yüklenirken gerçek kartın yerini tutan gri çubuk.
class Bone extends StatelessWidget {
  const Bone({super.key, this.w, this.h = 14, this.r = 7, this.color = C.line});
  final double? w;
  final double h;
  final double r;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    width: w,
    height: h,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(r),
    ),
  );
}

/// İskeletin yumuşak soluğu; ilk 200 ms görünmez (hızlı gelen veride yanıp sönmesin).
class Skeleton extends StatefulWidget {
  const Skeleton({super.key, required this.child});
  final Widget child;

  /// Liste satırları: solda kutu, iki çubuk.
  static Widget rows([int n = 4]) => Skeleton(
    child: Column(
      children: [
        for (var i = 0; i < n; i++)
          Padding(
            padding: EdgeInsets.only(bottom: i == n - 1 ? 0 : 10),
            child: BoxCard(
              padding: const EdgeInsets.all(12),
              radius: R.row,
              child: Row(
                children: [
                  const Bone(w: 58, h: 50, r: 16),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Bone(w: i.isEven ? 170 : 130),
                        const SizedBox(height: 9),
                        const Bone(w: 90, h: 10),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
  );

  /// Kahraman kart. [dark]: canlı kart ve devam kartı.
  static Widget hero({double height = 280, bool dark = false}) {
    final b = dark ? C.darkLine : C.line;
    return Skeleton(
      child: Container(
        height: height,
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          color: dark ? C.ink : Colors.white,
          borderRadius: BorderRadius.circular(R.hero),
          boxShadow: dark ? liftShadow : shadow,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Bone(w: 84, h: 26, r: 13, color: b),
            const SizedBox(height: 18),
            Bone(w: 210, h: 22, r: 11, color: b),
            const SizedBox(height: 10),
            Bone(w: 120, color: b),
            const Spacer(),
            Bone(h: 58, r: 29, color: b),
          ],
        ),
      ),
    );
  }

  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Yükleniyor',
    excludeSemantics: true,
    child: TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 420),
      curve: const Interval(.48, 1),
      builder: (_, v, child) => Opacity(opacity: v, child: child),
      child: still(context)
          ? widget.child
          : FadeTransition(
              opacity: Tween(
                begin: .55,
                end: 1.0,
              ).animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut)),
              child: widget.child,
            ),
    ),
  );
}

/// Değişince aşağıdan yuvarlanan sayı (geldi sayısı, kalan süre).
class RollNum extends StatelessWidget {
  const RollNum(this.value, {super.key, required this.style});
  final String value;
  final TextStyle style;
  @override
  Widget build(BuildContext context) => ClipRect(
    child: AnimatedSwitcher(
      duration: dur(context, 450),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, a) => SlideTransition(
        position: Tween(
          begin: Offset(0, child.key == ValueKey(value) ? .7 : -.7),
          end: Offset.zero,
        ).animate(a),
        child: FadeTransition(opacity: a, child: child),
      ),
      child: Text(value, key: ValueKey(value), style: style),
    ),
  );
}

// ---------- ekran iskeleti ----------

/// Ana kabuğun içinde mi: altta yüzen gezinme var (alt boşluk ve bildirimin yeri buna göre).
class UnderNav extends InheritedWidget {
  const UnderNav({super.key, required super.child});
  static bool of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<UnderNav>() != null;
  @override
  bool updateShouldNotify(UnderNav old) => false;
}

/// Ekran iskeleti: tasarımın gradyan zemini, güvenli alan, 18px yan boşluk. Kaymayan ekranlar için;
/// kayan ekranlar [AppList] kullanır.
class AppScreen extends StatelessWidget {
  const AppScreen({
    super.key,
    required this.child,
    this.plain = false,
    this.padding = const EdgeInsets.fromLTRB(18, 10, 18, 24),
  });
  final Widget child;
  final bool plain;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(gradient: plain ? plainGradient : screenGradient),
    child: SafeArea(
      child: Padding(padding: padding, child: child),
    ),
  );
}

/// Kayan ekran: içerik kenardan kenara kayar, durum çubuğunun ve gezinmenin altında yumuşakça söner.
/// Sekmede (UnderNav) alt boşluk gezinmeye göre ayrılır. [bottom]: altta kaymayan alan (düğme).
/// Zemini kendisi çizmez: sekmelerde kabuk çizer, ayrı ekranlarda [AppPage] kullanılır.
class AppList extends StatelessWidget {
  const AppList({
    super.key,
    required this.children,
    this.gap = 16,
    this.onRefresh,
    this.bottom,
    this.top = 10,
    this.controller,
    this.fade = const Color(0xFFD9E6FF),
  });
  final List<Widget> children;
  final double gap;
  final RefreshCallback? onRefresh;
  final Widget? bottom;
  final double top;
  final ScrollController? controller;

  /// Zeminin üst rengi (durum çubuğunun altındaki geçiş).
  final Color fade;

  /// Yüzen gezinmenin kapladığı alt boşluk.
  static double navSpace(BuildContext context) =>
      112 + MediaQuery.viewPaddingOf(context).bottom * .5;

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.viewPaddingOf(context);
    final nav = UnderNav.of(context);
    Widget list = ListView.separated(
      controller: controller,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      physics: onRefresh == null ? null : const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        18,
        safe.top + top,
        18,
        nav
            ? navSpace(context)
            : bottom != null
            ? 28
            : 28 + safe.bottom,
      ),
      itemCount: children.length,
      separatorBuilder: (_, _) => SizedBox(height: gap),
      itemBuilder: (_, i) => children[i],
    );
    if (onRefresh != null) {
      list = RefreshIndicator(
        color: C.brand,
        backgroundColor: Colors.white,
        edgeOffset: safe.top,
        onRefresh: onRefresh!,
        child: list,
      );
    }
    list = Stack(
      children: [
        Positioned.fill(child: list),
        EdgeFade(height: safe.top + 6, color: fade),
        if (bottom != null)
          const EdgeFade(height: 28, color: Colors.white, up: true),
      ],
    );
    if (bottom == null) return list;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: list),
        ColoredBox(
          color: Colors.white,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              18,
              6,
              18,
              safe.bottom > 0 ? safe.bottom : 18,
            ),
            child: bottom,
          ),
        ),
      ],
    );
  }
}

/// Kenar geçişi: içerik zemine yumuşakça söner. Dokunmayı engellemez. [up]: altta, yukarı doğru saydamlaşır.
class EdgeFade extends StatelessWidget {
  const EdgeFade({
    super.key,
    required this.height,
    required this.color,
    this.up = false,
    this.solid = .55,
  });
  final double height;
  final Color color;
  final bool up;

  /// Kenarda tam renk kalan pay.
  final double solid;
  @override
  Widget build(BuildContext context) => Positioned(
    left: 0,
    right: 0,
    top: up ? null : 0,
    bottom: up ? 0 : null,
    height: height,
    child: IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: up ? Alignment.bottomCenter : Alignment.topCenter,
            end: up ? Alignment.topCenter : Alignment.bottomCenter,
            colors: [color, color, color.withValues(alpha: 0)],
            stops: [0, solid, 1],
          ),
        ),
      ),
    ),
  );
}

/// Kendi yolunda açılan ekran (ayrıntı, form): zemin, [AppList] ve klavye payı.
class AppPage extends StatelessWidget {
  const AppPage({
    super.key,
    required this.children,
    this.gap = 16,
    this.bottom,
    this.onRefresh,
    this.controller,
  });
  final List<Widget> children;
  final double gap;
  final Widget? bottom;
  final RefreshCallback? onRefresh;
  final ScrollController? controller;
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    body: DecoratedBox(
      decoration: const BoxDecoration(gradient: screenGradient),
      child: AppList(
        gap: gap,
        bottom: bottom,
        onRefresh: onRefresh,
        controller: controller,
        children: children,
      ),
    ),
  );
}

/// Sekme başlığı: 28px/800, altında kısa bilgi, sağda isteğe bağlı eylem. Sekme dışında açılırsa üstte geri düğmesi.
class PageHead extends StatelessWidget {
  const PageHead(this.title, {super.key, this.sub, this.trailing});
  final String title;
  final String? sub;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    final back = !UnderNav.of(context) && Navigator.canPop(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (back) ...[const BackRow(), const SizedBox(height: 16)],
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(left: 2, top: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(header: true, child: Text(title, style: T.h1)),
                    if (sub != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          sub!,
                          style: t(
                            14,
                            w: FontWeight.w500,
                            c: C.muted,
                            num: true,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            ?trailing,
          ],
        ),
      ],
    );
  }
}

/// Ayrıntı ekranının üst satırı: solda geri (formda kapat), sağda isteğe bağlı eylem.
class BackRow extends StatelessWidget {
  const BackRow({super.key, this.trailing, this.close = false, this.onBack});
  final Widget? trailing;
  final bool close;
  final VoidCallback? onBack;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      RoundButton(
        close ? 'x' : 'back',
        label: close ? 'Kapat' : 'Geri',
        onTap: onBack ?? () => Navigator.maybePop(context),
      ),
      const Spacer(),
      ?trailing,
    ],
  );
}

/// Ayrıntı başlığı: 24px/800 ad, altında kod ve yer.
class Lead extends StatelessWidget {
  const Lead(this.title, this.text, {super.key, this.center = false});
  final String title;
  final String text;
  final bool center;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: center
        ? CrossAxisAlignment.center
        : CrossAxisAlignment.start,
    children: [
      Semantics(
        header: true,
        child: Text(
          title,
          textAlign: center ? TextAlign.center : null,
          style: t(26, w: FontWeight.w800, ls: -.03, h: 1.14),
        ),
      ),
      if (text.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text(text, textAlign: center ? TextAlign.center : null, style: T.body),
      ],
    ],
  );
}

// ---------- yazı biçimleri ----------

/// Öğrenci numarası maskesi: ilk dört hane, üç nokta, son üç hane.
String maskNo(String? no) {
  if (no == null || no.length < 8) return no ?? '';
  return '${no.substring(0, 4)}•••${no.substring(no.length - 3)}';
}

String hm(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

const _months = [
  'Ocak',
  'Şubat',
  'Mart',
  'Nisan',
  'Mayıs',
  'Haziran',
  'Temmuz',
  'Ağustos',
  'Eylül',
  'Ekim',
  'Kasım',
  'Aralık',
];
const _days = [
  'Pazartesi',
  'Salı',
  'Çarşamba',
  'Perşembe',
  'Cuma',
  'Cumartesi',
  'Pazar',
];

/// "Salı, 8 Aralık"
String dayLabel(DateTime d) =>
    '${_days[d.weekday - 1]}, ${d.day} ${_months[d.month - 1]}';

/// "8 Aralık"
String dayMonth(DateTime d) => '${d.day} ${_months[d.month - 1]}';

/// "Çar", "Cmt" (takvim şeridi, saat kutusu). [weekday]: 1 Pazartesi … 7 Pazar.
String dayShort(int weekday) =>
    const ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'][weekday - 1];

String dayName(int weekday) => _days[weekday - 1];

/// Bugüne göre gün: "Bugün", "Dün", "Yarın"; bir hafta içinde "Cuma", sonrası "8 Aralık".
String relDay(DateTime d, [DateTime? now]) {
  final n = now ?? DateTime.now();
  final diff = DateTime(
    d.year,
    d.month,
    d.day,
  ).difference(DateTime(n.year, n.month, n.day)).inHours;
  final days = (diff / 24).round();
  return switch (days) {
    0 => 'Bugün',
    -1 => 'Dün',
    1 => 'Yarın',
    > 1 && < 7 => _days[d.weekday - 1],
    _ => dayMonth(d),
  };
}

/// Kalan süre: "8 dk", "1 sa 20 dk". Yukarı yuvarlar; en az 1 dk.
String leftText(int ms) {
  final m = (ms / 60000).ceil().clamp(1, 1 << 30);
  if (m < 60) return '$m dk';
  final h = m ~/ 60;
  return m % 60 == 0 ? '$h sa' : '$h sa ${m % 60} dk';
}
