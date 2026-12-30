// Liste ekle: dosyanın çözülmesi, sütunların tanınması, alınmayan satırlar ve fark (roster.js).
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { actionText, bigDrop, codeKey, decodeList, diffRoster, guessColumns, noRule, parseTable, readRows, shifted, tally } from '../src/roster.js';

const valid = noRule('2[0-9]{11}');
const bm305 = { id: 'bm305', code: 'BM305' };
const mat201 = { id: 'mat201', code: 'MAT201' };
const A = '202313170001';
const B = '202313170002';
const C = '202313170003';
/** Metin → sütunlar ve satırlar, ekranın yaptığı gibi. */
function read(text, o = { course: bm305 }, header) {
  const table = parseTable(text, header);
  const { cols, sure } = guessColumns(table, valid);
  return { table, cols, sure, ...readRows(table, cols, { valid, ...o }) };
}
const who = (r) => r.good.map((g) => [g.no, g.name]);

test('Excel yapıştırması: başlık tanınır, Ad ve Soyad birleşir', () => {
  const r = read(`ÖĞRENCİ NO\tADI\tSOYADI\n${A}\tElif\tYılmaz\n${B}\tAyşe Nur\tKaya\n`);
  assert.deepEqual(r.cols, ['no', 'name', 'last']);
  assert.equal(r.sure, true);
  assert.deepEqual(who(r), [[A, 'Elif Yılmaz'], [B, 'Ayşe Nur Kaya']]);
  assert.deepEqual(r.bad, []);
});

test('başlık yazımları', () => {
  const cols = (h) => guessColumns(parseTable(`${h}\n${A};x y;z\n`), valid).cols.slice(0, 2);
  for (const h of ['Numara;Ad Soyad', 'No;ADI SOYADI', 'Öğr. No;Adı ve Soyadı', 'OGRENCI NUMARASI;ISIM SOYISIM', 'Student ID;Name', 'Öğrenci No.;Öğrenci Adı Soyadı', 'Öğrenci No;SOYADI ADI']) assert.deepEqual(cols(h), ['no', 'name'], h);
});

test('ayraç, tırnak ve kaçmış tırnak', () => {
  assert.deepEqual(who(read(`Numara;Ad Soyad\n${A};"Yılmaz; Elif"\n${B};"Ali ""Can"" Kaya"\n`)), [[A, 'Yılmaz; Elif'], [B, 'Ali "Can" Kaya']]);
  assert.deepEqual(who(read(`Numara,Ad Soyad\n${A},"Yılmaz, Elif"\n`)), [[A, 'Yılmaz, Elif']]);
  assert.deepEqual(who(read(`sep=;\nNumara;Ad Soyad\n${A};Elif Yılmaz\n`)), [[A, 'Elif Yılmaz']]);
  assert.deepEqual(who(read(`${A}\tYılmaz, Elif\n${B}\tKaya, Ali\n`)), [[A, 'Yılmaz, Elif'], [B, 'Kaya, Ali']]);
});

test('kapanmayan tırnak kimseyi yutmaz', () => {
  const r = read(`${A}\t"Elif Yılmaz\n${B}\tAli Kaya\n`);
  assert.deepEqual(who(r), [[A, '"Elif Yılmaz'], [B, 'Ali Kaya']]);
  const two = read(`${A}\t"Elif Yılmaz\n${B}\tAli Kaya"\n${C}\tCan Ak\n`);
  assert.equal(two.good.length + two.bad.length, 3);
});

test('ayraçsız satırlar', () => {
  assert.deepEqual(who(read(`${A} Elif Yılmaz\n${B} Ali Kaya`)), [[A, 'Elif Yılmaz'], [B, 'Ali Kaya']]);
  assert.deepEqual(who(read(`1. ${A} Elif Yılmaz\n2. ${B} Ali Kaya`)), [[A, 'Elif Yılmaz'], [B, 'Ali Kaya']]);
  assert.deepEqual(who(read(`Elif Yılmaz ${A}\nAli Kaya ${B}`)), [[A, 'Elif Yılmaz'], [B, 'Ali Kaya']]);
  assert.deepEqual(who(read(`Numara Ad Soyad\n${A} Elif Yılmaz`)), [[A, 'Elif Yılmaz']]);
  assert.deepEqual(who(read(A)), [[A, null]]);
  const r = read(`BM305 ${A} Elif Yılmaz\nMAT201 ${B} Ali Kaya`);
  assert.deepEqual(who(r), [[A, 'Elif Yılmaz']]);
  assert.deepEqual([r.foreign, r.bad], [[{ no: B, code: 'MAT201' }], []]);
});

test('dosyanın kodlaması', () => {
  const s = `Numara;Ad Soyad\r\n${A};Işıl Öztürk Şığ\r\n`;
  const w1254 = { ı: 0xfd, ş: 0xfe, ö: 0xf6, ü: 0xfc, Ö: 0xd6, Ş: 0xde, ğ: 0xf0 };
  assert.equal(decodeList(new TextEncoder().encode(`\uFEFF${s}`)), s.replace(/\r/g, ''));
  assert.equal(decodeList(Uint8Array.from([...s], (c) => w1254[c] ?? c.charCodeAt(0))), s.replace(/\r/g, ''));
  const u16 = new Uint8Array([0xff, 0xfe, ...[...s].flatMap((c) => [c.charCodeAt(0) & 255, c.charCodeAt(0) >> 8])]);
  assert.equal(decodeList(u16), s.replace(/\r/g, ''));
  assert.throws(() => decodeList(new Uint8Array([0x50, 0x4b, 3, 4, 0])), { code: 'excel' });
  assert.throws(() => decodeList(new TextEncoder().encode('<html><table><tr>')), { code: 'excel' });
  assert.throws(() => decodeList(new TextEncoder().encode('%PDF-1.7')), { code: 'binary' });
});

test('bozuk numara ve bozuk ad alınmaz', () => {
  const r = read(`Numara\tAd Soyad\n2,02E+11\tElif Yılmaz\n${A}5\tAli Kaya\n\tCan Ak\n${B}\tYusuf �zt�rk\n${C}\tYusuf Ã–ztÃ¼rk\nToplam\t5\n`);
  assert.equal(r.good.length, 0);
  assert.match(r.bad[0].why, /Excel numarayı kısaltmış/);
  assert.match(r.bad[1].why, /13 haneli/);
  assert.equal(r.bad[2].why, 'Numara yok');
  assert.match(r.bad[3].why, /Ad bozuk/);
  assert.match(r.bad[4].why, /Ad bozuk/);
  assert.equal(r.bad.length, 6);
  // Virgüllü bilimsel gösterim ayraç sanılmaz.
  assert.match(read(`2,02E+11 Elif\n2,02E+11 Ali`).bad[0]?.why ?? '', /Excel/);
  // Excel'in ",0" eklediği ya da boşluklu numara kurtarılır.
  assert.deepEqual(who(read(`Numara\tAd\n${A},0\tElif\n2023 1317 0002\tAli`)), [[A, 'Elif'], [B, 'Ali']]);
  // Yoklama listesinin CSV'si: numara ="…" ile metne çevrilmiştir, eski biçimi düzdür.
  assert.deepEqual(who(read(`Numara;Ad\n"=""${A}""";"Elif"\n"${B}";"Ali"\n="${C}";Can`)), [[A, 'Elif'], [B, 'Ali'], [C, 'Can']]);
  const csv = read(`"Numara";"Ad";"Durum";"Kayıt saati";"Kaynak";"Not"\n"=""${A}""";"Elif Yılmaz";"Burda";"10:16:02";"burda-007";""\n"=""${B}""";"Adı yok";"Gelmedi";"";"";""\n`);
  assert.deepEqual([who(csv), csv.sure], [[[A, 'Elif Yılmaz'], [B, null]], true]);
});

test('alınmayan satırın yeri metinde bulunur', () => {
  const text = `Numara\tAd Soyad\n${A}\tElif Yılmaz\n12\tAli Kaya\n`;
  const [b] = read(text).bad;
  assert.equal(b.line, 3);
  assert.equal(text.slice(b.start, b.end), '12\tAli Kaya');
});

test('ders kodları: tek derste yabancı satır ayrılır, çok derste kendi dersine gider', () => {
  const text = `Ders Kodu;Öğrenci No;Ad Soyad\nBM 305;${A};Elif Yılmaz\nmat201;${A};Elif Yılmaz\nBM999;${B};Ali Kaya\n;${C};Can Ak\n`;
  const one = read(text);
  assert.deepEqual(who(one), [[A, 'Elif Yılmaz']]);
  assert.deepEqual(one.foreign.map((b) => b.code), ['mat201', 'BM999']);
  assert.deepEqual(one.bad.map((b) => b.why), ['Ders kodu boş']);
  const byCode = new Map([bm305, mat201].map((c) => [codeKey(c.code), c]));
  const all = read(text, { byCode });
  assert.deepEqual(all.good.map((g) => g.course.id), ['bm305', 'mat201']);
  assert.deepEqual(all.foreign.map((b) => b.code), ['BM999']);
  assert.equal(all.bad.length, 1);
  assert.equal(codeKey('BİL101'), codeKey('bil 101'));
  assert.equal(codeKey('BIL101'), codeKey('BİL-101'));
});

test('dersi bırakmış ya da dondurmuş öğrenci eklenmez, bozuk satır da sayılmaz', () => {
  const r = read(`Öğrenci No\tAd Soyad\tDurum\n${A}\tElif Yılmaz\tKayıtlı\n${B}\tAli Kaya\tDersi Bıraktı\n${C}\tCan Ak\tKAYIT DONDURDU\n`);
  assert.deepEqual(r.cols, ['no', 'name', 'state']);
  assert.deepEqual(who(r), [[A, 'Elif Yılmaz']]);
  assert.deepEqual(r.left.map((l) => [l.no, l.why]), [[B, 'Dersi Bıraktı'], [C, 'KAYIT DONDURDU']]);
  // Tür ve Durum ayrı sütunlardaysa ikisi de okunur.
  const two = read(`Öğrenci No\tAd Soyad\tTür\tDurum\n${A}\tElif Yılmaz\tAlttan\tKayıtlı\n${B}\tAli Kaya\tAlttan\tDersi Bıraktı\n${C}\tCan Ak\t\tErasmus\n`);
  assert.deepEqual(two.good.map((g) => [g.no, g.kind]), [[A, 'alttan'], [C, 'erasmus']]);
  assert.deepEqual(two.left.map((l) => l.no), [B]);
  assert.deepEqual([r.bad, r.foreign], [[], []]);
  // Derste kayıtlıysa "Listede olmayanları çıkar" onu da gösterir.
  assert.ok(diffRoster({ good: r.good, lists }).missing.some((c) => c.no === B));
});

test('yinelenen numara: aynı ad sayılır, başka ad alınmaz', () => {
  const r = read(`${A}\tElif Yılmaz\n${A}\tELİF YILMAZ\n${A}\tAli Kaya\n`);
  assert.equal(r.good.length, 1);
  assert.equal(r.repeat, 1);
  assert.match(r.bad[0].why, /1\. satırda Elif Yılmaz/);
});

test('başlık kararı: üstteki satırlar, tanınmayan başlık, elle seçim', () => {
  const t = parseTable(`2026 Güz Öğrenci Listesi;;\n;;\nSıra;Öğrenci No;Ad Soyad\n1;${A};Elif Yılmaz\n`);
  assert.equal(t.skipped, 1);
  assert.deepEqual(guessColumns(t, valid).cols, ['', 'no', 'name']);
  const odd = parseTable(`Kimlik;Kişi\n${A};Elif Yılmaz\n${B};Ali Kaya\n`);
  assert.deepEqual([odd.head, odd.known, odd.rows.length], [['Kimlik', 'Kişi'], false, 2]);
  assert.equal(guessColumns(odd, valid).sure, false);
  assert.equal(parseTable(`Kimlik;Kişi\n${A};Elif Yılmaz\n`, false).rows.length, 2);
  // Numarası eksik ilk öğrenci başlık sayılmaz.
  assert.equal(parseTable(`;Elif Yılmaz\n${A};Ali Kaya\n`).rows.length, 2);
  // Sayfa başlarında yinelenen başlık atlanır.
  assert.equal(parseTable(`Numara;Ad\n${A};Elif\nNumara;Ad\n${B};Ali\n`).rows.length, 2);
});

test('tanınan başlıkta ad tahmin edilmez, numara içerikle ayrılır', () => {
  const t = parseTable(`Öğrenci No;Bölüm\n${A};Bilgisayar Mühendisliği\n`);
  assert.deepEqual(guessColumns(t, valid), { cols: ['no', ''], sure: false });
  const two = parseTable(`No;T.C. Kimlik No;Öğrenci No;Ad Soyad\n1;10000000146;${A};Elif Yılmaz\n`);
  assert.deepEqual(guessColumns(two, valid).cols, ['', '', 'no', 'name']);
  const bare = parseTable(`10000000146\t${A}\tElif\tYılmaz\talttan\n10000000147\t${B}\tAli\tKaya\t-\n`);
  assert.deepEqual(guessColumns(bare, valid).cols, ['', 'no', 'name', 'last', 'kind']);
});

test('numara kuralı', () => {
  assert.equal(valid(A), true);
  assert.equal(valid('12345'), false);
  assert.equal(noRule(undefined)('12345'), true);
  assert.equal(noRule(undefined)('1234567890123'), false);
  assert.equal(noRule('[')('12345'), true); // bozuk kural: varsayılan
});

const e = (id, no, name, o = {}) => ({ id, no, name, status: 'active', departmentId: 'bm', kind: null, ...o });
const lists = new Map([['bm305', [e('s-1', A, 'Elif Yılmaz'), e('s-2', B, 'Yusuf Öztürk'), e('s-3', C, 'Can Ak', { status: 'dropped' }), e('s-4', '202313170004', 'Derya Er'), e('s-5', null, 'Numarasız')]]]);
const good = (text) => read(text).good;

test('fark: eklenen, dönen, düzelen, aynı kalan ve listede olmayan', () => {
  const d = diffRoster({ good: good(`${A}\tELİF YILMAZ\n${B}\tYusuf Ozturk\talttan\n${C}\tCan Ak\n202313170009\tNil Su\n`), lists });
  assert.deepEqual(d.changes.map((c) => [c.sid, c.what, c.name, c.kind]), [
    ['s-2', 'edit', 'Yusuf Öztürk', 'alttan'], // düşmüş Türkçe harf doğru adı bozmaz
    ['s-3', 'back', 'Can Ak', null],
    ['n-202313170009', 'add', 'Nil Su', null],
  ]);
  assert.equal(d.unchanged, 1); // yalnız harf büyüklüğü farklı
  assert.deepEqual(d.missing.map((c) => [c.sid, c.status]), [['s-4', 'dropped']]); // numarasız kayıt çıkarılmaz
  assert.deepEqual(tally([...d.changes, ...d.missing]), { add: 2, edit: 1, drop: 1 });
  assert.equal(actionText(tally([...d.changes, ...d.missing])), '2 ekle, 1 güncelle, 1 çıkar');
});

test('fark: öğrenci belgesi varsa onun kimliği ve adı kullanılır', () => {
  const known = new Map([['202313170009', { id: 's-9', name: 'Nil Su', departmentId: 'ee' }]]);
  const [c] = diffRoster({ good: good('202313170009'), lists, known }).changes;
  assert.deepEqual([c.sid, c.name, c.departmentId, c.what], ['s-9', 'Nil Su', 'ee', 'add']);
});

test('fark: adı düzelen öğrencinin eski adı görünür', () => {
  const [c] = diffRoster({ good: good(`${A}\tElif Yıldız`), lists }).changes;
  assert.deepEqual([c.what, c.was.name, c.name], ['edit', 'Elif Yılmaz', 'Elif Yıldız']);
});

test('adları kaymış liste fark edilir', () => {
  const names = ['Ada Ak', 'Bora Er', 'Cem Su', 'Defne Ay', 'Ege Can', 'Fulya Koç'];
  const m = new Map([['bm305', names.map((n, i) => e(`s-${i}`, `20231317000${i}`, n))]]);
  const text = (k) => names.map((_, i) => `20231317000${i}\t${names[(i + k) % 6]}`).join('\n');
  assert.equal(shifted(diffRoster({ good: good(text(1)), lists: m })), 6);
  assert.equal(shifted(diffRoster({ good: good(text(0)), lists: m })), 0);
});

test('büyük çıkarma onay ister', () => {
  const list = Array.from({ length: 40 }, (_, i) => e(`s-${i}`, `${i}`, 'A'));
  const drops = (n) => list.slice(0, n).map((x) => ({ courseId: 'x', sid: x.id, what: 'drop' }));
  const m = new Map([['x', list]]);
  assert.equal(bigDrop(drops(4), m), false);
  assert.equal(bigDrop(drops(5), m), true);
  assert.equal(bigDrop(drops(2), new Map([['x', list.slice(0, 6)]])), true);
  assert.equal(bigDrop([], m), false);
});
