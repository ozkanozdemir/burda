<script setup>
// Sayfa başlığı: geri bağlantısı, ad, alt satır ve sağda düğmeler. Sekmenin adını da yazar.
// back: { to, label }. O sayfadan gelindiyse tarayıcının geri adımıyla döner: süzgeç, hafta ve kaydırma korunur.
import { watchEffect } from 'vue';
import { useRouter } from 'vue-router';
import Icon from './Icon.vue';

const props = defineProps({ title: { type: String, default: '' }, sub: { type: String, default: '' }, back: { type: Object, default: null }, tab: { type: String, default: '' } });
const router = useRouter();
watchEffect(() => (document.title = `${props.tab || props.title || 'Panel'} · burda!`));

function goBack(e) {
  const from = String(window.history.state?.back ?? '').split('?')[0];
  if (e.metaKey || e.ctrlKey || e.shiftKey || from !== router.resolve(props.back.to).path) return;
  e.preventDefault();
  router.back();
}
</script>

<template>
  <header class="phead">
    <div class="t">
      <RouterLink v-if="back" :to="back.to" class="back" @click.capture="goBack"><Icon name="back" />{{ back.label }}</RouterLink>
      <h1 tabindex="-1">{{ title }}</h1>
      <p v-if="sub || $slots.sub" class="sub num"><slot name="sub">{{ sub }}</slot></p>
    </div>
    <div v-if="$slots.default" class="acts"><slot /></div>
  </header>
</template>
