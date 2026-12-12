import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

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
  static const bad = Color(0xFFB91C1C);
  static const badS = Color(0xFFFCEBEB);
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

const _tab = [FontFeature.tabularFigures()];

/// Manrope; hiyerarşi ağırlıkla kurulur (başlıklar 800, sıkı harf aralığı).
TextStyle t(
  double size, {
  FontWeight w = FontWeight.w600,
  Color c = C.ink,
  double? ls,
  double? h,
  bool num = false,
}) => GoogleFonts.manrope(
  fontSize: size,
  fontWeight: w,
  color: c,
  letterSpacing: ls == null ? null : ls * size,
  height: h,
  fontFeatures: num ? _tab : null,
);

/// Caveat yalnızca "burda" adı ve "Burda!" anı için (İki Yerde Caveat Kuralı).
TextStyle script(double size, {Color c = C.ink}) => GoogleFonts.caveat(
  fontSize: size,
  fontWeight: FontWeight.w700,
  color: c,
  height: 1,
);

ThemeData burdaTheme() {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: C.brand,
      primary: C.brand,
      surface: C.card,
    ),
  );
  return base.copyWith(
    scaffoldBackgroundColor: C.bg,
    textTheme: GoogleFonts.manropeTextTheme(
      base.textTheme,
    ).apply(bodyColor: C.ink, displayColor: C.ink),
    textSelectionTheme: const TextSelectionThemeData(cursorColor: C.brand),
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
  );
}
