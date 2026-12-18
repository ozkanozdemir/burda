// burda prototip kutusu: ESP32-S3-DevKitC-1 (N16R8) + TP4056 USB-C şarj modülü + MT3608 yükseltici + 1000 mAh LiPo.
// Ayrıntı: README.md ("Kutu").
//
// İki parça: gövde ve kapak.  openscad -D 'parca="govde"' -o devkitc-s3-govde.stl kutu-devkitc-s3.scad
//                             openscad -D 'parca="kapak"' -o devkitc-s3-kapak.stl kutu-devkitc-s3.scad
// Kontrol (basılmaz, parçaların kutu modelleriyle):  -D 'parca="kontrol"'
// Çakışma denetimi: -D 'parca="cakisma"' boş çıkmalı.
//
// Ölçüler milimetre. Kart: Espressif'in DevKitC-1 çizimi (62,74 × 25,4). Modüller: satıcı ölçüleri.
// Işık yerleri ve USB-C'lerin yeri fotoğraftan, yaklaşık.
//
// Yerleşim (üstten, USB ucu solda):
//   alt sıra: ESP32 kartı, pinleri aşağıda. Pin plastiği iki rayın üstüne oturur, pinler rayların kanalına girer.
//             TP4056 kartın altında, iki rayın arasında. USB-C'si ESP32'nin USB'lerinin altında.
//   üst sıra: pil tabanda; MT3608 köpük bantla pilin üstünde; açma/kapama anahtarı ön duvarda.
//   anten ucunun yanı boş: pil ve modüller antene yaklaşmaz.

parca = "hepsi";  // "govde" | "kapak" | "kontrol" | "cakisma" | "hepsi"

/* [İnce ayar: parçaları kumpasla ölçüp düzeltin] */
kart = [62.74, 25.4];   // DevKitC-1 PCB boy, en; kopya kartlarda ±1 mm olabilir
modul_tasma = 6.3;      // modülün anten ucu PCB'den bu kadar taşar
pin_plastik = 2.5;      // PCB'nin altındaki pin başlığı plastiği (plastik üstteyse 0)
pin_boy = 6.1;          // plastiğin altında kalan pin boyu
tp = [28.0, 17.3];      // TP4056 USB-C modülü (koruma devreli)
mt = [30.0, 17.2];      // MT3608 (micro USB'li) yükseltici
mt_h = 12.0;            // MT3608'in PCB altından trimpot tepesine yüksekliği
pil = [52, 34, 5.6];    // LiPo boy, en, kalınlık (1000 mAh, 523450 varsayımı)
kopuk = 1.0;            // MT3608 ile pil arasındaki köpük bant
tolerans = 0.2;

/* [Gövde] */
duvar = 2.0;
on_duvar = 2.4;   // USB'lerin ve anahtarın olduğu ön duvar
cep = 1.6;        // ön duvarda, dışta fiş kalıbı cebi: USB-C fişi tam girsin
taban = 1.6;
kapak_t = 1.8;
kose_r = 3;
vida_r = 2.3;

$fn = 40;

// İç koordinat: x ön duvarın iç yüzünden anten ucuna, y ESP32 tarafındaki uzun duvardan, z taban üstünden.
kx = 0.2;                         // PCB'nin USB kenarı, ön duvara dayanır
ky = 0.3;                         // PCB'nin J3 kenarı
ray_ust = 7.0;                    // rayların üstü: pin plastiği buraya oturur
kart_alt = ray_ust + pin_plastik; // PCB alt yüzü
kart_ust = kart_alt + 1.6;
kart_cy = ky + kart[1] / 2;
sira = [1.27, kart[1] - 1.27];    // pin sıraları (PCB y): J3, J1
kanal = 1.5;                      // rayın pin kanalı
ray_d = 1.2;                      // ray duvarı
modul = [25.5, 18.0, 3.2];        // ESP32-S3-WROOM-1
modul_uc = kx + kart[0] + modul_tasma;
usb_z = kart_ust + 1.6;           // ESP32 USB-C'lerinin ortası
usb_y = [ky + 7.4, ky + 17.9];    // iki USB-C; pencere ikisini birden kapsar
led = [[kx + 21.8, ky + 16.5], [kx + 24.4, ky + 9.1]];   // RGB ve güç ışığı

tp_z = 1.0;                       // TP4056 PCB alt yüzü (ortadaki kaburganın üstü)
tp_usb_z = tp_z + 1.6 + 1.6;

pil_x0 = 2 * vida_r + 0.5;        // pil bölmesi, ön köşedeki iki direğin arkasında
pil_y0 = 27.0;
bolme = [pil[0] + 1, pil[1] + 1];
ust_cy = pil_y0 + bolme[1] / 2;   // üst sıranın ortası
mt_x0 = pil_x0 + 5;               // MT3608, anahtarın bacaklarından uzakta
sw = [3.6, 8.6, 3.6];             // SS12D00 anahtar gövdesi (x derinlik, y boy, z yükseklik)
sw_z = 12.0;

ic = [modul_uc + 1.5 + 2 * vida_r, pil_y0 + bolme[1] + 0.3];
ic_h = max(pil[2] + kopuk + mt_h + 0.5, usb_z + 5.5);   // duvar üstü = kapak altı
dis = [ic[0] + on_duvar + duvar, ic[1] + 2 * duvar];

// Kapak vidaları M2 × 8 (kendinden kılavuzlu): anten ucunun iki köşesi, ön duvarda üst sıranın iki yanı.
vidalar = [[ic[0] - vida_r, vida_r], [ic[0] - vida_r, ic[1] - vida_r], [vida_r, ic[1] - vida_r], [vida_r, pil_y0 + vida_r - 0.3]];

// J1 rayındaki boşluklar: USB ucunda 5V/GND kabloları, TP4056'nın arka ucunda pil ve çıkış kabloları.
j1_bosluk = [[-1, 11.5], [21.0, 30.5]];

module yuvarlak_kutu(s, h, r) {
  translate([r, r, 0]) linear_extrude(h) offset(r) square([s[0] - 2 * r, s[1] - 2 * r]);
}

module ic_koord() { translate([on_duvar, duvar, taban]) children(); }
module ic_xy() { translate([on_duvar, duvar, 0]) children(); }   // kapakta: z = 0 kapağın alt yüzü

// x0..x1 boyunca, yz düzleminde köşeleri yuvarlak dikdörtgen (duvar delikleri ve cepleri).
module yz_kutu(y0, y1, z0, z1, r, x0, x1) {
  hull() for (y = [y0 + r, y1 - r], z = [z0 + r, z1 - r]) translate([x0, y, z]) rotate([0, 90, 0]) cylinder(r = r, h = x1 - x0);
}

// Pin sırası boyunca iki duvar; pinler aradaki kanala girer, plastik duvarların üstüne oturur.
module ray(r, x0, x1) {
  y = ky + r;
  translate([x0, y - kanal / 2 - ray_d, -0.01]) cube([x1 - x0, ray_d, ray_ust + 0.01]);
  translate([x0, y + kanal / 2, -0.01]) cube([x1 - x0, ray_d, ray_ust + 0.01]);
}

module rayler() {
  x1 = kx + kart[0] + 0.3;
  ray(sira[0], 1.0, x1);
  // J1: boşluklar dışındaki parçalar.
  ray(sira[1], j1_bosluk[0][1], j1_bosluk[1][0]);
  ray(sira[1], j1_bosluk[1][1], x1);
  // Anten ucunda dayanak dişleri: USB fişi takılırken kart geri kaçmaz. Modülün iki yanında kalır.
  for (r = sira) translate([x1, ky + r - kanal / 2 - ray_d, -0.01]) cube([1.5, kanal + 2 * ray_d, kart_ust + 1.0]);
}

module anahtar_cerceve() {
  d = 2.8;                         // çerçevenin duvardan derinliği; gövdenin arkası ve bacaklar dışarıda
  a = [sw[1] + 0.4, sw[2] + 0.4];  // iç açıklık
  y0 = ust_cy - a[0] / 2 - 1.2;
  z0 = sw_z - a[1] / 2 - 1.2;
  translate([-0.01, y0, z0]) difference() {
    cube([d, a[0] + 2.4, a[1] + 2.4]);
    translate([-1, 1.2, 1.2]) cube([d + 2, a[0], a[1]]);
  }
  hull() {  // altına 45° destek, desteksiz basılır
    translate([-0.01, y0, z0 - d]) cube([0.01, a[0] + 2.4, 0.01]);
    translate([-0.01, y0, z0]) cube([d, a[0] + 2.4, 0.01]);
  }
}

module govde() {
  difference() {
    union() {
      difference() {
        yuvarlak_kutu(dis, taban + ic_h, kose_r);
        ic_koord() cube([ic[0], ic[1], ic_h + 1]);
      }
      ic_koord() {
        rayler();
        // TP4056: ortada kaburga (alttaki lehim noktalarına değmez) ve arkada dayanak.
        translate([2, kart_cy - 2.5, -0.01]) cube([tp[0] - 4, 5, tp_z + 0.01]);
        translate([kx + tp[0] + 0.3, kart_cy - 2.5, -0.01]) cube([1.2, 5, tp_z + 1.4]);
        // Pil bölmesinin anten tarafındaki alçak duvar.
        translate([pil_x0 + bolme[0], pil_y0 + 3, -0.01]) cube([1.2, bolme[1] - 6, 3.01]);
        anahtar_cerceve();
        for (v = vidalar) translate([v[0], v[1], -0.01]) cylinder(r = vida_r, h = ic_h + 0.01);
      }
    }
    ic_koord() {
      for (v = vidalar) translate([v[0], v[1], 2]) cylinder(d = 1.7, h = ic_h);

      x0 = -on_duvar - 1;
      xc = -on_duvar + cep;
      // ESP32'nin iki USB-C'si: tek pencere, dışta iki fişe yetecek cep.
      yz_kutu(ky + 1.2, ky + kart[1] - 1.2, usb_z - 2.1, usb_z + 2.1, 1.2, x0, 0.5);
      yz_kutu(ky + 0.3, ky + kart[1] - 0.3, usb_z - 3.8, usb_z + 3.8, 1.5, x0, xc);
      // TP4056 USB-C (şarj): pencere ve cep.
      yz_kutu(kart_cy - 5.0, kart_cy + 5.0, tp_usb_z - 2.1, tp_usb_z + 2.1, 1.0, x0, 0.5);
      yz_kutu(kart_cy - 6.6, kart_cy + 6.6, tp_usb_z - 3.7, tp_usb_z + 3.7, 1.5, x0, xc);
      // Anahtar: kol yarığı ve dışta sığ cep (kazara itilmesin, tırnakla itilsin).
      yz_kutu(ust_cy - 2.5, ust_cy + 2.5, sw_z - 1.1, sw_z + 1.1, 0.5, x0, 0.5);
      yz_kutu(ust_cy - 5.5, ust_cy + 5.5, sw_z - 3.0, sw_z + 3.0, 1.5, x0, -on_duvar + 1.2);
    }
  }
}

module kapak() {
  dudak = 2.0;
  parmak = ic_h - (kart_ust + modul[2]) - 0.3;   // modülün sacına basan çıkıntı
  difference() {
    union() {
      yuvarlak_kutu(dis, kapak_t, kose_r);
      ic_xy() {
        difference() {
          translate([tolerans, tolerans, -dudak]) cube([ic[0] - 2 * tolerans, ic[1] - 2 * tolerans, dudak]);
          translate([tolerans + 1.2, tolerans + 1.2, -dudak - 1]) cube([ic[0] - 2 * tolerans - 2.4, ic[1] - 2 * tolerans - 2.4, dudak + 2]);
          for (v = vidalar) translate([v[0], v[1], -dudak - 1]) cylinder(r = vida_r + 0.5, h = dudak + 1);
        }
        translate([modul_uc - modul[0] + 9, kart_cy, -parmak]) cylinder(d = 5, h = parmak + 0.01);
      }
    }
    ic_xy() {
      for (v = vidalar) translate([v[0], v[1], -5]) {
        cylinder(d = 2.3, h = 10);
        translate([0, 0, 5 + kapak_t - 1.2]) cylinder(d1 = 2.3, d2 = 4.4, h = 1.21);
      }
      // Kartın RGB ve güç ışığı için iki delik, üstte pah.
      for (l = led) translate([l[0], l[1], -1]) {
        cylinder(d = 3.5, h = kapak_t + 2);
        translate([0, 0, 1 + kapak_t - 0.8]) cylinder(d1 = 3.5, d2 = 5.1, h = 0.81);
      }
    }
    // Üstte ad (0,6 mm oyma).
    translate([on_duvar + ic[0] / 2, duvar + ust_cy, kapak_t - 0.6]) linear_extrude(1)
      text("burda!", size = 10, font = "Liberation Sans:style=Bold", halign = "center", valign = "center");
  }
}

// Parçaların kutu modelleri (kontrol için, basılmaz). e > 0: her kutu e kadar küçülür (değen yüzler çakışma sayılmasın).
module k(p, s, e) { translate(p + [e, e, e]) cube(s - [2 * e, 2 * e, 2 * e]); }

module parcalar(e = 0) {
  ic_koord() {
    // ESP32-S3-DevKitC-1
    color("darkgreen") k([kx, ky, kart_alt], [kart[0], kart[1], 1.6], e);
    color("silver") k([modul_uc - modul[0], kart_cy - modul[1] / 2, kart_ust], modul, e);
    color("silver") for (y = usb_y) k([kx - 0.6, y - 4.47, kart_ust], [7.35, 8.94, 3.26], e);
    color("gold") for (r = sira) {
      bas = (kart[0] - 55.88) / 2;
      k([kx + bas, ky + r - 1.27, kart_alt - pin_plastik], [55.88, 2.54, pin_plastik], e);
      k([kx + bas + 0.95, ky + r - 0.32, kart_alt - pin_plastik - pin_boy], [55.88 - 1.9, 0.64, pin_boy], e);
    }
    // TP4056
    color("navy") k([kx, kart_cy - tp[1] / 2, tp_z], [tp[0], tp[1], 1.6], e);
    color("silver") k([kx - 0.6, kart_cy - 4.47, tp_z + 1.6], [7.35, 8.94, 3.26], e);
    color("black") k([kx + 9, kart_cy - 7, tp_z + 1.6], [tp[0] - 11, 14, 1.8], e);
    // Pil, köpük, MT3608 (PCB, bobin, trimpot)
    color("lightsteelblue") k([pil_x0 + 0.5, pil_y0 + 0.5, 0], pil, e);
    color("white") k([mt_x0, ust_cy - mt[1] / 2, pil[2]], [mt[0], mt[1], kopuk], e);
    color("royalblue") {
      z = pil[2] + kopuk;
      k([mt_x0, ust_cy - mt[1] / 2, z], [mt[0], mt[1], 1.6], e);
      k([mt_x0 + 12, ust_cy - 3.5, z + 1.6], [7, 7, 4.5], e);
      k([mt_x0 + mt[0] - 10.6, ust_cy - mt[1] / 2 + 0.5, z + 1.6], [9.6, 4.9, mt_h - 1.6], e);
    }
    // Anahtar (gövde ve kol) ve DS3231
    color("dimgray") k([0, ust_cy - sw[1] / 2, sw_z - sw[2] / 2], sw, e);
    color("dimgray") k([-on_duvar - 0.6, ust_cy - 0.75, sw_z - 0.75], [on_duvar + 0.6, 1.5, 1.5], e);
    color("orange") k([mt_x0 + mt[0] + 2, ust_cy - 6.5, pil[2] + kopuk], [14.5, 13, 6], e);
  }
}

module kapak_yerinde() { translate([0, 0, taban + ic_h]) kapak(); }

if (parca == "govde") govde();
else if (parca == "kapak") translate([0, 0, kapak_t]) rotate([180, 0, 0]) translate([0, -dis[1], 0]) kapak();
else if (parca == "kontrol") { govde(); parcalar(); }
else if (parca == "cakisma") {
  intersection() { govde(); parcalar(0.05); }
  intersection() { kapak_yerinde(); parcalar(0.05); }
}
else if (parca == "hepsi") { govde(); translate([0, 0, ic_h + taban + 12]) kapak(); }

echo(str("Dış ölçü: ", dis[0], " × ", dis[1], " × ", taban + ic_h + kapak_t, " mm"));
