<script setup>
// Cihaz ayrıntısı (PROJE.md §3.5): numara, anahtar sürümü, son yüklenen ders; kaybolan cihaz için Devre dışı bırak ve
// bulunan ya da şüpheli cihaz için Anahtarı yenile (USB ile yeniden kurulum).
import { computed, onUnmounted, ref, watch } from 'vue';
import { useRoute } from 'vue-router';
import Icon from '../components/Icon.vue';
import { session } from '../session.js';
import { disableDevice, watchDevice, watchEvent } from '../data.js';
import { ago, dayName, phase, range } from '../format.js';

const route = useRoute();
const device = ref(undefined);
const event = ref(null);
let offEvent = null;
const off = watchDevice(route.params.id, (d) => (device.value = d));
watch(
  () => device.value?.eventId,
  (id) => {
    offEvent?.();
    event.value = null;
    if (id) offEvent = watchEvent(id, (e) => (event.value = e), () => {});
  },
);
onUnmounted(() => {
  off();
  offEvent?.();
});

const disabled = computed(() => device.value?.enabled === false);
const busy = ref(false);
const error = ref('');
async function disable() {
  if (!confirm(`${device.value.ssid ?? device.value.id} devre dışı bırakılsın mı? Bu andan sonra verdiği makbuzlar reddedilir; öğrencilerin daha önce aldıkları geçerli kalır. Yeniden kullanmak için anahtarı USB ile yenilemek gerekir.`)) return;
  busy.value = true;
  error.value = '';
  try {
    await disableDevice(device.value.id);
  } catch (e) {
    error.value = `Olmadı (${e.code ?? e.message}).`;
  } finally {
    busy.value = false;
  }
}
</script>

<template>
  <RouterLink class="back" to="/cihazlar"><Icon name="back" small />Cihazlar</RouterLink>
  <div v-if="device === null" class="card"><p class="empty">Cihaz bulunamadı.</p></div>
  <template v-else-if="device">
    <div class="ptop">
      <div class="t"><h3 class="num">{{ device.ssid ?? device.id }}</h3><span>Kimlik <span class="num">{{ device.id }}</span><template v-if="device.provisionedAt"> · {{ ago(device.provisionedAt) }} kuruldu</template></span></div>
      <span v-if="disabled" class="chip bad"><span class="d"></span>Devre dışı</span>
      <span v-else-if="event && phase(event) === 'live'" class="chip blue live"><span class="d"></span>Derste</span>
      <span v-else class="chip ok"><span class="d"></span>Hazır</span>
    </div>
    <p v-if="error" class="err">{{ error }}</p>

    <div class="formgrid">
      <div class="colstack">
        <div class="card">
          <p v-if="disabled" class="pend"><Icon name="alert" /><span>Cihaz devre dışı ({{ ago(device.disabledAt) }}). Bu andan sonra verdiği makbuzlar reddedilir; öncekiler geçerli. Anahtar yenilenince yeniden kullanılır.</span></p>
          <p v-else class="pend"><Icon name="cloudoff" /><span>Cihaz internete çıkmaz. Öğretmen dersten önce kendi telefonundan yükler; öğrenciler makbuzlarını kendi telefonlarından gönderir.</span></p>
          <div class="facts">
            <div><b class="num">{{ device.no ?? '—' }}</b><span>IT numarası</span></div>
            <div><b class="num">kv {{ device.keyVersion ?? '—' }}</b><span>Anahtar sürümü</span></div>
            <div><b class="num">{{ ago(device.eventLoadedAt) }}</b><span>Son yükleme</span></div>
            <div><b class="num">{{ device.lastSeenAt ? ago(device.lastSeenAt) : '—' }}</b><span>Son görülme</span></div>
          </div>
        </div>
        <div class="card">
          <div class="card-h"><h4>Son yüklenen ders</h4><span class="chip">Cihazda</span></div>
          <ul v-if="event" class="tl">
            <li>
              <time>{{ dayName(event.startAt) }}<small class="num">{{ range(event) }}</small></time>
              <span>{{ String(event.title ?? '').split(' · ')[0] }}<small><span class="num">{{ String(event.courseId ?? '').toLocaleUpperCase('tr-TR') }}</span> · {{ event.roomId }} · {{ event.roster?.length ?? 0 }} öğrenci</small></span>
              <RouterLink class="lbtn" :to="`/oturum/${event.id}`">Yoklama</RouterLink>
            </li>
          </ul>
          <p v-else class="empty">Henüz ders yüklenmedi.</p>
          <p class="help">Cihaz tek oturum tutar; öğretmen yeni ders yükleyince öncekinin yerine geçer. Öğrenci listesi cihaza inmez.</p>
        </div>
        <template v-if="session.instAdmin">
          <div v-if="!disabled" class="card danger">
            <div><b>Cihazı devre dışı bırak</b><span>Kaybolan ya da çalınan cihaz için. Bu andan sonra verdiği makbuzlar reddedilir; öğrencilerin daha önce aldıkları geçerli kalır.</span></div>
            <button class="rmbtn" :disabled="busy" @click="disable">Devre dışı bırak</button>
          </div>
          <div class="card danger">
            <div><b>Anahtarı yenile</b><span>Cihaz bulunduysa ya da anahtarından şüphe varsa. USB ile bağlanır, yeni anahtar yazılır; eski anahtarla verilen makbuzlar reddedilir. Devre dışı cihaz böyle yeniden açılır.</span></div>
            <RouterLink class="rmbtn" style="display:inline-grid;place-items:center;text-decoration:none" :to="{ path: '/cihazlar/ekle', query: { yenile: device.id } }">Anahtarı yenile</RouterLink>
          </div>
        </template>
      </div>
      <aside class="prev">
        <small>Ne yapılmalı</small>
        <p class="big"><b class="num">{{ disabled ? 2 : 3 }}</b><span>adım</span></p>
        <ol v-if="disabled" class="fixes">
          <li>Cihazı bulun<span>Bulunamazsa devre dışı kalsın; makbuz veremez.</span></li>
          <li>Anahtarı yenileyin<span>USB ile bağlayıp yenileyin. Eski anahtarla verilen makbuzlar reddedilir.</span></li>
        </ol>
        <ol v-else class="fixes">
          <li>Etiketi kontrol edin<span>Etikette {{ device.ssid ?? 'cihazın ağ adı' }} yazmalı; uygulama bu ağa bağlanır.</span></li>
          <li>Dersten önce yükleyin<span>Öğretmen uygulamada Cihaza yükle ile dersi bu cihaza yükler. Saat de yüklemeyle kurulur.</span></li>
          <li>Kaybolursa devre dışı bırakın<span>Öğrencilerin daha önce aldığı makbuzlar geçerli kalır.</span></li>
        </ol>
        <div class="ssid"><Icon name="shield" /><span>Anahtar cihazda üretilir ve Firebase'de saklanır; panel görmez.</span></div>
      </aside>
    </div>
  </template>
</template>
