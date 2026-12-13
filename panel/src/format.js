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
