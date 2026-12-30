import 'package:flutter/widgets.dart';

// Çizgili Bekleme Kuralı (DESIGN.md): amber çapraz çizgi "kayıt alındı, henüz panele varmadı" demektir.
// Kırmızı çizgi yalnızca devamsızlık sınırı kartındadır. Çizgi piksel cinsindendir: her boyda aynı açı ve kalınlık.

enum StripeKind {
  /// Geniş yüzey: açık amber, 18px bant.
  soft(Color(0xFFFDECC4), Color(0xFFF9D98C), 18),

  /// Küçük işaret (düğüm, hat, çubuk dilimi): doygun amber, 6px bant.
  hot(Color(0xFFF59E0B), Color(0xFFFBC04D), 6),

  /// Devamsızlık sınırı: gül zemin.
  limit(Color(0xFFFCEBEB), Color(0xFFF9DADA), 18);

  const StripeKind(this.a, this.b, this.band);
  final Color a;
  final Color b;
  final double band;
}

/// 45° çizgili zemin. [shift]: 0–1, çizgiyi bir bant boyu kaydırır (yolda olan hattın akışı).
class Stripes extends StatelessWidget {
  const Stripes({
    super.key,
    this.kind = StripeKind.soft,
    this.radius = 20,
    this.shift = 0,
    this.child,
  });
  final StripeKind kind;
  final double radius;
  final double shift;
  final Widget? child;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: CustomPaint(painter: _StripePainter(kind, shift), child: child),
  );
}

class _StripePainter extends CustomPainter {
  _StripePainter(this.kind, this.shift);
  final StripeKind kind;
  final double shift;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, Paint()..color = kind.a);
    // Bant kalınlığı çizgiye diktir; yatayda √2 katı yer tutar.
    final step = kind.band * 1.41421356;
    final p = Paint()..color = kind.b;
    for (
      var x = -size.height - 2 * step + shift * 2 * step;
      x < size.width;
      x += 2 * step
    ) {
      canvas.drawPath(
        Path()
          ..moveTo(x, size.height)
          ..lineTo(x + size.height, 0)
          ..lineTo(x + size.height + step, 0)
          ..lineTo(x + step, size.height)
          ..close(),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_StripePainter o) => o.kind != kind || o.shift != shift;
}
