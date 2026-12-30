# burda panel

Vue 3 + Vite + Firebase JS SDK (PROJE.md §3.5, Faz 3). Görünüm ve sözler `DESIGN.md`'den gelir.

## Ne var

| Ekran | Ne yapar |
|---|---|
| Giriş | E-posta ve şifre, Google. Öğrenci ve cihaz hesabı panele giremez. |
| Bugün | Bugünkü dersler, açık dersin canlı yoklaması, Senden beklenen (istekler, *Derse ekle*), kaydı olmayanlar, son gelenler. |
| Yoklama listesi | Arama, durum süzgeci, elle düzeltme (durum, gerekçe, not; `edits` izi), CSV. Öğretmen bitişten sonra `editWindowDays` gün düzeltir. |
| Etkinlikler | Haftalık takvim ve liste; telafi ekleme, tek oturumu taşıma ve iptal (`editEvent`). |
| Dersler | Ortalama devam, oturumlar, öğrenciler; ders ekleme ve düzenleme; öğrenci listesi yapıştırma ya da CSV. |
| Cihazlar | Cihazların son bilinen hâli, USB ile kurulum (Web Serial: Chrome, Edge), anahtar yenileme, devre dışı bırakma. Kurum yöneticisi. |
| Ayarlar | Yoklama kuralları, kullanıcılar ve roller, bölümler, dönemler ve tatiller, sınıflar, cihaz ağı. Kurum yöneticisi. |

Henüz yok: danışmanın öğrenci sayfası, Devam çizelgesi, Kurumlar (admin), OBS bağlantısı.

## Kod

| Dosya | İçinde |
|---|---|
| `src/data.js` | Firestore sorguları ve yazımları. Sorgular rolle süzülür, kurallar bunu şart koşar. |
| `src/attendance.js` | Yoklamanın kuralları ve sözleri; uygulamadaki `lib/staff/data.dart` ile aynı. Biri değişince öteki de değişir. |
| `src/roster.js` | Yapıştırılan listenin çözümlenmesi ve fark hesabı. |
| `src/requests.js` | İstek kapatma ve geri alma, derse ekleme, düzeltme süresi. |
| `src/ui.js` | Saat, bağlantı, kısa bildirim (`toast`), onay (`ask`). `alert` ve `confirm` kullanılmaz. |
| `src/design.css` | Değişkenler, kabuk ve ortak bileşenler. Ekrana özel stil o ekranın `<style scoped>` bölümündedir. |

Testler: `npm test` (Node'un kendi test koşucusu, ek paket yok).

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

`http://localhost:5173`, giriş `ogretmen@burda.test` / `123456` (alanlar dolu gelir). Bütün adlar ve numaralar sentetiktir.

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

`predeploy` önce `npm run build` çalıştırır. Hosting ayarı `panel/firebase.json`'da: yalnız yazı tipleri uzun süre önbellekte kalır, JS ve CSS her açılışta sunucuya sorulur (eski sürüme dönülünce bozuk parça kalmasın); Firestore ve fonksiyonlar `firebase/`'den ayrı yayınlanır.
