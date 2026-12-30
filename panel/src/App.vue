<script setup>
// Kabuk: geniş ekranda kenar çubuğu, dar ekranda ikon şeridi, telefonda altta yüzen koyu hap.
import { computed, nextTick, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import Avatar from './components/Avatar.vue';
import Icon from './components/Icon.vue';
import Modal from './components/Modal.vue';
import Overlay from './components/Overlay.vue';
import StateCard from './components/StateCard.vue';
import { session, logout, retrySession } from './session.js';
import { watchCourses, watchInstitution, watchRooms } from './data.js';
import { emulator } from './firebase.js';
import { courseCodes, roomCodes, time } from './format.js';
import { flushClosing } from './requests.js';
import { ask, askState, closeToast, offlineSince } from './ui.js';

const route = useRoute();
const router = useRouter();
// Kullanıcı yokken yalnız giriş çizilir: öteki sayfaların sorguları kurum ve kullanıcı ister.
const solo = computed(() => route.meta.solo || !session.user);
const instName = computed(() => session.instDoc?.name ?? '');
// Bu hesaba gösterecek sayfa henüz yok: boş sayfalar yerine nedeni söylenir.
const blocked = computed(() =>
  !session.inst
    ? { title: 'Hesabın bir kuruma bağlı değil', text: 'Sistem yöneticisinin Kurumlar sayfası henüz panelde yok. Bir kurumu yönetmek için o kurumun yöneticisi seni kullanıcı olarak eklemeli.' }
    : session.onlyAdvisor
      ? { title: 'Danışman ekranı henüz panelde yok', text: 'Hazır olunca danışmanı olduğun öğrencilerin devamı burada görünecek. Ders de veriyorsan kurum yöneticin sana öğretmen rolü eklemeli.' }
      : null,
);

const items = computed(() =>
  blocked.value ? [] : [
    { to: '/', name: 'today', label: 'Bugün', icon: 'home' },
    { to: '/etkinlikler', name: 'events', label: 'Etkinlikler', icon: 'cal' },
    { to: '/dersler', name: 'courses', label: 'Dersler', icon: 'book' },
    { to: '/cihazlar', name: 'devices', label: 'Cihazlar', icon: 'device', admin: true },
    { to: '/ayarlar', name: 'settings', label: 'Ayarlar', icon: 'gear', admin: true },
  ].filter((it) => !it.admin || session.instAdmin),
);
// Oturum üç yerden açılır; hangisinden gelindiyse o öğe seçili kalır.
const tab = computed(() => {
  if (route.name !== 'event') return route.meta.tab;
  const from = String(window.history.state?.back ?? '');
  return from === '/' ? 'today' : from.startsWith('/dersler') ? 'courses' : 'events';
});
const active = (it) => tab.value === it.name;

const me = ref(false);
async function out() {
  me.value = false;
  // Yarım kalan form sekme kapanırken uyarır; aynı uyarı burada sorulur, çünkü oturum kapanınca form da kapanır.
  const lose = !dispatchEvent(new Event('beforeunload', { cancelable: true }));
  const text = lose ? 'Bu sayfada kaydetmediğin değişiklikler silinir.' : 'Bu tarayıcıda panel kapanır; yeniden girmek için hesabınla giriş yaparsın.';
  if (!(await ask({ title: 'Çıkış yapılsın mı?', text, yes: 'Çıkış yap', danger: lose }))) return;
  closeToast(); // "Geri al" giriş ekranında kalmasın, yazım artık gönderiliyor
  await flushClosing();
  leaving = true;
  await logout();
}
// Oturum kapanınca (kendisi çıktı, başka sekmede çıktı ya da rolü alındı) girişe dönülür; girince kaldığı sayfa açılır.
let leaving = false;
watch(
  () => session.user,
  async (u, old) => {
    if (u || !old || route.meta.solo) return;
    const query = leaving ? {} : { r: route.fullPath, neden: 'kapandi' };
    leaving = false;
    askState.value?.resolve(false); // açık soru giriş formunun önünde kalmasın
    askState.value = null;
    await nextTick(); // önce sayfa kalksın: yarım formun "Sayfada kal" sorusu boş ekranda bırakmasın
    router.replace({ name: 'login', query });
  },
);

// Her ekranın kullandığı bilgiler canlı izlenir: derslerin kodları, sınıfların adları, kurumun kuralları (ör. düzeltme süresi).
let offs = [];
watch(
  () => session.inst,
  (inst) => {
    offs.forEach((f) => f());
    offs = !inst ? [] : [
      watchCourses((v) => v.forEach((c) => c.code && (courseCodes[c.id] = c.code)), () => {}),
      watchRooms((v) => v.forEach((r) => (roomCodes[r.id] = r.code || r.id)), () => {}),
      watchInstitution((v) => v && (session.instDoc = v), () => {}),
    ];
  },
  { immediate: true },
);

// Sayfa değişince klavye ve ekran okuyucu yeni sayfanın başlığından başlar. Aynı sayfada başka kayıt seçilince
// basılan kart yerinde duruyorsa odak onda kalır.
router.afterEach((to, from) => {
  if (!from.name || to.path === from.path) return;
  nextTick(() => {
    if (to.name === from.name && document.activeElement !== document.body) return;
    (document.querySelector('#main h1') ?? document.getElementById('main'))?.focus({ preventScroll: true });
  });
});
</script>

<template>
  <div v-if="!session.ready" class="solo-page">
    <StateCard v-if="session.failed" title="İnternet yok" text="Hesabın okunamadı. Bağlantı gelince panel kendiliğinden açılır." icon="wifioff" error :retry="retrySession" style="width: min(430px, 100%)" />
    <span v-else class="logo" style="font-size: 52px">burda</span>
  </div>
  <div v-else-if="solo" class="solo-page"><RouterView v-if="route.meta.solo" /></div>
  <div v-else class="shell">
    <a class="skip" href="#main" @click.prevent="$event.target.ownerDocument.getElementById('main').focus()">İçeriğe geç</a>
    <div class="topbar">
      <span class="logo">burda</span>
      <span class="tenant cut">{{ instName }}</span>
      <button type="button" aria-label="Hesabın" @click="me = true"><Avatar :name="session.name" :size="42" solid /></button>
    </div>
    <aside :class="['side', { none: !items.length }]">
      <span class="logo">burda</span>
      <p v-if="instName" class="tenant"><Icon name="school" small />{{ instName }}</p>
      <nav class="nav" aria-label="Sayfalar">
        <RouterLink v-for="it in items" :key="it.to" :to="it.to" :class="{ on: active(it) }" :aria-current="active(it) ? 'page' : undefined" :aria-label="it.label">
          <Icon :name="it.icon" />{{ it.label }}
        </RouterLink>
      </nav>
      <p v-if="emulator" class="emu">Deneme verisi · emulator</p>
      <button type="button" class="mebtn" :aria-label="`${session.name}, hesabın`" @click="me = true">
        <Avatar :name="session.name" :size="38" solid />
        <span class="grow"><b class="cut">{{ session.name }}</b><small class="cut">{{ session.roleText }}</small></span>
        <Icon name="chev" small />
      </button>
    </aside>
    <main id="main" class="main" tabindex="-1">
      <p v-if="offlineSince" class="offbar" role="status"><Icon name="wifioff" />İnternet yok. Ekrandaki bilgiler {{ time(offlineSince) }} itibarıyla; değişiklik yapmak için bağlantının gelmesini bekle.</p>
      <StateCard v-if="blocked" :title="blocked.title" :text="blocked.text" icon="shield"><button type="button" class="btn ghost sm" @click="out"><Icon name="logout" small />Çıkış yap</button></StateCard>
      <RouterView v-else />
    </main>
    <Modal v-if="me" title="Hesabın" @close="me = false">
      <div class="nm">
        <Avatar :name="session.name" :size="56" solid />
        <div class="grow"><b style="font-size: 18px">{{ session.name }}</b><small class="cut">{{ session.user.email }}</small></div>
      </div>
      <ul class="rows">
        <li><span class="disc soft"><Icon name="shield" /></span><div class="grow"><b>{{ session.roleText }}</b><small>Rolün panelde neyi göreceğini belirler; kurum yöneticin değiştirebilir.</small></div></li>
        <li v-if="instName"><span class="disc soft"><Icon name="school" /></span><div class="grow"><b>{{ instName }}</b><small>Kurumun</small></div></li>
      </ul>
      <template #footer><button type="button" class="btn ghost" @click="out"><Icon name="logout" />Çıkış yap</button></template>
    </Modal>
  </div>
  <Overlay />
</template>
