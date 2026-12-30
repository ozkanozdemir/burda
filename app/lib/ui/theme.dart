import 'package:flutter/material.dart';

// Tasarım dili (DESIGN.md, design/index.html :root). Renk adları tasarımdaki değişkenlerle aynı.
abstract final class C {
  static const bg = Color(0xFFEEF2F7);
  static const card = Color(0xFFFFFFFF);
  static const ink = Color(0xFF0F1729);
  static const ink2 = Color(0xFF3A4557);
  static const muted = Color(0xFF566173);
  static const line = Color(0xFFE3E8F0);
  static const line2 = Color(0xFFD3DBE6);
  static const ctl = Color(0xFF7C8698);
  static const soft = Color(0xFFF4F7FB);
  static const brand = Color(0xFF2466F5);
  static const brandD = Color(0xFF1A4FDB);
  static const brandS = Color(0xFFE8F0FF);
  static const ok = Color(0xFF22C55E);
  static const okInk = Color(0xFF166534);
  static const okS = Color(0xFFE4F7EC);
  static const okFill = Color(0xFF16A34A);
  static const warn = Color(0xFFF59E0B);
  static const warnInk = Color(0xFF9A4A07);
  static const warnS = Color(0xFFFEF3DC);
  static const warnFill = Color(0xFFD97706);
  static const bad = Color(0xFFB91C1C);
  static const badS = Color(0xFFFCEBEB);

  // Koyu kartın içi (canlı kart, devam kartı, alınmış yoklama).
  static const darkMuted = Color(0xFF9AA6BA);
  static const darkLine = Color(0xFF243049);
  static const darkOk = Color(0xFF4ADE80);
  static const darkBad = Color(0xFFF87171);
  static const darkNone = Color(0xFF5B6A86); // henüz yok, mazeretli
}

/// Köşe yarıçapları (DESIGN.md "Biçim"): kahraman kart, kart, karo, satır, iç öğe.
abstract final class R {
  static const hero = 30.0;
  static const card = 26.0;
  static const tile = 24.0;
  static const row = 20.0;
  static const inner = 14.0;
  static const pill = 999.0;
}

/// Ortam gölgesi: her beyaz kart, karo, yuvarlak ikon düğmesi, giriş alanı.
const shadow = [
  BoxShadow(color: Color(0x0D0F1729), blurRadius: 2, offset: Offset(0, 1)),
  BoxShadow(
    color: Color(0x290F1729),
    blurRadius: 34,
    spreadRadius: -14,
    offset: Offset(0, 14),
  ),
];

/// Dolgulu yüzen öğenin koyu gölgesi (kahraman kart, gezinme hapı).
const liftShadow = [
  BoxShadow(
    color: Color(0x8C0F1729),
    blurRadius: 32,
    spreadRadius: -18,
    offset: Offset(0, 18),
  ),
];

/// Uygulama ekranının zemini: üstte buz mavisi, altta beyaz.
const screenGradient = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: [Color(0xFFD9E6FF), Color(0xFFECF2FF), Colors.white],
  stops: [0, .34, .78],
);
const plainGradient = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: [Color(0xFFEEF3FB), Color(0xFFF7F9FC), Colors.white],
  stops: [0, .4, 1],
);

/// Kahraman kartın mavisi.
const heroGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [Color(0xFF2E6EFA), C.brand, C.brandD],
  stops: [0, .42, 1],
);

const _tab = [FontFeature.tabularFigures()];

/// Manrope; hiyerarşi ağırlıkla kurulur (başlıklar 800, sıkı harf aralığı).
TextStyle t(
  double size, {
  FontWeight w = FontWeight.w600,
  Color c = C.ink,
  double? ls,
  double? h,
  bool num = false,
}) => TextStyle(
  fontFamily: 'Manrope',
  fontSize: size,
  fontWeight: w,
  color: c,
  letterSpacing: ls == null ? null : ls * size,
  height: h,
  fontFeatures: num ? _tab : null,
);

/// Yazı ölçeği (DESIGN.md "Typography"). Ekranlar bu adları kullanır; başka boy ancak gerekçesiyle [t] ile yazılır.
/// Ağırlık: başlık ve rakam 800, liste adı ve düğme 700-800, meta 600, açıklama 500.
abstract final class T {
  /// Koyu karttaki tek büyük değer.
  static final display = t(64, w: FontWeight.w800, ls: -.05, h: .95, num: true);
  static final numeral = t(34, w: FontWeight.w800, ls: -.045, h: 1, num: true);

  /// Sekme başlığı.
  static final h1 = t(28, w: FontWeight.w800, ls: -.035, h: 1.12);

  /// Ayrıntı ekranı ve alt sayfa başlığı.
  static final h2 = t(22, w: FontWeight.w800, ls: -.025, h: 1.18);

  /// Kart ve bölüm başlığı.
  static final title = t(17, w: FontWeight.w800, ls: -.015, h: 1.25);

  /// Liste öğesinin adı.
  static final item = t(15, w: FontWeight.w700, ls: -.005, h: 1.3);

  /// Açıklama cümlesi.
  static final body = t(15, w: FontWeight.w500, c: C.ink2, h: 1.45);

  /// Adın altındaki küçük satır (kod, sınıf, saat).
  static final meta = t(13, w: FontWeight.w600, c: C.muted, h: 1.38, num: true);

  /// Karo ve grup etiketi, çip.
  static final label = t(12.5, w: FontWeight.w700, c: C.muted, h: 1.3);
}

extension Ton on TextStyle {
  /// Aynı yazı, başka renk.
  TextStyle on(Color c) => copyWith(color: c);
}

/// Caveat yalnızca "burda" adı ve "Burda!" anı için (İki Yerde Caveat Kuralı).
TextStyle script(double size, {Color c = C.ink}) => TextStyle(
  fontFamily: 'Caveat',
  fontSize: size,
  fontWeight: FontWeight.w700,
  color: c,
  height: 1,
);

ThemeData burdaTheme() {
  final base = ThemeData(
    useMaterial3: true,
    fontFamily: 'Manrope',
    colorScheme: ColorScheme.fromSeed(
      seedColor: C.brand,
      primary: C.brand,
      surface: C.card,
    ),
  );
  return base.copyWith(
    scaffoldBackgroundColor: C.bg,
    textTheme: base.textTheme.apply(bodyColor: C.ink, displayColor: C.ink),
    textSelectionTheme: const TextSelectionThemeData(cursorColor: C.brand),
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
  );
}
