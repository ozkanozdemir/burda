<script setup>
// Kullanıcılar ve roller. Kişi eklemeyi inviteMember yapar (hesabı yoksa açar); rol değişince claim'leri setClaimsMember
// yazar ve kaldırılan yetki en geç bir saat içinde kapanır. Öğrenci hesabı burada yoktur, uygulamadan açılır.
import { computed, reactive, ref } from 'vue';
import Avatar from '../../components/Avatar.vue';
import Field from '../../components/Field.vue';
import Icon from '../../components/Icon.vue';
import PageHead from '../../components/PageHead.vue';
import SearchBox from '../../components/SearchBox.vue';
import Skel from '../../components/Skel.vue';
import StateCard from '../../components/StateCard.vue';
import { inviteMember, removeMember, resendInvite, updateMember, watchCourses, watchDepartments, watchMembers } from '../../data.js';
import { dayMonth, errorText, matches } from '../../format.js';
import { session } from '../../session.js';
import { ask, toast, toSearch } from '../../ui.js';
import FormModal from './FormModal.vue';
import { courseList, needOnline, useList } from './ortak.js';

const ROLES = [
  { k: 'inst_admin', label: 'Kurum yöneticisi', icon: 'shield', text: 'Bütün dersleri, kullanıcıları, sınıfları, cihazları ve bu ayarları yönetir.' },
  { k: 'dept_admin', label: 'Bölüm yöneticisi', icon: 'school', text: 'Bölümünün derslerini ve öğrenci listelerini yönetir, süresi geçmiş yoklamayı düzeltir.' },
  { k: 'instructor', label: 'Öğretmen', icon: 'book', text: 'Kendi derslerini ve yoklamalarını yönetir, derse öğrenci ekler, dersi cihaza yükler.' },
  { k: 'advisor', label: 'Danışman', icon: 'users', text: 'Danışmanı olduğu öğrencileri görecek. Bu ekran henüz panelde yok.' },
];
const REASONS = {
  'format:email': 'Bu e-posta adresi geçersiz görünüyor.',
  member: 'Bu kişi zaten kurumda. Rollerini listeden kişiyi açıp değiştir; giriş yapamıyorsa oradan şifre bağlantısını yeniden gönder.',
  'other-inst': 'Bu e-postanın hesabı başka bir kurumda. Bir hesap tek kurumda olur, başka bir e-posta kullan.',
  device: 'Bu adres bir cihazın hesabı; kişi olarak eklenemez.',
  dept: 'Seçtiğin bölüm artık yok. Bölümü yeniden seç.',
  depts: 'Bölüm yöneticisine en az bir bölüm seç.',
  role: 'Kişi eklemek için kurum yöneticisi olmalısın.',
};
const members = useList(watchMembers);
const departments = useList(watchDepartments);
const courses = useList(watchCourses);
const me = session.user.uid;
const nameOf = (m) => m.name || m.email || 'Adı yok';
const has = (m, r) => (m.roles ?? []).includes(r);
const deptCodes = (m) => (m.departmentIds ?? []).map((id) => departments.list.find((d) => d.id === id)?.code).filter(Boolean).join(', ');
/** Türkçe kurala göre küçültülmez: "Irem@" ile "irem@" aynı adrestir (inviteMember da böyle bakar). */
const mailKey = (s) => String(s ?? '').trim().replace(/İ/g, 'i').toLowerCase();

const q = ref('');
const role = ref('');
const found = computed(() => members.list.filter((m) => matches(q.value, [m.name, m.email])));
const shown = computed(() => found.value.filter((m) => !role.value || has(m, role.value)));
const count = (r) => found.value.filter((m) => has(m, r)).length;

// ---------- pencere: yeni kişi (m null) ya da kişinin kendisi ----------
const win = reactive({ open: false, m: null, email: '', name: '', roles: [], departmentIds: [], tried: false });
const copy = (m) => ({ email: m?.email ?? '', name: m?.name ?? '', roles: [...(m?.roles ?? ['instructor'])], departmentIds: [...(m?.departmentIds ?? [])] });
const openWin = (m) => Object.assign(win, { open: true, m, tried: false }, copy(m));
const key = (x) => JSON.stringify([x.email.trim(), x.name.trim(), [...x.roles].sort(), [...x.departmentIds].sort()]);
const dirty = computed(() => key(win) !== key(copy(win.m)));
const flip = (list, v) => (list.includes(v) ? list.splice(list.indexOf(v), 1) : list.push(v));

const admins = computed(() => members.list.filter((m) => has(m, 'inst_admin')));
/** Yöneticilik neden kaldırılamıyor. Kurum yöneticisiz kalırsa bu sayfayı açacak kimse olmaz. */
const locked = computed(() => {
  if (!win.m || !has(win.m, 'inst_admin')) return '';
  if (admins.value.length < 2) return 'Kurumun tek yöneticisi. Önce başka birini kurum yöneticisi yap.';
  return win.m.id === me ? 'Kendi yöneticiliğini kaldıramazsın; bunu başka bir kurum yöneticisi yapabilir.' : '';
});
const taught = computed(() => (win.m ? courses.list.filter((c) => c.instructorUids?.includes(win.m.id)) : []));
/** Kişi giderse öğretmeni kalmayacak dersler. */
const alone = computed(() => taught.value.filter((c) => c.instructorUids.length === 1));
/** Öğretmenliği biten kişiyi sunucu derslerinden çıkarır (functions/src/members.ts leaveCourses). */
const leaves = computed(() => `${courseList(taught.value)} ${taught.value.length > 1 ? 'derslerinden' : 'dersinden'} çıkar, geçmiş yoklamalar aynı kalır.${alone.value.length ? ` ${courseList(alone.value)} öğretmensiz kalır; yeni öğretmeni dersin sayfasından seç.` : ''}`);
const existing = computed(() => (win.m ? null : members.list.find((m) => mailKey(m.email) === mailKey(win.email))));
const errors = computed(() => {
  if (!win.tried && !existing.value) return {};
  const e = {};
  if (existing.value) e.email = `${nameOf(existing.value)} zaten bu kurumda.`;
  if (!win.tried) return e;
  if (!win.m && !existing.value && !/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(win.email.trim())) e.email = win.email.trim() ? 'E-postayı ad@okul.edu.tr gibi yaz.' : 'E-postayı yaz.';
  if (!win.name.trim()) e.name = 'Ad ve soyadı yaz.';
  if (!win.roles.length) e.roles = win.m ? 'En az bir rol seç ya da kişiyi kurumdan çıkar.' : 'En az bir rol seç.';
  if (win.roles.includes('dept_admin') && !win.departmentIds.length) e.depts = departments.list.length ? 'Bölüm yöneticisine en az bir bölüm seç.' : 'Önce Bölümler sayfasından bölüm ekle.';
  return e;
});

async function check() {
  win.tried = true;
  if (Object.keys(errors.value).length) return false;
  if (!win.m || !has(win.m, 'instructor') || win.roles.includes('instructor') || !taught.value.length) return true;
  const text = `${leaves.value} Rolü geri verirsen derslerine yeniden eklemen gerekir.`;
  return ask({ title: 'Öğretmen rolü kaldırılsın mı?', text, yes: 'Kaldır', danger: true });
}
async function submit() {
  const { m } = win;
  const data = { name: win.name.trim(), roles: [...win.roles], departmentIds: [...win.departmentIds] };
  if (!m) {
    const email = mailKey(win.email);
    const r = await inviteMember({ ...data, email });
    if (r.created && !r.mailed) toast(`${data.name} eklendi ama e-posta gitmedi. Kişiyi açıp bağlantıyı yeniden gönder.`, { tone: 'bad' });
    else toast(r.created ? `${data.name} eklendi. Şifre belirleme bağlantısı e-postasına gitti.` : `${data.name} eklendi. Hesabı vardı, aynı hesapla girer.`);
    return;
  }
  if (!dirty.value) return;
  // Yalnız değişen alan: pencere açıkken başka yöneticinin yazdığı ezilmez.
  const was = copy(m);
  await updateMember(m.id, Object.fromEntries(Object.entries(data).filter(([k, v]) => String(v) !== String(was[k]))));
  if (m.id === me) session.member = { ...session.member, ...data };
  toast(m.id === me && String([...was.roles].sort()) !== String([...data.roles].sort()) ? 'Kaydedildi. Rol değişikliğin için çıkıp yeniden gir.' : `${data.name} kaydedildi`);
}

// ---------- kişinin işlemleri ----------
const acting = ref(''); // 'mail' | 'out'
const actError = ref('');
const sent = ref(false);
async function act(kind, run) {
  const { m } = win;
  const here = () => win.open && win.m === m; // cevap gelene kadar pencere kapanmış ya da başka kişi açılmış olabilir
  acting.value = kind;
  actError.value = '';
  try {
    needOnline();
    await run();
  } catch (e) {
    const text = e.code === 'auth/too-many-requests' ? 'Çok sık denendi. Birkaç dakika sonra yeniden gönder.' : errorText(e, kind === 'mail' ? 'Bağlantı gönderilemedi' : 'Çıkarılamadı');
    if (here()) actError.value = text;
    else toast(`${nameOf(m)}: ${text}`, { tone: 'bad' });
  } finally {
    if (here()) acting.value = '';
  }
}
const mail = () => act('mail', async () => {
  const { m } = win;
  await resendInvite(m.email);
  if (win.m === m) sent.value = true;
});
async function out() {
  const { m } = win;
  const text = `Panele ve uygulamadaki öğretmen ekranlarına erişimi en geç bir saat içinde kapanır. ${taught.value.length ? leaves.value : 'Geçmiş yoklamalar ve düzeltmeleri silinmez.'}`;
  if (!(await ask({ title: `${nameOf(m)} kurumdan çıkarılsın mı?`, text, yes: 'Çıkar', danger: true }))) return;
  await act('out', async () => {
    await removeMember(m.id);
    if (win.m === m) win.open = false;
    toast(`${nameOf(m)} kurumdan çıkarıldı`);
  });
}
function show(m) {
  sent.value = false;
  acting.value = '';
  actError.value = '';
  openWin(m);
}
</script>

<template>
  <div>
    <PageHead title="Kullanıcılar" tab="Ayarlar · Kullanıcılar" :sub="members.loading || members.error ? '' : `${members.list.length} kişi`">
      <button v-if="!members.loading && !members.error" type="button" class="btn blue sm" @click="show(null)"><Icon name="plus" small />Kişi davet et</button>
    </PageHead>
    <StateCard v-if="members.error" title="Kullanıcılar yüklenemedi" :text="errorText(members.error, 'Kişi listesi okunamadı')" error :retry="members.retry" />
    <Skel v-else-if="members.loading" :rows="6" />
    <template v-else>
      <section class="card" aria-label="Kişiler">
        <SearchBox v-model="q" placeholder="Ad ya da e-posta" />
        <div class="fils" role="group" aria-label="Role göre süz">
          <button type="button" class="fil" :aria-pressed="!role" @click="role = ''">Tümü<small class="num">{{ found.length }}</small></button>
          <button v-for="r in ROLES" :key="r.k" type="button" class="fil" :aria-pressed="role === r.k" @click="role = r.k">{{ r.label }}<small class="num">{{ count(r.k) }}</small></button>
        </div>
        <ul v-if="shown.length" class="rows tap">
          <li v-for="m in shown" :key="m.id">
            <button type="button" class="row" @click="show(m)">
              <Avatar :name="nameOf(m)" :size="44" />
              <span class="who">
                <b class="cut">{{ nameOf(m) }}<span v-if="m.id === me" class="tag">Sen</span></b>
                <small class="cut">{{ [m.name ? m.email : '', deptCodes(m)].filter(Boolean).join(' · ') }}</small>
              </span>
              <span class="chips"><span v-for="r in ROLES.filter((x) => has(m, x.k))" :key="r.k" :class="['chip', { blue: r.k === 'inst_admin' }]">{{ r.label }}</span><span v-if="!m.roles?.length" class="chip">Rolü yok</span></span>
              <Icon name="chev" small />
            </button>
          </li>
        </ul>
        <StateCard v-else bare icon="search" title="Kimse bulunamadı" :text="q ? 'Adın ya da e-postanın bir parçasını dene.' : 'Bu rolde kimse yok.'">
          <button type="button" class="btn ghost sm" @click="((q = ''), (role = ''), toSearch($event))">Herkesi göster</button>
        </StateCard>
      </section>

      <section class="about" aria-labelledby="u-roller">
        <h2 id="u-roller" class="h">Roller ne yapar?</h2>
        <ul>
          <li v-for="r in ROLES" :key="r.k"><Icon :name="r.icon" /><b>{{ r.label }}</b><p>{{ r.text }}</p></li>
        </ul>
        <p class="note"><Icon name="info" /><span>Bir kişinin birden çok rolü olabilir. Öğrenci hesabı buradan açılmaz: öğrenci burda uygulamasına girer ve numarasını kendisi bağlar. Yeni kurumu ve ilk yöneticisini burda ekibi açar.</span></p>
      </section>
    </template>

    <FormModal v-if="win.open" :key="win.m?.id ?? 'yeni'" wide :title="win.m ? nameOf(win.m) : 'Kişi davet et'" :check="check" :submit="submit" :dirty="dirty" :reasons="REASONS" :save="win.m ? 'Kaydet' : 'Davet et'" :saving="win.m ? 'Kaydediliyor' : 'Davet ediliyor'" @close="win.open = false">
      <template v-if="win.m" #before><Avatar :name="nameOf(win.m)" :size="44" /></template>
      <template #default="{ busy }">
        <p v-if="win.m" class="mail">{{ win.m.email }}<template v-if="win.m.invitedAt"> · {{ dayMonth(win.m.invitedAt) }} günü eklendi</template><template v-if="taught.length"><br />Dersleri {{ courseList(taught, 6) }}</template></p>
        <div :class="{ two: !win.m }">
          <Field v-if="!win.m" v-slot="f" label="E-posta" :error="errors.email">
            <div :class="['inp', { bad: errors.email }]"><Icon name="mail" /><input :id="f.id" v-bind="f.aria" v-model="win.email" type="email" autofocus placeholder="ad.soyad@okul.edu.tr" autocomplete="off" :disabled="busy" /></div>
          </Field>
          <Field v-slot="f" label="Ad soyad" :error="errors.name">
            <div :class="['inp', { bad: errors.name }]"><Icon name="user" /><input :id="f.id" v-bind="f.aria" v-model="win.name" placeholder="Dr. Deniz Yılmaz" maxlength="120" autocomplete="off" :disabled="busy" /></div>
          </Field>
        </div>
        <div v-if="existing" class="box blue"><Icon name="user" /><div class="grow">Rollerini değiştirmek için kişiyi aç<p>Davet yalnız yeni kişiler içindir; var olan kişinin rolleri buradan değişir.</p></div><button type="button" class="btn ghost xs" @click="show(existing)">Kişiyi aç</button></div>

        <fieldset :data-bad="errors.roles ? '' : undefined">
          <legend class="lb">Roller</legend>
          <label v-for="r in ROLES" :key="r.k" class="opt">
            <input type="checkbox" class="cb" :checked="win.roles.includes(r.k)" :disabled="busy || (r.k === 'inst_admin' && !!locked)" @change="flip(win.roles, r.k)" />
            <span><b>{{ r.label }}</b><small>{{ r.k === 'inst_admin' && locked ? locked : r.text }}</small></span>
          </label>
          <p v-if="errors.roles" class="ferr" role="alert"><Icon name="alert" />{{ errors.roles }}</p>
        </fieldset>

        <fieldset v-if="departments.list.length || win.roles.includes('dept_admin')" :data-bad="errors.depts ? '' : undefined">
          <legend class="lb">{{ win.roles.includes('dept_admin') ? 'Yönettiği bölümler' : 'Bölümü (isteğe bağlı)' }}</legend>
          <div class="picks">
            <button v-for="d in departments.list" :key="d.id" type="button" class="pick" :aria-pressed="win.departmentIds.includes(d.id)" :title="d.name" :disabled="busy" @click="flip(win.departmentIds, d.id)">{{ d.name ?? d.code }}</button>
          </div>
          <p v-if="errors.depts" class="ferr" role="alert"><Icon name="alert" />{{ errors.depts }}</p>
          <p v-else-if="!win.roles.includes('dept_admin')" class="help">Listede görünür, yetki vermez.</p>
        </fieldset>

        <p v-if="!win.m" class="note"><Icon name="mail" /><span>Hesabı yoksa açılır ve e-postasına şifre belirleme bağlantısı gider. Hesabı var ama e-postası doğrulanmamışsa eski şifresi geçersiz olur, ona da bağlantı gider. Aynı adresin Google hesabıyla da girebilir.</span></p>
        <template v-else>
          <ul class="rows acts2">
            <li>
              <div class="grow"><b>Şifre bağlantısı</b><small role="status">{{ sent ? `${win.m.email} adresine gitti. Gelmezse gereksiz klasörüne baksın.` : 'Daveti kaçırdıysa ya da şifresini unuttuysa yeniden gönder.' }}</small></div>
              <button type="button" class="btn soft sm" :aria-busy="acting === 'mail'" :disabled="busy || sent" @click="mail">{{ sent ? 'Gönderildi' : acting === 'mail' ? 'Gönderiliyor' : 'Yeniden gönder' }}</button>
            </li>
            <li>
              <div class="grow"><b>Kurumdan çıkar</b><small>{{ win.m.id === me ? 'Kendini çıkaramazsın; bunu başka bir kurum yöneticisi yapabilir.' : locked || 'Erişimi kapanır, geçmiş kayıtları kalır.' }}</small></div>
              <button type="button" class="btn redsoft sm" :aria-busy="acting === 'out'" :disabled="busy || !!locked || win.m.id === me" @click="out">{{ acting === 'out' ? 'Çıkarılıyor' : 'Çıkar' }}</button>
            </li>
          </ul>
          <div v-if="actError" class="box bad" role="alert"><Icon name="alert" />{{ actError }}</div>
          <p v-if="dirty" class="help">Yeni rol, kişi panele yeniden girince görünür. Kaldırılan rol en geç bir saat içinde kapanır.</p>
        </template>
      </template>
    </FormModal>
  </div>
</template>

<style scoped>
.card .fils{flex-wrap:wrap;margin:12px 0 10px}
.who{flex:1 1 200px;min-width:0}
.who .tag{margin-left:8px}
.chips{display:flex;flex-wrap:wrap;justify-content:flex-end;gap:6px}
.about{margin-top:6px}
.about ul{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:12px;margin:12px 0 14px}
.about li{padding:18px;border-radius:22px;background:#fff;box-shadow:var(--shadow)}
.about li .i{color:var(--brand)}
.about li b{display:block;margin:10px 0 4px;font-weight:800}
.about li p{font-size:13.5px;font-weight:500;line-height:1.45;color:var(--muted)}
.mail{margin-top:-6px;font-weight:600;color:var(--muted);overflow-wrap:anywhere}
fieldset{min-width:0;margin:0;padding:0;border:0}
legend{padding:0}
fieldset .opt{padding:7px 0}
.acts2{border-top:1px solid var(--line)}
@media (max-width:1300px){
  .about ul{grid-template-columns:repeat(2,minmax(0,1fr))}
}
@media (max-width:760px){
  .card .fils{flex-wrap:nowrap}
  .card .tap .row{flex-wrap:wrap;row-gap:6px}
  .row .who{flex-basis:calc(100% - 100px)}
  .row .chips{order:3;flex-basis:100%;justify-content:flex-start;padding-left:58px}
  .about ul{grid-template-columns:minmax(0,1fr)}
  .about li{display:grid;grid-template-columns:auto 1fr;gap:2px 12px;padding:16px}
  .about li b{margin:0}
  .about li p{grid-column:2}
}
</style>
