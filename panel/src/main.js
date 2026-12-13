import { createApp } from 'vue';
import { createRouter, createWebHistory } from 'vue-router';

import './design.css';
import './pages.css';
import './app.css';
import App from './App.vue';
import { session, sessionReady } from './session.js';

const router = createRouter({
  history: createWebHistory(),
  routes: [
    { path: '/giris', name: 'login', component: () => import('./views/Login.vue'), meta: { solo: true } },
    { path: '/', name: 'today', component: () => import('./views/Today.vue') },
    { path: '/dersler/yeni', name: 'course-new', component: () => import('./views/CourseForm.vue') },
    { path: '/dersler/liste', name: 'course-list', component: () => import('./views/ListImport.vue') },
    { path: '/dersler/:id/duzenle', name: 'course-edit', component: () => import('./views/CourseForm.vue') },
    { path: '/dersler/:id?', name: 'courses', component: () => import('./views/Courses.vue') },
    { path: '/etkinlikler', name: 'events', component: () => import('./views/Events.vue') },
    { path: '/etkinlikler/yeni', name: 'event-new', component: () => import('./views/EventEdit.vue') },
    { path: '/oturum/:id/duzenle', name: 'event-edit', component: () => import('./views/EventEdit.vue') },
    { path: '/oturum/:id', name: 'event', component: () => import('./views/EventView.vue') },
    { path: '/ayarlar/:bolum?', name: 'settings', component: () => import('./views/Settings.vue') },
    { path: '/cihazlar', name: 'devices', component: () => import('./views/Devices.vue') },
    { path: '/cihazlar/ekle', name: 'device-add', component: () => import('./views/DeviceAdd.vue') },
    { path: '/cihazlar/:id', name: 'device', component: () => import('./views/DeviceDetail.vue') },
    { path: '/:rest(.*)', redirect: '/' },
  ],
});

router.beforeEach(async (to) => {
  await sessionReady;
  if (!session.user || !session.staff) return to.name === 'login' ? true : { name: 'login', query: { r: to.fullPath } };
  if (to.name === 'login') return { name: 'today' };
  return true;
});

// Panel yeniden yayımlanınca açık sekmedeki eski sayfa artık sunucuda olmayan parçayı ister ("Failed to fetch dynamically
// imported module"): gidilecek sayfa tam yüklenir, yeni sürüm gelir. Döngü olmasın diye 10 sn'de en çok bir kez.
router.onError((err, to) => {
  if (!/dynamically imported module|Importing a module script failed|error loading dynamically imported module/i.test(String(err?.message))) return;
  let last = 0;
  try {
    last = Number(sessionStorage.getItem('chunkReload')) || 0;
    sessionStorage.setItem('chunkReload', String(Date.now()));
  } catch {}
  if (Date.now() - last > 10_000) window.location.assign(to?.fullPath ?? window.location.href);
});

createApp(App).use(router).mount('#app');
