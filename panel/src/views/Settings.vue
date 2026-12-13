<script setup>
// Ayarlar (PROJE.md §3.5, kurum yöneticisi): yoklama kuralları, kullanıcılar ve roller, bölümler, dönemler ve tatiller,
// sınıflar. Kurallar yazmayı yalnızca kurum yöneticisine açar; kişi eklemeyi inviteMember yapar (hesap yoksa açılır),
// rolleri değiştirince setClaimsMember claim'leri yazar. Dönem değişince planEventsTerm dersleri yeniden planlar.
import { computed, onUnmounted, reactive, ref, watch } from 'vue';
import { useRoute } from 'vue-router';
import Avatar from '../components/Avatar.vue';
import Icon from '../components/Icon.vue';
import { session } from '../session.js';
import {
  inviteMember,
  removeMember,
  resendInvite,
  saveDepartment,
  saveInstitution,
  saveRoom,
  saveTerm,
  slug,
  updateMember,
  watchDepartments,
  watchMembers,
  watchRooms,
  watchTerms,
} from '../data.js';
import { shortDate, termWeeks } from '../format.js';

const route = useRoute();
const SECTIONS = [
  ['kurallar', 'Yoklama kuralları'],
  ['kullanicilar', 'Kullanıcılar ve roller'],
  ['bolumler', 'Bölümler'],
  ['donemler', 'Dönemler ve tatiller'],
  ['siniflar', 'Sınıflar'],
];
const section = computed(() => (SECTIONS.some(([k]) => k === route.params.bolum) ? route.params.bolum : 'kurallar'));

const departments = ref([]);
const terms = ref([]);
const rooms = ref([]);
const members = ref([]);
const offs = [
  watchDepartments((v) => (departments.value = v)),
  watchTerms((v) => (terms.value = v)),
  watchRooms((v) => (rooms.value = v)),
  watchMembers((v) => (members.value = v)),
];
onUnmounted(() => offs.forEach((f) => f()));
const flash = ref('');
const error = ref('');
const done = (t) => {
  flash.value = t;
  error.value = '';
  setTimeout(() => flash.value === t && (flash.value = ''), 2500);
};
const fail = (e) => (error.value = e.code === 'permission-denied' ? 'Kaydedilemedi: kurum yöneticisi olmalısınız.' : `Kaydedilemedi (${e.reason ?? e.code ?? e.message}).`);

// ---------- yoklama kuralları ----------
const inst = computed(() => session.instDoc ?? {});
const rules = reactive({ openBeforeMin: 10, lateAfterMin: 15, absenceLimitPct: 30, notifyNearLimit: true, limited: true, editWindowDays: 14 });
const fromInst = () => {
  const i = inst.value;
  Object.assign(rules, {
    openBeforeMin: i.defaults?.openBeforeMin ?? 10,
    lateAfterMin: i.defaults?.lateAfterMin ?? 15,
    absenceLimitPct: i.absenceLimitPct ?? 30,
    notifyNearLimit: i.notifyNearLimit !== false,
    limited: !('editWindowDays' in i) || i.editWindowDays !== null,
    editWindowDays: i.editWindowDays ?? 14,
  });
};
watch(inst, fromInst, { immediate: true });
const ruleFields = computed(() => ({
  defaults: { openBeforeMin: rules.openBeforeMin, lateAfterMin: rules.lateAfterMin },
  absenceLimitPct: rules.absenceLimitPct,
  notifyNearLimit: rules.notifyNearLimit,
  editWindowDays: rules.limited ? rules.editWindowDays : null,
}));
const dirty = computed(() => {
  const i = inst.value;
  const f = ruleFields.value;
  return (
    f.defaults.openBeforeMin !== (i.defaults?.openBeforeMin ?? 10) ||
    f.defaults.lateAfterMin !== (i.defaults?.lateAfterMin ?? 15) ||
    f.absenceLimitPct !== (i.absenceLimitPct ?? 30) ||
    f.notifyNearLimit !== (i.notifyNearLimit !== false) ||
    f.editWindowDays !== ('editWindowDays' in i ? i.editWindowDays : 14)
  );
});
const step = (k, d, lo, hi) => (rules[k] = Math.min(hi, Math.max(lo, rules[k] + d)));
const savingRules = ref(false);
async function saveRules() {
  savingRules.value = true;
  try {
    const f = ruleFields.value;
    await saveInstitution(f);
    session.instDoc = { ...session.instDoc, ...f };
    done('Yoklama kuralları kaydedildi.');
  } catch (e) {
    fail(e);
  } finally {
    savingRules.value = false;
  }
}
const sampleLimit = computed(() => Math.floor((14 * rules.absenceLimitPct) / 100));

// ---------- kullanıcılar ve roller ----------
const ROLES = [
  ['inst_admin', 'Kurum yöneticisi'],
  ['dept_admin', 'Bölüm yöneticisi'],
  ['instructor', 'Öğretmen'],
  ['advisor', 'Danışman'],
];
const roleLabel = (r) => ROLES.find(([k]) => k === r)?.[1] ?? r;
const deptName = (id) => departments.value.find((d) => d.id === id)?.code ?? id;
// Düzenleme kopyaları liste gelince hazırlanır (şablonda yazılmaz).
const edits = reactive({}); // uid → { roles, departmentIds }
const copyOf = (m) => ({ roles: [...(m.roles ?? [])], departmentIds: [...(m.departmentIds ?? [])] });
watch(members, (list) => list.forEach((m) => (edits[m.id] ??= copyOf(m))), { immediate: true });
const editOf = (m) => edits[m.id] ?? copyOf(m);
const toggle = (arr, v) => (arr.includes(v) ? arr.splice(arr.indexOf(v), 1) : arr.push(v));
const changed = (m) => {
  const e = edits[m.id];
  return !!e && (JSON.stringify([...e.roles].sort()) !== JSON.stringify([...(m.roles ?? [])].sort()) || JSON.stringify([...e.departmentIds].sort()) !== JSON.stringify([...(m.departmentIds ?? [])].sort()));
};
const me = session.user.uid;
const memberProblem = (m) => {
  const e = editOf(m);
  if (!e.roles.length) return 'En az bir rol seçin ya da kişiyi kaldırın.';
  if (e.roles.includes('dept_admin') && !e.departmentIds.length) return 'Bölüm yöneticisine bölüm seçin.';
  if (m.id === me && !e.roles.includes('inst_admin')) return 'Kendi kurum yöneticisi rolünüzü kaldıramazsınız.';
  return null;
};
async function saveMember(m) {
  const e = editOf(m);
  try {
    const departmentIds = e.roles.includes('dept_admin') ? e.departmentIds : [];
    await updateMember(m.id, { roles: e.roles, departmentIds });
    edits[m.id] = { roles: [...e.roles], departmentIds: [...departmentIds] };
    done(`${m.name ?? m.email}: roller kaydedildi.`);
  } catch (err) {
    fail(err);
  }
}
async function remove(m) {
  if (!confirm(`${m.name ?? m.email} kurumdan çıkarılsın mı? Paneli ve öğretmen ekranlarını göremez; geçmiş düzeltmeleri saklanır.`)) return;
  try {
    await removeMember(m.id);
    done(`${m.name ?? m.email} çıkarıldı.`);
  } catch (err) {
    fail(err);
  }
}
async function resend(m) {
  try {
    await resendInvite(m.email);
    done(`${m.email} adresine şifre belirleme bağlantısı gönderildi.`);
  } catch (err) {
    fail(err);
  }
}
const invite = reactive({ open: false, email: '', name: '', roles: ['instructor'], departmentIds: [], busy: false });
const inviteProblem = computed(() => {
  if (!/^\S+@\S+\.\S+$/.test(invite.email.trim())) return 'E-postayı yazın.';
  if (!invite.roles.length) return 'En az bir rol seçin.';
  if (invite.roles.includes('dept_admin') && !invite.departmentIds.length) return 'Bölüm yöneticisine bölüm seçin.';
  return null;
});
async function sendInvite() {
  invite.busy = true;
  try {
    const r = await inviteMember({ email: invite.email, name: invite.name, roles: invite.roles, departmentIds: invite.departmentIds });
    done(r.created ? `${invite.email} eklendi; şifre belirleme bağlantısı gönderildi.` : `${invite.email} eklendi (hesabı vardı).`);
    Object.assign(invite, { open: false, email: '', name: '', roles: ['instructor'], departmentIds: [] });
  } catch (e) {
    fail(e);
  } finally {
    invite.busy = false;
  }
}

// ---------- bölümler ----------
const dept = reactive({ code: '', name: '' });
const deptEdits = reactive({});
async function addDept() {
  const id = slug(dept.code);
  if (!id || !dept.name.trim()) return;
  if (departments.value.some((d) => d.id === id)) return (error.value = `${dept.code} zaten var.`);
  try {
    await saveDepartment(id, { code: dept.code.trim().toLocaleUpperCase('tr-TR'), name: dept.name.trim() });
    Object.assign(dept, { code: '', name: '' });
    done('Bölüm eklendi.');
  } catch (e) {
    fail(e);
  }
}
async function renameDept(d) {
  try {
    await saveDepartment(d.id, { name: deptEdits[d.id].trim() });
    delete deptEdits[d.id];
    done('Bölüm kaydedildi.');
  } catch (e) {
    fail(e);
  }
}

// ---------- dönemler ve tatiller ----------
const term = reactive({ name: '', startDate: '', endDate: '' });
async function addTerm() {
  const id = slug(term.name);
  if (!id || !term.startDate || !term.endDate || term.endDate < term.startDate) return;
  if (terms.value.some((t) => t.id === id)) return (error.value = `${term.name} zaten var.`);
  try {
    await saveTerm(id, { name: term.name.trim(), startDate: term.startDate, endDate: term.endDate, holidays: [] });
    Object.assign(term, { name: '', startDate: '', endDate: '' });
    done('Dönem eklendi.');
  } catch (e) {
    fail(e);
  }
}
const hol = reactive({}); // termId → { start, end }
const termEdits = reactive({});
watch(
  terms,
  (list) =>
    list.forEach((t) => {
      hol[t.id] ??= { start: '', end: '' };
      termEdits[t.id] ??= { startDate: t.startDate, endDate: t.endDate };
    }),
  { immediate: true },
);
const holOf = (t) => hol[t.id] ?? { start: '', end: '' };
const holLabel = (h) => (typeof h === 'string' ? shortDate(h) : `${shortDate(h.start)} – ${shortDate(h.end)}`);
async function addHoliday(t) {
  const h = holOf(t);
  if (!h.start) return;
  const item = h.end && h.end !== h.start ? { start: h.start, end: h.end } : h.start;
  if (typeof item === 'object' && item.end < item.start) return (error.value = 'Tatilin bitişi başlangıcından önce olamaz.');
  try {
    await saveTerm(t.id, { holidays: [...(t.holidays ?? []), item] });
    Object.assign(h, { start: '', end: '' });
    done('Tatil eklendi; dönemin dersleri yeniden planlanıyor.');
  } catch (e) {
    fail(e);
  }
}
async function removeHoliday(t, i) {
  try {
    await saveTerm(t.id, { holidays: (t.holidays ?? []).filter((_, j) => j !== i) });
    done('Tatil kaldırıldı; dönemin dersleri yeniden planlanıyor.');
  } catch (e) {
    fail(e);
  }
}
async function saveTermDates(t) {
  const e = termEdits[t.id];
  if (!e.startDate || !e.endDate || e.endDate < e.startDate) return (error.value = 'Dönemin bitişi başlangıcından önce olamaz.');
  try {
    await saveTerm(t.id, { startDate: e.startDate, endDate: e.endDate });
    done('Dönem kaydedildi; dersleri yeniden planlanıyor.');
  } catch (err) {
    fail(err);
  }
}

// ---------- sınıflar ----------
const room = reactive({ code: '', building: '', capacity: null });
const roomId = (code) => String(code).toLocaleUpperCase('tr-TR').replace(/[^A-Z0-9ÇĞİÖŞÜ]+/g, '').replace(/[ÇĞİÖŞÜ]/g, (c) => ({ Ç: 'C', Ğ: 'G', İ: 'I', Ö: 'O', Ş: 'S', Ü: 'U' })[c]);
async function addRoom() {
  const id = roomId(room.code);
  if (!id) return;
  if (rooms.value.some((r) => r.id === id)) return (error.value = `${room.code} zaten var.`);
  try {
    await saveRoom(id, { code: room.code.trim(), building: room.building.trim() || null, capacity: Number(room.capacity) || null });
    Object.assign(room, { code: '', building: '', capacity: null });
    done('Sınıf eklendi.');
  } catch (e) {
    fail(e);
  }
}
const roomEdits = reactive({});
watch(rooms, (list) => list.forEach((r) => (roomEdits[r.id] ??= { building: r.building ?? '', capacity: r.capacity ?? null })), { immediate: true });
async function saveRoomEdit(r) {
  try {
    const e = roomEdits[r.id];
    await saveRoom(r.id, { building: e.building.trim() || null, capacity: Number(e.capacity) || null });
    roomEdits[r.id] = { building: e.building.trim(), capacity: Number(e.capacity) || null };
    done('Sınıf kaydedildi.');
  } catch (err) {
    fail(err);
  }
}
const roomChanged = (r) => roomEdits[r.id] && (roomEdits[r.id].building.trim() !== (r.building ?? '') || (Number(roomEdits[r.id].capacity) || null) !== (r.capacity ?? null));
</script>

<template>
  <div class="ptop">
    <div class="t"><h3>Ayarlar</h3><span>{{ inst.name ?? session.inst }} · kurum geneli</span></div>
    <button v-if="section === 'kurallar'" class="btn blue sm" :disabled="!dirty || savingRules || !session.instAdmin" @click="saveRules">{{ savingRules ? 'Kaydediliyor…' : dirty ? 'Değişiklikleri kaydet' : 'Değişiklik yok' }}</button>
    <button v-if="section === 'kullanicilar' && session.instAdmin" class="btn ghost sm" @click="invite.open = !invite.open"><Icon name="plus" small />Kişi davet et</button>
  </div>
  <p v-if="!session.instAdmin" class="err">Ayarları yalnızca kurum yöneticisi değiştirir.</p>
  <p v-if="error" class="err">{{ error }}</p>
  <p v-if="flash" class="pend"><Icon name="check" /><span>{{ flash }}</span></p>

  <div class="setgrid">
    <nav class="subnav" aria-label="Ayar bölümleri">
      <RouterLink v-for="[k, label] in SECTIONS" :key="k" :to="`/ayarlar/${k}`" :class="{ on: section === k }">{{ label }}</RouterLink>
      <RouterLink to="/cihazlar">Cihaz ağı</RouterLink>
      <RouterLink to="/dersler/liste">Öğrenci listeleri</RouterLink>
      <span class="soon">OBS bağlantısı<small>Yakında</small></span>
    </nav>

    <div class="setcol">
      <!-- yoklama kuralları -->
      <section v-if="section === 'kurallar'" class="card" aria-labelledby="h-rules">
        <div class="card-h"><h4 id="h-rules">Yoklama kuralları</h4><span class="chip">Dersler kendi kuralını seçebilir</span></div>
        <div class="setrow">
          <div><b>Pencere açılışı</b><span>Ders başlamadan önce</span></div>
          <div class="stepper"><button :disabled="rules.openBeforeMin <= 0" aria-label="Azalt" @click="step('openBeforeMin', -5, 0, 30)"><Icon name="minus" /></button><output class="num">{{ rules.openBeforeMin }} dk</output><button :disabled="rules.openBeforeMin >= 30" aria-label="Artır" @click="step('openBeforeMin', 5, 0, 30)"><Icon name="plus" /></button></div>
        </div>
        <div class="setrow">
          <div><b>Geç sayılma</b><span>Dersin başından sonra</span></div>
          <div class="stepper"><button :disabled="rules.lateAfterMin <= 5" aria-label="Azalt" @click="step('lateAfterMin', -5, 5, 60)"><Icon name="minus" /></button><output class="num">{{ rules.lateAfterMin }} dk</output><button :disabled="rules.lateAfterMin >= 60" aria-label="Artır" @click="step('lateAfterMin', 5, 5, 60)"><Icon name="plus" /></button></div>
        </div>
        <div class="setrow">
          <div><b>Devamsızlık sınırı</b><span>14 haftalık derste {{ sampleLimit }} hak</span></div>
          <div class="stepper"><button :disabled="rules.absenceLimitPct <= 10" aria-label="Azalt" @click="step('absenceLimitPct', -5, 10, 50)"><Icon name="minus" /></button><output class="num">%{{ rules.absenceLimitPct }}</output><button :disabled="rules.absenceLimitPct >= 50" aria-label="Artır" @click="step('absenceLimitPct', 5, 10, 50)"><Icon name="plus" /></button></div>
        </div>
        <div class="setrow">
          <div><b>Sınır uyarısı</b><span>Son hak kalınca öğrenciye bildirim gider (bildirimler sonraki aşamada).</span></div>
          <button class="tg" role="switch" :aria-checked="rules.notifyNearLimit" aria-label="Sınır uyarısı" @click="rules.notifyNearLimit = !rules.notifyNearLimit"></button>
        </div>
        <div class="setrow">
          <div><b>Geçmişi düzeltme</b><span>{{ rules.limited ? `Öğretmen en fazla ${rules.editWindowDays} gün geriye düzeltebilir; sonrası bölüm yöneticisinin.` : 'Öğretmen süre sınırı olmadan düzeltebilir.' }}</span></div>
          <div style="display:flex;align-items:center;gap:10px">
            <div v-if="rules.limited" class="stepper"><button :disabled="rules.editWindowDays <= 1" aria-label="Azalt" @click="step('editWindowDays', -1, 1, 90)"><Icon name="minus" /></button><output class="num">{{ rules.editWindowDays }} gün</output><button :disabled="rules.editWindowDays >= 90" aria-label="Artır" @click="step('editWindowDays', 1, 1, 90)"><Icon name="plus" /></button></div>
            <button class="tg" role="switch" :aria-checked="rules.limited" aria-label="Geçmişi düzeltmeye süre sınırı" @click="rules.limited = !rules.limited"></button>
          </div>
        </div>
        <p class="help" style="margin-top:12px">Pencere ve geç sayılma bundan sonra planlanan oturumlara uygulanır; kendine özel kuralı olan dersler etkilenmez.</p>
      </section>

      <!-- kullanıcılar ve roller -->
      <template v-if="section === 'kullanicilar'">
        <section v-if="invite.open" class="card fs" aria-labelledby="h-invite">
          <div class="card-h"><h4 id="h-invite">Kişi davet et</h4></div>
          <div class="row2 eq">
            <div class="fld"><label for="i-mail">E-posta</label><div class="inp"><Icon name="mail" /><input id="i-mail" v-model="invite.email" type="email" placeholder="ad.soyad@dpu.edu.tr" autocomplete="off"></div></div>
            <div class="fld"><label for="i-name">Ad soyad</label><div class="inp"><input id="i-name" v-model="invite.name" placeholder="Dr. Selin Aktaş" autocomplete="off"></div></div>
          </div>
          <div class="fld"><span class="lb">Roller</span><div class="pchs"><button v-for="[k, label] in ROLES" :key="k" class="rolesel" :style="invite.roles.includes(k) ? 'background:var(--brand);color:#fff' : ''" :aria-pressed="invite.roles.includes(k)" @click="toggle(invite.roles, k)">{{ label }}</button></div></div>
          <div v-if="invite.roles.includes('dept_admin')" class="fld"><span class="lb">Bölümleri</span><div class="pchs"><button v-for="d in departments" :key="d.id" class="rolesel" :style="invite.departmentIds.includes(d.id) ? 'background:var(--brand);color:#fff' : ''" :aria-pressed="invite.departmentIds.includes(d.id)" @click="toggle(invite.departmentIds, d.id)">{{ d.code }}</button></div></div>
          <p class="help">Hesabı yoksa açılır ve e-postasına şifre belirleme bağlantısı gider. Aynı e-postanın Google hesabıyla da girebilir.</p>
          <div style="display:flex;gap:8px;justify-content:flex-end"><button class="btn ghost sm" @click="invite.open = false">Vazgeç</button><button class="btn blue sm" :disabled="!!inviteProblem || invite.busy" :title="inviteProblem ?? ''" @click="sendInvite">{{ invite.busy ? 'Gönderiliyor…' : 'Davet et' }}</button></div>
        </section>
        <section class="card" aria-labelledby="h-users">
          <div class="card-h"><h4 id="h-users">Kullanıcılar ve roller</h4><span class="chip">{{ members.length }} kişi</span></div>
          <div class="tscroll">
            <table class="ctab" style="min-width:640px">
              <thead><tr><th scope="col">Kişi</th><th scope="col">Rol</th><th scope="col">Kapsam</th><th scope="col"><span class="sr">İşlem</span></th></tr></thead>
              <tbody>
                <tr v-for="m in members" :key="m.id">
                  <td><div class="nm"><Avatar :name="m.name ?? m.email" :size="34" /><div class="nx"><b>{{ m.name ?? '—' }}</b><small>{{ m.email }}</small></div></div></td>
                  <td>
                    <div v-if="session.instAdmin" class="pchs" style="gap:4px">
                      <button v-for="[k, label] in ROLES" :key="k" class="rolesel" :style="editOf(m).roles.includes(k) ? 'background:var(--ink);color:#fff' : 'opacity:.7'" :aria-pressed="editOf(m).roles.includes(k)" @click="toggle(editOf(m).roles, k)">{{ label }}</button>
                    </div>
                    <span v-else>{{ (m.roles ?? []).map(roleLabel).join(', ') }}</span>
                  </td>
                  <td>
                    <div v-if="editOf(m).roles.includes('dept_admin') && session.instAdmin" class="pchs" style="gap:4px">
                      <button v-for="d in departments" :key="d.id" class="rolesel" :style="editOf(m).departmentIds.includes(d.id) ? 'background:var(--brand);color:#fff' : 'opacity:.7'" @click="toggle(editOf(m).departmentIds, d.id)">{{ d.code }}</button>
                    </div>
                    <span v-else class="m">{{ (m.departmentIds ?? []).map(deptName).join(', ') || '—' }}</span>
                  </td>
                  <td class="ac" style="white-space:nowrap">
                    <template v-if="session.instAdmin">
                      <button v-if="changed(m)" class="lbtn" :disabled="!!memberProblem(m)" :title="memberProblem(m) ?? ''" @click="saveMember(m)">Kaydet</button>
                      <button v-else-if="m.id !== me" class="lbtn" title="Şifre belirleme bağlantısını yeniden gönder" @click="resend(m)">Bağlantı</button>
                      <button v-if="m.id !== me" class="lbtn" style="color:var(--bad)" @click="remove(m)">Çıkar</button>
                    </template>
                  </td>
                </tr>
              </tbody>
            </table>
          </div>
          <p v-for="m in members.filter((x) => changed(x) && memberProblem(x))" :key="m.id" class="help" style="color:var(--bad)">{{ m.name ?? m.email }}: {{ memberProblem(m) }}</p>
          <div class="roles">
            <div><b>Kurum yöneticisi</b>Bölümler, sınıflar, cihazlar ve ağ bilgileri, bu kurallar ve kullanıcılar.</div>
            <div><b>Bölüm yöneticisi</b>Bölümün dersleri, öğrenci listeleri ve etkinlikleri; süresi geçmiş düzeltmeler.</div>
            <div><b>Öğretmen</b>Kendi dersleri, etkinlikleri, yoklama düzeltmeleri. Derse öğrenci ekler.</div>
            <div><b>Danışman</b>Danışmanı olduğu öğrencilerin devamı, telefonları ve hesapları. Düzeltme yapmaz.</div>
          </div>
          <p class="pmeta rnote">Bir kişinin birden çok rolü olabilir. Kurumları açan ve kurum yöneticisini atayan <b>Admin</b> rolü burda ekibindedir.</p>
        </section>
      </template>

      <!-- bölümler -->
      <section v-if="section === 'bolumler'" class="card" aria-labelledby="h-depts">
        <div class="card-h"><h4 id="h-depts">Bölümler</h4><span class="chip">{{ departments.length }} bölüm</span></div>
        <div class="tscroll">
          <table class="ctab" style="min-width:480px">
            <thead><tr><th scope="col">Kod</th><th scope="col">Ad</th><th scope="col"><span class="sr">İşlem</span></th></tr></thead>
            <tbody>
              <tr v-for="d in departments" :key="d.id">
                <td class="num"><b>{{ d.code ?? d.id }}</b></td>
                <td><div class="inp" style="min-height:40px"><input :value="deptEdits[d.id] ?? d.name" :aria-label="`${d.code} adı`" :disabled="!session.instAdmin" @input="deptEdits[d.id] = $event.target.value"></div></td>
                <td class="ac"><button v-if="deptEdits[d.id] != null && deptEdits[d.id].trim() && deptEdits[d.id] !== d.name" class="lbtn" @click="renameDept(d)">Kaydet</button></td>
              </tr>
            </tbody>
          </table>
        </div>
        <div v-if="session.instAdmin" class="row2" style="margin-top:14px;grid-template-columns:120px minmax(0,1fr) auto;align-items:end">
          <div class="fld"><label for="b-kod">Kod</label><div class="inp"><input id="b-kod" v-model="dept.code" class="num" placeholder="EE" maxlength="10"></div></div>
          <div class="fld"><label for="b-ad">Ad</label><div class="inp"><input id="b-ad" v-model="dept.name" placeholder="Elektrik-Elektronik Mühendisliği" maxlength="120"></div></div>
          <button class="padd" :disabled="!dept.code.trim() || !dept.name.trim()" @click="addDept"><Icon name="plus" />Bölüm ekle</button>
        </div>
      </section>

      <!-- dönemler ve tatiller -->
      <template v-if="section === 'donemler'">
        <section v-for="t in terms" :key="t.id" class="card fs" :aria-label="t.name">
          <div class="card-h"><h4>{{ t.name ?? t.id }}</h4><span class="chip num">{{ termWeeks(t) }} hafta</span></div>
          <div class="row2 eq">
            <div class="fld"><label :for="`t-s-${t.id}`">Başlangıç</label><div class="inp"><Icon name="cal" /><input :id="`t-s-${t.id}`" v-model="termEdits[t.id].startDate" type="date" class="num" :disabled="!session.instAdmin"></div></div>
            <div class="fld"><label :for="`t-e-${t.id}`">Bitiş</label><div class="inp"><Icon name="cal" /><input :id="`t-e-${t.id}`" v-model="termEdits[t.id].endDate" type="date" class="num" :disabled="!session.instAdmin"></div></div>
          </div>
          <button v-if="termEdits[t.id] && (termEdits[t.id].startDate !== t.startDate || termEdits[t.id].endDate !== t.endDate)" class="btn blue sm" style="align-self:flex-start" @click="saveTermDates(t)">Tarihleri kaydet</button>
          <div class="fld">
            <span class="lb">Tatiller</span>
            <div class="pchs">
              <span v-for="(h, i) in t.holidays ?? []" :key="i" class="pch" style="padding-left:12px">{{ holLabel(h) }}<button v-if="session.instAdmin" class="x" :aria-label="`${holLabel(h)} tatilini kaldır`" @click="removeHoliday(t, i)"><Icon name="x" /></button></span>
              <span v-if="!(t.holidays ?? []).length" class="m">Tatil yok.</span>
            </div>
          </div>
          <div v-if="session.instAdmin" class="row2" style="grid-template-columns:minmax(0,1fr) minmax(0,1fr) auto;align-items:end">
            <div class="fld"><label :for="`h-s-${t.id}`">Tatil günü</label><div class="inp"><input :id="`h-s-${t.id}`" v-model="hol[t.id].start" type="date" class="num" :min="t.startDate" :max="t.endDate"></div></div>
            <div class="fld"><label :for="`h-e-${t.id}`">Bitiş (aralıksa)</label><div class="inp"><input :id="`h-e-${t.id}`" v-model="hol[t.id].end" type="date" class="num" :min="holOf(t).start || t.startDate" :max="t.endDate"></div></div>
            <button class="padd" :disabled="!holOf(t).start" @click="addHoliday(t)"><Icon name="plus" />Tatil ekle</button>
          </div>
          <p class="help">Tatile denk gelen oturum düşer. Değişiklik bu dönemin derslerinin yoklaması açılmamış gelecek oturumlarına işlenir.</p>
        </section>
        <section v-if="session.instAdmin" class="card fs" aria-labelledby="h-newterm">
          <div class="card-h"><h4 id="h-newterm">Dönem ekle</h4></div>
          <div class="row3">
            <div class="fld"><label for="n-ad">Ad</label><div class="inp"><input id="n-ad" v-model="term.name" placeholder="2027 Bahar" maxlength="40"></div></div>
            <div class="fld"><label for="n-s">Başlangıç</label><div class="inp"><input id="n-s" v-model="term.startDate" type="date" class="num"></div></div>
            <div class="fld"><label for="n-e">Bitiş</label><div class="inp"><input id="n-e" v-model="term.endDate" type="date" class="num" :min="term.startDate"></div></div>
          </div>
          <button class="padd" style="align-self:flex-start" :disabled="!term.name.trim() || !term.startDate || !term.endDate || term.endDate < term.startDate" @click="addTerm"><Icon name="plus" />Dönem ekle</button>
        </section>
      </template>

      <!-- sınıflar -->
      <section v-if="section === 'siniflar'" class="card" aria-labelledby="h-rooms">
        <div class="card-h"><h4 id="h-rooms">Sınıflar</h4><span class="chip">{{ rooms.length }} sınıf</span></div>
        <div class="tscroll">
          <table class="ctab" style="min-width:520px">
            <thead><tr><th scope="col">Kod</th><th scope="col">Bina</th><th scope="col">Kapasite</th><th scope="col"><span class="sr">İşlem</span></th></tr></thead>
            <tbody>
              <tr v-for="r in rooms" :key="r.id">
                <td class="num"><b>{{ r.code ?? r.id }}</b></td>
                <td><div class="inp" style="min-height:40px"><input v-model="roomEdits[r.id].building" :aria-label="`${r.code} binası`" :disabled="!session.instAdmin" placeholder="—"></div></td>
                <td style="width:120px"><div class="inp" style="min-height:40px"><input v-model.number="roomEdits[r.id].capacity" type="number" min="1" class="num" :aria-label="`${r.code} kapasitesi`" :disabled="!session.instAdmin"></div></td>
                <td class="ac"><button v-if="roomChanged(r)" class="lbtn" @click="saveRoomEdit(r)">Kaydet</button></td>
              </tr>
            </tbody>
          </table>
        </div>
        <!-- Örnek yazılar mevcut sınıfa benzemesin: B204 / Mühendislik / 70 dolu bir satır gibi görünüp ekleme satırını gizliyordu. -->
        <h5 v-if="session.instAdmin" style="margin:18px 0 0;font-size:14px;font-weight:800">Yeni sınıf</h5>
        <div v-if="session.instAdmin" class="row2" style="margin-top:8px;grid-template-columns:120px minmax(0,1fr) 110px auto;align-items:end">
          <div class="fld"><label for="r-kod">Kod</label><div class="inp"><input id="r-kod" v-model="room.code" class="num" placeholder="ör. A101" maxlength="20"></div></div>
          <div class="fld"><label for="r-bina">Bina</label><div class="inp"><input id="r-bina" v-model="room.building" placeholder="ör. Fen-Edebiyat Fakültesi" maxlength="80"></div></div>
          <div class="fld"><label for="r-kap">Kapasite</label><div class="inp"><input id="r-kap" v-model.number="room.capacity" type="number" min="1" class="num" placeholder="ör. 40"></div></div>
          <button class="padd" :disabled="!room.code.trim()" @click="addRoom"><Icon name="plus" />Sınıf ekle</button>
        </div>
        <p class="help" style="margin-top:10px">Dersin haftalık saatleri ve oturumlar sınıfa göre planlanır. Cihaz sınıfa bağlı değildir; öğretmen derse götürür.</p>
      </section>
    </div>
  </div>
</template>
