import { initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';
import { onDocumentWritten } from 'firebase-functions/v2/firestore';
import { onSchedule } from 'firebase-functions/v2/scheduler';
import { HttpsError, onCall } from 'firebase-functions/v2/https';
import { logger } from 'firebase-functions/v2';

import { submitCheckinCore } from './checkin.js';
import { changedUids, refreshClaims } from './claims.js';
import { CheckinError } from './receipt.js';
import { claimStudentNoCore } from './student.js';
import { registerPhoneCore, removePhoneCore } from './phone.js';
import { provisionDeviceCore, syncDeviceNetwork, unlinkStudentAccountCore } from './admin.js';
import * as plan from './plan.js';
import { deviceLoadedCore, deviceTicketCore, todayCore } from './ticket.js';
import { editEventCore } from './schedule.js';
import { inviteMemberCore, leaveCourses } from './members.js';
import { closeDueEvents, summarizeStudent } from './summarize.js';

initializeApp();

// Firestore europe-west3'te; Function da orada çalışır.
const region = 'europe-west3';

type Caller = { uid: string; token: Record<string, unknown> };

/** Callable sarmalayıcı: çağıranı çıkarır, iş hatasını sebebiyle HttpsError'a çevirir (details.reason). */
const callable = <T>(core: (caller: Caller | undefined, data: unknown) => Promise<T>) =>
  onCall({ region }, async (req) => {
    try {
      const caller = req.auth ? { uid: req.auth.uid, token: req.auth.token as Record<string, unknown> } : undefined;
      return await core(caller, req.data);
    } catch (e) {
      if (e instanceof CheckinError) throw new HttpsError(e.code, e.reason, { ...e.extra, reason: e.reason });
      throw e;
    }
  });

/**
 * Uygulamanın cihazdan aldığı makbuzu doğrular ve yoklamayı yazar (PROJE.md §3.3, K17).
 * İstek: { receipt }. Cevap: { status: "ok" | "unlisted" | "already", recordedAt }.
 */
export const submitCheckin = callable((c, d) => submitCheckinCore(getFirestore(), c, d));

/**
 * Uygulamada yazılan öğrenci numarasını hesaba bağlar, kayıt yoksa açar (PROJE.md §3.3, K1).
 * İstek: { inst, no, departmentId? }. Cevap: { status: "linked" | "created" | "already", sid, otherAccounts }.
 * Claim'ler hemen yazılır; uygulama ardından belirteci tazeler (getIdToken(true)).
 */
export const claimStudentNo = callable((c, d) => claimStudentNoCore(getFirestore(), getAuth(), c, d));

/**
 * Telefonun açık anahtarını öğrenciye kaydeder (PROJE.md §3.3).
 * İstek: { pubKey (65 baytlık nokta ya da 91 baytlık SPKI, base64), label? }. Cevap: { status, keyId, phones }.
 */
export const registerPhone = callable((c, d) => registerPhoneCore(getFirestore(), c, d));

/**
 * Telefonu kaldırır; bu andan sonraki makbuzları reddedilir. Öğrenci: { keyId }.
 * Kurum ya da bölüm yöneticisi: { inst, sid, keyId }. Cevap: { status: "removed" | "already", phones }.
 */
export const removePhone = callable((c, d) => removePhoneCore(getFirestore(), c, d));

/**
 * Cihazı kurar ya da anahtarını yeniler (PROJE.md §3.4, §3.5). Kurum yöneticisi çağırır.
 * İstek: { inst, deviceId, key, kv, no }. Cevap: { deviceId, kv, no, ssid, psk, email, password, status }.
 */
export const provisionDevice = callable((c, d) => provisionDeviceCore(getFirestore(), getAuth(), c, d));

/**
 * Bugünün dersleri (src/ticket.ts). İstek: { inst }. Cevap: { teach, attend }: öğretmenin cihaza yükleyebileceği
 * oturumlar ve öğrencinin listesinde olduğu oturumlar; her birinde yüklenmiş cihazların ağ adı ve şifresi.
 */
export const today = callable((c, d) => todayCore(getFirestore(), c, d));

/**
 * Öğretmenin "Cihaza yükle"si: numaradaki cihaz için imzalı bilet döner, oturuma yazmaz (src/ticket.ts).
 * İstek: { inst, eventId, deviceNo, force? }. Cevap: { eventId, device: { deviceId, no, ssid, psk }, ticket }.
 * Cihaz bitmemiş başka bir oturuma yüklüyse force olmadan busy döner (details: o oturum).
 */
export const deviceTicket = callable((c, d) => deviceTicketCore(getFirestore(), c, d));

/**
 * Yükleme onayı: cihazın imzalı onayını doğrular, cihazı oturuma ekler (src/ticket.ts). Öğrencinin düğmesi ancak bundan
 * sonra açılır. İstek: { inst, eventId, deviceId, issuedAt, proof }. Cevap: { deviceIds }.
 */
export const deviceLoaded = callable((c, d) => deviceLoadedCore(getFirestore(), c, d));

/** Hesabı öğrenciden ayırır (yanlış numara). İstek: { inst, sid, uid }. */
export const unlinkStudentAccount = callable((c, d) => unlinkStudentAccountCore(getFirestore(), getAuth(), c, d));

/**
 * Tek oturumu taşır ya da iptal eder, telafi ya da ek oturum açar (PROJE.md §3.5 "Oturumu düzenle"). Haftalık programa dokunmaz.
 * İstek: { inst, action: "move" | "cancel" | "add", eventId?, courseId?, date, start, end, roomId?, reason?, makeup? }.
 * Cevap: { eventId?, makeupId? }.
 */
export const editEvent = callable((c, d) => editEventCore(getFirestore(), c, d));

/**
 * Kurum yöneticisi e-postayla kişi ekler; hesabı yoksa şifresiz açılır (PROJE.md §3.5 Ayarlar, K6).
 * İstek: { inst, email, name?, roles, departmentIds? }. Cevap: { uid, created }; created: kişiye şifre bağlantısı gerekiyor.
 * Kişi zaten kurumdaysa "member", hesabı başka kurumdaysa "other-inst" ile reddedilir.
 */
export const inviteMember = callable((c, d) => inviteMemberCore(getFirestore(), getAuth(), c, d));

// ---------- setClaims (PROJE.md §3.4) ----------
// Kurallar ve submitCheckin kimliği custom claim'lerden okur. Kaynak belgelerden biri değişince
// o hesabın claim'leri baştan hesaplanır (src/claims.ts).

async function refresh(uid: string, inst?: string) {
  const r = await refreshClaims(getFirestore(), getAuth(), uid, inst);
  if (r !== 'unchanged') logger.info('setClaims', { uid, inst, result: r });
}

/** Sistem yöneticisi eklendi ya da çıkarıldı. */
export const setClaimsAdmin = onDocumentWritten({ document: 'admins/{uid}', region }, (e) => refresh(e.params.uid));

/** Panel kullanıcısının rolleri ya da bölümleri değişti. Öğretmenliği bittiyse derslerinden de çıkar. */
export const setClaimsMember = onDocumentWritten({ document: 'institutions/{inst}/members/{uid}', region }, async (e) => {
  const { inst, uid } = e.params;
  try {
    await refresh(uid, inst);
  } finally {
    // Claim yazılamasa da çalışır; yetkiyi kapatan claim olduğu için önce o.
    const n = await leaveCourses(getFirestore(), inst, uid, e.data?.before.data(), e.data?.after.data());
    if (n) logger.info('leaveCourses', { inst, uid, courses: n });
  }
});

/** Öğrenciye hesap bağlandı ya da çıkarıldı (authUids). */
export const setClaimsStudent = onDocumentWritten({ document: 'institutions/{inst}/students/{sid}', region }, async (e) => {
  const uids = changedUids(e.data?.before.data()?.authUids, e.data?.after.data()?.authUids);
  for (const uid of uids) await refresh(uid, e.params.inst);
});

/**
 * Cihaz eklendi, kaldırıldı ya da devre dışı bırakıldı: claim'i ve uygulamalara inen ağı güncellenir. Cihazın Auth uid'i
 * cihaz kimliğidir.
 */
export const setClaimsDevice = onDocumentWritten({ document: 'institutions/{inst}/devices/{deviceId}', region }, async (e) => {
  const before = e.data?.before.data();
  const after = e.data?.after.data();
  if (before && after && before.enabled === after.enabled) return; // durum bildirimi, claim'i ve ağı etkilemez
  // Claim önce: kapatılan cihazın yetkisi hemen düşsün. Biri düşerse öteki yine yapılır.
  try {
    await refresh(e.params.deviceId, e.params.inst);
  } finally {
    await syncDeviceNetwork(getFirestore(), e.params.inst, e.params.deviceId);
  }
});

// ---------- planEvents ve buildRoster (PROJE.md §3.4, §4) ----------

const same = (a: unknown, b: unknown) => JSON.stringify(a ?? null) === JSON.stringify(b ?? null);

/** Ders eklendi, programı, sınıfı ya da dönemi değişti: gelecekteki oturumlar yeniden planlanır. */
export const planEvents = onDocumentWritten({ document: 'institutions/{inst}/courses/{courseId}', region }, async (e) => {
  if (!plan.planFieldsChanged(e.data?.before.data(), e.data?.after.data())) return; // ör. yalnızca activeCount
  const r = await plan.planCourse(getFirestore(), e.params.inst, e.params.courseId);
  logger.info('planEvents', { ...e.params, ...r });
});

/** Dönemin tarihleri ya da tatilleri değişti: o dönemin bütün dersleri yeniden planlanır. */
export const planEventsTerm = onDocumentWritten({ document: 'institutions/{inst}/terms/{termId}', region, timeoutSeconds: 540 }, async (e) => {
  const b = e.data?.before.data();
  const a = e.data?.after.data();
  if (b && a && same(b.startDate, a.startDate) && same(b.endDate, a.endDate) && same(b.holidays, a.holidays)) return;
  const db = getFirestore();
  const courses = await db.collection(`institutions/${e.params.inst}/courses`).where('termId', '==', e.params.termId).get();
  const failed = await plan.planCourses(db, e.params.inst, courses.docs.map((c) => c.id));
  logger.info('planEventsTerm', { ...e.params, courses: courses.size, failed });
});

/** Kurumun yoklama varsayılanı değişti: kuralını kurumdan alan derslerin oturumları yeni kuralı alır. */
export const planEventsInstitution = onDocumentWritten({ document: 'institutions/{inst}', region, timeoutSeconds: 540 }, async (e) => {
  const b = e.data?.before.data()?.defaults;
  const a = e.data?.after.data()?.defaults;
  if (same(b?.openBeforeMin, a?.openBeforeMin) && same(b?.lateAfterMin, a?.lateAfterMin)) return;
  const db = getFirestore();
  const courses = await plan.coursesOnDefaults(db, e.params.inst);
  const failed = await plan.planCourses(db, e.params.inst, courses);
  logger.info('planEventsInstitution', { ...e.params, courses: courses.length, failed });
});

/** Dersin öğrenci listesi değişti: gelecekteki oturumların katılımcı listesi yeniden yazılır. */
export const buildRoster = onDocumentWritten({ document: 'institutions/{inst}/courses/{courseId}/enrollments/{sid}', region }, async (e) => {
  if (same(e.data?.before.data()?.status, e.data?.after.data()?.status)) return; // ad, işaret gibi değişiklikler listeyi etkilemez
  // Silinen kaydın yazılma anı yoktur (updateTime boş): liste her zaman yeniden okunur.
  const n = await plan.buildRoster(getFirestore(), e.params.inst, e.params.courseId, Date.now(), e.data?.after.updateTime);
  if (n !== null) logger.info('buildRoster', { ...e.params, events: n });
});

// ---------- summarize (PROJE.md §3.4, §4.1) ----------

/**
 * Bitişi geçmiş oturumları kapatır; sayıları ve öğrencilerin devam özetlerini yazar. Yarıda kalanı sonraki çalışma
 * tamamlar, ama en az 10 dakika sonra: varsayılan 60 saniye aynı saatte biten yüzlerce derse yetmeyebilir.
 */
export const closeEvents = onSchedule({ schedule: 'every 10 minutes', region, timeZone: 'Europe/Istanbul', timeoutSeconds: 180 }, async () => {
  const n = await closeDueEvents(getFirestore());
  if (n) logger.info('closeEvents', { closed: n });
});

/**
 * Kapanmış oturuma kayıt geldi (makbuz 48 saat geçerli) ya da düzeltildi: o öğrencinin özeti güncellenir. Hata alırsa ya da
 * süresi dolarsa 24 saat boyunca yeniden çağrılır; her çağrı kayıtları baştan okuduğu için tekrarı zararsızdır.
 */
export const summarize = onDocumentWritten({ document: 'institutions/{inst}/events/{eventId}/attendance/{sid}', region, retry: true }, async (e) => {
  const s = await summarizeStudent(getFirestore(), e.params.inst, e.params.eventId, e.params.sid);
  if (s) logger.info('summarize', { ...e.params, status: s });
});
