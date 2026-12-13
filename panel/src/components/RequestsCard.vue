<script setup>
// Öğretmene bildir (DESIGN.md): öğrencilerin uygulamadan gönderdiği istekler, yoklama listesinin üstünde.
// Düzelt öğrenciyi düzeltme kutusuna gerekçesiyle getirir (fix olayı), Kapat isteği kapatır.
import { computed, ref } from 'vue';
import Avatar from './Avatar.vue';
import Icon from './Icon.vue';
import { closeRequest } from '../data.js';
import { REQUEST_REASONS, time } from '../format.js';

const props = defineProps({
  eventId: { type: String, required: true },
  requests: { type: Array, required: true },
  canEdit: Boolean,
  onlyOpen: Boolean,
});
const emit = defineEmits(['fix']);

const list = computed(() => props.requests.filter((q) => q.open || !props.onlyOpen));
const openCount = computed(() => props.requests.filter((q) => q.open).length);
const detail = (q) => [REQUEST_REASONS[q.reason] ?? q.reason, q.note ? `“${q.note}”` : null, q.at ? time(q.at) : null].filter(Boolean).join(' · ');

const closing = ref(null);
async function close(q) {
  closing.value = q.sid;
  try {
    await closeRequest(props.eventId, q.sid);
  } catch (e) {
    alert(`Kapatılamadı: ${e.code ?? e.message}`);
  } finally {
    closing.value = null;
  }
}
</script>

<template>
  <div class="card" aria-live="polite">
    <div class="card-h"><h4>Öğretmene bildir · <span class="num">{{ openCount }}</span> açık istek</h4><span class="chip">Öğrenciler uygulamadan gönderdi</span></div>
    <ul class="rq">
      <li v-for="q in list" :key="q.sid" :class="{ done: !q.open }">
        <Avatar :name="q.name" :size="36" />
        <div class="who"><b>{{ q.name }}</b><span>{{ detail(q) }}</span></div>
        <div class="ra">
          <span v-if="!q.open" class="chip"><Icon name="check" small />{{ q.status === 'fixed' ? 'Düzeltildi' : 'Kapatıldı' }}</span>
          <template v-else-if="canEdit">
            <button v-if="q.row && q.row.status !== 'unlisted'" class="lbtn" @click="emit('fix', q)">Düzelt</button>
            <button class="lbtn" :disabled="closing === q.sid" @click="close(q)">Kapat</button>
          </template>
        </div>
      </li>
    </ul>
  </div>
</template>
