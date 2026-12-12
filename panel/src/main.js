import { createApp } from 'vue';
import { createRouter, createWebHistory } from 'vue-router';

import './design.css';
import './app.css';
import App from './App.vue';
import { session, sessionReady } from './session.js';

const router = createRouter({
  history: createWebHistory(),
  routes: [
    { path: '/giris', name: 'login', component: () => import('./views/Login.vue'), meta: { solo: true } },
    { path: '/', name: 'today', component: () => import('./views/Today.vue') },
    { path: '/dersler/:id?', name: 'courses', component: () => import('./views/Courses.vue') },
    { path: '/oturum/:id', name: 'event', component: () => import('./views/EventView.vue') },
    { path: '/:rest(.*)', redirect: '/' },
  ],
});

router.beforeEach(async (to) => {
  await sessionReady;
  if (!session.user || !session.staff) return to.name === 'login' ? true : { name: 'login', query: { r: to.fullPath } };
  if (to.name === 'login') return { name: 'today' };
  return true;
});

createApp(App).use(router).mount('#app');
