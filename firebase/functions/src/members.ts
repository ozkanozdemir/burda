// inviteMember (PROJE.md §3.5 "Ayarlar · Kullanıcılar ve roller", K6): kurum yöneticisi e-postayla kişi ekler.
// Üyelik belgesi Auth uid'iyle tutulur (members/{uid}); kişinin hesabı yoksa şifresiz açılır. Panel ardından şifre belirleme
// bağlantısını e-postaya gönderir (sendPasswordResetEmail); kişi isterse aynı e-postanın Google hesabıyla da girer.
// Rolleri ve kapsamı sonradan panel doğrudan değiştirir (kurallar: members yazma kurum yöneticisinin); claim'leri
// setClaimsMember tetikleyicisi yazar.
//
// İstek: { inst, email, name?, roles: [...], departmentIds?: [...] }. Cevap: { uid, created }.

import { FieldValue, type Firestore } from 'firebase-admin/firestore';

import type { Caller } from './checkin.js';
import { CheckinError as ApiError } from './receipt.js';

export interface MemberAuth {
  getUserByEmail(email: string): Promise<{ uid: string }>;
  createUser(p: { email: string; displayName?: string; emailVerified: boolean }): Promise<{ uid: string }>;
}

const ID = /^[A-Za-z0-9_-]{1,100}$/;
const EMAIL = /^[^\s@]{1,64}@[^\s@]{1,190}\.[^\s@]{2,}$/;
export const MEMBER_ROLES = ['inst_admin', 'dept_admin', 'instructor', 'advisor'];

export async function inviteMemberCore(
  db: Firestore,
  auth: MemberAuth,
  caller: Caller | undefined,
  data: unknown,
): Promise<{ uid: string; created: boolean }> {
  if (!caller) throw new ApiError('auth', 'unauthenticated');
  const d = (data ?? {}) as Record<string, unknown>;
  const inst = typeof d.inst === 'string' && ID.test(d.inst) ? d.inst : null;
  if (!inst) throw new ApiError('format:inst', 'invalid-argument');
  const roles = Array.isArray(caller.token.roles) ? caller.token.roles : [];
  if (!(caller.token.admin === true || (caller.token.inst === inst && roles.includes('inst_admin')))) throw new ApiError('role', 'permission-denied');

  const email = typeof d.email === 'string' ? d.email.trim().toLowerCase() : '';
  if (!EMAIL.test(email)) throw new ApiError('format:email', 'invalid-argument');
  // Cihaz hesabı kişi olarak eklenmesin.
  if (email.endsWith('@devices.burda')) throw new ApiError('device', 'failed-precondition');
  const name = typeof d.name === 'string' ? d.name.trim().slice(0, 120) : '';
  const want = Array.isArray(d.roles) ? [...new Set(d.roles)] : [];
  if (!want.length || !want.every((r) => typeof r === 'string' && MEMBER_ROLES.includes(r))) throw new ApiError('format:roles', 'invalid-argument');
  const depts = Array.isArray(d.departmentIds) ? [...new Set(d.departmentIds)] : [];
  if (!depts.every((x) => typeof x === 'string' && ID.test(x))) throw new ApiError('format:departmentIds', 'invalid-argument');
  // Bölüm yöneticisinin kapsamı bölümleridir: en az biri olmalı, hepsi kurumda olmalı.
  if (want.includes('dept_admin') && !depts.length) throw new ApiError('depts', 'invalid-argument');
  const instRef = db.doc(`institutions/${inst}`);
  const exist = await Promise.all(depts.map((x) => instRef.collection('departments').doc(x as string).get()));
  if (exist.some((s) => !s.exists)) throw new ApiError('dept', 'failed-precondition');

  let uid: string;
  let created = false;
  try {
    uid = (await auth.getUserByEmail(email)).uid;
  } catch (e) {
    if ((e as { code?: string }).code !== 'auth/user-not-found') throw e;
    uid = (await auth.createUser({ email, ...(name ? { displayName: name } : {}), emailVerified: false })).uid;
    created = true;
  }
  const ref = instRef.collection('members').doc(uid);
  const old = (await ref.get()).data();
  await ref.set({
    name: name || old?.name || email.split('@')[0],
    email,
    roles: want,
    departmentIds: depts,
    invitedBy: old?.invitedBy ?? caller.uid,
    invitedAt: old?.invitedAt ?? FieldValue.serverTimestamp(),
    updatedAt: FieldValue.serverTimestamp(),
  });
  return { uid, created };
}
