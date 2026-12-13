<script setup>
// Cihazlar (PROJE.md §3.5, kurum yöneticisi): numaralı cihazlar (burda-###, K7), yükledikleri son ders ve anahtar sürümü.
// Cihaz sınıfa bağlı değildir; öğretmen IT'den alır, dersten önce kendi telefonundan yükler. Cihaz internete çıkmadığı için
// durumu ancak yükleme anında gelir.
import { computed, onUnmounted, ref, watch } from 'vue';
import Icon from '../components/Icon.vue';
import { session } from '../session.js';
import { watchDevices, watchEvent, watchNetwork } from '../data.js';
import { ago, ms, phase, range, dayMonth } from '../format.js';

const devices = ref([]);
const network = ref(null);
const events = ref({});
const offs = [watchDevices((v) => (devices.value = v)), watchNetwork((v) => (network.value = v))];
const evOffs = new Map();
watch(devices, (list) => {
  const ids = new Set(list.map((d) => d.eventId).filter(Boolean));
  for (const [id, off] of evOffs) if (!ids.has(id)) (off(), evOffs.delete(id));
  for (const id of ids) if (!evOffs.has(id)) evOffs.set(id, watchEvent(id, (e) => (events.value = { ...events.value, [id]: e }), () => {}));
});
onUnmounted(() => {
  offs.forEach((f) => f());
  evOffs.forEach((f) => f());
});
const now = ref(Date.now());
const tick = setInterval(() => (now.value = Date.now()), 30_000);
onUnmounted(() => clearInterval(tick));

const filter = ref('all');
const state = (d) => {
  if (d.enabled === false) return 'off';
  const e = events.value[d.eventId];
  if (e && e.status !== 'cancelled' && phase(e, now.value) === 'live') return 'live';
  return 'ready';
};
const CHIP = { off: ['chip bad', 'Devre dışı'], live: ['chip blue live', 'Derste'], ready: ['chip ok', 'Hazır'] };
const shown = computed(() => devices.value.filter((d) => filter.value === 'all' || (filter.value === 'off' ? state(d) === 'off' : state(d) !== 'off')));
const live = computed(() => devices.value.filter((d) => state(d) === 'live').length);
const off = computed(() => devices.value.filter((d) => state(d) === 'off').length);
const lastSync = computed(() => devices.value.map((d) => ms(d.provisionedAt) ?? 0).reduce((a, b) => Math.max(a, b), 0));
</script>

<template>
  <div class="ptop">
    <div class="t"><h3>Cihazlar</h3><span>{{ devices.length }} cihaz<template v-if="live"> · {{ live }}'i derste</template><template v-if="off"> · {{ off }}'i devre dışı</template></span></div>
    <div class="seg"><button :aria-pressed="filter === 'all'" @click="filter = 'all'">Tümü</button><button :aria-pressed="filter === 'on'" @click="filter = 'on'">Kullanımda</button><button :aria-pressed="filter === 'off'" @click="filter = 'off'">Devre dışı</button></div>
    <RouterLink v-if="session.instAdmin" class="btn blue sm" to="/cihazlar/ekle"><Icon name="plus" small />Cihaz ekle</RouterLink>
  </div>

  <div class="card netbar">
    <span class="ic"><Icon name="wifi" /></span>
    <div class="tx"><b>Cihaz ağı</b><span>Her cihazın ağ adı ve WPA2 şifresi öğrenci ve öğretmen uygulamalarına iner. Uygulama sınıftaki cihaza bu bilgilerle bağlanır; öğrenci listesi cihaza inmez.</span></div>
    <div class="kv3">
      <div><small>Ağ adı</small><b>burda-numara</b></div>
      <div><small>Şifre</small><b>•••••••• · cihaz başına sabit</b></div>
      <div><small>Uygulamalara inen</small><b class="num">{{ network?.aps?.length ?? 0 }} ağ</b></div>
    </div>
  </div>

  <div class="dgrid">
    <article v-for="d in shown" :key="d.id" class="dcard2">
      <div class="h">
        <span class="pic"><Icon name="device" /></span>
        <span :class="CHIP[state(d)][0]"><span class="d"></span>{{ CHIP[state(d)][1] }}</span>
      </div>
      <div>
        <h4 class="num">{{ d.ssid ?? d.name ?? d.id }}</h4>
        <p class="room">
          <template v-if="events[d.eventId]">{{ String(events[d.eventId].title ?? '').split(' · ')[0] }} · {{ dayMonth(events[d.eventId].startAt) }} <span class="num">{{ range(events[d.eventId]) }}</span></template>
          <template v-else>Henüz ders yüklenmedi</template>
        </p>
      </div>
      <div class="kv">
        <div><small>Numara</small><b class="num">{{ d.no ?? '—' }}</b></div>
        <div><small>Anahtar</small><b class="num">kv {{ d.keyVersion ?? '—' }}</b></div>
        <div><small>Son yükleme</small><b class="num">{{ ago(d.eventLoadedAt, now) }}</b></div>
        <div><small>Son görülme</small><b class="num">{{ d.lastSeenAt ? ago(d.lastSeenAt, now) : 'internetsiz' }}</b></div>
      </div>
      <div class="ft"><span class="num">{{ d.fw ? `v${d.fw}` : d.id }}</span><RouterLink :to="`/cihazlar/${d.id}`">Ayrıntı</RouterLink></div>
    </article>
    <RouterLink v-if="session.instAdmin" class="dadd" to="/cihazlar/ekle">
      <span class="pl"><Icon name="plus" /></span>
      <b>Cihaz ekle</b>
      <span>USB ile bağlayın, IT numarasını yazın. Ağ adı numaradan verilir, anahtarı cihaz üretir.</span>
    </RouterLink>
  </div>
  <p v-if="!devices.length" class="empty">Henüz cihaz yok.<template v-if="lastSync"> </template></p>
</template>
