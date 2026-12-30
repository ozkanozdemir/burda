import { createApp } from 'vue';
import { createRouter, createWebHistory } from 'vue-router';

import './design.css';
import App from './App.vue';
import { session, sessionReady, startPage } from './session.js';
import { offlineSince, toast } from './ui.js';

/** Veri gelip sayfa eski boyuna ulaşınca (en çok 1,5 sn) kaydırma yerini verir. */
const whenTall = (pos, until = Date.now() + 1500) =>
  new Promise((done) => {
    const look = () => (document.documentElement.scrollHeight >= pos.top + innerHeight || Date.now() > until ? done(pos) : setTimeout(look, 50));
    look();
  });

const router = createRouter({
  history: createWebHistory(),
  // Geri dönünce eski yer, yeni sayfada baş; aynı sayfada yalnız süzgeç değişince yer değişmez.
  scrollBehavior: (to, from, saved) => (saved ? whenTall(saved) : to.path === from.path ? false : { top: 0 }),
  // meta.tab: gezinmede hangi öğenin seçili olduğu.
  routes: [
    { path: '/giris', name: 'login', component: () => import('./views/Login.vue'), meta: { solo: true } },
    { path: '/', name: 'today', component: () => import('./views/Today.vue'), meta: { tab: 'today' } },
    { path: '/dersler/yeni', name: 'course-new', component: () => import('./views/CourseForm.vue'), meta: { tab: 'courses' } },
    { path: '/dersler/liste', name: 'course-list', component: () => import('./views/ListImport.vue'), meta: { tab: 'courses' } },
    { path: '/dersler/:id/duzenle', name: 'course-edit', component: () => import('./views/CourseForm.vue'), meta: { tab: 'courses' } },
    { path: '/dersler/:id?', name: 'courses', component: () => import('./views/Courses.vue'), meta: { tab: 'courses' } },
    { path: '/etkinlikler', name: 'events', component: () => import('./views/Events.vue'), meta: { tab: 'events' } },
    { path: '/etkinlikler/yeni', name: 'event-new', component: () => import('./views/EventEdit.vue'), meta: { tab: 'events' } },
    { path: '/oturum/:id/duzenle', name: 'event-edit', component: () => import('./views/EventEdit.vue'), meta: { tab: 'events' } },
    { path: '/oturum/:id', name: 'event', component: () => import('./views/EventView.vue') },
    { path: '/ayarlar/:bolum?', name: 'settings', component: () => import('./views/Settings.vue'), meta: { tab: 'settings', admin: true } },
    { path: '/cihazlar', name: 'devices', component: () => import('./views/Devices.vue'), meta: { tab: 'devices', admin: true } },
    { path: '/cihazlar/ekle', name: 'device-add', component: () => import('./views/DeviceAdd.vue'), meta: { tab: 'devices', admin: true } },
    { path: '/cihazlar/:id', name: 'device', component: () => import('./views/DeviceDetail.vue'), meta: { tab: 'devices', admin: true } },
    { path: '/:rest(.*)', redirect: '/' },
  ],
});

router.beforeEach(async (to) => {
  await sessionReady;
  if (!session.user || !session.staff) return to.name === 'login' ? true : { name: 'login', query: { r: to.fullPath } };
  if (to.name === 'login') return startPage(to.query.r);
  if (to.meta.admin && !session.instAdmin) return { name: 'today' };
  return true;
});

// Panel yeniden yayımlanınca açık sekmedeki eski sayfa artık sunucuda olmayan parçayı ister: gidilecek sayfa tam yüklenir,
// yeni sürüm gelir. Döngü olmasın diye 10 sn'de en çok bir kez. Sözler sırayla Chrome ve Firefox, Safari, Vite, yine Safari.
// Parça bağlantı olmadığı için de inmeyebilir; o zaman tam yükleme paneli kapatırdı, sayfada kalınır.
router.onError(async (err, to) => {
  if (!/dynamically imported module|Importing a module script failed|preload CSS|JavaScript MIME type/i.test(String(err?.message))) return;
  const online = !offlineSince.value && (await fetch('/', { method: 'HEAD', cache: 'no-store' }).then(() => true, () => false));
  if (!online) return toast('İnternet yok, sayfa açılamadı. Bağlantı gelince yeniden dene.', { tone: 'info' });
  let last = 0;
  try {
    last = Number(sessionStorage.getItem('chunkReload')) || 0;
    sessionStorage.setItem('chunkReload', String(Date.now()));
  } catch {}
  if (Date.now() - last > 10_000) window.location.assign(to?.fullPath ?? window.location.href);
});

createApp(App).use(router).mount('#app');
