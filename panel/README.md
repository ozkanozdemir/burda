# burda panel

Vue 3 + Vite + Firebase JS SDK (PROJE.md §3.5, Faz 3). Görünüm `design/index.html` ve `DESIGN.md`'den gelir; stiller `src/design.css`'te (tasarımın panel bölümlerinden kopya), sayfa düzeni `src/app.css`'te.

## Ne var (ilk dilim)

| Ekran | Ne yapar |
|---|---|
| Giriş | E-posta ve şifre, Google. Öğrenci ve cihaz hesabı "panel yetkisi yok" görür. |
| Bugün | Bugünkü dersler, açık dersin canlı yoklaması (sayaç, Burda / Yolda / Henüz yok, canlı akış, henüz görünmeyenler), *Listede yok* kaydında **Derse ekle**. |
| Oturum (yoklama listesi) | Bütün liste ve durum süzgeci, elle düzeltme (durum, gerekçe, not; `edits` izi), Derse ekle, CSV. Öğretmen bitişten sonra `editWindowDays` gün düzeltir. |
| Dersler | Ders listesi; ayrıntıda öğrenci, ortalama devam, oturumlar ve öğrenci listesi. |

Sorgular rolle süzülür (`src/data.js`): kurum yöneticisi her şeyi, öğretmen `instructorUids`'inde olduğu dersleri, bölüm yöneticisi bölümlerinin derslerini görür. Kurallar bunu şart koşar.

Henüz yok: Etkinlikler takvimi, ders ve oturum düzenleme, liste ekleme (CSV), Sınıflar, Devam çizelgesi, Cihazlar, Ayarlar, Kurumlar.

## Emulator'de çalıştırma

```bash
cd firebase && firebase emulators:start --project demo-burda
```

Başka bir terminalde deneme verisi (`firebase/functions` içinden):

```bash
export PROJECT=demo-burda FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099
DEVICE_KEY=$(head -c32 /dev/urandom | base64) NOW_EVENT=1 node scripts/seed-dpu.mjs
node scripts/seed-panel.mjs
```

```bash
cd panel && npm install && npm run dev
```

`http://localhost:5173`, giriş `ogretmen@burda.test` / `burda-test-1234` (alanlar dolu gelir). Bütün adlar ve numaralar sentetiktir.

## Gerçek proje

`npm run dev:prod` ve `npm run build` gerçek projeye bağlanır. Firebase'de bir web uygulaması gerekir; yapılandırmasını `panel/.env.production.local` dosyasına yazın (git'e girmez):

```
VITE_FIREBASE_CONFIG={"apiKey":"…","authDomain":"burda-yoklama.firebaseapp.com","projectId":"burda-yoklama","appId":"…"}
```

Panele girecek hesabın `institutions/{inst}/members/{uid}` belgesi (`roles`) olmalı; `setClaimsMember` claim'leri yazar.

Yayın: Firebase Hosting, `https://burda-yoklama.web.app` (web uygulaması "burda panel"). `panel/` içinden:

```bash
firebase deploy --only hosting
```

`predeploy` önce `npm run build` çalıştırır. Hosting ayarı `panel/firebase.json`'da; Firestore ve fonksiyonlar `firebase/`'den ayrı yayınlanır.
