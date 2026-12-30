<script setup>
// Durum çipi. w: { text, tone, live } (attendance.js rowWord, phaseWord). Renkli hâllerde başında nokta vardır.
defineProps({ w: { type: Object, default: null } });
</script>

<template>
  <span v-if="w" :class="['chip', w.tone, { live: w.live }]"><i v-if="w.tone" class="d" />{{ w.text }}</span>
</template>
