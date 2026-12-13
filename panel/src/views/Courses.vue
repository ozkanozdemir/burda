<script setup>
// Dersler (PROJE.md §3.5): solda ders listesi, sağda ayrıntı, öğrenci listesi ve oturumlar.
import { computed, onUnmounted, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import Avatar from '../components/Avatar.vue';
import Icon from '../components/Icon.vue';
import { session } from '../session.js';
import { memberNames, setEnrollmentStatus, watchCourseEvents, watchCourses, watchEnrollments } from '../data.js';
import { dayMonth, maskNo, phase, range } from '../format.js';

const route = useRoute();
const router = useRouter();
const courses = ref([]);
const error = ref('');
const offCourses = watchCourses((v) => (courses.value = v), (e) => (error.value = e.message));

const id = computed(() => route.params.id || courses.value[0]?.id || null);
const course = computed(() => courses.value.find((c) => c.id === id.value) ?? null);

const roster = ref([]);
const sessions = ref([]);
const teachers = ref({});
let offs = [];
watch(
  id,
  async (cid) => {
    offs.forEach((f) => f());
    offs = [];
    roster.value = [];
    sessions.value = [];
    if (!cid) return;
    offs.push(
      watchEnrollments(cid, (v) => (roster.value = v.sort((a, b) => String(a.name).localeCompare(String(b.name), 'tr'))), () => {}),
      watchCourseEvents(cid, (v) => (sessions.value = v), () => {}),
    );
  },
  { immediate: true },
);
watch(course, async (c) => (teachers.value = await memberNames(c?.instructorUids ?? [])), { immediate: true });
onUnmounted(() => {
  offCourses();
  offs.forEach((f) => f());
});

const DAYS = ['', 'Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi', 'Pazar'];
const schedule = (c) => (c.schedule ?? []).map((s) => `${DAYS[s.day]} ${s.start}–${s.end}${s.roomId && s.roomId !== c.roomId ? ` (${s.roomId})` : ''}`).join(', ');
const active = computed(() => roster.value.filter((r) => r.status === 'active'));
const held = computed(() => sessions.value.filter((s) => phase(s) === 'done' && s.status !== 'cancelled'));
const planned = computed(() => sessions.value.filter((s) => s.status !== 'cancelled'));
const avg = computed(() => {
  let came = 0;
  let base = 0;
  for (const s of held.value) {
    if (!s.counts) continue;
    came += s.counts.present + s.counts.late;
    base += s.counts.roster - s.counts.excused;
  }
  return base ? `%${Math.round((came / base) * 100)}` : '—';
});
const next = computed(() => sessions.value.find((s) => ['live', 'soon'].includes(phase(s))));
const KIND = { alttan: 'Alttan', erasmus: 'Erasmus', diger: 'Diğer' };
// Dersi düzenleyebilir ve listesini değiştirebilir (kurallardaki canManage).
const canCreate = session.instAdmin || session.roles.some((r) => r === 'dept_admin' || r === 'instructor');
const canManage = (c) =>
  !!c && (session.instAdmin || (session.roles.includes('dept_admin') && (session.claims.depts ?? []).includes(c.departmentId)) || (c.instructorUids ?? []).includes(session.user.uid));
const statusError = ref('');
async function setStatus(r, status) {
  statusError.value = '';
  try {
    await setEnrollmentStatus(course.value.id, r.id, status);
  } catch (e) {
    statusError.value = `Kaydedilemedi (${e.code ?? e.message}).`;
  }
}
const STATUS = { active: ['chip ok', 'Aktif'], dropped: ['chip', 'Bıraktı'], frozen: ['chip late', 'Dondurdu'] };
const sessChip = (s) => ({ live: ['chip live', 'Canlı'], soon: ['chip blue', 'Sırada'], done: ['chip ok', 'Bitti'], cancelled: ['chip', 'İptal'] })[phase(s)];
</script>

<template>
  <div class="ptop">
    <div class="t"><h3>Dersler</h3><span>{{ courses.length }} ders</span></div>
    <div class="acts">
      <RouterLink class="btn ghost sm" :to="{ path: '/dersler/liste' }"><Icon name="users" small />Liste ekle</RouterLink>
      <RouterLink v-if="canCreate" class="btn blue sm" to="/dersler/yeni"><Icon name="plus" small />Ders ekle</RouterLink>
    </div>
  </div>
  <p v-if="error" class="err">{{ error }}</p>
  <div v-if="!courses.length && !error" class="card"><p class="empty">Görebildiğin ders yok. Ders öğretmen olarak eklendiğin ya da yönettiğin bölümde olduğunda burada görünür.</p></div>

  <div v-else class="clsgrid">
    <ul class="clist">
      <li v-for="c in courses" :key="c.id">
        <button :aria-pressed="c.id === id" @click="router.replace(`/dersler/${c.id}`)">
          <span class="code">{{ c.code }}</span>
          <span class="who"><b>{{ c.name }}</b><span>{{ c.roomId }} · {{ schedule(c) }}</span></span>
          <span class="cnt num">{{ c.activeCount ?? '—' }}<small>öğrenci</small></span>
        </button>
      </li>
    </ul>

    <div v-if="course" class="card cdet">
      <div class="hd">
        <div>
          <h4>{{ course.code }} · {{ course.name }}</h4>
          <p>{{ Object.values(teachers).join(', ') || 'Öğretmen atanmadı' }} · {{ schedule(course) }}</p>
        </div>
        <div class="acts" style="display:flex;gap:8px;align-items:center;flex-wrap:wrap">
          <span class="chip blue">{{ course.roomId }}</span>
          <RouterLink v-if="canManage(course)" class="btn ghost sm" :to="`/dersler/${course.id}/duzenle`">Düzenle</RouterLink>
          <RouterLink v-if="canManage(course)" class="btn ghost sm" :to="{ path: '/dersler/liste', query: { ders: course.id } }"><Icon name="users" small />Liste ekle</RouterLink>
        </div>
      </div>
      <div class="facts">
        <div><b class="num">{{ active.length }}</b><span>Öğrenci</span></div>
        <div><b class="num">{{ avg }}</b><span>Ortalama devam</span></div>
        <div><b class="num">{{ held.length }} / {{ planned.length }}</b><span>İşlenen oturum</span></div>
        <div v-if="next"><b class="num">{{ dayMonth(next.startAt) }}</b><span>Sıradaki oturum</span></div>
      </div>

      <h4 style="font-size:17px;margin-bottom:10px">Oturumlar</h4>
      <ul class="sessions" style="margin-bottom:22px">
        <li v-for="s in sessions" :key="s.id">
          <RouterLink :to="`/oturum/${s.id}`">
            <span class="dt num">{{ dayMonth(s.startAt) }}</span>
            <span class="m num">{{ range(s) }} · {{ s.roomId }}<template v-if="s.kind === 'makeup'"> · telafi</template><template v-if="s.cancelReason"> · {{ s.cancelReason === 'schedule' ? 'programdan çıktı' : s.cancelReason }}</template></span>
            <span v-if="s.counts" class="r num">{{ s.counts.present + s.counts.late }} / {{ s.counts.roster }}</span>
            <span :class="sessChip(s)[0]"><span v-if="phase(s) === 'live'" class="d"></span>{{ sessChip(s)[1] }}</span>
          </RouterLink>
        </li>
        <li v-if="!sessions.length" class="empty">Henüz oturum yok.</li>
      </ul>

      <h4 style="font-size:17px;margin-bottom:10px">Öğrenci listesi</h4>
      <div class="tscroll">
        <table class="roster">
          <thead><tr><th scope="col">Öğrenci</th><th scope="col">Kayıt</th><th scope="col">Kaynak</th></tr></thead>
          <tbody>
            <tr v-for="r in roster" :key="r.id">
              <td><div class="nm"><Avatar :name="r.name ?? r.id" :size="32" /><div class="nx"><span>{{ r.name ?? r.id }}</span><i v-if="KIND[r.kind]" class="tag">{{ KIND[r.kind] }}</i><small class="num">{{ maskNo(r.no) }}</small></div></div></td>
              <td>
                <select v-if="canManage(course)" class="rsel" :value="r.status" :aria-label="`${r.name ?? r.id} kayıt durumu`" @change="setStatus(r, $event.target.value)">
                  <option v-for="(v, k) in STATUS" :key="k" :value="k">{{ v[1] }}</option>
                </select>
                <span v-else :class="STATUS[r.status]?.[0] ?? 'chip'">{{ STATUS[r.status]?.[1] ?? r.status }}</span>
              </td>
              <td class="m">{{ r.source === 'obs' ? 'OBS' : 'Elle' }}</td>
            </tr>
          </tbody>
        </table>
      </div>
      <p v-if="statusError" class="err">{{ statusError }}</p>
      <p v-if="!roster.length" class="empty">Listede öğrenci yok.<template v-if="canManage(course)"> <RouterLink :to="{ path: '/dersler/liste', query: { ders: course.id } }">Liste ekle</RouterLink></template></p>
    </div>
  </div>
</template>
