<script setup>
import { computed } from 'vue';
import { initials, tone } from '../format.js';

const props = defineProps({ name: { type: String, default: '' }, size: { type: Number, default: 38 }, solid: Boolean });
const style = computed(() => ({
  width: `${props.size}px`,
  height: `${props.size}px`,
  fontSize: `${Math.round(props.size * 0.34)}px`,
  boxShadow: 'none',
  ...(props.solid ? { background: 'var(--brand)', color: '#fff' } : tone(props.name)),
}));
</script>

<template>
  <span class="av" :style="style" aria-hidden="true">{{ initials(name) }}</span>
</template>
