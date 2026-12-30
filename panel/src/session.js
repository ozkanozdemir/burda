// Oturum: Auth kullanıcısı, custom claim'ler (setClaims yazar), kurum ve üye belgesi.
// Panel yalnızca personel içindir; öğrenci ve cihaz hesabı girerse "yetki yok" görür.
import { reactive } from 'vue';
import { onIdTokenChanged, signOut } from 'firebase/auth';
import { doc, getDoc } from 'firebase/firestore';
import { auth, db } from './firebase.js';

const STAFF = ['inst_admin', 'dept_admin', 'instructor', 'advisor'];
const LABELS = {
  admin: 'Sistem yöneticisi',
  inst_admin: 'Kurum yöneticisi',
  dept_admin: 'Bölüm yöneticisi',
  instructor: 'Öğretmen',
  advisor: 'Danışman',
};

export const session = reactive({
  ready: false,
  failed: false, // oturum okunamadı (internet yok)
  user: null,
  claims: {},
  inst: null, // kurum kimliği
  instDoc: null,
  member: null,
  get roles() {
    const r = STAFF.filter((x) => (this.claims.roles ?? []).includes(x));
    return this.claims.admin ? ['admin', ...r] : r;
  },
  get staff() {
    return this.roles.length > 0;
  },
  get roleText() {
    return this.roles.map((r) => LABELS[r]).join(' · ');
  },
  get name() {
    return this.member?.name || this.user?.displayName || this.user?.email || '';
  },
  /** Yalnız danışman: ders ve oturum sorguları ona açık değildir, danışman sayfası da henüz yok. */
  get onlyAdvisor() {
    return this.roles.length > 0 && this.roles.every((r) => r === 'advisor');
  },
  /** Kurumdaki her şeyi yönetir (kurallardaki instAdmin). */
  get instAdmin() {
    return this.claims.admin === true || this.roles.includes('inst_admin');
  },
});

let first;
/** İlk oturum bilgisi gelince çözülür; internet yokken bekler, App.vue bu arada "Tekrar dene" gösterir. */
export const sessionReady = new Promise((r) => (first = r));

async function load(user) {
  const claims = user ? (await user.getIdTokenResult()).claims : {};
  const inst = typeof claims.inst === 'string' ? claims.inst : null;
  let member = null;
  let instDoc = null;
  if (user && inst) {
    const [m, i] = await Promise.all([
      getDoc(doc(db, 'institutions', inst, 'members', user.uid)).catch(() => null),
      getDoc(doc(db, 'institutions', inst)).catch(() => null),
    ]);
    member = m?.data() ?? null;
    instDoc = i?.data() ?? null;
  }
  Object.assign(session, { user, claims, inst, member, instDoc, ready: true });
  first();
}

const start = (user) =>
  load(user).then(
    () => (session.failed = false),
    () => (session.failed = !session.ready),
  );
onIdTokenChanged(auth, start);
export const retrySession = () => start(auth.currentUser);
addEventListener('online', () => session.failed && retrySession());

/** Tokeni tazeleyip claim'leri yeniden okur (ilk girişte setClaims'in yazdıkları için). */
export async function reload() {
  if (!auth.currentUser) return;
  await auth.currentUser.getIdToken(true);
  await load(auth.currentUser);
}

export const logout = () => signOut(auth);

/** Girişten sonra açılacak sayfa (?r=): yalnız panelin kendi yolu, "//baska.site" değil. */
export const startPage = (r) => (typeof r === 'string' && /^\/(?![/\\])/.test(r) && !r.startsWith('/giris') ? r : '/');
