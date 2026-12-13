<script setup>
// Oturum ayrıntısı, yoklama listesi (PROJE.md §3.5, §4.1): bütün liste, durum süzgeci, elle düzeltme, Derse ekle ve
// Öğretmene bildir istekleri.
import { computed, nextTick, ref, watch } from 'vue';
import { useRoute } from 'vue-router';
import Icon from '../components/Icon.vue';
import Avatar from '../components/Avatar.vue';
import RequestsCard from '../components/RequestsCard.vue';
import { session } from '../session.js';
import { addToCourse, correct } from '../data.js';
import { useEvent } from '../useEvent.js';
import { dayName, isoDay, maskNo, ms, phase, range, REASONS, REQUEST_FIX, REQUEST_REASONS, STATUS, timeSec } from '../format.js';

const route = useRoute();
const { event, rows, counts, requestRows, error, loading } = useEvent(computed(() => route.params.id));

const FILTERS = [
  ['all', 'Tümü'],
  ['unlisted', 'Listede yok'],
  ['absent', 'Gelmedi'],
  ['excused', 'Mazeretli'],
  ['late', 'Geç'],
  ['present', 'Burda'],
];
const filter = ref('all');
const ORDER = { unlisted: 0, absent: 1, excused: 2, late: 3, present: 4 };
const shown = computed(() =>
  rows.value
    .filter((r) => filter.value === 'all' || r.status === filter.value)
    .sort((a, b) => (ORDER[a.status] ?? 5) - (ORDER[b.status] ?? 5) || a.name.localeCompare(b.name, 'tr')),
);
const countOf = (f) => (f === 'all' ? rows.value.length : counts.value[f]);

const came = computed(() => counts.value.present + counts.value.late);
const rate = computed(() => {
  const base = counts.value.roster - counts.value.excused;
  return base > 0 ? `%${Math.round((came.value / base) * 100)}` : '—';
});
const p = computed(() => (event.value ? phase(event.value) : null));
const state = computed(() => ({ live: 'yoklama açık', soon: 'henüz açılmadı', done: 'yoklama kapandı', cancelled: 'iptal edildi' })[p.value]);

// Düzeltme süresi: öğretmen bitişten sonra editWindowDays gün; bölüm ve kurum yöneticisi her zaman.
const canEdit = computed(() => {
  const e = event.value;
  if (!e || e.status === 'cancelled') return false;
  if (session.instAdmin || session.roles.includes('dept_admin')) return true;
  // Alan yoksa 14 gün (PROJE.md), null sınırsız.
  const inst = session.instDoc ?? {};
  const days = 'editWindowDays' in inst ? inst.editWindowDays : 14;
  return days == null || Date.now() < ms(e.endAt) + days * 86_400_000;
});

const source = (r) => {
  if (!r.att) return '—';
  if (r.att.editedBy && r.att.reason) return `Elle · ${r.att.reason.toLocaleLowerCase('tr-TR')}`;
  if (r.att.source === 'manual') return 'Elle';
  return r.att.deviceId ?? 'uygulama';
};

// ---------- düzeltme kutusu ----------
const sel = ref(null);
const to = ref('present');
const reason = ref(REASONS[0]);
const note = ref('');
const saving = ref(false);
const saveError = ref('');
const flash = ref(null);
const selRow = computed(() => rows.value.find((r) => r.sid === sel.value) ?? null);
// Seçili öğrencinin açık isteği: kutuda görünür; Gelmedi dışında bir duruma düzeltilince "Düzeltildi" olarak kapanır.
const selReq = computed(() => requestRows.value.find((q) => q.sid === sel.value && q.open) ?? null);
/** [q]: Düzelt istekten geldi, kutu istekteki seçeneğe göre dolar. */
function pick(r, q = null) {
  if (r.status === 'unlisted') return;
  sel.value = r.sid;
  const [presetTo, presetReason] = (q && REQUEST_FIX[q.reason]) || [];
  to.value = presetTo ?? (r.status === 'present' ? 'late' : 'present');
  reason.value = presetReason ?? (r.att?.reason && REASONS.includes(r.att.reason) ? r.att.reason : REASONS[0]);
  note.value = '';
  saveError.value = '';
}
watch(() => route.params.id, () => (sel.value = null));

const fixBox = ref(null);
function fixFrom(q) {
  filter.value = 'all';
  pick(q.row, q);
  nextTick(() => fixBox.value?.scrollIntoView({ behavior: 'smooth', block: 'nearest' }));
}
// Bugün ekranındaki Düzelt buraya ?istek=<öğrenci> ile gelir: liste yüklenince o isteğin kutusu açılır.
watch(
  () => [route.query.istek, requestRows.value.length],
  () => {
    const q = requestRows.value.find((x) => x.sid === route.query.istek && x.open && x.row);
    if (q && sel.value !== q.sid) fixFrom(q);
  },
  { immediate: true },
);

async function save() {
  const r = selRow.value;
  if (!r) return;
  saving.value = true;
  saveError.value = '';
  try {
    await correct(event.value, r.sid, r.att, {
      to: to.value,
      from: r.status,
      reason: reason.value,
      note: note.value.trim(),
      no: r.no,
      name: r.name,
      fixRequest: !!selReq.value && to.value !== 'absent',
    });
    flash.value = r.sid;
    sel.value = null;
    setTimeout(() => (flash.value = null), 2400);
  } catch (e) {
    saveError.value = e.code === 'permission-denied' ? 'Kaydedilemedi: düzeltme süresi geçmiş ya da yetkin yok.' : `Kaydedilemedi (${e.code ?? e.message}).`;
  } finally {
    saving.value = false;
  }
}

const adding = ref(null);
async function add(r) {
  adding.value = r.sid;
  try {
    await addToCourse(event.value, r.att);
  } catch (e) {
    alert(`Derse eklenemedi: ${e.code ?? e.message}`);
  } finally {
    adding.value = null;
  }
}

// CSV (Excel Türkçe ayarda ; bekler, BOM ile UTF-8 açar).
function exportCsv() {
  const e = event.value;
  const lines = [['Numara', 'Ad', 'Durum', 'Kayıt saati', 'Kaynak', 'Not'].join(';')];
  for (const r of [...rows.value].sort((a, b) => String(a.no).localeCompare(String(b.no)))) {
    lines.push([r.no, r.name, STATUS[r.status]?.label ?? '', r.at ? timeSec(r.at) : '', source(r), r.att?.note ?? ''].map((v) => `"${String(v ?? '').replaceAll('"', '""')}"`).join(';'));
  }
  const blob = new Blob(['﻿' + lines.join('\r\n')], { type: 'text/csv;charset=utf-8' });
  const a = Object.assign(document.createElement('a'), { href: URL.createObjectURL(blob), download: `${e.courseId}-${isoDay(e.startAt)}.csv` });
  a.click();
  URL.revokeObjectURL(a.href);
}
</script>

<template>
  <RouterLink class="back" :to="event ? `/dersler/${event.courseId}` : '/dersler'"><Icon name="back" small />Ders</RouterLink>
  <p v-if="error" class="err">{{ error }}</p>
  <div v-else-if="!loading && !event" class="card"><p class="empty">Oturum bulunamadı.</p></div>

  <template v-if="event">
    <div class="ptop">
      <div class="t">
        <h3>{{ event.title }}</h3>
        <span>{{ event.courseId?.toLocaleUpperCase('tr-TR') }} · {{ dayName(event.startAt) }} <span class="num">{{ range(event) }}</span> · {{ event.roomId }} · {{ state }}<template v-if="event.kind === 'makeup'"> · telafi</template><template v-if="event.status === 'cancelled' && event.cancelReason"> · {{ event.cancelReason === 'schedule' ? 'programdan çıktı' : event.cancelReason }}</template></span>
      </div>
      <RouterLink v-if="canEdit && ['planned', 'open'].includes(event.status)" class="btn ghost sm" :to="`/oturum/${event.id}/duzenle`">Oturumu düzenle</RouterLink>
      <button class="btn ghost sm" @click="exportCsv"><Icon name="download" small />CSV indir</button>
    </div>

    <div class="card lsum">
      <div class="sumrow">
        <div class="sum"><b class="num">{{ came }} / {{ counts.roster }}</b><span>Geldi</span></div>
        <div class="sum"><b class="num">{{ rate }}</b><span>Devam, mazeretliler hariç</span></div>
        <div class="sum"><b class="num">{{ counts.manual }}</b><span>Elle işlenen</span></div>
        <p class="audit"><Icon name="shield" small />Kayıt silinmez. Her düzeltme kim, ne zaman ve neden bilgisiyle saklanır.</p>
      </div>
    </div>

    <RequestsCard v-if="requestRows.length" :event-id="event.id" :requests="requestRows" :can-edit="canEdit" @fix="fixFrom" />

    <div class="hscroll">
      <div class="seg">
        <button v-for="[k, label] in FILTERS" :key="k" :aria-pressed="filter === k" @click="filter = k">{{ label }}<span class="ct num">{{ countOf(k) }}</span></button>
      </div>
    </div>

    <div class="lgrid">
      <div class="card">
        <div class="tscroll">
          <table class="att">
            <thead><tr><th scope="col">Öğrenci</th><th scope="col">Kayıt</th><th scope="col">Durum</th><th scope="col"><span class="sr">İşlem</span></th></tr></thead>
            <tbody>
              <tr v-for="r in shown" :key="r.sid" :class="{ unl: r.status === 'unlisted', sel: r.sid === sel, flash: r.sid === flash }" @click="canEdit && pick(r)">
                <td><div class="nm"><Avatar :name="r.name" :size="34" /><div><b>{{ r.name }}</b><small class="num">{{ maskNo(r.no) }}</small></div></div></td>
                <td><span class="num">{{ r.at && r.att?.deviceTime ? timeSec(r.at) : '—' }}</span><small>{{ source(r) }}</small></td>
                <td><span :class="['chip', STATUS[r.status]?.chip]">{{ STATUS[r.status]?.label ?? '—' }}</span></td>
                <td class="ac">
                  <button v-if="r.status === 'unlisted'" class="btn dark sm" style="height:32px;font-size:13px" :disabled="adding === r.sid || !canEdit" @click.stop="add(r)">Derse ekle</button>
                  <button v-else-if="canEdit" class="lbtn" @click.stop="pick(r)">Düzelt</button>
                </td>
              </tr>
            </tbody>
          </table>
        </div>
        <p v-if="!shown.length" class="empty">Bu süzgeçte kayıt yok.</p>
      </div>

      <aside ref="fixBox" class="card fix" aria-live="polite">
        <div class="card-h"><h4>Kaydı düzelt</h4></div>
        <template v-if="selRow">
          <div class="who1"><Avatar :name="selRow.name" :size="44" /><div><b>{{ selRow.name }}</b><small class="num">{{ maskNo(selRow.no) }}</small></div></div>
          <p class="fnow">Şu an <span :class="['chip', STATUS[selRow.status]?.chip]">{{ STATUS[selRow.status]?.label }}</span></p>
          <p v-if="selReq" class="pend"><Icon name="hand" small /><span>Öğrenci bildirdi: {{ REQUEST_REASONS[selReq.reason] ?? selReq.reason }}<template v-if="selReq.note"> · “{{ selReq.note }}”</template>. Gelmedi dışında bir duruma düzeltince istek kapanır.</span></p>
          <div class="fld">
            <span id="lb-fs" class="lb">Yeni durum</span>
            <div class="opts" role="group" aria-labelledby="lb-fs">
              <button v-for="k in ['present', 'late', 'excused', 'absent']" :key="k" :aria-pressed="to === k" @click="to = k">{{ STATUS[k].label }}</button>
            </div>
          </div>
          <div class="fld">
            <label for="f-why">Gerekçe</label>
            <div class="inp"><select id="f-why" v-model="reason" style="appearance:none"><option v-for="x in REASONS" :key="x">{{ x }}</option></select><Icon name="down" /></div>
          </div>
          <div class="fld">
            <label for="f-note">Not</label>
            <div class="inp"><input id="f-note" v-model="note" placeholder="İsteğe bağlı" maxlength="200"></div>
            <p class="help">Sağlık ayrıntısı yazmayın. Değişiklik kaydın geçmişine eklenir.</p>
          </div>
          <p v-if="saveError" class="err">{{ saveError }}</p>
          <div class="acts">
            <button class="btn ghost sm" @click="sel = null">Vazgeç</button>
            <button class="btn blue sm" :disabled="saving || to === selRow.status" @click="save">{{ saving ? 'Kaydediliyor…' : 'Kaydet' }}</button>
          </div>
        </template>
        <p v-else-if="canEdit" class="empty">Düzeltmek için listeden bir öğrenci seç.</p>
        <p v-else class="empty">Bu oturumun düzeltme süresi geçti; bölüm ya da kurum yöneticisi düzeltebilir.</p>
      </aside>
    </div>
  </template>
</template>
