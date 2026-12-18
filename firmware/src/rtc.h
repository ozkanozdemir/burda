#pragma once
#include <Arduino.h>

// DS3231 pilli saat (PROJE.md §2, K17). I2C adres 0x68; saat UTC tutulur. Uçlar karta göre (platformio.ini):
// varsayılan SDA GPIO8, SCL GPIO9; başka uç gerekirse BURDA_I2C_SDA / BURDA_I2C_SCL bayraklarıyla değişir.
// Elektrik kesilince modül düğme pile geçer ve saymayı sürdürür. Pil biterse osilatör durur, DS3231 bunu OSF
// bayrağıyla bildirir: o saat kullanılmaz, saat yeniden yazılınca bayrak silinir.
#ifndef BURDA_I2C_SDA
#define BURDA_I2C_SDA 8
#endif
#ifndef BURDA_I2C_SCL
#define BURDA_I2C_SCL 9
#endif

namespace rtc {

bool begin();                   // I2C'yi açar, modülü arar
bool present();
bool stopped();                 // OSF: pil bitti ya da hiç kurulmadı
bool read(int64_t *epochSec);   // yoksa, okunamazsa ya da durmuşsa false
bool write(int64_t epochSec);   // saati yazar, OSF'yi siler
float tempC();                  // yonga sıcaklığı (TCXO'nun ölçtüğü), yoksa NAN

}  // namespace rtc
