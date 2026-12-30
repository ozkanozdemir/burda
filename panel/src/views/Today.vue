<script>
import { ref as shared } from 'vue';
// Seçilen ders: yoklama listesine gidip geri dönünce aynı ders açık kalsın diye sayfadan uzun yaşar.
const chosen = shared(null);
</script>

<script setup>
// Bugün (PROJE.md §3.5): şu an derste kim var, öğretmenden ne bekleniyor. Sözler ve kurallar uygulamadaki Bugün ile aynı.
import { computed, nextTick, onMounted, onUnmounted, ref, watch } from 'vue';
import Avatar from '../components/Avatar.vue';
import Chip from '../components/Chip.vue';
import CountBar from '../components/CountBar.vue';
import FixDialog from '../components/FixDialog.vue';
import Icon from '../components/Icon.vue';
import PageHead from '../components/PageHead.vue';
import RequestsCard from '../components/RequestsCard.vue';
import Skel from '../components/Skel.vue';
import StateCard from '../components/StateCard.vue';
import { cancelText, lateAt, openAt, phase, phaseWord, taken } from '../attendance.js';
import { watchEventsBetween } from '../data.js';
import { dayAbbr, dayLabel, errorText, leftText, lessonCode, lessonMeta, lessonName, maskNo, personWords, relDay, roomOf, time, timeSec, todayBounds } from '../format.js';
import { byHand, canFix, deviceName, howText, openRequests, personName, useWide } from '../requests.js';
import { session } from '../session.js';
import { now } from '../ui.js';
import { useEvent } from '../useEvent.js';

// Yoklama listesi önden iner: derste internet kesilirse de açılsın.
import('./EventView.vue').catch(() => {});

const DAY = 86_400_000;
const manager = computed(() => session.instAdmin || session.roles.includes('dept_admin'));

// ---------- günün dersleri ----------
const events = ref(null);
const error = ref('');
const day = computed(() => todayBounds(now.value)[0]);
let off = () => {};
function load() {
  off();
  events.value = null;
  error.value = '';
  off = watchEventsBetween(
    day.value,
    day.value + DAY,
    (v) => {
      error.value = '';
      events.value = v;
    },
    (e) => (error.value = errorText(e, 'Dersler yüklenemedi')),
  );
}
// Gece açık kalan ekran sabah yeni güne geçer.
watch(
  day,
  (d, old) => {
    if (old) chosen.value = null;
    load();
  },
  { immediate: true },
);
onUnmounted(() => off());

const lessons = computed(() => (events.value ?? []).map((e) => ({ e, p: phase(e, now.value), w: phaseWord(e, now.value) })));
const mine = (l) => l.e.instructorUids?.includes(session.user?.uid);
function pick(p, last) {
  const of = lessons.value.filter((l) => l.p === p);
  const own = of.filter(mine);
  return (own.length ? own : of).at(last ? -1 : 0);
}
const fixing = ref(null); // düzeltilen öğrenci
const pinned = ref(null); // düzeltme penceresi açıkken ders: o sırada biterse kart sıradakine geçip yazılanları silmesin
// Kartta duran ders: seçilen, yoksa süren, sıradaki, günün son biteni. Yönetici ders de veriyorsa önce kendi dersi.
const focus = computed(() => (lessons.value.find((l) => l.e.id === (pinned.value ?? chosen.value)) ?? pick('live') ?? pick('soon') ?? pick('done', true) ?? lessons.value[0])?.e ?? null);
const focusId = computed(() => focus.value?.id ?? null);
if (!window.history.state?.forward) chosen.value = null; // geri adımla gelinmedi: şimdiki ders
// Biten derste unutulan ekran, yeni ders açılınca ona geçer.
watch(
  () => lessons.value.filter((l) => l.p === 'live').map((l) => l.e.id).join(),
  (v, o) => {
    if (v && o !== v && focus.value && phase(focus.value, now.value) === 'done') chosen.value = null;
  },
);

const { event, view, p, loading, error: listError, gone, stale, retry } = useEvent(focusId);

// ---------- başlık ----------
const hello = computed(() => {
  const h = Number(time(now.value).slice(0, 2));
  const first = session.name.includes('@') ? '' : personWords(session.name)[0];
  return [h >= 5 && h < 12 ? 'Günaydın' : h >= 12 && h < 18 ? 'İyi günler' : 'İyi akşamlar', first].filter(Boolean).join(', ');
});
const sub = computed(() => {
  const cancelled = lessons.value.filter((l) => l.p === 'cancelled').length;
  const on = lessons.value.length - cancelled;
  return [dayLabel(now.value), on && `${on} ders`, cancelled && `${cancelled} iptal`].filter(Boolean).join(' · ');
});

// ---------- ders şeridi ----------
const strip = ref(null);
const more = ref({ l: false, r: false });
function edges() {
  const s = strip.value;
  more.value = { l: !!s && s.scrollLeft > 4, r: !!s && s.scrollLeft + s.clientWidth < s.scrollWidth - 4 };
}
const slide = (d) => strip.value.scrollBy({ left: d * strip.value.clientWidth * 0.8, behavior: 'smooth' });
/** Seçili ders şeritte görünür kalır; sayfa aşağı yukarı kaymaz. */
function reveal(smooth) {
  const s = strip.value;
  const t = s?.querySelector('[aria-pressed="true"]');
  if (t) s.scrollTo({ left: t.offsetLeft - (s.clientWidth - t.offsetWidth) / 2, behavior: smooth ? 'smooth' : 'instant' });
  edges();
}
watch([focusId, () => lessons.value.length], (v, o) => nextTick(() => reveal(!!o[0])), { immediate: true });
let ro;
watch(strip, (s) => {
  ro ??= new ResizeObserver(edges);
  ro.disconnect();
  if (s) ro.observe(s);
});
onUnmounted(() => ro?.disconnect());
/** Biten dersin sonucu, listedekilere göre: ders sürerken eklenenler de sayılır. */
function result({ e, p: ph }) {
  const c = e.counts;
  const all = c ? c.present + c.late + c.absent + c.excused : 0; // listesi boş derste 0: sonuç yok
  if (ph !== 'done' || !all || !(taken(e) || all > c.absent)) return '';
  return `${c.present + c.late} / ${all} geldi`;
}

// ---------- seçili ders ----------
const live = computed(() => p.value === 'live');
const done = computed(() => p.value === 'done');
const loaded = computed(() => (event.value?.deviceIds?.length ?? 0) > 0);
const meta = computed(() => {
  const e = event.value ?? focus.value;
  // Yönetici kendi vermediği derste öğretmeni de görür.
  const who = mine({ e }) ? [] : (e.instructorUids ?? []).slice(0, 2).map(personName);
  return [lessonMeta(e), ...who].filter(Boolean).join(' · ');
});
// Kayıt varsa (öğretmen elle işlemiş) sayaç, cihaz yüklü olmasa da gösterilir.
const kind = computed(() => {
  if (!view.value) return null;
  if (p.value === 'cancelled') return 'cancelled';
  if (view.value.rows.some((r) => r.att) || (loaded.value && p.value !== 'soon')) return 'count';
  return done.value ? 'untaken' : loaded.value ? 'ready' : 'load';
});
const can = computed(() => !!event.value && canFix(event.value, now.value));
const todo = computed(() => !!kind.value && (view.value.unlistedRows.length > 0 || openRequests(event.value.id, view.value).length > 0));
const arrived = computed(() =>
  view.value.rows
    .filter((r) => r.status === 'present' || r.status === 'late')
    .sort((a, b) => (b.at ?? 0) - (a.at ?? 0))
    .slice(0, 8),
);
const wide = useWide(960);
// Bekleyen iş yoksa sağdaki yere kimin eksik olduğu geçer. Biten derste "Son gelenler" yoktur, liste zaten orada.
const cols = computed(() => {
  if (kind.value !== 'count') return todo.value ? [['hero'], ['todo']] : [['hero']];
  const feed = !done.value && arrived.value.length ? ['feed'] : [];
  if (!wide.value) return [['hero', ...(todo.value ? ['todo'] : []), 'missing', ...feed]];
  return todo.value ? [['hero', 'missing'], ['todo', ...feed]] : [['hero', ...feed], ['missing']];
});
const pill = computed(() => {
  if (done.value) return { text: 'Bitti' };
  if (stale.value) return { text: 'İnternet yok', dot: 'off', side: `Son güncelleme ${time(stale.value)}` };
  if (!taken(event.value)) return { text: 'Elle yoklama' };
  if (!live.value) return { text: 'Sırada', side: `Açılış ${time(openAt(event.value))}` };
  const left = lateAt(event.value) - now.value;
  return { text: 'Canlı', dot: 'on', side: [`Geç sayılma ${time(lateAt(event.value))}`, left > 0 && `${leftText(left)} kaldı`].filter(Boolean).join(' · ') };
});
const devices = computed(() => (event.value.deviceIds ?? []).map(deviceName).filter(Boolean).join(', '));

const FEW = 12;
const names = computed(() => (view.value.missing.length <= FEW + 1 ? view.value.missing : view.value.missing.slice(0, FEW)));
const missingTitle = computed(() => {
  const n = view.value.missing.length;
  return view.value.waiting ? `${n} kişinin kaydı yok` : done.value ? `${n} kişi gelmedi` : `${n} kişi henüz yok`;
});
const list = computed(() => `/oturum/${focusId.value}`);

// ---------- düzeltme ----------
watch(focusId, () => (fixing.value = null));
watch(fixing, (sid) => (pinned.value = sid ? focusId.value : null), { flush: 'sync' });
const nameButtons = () => [...document.querySelectorAll('.names button')];
let place = -1; // basılan adın listedeki yeri; istekten açıldıysa -1
watch(fixing, (sid) => sid && (place = nameButtons().indexOf(document.activeElement)));
/** Düzeltilen ad listeden çıkınca odak yerini alana geçer: sıradaki öğrenci için baştan başlanmaz. */
async function saved() {
  fixing.value = null;
  await nextTick();
  if (document.activeElement !== document.body) return;
  const next = place < 0 ? document.getElementById('beklenen') : nameButtons().slice(0, place + 1).at(-1);
  (next ?? document.querySelector('#main h1')).focus({ preventScroll: true });
}

// ---------- sıradaki ders: bugün ders yoksa ya da hepsi bittiyse, iki hafta içindeki ilk ders ----------
const over = computed(() => !!events.value && lessons.value.every((l) => l.p === 'done' || l.p === 'cancelled'));
const next = ref(undefined);
let offNext = () => {};
watch(
  () => over.value && day.value,
  (from) => {
    offNext();
    next.value = undefined;
    if (from) offNext = watchEventsBetween(from + DAY, from + 15 * DAY, (v) => (next.value = v.find((e) => e.status !== 'cancelled') ?? null), () => {});
  },
  { immediate: true },
);
onUnmounted(() => offNext());
const nextTitle = computed(() => {
  if (!lessons.value.length) return manager.value ? 'Bugün ders yok' : 'Bugün dersin yok';
  if (!lessons.value.some((l) => l.p === 'done')) return manager.value ? 'Bugün başka ders yok' : 'Bugün başka dersin yok';
  return manager.value ? 'Bugünkü dersler bitti' : 'Bugünkü derslerin bitti';
});
onMounted(() => nextTick(edges));
</script>

<template>
  <PageHead :title="hello" :sub="sub" tab="Bugün" />

  <StateCard v-if="error" error title="Dersler yüklenemedi" :text="error" :retry="load" />
  <template v-else-if="!events">
    <Skel :h="86" />
    <div class="cols"><Skel :h="440" /><Skel title :rows="5" /></div>
  </template>

  <template v-else>
    <div v-if="lessons.length > 1" :class="['strip', { l: more.l, r: more.r }]">
      <button v-if="more.l" type="button" class="ib w go" aria-label="Önceki dersler" @click="slide(-1)"><Icon name="back" /></button>
      <div ref="strip" class="tiles" role="group" aria-label="Bugünkü dersler" @scroll.passive="edges">
        <button v-for="l in lessons" :key="l.e.id" type="button" :class="['tile', { off: l.p === 'cancelled', past: l.p === 'done' || l.p === 'cancelled' }]" :aria-pressed="l.e.id === focusId" @click="chosen = l.e.id">
          <span class="tm"><b class="num">{{ time(l.e.startAt) }}</b><small :class="l.w.tone"><i v-if="l.w.live" />{{ l.w.text }}</small></span>
          <span class="nm1 cut">{{ lessonCode(l.e) }} · {{ lessonName(l.e) }}</span>
          <small class="res num">{{ [roomOf(l.e), result(l)].filter(Boolean).join(' · ') }}</small>
        </button>
      </div>
      <button v-if="more.r" type="button" class="ib w go r" aria-label="Sonraki dersler" @click="slide(1)"><Icon name="chev" /></button>
    </div>

    <template v-if="focus">
      <StateCard v-if="listError" error title="Yoklama yüklenemedi" :text="listError" :retry="retry" />
      <StateCard v-else-if="gone" icon="cal" title="Bu ders artık yok" text="Ders programdan kaldırılmış." />
      <div v-else-if="loading || !kind" class="cols"><Skel :h="440" /><Skel title :rows="5" /></div>

      <div v-else :key="focusId" :class="['cols', { one: cols.length === 1 }]">
        <div v-for="(col, i) in cols" :key="i" class="col">
          <template v-for="s in col" :key="s">
            <section v-if="s === 'hero' && kind === 'count'" class="dcard hero">
              <div class="top"><span class="dpill"><i v-if="pill.dot" :class="['d', pill.dot]" />{{ pill.text }}</span><span v-if="pill.side" class="meta num">{{ pill.side }}</span></div>
              <div><h2>{{ lessonName(event) }}</h2><p class="meta num">{{ [meta, devices].filter(Boolean).join(' · ') }}</p></div>
              <CountBar v-if="view.total" :view="view" :p="p" dark />
              <p v-if="!done && !loaded" class="txt">Ders cihaza yüklenmedi, öğrenciler telefondan yoklama veremez. burda uygulamasında, Bugün ekranındaki “Cihaza yükle” ile yüklenir.</p>
              <RouterLink class="btn ghost wide" :to="list">Yoklama listesi<Icon name="chev" small /></RouterLink>
            </section>

            <section v-else-if="s === 'hero' && kind === 'ready'" class="dcard hero split">
              <div class="side1">
                <div class="top"><span class="dpill"><i class="d on" />Cihaz hazır</span><span class="meta num">{{ [`${view.total} öğrenci`, devices].filter(Boolean).join(' · ') }}</span></div>
                <div><h2>{{ lessonName(event) }}</h2><p class="meta num">{{ meta }}</p></div>
                <RouterLink class="btn ghost" :to="list">Yoklama listesi<Icon name="chev" small /></RouterLink>
              </div>
              <div class="at"><b class="num">{{ time(openAt(event)) }}</b><span>Yoklama {{ leftText(openAt(event) - now) }} sonra açılır</span></div>
            </section>

            <section v-else-if="s === 'hero' && kind === 'load'" class="dcard hero split">
              <div class="side1">
                <p class="meta num">{{ lessonName(event) }}<br />{{ meta }}</p>
                <h2 class="xl">Cihaza yüklenmedi</h2>
                <p class="txt">{{ live ? 'Yoklama saati geldi ama öğrenciler ders cihaza yüklenmeden yoklama veremez.' : `Öğrenciler ders cihaza yüklenince yoklama verebilir. Açılış ${time(openAt(event))}.` }} Yükleme telefondan yapılır.</p>
                <RouterLink class="btn ghost" :to="list">Elle yoklama al<Icon name="chev" small /></RouterLink>
              </div>
              <ol class="steps">
                <li>Cihazı sınıfta aç</li>
                <li>Telefonda burda uygulamasını aç</li>
                <li>Bugün ekranında “Cihaza yükle”ye bas</li>
              </ol>
              <svg class="art" aria-hidden="true"><use href="#dev" /></svg>
            </section>

            <StateCard v-else-if="s === 'hero' && kind === 'untaken'" title="Yoklama alınmadı" text="Ders cihaza yüklenmedi, kimse Gelmedi sayılmaz. Bir öğrenciyi elle işlersen kaydı olmayan herkes Gelmedi olur.">
              <RouterLink class="btn blue sm" :to="list">Elle yoklama al</RouterLink>
              <template #art>
                <span class="disc soft"><Icon name="minus" /></span>
                <p class="meta num">{{ lessonName(event) }} · {{ meta }}</p>
              </template>
            </StateCard>
            <StateCard v-else-if="s === 'hero'" title="Bu ders iptal edildi" :text="[cancelText(event) && `Neden: ${cancelText(event)}.`, 'Kimsenin devamına işlenmez.'].filter(Boolean).join(' ')">
              <RouterLink class="btn ghost sm" :to="{ path: '/etkinlikler/yeni', query: { ders: event.courseId } }">Telafi ekle</RouterLink>
              <RouterLink v-if="view.rows.some((r) => r.att)" class="btn ghost sm" :to="list">Yoklama listesi</RouterLink>
              <template #art>
                <span class="disc soft"><Icon name="x" /></span>
                <p class="meta num">{{ lessonName(event) }} · {{ meta }}</p>
              </template>
            </StateCard>

            <RequestsCard v-else-if="s === 'todo'" :event="event" :view="view" :can="can" @fix="fixing = $event" />

            <section v-else-if="s === 'missing'" class="card">
              <template v-if="view.missing.length">
                <div class="card-h"><h2>{{ missingTitle }}</h2><RouterLink class="lbtn" :to="{ path: list, query: { durum: 'absent' } }">Listede aç</RouterLink></div>
                <p v-if="view.waiting" class="box wait"><Icon name="phone" />{{ view.waiting }} kişi yolda: makbuzunu aldı, kaydı telefonundan gelecek.</p>
                <ul class="names">
                  <li v-for="r in names" :key="r.sid">
                    <button type="button" :aria-label="`${r.name}, düzelt`" @click="fixing = r.sid">
                      <Avatar :name="r.name" :size="36" />
                      <span class="grow"><b>{{ r.name }}</b><small class="num">{{ [maskNo(r.no), howText(r)].filter(Boolean).join(' · ') }}</small></span>
                      <Icon name="pen" small />
                    </button>
                  </li>
                </ul>
                <RouterLink v-if="names.length < view.missing.length" class="lbtn rest" :to="{ path: list, query: { durum: 'absent' } }">{{ view.missing.length - names.length }} kişi daha</RouterLink>
              </template>
              <div v-else-if="!view.total" class="okrow">
                <span class="disc"><Icon name="users" /></span>
                <div><h2 class="h">Dersin öğrenci listesi boş</h2><p class="muted">Yoklama verenler Listede yok görünür, derse ekleyebilirsin.</p></div>
                <RouterLink class="btn ghost sm" :to="{ path: '/dersler/liste', query: { ders: event.courseId } }">Liste ekle</RouterLink>
              </div>
              <div v-else class="okrow"><span class="disc ok"><Icon name="check" /></span><h2 class="h">{{ view.excused ? 'Mazeretliler dışında herkes geldi' : 'Listedeki herkes geldi' }}</h2></div>
            </section>

            <section v-else-if="s === 'feed'" class="card">
              <div class="card-h"><h2>Son gelenler</h2></div>
              <TransitionGroup name="in" tag="ul" class="rows feed">
                <li v-for="r in arrived" :key="r.sid">
                  <Avatar :name="r.name" :size="36" />
                  <div class="grow"><b>{{ r.name }}</b><small>{{ byHand(r) || 'Telefondan' }}</small></div>
                  <Chip v-if="r.status === 'late'" :w="{ text: 'Geç', tone: 'late' }" />
                  <time class="num">{{ timeSec(r.at) }}</time>
                </li>
              </TransitionGroup>
            </section>
          </template>
        </div>
      </div>
    </template>

    <section v-if="over && (next !== undefined || !lessons.length)" :class="['card next', { solo: !lessons.length }]">
      <h2>{{ nextTitle }}</h2>
      <RouterLink v-if="next" :to="`/oturum/${next.id}`" class="nx">
        <span class="when num"><b>{{ time(next.startAt) }}</b>{{ dayAbbr(next.startAt) }}</span>
        <span class="grow"><small>{{ manager ? 'Sıradaki ders' : 'Sıradaki dersin' }} · {{ relDay(next.startAt, now) }}</small><b>{{ lessonName(next) }}</b><small class="num">{{ lessonMeta(next) }}</small></span>
        <Icon name="chev" />
      </RouterLink>
      <p v-else-if="next === null" class="muted">Önümüzdeki iki haftada ders görünmüyor. Dersler haftalık programdan kendiliğinden oluşur; <RouterLink to="/dersler">Dersler</RouterLink> sayfasından bakabilirsin.</p>
    </section>
  </template>

  <FixDialog v-if="fixing && view" :key="fixing" :event="event" :view="view" :p="p" :sid="fixing" @close="fixing = null" @saved="saved" />
</template>

<style scoped>
/* ders şeridi */
.strip{position:relative}
.tiles{position:relative;display:flex;gap:10px;overflow-x:auto;scrollbar-width:none;margin:-6px -6px -20px;padding:6px 6px 20px}
.tile{flex:1 0 212px;max-width:320px;min-width:0;padding:14px 16px;border-radius:22px;background:#fff;box-shadow:0 10px 16px -14px rgba(20,40,90,.35);transition:background .25s,color .25s,box-shadow .25s} /* kaydırma kutusu uzun gölgeyi keserdi */
.tile:hover{box-shadow:0 10px 16px -14px rgba(20,40,90,.35),inset 0 0 0 1.5px var(--line-2)}
.tm{display:flex;align-items:center;justify-content:space-between;gap:10px}
.tm b{font-size:18px;font-weight:800;letter-spacing:-.02em}
.tm small{display:inline-flex;align-items:center;gap:6px;font-size:13px;font-weight:700;color:var(--muted)}
.tm small.blue{color:var(--brand-d)}
.tm small.late{color:var(--warn-ink)}
.tm i{width:7px;height:7px;border-radius:50%;background:currentColor;animation:pulse 1.6s var(--ease) infinite}
.nm1{display:block;margin-top:5px;font-size:14px;font-weight:700}
.res{display:block;min-height:19px;font-size:13px;font-weight:600;color:var(--muted)}
.past b,.past .nm1{color:var(--ink-2)}
.off .nm1{text-decoration:line-through}
.tile[aria-pressed=true]{background:var(--brand);box-shadow:0 10px 16px -10px rgba(36,102,245,.7)}
.tile[aria-pressed=true] :is(b,small,.nm1){color:#fff}
/* devamı olan uçta karolar solar, ok yazının üstüne binmez */
.strip.l .tiles{--l:64px}
.strip.r .tiles{--r:64px}
.tiles{mask-image:linear-gradient(90deg,transparent calc(var(--l,0px)*.45),#000 var(--l,0px),#000 calc(100% - var(--r,0px)),transparent calc(100% - var(--r,0px)*.45))}
.go{position:absolute;left:-8px;top:50%;z-index:2;margin-top:-20px;box-shadow:var(--shadow-up)}
.go.r{left:auto;right:-8px}
.go:hover{background:#fff;color:var(--brand-d)}

/* iki sütun */
.cols{display:grid;grid-template-columns:minmax(0,1.2fr) minmax(0,1fr);gap:18px;align-items:start}
.cols.one{grid-template-columns:minmax(0,1fr)}
.col{display:flex;flex-direction:column;gap:18px;min-width:0}
.hero{display:flex;flex-direction:column;gap:16px}
.top{display:flex;flex-wrap:wrap;align-items:center;justify-content:space-between;gap:8px 12px}
.hero h2{overflow-wrap:anywhere}
.hero h2 + .meta{margin-top:4px}
.hero .btn{margin-top:4px}
.split{flex-direction:row;align-items:center;gap:20px 40px;padding:32px 36px}
.side1{flex:1;min-width:0;display:flex;flex-direction:column;align-items:flex-start;gap:18px}
.side1 .top{justify-content:flex-start}
.side1 .txt{max-width:60ch}
.hero h2.xl{font-size:34px;letter-spacing:-.035em}
.at{text-align:right}
.at b{display:block;font-variant-numeric:normal;font-size:104px;font-weight:800;letter-spacing:-.055em;line-height:1}
.at span{display:block;margin-top:6px;font-size:16px;font-weight:700}
.art{width:156px;height:156px;flex:none;opacity:.9}
.steps{flex:0 0 290px;display:flex;flex-direction:column;gap:14px;counter-reset:s;font-size:14.5px;font-weight:700}
.steps li{display:flex;align-items:center;gap:12px;counter-increment:s}
.steps li::before{content:counter(s);display:grid;place-items:center;width:30px;height:30px;flex:none;border-radius:50%;background:var(--dark-line);font-size:14px;font-weight:800}
.state .meta{margin-top:-4px;font-size:14px;font-weight:600;color:var(--muted)}

/* kaydı olmayanlar */
.box.wait{margin-bottom:12px;font-size:13.5px}
.names{display:grid;grid-template-columns:repeat(auto-fill,minmax(230px,1fr));gap:2px 8px;margin:0 -8px -6px}
.names button{display:flex;align-items:center;gap:10px;width:100%;min-height:54px;padding:7px 10px 7px 8px;border-radius:16px;transition:background .15s}
.names button:hover{background:var(--soft)}
.names b{display:block;font-size:14.5px;font-weight:700;line-height:1.28;overflow-wrap:anywhere}
.names small{display:block;font-size:12.5px;font-weight:600;color:var(--muted)}
.names .i{color:var(--ctl)}
.names button:hover .i{color:var(--brand-d)}
.card-h .lbtn{margin-right:-12px}
.rest{margin:10px 0 0 -12px}
.okrow{display:flex;flex-wrap:wrap;align-items:center;gap:12px 14px}
.okrow > div{flex:1 1 200px}
.okrow p{font-size:13.5px;font-weight:600}

/* son gelenler */
.feed{position:relative}
.feed > li{min-height:54px;padding:7px 0}
.feed time{font-size:13px;font-weight:700;color:var(--ink-2)}
.in-enter-active{transition:opacity .5s var(--ease),transform .5s var(--ease),background 1.6s}
.in-move{transition:transform .5s var(--ease)}
.in-enter-from{opacity:0;transform:translateY(-14px);background:var(--brand-s)}
.in-leave-active{display:none}

/* sıradaki ders */
.next{display:flex;flex-wrap:wrap;align-items:center;gap:14px 24px}
.next h2{font-size:17px;font-weight:800;letter-spacing:-.015em}
.next.solo{flex-direction:column;align-items:stretch;padding:28px}
.solo h2{font-size:26px;letter-spacing:-.03em}
.solo .nx{flex:none;max-width:560px}
.next > .muted{flex:1 1 300px;max-width:68ch;font-weight:600}
.next.solo > .muted{flex:none}
.nx{display:flex;align-items:center;gap:14px;flex:1 1 320px;padding:12px 16px 12px 12px;border-radius:20px;background:var(--soft);color:var(--ink);text-decoration:none;transition:background .2s}
.nx:hover{background:var(--brand-s)}
.nx b,.nx small{display:block}
.nx b{font-weight:800}
.nx small{font-size:13px;font-weight:600;color:var(--muted)}
.nx > .i{color:var(--ctl)}
.when{display:grid;place-items:center;min-width:68px;padding:9px 10px;border-radius:16px;background:var(--brand-s);font-size:12.5px;font-weight:700;line-height:1.25;color:var(--brand-d)}
.when b{font-size:17px;font-weight:800}
@media (max-width:1240px){
  .art{display:none}
}
@media (max-width:959px){
  .cols{grid-template-columns:minmax(0,1fr)}
}
@media (max-width:760px){
  .tiles{margin-inline:-14px;padding-inline:14px}
  .tile{flex-basis:176px;padding:13px 15px}
  .go{display:none}
  .strip .tiles{mask-image:none}
  .split{flex-direction:column;align-items:stretch;padding:22px 20px}
  .side1{display:contents}
  .side1 .btn{order:1}
  .at{text-align:left}
  .at b{font-size:76px}
  .steps{order:2;flex:none;padding-top:18px;border-top:1px solid var(--dark-line)}
  .hero h2.xl{font-size:28px}
  .names{grid-template-columns:minmax(0,1fr)}
}
</style>
