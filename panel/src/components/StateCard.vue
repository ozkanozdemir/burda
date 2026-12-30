<script setup>
// Boş ve hata hâli: ikon, ne olduğu, ne yapılacağı. Düğmeler varsayılan yuvada. error: yüklenemeyen veri, retry ile tekrar dener.
import Icon from './Icon.vue';

defineProps({
  title: { type: String, required: true },
  text: { type: String, default: '' },
  icon: { type: String, default: '' },
  error: Boolean,
  retry: { type: Function, default: null },
  /** Başka bir kartın içindeyse kendi zemini olmaz. */
  bare: Boolean,
});
</script>

<template>
  <div :class="['state', { card: !bare }]" :style="bare ? 'padding:12px 0' : ''" :role="error ? 'alert' : undefined">
    <slot name="art"><span v-if="icon || error" :class="['disc', { bad: error }]"><Icon :name="icon || 'cloudoff'" /></span></slot>
    <h2>{{ title }}</h2>
    <p v-if="text">{{ text }}</p>
    <div v-if="$slots.default || retry" class="acts">
      <slot />
      <button v-if="retry" type="button" class="btn blue sm" @click="retry()"><Icon name="sync" small />Tekrar dene</button>
    </div>
  </div>
</template>
