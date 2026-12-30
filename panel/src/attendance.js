// Yoklamanın kuralları ve sözleri: uygulamadaki lib/staff/data.dart ve event.dart ile aynı. Sunucudaki karşılığı
// functions/src/summarize.ts. Firebase'e bağlı değildir; testleri test/attendance.test.js.
import { ms } from './format.js';

export const STATUS = {
  present: { label: 'Burda', tone: 'ok' },
  late: { label: 'Geç', tone: 'late' },
  absent: { label: 'Gelmedi', tone: 'bad' },
  excused: { label: 'Mazeretli', tone: '' },
  unlisted: { label: 'Listede yok', tone: '' },
};

/** Cihaza yüklenmiş mi: kapanmışsa backend'in kararı (untaken), değilse oturuma cihaz bağlanmış mı. */
export function taken(e) {
  return e.status === 'closed' ? e.untaken !== true : (e.deviceIds?.length ?? 0) > 0;
}

/** Kaydı olan öğrencinin durumu. status boşsa cihazın saatinden hesaplanır. */
export function classify(att, event, inRoster) {
  if (!att) return inRoster && taken(event) ? 'absent' : null;
  if (!inRoster && att.listed !== true) return 'unlisted';
  if (['present', 'late', 'absent', 'excused'].includes(att.status)) return att.status;
  const t = ms(att.deviceTime);
  const start = ms(event.startAt);
  if (t == null || start == null) return 'present';
  return t <= start + (event.lateAfterMin ?? 15) * 60_000 ? 'present' : 'late';
}

/** Yoklamanın açıldığı ve geç sayılmanın başladığı an (ms). */
export const openAt = (e) => ms(e.startAt) - (e.openBeforeMin ?? 10) * 60_000;
export const lateAt = (e) => ms(e.startAt) + (e.lateAfterMin ?? 15) * 60_000;

/** Oturumun şu anki hâli: cancelled, done, live, soon. */
export function phase(e, now = Date.now()) {
  if (e.status === 'cancelled') return 'cancelled';
  if (e.status === 'closed' || ms(e.endAt) <= now) return 'done';
  return now >= openAt(e) ? 'live' : 'soon';
}

/** Oturumun hâlinin sözü ve rengi: karo, takvim ve listelerde aynı. */
export function phaseWord(e, now = Date.now()) {
  const p = phase(e, now);
  if (p === 'live') return taken(e) ? { text: 'Canlı', tone: 'blue', live: true } : { text: 'Yüklenmedi', tone: 'late' };
  if (p === 'soon') return { text: 'Sırada', tone: 'blue' };
  if (p === 'cancelled') return { text: 'İptal', tone: '' };
  if (heldEvent(e)) return { text: 'Bitti', tone: 'ok' };
  // Sunucu biten dersi en çok 10 dakika içinde kapatır; o âna kadar elle alınmış yoklama buradan bilinmez.
  return { text: e.status === 'closed' ? 'Alınmadı' : 'Bitti', tone: '' };
}
/** Kayıtları okunmadan bilinen kadarıyla yoklama alınmış mı (listelerde). */
const heldEvent = (e) => taken(e) || (e.counts ? e.counts.present + e.counts.late + e.counts.excused > 0 : false);

export const cancelText = (e) => (!e.cancelReason ? '' : e.cancelReason === 'schedule' ? 'Programdan çıktı' : e.cancelReason);

export const noName = 'Adı yok';
/** Kimliği n-<numara> olan öğrencinin numarası (listede numarası yoksa). */
const noOf = (sid) => (sid.startsWith('n-') ? sid.slice(2) : '');
const byName = (a, b) => a.name.localeCompare(b.name, 'tr');

/** Bir oturumun satırları, sayıları ve istekleri. [now] yalnız yolda makbuzun 48 saatlik ömrü içindir. */
export function eventView({ event, attendance = [], enrollments = [], issued = [], requests = [] }, now = Date.now()) {
  // Yoklama alınmış sayılır mı: cihaz yüklü ya da en az bir kayıt var. Sunucu da kapanışta böyle sayar (untaken).
  const held = taken(event) || attendance.length > 0;
  const roster = new Set(event.roster ?? []);
  const byAtt = new Map(attendance.map((a) => [a.id, a]));
  const byEnr = new Map(enrollments.map((x) => [x.id, x]));
  const rows = [...new Set([...roster, ...byAtt.keys()])].map((sid) => {
    const att = byAtt.get(sid) ?? null;
    const enr = byEnr.get(sid);
    return {
      sid,
      att,
      name: enr?.name ?? att?.name ?? noName,
      no: String(enr?.no ?? att?.no ?? noOf(sid)),
      kind: enr?.kind ?? null,
      status: att ? classify(att, event, roster.has(sid)) : held ? 'absent' : null,
      // Cihazın kaydettiği an; elle açılan kayıtta geliş saati yoktur.
      seenAt: ms(att?.deviceTime),
      at: ms(att?.deviceTime) ?? ms(att?.editedAt),
      // Elle "Gelmedi"den sonra makbuzu gelen kayıtta eski sebep durur ama durum boştur: kayıt telefondandır.
      manual: att?.source === 'manual' || (att?.reason != null && att.status != null),
    };
  });
  const count = (s) => rows.filter((r) => r.status === s).length;
  const n = { present: count('present'), late: count('late'), excused: count('excused'), unlisted: count('unlisted') };
  // Kaydı olmayanlar ve elle "Gelmedi" yapılanlar.
  const missing = rows.filter((r) => !r.att || r.status === 'absent').sort(byName);
  // Yolda: cihaz makbuz verdi, telefon henüz göndermedi. Kimin olduğu bilinmez, kaydı olmayanlardan çok olamaz;
  // makbuz 48 saat geçerlidir.
  const sent = new Set(attendance.map((a) => a.phoneKeyId).filter(Boolean));
  const waiting = now > ms(event.endAt) + 48 * 3600_000 ? 0 : Math.min(issued.filter((k) => !sent.has(k)).length, missing.filter((r) => !r.att).length);
  const came = n.present + n.late;
  // Ders sürerken derse eklenenler de sayılır: sunucu başlamış oturumun listesini yenilemez.
  const total = rows.length - n.unlisted;
  const bySid = new Map(rows.map((r) => [r.sid, r]));
  return {
    held,
    rows,
    ...n,
    came,
    total,
    waiting,
    missing,
    absent: missing.length - waiting,
    unlistedRows: rows.filter((r) => r.status === 'unlisted'),
    manual: rows.filter((r) => r.manual).length,
    rate: total - n.excused > 0 ? came / (total - n.excused) : null,
    // Öğretmene bildir: açıklar önce, aynı grupta eskisi üstte.
    requests: requests
      .map((q) => {
        const row = bySid.get(q.id) ?? null;
        return { ...q, sid: q.id, row, open: q.status === 'open', name: row?.name ?? noName, no: row?.no ?? noOf(q.id), at: ms(q.createdAt) };
      })
      .sort((a, b) => (a.open === b.open ? (a.at ?? 9e15) - (b.at ?? 9e15) : a.open ? -1 : 1)),
  };
}

/** Kaydı olmayanların adı: ders sürerken "Henüz yok", bitince "Gelmedi"; yolda makbuz varken kimin olduğu bilinmez. */
export const missingLabel = (view, p) => (view.waiting > 0 || (p === 'done' && !view.held) ? 'Kayıt yok' : p === 'done' ? 'Gelmedi' : 'Henüz yok');

/** Satırın durumu. Kesin olmayan söz (Henüz yok, Kayıt yok) renksizdir; başlamamış ve iptal derste söz yazılmaz. */
export function rowWord(view, r, p) {
  if (r.att) return { text: STATUS[r.status].label, tone: STATUS[r.status].tone };
  if (p === 'soon' || p === 'cancelled') return null;
  const text = missingLabel(view, p);
  return { text, tone: text === 'Gelmedi' ? 'bad' : '' };
}

export const REASONS = ['Telefonu yanında değildi', 'Cihaz sorunu', 'Belgeli mazeret', 'Diğer'];

// Öğretmene bildir seçenekleri (uygulamadaki requestReasons) ve düzeltme kutusunun bu seçeneğe göre ilk değerleri.
export const REQUEST_REASONS = { 'cannot-connect': 'Sınıftayım, bağlanamadım', 'wrong-record': 'Kaydım yanlış görünüyor', excuse: 'Mazeretim var' };
export const REQUEST_FIX = { 'cannot-connect': ['present', 'Cihaz sorunu'], excuse: ['excused', 'Belgeli mazeret'], 'wrong-record': [null, null] };
