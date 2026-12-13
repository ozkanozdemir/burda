#pragma once
#include <Arduino.h>

// Ekran (yalnızca BURDA_SCREEN: LILYGO T-Display-S3, 1,9" 170×320 ST7789, 8 bit paralel). Cihazın adı, pil, durum
// (hazır / saat yok / anahtar yok / ders yok), kurulu ders ve saatleri, saat, makbuz ve bağlı telefon sayısı.
// Pil için ekran 30 sn sonra söner; düğmeye basılınca, telefon bağlanınca ya da makbuz verilince yanar.
namespace screen {

#ifdef BURDA_SCREEN
void begin();
void loop();
void wake();
void off();
void message(const char *title, const char *sub);  // kapanırken vb.; Türkçe harfler sadeleştirilir
#else
inline void begin() {}
inline void loop() {}
inline void wake() {}
inline void off() {}
inline void message(const char *, const char *) {}
#endif

}  // namespace screen
