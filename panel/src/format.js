// Biçimler ve sözler. Saatler Europe/Istanbul gösterilir (PROJE.md §4).
import { reactive } from 'vue';

const TZ = 'Europe/Istanbul';

export const ms = (t) => (t && typeof t.toMillis === 'function' ? t.toMillis() : typeof t === 'number' ? t : null);

const fmt = (opts) => new Intl.DateTimeFormat('tr-TR', { timeZone: TZ, ...opts });
const hm = fmt({ hour: '2-digit', minute: '2-digit' });
const hms = fmt({ hour: '2-digit', minute: '2-digit', second: '2-digit' });
const dayLong = fmt({ weekday: 'long', day: 'numeric', month: 'long' });
const dayShort = fmt({ day: 'numeric', month: 'long' });
const weekdayLong = fmt({ weekday: 'long' });
const weekdayShort = fmt({ weekday: 'short' });
const ymd = fmt({ year: 'numeric', month: '2-digit', day: '2-digit' });

export const time = (t) => (ms(t) == null ? '' : hm.format(ms(t)));
export const timeSec = (t) => (ms(t) == null ? '' : hms.format(ms(t)));
export const dayName = (t) => dayLong.format(ms(t) ?? t);
export const dayMonth = (t) => dayShort.format(ms(t) ?? t);
/** "2026-12-30 Çarşamba" değil: "Çarşamba, 30 Aralık". */
export const dayLabel = (t) => {
  const p = Object.fromEntries(dayLong.formatToParts(ms(t) ?? t).map((x) => [x.type, x.value]));
  return `${p.weekday}, ${p.day} ${p.month}`;
};
/** Bugüne göre gün: "Bugün", "Dün", "Yarın"; bir hafta içinde "Cuma", sonrası "8 Ocak". */
export function relDay(t, now = Date.now()) {
  const v = ms(t) ?? t;
  const diff = Math.round((todayBounds(v)[0] - todayBounds(now)[0]) / 86_400_000);
  if (diff === 0) return 'Bugün';
  if (diff === -1) return 'Dün';
  if (diff === 1) return 'Yarın';
  return diff > 1 && diff < 7 ? weekdayLong.format(v) : dayShort.format(v);
}
/** "Çar" (takvim, saat kutusu). */
export const dayAbbr = (t) => weekdayShort.format(ms(t) ?? t);
export const range = (e) => `${time(e.startAt)}–${time(e.endAt)}`;

/** İstanbul'a göre takvim günü: "2026-12-12". */
export function isoDay(t) {
  const p = Object.fromEntries(ymd.formatToParts(ms(t) ?? t).map((x) => [x.type, x.value]));
  return `${p.year}-${p.month}-${p.day}`;
}

/** İstanbul'da bugünün başlangıcı ve bitişi (UTC+3, yaz saati yok). */
export function todayBounds(now = Date.now()) {
  const start = Date.parse(`${isoDay(now)}T00:00:00+03:00`);
  return [start, start + 86_400_000];
}

/** Öğrenci numarası maskeli: ilk dört hane, üç nokta, son üç hane (DESIGN.md). */
export function maskNo(no) {
  if (!no) return '';
  const s = String(no);
  return s.length < 8 ? s : `${s.slice(0, 4)}•••${s.slice(-3)}`;
}

const TITLES = new Set('dr doç prof öğr gör üyesi üye görevlisi arş araş uzm yrd yard av müh öğretim'.split(' '));
/** Adın sözcükleri, akademik unvanlar atılmış: "Dr. Öğr. Üyesi Murat Kaya" → [Murat, Kaya]. */
export const personWords = (name) =>
  String(name ?? '')
    .trim()
    .split(/\s+/)
    .filter((w) => w && !TITLES.has(w.toLocaleLowerCase('tr-TR').replace(/[.,]/g, '')));

/** Avatarın baş harfleri; adı yoksa boş (kişi ikonu çizilir). */
export function initials(name) {
  const p = personWords(name);
  if (!p.length || !/\p{L}/u.test(p[0][0])) return '';
  return (p[0][0] + (p.length > 1 ? p.at(-1)[0] : '')).toLocaleUpperCase('tr-TR');
}

const TONES = [
  ['var(--brand-s)', 'var(--brand-d)'],
  ['var(--ok-s)', 'var(--ok-ink)'],
  ['var(--warn-s)', 'var(--warn-ink)'],
  ['var(--bad-s)', 'var(--bad)'],
  ['#EEE9FF', '#5B3CC4'],
  ['#E0F4F7', '#0E6A80'],
];
export function tone(name) {
  let h = 0;
  for (const c of String(name)) h = (h * 31 + c.codePointAt(0)) >>> 0;
  const [bg, fg] = TONES[h % TONES.length];
  return { background: bg, color: fg };
}

/** Aramada harf eşleme: Türkçe küçük harf, sonra noktasız: "isik" yazan da "Işık"ı bulur (uygulamadaki matchesSearch). */
const fold = (s) => String(s ?? '').toLocaleLowerCase('tr-TR').normalize('NFD').replace(/\p{M}/gu, '').replace(/ı/g, 'i');
/** Yazılan her sözcük alanlardan birinde geçiyor mu ("nur dem" → Ayşe Nur Demir). */
export function matches(query, fields) {
  const f = fields.map(fold);
  return fold(query).split(/\s+/).every((w) => f.some((x) => x.includes(w)));
}

/** Dersin adı; oturum başlığındaki tarih ya da "telafi" eki atılır. */
export const lessonName = (e) => String(e.title ?? '').split(' · ')[0] || lessonCode(e);
/** Ders kimliği → kodu ("tur-101-2027-bahar" → "TÜR 101"); App.vue doldurur. */
export const courseCodes = reactive({});
/** Ders kodu: "BM305". Dersin kendisi okunana kadar kimlikten türetilir; oradaki dönem ("bm305-2027-bahar") atılır. */
export function lessonCode(e) {
  if (courseCodes[e.courseId]) return courseCodes[e.courseId];
  const id = String(e.courseId ?? '');
  const term = `-${e.termId}`;
  return (id.endsWith(term) ? id.slice(0, -term.length) : id.replace(/-\d{4}-\w+$/, '')).toLocaleUpperCase('tr-TR');
}
/** Sınıf kimliği → adı ("AMFI1" → "Amfi 1"); App.vue doldurur, gelene kadar kimlik yazılır. */
export const roomCodes = reactive({});
/** Oturumun ya da dersin sınıfı. */
export const roomOf = (e) => roomCodes[e?.roomId] ?? e?.roomId ?? '';
/** "BM305 · B204 · 10:15–12:05 · telafi" */
export const lessonMeta = (e) => [lessonCode(e), roomOf(e), range(e), e.kind === 'makeup' ? 'telafi' : ''].filter(Boolean).join(' · ');

/** "%84"; oran yoksa "—". */
export const pct = (r) => (r == null ? '—' : `%${Math.round(r * 100)}`);

/** Kalan süre, yukarı yuvarlanır: "8 dk", "1 sa 20 dk". */
export const leftText = (left) => minutesText(Math.max(1, Math.ceil(left / 60_000)));

/** Herhangi bir hatayı okunacak bir cümleye çevirir; ayrıntısı konsolda kalır. */
export function errorText(e, fallback = 'Olmadı') {
  const c = String(e?.code ?? '').replace(/^(functions|firestore|auth)\//, '');
  if (c === 'permission-denied') return 'Bu işlem için yetkin yok.';
  if (c === 'unauthenticated') return 'Oturumun kapanmış. Yeniden giriş yap.';
  if (['unavailable', 'deadline-exceeded', 'network-request-failed'].includes(c) || globalThis.navigator?.onLine === false) return 'İnternete ulaşılamadı. Bağlantını kontrol edip tekrar dene.';
  console.error(fallback, e);
  return `${fallback}. Biraz sonra tekrar dene.`;
}

export function minutesText(m) {
  if (m < 60) return `${m} dk`;
  const h = Math.floor(m / 60);
  return m % 60 ? `${h} sa ${m % 60} dk` : `${h} sa`;
}

// ---------- dönem ve haftalık program (functions/src/plan.ts expandSchedule ile aynı kural) ----------
const DAY_MS = 86_400_000;
const utcDay = (iso) => Date.parse(`${iso}T00:00:00Z`);
const isoOf = (t) => new Date(t).toISOString().slice(0, 10);

export const WEEKDAYS = [
  [1, 'Pazartesi'],
  [2, 'Salı'],
  [3, 'Çarşamba'],
  [4, 'Perşembe'],
  [5, 'Cuma'],
  [6, 'Cumartesi'],
  [7, 'Pazar'],
];
export const weekdayName = (d) => WEEKDAYS.find(([n]) => n === Number(d))?.[1] ?? '';

/** Dönemin tatil günleri: "2026-10-29" ya da { start, end } aralığı. */
export function holidayDays(holidays) {
  const off = new Set();
  for (const h of holidays ?? []) {
    if (typeof h === 'string') off.add(h);
    else if (h?.start && h?.end) for (let d = utcDay(h.start); d <= utcDay(h.end); d += DAY_MS) off.add(isoOf(d));
  }
  return off;
}

// Tarihi değişmeyen resmî tatiller; dönem belgesinde tatilin adı yoksa.
const FIXED_DAYS = { '01-01': 'Yılbaşı', '04-23': '23 Nisan', '05-01': '1 Mayıs', '05-19': '19 Mayıs', '07-15': '15 Temmuz', '08-30': '30 Ağustos', '10-29': 'Cumhuriyet Bayramı' };
/** Bütün dönemlerin tatil günleri ve adları: Map "2027-01-01" → "Yılbaşı". Adı bilinmiyorsa "Tatil". */
export function holidayNames(terms) {
  const out = new Map();
  for (const t of terms ?? []) for (const h of t.holidays ?? []) for (const d of holidayDays([h])) out.set(d, h.name || FIXED_DAYS[d.slice(5)] || 'Tatil');
  return out;
}

/** Haftalık saatlerden dönemin gelecekteki oturumları; tatile düşenler ayrı listede. */
export function expandSchedule(slots, term, from = Date.now()) {
  const sessions = [];
  const holidays = [];
  if (!term?.startDate || !term?.endDate) return { sessions, holidays };
  const off = holidayDays(term.holidays);
  for (let d = utcDay(term.startDate); d <= utcDay(term.endDate); d += DAY_MS) {
    const date = isoOf(d);
    const wd = ((new Date(d).getUTCDay() + 6) % 7) + 1;
    for (const s of slots) {
      if (Number(s.day) !== wd || !/^\d\d:\d\d$/.test(s.start ?? '')) continue;
      const startAt = Date.parse(`${date}T${s.start}:00+03:00`);
      if (startAt <= from) continue;
      (off.has(date) ? holidays : sessions).push({ date, start: s.start, end: s.end, roomId: s.roomId, startAt });
    }
  }
  sessions.sort((a, b) => a.startAt - b.startAt);
  return { sessions, holidays };
}

/** "2027-02-15" → "15 Şubat". */
export const shortDate = (iso) => dayShort.format(Date.parse(`${iso}T12:00:00+03:00`));
export const termWeeks = (t) => (t?.startDate && t?.endDate ? Math.ceil((utcDay(t.endDate) - utcDay(t.startDate) + DAY_MS) / (7 * DAY_MS)) : 0);

// editEvent'in ret sebepleri.
export const EDIT_REASONS = {
  started: 'Yoklaması açılmış oturum taşınamaz.',
  past: 'Geçmiş bir saate taşınamaz.',
  'makeup.past': 'Telafi geçmiş bir saatte olamaz.',
  range: 'Bitiş başlangıçtan sonra olmalı; oturum en çok 8 saat.',
  'makeup.range': 'Telafinin bitişi başlangıcından sonra olmalı; en çok 8 saat.',
  far: 'Tarih bir yıldan ileride olamaz.',
  room: 'Sınıf bulunamadı.',
  taken: 'Bu oturumda yoklama kaydı var; iptal edilemez, yoklama listesinden düzelt.',
  closed: 'Oturum kapanmış ya da zaten iptal edilmiş.',
  exists: 'Bu dersin aynı saatte bir telafisi zaten var.',
  overlap: 'Bu saat dersin başka bir oturumuyla çakışıyor.',
  role: 'Bu dersi yönetme yetkin yok.',
  course: 'Ders bulunamadı.',
  event: 'Oturum bulunamadı.',
};
export const editError = (e) => EDIT_REASONS[e.reason] ?? errorText(e, 'Kaydedilemedi');

/** Zaman damgası → İstanbul'da "2026-12-17" ve "13:00". */
export const localParts = (t) => ({ date: isoDay(t), time: hm.format(ms(t)) });

// provisionDevice'ın ve kartın ret sebepleri.
export const DEVICE_REASONS = {
  'no-taken': 'Bu numara başka bir cihazda. Etiketteki numarayı kontrol et.',
  kv: 'Kartın anahtar sürümü kayıtlıdan eski; yeniden dene.',
  account: 'Bu cihaz kimliği başka bir hesaba ait.',
  inst: 'Bu cihaz başka bir kuruma kurulu.',
  role: 'Cihaz kurmak için kurum yöneticisi olmalısın.',
  'format:no': 'Numara 1 ile 999 arasında olmalı.',
  'format:key': 'Karttan anahtar okunamadı.',
  'format:deviceId': 'Kartın kimliği okunamadı.',
  'serial-timeout': 'Kart cevap vermedi. Kabloyu ve portu kontrol edip yeniden bağlan.',
  'serial-closed': 'Kart bağlantısı koptu. Kabloyu tak, yeniden bağlan.',
  verify: 'Kart yeni ağ adını göstermiyor.',
};
// Tarayıcının port hataları (DOMException.name).
const PORT_ERRORS = {
  NotFoundError: 'Kart seçilmedi. Listede görünmüyorsa kabloyu değiştir; bazı kablolar yalnız şarj eder.',
  NetworkError: 'Kart açılamadı. Onu kullanan başka bir program ya da sekme varsa kapatıp yeniden dene.',
  InvalidStateError: 'Kart açılamadı. Kabloyu çıkarıp tak, yeniden dene.',
  SecurityError: 'Tarayıcı USB izni vermedi. Site ayarlarından seri port iznini aç.',
};
export const deviceError = (e, fallback = 'Kart bağlanamadı') => DEVICE_REASONS[e.reason] ?? PORT_ERRORS[e.name] ?? errorText(e, fallback);

/**
 * Cihazın bilinen hâli. Cihaz internete çıkmaz: bilinen tek şey son yüklemedir. e: son yüklenen oturum (daha gelmediyse
 * undefined, yoksa null), p: onun hâli (phase). key, text ve tone çip içindir; place nerede olduğudur.
 */
export function deviceState(d, e, p) {
  if (d.enabled === false) return { key: 'off', text: 'Devre dışı', tone: 'bad', place: 'Yoklama alamaz' };
  if (!d.eventId) return { key: 'new', text: 'Hiç yüklenmedi', tone: '', place: 'Henüz derse gitmedi' };
  if (e === undefined) return null;
  // Taşınan ya da iptal edilen oturumun cihazları düşer; öğretmen yeniden yükler.
  const loaded = e?.status !== 'cancelled' && e?.deviceIds?.includes(d.id);
  if (loaded && p === 'live') return { key: 'live', text: 'Derste', tone: 'blue', live: true, place: `Şimdi ${roomOf(e) || 'derste'}` };
  if (loaded && p === 'soon') return { key: 'soon', text: 'Derse hazır', tone: 'ok', place: `Sırada ${roomOf(e) || 'ders var'}` };
  const place = !e ? 'Son dersi silinmiş' : e.status === 'cancelled' ? 'Yüklü ders iptal edildi' : p === 'done' ? `En son ${roomOf(e) || 'derste'}` : 'Yüklü ders değişti';
  return { key: 'idle', text: 'Boşta', tone: '', place };
}

/** "az önce", "3 dk önce", "bugün 09:12", "28 Aralık 14:05". */
export function ago(t, now = Date.now()) {
  const v = ms(t);
  if (v == null) return '—';
  const s = Math.max(0, Math.round((now - v) / 1000));
  if (s < 10) return 'az önce';
  if (s < 60) return `${s} sn önce`;
  if (s < 3600) return `${Math.round(s / 60)} dk önce`;
  if (isoDay(v) === isoDay(now)) return `bugün ${hm.format(v)}`;
  return `${dayShort.format(v)} ${hm.format(v)}`;
}
