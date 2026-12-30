// Bugün ekranı ile yoklama listesinin ortak işleri: istek kapatma, derse ekleme, düzeltme süresi, kaydın yolu.
// Hâl burada durur: sayfa değişince bekleyen iş sürer, kapatılan istek her yerde kapalı görünür.
import { onUnmounted, reactive, ref } from 'vue';
import { addToCourse, closeRequest, deviceName as readDevice, memberNames } from './data.js';
import { errorText, ms, timeSec } from './format.js';
import { session, sessionReady } from './session.js';
import { toast, toastState } from './ui.js';

// ---------- isteği kapat, geri al ----------
const UNDO = 5000;
/** Kapatılmak üzere olanlar: "oturum/öğrenci" → hemen yaz. Kurallar kapanan isteği yeniden açtırmaz; "Geri al" için yazım bekler. */
const closing = reactive(new Map());
const keyOf = (eventId, sid) => `${eventId}/${sid}`;

export const openRequests = (eventId, view) => view.requests.filter((q) => q.open && !closing.has(keyOf(eventId, q.sid)));

/** back: klavyeyle kapatıldıysa "Geri al"dan sonra odağın döneceği yer (ui.js toast). */
export function closeLater(eventId, q, back = null) {
  const key = keyOf(eventId, q.sid);
  if (closing.has(key)) return;
  let timer;
  let sent;
  // Oturum bu arada kapandıysa closeRequest beklemeden hata verir; then içinde o da aynı catch'e düşer.
  const write = () => {
    clearTimeout(timer);
    return (sent ??= Promise.resolve()
      .then(() => closeRequest(eventId, q.sid))
      .catch((e) => toast(`İstek kapatılamadı. ${errorText(e)}`, { tone: 'bad' }))
      .finally(() => closing.delete(key)));
  };
  closing.set(key, write);
  toast(`${q.name}: istek kapatıldı`, {
    back,
    action: {
      label: 'Geri al',
      run: () => {
        clearTimeout(timer);
        if (!sent) closing.delete(key);
      },
    },
  });
  const { id } = toastState;
  // "Geri al" ekranda durdukça yazılmaz (fare üstündeyken bildirim kapanmaz).
  const wait = (n) => (timer = setTimeout(() => (toastState.id === id && toastState.text ? wait(300) : write()), n));
  wait(UNDO);
}

/** Çıkıştan önce: "Geri al" süresi dolmamış kapatmalar oturum açıkken yazılır. */
export const flushClosing = () => closing.size && reached(Promise.all([...closing.values()].map((write) => write())), () => {});

// Sekme bu arada kapanırsa yazım yola çıkar ama yarıda kalabilir: kalanlar saklanır, panel bir daha açılınca tamamlanır.
const LEFT = 'burda-kapanan-istekler';
addEventListener('pagehide', () => {
  if (!closing.size) return;
  localStorage.setItem(LEFT, JSON.stringify({ uid: session.user?.uid, keys: [...closing.keys()] }));
  closing.forEach((write) => write());
});
sessionReady.then(() => {
  const left = JSON.parse(localStorage.getItem(LEFT) ?? 'null');
  localStorage.removeItem(LEFT);
  if (!left || left.uid !== session.user?.uid) return;
  for (const key of left.keys) {
    closing.set(key, () => {});
    closeRequest(...key.split('/')).catch(() => {}).finally(() => closing.delete(key)); // ret: yazım varmış ya da istek kapanmış
  }
});

// ---------- derse ekle ----------
const adding = reactive(new Set());
export const isAdding = (eventId, sid) => adding.has(keyOf(eventId, sid));

/** Listede olmayanları derse ekler ve sonucu bildirir. */
export async function addStudents(event, rows) {
  const list = rows.filter((r) => !isAdding(event.id, r.sid));
  if (!list.length) return;
  const who = list.length === 1 ? list[0].name : `${list.length} öğrenci`;
  const fail = (e) => toast(`${who} eklenemedi. ${errorText(e)}`, { tone: 'bad' });
  list.forEach((r) => adding.add(keyOf(event.id, r.sid)));
  try {
    const sent = await reached(Promise.all(list.map((r) => addToCourse(event, r.att))), fail);
    toast(sent ? `${who} derse eklendi` : `${who} eklendi, internet gelince kaydedilecek. Bu sayfayı kapatma.`, { tone: sent ? 'ok' : 'info' });
  } catch (e) {
    fail(e);
  } finally {
    list.forEach((r) => adding.delete(keyOf(event.id, r.sid)));
  }
}

/**
 * Yazımın sunucuya varmasını kısa süre bekler. false: sunucuya ulaşılamıyor, yazım sırada; varınca kendiliğinden gider.
 * Sunucu sonradan reddederse onLate.
 */
export function reached(write, onLate, wait = 6000) {
  let late = false;
  const done = write.then(
    () => true,
    (e) => {
      if (!late) throw e;
      onLate(e);
      return false;
    },
  );
  const slow = new Promise((resolve) =>
    setTimeout(() => {
      late = true;
      resolve(false);
    }, wait),
  );
  return Promise.race([done, slow]);
}

// ---------- düzeltme süresi ----------
/** Öğretmen bitişten sonra editWindowDays gün düzeltebilir (alan yoksa 14, null sınırsız); yöneticinin süresi yoktur. */
export function fixDeadline(e) {
  const inst = session.instDoc ?? {};
  const days = 'editWindowDays' in inst ? inst.editWindowDays : 14;
  const manager = session.instAdmin || (session.roles.includes('dept_admin') && (session.claims.depts ?? []).includes(e.departmentId));
  return manager || days == null ? Infinity : ms(e.endAt) + days * 86_400_000;
}
export const canFix = (e, now) => e.status !== 'cancelled' && now < fixDeadline(e);

// ---------- kaydın yolu ----------
export const KIND = { alttan: 'Alttan', erasmus: 'Erasmus', diger: 'Diğer' };
/** "Elle · cihaz sorunu"; telefondan gelen kayıtta boş. */
export const byHand = (r) => (r.manual ? ['Elle', r.att.reason?.toLocaleLowerCase('tr-TR')].filter(Boolean).join(' · ') : '');
/** "10:15:12 · Elle · cihaz sorunu" */
export const howText = (r) => [timeSec(r.seenAt), byHand(r)].filter(Boolean).join(' · ');

/** İlk sorulduğunda okunan ad; gelene kadar ve okunamazsa boş. Ham kimlik hiç gösterilmez. */
function lazyName(read) {
  const asked = new Set();
  const names = reactive({});
  return (id) => {
    if (id && !asked.has(id)) {
      asked.add(id);
      read(id).then((n) => n && (names[id] = n), () => {});
    }
    return names[id] ?? '';
  };
}
export const deviceName = lazyName(readDevice);
export const personName = lazyName(async (uid) => (await memberNames([uid]))[uid]);

/** Ekran en az [px] geniş mi: iki sütunlu düzende kartların sırası (ve sekme sırası) değişir. */
export function useWide(px) {
  const m = matchMedia(`(min-width:${px}px)`);
  const wide = ref(m.matches);
  const on = () => (wide.value = m.matches);
  m.addEventListener('change', on);
  onUnmounted(() => m.removeEventListener('change', on));
  return wide;
}
