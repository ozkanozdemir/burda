<script setup>
// Ayarlar (PROJE.md §3.5, kurum yöneticisi): alt menü ve seçili bölüm. Bölümler views/ayarlar/ içinde; kaydedilmemiş
// değişikliği her bölüm kendi sorar (ortak.js useLeaveGuard).
import { computed, nextTick, ref, watch } from 'vue';
import { useRoute } from 'vue-router';
import Icon from '../components/Icon.vue';
import PageHead from '../components/PageHead.vue';
import StateCard from '../components/StateCard.vue';
import { session } from '../session.js';
import Ag from './ayarlar/Ag.vue';
import Bolumler from './ayarlar/Bolumler.vue';
import Donemler from './ayarlar/Donemler.vue';
import Kullanicilar from './ayarlar/Kullanicilar.vue';
import Kurallar from './ayarlar/Kurallar.vue';
import Siniflar from './ayarlar/Siniflar.vue';

const SECTIONS = [
  { k: 'kurallar', label: 'Yoklama kuralları', icon: 'clock', view: Kurallar },
  { k: 'kullanicilar', label: 'Kullanıcılar', icon: 'users', view: Kullanicilar },
  { k: 'bolumler', label: 'Bölümler', icon: 'school', view: Bolumler },
  { k: 'donemler', label: 'Dönemler ve tatiller', icon: 'cal', view: Donemler },
  { k: 'siniflar', label: 'Sınıflar', icon: 'door', view: Siniflar },
  { k: 'ag', label: 'Cihaz ağı', icon: 'wifi', view: Ag },
];
const route = useRoute();
const section = computed(() => SECTIONS.find((s) => s.k === route.params.bolum) ?? SECTIONS[0]);

// Telefonda haplar yana kayar: seçili olan görünür kalsın.
const menu = ref(null);
watch(section, () => nextTick(() => {
  const on = menu.value?.querySelector('[aria-current=page]');
  if (on) menu.value.scrollTo({ left: on.offsetLeft - (menu.value.clientWidth - on.offsetWidth) / 2, behavior: 'smooth' });
}), { immediate: true });
</script>

<template>
  <template v-if="!session.inst || !session.instAdmin">
    <PageHead title="Ayarlar" />
    <StateCard v-if="session.instAdmin" title="Hesabın bir kuruma bağlı değil" text="Ayarlar kuruma aittir. Kurum seçme ekranı henüz panelde yok; kurumun kendi yöneticisinin hesabıyla gir." icon="school" />
    <StateCard v-else title="Bu sayfa kurum yöneticisinin" text="Kuralları, kullanıcıları ve dönemleri yalnız kurum yöneticisi değiştirir." icon="lock">
      <RouterLink to="/" class="btn ghost sm">Bugün'e dön</RouterLink>
    </StateCard>
  </template>
  <div v-else class="ay">
    <nav ref="menu" class="menu" aria-label="Ayar bölümleri">
      <RouterLink v-for="s in SECTIONS" :key="s.k" :to="`/ayarlar/${s.k}`" :class="{ on: s === section }" :aria-current="s === section ? 'page' : undefined"><Icon :name="s.icon" />{{ s.label }}</RouterLink>
      <hr />
      <RouterLink to="/dersler/liste"><Icon name="list" />Öğrenci listeleri<Icon name="arrow" small class="out" /></RouterLink>
      <span class="soon"><Icon name="cloud" />OBS bağlantısı<small>Yakında</small></span>
    </nav>
    <component :is="section.view" :key="section.k" class="part" />
  </div>
</template>

<style scoped>
.ay{display:grid;grid-template-columns:224px minmax(0,1fr);gap:24px;align-items:start}
.menu{position:sticky;top:28px;display:flex;flex-direction:column;gap:4px}
.menu a,.soon{display:flex;align-items:center;gap:11px;min-height:46px;padding:0 14px;border-radius:16px;font-size:14.5px;font-weight:700;color:var(--ink-2);text-decoration:none;white-space:nowrap;transition:background .2s,box-shadow .2s}
.menu a:hover{background:rgba(255,255,255,.6)}
.menu a.on{background:#fff;color:var(--ink);box-shadow:var(--shadow)}
.menu a.on .i{color:var(--brand)}
.menu hr{width:auto;height:1px;margin:10px 14px;border:0;background:var(--line-2)}
.menu .out{margin-left:auto;color:var(--muted)}
.soon{color:var(--muted)}
.soon small{margin-left:auto;padding:2px 8px;border-radius:999px;background:var(--line);font-size:11.5px}
.part{display:flex;flex-direction:column;gap:18px;min-width:0}

/* Bölümlerin ortak satırı: bütün satır bir düğme. */
.part :deep(.tap > li){display:block;min-height:0;padding:0}
.part :deep(.row){display:flex;align-items:center;gap:14px;width:calc(100% + 24px);min-height:66px;margin:0 -12px;padding:10px 12px;border-radius:18px;transition:background .15s}
.part :deep(.row:hover){background:var(--soft)}
.part :deep(.row > .i){color:var(--muted)}
.part :deep(.code){display:grid;place-items:center;flex:none;min-width:52px;height:44px;padding:0 10px;border-radius:14px;background:var(--brand-s);color:var(--brand-d);font-size:14px;font-weight:800;white-space:nowrap}

@media (max-width:960px){
  .ay{grid-template-columns:minmax(0,1fr);gap:18px}
  .menu{position:relative;top:0;flex-direction:row;gap:8px;overflow-x:auto;scrollbar-width:none;margin:-4px -22px -10px -8px;padding:4px 22px 10px 8px}
  .menu a,.soon{min-height:44px;padding:0 16px;gap:8px;flex:none;border-radius:999px;background:#fff;box-shadow:var(--shadow);font-size:14px}
  .menu a:hover{background:#fff}
  .menu a.on{background:var(--ink);color:#fff}
  .menu a.on .i{color:#fff}
  .menu hr{display:none}
  .soon{background:none;box-shadow:inset 0 0 0 1.5px var(--line-2)}
}
@media (max-width:760px){
  .menu{margin:-4px -14px -10px;padding:4px 14px 10px}
}
</style>
