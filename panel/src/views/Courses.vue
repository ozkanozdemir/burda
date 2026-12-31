<script setup>
// Dersler (PROJE.md §3.5): solda ders kartları, sağda ders. Telefonda önce liste, sonra ders. Oran ve sıra uygulamadaki
// staff/courses.dart ile aynı: alınmamış ve iptal oturum ortalamaya girmez, payda mazeretlileri saymaz.
import { computed, nextTick, onUnmounted, reactive, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import Avatar from '../components/Avatar.vue';
import Chip from '../components/Chip.vue';
import Icon from '../components/Icon.vue';
import Modal from '../components/Modal.vue';
import PageHead from '../components/PageHead.vue';
import SearchBox from '../components/SearchBox.vue';
import Seg from '../components/Seg.vue';
import Skel from '../components/Skel.vue';
import StateCard from '../components/StateCard.vue';
import { session } from '../session.js';
import { memberNames, setEnrollmentStatus, watchCourseEvents, watchCourses, watchEnrollments, watchEventsBetween, watchTerms } from '../data.js';
import { cancelText, noName, openAt, phase, taken } from '../attendance.js';
import { dayAbbr, dayMonth, errorText, isoDay, maskNo, matches, ms, pct, range, relDay, roomOf, time, todayBounds, weekdayName } from '../format.js';
import { reached } from '../requests.js';
import { now, offlineSince, toast, toSearch } from '../ui.js';

const route = useRoute();
const router = useRouter();

// Dar ekranda liste ve ders ayrı sayfadır.
const mq = matchMedia('(max-width: 900px)');
const narrow = ref(mq.matches);
const onMq = () => (narrow.value = mq.matches);
mq.addEventListener('change', onMq);

// ---------- dersler ----------
const courses = ref(null);
const week = ref(null); // kartlardaki sıradaki oturum; iki hafta: araya bir tatil girse de haftalık dersin sonraki saati içindedir
const terms = ref([]);
const error = ref('');
let offs = [];
function load() {
  offs.forEach((f) => f());
  error.value = '';
  const [from] = todayBounds();
  offs = [
    watchCourses((v) => ((courses.value = v), (error.value = '')), (e) => (error.value = errorText(e, 'Dersler yüklenemedi'))),
    watchEventsBetween(from, from + 15 * 86_400_000, (v) => (week.value = v), () => (week.value ??= [])),
    watchTerms((v) => (terms.value = v)),
  ];
}
load();

const next = computed(() => {
  const m = new Map();
  for (const e of week.value ?? []) if (['live', 'soon'].includes(phase(e, now.value)) && !m.has(e.courseId)) m.set(e.courseId, e);
  return m;
});
const isLive = (e) => !!e && phase(e, now.value) === 'live';

// Dönem: açık dersin dönemi, değilse seçilen, o da yoksa içinde bulunulan (yoksa sıradaki) dönem.
const termDoc = (id) => terms.value.find((t) => t.id === id);
const termIds = computed(() =>
  [...new Set((courses.value ?? []).map((c) => c.termId).filter(Boolean))].sort((a, b) => String(termDoc(b)?.startDate ?? b).localeCompare(String(termDoc(a)?.startDate ?? a))),
);
const thisTerm = computed(() => {
  const today = isoDay(now.value);
  const open = termIds.value.filter((id) => (termDoc(id)?.endDate ?? '') >= today);
  return open.at(-1) ?? termIds.value[0] ?? null;
});
const chosen = ref(null);
const routed = computed(() => courses.value?.find((c) => c.id === route.params.id) ?? null);
const term = computed({
  get: () => routed.value?.termId ?? (termIds.value.includes(chosen.value) ? chosen.value : thisTerm.value),
  set(v) {
    chosen.value = v;
    if (route.params.id) router.replace('/dersler');
  },
});

const inTerm = computed(() => {
  const at = (c) => ms(next.value.get(c.id)?.startAt) ?? Infinity;
  return (courses.value ?? []).filter((c) => (c.termId ?? null) === term.value).sort((a, b) => (at(a) === at(b) ? String(a.code).localeCompare(String(b.code), 'tr') : at(a) - at(b)));
});
const q = ref('');
const shown = computed(() => inTerm.value.filter((c) => matches(q.value, [c.name, c.code])));
// Sıra sonradan değişmesin diye haftanın dersleri de beklenir.
const ready = computed(() => courses.value && week.value);

// Adreste ders yoksa geniş ekranda ilki açılır; sıra saatle değişince açık ders değişmez.
const auto = ref(null);
watch(
  [ready, inTerm],
  () => {
    if (ready.value && !inTerm.value.some((c) => c.id === auto.value)) auto.value = inTerm.value[0]?.id ?? null;
  },
  { immediate: true },
);
const id = computed(() => route.params.id || (narrow.value ? null : auto.value) || null);
const course = computed(() => courses.value?.find((c) => c.id === id.value) ?? null);
const single = computed(() => narrow.value && !!route.params.id);

// Dersi düzenleyebilir ve listesini değiştirebilir (kurallardaki canManage).
const canCreate = session.instAdmin || session.roles.some((r) => r === 'dept_admin' || r === 'instructor');
const canManage = (c) =>
  !!c && (session.instAdmin || (session.roles.includes('dept_admin') && (session.claims.depts ?? []).includes(c.departmentId)) || (c.instructorUids ?? []).includes(session.user.uid));
const canList = computed(() => (courses.value ?? []).some(canManage));

// Gün ve saat satır sonunda bölünmez.
const schedule = (c) =>
  [...(c.schedule ?? [])]
    .sort((a, b) => a.day - b.day || String(a.start).localeCompare(b.start))
    .map((s) => `${weekdayName(s.day)}\u00a0${s.start}\u2060–\u2060${s.end}${s.roomId && s.roomId !== c.roomId ? ` (${roomOf(s)})` : ''}`)
    .join(', ');
const dots = (...parts) => parts.filter(Boolean).join(' · ');
const students = (c) => (c.activeCount ? `${c.activeCount} öğrenci` : 'liste boş');

// ---------- açık ders ----------
const sessions = ref(null);
const roster = ref(null);
const teachers = ref(null);
const fails = reactive({ sessions: '', roster: '' });
const tab = ref('sessions');
const allPast = ref(false);
const allAhead = ref(false);
const withOut = ref(false);
const find = ref('');
const kind = ref('all');
let detail = [];
function open(cid) {
  detail.forEach((f) => f());
  detail = [];
  sessions.value = roster.value = null;
  Object.assign(fails, { sessions: '', roster: '' });
  if (!cid) return;
  detail = [
    watchCourseEvents(cid, (v) => ((sessions.value = v), (fails.sessions = '')), (e) => (fails.sessions = errorText(e, 'Oturumlar yüklenemedi'))),
    watchEnrollments(cid, (v) => ((roster.value = v), (fails.roster = '')), (e) => (fails.roster = errorText(e, 'Öğrenciler yüklenemedi'))),
  ];
}
// Ders bulunmadan (silinmiş, yetkisiz) dinlenmez.
watch(
  () => course.value?.id,
  (cid) => {
    allPast.value = allAhead.value = withOut.value = false;
    find.value = '';
    kind.value = 'all';
    open(cid);
  },
  { immediate: true },
);
watch(
  () => (course.value ? JSON.stringify(course.value.instructorUids ?? []) : null),
  async (key) => {
    teachers.value = null;
    if (!key) return;
    const uids = JSON.parse(key);
    const names = uids.length ? Object.values(await memberNames(uids)).join(', ') : 'öğretmen atanmadı';
    if (key === JSON.stringify(course.value?.instructorUids ?? [])) teachers.value = names;
  },
  { immediate: true },
);
onUnmounted(() => {
  [...offs, ...detail].forEach((f) => f());
  mq.removeEventListener('change', onMq);
});

// ---------- oturumlar ----------
const doneBy = (s) => {
  const p = phase(s, now.value);
  return p === 'done' || (p === 'cancelled' && ms(s.endAt) <= now.value);
};
// Haftalık saat ya da tatil değişince programdan düşen oturum hiç yapılmamıştır; istenince görünür.
const isOut = (s) => s.status === 'cancelled' && s.cancelReason === 'schedule';
const out = computed(() => (sessions.value ?? []).filter(isOut).length);
const listed = computed(() => (sessions.value ?? []).filter((s) => withOut.value || !isOut(s)));
const past = computed(() => listed.value.filter(doneBy).reverse());
const ahead = computed(() => listed.value.filter((s) => !doneBy(s)));
const live = computed(() => ahead.value.filter(isLive));
const coming = computed(() => ahead.value.filter((s) => !isLive(s)));

/** Bitmiş oturumun sayıları; yoklama alınmadıysa ya da sayılar henüz gelmediyse null. Sayılardaki roster eski oturumlarda derse sonradan eklenenleri bilmez. */
function tally(s) {
  const k = s.counts;
  if (!k || phase(s, now.value) !== 'done' || !taken(s)) return null;
  const came = k.present + k.late;
  return { came, excused: k.excused, base: came + k.absent, total: came + k.absent + k.excused };
}
/** Sayısı olmayan oturumun sözü. Alınmadı kararını sunucu oturumu kapatırken verir; ders bitiminden sonra birkaç dakika sürer. */
const why = (s) => (phase(s, now.value) === 'cancelled' ? 'İptal' : s.status === 'closed' && !taken(s) ? 'Yoklama alınmadı' : 'Sayılıyor');

const average = computed(() => {
  const sum = { came: 0, base: 0, excused: 0, held: 0 };
  for (const t of past.value.map(tally)) {
    if (!t) continue;
    sum.held++;
    for (const k of ['came', 'base', 'excused']) sum[k] += t[k];
  }
  return sum.base ? { ...sum, rate: sum.came / sum.base } : null;
});
const left = computed(() => ahead.value.filter((s) => s.status !== 'cancelled').length);

// Devam grafiği: her sütun bir oturum, eskiden yeniye. Henüz sayılmamış oturum çizilmez.
const bars = computed(() =>
  past.value.filter((s) => !isOut(s) && (tally(s) || why(s) !== 'Sayılıyor')).reverse().map((s) => {
    const t = tally(s);
    const day = `${dayMonth(s.startAt)} ${dayAbbr(s.startAt)}`;
    if (!t?.base) return { id: s.id, mark: phase(s, now.value) === 'cancelled' ? 'off' : 'none', day, text: t ? 'herkes mazeretli' : why(s).toLocaleLowerCase('tr-TR') };
    return { id: s.id, mark: 'held', day, rate: t.came / t.base, value: pct(t.came / t.base), text: `${t.came} / ${t.total} geldi${t.excused ? `, ${t.excused} mazeretli` : ''}` };
  }),
);
const marks = computed(() => ({ none: bars.value.filter((b) => b.mark === 'none').length, off: bars.value.filter((b) => b.mark === 'off').length }));
const summary = computed(() => {
  const held = bars.value.filter((b) => b.mark === 'held').sort((a, b) => a.rate - b.rate);
  const [low, high] = [held[0], held.at(-1)];
  return `${held.length} oturumun devam oranı: en düşük ${low.value} (${low.day}), en yüksek ${high.value} (${high.day})${marks.value.none ? `, ${marks.value.none} oturumda yoklama alınmadı` : ''}${marks.value.off ? `, ${marks.value.off} oturum iptal` : ''}.`;
});
const hot = ref(null);
// Sütunlar tek Tab durağıdır; içinde ok tuşlarıyla gezilir.
const cur = ref(null);
const barOn = computed(() => (bars.value.some((b) => b.id === cur.value) ? cur.value : bars.value.at(-1)?.id));
function steer(e) {
  const all = [...e.currentTarget.children];
  const i = all.indexOf(document.activeElement);
  const to = { ArrowLeft: i - 1, ArrowRight: i + 1, Home: 0, End: all.length - 1 }[e.key];
  if (i < 0 || to == null) return;
  e.preventDefault();
  all[to]?.focus();
}

const groups = computed(() =>
  [
    { key: 'ahead', title: 'Sıradaki', rows: coming.value, max: 4, all: allAhead },
    { key: 'past', title: 'Geçmiş', rows: past.value, max: 8, all: allPast },
  ].filter((g) => g.key === 'ahead' || g.rows.length),
);
/** Basılan düğme kalkar; klavye ilk açılan satırdan sürer. */
async function showAll(g, e) {
  const list = e.currentTarget.previousElementSibling;
  g.all.value = true;
  await nextTick();
  list.children[g.max].querySelector('a').focus();
}
const soonWord = (s) => {
  const d = relDay(s.startAt, now.value);
  return phase(s, now.value) === 'soon' && ['Bugün', 'Yarın'].includes(d) ? { text: d, tone: 'blue' } : null;
};
const canMove = (s) => canManage(course.value) && s.status === 'planned' && openAt(s) > now.value;

// ---------- öğrenciler ----------
const KIND = { alttan: 'Alttan', erasmus: 'Erasmus', diger: 'Diğer' };
const REG = {
  active: { label: 'Aktif', does: 'Yoklama listesindedir; gelmediği ders devamsızlık sayılır.' },
  dropped: { label: 'Bıraktı', does: 'Başlamamış oturumların listesinden çıkar. Eski yoklamaları durur.' },
  frozen: { label: 'Dondurdu', does: 'Dönünceye kadar yeni oturumların listesinde olmaz. Eski yoklamaları durur.' },
};
const people = computed(() =>
  (roster.value ?? [])
    .map((r) => ({ id: r.id, name: r.name || noName, given: r.name ?? '', no: String(r.no ?? (r.id.startsWith('n-') ? r.id.slice(2) : '')), status: REG[r.status] ? r.status : 'active', kind: KIND[r.kind], source: r.source === 'obs' ? 'OBS’den geldi' : 'elle eklendi' }))
    .sort((a, b) => (a.status !== 'active') - (b.status !== 'active') || a.name.localeCompare(b.name, 'tr')),
);
const count = (s) => people.value.filter((r) => r.status === s).length;
const filters = computed(() => [{ v: 'all', label: 'Tümü', n: people.value.length }, ...Object.entries(REG).map(([v, r]) => ({ v, label: r.label, n: count(v) }))].filter((f) => f.n));
const picked = computed(() => people.value.filter((r) => (kind.value === 'all' || r.status === kind.value) && matches(find.value, [r.name, r.no])));
// Süzgeçteki son öğrencinin durumu değişince süzgeç boşa düşer.
watch(filters, (f) => f.some((x) => x.v === kind.value) || (kind.value = 'all'));

const sel = ref(null);
const person = computed(() => people.value.find((r) => r.id === sel.value) ?? null);
const busy = ref('');
const statusError = ref('');
/** Yazar ve söyler. Sunucuya ulaşılamıyorsa yazım sırada bekler, bağlantı gelince kendiliğinden gider. */
async function write(cid, { id: sid, name }, status, old) {
  const text = `${name}: ${REG[status].label}`;
  const bad = (e) => toast(`${name}: ${errorText(e, 'Kaydedilemedi')}`, { tone: 'bad' });
  const sent = await reached(setEnrollmentStatus(cid, sid, status), bad);
  toast(sent ? text : `${text}. İnternet gelince kaydedilecek, bu sayfayı kapatma.`, {
    tone: sent ? 'ok' : 'info',
    action: old && { label: 'Geri al', run: () => write(cid, { id: sid, name }, old).catch(bad) },
  });
}
async function setStatus(status) {
  const r = person.value;
  if (busy.value) return;
  if (status === r.status) return (sel.value = null);
  if (offlineSince.value) return (statusError.value = 'İnternet yok. Bağlantı gelince tekrar dene.');
  busy.value = status;
  statusError.value = '';
  try {
    await write(course.value.id, r, status, r.status);
    sel.value = null;
  } catch (e) {
    statusError.value = errorText(e, 'Kaydedilemedi');
  } finally {
    busy.value = '';
  }
}
function edit(r) {
  statusError.value = '';
  sel.value = r.id;
}
const toList = computed(() => ({ path: '/dersler/liste', query: { ders: id.value } }));
const meta = computed(() => (course.value ? dots(course.value.code, roomOf(course.value), schedule(course.value)) : ''));
</script>

<template>
  <PageHead v-if="single" :title="course?.name ?? 'Ders'" :tab="course?.code" :back="{ to: '/dersler', label: 'Dersler' }">
    <template #sub>{{ meta }}<template v-if="teachers"><br />{{ teachers }}</template></template>
    <RouterLink v-if="canManage(course)" class="btn ghost sm" :to="`/dersler/${course.id}/duzenle`"><Icon name="pen" small />Dersi düzenle</RouterLink>
  </PageHead>
  <PageHead v-else title="Dersler" :sub="ready && inTerm.length ? `${inTerm.length} ders` : ''" :tab="route.params.id && course ? course.code : ''">
    <RouterLink v-if="canList" class="btn ghost sm" to="/dersler/liste"><Icon name="users" small />Toplu liste ekle</RouterLink>
    <RouterLink v-if="canCreate" class="btn blue sm" to="/dersler/yeni"><Icon name="plus" small />Ders ekle</RouterLink>
  </PageHead>

  <StateCard v-if="error && !courses" title="Derslerin yüklenemedi" :text="error" error :retry="load" />
  <div v-else-if="!ready" class="crs">
    <Skel v-if="!single" :rows="4" />
    <div v-if="single || !narrow" class="form"><Skel :h="250" /><Skel :rows="4" /></div>
  </div>
  <StateCard
    v-else-if="!courses.length"
    icon="book"
    title="Henüz dersin yok"
    :text="canCreate ? 'Öğretmeni olduğun ya da yönettiğin bölümde açılan dersler burada görünür.' : 'Danışman hesabı ders görmez. Öğretmensen kurum yöneticin hesabına öğretmen rolünü ekler.'"
  >
    <RouterLink v-if="canCreate" class="btn blue sm" to="/dersler/yeni"><Icon name="plus" small />Ders ekle</RouterLink>
  </StateCard>

  <div v-else class="crs">
    <!-- ders kartları -->
    <div v-if="!single" class="col">
      <div v-if="termIds.length > 1" class="inp term">
        <Icon name="cal" />
        <select v-model="term" aria-label="Dönem">
          <option v-for="t in termIds" :key="t" :value="t">{{ termDoc(t)?.name ?? t }}</option>
        </select>
      </div>
      <SearchBox v-if="inTerm.length >= 5" v-model="q" placeholder="Ders adı ya da kodu" />
      <ul v-if="shown.length" class="cards">
        <li v-for="c in shown" :key="c.id">
          <RouterLink :to="`/dersler/${c.id}`" :replace="!narrow" class="ccard" :class="{ on: c.id === id }" :aria-current="c.id === id ? 'true' : undefined">
            <span class="code" :class="{ on: isLive(next.get(c.id)), long: String(c.code).length > 5 }">{{ c.code }}</span>
            <span class="grow">
              <b>{{ c.name }}</b>
              <small class="num">{{ dots(roomOf(c), students(c)) }}</small>
              <small v-if="c.schedule?.length" class="num">{{ schedule(c) }}</small>
              <template v-for="e in [next.get(c.id)]" :key="c.id">
                <em v-if="e" class="num" :class="{ on: isLive(e) }">{{ isLive(e) ? 'Şimdi' : 'Sıradaki' }} <b>{{ isLive(e) ? range(e) : `${relDay(e.startAt, now)} ${time(e.startAt)}` }}</b>{{ e.kind === 'makeup' ? ' · telafi' : '' }}</em>
              </template>
            </span>
            <Icon v-if="narrow" name="chev" small />
          </RouterLink>
        </li>
      </ul>
      <StateCard v-else icon="search" :title="`“${q.trim()}” bulunamadı`" text="Adı ya da kodu uyan ders yok."><button type="button" class="btn ghost sm" @click="((q = ''), toSearch($event, '.col'))">Aramayı temizle</button></StateCard>
    </div>

    <!-- açık ders -->
    <StateCard v-if="route.params.id && !course" icon="book" title="Ders bulunamadı" text="Ders kaldırılmış olabilir ya da bu dersi görme yetkin yok.">
      <RouterLink class="btn ghost sm" to="/dersler">Derslere dön</RouterLink>
    </StateCard>
    <div v-else-if="course" :key="course.id" class="det">
      <Skel v-if="!sessions && !fails.sessions" :h="narrow ? 220 : 290" />
      <section v-else-if="!narrow || average" class="dcard hero">
        <div v-if="!narrow" class="top">
          <div class="grow">
            <h2>{{ course.name }}</h2>
            <p class="meta num">{{ meta }}</p>
            <p v-if="teachers" class="meta">{{ teachers }}</p>
          </div>
          <RouterLink v-if="canManage(course)" class="btn ghost sm" :to="`/dersler/${course.id}/duzenle`"><Icon name="pen" small />Dersi düzenle</RouterLink>
        </div>
        <div v-if="average" class="stat">
          <div class="avg">
            <p><b class="num">{{ pct(average.rate) }}</b><span>ortalama devam</span></p>
            <p class="meta num">{{ average.held }} oturumun yoklaması{{ average.excused ? ', mazeretliler hariç' : '' }}<template v-if="left"><br />{{ left }} oturum kaldı</template></p>
          </div>
          <div class="chart" :style="{ maxWidth: `${Math.max(bars.length * 30, 230)}px` }">
            <p class="read num" aria-hidden="true">
              <template v-if="hot"><b v-if="hot.value">{{ hot.value }}</b> {{ hot.day }}, {{ hot.text }}</template>
              <template v-else>Her sütun bir oturum</template>
            </p>
            <p class="sr">{{ summary }}</p>
            <div class="bars" :class="{ many: bars.length > 20 }" role="group" aria-label="Oturumların devam oranı" @mouseleave="hot = null" @keydown="steer">
              <RouterLink
                v-for="b in bars"
                :key="b.id"
                :to="`/oturum/${b.id}`"
                :class="b.mark"
                :aria-label="`${b.day}, ${b.value ? `${b.value}, ` : ''}${b.text}`"
                :tabindex="b.id === barOn ? 0 : -1"
                @mouseenter="hot = b"
                @focus="((hot = b), (cur = b.id))"
                @blur="hot = null"
              ><i :style="b.rate != null ? { height: `${Math.max(b.rate * 100, 3)}%` } : null" /></RouterLink>
            </div>
            <p class="ends num" aria-hidden="true"><span>{{ bars[0].day.replace(/ \S+$/, '') }}</span><span v-if="bars.length > 1">{{ bars.at(-1).day.replace(/ \S+$/, '') }}</span></p>
            <p v-if="marks.none || marks.off" class="keys num" aria-hidden="true">
              <span v-if="marks.none"><i class="none" />Yoklama alınmadı {{ marks.none }}</span>
              <span v-if="marks.off"><i class="off" />İptal {{ marks.off }}</span>
            </p>
          </div>
        </div>
        <p v-else-if="sessions && roster?.length" class="txt">İlk dersin yoklaması alınınca devam oranı burada görünür.</p>
      </section>

      <RouterLink v-for="s in live" :key="s.id" class="live" :to="`/oturum/${s.id}`">
        <span class="grow">
          <small class="num">Şimdi {{ dots(range(s), roomOf(s), s.kind === 'makeup' && 'telafi') }}</small>
          <b>Yoklama listesi</b>
          <small v-if="!taken(s)">Cihaza yüklenmedi, öğrenciler henüz yoklama veremez.</small>
        </span>
        <span class="go"><Icon name="arrow" /></span>
      </RouterLink>

      <div v-if="roster && !roster.length && canManage(course)" class="box warn empty">
        <Icon name="alert" />
        <div class="grow">Öğrenci listesi boş<p>Liste eklenene kadar gelen herkes “Listede yok” görünür.</p></div>
        <RouterLink class="btn dark sm" :to="toList"><Icon name="plus" small />Liste ekle</RouterLink>
      </div>

      <Seg v-model="tab" class="tabs" label="Görünüm" :wide="narrow" :items="[{ v: 'sessions', label: 'Oturumlar' }, { v: 'people', label: 'Öğrenciler', n: roster ? count('active') : null }]" />

      <!-- oturumlar -->
      <template v-if="tab === 'sessions'">
        <StateCard v-if="fails.sessions" title="Oturumlar yüklenemedi" :text="fails.sessions" error :retry="() => open(course.id)" />
        <Skel v-else-if="!sessions" :rows="4" />
        <StateCard v-else-if="!sessions.length" icon="cal" title="Henüz oturum yok" text="Oturumlar dersin haftalık saatinden kendiliğinden oluşur.">
          <RouterLink v-if="canManage(course)" class="btn ghost sm" :to="`/dersler/${course.id}/duzenle`">Haftalık saate bak</RouterLink>
        </StateCard>
        <section v-for="g in groups" v-else :key="g.key" class="card">
          <div class="gh">
            <h2 class="h">{{ g.title }}</h2>
            <RouterLink v-if="g.key === 'ahead' && canManage(course)" class="lbtn" :to="{ path: '/etkinlikler/yeni', query: { ders: course.id } }"><Icon name="plus" small />Telafi ekle</RouterLink>
          </div>
          <p v-if="!g.rows.length" class="note">Planlı oturum kalmadı.</p>
          <ul v-else class="rows ses">
            <li v-for="s in g.all.value ? g.rows : g.rows.slice(0, g.max)" :key="s.id" :class="{ x: s.status === 'cancelled', mv: canMove(s) }">
              <RouterLink :to="`/oturum/${s.id}`">
                <b class="num">{{ dayMonth(s.startAt) }}</b>
                <small class="num">{{ dots(`${dayAbbr(s.startAt)} ${range(s)}`, roomOf(s), s.kind === 'makeup' && 'telafi', cancelText(s)) }}</small>
                <template v-for="t in [tally(s)]" :key="s.id">
                  <span v-if="t" class="came">
                    <span class="num" :aria-label="`${t.total} öğrenciden ${t.came} geldi`"><b>{{ t.came }}</b> / {{ t.total }}</span>
                    <span class="meter" aria-hidden="true"><i :style="{ width: `${t.total ? (t.came / t.total) * 100 : 0}%` }" /></span>
                  </span>
                  <Chip v-else-if="g.key === 'past' || s.status === 'cancelled'" :w="{ text: why(s), tone: '' }" />
                  <Chip v-else :w="soonWord(s)" />
                </template>
                <Icon v-if="!canMove(s)" name="chev" small />
              </RouterLink>
              <RouterLink v-if="canMove(s)" class="ib" :to="`/oturum/${s.id}/duzenle`" :aria-label="`${dayMonth(s.startAt)} oturumunu düzenle`"><Icon name="pen" small /></RouterLink>
            </li>
          </ul>
          <button v-if="g.rows.length > g.max && !g.all.value" type="button" class="btn soft sm wide more" @click="showAll(g, $event)">Tümünü göster <span class="num">({{ g.rows.length }})</span></button>
        </section>
        <button v-if="out && sessions" type="button" class="lbtn outs" @click="withOut = !withOut">Programdan çıkan <span class="num">{{ out }}</span> oturumu {{ withOut ? 'gizle' : 'göster' }}</button>
      </template>

      <!-- öğrenciler -->
      <template v-else>
        <StateCard v-if="fails.roster" title="Öğrenciler yüklenemedi" :text="fails.roster" error :retry="() => open(course.id)" />
        <Skel v-else-if="!roster" :rows="6" />
        <StateCard v-else-if="!roster.length" icon="users" title="Listede öğrenci yok" text="Numara ve adları yapıştırarak ya da CSV yükleyerek listeyi oluşturursun." />
        <section v-else class="card">
          <div class="tools">
            <SearchBox v-if="people.length > 8" v-model="find" class="grow" />
            <h2 v-else class="h grow">Öğrenciler</h2>
            <RouterLink v-if="canManage(course)" class="btn soft sm" :to="toList"><Icon name="plus" small />Liste ekle</RouterLink>
          </div>
          <div v-if="filters.length > 2" class="fils" role="group" aria-label="Kayıt durumu">
            <button v-for="f in filters" :key="f.v" type="button" class="fil" :aria-pressed="kind === f.v" @click="kind = f.v">{{ f.label }}<small class="num">{{ f.n }}</small></button>
          </div>
          <ul v-if="picked.length" class="rows duo">
            <li v-for="r in picked" :key="r.id">
              <Avatar :name="r.given" />
              <div class="grow"><b>{{ r.name }} <i v-if="r.kind" class="tag">{{ r.kind }}</i></b><small class="num">{{ maskNo(r.no) }}</small></div>
              <span v-if="r.status !== 'active'" class="chip">{{ REG[r.status].label }}</span>
              <button v-if="canManage(course)" type="button" class="ib" :aria-label="`${r.name}, kayıt durumunu değiştir`" @click="edit(r)"><Icon name="dots" /></button>
            </li>
          </ul>
          <StateCard v-else bare icon="search" :title="`“${find.trim()}” bulunamadı`" text="Adı ya da numarası uyan öğrenci yok."><button type="button" class="btn ghost sm" @click="((find = ''), (kind = 'all'), toSearch($event, '.tools'))">Aramayı temizle</button></StateCard>
        </section>
      </template>
    </div>
  </div>

  <Modal v-if="person" :title="person.name" :busy="!!busy" @close="sel = null">
    <template #before><Avatar :name="person.given" :size="44" /></template>
    <p class="muted num who">{{ dots(maskNo(person.no), person.kind, person.source) }}</p>
    <div class="regs" role="group" aria-label="Kayıt durumu">
      <button v-for="(r, k) in REG" :key="k" type="button" class="reg" :aria-pressed="person.status === k" :aria-busy="busy === k" @click="setStatus(k)">
        <span class="grow"><b>{{ busy === k ? 'Kaydediliyor' : r.label }}</b><small>{{ r.does }}</small></span>
        <Icon v-if="person.status === k" name="check" />
      </button>
    </div>
    <p v-if="statusError" class="box bad" role="alert"><Icon name="alert" />{{ statusError }}</p>
  </Modal>
</template>

<style scoped>
.crs{display:grid;grid-template-columns:minmax(0,340px) minmax(0,1fr);gap:18px;align-items:start}
.det{display:flex;flex-direction:column;gap:16px;min-width:0}

/* ders kartları */
.col{position:sticky;top:20px;display:flex;flex-direction:column;gap:12px;max-height:calc(100vh - 40px)}
.term{background:#fff;box-shadow:var(--shadow)}
/* kaydırma kutusu kartların gölgesini kesmesin */
.cards{display:flex;flex-direction:column;gap:10px;min-height:0;overflow-y:auto;scrollbar-width:none;margin:-8px -16px -30px;padding:8px 16px 30px}
.ccard{display:flex;align-items:flex-start;gap:14px;padding:14px;border-radius:24px;background:#fff;box-shadow:var(--shadow);color:inherit;text-decoration:none;transition:box-shadow .2s}
.ccard:hover{box-shadow:var(--shadow),inset 0 0 0 1.5px var(--line-2)}
.ccard.on{box-shadow:var(--shadow),inset 0 0 0 2.5px var(--brand)}
.ccard b,.ccard small,.ccard em{display:block}
.ccard b{font-size:15.5px;font-weight:800;letter-spacing:-.01em;line-height:1.25;overflow-wrap:anywhere}
.ccard small{margin-top:2px;font-size:13px;font-weight:600;line-height:1.4;color:var(--muted)}
.ccard em{margin-top:6px;font-size:13px;font-style:normal;font-weight:600;color:var(--muted)}
.ccard em b{display:inline;font-size:inherit;color:var(--ink)}
.ccard em.on,.ccard em.on b{color:var(--brand-d)}
.ccard > .i{align-self:center;color:var(--ctl)}
.code{display:grid;place-items:center;width:58px;height:58px;padding:0 4px;flex:none;overflow-wrap:anywhere;text-align:center;line-height:1.15;border-radius:18px;background:var(--brand-s);color:var(--brand-d);font-size:13px;font-weight:800;letter-spacing:-.02em}
.code.long{font-size:12px}
.code.on{background:var(--brand);color:#fff}

/* koyu kart: ad, ortalama, grafik */
.hero{display:flex;flex-direction:column;gap:22px}
.hero h2{font-size:26px;overflow-wrap:anywhere}
.top{display:flex;align-items:flex-start;gap:16px}
.top .meta{margin-top:5px}
.top .meta + .meta{margin-top:1px}
.stat{display:flex;align-items:flex-end;gap:24px 40px}
.avg{flex:none}
.avg b{display:block;font-size:76px;font-weight:800;letter-spacing:-.055em;line-height:.95}
.avg span{display:block;margin-top:6px;font-size:17px;font-weight:700}
.avg .meta{margin-top:4px;font-size:13px}
.chart{flex:1;min-width:0;margin-left:auto}
.read{min-height:22px;margin-bottom:10px;font-size:13.5px;font-weight:600;color:var(--dark-muted)}
.read b{font-size:15px;font-weight:800;color:#fff}
.bars{display:flex;height:112px}
.bars a{flex:1 1 0;max-width:30px;display:flex;align-items:flex-end;padding:0 3px;border-radius:6px;-webkit-tap-highlight-color:transparent}
.bars.many a{padding:0 1px}
.bars a::before{content:"";flex:1;height:100%;border-radius:4px;background:var(--dark-line);transition:background .15s}
.bars i{flex:1;margin-left:-100%;border-radius:4px;transition:height .8s var(--ease),background .15s}
.bars .held i{background:var(--ok)}
.bars .held:is(:hover,:focus-visible) i{background:var(--dark-ok)}
.bars a:is(:hover,:focus-visible)::before{background:#3B4965}
.bars .none::before{background:none;box-shadow:inset 0 0 0 1.5px var(--dark-none)}
.bars .off::before{height:4px;background:var(--dark-none)}
.ends{display:flex;justify-content:space-between;margin-top:8px;font-size:12.5px;font-weight:600;color:var(--dark-muted)}
.keys{display:flex;flex-wrap:wrap;gap:4px 16px;margin-top:8px;font-size:12.5px;font-weight:600;color:var(--dark-text)}
.keys span{display:inline-flex;align-items:center;gap:7px}
.keys i{width:9px;height:13px;border-radius:3px}
.keys .none{box-shadow:inset 0 0 0 1.5px var(--dark-none)}
.keys .off{height:4px;align-self:flex-end;margin-bottom:4px;background:var(--dark-none)}

/* süren ders */
.live{display:flex;align-items:center;gap:14px;padding:18px 18px 18px 24px;border-radius:28px;background:var(--hero);color:#fff;text-decoration:none;box-shadow:var(--lift);transition:transform .2s var(--ease)}
.live:active{transform:scale(.99)}
.live b,.live small{display:block}
.live b{font-size:20px;font-weight:800;letter-spacing:-.02em}
.live small{font-size:14px;font-weight:600}
.go{display:grid;place-items:center;width:48px;height:48px;flex:none;border-radius:50%;background:#fff;color:var(--brand-d)}
.go .i{stroke-width:2.4}

.tabs{align-self:flex-start}
.tabs.wide{align-self:stretch}
.empty{align-items:center;flex-wrap:wrap}
.gh,.tools{display:flex;align-items:center;justify-content:space-between;gap:10px}
.gh{min-height:34px}
.gh .lbtn{margin:0 -8px 0 0}

/* oturum satırları */
.ses{margin-top:6px}
.ses > li{gap:4px;min-height:54px;padding:0}
.ses a:first-child{flex:1;min-width:0;display:grid;grid-template-columns:104px minmax(0,1fr) auto 16px;align-items:center;gap:4px 14px;min-height:54px;margin:0 -10px;padding:8px 10px;border-radius:14px;color:inherit;text-decoration:none;transition:background .15s}
.ses .mv a:first-child{grid-template-columns:104px minmax(0,1fr) auto}
.ses a:first-child:hover{background:var(--soft)}
.ses a > .i{grid-column:4;color:var(--ctl)}
.ses a > .chip{grid-column:3}
.ses .x b{color:var(--muted);text-decoration:line-through}
.came{display:grid;gap:5px;width:88px;font-size:14px;font-weight:700;color:var(--muted);text-align:right}
.came b{display:inline;font-size:18px;font-weight:800;letter-spacing:-.02em;color:var(--ink)}
.came .meter{height:5px}
.more{margin-top:10px}
.outs{align-self:center;gap:.3em}

/* öğrenciler */
.card .fils{margin-top:12px}
.rows .tag{margin-left:4px;font-style:normal}
.tools ~ .rows{margin-top:6px}
.who{margin-top:-8px;font-size:14px;font-weight:600}
.regs{display:flex;flex-direction:column;gap:8px}
.reg{display:flex;align-items:center;gap:12px;padding:13px 16px;border-radius:18px;background:var(--soft);transition:background .15s,box-shadow .15s}
.reg:hover{background:var(--line)}
.reg[aria-pressed=true]{background:var(--brand-s);box-shadow:inset 0 0 0 2px var(--brand)}
.reg[aria-pressed=true] .i{color:var(--brand-d);stroke-width:2.6}
.reg b,.reg small{display:block}
.reg b{font-weight:800}
.reg small{margin-top:1px;font-size:13px;font-weight:600;color:var(--muted)}

@media (min-width:1181px){
  .duo{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));column-gap:36px}
  .duo > li:nth-child(2){border-top:0}
}
@media (max-width:1180px){
  .crs{grid-template-columns:minmax(0,290px) minmax(0,1fr)}
  .stat{flex-direction:column;align-items:stretch;gap:18px}
  .avg p:first-child{display:flex;align-items:baseline;gap:12px}
  .avg b{font-size:60px}
  .chart{width:100%;margin:0}
}
@media (max-width:900px){
  .crs{grid-template-columns:minmax(0,1fr)}
  .col{position:static;max-height:none}
  .cards{overflow:visible;margin:0;padding:0}
}
@media (max-width:760px){
  .hero{padding:22px 20px 20px}
  .ses a:first-child{grid-template-columns:minmax(0,1fr) auto 16px;row-gap:0;padding:10px}
  .ses .mv a:first-child{grid-template-columns:minmax(0,1fr) auto}
  .ses a > b{grid-row:1}
  .ses a > small{grid-row:2;grid-column:1}
  .ses a > :is(.came,.chip){grid-column:2;grid-row:1/3}
  .ses a > .i{grid-column:3;grid-row:1/3}
}
</style>
