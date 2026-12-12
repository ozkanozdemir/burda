import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'icons_data.dart';
import 'theme.dart';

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
    return SvgPicture.string(svg, width: size, height: size);
  }
}

/// Cihaz illüstrasyonu: yastık gövde, buz mavisi yüz, mavi LED.
class DeviceArt extends StatelessWidget {
  const DeviceArt({super.key, this.size = 80});
  final double size;
  @override
  Widget build(BuildContext context) =>
      SvgPicture.string(deviceSvg, width: size, height: size);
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

enum BKind { blue, dark, ghost }

/// Hap düğme: 52px, 15.5px/800; basınca hafifçe çöker.
class BButton extends StatefulWidget {
  const BButton(
    this.label, {
    super.key,
    this.onPressed,
    this.kind = BKind.blue,
    this.icon,
    this.trailing,
    this.busy = false,
    this.small = false,
  });
  final String label;
  final VoidCallback? onPressed;
  final BKind kind;
  final String? icon;
  final String? trailing;
  final bool busy;
  final bool small;

  @override
  State<BButton> createState() => _BButtonState();
}

class _BButtonState extends State<BButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null && !widget.busy;
    final (bg, fg) = !enabled && !widget.busy
        ? (C.line, C.muted)
        : switch (widget.kind) {
            BKind.blue => (C.brand, Colors.white),
            BKind.dark => (C.ink, Colors.white),
            BKind.ghost => (Colors.white, C.ink),
          };
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      excludeSemantics: true,
      child: GestureDetector(
        onTapDown: enabled ? (_) => setState(() => _down = true) : null,
        onTapUp: enabled ? (_) => setState(() => _down = false) : null,
        onTapCancel: () => setState(() => _down = false),
        onTap: enabled ? widget.onPressed : null,
        child: AnimatedScale(
          scale: _down ? .98 : 1,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutExpo,
          child: Container(
            height: widget.small ? 40 : 52,
            padding: EdgeInsets.symmetric(horizontal: widget.small ? 16 : 22),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(999),
              border: widget.kind == BKind.ghost && enabled
                  ? Border.all(color: C.line2, width: 1.5)
                  : null,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: widget.busy
                  ? [
                      SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.4,
                          color: fg,
                        ),
                      ),
                    ]
                  : [
                      if (widget.icon != null) ...[
                        BIcon(widget.icon!, color: fg),
                        const SizedBox(width: 8),
                      ],
                      Flexible(
                        child: Text(
                          widget.label,
                          overflow: TextOverflow.ellipsis,
                          style: t(
                            widget.small ? 14 : 15.5,
                            w: FontWeight.w800,
                            c: fg,
                            ls: -.01,
                          ),
                        ),
                      ),
                      if (widget.trailing != null) ...[
                        const SizedBox(width: 8),
                        BIcon(widget.trailing!, color: fg),
                      ],
                    ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Uygulama giriş alanı: üstte etiket, 54px beyaz kutu, 18px yarıçap, solda ikon; odakta 2px marka halkası.
class AppField extends StatefulWidget {
  const AppField({
    super.key,
    required this.label,
    required this.controller,
    this.icon,
    this.obscure = false,
    this.big = false,
    this.keyboard,
    this.autofill,
    this.onSubmitted,
    this.hint,
  });
  final String label;
  final TextEditingController controller;
  final String? icon;
  final bool obscure;
  final bool big;
  final TextInputType? keyboard;
  final Iterable<String>? autofill;
  final ValueChanged<String>? onSubmitted;
  final String? hint;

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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            widget.label,
            style: t(13, w: FontWeight.w700, c: C.ink2),
          ),
        ),
        AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          height: widget.big ? 62 : 54,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            boxShadow: shadow,
            border: Border.all(
              color: on ? C.brand : Colors.transparent,
              width: 2,
            ),
          ),
          child: Row(
            children: [
              if (widget.icon != null) ...[
                BIcon(widget.icon!, color: C.muted),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: TextField(
                  controller: widget.controller,
                  focusNode: _focus,
                  obscureText: widget.obscure && !_show,
                  keyboardType: widget.keyboard,
                  autofillHints: widget.autofill,
                  autocorrect: false,
                  enableSuggestions: !widget.obscure,
                  smartDashesType: SmartDashesType.disabled,
                  smartQuotesType: SmartQuotesType.disabled,
                  textCapitalization: TextCapitalization.none,
                  onSubmitted: widget.onSubmitted,
                  onTapOutside: (_) => _focus.unfocus(),
                  style: widget.big
                      ? t(26, w: FontWeight.w800, num: true, ls: -.01)
                      : t(15, w: FontWeight.w700),
                  decoration: InputDecoration.collapsed(
                    hintText: widget.hint,
                    hintStyle: t(
                      15,
                      w: FontWeight.w600,
                      c: const Color(0xFF6B7586),
                    ),
                  ),
                ),
              ),
              if (widget.obscure)
                GestureDetector(
                  onTap: () => setState(() => _show = !_show),
                  child: Text(
                    _show ? 'Gizle' : 'Göster',
                    style: t(14, w: FontWeight.w800, c: C.brandD),
                  ),
                ),
            ],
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

/// 44px beyaz yuvarlak ikon düğmesi.
class RoundButton extends StatelessWidget {
  const RoundButton(
    this.icon, {
    super.key,
    this.onTap,
    this.label,
    this.dot = false,
  });
  final String icon;
  final VoidCallback? onTap;
  final String? label;
  final bool dot;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    child: GestureDetector(
      onTap: onTap,
      child: Container(
        width: 44,
        height: 44,
        decoration: const BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          boxShadow: shadow,
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            BIcon(icon),
            if (dot)
              Positioned(
                top: 10,
                right: 11,
                child: Container(
                  width: 8,
                  height: 8,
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
    ),
  );
}

/// Baş harfli avatar (tr-TR büyük harf).
class Av extends StatelessWidget {
  const Av(this.name, {super.key, this.size = 44});
  final String name;
  final double size;
  @override
  Widget build(BuildContext context) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where(
          (w) =>
              w.isNotEmpty &&
              !RegExp(
                r'^(dr|doç|prof|öğr)\.?$',
                caseSensitive: false,
              ).hasMatch(w),
        )
        .toList();
    final ini = parts.isEmpty
        ? '?'
        : parts.first[0] + (parts.length > 1 ? parts.last[0] : '');
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        boxShadow: shadow,
      ),
      child: Text(
        _trUpper(ini),
        style: t(size * .34, w: FontWeight.w800, c: C.brandD),
      ),
    );
  }
}

/// Türkçe büyük harf: i → İ, ı → I (Türkçe Büyük Harf Kuralı).
String _trUpper(String s) =>
    s.replaceAll('i', 'İ').replaceAll('ı', 'I').toUpperCase();

/// Kontrol listesi satırı: yeşil tikli (bitti), boş halkalı (n), kırmızı (x) ya da bekleyen (w).
enum CheckKind { ok, todo, fail, wait }

class CheckRow extends StatelessWidget {
  const CheckRow(
    this.title, {
    super.key,
    this.sub,
    this.kind = CheckKind.ok,
    this.icon,
    this.trailing,
  });
  final String title;
  final String? sub;
  final CheckKind kind;
  final String? icon;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    final (bg, kBg, kFg) = switch (kind) {
      CheckKind.ok => (C.soft, C.ok, C.ink),
      CheckKind.todo => (C.soft, Colors.white, C.ink2),
      CheckKind.fail => (C.badS, C.bad, Colors.white),
      CheckKind.wait => (C.warnS, C.warn, C.ink),
    };
    final ic =
        icon ??
        switch (kind) {
          CheckKind.fail => 'x',
          CheckKind.wait => 'clock',
          _ => 'check',
        };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: kBg,
              shape: BoxShape.circle,
              border: kind == CheckKind.todo
                  ? Border.all(color: C.line2, width: 1.5)
                  : null,
            ),
            alignment: Alignment.center,
            child: BIcon(
              ic,
              size: 14,
              color: kFg,
              stroke: kind == CheckKind.todo ? 2 : 3,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: t(14, w: FontWeight.w600)),
                if (sub != null)
                  Text(
                    sub!,
                    style: t(12.5, w: FontWeight.w500, c: C.muted, num: true),
                  ),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Segmentli kontrol: beyaz hap kap, seçili düğme mürekkep zemin.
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
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(999),
      boxShadow: shadow,
    ),
    child: Row(
      children: [
        for (var i = 0; i < items.length; i++)
          Expanded(
            child: GestureDetector(
              onTap: () => onChanged(i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOutExpo,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: i == selected ? C.ink : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  items[i],
                  style: t(
                    14,
                    w: FontWeight.w700,
                    c: i == selected ? Colors.white : C.muted,
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// Bilgi notu (uyarı ikonlu, yumuşak zemin).
class AppNote extends StatelessWidget {
  const AppNote(this.text, {super.key, this.icon = 'alert'});
  final String text;
  final String icon;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: C.warnS,
      borderRadius: BorderRadius.circular(18),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        BIcon(icon, size: 18, color: C.warnInk),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: t(13, w: FontWeight.w600, c: C.warnInk),
          ),
        ),
      ],
    ),
  );
}

/// Ekran iskeleti: tasarımın gradyan zemini, güvenli alan, 18px yan boşluk.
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

/// Başlık ve açıklama (ilk açılış ekranları).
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
      Text(
        title,
        textAlign: center ? TextAlign.center : null,
        style: t(26, w: FontWeight.w800, ls: -.03, h: 1.1),
      ),
      const SizedBox(height: 8),
      Text(
        text,
        textAlign: center ? TextAlign.center : null,
        style: t(15, w: FontWeight.w500, c: C.ink2, h: 1.45),
      ),
    ],
  );
}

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
