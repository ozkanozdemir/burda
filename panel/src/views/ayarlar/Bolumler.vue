<script setup>
// Bölümler: kod kimliğin kendisidir ve sonradan değişmez (dersler ve öğrenciler ona bağlıdır), ad değişir.
import { computed, reactive } from 'vue';
import Field from '../../components/Field.vue';
import Icon from '../../components/Icon.vue';
import PageHead from '../../components/PageHead.vue';
import Skel from '../../components/Skel.vue';
import StateCard from '../../components/StateCard.vue';
import { createRecord, saveDepartment, slug, watchCourses, watchDepartments, watchMembers } from '../../data.js';
import { errorText } from '../../format.js';
import { toast } from '../../ui.js';
import FormModal from './FormModal.vue';
import { useList } from './ortak.js';

const depts = useList(watchDepartments);
const courses = useList(watchCourses);
const members = useList(watchMembers);
const meta = (d) => {
  if (courses.loading || courses.error) return '';
  const n = courses.list.filter((c) => c.departmentId === d.id).length;
  const heads = members.list.filter((m) => m.roles?.includes('dept_admin') && m.departmentIds?.includes(d.id)).map((m) => m.name ?? m.email);
  return [n ? `${n} ders` : 'Henüz dersi yok', heads.length ? `Yöneticisi ${heads.join(', ')}` : ''].filter(Boolean).join(' · ');
};

const win = reactive({ open: false, d: null, code: '', name: '', tried: false });
const open = (d) => Object.assign(win, { open: true, d, code: d?.code ?? '', name: d?.name ?? '', tried: false });
const dirty = computed(() => win.name.trim() !== (win.d?.name ?? '') || (!win.d && !!win.code.trim()));
const up = (s) => s.trim().toLocaleUpperCase('tr-TR');
const errors = computed(() => {
  const e = {};
  const same = win.d ? null : depts.list.find((d) => d.id === slug(win.code) || slug(d.code ?? '') === slug(win.code));
  if (same && slug(win.code)) e.code = `${same.code ?? same.id} kodu ${same.name} bölümünün.`;
  else if (win.tried && !win.d && !slug(win.code)) e.code = 'Bölümün kısa kodunu yaz.';
  if (win.tried && !win.name.trim()) e.name = 'Bölümün adını yaz.';
  return e;
});
const check = () => (win.tried = true) && !Object.keys(errors.value).length;
async function submit() {
  const name = win.name.trim();
  const said = win.d ? 'Bölüm kaydedildi' : `${name} eklendi`; // cevap gelince başka pencere açık olabilir
  if (win.d) await saveDepartment(win.d.id, { name });
  else await createRecord('departments', slug(win.code), { code: up(win.code), name });
  toast(said);
}
</script>

<template>
  <div>
    <PageHead title="Bölümler" tab="Ayarlar · Bölümler" :sub="depts.loading || !depts.list.length ? '' : `${depts.list.length} bölüm`">
      <button v-if="!depts.loading && !depts.error" type="button" class="btn blue sm" @click="open(null)"><Icon name="plus" small />Bölüm ekle</button>
    </PageHead>
    <StateCard v-if="depts.error" title="Bölümler yüklenemedi" :text="errorText(depts.error, 'Bölümler okunamadı')" error :retry="depts.retry" />
    <Skel v-else-if="depts.loading" :rows="3" />
    <StateCard v-else-if="!depts.list.length" icon="school" title="Henüz bölüm yok" text="Dersler ve bölüm yöneticileri bir bölüme bağlanır. İlk bölümü ekleyerek başla." />
    <section v-else class="card" aria-label="Bölümler">
      <ul class="rows tap">
        <li v-for="d in depts.list" :key="d.id">
          <button type="button" class="row" @click="open(d)">
            <span class="code">{{ d.code ?? d.id }}</span>
            <span class="grow"><b>{{ d.name ?? 'Adı yok' }}</b><small>{{ meta(d) }}</small></span>
            <Icon name="chev" small />
          </button>
        </li>
      </ul>
    </section>

    <FormModal v-if="win.open" :title="win.d ? `${win.d.code ?? ''} bölümü` : 'Bölüm ekle'" :check="check" :submit="submit" :dirty="dirty" :save="win.d ? 'Kaydet' : 'Ekle'" :reasons="{ exists: 'Bu kod az önce başka bir bölüme verildi. Başka bir kod yaz.' }" @close="win.open = false">
      <template #default="{ busy }">
        <Field v-if="!win.d" v-slot="f" label="Kod" :error="errors.code" help="Ders kodlarındaki kısaltma. Sonradan değişmez.">
          <div :class="['inp', { bad: errors.code }]"><input :id="f.id" v-bind="f.aria" v-model="win.code" autofocus placeholder="Örneğin EE" maxlength="10" autocomplete="off" :disabled="busy" /></div>
        </Field>
        <Field v-slot="f" label="Ad" :error="errors.name">
          <div :class="['inp', { bad: errors.name }]"><input :id="f.id" v-bind="f.aria" v-model="win.name" :autofocus="!!win.d" placeholder="Örneğin Makine Mühendisliği" maxlength="120" autocomplete="off" :disabled="busy" /></div>
        </Field>
      </template>
    </FormModal>
  </div>
</template>
