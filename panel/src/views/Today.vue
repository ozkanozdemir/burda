<script setup>
// Bugün (PROJE.md §3.5): bugünkü dersler ve açık dersin canlı yoklaması.
import { computed, onMounted, onUnmounted, ref, watch } from 'vue';
import { useRouter } from 'vue-router';
import Icon from '../components/Icon.vue';
import Avatar from '../components/Avatar.vue';
import RequestsCard from '../components/RequestsCard.vue';
import { session } from '../session.js';
import { addToCourse, watchEventsBetween } from '../data.js';
import { useEvent } from '../useEvent.js';
import { dayName, maskNo, minutesText, ms, phase, range, time, timeSec, todayBounds } from '../format.js';

const now = ref(Date.now());
const tick = setInterval(() => (now.value = Date.now()), 15_000);
onUnmounted(() => clearInterval(tick));

const events = ref([]);
const error = ref('');
let off = () => {};
onMounted(() => {
  const [from, to] = todayBounds();
  off = watchEventsBetween(from, to, (v) => (events.value = v), (e) => (error.value = e.message));
});
onUnmounted(() => off());

const chosen = ref(null);
const lessons = computed(() => events.value.map((e) => ({ e, p: phase(e, now.value) })));
// Açık ders: seçilen, yoksa canlı olan, yoksa sıradaki ilk ders.
const focus = computed(
  () =>
    lessons.value.find((l) => l.e.id === chosen.value)?.e ??
    lessons.value.find((l) => l.p === 'live')?.e ??
    lessons.value.find((l) => l.p === 'soon')?.e ??
    null,
);
const focusId = computed(() => focus.value?.id ?? null);
const { event, rows, counts, waiting, requestRows } = useEvent(focusId);
const router = useRouter();
const openRequests = computed(() => requestRows.value.filter((q) => q.open).length);
const live = computed(() => event.value && phase(event.value, now.value) === 'live');

const first = computed(() => (session.name || '').split(/\s+/).filter((w) => !/^(dr|doç|prof|öğr)\.?$/i.test(w))[0] ?? '');
const hello = computed(() => {
  const h = Number(new Intl.DateTimeFormat('tr-TR', { hour: 'numeric', hour12: false, timeZone: 'Europe/Istanbul' }).format(now.value));
  return h < 12 ? 'Günaydın' : h < 18 ? 'İyi günler' : 'İyi akşamlar';
});

const came = computed(() => counts.value.present + counts.value.late);
const total = computed(() => counts.value.roster);
const pct = (n) => (total.value ? Math.min(100, (n / total.value) * 100) : 0);
const stackStyle = computed(() => ({ '--a': `${pct(came.value)}%`, '--b': `${pct(came.value + waiting.value)}%` }));
const absentNow = computed(() => Math.max(0, total.value - came.value - counts.value.excused - waiting.value));

// Pencere: geç sayılma anına kadar "Geç sayılmaya", sonra ders bitişine kadar "Ders bitiyor".
const win = computed(() => {
  const e = event.value;
  if (!e) return null;
  const lateAt = ms(e.startAt) + (e.lateAfterMin ?? 15) * 60_000;
  const end = ms(e.endAt);
  if (now.value < ms(e.startAt)) return { label: 'Ders başlıyor', left: ms(e.startAt) - now.value, at: e.startAt };
  if (now.value < lateAt) return { label: 'Geç sayılmaya', left: lateAt - now.value, at: lateAt };
  return { label: 'Ders bitiyor', left: Math.max(0, end - now.value), at: e.endAt };
});

const feed = computed(() =>
  rows.value
    .filter((r) => r.att)
    .sort((a, b) => (b.at ?? 0) - (a.at ?? 0))
    .slice(0, 12),
);
const unseen = computed(() => rows.value.filter((r) => !r.att && r.status === 'absent').sort((a, b) => a.name.localeCompare(b.name, 'tr')));

// Yeni gelen satır kısa bir parlama alır; ilk yüklemede (bir anda gelen çok kayıt) almaz.
const seen = new Set();
const fresh = ref(new Set());
watch(feed, (v) => {
  const n = v.filter((r) => !seen.has(r.sid)).map((r) => r.sid);
  n.forEach((sid) => seen.add(sid));
  if (!n.length || n.length > 3) return;
  fresh.value = new Set(n);
  setTimeout(() => (fresh.value = new Set()), 2500);
});
watch(focusId, () => seen.clear());

// Sayı artınca yuvarlanır.
const roll = ref(false);
watch(came, (v, o) => {
  if (o > 0 && v > o) { // ilk yüklemede yuvarlanmaz
    roll.value = false;
    requestAnimationFrame(() => (roll.value = true));
  }
});

const adding = ref(new Set());
const added = ref(new Set());
async function add(r) {
  adding.value = new Set([...adding.value, r.sid]);
  try {
    await addToCourse(event.value, r.att);
    added.value = new Set([...added.value, r.sid]);
  } catch (e) {
    alert(`Derse eklenemedi: ${e.code ?? e.message}`);
  } finally {
    adding.value.delete(r.sid);
    adding.value = new Set(adding.value);
  }
}

const chip = (p) => ({ live: ['chip live', 'Canlı'], soon: ['chip blue', 'Sırada'], done: ['chip ok', 'Bitti'], cancelled: ['chip', 'İptal'] })[p];
const via = (r) => (r.att.source === 'manual' ? `Elle · ${(r.att.reason ?? 'düzeltme').toLocaleLowerCase('tr-TR')}` : 'eşleşmiş telefon');
</script>

<template>
  <div class="ptop">
    <div class="t">
      <h3>{{ hello }}{{ first ? `, ${first}` : '' }}</h3>
      <span>{{ dayName(now) }} · bugün {{ events.length }} ders</span>
    </div>
  </div>
  <p v-if="error" class="err">{{ error }}</p>

  <div v-if="lessons.length" class="lessons">
    <button
      v-for="{ e, p } in lessons"
      :key="e.id"
      :class="['les', { on: e.id === focusId && p !== 'cancelled', cancel: p === 'cancelled' }]"
      :aria-pressed="e.id === focusId"
      @click="chosen = e.id"
    >
      <div class="tm"><span class="num">{{ time(e.startAt) }}</span><span :class="chip(p)[0]"><span v-if="p === 'live'" class="d"></span>{{ chip(p)[1] }}</span></div>
      <b>{{ e.title?.split(' · ')[0] ?? e.courseId }}</b>
      <span class="num">{{ e.courseId?.toLocaleUpperCase('tr-TR') }} · {{ e.roomId }}<template v-if="e.counts"> · {{ e.counts.present + e.counts.late }} / {{ e.counts.roster }}</template></span>
    </button>
  </div>
  <div v-else class="card"><p class="empty">Bugün dersin yok. Oturumlar dersin haftalık programından kendiliğinden oluşur; <RouterLink to="/dersler">Dersler</RouterLink> sayfasında görünür.</p></div>

  <template v-if="event">
    <div class="livegrid">
      <div class="livecard">
        <div class="r1">
          <div>
            <h4>{{ event.title?.split(' · ')[0] }}</h4>
            <p class="meta"><span v-if="live" class="pd" aria-hidden="true"></span><span v-if="live" class="sr">Canlı. </span><span class="num">{{ range(event) }}</span> · {{ event.roomId }}<template v-if="event.kind === 'makeup'"> · telafi</template></p>
            <p class="meta"><span class="num">{{ event.courseId?.toLocaleUpperCase('tr-TR') }}</span> · <span class="num">{{ total }}</span> kayıtlı öğrenci · {{ (event.deviceIds ?? []).join(', ') || 'cihazsız' }}</p>
          </div>
          <div v-if="win && live" class="win"><small>{{ win.label }}</small><b class="num">{{ minutesText(Math.ceil(win.left / 60000)) }}</b><small class="num">{{ time(win.at) }}'de</small></div>
        </div>
        <div class="count" aria-live="polite">
          <span :class="['n', 'num', { roll }]">{{ came }}</span><span class="of num">/ {{ total }}</span><span class="lbl">geldi</span>
        </div>
        <div>
          <div class="stack" :style="stackStyle" role="img" :aria-label="`${total} öğrenciden ${came}'i burda, ${waiting}'i yolda, ${absentNow}'i henüz yok`"><i class="s-ok"></i><i class="s-wait"></i></div>
          <div class="legend" style="margin-top:12px"><span><i></i>Burda <b class="num">{{ came }}</b></span><span><i class="w"></i>Yolda <b class="num">{{ waiting }}</b></span><span><i class="g"></i>Henüz yok <b class="num">{{ absentNow }}</b></span></div>
        </div>
        <div class="foot">
          <span class="dev"><Icon name="wave" small /><span>{{ live ? 'Yoklama açık' : phase(event, now) === 'soon' ? `${time(ms(event.startAt) - (event.openBeforeMin ?? 10) * 60000)}'de açılır` : 'Yoklama kapandı' }} · geç sayılma {{ event.lateAfterMin ?? 15 }}. dakikadan sonra</span></span>
          <RouterLink class="btn sm w" :to="`/oturum/${event.id}`">Yoklama listesi</RouterLink>
        </div>
      </div>
      <div class="stiles">
        <div class="st3 ok"><small>Burda</small><span class="v num">{{ came }}</span><span>{{ counts.late ? `${counts.late}'i geç` : 'Telefondan gelen makbuz' }}</span></div>
        <div class="st3 wait"><small>Yolda</small><span class="v num">{{ waiting }}</span><span>Makbuzu aldı, telefonundan gelecek</span></div>
        <div class="st3 bad"><small>Henüz yok</small><span class="v num">{{ absentNow }}</span><span>{{ counts.excused ? `${counts.excused} mazeretli hariç` : 'Listede olup gelmeyen' }}</span></div>
      </div>
    </div>

    <RequestsCard
      v-if="openRequests"
      :event-id="event.id"
      :requests="requestRows"
      :can-edit="event.status !== 'cancelled'"
      only-open
      @fix="(q) => router.push({ path: `/oturum/${event.id}`, query: { istek: q.sid } })"
    />

    <div class="feedgrid">
      <div class="card">
        <div class="card-h"><h4>Canlı akış</h4><span class="chip">Son gelenler</span></div>
        <ul v-if="feed.length" class="feed">
          <li v-for="r in feed" :key="r.sid" :class="{ unl: r.status === 'unlisted', new: fresh.has(r.sid) }">
            <Avatar :name="r.name" />
            <div class="who">
              <b>{{ r.name }}</b>
              <span v-if="r.status === 'unlisted'">Listede yok · <span class="num">{{ maskNo(r.no) }}</span></span>
              <span v-else><span class="num">{{ maskNo(r.no) }}</span> · {{ via(r) }}</span>
            </div>
            <button v-if="r.status === 'unlisted' || added.has(r.sid)" class="addbtn" :disabled="added.has(r.sid) || adding.has(r.sid)" @click="add(r)">
              {{ added.has(r.sid) ? 'Eklendi' : 'Derse ekle' }}
            </button>
            <time v-else class="num">{{ timeSec(r.at) }}</time>
          </li>
        </ul>
        <p v-else class="empty">Henüz kimse gelmedi. Öğrenci makbuzu gönderince burada belirir.</p>
      </div>
      <div class="card">
        <div class="card-h"><h4>Henüz görünmeyen <span class="num" style="color:var(--muted)">{{ unseen.length }}</span></h4><RouterLink class="btn sm ghost" :to="`/oturum/${event.id}`">Elle işaretle</RouterLink></div>
        <p v-if="waiting" class="pend"><Icon name="device" small /><span><b class="num">{{ waiting }}</b> öğrenci makbuzunu aldı, telefonundan henüz göndermedi. Gelince listeden düşer.</span></p>
        <ul v-if="unseen.length" class="absent">
          <li v-for="r in unseen" :key="r.sid"><Avatar :name="r.name" :size="32" />{{ r.name }}</li>
        </ul>
        <p v-else class="empty">Listedeki herkes geldi.</p>
      </div>
    </div>
  </template>
</template>
