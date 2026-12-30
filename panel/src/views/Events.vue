<script setup>
// Etkinlikler (PROJE.md §3.5): haftalık takvim ya da gün gün liste; telefonda gün şeridi ve seçili günün oturumları.
// Oturumlar dersin haftalık programından kendiliğinden oluşur; elle yapılanlar telafi ya da ek oturumdur (Yeni etkinlik).
// Hafta, görünüm ve gün adreste durur (?hafta=2026-12-28&gorunum=liste&gun=2026-12-30): geri dönünce aynı yer açılır.
import { computed, nextTick, onUnmounted, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import Chip from '../components/Chip.vue';
import Icon from '../components/Icon.vue';
import PageHead from '../components/PageHead.vue';
import Seg from '../components/Seg.vue';
import Skel from '../components/Skel.vue';
import StateCard from '../components/StateCard.vue';
import { cancelText, phase, phaseWord, taken } from '../attendance.js';
import { watchCourses, watchEventsBetween, watchTerms } from '../data.js';
import { dayAbbr, dayLabel, errorText, holidayNames, isoDay, lessonCode, lessonName, ms, range, roomOf, shortDate, time, todayBounds } from '../format.js';
import { session } from '../session.js';
import { now, toHead } from '../ui.js';

const route = useRoute();
const router = useRouter();
const HOUR = 3600_000;
const DAY = 24 * HOUR;

// ---------- adres: hafta, görünüm, gün ----------
const q = ref(route.query);
watch(() => route.query, (v) => route.name === 'events' && (q.value = v));
const go = (patch) => router.replace({ query: { ...q.value, ...patch } });

/** Haftanın pazartesisi, 00:00 (İstanbul, UTC+3). */
const monday = (t) => {
  const [start] = todayBounds(t);
  return start - ((new Date(start + 3 * HOUR).getUTCDay() + 6) % 7) * DAY;
};
const thisWeek = computed(() => monday(now.value));
const week = computed(() => {
  const t = /^\d{4}-\d\d-\d\d$/.test(q.value.hafta ?? '') ? Date.parse(`${q.value.hafta}T00:00:00+03:00`) : NaN;
  return Number.isNaN(t) ? thisWeek.value : monday(t);
});
const toWeek = (w) => go({ hafta: w === thisWeek.value ? undefined : isoDay(w), gun: undefined });
const mode = computed({ get: () => (q.value.gorunum === 'liste' ? 'liste' : 'hafta'), set: (v) => go({ gorunum: v === 'liste' ? v : undefined, gun: undefined }) });

const media = [matchMedia('(max-width: 760px)'), matchMedia('(min-width: 1181px)')];
const narrow = ref(false);
const lanes = ref(3);
const onMedia = () => {
  narrow.value = media[0].matches;
  // Bir günde yan yana en çok bu kadar şerit, fazlası "+N"; dar pencerede üçüncüsü okunmaz.
  lanes.value = media[1].matches ? 3 : 2;
};
onMedia();
media.forEach((m) => m.addEventListener('change', onMedia));

// Sol ve sağ ok haftayı değiştirir; yazı alanında, seçimde ve açık pencerede değil.
function onKey(e) {
  if (!['ArrowLeft', 'ArrowRight'].includes(e.key) || e.altKey || e.ctrlKey || e.metaKey || e.shiftKey || e.defaultPrevented) return;
  if (e.target.closest?.('input, select, textarea, dialog') || document.querySelector('dialog[open]')) return;
  e.preventDefault();
  // Hafta değişince odaktaki ders (ya da "Bugün") ekrandan kalkar; odak aynı işi yapan düğmeye geçer.
  if (e.target.closest?.('.cal, .list, .strip, .phead .btn, .state')) document.querySelector(`.wk [aria-keyshortcuts=${e.key}]`).focus();
  toWeek(week.value + (e.key === 'ArrowLeft' ? -7 : 7) * DAY);
}
addEventListener('keydown', onKey);

// ---------- veri ----------
const events = ref(null); // null: henüz gelmedi
const error = ref('');
const tries = ref(0);
let off = null;
let jump = !window.history.state?.scroll; // geri adımda yeri yönlendirici verir
watch(
  [week, tries],
  ([w]) => {
    off?.();
    events.value = null;
    error.value = '';
    off = watchEventsBetween(w, w + 7 * DAY, (v) => ((events.value = v), (error.value = '')), (e) => (error.value = errorText(e, 'Oturumlar yüklenemedi')));
  },
  { immediate: true },
);
const courses = ref(null);
const terms = ref(null);
const offs = [watchCourses((v) => (courses.value = v), () => {}), watchTerms((v) => (terms.value = v))];
onUnmounted(() => {
  off?.();
  offs.forEach((f) => f());
  removeEventListener('keydown', onKey);
  media.forEach((m) => m.removeEventListener('change', onMedia));
});
async function toDay() {
  await nextTick();
  if (jump && mode.value === 'liste' && q.value.gun) document.getElementById(`g-${q.value.gun}`)?.scrollIntoView();
  jump = false;
}
watch(events, (v) => v && toDay());
/** "+N": o günün listesi. push: geri adım takvime döner. */
async function openDay(iso) {
  await router.push({ query: { ...q.value, gorunum: 'liste', gun: iso } });
  jump = true;
  toDay();
}

// ---------- oturumun yüzü ----------
/** Hâli (renk), sözü (dar kutuda short) ve bittiyse sayısı. Payda listeden değil sayımdan: ders sırasında eklenen öğrenci de içindedir. */
function face(e) {
  const p = phase(e, now.value);
  const w = phaseWord(e, now.value);
  if (p === 'cancelled') return { cls: 'cancel', w, text: ['İptal', cancelText(e)].filter(Boolean).join(' · '), short: 'İptal' };
  if (p === 'soon') return { cls: 'soon', w, text: w.text };
  if (p === 'live') return { cls: taken(e) ? 'live' : 'idle', w, text: w.text, short: w.text.replace('lenmedi', 'len\u00admedi') };
  // Biten ders en çok 10 dakika içinde kapanır; o âna kadar elle kayıt var mı bilinmez.
  if (w.tone !== 'ok' && e.status !== 'closed') return { cls: 'none', w: { text: 'Bitti', tone: '' }, text: 'Bitti' };
  if (w.tone !== 'ok') return { cls: 'none', w: { text: 'Yoklama alınmadı', tone: '' }, text: 'Yoklama alınmadı', short: 'Alınmadı' };
  const c = e.counts;
  const came = c ? c.present + c.late : 0;
  const total = c ? came + c.absent + c.excused : 0;
  return total ? { cls: 'done', came, total, text: `${came} / ${total}`, short: `${came}/${total}` } : { cls: 'done', w, text: w.text };
}
const says = (e) => [lessonName(e), lessonCode(e), dayLabel(e.startAt), range(e), roomOf(e), e.kind === 'makeup' && 'telafi', face(e).text.replace(' / ', ' geldi, toplam ')].filter(Boolean).join(', ');

// ---------- günler ----------
const holidays = computed(() => holidayNames(terms.value));
const today = computed(() => isoDay(now.value));
const days = computed(() =>
  Array.from({ length: 7 }, (_, i) => {
    const at = week.value + i * DAY;
    const iso = isoDay(at);
    const items = (events.value ?? []).filter((e) => ms(e.startAt) >= at && ms(e.startAt) < at + DAY);
    return { at, iso, items, num: Number(iso.slice(8)), holiday: holidays.value.get(iso) ?? '', today: iso === today.value };
  }),
);
const picked = computed(() => days.value.find((d) => d.iso === q.value.gun) ?? days.value.find((d) => d.today) ?? days.value.find((d) => d.items.length) ?? days.value[0]);
/** Gün kartları: telefonda seçili gün, listede oturumu ya da tatili olan bütün günler. */
const cards = computed(() => (mode.value === 'hafta' ? [picked.value] : days.value.filter((d) => d.items.length || d.holiday)));

// ---------- takvim ----------
/** Saat aralığı haftanın oturumlarına göre, en az 6 saat. */
const span = computed(() => {
  let lo = 24;
  let hi = 0;
  for (const d of days.value)
    for (const e of d.items) {
      lo = Math.min(lo, Math.floor((ms(e.startAt) - d.at) / HOUR));
      hi = Math.max(hi, Math.min(24, Math.ceil((ms(e.endAt) - d.at) / HOUR)));
    }
  if (lo > hi) return [9, 17];
  hi = Math.max(hi, Math.min(24, lo + 6));
  return [Math.min(lo, hi - 6), hi];
});
const hours = computed(() => Array.from({ length: span.value[1] - span.value[0] }, (_, i) => span.value[0] + i));

/** Kesişen kutuları öbekler: her öbek kendi içinde şeritlere bölünür. */
function clusters(list) {
  const out = [];
  let end = 0;
  for (const b of list) {
    if (b.from >= end) out.push([]);
    out.at(-1).push(b);
    end = Math.max(end, b.to);
  }
  return out;
}
/** Günün kutuları: { e, from, to, lane, n } ve sığmayanların yerinde { more, from, to, lane, n } (saat cinsinden). */
function layout(d) {
  const boxes = d.items
    .map((e) => ({ e, from: (ms(e.startAt) - d.at) / HOUR, to: Math.min(24, (ms(e.endAt) - d.at) / HOUR) }))
    .sort((a, b) => a.from - b.from || (a.e.status === 'cancelled') - (b.e.status === 'cancelled') || b.to - a.to);
  const out = [];
  for (const group of clusters(boxes)) {
    const free = []; // şeridin boşaldığı saat
    for (const b of group) {
      const i = free.findIndex((t) => t <= b.from);
      b.lane = i < 0 ? free.length : i;
      free[b.lane] = b.to;
    }
    const n = Math.min(free.length, lanes.value);
    const last = lanes.value - 1;
    const over = free.length > lanes.value ? group.filter((b) => b.lane >= last) : [];
    out.push(...group.filter((b) => !over.includes(b)).map((b) => ({ ...b, n })));
    for (const g of clusters(over)) out.push(g.length === 1 ? { ...g[0], lane: last, n } : { more: g.length, from: g[0].from, to: Math.max(...g.map((b) => b.to)), lane: last, n });
  }
  return out;
}
const grid = computed(() => days.value.map((d) => ({ ...d, boxes: layout(d) })));
/** Yoğun gün genişler, boş hafta sonu daralır. */
const columns = computed(() => {
  const w = grid.value.map((d, i) => (d.boxes.length ? [1, 1.75, 2.4][Math.max(...d.boxes.map((b) => b.n)) - 1] : i > 4 ? 0.45 : 1));
  return `48px ${w.map((x) => `minmax(60px, ${x}fr)`).join(' ')}`;
});
const place = (b) => ({ top: `calc(var(--h) * ${b.from - span.value[0]} + 2px)`, height: `calc(var(--h) * ${b.to - b.from} - 4px)`, left: `calc(${(b.lane / b.n) * 100}% + 3px)`, width: `calc(${100 / b.n}% - 6px)` });
/** "Şimdi" çizgisinin saati; bu hafta değilse ya da aralığın dışındaysa null. */
const nowAt = computed(() => {
  const h = (now.value - todayBounds(now.value)[0]) / HOUR;
  return week.value === thisWeek.value && h > span.value[0] && h < span.value[1] ? h - span.value[0] : null;
});

// ---------- sözler ----------
const label = computed(() => {
  const [a, b] = [shortDate(isoDay(week.value)), shortDate(isoDay(week.value + 6 * DAY))];
  const year = isoDay(week.value + 6 * DAY).slice(0, 4);
  return a.split(' ')[1] === b.split(' ')[1] ? `${a.split(' ')[0]}–${b} ${year}` : `${a} – ${b} ${year}`;
});
const sub = computed(() => {
  if (!events.value) return '\u00a0';
  const here = week.value === thisWeek.value;
  if (!events.value.length) return here ? 'Bu hafta oturum yok' : 'Oturum yok';
  const n = (cls) => events.value.filter((e) => face(e).cls === cls).length;
  const parts = [`${events.value.length} oturum`];
  if (n('cancel')) parts.push(`${n('cancel')} iptal`);
  const missed = events.value.filter((e) => face(e).short === 'Alınmadı').length;
  if (missed) parts.push(`${missed} alınmamış yoklama`);
  return (here ? 'Bu hafta ' : '') + parts.join(', ');
});
// watchCourses yalnız yönetebildiği dersleri verir; dersler gelene kadar role bakılır.
const canAdd = computed(() => (courses.value ? courses.value.length > 0 : session.instAdmin || session.roles.some((r) => ['dept_admin', 'instructor'].includes(r))));
/** Oturumsuz hafta: neden boş ve nereye gidilir. */
const empty = computed(() => {
  if (!session.instAdmin && courses.value && !courses.value.length)
    return { icon: 'book', title: 'Henüz dersin yok', text: 'Yöneticin seni bir dersin öğretmeni yapınca haftalık oturumların burada görünür.' };
  const [a, b] = [isoDay(week.value), isoDay(week.value + 6 * DAY)];
  const off = days.value.filter((d) => d.holiday);
  if (off.length) return { icon: 'cal', title: 'Bu hafta oturum yok', text: `Tatil: ${off.map((d) => shortDate(d.iso) + (d.holiday === 'Tatil' ? '' : ` (${d.holiday})`)).join(', ')}.` };
  if (terms.value?.length && !terms.value.some((t) => t.startDate <= b && t.endDate >= a)) {
    const next = terms.value.find((t) => t.startDate > b);
    return { icon: 'cal', title: 'Dönem dışında bir hafta', text: next ? `Sıradaki dönem ${next.name}, başlangıcı ${shortDate(next.startDate)}.` : 'Bu hafta tanımlı bir döneme girmiyor.', next: next && monday(Date.parse(`${next.startDate}T00:00:00+03:00`)) };
  }
  return { icon: 'cal', title: 'Bu hafta oturum yok', text: 'Haftalık oturumlar dersin programından kendiliğinden oluşur.' };
});
</script>

<template>
  <PageHead title="Etkinlikler" :sub="sub">
    <button v-if="week !== thisWeek" type="button" class="btn ghost sm" @click="(toWeek(thisWeek), toHead())">Bugün</button>
    <div class="wk" role="group" aria-label="Hafta">
      <button type="button" class="ib" aria-label="Önceki hafta" aria-keyshortcuts="ArrowLeft" @click="toWeek(week - 7 * DAY)"><Icon name="back" /></button>
      <b class="num" aria-live="polite">{{ label }}</b>
      <button type="button" class="ib" aria-label="Sonraki hafta" aria-keyshortcuts="ArrowRight" @click="toWeek(week + 7 * DAY)"><Icon name="chev" /></button>
    </div>
    <Seg v-model="mode" label="Görünüm" :items="[{ v: 'hafta', label: narrow ? 'Gün' : 'Hafta' }, { v: 'liste', label: narrow ? 'Hafta' : 'Liste' }]" />
    <RouterLink v-if="canAdd" class="btn blue sm" to="/etkinlikler/yeni" aria-label="Yeni etkinlik"><Icon name="plus" small />{{ narrow ? 'Yeni' : 'Yeni etkinlik' }}</RouterLink>
  </PageHead>

  <div v-if="narrow && mode === 'hafta'" class="strip" role="group" aria-label="Gün">
    <button v-for="d in days" :key="d.iso" type="button" :class="{ now: d.today, off: d.holiday }" :aria-pressed="d === picked" :aria-label="[dayLabel(d.at), d.today && 'bugün', d.holiday, events && `${d.items.length} oturum`].filter(Boolean).join(', ')" @click="go({ gun: d.iso })">
      <small>{{ dayAbbr(d.at) }}</small><b class="num">{{ d.num }}</b><span><i v-for="n in Math.min(3, d.items.length)" :key="n" /></span>
    </button>
  </div>

  <StateCard v-if="error" error title="Oturumlar yüklenemedi" :text="error" :retry="() => tries++" />

  <!-- takvim -->
  <section v-else-if="!narrow && mode === 'hafta' && (!events || events.length)" class="card cal" aria-label="Haftalık takvim" :aria-busy="!events" :style="{ gridTemplateColumns: columns, '--n': hours.length }">
    <div class="hrs" aria-hidden="true">
      <span v-for="(h, i) in hours" v-show="nowAt == null || Math.abs(nowAt - i) > 0.3" :key="h" class="num" :style="{ top: `calc(var(--h) * ${i})` }">{{ String(h).padStart(2, '0') }}:00</span>
      <span v-if="nowAt != null" class="num is" :style="{ top: `calc(var(--h) * ${nowAt})` }">{{ time(now) }}</span>
    </div>
    <div v-for="(d, i) in grid" :key="d.iso" role="group" :class="['day', { today: d.today, off: d.holiday }]" :aria-label="[dayLabel(d.at), d.holiday].filter(Boolean).join(', ')">
      <h2>{{ dayAbbr(d.at) }}<b class="num">{{ d.num }}</b><small v-if="d.holiday" class="cut" :title="d.holiday">{{ d.holiday }}</small></h2>
      <div class="col">
        <template v-if="events">
          <template v-for="b in d.boxes" :key="b.e?.id ?? `${b.from}+`">
            <RouterLink v-if="b.e" :to="`/oturum/${b.e.id}`" :class="['ev', face(b.e).cls]" :style="place(b)" :aria-label="says(b.e)" :title="`${lessonName(b.e)}, ${range(b.e)}, ${roomOf(b.e)}`">
              <span class="in">
                <b><span class="full">{{ lessonName(b.e) }}</span><span class="code">{{ lessonCode(b.e) }}</span></b>
                <span class="m num">{{ roomOf(b.e) }}<span class="tm"> · {{ time(b.e.startAt) }}</span><span v-if="b.e.kind === 'makeup'" class="tm"> · telafi</span></span>
                <span class="st num"><i v-if="['live', 'idle'].includes(face(b.e).cls)" class="d" /><span class="full">{{ face(b.e).text }}</span><span class="code">{{ face(b.e).short ?? face(b.e).text }}</span></span>
                <span v-if="face(b.e).total" class="meter"><i :style="{ width: `${(face(b.e).came / face(b.e).total) * 100}%` }" /></span>
              </span>
            </RouterLink>
            <button v-else type="button" class="ev more" :style="place(b)" :aria-label="`${dayLabel(d.at)}, ${b.more} oturum daha, günün listesini aç`" @click="openDay(d.iso)"><b class="num">+{{ b.more }}</b></button>
          </template>
        </template>
        <span v-else-if="i < 5" class="skw"><i class="sk" :style="{ top: `calc(var(--h) * ${(i * 2) % 5})`, height: 'calc(var(--h) * 1.8)' }" /></span>
        <template v-if="nowAt != null">
          <i class="nowline" :style="{ top: `calc(var(--h) * ${nowAt})` }" />
          <i v-if="d.today" class="nowdot" :style="{ top: `calc(var(--h) * ${nowAt})` }" />
        </template>
      </div>
    </div>
  </section>

  <Skel v-else-if="!events" :rows="narrow ? 3 : 6" title />

  <StateCard v-else-if="!events.length" :icon="empty.icon" :title="empty.title" :text="empty.text">
    <button v-if="empty.next" type="button" class="btn blue sm" @click="(toWeek(empty.next), toHead())">O haftaya git</button>
  </StateCard>

  <!-- gün gün -->
  <template v-else>
    <section v-for="d in cards" :id="`g-${d.iso}`" :key="d.iso" :class="['card list', { bare: !d.items.length && mode === 'liste' }]" :aria-labelledby="`h-${d.iso}`">
      <div class="card-h">
        <h2 :id="`h-${d.iso}`">{{ dayLabel(d.at) }}</h2>
        <span class="tags"><span v-if="d.today" class="chip blue">Bugün</span><span v-if="d.holiday" class="chip">{{ d.holiday }}</span></span>
      </div>
      <p v-if="!d.items.length && mode === 'hafta'" class="muted nil">Bu gün oturum yok.</p>
      <ul v-if="d.items.length" class="rows">
        <li v-for="e in d.items" :key="e.id">
          <RouterLink :to="`/oturum/${e.id}`" :class="face(e).cls">
            <span class="t num"><b>{{ time(e.startAt) }}</b><small>{{ time(e.endAt) }}</small></span>
            <span class="grow">
              <b>{{ lessonName(e) }}</b>
              <small class="num">{{ [lessonCode(e), roomOf(e), e.kind === 'makeup' && 'telafi'].filter(Boolean).join(' · ') }}</small>
              <small v-if="face(e).cls === 'cancel' && cancelText(e)">{{ cancelText(e) }}</small>
            </span>
            <span v-if="face(e).total" class="res num"><span><b>{{ face(e).came }}</b> / {{ face(e).total }}</span><span class="meter"><i :style="{ width: `${(face(e).came / face(e).total) * 100}%` }" /></span></span>
            <Chip v-else :w="face(e).w" />
            <Icon name="chev" small />
          </RouterLink>
        </li>
      </ul>
    </section>
  </template>
</template>

<style scoped>
.wk{display:flex;align-items:center;gap:2px;padding:3px;border-radius:999px;background:#fff;box-shadow:var(--shadow)}
.wk b{min-width:186px;text-align:center;font-size:14.5px;font-weight:800;letter-spacing:-.01em;white-space:nowrap}

/* ---------- takvim ---------- */
.cal{--h:clamp(56px,calc((100vh - 262px) / var(--n)),96px);display:grid;padding:14px 16px 18px 10px}
.hrs{position:relative;margin-top:62px}
.hrs span{position:absolute;right:8px;transform:translateY(-50%);font-size:12px;font-weight:700;color:var(--muted)}
.hrs .is{right:2px;z-index:3;padding:1px 6px;border-radius:999px;background:var(--brand);color:#fff}
.day{display:flex;flex-direction:column;min-width:0}
.day h2{position:sticky;top:0;z-index:4;display:grid;grid-template-columns:auto minmax(0,1fr);align-items:center;align-content:center;gap:0 6px;height:62px;padding:0 8px;background:#fff;font-size:13px;font-weight:700;color:var(--muted)}
.day h2 b{justify-self:start;font-size:20px;font-weight:800;letter-spacing:-.03em;color:var(--ink)}
.day h2 small{grid-column:1/-1;font-size:11.5px;font-weight:700;color:var(--ink-2)}
.today h2{color:var(--brand-d)}
.today h2 b{min-width:34px;height:34px;padding:0 6px;border-radius:999px;line-height:34px;text-align:center;background:var(--brand);color:#fff}
.col{position:relative;height:calc(var(--h) * var(--n));border-left:1px solid var(--line);background:linear-gradient(var(--line) 1px,transparent 1px) 0 0/100% var(--h)}
.day:last-child .col{border-radius:0 0 16px}
.today .col{background-color:#F3F7FF}
.off .col{background-color:var(--soft)}
/* çizgi kutuların arkasından geçer: ders adının üstünü çizmesin */
.nowline{position:absolute;left:-1px;right:0;height:2px;margin-top:-1px;background:var(--brand);opacity:.22}
.today .nowline{opacity:1}
.nowdot{position:absolute;left:-8px;z-index:2;width:11px;height:11px;margin-top:-5.5px;border-radius:50%;background:var(--brand);box-shadow:0 0 0 2px #fff;pointer-events:none}
.col .sk{position:absolute;left:5px;right:5px;border-radius:14px}

.ev{position:absolute;z-index:1;container-type:size;border-radius:14px;overflow:hidden;color:var(--ink);text-decoration:none;box-shadow:0 0 0 2px #fff;transition:box-shadow .2s,transform .2s var(--ease)}
.ev:hover{z-index:2;transform:translateY(-1px);box-shadow:0 0 0 2px #fff,var(--shadow-up)}
.ev:focus-visible{z-index:3}
.in{display:flex;flex-direction:column;height:100%;padding:8px 10px;font-size:12.5px;line-height:1.3;font-weight:600}
.in b{font-size:13.5px;font-weight:800;letter-spacing:-.015em;line-height:1.22;flex:none;overflow:hidden;display:-webkit-box;-webkit-box-orient:vertical;-webkit-line-clamp:3}
.in .code{display:none}
.m{flex:none;margin-top:2px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.st{flex:none;margin-top:auto;font-weight:800;overflow:hidden;text-overflow:ellipsis}
.st .d{display:inline-block;width:7px;height:7px;margin-right:6px;border-radius:50%;vertical-align:1px;background:currentColor}
.in .meter{flex:none;height:5px;margin-top:5px;background:#DCE4EE}
.ev.done,.ev.none{background:#EDF2F8}
.ev.none .st,.ev.none .m,.ev.done .m{color:var(--ink-2)}
.ev.soon{background:var(--brand-s);color:var(--brand-d)}
.ev.live{background:var(--brand);color:#fff}
.ev.live .d{animation:pulse 1.6s var(--ease) infinite}
.ev.idle{background:var(--warn-s)}
.ev.idle .st{color:var(--warn-ink)}
.ev.cancel{background:#fff;color:var(--muted);box-shadow:inset 0 0 0 1.5px var(--line-2)}
.ev.cancel:hover{box-shadow:inset 0 0 0 1.5px var(--ctl)}
.ev.cancel b{text-decoration:line-through}
.ev.more{display:grid;place-items:center;background:var(--soft);color:var(--brand-d);box-shadow:inset 0 0 0 1.5px var(--line-2)}
.ev.more b{font-size:17px;font-weight:800}
/* kısa kutu: ad, altında sınıf ve sonuç yan yana */
@container (max-height:116px){
  .in b{-webkit-line-clamp:2}
}
@container (max-height:94px){
  .in b{-webkit-line-clamp:1}
  .in .meter{display:none}
  .st{white-space:nowrap}
}
@container (max-height:68px){
  .in{display:grid;grid-template-columns:minmax(0,1fr) auto;align-content:center;gap:1px 8px;padding:4px 10px}
  .in b{grid-column:1/-1;-webkit-line-clamp:1}
  .m{margin:0}
  .tm{display:none}
  .st{margin:0}
}
@container (max-height:44px){
  .in b{grid-column:auto}
  .st{display:none}
}
/* dar kutu: ad yerine ders kodu */
@container (max-width:104px){
  .in{padding-inline:7px}
  .in .full,.tm{display:none}
  .in .code{display:inline}
  .st{font-size:12px;letter-spacing:-.02em;white-space:nowrap}
  .st .d{margin-right:4px}
}
@container (max-width:72px){
  .in{padding-inline:4px;font-size:11.5px}
  .in b{font-size:12px;letter-spacing:-.03em}
  .st{font-size:11px;line-height:1.15;white-space:normal}
  .st .d{display:none}
}
@container (max-width:104px) and (max-height:68px){
  .in{grid-template-columns:minmax(0,1fr)}
  .st{display:none}
}
@container (max-width:104px) and (max-height:44px){
  .m{display:none}
}

/* ---------- gün gün ---------- */
.list{padding:18px 22px 10px;scroll-margin-top:16px}
.list .card-h{justify-content:flex-start;margin-bottom:6px}
.list.bare{padding-bottom:18px}
.list.bare .card-h{margin:0}
.tags{display:flex;flex-wrap:wrap;gap:6px}
.nil{padding:4px 0 12px;font-weight:600}
.rows > li{padding:0}
.rows a{flex:1;display:flex;align-items:center;gap:16px;min-width:0;min-height:68px;margin:3px -12px;padding:10px 12px;border-radius:18px;color:inherit;text-decoration:none;transition:background .15s}
.rows a:hover{background:var(--soft)}
.rows a.live{background:var(--brand-s)}
.rows .live .chip{background:var(--brand);color:#fff}
.rows a > .i{color:var(--muted)}
.t{width:52px;flex:none}
.t b{font-size:16px;font-weight:800;letter-spacing:-.02em}
.rows .live .t b{color:var(--brand-d)}
.rows .cancel b{color:var(--muted)}
.rows .cancel .grow b{text-decoration:line-through}
.res{width:120px;text-align:right;font-weight:700;color:var(--muted)}
.res b{display:inline;font-size:18px;font-weight:800;letter-spacing:-.03em;color:var(--ink)}
.res .meter{display:block;height:6px;margin-top:5px}

/* ---------- telefon: gün şeridi ---------- */
.strip{display:grid;grid-template-columns:repeat(7,minmax(0,1fr));gap:2px;padding:6px;border-radius:26px;background:#fff;box-shadow:var(--shadow)}
.strip button{display:flex;flex-direction:column;align-items:center;gap:2px;padding:8px 0 7px;border-radius:20px;transition:background .2s,color .2s}
.strip small{font-size:12px;font-weight:700;color:var(--muted)}
.strip b{font-size:18px;font-weight:800;letter-spacing:-.03em;line-height:1.15}
.strip span{display:flex;gap:3px;height:5px;margin-top:2px}
.strip i{width:5px;height:5px;border-radius:50%;background:var(--ctl)}
.strip .off b{color:var(--muted)}
.strip .now b,.strip .now small{color:var(--brand-d)}
.strip button[aria-pressed=true]{background:var(--ink)}
.strip button[aria-pressed=true] :is(b,small){color:#fff}
.strip button[aria-pressed=true] i{background:#fff}

/* başlık iki satıra iner */
@media (max-width:1044px){
  .cal{--h:clamp(56px,calc((100vh - 320px) / var(--n)),96px);padding-right:10px}
  .day h2{padding:0 4px}
}
@media (max-width:760px){
  .wk{flex:1 0 100%;order:-1;justify-content:space-between}
  .btn.ghost{order:1}
  .btn.blue{order:2;margin-left:auto}
  .list{padding:16px 18px 8px}
  .rows a{gap:12px}
  .t{width:46px}
  .res{width:74px}
  .rows a > .i{display:none}
}
</style>
