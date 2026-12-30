<script setup>
// Senden beklenen: listede olmadan yoklama verenler (Derse ekle) ve öğrencilerin "Öğretmene bildir" istekleri (Düzelt, Kapat).
// closed: kapanan istekler de açılabilir (yoklama listesi). Düzelt, pencereyi fix olayıyla sayfada açtırır.
import { computed, nextTick, ref } from 'vue';
import Avatar from './Avatar.vue';
import Icon from './Icon.vue';
import { REQUEST_REASONS } from '../attendance.js';
import { maskNo, time } from '../format.js';
import { addStudents, closeLater, howText, isAdding, openRequests } from '../requests.js';
import { ask } from '../ui.js';

const props = defineProps({ event: { type: Object, required: true }, view: { type: Object, required: true }, can: Boolean, closed: Boolean });
const emit = defineEmits(['fix']);

const FEW = 4;
const all = ref(false);
const old = ref(false);
const open = computed(() => openRequests(props.event.id, props.view));
const past = computed(() => (props.closed ? props.view.requests.filter((q) => !q.open) : []));
const work = computed(() => [...open.value.map((q) => ({ q, k: `q-${q.sid}` })), ...props.view.unlistedRows.map((r) => ({ r, k: `r-${r.sid}` }))]);
// Tek iş fazlaysa "1 iş daha" yerine kendisi yazılır.
const shown = computed(() => (all.value || work.value.length <= FEW + 1 ? work.value : work.value.slice(0, FEW)));
const said = (q) => REQUEST_REASONS[q.reason] ?? 'İstek';
/** Adı olmayan ya da adaş öğrenci numarasından ayırt edilir. */
const who = (q) => [maskNo(q.no), time(q.at)].filter(Boolean).join(' · ');

/** Basılan düğme satırıyla birlikte kalkınca odak kartın başlığına, kart da kalktıysa sayfanınkine geçer. */
const home = () => (document.getElementById('beklenen') ?? document.querySelector('#main h1'))?.focus({ preventScroll: true });
async function add(rows) {
  await addStudents(props.event, rows);
  await nextTick();
  if (document.activeElement === document.body) home();
}
const list = ref(null);
async function showAll() {
  all.value = true;
  await nextTick();
  list.value.children[FEW].querySelector('button')?.focus({ preventScroll: true });
}
async function addAll() {
  const rows = props.view.unlistedRows;
  const yes = await ask({ title: `${rows.length} öğrenci derse eklensin mi?`, text: 'Dersin öğrenci listesine girerler, bu yoklamaları ve sonrakiler sayılır.', yes: 'Hepsini ekle' });
  if (yes) add(rows);
}
</script>

<template>
  <section class="card">
    <div class="card-h">
      <h2 id="beklenen" tabindex="-1">{{ work.length ? 'Senden beklenen' : 'Açık istek kalmadı' }}</h2>
      <button v-if="can && view.unlistedRows.length > 2" type="button" class="lbtn" @click="addAll">{{ view.unlistedRows.length }} kişiyi derse ekle</button>
    </div>
    <ul v-if="work.length" ref="list" class="rows">
      <li v-for="{ q, r, k } in shown" :key="k" :class="{ ask: q }">
        <Avatar :name="(q ?? r).name" />
        <div class="what">
          <b>{{ (q ?? r).name }}</b>
          <template v-if="q">
            <small class="say">{{ said(q) }}</small>
            <small class="num">{{ who(q) }}</small>
            <small v-if="q.note">“{{ q.note }}”</small>
          </template>
          <template v-else>
            <small class="say">Listede yok</small>
            <small class="num">{{ [maskNo(r.no), howText(r)].filter(Boolean).join(' · ') }}</small>
          </template>
        </div>
        <div v-if="can && q" class="do">
          <button v-if="q.row && q.row.status !== 'unlisted'" type="button" class="btn blue xs" :aria-label="`${q.name}: düzelt`" @click="emit('fix', q.sid)">Düzelt</button>
          <button type="button" class="btn ghost xs" :aria-label="`${q.name}: isteği kapat`" @click="closeLater(event.id, q, $event.detail === 0 ? home : null)">Kapat</button>
        </div>
        <div v-else-if="can" class="do">
          <button type="button" class="btn dark xs" :aria-busy="isAdding(event.id, r.sid)" :aria-label="`${r.name}: derse ekle`" @click="add([r])">{{ isAdding(event.id, r.sid) ? 'Ekleniyor' : 'Derse ekle' }}</button>
        </div>
      </li>
    </ul>
    <button v-if="shown.length < work.length" type="button" class="lbtn more" @click="showAll">{{ work.length - shown.length }} kişi daha<Icon name="down" small /></button>
    <template v-if="past.length">
      <button type="button" class="lbtn more" :aria-expanded="old" @click="old = !old">Kapanan {{ past.length }} istek<Icon name="down" small :class="{ up: old }" /></button>
      <ul v-if="old" class="rows">
        <li v-for="q in past" :key="q.sid">
          <Avatar :name="q.name" />
          <div class="what"><b>{{ q.name }}</b><small class="say">{{ said(q) }}</small><small class="num">{{ who(q) }}</small><small v-if="q.note">“{{ q.note }}”</small></div>
          <span class="chip">{{ q.status === 'fixed' ? 'Düzeltildi' : 'Kapatıldı' }}</span>
        </li>
      </ul>
    </template>
  </section>
</template>

<style scoped>
.rows > li{flex-wrap:wrap;align-items:flex-start;padding:12px 0}
.rows > li:first-child{padding-top:2px}
.rows > li:last-child{padding-bottom:0}
.what{flex:1 1 140px;min-width:0;overflow-wrap:anywhere}
.what .say{color:var(--ink-2)}
.do{display:flex;gap:6px;margin-top:3px}
/* dar kartta iki düğme yazının altına iner, yazıyla hizalı */
.card{container-type:inline-size}
@container (max-width:419px){
  .ask .what{flex-basis:calc(100% - 52px)}
  .ask .do{margin:-4px 0 0 52px}
}
@container (max-width:304px){
  .do{margin:-4px 0 0 52px}
  .card-h .lbtn{margin-left:-12px}
}
.more{margin:8px 0 0 -12px}
.more .i{transition:transform .2s}
.up{transform:rotate(180deg)}
@media (max-width:760px){
  .btn.xs{min-height:44px;padding:0 16px}
}
</style>
