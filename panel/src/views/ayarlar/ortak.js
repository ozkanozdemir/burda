// Ayar bölümlerinin ortak işleri: canlı liste, yazma, kaydedilmemiş değişiklik sorusu.
import { onUnmounted, reactive } from 'vue';
import { onBeforeRouteLeave, onBeforeRouteUpdate } from 'vue-router';
import { ask, offlineSince } from '../../ui.js';

/** Canlı liste: { list, loading, error, retry }. Yüklenmeden "yok", okunamayınca boş liste gösterilmesin diye üç hâl ayrı durur. */
export function useList(watchFn) {
  let off;
  const s = reactive({
    list: [],
    loading: true,
    error: null,
    retry() {
      off?.();
      Object.assign(s, { loading: true, error: null });
      off = watchFn(
        (list) => Object.assign(s, { list, loading: false, error: null }),
        (error) => Object.assign(s, { error, loading: false }),
      );
    },
  });
  s.retry();
  onUnmounted(() => off?.());
  return s;
}

const LOSE = { title: 'Kaydetmeden çıkılsın mı?', text: 'Yaptığın değişiklikler kaydedilmedi; çıkarsan kaybolur.', yes: 'Kaydetmeden çık', no: 'Burada kal', danger: true };
export const askLose = () => ask(LOSE);

/** Değişiklik varken başka sayfaya ya da bölüme geçişte ve sekme kapanırken sorar. */
export function useLeaveGuard(dirty) {
  const guard = (to, from) => !dirty() || to.path === from.path || askLose();
  onBeforeRouteLeave(guard);
  onBeforeRouteUpdate(guard);
  const warn = (e) => dirty() && e.preventDefault();
  addEventListener('beforeunload', warn);
  onUnmounted(() => removeEventListener('beforeunload', warn));
}

/** Bağlantı yokken Firestore yazımı bekletir ve hiç dönmez; kaydetmeden önce burada durur. */
export function needOnline() {
  if (offlineSince.value) throw Object.assign(new Error('offline'), { code: 'unavailable' });
}

/**
 * Yazar. Sunucu 6 sn cevap vermezse (ağ bağlı, internet yok) slow true olur ve ekran kilidini açar; iş arkada sürer.
 * Sırada bekleyen yazım yalnız bu sekmededir: sayfadan çıkılmış olsa da cevap gelene kadar sekme kapanırken sorulur.
 */
export async function send(write, slow) {
  needOnline();
  const hold = (e) => e.preventDefault();
  const timer = setTimeout(() => (slow.value = true), 6000);
  addEventListener('beforeunload', hold);
  try {
    await write();
  } finally {
    clearTimeout(timer);
    removeEventListener('beforeunload', hold);
    slow.value = false;
  }
}

/** "BM305, MAT201 ve 3 ders daha" */
export const courseList = (list, max = 3) => {
  const codes = list.slice(0, max).map((c) => c.code ?? c.id);
  if (list.length > max) return `${codes.join(', ')} ve ${list.length - max} ders daha`;
  return codes.length > 1 ? `${codes.slice(0, -1).join(', ')} ve ${codes.at(-1)}` : (codes[0] ?? '');
};
