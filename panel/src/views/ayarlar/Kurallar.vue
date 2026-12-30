<script setup>
// Yoklama kuralları: kurum belgesindeki varsayılanlar. Dokunulmamış alan canlı veriyi izler, yalnız değişen alan yazılır;
// başka yöneticinin aynı anda yaptığı değişiklik ezilmez.
import { computed, onUnmounted, reactive, ref } from 'vue';
import Icon from '../../components/Icon.vue';
import PageHead from '../../components/PageHead.vue';
import Skel from '../../components/Skel.vue';
import StateCard from '../../components/StateCard.vue';
import Stepper from '../../components/Stepper.vue';
import { saveInstitution, watchCourses, watchInstitution } from '../../data.js';
import { errorText } from '../../format.js';
import { session } from '../../session.js';
import { toast } from '../../ui.js';
import { courseList, send, useLeaveGuard, useList } from './ortak.js';

const read = (i) => ({
  openBeforeMin: i.defaults?.openBeforeMin ?? 10,
  lateAfterMin: i.defaults?.lateAfterMin ?? 15,
  absenceLimitPct: i.absenceLimitPct ?? 30,
  notifyNearLimit: i.notifyNearLimit !== false,
  limited: i.editWindowDays !== null,
  editWindowDays: i.editWindowDays ?? 14,
});
const saved = ref(null);
const form = reactive({});
const loadError = ref(null);
let off;
function load() {
  off?.();
  loadError.value = null;
  off = watchInstitution(
    (d) => {
      if (!d) return (loadError.value = { reason: 'kurum bulunamadı' });
      session.instDoc = d; // öteki sayfalar da yeni kuralı kullansın
      const next = read(d);
      for (const k in next) if (!saved.value || form[k] === saved.value[k]) form[k] = next[k];
      saved.value = next;
      loadError.value = null;
    },
    (e) => (loadError.value = e),
  );
}
load();
let left = false;
onUnmounted(() => {
  off();
  left = true;
});
const courses = useList(watchCourses);
const own = computed(() => courses.list.filter((c) => c.openBeforeMin != null || c.lateAfterMin != null));

const FIELDS = {
  'defaults.openBeforeMin': (f) => f.openBeforeMin,
  'defaults.lateAfterMin': (f) => f.lateAfterMin,
  absenceLimitPct: (f) => f.absenceLimitPct,
  notifyNearLimit: (f) => f.notifyNearLimit,
  editWindowDays: (f) => (f.limited ? f.editWindowDays : null),
};
const changes = computed(() => (saved.value ? Object.fromEntries(Object.entries(FIELDS).map(([k, get]) => [k, get(form)]).filter(([k, v]) => v !== FIELDS[k](saved.value))) : {}));
const n = computed(() => Object.keys(changes.value).length);
/** Değişen kuralın kayıtlı değeri: "Şu an 15 dk". */
const was = (k, show) => (k in changes.value ? `Şu an ${show(FIELDS[k](saved.value))}` : '');
const slow = ref(false); // sunucu cevap vermiyor, yazım sırada: çıkışta "kaybolur" denmez
useLeaveGuard(() => n.value > 0 && !slow.value);

const min = (v) => `${v} dk`;
const days = (v) => (v == null ? 'sınırsız' : `${v} gün`);
const pct = (v) => `%${v}`;
const clock = (m) => `${String(Math.floor(m / 60)).padStart(2, '0')}:${String(m % 60).padStart(2, '0')}`;
const hours = computed(() => [
  ...(form.openBeforeMin > 0 ? [{ t: clock(600 - form.openBeforeMin), text: 'Yoklama açılır' }] : []),
  { t: '10:00', text: form.openBeforeMin > 0 ? 'Ders başlar' : 'Ders başlar, yoklama açılır' },
  { t: clock(600 + form.lateAfterMin), text: 'Sonra gelen Geç sayılır', late: true },
]);
const rights = computed(() => Math.floor((14 * form.absenceLimitPct) / 100));

const busy = ref(false);
const error = ref('');
async function save() {
  if (busy.value) return;
  busy.value = true;
  error.value = '';
  try {
    const hours = Object.keys(changes.value).some((k) => k.startsWith('defaults.'));
    await send(() => saveInstitution(changes.value), slow);
    toast(hours ? 'Kaydedildi. Takvimdeki oturumlar eski saatiyle kalır.' : 'Yoklama kuralları kaydedildi');
  } catch (e) {
    error.value = errorText(e, 'Kaydedilemedi');
    if (left) toast(`Yoklama kuralları: ${error.value}`, { tone: 'bad' });
  } finally {
    busy.value = false;
  }
}
const undo = () => {
  Object.assign(form, saved.value);
  error.value = '';
};
/** Çubuk kalkarken klavye odağı düğmesiyle birlikte kaybolmasın. */
const keepFocus = (bar) => bar.querySelector(':focus-visible') && document.querySelector('#main h1')?.focus();
</script>

<template>
  <div>
    <PageHead title="Yoklama kuralları" tab="Ayarlar · Yoklama kuralları" sub="Kendi kuralını kullanmayan bütün derslere uygulanır" />
    <StateCard v-if="loadError && !saved" title="Kurallar yüklenemedi" :text="errorText(loadError, 'Kurum bilgisi okunamadı')" error :retry="load" />
    <template v-else-if="!saved"><Skel title :rows="2" /><Skel title :rows="3" /></template>
    <template v-else>
      <section class="card" aria-labelledby="r-saat">
        <div class="card-h"><h2 id="r-saat">Yoklama saatleri</h2></div>
        <div class="rule">
          <div class="txt"><b>Açılış</b><p>Öğrenci dersin başlamasına bu kadar kala yoklama verebilir.</p><small v-if="was('defaults.openBeforeMin', min)">{{ was('defaults.openBeforeMin', min) }}</small></div>
          <Stepper v-model="form.openBeforeMin" label="Açılış, dersten önce" :min="0" :max="30" :step="5" :show="min" :disabled="busy" />
        </div>
        <div class="rule">
          <div class="txt"><b>Geç sayılma</b><p>Ders başladıktan bu kadar sonra gelen Geç yazılır, devamsız sayılmaz.</p><small v-if="was('defaults.lateAfterMin', min)">{{ was('defaults.lateAfterMin', min) }}</small></div>
          <Stepper v-model="form.lateAfterMin" label="Geç sayılma, ders başından sonra" :min="5" :max="60" :step="5" :show="min" :disabled="busy" />
        </div>
        <div class="ex">
          <p class="lb">Saat 10:00'da başlayan derste</p>
          <ol>
            <li v-for="h in hours" :key="h.text" :class="{ late: h.late }"><b class="num">{{ h.t }}</b><span>{{ h.text }}</span></li>
          </ol>
        </div>
        <p class="note"><Icon name="info" /><span>
          Yeni planlanan oturumlara işler. Takvimdeki oturumlar eski kuralıyla kalır; dersin programı ya da dönemin tarihleri ve tatilleri değişince kalan oturumlar yeni kurala geçer.
          <template v-if="own.length"> {{ courseList(own) }} kendi kuralını kullanıyor, bu ayardan etkilenmez.</template>
        </span></p>
      </section>

      <section class="card" aria-labelledby="r-devam">
        <div class="card-h"><h2 id="r-devam">Devamsızlık ve düzeltme</h2></div>
        <div class="rule">
          <div class="txt"><b>Devamsızlık sınırı</b><p>14 haftalık derste <strong class="num">{{ rights }} hak</strong>. Öğrencinin hakkı, dersin bir sonraki yoklaması kapanınca yenilenir.</p><small v-if="was('absenceLimitPct', pct)">{{ was('absenceLimitPct', pct) }}</small></div>
          <Stepper v-model="form.absenceLimitPct" label="Devamsızlık sınırı" :min="10" :max="50" :step="5" :show="pct" :disabled="busy" />
        </div>
        <label class="rule opt">
          <span class="txt"><b>Sınır uyarısı</b><span class="p">Son hakkı kalan öğrenciye bildirim {{ form.notifyNearLimit ? 'gider' : 'gitmez' }}. Bildirimler henüz başlamadı, seçimin saklanır.</span><small v-if="was('notifyNearLimit', String)">Şu an {{ saved.notifyNearLimit ? 'açık' : 'kapalı' }}</small></span>
          <input v-model="form.notifyNearLimit" type="checkbox" role="switch" class="tg" :disabled="busy" />
        </label>
        <label class="rule opt">
          <span class="txt"><b>Düzeltmeye süre sınırı</b><span class="p">{{ form.limited ? 'Süre dolunca yoklamayı yalnız bölüm ve kurum yöneticisi düzeltir.' : 'Öğretmen geçmiş yoklamayı istediği zaman düzeltir.' }} Hemen işler.</span><small v-if="was('editWindowDays', days)">{{ was('editWindowDays', days) }}</small></span>
          <input v-model="form.limited" type="checkbox" role="switch" class="tg" :disabled="busy" />
        </label>
        <div v-if="form.limited" class="rule sub">
          <div class="txt"><p>Öğretmen, ders bittikten sonra <strong class="num">{{ form.editWindowDays }} gün</strong> boyunca düzeltebilir.</p></div>
          <Stepper v-model="form.editWindowDays" label="Düzeltme süresi" :min="1" :max="90" :show="days" :disabled="busy" />
        </div>
      </section>
    </template>

    <Transition name="bar" @before-leave="keepFocus">
      <div v-if="n" class="bar stickbar">
        <p v-if="error" class="err" role="alert"><Icon name="alert" small />{{ error }}</p>
        <p v-else-if="slow" class="err slow" role="status">Sunucudan cevap gelmedi. Bağlantı gelince kaydedilir, sekmeyi kapatma.</p>
        <b class="num" role="status">{{ n }} değişiklik</b>
        <button type="button" class="btn ghost sm" :disabled="busy" @click="undo">Vazgeç</button>
        <button type="button" class="btn blue sm" :aria-busy="busy" @click="save">{{ busy ? 'Kaydediliyor' : 'Kaydet' }}</button>
      </div>
    </Transition>
  </div>
</template>

<style scoped>
.rule{display:flex;align-items:center;gap:12px 24px;padding:14px 0;border-top:1px solid var(--line)}
.card-h + .rule{border-top:0;padding-top:2px}
.rule.sub{margin-top:-6px;padding-top:0;border-top:0}
.txt{flex:1;min-width:0}
.txt b{display:block;font-size:15.5px;font-weight:800}
.txt p,.txt .p{display:block;max-width:74ch;margin-top:2px;font-size:14px;font-weight:500;color:var(--muted)}
.txt strong{font-weight:800;color:var(--ink)}
.txt small{display:block;margin-top:4px;font-size:13px;font-weight:700;color:var(--brand-d)}
.stepper{flex:none}
.ex{margin:2px 0 14px;padding:14px 18px;border-radius:20px;background:var(--soft)}
.ex ol{display:grid;grid-auto-flow:column;grid-auto-columns:minmax(0,1fr);gap:6px}
.ex li{padding-top:12px;border-top:6px solid var(--ok-fill)}
.ex li:first-child{border-radius:3px 0 0 3px}
.ex li:last-child{border-radius:0 3px 3px 0}
.ex li.late{border-color:var(--warn)}
.ex li b{display:block;font-size:24px;font-weight:800;letter-spacing:-.03em;line-height:1.1}
.ex li span{display:block;margin-top:3px;font-size:13px;font-weight:600;color:var(--muted)}
.bar{position:sticky;bottom:calc(20px + var(--nav));z-index:20;align-self:center;display:flex;flex-wrap:wrap;align-items:center;gap:8px;max-width:100%;padding:8px 8px 8px 22px;border-radius:28px;background:var(--ink);color:#fff;box-shadow:var(--lift)}
.bar b{margin-right:14px;font-weight:800}
.bar .btn.ghost{background:var(--dark-line);color:#fff;box-shadow:none}
.bar :focus-visible{outline-color:#fff}
.err{display:flex;align-items:center;gap:8px;width:0;min-width:100%;padding:6px 14px 2px 0;font-size:14px;font-weight:700;color:var(--dark-bad)}
.err.slow{color:#fff}
.bar-enter-active,.bar-leave-active{transition:transform .35s var(--ease),opacity .2s}
.bar-enter-from,.bar-leave-to{transform:translateY(20px);opacity:0}
@media (max-width:760px){
  .rule:not(.opt){flex-wrap:wrap}
  .rule:not(.opt) .txt{flex-basis:100%}
  .rule:not(.opt) .stepper{width:100%;justify-content:space-between}
  .ex{padding:14px}
  .ex li b{font-size:20px}
}
@media (max-width:360px){
  .bar{padding:12px}
  .bar b{flex-basis:100%;margin:0 10px}
  .bar .btn{flex:1}
}
</style>
