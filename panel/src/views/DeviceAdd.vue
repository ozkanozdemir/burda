<script setup>
// Cihaz ekle ve Anahtarı yenile (PROJE.md §3.5, K7, K14): kart USB ile bağlanır (Web Serial; Chrome ya da Edge), numarası
// verilir; ağ adı numaradan gelir (7 → burda-007), etikete de bu yazılır. Kart anahtarını kendisi üretir (`key new`), panel
// anahtarı provisionDevice'a aktarır ve saklamaz. Dönen ağ adı ve şifre (`ap`) ile saat (`time`) karta yazılır.
import { computed, nextTick, onBeforeUnmount, onMounted, ref, watch } from 'vue';
import { onBeforeRouteLeave, useRoute, useRouter } from 'vue-router';
import Field from '../components/Field.vue';
import Icon from '../components/Icon.vue';
import PageHead from '../components/PageHead.vue';
import StateCard from '../components/StateCard.vue';
import { provisionDevice, watchDevices, watchEvent } from '../data.js';
import { dayMonth, deviceError, errorText, lessonCode, ms, time } from '../format.js';
import { phase } from '../attendance.js';
import { DeviceLink, parseKey, serialSupported } from '../serial.js';
import { ask, now, offlineSince, toast } from '../ui.js';

const route = useRoute();
const router = useRouter();
const supported = serialSupported();
const fail = (reason) => Object.assign(new Error(reason), { reason });

const devices = ref(null);
const loadError = ref('');
let offDevices;
const load = () => {
  offDevices?.();
  loadError.value = '';
  offDevices = watchDevices((v) => ((devices.value = v), (loadError.value = '')), (e) => (loadError.value = errorText(e, 'Kayıtlı cihazlar okunamadı')));
};
load();

let link = null;
let lastId = null; // numara, kart değişmedikçe korunur (kablo çıkıp takılınca)
let label = null; // kart bağlandığında üstündeki etiket; yarım kalan denemeden sonra kayıtta yeni ad durur
const info = ref(null); // kartın status'u
const no = ref('');
const busy = ref(''); // connect | install
const error = ref('');
const at = ref(-1); // süren yazma işi
const half = ref(null); // yeni anahtarını üreten ama kurulumu bitmeyen kartın kimliği
const result = ref(null);

const renew = computed(() => route.query.yenile ?? null);
const target = computed(() => devices.value?.find((d) => d.id === renew.value) ?? null);
const known = computed(() => devices.value?.find((d) => d.id === info.value?.deviceId) ?? null);
const nextNo = computed(() => {
  const used = new Set((devices.value ?? []).map((d) => d.no));
  const max = Math.max(0, ...used);
  if (max < 999) return max + 1;
  for (let n = 1; n < 1000; n++) if (!used.has(n)) return n;
  return null;
});
const number = computed(() => (/^0*[1-9]\d{0,2}$/.test(no.value.trim()) ? Number(no.value) : null));
const nameOf = (n) => `burda-${String(n).padStart(3, '0')}`;
const ssid = computed(() => result.value?.ssid ?? (info.value ? (noError.value ? null : nameOf(number.value)) : (target.value?.ssid ?? null)));
const taken = computed(() => (number.value ? devices.value?.find((d) => d.no === number.value && d.id !== info.value?.deviceId) : null));
const noError = computed(() => {
  if (!no.value.trim()) return 'Numarayı yaz.';
  if (!number.value) return 'Numara 1 ile 999 arasında olmalı.';
  return taken.value ? `${nameOf(number.value)} kayıtlı${taken.value.enabled === false ? ', devre dışı olsa da' : ''}. Başka bir numara ver.` : '';
});
const step = computed(() => (result.value ? 4 : at.value >= 0 ? 3 : info.value ? 2 : 1));

// Eski anahtarla alınmış makbuz 48 saat geçerlidir ve yenilenince reddedilir (checkin.ts): son dersten beri o kadar
// geçmediyse yenilemeden önce sorulur.
const lesson = ref(null);
let offLesson;
watch(
  () => known.value?.eventId,
  (id) => {
    offLesson?.();
    lesson.value = null;
    if (id) offLesson = watchEvent(id, (e) => (lesson.value = e), () => {});
  },
);
const inLesson = computed(() => (lesson.value?.deviceIds?.includes(known.value?.id) && phase(lesson.value, now.value) === 'live' ? lessonCode(lesson.value) : ''));
const safeAt = computed(() => (lesson.value ? ms(lesson.value.endAt) + 48 * 3600_000 : null));
const risky = computed(() => !!known.value?.eventId && !(safeAt.value && safeAt.value < now.value));
const askRenew = () =>
  ask({
    title: inLesson.value ? `${known.value.ssid} şu an derste` : `${known.value.ssid} anahtarı yenilensin mi?`,
    text: `${inLesson.value ? `${inLesson.value} yoklaması sürüyor. ` : ''}Öğrencilerin bu cihazdan alıp henüz göndermediği makbuzlar reddedilir.${safeAt.value ? ` Kayıpsız yenilemek için ${dayMonth(safeAt.value)} ${time(safeAt.value)} sonrasını bekle.` : ''}`,
    yes: 'Yine de yenile',
    danger: true,
  });

async function connect() {
  if (busy.value) return;
  busy.value = 'connect';
  error.value = '';
  info.value = null;
  let l;
  try {
    const prev = link;
    link = null;
    await prev?.close(); // aynı kart yeniden seçilebilsin
    l = await DeviceLink.open();
    const s = await l.status();
    if (!s.deviceId) throw fail('format:deviceId');
    if (renew.value && s.deviceId !== renew.value) {
      const other = devices.value.find((d) => d.id === s.deviceId)?.ssid;
      error.value = `Bağladığın kart ${other ?? 'henüz kurulmamış'}. ${target.value?.ssid ?? 'Yenilenecek cihazı'} tak ve yeniden bağlan.`;
      return void l.close();
    }
    link = l;
    info.value = s;
    l.reading.then(() => l === link && lost());
    if (s.deviceId !== lastId) {
      no.value = String(known.value?.no ?? nextNo.value ?? '');
      label = known.value?.ssid ?? null;
      lastId = s.deviceId;
    }
  } catch (e) {
    l?.close();
    error.value = e.reason === 'format:deviceId' ? 'Bu kart burda cihazı gibi cevap vermiyor. Önce burda yazılımı yüklenmeli.' : deviceError(e);
  } finally {
    busy.value = '';
  }
}

/** Kablo çıktı: baştan bağlanılır, numara durur. */
function lost() {
  if (result.value) return;
  link.close();
  link = null;
  info.value = null;
  at.value = -1;
  error.value = half.value ? 'Kablo çıktı, kurulum yarım kaldı. Kartı tak ve yeniden bağlan; numaran duruyor.' : 'Kablo çıktı. Kartı tak ve yeniden bağlan.';
}

const BROKEN = ['Kartın anahtarı yazılamadı.', 'Kartın anahtarı değişti ama kaydedilemedi.', 'Kayıt tamam ama karta yazılamadı.', 'Karta yazılanlar doğrulanamadı.'];
const JOBS = ['Kart yeni anahtarını üretir', 'Numarası kaydedilir', 'Ağ adı, şifre ve saat yazılır', 'Kart son kez denetlenir'];
async function install() {
  if (busy.value || noError.value || !link) return;
  // Anahtar üretildikten sonra kaydedilemezse kart iş görmez olur; internet yokken başlanmaz.
  if (offlineSince.value) return void (error.value = 'İnternet yok. Kabloyu çıkarma, bağlantı gelince yeniden dene.');
  if (risky.value && half.value !== info.value.deviceId && !(await askRenew())) return;
  if (!link) return; // sorulurken kablo çıktı
  busy.value = 'install';
  error.value = '';
  at.value = 0;
  const l = link;
  const { deviceId, hasKey } = info.value;
  try {
    // 1. Yeni anahtar: sürüm kayıtlıdan büyük olmalı (eski anahtara dönülmez); kart her `key new`de bir artırır,
    // 255'ten sonra 1'e döner. Sunucu da böyle denetler (functions/src/admin.ts checkKeyVersion).
    const floor = known.value?.keyVersion ?? 0;
    const newer = (kv) => kv > floor || (floor === 255 && kv === 1);
    let k = null;
    for (let i = 0; i < 20 && (!k || !newer(k.kv)); i++) {
      const cmd = hasKey || half.value === deviceId ? 'key new onay' : 'key new';
      half.value = deviceId;
      const out = await l.command(cmd, /^KEY kv=\d+ \S+/m, 5000);
      k = parseKey(out);
      if (!k) throw fail('format:key');
    }
    // 2. Backend: anahtar, numara ve ağ şifresi kaydedilir.
    at.value = 1;
    const { ssid: name, psk, kv } = await provisionDevice({ deviceId, key: k.key, kv: k.kv, no: number.value });
    k = null; // anahtar bellekte kalmasın
    // 3. Karta yoklama ağı ve saat.
    at.value = 2;
    await l.command(`ap ${name} ${psk}`, /> ap /, 4000);
    await l.settle(600, 4000);
    await l.command(`time ${Math.floor(Date.now() / 1000)}`, /saat\s/, 4000);
    // 4. Doğrula.
    at.value = 3;
    const s = await l.status();
    if (s.ssid !== name || s.kv !== kv) throw fail('verify');
    half.value = null;
    result.value = { ssid: name, same: label === name, before: label };
    l.close();
    link = null;
  } catch (e) {
    if (link === l) error.value = deviceError(e, 'Kaydedilemedi');
    else at.value = -1; // kablo çıktı, sözü lost() yazdı
  } finally {
    busy.value = '';
  }
}

function again() {
  result.value = null;
  info.value = null;
  at.value = -1;
  no.value = '';
  lastId = null;
  if (renew.value) router.replace('/cihazlar/ekle');
}

// Yarım kalan kart yoklama alamaz: sessizce çıkılmaz.
const unsafe = computed(() => busy.value === 'install' || !!half.value);
const hold = (e) => unsafe.value && e.preventDefault();
onBeforeRouteLeave(async () => {
  if (!unsafe.value) return true;
  return ask({ title: 'Kurulum bitmedi', text: 'Şimdi çıkarsan kart yarım kalır. Kurulum bitene kadar yoklama alamaz.', yes: 'Yine de çık', no: 'Kuruluma dön', danger: true });
});
onMounted(() => addEventListener('beforeunload', hold));
onBeforeUnmount(() => {
  removeEventListener('beforeunload', hold);
  offDevices();
  offLesson?.();
  const l = link;
  link = null;
  l?.close();
});

// Adım değişince klavye yeni adımın işine geçer.
const box = ref(null);
watch([step, error], () => nextTick(() => box.value?.querySelector('[data-focus]')?.focus()));

async function copyUrl() {
  try {
    await navigator.clipboard.writeText(location.href);
    toast('Adres kopyalandı');
  } catch {
    toast('Kopyalanamadı. Adresi tarayıcının üstünden seçip kopyala.', { tone: 'bad' });
  }
}
const title = computed(() => (renew.value ? 'Anahtarı yenile' : 'Cihaz ekle'));
const back = computed(() => (target.value ? { to: `/cihazlar/${target.value.id}`, label: target.value.ssid } : { to: '/cihazlar', label: 'Cihazlar' }));
</script>

<template>
  <PageHead :title="title" :sub="renew ? 'Kart USB ile bağlanır, numarası aynı kalır.' : 'Kartı bağla, numarasını ver, gerisini panel yazar.'" :back="back" />

  <StateCard v-if="!supported" icon="usb" title="Bu tarayıcı USB ile cihaz kuramaz" text="Bu sayfayı bir bilgisayarda Chrome ya da Edge ile aç. Adresi kopyalayıp oraya yapıştırabilirsin.">
    <button type="button" class="btn blue sm" @click="copyUrl">Adresi kopyala</button>
  </StateCard>
  <StateCard v-else-if="loadError" title="Kayıtlı cihazlar okunamadı" text="Dolu numaralar bilinmeden kurulum yapılmaz." error :retry="load" />

  <div v-else class="formgrid">
    <section v-if="result" ref="box" class="card done">
      <div class="pic"><svg class="art" aria-hidden="true"><use href="#dev" /></svg><span class="disc ok"><Icon name="check" /></span></div>
      <div class="grow">
        <h2 data-focus tabindex="-1">{{ result.ssid }} hazır</h2>
        <ol class="next">
          <li v-if="!result.same"><span class="disc soft"><Icon name="pen" /></span><div><b>Etiketine {{ result.ssid }} yaz</b><p>{{ result.before ? `Üstündeki ${result.before} etiketini çıkar.` : 'Öğretmen ve öğrenci cihazı bu adla bulur.' }}</p></div></li>
          <li><span class="disc soft"><Icon name="usb" /></span><div><b>Kabloyu çıkar, güç bankasına tak</b><p>Cihaz açılınca kendi WiFi ağını kurar.</p></div></li>
          <li><span class="disc soft"><Icon name="phone" /></span><div><b>Bir dersle dene</b><p>Öğretmen uygulamada Cihaza yükle'ye dokunup {{ result.ssid }} cihazını seçer.</p></div></li>
        </ol>
        <div class="acts">
          <button type="button" class="btn blue" @click="again"><Icon name="plus" />Başka cihaz kur</button>
          <RouterLink class="btn soft" to="/cihazlar">Cihazlara dön</RouterLink>
        </div>
      </div>
    </section>

    <ol v-else ref="box" class="wiz">
      <li :class="['card', { on: step === 1, ok: step > 1 }]" :aria-current="step === 1 ? 'step' : undefined">
        <span class="k"><Icon v-if="step > 1" name="check" /><template v-else>1</template></span>
        <div class="grow">
          <div class="line">
            <div class="grow">
              <h2>{{ step > 1 ? (known ? `${known.ssid} bağlı` : 'Yeni kart bağlı') : 'Kartı USB ile bağla' }}</h2>
              <p v-if="step === 1">Kartı kabloyla bu bilgisayara tak, düğmeye bas. Tarayıcı bir liste açar; kartını seç ve Bağlan de.</p>
            </div>
            <button v-if="step === 2" type="button" class="lbtn" @click="connect">Başka kart</button>
          </div>
          <template v-if="step === 1">
            <div v-if="error" class="box bad" role="alert"><Icon name="alert" /><span>{{ error }}</span></div>
            <button type="button" class="btn blue" data-focus :aria-busy="busy === 'connect'" :disabled="!devices" @click="connect"><Icon name="usb" />{{ busy === 'connect' ? 'Bağlanıyor' : error ? 'Yeniden bağlan' : 'USB ile bağla' }}</button>
          </template>
        </div>
      </li>

      <li :class="['card', { on: step === 2, ok: step > 2 }]" :aria-current="step === 2 ? 'step' : undefined">
        <span class="k"><Icon v-if="step > 2" name="check" /><template v-else>2</template></span>
        <div class="grow">
          <h2>{{ step > 2 ? `Numarası ${number}` : known ? 'Numarasını denetle' : 'Numarasını ver' }}</h2>
          <p v-if="step === 1">Ağ adı ve etiketi numaradan çıkar.</p>
          <form v-if="step === 2" class="form" @submit.prevent="install">
            <Field v-slot="f" label="Cihaz numarası" :error="noError" :help="known ? 'Etiketindeki numara aynı kalsın istiyorsan dokunma.' : 'Sıradaki boş numara yazıldı. Kartın etiketi varsa ondaki numarayı yaz.'">
              <div :class="['inp', 'no', { bad: noError }]"><span>burda-</span><input :id="f.id" v-bind="f.aria" v-model="no" data-focus class="num" inputmode="numeric" maxlength="3" autocomplete="off" @focus="$event.target.select()"></div>
            </Field>
            <button v-if="noError && nextNo" type="button" class="pick" @click="no = String(nextNo)">Sıradaki boş numara: <b class="num">{{ nextNo }}</b></button>
            <p v-if="half === info.deviceId" class="box warn"><Icon name="alert" /><span>Bu kartın kurulumu yarım kaldı. Devam et, baştan yazılır.</span></p>
            <p v-else-if="known" class="box"><Icon name="info" /><span>{{ known.enabled === false ? 'Devre dışı bir cihaz. Anahtarı yenilenince yeniden yoklama alır.' : renew ? 'Kart yeni anahtarını kendisi üretir, eskisi geçmez olur.' : 'Bu kart zaten kurulu. Devam edersen anahtarı yenilenir.' }}</span></p>
            <p v-else-if="info.hasKey" class="box"><Icon name="info" /><span>Kartta eski bir kurulum var ama bu kurumda kayıtlı değil. Devam edersen yerine yenisi yazılır.</span></p>
            <div v-if="error" class="box bad" role="alert"><Icon name="alert" /><span>{{ error }}</span></div>
            <button class="btn blue" :disabled="!!noError">{{ known ? 'Anahtarı yenile' : noError ? 'Kur' : `${ssid} olarak kur` }}</button>
          </form>
        </div>
      </li>

      <li :class="['card', { on: step === 3 }]" :aria-current="step === 3 ? 'step' : undefined">
        <span class="k">3</span>
        <div class="grow">
          <h2 :data-focus="step === 3 && !error ? '' : undefined" tabindex="-1">{{ step < 3 ? 'Karta yaz' : error ? 'Kurulum yarım kaldı' : 'Karta yazılıyor' }}</h2>
          <p v-if="step < 3">Panel yazar, sen beklersin. Birkaç saniye sürer.</p>
          <template v-else>
            <p>{{ error ? `${BROKEN[at]} Bu hâliyle yoklama alamaz. Kabloyu çıkarma, yeniden dene.` : 'Kabloyu çıkarma, bu sayfada kal.' }}</p>
            <ul class="jobs" role="status">
              <li v-for="(t, i) in JOBS" :key="t" :class="{ ok: i < at, now: i === at, bad: i === at && error }">
                <span class="st"><Icon v-if="i < at" name="check" /><Icon v-else-if="i === at && error" name="x" /></span>{{ t }}<span v-if="i < at" class="sr">, tamam</span>
              </li>
            </ul>
            <template v-if="error">
              <div class="box bad" role="alert"><Icon name="alert" /><span>{{ error }}</span></div>
              <div class="two-b">
                <button type="button" class="btn blue" data-focus @click="install"><Icon name="sync" />Yeniden dene</button>
                <button type="button" class="btn soft" @click="((at = -1), (error = ''))">Numarayı değiştir</button>
              </div>
            </template>
          </template>
        </div>
      </li>
    </ol>

    <aside v-if="!result" class="dcard stick">
      <svg class="art" aria-hidden="true"><use href="#dev" /></svg>
      <p class="tagname num" aria-live="polite"><small>burda-</small><template v-if="ssid">{{ ssid.slice(6) }}</template><i v-else>•••</i></p>
      <p class="meta">{{ ssid ? 'Etiketinde ve WiFi listesinde bu ad görünür' : 'Adı numarasından gelir' }}</p>
      <hr>
      <ul>
        <li><Icon name="wifi" /><div><b>Kendi WiFi ağı</b><span>Şifresi cihaza özel, uygulamalara kendiliğinden iner</span></div></li>
        <li><Icon name="key" /><div><b>Kendi anahtarı</b><span>Kart üretir, panelde tutulmaz</span></div></li>
        <li><Icon name="clock" /><div><b>Bu bilgisayarın saati</b><span>Her ders yüklemesinde tazelenir</span></div></li>
        <li><Icon name="door" /><div><b>Sınıfa bağlı değil</b><span>Öğretmen taşır; öğrenci listesi cihaza inmez</span></div></li>
      </ul>
    </aside>
  </div>
</template>

<style scoped>
.wiz{display:flex;flex-direction:column;gap:14px;min-width:0}
.wiz > li{display:flex;gap:16px;transition:box-shadow .25s}
.wiz > li:not(.on){padding-block:16px}
.wiz > li:not(.on):not(.ok){background:rgba(255,255,255,.55);box-shadow:none}
.wiz h2{font-size:17px;font-weight:800;letter-spacing:-.015em;line-height:1.35}
h2:focus-visible{outline:0}
.wiz .on h2{font-size:22px;letter-spacing:-.025em;line-height:1.25}
.wiz p{font-size:14px;font-weight:600;color:var(--muted)}
.wiz .on .grow > p,.wiz .on .line p{margin-top:4px;max-width:58ch}
.wiz .on .btn{margin-top:18px}
.wiz .on .grow > .box{margin-top:16px}
.k{display:grid;place-items:center;width:36px;height:36px;margin:-5px 0;flex:none;border-radius:50%;background:#fff;box-shadow:inset 0 0 0 2px var(--line-2);font-weight:800;color:var(--muted)}
.on .k{margin:-3px 0;background:var(--brand);box-shadow:none;color:#fff}
.ok .k{background:var(--ok);box-shadow:none;color:var(--ink)}
.k .i{stroke-width:2.8}
.line{display:flex;align-items:center;gap:12px}
.line .lbtn{margin:-6px 0}
.form{margin-top:16px;gap:14px;align-items:flex-start}
.form > *{max-width:100%}
.form .fld{width:100%}
.form .btn{margin-top:4px!important}
.no{max-width:240px;min-height:64px}
.no span{font-size:18px;font-weight:700;color:var(--muted);margin-right:-8px}
.no input{font-size:30px;font-weight:800;letter-spacing:-.03em;height:60px}
.two-b{display:flex;flex-wrap:wrap;gap:8px;margin-top:18px}
.wiz .two-b .btn{margin-top:0}

.jobs{display:flex;flex-direction:column;gap:8px;margin-top:16px}
.jobs li{display:flex;align-items:center;gap:12px;min-height:50px;padding:0 14px;border-radius:16px;background:var(--soft);font-weight:700;color:var(--muted)}
.jobs .ok{color:var(--ink)}
.jobs .now{background:var(--brand-s);color:var(--ink)}
.jobs .bad{background:var(--bad-s);color:var(--bad)}
.st{display:grid;place-items:center;width:26px;height:26px;flex:none;border-radius:50%;box-shadow:inset 0 0 0 2px var(--line-2)}
.st .i{width:15px;height:15px;stroke-width:3}
.ok .st{background:var(--ok);box-shadow:none;color:var(--ink)}
.now .st{box-shadow:none;border:3px solid rgba(36,102,245,.22);border-top-color:var(--brand);animation:spin .8s linear infinite}
.bad .st{border:0;background:var(--bad);color:#fff;animation:none}
@keyframes spin{to{transform:rotate(1turn)}}

.done{grid-column:1/-1;display:flex;flex-direction:row-reverse;align-items:center;gap:40px;padding:38px 48px 38px 40px}
.pic{position:relative;flex:none}
.pic .art{display:block;width:300px;height:300px;margin:-30px 0}
.pic .disc{position:absolute;right:26px;bottom:14px;width:68px;height:68px;box-shadow:0 0 0 7px #fff}
.pic .disc .i{width:34px;height:34px;stroke-width:2.6}
.done h2{font-size:40px;font-weight:800;letter-spacing:-.04em;line-height:1.1}
.next{display:flex;flex-direction:column;gap:16px;margin:22px 0 26px}
.next li{display:flex;gap:14px}
.next b{font-weight:800}
.next p{font-size:14px;font-weight:600;color:var(--muted)}
.acts{display:flex;flex-wrap:wrap;gap:8px}

aside .art{display:block;width:150px;height:150px;margin:-22px 0 -14px -14px}
.tagname{font-size:58px;font-weight:800;letter-spacing:-.055em;line-height:1}
.tagname i{font-style:normal;font-size:38px;letter-spacing:0;color:var(--dark-none)}
.tagname small{margin-right:2px;font-size:22px;letter-spacing:-.02em;color:var(--dark-muted)}
aside .meta{margin-top:8px}
aside hr{margin:20px 0}
aside ul{display:flex;flex-direction:column;gap:14px}
aside li{display:flex;gap:12px}
aside li .i{margin-top:1px;color:var(--dark-muted)}
aside b{display:block;font-size:14.5px;font-weight:700}
aside li span{font-size:13px;font-weight:600;color:var(--dark-muted)}
@media (max-width:1020px){
  /* önizleme telefonda ve tablette adımların altında kalır; çizim yer kaplamasın */
  aside .art{display:none}
  .done{gap:20px;padding:30px}
  .pic .art{width:190px;height:190px}
  .pic .disc{right:8px;bottom:6px;width:52px;height:52px}
}
@media (max-width:760px){
  .wiz > li{gap:12px;padding:16px}
  .wiz .btn,.acts .btn{width:100%}
  .done{flex-direction:column;align-items:stretch;gap:6px;padding:22px}
  .pic{align-self:flex-start}
  .pic .art{width:150px;height:150px;margin:-14px 0 0 -14px}
  .pic .disc{right:0;bottom:18px;width:40px;height:40px;box-shadow:0 0 0 5px #fff}
  .pic .disc .i{width:22px;height:22px}
  .done h2{font-size:30px}
}
</style>
