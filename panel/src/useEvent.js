// Bir oturumun canlı verisi: oturum, yoklama kayıtları, dersin listesi, cihazın makbuz kaydı ve Öğretmene bildir istekleri.
// Bugün ekranı ve yoklama listesi aynı satırları kullanır.
import { computed, onUnmounted, ref, watch } from 'vue';
import { watchAttendance, watchEnrollments, watchEvent, watchIssued, watchRequests } from './data.js';
import { classify, ms } from './format.js';

export function useEvent(idRef) {
  const event = ref(null);
  const attendance = ref([]);
  const enrollments = ref([]);
  const issued = ref([]);
  const requests = ref([]);
  const error = ref('');
  const loading = ref(true);
  let offs = [];
  let course = null;

  const stop = () => {
    offs.forEach((f) => f());
    offs = [];
  };
  const fail = (e) => (error.value = e.code === 'permission-denied' ? 'Bu oturumu görme yetkin yok.' : e.message);

  watch(
    idRef,
    (id) => {
      stop();
      course = null;
      event.value = null;
      attendance.value = [];
      enrollments.value = [];
      issued.value = [];
      requests.value = [];
      error.value = '';
      if (!id) return;
      loading.value = true;
      offs.push(
        watchEvent(
          id,
          (e) => {
            event.value = e;
            loading.value = false;
            if (e && e.courseId !== course) {
              course = e.courseId;
              offs.push(watchEnrollments(course, (v) => (enrollments.value = v), () => {}));
            }
          },
          fail,
        ),
        watchAttendance(id, (v) => (attendance.value = v), fail),
        watchIssued(id, (v) => (issued.value = v)),
        watchRequests(id, (v) => (requests.value = v)),
      );
    },
    { immediate: true },
  );
  onUnmounted(stop);

  const rows = computed(() => {
    const e = event.value;
    if (!e) return [];
    const roster = new Set(e.roster ?? []);
    const byAtt = new Map(attendance.value.map((a) => [a.id, a]));
    const byEnr = new Map(enrollments.value.map((x) => [x.id, x]));
    const out = [];
    for (const sid of new Set([...roster, ...byAtt.keys()])) {
      const att = byAtt.get(sid);
      const enr = byEnr.get(sid);
      out.push({
        sid,
        att,
        name: enr?.name ?? att?.name ?? sid,
        no: enr?.no ?? att?.no ?? '',
        kind: enr?.kind ?? null,
        status: classify(att, e, roster.has(sid)),
        at: ms(att?.deviceTime) ?? ms(att?.editedAt),
      });
    }
    return out;
  });

  const counts = computed(() => {
    const c = { present: 0, late: 0, absent: 0, excused: 0, unlisted: 0, roster: event.value?.roster?.length ?? 0, manual: 0 };
    for (const r of rows.value) {
      if (r.status) c[r.status]++;
      if (r.att?.reason || r.att?.source === 'manual') c.manual++;
    }
    return c;
  });

  // Yolda: cihaz makbuzu verdi (issued), telefon henüz göndermedi (kayıt yok).
  const waiting = computed(() => {
    const sent = new Set(attendance.value.map((a) => a.phoneKeyId).filter(Boolean));
    return issued.value.filter((k) => !sent.has(k)).length;
  });

  // Öğretmene bildir: açıklar önce, sonra kapananlar; aynı grupta eskisi üstte. Ad listeden, listede yoksa numara
  // (öğrenci belgesinin kimliği n-<numara>).
  const requestRows = computed(() => {
    const byId = new Map(rows.value.map((r) => [r.sid, r]));
    return requests.value
      .map((q) => {
        const row = byId.get(q.id) ?? null;
        return { ...q, sid: q.id, row, open: q.status === 'open', name: row?.name ?? (q.id.startsWith('n-') ? q.id.slice(2) : q.id), at: ms(q.createdAt) };
      })
      .sort((a, b) => (a.open === b.open ? (a.at ?? 9e15) - (b.at ?? 9e15) : a.open ? -1 : 1));
  });

  return { event, attendance, enrollments, rows, counts, waiting, requestRows, error, loading };
}
