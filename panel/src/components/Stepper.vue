<script setup>
// Artı ve eksiyle sayı seçimi: v-model, min, max, step; show değeri yazıya çevirir ("15 dk"). Sınırdaki düğme aria-disabled
// olur: disabled olsaydı klavye odağı sayfanın başına düşerdi.
import Icon from './Icon.vue';

const props = defineProps({
  modelValue: { type: Number, required: true },
  label: { type: String, required: true },
  min: { type: Number, default: 0 },
  max: { type: Number, default: 100 },
  step: { type: Number, default: 1 },
  show: { type: Function, default: (v) => v },
  disabled: Boolean,
});
const emit = defineEmits(['update:modelValue']);
const go = (d) => emit('update:modelValue', Math.min(props.max, Math.max(props.min, props.modelValue + d * props.step)));
</script>

<template>
  <div class="stepper" role="group" :aria-label="label">
    <button type="button" :disabled="disabled" :aria-disabled="modelValue <= min" :aria-label="`${label}: azalt`" @click="go(-1)"><Icon name="minus" small /></button>
    <output class="num" aria-live="polite">{{ show(modelValue) }}</output>
    <button type="button" :disabled="disabled" :aria-disabled="modelValue >= max" :aria-label="`${label}: artır`" @click="go(1)"><Icon name="plus" small /></button>
  </div>
</template>
