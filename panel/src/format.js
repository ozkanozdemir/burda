// Biçimler ve yoklama durumu. Saatler Europe/Istanbul gösterilir (PROJE.md §4).
const TZ = 'Europe/Istanbul';

export const ms = (t) => (t && typeof t.toMillis === 'function' ? t.toMillis() : typeof t === 'number' ? t : null);

const fmt = (opts) => new Intl.DateTimeFormat('tr-TR', { timeZone: TZ, ...opts });
const hm = fmt({ hour: '2-digit', minute: '2-digit' });
const hms = fmt({ hour: '2-digit', minute: '2-digit', second: '2-digit' });
const dayLong = fmt({ weekday: 'long', day: 'numeric', month: 'long' });
const dayShort = fmt({ day: 'numeric', month: 'long' });
const ymd = fmt({ year: 'numeric', month: '2-digit', day: '2-digit' });

export const time = (t) => (ms(t) == null ? '' : hm.format(ms(t)));
export const timeSec = (t) => (ms(t) == null ? '' : hms.format(ms(t)));
export const dayName = (t) => dayLong.format(ms(t) ?? t);
export const dayMonth = (t) => dayShort.format(ms(t) ?? t);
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
  return s.length <= 7 ? s : `${s.slice(0, 4)}•••${s.slice(-3)}`;
}

export function initials(name) {
  const parts = String(name || '?').trim().split(/\s+/);
  const two = parts.length > 1 ? parts[0][0] + parts.at(-1)[0] : parts[0].slice(0, 2);
  return two.toLocaleUpperCase('tr-TR');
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

// ---------- yoklama durumu (functions/src/summarize.ts classify ile aynı kural) ----------
export const STATUS = {
  present: { label: 'Burda', chip: 'ok' },
  late: { label: 'Geç', chip: 'late' },
  absent: { label: 'Gelmedi', chip: 'bad' },
  excused: { label: 'Mazeretli', chip: '' },
  unlisted: { label: 'Listede yok', chip: '' },
};

/**
 * Oturumda yoklama alındı mı (functions/src/summarize.ts untaken): kapanmışsa backend'in kararı, değilse oturuma cihaz
 * yüklenmiş mi. Alınmamış oturumda kaydı olmayan "Gelmedi" sayılmaz.
 */
export function taken(e) {
  return e.status === 'closed' ? e.untaken !== true : (e.deviceIds?.length ?? 0) > 0;
}

/** Bir öğrencinin bu oturumdaki durumu. inRoster: oturumun listesinde mi. Kaydı yoksa ve yoklama alınmamışsa null. */
export function classify(att, event, inRoster) {
  if (!att) return inRoster && taken(event) ? 'absent' : null;
  if (!inRoster && att.listed !== true) return 'unlisted';
  if (['present', 'late', 'absent', 'excused'].includes(att.status)) return att.status;
  const t = ms(att.deviceTime);
  const start = ms(event.startAt);
  if (t == null || start == null) return 'present';
  const late = (typeof event.lateAfterMin === 'number' ? event.lateAfterMin : 15) * 60_000;
  return t <= start + late ? 'present' : 'late';
}

/** Oturumun şu anki hâli: cancelled, done, live, soon. */
export function phase(e, now = Date.now()) {
  if (e.status === 'cancelled') return 'cancelled';
  if (e.status === 'closed' || ms(e.endAt) <= now) return 'done';
  const open = ms(e.startAt) - (e.openBeforeMin ?? 10) * 60_000;
  return now >= open ? 'live' : 'soon';
}

export const REASONS = ['Telefonu yanında değildi', 'Cihaz sorunu', 'Belgeli mazeret', 'Diğer'];

// Öğretmene bildir seçenekleri (uygulamadaki requestReasons) ve düzeltme kutusunun bu seçeneğe göre ilk değerleri.
export const REQUEST_REASONS = { 'cannot-connect': 'Sınıftayım, bağlanamadım', 'wrong-record': 'Kaydım yanlış görünüyor', excuse: 'Mazeretim var' };
export const REQUEST_FIX = { 'cannot-connect': ['present', 'Cihaz sorunu'], excuse: ['excused', 'Belgeli mazeret'], 'wrong-record': [null, 'Diğer'] };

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
  taken: 'Bu oturumda yoklama kaydı var; iptal edilemez, yoklama listesinden düzeltin.',
  closed: 'Oturum kapanmış ya da zaten iptal edilmiş.',
  exists: 'Bu dersin aynı saatte bir telafisi zaten var.',
  overlap: 'Bu saat dersin başka bir oturumuyla çakışıyor.',
  role: 'Bu dersi yönetme yetkin yok.',
  course: 'Ders bulunamadı.',
  event: 'Oturum bulunamadı.',
};
export const editError = (e) => EDIT_REASONS[e.reason] ?? `Kaydedilemedi (${e.reason ?? e.code ?? e.message}).`;

/** Zaman damgası → İstanbul'da "2026-12-17" ve "13:00". */
export const localParts = (t) => ({ date: isoDay(t), time: hm.format(ms(t)) });

// provisionDevice'ın ve kartın ret sebepleri.
export const DEVICE_REASONS = {
  'no-taken': 'Bu numara başka bir cihazda. Etiketteki numarayı kontrol edin.',
  kv: 'Kartın anahtar sürümü kayıtlıdan eski; yeniden deneyin.',
  account: 'Bu cihaz kimliği başka bir hesaba ait.',
  inst: 'Bu cihaz başka bir kuruma kurulu.',
  role: 'Cihaz kurmak için kurum yöneticisi olmalısınız.',
  'format:no': 'Numara 1 ile 999 arasında olmalı.',
  'format:key': 'Karttan anahtar okunamadı.',
  'format:deviceId': 'Kartın kimliği okunamadı.',
  'serial-timeout': 'Kart cevap vermedi. Kabloyu ve portu kontrol edip yeniden bağlanın.',
  'serial-closed': 'Kart bağlantısı koptu. Yeniden bağlanın.',
};
export const deviceError = (e) => DEVICE_REASONS[e.reason] ?? (e.name === 'NotFoundError' ? 'Port seçilmedi.' : `Olmadı (${e.reason ?? e.code ?? e.message}).`);

/** "3 dk önce", "dün 14:05" gibi. */
export function ago(t, now = Date.now()) {
  const v = ms(t);
  if (v == null) return '—';
  const s = Math.max(0, Math.round((now - v) / 1000));
  if (s < 60) return `${s} sn önce`;
  if (s < 3600) return `${Math.round(s / 60)} dk önce`;
  if (isoDay(v) === isoDay(now)) return `bugün ${hm.format(v)}`;
  return `${dayShort.format(v)} ${hm.format(v)}`;
}
