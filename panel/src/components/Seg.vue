<script setup>
// Bölmeli seçim: v-model, items [{ v, label, n? }]. Seçili düğmenin altındaki koyu gösterge kayar.
import { nextTick, onMounted, onUnmounted, ref, watch } from 'vue';

const props = defineProps({ modelValue: { type: [String, Number, Boolean], default: null }, items: { type: Array, required: true }, label: { type: String, required: true }, flat: Boolean, wide: Boolean });
const emit = defineEmits(['update:modelValue']);
const box = ref(null);
const thumb = ref(null);

function place() {
  const on = box.value?.querySelector('[aria-pressed="true"]');
  thumb.value = on ? { width: `${on.offsetWidth}px`, transform: `translateX(${on.offsetLeft}px)` } : null;
}
let ro;
onMounted(() => {
  ro = new ResizeObserver(place);
  ro.observe(box.value);
  for (const b of box.value.querySelectorAll('button')) ro.observe(b);
});
onUnmounted(() => ro?.disconnect());
watch(() => [props.modelValue, props.items], () => nextTick(place), { deep: true });
</script>

<template>
  <div ref="box" :class="['seg', { flat, wide }]" role="group" :aria-label="label">
    <span v-if="thumb" class="thumb" :style="thumb" />
    <button v-for="it in items" :key="String(it.v)" type="button" :aria-pressed="modelValue === it.v" @click="emit('update:modelValue', it.v)">
      {{ it.label }}<small v-if="it.n != null" class="num">{{ it.n }}</small>
    </button>
  </div>
</template>
