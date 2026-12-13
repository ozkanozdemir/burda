#pragma once
#include <Arduino.h>

// DS3231 pilli saat (PROJE.md §2, K17). I2C: SDA GPIO8, SCL GPIO9, adres 0x68; saat UTC tutulur.
// Elektrik kesilince modül düğme pile geçer ve saymayı sürdürür. Pil biterse osilatör durur, DS3231 bunu OSF
// bayrağıyla bildirir: o saat kullanılmaz, saat yeniden yazılınca bayrak silinir.
namespace rtc {

bool begin();                   // I2C'yi açar, modülü arar
bool present();
bool stopped();                 // OSF: pil bitti ya da hiç kurulmadı
bool read(int64_t *epochSec);   // yoksa, okunamazsa ya da durmuşsa false
bool write(int64_t epochSec);   // saati yazar, OSF'yi siler
float tempC();                  // yonga sıcaklığı (TCXO'nun ölçtüğü), yoksa NAN

}  // namespace rtc
