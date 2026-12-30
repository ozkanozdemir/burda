<script setup>
// Sınıflar: kod kimliğin kendisidir ve sonradan değişmez (oturumlar ona bağlıdır); bina ve kapasite değişir.
import { computed, reactive, ref } from 'vue';
import Field from '../../components/Field.vue';
import Icon from '../../components/Icon.vue';
import PageHead from '../../components/PageHead.vue';
import SearchBox from '../../components/SearchBox.vue';
import Skel from '../../components/Skel.vue';
import StateCard from '../../components/StateCard.vue';
import { createRecord, saveRoom, watchRooms } from '../../data.js';
import { errorText, matches } from '../../format.js';
import { toast, toSearch } from '../../ui.js';
import FormModal from './FormModal.vue';
import { useList } from './ortak.js';

/** "Amfi 1" → AMFI1 */
const idOf = (code) => String(code).toLocaleUpperCase('tr-TR').replace(/[ÇĞİÖŞÜ]/g, (c) => ({ Ç: 'C', Ğ: 'G', İ: 'I', Ö: 'O', Ş: 'S', Ü: 'U' })[c]).replace(/[^A-Z0-9]+/g, '');
const rooms = useList(watchRooms);
const q = ref('');
const groups = computed(() => {
  const by = new Map();
  for (const r of rooms.list) {
    const code = r.code ?? r.id;
    if (!matches(q.value, [code, idOf(code), r.building])) continue; // idOf: "amfi1" yazan da "Amfi 1"i bulsun
    const k = r.building || '';
    by.set(k, [...(by.get(k) ?? []), r]);
  }
  const num = new Intl.Collator('tr', { numeric: true });
  return [...by].sort(([a], [b]) => !a - !b || num.compare(a, b)).map(([name, list]) => ({ name, list: list.sort((a, b) => num.compare(a.code ?? a.id, b.code ?? b.id)) }));
});
const buildings = computed(() => [...new Set(rooms.list.map((r) => r.building).filter(Boolean))]);

const win = reactive({ open: false, r: null, code: '', building: '', capacity: '', tried: false });
const open = (r) => Object.assign(win, { open: true, r, code: r?.code ?? '', building: r?.building ?? '', capacity: r?.capacity ?? '', tried: false });
const cap = computed(() => String(win.capacity ?? '').trim());
const dirty = computed(() => (!win.r && !!win.code.trim()) || win.building.trim() !== (win.r?.building ?? '') || cap.value !== String(win.r?.capacity ?? ''));
const errors = computed(() => {
  const e = {};
  const id = idOf(win.code);
  const same = win.r || !id ? null : rooms.list.find((r) => r.id === id || idOf(r.code ?? r.id) === id);
  if (same) e.code = `${same.code ?? same.id} zaten var${same.building ? ` (${same.building})` : ''}.`;
  else if (win.tried && !win.r && !id) e.code = 'Sınıfın kapısında yazan kodu yaz.';
  if ((win.tried || cap.value.length > 3) && cap.value && !(/^\d+$/.test(cap.value) && +cap.value >= 1 && +cap.value <= 2000)) e.capacity = '1 ile 2000 arasında bir sayı yaz.';
  return e;
});
const check = () => (win.tried = true) && !Object.keys(errors.value).length;
async function submit() {
  const data = { building: win.building.trim() || null, capacity: cap.value ? Number(cap.value) : null };
  const said = win.r ? `${win.r.code ?? win.r.id} kaydedildi` : `${win.code.trim()} eklendi`; // cevap gelince başka pencere açık olabilir
  if (win.r) await saveRoom(win.r.id, data);
  else await createRecord('rooms', idOf(win.code), { code: win.code.trim(), ...data });
  toast(said);
}
</script>

<template>
  <div>
    <PageHead title="Sınıflar" tab="Ayarlar · Sınıflar" :sub="rooms.loading || !rooms.list.length ? '' : `${rooms.list.length} sınıf`">
      <button v-if="!rooms.loading && !rooms.error" type="button" class="btn blue sm" @click="open(null)"><Icon name="plus" small />Sınıf ekle</button>
    </PageHead>
    <StateCard v-if="rooms.error" title="Sınıflar yüklenemedi" :text="errorText(rooms.error, 'Sınıflar okunamadı')" error :retry="rooms.retry" />
    <Skel v-else-if="rooms.loading" title :rows="3" />
    <StateCard v-else-if="!rooms.list.length" icon="door" title="Henüz sınıf yok" text="Dersin haftalık saatleri ve oturumlar sınıfa göre planlanır. İlk sınıfı ekleyerek başla." />
    <template v-else>
      <SearchBox v-model="q" placeholder="Sınıf ya da bina" />
      <section v-for="g in groups" :key="g.name" class="card">
        <div class="card-h"><h2>{{ g.name || 'Binası yazılmamış' }}</h2></div>
        <ul class="tiles">
          <li v-for="r in g.list" :key="r.id">
            <button type="button" class="tile" @click="open(r)">
              <b :class="{ long: (r.code ?? r.id).length > 10 }">{{ r.code ?? r.id }}</b>
              <small class="num">{{ r.capacity ? `${r.capacity} kişi` : 'Kapasite yok' }}</small>
              <Icon name="pen" small />
            </button>
          </li>
        </ul>
      </section>
      <StateCard v-if="!groups.length" icon="search" title="Sınıf bulunamadı" :text="`“${q.trim()}” ile eşleşen sınıf ya da bina yok.`">
        <button type="button" class="btn ghost sm" @click="((q = ''), toSearch($event))">Bütün sınıfları göster</button>
      </StateCard>
      <p class="note"><Icon name="info" /><span>Dersin haftalık saatleri ve oturumlar sınıfa göre planlanır. Cihaz sınıfa bağlı değildir, öğretmen derse götürür.</span></p>
    </template>

    <FormModal v-if="win.open" :title="win.r ? `${win.r.code ?? win.r.id}` : 'Sınıf ekle'" :check="check" :submit="submit" :dirty="dirty" :save="win.r ? 'Kaydet' : 'Ekle'" :reasons="{ exists: 'Bu sınıf az önce eklendi. Başka bir kod yaz.' }" @close="win.open = false">
      <template #default="{ busy }">
        <Field v-if="!win.r" v-slot="f" label="Kod" :error="errors.code" help="Kapıda yazdığı gibi. Sonradan değişmez.">
          <div :class="['inp', { bad: errors.code }]"><Icon name="door" /><input :id="f.id" v-bind="f.aria" v-model="win.code" autofocus placeholder="Örneğin C105" maxlength="20" autocomplete="off" :disabled="busy" /></div>
        </Field>
        <Field v-slot="f" label="Bina">
          <div class="inp"><input :id="f.id" v-model="win.building" list="ay-binalar" placeholder="Örneğin Fen-Edebiyat Fakültesi" maxlength="80" autocomplete="off" :disabled="busy" /></div>
          <datalist id="ay-binalar"><option v-for="b in buildings" :key="b" :value="b" /></datalist>
        </Field>
        <Field v-slot="f" label="Kapasite" :error="errors.capacity" help="Ders bu sayıyı aşınca panel uyarır. Bilmiyorsan boş bırak.">
          <div :class="['inp', { bad: errors.capacity }]"><Icon name="users" /><input :id="f.id" v-bind="f.aria" v-model="win.capacity" inputmode="numeric" placeholder="Örneğin 40" maxlength="6" autocomplete="off" :disabled="busy" /></div>
        </Field>
      </template>
    </FormModal>
  </div>
</template>

<style scoped>
.tiles{display:grid;grid-template-columns:repeat(auto-fill,minmax(158px,1fr));gap:10px}
.tile{position:relative;display:flex;flex-direction:column;width:100%;height:100%;padding:16px 34px 15px 18px;border-radius:20px;background:var(--soft);transition:background .15s,box-shadow .15s}
.tile:hover{background:var(--brand-s)}
.tile b,.tile small{display:block}
.tile b{font-size:19px;font-weight:800;letter-spacing:-.02em;line-height:1.2;overflow-wrap:anywhere}
.tile b.long{font-size:15px;letter-spacing:-.01em}
.tile small{margin-top:2px;font-size:13px;font-weight:600;color:var(--muted)}
.tile .i{position:absolute;top:18px;right:16px;color:var(--muted)}
</style>
