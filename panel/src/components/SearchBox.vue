<script setup>
// Arama kutusu: v-model. Escape ya da çarpı temizler.
import Icon from './Icon.vue';

const props = defineProps({ modelValue: { type: String, default: '' }, placeholder: { type: String, default: 'Ad ya da numara' } });
const emit = defineEmits(['update:modelValue']);
/** Kutu boşken Escape pencereye kalır (içinde durduğu pencereyi kapatır). */
function esc(e) {
  if (!props.modelValue) return;
  e.stopPropagation();
  e.preventDefault();
  emit('update:modelValue', '');
}
function clear(e) {
  const input = e.currentTarget.closest('label').querySelector('input'); // çarpı silinince odak da kaybolurdu
  emit('update:modelValue', '');
  input.focus();
}
</script>

<template>
  <label class="search">
    <Icon name="search" />
    <input type="search" :value="modelValue" :placeholder="placeholder" :aria-label="placeholder" autocomplete="off" spellcheck="false" @input="emit('update:modelValue', $event.target.value)" @keydown.esc="esc" />
    <button v-if="modelValue" type="button" class="ib" aria-label="Aramayı temizle" @click.prevent="clear"><Icon name="x" small /></button>
  </label>
</template>
