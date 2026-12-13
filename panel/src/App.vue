<script setup>
import { computed } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import Icon from './components/Icon.vue';
import Avatar from './components/Avatar.vue';
import { session, logout } from './session.js';
import { emulator } from './firebase.js';

const route = useRoute();
const router = useRouter();
const solo = computed(() => route.meta.solo || !session.user);
const instName = computed(() => (session.claims.admin && !session.inst ? 'Bütün kurumlar' : session.instDoc?.name ?? session.inst ?? ''));

const items = computed(() =>
  [
  { to: '/', name: 'today', label: 'Bugün', icon: 'home' },
  { to: '/etkinlikler', name: 'events', label: 'Etkinlikler', icon: 'cal' },
  { to: '/dersler', name: 'courses', label: 'Dersler', icon: 'book' },
  { to: '/cihazlar', name: 'devices', label: 'Cihazlar', icon: 'device', admin: true },
  { to: '/ayarlar', name: 'settings', label: 'Ayarlar', icon: 'gear', admin: true },
  ].filter((it) => !it.admin || session.instAdmin),
);
const GROUP = { events: ['event', 'event-new', 'event-edit'], courses: ['course-new', 'course-list', 'course-edit'], devices: ['device', 'device-add'] };
const active = (it) => route.name === it.name || (GROUP[it.name] ?? []).includes(route.name);

async function out() {
  await logout();
  router.replace({ name: 'login' });
}
</script>

<template>
  <div v-if="!session.ready" class="solo-page"><span class="logo" style="font-size:40px">burda</span></div>
  <div v-else-if="solo" class="solo-page"><RouterView /></div>
  <div v-else class="shell">
    <aside class="side">
      <span class="logo">burda</span>
      <span class="tenant"><Icon name="school" small />{{ instName }}</span>
      <RouterLink v-for="it in items" :key="it.to" :to="it.to" :class="{ on: active(it) }">
        <Icon :name="it.icon" /><span class="l">{{ it.label }}</span>
      </RouterLink>
      <p v-if="emulator" class="synth" style="padding:12px 12px 0">Emulator · demo-burda</p>
      <div class="me">
        <Avatar :name="session.name" :size="38" solid />
        <div style="min-width:0"><b>{{ session.name }}</b><span>{{ session.roleText }}</span></div>
        <button class="out" aria-label="Çıkış yap" title="Çıkış yap" @click="out"><Icon name="logout" small /></button>
      </div>
    </aside>
    <main class="main"><RouterView /></main>
  </div>
</template>
