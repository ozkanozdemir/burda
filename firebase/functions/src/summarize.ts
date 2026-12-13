// summarize (PROJE.md §3.4, §4.1): oturum sayıları ve öğrenci devam özetleri. Devam ve danışman ekranları
// binlerce yoklama kaydı okumaz, students/{sid}/courses/{courseId} özetini okur.
//
// Ne zaman: zamanlanmış closeDueEvents bitişi geçmiş oturumları kapatır ve özetler. Kapandıktan sonra gelen kayıt
// (makbuz 48 saat geçerli) ya da düzeltme yalnızca o öğrenciyi ve oturum sayılarını günceller. Açık oturumda
// her kayıtta özet hesaplanmaz; panelin canlı ekranı kayıtları kendisi sayar.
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

/** Oturumun sayılarını bütün kayıtlarından yeniden hesaplar. */
async function writeCounts(db: Firestore, ctx: Ctx): Promise<{ counts: Counts; byStudent: Map<string, Status> }> {
  const evRef = db.doc(`institutions/${ctx.inst}/events/${ctx.eventId}`);
  const atts = await evRef.collection('attendance').get();
  const roster = new Set<string>(Array.isArray(ctx.event.roster) ? ctx.event.roster : []);
  const byId = new Map(atts.docs.map((d) => [d.id, d.data()]));
  const counts: Counts = { present: 0, late: 0, absent: 0, excused: 0, unlisted: 0, roster: roster.size };
  const byStudent = new Map<string, Status>();
  // Hiç cihaza yüklenmemiş ve tek kaydı olmayan oturumda yoklama alınmamıştır: listedekiler "Gelmedi" sayılmaz,
  // oturum özete girmez (untaken). Öğretmen elle kayıt girerse alınmış sayılır, kaydı olmayan "Gelmedi" olur.
  const untaken = !(Array.isArray(ctx.event.deviceIds) && ctx.event.deviceIds.length > 0) && byId.size === 0;
  if (untaken) {
    await evRef.update({ counts, untaken: true, summarizedAt: Timestamp.now() });
    return { counts, byStudent };
  }
  for (const sid of new Set([...roster, ...byId.keys()])) {
    const s = classify(byId.get(sid), ctx.event, roster.has(sid));
    if (s) {
      counts[s]++;
      byStudent.set(sid, s);
    } else {
      counts.unlisted++;
    }
  }
  await evRef.update({ counts, untaken: FieldValue.delete(), summarizedAt: Timestamp.now() });
  return { counts, byStudent };
}

/** Öğrencilerin ders özetinde bu oturumun durumunu yazar ve toplamları yeniden türetir. */
async function writeSummaries(db: Firestore, ctx: Ctx, statuses: Map<string, Status | null>): Promise<void> {
  const courseId = ctx.event.courseId as string;
  const entries = [...statuses];
  for (let i = 0; i < entries.length; i += 200) {
    const chunk = entries.slice(i, i + 200);
    const refs = chunk.map(([sid]) => db.doc(`institutions/${ctx.inst}/students/${sid}/courses/${courseId}`));
    // Oku-yaz işlem içinde: aynı öğrencinin iki oturumu aynı anda özetlenirse biri ötekinin yazdığını ezmesin.
    await db.runTransaction(async (tx) => {
      const snaps = await tx.getAll(...refs);
      chunk.forEach(([, status], j) => {
        const sessions = { ...((snaps[j].data()?.sessions ?? {}) as Record<string, Status>) };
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
    });
  }
}

/** Kapanmış oturumu baştan özetler: sayılar ve listedeki (ya da listeye alınmış) her öğrencinin özeti. */
export async function summarizeEvent(db: Firestore, inst: string, eventId: string): Promise<Counts | null> {
  const ctx = await context(db, inst, eventId);
  if (!ctx) return null;
  const { counts, byStudent } = await writeCounts(db, ctx);
  await writeSummaries(db, ctx, byStudent);
  return counts;
}

/** Kapanmış oturumda tek öğrencinin kaydı geldi ya da düzeltildi. */
export async function summarizeStudent(db: Firestore, inst: string, eventId: string, sid: string): Promise<Status | null> {
  // Açık oturumda her makbuz bu tetikleyiciyi çalıştırır; ucuz kontrolle hemen çık.
  const ev = await db.doc(`institutions/${inst}/events/${eventId}`).get();
  if (ev.data()?.status !== 'closed') return null;
  const ctx = await context(db, inst, eventId);
  if (!ctx) return null;
  const { byStudent } = await writeCounts(db, ctx);
  const status = byStudent.get(sid) ?? null;
  // Yoklaması alınmamış oturumda ilk kayıt: oturum artık alınmış, listedeki herkesin özeti yazılır.
  await writeSummaries(db, ctx, ev.data()?.untaken === true ? byStudent : new Map([[sid, status]]));
  return status;
}

/** Bitişi geçmiş, planlı ya da açık oturumları kapatır ve özetler. Zamanlanmış görev çağırır. */
export async function closeDueEvents(db: Firestore, now = Date.now(), limit = 200): Promise<number> {
  const due = await db
    .collectionGroup('events')
    .where('status', 'in', ['planned', 'open'])
    .where('endAt', '<', Timestamp.fromMillis(now))
    .limit(limit)
    .get();
  for (const e of due.docs) {
    const inst = e.ref.parent.parent?.id;
    if (!inst || e.ref.parent.parent?.parent.id !== 'institutions') continue;
    // Önce kapanır (kapandıktan sonra gelen kayıt summarizeStudent'a düşsün), sonra özetlenir. Özetleme yarıda kalırsa
    // eski durumuna döner: bir sonraki çalışmada yeniden denenir. Bir oturumun hatası ötekileri durdurmaz.
    await e.ref.update({ status: 'closed', closedAt: Timestamp.fromMillis(now) });
    try {
      await summarizeEvent(db, inst, e.id);
    } catch (err) {
      await e.ref.update({ status: e.data().status, closedAt: FieldValue.delete() });
      console.error(`closeDueEvents: ${inst}/${e.id} özetlenemedi`, err);
    }
  }
  return due.size;
}

