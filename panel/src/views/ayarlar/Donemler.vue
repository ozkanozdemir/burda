<script setup>
// Dönemler ve tatiller. Tarih ya da tatil değişince planEventsTerm dönemin derslerini yeniden planlar: yoklaması açılmamış
// gelecek oturumlar düşer ya da geri gelir, telafiler ve elle taşınanlar yerinde kalır. Kaydetmeden önce sayısı yazılır.
import { computed, reactive, ref } from 'vue';
import Field from '../../components/Field.vue';
import Icon from '../../components/Icon.vue';
import PageHead from '../../components/PageHead.vue';
import Skel from '../../components/Skel.vue';
import StateCard from '../../components/StateCard.vue';
import { addHoliday, createRecord, removeHoliday, saveTerm, slug, watchCourses, watchTerms } from '../../data.js';
import { errorText, expandSchedule, isoDay, shortDate, termWeeks } from '../../format.js';
import { ask, now, toast } from '../../ui.js';
import FormModal from './FormModal.vue';
import { courseList, needOnline, useList } from './ortak.js';

const terms = useList(watchTerms);
const courses = useList(watchCourses);

// ---------- tarihler ----------
const DAY = 86_400_000;
const at = (iso) => Date.parse(`${iso}T12:00:00+03:00`);
const fmt = (o) => new Intl.DateTimeFormat('tr-TR', { timeZone: 'Europe/Istanbul', day: 'numeric', month: 'long', ...o });
const withYear = fmt({ year: 'numeric' });
const withDay = fmt({ weekday: 'long' });
const withBoth = fmt({ year: 'numeric', weekday: 'long' });
const days = (a, b) => Math.round((at(b) - at(a)) / DAY) + 1;
/** Yıl yazılırken alan "0002-02-15" gibi değerler verir; tamamlanmadan hata gösterilmez. */
const full = (iso) => /^20\d\d-\d\d-\d\d$/.test(iso ?? '');
const span = (a, b) => (a.slice(0, 4) === b.slice(0, 4) ? `${shortDate(a)} – ${withYear.format(at(b))}` : `${withYear.format(at(a))} – ${withYear.format(at(b))}`);

const today = computed(() => isoDay(now.value));
const dated = (t) => full(t.startDate) && full(t.endDate);
const when = (t) => (!dated(t) ? 'next' : t.endDate < today.value ? 'past' : t.startDate > today.value ? 'next' : 'now');
const current = computed(() => terms.list.filter((t) => when(t) !== 'past').sort((a, b) => (when(b) === 'now') - (when(a) === 'now')));
const past = computed(() => terms.list.filter((t) => when(t) === 'past').reverse());
const showPast = ref(false);
const cards = computed(() => (showPast.value || !current.value.length ? [...current.value, ...past.value] : current.value));

const week = (t) => Math.floor((days(t.startDate, today.value) - 1) / 7) + 1;
const inTerm = (t) => courses.list.filter((c) => c.termId === t.id && c.status !== 'archived');
const place = (t) => {
  if (!dated(t)) return '';
  if (when(t) === 'past') return 'Bitti';
  const left = days(today.value, t.startDate) - 1;
  return left === 1 ? 'Yarın başlıyor' : left < 60 ? `${left} gün sonra başlıyor` : `${Math.round(left / 7)} hafta sonra başlıyor`;
};

const hStart = (h) => (typeof h === 'string' ? h : h.start);
const hEnd = (h) => (typeof h === 'string' ? h : h.end);
const holidays = (t) => [...(t.holidays ?? [])].filter((h) => full(hStart(h)) && full(hEnd(h))).sort((a, b) => hStart(a).localeCompare(hStart(b)));
const hName = (h) => (hStart(h) === hEnd(h) ? shortDate(hStart(h)) : `${shortDate(hStart(h))} – ${shortDate(hEnd(h))}`);
const hMeta = (h) => (hStart(h) === hEnd(h) ? withDay.formatToParts(at(hStart(h))).find((p) => p.type === 'weekday').value : `${days(hStart(h), hEnd(h))} gün`);

// ---------- takvime etkisi ----------
/** Haftalık programa göre gelecekte kalan oturumlar: "ders|gün saat" → ders. */
const plan = (list, term) => new Map(list.flatMap((c) => expandSchedule(c.schedule ?? [], term).sessions.map((s) => [`${c.id}|${s.date} ${s.start}`, c])));
/** Dönem böyle olursa düşen ve eklenen oturumlar; dersler okunamadıysa null. */
function effect(before, after) {
  if (courses.loading || courses.error) return null;
  const list = inTerm(before);
  const a = plan(list, before);
  const b = plan(list, after);
  const diff = (x, y) => {
    const only = [...x].filter(([k]) => !y.has(k));
    return { n: only.length, codes: courseList([...new Set(only.map(([, c]) => c))]) };
  };
  return { gone: diff(a, b), added: diff(b, a) };
}

// ---------- pencere: dönem ----------
const win = reactive({ open: false, t: null, name: '', startDate: '', endDate: '', tried: false });
const openTerm = (t) => Object.assign(win, { open: true, t, name: t?.name ?? '', startDate: t?.startDate ?? '', endDate: t?.endDate ?? '', tried: false });
const termChanges = computed(() => Object.fromEntries(['name', 'startDate', 'endDate'].map((k) => [k, win[k].trim()]).filter(([k, v]) => v !== (win.t?.[k] ?? ''))));
const termErrors = computed(() => {
  const e = {};
  const key = slug(win.name);
  const same = key && terms.list.find((t) => t.id !== win.t?.id && (t.id === key || slug(t.name ?? '') === key));
  if (same) e.name = `${same.name ?? 'Bu dönem'} zaten var.`;
  else if (win.tried && !key) e.name = 'Dönemin adını yaz.';
  if (win.tried && !full(win.startDate)) e.startDate = 'Başlangıç gününü seç.';
  if (win.tried && !full(win.endDate)) e.endDate = 'Bitiş gününü seç.';
  if (dated(win)) {
    if (win.endDate < win.startDate) e.endDate = 'Bitiş başlangıçtan önce olamaz.';
    else if (days(win.startDate, win.endDate) > 366) e.endDate = 'Dönem en çok bir yıl sürer. Yılı kontrol et.';
  }
  return e;
});
const datesOk = computed(() => dated(win) && !termErrors.value.startDate && !termErrors.value.endDate);
const clash = computed(() => (datesOk.value ? terms.list.find((t) => t.id !== win.t?.id && dated(t) && t.startDate <= win.endDate && t.endDate >= win.startDate) : null));
const termEffect = computed(() => (win.t && dated(win.t) && datesOk.value ? effect(win.t, { ...win.t, startDate: win.startDate, endDate: win.endDate }) : null));
const moved = computed(() => 'startDate' in termChanges.value || 'endDate' in termChanges.value);
const checkTerm = () => (win.tried = true) && !Object.keys(termErrors.value).length;
async function submitTerm() {
  // Cevap gelince başka pencere açık olabilir: söz önceden kurulur.
  const said = !win.t ? `${win.name.trim()} eklendi` : moved.value && inTerm(win.t).length ? 'Dönem kaydedildi, dersler yeniden planlanıyor' : 'Dönem kaydedildi';
  if (!win.t) await createRecord('terms', slug(win.name), { name: win.name.trim(), startDate: win.startDate, endDate: win.endDate, holidays: [] });
  else if (Object.keys(termChanges.value).length) await saveTerm(win.t.id, termChanges.value);
  toast(said);
}

// ---------- pencere: tatil ----------
const hol = reactive({ open: false, t: null, start: '', end: '', tried: false });
const openHoliday = (t) => Object.assign(hol, { open: true, t, start: '', end: '', tried: false });
const holItem = computed(() => (full(hol.end) && hol.end !== hol.start ? { start: hol.start, end: hol.end } : hol.start));
const holErrors = computed(() => {
  const e = {};
  if (hol.tried && !full(hol.start)) e.start = 'Tatilin ilk gününü seç.';
  if (!full(hol.start)) return e;
  const end = full(hol.end) ? hol.end : hol.start;
  if (end < hol.start) return { end: 'Son gün ilk günden önce olamaz.' };
  if (dated(hol.t)) {
    if (hol.start < hol.t.startDate || hol.start > hol.t.endDate) return { start: `Dönem ${span(hol.t.startDate, hol.t.endDate)} arasında.` };
    if (end > hol.t.endDate) return { end: `Dönem ${withYear.format(at(hol.t.endDate))} günü bitiyor.` };
  }
  const same = holidays(hol.t).find((h) => hStart(h) <= end && hEnd(h) >= hol.start);
  if (same) e.start = `${hName(same)} zaten tatil. Değiştirmek için önce onu kaldır.`;
  return e;
});
const holEffect = computed(() => (full(hol.start) && !holErrors.value.start && !holErrors.value.end ? effect(hol.t, { ...hol.t, holidays: [...(hol.t.holidays ?? []), holItem.value] }) : null));
const checkHoliday = () => (hol.tried = true) && !Object.keys(holErrors.value).length;
async function submitHoliday() {
  const h = holItem.value;
  await addHoliday(hol.t.id, h);
  toast(`${hName(h)} tatil olarak eklendi`);
}
async function dropHoliday(t, h) {
  const e = effect(t, { ...t, holidays: t.holidays.filter((x) => x !== h) });
  const text = !e ? 'Dönemin gelecek oturumları yeniden planlanır.' : e.added.n ? `Haftalık programa göre en çok ${e.added.n} oturum takvime geri gelir: ${e.added.codes}.` : 'Bu günlerde gelecek oturum yok, takvim değişmez.';
  if (!(await ask({ title: `${hName(h)} tatili kaldırılsın mı?`, text, yes: 'Tatili kaldır' }))) return;
  try {
    needOnline();
    await removeHoliday(t.id, h);
    toast(`${hName(h)} artık tatil değil`);
  } catch (err) {
    toast(errorText(err, 'Tatil kaldırılamadı'), { tone: 'bad' });
  }
}
</script>

<template>
  <div>
    <PageHead title="Dönemler ve tatiller" tab="Ayarlar · Dönemler" sub="Derslerin oturumları dönem tarihlerinden kendiliğinden oluşur">
      <button v-if="!terms.loading && !terms.error" type="button" class="btn blue sm" @click="openTerm(null)"><Icon name="plus" small />Dönem ekle</button>
    </PageHead>
    <StateCard v-if="terms.error" title="Dönemler yüklenemedi" :text="errorText(terms.error, 'Dönemler okunamadı')" error :retry="terms.retry" />
    <template v-else-if="terms.loading"><Skel title :rows="2" /><Skel title :rows="1" /></template>
    <StateCard v-else-if="!terms.list.length" icon="cal" title="Henüz dönem yok" text="Ders açmak için bir dönem gerekir. Başlangıcını ve bitişini yaz, oturumlar bu tarihler arasında oluşur." />
    <template v-else>
      <section v-for="t in cards" :key="t.id" class="card term" :aria-label="t.name ?? t.id">
        <header>
          <div class="grow">
            <h2>{{ t.name ?? t.id }}<span v-if="when(t) === 'now'" class="chip blue"><i class="d" />Şimdi</span></h2>
            <p>{{ dated(t) ? span(t.startDate, t.endDate) : 'Tarihleri yazılmamış' }}</p>
          </div>
          <button type="button" class="btn ghost sm" :aria-label="`${t.name ?? t.id} dönemini düzenle`" @click="openTerm(t)"><Icon name="pen" small />Düzenle</button>
        </header>
        <template v-if="when(t) === 'now'">
          <p class="wk"><b class="big">{{ week(t) }}</b><span class="num">. hafta, toplam {{ termWeeks(t) }}</span><span v-if="inTerm(t).length" class="num end">{{ inTerm(t).length }} ders</span></p>
          <div class="meter"><i :style="{ width: `${(100 * days(t.startDate, today)) / days(t.startDate, t.endDate)}%` }" /></div>
        </template>
        <p v-else class="muted sum num">{{ [place(t), termWeeks(t) ? `${termWeeks(t)} hafta` : '', inTerm(t).length ? `${inTerm(t).length} ders` : ''].filter(Boolean).join(' · ') }}</p>
        <div v-if="dated(t)" class="hol">
          <h3>Tatiller</h3>
          <ul>
            <li v-for="h in holidays(t)" :key="hStart(h)" :class="{ gone: hEnd(h) < today }">
              <span><b>{{ hName(h) }}</b><small>{{ hMeta(h) }}</small></span>
              <button type="button" class="ib" :aria-label="`${hName(h)} tatilini kaldır`" @click="dropHoliday(t, h)"><Icon name="x" small /></button>
            </li>
            <li class="add"><button type="button" class="btn soft sm" @click="openHoliday(t)"><Icon name="plus" small />Tatil ekle</button></li>
          </ul>
        </div>
      </section>
      <button v-if="past.length && current.length" type="button" class="btn ghost sm pastbtn" :aria-expanded="showPast" @click="showPast = !showPast">{{ showPast ? 'Geçmiş dönemleri gizle' : `Geçmiş dönemler (${past.length})` }}</button>
      <p class="note"><Icon name="info" /><span>Tatile denk gelen oturum iptal olur. Tarih ve tatil değişikliği yalnız yoklaması açılmamış gelecek oturumlara işler; telafiler ve elle taşınan oturumlar yerinde kalır.</span></p>
    </template>

    <FormModal v-if="win.open" :title="win.t ? win.t.name ?? 'Dönem' : 'Dönem ekle'" :check="checkTerm" :submit="submitTerm" :dirty="Object.keys(termChanges).length > 0" :save="win.t ? 'Kaydet' : 'Ekle'" :reasons="{ exists: 'Bu dönem az önce eklendi. Başka bir ad yaz.' }" @close="win.open = false">
      <template #default="{ busy }">
        <Field v-slot="f" label="Ad" :error="termErrors.name">
          <div :class="['inp', { bad: termErrors.name }]"><input :id="f.id" v-bind="f.aria" v-model="win.name" :autofocus="!win.t" placeholder="Örneğin 2027 Güz" maxlength="40" autocomplete="off" :disabled="busy" /></div>
        </Field>
        <div class="two">
          <Field v-slot="f" label="Başlangıç" :error="termErrors.startDate" :help="full(win.startDate) ? withBoth.format(at(win.startDate)) : 'Derslerin ilk günü'">
            <div :class="['inp', { bad: termErrors.startDate }]"><input :id="f.id" v-bind="f.aria" v-model="win.startDate" type="date" class="num" :disabled="busy" /></div>
          </Field>
          <Field v-slot="f" label="Bitiş" :error="termErrors.endDate" :help="full(win.endDate) ? withBoth.format(at(win.endDate)) : 'Derslerin son günü'">
            <div :class="['inp', { bad: termErrors.endDate }]"><input :id="f.id" v-bind="f.aria" v-model="win.endDate" type="date" class="num" :min="win.startDate" :disabled="busy" /></div>
          </Field>
        </div>
        <div role="status" class="fx">
          <p v-if="datesOk" class="weeks"><b class="big">{{ termWeeks(win) }}</b> hafta</p>
          <div v-if="clash" class="box warn"><Icon name="alert" /><div>{{ clash.name ?? 'Başka bir dönem' }} ile çakışıyor<p>O dönem {{ span(clash.startDate, clash.endDate) }}. Çakışan günlerde iki dönemin dersleri de takvime girer.</p></div></div>
          <template v-if="moved && termEffect">
            <div v-if="termEffect.gone.n" class="box warn"><Icon name="alert" /><div>Programa göre {{ termEffect.gone.n }} oturum iptal olur<p>{{ termEffect.gone.codes }}. Telafiler ve elle taşınanlar yerinde kalır.</p></div></div>
            <div v-if="termEffect.added.n" class="box blue"><Icon name="cal" /><div>Programa göre en çok {{ termEffect.added.n }} oturum eklenir<p>{{ termEffect.added.codes }}</p></div></div>
          </template>
        </div>
      </template>
    </FormModal>

    <FormModal v-if="hol.open" :title="`Tatil ekle · ${hol.t.name ?? ''}`" :check="checkHoliday" :submit="submitHoliday" :dirty="!!hol.start" save="Tatili ekle" saving="Ekleniyor" @close="hol.open = false">
      <template #default="{ busy }">
        <div class="two">
          <Field v-slot="f" label="İlk gün" :error="holErrors.start" :help="full(hol.start) ? withBoth.format(at(hol.start)) : ''">
            <div :class="['inp', { bad: holErrors.start }]"><input :id="f.id" v-bind="f.aria" v-model="hol.start" autofocus type="date" class="num" :min="hol.t.startDate" :max="hol.t.endDate" :disabled="busy" /></div>
          </Field>
          <Field v-slot="f" label="Son gün" :error="holErrors.end" :help="full(hol.end) ? withBoth.format(at(hol.end)) : 'Tek günse boş bırak'">
            <div :class="['inp', { bad: holErrors.end }]"><input :id="f.id" v-bind="f.aria" v-model="hol.end" type="date" class="num" :min="hol.start || hol.t.startDate" :max="hol.t.endDate" :disabled="busy" /></div>
          </Field>
        </div>
        <div role="status" class="fx">
          <div v-if="holEffect?.gone.n" class="box warn"><Icon name="alert" /><div>Programa göre {{ holEffect.gone.n }} oturum iptal olur<p>{{ holEffect.gone.codes }}. Telafiler ve elle taşınanlar yerinde kalır.</p></div></div>
          <div v-else-if="holEffect" class="box"><Icon name="cal" />Bu günlerde programda gelecek oturum yok.</div>
        </div>
      </template>
    </FormModal>
  </div>
</template>

<style scoped>
.term{display:flex;flex-direction:column;gap:14px;padding:26px}
.term header{display:flex;align-items:flex-start;gap:12px}
.term h2{display:flex;flex-wrap:wrap;align-items:center;gap:6px 12px;font-size:23px;font-weight:800;letter-spacing:-.025em;line-height:1.2}
.term header p{margin-top:3px;font-weight:600;color:var(--muted)}
.wk{display:flex;align-items:baseline;font-weight:700;color:var(--ink-2)}
.wk .end{margin-left:auto}
.meter{margin-top:-6px}
.meter i{background:var(--brand)}
.sum{margin-top:-8px;font-weight:600}
.hol{padding-top:16px;border-top:1px solid var(--line)}
.hol h3{margin-bottom:10px;font-size:14px;font-weight:800}
.hol ul{display:flex;flex-wrap:wrap;gap:8px}
.hol li:not(.add){display:flex;align-items:center;gap:6px;min-height:52px;padding:6px 6px 6px 16px;border-radius:18px;background:var(--soft)}
.hol li b,.hol li small{display:block;line-height:1.3}
.hol li b{font-size:14.5px;font-weight:800}
.hol li small{font-size:12.5px;font-weight:600;color:var(--muted)}
.hol li.gone b{font-weight:700;color:var(--muted)}
.hol .add .btn{min-height:52px;border-radius:18px;color:var(--brand-d)}
.pastbtn{align-self:flex-start}
.fx{display:flex;flex-direction:column;gap:10px}
.fx:empty{display:none}
.weeks{font-weight:700;color:var(--muted)}
.weeks b{margin-right:2px;color:var(--ink)}
@media (max-width:760px){
  .term{padding:20px 18px}
  .hol li:not(.add){flex:1 1 100%;justify-content:space-between}
  .hol .add,.hol .add .btn{width:100%}
}
</style>
