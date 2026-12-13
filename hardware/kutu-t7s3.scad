// burda cihaz kutusu: LILYGO T7-S3 + 2500 mAh LiPo (104050) + DS3231. Ayrıntı: README.md
//
// İki parça: gövde ve kapak. Basmak için:  openscad -D 'parca="govde"' -o t7s3-govde.stl kutu-t7s3.scad
//                                          openscad -D 'parca="kapak"' -o t7s3-kapak.stl kutu-t7s3.scad
// Ölçüler milimetre. Kart ölçüleri LILYGO'nun T7S3-V1.1.dxf çiziminden; ilk baskıdan sonra kartı oturtup
// "ince ayar" bölümündeki değerlerle düzeltin.
//
// Yerleşim (üstten, ön duvar aşağıda):
//   sol: kart, USB-C ve güç düğmesi ön duvarda, anten arkada; kartın altında DS3231
//   sağ: pil (anten tarafına değil, kartın yanına: metal pil anteni zayıflatır)
//   reset: sol duvarda iğne deliği, ataşla basılır

parca = "hepsi";  // "govde" | "kapak" | "hepsi" (önizleme)

/* [İnce ayar] */
kart_kalinlik = 1.2;
kart_alt_bosluk = 9.0;   // tabandan kartın altına: DS3231 (≤ 8 mm) ve pil fişi buraya sığar
kart_ust_bosluk = 4.2;   // kartın üstünden kapağa: USB-C ve modül ~3,2 mm
pil = [40.5, 50.5, 10.5];  // 104050 hücre + pay (x, y, z)
tolerans = 0.2;           // kapak dudağı ile duvar arası

/* [Gövde] */
duvar = 1.8;
taban = 1.6;
kapak_t = 1.8;
kose_r = 3;

$fn = 48;

// Kart (T7-S3): 31,2 × 39,0. Koordinatlar kartın sol ön köşesine göre (DXF'te x -31,2..0, y 0..39).
kart = [31.2, 39.0];
kart_xy = [0.4, 0.3];                  // kutunun iç sol ön köşesinden
delik = [[2.5, 36.5], [28.5, 36.5]];   // Ø2 montaj delikleri (anten ucundaki kulaklar)
usb_x = 19.3;                          // USB-C ortası, kartın sol kenarından
dugme_x = 10.0;                        // güç düğmesi kolu (sol KAPALI, sağ AÇIK)
reset_y = 3.65;                        // yandan basılan reset düğmesi, kart çentiğinde (x 0..2,4 boş)
reset_cent = 2.4;
led = [22.25, 8.1];                    // yeşil durum ışığı (IO17) ve yanındaki kırmızı güç ışığı
on_dayanak = [19.2, 3.2];              // kartın altında boş nokta: ön destek

ara = 6.0;  // kart ile pil arası (kablo ve vida)
ic = [kart_xy[0] + kart[0] + ara + pil[0] + 0.5 + 5.4, pil[1] + 0.5];
ic_h = kart_alt_bosluk + kart_kalinlik + kart_ust_bosluk;
dis = [ic[0] + 2 * duvar, ic[1] + 2 * duvar];
pil_x = kart_xy[0] + kart[0] + ara;

kart_z = taban + kart_alt_bosluk;          // kartın alt yüzü
kart_ust = kart_z + kart_kalinlik;
usb_z = kart_ust + 1.6;                    // USB-C ortası (3,2 mm yüksek)
dugme_z = kart_ust + 1.0;
reset_z = kart_ust + 1.0;

// Ön duvardaki cep (iç koordinat x, mutlak z): USB-C fişinin kalıbı ~12 × 6,5 mm.
cep_x0 = kart_xy[0] + 5.0;
cep_x1 = kart_xy[0] + usb_x + 7.0;
cep_z0 = usb_z - 3.6;
cep_ust = usb_z + 3.6;  // gövdenin üstünü aşar; kapağın ön kenarında oyuk

// Kapak vidaları: M2 × 10 (kendinden kılavuzlu); gövdede Ø1,7 pilot.
vida = [[3.0, ic[1] - 3.0], [kart_xy[0] + kart[0] + ara / 2, 3.0], [ic[0] - 2.8, 3.0], [ic[0] - 2.8, ic[1] - 3.0]];
vida_r = 2.6;

module yuvarlak_kutu(s, h, r) {
  translate([r, r, 0]) linear_extrude(h) offset(r) square([s[0] - 2 * r, s[1] - 2 * r]);
}

// İç koordinat (0,0,0) = iç sol ön köşe, taban üstü değil kutunun dibi.
module ic_koord() { translate([duvar, duvar, 0]) children(); }

module govde() {
  difference() {
    union() {
      difference() {
        yuvarlak_kutu(dis, taban + ic_h, kose_r);
        ic_koord() translate([0, 0, taban]) cube([ic[0], ic[1], ic_h + 1]);
      }
      ic_koord() {
        // Kart: arkada iki vida direği (M2 × 6), önde destek.
        for (d = delik) translate([kart_xy[0] + d[0], kart_xy[1] + d[1], 0]) cylinder(d = 5, h = kart_z);
        translate([kart_xy[0] + on_dayanak[0], kart_xy[1] + on_dayanak[1], 0]) cylinder(d = 3, h = kart_z);
        // Kapak vida direkleri.
        for (v = vida) translate([v[0], v[1], 0]) cylinder(r = vida_r, h = taban + ic_h);
        // Kart ile pil arasında perde; pil kablosu ön tarafındaki oluktan kartın altına geçer.
        difference() {
          translate([pil_x - 1.0, 0, 0]) cube([1.0, ic[1], taban + 7]);
          translate([pil_x - 2, 6, taban]) cube([3, 8, 10]);
        }
        // Reset iğnesi için kılavuz boru: duvardan kart çentiğine.
        translate([0, kart_xy[1] + reset_y, reset_z]) rotate([0, 90, 0]) cylinder(d = 3.0, h = kart_xy[0] + reset_cent - 0.4);
      }
    }
    ic_koord() {
      // Vida delikleri.
      for (d = delik) translate([kart_xy[0] + d[0], kart_xy[1] + d[1], taban]) cylinder(d = 1.7, h = 20);
      for (v = vida) translate([v[0], v[1], taban + 1]) cylinder(d = 1.7, h = 30);

      // Ön duvar: USB-C ve güç düğmesi. Dışta 1 mm'lik cep (fişin kalıbından büyük, duvarın üstüne kadar): kablo
      // fişi tam girer, düğme koluna tırnak yetişir. Kapakta da aynı cep var.
      translate([cep_x0, -duvar - 1, cep_z0]) cube([cep_x1 - cep_x0, 1.0 + 1, 20]);
      translate([kart_xy[0] + usb_x, 0, usb_z]) rotate([90, 0, 0])
        linear_extrude(duvar + 2) offset(1.2) square([9.8 - 2.4, 4.0 - 2.4], center = true);
      translate([kart_xy[0] + dugme_x, 0, dugme_z]) rotate([90, 0, 0])
        linear_extrude(duvar + 2) offset(0.6) square([6.0 - 1.2, 2.4 - 1.2], center = true);

      // Sol duvar: reset iğne deliği (Ø1,4) ve borunun içi.
      translate([-duvar - 1, kart_xy[1] + reset_y, reset_z]) rotate([0, 90, 0]) cylinder(d = 1.4, h = duvar + kart_xy[0] + reset_cent + 2);
      // Dışta havşa: ataş deliği bulsun.
      translate([-duvar - 0.01, kart_xy[1] + reset_y, reset_z]) rotate([0, 90, 0]) cylinder(d1 = 3.0, d2 = 1.4, h = 0.8);
    }
    // Ön duvarda, düğmenin altında: kol solda kapalı, sağda açık.
    yazi_on("KAPA", kart_xy[0] + dugme_x - 4, cep_z0 - 3.4);
    yazi_on("AÇ", kart_xy[0] + dugme_x + 4, cep_z0 - 3.4);
  }
}

module yazi_on(s, x, z) {
  translate([duvar + x, 0.4, z]) rotate([90, 0, 0])
    linear_extrude(1) text(s, size = 2.4, font = "Liberation Sans:style=Bold", halign = "center");
}

module kapak() {
  dudak = 2.0;
  difference() {
    union() {
      yuvarlak_kutu(dis, kapak_t, kose_r);
      // Dudak: duvarın içine oturur; USB-C/düğme ve reset borusunun üstünde açık, vida direklerinde oyuk.
      difference() {
        ic_koord() translate([tolerans, tolerans, -dudak]) cube([ic[0] - 2 * tolerans, ic[1] - 2 * tolerans, dudak]);
        ic_koord() translate([tolerans + 1.2, tolerans + 1.2, -dudak - 1]) cube([ic[0] - 2 * tolerans - 2.4, ic[1] - 2 * tolerans - 2.4, dudak + 2]);
        ic_koord() translate([kart_xy[0] + 2, -1, -dudak - 1]) cube([kart[0], 4, dudak + 1]);
        ic_koord() translate([-1, -1, -dudak - 1]) cube([4, 12, dudak + 1]);
        ic_koord() for (v = vida) translate([v[0], v[1], -dudak - 1]) cylinder(r = vida_r + 0.4, h = dudak + 1);
      }
      ic_koord() {
        // USB-C'nin üstüne basan çıkıntı: kartın önü fiş takılırken kalkmasın.
        translate([kart_xy[0] + usb_x - 4, kart_xy[1] + 1, -(kart_ust_bosluk - 3.3)]) cube([8, 5, kart_ust_bosluk - 3.3]);
        // Pilin üstüne basan iki kaburga.
        for (y = [pil[1] * 0.3, pil[1] * 0.7])
          translate([pil_x + 4, y, -(ic_h - pil[2])]) cube([pil[0] - 8, 1.6, ic_h - pil[2]]);
      }
    }
    // Vida delikleri (havşalı).
    ic_koord() for (v = vida) translate([v[0], v[1], -5]) {
      cylinder(d = 2.3, h = 10);
      translate([0, 0, 5 + kapak_t - 1.2]) cylinder(d1 = 2.3, d2 = 4.4, h = 1.21);
    }
    // USB-C fişi için ön kenarda oyuk (gövdedeki cebin devamı).
    ic_koord() translate([cep_x0, -duvar - 1, -1]) cube([cep_x1 - cep_x0, 1.0 + 1, 1 + cep_ust - (taban + ic_h)]);
    // Işık penceresi: yeşil durum ve kırmızı güç ışığı.
    ic_koord() translate([kart_xy[0] + led[0] - 1.2, kart_xy[1] + led[1] - 3, -1]) cube([2.4, 6, kapak_t + 2]);
    // Üst yüzde ad.
    translate([duvar + pil_x + pil[0] / 2, dis[1] / 2, kapak_t - 0.6])
      linear_extrude(1) text("burda", size = 9, font = "Liberation Sans:style=Bold", halign = "center", valign = "center");
  }
}

// Kontrol için parçaların yaklaşık hâli (basılmaz): kart (çentik ve anten oyuğuyla), USB-C, güç düğmesi ve kolu,
// reset düğmesi, ESP32 modülü, pil.
module yerlesim() {
  ic_koord() {
    translate([kart_xy[0], kart_xy[1], kart_z]) {
      color("darkgreen") linear_extrude(kart_kalinlik) polygon([
        [2.4, 0], [kart[0] - 0.4, 0], [kart[0], 0.4], [kart[0], 37.2], [kart[0] - 1.8, 39], [kart[0] - 5.3, 39],
        [kart[0] - 5.3, 33.4], [5.1, 33.4], [5.1, 39], [1.8, 39], [0, 37.2], [0, 7], [1.2, 7], [2.4, 5.7]]);
      translate([0, 0, kart_kalinlik]) {
        color("silver") translate([usb_x - 4.5, 0, 0]) cube([9.0, 7.0, 3.2]);                 // USB-C
        color("black") translate([dugme_x - 3.5, 0.6, 0]) cube([7.0, 3.5, 1.6]);               // düğme gövdesi
        color("white") translate([dugme_x + 0.5, -1.0, 0.4]) cube([1.5, 1.6, 1.2]);            // kol (açık konumda)
        color("silver") translate([reset_cent, reset_y - 1.7, 0]) cube([3.0, 3.4, 2.0]);        // reset
        color("lightgray") translate([kart[0] / 2 - 9, 7.5, 0]) cube([18, 25.5, 3.1]);         // modül
        color("lime") translate([led[0] - 0.8, led[1] - 0.5, 0]) cube([1.6, 1.0, 0.6]);         // ışık
      }
    }
    color("royalblue", 0.8) translate([pil_x + 0.25, 0.25, taban]) cube([pil[0] - 0.5, pil[1] - 0.5, pil[2] - 0.5]);
    color("orange") translate([kart_xy[0] + 3, kart_xy[1] + 14, taban]) cube([25.4, 17.8, 6]);  // DS3231 (Adafruit)
  }
}

if (parca == "govde") govde();
else if (parca == "kontrol") { govde(); yerlesim(); }
else if (parca == "kapak") translate([0, 0, kapak_t]) rotate([180, 0, 0]) translate([0, -dis[1], 0]) kapak();
else {
  govde();
  translate([0, 0, taban + ic_h + 6]) kapak();
}

echo(str("Dış ölçü: ", dis[0], " × ", dis[1], " × ", taban + ic_h + kapak_t, " mm"));
