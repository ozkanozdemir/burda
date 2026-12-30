<script setup>
// Form alanı: etiket, giriş (yuva), yardım ve hata. Yuva { id, aria } alır:
// <Field label="Kod" :error="e.code" v-slot="f"><div :class="['inp', { bad: e.code }]"><input :id="f.id" v-bind="f.aria" v-model="code"></div></Field>
import { computed, useId } from 'vue';
import Icon from './Icon.vue';

const props = defineProps({ label: { type: String, required: true }, help: { type: String, default: '' }, error: { type: String, default: '' } });
const id = useId();
const aria = computed(() => ({
  'aria-invalid': props.error ? 'true' : undefined,
  'aria-describedby': props.error ? `${id}-e` : props.help ? `${id}-h` : undefined,
}));
</script>

<template>
  <div class="fld">
    <label :for="id">{{ label }}</label>
    <slot :id="id" :aria="aria" />
    <p v-if="error" :id="`${id}-e`" class="ferr"><Icon name="alert" />{{ error }}</p>
    <p v-else-if="help || $slots.help" :id="`${id}-h`" class="help"><slot name="help">{{ help }}</slot></p>
  </div>
</template>
