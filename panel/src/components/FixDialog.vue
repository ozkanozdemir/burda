<script setup>
// Elle düzeltme (PROJE.md §4.1): yeni durum, zorunlu sebep, isteğe bağlı not. Kayıt silinmez, her düzeltme iz bırakır; bu
// yüzden sebep tahminle seçili gelmez. Satır canlıdır: pencere açıkken makbuz gelirse söz de değişir.
import { computed, ref, shallowRef } from 'vue';
import Avatar from './Avatar.vue';
import Chip from './Chip.vue';
import Icon from './Icon.vue';
import Modal from './Modal.vue';
import { noName, REASONS, REQUEST_FIX, REQUEST_REASONS, rowWord, STATUS } from '../attendance.js';
import { correct } from '../data.js';
import { dayMonth, errorText, maskNo, time } from '../format.js';
import { canFix, deviceName, fixDeadline, howText, KIND, openRequests, personName, reached } from '../requests.js';
import { now, offlineSince, toast } from '../ui.js';

const props = defineProps({ event: { type: Object, required: true }, view: { type: Object, required: true }, p: { type: String, required: true }, sid: { type: String, required: true } });
const emit = defineEmits(['close', 'saved']);

const TILES = [
  ['present', 'check'],
  ['late', 'clock'],
  ['excused', 'mail'],
  ['absent', 'x'],
];

// Kaydederken satır ve istek donar: yazım ekrana sunucudan önce yansır, pencere o arada kıpırdamasın.
const frozen = shallowRef(null);
const live = computed(() => ({
  row: props.view.rows.find((r) => r.sid === props.sid) ?? null,
  request: openRequests(props.event.id, props.view).find((q) => q.sid === props.sid) ?? null,
}));
const row = computed(() => (frozen.value ?? live.value).row);
const request = computed(() => (frozen.value ?? live.value).request);
const word = computed(() => rowWord(props.view, row.value, props.p));
const how = computed(() => [maskNo(row.value.no), howText(row.value), row.value.manual ? '' : deviceName(row.value.att?.deviceId)].filter(Boolean).join(' · '));
const editor = computed(() => (row.value.att?.editedBy && row.value.att.reason ? personName(row.value.att.editedBy) : ''));

const can = computed(() => canFix(props.event, now.value));
const closedText = computed(() =>
  props.event.status === 'cancelled'
    ? 'Ders iptal edildi, kayıtları düzeltilmez.'
    : `Düzeltme süresi ${dayMonth(fixDeadline(props.event))} günü doldu. Değişiklik gerekiyorsa bölüm yöneticine söyle.`,
);
const others = computed(() => props.view.missing.filter((r) => !r.att && r.sid !== props.sid).length);

const [askTo, askWhy] = (request.value && REQUEST_FIX[request.value.reason]) ?? [null, null];
const to = ref(askTo ?? (row.value?.status === 'present' ? null : 'present'));
const reason = ref(askWhy);
const picked = ref(false);
const note = ref('');
const saving = ref(false);
const error = ref('');

// "Henüz yok" ve "Kayıt yok" bir durum değildir: elle Gelmedi yapılabilir.
const current = computed(() => (!row.value.att && (props.p !== 'done' || props.view.waiting > 0) ? null : row.value.status));
const fixes = computed(() => !!request.value && to.value !== 'absent');
const missing = computed(() => {
  if (offlineSince.value) return 'İnternet yok. Bağlantı gelince kaydedebilirsin.';
  if (!to.value) return reason.value ? 'Yeni durumu seç.' : 'Yeni durumu ve sebebi seç.';
  if (to.value === current.value) return 'Kaydı zaten bu durumda.';
  return reason.value ? '' : 'Kaydetmek için sebebi seç.';
});
const hint = computed(() => [picked.value ? '' : `Sebep: ${reason.value}.`, fixes.value ? 'Kaydedince istek de kapanır.' : 'Düzeltme adınla saklanır, silinmez.'].filter(Boolean).join(' '));

/** İstekten gelen sebep, istenen durumla (Burda istendiyse Geç ile de) birlikte gider gelir; elle seçilen sebep kalır. */
function choose(k) {
  to.value = k;
  if (!picked.value) reason.value = k === askTo || (askTo === 'present' && k === 'late') ? askWhy : null;
}

async function save() {
  if (saving.value || missing.value || !can.value) return;
  const r = row.value;
  const text = `${r.name} ${STATUS[to.value].label} yapıldı`;
  frozen.value = live.value;
  saving.value = true;
  error.value = '';
  try {
    const sent = await reached(
      correct(props.event, r.sid, r.att, {
        to: to.value,
        from: r.status,
        reason: reason.value,
        note: note.value.trim(),
        no: r.no || null,
        name: r.name === noName ? null : r.name,
        fixRequest: fixes.value,
      }),
      (e) => toast(`${r.name} kaydedilemedi. ${errorText(e)}`, { tone: 'bad' }),
    );
    toast(sent ? text : `${text}, internet gelince kaydedilecek. Bu sayfayı kapatma.`, { tone: sent ? 'ok' : 'info' });
    emit('saved', r.sid);
  } catch (e) {
    error.value = e.code === 'permission-denied' ? 'Kaydedilemedi: düzeltme süresi geçmiş ya da yetkin yok.' : errorText(e, 'Kaydedilemedi');
    frozen.value = null;
    saving.value = false;
  }
}
</script>

<template>
  <Modal v-if="row" :title="row.name" :busy="saving" @close="emit('close')">
    <template #before><Avatar :name="row.name" :size="46" /></template>
    <div class="is">
      <Chip :w="word" />
      <span v-if="how" class="num">{{ how }}</span>
      <span v-if="KIND[row.kind]" class="tag">{{ KIND[row.kind] }}</span>
      <p v-if="row.manual && (editor || row.att.note)" class="num">{{ [editor && `${editor}, ${dayMonth(row.att.editedAt)} ${time(row.att.editedAt)}`, row.att.note && `“${row.att.note}”`].filter(Boolean).join(' · ') }}</p>
    </div>
    <div v-if="request" class="subbox asked">
      <small class="num">{{ ['Öğrenci bildirdi', time(request.at)].filter(Boolean).join(' · ') }}</small>
      <b>{{ REQUEST_REASONS[request.reason] ?? 'İstek' }}</b>
      <p v-if="request.note">“{{ request.note }}”</p>
    </div>
    <p v-if="!can" class="box"><Icon name="lock" />{{ closedText }}</p>
    <form v-else id="fix" class="form" @submit.prevent="save">
      <div v-if="p === 'done' && !view.held && others" class="box warn"><Icon name="alert" /><div>Bu dersin yoklaması alınmadı<p>Bir öğrenciyi elle işlersen kaydı olmayan herkes ({{ others }} kişi) Gelmedi olur.</p></div></div>
      <fieldset>
        <legend class="lb">Yeni durum</legend>
        <div class="tiles">
          <label v-for="([k, icon], i) in TILES" :key="k" :class="['tile', k]">
            <input type="radio" name="fix-to" class="sr" :value="k" :checked="to === k" :disabled="saving" :autofocus="to ? to === k : i === 0" @change="choose(k)" />
            <span class="ic"><Icon :name="icon" /></span>{{ STATUS[k].label }}
          </label>
        </div>
      </fieldset>
      <fieldset>
        <legend class="lb">Sebep</legend>
        <div class="picks">
          <label v-for="x in REASONS" :key="x" class="pick">
            <input type="radio" name="fix-why" class="sr" :value="x" :checked="reason === x" :disabled="saving" @change="((reason = x), (picked = true))" />{{ x }}
          </label>
        </div>
      </fieldset>
      <div class="fld">
        <label for="fix-note">Not (isteğe bağlı)</label>
        <div class="inp"><textarea id="fix-note" v-model="note" rows="2" maxlength="200" placeholder="Örneğin: raporunu gösterdi" :disabled="saving" aria-describedby="fix-note-h"></textarea></div>
        <p id="fix-note-h" class="help">Sağlık ayrıntısı yazma.</p>
      </div>
    </form>
    <template v-if="can" #footer>
      <div class="foot">
        <p v-if="error" class="box bad" role="alert"><Icon name="alert" />{{ error }}</p>
        <button type="submit" form="fix" class="btn blue wide" :disabled="!!missing && !saving" :aria-busy="saving">{{ saving ? 'Kaydediliyor' : 'Kaydet' }}</button>
        <p class="help" aria-live="polite">{{ saving ? 'Sunucuya yazılıyor.' : missing || hint }}</p>
      </div>
    </template>
  </Modal>
</template>

<style scoped>
.is{display:flex;flex-wrap:wrap;align-items:center;gap:8px 10px;font-size:13.5px;font-weight:600;color:var(--muted)}
.is p{flex-basis:100%;overflow-wrap:anywhere}
.asked{gap:2px;padding:14px 16px;overflow-wrap:anywhere}
.asked small{font-size:13px;font-weight:600;color:var(--muted)}
.asked b{font-weight:800}
.form{gap:20px}
fieldset{min-width:0;margin:0;padding:0;border:0}
legend{padding:0}
.tiles{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:8px}
.tile,.pick{position:relative;cursor:pointer}
.tile{display:flex;align-items:center;gap:12px;min-height:60px;padding:10px 14px;border-radius:18px;background:var(--soft);font-size:16px;font-weight:800;transition:background .15s,box-shadow .15s}
.tile:hover{background:var(--line)}
.ic{display:grid;place-items:center;width:32px;height:32px;flex:none;border-radius:50%}
.ic .i{width:17px;height:17px;stroke-width:2.6}
.present .ic{background:var(--ok)}
.late .ic{background:var(--warn)}
.excused .ic{background:var(--line-2)}
.absent .ic{background:var(--bad);color:#fff}
.tile:has(:checked),.pick:has(:checked){background:var(--brand-s);color:var(--brand-d);box-shadow:inset 0 0 0 2px var(--brand)}
.tile:has(:checked) .ic{color:var(--ink)}
.absent:has(:checked) .ic{color:#fff}
.tile:has(:focus-visible),.pick:has(:focus-visible){outline:2.5px solid var(--brand);outline-offset:2px}
.pick{display:inline-flex;align-items:center}
@media (max-width:760px){
  .pick{padding:0 12px}
}
@media (max-width:340px){
  .tile{gap:8px;padding:10px 8px;font-size:15px}
}
.foot{flex:1;min-width:0;display:flex;flex-direction:column;gap:8px}
.foot .btn{flex:none}
.foot .help{margin:0;text-align:center}
</style>
