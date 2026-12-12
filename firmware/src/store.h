#pragma once
#include <Arduino.h>

// LittleFS: verilen makbuzların yalnızca eklemeli kaydı (PROJE.md §5, yedek).
// Satır: eventId \t phoneKeyId \t deviceTime. Öğrenci verisi yok.
namespace store {

void begin();
void appendIssued(const String &eventId, const String &phoneKeyId, int64_t deviceTime);
uint32_t issuedCount();
void printIssued(Print &out, int last);
void clearIssued();

}  // namespace store
