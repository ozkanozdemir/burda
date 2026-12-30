import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

// Dokunuşun cevabı: titreşim, basılma ve hareket kuralı.

/// Titreşimler. Anlamları karışmasın: [done] yalnızca kesin sonuçta (kayıt panelde, ders cihaza yüklendi) kullanılır.
abstract final class Feel {
  /// Seçim: sekme, segment, süzgeç, satır.
  static void tap() => HapticFeedback.selectionClick();

  /// Ana eylem başladı ("burda!", Cihaza yükle).
  static void press() => HapticFeedback.mediumImpact();

  /// Ara sonuç: makbuz telefona alındı.
  static void got() => HapticFeedback.mediumImpact();
  static void done() => HapticFeedback.successNotification();
  static void warn() => HapticFeedback.warningNotification();
  static void fail() => HapticFeedback.errorNotification();
}

/// Hareket azaltılsın mı: Android "animasyonları kapat" ve iOS "Hareketi Azalt" (iOS yalnızca reduceMotion'ı açar).
bool still(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context) ||
    View.of(context).platformDispatcher.accessibilityFeatures.reduceMotion;

/// Süre; hareket azaltılmışsa sıfır.
Duration dur(BuildContext context, int ms) =>
    still(context) ? Duration.zero : Duration(milliseconds: ms);

/// Dokunulan her şeyin ortak davranışı: basınca hafifçe çöker ve koyulaşır, titrer, ekran okuyucuya düğme olarak okunur.
///
/// [hit]: görünen boy küçükse dokunma alanını en az 44×44'e çıkarır (görünen boy değişmez).
/// [label] verilirse çocukların metni yerine o okunur; verilmezse çocuklar tek cümlede birleşir.
/// [checked]: tek seçimli gruptaki seçenek (radyo); [radio] false ise tek başına onay kutusu. [selected]: sekme,
/// süzgeç.
class Tappable extends StatefulWidget {
  const Tappable({
    super.key,
    required this.child,
    this.onTap,
    this.label,
    this.selected,
    this.checked,
    this.radio = true,
    this.radius = 20,
    this.hit = false,
    this.scale = .98,
    this.dim = true,
    this.feel = Feel.tap,
  });
  final Widget child;
  final VoidCallback? onTap;
  final String? label;
  final bool? selected;
  final bool? checked;
  final bool radio;
  final double radius;
  final bool hit;
  final double scale;
  final bool dim;
  final VoidCallback? feel;

  @override
  State<Tappable> createState() => _TappableState();
}

class _TappableState extends State<Tappable> {
  bool _down = false;

  void _set(bool v) {
    if (mounted && v != _down) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.onTap != null;
    Widget child = AnimatedScale(
      scale: _down && !still(context) ? widget.scale : 1,
      duration: Duration(milliseconds: _down ? 90 : 220),
      curve: Curves.easeOutCubic,
      child: widget.dim
          ? AnimatedContainer(
              duration: Duration(milliseconds: _down ? 90 : 220),
              foregroundDecoration: BoxDecoration(
                color: _down
                    ? const Color(0x0F0F1729)
                    : const Color(0x000F1729),
                borderRadius: BorderRadius.circular(widget.radius),
              ),
              child: widget.child,
            )
          : widget.child,
    );
    if (widget.hit) {
      child = ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        child: Center(widthFactor: 1, heightFactor: 1, child: child),
      );
    }
    final box = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: on ? (_) => _set(true) : null,
      onTapUp: on ? (_) => _set(false) : null,
      onTapCancel: on ? () => _set(false) : null,
      onTap: on
          ? () {
              widget.feel?.call();
              widget.onTap!();
            }
          : null,
      child: child,
    );
    final sem = Semantics(
      container: true,
      button: widget.checked == null ? true : null,
      enabled: on,
      selected: widget.selected,
      checked: widget.checked,
      inMutuallyExclusiveGroup: widget.checked != null && widget.radio
          ? true
          : null,
      label: widget.label,
      excludeSemantics: widget.label != null,
      onTap: widget.label != null && on ? widget.onTap : null,
      child: box,
    );
    return widget.label == null ? MergeSemantics(child: sem) : sem;
  }
}
