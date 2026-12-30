<script setup>
// Ayar penceresi: form, hata kutusu, Vazgeç ve Kaydet. check() alanları denetler (false: ilk hatalı alana gidilir), submit() yazar.
import { nextTick, onUnmounted, ref, useId } from 'vue';
import Icon from '../../components/Icon.vue';
import Modal from '../../components/Modal.vue';
import { errorText } from '../../format.js';
import { toast } from '../../ui.js';
import { askLose, send, useLeaveGuard } from './ortak.js';

const props = defineProps({
  title: { type: String, required: true },
  check: { type: Function, required: true },
  submit: { type: Function, required: true },
  save: { type: String, default: 'Kaydet' },
  saving: { type: String, default: 'Kaydediliyor' },
  /** Doldurulmuş ya da değişmiş alan var: kapanırken sorulur. */
  dirty: Boolean,
  /** Sunucunun ret sebeplerinin sözleri. */
  reasons: { type: Object, default: () => ({}) },
  wide: Boolean,
});
const emit = defineEmits(['close']);
const id = useId();
const form = ref(null);
const busy = ref(false);
const slow = ref(false); // sunucu cevap vermiyor: pencere kapatılabilir, iş arkada sürer
const error = ref('');
let done = false;
let left = false;
let running = false; // check() beklerken de ikinci basış saymasın
useLeaveGuard(() => props.dirty && !done && !slow.value);
onUnmounted(() => (left = true));

async function go() {
  if (running) return;
  running = true;
  await run();
  running = false;
}
async function run() {
  error.value = '';
  if (!(await props.check())) {
    await nextTick();
    return form.value?.querySelector('[aria-invalid=true], [data-bad] input, [data-bad] button')?.focus();
  }
  busy.value = true;
  try {
    await send(props.submit, slow);
    done = true;
    emit('close');
  } catch (e) {
    error.value = props.reasons[e.reason] ?? errorText(e, 'Kaydedilemedi');
    if (left) toast(`${props.title}: ${error.value}`, { tone: 'bad' });
  } finally {
    busy.value = false;
  }
}
const shut = async () => (props.dirty && !slow.value && !(await askLose())) || emit('close');
</script>

<template>
  <Modal :title="title" :busy="busy && !slow" :wide="wide" @close="shut">
    <template v-if="$slots.before" #before><slot name="before" /></template>
    <form :id="id" ref="form" class="fm" novalidate @submit.prevent="go"><slot :busy="busy" /></form>
    <!-- Altta, düğmelerin üstünde: uzun formda gövdenin sonunda görünmezdi. -->
    <template #footer>
      <p v-if="error" class="box bad" role="alert"><Icon name="alert" />{{ error }}</p>
      <p v-if="slow" class="box warn" role="status"><Icon name="alert" />Sunucudan cevap gelmedi, bekleniyor. Pencereyi kapatabilirsin, sonuç bildirimle gelir. Sekmeyi kapatma.</p>
      <button type="button" class="btn ghost" :disabled="busy && !slow" @click="shut">{{ slow ? 'Pencereyi kapat' : 'Vazgeç' }}</button>
      <button type="submit" class="btn blue" :form="id" :aria-busy="busy">{{ busy ? saving : save }}</button>
    </template>
  </Modal>
</template>

<style scoped>
.fm{display:flex;flex-direction:column;gap:20px}
</style>
