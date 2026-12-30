<script setup>
// Cihazlar (PROJE.md §3.5, kurum yöneticisi): hangi cihaz nerede. Cihaz sınıfa bağlı değildir (K7) ve internete çıkmaz;
// bilinen tek şey öğretmenin telefonundan yaptığı son yüklemedir. Ekran yalnız onu ve saatini söyler.
import { computed, onUnmounted, ref, watch, watchEffect } from 'vue';
import Chip from '../components/Chip.vue';
import Icon from '../components/Icon.vue';
import PageHead from '../components/PageHead.vue';
import SearchBox from '../components/SearchBox.vue';
import Seg from '../components/Seg.vue';
import StateCard from '../components/StateCard.vue';
import { memberNames, watchDevices, watchEvent, watchNetwork } from '../data.js';
import { ago, deviceState, errorText, lessonCode, lessonName, matches, personWords, range, relDay, roomOf } from '../format.js';
import { phase } from '../attendance.js';
import { now, toSearch } from '../ui.js';

const devices = ref(null);
const network = ref(null);
const events = ref({}); // oturum kimliği → belge, yoksa null
const names = ref({}); // yükleyen öğretmenlerin adları
const error = ref('');

let offDevices;
const start = () => {
  offDevices?.();
  error.value = '';
  offDevices = watchDevices((v) => ((devices.value = v), (error.value = '')), (e) => (error.value = errorText(e, 'Cihazlar yüklenemedi')));
};
start();
const offNetwork = watchNetwork((v) => (network.value = v));
const evOffs = new Map();
watch(devices, (list) => {
  const ids = new Set(list.map((d) => d.eventId).filter(Boolean));
  for (const [id, off] of evOffs) if (!ids.has(id)) (off(), evOffs.delete(id));
  const put = (id, e) => (events.value = { ...events.value, [id]: e });
  // Sunucuya ulaşılamıyorsa cihazın nerede olduğu bilinmiyor; cevap gelene kadar iskelet kalır.
  for (const id of ids) if (!evOffs.has(id)) evOffs.set(id, watchEvent(id, (e) => put(id, e), (e) => e.code === 'unavailable' || put(id, null)));
});
watch(events, async (all) => {
  const uids = [...new Set(Object.values(all).map((e) => e?.devicesLoadedBy))].filter((u) => u && !(u in names.value));
  for (const u of uids) names.value[u] = '';
  if (uids.length) names.value = { ...names.value, ...(await memberNames(uids)) };
});
onUnmounted(() => {
  offDevices();
  offNetwork();
  evOffs.forEach((f) => f());
});

const ORDER = ['live', 'soon', 'idle', 'new', 'off'];
const cards = computed(() =>
  (devices.value ?? [])
    .map((d) => {
      const e = d.eventId ? events.value[d.eventId] : null;
      return { d, e, s: deviceState(d, e, e && phase(e, now.value)), by: personWords(names.value[e?.devicesLoadedBy]).join(' ') };
    })
    // Derstekiler önde; aynı hâldekiler numara sırasında (watchDevices).
    .sort((a, b) => ORDER.indexOf(a.s?.key ?? 'idle') - ORDER.indexOf(b.s?.key ?? 'idle')),
);
const count = (key) => cards.value.filter((c) => c.s?.key === key).length;
const sub = computed(() => {
  if (!devices.value?.length) return '';
  const part = (key, word) => (count(key) ? `${count(key)} ${word}` : '');
  return [`${devices.value.length} cihaz`, part('live', 'derste'), part('soon', 'derse hazır'), part('off', 'devre dışı')].filter(Boolean).join(' · ');
});

const filter = ref('all');
const q = ref('');
const shown = computed(() =>
  cards.value.filter(
    ({ d, e, s, by }) =>
      (filter.value === 'all' || (filter.value === 'off') === (s?.key === 'off')) && matches(q.value, [d.ssid, d.no, e && lessonCode(e), e && lessonName(e), roomOf(e), by]),
  ),
);
// Kapatılan son devre dışı cihazdan sonra süzgeç görünmez; boş listede kalınmasın.
watch(() => count('off'), (n) => n || (filter.value = 'all'));

// Ekle karosu son satırın boşluğunu doldurur: cihazlar satırı tam dolduruyorsa ince bir şerit olur.
const grid = ref(null);
const cols = ref(1);
const ro = new ResizeObserver(() => (cols.value = grid.value ? getComputedStyle(grid.value).gridTemplateColumns.split(' ').length : 1));
watchEffect(() => (ro.disconnect(), grid.value && ro.observe(grid.value)), { flush: 'post' });
onUnmounted(() => ro.disconnect());
const span = computed(() => (shown.value.length < cols.value ? 1 : cols.value - (shown.value.length % cols.value)));

const no = (d) => (d.no ? String(d.no).padStart(3, '0') : '—');
const when = (e) => `${relDay(e.startAt, now.value)} ${range(e)}`;
</script>

<template>
  <PageHead title="Cihazlar" :sub="sub">
    <Seg v-if="count('off')" v-model="filter" label="Süzgeç" :items="[{ v: 'all', label: 'Tümü' }, { v: 'on', label: 'Kullanımda' }, { v: 'off', label: 'Devre dışı' }]" />
    <RouterLink v-if="devices?.length" class="btn blue sm top-add" to="/cihazlar/ekle"><Icon name="plus" small />Cihaz ekle</RouterLink>
  </PageHead>

  <StateCard v-if="error" title="Cihazlar yüklenemedi" :text="error" error :retry="start" />

  <div v-else-if="!devices" class="devs" role="status">
    <span class="sr">Yükleniyor</span>
    <div v-for="n in 4" :key="n" class="dev skw"><i class="sk" style="width: 88px; height: 26px; border-radius: 99px" /><i class="sk" style="width: 60%; height: 44px" /><i class="sk" style="width: 45%" /><i class="sk" style="width: 70%" /></div>
  </div>

  <StateCard v-else-if="!devices.length" title="Henüz cihaz yok" text="Kartı USB ile bu bilgisayara bağla, bir numara ver. Birkaç saniyede derse hazır olur; öğretmen dersini kendi telefonundan yükler.">
    <template #art><svg class="art" aria-hidden="true"><use href="#dev" /></svg></template>
    <RouterLink class="btn blue" to="/cihazlar/ekle"><Icon name="usb" />İlk cihazı ekle</RouterLink>
  </StateCard>

  <template v-else>
    <section class="card net">
      <span class="disc"><Icon name="wifi" /></span>
      <div class="grow">
        <h2 class="h">Cihaz ağı</h2>
        <p>Her cihaz kendi WiFi ağını açar. Uygulama ağın adını ve şifresini bilir, yanındaki cihaza kendisi bağlanır.</p>
      </div>
      <dl>
        <div><dt>Ağ adı</dt><dd>burda-numara</dd></div>
        <div><dt>Şifre</dt><dd><span aria-hidden="true">••••••••</span><span class="sr">Gizli.</span><small>cihaza özel, dönem değişse de aynı</small></dd></div>
        <div v-if="network"><dt>Uygulamalara inen</dt><dd class="num">{{ network.aps?.length ?? 0 }} ağ</dd></div>
      </dl>
    </section>

    <SearchBox v-if="devices.length > 8" v-model="q" placeholder="Numara, ders, sınıf ya da öğretmen" />

    <ul v-if="shown.length" ref="grid" class="devs">
      <li v-for="{ d, e, s, by } in shown" :key="d.id">
        <RouterLink :class="['dev', s?.key]" :to="`/cihazlar/${d.id}`">
          <span class="top"><Chip v-if="s" :w="s" /><i v-else class="sk" style="width: 74px; height: 26px" /><svg class="art" aria-hidden="true"><use href="#dev" /></svg></span>
          <h2 class="no num"><small>burda-</small>{{ no(d) }}</h2>
          <span class="where">
            <b>{{ s?.place ?? ' ' }}</b>
            <span v-if="s?.key === 'off'">{{ d.disabledAt ? `${ago(d.disabledAt, now)} devre dışı bırakıldı` : 'Anahtarı yenilenince yeniden açılır' }}</span>
            <span v-else-if="s?.key === 'new'">İlk dersi öğretmen yükleyecek</span>
            <template v-else-if="e"><span class="cut">{{ lessonName(e) }}</span><span class="num">{{ lessonCode(e) }} · {{ when(e) }}</span></template>
          </span>
          <span class="foot">
            <span class="grow cut">{{ d.eventLoadedAt ? `${ago(d.eventLoadedAt, now)} yüklendi` : d.provisionedAt ? `${ago(d.provisionedAt, now)} kuruldu` : '' }}<template v-if="by"> · {{ by }}</template></span>
            <Icon name="chev" small />
          </span>
        </RouterLink>
      </li>
      <li v-if="!q && filter !== 'off'" :style="{ gridColumn: `span ${span}` }">
        <RouterLink :class="['add', { bar: span > 1 && span === cols }]" to="/cihazlar/ekle">
          <span class="disc"><Icon name="plus" /></span>
          <span class="t"><b>Cihaz ekle</b>Kartı USB ile bağla, numarasını ver.</span>
        </RouterLink>
      </li>
    </ul>
    <StateCard v-else icon="search" title="Bu aramaya uyan cihaz yok" text="Etiketteki numarayı ya da dersin kodunu dene."><button type="button" class="btn ghost sm" @click="((q = ''), (filter = 'all'), toSearch($event))">Aramayı temizle</button></StateCard>
  </template>
</template>

<style scoped>
.net{display:flex;align-items:center;gap:16px;padding:18px 22px}
.net p{max-width:52ch;margin-top:2px;font-size:13.5px;font-weight:600;color:var(--muted)}
.net dl{display:flex;gap:28px}
.net dt{font-size:12.5px;font-weight:700;color:var(--muted)}
.net dd{font-size:15px;font-weight:800}
.net dd small{display:block;font-size:12.5px;font-weight:600;color:var(--muted)}

.devs{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,262px),1fr));gap:18px}
.devs > li{display:flex;min-width:0}
.devs > li:only-child{max-width:460px}
.dev,.add{display:flex;flex-direction:column;flex:1;min-width:0;min-height:252px;padding:20px 22px 16px;border-radius:28px;text-decoration:none;transition:transform .25s var(--ease),box-shadow .25s}
.dev{background:#fff;color:var(--ink);box-shadow:var(--shadow)}
a.dev:hover{transform:translateY(-3px);box-shadow:var(--shadow-up)}
.top{display:flex;align-items:flex-start;justify-content:space-between;min-height:78px}
.art{width:92px;height:92px;margin:-12px -8px -8px 0;flex:none}
.no{font-size:52px;font-weight:800;letter-spacing:-.055em;line-height:1}
.no small{margin-right:1px;font-size:19px;letter-spacing:-.02em;color:var(--muted)}
.where{display:flex;flex-direction:column;margin-top:12px;font-size:13.5px;font-weight:600;color:var(--muted)}
.where b{font-size:17px;font-weight:800;letter-spacing:-.015em;color:var(--ink)}
.foot{display:flex;align-items:center;gap:8px;margin-top:auto;padding-top:14px;font-size:13px;font-weight:700;color:var(--ink-2)}
/* derste: şimdi */
.dev.live{background:var(--hero);color:#fff;box-shadow:0 20px 36px -20px rgba(36,102,245,.85)}
.dev.live .chip{background:#fff}
.dev.live :is(.no small,.where,.where b,.foot){color:#fff}
.dev.off .no{color:var(--muted)}
.dev.off .art{opacity:.55;filter:grayscale(1)}
.add{align-items:center;justify-content:center;gap:4px;text-align:center;color:var(--ink);box-shadow:inset 0 0 0 2px var(--line-2);background:rgba(255,255,255,.45)}
.add:hover{background:#fff;box-shadow:inset 0 0 0 2px var(--brand)}
.add .disc{width:52px;height:52px;margin-bottom:8px;background:var(--brand);color:#fff}
.add b{display:block;font-size:17px;font-weight:800;color:var(--ink)}
.add .t{max-width:22ch;font-size:13.5px;font-weight:600;color:var(--muted)}
.add.bar{flex-direction:row;gap:14px;min-height:0;padding:20px 22px;text-align:left}
.add.bar .t{max-width:none}
.add.bar .disc{width:44px;height:44px;margin:0}
.state .art{width:128px;height:128px;margin:-10px 0 0 -14px}

@media (max-width:1180px){
  .net{flex-wrap:wrap}
  .net dl{flex-basis:100%;padding-left:60px}
}
@media (max-width:760px){
  .top-add{display:none}
  .net{order:1;align-items:flex-start}
  .net dl{flex-direction:column;gap:0;padding-left:0}
  .net dl > div{display:flex;justify-content:space-between;gap:16px;padding:9px 0;border-top:1px solid var(--line)}
  .net dt{font-size:13.5px}
  .net dd{text-align:right}
  .dev,.add{min-height:0}
  .add{padding:22px}
}
</style>
