<script setup>
// Yoklama listesi (PROJE.md §3.5, §4.1): özet, bekleyen işler, bütün liste, arama ve süzgeç, elle düzeltme, CSV.
import { computed, nextTick, ref, watch, watchEffect } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import Avatar from '../components/Avatar.vue';
import Chip from '../components/Chip.vue';
import CountBar from '../components/CountBar.vue';
import FixDialog from '../components/FixDialog.vue';
import Icon from '../components/Icon.vue';
import PageHead from '../components/PageHead.vue';
import RequestsCard from '../components/RequestsCard.vue';
import SearchBox from '../components/SearchBox.vue';
import Skel from '../components/Skel.vue';
import StateCard from '../components/StateCard.vue';
import { cancelText, lateAt, missingLabel, openAt, phaseWord, rowWord, STATUS } from '../attendance.js';
import { dayLabel, dayMonth, errorText, isoDay, lessonCode, lessonName, maskNo, matches, pct, range, roomOf, time, timeSec } from '../format.js';
import { addStudents, byHand, canFix, deviceName, fixDeadline, howText, isAdding, KIND, openRequests, useWide } from '../requests.js';
import { now, offlineSince, toast, toSearch } from '../ui.js';
import { useEvent } from '../useEvent.js';

const route = useRoute();
const router = useRouter();
const id = computed(() => route.params.id);
const { event, view, p, loading, error, gone, stale, nameless, retry } = useEvent(id);
// Kurallar silinmiş oturumu da "yetkin yok" diye çevirir; ikisinde de tekrar denemek bir şey değiştirmez.
const denied = computed(() => error.value === errorText({ code: 'permission-denied' }));

// ---------- başlık ----------
// Oturum üç yerden açılır; geri, gelinen yere döner. Adres doğrudan açıldıysa derse.
const from = String(window.history.state?.back ?? '');
const back = computed(() => {
  if (/^\/(\?|$)/.test(from)) return { to: '/', label: 'Bugün' };
  if (/^\/etkinlikler(\?|$)/.test(from)) return { to: '/etkinlikler', label: 'Etkinlikler' };
  return event.value ? { to: `/dersler/${event.value.courseId}`, label: lessonCode(event.value) } : { to: '/dersler', label: 'Dersler' };
});
const meta = computed(() => {
  const e = event.value;
  return [lessonCode(e), roomOf(e), dayLabel(e.startAt), range(e), e.kind === 'makeup' ? 'telafi' : ''].filter(Boolean).join(' · ');
});
const marked = computed(() => !!view.value?.rows.some((r) => r.att));
const can = computed(() => !!event.value && canFix(event.value, now.value));
// Kayıt varken sunucu ne taşımaya ne iptale izin verir.
const editable = computed(() => can.value && (p.value === 'soon' || (p.value === 'live' && !marked.value)));

// ---------- özet ----------
const untaken = computed(() => p.value === 'done' && !view.value.held);
/** Oran ders bitip yolda makbuz kalmayınca anlamlıdır; o ana kadar sayı yeter. */
const rate = computed(() => (p.value === 'done' && view.value.held && !view.value.waiting ? view.value.rate : null));
const deviceIds = computed(() => [...new Set([...(event.value.deviceIds ?? []), ...view.value.rows.map((r) => r.att?.deviceId)].filter(Boolean))]);
const devices = computed(() => deviceIds.value.map(deviceName).filter(Boolean).join(', '));
watchEffect(() => view.value && devices.value); // özet kartı çizilmese de cihaz adları CSV için okunur

// ---------- süzgeç ve arama ----------
const FILTERS = ['all', 'absent', 'present', 'late', 'excused'];
const DOT = { present: 'var(--ok-fill)', late: 'var(--warn-fill)', excused: 'var(--ctl)' };
const filter = ref(FILTERS.includes(route.query.durum) ? route.query.durum : 'all');
const q = ref('');
watch(id, () => {
  filter.value = 'all';
  q.value = '';
  fixing.value = null;
});
// Süzgeç adreste durur: düzenlemeye gidip geri dönünce aynı liste açılır.
watch(filter, (f) => router.replace({ query: { ...route.query, durum: f === 'all' ? undefined : f } }));

const byName = (a, b) => a.name.localeCompare(b.name, 'tr');
const inFilter = (r, f) => f === 'all' || r.status === f || (f === 'absent' && !r.att);
const people = computed(() => view.value.rows.filter((r) => r.status !== 'unlisted').sort(byName));
const labelOf = (f) => (f === 'all' ? 'Tümü' : f === 'absent' ? missingLabel(view.value, p.value) : STATUS[f].label);
const pills = computed(() => {
  const l = FILTERS.map((f) => ({ f, n: people.value.filter((r) => inFilter(r, f)).length, label: labelOf(f), dot: f === 'absent' ? (labelOf(f) === 'Gelmedi' ? 'var(--bad)' : '') : DOT[f] }));
  const some = l.filter((x) => x.f === 'all' || x.n > 0 || x.f === filter.value);
  return some.length > 2 || filter.value !== 'all' ? some : []; // herkes aynı durumdaysa süzecek bir şey yok
});
const found = (r) => !q.value.trim() || matches(q.value.trim(), [r.name, r.no]);
// Listede olmayanlar kendi kartında durur; aranınca burada da bulunur.
const shown = computed(() => [...(q.value.trim() && filter.value === 'all' ? view.value.unlistedRows : []), ...people.value.filter((r) => inFilter(r, filter.value))].filter(found).sort(byName));
const elsewhere = computed(() => filter.value !== 'all' && view.value.rows.some(found));

// ---------- düzeltme ----------
const fixing = ref(null);
const flash = ref(null);
let flashOff;
const rowEl = (sid) => document.getElementById(`o-${sid}`);
function shine(sid) {
  flash.value = sid;
  clearTimeout(flashOff);
  flashOff = setTimeout(() => (flash.value = null), 2600);
}
let place = -1; // basılan satırın listedeki yeri; istekten açıldıysa -1
async function saved(sid) {
  fixing.value = null;
  shine(sid);
  await nextTick();
  if (document.activeElement !== document.body) return;
  // Satır süzgeçten çıktıysa odak yerini alan satırda kalır; sıradaki öğrenci için baştan başlanmaz.
  const next = place < 0 ? document.getElementById('beklenen') : rowEl(shown.value.slice(0, place + 1).at(-1)?.sid);
  (next ?? document.querySelector('#main h1')).focus({ preventScroll: true });
}
/** Aranan öğrenci derse eklenince satırı düğme olur, odak onda kalır. */
async function add(r) {
  await addStudents(event.value, [r]);
  await nextTick();
  if (document.activeElement === document.body) rowEl(r.sid)?.focus({ preventScroll: true });
}
// ?ogrenci=<kimlik>: liste gelince o öğrencinin düzeltmesi açılır, kapanınca satırı görünür.
const linked = ref(null);
watch(
  () => (view.value ? route.query.ogrenci : null),
  (sid) => {
    if (!sid) return;
    const row = view.value.rows.find((r) => r.sid === sid);
    router.replace({ query: { ...route.query, ogrenci: undefined } });
    if (!row) return toast('Bu öğrenci bu dersin yoklama listesinde yok', { tone: 'info' });
    if (row.status === 'unlisted') return void (q.value = row.name);
    linked.value = fixing.value = sid;
  },
  { immediate: true },
);
watch(fixing, async (sid) => {
  if (sid) place = shown.value.findIndex((r) => rowEl(r.sid) === document.activeElement);
  if (sid || !linked.value) return;
  const el = rowEl(linked.value);
  if (!flash.value) shine(linked.value);
  linked.value = null;
  await nextTick();
  el?.focus({ preventScroll: true });
  el?.scrollIntoView({ block: 'center' });
});
/** Aramada tek öğrenci kaldıysa Enter düzeltmesini açar. Tuş açılan pencereye geçip formu kaydetmesin diye burada biter. */
function only(e) {
  const [r] = shown.value;
  if (e.target.tagName !== 'INPUT' || !can.value || !q.value.trim() || shown.value.length !== 1 || r.status === 'unlisted') return;
  e.preventDefault();
  fixing.value = r.sid;
}

const wide = useWide(1000);
const todo = computed(() => view.value.unlistedRows.length > 0 || openRequests(event.value.id, view.value).length > 0);
const side = computed(() => todo.value || view.value.requests.some((x) => x.status !== 'open'));

// ---------- CSV (Excel Türkçe ayarda ; bekler, BOM ile UTF-8 açar) ----------
/** Tırnak kaçar; = + - @ ile başlayan metin Excel'de formül olmasın diye başına kesme alır. */
const cell = (v) => `"${String(v ?? '').replace(/^[=+\-@\t\r]/, "'$&").replaceAll('"', '""')}"`;
/** Excel 12 ve daha çok haneli sayıyı 2,02613E+11 diye açar; ="…" metin kalır (Liste ekle bu biçimi de okur). */
const noCell = (no) => (/^\d{12,}$/.test(no) ? `"=""${no}"""` : cell(no));
function exportCsv() {
  const e = event.value;
  const rows = [...view.value.rows].sort((a, b) => a.no.localeCompare(b.no));
  const lines = rows.map((r) => [noCell(r.no), ...[r.name, rowWord(view.value, r, p.value)?.text, timeSec(r.seenAt), byHand(r) || deviceName(r.att?.deviceId), byHand(r) ? r.att.note : ''].map(cell)]);
  const text = [['Numara', 'Ad', 'Durum', 'Kayıt saati', 'Kaynak', 'Not'].map(cell), ...lines].map((l) => l.join(';')).join('\r\n');
  const a = Object.assign(document.createElement('a'), {
    href: URL.createObjectURL(new Blob(['\ufeff', text], { type: 'text/csv;charset=utf-8' })),
    download: `${lessonCode(e)}-${isoDay(e.startAt)}-${time(e.startAt).replace(':', '')}.csv`,
  });
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 1000);
}
</script>

<template>
  <PageHead :title="event ? lessonName(event) : 'Yoklama listesi'" :back="back" :tab="event ? `${lessonCode(event)} ${dayMonth(event.startAt)}` : ''">
    <template v-if="event" #sub><Chip :w="phaseWord(event, now)" class="state-chip" />{{ meta }}</template>
    <template v-if="view" #default>
      <button v-if="view.rows.length" type="button" class="btn ghost sm" @click="exportCsv"><Icon name="download" small />CSV indir</button>
      <RouterLink v-if="editable" class="btn ghost sm" :to="`/oturum/${event.id}/duzenle`"><Icon name="pen" small />Oturumu düzenle</RouterLink>
    </template>
  </PageHead>

  <StateCard v-if="denied" icon="lock" title="Bu yoklama sana açık değil" text="Yoklamayı dersin öğretmeni, bölüm ve kurum yöneticisi görür. Oturum programdan kaldırılmış da olabilir."><RouterLink class="btn ghost sm" to="/etkinlikler">Etkinliklere git</RouterLink></StateCard>
  <StateCard v-else-if="error" error title="Liste yüklenemedi" :text="error" :retry="retry" />
  <StateCard v-else-if="gone" icon="cal" title="Bu ders artık yok" text="Ders programı değişmiş olabilir."><RouterLink class="btn ghost sm" to="/etkinlikler">Etkinliklere git</RouterLink></StateCard>
  <template v-else-if="loading || !view"><Skel :h="140" /><Skel :rows="8" /></template>

  <template v-else>
    <p v-if="stale && !offlineSince" class="box"><Icon name="cloudoff" />Sunucuya ulaşılamıyor. Liste {{ time(stale) }} hâliyle, yeni gelenler görünmez.</p>

    <section v-if="view.total || p === 'cancelled'" class="card sum">
      <div v-if="p === 'cancelled'" class="say">
        <h2>Bu ders iptal edildi</h2>
        <p>{{ [cancelText(event) && `Neden: ${cancelText(event)}.`, 'Kimsenin devamına işlenmez.'].filter(Boolean).join(' ') }}</p>
      </div>
      <div v-else-if="untaken" class="say">
        <h2>Yoklama alınmadı</h2>
        <p>Ders cihaza yüklenmemiş, kimse Gelmedi sayılmadı.{{ can ? ' Bir öğrenciyi elle işlersen kaydı olmayan herkes Gelmedi olur.' : '' }}</p>
      </div>
      <div v-else-if="p === 'soon' && !marked" class="say">
        <h2><span class="num">{{ view.total }}</span> öğrenci listede</h2>
        <p class="num">Açılış {{ time(openAt(event)) }}, geç sayılma {{ time(lateAt(event)) }}.{{ view.held ? '' : ' Ders henüz cihaza yüklenmedi.' }}</p>
      </div>
      <template v-else>
        <CountBar class="grow" :view="view" :p="p" />
        <div class="facts num">
          <div v-if="rate != null"><b class="big">{{ pct(rate) }}</b><small>{{ view.excused ? 'Devam, mazeretliler hariç' : 'Devam' }}</small></div>
          <div v-if="view.waiting" class="way"><span class="chip wait"><Icon name="phone" />{{ view.waiting }} yolda</span><small>Kaydı telefonundan gelecek</small></div>
          <div v-if="view.manual"><b class="big">{{ view.manual }}</b><small>Elle işlenen</small></div>
          <div v-if="devices" class="devs"><b class="dev">{{ devices }}</b><small>{{ deviceIds.length > 1 ? 'Cihazlar' : 'Cihaz' }}</small></div>
        </div>
      </template>
      <p v-if="p === 'live' && !event.deviceIds?.length" class="box"><Icon name="device" />Ders cihaza yüklenmedi, öğrenciler telefondan yoklama veremez. burda uygulamasında, Bugün ekranındaki “Cihaza yükle” ile yüklenir.</p>
    </section>

    <p v-if="!can && p === 'done'" class="box"><Icon name="lock" />Düzeltme süresi {{ dayMonth(fixDeadline(event)) }} günü doldu. Değişiklik gerekiyorsa bölüm yöneticine söyle.</p>

    <p v-if="nameless && view.rows.some((r) => !r.att)" class="box warn"><Icon name="users" />Dersin öğrenci listesi sana açık değil, ders başka bir öğretmene geçmiş olabilir. Bu yüzden kaydı olmayanların adı görünmez.</p>

    <div :class="['lay', { one: !todo }]">
      <RequestsCard v-if="todo && !wide" :event="event" :view="view" :can="can" closed @fix="fixing = $event" />

      <StateCard v-if="!people.length" icon="users" title="Listede öğrenci yok" :text="view.unlistedRows.length ? 'Yoklama verenler Listede yok görünür, onları derse ekleyebilirsin. Dersin listesini toplu da yükleyebilirsin.' : 'Yoklamanın listesi dersin öğrenci listesinden gelir.'">
        <RouterLink class="btn blue sm" :to="{ path: '/dersler/liste', query: { ders: event.courseId } }">Liste ekle</RouterLink>
      </StateCard>
      <section v-else class="card list" aria-label="Öğrenciler">
        <div class="bar">
          <SearchBox v-model="q" class="find" @keydown.enter="only" />
          <div v-if="pills.length" class="fils" role="group" aria-label="Duruma göre süz">
            <button v-for="x in pills" :key="x.f" type="button" class="fil" :aria-pressed="filter === x.f" @click="filter = x.f"><i v-if="x.dot" class="d" :style="{ background: x.dot }" />{{ x.label }}<small class="num">{{ x.n }}</small></button>
          </div>
        </div>
        <p class="sr" aria-live="polite">{{ q.trim() ? `${shown.length} öğrenci bulundu` : '' }}</p>

        <ul v-if="shown.length" class="people">
          <li v-for="r in shown" :key="r.sid" :class="{ flash: flash === r.sid }">
            <component :is="can && r.status !== 'unlisted' ? 'button' : 'div'" :id="`o-${r.sid}`" :type="can && r.status !== 'unlisted' ? 'button' : undefined" class="row" :aria-label="can && r.status !== 'unlisted' ? [r.name, rowWord(view, r, p)?.text, howText(r), 'düzelt'].filter(Boolean).join(', ') : undefined" @click="can && r.status !== 'unlisted' && (fixing = r.sid)">
              <Avatar :name="r.name" />
              <span class="who"><b>{{ r.name }}<span v-if="KIND[r.kind]" class="tag">{{ KIND[r.kind] }}</span></b></span>
              <span class="how num"><span v-if="r.no">{{ maskNo(r.no) }}</span><span v-if="howText(r)">{{ howText(r) }}</span><span v-if="deviceIds.length > 1 && !r.manual && deviceName(r.att?.deviceId)">{{ deviceName(r.att.deviceId) }}</span></span>
              <Chip :w="rowWord(view, r, p)" />
              <button v-if="can && r.status === 'unlisted'" type="button" class="btn dark xs" :aria-busy="isAdding(event.id, r.sid)" @click="add(r)">{{ isAdding(event.id, r.sid) ? 'Ekleniyor' : 'Derse ekle' }}</button>
              <template v-else-if="can"><span class="lbtn">Düzelt</span><Icon name="chev" class="go" /></template>
            </component>
          </li>
        </ul>
        <StateCard v-else-if="q.trim()" bare icon="search" :title="`“${q.trim()}” bulunamadı`" :text="elsewhere ? `${labelOf(filter)} olanların arasında yok, ama listenin geri kalanında var.` : 'Bu derste adı ya da numarası uyan öğrenci yok.'">
          <button v-if="elsewhere" type="button" class="btn blue sm" @click="((filter = 'all'), toSearch($event))">Bütün listede göster</button>
          <button v-else type="button" class="btn ghost sm" @click="((q = ''), toSearch($event))">Aramayı temizle</button>
        </StateCard>
        <StateCard v-else bare icon="users" title="Burada kimse yok" :text="`${labelOf(filter)} olan öğrenci kalmadı.`">
          <button type="button" class="btn blue sm" @click="((filter = 'all'), toSearch($event))">Bütün listeyi göster</button>
        </StateCard>

        <p v-if="can && shown.length" class="note"><Icon name="shield" />Düzeltmek için öğrenciye bas. Kayıt silinmez; kimin, ne zaman ve neden düzelttiği saklanır.</p>
      </section>

      <RequestsCard v-if="todo ? wide : side" :class="{ stick: todo }" :event="event" :view="view" :can="can" closed @fix="fixing = $event" />
    </div>

    <FixDialog v-if="fixing" :key="fixing" :event="event" :view="view" :p="p" :sid="fixing" @close="fixing = null" @saved="saved" />
  </template>
</template>

<style scoped>
.state-chip{margin:3px 10px 3px 0;vertical-align:middle}
.state-chip:not(.ok,.late){background:#fff}
.sum{display:flex;flex-wrap:wrap;align-items:center;gap:18px 44px;padding:22px 26px}
.sum > .grow{flex:1 1 420px}
.sum > .box{flex-basis:100%;font-weight:600}
.facts > div{min-width:0}
.dev{display:block;font-size:19px;font-weight:800;letter-spacing:-.02em;line-height:36px}
.way .chip{margin:4px 0}
.say h2{font-size:26px;font-weight:800;letter-spacing:-.03em;line-height:1.2}
.say p{margin-top:4px;font-weight:600;color:var(--muted)}

.lay{display:grid;grid-template-columns:minmax(0,1fr) minmax(320px,392px);gap:18px;align-items:start}
.lay.one{grid-template-columns:minmax(0,1fr)}
.stick{top:12px}
.list{container-type:inline-size;padding-bottom:18px}
.bar{position:sticky;top:0;z-index:3;display:flex;flex-wrap:wrap;gap:10px 14px;margin:-22px -22px 6px;padding:18px 22px 12px;border-bottom:1px solid var(--line);border-radius:28px 28px 0 0;background:#fff}
.find{flex:1 1 240px}
.bar .fils{min-width:0;align-items:center}
.row{display:grid;grid-template-columns:40px minmax(0,1fr) auto auto;grid-template-areas:"a n c d" "a h c d";align-items:center;column-gap:14px;width:calc(100% + 20px);min-height:62px;margin:0 -10px;padding:8px 10px;border-radius:18px;scroll-margin:140px 0 120px;transition:background .15s}
button.row:hover{background:var(--soft)}
.people li + li{border-top:1px solid var(--line)}
.row > .av{grid-area:a}
.who{grid-area:n;align-self:end;overflow-wrap:anywhere}
.who:has(+ .how:empty){grid-row:1/3;align-self:center}
.who b{display:flex;flex-wrap:wrap;align-items:center;gap:2px 8px;font-size:15px;font-weight:700;line-height:1.3}
.how{grid-area:h;align-self:start;font-size:13px;font-weight:600;line-height:1.4;color:var(--muted)}
.how span{display:inline-block}
.how span:not(:last-child)::after{content:" · ";white-space:pre}
.row > .chip{grid-area:c;justify-self:end}
.row > .lbtn,.row > .btn{grid-area:d}
.row > .go{grid-area:d;display:none;color:var(--ctl)}
.flash .row{animation:shine 2.6s var(--ease)}
@keyframes shine{0%,55%{background:var(--brand-s)}}
.note{margin-top:14px}
/* geniş listede numara ve saat kendi sütununda: ad ile durum arasında göz kaymaz */
@container (min-width:760px){
  .row{grid-template-columns:40px minmax(0,1.25fr) minmax(0,1fr) 112px auto;grid-template-areas:"a n h c d";min-height:58px}
  .who,.how{align-self:center}
  .row > .chip{justify-self:start}
  .how span:first-child{min-width:104px}
  .how span:first-child::after{content:""}
}
@container (max-width:460px){
  .row{column-gap:10px}
  .row > .lbtn{display:none}
  .row > .go{display:block;width:18px;height:18px}
}
@media (max-width:999px){
  .lay{grid-template-columns:minmax(0,1fr)}
}
@media (max-width:760px){
  .sum{padding:18px 20px 20px;gap:16px 28px}
  .sum > .grow{flex-basis:100%}
  .devs{display:none}
  .bar{margin:-18px -18px 6px;padding:14px 18px 10px;border-radius:26px 26px 0 0}
  .list .fils{margin:0 -18px;padding:0 18px}
}
</style>
