<script setup>
// Öğrenci listesi ekle (PROJE.md §3.5 K15): yapıştırılan ya da dosyadan gelen ders kayıtları önizlenir, onaylanınca yazılır.
// Dört adım: Kaynak, Sütunlar, Önizleme, Uygula. Çözümleme ve fark roster.js'te; bu dosya yalnızca akışı yürütür.
// Kayıt silinmez: listede olmayan aktif öğrenci istenirse "Bıraktı" olur. Geçmiş yoklamalar değişmez; buildRoster yalnız
// başlamamış oturumların listesini yeniden yazar. Öğrenci belgesi yoksa kimlik numaradan türer (n-<numara>), öğrenci
// uygulamada aynı numarayı bağlayınca aynı belgeye düşer (claimStudentNo).
import { computed, nextTick, onBeforeUnmount, onMounted, onUnmounted, ref, shallowRef, watch } from 'vue';
import { onBeforeRouteLeave, useRoute, useRouter } from 'vue-router';
import Avatar from '../components/Avatar.vue';
import Field from '../components/Field.vue';
import Icon from '../components/Icon.vue';
import PageHead from '../components/PageHead.vue';
import Skel from '../components/Skel.vue';
import StateCard from '../components/StateCard.vue';
import { applyEnrollments, enrollmentsOf, studentsByNo, watchCourses, watchTerms } from '../data.js';
import { errorText, isoDay, maskNo } from '../format.js';
import { actionText, bigDrop, codeKey, decodeList, diffRoster, guessColumns, noRule, parseTable, readRows, shifted, tally } from '../roster.js';
import { session } from '../session.js';
import { ask, offlineSince } from '../ui.js';

const route = useRoute();
const router = useRouter();

// ---------- dersler ve dönem ----------
const courses = ref(null);
const terms = ref([]);
const coursesError = ref('');
let offCourses = () => {};
function listen() {
  offCourses();
  coursesError.value = '';
  offCourses = watchCourses(
    (v) => {
      coursesError.value = '';
      if (!courses.value && v.length === 1 && !route.query.ders) pickCourse(v[0].id);
      courses.value = v;
    },
    (e) => (coursesError.value = errorText(e, 'Dersler okunamadı')),
  );
}
listen();
const offTerms = watchTerms((v) => (terms.value = v));
onUnmounted(() => {
  offCourses();
  offTerms();
});

const pickCourse = (id) => router.replace({ query: id ? { ders: id } : {} });
const single = computed(() => courses.value?.find((c) => c.id === route.query.ders) ?? null);
const lost = computed(() => Boolean(courses.value && route.query.ders && !single.value));

const termOptions = computed(() => {
  const mine = new Set((courses.value ?? []).map((c) => c.termId));
  return terms.value.filter((t) => mine.has(t.id));
});
const termId = ref('');
watch(
  [termOptions, single],
  () => {
    const today = isoDay(Date.now());
    if (single.value) termId.value = single.value.termId;
    else if (!termId.value) termId.value = (termOptions.value.find((t) => t.endDate >= today) ?? termOptions.value.at(-1))?.id ?? '';
  },
  { immediate: true },
);
function pickTerm(id) {
  termId.value = id;
  if (single.value) pickCourse(null);
}
const termName = computed(() => terms.value.find((t) => t.id === termId.value)?.name ?? '');
const termCourses = computed(() => (courses.value ?? []).filter((c) => !termId.value || c.termId === termId.value));
const byCode = computed(() => new Map(termCourses.value.map((c) => [codeKey(c.code), c])));

const back = computed(() => (single.value ? { to: `/dersler/${single.value.id}`, label: single.value.code } : { to: '/dersler', label: 'Dersler' }));
const sub = computed(() => (lost.value || !courses.value?.length ? '' : [...(single.value ? [single.value.code, single.value.name] : ['Ders kodlarına göre']), termName.value].filter(Boolean).join(' · ')));

// ---------- adımlar ----------
const at = ref(1);
function go(n) {
  at.value = n;
  nextTick(() => {
    window.scrollTo(0, 0);
    (document.getElementById('adim') ?? document.getElementById('main'))?.focus({ preventScroll: true });
  });
}
const canGo = (n) => n !== at.value && at.value < 4 && !applying.value && (n === 1 || (n === 2 && table.value.rows.length > 0) || (n === 3 && ready.value));
/** Başlığından tanınan listede sütunlar sorulmaz, doğrudan önizleme açılır. */
function advance() {
  if (!table.value.rows.length) return false;
  go(ready.value && sure.value ? 3 : 2);
  return true;
}

// ---------- 1. kaynak ----------
const text = ref('');
const fileName = ref('');
const fileError = ref('');
const area = ref(null);
const picker = ref(null);
const FILE_ERRORS = {
  excel: 'Bu bir Excel dosyası. Excel’de hücreleri kopyalayıp buraya yapıştır ya da Farklı Kaydet ile CSV olarak kaydet.',
  binary: 'Bu dosyadan liste okunamıyor. CSV, TSV ya da TXT dosyası seç.',
  empty: 'Dosyada satır yok.',
  big: 'Dosya 5 MB’tan büyük. Yalnızca öğrenci listesini içeren bir dosya seç.',
};
async function takeFile(f) {
  if (!f) return;
  fileError.value = '';
  try {
    if (f.size > 5e6) throw { code: 'big' };
    const t = decodeList(await f.arrayBuffer());
    if (!t.trim()) throw { code: 'empty' };
    text.value = t;
    fileName.value = f.name;
    await nextTick();
    advance();
  } catch (e) {
    fileError.value = FILE_ERRORS[e.code] ?? 'Dosya açılamadı. Yeniden seç ya da listeyi yapıştır.';
    if (at.value !== 1) go(1);
  }
}
function onPick(e) {
  takeFile(e.target.files?.[0]);
  e.target.value = ''; // aynı dosya düzeltilip yeniden seçilebilsin
}
/** Boş alana yapıştırılan liste kendiliğinden ilerler. */
const onPaste = () => text.value.trim() || setTimeout(advance);
function clearText() {
  text.value = '';
  area.value?.focus();
}
/** Alınmayan satırı metinde seçer: düzeltilecek yer aranmaz. */
function fixLine(b) {
  go(1);
  nextTick(() => {
    const el = area.value;
    el.focus();
    el.setSelectionRange(b.start, b.end);
    el.scrollTop = ((b.line - 4) * el.scrollHeight) / Math.max(1, text.value.split('\n').length);
  });
}

// Dosya sayfanın neresine bırakılırsa bırakılsın alınır; tarayıcı dosyayı açıp sayfayı kapatmaz.
const dragging = ref(false);
const hasFile = (e) => [...(e.dataTransfer?.types ?? [])].includes('Files');
const open = () => courses.value?.length && !lost.value && at.value < 4 && !applying.value;
const DRAG = {
  dragover(e) {
    if (!hasFile(e)) return;
    e.preventDefault();
    dragging.value = Boolean(open());
  },
  dragleave: (e) => e.relatedTarget || (dragging.value = false),
  drop(e) {
    if (!hasFile(e)) return;
    e.preventDefault();
    dragging.value = false;
    if (open()) takeFile(e.dataTransfer.files[0]);
  },
};

// ---------- 2. sütunlar ----------
const valid = computed(() => noRule(session.instDoc?.studentNoPattern));
const header = ref(undefined); // ilk satır başlık mı: undefined ise roster.js karar verir
const table = computed(() => parseTable(text.value, header.value));
const cols = ref([]);
const sure = ref(false);
let touched = false;
watch(text, (t) => {
  header.value = undefined;
  off.value = new Set();
  fileError.value = '';
  if (!t.trim()) fileName.value = '';
});
watch(table, (t, old) => {
  // Elle eşlenen sütunlar, metinde bir satır düzeltilince korunur.
  if (touched && old && t.width === old.width && String(t.head) === String(old.head)) return;
  const g = guessColumns(t, valid.value);
  cols.value = g.cols;
  sure.value = g.sure;
  touched = false;
});
function setCol(i, k) {
  touched = true;
  sure.value = true;
  cols.value = cols.value.map((v, j) => (j === i ? k : v === k ? '' : v));
}
const has = (k) => cols.value.includes(k);
const ready = computed(() => table.value.rows.length > 0 && has('no') && (Boolean(single.value) || has('code')));
const colName = (k) => ({ no: 'Numara', name: has('last') ? 'Ad' : 'Ad soyad', last: 'Soyad', code: 'Ders kodu', kind: 'Tür', state: 'Durum', '': 'Kullanma' })[k];
const COLS = ['no', 'name', 'last', 'code', 'kind', 'state', ''];
/** Hücredeki uzun numara maskelenir. */
const cell = (v) => String(v ?? '').replace(/\d{8,}/g, maskNo);

// ---------- 3. önizleme ----------
const parsed = computed(() => (ready.value ? readRows(table.value, cols.value, { course: single.value, byCode: byCode.value, valid: valid.value }) : { good: [], bad: [], foreign: [], left: [], repeat: 0 }));
/** Başka derslerin satırları: hangi kodlar, içlerinde yönetebildiğin ders var mı, hangi numara hangi derste. */
const foreign = computed(() => {
  const codes = [...new Set(parsed.value.foreign.map((f) => f.code))];
  return { n: parsed.value.foreign.length, codes, mine: Boolean(single.value) && codes.some((c) => byCode.value.has(codeKey(c))), at: new Map(parsed.value.foreign.map((f) => [f.no, f.code])) };
});

const lists = shallowRef(new Map()); // ders kimliği → bugünkü kayıtlar
const known = shallowRef(new Map()); // numara → öğrenci belgesi
const reading = ref(''); // '' | loading | ready | error
const readError = ref('');
let seq = 0;
async function read() {
  const my = ++seq;
  const ids = [...new Set(parsed.value.good.map((g) => g.course.id))];
  const nos = [...new Set(parsed.value.good.map((g) => g.no))];
  reading.value = 'loading';
  try {
    const [l, k] = await Promise.all([Promise.all(ids.map(async (id) => [id, await enrollmentsOf(id)])), studentsByNo(nos)]);
    if (my !== seq) return;
    lists.value = new Map(l);
    known.value = k;
    reading.value = 'ready';
  } catch (e) {
    if (my !== seq) return;
    readError.value = errorText(e, 'Dersin bugünkü listesi okunamadı');
    reading.value = 'error';
  }
}
// Önizlemeye her girişte ve numaraların kendisi değişince yeniden okunur (sayısı aynı kalsa da).
watch(
  () => (at.value === 3 && ready.value ? parsed.value.good.map((g) => `${g.course.id}|${g.no}`).join() : null),
  (k) => k != null && read(),
);
watch([ready, at], () => at.value === 3 && !ready.value && go(2));
// Firestore bağlantının geldiğini bu sayfadan sonra duyar; hemen okunursa istek eski "bağlantı yok" hâliyle reddedilir.
watch(offlineSince, (off) => off || setTimeout(() => at.value === 3 && reading.value === 'error' && read()));

const diff = computed(() => (reading.value === 'ready' ? diffRoster({ good: parsed.value.good, lists: lists.value, known: known.value }) : { changes: [], missing: [], unchanged: 0 }));
/** Listede dersi bırakmış ya da dondurmuş görünenler: ders ve numara → listede yazan durum. n: kaç öğrenci, enrolled: kaçı o derste hâlâ kayıtlı. */
const left = computed(() => {
  const list = parsed.value.left;
  const why = new Map(list.map((l) => [`${l.courseId}|${l.no}`, cell(l.why)]));
  const people = (rows) => new Set(rows.map((r) => r.no)).size;
  return { why, words: [...new Set(why.values())], n: people(list), enrolled: people(diff.value.missing.filter((c) => why.has(`${c.courseId}|${c.no}`))) };
});
const wantDrop = ref(false);
// Çıkarma onayı o liste ve o ders içindir: ikisinden biri değişince yeniden istenir.
watch([text, () => route.query.ders], () => (wantDrop.value = false));
const locked = computed(() => parsed.value.bad.length > 0);
const ORDER = { drop: 0, back: 1, add: 2, edit: 3 };
const rows = computed(() => [...(wantDrop.value && !locked.value ? diff.value.missing : []), ...diff.value.changes].sort((a, b) => ORDER[a.what] - ORDER[b.what]));
const off = ref(new Set()); // işareti kaldırılanlar
const chosen = computed(() => rows.value.filter((c) => !off.value.has(c.key)));
function mark(list, on) {
  const s = new Set(off.value);
  for (const c of list) on ? s.delete(c.key) : s.add(c.key);
  off.value = s;
}

const only = ref(''); // '' | add | edit | drop
const onlyCourse = ref('');
const limit = ref(60);
const kind = (c) => (c.what === 'back' ? 'add' : c.what);
const shown = computed(() => rows.value.filter((c) => (!only.value || kind(c) === only.value) && (!onlyCourse.value || c.courseId === onlyCourse.value)));
watch([only, onlyCourse, at], () => (limit.value = 60));
watch(rows, (l) => {
  if (!l.some((c) => kind(c) === only.value)) only.value = '';
  if (!l.some((c) => c.courseId === onlyCourse.value)) onlyCourse.value = '';
});
const all = computed(() => shown.value.length > 0 && shown.value.every((c) => !off.value.has(c.key)));
const found = computed(() => tally(rows.value));
const stats = computed(() => [
  { k: 'add', n: found.value.add, label: 'Eklenecek' },
  ...(found.value.edit ? [{ k: 'edit', n: found.value.edit, label: 'Güncellenecek' }] : []),
  ...(found.value.drop ? [{ k: 'drop', n: found.value.drop, label: 'Listeden çıkacak' }] : []),
]);
/** Derslere göre sayılar: [{ id, code, name, add, edit, drop }] */
const perCourse = (list) => {
  const m = new Map();
  for (const c of list) m.set(c.courseId, [...(m.get(c.courseId) ?? []), c]);
  return [...m].map(([id, l]) => ({ id, code: l[0].code, name: courses.value?.find((c) => c.id === id)?.name ?? '', ...tally(l) })).sort((a, b) => a.code.localeCompare(b.code, 'tr'));
};
const byCourse = computed(() => perCourse(rows.value));
const delta = (x) => [x.add && `+${x.add}`, x.drop && `−${x.drop}`, x.edit && `${x.edit} düzeltme`].filter(Boolean).join(', ');
const sumText = computed(() =>
  [
    diff.value.unchanged && (rows.value.length ? `${diff.value.unchanged} öğrencinin kaydı zaten aynı.` : 'Listedeki öğrencilerin hepsi derste kayıtlı.'),
    parsed.value.repeat && `${parsed.value.repeat} satır yinelendiği için bir kez sayıldı.`,
    rows.value.length && 'Henüz başlamamış oturumlarda geçerli olur, eski yoklamalar değişmez.',
    !parsed.value.good.length && (parsed.value.bad.length ? 'Aşağıdaki nedenlere bak, satırları düzelt ya da sütunları yeniden seç.' : parsed.value.left.length ? 'Eklenecek öğrenci yok.' : 'Satırların hepsi başka derslerin.'),
  ]
    .filter(Boolean)
    .join(' '),
);
const slid = computed(() => shifted(diff.value));

const CHG = { add: ['chip blue', 'plus', 'Eklenir'], back: ['chip blue', 'undo', 'Geri eklenir'], edit: ['chip', 'pen', 'Güncellenir'], drop: ['chip bad', 'minus', 'Çıkarılır'] };
const KIND = { alttan: 'Alttan', erasmus: 'Erasmus', diger: 'Diğer' };
const detail = (c) =>
  [
    byCourse.value.length > 1 ? c.code : '',
    maskNo(c.no),
    c.what === 'drop' && foreign.value.at.has(c.no) ? `Dosyada ${foreign.value.at.get(c.no)} satırında` : '',
    c.what === 'drop' && left.value.why.has(`${c.courseId}|${c.no}`) ? `Dosyada ${left.value.why.get(`${c.courseId}|${c.no}`)}` : '',
    c.what === 'edit' && c.was.name !== c.name ? (c.was.name ? `Eski adı ${c.was.name}` : 'Adı eklenir') : '',
    KIND[c.kind] ? (c.what === 'edit' && c.was.kind !== c.kind ? `Türü ${KIND[c.kind]} olur` : KIND[c.kind]) : '',
  ]
    .filter(Boolean)
    .join(' · ');
const badLimit = ref(4);
watch(at, () => (badLimit.value = 4));

// ---------- 4. uygula ----------
const applying = ref(false);
const written = ref(0);
const slow = ref(false);
const applyError = ref('');
const done = ref(null);
watch([at, text], () => (applyError.value = ''));

const applyLabel = computed(() => {
  if (applying.value) return offlineSince.value ? 'Bağlantı bekleniyor' : chosen.value.length > 400 ? `${written.value} / ${chosen.value.length} yazıldı` : 'Kaydediliyor';
  const n = tally(chosen.value);
  if (reading.value === 'loading') return 'Okunuyor';
  if (reading.value === 'error' || !parsed.value.good.length) return 'Uygula';
  if (!chosen.value.length) return rows.value.length ? 'Kimse seçili değil' : 'Değişiklik yok';
  if (chosen.value.length === n.add) return `${n.add} öğrenciyi ekle`;
  if (chosen.value.length === n.drop) return `${n.drop} öğrenciyi çıkar`;
  if (chosen.value.length === n.edit) return `${n.edit} kaydı güncelle`;
  return actionText(n);
});
async function apply() {
  const list = chosen.value;
  if (applying.value || reading.value !== 'ready' || !list.length || offlineSince.value) return;
  const n = tally(list);
  if (bigDrop(list, lists.value)) {
    const where = perCourse(list)
      .filter((x) => x.drop)
      .slice(0, 4)
      .map((x) => `${x.code}: ${lists.value.get(x.id).filter((e) => e.status === 'active').length} öğrenciden ${x.drop} kişi`)
      .join(', ');
    const ok = await ask({ title: `${n.drop} öğrenci listeden çıkarılsın mı?`, text: `${where}. Sonraki oturumların listesinde olmazlar, eski yoklamaları saklanır.`, yes: actionText(n), danger: true });
    if (!ok || applying.value) return;
  }
  applying.value = true;
  applyError.value = '';
  written.value = 0;
  // Bağlantı koparsa yazma hata vermez, bağlantı gelene dek bekler; ekran bunu söyler.
  const timer = setTimeout(() => (slow.value = true), 12_000);
  try {
    await applyEnrollments(list, (k) => (written.value = k));
    const { bad } = parsed.value;
    done.value = { n, courses: perCourse(list), course: single.value, bad: bad.length, rest: [table.value.head, ...bad.map((b) => b.cells)].filter(Boolean).map((c) => c.join('\t')).join('\n') };
    text.value = '';
    wantDrop.value = false;
    go(4);
  } catch (e) {
    const why = errorText(e, 'Kaydedilemedi');
    applyError.value = written.value ? `${list.length} değişikliğin ilk ${written.value} tanesi yazıldı, kalanı yazılmadı. ${why} Listede yalnız kalanlar duruyor.` : why;
    if (written.value) read(); // yazılanlar önizlemeden düşer, düğme yalnız kalanı yazar
  } finally {
    clearTimeout(timer);
    slow.value = false;
    applying.value = false;
  }
}
const doneText = computed(() => {
  const { n } = done.value;
  return [n.add && `${n.add} öğrenci eklendi`, n.edit && `${n.edit} kayıt güncellendi`, n.drop && `${n.drop} öğrenci çıkarıldı`].filter(Boolean).join(', ');
});
async function again(rest = '') {
  text.value = rest;
  await nextTick(); // sütunlar yeni metinden çıksın
  if (!advance()) go(1);
  done.value = null; // adım değiştikten sonra: "uygulandı" kartı bunu okuyarak çizilir
}

const steps = computed(() => [
  { n: 1, label: 'Kaynak', text: at.value === 4 ? '' : table.value.rows.length ? `${table.value.rows.length} satır` : 'Yapıştır ya da dosya seç' },
  { n: 2, label: 'Sütunlar', text: at.value === 4 ? '' : cols.value.filter(Boolean).map(colName).join(', ') || 'Numara ve ad' },
  { n: 3, label: 'Önizleme', text: at.value === 3 && reading.value === 'ready' ? `${rows.value.length} değişiklik` : at.value === 4 ? '' : 'Ne değişecek' },
  { n: 4, label: 'Uygula', text: at.value === 4 ? 'Yazıldı' : 'Onaylayınca yazılır' },
]);

// ---------- çıkış ----------
const dirty = () => Boolean(session.user) && (applying.value || (at.value < 4 && Boolean(text.value.trim())));
onBeforeRouteLeave(async () => {
  if (!dirty()) return true;
  return applying.value
    ? ask({ title: 'Liste yazılıyor', text: 'Şimdi çıkarsan sonucu göremezsin.', yes: 'Yine de çık', no: 'Bekle', danger: true })
    : ask({ title: 'Listeden çıkılsın mı?', text: 'Bu liste henüz uygulanmadı. Çıkarsan yeniden yapıştırman gerekir.', yes: 'Çık', no: 'Kal', danger: true });
});
const onUnload = (e) => dirty() && e.preventDefault();
onMounted(() => {
  addEventListener('beforeunload', onUnload);
  for (const [k, f] of Object.entries(DRAG)) addEventListener(k, f);
});
onBeforeUnmount(() => {
  removeEventListener('beforeunload', onUnload);
  for (const [k, f] of Object.entries(DRAG)) removeEventListener(k, f);
});

const noCourse = computed(() =>
  session.instAdmin
    ? 'Kurumda henüz ders yok. Önce dersi ekle, sonra listesini buradan girersin.'
    : session.roles.includes('dept_admin')
      ? 'Bölümünde henüz ders yok. Önce dersi ekle, sonra listesini buradan girersin.'
      : session.roles.includes('instructor')
        ? 'Öğretmeni olduğun ders yok. Dersin açıldıysa bölüm yöneticinden seni derse eklemesini iste.'
        : 'Listeyi dersin öğretmeni, bölüm yöneticisi ya da kurum yöneticisi ekler.',
);
const sample = computed(() => {
  const r = [['2023•••001', 'Ayşe', 'Yılmaz'], ['2023•••002', 'Mehmet', 'Kaya'], ['2023•••003', 'Zeynep', 'Demir']];
  return single.value ? { head: ['Öğrenci No', 'Ad', 'Soyad'], rows: r } : { head: ['Ders Kodu', 'Öğrenci No', 'Ad Soyad'], rows: r.map(([no, a, b], i) => [i < 2 ? 'BM305' : 'MAT201', no, `${a} ${b}`]) };
});
</script>

<template>
  <PageHead title="Öğrenci listesi ekle" :sub="sub" :back="back" />

  <StateCard v-if="!courses && coursesError" error title="Dersler okunamadı" :text="coursesError" :retry="listen" />
  <Skel v-else-if="!courses" title :rows="4" />
  <StateCard v-else-if="!courses.length" icon="users" title="Liste ekleyebileceğin ders yok" :text="noCourse">
    <RouterLink v-if="session.instAdmin || session.roles.includes('dept_admin')" class="btn blue sm" to="/dersler/yeni"><Icon name="plus" small />Ders ekle</RouterLink>
    <RouterLink class="btn ghost sm" to="/dersler">Derslere dön</RouterLink>
  </StateCard>
  <StateCard v-else-if="lost" icon="lock" title="Bu derse liste ekleyemezsin" text="Ders kaldırılmış olabilir ya da öğretmeni sen değilsin. Listeyi dersin öğretmeni ya da yöneticisi ekler.">
    <button type="button" class="btn blue sm" @click="pickCourse(null)">Başka ders seç</button>
    <RouterLink class="btn ghost sm" to="/dersler">Derslere dön</RouterLink>
  </StateCard>

  <template v-else>
    <ol class="steps" aria-label="Adımlar">
      <li v-for="s in steps" :key="s.n" :class="{ on: s.n === at && at < 4, ok: s.n < at || at === 4, end: s.n === at && at === 4 }">
        <button type="button" :disabled="!canGo(s.n)" :aria-current="s.n === at ? 'step' : undefined" :aria-label="[`${s.n}. adım, ${s.label}`, s.text].filter(Boolean).join(': ')" @click="go(s.n)">
          <span class="k num"><Icon v-if="s.n < at || at === 4" name="check" small /><template v-else>{{ s.n }}</template></span>
          <span class="w"><b>{{ s.label }}</b><small v-if="s.text" class="cut">{{ s.text }}</small></span>
        </button>
      </li>
    </ol>

    <!-- 1. kaynak -->
    <div v-if="at === 1" class="formgrid">
      <section class="card form">
        <div :class="{ two: termOptions.length > 1 }">
          <Field v-if="termOptions.length > 1" v-slot="f" label="Dönem">
            <div class="inp"><Icon name="cal" /><select :id="f.id" :value="termId" @change="pickTerm($event.target.value)"><option v-for="t in termOptions" :key="t.id" :value="t.id">{{ t.name ?? t.id }}</option></select></div>
          </Field>
          <Field v-slot="f" label="Hangi derse?" :help="single ? (single.activeCount ? `Şu an listesinde ${single.activeCount} öğrenci var.` : '') : 'Her satır, ders kodu sütunundaki derse eklenir.'">
            <div class="inp">
              <Icon name="book" />
              <select :id="f.id" v-bind="f.aria" :value="single?.id ?? ''" @change="pickCourse($event.target.value)">
                <option value="">Ders koduna göre, birden çok ders</option>
                <option v-for="c in termCourses" :key="c.id" :value="c.id">{{ c.code }} · {{ c.name }}</option>
              </select>
            </div>
          </Field>
        </div>
        <Field label="Listeyi yapıştır">
          <template #default="f">
            <div class="inp src">
              <textarea :id="f.id" ref="area" v-model="text" v-bind="f.aria" :class="['num', { raw: text }]" rows="9" :wrap="text ? 'off' : 'soft'" spellcheck="false" autocomplete="off" :placeholder="single ? 'Excel’de hücreleri seç, kopyala ve buraya yapıştır.\nTek öğrenci için numarasını ve adını yazman yeter.' : 'Excel’de hücreleri seç, kopyala ve buraya yapıştır.\nDers kodu, numara ve ad sütunları yeter.'" @paste="onPaste"></textarea>
              <button v-if="text" type="button" class="ib" aria-label="Listeyi temizle" @click="clearText"><Icon name="x" small /></button>
            </div>
          </template>
        </Field>
        <div>
          <div class="file">
            <span class="disc"><Icon :name="fileName ? 'check' : 'download'" /></span>
            <p class="grow"><b class="cut">{{ fileName || 'ya da dosyayı buraya bırak' }}</b><small>{{ fileName ? 'Dosyadan alındı, yukarıda düzeltebilirsin.' : 'CSV, TSV ya da TXT' }}</small></p>
            <button type="button" class="btn ghost sm" @click="picker.click()">{{ fileName ? 'Başka dosya' : 'Dosya seç' }}</button>
            <input ref="picker" type="file" accept=".csv,.tsv,.txt,text/csv,text/plain,text/tab-separated-values" hidden @change="onPick" />
          </div>
          <div v-if="fileError" class="box bad" role="alert" style="margin-top: 10px"><Icon name="alert" /><span>{{ fileError }}</span></div>
        </div>
      </section>

      <aside class="card tips">
        <h2 class="h">Nasıl bir liste?</h2>
        <div class="ex">
          <table>
            <thead><tr><th v-for="h in sample.head" :key="h" scope="col">{{ h }}</th></tr></thead>
            <tbody><tr v-for="r in sample.rows" :key="r.join()"><td v-for="v in r" :key="v" class="num">{{ v }}</td></tr></tbody>
          </table>
        </div>
        <ul>
          <li class="note"><Icon name="check" />Başlık satırı kalabilir, sütunların sırası önemli değil.</li>
          <li class="note"><Icon name="check" />Alttan alan ve Erasmus öğrencileri için Tür sütunu ekleyebilirsin.</li>
          <li class="note"><Icon name="check" />Uygulamadan önce kimin ekleneceğini tek tek görürsün.</li>
          <li class="note"><Icon name="info" />OBS bağlantısı henüz yok. OBS’den aldığın listeyi buraya yapıştır.</li>
        </ul>
      </aside>
    </div>

    <!-- 2. sütunlar -->
    <section v-else-if="at === 2" class="card form">
      <div class="card-h" style="margin: 0">
        <h2 id="adim" tabindex="-1">Sütunlar doğru mu?</h2>
        <p>{{ table.rows.length > 5 ? `Listenin ilk 5 satırı, toplam ${table.rows.length}.` : 'Listenin satırları.' }}<template v-if="table.skipped"> Başlığın üstündeki {{ table.skipped }} satır atlandı.</template></p>
      </div>
      <div v-if="!has('no')" class="box warn" role="status"><Icon name="alert" /><div>Numara hangi sütunda?<p>Öğrenciler numarayla eşleşir. Numara olan sütunun üstünden "Numara" seç.</p></div></div>
      <div v-else-if="!ready" class="box warn pickc" role="status">
        <Icon name="alert" />
        <div class="grow">Bu listede ders kodu yok<p>Hepsi tek dersin öğrencisiyse dersi seç. Değilse kodun olduğu sütunu işaretle.</p></div>
        <div class="inp"><select aria-label="Hangi derse?" value="" @change="pickCourse($event.target.value)"><option value="" disabled>Ders seç</option><option v-for="c in termCourses" :key="c.id" :value="c.id">{{ c.code }} · {{ c.name }}</option></select></div>
      </div>
      <div v-else-if="!has('name')" class="box warn" role="status"><Icon name="alert" /><div>Ad sütunu seçilmedi<p>Yeni öğrenciler adsız eklenir, panelde yalnız numaraları görünür.</p></div></div>
      <div class="tscroll map">
        <table>
          <thead>
            <tr>
              <th v-for="(k, i) in cols" :key="i" scope="col" :class="{ used: k }">
                <div class="inp"><select :aria-label="`${i + 1}. sütun${table.head?.[i] ? `, ${table.head[i]}` : ''}`" :value="k" @change="setCol(i, $event.target.value)"><option v-for="v in COLS" :key="v" :value="v">{{ colName(v) }}</option></select></div>
              </th>
            </tr>
            <tr v-if="table.head"><th v-for="(h, i) in table.head" :key="i" scope="col" :class="{ used: cols[i] }">{{ h || '–' }}</th></tr>
          </thead>
          <tbody><tr v-for="r in table.rows.slice(0, 5)" :key="r.line"><td v-for="(k, i) in cols" :key="i" :class="['num', { used: k }]">{{ cell(r.cells[i]) || '–' }}</td></tr></tbody>
        </table>
      </div>
      <label class="opt"><input type="checkbox" class="cb" :checked="Boolean(table.head)" @change="header = $event.target.checked" /><span><b>İlk satır başlık</b><small>Başlık satırı öğrenci sayılmaz.</small></span></label>
    </section>

    <!-- 3. önizleme -->
    <div v-else-if="at === 3" class="form" :inert="applying || undefined">
      <Skel v-if="reading === 'loading' || !reading" :h="150" />
      <Skel v-if="reading === 'loading' || !reading" title :rows="5" />
      <StateCard v-else-if="reading === 'error'" error title="Bugünkü liste okunamadı" :text="`${readError} Kimin eklenip kimin çıkacağı bilinmeden liste uygulanamaz.`" :retry="read" />
      <template v-else>
        <section class="dcard sum">
          <h2 id="adim" tabindex="-1" :class="{ sr: rows.length }">{{ rows.length ? 'Ne değişecek' : parsed.good.length ? 'Liste zaten güncel' : 'Alınabilecek satır yok' }}</h2>
          <div v-if="rows.length || parsed.bad.length" class="nums">
            <template v-for="s in rows.length ? stats : []" :key="s.k">
              <button v-if="stats.length > 1 && s.n" type="button" class="stat" :aria-pressed="only === s.k" @click="only = only === s.k ? '' : s.k"><b class="num">{{ s.n }}</b><span>{{ s.label }}</span></button>
              <p v-else class="stat"><b class="num">{{ s.n }}</b><span>{{ s.label }}</span></p>
            </template>
            <p v-if="parsed.bad.length" class="stat"><b class="num">{{ parsed.bad.length }}</b><span>Alınmayan satır</span></p>
          </div>
          <p class="txt">{{ sumText }}</p>
        </section>

        <div v-if="foreign.n" class="box other">
          <Icon name="book" />
          <div class="grow">{{ foreign.n }} satır {{ single ? 'başka derslerin' : 'bu dönemdeki derslerinden birinin değil' }}: {{ foreign.codes.slice(0, 5).join(', ') }}{{ foreign.codes.length > 5 ? ` ve ${foreign.codes.length - 5} ders daha` : '' }}<p>{{ foreign.mine ? 'Bu derse eklenmez. İstersen her satır kendi dersine eklenir.' : 'Bu satırlar atlanır.' }}</p></div>
          <button v-if="foreign.mine" type="button" class="btn ghost sm" @click="pickCourse(null)">Derslerine dağıt</button>
          <button v-else-if="single && !parsed.good.length && !parsed.left.length" type="button" class="btn ghost sm" @click="setCol(cols.indexOf('code'), '')">Hepsi {{ single.code }}, kodu kullanma</button>
        </div>

        <div v-if="left.n" class="box other">
          <Icon name="users" />
          <div class="grow">{{ left.n }} öğrenci dersi bırakmış ya da dondurmuş görünüyor: {{ left.words.slice(0, 5).join(', ') }}<p>Bu satırlar eklenmez.{{ left.enrolled ? ` ${left.enrolled} öğrenci derste hâlâ kayıtlı, "Listede olmayanları çıkar" ile çıkarabilirsin.` : '' }}</p></div>
        </div>

        <section v-if="parsed.bad.length" class="card">
          <div class="card-h"><h2>Alınmayan satırlar</h2><p v-if="parsed.good.length">Düzeltmezsen bu satırlar atlanır, öteki satırlar uygulanır.</p></div>
          <ul class="rows">
            <li v-for="b in parsed.bad.slice(0, badLimit)" :key="b.line">
              <span class="ln num"><span class="sr">Satır </span>{{ b.line }}</span>
              <div class="grow"><b>{{ b.why }}</b><small class="num raw">{{ cell(b.raw) }}</small></div>
              <button type="button" class="lbtn" :aria-label="`${b.line}. satırı düzelt`" @click="fixLine(b)">Düzelt</button>
            </li>
          </ul>
          <button v-if="parsed.bad.length > badLimit" type="button" class="lbtn more" @click="badLimit += 50">{{ parsed.bad.length - badLimit }} satır daha</button>
        </section>

        <label v-if="diff.missing.length" :class="['card opt dropopt', { off: locked }]">
          <span class="disc soft"><Icon name="users" /></span>
          <span>
            <b>Listede olmayanları çıkar</b>
            <small v-if="locked">{{ single ? 'Derste' : 'Bu derslerde' }} kayıtlı {{ diff.missing.length }} öğrenci bu listede görünmüyor. Alınmayan satırlar onların olabilir, önce o satırları düzelt.</small>
            <small v-else>{{ single ? 'Derste' : 'Bu derslerde' }} kayıtlı {{ diff.missing.length }} öğrenci bu listede yok{{ left.enrolled ? ' ya da bırakmış' : '' }}. Kapalıyken onlara dokunulmaz.</small>
          </span>
          <input v-model="wantDrop" type="checkbox" role="switch" class="tg" :disabled="locked" />
        </label>

        <section v-if="rows.length" class="card">
          <div class="card-h">
            <h2>{{ { '': 'Değişiklikler', add: 'Eklenecekler', edit: 'Güncellenecekler', drop: 'Listeden çıkacaklar' }[only] }}</h2>
            <label class="opt pickall"><span>Tümünü seç</span><input type="checkbox" class="cb" :checked="all" @change="mark(shown, $event.target.checked)" /></label>
          </div>
          <div v-if="byCourse.length > 1" class="fils" role="group" aria-label="Derse göre">
            <button type="button" class="fil" :aria-pressed="!onlyCourse" @click="onlyCourse = ''">Bütün dersler</button>
            <button v-for="x in byCourse" :key="x.id" type="button" class="fil" :aria-pressed="onlyCourse === x.id" @click="onlyCourse = x.id">{{ x.code }}<small class="num">{{ delta(x) }}</small></button>
          </div>
          <div v-if="slid" class="box warn"><Icon name="alert" /><div>{{ slid }} öğrencinin adı değişiyor<p>Dosyada numaralarla adlar birbirinden kaymış olabilir. Uygulamadan önce birkaçını kontrol et.</p></div></div>
          <ul :class="['chg', { one: shown.length === 1 }]">
            <li v-for="c in shown.slice(0, limit)" :key="c.key">
              <label :class="['opt', { no: off.has(c.key) }]">
                <input type="checkbox" class="cb" :checked="!off.has(c.key)" @change="mark([c], $event.target.checked)" />
                <Avatar :name="c.name ?? ''" :size="38" />
                <span><b class="cut">{{ c.name ?? 'Adı yok' }}</b><small class="num">{{ detail(c) }}</small></span>
                <i :class="CHG[c.what][0]"><Icon :name="CHG[c.what][1]" />{{ CHG[c.what][2] }}</i>
              </label>
            </li>
          </ul>
          <button v-if="shown.length > limit" type="button" class="lbtn more" @click="limit += 200">{{ shown.length - limit }} kişi daha</button>
        </section>
      </template>
    </div>

    <!-- 4. uygulandı -->
    <section v-else class="card done">
      <span class="disc ok"><Icon name="check" /></span>
      <h2 id="adim" tabindex="-1">{{ doneText }}</h2>
      <p class="muted">Henüz başlamamış oturumların listesi birkaç saniye içinde güncellenir. Eski yoklamalar değişmedi.</p>
      <ul v-if="done.courses.length > 1" class="rows">
        <li v-for="x in done.courses" :key="x.id"><span class="disc"><Icon name="book" /></span><div class="grow"><b class="cut">{{ x.name || x.code }}</b><small class="num">{{ x.code }} · {{ delta(x) }}</small></div><RouterLink class="lbtn" :to="`/dersler/${x.id}`" :aria-label="`${x.code} dersine git`">Derse git</RouterLink></li>
      </ul>
      <div v-if="done.bad" class="box warn"><Icon name="alert" /><div class="grow">{{ done.bad }} satır alınmadı<p>Bu satırlardaki öğrenciler derse eklenmedi.</p></div><button type="button" class="btn ghost sm" @click="again(done.rest)">Satırları düzelt</button></div>
      <div class="acts">
        <RouterLink v-if="done.courses.length === 1" class="btn blue" :to="`/dersler/${done.courses[0].id}`">{{ done.courses[0].code }} dersine git</RouterLink>
        <RouterLink v-else class="btn blue" to="/dersler">Derslere git</RouterLink>
        <button type="button" class="btn ghost" @click="again()"><Icon name="plus" small />Yeni liste</button>
      </div>
    </section>

    <div v-if="at < 4" class="foot stickbar">
      <div v-if="applyError" class="box bad" role="alert"><Icon name="alert" /><span>{{ applyError }}</span></div>
      <RouterLink v-if="at === 1" class="btn ghost" :to="back.to">Vazgeç</RouterLink>
      <button v-else type="button" class="btn ghost" :disabled="applying" @click="go(at - 1)">Geri</button>
      <p class="grow hint">{{ slow ? 'Bağlantı yavaş. Sayfayı kapatma, bağlantı gelince tamamlanır.' : at === 3 && offlineSince && !applying ? 'İnternet yok. Bağlantı gelince uygulayabilirsin.' : '' }}</p>
      <button v-if="at === 1" type="button" class="btn blue" :disabled="!table.rows.length" @click="advance">Devam<Icon name="arrow" small /></button>
      <button v-else-if="at === 2" type="button" class="btn blue" :disabled="!ready" @click="go(3)">Önizle<Icon name="arrow" small /></button>
      <button v-else type="button" class="btn blue num" :disabled="reading !== 'ready' || !chosen.length || (Boolean(offlineSince) && !applying)" :aria-busy="applying" @click="apply">{{ applyLabel }}</button>
    </div>
  </template>
  <div v-if="dragging" class="veil" aria-hidden="true"><div><span class="disc"><Icon name="download" /></span>Dosyayı bırak</div></div>
</template>

<style scoped>
#adim:focus-visible{outline:0}
/* adımlar */
.steps{display:flex;gap:4px;padding:8px;border-radius:26px;background:#fff;box-shadow:var(--shadow)}
.steps li{flex:1 1 0;min-width:0}
.steps button{display:flex;align-items:center;gap:12px;width:100%;min-height:54px;padding:6px 14px 6px 8px;border-radius:20px;transition:background .2s}
.steps button:disabled{cursor:default}
.steps button:not(:disabled):hover{background:var(--soft)}
.steps .on button{background:var(--brand-s)}
.steps .k{display:grid;place-items:center;width:36px;height:36px;flex:none;border-radius:50%;background:var(--soft);color:var(--muted);font-weight:800}
.steps .k .i{stroke-width:3}
.steps .ok .k{background:var(--brand-s);color:var(--brand-d)}
.steps .on .k{background:var(--brand);color:#fff}
.steps .w{min-width:0}
.steps b{display:block;font-size:14.5px;font-weight:800;color:var(--ink-2)}
.steps .on b{color:var(--ink)}
.steps small{display:block;font-size:12.5px;font-weight:600;color:var(--muted)}
/* kaynak */
.src{align-items:flex-start;padding-right:8px}
.src textarea{font-size:14.5px;font-weight:600;overflow:auto;min-height:220px}
.src textarea.raw{white-space:pre}
.src .ib{margin-top:6px}
.file{display:flex;align-items:center;gap:12px;padding:12px;border-radius:20px;border:2px dashed var(--line-2)}
.file b,.file small{display:block}
.file b{font-size:14.5px;font-weight:800}
.file small{font-size:13px;font-weight:600;color:var(--muted)}
.tips{display:flex;flex-direction:column;gap:16px}
.tips ul{display:flex;flex-direction:column;gap:12px}
.tips .note .i{color:var(--brand)}
.ex{overflow-x:auto;padding:12px 10px 6px;border-radius:18px;background:var(--soft)}
.ex table{font-size:13px}
.ex td{padding:8px;white-space:nowrap}
/* sütunlar */
.map table{border-collapse:separate;border-spacing:0}
.map th,.map td{min-width:168px;max-width:280px;padding:10px 14px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;color:var(--muted)}
.map thead tr:first-child th{padding:0 6px 6px 0;overflow:visible}
.map thead tr:first-child th:last-child{padding-right:0}
.map .inp{min-height:46px;font-size:14px;color:var(--ink-2)}
.map th.used .inp{background:var(--brand-s);box-shadow:inset 0 0 0 2px var(--brand);color:var(--brand-d)}
.map td.used{color:var(--ink)}
.pickc{align-items:center;flex-wrap:wrap}
.pickc .grow{flex:1 1 260px}
.pickc .inp{flex:0 1 280px;background:#fff}
/* önizleme */
.sum{display:flex;align-items:center;flex-wrap:wrap;gap:16px 32px}
.sum .txt{flex:1 1 260px;max-width:52ch}
.sum h2:not(.sr){flex-basis:100%}
.nums{display:flex;flex-wrap:wrap;gap:4px;margin:-8px 0 -8px -14px}
.stat{padding:8px 14px;border-radius:20px}
button.stat:hover{background:rgba(255,255,255,.06)}
button.stat[aria-pressed=true]{background:var(--dark-line)}
.stat b{display:block;font-size:46px;font-weight:800;letter-spacing:-.05em;line-height:1.05}
.stat span{font-size:13.5px;font-weight:700;color:var(--dark-muted)}
.ln{min-width:40px;padding:6px 8px;border-radius:12px;background:var(--soft);font-size:13px;font-weight:800;text-align:center;color:var(--ink-2)}
small.raw{overflow-wrap:anywhere}
.more{margin-top:8px}
.other{align-items:center;padding:14px 22px;border-radius:28px;background:#fff;box-shadow:var(--shadow)}
.other > .i{color:var(--brand)}
.dropopt{padding:16px 22px}
.dropopt > .disc,.chg .opt > .av{flex:none}
.dropopt.off{cursor:default}
.pickall{gap:10px;font-size:13.5px;font-weight:700;color:var(--ink-2)}
.card .fils{margin-bottom:6px}
.chg{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));column-gap:36px;overflow:hidden}
.chg.one{grid-template-columns:minmax(0,1fr)}
.chg li{min-width:0;margin-top:-1px;border-top:1px solid var(--line)}
.chg .opt{gap:12px;min-height:62px;padding:8px 0}
.chg .opt b{font-size:15px;font-weight:700}
.chg .opt .chip{font-style:normal;flex:none}
.chg .no > :not(input){opacity:.5}
.chg .no b{text-decoration:line-through}
/* uygulandı */
.done{display:flex;flex-direction:column;align-items:flex-start;gap:14px;padding:32px}
.done > .disc{width:60px;height:60px}
.done > .disc .i{width:28px;height:28px;stroke-width:2.6}
.done h2{font-size:26px;font-weight:800;letter-spacing:-.03em;line-height:1.15}
.done > p{max-width:60ch;font-weight:500}
.done > ul,.done > .box{width:100%}
.done > .box{align-items:center}
.done .acts{display:flex;flex-wrap:wrap;gap:8px;margin-top:6px}
/* alt çubuk: adımın düğmesi hep aynı yerde */
.foot{position:sticky;bottom:16px;z-index:5;display:flex;flex-wrap:wrap;align-items:center;gap:10px;padding:10px;border-radius:34px}
.foot::before{content:"";position:absolute;z-index:-1;inset:-14px -14px -20px;background:linear-gradient(transparent,#F1F5FD 24px)}
.foot::after{content:"";position:absolute;z-index:-1;inset:0;border-radius:inherit;background:#fff;box-shadow:var(--shadow-up)}
.foot .box{flex-basis:100%;border-radius:24px}
.foot .btn{min-width:120px}
.hint{font-size:13.5px;font-weight:700;color:var(--muted);text-align:right}
.veil{position:fixed;inset:0;z-index:45;display:grid;place-items:center;padding:24px;background:rgba(217,230,255,.86)}
.veil div{display:flex;flex-direction:column;align-items:center;justify-content:center;gap:14px;width:min(560px,100%);height:min(320px,100%);border:3px dashed var(--brand);border-radius:36px;background:#fff;font-size:22px;font-weight:800}
.veil .disc{width:64px;height:64px}
@media (max-width:1180px){
  .chg{column-gap:24px}
  .steps small{display:none}
}
@media (max-width:900px){
  .chg{grid-template-columns:minmax(0,1fr)}
}
@media (max-width:760px){
  .steps li:not(.on):not(.end){flex:0 0 auto}
  .steps li:not(.on):not(.end) .w{display:none}
  .steps button{padding-right:8px}
  .steps .on button{padding-right:16px}
  .src textarea{font-size:16px}
  .file{flex-wrap:wrap}
  .file .btn{width:100%}
  .foot{bottom:calc(var(--nav) + 4px);border-radius:32px}
  .foot::before{bottom:calc(-1 * var(--nav) - 12px)}
  .chg .av{display:none}
  .foot .btn{min-width:0}
  .foot .btn.blue{flex:1}
  .hint{order:-1;flex-basis:100%;text-align:center}
  .hint:empty{display:none}
  .stat{padding:8px}
  .stat b{font-size:40px}
  .nums{margin-left:-8px}
  .done{padding:26px 20px}
  .done .acts,.done .acts .btn{width:100%}
  .done > .box,.other{flex-wrap:wrap}
  .done > .box .btn,.other .btn{width:100%}
  .dropopt{padding:16px 18px}
  .dropopt > .disc{display:none}
}
@media (max-width:360px){
  .steps{gap:0}
  .steps button{gap:8px;padding:6px 4px}
  .steps .on button{padding-right:10px}
  .steps .k{width:32px;height:32px}
}
</style>
