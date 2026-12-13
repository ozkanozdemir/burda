<script setup>
// Ders ekle ve düzenle (PROJE.md §3.5, DESIGN.md "Ders ekle"): kod ve ad, bölüm ve dönem, öğretmenler, haftalık saatler
// (en çok dört), yoklama kuralları. Kaydedince planEvents dönemin oturumlarını üretir; öğrenci listesi ders kaydedildikten
// sonra Liste ekle'den girilir.
import { computed, onUnmounted, reactive, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import Avatar from '../components/Avatar.vue';
import Icon from '../components/Icon.vue';
import { session } from '../session.js';
import { saveCourse, watchCourse, watchCourses, watchDepartments, watchMembers, watchRooms, watchTerms } from '../data.js';
import { expandSchedule, shortDate, termWeeks, weekdayName, WEEKDAYS } from '../format.js';

const route = useRoute();
const router = useRouter();
const editId = computed(() => route.params.id ?? null);

const departments = ref([]);
const terms = ref([]);
const rooms = ref([]);
const members = ref([]);
const courses = ref([]);
const course = ref(null);
const offs = [
  watchDepartments((v) => (departments.value = v)),
  watchTerms((v) => (terms.value = v)),
  watchRooms((v) => (rooms.value = v)),
  watchMembers((v) => (members.value = v)),
  watchCourses((v) => (courses.value = v), () => {}),
];
let offCourse = null;
onUnmounted(() => {
  offs.forEach((f) => f());
  offCourse?.();
});

const uid = session.user.uid;
const isDeptAdmin = session.roles.includes('dept_admin');
const myDepts = session.claims.depts ?? [];
// Yönetici olmayan öğretmen dersi ancak kendisi öğretmeniyse açar (kurallar: teaches).
const mustTeach = (deptId) => !session.instAdmin && !(isDeptAdmin && myDepts.includes(deptId));

const form = reactive({
  code: '',
  name: '',
  departmentId: '',
  termId: '',
  instructorUids: [],
  slots: [{ day: 1, start: '09:00', end: '10:50', roomId: '' }],
  own: false,
  openBeforeMin: 10,
  lateAfterMin: 15,
});
const defaults = computed(() => session.instDoc?.defaults ?? {});

// Düzenleme: ders bir kez forma dolar.
const filled = ref(false);
watch(
  editId,
  (id) => {
    offCourse?.();
    filled.value = !id;
    if (!id) return;
    offCourse = watchCourse(id, (c) => {
      course.value = c;
      if (!c || filled.value) return;
      Object.assign(form, {
        code: c.code ?? '',
        name: c.name ?? '',
        departmentId: c.departmentId ?? '',
        termId: c.termId ?? '',
        instructorUids: [...(c.instructorUids ?? [])],
        slots: (c.schedule ?? []).map((s) => ({ day: s.day, start: s.start, end: s.end, roomId: s.roomId ?? c.roomId ?? '' })),
        own: typeof c.openBeforeMin === 'number' || typeof c.lateAfterMin === 'number',
        openBeforeMin: c.openBeforeMin ?? defaults.value.openBeforeMin ?? 10,
        lateAfterMin: c.lateAfterMin ?? defaults.value.lateAfterMin ?? 15,
      });
      if (!form.slots.length) form.slots.push({ day: 1, start: '09:00', end: '10:50', roomId: c.roomId ?? '' });
      filled.value = true;
    });
  },
  { immediate: true },
);

// Yeni derste ilk değerler: yöneticinin bölümü, sıradaki dönem, öğretmense kendisi, ilk sınıf.
const deptOptions = computed(() =>
  session.instAdmin || !isDeptAdmin || session.roles.includes('instructor') ? departments.value : departments.value.filter((d) => myDepts.includes(d.id)),
);
const today = new Date().toISOString().slice(0, 10);
watch([deptOptions, terms, rooms], () => {
  if (editId.value) return;
  if (!form.departmentId) form.departmentId = (deptOptions.value.find((d) => myDepts.includes(d.id)) ?? deptOptions.value[0])?.id ?? '';
  if (!form.termId) form.termId = (terms.value.find((t) => t.endDate >= today) ?? terms.value.at(-1))?.id ?? '';
  if (!form.instructorUids.length && session.roles.includes('instructor')) form.instructorUids.push(uid);
  for (const s of form.slots) if (!s.roomId && rooms.value[0]) s.roomId = rooms.value[0].id;
  if (!form.own) Object.assign(form, { openBeforeMin: defaults.value.openBeforeMin ?? 10, lateAfterMin: defaults.value.lateAfterMin ?? 15 });
});

// ---------- öğretmenler ----------
const instructors = computed(() => members.value.filter((m) => (m.roles ?? []).includes('instructor')));
const nameOf = (id) => members.value.find((m) => m.id === id)?.name ?? members.value.find((m) => m.id === id)?.email ?? id;
const addable = computed(() => instructors.value.filter((m) => !form.instructorUids.includes(m.id)));
const pickTeacher = ref('');
watch(pickTeacher, (id) => {
  if (id && !form.instructorUids.includes(id)) form.instructorUids.push(id);
  pickTeacher.value = '';
});
const locked = (id) => id === uid && mustTeach(form.departmentId);
const removeTeacher = (id) => (form.instructorUids = form.instructorUids.filter((x) => x !== id));

// ---------- haftalık saatler ----------
const addSlot = () => {
  const last = form.slots.at(-1) ?? { day: 1, start: '09:00', end: '10:50', roomId: rooms.value[0]?.id ?? '' };
  form.slots.push({ ...last, day: (Number(last.day) % 5) + 1 });
};
const removeSlot = (i) => form.slots.splice(i, 1);

// ---------- önizleme ----------
const term = computed(() => terms.value.find((t) => t.id === form.termId) ?? null);
const termHelp = computed(() => (term.value ? `${shortDate(term.value.startDate)} – ${shortDate(term.value.endDate)}, ${termWeeks(term.value)} hafta` : ''));
const plan = computed(() => expandSchedule(form.slots, term.value));
const pct = computed(() => session.instDoc?.absenceLimitPct ?? 30);
const absenceLimit = computed(() => Math.floor((plan.value.sessions.length * pct.value) / 100));
const roomName = (id) => rooms.value.find((r) => r.id === id)?.code ?? id;
const capacity = computed(() => Math.min(...form.slots.map((s) => rooms.value.find((r) => r.id === s.roomId)?.capacity ?? Infinity)));

const problems = computed(() => {
  const p = [];
  if (form.slots.some((s) => !s.start || !s.end || s.end <= s.start)) p.push('Bitiş saati başlangıçtan sonra olmalı.');
  if (form.slots.some((s) => !s.roomId)) p.push('Her saate bir sınıf seçin.');
  if (!editId.value && form.code.trim() && courses.value.some((c) => c.code?.toUpperCase() === form.code.trim().toUpperCase() && c.termId === form.termId)) {
    p.push(`${form.code.trim().toUpperCase()} bu dönemde zaten var.`);
  }
  if (form.own && !(form.lateAfterMin >= 0 && form.openBeforeMin >= 0)) p.push('Yoklama kuralları sayı olmalı.');
  return p;
});
// Uyarılar kaydı engellemez: sınıf o saatte başka derste dolu, kapasite listeden küçük.
const warnings = computed(() => {
  const w = [];
  for (const s of form.slots) {
    for (const c of courses.value) {
      if (c.id === editId.value || c.termId !== form.termId) continue;
      for (const o of c.schedule ?? []) {
        if (o.day === Number(s.day) && (o.roomId ?? c.roomId) === s.roomId && o.start < s.end && s.start < o.end) {
          w.push(`${roomName(s.roomId)} ${weekdayName(o.day)} ${o.start}–${o.end} saatinde ${c.code} dersinde.`);
        }
      }
    }
  }
  const n = course.value?.activeCount;
  if (n && Number.isFinite(capacity.value) && n > capacity.value) w.push(`Listede ${n} öğrenci var, sınıf kapasitesi ${capacity.value}.`);
  return [...new Set(w)];
});

const missing = computed(() => {
  if (!form.code.trim()) return 'Ders kodunu yazın';
  if (!form.name.trim()) return 'Ders adını yazın';
  if (!form.departmentId) return 'Bölüm seçin';
  if (!form.termId) return 'Dönem seçin';
  if (!form.instructorUids.length) return 'En az bir öğretmen ekleyin';
  if (mustTeach(form.departmentId) && !form.instructorUids.includes(uid)) return 'Kendinizi öğretmen olarak ekleyin';
  return problems.value[0] ?? null;
});

const saving = ref(false);
const saveError = ref('');
async function save() {
  if (missing.value) return;
  saving.value = true;
  saveError.value = '';
  const first = form.slots[0].roomId;
  try {
    const id = await saveCourse(editId.value, {
      code: form.code.trim().toLocaleUpperCase('tr-TR'),
      name: form.name.trim(),
      departmentId: form.departmentId,
      termId: form.termId,
      instructorUids: form.instructorUids,
      roomId: first,
      schedule: form.slots.map((s) => ({ day: Number(s.day), start: s.start, end: s.end, ...(s.roomId !== first ? { roomId: s.roomId } : {}) })),
      // null: kurumun varsayılanı (planEvents).
      openBeforeMin: form.own ? Number(form.openBeforeMin) : null,
      lateAfterMin: form.own ? Number(form.lateAfterMin) : null,
    });
    router.push(`/dersler/${id}`);
  } catch (e) {
    saveError.value = e.code === 'permission-denied' ? 'Kaydedilemedi: bu bölümde ders açma yetkin yok.' : `Kaydedilemedi (${e.code ?? e.message}).`;
  } finally {
    saving.value = false;
  }
}
const cancelTo = computed(() => (editId.value ? `/dersler/${editId.value}` : '/dersler'));
</script>

<template>
  <div class="ptop">
    <div class="t">
      <h3>{{ editId ? 'Dersi düzenle' : 'Yeni ders' }}</h3>
      <span>Dersler<template v-if="departments.find((d) => d.id === form.departmentId)"> · {{ departments.find((d) => d.id === form.departmentId).name }}</template></span>
    </div>
    <RouterLink class="btn ghost sm" :to="cancelTo">Vazgeç</RouterLink>
    <button class="btn blue sm" :disabled="!!missing || saving" :title="missing ?? ''" @click="save">{{ saving ? 'Kaydediliyor…' : 'Dersi kaydet' }}</button>
  </div>
  <p v-if="saveError" class="err">{{ saveError }}</p>
  <div v-if="editId && !course && filled" class="card"><p class="empty">Ders bulunamadı.</p></div>

  <div class="formgrid wide">
    <div class="card fs">
      <div class="row2">
        <div class="fld"><label for="d-kod">Ders kodu</label><div class="inp"><input id="d-kod" v-model="form.code" class="num" placeholder="BM309" maxlength="12" :disabled="!!editId"></div></div>
        <div class="fld"><label for="d-ad">Ders adı</label><div class="inp"><input id="d-ad" v-model="form.name" placeholder="Mobil Uygulama Geliştirme" maxlength="120"></div></div>
      </div>
      <div class="row2 rev">
        <div class="fld">
          <label for="d-bol">Bölüm</label>
          <div class="inp"><Icon name="school" /><select id="d-bol" v-model="form.departmentId" style="appearance:none"><option v-for="d in deptOptions" :key="d.id" :value="d.id">{{ d.name }}</option></select><Icon name="down" /></div>
          <p v-if="!departments.length" class="help">Önce Ayarlar'dan bölüm ekleyin.</p>
        </div>
        <div class="fld">
          <label for="d-don">Dönem</label>
          <div class="inp"><Icon name="cal" /><select id="d-don" v-model="form.termId" style="appearance:none" :disabled="!!editId"><option v-for="t in terms" :key="t.id" :value="t.id">{{ t.name ?? t.id }}</option></select><Icon name="down" /></div>
          <p class="help">{{ termHelp || 'Önce Ayarlar\'dan dönem ekleyin.' }}</p>
        </div>
      </div>

      <div class="fld">
        <span class="lb">Öğretmenler</span>
        <div class="pchs">
          <span v-for="id in form.instructorUids" :key="id" class="pch">
            <Avatar :name="nameOf(id)" :size="30" />{{ nameOf(id) }}
            <button v-if="!locked(id)" class="x" :aria-label="`${nameOf(id)} çıkar`" @click="removeTeacher(id)"><Icon name="x" /></button>
          </span>
          <label class="padd" :class="{ off: !addable.length }">
            <Icon name="plus" />
            <select v-model="pickTeacher" :disabled="!addable.length" aria-label="Öğretmen ekle" style="appearance:none;border:0;background:none;font:inherit;color:inherit;cursor:pointer">
              <option value="">Öğretmen ekle</option>
              <option v-for="m in addable" :key="m.id" :value="m.id">{{ m.name ?? m.email }}</option>
            </select>
          </label>
        </div>
        <p class="help">Dersin her öğretmeni yoklamayı görür ve düzeltir. Listede yoksa Ayarlar'dan öğretmen rolüyle ekleyin.</p>
      </div>

      <div class="fld">
        <span class="lb">Haftalık saatler</span>
        <div class="slothd" aria-hidden="true"><span>Gün</span><span>Başlangıç</span><span>Bitiş</span><span>Sınıf</span><span></span></div>
        <div class="slots">
          <div v-for="(s, i) in form.slots" :key="i" class="slot">
            <div class="inp"><select v-model.number="s.day" aria-label="Gün" style="appearance:none"><option v-for="[n, label] in WEEKDAYS" :key="n" :value="n">{{ label }}</option></select><Icon name="down" class="r" /></div>
            <div class="inp"><input v-model="s.start" type="time" class="num" aria-label="Başlangıç"></div>
            <div class="inp"><input v-model="s.end" type="time" class="num" aria-label="Bitiş"></div>
            <div class="inp"><select v-model="s.roomId" aria-label="Sınıf" style="appearance:none"><option value="" disabled>Sınıf</option><option v-for="r in rooms" :key="r.id" :value="r.id">{{ r.code ?? r.id }}</option></select><Icon name="down" class="r" /></div>
            <button class="rm" :disabled="form.slots.length === 1" aria-label="Saati sil" @click="removeSlot(i)"><Icon name="x" /></button>
          </div>
        </div>
        <button class="padd" :disabled="form.slots.length >= 4" @click="addSlot"><Icon name="plus" />Saat ekle</button>
        <p class="help">Her saat dönem boyunca haftalık bir oturum üretir. Tatile denk gelen oturum düşer.<template v-if="editId"> Değişiklik yalnızca yoklaması açılmamış gelecek oturumlara işlenir.</template></p>
      </div>

      <div class="fld">
        <span class="lb">Yoklama kuralları</span>
        <div class="seg flat"><button :aria-pressed="!form.own" @click="form.own = false">Kurum kuralları</button><button :aria-pressed="form.own" @click="form.own = true">Bu derse özel</button></div>
        <div v-if="form.own" class="row2 eq" style="margin-top:10px">
          <div class="fld"><label for="d-open">Pencere kaç dk önce açılır</label><div class="inp"><input id="d-open" v-model.number="form.openBeforeMin" type="number" min="0" max="60" class="num"></div></div>
          <div class="fld"><label for="d-late">Kaçıncı dakikadan sonra geç</label><div class="inp"><input id="d-late" v-model.number="form.lateAfterMin" type="number" min="0" max="120" class="num"></div></div>
        </div>
        <p class="help">Pencere dersten {{ form.openBeforeMin }} dk önce açılır, {{ form.lateAfterMin }}. dakikadan sonra gelen Geç sayılır. Devamsızlık sınırı %{{ pct }}.</p>
      </div>

      <div class="fld">
        <span class="lb">Öğrenci listesi</span>
        <div v-if="editId && course" class="rsum">
          <span :class="['ic', { ok: course.activeCount }]"><Icon name="users" /></span>
          <div><b class="num">{{ course.activeCount ?? 0 }} öğrenci</b><span>Liste yapıştırılarak ya da CSV ile güncellenir.</span></div>
          <RouterLink :to="{ path: '/dersler/liste', query: { ders: editId } }">Liste ekle</RouterLink>
        </div>
        <div v-else class="rsum"><span class="ic"><Icon name="users" /></span><div><b>Liste henüz boş</b><span>Dersi kaydedince listeyi yapıştırın ya da CSV yükleyin.</span></div></div>
      </div>
    </div>

    <aside class="prev" aria-live="polite">
      <small>Önizleme</small>
      <p class="big"><b class="num">{{ plan.sessions.length }}</b><span>oturum</span></p>
      <p class="pv-part">{{ form.code.trim().toLocaleUpperCase('tr-TR') || 'Kod' }} · {{ form.name.trim() || 'Ders adı' }}</p>
      <ul class="dates">
        <li v-if="plan.sessions[0]">İlk ders<span class="num">{{ shortDate(plan.sessions[0].date) }} {{ plan.sessions[0].start }}</span></li>
        <li v-if="plan.sessions.length">Son ders<span class="num">{{ shortDate(plan.sessions.at(-1).date) }} {{ plan.sessions.at(-1).start }}</span></li>
        <li>Haftada<span class="num">{{ form.slots.length }} oturum</span></li>
        <li>Devamsızlık hakkı<span class="num">{{ absenceLimit }} oturum</span></li>
        <li v-for="h in plan.holidays" :key="h.date + h.start">Tatile düşen<span class="num">{{ shortDate(h.date) }} {{ h.start }}</span></li>
      </ul>
      <div class="ssid"><Icon name="device" /><span>Oturumu öğretmen dersten önce kendi telefonundan cihaza yükler; ders sınıfa bağlı bir cihaz beklemez.</span></div>
      <div class="ssid"><Icon name="users" /><span>{{ Number.isFinite(capacity) ? `Sınıf kapasitesi ${capacity}.` : 'Sınıf kapasitesi liste girilince denetlenir.' }}</span></div>
      <p v-for="w in [...problems, ...warnings]" :key="w" class="pv-warn"><Icon name="alert" /><span>{{ w }}</span></p>
    </aside>
  </div>
</template>
