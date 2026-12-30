<script setup>
// Yüklenirken gerçek düzenin yerini tutan gri kemikler. rows: avatarlı satırlar, h: tek parça blok (px).
defineProps({ rows: { type: Number, default: 0 }, h: { type: Number, default: 0 }, title: Boolean, bare: Boolean });
</script>

<template>
  <div :class="['skw', { card: !bare && !h }]" role="status">
    <span class="sr">Yükleniyor</span>
    <i v-if="h" class="sk" :style="{ height: `${h}px`, borderRadius: '28px' }" />
    <i v-if="title" class="sk" style="width: 38%; height: 20px" />
    <div v-for="n in rows" :key="n" class="nm" style="min-height: 44px">
      <i class="sk" style="width: 40px; height: 40px; flex: none; border-radius: 50%" />
      <div class="grow"><i class="sk" :style="{ width: `${34 + ((n * 17) % 30)}%` }" /><i class="sk" style="width: 24%; height: 11px; margin-top: 8px" /></div>
    </div>
  </div>
</template>
