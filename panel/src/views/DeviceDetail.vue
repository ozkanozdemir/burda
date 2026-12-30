<script setup>
// Cihaz ayrıntısı (PROJE.md §3.5): nerede, hangi derslerde kullanıldı, sorun olunca ne yapılır. Kaybolan cihaz için Devre dışı
// bırak, bulunan ya da şüpheli cihaz için Anahtarı yenile (USB ile yeniden kurulum).
import { computed, onUnmounted, ref, watch } from 'vue';
import { useRoute } from 'vue-router';
import Chip from '../components/Chip.vue';
import Icon from '../components/Icon.vue';
import PageHead from '../components/PageHead.vue';
import Skel from '../components/Skel.vue';
import StateCard from '../components/StateCard.vue';
import { disableDevice, memberNames, watchDevice, watchDeviceEvents, watchEvent } from '../data.js';
import { ago, dayMonth, deviceState, errorText, lessonCode, lessonName, range, relDay, roomOf } from '../format.js';
import { phase, phaseWord } from '../attendance.js';
import { reached } from '../requests.js';
import { ask, now, offlineSince, toast, toHead } from '../ui.js';

const id = useRoute().params.id;
const back = { to: '/cihazlar', label: 'Cihazlar' };
const device = ref(undefined);
const error = ref('');
const used = ref(null); // yüklendiği oturumlar, yenisi önce
const usedError = ref('');
let offs = [];
const start = () => {
  offs.forEach((f) => f());
  error.value = usedError.value = '';
  offs = [
    watchDevice(id, (d) => ((device.value = d), (error.value = '')), (e) => (error.value = errorText(e, 'Cihaz yüklenemedi'))),
    watchDeviceEvents(id, (v) => ((used.value = v), (usedError.value = '')), (e) => (usedError.value = errorText(e, 'Dersler yüklenemedi'))),
  ];
};
start();

const event = ref(undefined);
const by = ref('');
let offEvent;
watch(
  () => device.value?.eventId,
  (eid) => {
    offEvent?.();
    event.value = undefined;
    if (eid) offEvent = watchEvent(eid, (e) => (event.value = e), (e) => e.code === 'unavailable' || (event.value = null));
  },
);
watch(
  () => event.value?.devicesLoadedBy,
  async (uid) => (by.value = uid ? ((await memberNames([uid]))[uid] ?? '') : ''),
);
onUnmounted(() => {
  offs.forEach((f) => f());
  offEvent?.();
});

const name = computed(() => device.value?.ssid ?? device.value?.name ?? 'Cihaz');
const state = computed(() => device.value && deviceState(device.value, event.value, event.value && phase(event.value, now.value)));
const off = computed(() => state.value?.key === 'off');
const live = computed(() => state.value?.key === 'live');
// Devre dışı kalınca basılan düğme kalkar, odak kaybolmasın.
watch(off, (v) => v && document.activeElement === document.body && toHead(), { flush: 'post' });
const facts = computed(() => {
  const d = device.value;
  return [
    used.value?.length && [used.value.length, 'yüklendiği ders'],
    d.eventLoadedAt && [ago(d.eventLoadedAt, now.value), 'son yükleme'],
    d.provisionedAt && [dayMonth(d.provisionedAt), 'kurulum'],
    d.keyVersion && [d.keyVersion, 'anahtar sürümü'],
  ].filter(Boolean);
});
// Yazılım ve son görülme yalnız internete çıkabilmiş cihazdan gelir.
const extra = computed(() => {
  const d = device.value;
  return [d.fw && `Yazılım ${d.fw}`, d.lastSeenAt && `internete son çıkışı ${ago(d.lastSeenAt, now.value)}`].filter(Boolean).join(' · ');
});
const renew = computed(() => ({ path: '/cihazlar/ekle', query: { yenile: id } }));

// Üstteki ders listede yinelenmez.
const SHORT = 5;
const all = ref(false);
const past = computed(() => (used.value ?? []).filter((e) => e.id !== device.value?.eventId));
const rows = computed(() => (all.value ? past.value : past.value.slice(0, SHORT)));
const result = (e) => {
  const c = e.counts;
  const total = c ? c.present + c.late + c.absent + c.excused : 0;
  return total && phaseWord(e, now.value).text === 'Bitti' ? { came: c.present + c.late, total } : null;
};

const steps = computed(() =>
  off.value
    ? [
        ['Cihazı bul', `${by.value ? `En son ${by.value} yükledi, ona sor. ` : ''}Bulunmazsa böyle kalsın, yoklama alamaz.`],
        ['Kartı USB ile bağla', 'Bu bilgisayara tak ve anahtarını yenile. Numarası aynı kalır.'],
        ['Dersi yeniden yüklet', 'Öğretmen uygulamada Cihaza yükle ile dersini yükler, cihaz yeniden çalışır.'],
      ]
    : [
        ['Açık mı, bak', `Telefonunun WiFi listesinde ${name.value} görünüyorsa cihaz çalışıyor. Görünmüyorsa kabloyu ve güç bankasını değiştir.`],
        ['Dersi yeniden yüklet', "Öğretmen uygulamada Cihaza yükle'ye dokunur. Cihazın saati de yüklemeyle kurulur."],
        ['Yine olmazsa anahtarı yenile', 'Kartı USB ile bu bilgisayara bağla. Birkaç saniye sürer.'],
      ],
);

const busy = ref(false);
const slow = ref(false); // sunucudan cevap gelmiyor, yazım sırada
async function disable() {
  if (busy.value) return;
  if (offlineSince.value) return toast('İnternet yok. Bağlantı gelince devre dışı bırak.', { tone: 'bad' });
  const first = live.value ? `Cihaz şu an ${lessonCode(event.value)} dersinde: bundan sonra yoklama veren öğrencinin kaydı reddedilir. ` : 'Bundan sonra bu cihazdan alınan makbuzlar reddedilir. ';
  if (!(await ask({ title: `${name.value} devre dışı kalsın mı?`, text: `${first}Öğrencilerin daha önce aldıkları geçerli kalır. Yeniden açmak için kartı USB ile bağlayıp anahtarını yenilemen gerekir.`, yes: 'Devre dışı bırak', danger: true }))) return;
  busy.value = true;
  try {
    const write = disableDevice(id);
    slow.value = !(await reached(write, () => {}));
    await write;
    toast(`${name.value} devre dışı`);
  } catch (e) {
    toast(errorText(e, 'Devre dışı bırakılamadı'), { tone: 'bad' });
  } finally {
    busy.value = slow.value = false;
  }
}
</script>

<template>
  <PageHead :title="device ? name : device === null ? 'Cihaz bulunamadı' : 'Cihaz'" :back="back" />

  <StateCard v-if="error" title="Cihaz yüklenemedi" :text="error" error :retry="start" />
  <StateCard v-else-if="device === null" icon="device" title="Bu cihaz kayıtlı değil" text="Bağlantı eski olabilir. Kurumunun bütün cihazları listede."><RouterLink class="btn blue sm" to="/cihazlar">Cihazlara dön</RouterLink></StateCard>
  <div v-else-if="!device" class="formgrid"><Skel :h="300" /><Skel title :rows="3" /></div>

  <div v-else class="formgrid">
    <div class="col">
      <section class="dcard">
        <div class="hero">
          <div class="grow">
            <span v-if="state" class="dpill"><i :class="['d', { on: live, red: off }]" />{{ state.text }}</span>
            <h2>{{ state?.place ?? ' ' }}</h2>
            <template v-if="off">
              <p class="txt">{{ device.disabledAt ? `${ago(device.disabledAt, now)} devre dışı bırakıldı.` : '' }} Bundan sonra verdiği makbuzlar reddedilir. Öncekiler, anahtarı yenilenene kadar geçerli.</p>
              <RouterLink class="btn blue" :to="renew"><Icon name="key" />Anahtarı yenile ve aç</RouterLink>
            </template>
            <p v-else-if="state?.key === 'new'" class="txt">Öğretmen dersten önce uygulamada Cihaza yükle'ye dokunur ve bu cihazı seçer. Ders ve saat cihaza o an yazılır.</p>
            <template v-else-if="event">
              <p class="txt"><b>{{ lessonName(event) }}</b><br><span class="num">{{ lessonCode(event) }} · {{ relDay(event.startAt, now) }} {{ range(event) }}</span></p>
              <p v-if="by" class="meta">Yükleyen {{ by }}</p>
              <RouterLink class="btn ghost" :to="`/oturum/${event.id}`">Yoklama listesi<Icon name="chev" small /></RouterLink>
            </template>
            <p v-else-if="event === null" class="txt">Öğretmen yeni ders yükleyince burada görünür.</p>
          </div>
          <svg :class="['art', { gone: off }]" aria-hidden="true"><use href="#dev" /></svg>
        </div>
        <hr>
        <dl class="vals">
          <div v-for="[v, label] in facts" :key="label"><dt>{{ label }}</dt><dd class="num">{{ v }}</dd></div>
        </dl>
        <p v-if="extra" class="meta num">{{ extra }}</p>
      </section>

      <section v-if="usedError || !used || past.length" class="card">
        <div class="card-h"><h2>Önceki dersler</h2></div>
        <div v-if="usedError" class="box bad" role="alert"><Icon name="alert" /><span class="grow">{{ usedError }}</span><button type="button" class="lbtn" @click="start">Tekrar dene</button></div>
        <Skel v-else-if="!used" bare :rows="3" />
        <ul v-else class="rows">
          <li v-for="e in rows" :key="e.id">
            <RouterLink :to="`/oturum/${e.id}`">
              <span class="day"><b>{{ relDay(e.startAt, now) }}</b><small class="num">{{ range(e) }}</small></span>
              <span class="grow"><b class="cut">{{ lessonName(e) }}</b><small class="cut">{{ [lessonCode(e), roomOf(e), e.kind === 'makeup' ? 'telafi' : ''].filter(Boolean).join(' · ') }}</small></span>
              <span v-if="result(e)" class="res num"><b>{{ result(e).came }}</b> / {{ result(e).total }}<span class="sr"> geldi</span></span>
              <Chip v-else :w="phaseWord(e, now)" />
              <Icon name="chev" small />
            </RouterLink>
          </li>
        </ul>
        <button v-if="past.length > SHORT" type="button" class="btn soft sm wide more" @click="all = !all">{{ all ? 'Daha az göster' : `Tümünü göster (${past.length})` }}</button>
      </section>
    </div>

    <div class="col">
      <section class="card">
        <div class="card-h"><h2>{{ off ? 'Yeniden kullanmak için' : 'Sorun olunca' }}</h2></div>
        <ol class="steps">
          <li v-for="([t, x], i) in steps" :key="t"><span class="k num" aria-hidden="true">{{ i + 1 }}</span><div><b>{{ t }}</b><p>{{ x }}</p></div></li>
        </ol>
      </section>
      <section v-if="!off" class="card acts">
        <div>
          <h2 class="h">Anahtarı yenile</h2>
          <p>Kopyalandığından şüpheleniyorsan. Öğrencilerin bu cihazdan alıp henüz göndermediği makbuzlar reddedilir.</p>
          <RouterLink class="btn soft sm" :to="renew"><Icon name="usb" small />Anahtarı yenile</RouterLink>
        </div>
        <div>
          <h2 class="h">Kayboldu ya da çalındı</h2>
          <p>Bundan sonra verdiği makbuzlar reddedilir. Öncekiler geçerli kalır.</p>
          <button type="button" class="btn redsoft sm" :aria-busy="busy" @click="disable">{{ busy ? 'Kapatılıyor' : 'Devre dışı bırak' }}</button>
          <div v-if="slow" class="box warn slow" role="status"><Icon name="alert" /><span>Sunucudan cevap gelmiyor. Bağlantı gelince cihaz devre dışı kalır, bu sayfayı kapatma.</span></div>
        </div>
      </section>
    </div>
  </div>
</template>

<style scoped>
.col{display:flex;flex-direction:column;gap:18px;min-width:0}
.dcard{display:flex;flex-direction:column;gap:18px}
.hero{display:flex;align-items:center;gap:20px}
.hero .grow{display:flex;flex-direction:column;align-items:flex-start;gap:8px}
.dpill .d.red{background:var(--dark-bad)}
.hero h2{font-size:36px;letter-spacing:-.04em;line-height:1.08}
.hero .txt b{font-size:17px;font-weight:800;color:#fff}
.hero .btn{margin-top:8px}
.art{width:176px;height:176px;flex:none;margin:-14px -4px -14px 0}
.art.gone{opacity:.45;filter:grayscale(1)}
.vals{display:flex;flex-wrap:wrap;gap:14px 48px}
.vals div{display:flex;flex-direction:column-reverse}
.vals dt{font-size:13px;font-weight:600;color:var(--dark-muted)}
.vals dd{font-size:23px;font-weight:800;letter-spacing:-.035em;line-height:1.2}

.rows > li{padding:0}
.rows a{display:flex;align-items:center;gap:14px;flex:1;min-width:0;min-height:62px;margin:0 -12px;padding:9px 12px;border-radius:16px;color:inherit;text-decoration:none}
.rows a:hover{background:var(--soft)}
.rows a > .i{color:var(--muted)}
.day{width:96px;flex:none}
.res{font-size:14px;font-weight:700;color:var(--muted)}
.res b{display:inline;font-size:17px;font-weight:800;color:var(--ink)}
.more{margin-top:10px}

.steps{display:flex;flex-direction:column;gap:16px}
.steps li{display:flex;gap:14px}
.steps b{font-weight:800}
.steps p,.acts p{margin-top:2px;font-size:13.5px;font-weight:600;color:var(--muted)}
.k{display:grid;place-items:center;width:32px;height:32px;flex:none;border-radius:50%;background:var(--brand-s);color:var(--brand-d);font-size:14px;font-weight:800}
.acts{display:flex;flex-direction:column;gap:18px}
.acts > div + div{padding-top:18px;border-top:1px solid var(--line)}
.acts .btn,.slow{margin-top:12px}

@media (max-width:1180px){
  .vals{gap:14px 20px}
  .vals dd{font-size:21px}
}
@media (max-width:760px){
  .hero{align-items:flex-start;gap:0}
  .hero h2{font-size:29px}
  .art{width:104px;height:104px;margin:-14px -10px 0 -20px}
  .vals{display:grid;grid-template-columns:repeat(2,minmax(0,1fr))}
  .vals dd{font-size:20px}
  .day{width:78px}
  .day small{font-size:12px}
  .rows a{gap:10px}
}
</style>
