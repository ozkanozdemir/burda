// Bir oturumun canlı verisi: oturum, yoklama kayıtları, dersin listesi, cihazın makbuz kaydı ve Öğretmene bildir istekleri.
// Bugün ekranı ve yoklama listesi aynı görünümü (attendance.js eventView) kullanır.
import { computed, onUnmounted, reactive, ref, watch } from 'vue';
import { watchAttendance, watchEnrollments, watchEvent, watchIssued, watchRequests } from './data.js';
import { eventView, phase } from './attendance.js';
import { errorText } from './format.js';
import { now } from './ui.js';

/**
 * event: oturum belgesi (yoksa null), view: satırlar ve sayılar, p: hâli. Oturum, kayıtlar ve liste gelmeden view null
 * kalır; yarım veriyle "0 / 24" ya da adsız satır görünmez. stale: sayıların tazelenmediği an (sunucuya ulaşılamıyor).
 * nameless: dersin listesi okunamıyor, kaydı olmayanların adı bilinmiyor.
 */
export function useEvent(idRef) {
  const raw = reactive({ event: null, attendance: null, enrollments: null, issued: [], requests: [] });
  const error = ref('');
  const gone = ref(false);
  const stale = ref(null);
  const nameless = ref(false); // dersin listesi bu hesaba kapalı: öğretmeni değişmiş
  let offs = [];
  let offRoster = null;
  let course = null;
  let staleTimer = null;
  let unreached = false;

  const stop = () => {
    offs.forEach((f) => f());
    offs = [];
    offRoster?.();
    offRoster = null;
    clearTimeout(staleTimer);
    staleTimer = null;
  };
  const start = (id) => {
    stop();
    course = null;
    Object.assign(raw, { event: null, attendance: null, enrollments: null, issued: [], requests: [] });
    error.value = '';
    gone.value = nameless.value = unreached = false;
    stale.value = null;
    if (!id) return;
    const fail = (e) => {
      unreached = e.code === 'unavailable';
      error.value = errorText(e, 'Yoklama yüklenemedi');
    };
    // Sunucuya ulaşılamadı denmişti, cevap sonradan geldi.
    const got = (patch) => {
      Object.assign(raw, patch);
      if (unreached && raw.event && raw.attendance && raw.enrollments) error.value = '';
    };
    // Bağlantı kısa süre kopup gelebilir; 4 sn önbellekte kalırsa sunucuya ulaşılamıyor sayılır.
    const cache = (from) => {
      clearTimeout(staleTimer);
      if (!from) stale.value = null;
      else if (!stale.value) {
        const at = Date.now();
        staleTimer = setTimeout(() => (stale.value = at), 4000);
      }
    };
    offs.push(
      watchEvent(
        id,
        (e, fromCache) => {
          cache(fromCache);
          gone.value = !e;
          if (!e && unreached) error.value = '';
          got({ event: e });
          if (e && e.courseId !== course) {
            course = e.courseId;
            offRoster?.();
            offRoster = watchEnrollments(
              course,
              (v) => got({ enrollments: v }),
              (err) => {
                if (err.code === 'unavailable') return fail(err);
                nameless.value = err.code === 'permission-denied';
                got({ enrollments: raw.enrollments ?? [] });
              },
            );
          }
        },
        fail,
      ),
      watchAttendance(id, (v) => got({ attendance: v }), fail),
      watchIssued(id, (v) => (raw.issued = v)),
      watchRequests(id, (v) => (raw.requests = v)),
    );
  };
  watch(idRef, start, { immediate: true });
  onUnmounted(stop);

  const event = computed(() => raw.event);
  const view = computed(() => (raw.event && raw.attendance && raw.enrollments ? eventView(raw, now.value) : null));
  const p = computed(() => (raw.event ? phase(raw.event, now.value) : null));
  const loading = computed(() => !!idRef.value && !view.value && !gone.value && !error.value);
  return { event, view, p, loading, error, gone, stale, nameless, retry: () => start(idRef.value) };
}
