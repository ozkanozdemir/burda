<script setup>
// Kısa bildirim ve onay penceresi (ui.js toast, ask). App.vue'da bir kez durur.
import { nextTick } from 'vue';
import Icon from './Icon.vue';
import Modal from './Modal.vue';
import { askState, closeToast, toastState } from '../ui.js';

const ICON = { ok: 'check', bad: 'x', info: 'alert' };
function answer(v) {
  const q = askState.value;
  askState.value = null;
  q.resolve(v);
}
const vFocus = { mounted: (el) => toastState.back && el.focus() };
async function act() {
  const { action, back } = toastState;
  closeToast();
  await action.run();
  await nextTick();
  back?.();
}
/** Geri almadan geçen klavye sayfanın sonundan değil, işin yapıldığı karttan sürer. */
function leave(e) {
  if (!toastState.back || e.shiftKey) return;
  e.preventDefault();
  toastState.back();
}
</script>

<template>
  <Modal v-if="askState" :key="askState.title" :title="askState.title" @close="answer(false)">
    <p v-if="askState.text" class="muted" style="font-weight: 600">{{ askState.text }}</p>
    <template #footer>
      <button type="button" class="btn ghost" :autofocus="askState.danger" @click="answer(false)">{{ askState.no }}</button>
      <button type="button" :class="['btn', askState.danger ? 'red' : 'blue']" :autofocus="!askState.danger" @click="answer(true)">{{ askState.yes }}</button>
    </template>
  </Modal>
  <div aria-live="polite" role="status">
    <div v-if="toastState.text" :key="toastState.id" class="toast" @pointerenter="toastState.hold = true" @pointerleave="toastState.hold = false" @focusin="toastState.hold = true" @focusout="toastState.hold = false">
      <span :class="['disc', toastState.tone === 'info' ? 'soft' : toastState.tone]"><Icon :name="ICON[toastState.tone]" /></span>
      <span class="grow">{{ toastState.text }}</span>
      <button v-if="toastState.action" v-focus type="button" class="lbtn" @click="act" @keydown.tab="leave">{{ toastState.action.label }}</button>
      <button v-else type="button" class="ib" aria-label="Bildirimi kapat" @click="closeToast"><Icon name="x" small /></button>
    </div>
  </div>
</template>
