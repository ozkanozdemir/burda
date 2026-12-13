<script setup>
// Etkinlikler (PROJE.md §3.5): haftalık takvim ya da liste. Oturumlar dersin haftalık programından kendiliğinden oluşur;
// elle yapılanlar telafi ya da ek oturum (Yeni etkinlik), tek oturumun saatini ya da sınıfını değiştirme ve iptal
// (oturumun sayfasında Oturumu düzenle).
import { computed, onUnmounted, ref, watch } from 'vue';
import { useRouter } from 'vue-router';
import Icon from '../components/Icon.vue';
import { session } from '../session.js';
import { watchCourses, watchEventsBetween } from '../data.js';
import { isoDay, ms, phase, range, time, todayBounds } from '../format.js';

const router = useRouter();
const DAY = 86_400_000;
// Haftanın pazartesisi (İstanbul).
const monday = (t) => {
  const [start] = todayBounds(t);
  const wd = (new Date(start + 3 * 3600_000).getUTCDay() + 6) % 7;
  return start - wd * DAY;
};
const week = ref(monday(Date.now()));
const view = ref('week');
const events = ref([]);
const courses = ref([]);
const error = ref('');
let off = null;
watch(
  week,
  (w) => {
    off?.();
    off = watchEventsBetween(w, w + 7 * DAY, (v) => (events.value = v), (e) => (error.value = e.message));
  },
  { immediate: true },
);
const offCourses = watchCourses((v) => (courses.value = v), () => {});
onUnmounted(() => {
  off?.();
  offCourses();
});
const now = ref(Date.now());
const tick = setInterval(() => (now.value = Date.now()), 30_000);
onUnmounted(() => clearInterval(tick));

const codeOf = (e) => courses.value.find((c) => c.id === e.courseId)?.code ?? String(e.courseId ?? '').toLocaleUpperCase('tr-TR');
const nameOf = (e) => String(e.title ?? '').split(' · ')[0] || codeOf(e);
const fmtDay = new Intl.DateTimeFormat('tr-TR', { timeZone: 'Europe/Istanbul', day: 'numeric' });
const fmtShort = new Intl.DateTimeFormat('tr-TR', { timeZone: 'Europe/Istanbul', weekday: 'short' });
const fmtMonth = new Intl.DateTimeFormat('tr-TR', { timeZone: 'Europe/Istanbul', day: 'numeric', month: 'long', year: 'numeric' });
const weekLabel = computed(() => `${fmtDay.format(week.value)}–${fmtMonth.format(week.value + 6 * DAY)}`);
const cancelled = computed(() => events.value.filter((e) => e.status === 'cancelled').length);

// Takvim: hafta sonu oturumu varsa yedi gün; saat aralığı 08:00–17:00, oturuma göre genişler. Satır yarım saat.
const days = computed(() => {
  const weekend = events.value.some((e) => (ms(e.startAt) - week.value) / DAY >= 5);
  return Array.from({ length: weekend ? 7 : 5 }, (_, i) => week.value + i * DAY);
});
const hourOf = (t) => (t - todayBounds(t)[0]) / 3600_000;
const span = computed(() => {
  let lo = 8;
  let hi = 17;
  for (const e of events.value) {
    lo = Math.min(lo, Math.floor(hourOf(ms(e.startAt))));
    hi = Math.max(hi, Math.ceil(hourOf(ms(e.endAt))));
  }
  return [lo, Math.min(24, hi)];
});
const gridStyle = computed(() => ({
  gridTemplateColumns: `52px repeat(${days.value.length},minmax(128px,1fr))`,
  gridTemplateRows: `auto repeat(${(span.value[1] - span.value[0]) * 2},28px)`,
}));
const today = computed(() => isoDay(now.value));
const cell = (e) => {
  const col = Math.floor((ms(e.startAt) - week.value) / DAY) + 2;
  const from = Math.round((hourOf(ms(e.startAt)) - span.value[0]) * 2) + 2;
  const len = Math.max(2, Math.round(((ms(e.endAt) - ms(e.startAt)) / 3600_000) * 2));
  return { gridColumn: col, gridRow: `${from} / span ${len}` };
};
const cls = (e) => ({ live: 'live', soon: 'soon', done: 'done', cancelled: 'cancel' })[phase(e, now.value)];
const right = (e) => {
  if (e.status === 'cancelled') return `İptal: ${e.cancelReason === 'schedule' ? 'programdan çıktı' : e.cancelReason}`;
  const p = phase(e, now.value);
  if (p === 'live') return 'canlı';
  if (p === 'done') return e.counts ? `${e.counts.present + e.counts.late} / ${e.counts.roster}` : e.untaken ? 'Yoklama alınmadı' : '';
  return '';
};
const canAdd = session.instAdmin || session.roles.some((r) => r === 'dept_admin' || r === 'instructor');
const go = (e) => router.push(`/oturum/${e.id}`);
</script>

<template>
  <div class="ptop">
    <div class="t"><h3>Etkinlikler</h3><span>Bu hafta {{ events.length }} oturum<template v-if="cancelled">, {{ cancelled }}'i iptal</template></span></div>
    <div class="wknav">
      <button aria-label="Önceki hafta" @click="week -= 7 * DAY"><Icon name="back" /></button>
      <b class="num">{{ weekLabel }}</b>
      <button aria-label="Sonraki hafta" @click="week += 7 * DAY"><Icon name="chev" /></button>
    </div>
    <div class="seg"><button :aria-pressed="view === 'week'" @click="view = 'week'">Hafta</button><button :aria-pressed="view === 'list'" @click="view = 'list'">Liste</button></div>
    <RouterLink v-if="canAdd" class="btn blue sm" to="/etkinlikler/yeni"><Icon name="plus" small />Yeni etkinlik</RouterLink>
  </div>
  <p v-if="error" class="err">{{ error }}</p>

  <div v-if="view === 'week'" class="card">
    <div class="cal-wrap" tabindex="0" aria-label="Haftalık takvim, yatay kaydırılabilir">
      <div class="cal" :style="gridStyle">
        <span v-for="(d, i) in days" :key="d" :class="['dh', { today: isoDay(d) === today }]" :style="{ gridColumn: i + 2 }">{{ fmtShort.format(d) }}<b class="num">{{ fmtDay.format(d) }}</b></span>
        <template v-for="h in span[1] - span[0]" :key="h">
          <span class="hr num" :style="{ gridRow: (h - 1) * 2 + 2 }">{{ String(span[0] + h - 1).padStart(2, '0') }}:00</span>
          <i class="ln" :style="{ gridRow: (h - 1) * 2 + 2 }"></i>
        </template>
        <a v-for="e in events" :key="e.id" :class="['ev', cls(e)]" :style="cell(e)" :href="`/oturum/${e.id}`" @click.prevent="go(e)">
          <b>{{ nameOf(e) }}</b>
          <span class="num">{{ codeOf(e) }} · {{ e.roomId }} · {{ time(e.startAt) }}</span>
          <i v-if="e.kind === 'makeup'" class="tag">Telafi · tek sefer</i>
          <span v-if="right(e)" class="r num">{{ right(e) }}</span>
        </a>
      </div>
    </div>
    <p v-if="!events.length" class="empty">Bu hafta oturum yok.</p>
    <div class="callg"><span class="chip"><span class="d"></span>Bitti, sonuç kartta</span><span class="chip blue live"><span class="d"></span>Canlı</span><span class="chip blue">Sırada</span><span class="chip">İptal</span></div>
  </div>

  <div v-else class="card">
    <ul class="sessions">
      <li v-for="e in events" :key="e.id">
        <RouterLink :to="`/oturum/${e.id}`">
          <span class="dt num">{{ fmtShort.format(ms(e.startAt)) }} {{ fmtDay.format(ms(e.startAt)) }}</span>
          <span class="m num"><b style="color:var(--ink)">{{ codeOf(e) }}</b> · {{ nameOf(e) }} · {{ range(e) }} · {{ e.roomId }}<template v-if="e.kind === 'makeup'"> · telafi</template></span>
          <span v-if="right(e)" class="r num">{{ right(e) }}</span>
          <span :class="['chip', { live: 'blue live', soon: 'blue', done: 'ok', cancelled: '' }[phase(e, now)]]">{{ { live: 'Canlı', soon: 'Sırada', done: 'Bitti', cancelled: 'İptal' }[phase(e, now)] }}</span>
        </RouterLink>
      </li>
    </ul>
    <p v-if="!events.length" class="empty">Bu hafta oturum yok.</p>
  </div>
</template>
