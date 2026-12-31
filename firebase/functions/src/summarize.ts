// summarize (PROJE.md §3.4, §4.1): oturum sayıları ve öğrenci devam özetleri. Devam ve danışman ekranları
// binlerce yoklama kaydı okumaz, students/{sid}/courses/{courseId} özetini okur.
//
// Ne zaman: zamanlanmış closeDueEvents bitişi geçmiş oturumları kapatır ve özetler. Kapandıktan sonra gelen kayıt
// (makbuz 48 saat geçerli) ya da düzeltme yalnızca o öğrenciyi ve oturum sayılarını günceller. Açık oturumda
// her kayıtta özet hesaplanmaz; panelin canlı ekranı kayıtları kendisi sayar.
// Kapanışta özet yarıda kalırsa (hata, süre aşımı) oturumda summaryDue durur; closeDueEvents'in bir sonraki çalışması
// tamamlar. Tek kaydın özeti düşerse tetikleyici yeniden çağrılır (index.ts, retry).
//
// Durumlar (§4.1): status boşsa saatten: deviceTime ≤ startAt + lateAfterMin → present, sonrası → late.
// Elle düzeltme (status) saatin önüne geçer. Listede olup kaydı olmayan → absent; ama hiç cihaza yüklenmemiş ve hiç kaydı
// olmayan oturum yoklaması alınmamış sayılır (untaken): kimse absent olmaz, oturum özete girmez. Listede olmayan kayıt (listed: false)
// özete girmez, oturum sayılarında "unlisted" olur; "Derse ekle" listed: true yapınca girer.
// Devam oranı = (present + late) / (işlenen − excused). Devamsızlık hakkı = ⌊planlanan oturum × absenceLimitPct / 100⌋.

import { FieldValue, Timestamp, type DocumentData, type Firestore } from 'firebase-admin/firestore';

export type Status = 'present' | 'late' | 'absent' | 'excused';
const STATUSES: Status[] = ['present', 'late', 'absent', 'excused'];
const ms = (t: unknown) => (t instanceof Timestamp ? t.toMillis() : undefined);

/** Bir öğrencinin bir oturumdaki durumu. Kaydı yoksa ve listedeyse absent; listede değilse ve kaydı listed değilse null. */
export function classify(att: DocumentData | undefined, event: DocumentData, inRoster: boolean): Status | null {
  if (!att) return inRoster ? 'absent' : null;
  if (!inRoster && att.listed !== true) return null; // "Listede yok": özete girmez
  if (STATUSES.includes(att.status)) return att.status;
  const t = ms(att.deviceTime);
  const start = ms(event.startAt);
  if (t === undefined || start === undefined) return 'present';
  const late = (typeof event.lateAfterMin === 'number' ? event.lateAfterMin : 15) * 60_000;
  return t <= start + late ? 'present' : 'late';
}

export interface Counts {
  present: number;
  late: number;
  absent: number;
  excused: number;
  unlisted: number;
  roster: number;
}

/** Özet alanları, oturum başına durum haritasından türetilir. */
export function summaryFrom(sessions: Record<string, Status>, planned: number, absenceLimitPct: number) {
  const c = { present: 0, late: 0, absent: 0, excused: 0 };
  for (const s of Object.values(sessions)) c[s]++;
  const held = c.present + c.late + c.absent + c.excused;
  const counted = held - c.excused;
  const limit = Math.floor((planned * absenceLimitPct) / 100);
  return {
    ...c,
    held,
    planned,
    rate: counted > 0 ? Math.round(((c.present + c.late) / counted) * 1000) / 1000 : null,
    limit,
    absencesLeft: limit - c.absent,
  };
}

interface Ctx {
  inst: string;
  eventId: string;
  event: DocumentData;
  planned: number;
  absenceLimitPct: number;
}

async function context(db: Firestore, inst: string, eventId: string): Promise<Ctx | null> {
  const instRef = db.doc(`institutions/${inst}`);
  const [instSnap, evSnap] = await Promise.all([instRef.get(), instRef.collection('events').doc(eventId).get()]);
  const event = evSnap.data();
  if (!event || typeof event.courseId !== 'string' || event.status === 'cancelled') return null;
  // Dersin dönemdeki oturum sayısı (iptaller hariç): devamsızlık hakkının tabanı.
  const agg = await instRef.collection('events').where('courseId', '==', event.courseId).where('status', '!=', 'cancelled').count().get();
  const pct = instSnap.data()?.absenceLimitPct;
  return { inst, eventId, event, planned: agg.data().count, absenceLimitPct: typeof pct === 'number' ? pct : 30 };
}

const rosterOf = (event: DocumentData) => new Set<string>(Array.isArray(event.roster) ? event.roster : []);

/** Oturumun kayıtlarının bir okunuşu. */
interface Read {
  records: Map<string, DocumentData>;
  at: Timestamp;
  sids: string[]; // listedekiler ve kaydı olanlar
  untaken: boolean;
  /** Oturumun bu okumayla yazıldığı an; sayılar daha yeni bir okumadan geldiyse boş. */
  wroteAt?: Timestamp;
  /** Yoklaması alınmamış oturum bu okumayla alınmış sayıldı (ya da tersi): listedeki herkesin özeti değişir. */
  turned: boolean;
}

const recordsOf = (db: Firestore, ctx: Ctx) => db.collection(`institutions/${ctx.inst}/events/${ctx.eventId}/attendance`);

/**
 * Oturumun sayılarını bütün kayıtlarından yeniden hesaplar; oturum artık kapanmış değilse (silindi, iptal edildi) null.
 * Kilitlemez: ders çıkışında 50 telefon aynı anda makbuz gönderir, kayıtları da oturumu da kilitleyen işlemler birbirini
 * bekler. Oturumda daha yeni bir okumanın sayıları varsa (summarizedAt) yazılmaz; onlar bu değişikliği de içerir.
 */
async function writeCounts(db: Firestore, ctx: Ctx): Promise<Read | null> {
  const evRef = db.doc(`institutions/${ctx.inst}/events/${ctx.eventId}`);
  const atts = await recordsOf(db, ctx).get();
  const records = new Map(atts.docs.map((d) => [d.id, d.data()]));
  const at = atts.readTime;
  for (;;) {
    const snap = await evRef.get();
    const event = snap.data();
    if (event?.status !== 'closed') return null;
    const roster = rosterOf(event);
    const sids = [...new Set([...roster, ...records.keys()])];
    const before = event.untaken === true;
    if (event.summarizedAt instanceof Timestamp && event.summarizedAt > at) return { records, at, sids, untaken: before, turned: false };
    // Hiç cihaza yüklenmemiş ve tek kaydı olmayan oturumda yoklama alınmamıştır: listedekiler "Gelmedi" sayılmaz,
    // oturum özete girmez (untaken). Öğretmen elle kayıt girerse alınmış sayılır, kaydı olmayan "Gelmedi" olur.
    const untaken = !(Array.isArray(event.deviceIds) && event.deviceIds.length > 0) && records.size === 0;
    const counts: Counts = { present: 0, late: 0, absent: 0, excused: 0, unlisted: 0, roster: roster.size };
    if (!untaken) {
      for (const sid of sids) counts[classify(records.get(sid), event, roster.has(sid)) ?? 'unlisted']++;
      // Oturumun listesi başladıktan sonra değişmez; ders sürerken "Derse ekle" ile alınan öğrenci de sayılsın.
      counts.roster = counts.present + counts.late + counts.absent + counts.excused;
    }
    try {
      const turned = untaken !== before;
      const { writeTime } = await evRef.update(
        { counts, untaken: untaken ? true : FieldValue.delete(), summarizedAt: at, ...(turned && { summaryDue: true }) },
        { lastUpdateTime: snap.updateTime! },
      );
      return { records, at, sids, untaken, wroteAt: writeTime, turned };
    } catch (e) {
      if ((e as { code?: number }).code !== 9) throw e; // 9 FAILED_PRECONDITION: araya başka yazım girdi, yeniden bakılır
    }
  }
}

/**
 * Öğrencilerin ders özetinde bu oturumun durumunu yazar ve toplamları yeniden türetir. İşlem içinde: aynı öğrencinin iki
 * oturumu aynı anda özetlenirse biri ötekinin yazdığını ezmesin. records verilmezse kayıt da işlemde okunur: aynı
 * öğrencinin iki düzeltmesinden sonuncusu kalır.
 */
async function writeSummaries(db: Firestore, ctx: Ctx, sids: string[], untaken: boolean, records?: Read['records']): Promise<Status | null> {
  const instRef = db.doc(`institutions/${ctx.inst}`);
  const courseId = ctx.event.courseId as string;
  const roster = rosterOf(ctx.event);
  const refs = sids.map((sid) => instRef.collection('students').doc(sid).collection('courses').doc(courseId));
  return db.runTransaction(async (tx) => {
    const snaps = await tx.getAll(...refs, ...(records ? [] : sids.map((sid) => recordsOf(db, ctx).doc(sid))));
    let status: Status | null = null;
    sids.forEach((sid, j) => {
      const sessions = { ...((snaps[j].data()?.sessions ?? {}) as Record<string, Status>) };
      const att = records ? records.get(sid) : snaps[sids.length + j].data();
      status = untaken ? null : classify(att, ctx.event, roster.has(sid));
      if (!status && !(ctx.eventId in sessions)) return; // "Listede yok": almadığı dersin özeti açılmaz
      if (status) sessions[ctx.eventId] = status;
      else delete sessions[ctx.eventId]; // ör. listeden çıkarıldı ve kaydı yok
      tx.set(refs[j], {
        courseId,
        termId: ctx.event.termId ?? null,
        sessions,
        ...summaryFrom(sessions, ctx.planned, ctx.absenceLimitPct),
        updatedAt: Timestamp.now(),
      });
    });
    return status; // tek öğrenci için
  });
}

/**
 * Oturumdaki herkesin özeti. Kayıtlar kilitlenmez: kapanış ders çıkışına denk gelir, telefonlar o sırada makbuz gönderir.
 * Yazarken gelen kaydın tetikleyicisi özeti bizden önce yazmış, eski okuma onu ezmiş olabilir; değişenler yeniden yazılır.
 */
async function writeAllSummaries(db: Firestore, ctx: Ctx, r: Read): Promise<void> {
  for (let i = 0; i < r.sids.length; i += 200) await writeSummaries(db, ctx, r.sids.slice(i, i + 200), r.untaken, r.records);
  const again = await recordsOf(db, ctx).get();
  await Promise.all(again.docs.filter((d) => d.updateTime > r.at).map((d) => writeSummaries(db, ctx, [d.id], false)));
  // Herkes yazıldı. Bu arada oturuma başka yazım girdiyse işaret kalır: yarım kalan başka bir özetin olabilir, bir sonraki
  // çalışma baştan özetler. Alınmamış oturum yeni alınmış sayıldıysa da kalır: süren kapanış eski okumasıyla bu özetleri
  // silebilir.
  if (r.wroteAt && !r.turned) await clearDue(db, ctx, r.wroteAt);
}

async function clearDue(db: Firestore, ctx: Pick<Ctx, 'inst' | 'eventId'>, lastUpdateTime?: Timestamp): Promise<void> {
  try {
    await db.doc(`institutions/${ctx.inst}/events/${ctx.eventId}`).update({ summaryDue: FieldValue.delete() }, lastUpdateTime ? { lastUpdateTime } : {});
  } catch (e) {
    if (![5, 9].includes((e as { code?: number }).code!)) throw e; // 5 NOT_FOUND: silindi, 9: araya başka yazım girdi
  }
}

/** Kapanmış oturumu baştan özetler: sayılar ve listedeki (ya da listeye alınmış) her öğrencinin özeti. */
export async function summarizeEvent(db: Firestore, inst: string, eventId: string): Promise<void> {
  const ctx = await context(db, inst, eventId);
  const r = ctx && (await writeCounts(db, ctx));
  if (r) await writeAllSummaries(db, ctx, r);
  else await clearDue(db, { inst, eventId }); // kapanmış değil: özetlenecek bir şey yok
}

/** Kapanmış oturumda tek öğrencinin kaydı geldi ya da düzeltildi. */
export async function summarizeStudent(db: Firestore, inst: string, eventId: string, sid: string): Promise<Status | null> {
  // Açık oturumda her makbuz bu tetikleyiciyi çalıştırır; ucuz kontrolle hemen çık.
  const ev = await db.doc(`institutions/${inst}/events/${eventId}`).get();
  if (ev.data()?.status !== 'closed') return null;
  const ctx = await context(db, inst, eventId);
  const r = ctx && (await writeCounts(db, ctx));
  if (!r) return null;
  // Yoklaması alınmamış oturumda ilk kayıt: oturum artık alınmış, listedeki herkesin özeti yazılır.
  if (r.turned) await writeAllSummaries(db, ctx, r);
  return writeSummaries(db, ctx, [sid], r.untaken);
}

/**
 * Bitişi geçmiş, planlı ya da açık oturumları kapatır ve özetler; ardından yarıda kalmış özetleri tamamlar. Zamanlanmış
 * görev çağırır. Dönen: kapatılan oturum sayısı.
 */
export async function closeDueEvents(db: Firestore, now = Date.now(), limit = 200): Promise<number> {
  const due = await db
    .collectionGroup('events')
    .where('status', 'in', ['planned', 'open'])
    .where('endAt', '<', Timestamp.fromMillis(now))
    .limit(limit)
    .get();
  let closed = 0;
  for (const e of due.docs) {
    const inst = e.ref.parent.parent?.id;
    if (!inst || e.ref.parent.parent?.parent.id !== 'institutions') continue;
    try {
      // Önce kapanır (kapandıktan sonra gelen kayıt summarizeStudent'a düşsün), sonra özetlenir. Sorgudan beri iptal
      // edilmiş ya da taşınmış olabilir (editEvent): durum ve bitiş işlemde yeniden denetlenir.
      const done = await db.runTransaction(async (tx) => {
        const cur = (await tx.get(e.ref)).data();
        if (!cur || !['planned', 'open'].includes(cur.status) || (ms(cur.endAt) ?? now) >= now) return false;
        // Alınmamış oturum özetten önce de öyle görünsün: özet yarıda kalırsa ekranlar listeyi "Gelmedi" saymasın.
        const empty = !cur.deviceIds?.length && (await tx.get(e.ref.collection('attendance').limit(1))).empty;
        tx.update(e.ref, { status: 'closed', closedAt: Timestamp.fromMillis(now), summaryDue: true, ...(empty && { untaken: true }) });
        return true;
      });
      if (!done) continue;
      closed++;
      await summarizeEvent(db, inst, e.id);
    } catch (err) {
      // Bir oturumun hatası ötekileri durdurmaz; kapanmış ama özeti yarıda kalmışsa aşağıda yeniden denenir.
      console.error(`closeDueEvents: ${inst}/${e.id} kapatılamadı ya da özetlenemedi`, err);
    }
  }
  // Kapatmadan sonra: buradaki bir hata (ör. dizin henüz yok) yeni biten oturumların kapanmasını engellemesin.
  const left = await db.collectionGroup('events').where('summaryDue', '==', true).limit(limit).get();
  for (const e of left.docs) {
    const inst = e.ref.parent.parent?.id;
    if (!inst || e.ref.parent.parent?.parent.id !== 'institutions') continue;
    try {
      await summarizeEvent(db, inst, e.id);
    } catch (err) {
      console.error(`closeDueEvents: ${inst}/${e.id} özeti tamamlanamadı`, err);
    }
  }
  return closed;
}
