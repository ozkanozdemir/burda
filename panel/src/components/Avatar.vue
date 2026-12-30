<script setup>
// Kişi dairesi: adın baş harfleri (unvansız), adı yoksa kişi ikonu. solid: kullanıcının kendisi.
import { computed } from 'vue';
import Icon from './Icon.vue';
import { noName } from '../attendance.js';
import { initials, tone } from '../format.js';

const props = defineProps({ name: { type: String, default: '' }, size: { type: Number, default: 40 }, solid: Boolean });
const text = computed(() => props.name === noName ? '' : initials(props.name));
const style = computed(() => ({
  width: `${props.size}px`,
  height: `${props.size}px`,
  fontSize: `${Math.round(props.size * 0.34)}px`,
  ...(props.solid ? { background: 'var(--brand)', color: '#fff' } : text.value ? tone(props.name) : { background: 'var(--soft)', color: 'var(--muted)' }),
}));
</script>

<template>
  <span class="av" :style="style" aria-hidden="true"><template v-if="text">{{ text }}</template><Icon v-else name="user" /></span>
</template>
