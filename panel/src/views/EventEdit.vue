<script setup>
// Oturumu düzenle ve Yeni etkinlik (PROJE.md §3.5, DESIGN.md "Oturumu düzenle"): tek oturumun saatini ya da sınıfını değiştirir
// ya da nedenli iptal eder (isteğe bağlı telafiyle); Yeni etkinlik dersin listesiyle tek seferlik telafi ya da ek oturum açar.
// Dersin haftalık saatine dokunmaz. Yazmayı editEvent Function'ı yapar; yoklaması alınmış oturumu iptal etmez.
import { computed, onUnmounted, reactive, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import Icon from '../components/Icon.vue';
import { session } from '../session.js';
import { addEvent, cancelEvent, moveEvent, watchCourseEvents, watchCourses, watchEvent, watchRooms } from '../data.js';
import { dayName, editError, localParts, ms, range, shortDate, weekdayName } from '../format.js';

const route = useRoute();
const router = useRouter();
const eventId = computed(() => route.params.id ?? null);
const adding = computed(() => !eventId.value);

const event = ref(null);
const courses = ref([]);
const rooms = ref([]);
const sessions = ref([]);
const offs = [watchCourses((v) => (courses.value = v), () => {}), watchRooms((v) => (rooms.value = v))];
let offEvent = null;
let offSessions = null;
onUnmounted(() => {
  offs.forEach((f) => f());
  offEvent?.();
  offSessions?.();
});

const DAY = 86_400_000;
const addDays = (iso, n) => new Date(Date.parse(`${iso}T00:00:00Z`) + n * DAY).toISOString().slice(0, 10);
const tomorrow = addDays(new Date().toISOString().slice(0, 10), 1);

const form = reactive({
  mode: 'move', // move | cancel
  courseId: route.query.ders ?? '',
  date: tomorrow,
  start: '10:00',
  end: '11:50',
  roomId: '',
  why: 'Bölüm toplantısı',
  whyOther: '',
  makeup: true,
  m: { date: tomorrow, start: '10:00', end: '11:50', roomId: '' },
});
const REASONS = ['Bölüm toplantısı', 'Öğretmen izinli', 'Resmi tatil', 'Diğer'];

watch(
  eventId,
  (id) => {
    offEvent?.();
    if (!id) return;
    let first = true;
    offEvent = watchEvent(id, (e) => {
      event.value = e;
      if (!e || !first) return;
      first = false;
      const s = localParts(e.startAt);
      const en = localParts(e.endAt);
      Object.assign(form, { courseId: e.courseId, date: s.date, start: s.time, end: en.time, roomId: e.roomId ?? '' });
      form.m = { date: addDays(s.date, 1), start: s.time, end: en.time, roomId: e.roomId ?? '' };
      // Yoklaması açılmış oturum taşınamaz; sayfa iptalle açılır.
      if (!movable.value) form.mode = 'cancel';
    });
  },
  { immediate: true },
);

const course = computed(() => courses.value.find((c) => c.id === form.courseId) ?? null);
const manageable = computed(() =>
  courses.value.filter(
    (c) => session.instAdmin || (session.roles.includes('dept_admin') && (session.claims.depts ?? []).includes(c.departmentId)) || (c.instructorUids ?? []).includes(session.user.uid),
  ),
);
watch(
  () => form.courseId,
  (cid) => {
    offSessions?.();
    sessions.value = [];
    if (cid) offSessions = watchCourseEvents(cid, (v) => (sessions.value = v), () => {});
  },
  { immediate: true },
);
// Yeni etkinlikte ilk değerler: ilk ders, dersin sınıfı ve ilk saati.
watch([manageable, course], () => {
  if (!adding.value) return;
  if (!form.courseId && manageable.value[0]) form.courseId = manageable.value[0].id;
  const c = course.value;
  if (c && !form.roomId) {
    form.roomId = c.roomId ?? '';
    const s = c.schedule?.[0];
    if (s) Object.assign(form, { start: s.start, end: s.end });
  }
});

const now = Date.now();
const openAt = computed(() => (event.value ? ms(event.value.startAt) - (event.value.openBeforeMin ?? 10) * 60_000 : 0));
const movable = computed(() => event.value?.status === 'planned' && openAt.value > now);
const cancellable = computed(() => ['planned', 'open'].includes(event.value?.status));

// ---------- önizleme ----------
const planned = computed(() => sessions.value.filter((s) => s.status !== 'cancelled').length);
const after = computed(() => {
  if (adding.value) return planned.value + 1;
  if (form.mode === 'cancel') return planned.value - 1 + (form.makeup ? 1 : 0);
  return planned.value;
});
const pct = computed(() => session.instDoc?.absenceLimitPct ?? 30);
const limit = (n) => Math.floor((n * pct.value) / 100);
const students = computed(() => event.value?.roster?.length ?? course.value?.activeCount ?? 0);
const roomName = (id) => rooms.value.find((r) => r.id === id)?.code ?? id;
const roomLabel = (r) => `${r.code ?? r.id}${r.capacity ? ` · ${r.capacity} kişilik` : ''}`;
const wd = (iso) => (iso ? weekdayName(((new Date(`${iso}T12:00:00Z`).getUTCDay() + 6) % 7) + 1) : '');

const problems = computed(() => {
  const p = [];
  const check = (w, label) => {
    if (!w.date || !w.start || !w.end) return p.push(`${label} tarih ve saatleri doldurun.`);
    if (w.end <= w.start) return p.push(`${label} bitiş başlangıçtan sonra olmalı.`);
    const a = Date.parse(`${w.date}T${w.start}:00+03:00`);
    const b = Date.parse(`${w.date}T${w.end}:00+03:00`);
    if (a <= Date.now()) return p.push(`${label} geçmişte olamaz.`);
    // Dersin iptal edilmemiş başka bir oturumuyla çakışma (düzenlenen oturumun kendisi hariç).
    const hit = sessions.value.find((s) => s.id !== eventId.value && s.status !== 'cancelled' && ms(s.startAt) < b && a < ms(s.endAt));
    if (hit) p.push(`${label} saati ${shortDate(localParts(hit.startAt).date)} ${range(hit)} oturumuyla çakışıyor.`);
  };
  if (adding.value) check(form, 'Oturumun');
  else if (form.mode === 'move') {
    if (!movable.value) p.push('Yoklaması açılmış oturum taşınamaz.');
    check(form, 'Yeni');
  } else {
    if (!cancellable.value) p.push('Oturum kapanmış ya da zaten iptal edilmiş.');
    if (form.why === 'Diğer' && !form.whyOther.trim()) p.push('İptal nedenini yazın.');
    if (form.makeup) check(form.m, 'Telafinin');
  }
  return p;
});
const goLabel = computed(() => {
  if (adding.value) return 'Etkinliği oluştur';
  if (form.mode === 'move') return 'Değişikliği kaydet';
  return form.makeup ? 'İptal et, telafi ekle' : 'Oturumu iptal et';
});

const saving = ref(false);
const saveError = ref('');
const w = (x) => ({ date: x.date, start: x.start, end: x.end, roomId: x.roomId || null });
async function go() {
  if (problems.value.length) return;
  saving.value = true;
  saveError.value = '';
  try {
    if (adding.value) {
      const r = await addEvent(form.courseId, w(form));
      router.replace(`/oturum/${r.eventId}`);
    } else if (form.mode === 'move') {
      await moveEvent(eventId.value, w(form));
      router.replace(`/oturum/${eventId.value}`);
    } else {
      const reason = form.why === 'Diğer' ? form.whyOther.trim() : form.why;
      const r = await cancelEvent(eventId.value, reason, form.makeup ? w(form.m) : null);
      router.replace(`/oturum/${r.makeupId ?? eventId.value}`);
    }
  } catch (e) {
    saveError.value = editError(e);
  } finally {
    saving.value = false;
  }
}
const back = computed(() => (eventId.value ? `/oturum/${eventId.value}` : '/etkinlikler'));
</script>

<template>
  <RouterLink class="back" :to="back"><Icon name="back" small />{{ eventId ? 'Oturum' : 'Etkinlikler' }}</RouterLink>
  <div class="ptop">
    <div class="t">
      <h3>{{ adding ? 'Yeni etkinlik' : 'Oturumu düzenle' }}</h3>
      <span v-if="event">{{ String(event.title ?? '').split(' · ')[0] }} · <span class="num">{{ course?.code }}</span> · {{ dayName(event.startAt) }} <span class="num">{{ range(event) }}</span> · {{ event.roomId }}</span>
      <span v-else>Etkinlikler · telafi ya da ek oturum, tek sefer</span>
    </div>
    <RouterLink class="btn ghost sm" :to="back">Vazgeç</RouterLink>
    <button class="btn blue sm" :disabled="!!problems.length || saving || (!adding && !event)" @click="go">{{ saving ? 'Kaydediliyor…' : goLabel }}</button>
  </div>
  <p v-if="saveError" class="err">{{ saveError }}</p>

  <div class="formgrid">
    <div class="card fs">
      <template v-if="adding">
        <div class="fld">
          <label for="e-ders">Ders</label>
          <div class="inp"><Icon name="book" /><select id="e-ders" v-model="form.courseId" style="appearance:none"><option v-for="c in manageable" :key="c.id" :value="c.id">{{ c.code }} · {{ c.name }}</option></select><Icon name="down" /></div>
          <p class="help">Öğrenci listesi dersten gelir ({{ course?.activeCount ?? 0 }} öğrenci). Haftalık oturumlar dersin saatlerinden kendiliğinden oluşur; burası tek seferlik telafi ya da ek oturum içindir.</p>
        </div>
      </template>
      <div v-else class="fld">
        <span id="lb-om" class="lb">Ne değişecek?</span>
        <div class="seg flat" role="group" aria-labelledby="lb-om">
          <button :aria-pressed="form.mode === 'move'" :disabled="!movable" @click="form.mode = 'move'">Saat ya da sınıf</button>
          <button :aria-pressed="form.mode === 'cancel'" :disabled="!cancellable" @click="form.mode = 'cancel'">İptal</button>
        </div>
        <p class="help">Yalnızca bu oturum değişir; dersin haftalık saati aynı kalır. Yoklaması alınmış oturum iptal edilemez, yoklama listesinden düzeltilir.<template v-if="!movable && cancellable"> Yoklaması açıldığı için saati değiştirilemez.</template></p>
      </div>

      <div v-if="adding || form.mode === 'move'" class="fs">
        <div class="row3">
          <div class="fld"><label for="o-t">Tarih</label><div class="inp"><Icon name="cal" /><input id="o-t" v-model="form.date" type="date" class="num"></div><p class="help">{{ wd(form.date) }}</p></div>
          <div class="fld"><label for="o-b">Başlangıç</label><div class="inp"><Icon name="clock" /><input id="o-b" v-model="form.start" type="time" class="num"></div></div>
          <div class="fld"><label for="o-s">Bitiş</label><div class="inp"><Icon name="clock" /><input id="o-s" v-model="form.end" type="time" class="num"></div></div>
        </div>
        <div class="fld">
          <label for="o-room">Sınıf</label>
          <div class="inp"><Icon name="door" /><select id="o-room" v-model="form.roomId" style="appearance:none"><option v-for="r in rooms" :key="r.id" :value="r.id">{{ roomLabel(r) }}</option></select><Icon name="down" /></div>
          <p class="help">Dersin sınıfı {{ roomName(course?.roomId) || '—' }}. Cihazı öğretmen derse girmeden kendi telefonundan yükler.</p>
        </div>
      </div>

      <div v-else class="fs">
        <div class="fld">
          <label for="o-why">Neden</label>
          <div class="inp"><select id="o-why" v-model="form.why" style="appearance:none"><option v-for="r in REASONS" :key="r">{{ r }}</option></select><Icon name="down" /></div>
          <div v-if="form.why === 'Diğer'" class="inp" style="margin-top:8px"><input v-model="form.whyOther" maxlength="80" placeholder="Nedeni yazın" aria-label="İptal nedeni"></div>
          <p class="help">Öğrenciler bu nedeni ders listesinde görür.</p>
        </div>
        <div class="subbox">
          <label class="cbrow">
            <button class="cb" role="checkbox" :aria-checked="form.makeup" aria-label="Telafi oturumu ekle" @click.prevent="form.makeup = !form.makeup"><Icon name="check" /></button>
            <span><b>Telafi oturumu ekle</b><span>Aynı öğrenci listesiyle, tek sefer</span></span>
          </label>
          <div v-if="form.makeup" class="fs" style="gap:14px">
            <div class="row3">
              <div class="fld"><label for="o-tt">Tarih</label><div class="inp"><Icon name="cal" /><input id="o-tt" v-model="form.m.date" type="date" class="num"></div><p class="help">{{ wd(form.m.date) }}</p></div>
              <div class="fld"><label for="o-tb">Başlangıç</label><div class="inp"><Icon name="clock" /><input id="o-tb" v-model="form.m.start" type="time" class="num"></div></div>
              <div class="fld"><label for="o-ts">Bitiş</label><div class="inp"><Icon name="clock" /><input id="o-ts" v-model="form.m.end" type="time" class="num"></div></div>
            </div>
            <div class="fld">
              <label for="o-troom">Sınıf</label>
              <div class="inp"><Icon name="door" /><select id="o-troom" v-model="form.m.roomId" style="appearance:none"><option v-for="r in rooms" :key="r.id" :value="r.id">{{ roomLabel(r) }}</option></select><Icon name="down" /></div>
            </div>
          </div>
        </div>
      </div>
    </div>

    <aside class="prev" aria-live="polite">
      <small>Etkisi</small>
      <p class="big"><b class="num">{{ after }}</b><span>oturum</span></p>
      <p class="pv-part"><span class="num">{{ course?.code ?? '—' }}</span> · <span class="num">{{ students }}</span> öğrenci · bu dönem</p>
      <ul class="dates">
        <li>Devamsızlık hakkı<span class="num">{{ limit(planned) === limit(after) ? limit(after) : `${limit(planned)} → ${limit(after)}` }} oturum</span></li>
        <li v-if="adding || form.mode === 'move'">{{ adding ? 'Oturum' : 'Yeni saat' }}<span class="num">{{ form.date ? shortDate(form.date) : '—' }} {{ form.start }}–{{ form.end }}</span></li>
        <li v-if="!adding && form.mode === 'cancel'">İptal<span>{{ form.why === 'Diğer' ? form.whyOther || '—' : form.why }}</span></li>
        <li v-if="!adding && form.mode === 'cancel' && form.makeup">Telafi<span class="num">{{ form.m.date ? shortDate(form.m.date) : '—' }} {{ form.m.start }}–{{ form.m.end }}</span></li>
      </ul>
      <div class="ssid"><Icon name="device" /><span>{{ adding ? 'Öğretmen telafiden önce oturumu kendi telefonundan cihaza yükler.' : 'Oturum cihazdan düşer; taşındıysa öğretmen yeni saatte yeniden yükler.' }}</span></div>
      <div class="ssid"><Icon name="bell" /><span>Öğrenciler değişikliği uygulamadaki ders listesinde görür. Bildirim gönderimi sonraki aşamada.</span></div>
      <p v-for="p in problems" :key="p" class="pv-warn"><Icon name="alert" /><span>{{ p }}</span></p>
    </aside>
  </div>
</template>
