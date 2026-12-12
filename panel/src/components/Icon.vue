<script setup>
// Satır içi SVG sprite'tan ikon (index.html, design/index.html'den).
defineProps({ name: { type: String, required: true }, small: Boolean });
</script>

<template>
  <svg :class="['i', { s: small }]" aria-hidden="true"><use :href="`#i-${name}`" /></svg>
</template>
