<script setup>
// Ders ekle ve düzenle (PROJE.md §3.5, DESIGN.md "Ders ekle"): solda bölümler, sağda dönemin ne olacağını söyleyen önizleme.
// Kaydedince planEvents dönemin oturumlarını üretir; öğrenci listesi ders kaydedildikten sonra Liste ekle'den girilir.
import { computed, nextTick, onMounted, onUnmounted, reactive, ref, shallowRef, watch } from 'vue';
import { onBeforeRouteLeave, useRoute, useRouter } from 'vue-router';
import Avatar from '../components/Avatar.vue';
import Field from '../components/Field.vue';
import Icon from '../components/Icon.vue';
import Modal from '../components/Modal.vue';
import PageHead from '../components/PageHead.vue';
import SearchBox from '../components/SearchBox.vue';
import Seg from '../components/Seg.vue';
import Skel from '../components/Skel.vue';
import StateCard from '../components/StateCard.vue';
import Stepper from '../components/Stepper.vue';
import { session } from '../session.js';
import { saveCourse, slug, watchCourse, watchCourseEvents, watchCourses, watchDepartments, watchDevices, watchMembers, watchRooms, watchTerms } from '../data.js';
import { openAt, phase } from '../attendance.js';
import { errorText, expandSchedule, isoDay, localParts, matches, ms, shortDate, termWeeks, weekdayName, WEEKDAYS } from '../format.js';
import { ask, now, offlineSince, toast } from '../ui.js';

const route = useRoute();
const router = useRouter();
const editId = computed(() => route.params.id ?? null);

// ---------- yetki ----------
const uid = session.user.uid;
const teacher = session.roles.includes('instructor');
const deptAdmin = session.roles.includes('dept_admin');
const myDepts = session.claims.depts ?? [];
const runs = (deptId) => session.instAdmin || (deptAdmin && myDepts.includes(deptId));
// Yönetici olmayan öğretmen dersi ancak kendisi öğretmeniyse açar (kurallar: teaches).
const mustTeach = (deptId) => !runs(deptId);

// ---------- veri: null iken yükleniyor ----------
const data = reactive({ departments: null, terms: null, rooms: null, members: null, courses: null, devices: null, course: null, events: null });
const denied = ref(false);
const gone = ref(false);
const failed = ref('');
let offs = [];
function start() {
  offs.forEach((f) => f());
  Object.assign(data, { departments: null, terms: null, rooms: null, members: null, courses: null, devices: null, course: null, events: null });
  denied.value = gone.value = filled.value = tried.value = saved.value = false;
  failed.value = saveError.value = '';
  clash.value = [];
  const id = editId.value;
  denied.value = !id && !session.instAdmin && !deptAdmin && !teacher;
  if (denied.value) return;
  // Yetki yoksa noAccess; sunucuya ulaşılamazsa hata yazar, veri sonradan gelince form kendiliğinden açılır (ready).
  const fail = (noAccess) => (e) => (/permission-denied/.test(e.code) ? noAccess() : (failed.value = errorText(e, 'Ders yüklenemedi')));
  const lists = { departments: watchDepartments, terms: watchTerms, rooms: watchRooms, members: watchMembers, devices: watchDevices, courses: watchCourses };
  offs = Object.entries(lists).map(([k, watchList]) => watchList((v) => (data[k] = v), fail(() => (data[k] ??= []))));
  if (!id) return;
  const deny = fail(() => (denied.value = true));
  offs.push(watchCourse(id, (c) => ((data.course = c), (gone.value = !c)), deny), watchCourseEvents(id, (v) => (data.events = v), deny));
}
onUnmounted(() => offs.forEach((f) => f()));
const ready = computed(() => ['departments', 'terms', 'rooms', 'members', 'courses', 'devices'].every((k) => data[k]) && (!editId.value || (data.course && data.events)));

// ---------- form ----------
const NEW_SLOT = { day: 1, start: '09:00', end: '10:50', roomId: '' };
const form = reactive({ code: '', name: '', departmentId: '', termId: '', instructorUids: [], slots: [], own: false, openBeforeMin: 10, lateAfterMin: 15 });
const defaults = computed(() => ({ openBeforeMin: session.instDoc?.defaults?.openBeforeMin ?? 10, lateAfterMin: session.instDoc?.defaults?.lateAfterMin ?? 15 }));
const filled = ref(false);
const clean = shallowRef({}); // formun kaydedilmiş hâli
const today = computed(() => isoDay(now.value));

const deptOptions = computed(() => (session.instAdmin || !deptAdmin || teacher ? data.departments : data.departments.filter((d) => myDepts.includes(d.id))));
// Biten döneme ders açılmaz (oturum oluşmaz); düzenlemede dersin kendi dönemi.
const termOptions = computed(() => {
  if (editId.value) return data.terms;
  const open = data.terms.filter((t) => t.endDate >= today.value);
  return open.length ? open : data.terms;
});

/** Dersin form biçimi. */
function formOf(c) {
  const slots = (c.schedule ?? []).map((s) => ({ day: s.day, start: s.start, end: s.end, roomId: s.roomId ?? c.roomId ?? '' }));
  return {
    code: c.code ?? '',
    name: c.name ?? '',
    departmentId: c.departmentId ?? '',
    termId: c.termId ?? '',
    instructorUids: [...(c.instructorUids ?? [])],
    slots: slots.length ? slots : [{ ...NEW_SLOT, roomId: c.roomId ?? '' }],
    own: typeof c.openBeforeMin === 'number' || typeof c.lateAfterMin === 'number',
    openBeforeMin: c.openBeforeMin ?? defaults.value.openBeforeMin,
    lateAfterMin: c.lateAfterMin ?? defaults.value.lateAfterMin,
  };
}
const copy = (o) => JSON.parse(JSON.stringify(o));
/** Form bir kez dolar; sonraki canlı değişiklikleri merge işler. */
function fill() {
  if (data.course) Object.assign(form, formOf(data.course));
  else {
    // Bölüm ve sınıf tahmin edilmez: bilinmiyorsa boş gelir, seçilir.
    const mine = [...myDepts, ...(session.member?.departmentIds ?? [])];
    const depts = deptOptions.value;
    Object.assign(form, {
      code: '',
      name: '',
      departmentId: (depts.find((d) => mine.includes(d.id)) ?? (depts.length === 1 ? depts[0] : null))?.id ?? '',
      // Bitmesine üç haftadan az kalan dönem yerine sıradaki önerilir.
      termId: (termOptions.value.find((t) => t.endDate >= isoDay(now.value + 21 * 86_400_000)) ?? termOptions.value[0])?.id ?? '',
      instructorUids: teacher ? [uid] : [],
      slots: [{ ...NEW_SLOT, roomId: data.rooms.length === 1 ? data.rooms[0].id : '' }],
      own: false,
      ...defaults.value,
    });
  }
  clean.value = copy(form);
  filled.value = true;
}

// Formun birbirinden ayrı değişen ve ayrı yazılan parçaları.
const PARTS = { code: ['code'], name: ['name'], departmentId: ['departmentId'], termId: ['termId'], teachers: ['instructorUids'], slots: ['slots'], rules: ['own', 'openBeforeMin', 'lateAfterMin'] };
const LABELS = { code: 'Ders kodu', name: 'Ders adı', departmentId: 'Bölüm', termId: 'Dönem', teachers: 'Öğretmenler', slots: 'Haftalık saat', rules: 'Yoklama kuralları' };
const differs = (a, b, part) => PARTS[part].some((k) => JSON.stringify(a[k]) !== JSON.stringify(b[k]));
const changed = computed(() => Object.keys(PARTS).filter((part) => differs(form, clean.value, part)));
const clash = ref([]); // hem burada hem başka yerde değişen parçalar
const clashes = computed(() => clash.value.filter((part) => changed.value.includes(part)));
/** Ders başka yerde değişti: dokunulmamış parça yenilenir, burada da değişmiş olan kalır ve söylenir. */
function merge(c) {
  // Kaydederken gelen kendi yazımımızdır; sunucu reddederse form eski hâline dönmesin.
  if (!c || !filled.value || saving.value || saved.value) return;
  const next = formOf(c);
  const was = clean.value;
  const fresh = [];
  for (const part of Object.keys(PARTS)) {
    if (!differs(next, was, part)) continue;
    if (!differs(form, was, part)) {
      for (const k of PARTS[part]) form[k] = next[k];
      fresh.push(LABELS[part]);
    } else if (differs(form, next, part) && !clash.value.includes(part)) clash.value.push(part);
  }
  clean.value = copy(next);
  if (fresh.length) toast(`Ders az önce başka yerde değişti. Yenilenen: ${fresh.join(', ')}.`, { tone: 'info' });
}
watch(() => data.course, merge);

// ---------- öğretmenler ----------
const memberOf = (id) => data.members.find((m) => m.id === id);
const nameOf = (id) => memberOf(id)?.name ?? memberOf(id)?.email ?? 'Adı yok';
const locked = (id) => id === uid && mustTeach(form.departmentId);
const toggleTeacher = (id) => (form.instructorUids = form.instructorUids.includes(id) ? form.instructorUids.filter((x) => x !== id) : [...form.instructorUids, id]);
const picking = ref(false);
const q = ref('');
const instructors = computed(() => data.members.filter((m) => (m.roles ?? []).includes('instructor') || form.instructorUids.includes(m.id)));
const found = computed(() => instructors.value.filter((m) => matches(q.value, [m.name, m.email])));

// ---------- haftalık saat ----------
const addSlot = () => {
  const last = form.slots.at(-1);
  form.slots.push({ ...last, day: (Number(last.day) % 5) + 1 });
};
const roomOf = (id) => data.rooms.find((r) => r.id === id);
const roomName = (id) => roomOf(id)?.code ?? id;
const TIME = /^\d\d:\d\d$/;
const slotOk = (s) => TIME.test(s.start) && TIME.test(s.end) && s.end > s.start;
const meets = (a, b) => Number(a.day) === Number(b.day) && a.start < b.end && b.start < a.end;
const slotText = (s) => `${weekdayName(s.day)} ${s.start}–${s.end}`;

// ---------- hatalar ----------
const code = computed(() => form.code.toLocaleUpperCase('tr-TR').replace(/\s+/g, ''));
// Ders kimliği koddan türer: "bil101", "BİL101" ve "BİL 101" aynı derstir.
const key = (c) => slug(c).replace(/-/g, '');
// Kaydederken listede görünen, kendi yazımımızdır.
const twin = computed(() => (editId.value || saving.value || saved.value || !key(code.value) ? null : data.courses.find((c) => c.termId === form.termId && key(String(c.code)) === key(code.value))));
const errors = computed(() => ({
  code: !form.code.trim() ? 'Ders kodunu yaz.' : !key(code.value) ? 'Kodda harf ve rakam olmalı.' : twin.value ? `${twin.value.code} bu dönemde zaten var: ${twin.value.name}.` : '',
  name: form.name.trim() ? '' : 'Ders adını yaz.',
  departmentId: form.departmentId ? '' : 'Bölümü seç.',
  termId: form.termId ? '' : 'Dönemi seç.',
  teachers: !form.instructorUids.length ? 'En az bir öğretmen ekle.' : mustTeach(form.departmentId) && !form.instructorUids.includes(uid) ? 'Bu dersi açmak için öğretmenleri arasında sen de olmalısın.' : '',
  slots: form.slots.map((s, i) => {
    if (!s.start || !s.end) return 'Başlangıç ve bitiş saatini yaz.';
    if (!slotOk(s)) return 'Bitiş başlangıçtan sonra olmalı.';
    const other = form.slots.slice(0, i).find((o) => slotOk(o) && meets(s, o));
    if (other) return `${slotText(other)} saatiyle çakışıyor.`;
    return s.roomId ? '' : 'Sınıfı seç.';
  }),
}));
const wrong = computed(() => Object.keys(LABELS).filter((k) => (k === 'slots' ? errors.value.slots.some(Boolean) : errors.value[k])));
const tried = ref(false);
// Boş alan ancak kaydetmeye çalışınca, çelişki (aynı kod, çakışan saat) hemen söylenir.
const err = (k) => (tried.value || (k === 'code' && twin.value) ? errors.value[k] : '');
const slotErr = (i) => (tried.value || (form.slots[i].start && form.slots[i].end && form.slots[i].roomId) || /çakışıyor|sonra/.test(errors.value.slots[i]) ? errors.value.slots[i] : '');

// ---------- önizleme ----------
const term = computed(() => data.terms.find((t) => t.id === form.termId) ?? null);
const termHelp = computed(() => (term.value ? `${shortDate(term.value.startDate)} – ${shortDate(term.value.endDate)}, ${termWeeks(term.value)} hafta` : ''));
const limitPct = computed(() => session.instDoc?.absenceLimitPct ?? 30);
/** Yeniden planlanabilen oturum (functions/src/plan.ts replannable): başlamamış, elle düzenlenmemiş, telafi değil. */
const movable = (e) => openAt(e) > now.value && e.kind !== 'makeup' && !e.edited && !e.roomOverride && (e.status === 'planned' || (e.status === 'cancelled' && e.cancelReason === 'schedule'));
const plan = computed(() => {
  const { sessions, holidays } = expandSchedule(form.slots.filter(slotOk), term.value, now.value);
  const old = new Map((data.events ?? []).map((e) => [e.id, e]));
  const want = new Map(sessions.map((s) => [`${editId.value}-${s.date}-${s.start.replace(':', '')}`, s]));
  const stay = [...old.values()].filter((e) => !movable(e) && e.status !== 'cancelled');
  const all = stay.map((e) => ms(e.startAt));
  const change = { added: 0, dropped: 0, moved: 0 };
  const again = [];
  // Aynı günde biri düşüp öteki eklenirse oturumun saati değişmiş demektir.
  const gone = [...old.values()].filter((e) => movable(e) && e.status !== 'cancelled' && !want.has(e.id)).map((e) => localParts(e.startAt).date);
  for (const [id, s] of want) {
    const e = old.get(id);
    if (e && !movable(e)) continue;
    all.push(s.startAt);
    if (!e || e.status === 'cancelled') {
      const same = gone.indexOf(s.date);
      if (same < 0) {
        change.added++;
        // Elle iptal edilen ya da taşınan oturumun asıl günü kimliğindedir; yeni saat o güne yeniden oturum açar (planEvents).
        const kept = [...old.values()].find((o) => o.edited && o.kind !== 'makeup' && !want.has(o.id) && o.id.startsWith(`${editId.value}-${s.date}-`));
        if (kept) again.push({ date: s.date, e: kept });
      } else (gone.splice(same, 1), change.moved++);
    }
    else if (localParts(e.endAt).time !== s.end || (e.roomId ?? '') !== s.roomId) change.moved++;
  }
  change.dropped = gone.length;
  all.sort((a, b) => a - b);
  const done = stay.filter((e) => phase(e, now.value) === 'done').length;
  return { total: all.length, first: all[0], last: all.at(-1), done, holidays, change, again };
});
const when = (t) => `${shortDate(isoDay(t))} ${localParts(t).time}`;
const holidayText = computed(() => {
  const h = plan.value.holidays.map((x) => shortDate(x.date));
  return h.length > 4 ? `${h.slice(0, 3).join(', ')} ve ${h.length - 3} gün daha` : h.join(', ');
});
const changeText = computed(() => {
  const { added, dropped, moved } = plan.value.change;
  if (!editId.value || !(added + dropped + moved)) return '';
  return [added && `${added} oturum eklenir`, dropped && `${dropped} oturum iptal olur`, moved && `${moved} oturumun saati ya da sınıfı değişir`].filter(Boolean).join(', ');
});
// Uyarılar kaydı engellemez.
const warnings = computed(() => {
  const w = plan.value.again.map(({ date, e }) =>
    e.status === 'cancelled'
      ? `${shortDate(date)} dersi iptal edilmişti, yeni saatle yeniden açılır.`
      : `${shortDate(date)} dersi elle düzenlenmişti (${when(ms(e.startAt))}). Aynı kalır, ${shortDate(date)} için yeni saatle bir oturum daha açılır.`,
  );
  const others = data.courses.filter((c) => c.id !== editId.value && c.termId === form.termId);
  for (const s of form.slots.filter(slotOk)) {
    for (const c of others) {
      for (const o of c.schedule ?? []) {
        if (!meets(s, o)) continue;
        if (s.roomId && (o.roomId ?? c.roomId) === s.roomId) w.push(`${roomName(s.roomId)} dolu: ${slotText(o)} ${c.code} dersi orada.`);
        for (const t of form.instructorUids) if ((c.instructorUids ?? []).includes(t)) w.push(`${nameOf(t)} aynı saatte ${c.code} dersinde: ${slotText(o)}.`);
      }
    }
  }
  const n = data.course?.activeCount ?? 0;
  for (const s of form.slots) {
    const cap = roomOf(s.roomId)?.capacity;
    if (cap && n > cap) w.push(`${roomName(s.roomId)} ${cap} kişilik, listede ${n} öğrenci var.`);
  }
  // Cihaz sınıfa bağlı değildir, dersten önce öğretmen yükler; bir cihaz yaklaşık 80 kişiye yeter (PROJE.md §3.5).
  if (n > 80) w.push(`${n} öğrenci için dersten önce ${Math.ceil(n / 80)} cihaz yükle.`);
  if (!data.devices.some((d) => d.enabled !== false)) w.push('Kurumda kurulu cihaz yok. Yoklama alabilmek için önce cihaz kurulmalı.');
  if (term.value && !plan.value.total && form.slots.some(slotOk)) w.push('Bu dönemde kalan ders günü yok, oturum oluşmaz.');
  return [...new Set(w)];
});

// ---------- kaydet ----------
const saving = ref(false);
const saved = ref(false);
const saveError = ref('');
// Alanlar düzeldikçe kısalır, hepsi dolunca kalkar.
const problem = computed(() => saveError.value || (tried.value && wrong.value.length ? `Eksik ya da hatalı: ${wrong.value.map((k) => LABELS[k]).join(', ')}.` : ''));
const slow = ref(false);
let left = false;
const dirty = computed(() => filled.value && !saved.value && changed.value.length > 0);
const box = ref(null);
async function save() {
  if (saving.value) return;
  tried.value = true;
  saveError.value = '';
  if (wrong.value.length) {
    await nextTick();
    box.value.querySelector('.ferr')?.closest('.fld,.slot,.card').querySelector('input:not(:disabled),select:not(:disabled),button')?.focus();
    return;
  }
  // Bağlantı yokken yazım bekler, sonucu gelmez; düğme kilitli kalmasın.
  if (offlineSince.value) return (saveError.value = 'İnternet yok. Bağlantı gelince tekrar kaydet.');
  saving.value = true;
  const editing = editId.value; // sayfadan çıkılınca adres değişir
  const timer = setTimeout(() => (slow.value = true), 6000);
  const first = form.slots[0].roomId;
  const fields = {
    code: { code: code.value },
    name: { name: form.name.trim() },
    departmentId: { departmentId: form.departmentId },
    termId: { termId: form.termId },
    teachers: { instructorUids: form.instructorUids },
    slots: { roomId: first, schedule: form.slots.map((s) => ({ day: Number(s.day), start: s.start, end: s.end, ...(s.roomId !== first ? { roomId: s.roomId } : {}) })) },
    // null: kurumun varsayılanı (planEvents).
    rules: { openBeforeMin: form.own ? form.openBeforeMin : null, lateAfterMin: form.own ? form.lateAfterMin : null },
  };
  try {
    // Düzenlemede yalnız değişen parça yazılır: başkasının aynı anda kaydettiği geri alınmaz.
    const parts = editing ? changed.value : Object.keys(fields);
    const id = await saveCourse(editing, Object.assign({}, ...parts.map((part) => fields[part])));
    saved.value = true;
    toast(editing ? `${code.value} kaydedildi` : `${code.value} açıldı, sırada öğrenci listesi var`, editing ? {} : { action: { label: 'Liste ekle', run: () => router.push({ path: '/dersler/liste', query: { ders: id } }) } });
    if (!left) router.push(`/dersler/${id}`); // geç gelen cevap başka sayfaya geçeni geri çekmez
  } catch (e) {
    const denied = /permission-denied/.test(e.code);
    saveError.value =
      e.reason === 'exists' || (denied && !editing)
        ? `Kaydedilemedi. ${code.value} bu dönemde başka bir öğretmende açık olabilir ya da bu bölümde ders açma yetkin yok.`
        : errorText(e, 'Kaydedilemedi');
    if (left) toast(`${code.value}: ${saveError.value}`, { tone: 'bad' });
  } finally {
    clearTimeout(timer);
    slow.value = saving.value = false;
    if (left) removeEventListener('beforeunload', onUnload);
  }
}

// Kaydederken çıkılabilir: yazım sıradadır, sonucu bildirimle söylenir. Sekme kapanırsa kaybolacağı için o yine sorar.
onBeforeRouteLeave(() => !dirty.value || saving.value || ask({ title: 'Değişiklikler kaydedilmedi', text: 'Çıkarsan bu sayfada yaptıkların silinir.', yes: 'Kaydetmeden çık', no: 'Sayfada kal', danger: true }));
const onUnload = (e) => dirty.value && e.preventDefault();
onMounted(() => addEventListener('beforeunload', onUnload));
onUnmounted(() => {
  left = true;
  if (!saving.value) removeEventListener('beforeunload', onUnload);
});

watch(editId, start, { immediate: true });
watch(ready, (r) => r && !filled.value && fill(), { immediate: true });

const back = computed(() => (editId.value && !denied.value && !gone.value ? { to: `/dersler/${editId.value}`, label: data.course?.code ?? 'Ders' } : { to: '/dersler', label: 'Dersler' }));
const askAdmin = (what) => (session.instAdmin ? `Önce Ayarlar'dan ${what} ekle.` : `Kurum yöneticisi henüz ${what} eklememiş.`);
</script>

<template>
  <PageHead :title="editId ? 'Dersi düzenle' : 'Yeni ders'" :sub="editId ? data.course?.name : ''" :back="back" />

  <StateCard v-if="denied" icon="lock" :title="editId ? 'Bu dersi düzenleyemezsin' : 'Ders açma yetkin yok'" :text="editId ? 'Ders kaldırılmış olabilir ya da bu dersin öğretmeni veya yöneticisi değilsin.' : 'Dersi öğretmenler, bölüm ve kurum yöneticileri açar.'">
    <RouterLink class="btn ghost sm" to="/dersler">Derslere dön</RouterLink>
  </StateCard>
  <StateCard v-else-if="gone" icon="book" title="Ders bulunamadı" text="Ders kaldırılmış olabilir.">
    <RouterLink class="btn ghost sm" to="/dersler">Derslere dön</RouterLink>
  </StateCard>
  <StateCard v-else-if="failed && !ready" :title="editId ? 'Ders yüklenemedi' : 'Form yüklenemedi'" :text="failed" error :retry="start" />
  <div v-else-if="!ready || !filled" class="formgrid">
    <div class="form parts"><Skel title :rows="2" /><Skel title :rows="1" /><Skel title :rows="2" /></div>
    <Skel :h="420" />
  </div>

  <form v-else ref="box" class="formgrid" novalidate @submit.prevent="save">
    <div class="form parts">
      <section class="card form">
        <h2 class="h">Ders</h2>
        <div class="two kod">
          <Field v-slot="f" label="Ders kodu" :error="err('code')" :help="editId ? 'Kod sonradan değişmez.' : ''">
            <div :class="['inp', { bad: err('code'), off: editId }]"><input :id="f.id" v-bind="f.aria" v-model="form.code" class="num" placeholder="BM309" maxlength="12" autocomplete="off" spellcheck="false" :disabled="!!editId" /></div>
          </Field>
          <Field v-slot="f" label="Ders adı" :error="err('name')">
            <div :class="['inp', { bad: err('name') }]"><input :id="f.id" v-bind="f.aria" v-model="form.name" placeholder="Mobil Uygulama Geliştirme" maxlength="120" autocomplete="off" /></div>
          </Field>
        </div>
        <div class="two">
          <Field v-slot="f" label="Bölüm" :error="err('departmentId')" :help="data.departments.length ? '' : askAdmin('bölüm')">
            <div :class="['inp', { bad: err('departmentId') }]">
              <Icon name="school" />
              <select :id="f.id" v-bind="f.aria" v-model="form.departmentId">
                <option value="" disabled>Bölüm seç</option>
                <option v-for="d in deptOptions" :key="d.id" :value="d.id">{{ d.name }}</option>
              </select>
            </div>
          </Field>
          <Field v-slot="f" label="Dönem" :error="err('termId')" :help="data.terms.length ? termHelp : askAdmin('dönem')">
            <div :class="['inp', { bad: err('termId'), off: editId }]">
              <Icon name="cal" />
              <select :id="f.id" v-bind="f.aria" v-model="form.termId" :disabled="!!editId">
                <option value="" disabled>Dönem seç</option>
                <option v-for="t in termOptions" :key="t.id" :value="t.id">{{ t.name ?? t.id }}</option>
              </select>
            </div>
          </Field>
        </div>
      </section>

      <section class="card">
        <div class="card-h"><h2>Öğretmenler</h2><p>Dersin her öğretmeni yoklamayı alır, görür ve düzeltir.</p></div>
        <div class="who">
          <span v-for="t in form.instructorUids" :key="t" class="per">
            <Avatar :name="memberOf(t)?.name ?? ''" :size="34" /><span class="cut">{{ nameOf(t) }}</span>
            <button v-if="!locked(t)" type="button" class="ib" :aria-label="`${nameOf(t)}, dersten çıkar`" @click="toggleTeacher(t)"><Icon name="x" small /></button>
          </span>
          <button type="button" class="btn ghost sm" @click="((q = ''), (picking = true))"><Icon name="plus" small />Öğretmen ekle</button>
        </div>
        <p v-if="err('teachers')" class="ferr" role="alert"><Icon name="alert" />{{ err('teachers') }}</p>
      </section>

      <section class="card">
        <div class="card-h">
          <h2>Haftalık saat</h2>
          <p>Her saat dönem boyunca haftada bir oturum açar, tatile denk gelen düşer.</p>
        </div>
        <ul class="slots">
          <li v-for="(s, i) in form.slots" :key="i" class="slot">
            <Field v-slot="f" label="Gün"><div class="inp"><select :id="f.id" v-model.number="s.day"><option v-for="[n, label] in WEEKDAYS" :key="n" :value="n">{{ label }}</option></select></div></Field>
            <Field v-slot="f" label="Başlangıç"><div :class="['inp', { bad: slotErr(i) && errors.slots[i] !== 'Sınıfı seç.' }]"><input :id="f.id" v-model="s.start" type="time" class="num" :aria-invalid="slotErr(i) ? 'true' : undefined" :aria-describedby="slotErr(i) ? `slot-${i}` : undefined" /></div></Field>
            <Field v-slot="f" label="Bitiş"><div :class="['inp', { bad: slotErr(i) && errors.slots[i] !== 'Sınıfı seç.' }]"><input :id="f.id" v-model="s.end" type="time" class="num" :aria-invalid="slotErr(i) ? 'true' : undefined" :aria-describedby="slotErr(i) ? `slot-${i}` : undefined" /></div></Field>
            <Field v-slot="f" label="Sınıf">
              <div :class="['inp', { bad: slotErr(i) && !s.roomId }]">
                <select :id="f.id" v-model="s.roomId" :aria-invalid="slotErr(i) && !s.roomId ? 'true' : undefined" :aria-describedby="slotErr(i) ? `slot-${i}` : undefined">
                  <option value="" disabled>Sınıf seç</option>
                  <option v-for="r in data.rooms" :key="r.id" :value="r.id">{{ r.code ?? r.id }}{{ r.capacity ? ` · ${r.capacity} kişi` : '' }}</option>
                </select>
              </div>
            </Field>
            <button type="button" class="ib red" :disabled="form.slots.length === 1" :aria-label="`${weekdayName(s.day)} saatini sil`" @click="form.slots.splice(i, 1)"><Icon name="trash" small /></button>
            <p v-if="slotErr(i)" :id="`slot-${i}`" class="ferr" role="alert"><Icon name="alert" />{{ slotErr(i) }}</p>
          </li>
        </ul>
        <p v-if="!data.rooms.length" class="help">{{ askAdmin('sınıf') }}</p>
        <button v-if="form.slots.length < 4" type="button" class="btn soft sm" @click="addSlot"><Icon name="plus" small />Saat ekle</button>
      </section>

      <section class="card">
        <div class="card-h">
          <h2>Yoklama kuralları</h2>
          <Seg v-model="form.own" flat label="Yoklama kuralları" :items="[{ v: false, label: 'Kurumunki' }, { v: true, label: 'Bu derse özel' }]" />
        </div>
        <template v-if="form.own">
          <div class="rule">
            <span><b>Yoklama açılır</b><small>Dersten önce</small></span>
            <Stepper v-model="form.openBeforeMin" label="Yoklama dersten önce açılır" :max="60" :step="form.openBeforeMin % 5 ? 1 : 5" :show="(v) => `${v} dk`" />
          </div>
          <div class="rule">
            <span><b>Geç sayılır</b><small>Ders başladıktan sonra</small></span>
            <Stepper v-model="form.lateAfterMin" label="Ders başladıktan sonra geç sayılır" :max="120" :step="form.lateAfterMin % 5 ? 1 : 5" :show="(v) => `${v} dk`" />
          </div>
        </template>
        <p v-else class="note"><Icon name="clock" />Yoklama dersten {{ defaults.openBeforeMin }} dk önce açılır. Ders başladıktan {{ defaults.lateAfterMin }} dk sonra gelen Geç sayılır.</p>
      </section>

      <section v-if="editId" class="card list">
        <span :class="['disc', { soft: !data.course.activeCount }]"><Icon name="users" /></span>
        <div class="grow"><h2 class="h">Öğrenci listesi</h2><p class="muted num">{{ data.course.activeCount ? `${data.course.activeCount} öğrenci` : 'Henüz boş' }}</p></div>
        <RouterLink class="btn ghost sm" :to="{ path: '/dersler/liste', query: { ders: editId } }">Liste ekle</RouterLink>
      </section>
      <p v-else class="note later"><Icon name="users" />Öğrenci listesini dersi kaydedince eklersin.</p>
    </div>

    <aside class="dcard stick prev">
      <p class="meta">{{ code || 'Ders kodu' }}{{ form.name.trim() ? ` · ${form.name.trim()}` : '' }}</p>
      <p class="tot" aria-live="polite"><b class="num">{{ plan.total }}</b><span>oturum<small v-if="plan.done" class="num">{{ plan.done }} işlendi, {{ plan.total - plan.done }} kaldı</small></span></p>
      <dl v-if="plan.total" class="num">
        <div><dt>İlk ders</dt><dd>{{ when(plan.first) }}</dd></div>
        <div><dt>Son ders</dt><dd>{{ when(plan.last) }}</dd></div>
        <div><dt>Devamsızlık hakkı (%{{ limitPct }})</dt><dd>{{ Math.floor((plan.total * limitPct) / 100) }} oturum</dd></div>
        <div v-if="holidayText"><dt>Tatile düşen</dt><dd>{{ holidayText }}</dd></div>
      </dl>
      <p v-if="changeText" class="txt chg"><Icon name="info" /><span>Kaydedince {{ changeText }}. Geçmiş oturumlar, telafiler ve elle düzenlediklerin aynı kalır.</span></p>
      <ul v-if="warnings.length" class="warns"><li v-for="w in warnings" :key="w"><Icon name="alert" />{{ w }}</li></ul>
      <p v-if="clashes.length" class="box warn" role="status"><Icon name="alert" /><span>Sen düzenlerken başkası da değiştirdi: {{ clashes.map((part) => LABELS[part]).join(', ') }}. Kaydedersen seninki geçerli olur.</span></p>
      <p v-if="slow" class="box warn" role="status"><Icon name="wifioff" /><span>Bağlantı yavaş. Sekmeyi kapatma, bağlantı gelince kaydedilir.</span></p>
      <p v-if="problem" class="box bad" role="alert"><Icon name="alert" />{{ problem }}</p>
      <button type="submit" class="btn blue wide" :aria-busy="saving" :disabled="!!editId && !dirty && !saving">{{ saving ? 'Kaydediliyor' : editId ? (dirty ? 'Değişiklikleri kaydet' : 'Değişiklik yok') : 'Dersi kaydet' }}</button>
    </aside>
  </form>

  <Modal v-if="picking" title="Öğretmen ekle" @close="picking = false">
    <SearchBox v-if="instructors.length > 6" v-model="q" placeholder="Ad ya da e-posta" />
    <ul v-if="found.length" class="pick-l">
      <li v-for="m in found" :key="m.id">
        <button type="button" class="nm" :aria-pressed="form.instructorUids.includes(m.id)" :disabled="locked(m.id)" @click="toggleTeacher(m.id)">
          <Avatar :name="m.name ?? ''" />
          <span class="grow"><b>{{ m.name ?? m.email }}</b><small v-if="m.name" class="cut">{{ m.email }}</small></span>
          <span v-if="form.instructorUids.includes(m.id)" class="disc"><Icon name="check" small /></span>
        </button>
      </li>
    </ul>
    <p v-else class="muted">{{ q.trim() ? `“${q.trim()}” bulunamadı.` : 'Kurumda öğretmen rolünde kimse yok.' }}</p>
    <p class="note"><Icon name="info" />{{ session.instAdmin ? 'Listede olmayanı Ayarlar’daki Kullanıcılar bölümünden öğretmen rolüyle davet et.' : 'Listede olmayan öğretmeni kurum yöneticisi davet eder.' }}</p>
    <template #footer><button type="button" class="btn blue" @click="picking = false">Tamam</button></template>
  </Modal>
</template>

<style scoped>
.parts{gap:16px}
.parts > .form{gap:18px}
.kod{grid-template-columns:minmax(0,1fr) minmax(0,2.2fr)}
.card-h .seg{margin:-4px 0}

.who{display:flex;flex-wrap:wrap;gap:8px}
.per{display:inline-flex;align-items:center;gap:9px;max-width:100%;min-height:44px;padding:5px 16px 5px 5px;border-radius:999px;background:var(--soft);font-size:14.5px;font-weight:700}
.per:has(.ib){padding-right:5px}
.per .ib{width:34px;height:34px}
.per .ib:hover{background:#fff}
.who .btn{min-height:44px}

.slots{display:flex;flex-direction:column;gap:10px;margin-bottom:14px;container-type:inline-size}
.slot{display:grid;grid-template-columns:minmax(132px,1fr) 110px 110px minmax(150px,1.15fr) auto;gap:0 8px;align-items:end}
.slot .ib{margin-bottom:5px}
.slot .ferr{grid-column:1/-1}
/* başlıklar geniş ekranda yalnızca ilk satırda görünür */
.slot + .slot :deep(.fld > label){position:absolute;width:1px;height:1px;overflow:hidden;clip-path:inset(50%)}

.rule{display:flex;flex-wrap:wrap;align-items:center;gap:8px 16px;padding:8px 0}
.rule > span{flex:1 1 90px}
.rule + .rule{border-top:1px solid var(--line)}
.rule b,.rule small{display:block}
.rule b{font-size:14.5px;font-weight:800}
.rule small{font-size:13px;font-weight:600;color:var(--muted)}
.list{display:flex;align-items:center;gap:14px}
.list p{font-size:14px;font-weight:600}
.later{padding:0 8px}

.prev{display:flex;flex-direction:column;gap:18px}
.prev .meta{overflow-wrap:anywhere}
.tot{display:flex;align-items:flex-end;gap:14px;margin:-6px 0 0}
.tot b{font-size:84px;font-weight:800;letter-spacing:-.055em;line-height:.86}
.tot span{font-size:20px;font-weight:800;line-height:1.25}
.tot small{display:block;font-size:13px;font-weight:600;color:var(--dark-muted)}
.prev dl > div{display:flex;justify-content:space-between;gap:16px;padding:10px 0;border-top:1px solid var(--dark-line);font-size:14px}
.prev dl > div:last-child{padding-bottom:0}
.prev dt{font-weight:600;color:var(--dark-muted)}
.prev dd{font-weight:700;text-align:right}
.warns{display:flex;flex-direction:column;gap:8px}
.warns li,.chg{display:flex;gap:10px;padding:12px 14px;border-radius:16px;background:var(--dark-line);font-size:13.5px;font-weight:600;line-height:1.4}
.warns .i{color:#FBBF24}
.chg .i{color:var(--dark-muted)}
.prev .box.warn{color:var(--ink)}
.prev .btn:disabled{background:var(--dark-line);color:var(--dark-muted)}

.pick-l{display:flex;flex-direction:column;gap:2px;margin:0 -10px}
.pick-l button{width:100%;min-height:60px;padding:8px 10px;border-radius:18px;transition:background .15s}
.pick-l button:hover{background:var(--soft)}
.pick-l .disc{width:30px;height:30px;background:var(--brand);color:#fff}
.pick-l button:disabled{opacity:.55}

/* satır sığmayınca (telefon, dar iki sütun) her saat kendi kutusunda iki kat olur */
@container (max-width:579px){
  .slot{grid-template-columns:repeat(2,minmax(0,1fr)) auto;gap:10px 8px;padding:14px;border-radius:20px;background:var(--soft)}
  .slot .inp{background:#fff}
  .slot > :nth-child(1){grid-area:1/1}
  .slot > :nth-child(4){grid-area:1/2}
  .slot > .ib{grid-area:1/3}
  .slot > :nth-child(2){grid-area:2/1}
  .slot > :nth-child(3){grid-area:2/2}
  .slot + .slot :deep(.fld > label){position:static;width:auto;height:auto;clip-path:none}
}
@container (max-width:400px){
  .slot{grid-template-columns:repeat(2,minmax(0,1fr))}
  .slot > :nth-child(1){grid-area:1/1/2/3;margin-right:52px}
  .slot > .ib{grid-area:1/2;justify-self:end}
  .slot > :nth-child(4){grid-area:3/1/4/3}
  .slot .inp:has([type=time]){padding:0 12px}
}
@media (max-width:760px){
  .kod{grid-template-columns:minmax(0,1fr)}
  .per{padding-top:0;padding-bottom:0}
  .per:has(.ib){padding-right:0}
  .slot .ib{margin-bottom:3px}
  .list{flex-wrap:wrap}
}
</style>
