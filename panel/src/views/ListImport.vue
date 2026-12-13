<script setup>
// Öğrenci listesi ekle (PROJE.md §3.5 K15, DESIGN.md "Liste ekle"): yapıştırılan ya da CSV ile gelen ders kayıtları önizlenir,
// onaylanınca yazılır. Satır: ders kodu (tek ders için gerekmez), numara, ad soyad, isteğe bağlı tür (alttan, erasmus).
// Kayıt silinmez: dosyadaki derslerde listede olmayan aktif öğrenci istenirse "Bıraktı" olur. Geçmiş yoklamalar değişmez;
// buildRoster gelecekteki oturumların listesini yeniden yazar. Öğrenci belgesi yoksa kimliği numaradan türetilir (n-<numara>),
// öğrenci uygulamada aynı numarayı bağlayınca aynı belgeye düşer (claimStudentNo).
import { computed, onUnmounted, ref, watch } from 'vue';
import { useRoute } from 'vue-router';
import Avatar from '../components/Avatar.vue';
import Icon from '../components/Icon.vue';
import { applyEnrollments, enrollmentsOf, studentsByNo, watchCourses, watchTerms } from '../data.js';
import { maskNo } from '../format.js';

const route = useRoute();
const courses = ref([]);
const terms = ref([]);
const offs = [watchCourses((v) => (courses.value = v), () => {}), watchTerms((v) => (terms.value = v))];
onUnmounted(() => offs.forEach((f) => f()));

// Tek ders (Dersler'den gelince) ya da dosyadaki ders kodlarına göre birden çok ders.
const single = computed(() => courses.value.find((c) => c.id === route.query.ders) ?? null);
const today = new Date().toISOString().slice(0, 10);
const termId = ref('');
watch(
  [terms, single],
  () => {
    if (single.value) termId.value = single.value.termId;
    else if (!termId.value) termId.value = (terms.value.find((t) => t.endDate >= today) ?? terms.value.at(-1))?.id ?? '';
  },
  { immediate: true },
);

// ---------- 1. kaynak ----------
const text = ref('');
const fileName = ref('');
async function onFile(e) {
  const f = e.target.files?.[0];
  if (!f) return;
  fileName.value = f.name;
  text.value = await f.text();
}

// ---------- 2. sütunlar ----------
const COLS = [
  ['code', 'Ders kodu'],
  ['no', 'Numara'],
  ['name', 'Ad soyad'],
  ['kind', 'Tür'],
  ['', 'Kullanma'],
];
const HEAD = {
  code: /^(ders( ?kodu)?|kod|course)$/i,
  no: /^(numara|no|öğrenci ?(no|numarası)|ogrenci ?no|student ?(no|id))$/i,
  name: /^(ad ?soyad|ad|isim|adı soyadı|name|öğrenci)$/i,
  kind: /^(tür|tur|tip|durum|kind)$/i,
};
const KINDS = { alttan: 'alttan', erasmus: 'erasmus', diger: 'diger', diğer: 'diger' };
const CODE = /^[A-ZÇĞİÖŞÜ]{2,6}\s?\d{2,4}[A-Z]?$/i;

function splitLine(line, sep) {
  const out = [];
  let cur = '';
  let q = false;
  for (const ch of line) {
    if (ch === '"') q = !q;
    else if (ch === sep && !q) {
      out.push(cur.trim());
      cur = '';
    } else cur += ch;
  }
  out.push(cur.trim());
  return out;
}
const table = computed(() => {
  const lines = text.value.replace(/^﻿/, '').split(/\r?\n/).filter((l) => l.trim());
  if (!lines.length) return { rows: [], head: null, width: 0 };
  const sample = lines.slice(0, 5).join('\n');
  const sep = ['\t', ';', ','].find((c) => sample.includes(c)) ?? null;
  // Ayraç yoksa "2026131700001 Ali Veli" gibi: ilk sözcük numara, kalanı ad.
  const rows = lines.map((l) => (sep ? splitLine(l, sep) : (([a, ...rest]) => [a, rest.join(' ')])(l.trim().split(/\s+/))));
  const first = rows[0];
  const isHead = first.some((c) => Object.values(HEAD).some((re) => re.test(c))) && !first.some((c) => /^\d{5,}$/.test(c));
  return { rows: isHead ? rows.slice(1) : rows, head: isHead ? first : null, width: Math.max(...rows.map((r) => r.length)) };
});
const map = ref([]);
watch(
  table,
  (t) => {
    const m = Array.from({ length: t.width }, () => '');
    const taken = new Set();
    const set = (i, k) => {
      if (m[i] === '' && !taken.has(k)) {
        m[i] = k;
        taken.add(k);
      }
    };
    if (t.head) t.head.forEach((h, i) => Object.entries(HEAD).forEach(([k, re]) => re.test(h) && set(i, k)));
    const col = (i) => t.rows.slice(0, 20).map((r) => r[i] ?? '');
    for (let i = 0; i < t.width; i++) {
      const v = col(i).filter(Boolean);
      if (!v.length) continue;
      if (v.every((x) => /^\d{5,}$/.test(x))) set(i, 'no');
      else if (v.every((x) => CODE.test(x))) set(i, 'code');
      else if (v.every((x) => KINDS[x.toLocaleLowerCase('tr-TR')] || x === '-')) set(i, 'kind');
    }
    for (let i = 0; i < t.width; i++) if (m[i] === '' && col(i).some((x) => /\p{L}/u.test(x))) set(i, 'name');
    map.value = m;
  },
  { immediate: true },
);
const colOf = (k) => map.value.indexOf(k);
const needCode = computed(() => !single.value);
const sampleOf = (i) => table.value.rows.slice(0, 2).map((r) => r[i]).filter(Boolean).join(', ');

// ---------- 3. önizleme ----------
const dropMissing = ref(true);
const termCourses = computed(() => courses.value.filter((c) => c.termId === termId.value));
const byCode = computed(() => new Map(termCourses.value.map((c) => [String(c.code).replace(/\s/g, '').toLocaleUpperCase('tr-TR'), c])));

const parsed = computed(() => {
  const iNo = colOf('no');
  const iName = colOf('name');
  const iCode = colOf('code');
  const iKind = colOf('kind');
  const good = [];
  const bad = [];
  table.value.rows.forEach((r, n) => {
    const no = (r[iNo] ?? '').replace(/\s/g, '');
    const course = single.value ?? byCode.value.get((r[iCode] ?? '').replace(/\s/g, '').toLocaleUpperCase('tr-TR'));
    const kind = KINDS[(r[iKind] ?? '').toLocaleLowerCase('tr-TR')] ?? null;
    if (!/^\d{5,20}$/.test(no)) bad.push({ line: n + 1, why: 'numara yok ya da geçersiz', raw: r.join(' · ') });
    else if (!course) bad.push({ line: n + 1, why: r[iCode] ? `${r[iCode]} bu dönemde yok ya da yetkin yok` : 'ders kodu yok', raw: r.join(' · ') });
    else good.push({ no, name: (r[iName] ?? '').trim() || null, kind, course });
  });
  return { good, bad };
});

// Derslerin mevcut kayıtları ve (yöneticiyse) numaralara karşılık gelen öğrenci belgeleri.
const current = ref(new Map()); // courseId → kayıtlar
const known = ref(new Map()); // numara → öğrenci belgesi
const loading = ref(false);
let seq = 0;
watch(
  () => [...new Set(parsed.value.good.map((g) => g.course.id))].sort().join(',') + '|' + [...new Set(parsed.value.good.map((g) => g.no))].length,
  async () => {
    const my = ++seq;
    const ids = [...new Set(parsed.value.good.map((g) => g.course.id))];
    const nos = [...new Set(parsed.value.good.map((g) => g.no))];
    loading.value = true;
    try {
      const [lists, students] = await Promise.all([Promise.all(ids.map((id) => enrollmentsOf(id).then((v) => [id, v]))), studentsByNo(nos)]);
      if (my !== seq) return;
      current.value = new Map(lists);
      known.value = students;
    } finally {
      if (my === seq) loading.value = false;
    }
  },
  { immediate: true },
);

const diff = computed(() => {
  const changes = [];
  let same = 0;
  const seen = new Set();
  for (const g of parsed.value.good) {
    const key = `${g.course.id}|${g.no}`;
    if (seen.has(key)) continue;
    seen.add(key);
    const list = current.value.get(g.course.id) ?? [];
    const e = list.find((x) => String(x.no) === g.no);
    const st = known.value.get(g.no);
    const sid = e?.id ?? st?.id ?? `n-${g.no}`;
    const name = g.name ?? e?.name ?? st?.name ?? null;
    const base = { courseId: g.course.id, code: g.course.code, sid, no: g.no, name, departmentId: e?.departmentId ?? st?.departmentId ?? null, kind: g.kind ?? e?.kind ?? null };
    if (!e) changes.push({ ...base, status: 'active', what: 'add' });
    else if (e.status !== 'active') changes.push({ ...base, status: 'active', what: 'back' });
    else if ((g.kind && g.kind !== e.kind) || (g.name && g.name !== e.name)) changes.push({ ...base, status: 'active', what: 'edit' });
    else same++;
  }
  if (dropMissing.value) {
    for (const [cid, list] of current.value) {
      const code = courses.value.find((c) => c.id === cid)?.code;
      for (const e of list) {
        if (e.status === 'active' && !seen.has(`${cid}|${e.no}`)) {
          changes.push({ courseId: cid, code, sid: e.id, no: e.no, name: e.name, departmentId: e.departmentId ?? null, kind: e.kind ?? null, status: 'dropped', what: 'drop' });
        }
      }
    }
  }
  return { changes, same };
});
const count = (w) => diff.value.changes.filter((c) => c.what === w).length;
const perCourse = computed(() => {
  const m = new Map();
  for (const c of diff.value.changes) {
    const x = m.get(c.code) ?? { add: 0, drop: 0 };
    if (c.what === 'drop') x.drop++;
    else if (c.what !== 'edit') x.add++;
    m.set(c.code, x);
  }
  return [...m].sort((a, b) => String(a[0]).localeCompare(String(b[0]), 'tr'));
});
const CHG = {
  add: ['chip ok', 'plus', 'Derse eklenir'],
  back: ['chip blue', 'sync', 'Yeniden aktif'],
  edit: ['chip', 'check', 'Bilgisi güncellenir'],
  drop: ['chip bad', 'minus', 'Listeden çıkar'],
};
const KIND_LABEL = { alttan: 'Alttan', erasmus: 'Erasmus', diger: 'Diğer' };

// ---------- 4. uygula ----------
const applying = ref(false);
const done = ref(null);
const applyError = ref('');
async function apply() {
  applying.value = true;
  applyError.value = '';
  try {
    const n = diff.value.changes.length;
    await applyEnrollments(diff.value.changes);
    done.value = n;
    text.value = '';
    fileName.value = '';
  } catch (e) {
    applyError.value = e.code === 'permission-denied' ? 'Uygulanamadı: bu derslerden birini yönetme yetkin yok.' : `Uygulanamadı (${e.code ?? e.message}).`;
  } finally {
    applying.value = false;
  }
}
const step = computed(() => (done.value != null ? 4 : !table.value.rows.length ? 1 : colOf('no') < 0 || (needCode.value && colOf('code') < 0) ? 2 : 3));
const back = computed(() => (single.value ? `/dersler/${single.value.id}` : '/dersler'));
</script>

<template>
  <RouterLink class="back" :to="back"><Icon name="back" small />Dersler</RouterLink>
  <div class="ptop">
    <div class="t">
      <h3>Öğrenci listesi ekle</h3>
      <span>{{ single ? `${single.code} · ${single.name}` : 'Ders kayıtları' }} · {{ terms.find((t) => t.id === termId)?.name ?? termId }}</span>
    </div>
    <RouterLink class="btn ghost sm" :to="back">Vazgeç</RouterLink>
    <button class="btn blue sm" :disabled="step !== 3 || !diff.changes.length || applying || loading" @click="apply">
      {{ applying ? 'Uygulanıyor…' : `${diff.changes.length} değişikliği uygula` }}
    </button>
  </div>

  <ol class="wiz">
    <li :class="step > 1 ? 'ok' : 'on'"><span class="k"><Icon v-if="step > 1" name="check" /><template v-else>1</template></span><span>Kaynak<small>{{ fileName ? `CSV · ${fileName}` : table.rows.length ? `${table.rows.length} satır` : 'Yapıştır ya da CSV' }}</small></span></li>
    <li :class="step > 2 ? 'ok' : step === 2 ? 'on' : ''"><span class="k"><Icon v-if="step > 2" name="check" /><template v-else>2</template></span><span>Sütunlar<small>{{ map.filter(Boolean).map((k) => COLS.find((c) => c[0] === k)[1]).join(', ') || 'Numara ve ad' }}</small></span></li>
    <li :class="step > 3 ? 'ok' : step === 3 ? 'on' : ''"><span class="k"><Icon v-if="step > 3" name="check" /><template v-else>3</template></span><span>Önizleme<small>{{ step >= 3 ? `${diff.changes.length} değişiklik` : 'Neyin değişeceği' }}</small></span></li>
    <li :class="step === 4 ? 'ok' : ''"><span class="k"><Icon v-if="step === 4" name="check" /><template v-else>4</template></span><span>Uygula<small>Gelecek oturumlara hemen işlenir</small></span></li>
  </ol>

  <div v-if="done != null" class="card">
    <div class="rsum"><span class="ic ok"><Icon name="check" /></span><div><b class="num">{{ done }} değişiklik uygulandı</b><span>Gelecek oturumların listesi birkaç saniye içinde güncellenir.</span></div><RouterLink :to="back">Derse dön</RouterLink></div>
    <button class="padd" style="margin-top:14px" @click="done = null"><Icon name="plus" />Başka liste ekle</button>
  </div>

  <div v-else class="formgrid">
    <div class="colstack">
      <div class="card fs">
        <div v-if="!single" class="fld">
          <label for="l-term">Dönem</label>
          <div class="inp"><Icon name="cal" /><select id="l-term" v-model="termId" style="appearance:none"><option v-for="t in terms" :key="t.id" :value="t.id">{{ t.name ?? t.id }}</option></select><Icon name="down" /></div>
          <p class="help">Ders kodları bu dönemin dersleriyle eşleşir.</p>
        </div>
        <div class="fld">
          <label for="l-text">Listeyi yapıştırın</label>
          <textarea id="l-text" v-model="text" class="ta num" rows="8" :placeholder="single ? '2026131700001\tAyşe Yılmaz\n2026131700002\tMehmet Kaya\talttan' : 'BM305\t2026131700001\tAyşe Yılmaz\nBM303\t2026131700002\tMehmet Kaya\talttan'"></textarea>
          <p class="help">Excel'den kopyalayın ya da satır satır yazın. {{ single ? 'Numara ve ad yeter; tek öğrenci için tek satır yazın.' : 'Ders kodu, numara ve ad gerekir.' }} Tür sütunu isteğe bağlı: alttan, erasmus.</p>
        </div>
        <div class="fld">
          <span class="lb">ya da CSV dosyası</span>
          <label class="padd" style="cursor:pointer"><Icon name="download" />{{ fileName || 'Dosya seç' }}<input type="file" accept=".csv,.txt,text/csv" hidden @change="onFile"></label>
        </div>
      </div>

      <div v-if="table.rows.length" class="card fs">
        <div class="fld">
          <span class="lb">Sütunlar</span>
          <div class="tscroll">
            <table class="roster">
              <thead><tr><th v-for="(k, i) in map" :key="i" scope="col">
                <select v-model="map[i]" :aria-label="`${i + 1}. sütun`" style="font:inherit;font-weight:700;border:0;background:var(--soft);border-radius:10px;padding:6px 8px">
                  <option v-for="[v, label] in COLS" :key="v" :value="v">{{ label }}</option>
                </select>
              </th></tr></thead>
              <tbody><tr v-for="(r, n) in table.rows.slice(0, 3)" :key="n"><td v-for="(k, i) in map" :key="i" class="m">{{ r[i] }}</td></tr></tbody>
            </table>
          </div>
          <p v-if="colOf('no') < 0" class="help" style="color:var(--bad)">Numara sütununu seçin.</p>
          <p v-else-if="needCode && colOf('code') < 0" class="help" style="color:var(--bad)">Ders kodu sütununu seçin ya da listeyi bir dersin sayfasından ekleyin.</p>
        </div>
      </div>

      <div v-if="step >= 3" class="card">
        <div class="sumrow">
          <div class="sum"><b class="num">{{ count('add') }}</b><span>Yeni ders kaydı</span></div>
          <div class="sum"><b class="num">{{ count('back') }}</b><span>Yeniden aktif</span></div>
          <div class="sum"><b class="num">{{ count('drop') }}</b><span>Listeden çıkan</span></div>
          <div class="sum"><b class="num">{{ diff.same }}</b><span>Değişmeyen kayıt</span></div>
        </div>
        <label class="cbrow" style="margin-top:14px">
          <input v-model="dropMissing" type="checkbox">
          <span><b>Listede olmayanları çıkar</b><span>Dosyadaki derslerde listede olmayan aktif öğrenci "Bıraktı" olur; kayıtları ve geçmiş yoklamaları saklanır.</span></span>
        </label>
        <p v-if="loading" class="empty">Mevcut listeler okunuyor…</p>
        <ul class="diff">
          <li v-for="c in diff.changes" :key="c.courseId + c.sid" :class="{ off: c.what === 'drop' }">
            <Avatar :name="c.name ?? c.no" :size="36" />
            <span class="code num" style="font-weight:800;font-size:13px">{{ c.code }}</span>
            <div class="who"><b>{{ c.name ?? 'Ad yok' }}</b><span class="num">{{ maskNo(c.no) }}<template v-if="KIND_LABEL[c.kind]"> · {{ KIND_LABEL[c.kind] }}</template></span></div>
            <span class="chg"><span :class="CHG[c.what][0]"><Icon :name="CHG[c.what][1]" />{{ CHG[c.what][2] }}</span></span>
          </li>
          <li v-if="!diff.changes.length && !loading" class="empty" style="display:block">Değişiklik yok: listeler zaten güncel.</li>
        </ul>
        <template v-if="parsed.bad.length">
          <h4 style="font-size:15px;margin:16px 0 6px">Alınmayan satırlar · {{ parsed.bad.length }}</h4>
          <ul class="diff">
            <li v-for="b in parsed.bad.slice(0, 20)" :key="b.line" style="grid-template-columns:auto minmax(0,1fr)"><span class="num" style="color:var(--muted);font-weight:700">{{ b.line }}</span><div class="who"><b>{{ b.why }}</b><span>{{ b.raw }}</span></div></li>
          </ul>
        </template>
        <p v-if="applyError" class="err" style="margin-top:12px">{{ applyError }}</p>
      </div>
    </div>

    <aside class="prev">
      <small>Etkisi</small>
      <p class="big"><b class="num">{{ step >= 3 ? diff.changes.length : 0 }}</b><span>değişiklik</span></p>
      <ul v-if="perCourse.length" class="dates">
        <li v-for="[code, x] in perCourse" :key="code">{{ code }}<span class="num">{{ [x.add ? `+${x.add}` : '', x.drop ? `−${x.drop}` : ''].filter(Boolean).join(', ') || 'bilgi' }} öğrenci</span></li>
      </ul>
      <div class="ssid"><Icon name="device" /><span>Liste cihazlara inmez. Öğrencinin listede olup olmadığına yoklama anında backend bakar.</span></div>
      <div class="ssid"><Icon name="shield" /><span>Geçmiş yoklamalar değişmez. Listeden çıkanın kayıtları saklanır.</span></div>
      <div class="ssid"><Icon name="sync" /><span>OBS aktarımı sonraki aşamada. O zamana dek listeler buradan girilir.</span></div>
    </aside>
  </div>
</template>
