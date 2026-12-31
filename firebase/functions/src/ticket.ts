// Cihaza yükleme ve bugünün dersleri (PROJE.md §3.3 "Cihaza yükle").
// Cihaz sınıfa bağlı değil: IT her cihaza numara verir (etiket ve ağ adı burda-007). Öğretmen dersten önce bir cihaz
// alır, açar, uygulamada dersini ve etiketteki numarayı seçer. Cihazın interneti yok; telefon internetteyken
// deviceTicket'tan imzalı oturum bilgisini (bilet) alır, cihazın ağına geçip POST /api/event ile verir.
// Cihaz bileti kendi anahtarıyla doğrular ve kabul edince imzalı bir onay (proof) döner. Telefon internete dönünce onayı
// deviceLoaded'a verir; backend imzayı doğrular ve cihazı ancak o zaman oturuma ekler (deviceIds; submitCheckin buna
// bakar, öğrencinin düğmesi buna göre açılır). Bilet almak oturuma bir şey yazmaz.
//   bilet: msg = "evt1|kv|deviceId|eventId|startAt|endAt|issuedAt"   (saatler epoch ms)
//          tag = base64(HMAC-SHA256(K_cihaz, msg))
//   onay:  proof = base64(HMAC-SHA256(K_cihaz, "ok1|kv|deviceId|eventId|issuedAt"))
// "evt1|" ve "ok1|" önekleri makbuzdaki K_ders türetmesinden ("event|" + eventId) ve birbirinden ayrıdır.
// firmware/src/token.cpp aynı tanımı kullanır.

import { createHmac, timingSafeEqual } from 'node:crypto';

import {
  FieldValue,
  Timestamp,
  type DocumentData,
  type DocumentReference,
  type Firestore,
  type Query,
  type QueryDocumentSnapshot,
} from 'firebase-admin/firestore';

import type { Caller } from './checkin.js';
import { DEFAULT_OPEN_BEFORE_MIN } from './checkin.js';
import { TZ_OFFSET_MIN } from './plan.js';
import { CheckinError as ApiError } from './receipt.js';

export interface Ticket {
  v: 1;
  kv: number;
  deviceId: string;
  eventId: string;
  startAt: number;
  endAt: number;
  issuedAt: number;
  tag: string;
}

/** Cihazın yoklama ağı. Şifre network/current'ta yoksa null (uygulama kendi ayarını kullanır). */
export interface DeviceNet {
  deviceId: string;
  no: number | null;
  ssid: string | null;
  psk: string | null;
}

export interface TodayEvent {
  id: string;
  title: string | null;
  courseId: string | null;
  /** Dersin kodu, ör. "TÜR 101"; alan eklenmeden önce açılmış oturumda null. */
  code: string | null;
  roomId: string | null;
  kind: string | null;
  startAt: number;
  endAt: number;
  /** Yoklama bu andan itibaren verilebilir (startAt − openBeforeMin). */
  openAt: number;
  /** Bu oturuma yüklenmiş cihazlar. */
  devices: DeviceNet[];
}

/** Cihazın yükleme onayı: biletin issuedAt'iyle, cihazın güncel anahtarıyla. */
export function loadProof(deviceKey: Buffer, p: { kv: number; deviceId: string; eventId: string; issuedAt: number }): string {
  return createHmac('sha256', deviceKey).update(['ok1', p.kv, p.deviceId, p.eventId, p.issuedAt].join('|')).digest('base64');
}

export function ticketTag(deviceKey: Buffer, t: Omit<Ticket, 'tag' | 'v'>): string {
  const msg = ['evt1', t.kv, t.deviceId, t.eventId, t.startAt, t.endAt, t.issuedAt].join('|');
  return createHmac('sha256', deviceKey).update(msg).digest('base64');
}

const ID = /^[A-Za-z0-9_-]{1,100}$/;
const DAY = 86_400_000;
const STAFF = new Set(['inst_admin', 'dept_admin', 'instructor']);
const ms = (t: unknown): number | undefined => (t instanceof Timestamp ? t.toMillis() : undefined);
const list = (x: unknown): string[] => (Array.isArray(x) ? x.filter((v): v is string => typeof v === 'string') : []);

function instOf(d: Record<string, unknown>): string {
  if (typeof d.inst !== 'string' || !ID.test(d.inst)) throw new ApiError('format:inst', 'invalid-argument');
  return d.inst;
}

const isStaff = (c: Caller, inst: string) => c.token.admin === true || (c.token.inst === inst && list(c.token.roles).some((r) => STAFF.has(r)));

/** Bu hesap bu oturumu cihaza yükleyebilir mi: dersin öğretmeni, bölümün ya da kurumun yöneticisi. */
export function canLoad(c: Caller, inst: string, e: DocumentData): boolean {
  if (c.token.admin === true) return true;
  if (c.token.inst !== inst) return false;
  const roles = list(c.token.roles);
  if (roles.includes('inst_admin')) return true;
  if (roles.includes('dept_admin') && list(c.token.depts).includes(String(e.departmentId))) return true;
  return roles.includes('instructor') && list(e.instructorUids).includes(c.uid);
}

/** Cihazların ağ adı ve şifresi: network/current (panel ve provisionDevice yazar), yoksa cihaz belgesi. */
async function nets(instRef: DocumentReference, deviceIds: string[]): Promise<Map<string, DeviceNet & { doc?: DocumentData }>> {
  const [devices, network] = await Promise.all([
    Promise.all(deviceIds.map((id) => instRef.collection('devices').doc(id).get())),
    instRef.collection('network').doc('current').get(),
  ]);
  const aps = (Array.isArray(network.data()?.aps) ? network.data()!.aps : []) as { deviceId?: string; ssid?: string; psk?: string }[];
  const out = new Map<string, DeviceNet & { doc?: DocumentData }>();
  deviceIds.forEach((id, i) => {
    const doc = devices[i].data();
    const ap = aps.find((a) => a.deviceId === id);
    out.set(id, {
      deviceId: id,
      no: typeof doc?.no === 'number' ? doc.no : null,
      ssid: ap?.ssid ?? (typeof doc?.ssid === 'string' ? doc.ssid : null),
      psk: ap?.psk ?? null,
      doc,
    });
  });
  return out;
}

const plain = ({ doc: _doc, ...n }: DeviceNet & { doc?: DocumentData }): DeviceNet => n;

const openAtOf = (e: DocumentData) =>
  (ms(e.startAt) ?? 0) - (typeof e.openBeforeMin === 'number' ? e.openBeforeMin : DEFAULT_OPEN_BEFORE_MIN) * 60_000;

/**
 * Cihazın şu an tuttuğu öteki oturum: deviceLoaded'ın cihaz belgesine yazdığı son yükleme (eventId), bitmemişse. İptal
 * edilmiş de olabilir. Cihaz tek oturum tutar; yeni yükleme öncekinin yerine geçer, önceki oturumun öğrencileri o cihazdan artık
 * makbuz alamaz.
 */
async function heldOther(instRef: DocumentReference, device: DocumentData | undefined, eventId: string, now: number) {
  const held = device?.eventId;
  if (typeof held !== 'string' || held === eventId || !ID.test(held)) return null;
  const snap = await instRef.collection('events').doc(held).get();
  const e = snap.data();
  if (!e || (ms(e.endAt) ?? 0) <= now) return null;
  return snap;
}

/**
 * Bugünün (İstanbul) bitmemiş, iptal edilmemiş oturumları. İstek: { inst, deviceNo? }.
 * Cevap: { teach: öğretmenin/yöneticinin cihaza yükleyebileceği oturumlar, attend: öğrencinin listesinde olduğu oturumlar,
 *         device?: deviceNo verildiyse o cihazın ağı (listede olmayan öğrenci etiketteki numarayla bağlanır; yoksa null) }.
 * Her oturumda yüklenmiş cihazların ağ adı ve şifresi gelir: öğrencinin telefonu hangi ağa geçeceğini buradan bilir.
 */
export async function todayCore(
  db: Firestore,
  caller: Caller | undefined,
  data: unknown,
  now = Date.now(),
): Promise<{ teach: TodayEvent[]; attend: TodayEvent[]; device?: DeviceNet | null }> {
  if (!caller) throw new ApiError('auth', 'unauthenticated');
  const d = (data ?? {}) as Record<string, unknown>;
  const inst = instOf(d);
  const deviceNo = d.deviceNo;
  if (deviceNo !== undefined && (!Number.isInteger(deviceNo) || (deviceNo as number) < 1 || (deviceNo as number) > 999)) {
    throw new ApiError('format:deviceNo', 'invalid-argument');
  }
  const staff = isStaff(caller, inst);
  const sid = caller.token.inst === inst && list(caller.token.roles).includes('student') ? caller.token.sid : undefined;
  if (!staff && typeof sid !== 'string') throw new ApiError('role', 'permission-denied');

  const instRef = db.doc(`institutions/${inst}`);
  const off = TZ_OFFSET_MIN * 60_000;
  const dayStart = Math.floor((now + off) / DAY) * DAY - off;
  // Yalnızca çağıranı ilgilendiren oturumlar okunur (kurumun bütün günü değil): öğretmenin dersleri, bölüm yöneticisinin
  // bölümleri, öğrencinin listesinde olduğu dersler. Kurum yöneticisi bütün günü görür. Dizinler: firestore.indexes.json.
  const events = instRef.collection('events');
  const day = (q: Query) => q.where('startAt', '>=', Timestamp.fromMillis(dayStart)).where('startAt', '<', Timestamp.fromMillis(dayStart + DAY));
  const roles = caller.token.inst === inst ? list(caller.token.roles) : [];
  const queries: Query[] = [];
  if (caller.token.admin === true || roles.includes('inst_admin')) queries.push(day(events));
  else {
    if (roles.includes('instructor')) queries.push(day(events.where('instructorUids', 'array-contains', caller.uid)));
    const depts = roles.includes('dept_admin') ? list(caller.token.depts) : [];
    for (let i = 0; i < depts.length; i += 30) queries.push(day(events.where('departmentId', 'in', depts.slice(i, i + 30))));
    if (typeof sid === 'string') queries.push(day(events.where('roster', 'array-contains', sid)));
  }
  const byId = new Map<string, QueryDocumentSnapshot>();
  for (const snap of await Promise.all(queries.map((q) => q.get()))) for (const d of snap.docs) byId.set(d.id, d);
  const live = [...byId.values()].filter((x) => x.data().status !== 'cancelled' && (ms(x.data().endAt) ?? 0) > now);
  const teach = staff ? live.filter((x) => canLoad(caller, inst, x.data())) : [];
  const attend = typeof sid === 'string' ? live.filter((x) => list(x.data().roster).includes(sid)) : [];

  const ids = [...new Set([...teach, ...attend].flatMap((x) => list(x.data().deviceIds)))];
  const net = await nets(instRef, ids);
  const shape = (x: (typeof live)[number]): TodayEvent => {
    const e = x.data();
    const startAt = ms(e.startAt)!;
    return {
      id: x.id,
      title: typeof e.title === 'string' ? e.title : null,
      courseId: typeof e.courseId === 'string' ? e.courseId : null,
      code: typeof e.code === 'string' ? e.code : null,
      roomId: typeof e.roomId === 'string' ? e.roomId : null,
      kind: typeof e.kind === 'string' ? e.kind : null,
      startAt,
      endAt: ms(e.endAt)!,
      openAt: startAt - (typeof e.openBeforeMin === 'number' ? e.openBeforeMin : DEFAULT_OPEN_BEFORE_MIN) * 60_000,
      devices: list(e.deviceIds)
        .filter((id) => net.get(id)?.ssid && net.get(id)!.doc && net.get(id)!.doc!.enabled !== false) // silinmiş ya da devre dışı cihaza bağlanılmaz
        .map((id) => plain(net.get(id)!)),
    };
  };
  const byStart = (a: TodayEvent, b: TodayEvent) => a.startAt - b.startAt;
  const out: { teach: TodayEvent[]; attend: TodayEvent[]; device?: DeviceNet | null } = {
    teach: teach.map(shape).sort(byStart),
    attend: attend.map(shape).sort(byStart),
  };
  if (deviceNo !== undefined) {
    const dev = (await instRef.collection('devices').where('no', '==', deviceNo).get()).docs.find((x) => x.data().enabled !== false);
    out.device = dev ? plain((await nets(instRef, [dev.id])).get(dev.id)!) : null;
  }
  return out;
}

/**
 * Öğretmenin "Cihaza yükle"si. İstek: { inst, eventId, deviceNo, force? } (deviceNo: cihazın etiketindeki IT numarası).
 * Cihaz bitmemiş başka bir oturuma yüklüyse force olmadan busy döner; details o oturumu anlatır, uygulama sorar.
 * Bilet döner: { eventId, device: { deviceId, no, ssid, psk }, ticket }. Oturuma bir şey yazmaz; cihaz oturuma
 * yükleme onaylanınca (deviceLoaded) eklenir. Uygulama bileti yüklemeden hemen önce ister; cihaz 15 dakikadan eski
 * bileti kabul etmez.
 */
export async function deviceTicketCore(
  db: Firestore,
  caller: Caller | undefined,
  data: unknown,
  now = Date.now(),
): Promise<{ eventId: string; device: DeviceNet; ticket: Ticket }> {
  if (!caller) throw new ApiError('auth', 'unauthenticated');
  const d = (data ?? {}) as Record<string, unknown>;
  const inst = instOf(d);
  if (!isStaff(caller, inst)) throw new ApiError('role', 'permission-denied');
  if (typeof d.eventId !== 'string' || !ID.test(d.eventId)) throw new ApiError('format:eventId', 'invalid-argument');
  const no = d.deviceNo;
  if (!Number.isInteger(no) || (no as number) < 1 || (no as number) > 999) throw new ApiError('format:deviceNo', 'invalid-argument');

  const instRef = db.doc(`institutions/${inst}`);
  const eventRef = instRef.collection('events').doc(d.eventId);
  const [eventSnap, devSnap] = await Promise.all([eventRef.get(), instRef.collection('devices').where('no', '==', no).get()]);
  const e = eventSnap.data();
  if (!e) throw new ApiError('event', 'not-found');
  if (!canLoad(caller, inst, e)) throw new ApiError('role', 'permission-denied');
  if (e.status === 'cancelled' || (ms(e.endAt) ?? 0) <= now) throw new ApiError('ended', 'failed-precondition');

  const dev = devSnap.docs[0];
  if (!dev) throw new ApiError('device-no', 'not-found'); // bu numarada cihaz yok
  if (dev.data().enabled === false) throw new ApiError('device', 'failed-precondition');
  const secret = (await instRef.collection('deviceSecrets').doc(dev.id).get()).data();
  const key = Buffer.from(String(secret?.key ?? ''), 'base64');
  if (key.length !== 32 || !Number.isInteger(secret?.version)) throw new ApiError('key', 'failed-precondition');

  // Cihaz başka bir oturumu tutuyorsa öğretmen onaylamadan değiştirilmez: süren dersin geç kalanları makbuz alamaz olur.
  if (d.force !== true) {
    const other = await heldOther(instRef, dev.data(), eventSnap.id, now);
    const o = other?.data();
    if (other && o && o.status !== 'cancelled') {
      throw new ApiError('busy', 'failed-precondition', {
        eventId: other.id,
        title: typeof o.title === 'string' ? o.title : null,
        startAt: ms(o.startAt) ?? null,
        endAt: ms(o.endAt) ?? null,
        open: openAtOf(o) <= now,
      });
    }
  }

  const t = { kv: secret!.version as number, deviceId: dev.id, eventId: eventSnap.id, startAt: ms(e.startAt)!, endAt: ms(e.endAt)!, issuedAt: now };
  const net = (await nets(instRef, [dev.id])).get(dev.id)!;
  return { eventId: eventSnap.id, device: plain(net), ticket: { v: 1, ...t, tag: ticketTag(key, t) } };
}

/** Onayın en çok bu kadar eski bilete ait olabileceği süre: telefon internete dönemezse onay telefonda bekler. */
export const PROOF_MAX_AGE_MS = 24 * 3600 * 1000;

/**
 * Yükleme onayı. İstek: { inst, eventId, deviceId, issuedAt, proof } (proof: cihazın POST /api/event cevabı).
 * Onay cihazın anahtarıyla tutuyorsa cihazı oturuma ekler: { deviceIds }. Kalabalık sınıfta ikinci cihaz da eklenir.
 */
export async function deviceLoadedCore(
  db: Firestore,
  caller: Caller | undefined,
  data: unknown,
  now = Date.now(),
): Promise<{ deviceIds: string[] }> {
  if (!caller) throw new ApiError('auth', 'unauthenticated');
  const d = (data ?? {}) as Record<string, unknown>;
  const inst = instOf(d);
  if (!isStaff(caller, inst)) throw new ApiError('role', 'permission-denied');
  if (typeof d.eventId !== 'string' || !ID.test(d.eventId)) throw new ApiError('format:eventId', 'invalid-argument');
  if (typeof d.deviceId !== 'string' || !ID.test(d.deviceId)) throw new ApiError('format:deviceId', 'invalid-argument');
  if (!Number.isSafeInteger(d.issuedAt)) throw new ApiError('format:issuedAt', 'invalid-argument');
  if (typeof d.proof !== 'string' || d.proof.length !== 44) throw new ApiError('format:proof', 'invalid-argument');
  const issuedAt = d.issuedAt as number;
  if (now - issuedAt > PROOF_MAX_AGE_MS || issuedAt - now > 5 * 60_000) throw new ApiError('expired', 'failed-precondition');

  const instRef = db.doc(`institutions/${inst}`);
  const eventRef = instRef.collection('events').doc(d.eventId);
  const [eventSnap, devSnap, secretSnap] = await Promise.all([
    eventRef.get(),
    instRef.collection('devices').doc(d.deviceId).get(),
    instRef.collection('deviceSecrets').doc(d.deviceId).get(),
  ]);
  const e = eventSnap.data();
  if (!e) throw new ApiError('event', 'not-found');
  if (!canLoad(caller, inst, e)) throw new ApiError('role', 'permission-denied');
  if (e.status === 'cancelled' || (ms(e.endAt) ?? 0) <= now) throw new ApiError('ended', 'failed-precondition');
  if (!devSnap.exists || devSnap.data()?.enabled === false) throw new ApiError('device', 'failed-precondition');
  const secret = secretSnap.data();
  const key = Buffer.from(String(secret?.key ?? ''), 'base64');
  if (key.length !== 32 || !Number.isInteger(secret?.version)) throw new ApiError('key', 'failed-precondition');

  const want = Buffer.from(loadProof(key, { kv: secret!.version, deviceId: d.deviceId, eventId: d.eventId, issuedAt }), 'base64');
  const got = Buffer.from(d.proof, 'base64');
  if (got.length !== want.length || !timingSafeEqual(got, want)) throw new ApiError('proof', 'permission-denied');

  // Cihaz artık bu oturumu tutuyor (cihaz belgesinde eventId; deviceTicket'ın busy'si buna bakar). Onaylar sırasız gelebilir
  // (internete geç dönen telefon): cihaz yalnızca daha yeni bileti kabul ettiği için en yeni issuedAt geçerlidir.
  // Önceki oturum henüz açılmadıysa cihaz ondan çıkarılır (öğrencilerinin düğmesi kapanır, öğretmeni yeniden yükler);
  // açıldıysa kalır: o cihazdan önceden alınmış makbuzlar geçerli kalsın.
  const prev = devSnap.data()!;
  const newer = !(typeof prev.eventLoadedAt === 'number' && prev.eventLoadedAt > issuedAt);
  const other = newer ? await heldOther(instRef, prev, d.eventId, now) : null;
  const batch = db.batch();
  batch.update(eventRef, { deviceIds: FieldValue.arrayUnion(d.deviceId), devicesLoadedBy: caller.uid, devicesLoadedAt: Timestamp.fromMillis(now) });
  if (newer) batch.update(devSnap.ref, { eventId: d.eventId, eventLoadedAt: issuedAt });
  // İptal oturumdan da çıkar: tatil kaldırılınca yeniden açılırsa, cihaz onu artık tutmuyor.
  if (other && (other.data()!.status === 'cancelled' || openAtOf(other.data()!) > now)) batch.update(other.ref, { deviceIds: FieldValue.arrayRemove(d.deviceId) });
  await batch.commit();
  const after = (await eventRef.get()).data()?.deviceIds;
  return { deviceIds: list(after) };
}
