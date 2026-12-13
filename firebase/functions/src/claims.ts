// setClaims (PROJE.md §3.4): Firestore'daki üyelik, öğrenci, cihaz ve yönetici kayıtlarından custom claim'leri üretir.
// Kurallar ve submitCheckin kimliği bu claim'lerden okur: { inst, roles[], admin?, depts?, sid? }.
//
// Claim'ler her seferinde kullanıcının bütün kaynaklarından baştan hesaplanır; böylece öğretmen + danışman
// ya da öğretmen + öğrenci gibi birleşik roller tek yerde toplanır. Bir rol kaybedilirse oturum belirteçleri
// iptal edilir: aksi halde kaldırılan kişi, belirteci yenilenene kadar (≤1 saat) eski yetkisini kullanırdı.

import type { Firestore } from 'firebase-admin/firestore';

export interface Claims {
  inst?: string;
  roles?: string[];
  admin?: true;
  depts?: string[];
  sid?: string;
}

/** Firebase Auth'tan kullanılanlar; testlerde sahtesi verilir. */
export interface AuthLike {
  getUser(uid: string): Promise<{ customClaims?: Record<string, unknown> }>;
  setCustomUserClaims(uid: string, claims: object | null): Promise<void>;
  revokeRefreshTokens(uid: string): Promise<void>;
}

const STAFF_ROLES = new Set(['inst_admin', 'dept_admin', 'instructor', 'advisor']);

/**
 * uid'nin claim'lerini hesaplar. inst: tetikleyen belgenin kurumu; verilmezse kullanıcının mevcut claim'indeki kurum.
 * Bir kişi tek kuruma bağlıdır (sistem yöneticisi kuruma bağlı değildir).
 */
export async function computeClaims(db: Firestore, uid: string, inst: string | undefined): Promise<Claims> {
  const claims: Claims = {};
  const admin = await db.doc(`admins/${uid}`).get();
  if (admin.exists) claims.admin = true;
  if (!inst) return claims;

  const instRef = db.doc(`institutions/${inst}`);
  const [member, students, device] = await Promise.all([
    instRef.collection('members').doc(uid).get(),
    instRef.collection('students').where('authUids', 'array-contains', uid).limit(2).get(),
    instRef.collection('devices').doc(uid).get(),
  ]);

  const roles = new Set<string>();
  const m = member.data();
  if (m) {
    for (const r of Array.isArray(m.roles) ? m.roles : []) if (STAFF_ROLES.has(r)) roles.add(r);
    if (roles.has('dept_admin') && Array.isArray(m.departmentIds) && m.departmentIds.length) {
      claims.depts = m.departmentIds.map(String);
    }
  }
  // Bir hesap tek öğrenciye bağlıdır (claimStudentNo); ikinci eşleşme veri hatasıdır, rol verilmez.
  if (students.size === 1) {
    roles.add('student');
    claims.sid = students.docs[0].id;
  }
  // Cihazın Auth uid'i cihaz kimliğidir; devre dışı cihaz rolünü kaybeder.
  const d = device.data();
  if (d && d.enabled !== false) roles.add('device');

  if (roles.size) {
    claims.inst = inst;
    claims.roles = [...roles].sort();
  }
  return claims;
}

const same = (a: unknown, b: unknown) => JSON.stringify(a ?? {}) === JSON.stringify(b ?? {});
const sorted = (c: Record<string, unknown>) => Object.fromEntries(Object.entries(c).sort(([a], [b]) => a.localeCompare(b)));

export type RefreshResult = 'no-user' | 'unchanged' | 'updated' | 'revoked';

/** Claim'leri hesaplar, değiştiyse yazar; rol ya da yetki kaybedildiyse belirteçleri iptal eder. */
export async function refreshClaims(db: Firestore, auth: AuthLike, uid: string, inst?: string): Promise<RefreshResult> {
  let user;
  try {
    user = await auth.getUser(uid);
  } catch {
    return 'no-user'; // hesap henüz yok (ör. cihaz provisionDevice'tan önce); açılınca yeniden tetiklenir
  }
  const old = (user.customClaims ?? {}) as Claims;
  let next = await computeClaims(db, uid, inst ?? old.inst);
  // Bir kişi tek kuruma bağlıdır: başka bir kurumun belgesi (ör. o kurumun yöneticisinin açtığı üyelik) kişiyi mevcut
  // kurumundan koparmasın. Mevcut kurumda rolü kaldıkça o kurumda kalır; kalmadıysa yenisine geçer.
  if (inst && old.inst && old.inst !== inst) {
    const stay = await computeClaims(db, uid, old.inst);
    if (stay.roles?.length) next = stay;
  }
  if (same(sorted(old as Record<string, unknown>), sorted(next as Record<string, unknown>))) return 'unchanged';

  await auth.setCustomUserClaims(uid, Object.keys(next).length ? next : null);
  if (lostSomething(old, next)) {
    await auth.revokeRefreshTokens(uid);
    return 'revoked';
  }
  return 'updated';
}

function lostSomething(old: Claims, next: Claims): boolean {
  if (old.admin && !next.admin) return true;
  if (old.inst && old.inst !== next.inst) return true;
  if (old.sid && old.sid !== next.sid) return true;
  const roles = new Set(next.roles ?? []);
  if ((old.roles ?? []).some((r) => !roles.has(r))) return true;
  const depts = new Set(next.depts ?? []);
  return (old.depts ?? []).some((d) => !depts.has(d));
}

/** Öğrenci belgesinde authUids değişince etkilenen hesaplar (eklenen ve çıkarılan). */
export function changedUids(before: unknown, after: unknown): string[] {
  const list = (x: unknown) => (Array.isArray(x) ? x.filter((u): u is string => typeof u === 'string') : []);
  const a = new Set(list(before));
  const b = new Set(list(after));
  return [...new Set([...a, ...b])].filter((u) => a.has(u) !== b.has(u)).sort();
}
