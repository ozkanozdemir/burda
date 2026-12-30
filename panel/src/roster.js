// Öğrenci listesi çözümleme (Liste ekle): dosya → metin → satır ve sütun → alınan ve alınmayan satırlar → derse göre fark.
// Saf fonksiyonlar; ekran views/ListImport.vue, testleri test/roster.test.js. Tek ilke: şüpheli satır sessizce atılmaz
// ve sessizce yazılmaz, "alınmayan" olarak sebebiyle geri verilir.
import { noName } from './attendance.js';

const ASCII = { ç: 'c', ğ: 'g', ı: 'i', ö: 'o', ş: 's', ü: 'u', â: 'a', î: 'i', û: 'u' };
/** Yazım farkını siler: "ÖĞRENCİ NO", "Öğrenci No." ve "ogrenci no" aynı olur. */
export const fold = (s) =>
  String(s ?? '')
    .normalize('NFC')
    .toLocaleLowerCase('tr-TR')
    .replace(/[çğıöşüâîû]/g, (c) => ASCII[c])
    .replace(/[^\p{L}\p{N}]+/gu, ' ')
    .trim();
/** Ders kodu anahtarı: "BM 305", "bm305" ve "BM-305" aynı ders (ders kimliği de böyle türer, data.js slug). */
export const codeKey = (c) => fold(c).replace(/ /g, '');

// ---------- dosya ----------
const fail = (code) => Object.assign(new Error(code), { code });

/** Dosyanın baytlarından metin. Excel'in "CSV" seçeneği Türkçe Windows'ta windows-1254, "Unicode Metin" UTF-16 yazar. */
export function decodeList(buffer) {
  const b = new Uint8Array(buffer);
  const starts = (...x) => x.every((v, i) => b[i] === v);
  if (starts(0x50, 0x4b, 3, 4) || starts(0xd0, 0xcf, 0x11, 0xe0)) throw fail('excel');
  let text;
  if (starts(0xff, 0xfe)) text = new TextDecoder('utf-16le').decode(b);
  else if (starts(0xfe, 0xff)) text = new TextDecoder('utf-16be').decode(b);
  else {
    try {
      text = new TextDecoder('utf-8', { fatal: true }).decode(b);
    } catch {
      text = new TextDecoder('windows-1254').decode(b);
    }
  }
  if (text.includes('\0') || text.startsWith('%PDF')) throw fail('binary');
  // Bazı sistemler ".xls" diye HTML tablo verir.
  if (/<(html|table)\b/i.test(text.slice(0, 4000))) throw fail('excel');
  return lines(text);
}
const lines = (s) => String(s ?? '').replace(/^\uFEFF/, '').replace(/\r\n?/g, '\n');

// ---------- satır ve sütun ----------
/** Excel'in uzun numarayı çevirdiği biçim: 2,02313E+11. Rakamlar kaybolmuştur, geri getirilemez. */
const SCI = /^\d([.,]\d+)?E\+?\d+$/i;
const cleanNo = (v) =>
  String(v ?? '')
    .replace(/^="(.*)"$/, '$1') // Excel numarayı kısaltmasın diye metne çevrilmiş hücre (yoklama listesinin CSV'si)
    .replace(/[\s\u200b-\u200f\u2060\ufeff'’`]/g, '')
    .replace(/^(\d+)[.,]0+$/, '$1');
const numish = (v) => /^\p{L}{0,2}\d{5,}$/u.test(cleanNo(v)) || SCI.test(cleanNo(v));

/** Ayraçlı metin; tırnak içindeki ayraç ve satır sonu hücreye aittir. Kapanmayan tırnak öğrenci yutmasın diye harf sayılır. */
function split(text, sep, quotes = true) {
  const rows = [];
  let cells = [];
  let cur = '';
  let q = false;
  let start = 0;
  let line = 1;
  let from = 1;
  const cell = () => {
    cells.push(cur);
    cur = '';
  };
  for (let i = 0; i <= text.length; i++) {
    const ch = text[i];
    if (q) {
      if (ch === undefined) return split(text, sep, false);
      if (ch === '"') {
        if (text[i + 1] === '"') cur += text[++i];
        else q = false;
        continue;
      }
      if (ch === '\n') line++;
      cur += ch;
    } else if (ch === undefined || ch === '\n') {
      cell();
      rows.push({ cells, line: from, start, end: i });
      cells = [];
      start = i + 1;
      from = ++line;
    } else if (ch === sep) cell();
    else if (quotes && ch === '"' && !cur.trim()) {
      q = true;
      cur = '';
    } else cur += ch;
  }
  if (quotes && rows.some((r) => r.cells.some((c) => /\n[^]*\d{5}/.test(c)))) return split(text, sep, false);
  for (const r of rows) r.cells = r.cells.map((c) => c.replace(/\s+/g, ' ').trim());
  return rows.filter((r) => r.cells.some(Boolean));
}

/** Ayraçsız satır: "BM305 202313170001 Ali Veli" → numaradan önce, numara, numaradan sonra. */
const loose = (text) =>
  split(text, null, false).map((r) => {
    const w = r.cells[0].split(' ');
    const k = w.findIndex(numish);
    return { ...r, cells: k < 0 ? ['', '', r.cells[0]] : [w.slice(0, k).join(' '), w[k], w.slice(k + 1).join(' ')] };
  });

/** Numarayı en çok satırda tek başına bir hücreye ayıran bölme. */
function bestRows(text) {
  const share = (rows, f) => (rows.length ? rows.slice(0, 60).filter(f).length / Math.min(60, rows.length) : 0);
  const hit = (r) => r.cells.length > 1 && r.cells.some(numish);
  const hint = /^sep=(.)\n/i.exec(text);
  if (hint) return split(text, hint[1]).slice(1);
  const all = ['\t', ';', ',', '|']
    .filter((sep) => text.includes(sep))
    // Virgül hem ayraç hem ondalık olabilir: 2,02E+11 ikiye bölünmesin (uzunluk değişmez, satır yerleri kaymaz).
    .map((sep) => split(sep === ',' ? text.replace(/(\d),(\d+E\+?\d)/gi, '$1.$2') : text, sep))
    .map((rows) => ({ rows, hits: share(rows, hit), wide: share(rows, (r) => r.cells.length > 1) }));
  const top = all.reduce((a, b) => (b.hits > a.hits || (b.hits === a.hits && b.wide > a.wide) ? b : a), { hits: 0, wide: 0, rows: null });
  const free = loose(text);
  const freeHits = share(free, hit);
  return top.rows && (top.hits >= freeHits || top.hits >= 0.5) && (top.hits || top.wide >= 0.5) ? top.rows : free;
}

const LABEL = [
  ['code', /^((dersin )?(ders )?kodu?|ders|course( code)?)$/],
  ['no', /^((ogrenci|ogrencinin|ogr|okul|fakulte) ?)?(no|nosu|num|numara|numarasi)$|^student (no|id|number)$/],
  ['name', /^((ogrenci|ogrencinin) )?(adi?|isim|ismi) ?(ve )?(soyadi?|soyisim|soyismi)$|^soyadi? ?(ve )?adi?$|^(full |student )?name$|^ogrenci$/],
  ['first', /^((ogrenci|ogrencinin) )?(adi?|isim|ismi)$|^(first|given) name$/],
  ['last', /^((ogrenci|ogrencinin) )?(soyadi?|soyisim|soyismi)$|^(last|family) name$|^surname$/],
  ['kind', /^((kayit|ogrenci|alis) )?(turu?|tip|tipi)$|^kind$/],
  ['state', /^((kayit|ogrenci|alis|ders) )?(durumu?|statu(su)?)$|^status$/],
];
const labelOf = (cell) => {
  const f = fold(cell);
  return (f && LABEL.find(([, re]) => re.test(f))?.[0]) || '';
};
const HEAD_WORDS = new Set('ders dersin kod kodu ogrenci ogrencinin no numara numarasi ad adi soyad soyadi isim soyisim ve tur turu sira'.split(' '));

/**
 * Metin → { head, known, rows: [{ cells, line, start, end }], width, skipped }. start ve end satırın metindeki yeridir.
 * header: undefined kendisi karar verir; true ilk satırı başlık sayar; false hepsini veri sayar.
 * known: numara sütunu başlığından tanındı. skipped: başlığın üstünde atlanan satır ("2026 Güz Öğrenci Listesi" gibi).
 */
export function parseTable(source, header) {
  let rows = bestRows(lines(source));
  let head = null;
  let known = false;
  let skipped = 0;
  const firstData = rows.findIndex((r) => r.cells.some(numish));
  const before = firstData < 0 ? rows.slice(0, 10) : rows.slice(0, Math.min(10, firstData));
  if (header !== false && rows.length) {
    let h = before.findIndex((r) => {
      const l = new Set(r.cells.map(labelOf).filter(Boolean));
      return l.has('no') || l.size > 1;
    });
    if (h >= 0) known = rows[h].cells.map(labelOf).includes('no');
    // Tanınmayan başlık: içinde rakam olmayan ilk satır. Ekran bunu sorar, çünkü numarasız bir öğrenci de olabilir.
    else if (header || (firstData === 1 && rows[0].cells.filter(Boolean).length > 1 && !/\d/.test(rows[0].cells.join('')))) h = 0;
    else if (fold(rows[0].cells.join(' ')).split(' ').every((w) => HEAD_WORDS.has(w))) {
      rows = rows.slice(1); // ayraçsız "Numara Ad Soyad"
    }
    if (h >= 0) {
      head = rows[h].cells;
      skipped = h;
      // Sayfa sayfa dökülen listede başlık her sayfada yinelenir.
      rows = rows.slice(h + 1).filter((r) => r.cells.join('|') !== head.join('|'));
    }
  }
  const full = rows.reduce((n, r) => Math.max(n, r.cells.length), head?.length ?? 0);
  const keep = Array.from({ length: full }, (_, i) => i).filter((i) => head?.[i] || rows.some((r) => r.cells[i]));
  const pick = (cells) => keep.map((i) => cells[i] ?? '');
  return { head: head && pick(head), known, rows: rows.map((r) => ({ ...r, cells: pick(r.cells) })), width: keep.length, skipped };
}

// ---------- sütun eşleme ----------
// "burda-007" cihazın adıdır: yoklama listesinin CSV'sindeki Kaynak sütunu ders kodu sanılmasın.
const CODE = /^(?!burda-)\p{L}{2,6}[ -]?\d{2,4}\p{L}?$/iu;
const kindOf = (v) => {
  const f = fold(v);
  return f.startsWith('alttan') ? 'alttan' : f.startsWith('erasmus') ? 'erasmus' : f === 'diger' ? 'diger' : null;
};
/** Durum ya da tür sütununda dersi bırakmış ya da dondurmuş öğrenci: "Dersi Bıraktı", "Kayıt Dondurdu", "Kaydı Silindi". */
const LEFT = /birak|dondur|cekil|silin|sildi|pasif|ayril/;

/**
 * Her sütunun ne olduğu: 'no' | 'name' | 'last' | 'code' | 'kind' | 'state' | ''. Soyad ayrı sütundaysa name yalnız addır.
 * sure: numara ve ad başlığından tanındı, sormadan önizlemeye geçilebilir.
 */
export function guessColumns(table, valid = () => true) {
  const cols = Array.from({ length: table.width }, () => '');
  const values = cols.map((_, i) => table.rows.slice(0, 200).map((r) => r.cells[i]).filter(Boolean));
  const share = (i, f) => (values[i].length ? values[i].filter(f).length / values[i].length : 0);
  const free = () => cols.map((_, i) => i).filter((i) => !cols[i]);
  const best = (list, score, min) => {
    const top = list.map((i) => [i, score(i)]).filter(([, s]) => s >= min).sort((a, b) => b[1] - a[1])[0];
    return top ? top[0] : -1;
  };
  const set = (i, k) => {
    if (i >= 0) cols[i] = k;
    return i >= 0;
  };
  // Numara çok sütunda aranır: "No" sıra numarası, T.C. kimlik numarası da 5 haneden uzundur.
  const noScore = (i) => share(i, (v) => valid(cleanNo(v))) * 2 + share(i, numish);

  const labels = (table.head ?? []).map(labelOf);
  const labelled = (k) => labels.map((l, i) => (l === k ? i : -1)).filter((i) => i >= 0);
  if (labelled('no').length) set(best(labelled('no'), noScore, 0), 'no');
  else set(best(free(), noScore, 0.5), 'no');
  const named = set(labelled('name')[0] ?? labelled('first')[0] ?? -1, 'name');
  if (named && !labelled('name').length) set(labelled('last')[0] ?? -1, 'last');
  // "Ders" başlığı dersin adı da olabilir; içinde "kod" geçen başlık kesindir.
  const codeScore = (i) => (/kod|code/.test(fold(table.head[i])) ? 2 : share(i, (v) => CODE.test(v)));
  if (!set(best(labelled('code'), codeScore, 0.5), 'code')) set(best(free(), (i) => share(i, (v) => CODE.test(v)), 0.8), 'code');
  set(labelled('state')[0] ?? -1, 'state');
  if (!set(labelled('kind')[0] ?? -1, 'kind')) set(best(free(), (i) => share(i, (v) => kindOf(v) || v === '-'), 1), 'kind');

  // Tanınan başlık varsa ad tahmin edilmez: "Bölüm" sütunu ad sanılıp doğru adların üstüne yazılmasın.
  if (!named && !table.known) {
    const letters = free().filter((i) => share(i, (v) => /^[^\d]*\p{L}[^\d]*$/u.test(v)) > 0.7);
    if (set(letters[0] ?? -1, 'name')) {
      const next = letters[1];
      const words = (i, n) => share(i, (v) => v.split(' ').length <= n) > 0.7;
      const varied = next != null && new Set(values[next]).size > Math.min(values[next].length, 5) / 2;
      if (next === letters[0] + 1 && words(letters[0], 2) && words(next, 1) && varied) set(next, 'last');
    }
  }
  return { cols, sure: table.known && named };
}

// ---------- satırları okuma ----------
/** Kurumun numara kuralı; claimStudentNo ile aynı (functions/src/student.ts validNo). */
export function noRule(pattern) {
  let re = /^[0-9]{5,12}$/;
  if (typeof pattern === 'string' && pattern) {
    try {
      re = new RegExp(`^(?:${pattern})$`);
    } catch {} // kurum ayarı bozuksa varsayılan
  }
  return (no) => re.test(no);
}

// Yanlış kodlamayla okunmuş ad: "Y�lmaz", "YÄ±lmaz", "Ã–ztÃ¼rk".
const BROKEN = /\uFFFD|[ÃÄÅ][^\p{L}\s]|[ÄÅ][Ÿž]/u;
const same = (a, b) => fold(a) === fold(b);

/**
 * Satırlar → { good: [{ line, no, name, kind, course }], bad: [{ line, start, end, cells, why, raw }], foreign: [{ no, code }],
 * left: [{ no, why, courseId }], repeat }.
 * course verilirse tek ders, verilmezse ders byCode'dan (codeKey → ders) bulunur. Kodu başka bir dersi gösteren satır foreign'dir:
 * hata değildir, bölümün toplu listesinde olağandır. Kodu boş satır ise bozuktur: birleştirilmiş hücrede kod yalnız ilk
 * satırda durur ve altındakiler başka dersin öğrencisi olabilir. left dersi bırakmış görünen öğrencidir: eklenmez, bozuk da
 * sayılmaz (bozuk satır, onu dersten çıkarmanın yolu olan "Listede olmayanları çıkar"ı kilitler).
 */
export function readRows(table, cols, { course = null, byCode = new Map(), valid }) {
  const good = [];
  const bad = [];
  const foreign = [];
  const left = [];
  const seen = new Map();
  let repeat = 0;
  const hasCode = cols.includes('code');
  for (const r of table.rows) {
    const at = (k) => r.cells[cols.indexOf(k)] ?? '';
    const no = cleanNo(at('no'));
    const named = [at('name'), at('last')].filter(Boolean).join(' ');
    const name = named === noName ? null : named || null; // panelin CSV'sinde adı bilinmeyen öğrenci
    const code = at('code');
    const mine = course && (!hasCode || codeKey(code) === codeKey(course.code));
    const c = course ? (mine ? course : null) : byCode.get(codeKey(code));
    if (!c && code && valid(no)) {
      foreign.push({ no, code });
      continue;
    }
    const gone = [at('state'), at('kind')].find((v) => LEFT.test(fold(v)));
    if (c && valid(no) && gone) {
      left.push({ no, why: gone, courseId: c.id });
      continue;
    }
    const kind = kindOf(at('kind')) ?? kindOf(at('state'));
    const prev = c && seen.get(`${c.id}|${no}`);
    const why = !no
      ? 'Numara yok'
      : SCI.test(no)
        ? 'Excel numarayı kısaltmış. Sütunu Metin yapıp yeniden kopyala'
        : !valid(no)
          ? /^\d+$/.test(no)
            ? `Numara kurumun biçimine uymuyor, ${no.length} haneli`
            : 'Numara sütununda numara yok'
          : name && BROKEN.test(name)
              ? 'Ad bozuk okunmuş. Dosyayı UTF-8 CSV olarak yeniden kaydet'
              : !c
                ? 'Ders kodu boş'
                : prev?.name && name && !same(prev.name, name)
                  ? `Aynı numara ${prev.line}. satırda ${prev.name} adıyla var`
                  : '';
    if (why) {
      bad.push({ line: r.line, start: r.start, end: r.end, cells: r.cells, why, raw: r.cells.filter(Boolean).join(' · ') });
    } else if (prev) {
      repeat++;
      prev.name ??= name;
      prev.kind ??= kind;
    } else {
      const g = { line: r.line, no, name, kind, course: c };
      seen.set(`${c.id}|${no}`, g);
      good.push(g);
    }
  }
  return { good, bad, foreign, left, repeat };
}

// ---------- fark ----------
const lower = (s) => String(s ?? '').toLocaleLowerCase('tr-TR').replace(/\s+/g, ' ').trim();
const plain = (s) => /^[\x20-\x7e]*$/.test(s);
/** Dosyadaki ad kayıtlı addan gerçekten farklı mı: yalnız harf büyüklüğü ya da düşmüş Türkçe harf (Ozturk) doğru adı bozmaz. */
const renamed = (old, name) => Boolean(name) && lower(old) !== lower(name) && !(same(old, name) && plain(name) && !plain(old));

/**
 * Okunan satırlarla derslerin bugünkü listesi arasındaki fark.
 * lists: Map ders kimliği → kayıtlar; known: Map numara → öğrenci belgesi (öğretmen okuyamaz, boş gelir).
 * changes: applyEnrollments'ın yazacağı kayıtlar, what: add | back | edit. missing: aynı biçimde (what: drop),
 * derste aktif olup listede olmayanlar; ancak istenirse yazılır. Numarası olmayan kayıt eşleştirilemez, çıkarılmaz.
 */
export function diffRoster({ good, lists, known = new Map() }) {
  const changes = [];
  const missing = [];
  let unchanged = 0;
  const index = new Map();
  for (const [cid, list] of lists) {
    for (const e of [...list].sort((a, b) => (a.status === 'active') - (b.status === 'active'))) {
      if (e.no) index.set(`${cid}|${e.no}`, e);
      index.set(`${cid}#${e.id}`, e);
    }
  }
  const listed = new Set(good.map((g) => `${g.course.id}|${g.no}`));
  const courses = new Map(good.map((g) => [g.course.id, g.course]));
  for (const g of good) {
    const st = known.get(g.no);
    const id = st?.id ?? `n-${g.no}`;
    const e = index.get(`${g.course.id}|${g.no}`) ?? index.get(`${g.course.id}#${id}`);
    const old = e?.name ?? st?.name ?? null;
    const c = {
      key: `${g.course.id}|${e?.id ?? id}`,
      courseId: g.course.id,
      code: g.course.code,
      sid: e?.id ?? id,
      no: g.no,
      name: renamed(old, g.name) ? g.name : old,
      departmentId: e?.departmentId ?? st?.departmentId ?? null,
      kind: g.kind ?? e?.kind ?? null,
      status: 'active',
    };
    if (!e) changes.push({ ...c, what: 'add' });
    else if (e.status !== 'active') changes.push({ ...c, what: 'back' });
    else if (c.name !== (e.name ?? null) || c.kind !== (e.kind ?? null) || !e.no) changes.push({ ...c, what: 'edit', was: { name: e.name ?? null, kind: e.kind ?? null } });
    else unchanged++;
  }
  for (const [cid, course] of courses) {
    for (const e of lists.get(cid) ?? []) {
      if (e.status !== 'active' || !e.no || listed.has(`${cid}|${e.no}`)) continue;
      missing.push({ key: `${cid}|${e.id}`, courseId: cid, code: course.code, sid: e.id, no: e.no, name: e.name ?? null, departmentId: e.departmentId ?? null, kind: e.kind ?? null, status: 'dropped', what: 'drop' });
    }
  }
  return { changes, missing, unchanged };
}

/**
 * Kayıtlı öğrencilerin adları topluca değişiyor mu: dosyada tek sütun sıralanınca numaralarla adlar birbirinden kayar.
 * Kayan liste sayısı, yoksa 0.
 */
export function shifted({ changes, unchanged }) {
  const edits = changes.filter((c) => c.what === 'edit');
  const n = edits.filter((c) => c.was.name && !same(c.was.name, c.name)).length;
  return n >= 5 && n > (edits.length + unchanged) / 3 ? n : 0;
}

/** Değişikliklerin sayısı: yeniden eklenen de eklenendir. */
export function tally(changes) {
  const n = { add: 0, edit: 0, drop: 0 };
  for (const c of changes) n[c.what === 'back' ? 'add' : c.what]++;
  return n;
}
/** Uygula düğmesinin yazısı: "12 ekle, 3 çıkar". Çıkarma hep ayrı söylenir. */
export const actionText = (n) => [n.add && `${n.add} ekle`, n.edit && `${n.edit} güncelle`, n.drop && `${n.drop} çıkar`].filter(Boolean).join(', ');

/** Büyük çıkarma onay ister: bir derste 5 ve üstü ya da aktif listenin beşte birinden çoğu. */
export function bigDrop(changes, lists) {
  const n = new Map();
  for (const c of changes) if (c.what === 'drop') n.set(c.courseId, (n.get(c.courseId) ?? 0) + 1);
  return [...n].some(([id, k]) => k >= 5 || k > (lists.get(id) ?? []).filter((e) => e.status === 'active').length / 5);
}
