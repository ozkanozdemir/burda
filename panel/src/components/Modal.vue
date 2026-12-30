<script setup>
// Pencere: tarayıcının kendi <dialog>'u (odak içeride kalır, Escape kapatır, kapanınca odak geri döner).
// Telefonda alttan açılan sayfadır. v-if ile açılır; kapanınca close olayı. busy iken kapanmaz.
// Yuvalar: varsayılan gövde, footer altta kaymayan düğmeler, before başlığın solundaki avatar ya da ikon.
import { onBeforeUnmount, onMounted, ref, useId } from 'vue';
import Icon from './Icon.vue';

const props = defineProps({ title: { type: String, required: true }, wide: Boolean, busy: Boolean });
const emit = defineEmits(['close']);
const el = ref(null);
const id = useId();
onMounted(() => el.value.showModal());
onBeforeUnmount(() => el.value?.close());
const shut = () => props.busy || emit('close');
/** Tarayıcı ikinci Escape'te pencereyi sormadan kapatır: iş sürüyorsa geri açılır, sürmüyorsa kapanış bildirilir. */
const closed = () => el.value && (props.busy ? el.value.showModal() : emit('close'));
// Pencerenin dışına basınca kapanır; içeride başlayan sürükleme (yazı seçme) dışarıda bitse de kapatmaz.
let downOut = false;
</script>

<template>
  <dialog ref="el" :class="['modal', { w: wide }]" :aria-labelledby="id" @cancel.prevent="shut" @close="closed" @pointerdown="downOut = $event.target === el" @click="downOut && $event.target === el && shut()">
    <div class="mh">
      <slot name="before" />
      <h2 :id="id">{{ title }}</h2>
      <button type="button" class="ib" aria-label="Kapat" :disabled="busy" @click="shut"><Icon name="x" /></button>
    </div>
    <div class="mb"><slot /></div>
    <div v-if="$slots.footer" class="mf"><slot name="footer" /></div>
  </dialog>
</template>
