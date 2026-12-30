// Ekranların ortak hâli: saat, bağlantı, kısa bildirim ve onay penceresi. Çizimi components/Overlay.vue yapar.
import { reactive, ref, shallowRef } from 'vue';

/** Bütün ekranların saati; 10 saniyede bir tazelenir. */
export const now = ref(Date.now());
setInterval(() => (now.value = Date.now()), 10_000);

/** Tarayıcının internete çıkamadığı an (ms); bağlıyken null. */
export const offlineSince = ref(navigator.onLine === false ? Date.now() : null);
addEventListener('offline', () => (offlineSince.value = Date.now()));
addEventListener('online', () => (offlineSince.value = null));

export const toastState = reactive({ id: 0, text: '', tone: 'ok', action: null, back: null, hold: false });
let timer;
const arm = (wait) => {
  clearTimeout(timer);
  timer = setTimeout(() => (toastState.hold ? arm(1500) : closeToast()), wait);
};
export const closeToast = () => {
  clearTimeout(timer);
  Object.assign(toastState, { text: '', action: null, back: null, hold: false });
};
/**
 * Kısa bildirim. tone: ok | bad | info. action: { label, run } ("Geri al"). Süre cümlenin uzunluğuna göredir.
 * back: klavyeyle yapılan ve basılan düğmeyi kaldıran işte verilir; odak bildirimin düğmesine geçer, basılınca back()
 * çağrılıp odak yerine döner.
 */
export function toast(text, { tone = 'ok', action = null, back = null } = {}) {
  Object.assign(toastState, { id: toastState.id + 1, text, tone, action, back, hold: false });
  arm(Math.min(8000, Math.max(action ? 5000 : 2800, text.length * 65)));
}

/** Sayfanın başlığına odak: basılan düğme kalkınca klavye sayfa başına düşmesin. */
export const toHead = () => document.querySelector('#main h1')?.focus({ preventScroll: true });
/** Boş sonuçtaki "Aramayı temizle" gibi basılınca kalkan düğmede klavye arama kutusuna döner. box: kutuyu saran öğe. */
export const toSearch = (e, box = '#main') => {
  if (e.detail !== 0) return;
  const input = document.querySelector(`${box} .search input`);
  input ? input.focus() : toHead();
};

export const askState = shallowRef(null);
/** Onay penceresi: await ask({ title, text, yes, no, danger }) → true / false. */
export const ask = (q) => new Promise((resolve) => (askState.value = { no: 'Vazgeç', yes: 'Tamam', danger: false, ...q, resolve }));
