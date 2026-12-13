// burda cihaz kutusu: LILYGO T-Display-S3 + 1800 mAh LiPo (103450) + DS3231 (Raspberry Pi mini). Ayrıntı: README.md
//
// İki parça: gövde ve kapak.  openscad -D 'parca="govde"' -o tdisplay-s3-govde.stl kutu-tdisplay-s3.scad
//                             openscad -D 'parca="kapak"' -o tdisplay-s3-kapak.stl kutu-tdisplay-s3.scad
// Kontrol (basılmaz, kartın gerçek modeliyle):  -D 'parca="kontrol"'
//
// Ölçüler milimetre. Kart ölçüleri LILYGO'nun 3B modelinden (ref/t-display-s3.stl, MIT lisanslı, LILYGO deposu):
// ekran penceresi ve düğmeler LILYGO'nun kendi ön kapağından (dimensions/LilyGo-Shell), montaj delikleri modelden.
//
// Yerleşim (üstten, USB ucu solda):
//   pil tabanda, kartın altında; anten ucunun altında pil yok (metal pil anteni zayıflatır)
//   kart üstte, ekran yukarı bakar; iki düğme USB'nin iki yanında, kapaktaki esnek dillerle basılır
//   DS3231 kartın yanında, pilin üstünde (köpük bantla)
//   reset: kartın yan kenarındaki düğme, yan duvardaki iğne deliğinden ataşla

parca = "hepsi";  // "govde" | "kapak" | "kontrol" | "hepsi"

/* [İnce ayar] */
pil = [50.5, 34.5, 10.6];   // 103450 hücre + pay (x boy, y en, z kalınlık)
alt_ara = 4.0;              // pilin üstünden kartın arka yüzüne (arka yüzdeki soketler 3,5 mm)
tolerans = 0.2;

/* [Gövde] */
duvar = 1.8;
on_duvar = 4.0;    // USB ucundaki duvar: içte pil fişine cep, dışta USB-C fişinin kalıbına cep
taban = 1.6;
kapak_t = 1.8;
kose_r = 3;

$fn = 40;

// Kart koordinatından (LILYGO modeli: x en, y boy, z+ arka yüz) kutu koordinatına:
//   kutu_x = kart_x0 + y,  kutu_y = kart_cy + x,  kutu_z = kart_arka - z
kart_x0 = 1.5;     // PCB'nin USB kenarı; USB-C 1,2 mm taşar
kart_cy = 27.0;
kart_arka = taban + pil[2] + alt_ara;          // PCB arka yüzü
ekran_ust = kart_arka + 6.38;                  // ekran camı
ic = [kart_x0 + 60.78 + 0.5, 43.0];
ic_h = ekran_ust + 0.2;                        // duvar üstü = kapak altı
dis = [ic[0] + on_duvar + duvar, ic[1] + 2 * duvar];

function k(x, y) = [kart_x0 + y, kart_cy + x];  // kart (x, y) → kutu (x, y)

pencere = [[-11.45, 11.98], [11.45, 54.91]];   // ekranın görünen alanı (LILYGO kapağı)
dugmeler = [[-9.0, 2.0], [9.0, 2.0]];          // ön yüzdeki iki düğme (GPIO0 ve GPIO14; ikisi de açar/kapatır)
dugme_ust = kart_arka + 3.0;
delikler = [[-10.46, 58.29], [10.46, 58.29]];  // montaj delikleri (anten ucu)
usb = [-0.2, kart_arka + 2.8];                 // USB-C ortası (kart x, kutu z)
pil_soketi = [-3.6, 3.5];                      // arka yüzdeki pil soketi (kart x aralığı), USB kenarında
reset = [10.6, kart_arka - 1.0];               // yan düğme (kart y, kutu z), kartın +x kenarında

// Kapak vidaları M2 × 8 (kendinden kılavuzlu). [x, y, tür]: 0 tam direk, 1 duvara gömülü, 2 pilin üstünde asılı.
vidalar = [[6.0, ic[1], 1], [45.0, ic[1], 1], [57.0, 5.0, 0], [45.0, 0, 2]];
vida_r = 2.3;

module yuvarlak_kutu(s, h, r) {
  translate([r, r, 0]) linear_extrude(h) offset(r) square([s[0] - 2 * r, s[1] - 2 * r]);
}

module ic_koord() { translate([on_duvar, duvar, 0]) children(); }

module vida_direk(v) {
  if (v[2] == 0) translate([v[0], v[1], 0]) cylinder(r = vida_r + 0.3, h = ic_h);
  else if (v[2] == 1) translate([v[0], v[1], 0]) cylinder(r = vida_r, h = ic_h);
  else {
    // Pilin üstünde asılı yarım direk; altı 45° koni, desteksiz basılır.
    z0 = taban + pil[2] + 0.4;
    translate([v[0], v[1], z0 + vida_r]) cylinder(r = vida_r, h = ic_h - z0 - vida_r);
    translate([v[0], v[1], z0]) cylinder(r1 = 0.01, r2 = vida_r, h = vida_r);
  }
}

module govde() {
  usb_y = kart_cy + usb[0];
  difference() {
    union() {
      difference() {
        yuvarlak_kutu(dis, ic_h, kose_r);
        ic_koord() translate([0, 0, taban]) cube([ic[0], ic[1], ic_h]);
      }
      ic_koord() {
        // Anten ucunda iki direk: kart M2 × 6 vidayla tutturulur.
        for (d = delikler) translate([k(d[0], d[1])[0], k(d[0], d[1])[1], 0]) cylinder(d = 5, h = kart_arka);
        // USB ucunda kartın altına çıkıntı (soketlerin olmadığı köşe), altı 45°.
        translate([0, kart_cy - 13.0, kart_arka - 2]) cube([kart_x0 + 2.5, 7.5, 2]);
        hull() {  // duvara 45° destek; pilin üstünde kalır
          translate([0, kart_cy - 13.0, taban + pil[2] + 0.2]) cube([0.01, 7.5, 0.01]);
          translate([0, kart_cy - 13.0, kart_arka - 2]) cube([kart_arka - 2 - taban - pil[2] - 0.2, 7.5, 0.01]);
        }
        for (v = vidalar) vida_direk(v);
        // Pil bölmesi: anten ucuna doğru dayanak ve kartın altında yan perde (alçak, kartın soketlerine değmez).
        translate([pil[0] + 0.5, 2, 0]) cube([1.2, pil[1] - 4, taban + 4]);
        translate([2, pil[1] + 0.3, 0]) cube([pil[0] - 4, 1.2, taban + 5]);
        // Reset iğnesi için kılavuz boru: yan duvardan kartın kenarına.
        translate([k(0, reset[0])[0], ic[1], reset[1]]) rotate([90, 0, 0]) cylinder(d = 3.0, h = ic[1] - (kart_cy + 13.34) - 0.3);
      }
    }
    ic_koord() {
      for (d = delikler) translate([k(d[0], d[1])[0], k(d[0], d[1])[1], taban]) cylinder(d = 1.7, h = 30);
      for (v = vidalar) translate([v[0], v[1], taban + 1]) cylinder(d = 1.7, h = 40);

      // USB-C: delik ve dışta fiş kalıbı için 3 mm cep (fişin ucu kartın soketine tam girsin).
      translate([-on_duvar - 1, usb_y, usb[1]]) rotate([0, 90, 0]) linear_extrude(on_duvar + 2)
        offset(1.2) square([4.0 - 2.4, 9.8 - 2.4], center = true);
      translate([-on_duvar - 1, usb_y - 6.5, usb[1] - 3.5]) cube([3.0 + 1, 13, 7]);
      // İçte pil fişi için cep (soket kart kenarına bakıyorsa fiş buraya taşar).
      translate([-3.0, kart_cy + pil_soketi[0] - 1.5, taban + pil[2]]) cube([3.0 + 0.1, pil_soketi[1] - pil_soketi[0] + 3, kart_arka + 0.2 - taban - pil[2]]);

      // Reset iğne deliği (Ø1,4), dışta havşa.
      translate([k(0, reset[0])[0], ic[1] + duvar + 1, reset[1]]) rotate([90, 0, 0]) cylinder(d = 1.4, h = duvar + 5);
      translate([k(0, reset[0])[0], ic[1] + duvar + 0.01, reset[1]]) rotate([90, 0, 0]) cylinder(d1 = 3.0, d2 = 1.4, h = 0.8);
    }
    // Tabanda ad.
    translate([dis[0] / 2, dis[1] / 2, -0.01]) mirror([1, 0, 0]) linear_extrude(0.6)
      text("burda", size = 9, font = "Liberation Sans:style=Bold", halign = "center", valign = "center");
  }
}

module kapak() {
  dudak = 2.0;
  difference() {
    union() {
      yuvarlak_kutu(dis, kapak_t, kose_r);
      // Dudak: yan duvarlarda ve anten ucunda (USB ucunda değil: düğme dilleri orada).
      ic_koord() difference() {
        translate([tolerans, tolerans, -dudak]) cube([ic[0] - 2 * tolerans, ic[1] - 2 * tolerans, dudak]);
        translate([tolerans + 1.2, tolerans + 1.2, -dudak - 1]) cube([ic[0] - 2 * tolerans - 2.4, ic[1] - 2 * tolerans - 2.4, dudak + 2]);
        translate([-1, -1, -dudak - 1]) cube([12, ic[1] + 2, dudak + 1]);
        for (v = vidalar) translate([v[0], v[1], -dudak - 1]) cylinder(r = vida_r + 0.5, h = dudak + 1);
      }
      // Düğme dillerinin altındaki iticiler.
      ic_koord() for (d = dugmeler) translate([k(d[0], d[1])[0], k(d[0], d[1])[1], -(ic_h - dugme_ust - 0.3)])
        cylinder(d = 2.6, h = ic_h - dugme_ust - 0.3 + 0.01);
    }
    ic_koord() {
      // Ekran penceresi, üstte 45° pah.
      p0 = k(pencere[0][0], pencere[0][1]);
      p1 = k(pencere[1][0], pencere[1][1]);
      hull() {
        translate([p0[0], p0[1], -1]) cube([p1[0] - p0[0], p1[1] - p0[1], 1.01]);
        translate([p0[0] - kapak_t / 2, p0[1] - kapak_t / 2, kapak_t]) cube([p1[0] - p0[0] + kapak_t, p1[1] - p0[1] + kapak_t, 0.01]);
      }
      // Düğme dilleri: U biçimli yarık, menteşe ekran tarafında.
      for (d = dugmeler) {
        c = k(d[0], d[1]);
        translate([0, 0, -1]) linear_extrude(kapak_t + 2) difference() {
          translate([c[0] - 3.4, c[1] - 4.2]) square([8.2, 8.4]);
          translate([c[0] - 2.6, c[1] - 3.4]) square([7.4 + 1, 6.8]);
        }
        translate([c[0], c[1], kapak_t - 0.5]) linear_extrude(1) difference() { circle(d = 3.6); circle(d = 2.6); }
      }
      for (v = vidalar) translate([v[0], v[1], -5]) {
        cylinder(d = 2.3, h = 10);
        translate([0, 0, 5 + kapak_t - 1.2]) cylinder(d1 = 2.3, d2 = 4.4, h = 1.21);
      }
    }
  }
}

// Kart, pil ve DS3231 (kontrol için, basılmaz).
module yerlesim() {
  ic_koord() {
    color("darkgreen") multmatrix([[0, 1, 0, kart_x0], [1, 0, 0, kart_cy], [0, 0, -1, kart_arka], [0, 0, 0, 1]])
      import("ref/t-display-s3.stl");
    color("royalblue", 0.8) translate([0.25, 0.25, taban]) cube([pil[0] - 0.5, pil[1] - 0.5, pil[2] - 0.4]);
    color("orange") translate([20, 0.5, taban + pil[2]]) cube([14.5, 13, 6]);
  }
}

if (parca == "govde") govde();
else if (parca == "kapak") translate([0, 0, kapak_t]) rotate([180, 0, 0]) translate([0, -dis[1], 0]) kapak();
else if (parca == "kontrol") { govde(); yerlesim(); }
else { govde(); translate([0, 0, ic_h + 6]) kapak(); }

echo(str("Dış ölçü: ", dis[0], " × ", dis[1], " × ", ic_h + kapak_t, " mm"));
