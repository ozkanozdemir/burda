<script setup>
// Giriş (PROJE.md K6): Google ya da e-posta ve şifre. Hesabı kurum yöneticisi davetle açar; öğrenci panele girmez.
// Geniş ekranda solda uygulamanın karşılama sahnesi, sağda giriş kartı; dar ekranda yalnız kart.
import { nextTick, reactive, ref, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { GoogleAuthProvider, sendPasswordResetEmail, signInWithEmailAndPassword, signInWithPopup } from 'firebase/auth';
import Icon from '../components/Icon.vue';
import { auth, emulator } from '../firebase.js';
import { logout, reload, session, startPage } from '../session.js';
import { offlineSince } from '../ui.js';

const route = useRoute();
const router = useRouter();
document.title = 'Giriş · burda!';

const email = ref(emulator ? 'ogretmen@burda.test' : '');
const password = ref(emulator ? '123456' : '');
const show = ref(false);
const busy = ref(''); // '' | mail | google | in | reset
const err = reactive({ mail: '', pass: '', form: '' });
const info = ref('');
const denied = ref(''); // panel yetkisi olmayan hesabın adresi

const WRONG = 'E-posta ya da şifre yanlış.';
const NO_NET = 'İnternete ulaşılamadı. Bağlantını kontrol edip yeniden dene.';
/** Hatanın yazılacağı yer ve sözü. Hesabın var olup olmadığı söylenmez. */
const ERRORS = {
  'auth/invalid-credential': ['pass', WRONG],
  'auth/wrong-password': ['pass', WRONG],
  'auth/user-not-found': ['pass', WRONG],
  'auth/missing-password': ['pass', 'Şifreni yaz.'],
  'auth/invalid-email': ['mail', 'Bu adres geçerli görünmüyor. Örnek: ad.soyad@universite.edu.tr'],
  'auth/user-disabled': ['form', 'Bu hesap kapatılmış. Kurum yöneticine sor.'],
  'auth/too-many-requests': ['form', 'Çok fazla deneme yapıldı. Birkaç dakika sonra yeniden dene ya da şifreni yenile.'],
  'auth/popup-blocked': ['form', 'Tarayıcı Google penceresini engelledi. Bu site için açılır pencereye izin verip yeniden dene.'],
  'auth/account-exists-with-different-credential': ['form', 'Bu adresle daha önce şifreyle girilmiş. E-posta ve şifrenle gir.'],
  'auth/operation-not-allowed': ['form', 'Bu giriş yolu kapalı. Öteki yolu dene ya da kurum yöneticine sor.'],
  'auth/network-request-failed': ['form', NO_NET],
};
const CLOSED = ['auth/popup-closed-by-user', 'auth/cancelled-popup-request', 'auth/user-cancelled'];

const clear = () => {
  Object.assign(err, { mail: '', pass: '', form: '' });
  info.value = '';
};
function fail(where, text) {
  err[where] = text;
  if (where !== 'form') nextTick(() => document.getElementById(where === 'mail' ? 'l-mail' : 'l-pass')?.focus());
}

const target = () => startPage(route.query.r);
// Başka sekmede girildi: bu sekme de kaldığı sayfaya döner. Buradaki girişi run() yürütür.
watch(
  () => Boolean(session.user) && session.staff,
  (on) => on && !busy.value && route.name === 'login' && router.replace(target()),
);

async function run(kind, signIn) {
  if (busy.value) return;
  clear();
  busy.value = kind;
  try {
    const { user } = await signIn();
    busy.value = 'in';
    // Yetkiler setClaims tetikleyicisiyle gelir; ilk girişte belirteç tazelenip yeniden okunur.
    await reload();
    if (session.staff) await router.replace(target());
    else {
      denied.value = user.email ?? '';
      await logout();
    }
  } catch (e) {
    if (!CLOSED.includes(e.code)) fail(...(ERRORS[e.code] ?? ['form', offlineSince.value ? NO_NET : 'Giriş yapılamadı. Biraz sonra yeniden dene.']));
  } finally {
    busy.value = '';
  }
}

/** Adres boş ya da eksikse alanın altında söyler. */
function mailOk() {
  const v = email.value.trim();
  if (/^\S+@\S+\.\S+$/.test(v)) return true;
  if (v) fail(...ERRORS['auth/invalid-email']);
  else fail('mail', 'E-posta adresini yaz.');
  return false;
}
function withEmail() {
  if (busy.value) return;
  clear();
  if (!mailOk()) return;
  if (!password.value) return fail('pass', 'Şifreni yaz.');
  run('mail', () => signInWithEmailAndPassword(auth, email.value.trim(), password.value));
}
function withGoogle() {
  const provider = new GoogleAuthProvider();
  provider.setCustomParameters({ prompt: 'select_account' }); // yanlış hesapla giren ötekini seçebilsin
  run('google', () => signInWithPopup(auth, provider));
}
async function reset() {
  if (busy.value) return;
  clear();
  if (!mailOk()) return;
  busy.value = 'reset';
  try {
    await sendPasswordResetEmail(auth, email.value.trim()).catch((e) => {
      if (e.code !== 'auth/user-not-found') throw e;
    });
    info.value = 'Bu adresle bir hesap varsa şifre yenileme bağlantısı gönderildi. Gelmezse istenmeyen postalara bak ya da kurum yöneticine yaz.';
  } catch (e) {
    fail(...(ERRORS[e.code] ?? ['form', 'Bağlantı gönderilemedi. Biraz sonra yeniden dene.']));
  } finally {
    busy.value = '';
  }
}
function retry() {
  denied.value = '';
  password.value = '';
  nextTick(() => document.getElementById('l-mail')?.focus());
}
const RINGS = [96, 150, 212, 282, 360, 446, 540];
</script>

<template>
  <div class="enter">
    <div class="scene">
      <span class="logo">burda</span>
      <div class="art" aria-hidden="true">
        <svg class="rings" viewBox="-560 -560 1120 1120"><circle v-for="(r, i) in RINGS" :key="r" :r="r" :style="{ opacity: 0.42 - i * 0.052, animationDelay: `${i * 0.09}s` }" /></svg>
        <div class="phone">
          <div class="screen">
            <i class="notch" />
            <span class="tick"><Icon name="check" /></span>
            <b class="word">Burda!</b>
            <strong>Nesnelerin İnterneti</strong>
            <small>B204 · 10:02</small>
          </div>
        </div>
        <svg class="device" viewBox="0 0 120 120"><use href="#dev" /></svg>
      </div>
      <div class="say">
        <p>Yoklamayı öğrenciler verir,<br />listeyi sen görürsün.</p>
        <span>Kim geldi, kim geç kaldı, ders sürerken panelde.</span>
      </div>
    </div>

    <main class="side2">
      <section v-if="denied" class="card gate" role="alert">
        <span class="logo">burda</span>
        <h1>Bu hesabın panele girişi yok</h1>
        <p class="lead" style="margin-top: -4px"><b class="who">{{ denied }}</b> kurumun panel kullanıcıları arasında değil.</p>
        <ul class="rows">
          <li><span class="disc"><Icon name="school" /></span><div class="grow"><b>Öğretmen ya da yöneticiysen</b><small>Kurum yöneticinden seni bu adresle eklemesini iste. Eklenince yeniden gir.</small></div></li>
          <li><span class="disc"><Icon name="phone" /></span><div class="grow"><b>Öğrenciysen</b><small>Yoklamanı telefonundaki burda uygulamasından verirsin.</small></div></li>
        </ul>
        <button type="button" class="btn blue wide" @click="retry">Başka hesapla gir</button>
      </section>

      <form v-else class="card gate" novalidate @submit.prevent="withEmail">
        <span class="logo">burda</span>
        <h1>Panele giriş</h1>
        <p class="lead">Öğretmenler ve yöneticiler için</p>
        <p v-if="offlineSince" class="box warn" role="status"><Icon name="wifioff" />İnternet yok. Giriş için bağlantı gerekiyor.</p>
        <p v-else-if="route.query.neden === 'kapandi' && !err.form && !busy" class="box blue" role="status"><Icon name="info" />Oturumun kapandı. Yeniden girince kaldığın sayfa açılır.</p>
        <button type="button" class="btn blue wide google" :disabled="Boolean(busy) && busy !== 'google'" :aria-busy="busy === 'google'" @click="withGoogle">
          <span class="g"><svg aria-hidden="true"><use href="#g-logo" /></svg></span>{{ busy === 'google' ? 'Google penceresinde devam et' : 'Google ile giriş yap' }}
        </button>
        <p class="or"><span>ya da e-postanla</span></p>
        <div class="fld">
          <label for="l-mail">E-posta</label>
          <div :class="['inp', { bad: err.mail }]">
            <Icon name="mail" />
            <input id="l-mail" v-model="email" type="email" autocomplete="username" autocapitalize="off" spellcheck="false" placeholder="Üniversite e-postan" :aria-invalid="err.mail ? 'true' : undefined" :aria-describedby="err.mail ? 'l-mail-e' : undefined" @input="err.mail = ''" />
          </div>
          <p v-if="err.mail" id="l-mail-e" class="ferr" role="alert"><Icon name="alert" />{{ err.mail }}</p>
        </div>
        <div class="fld">
          <label for="l-pass">Şifre</label>
          <div :class="['inp', { bad: err.pass }]">
            <Icon name="lock" />
            <input id="l-pass" v-model="password" :type="show ? 'text' : 'password'" autocomplete="current-password" autocapitalize="off" spellcheck="false" :aria-invalid="err.pass ? 'true' : undefined" :aria-describedby="err.pass ? 'l-pass-e' : undefined" @input="err.pass = ''" />
            <button type="button" class="lbtn" :aria-label="show ? 'Şifreyi gizle' : 'Şifreyi göster'" @click="show = !show">{{ show ? 'Gizle' : 'Göster' }}</button>
          </div>
          <p v-if="err.pass" id="l-pass-e" class="ferr" role="alert"><Icon name="alert" />{{ err.pass }}</p>
          <button type="button" class="lbtn forgot" :disabled="Boolean(busy)" @click="reset">{{ busy === 'reset' ? 'Gönderiliyor' : 'Şifremi unuttum' }}</button>
        </div>
        <p v-if="err.form" class="box bad" role="alert"><Icon name="alert" />{{ err.form }}</p>
        <p v-if="info" class="box blue" role="status"><Icon name="mail" />{{ info }}</p>
        <button class="btn ghost wide" :disabled="Boolean(busy) && busy !== 'mail' && busy !== 'in'" :aria-busy="busy === 'mail' || busy === 'in'">{{ busy === 'mail' || busy === 'in' ? 'Giriş yapılıyor' : 'E-postayla giriş yap' }}</button>
      </form>
      <p v-if="!denied" class="note"><Icon name="shield" />Hesabını kurum yöneticin davetle açar. Birden çok rolün varsa hepsi aynı hesapta görünür.</p>
      <p v-if="emulator" class="emu">Deneme verisi · hesap dolu geldi</p>
    </main>
  </div>
</template>

<style scoped>
/* App.vue giriş sayfasını ortalar ve kenar boşluğu verir; sahne bütün pencereyi kaplar. */
.enter{align-self:stretch;justify-self:stretch;display:grid;grid-template-columns:minmax(0,1.15fr) minmax(480px,1fr);min-height:calc(100vh - 80px);margin:-40px -16px;padding:40px 16px;overflow:hidden}
.scene{position:relative;display:flex;flex-direction:column;padding:8px 24px 8px 40px;min-width:0}
.scene > .logo{position:relative;z-index:2;font-size:58px}
.art{position:relative;flex:1;min-height:360px;width:min(560px,100%);margin:0 auto}
.rings{position:absolute;left:118px;bottom:-388px;width:1120px;height:1120px;margin-left:-560px;margin-bottom:0;fill:none;stroke:var(--brand);stroke-width:2;overflow:visible}
.rings circle{animation:ring 1.1s var(--ease) both}
@keyframes ring{from{transform:scale(.55);opacity:0}}
.phone{position:absolute;right:40px;bottom:0;width:290px;height:min(100%,520px);padding:11px 11px 0;border-radius:54px 54px 0 0;background:var(--ink);box-shadow:0 30px 60px -24px rgba(15,23,41,.5);mask-image:linear-gradient(#000 calc(100% - 130px),transparent);animation:up .9s var(--ease) both}
@keyframes up{from{transform:translateY(40px);opacity:0}}
.screen{position:relative;display:flex;flex-direction:column;align-items:center;height:100%;padding-top:58px;border-radius:44px 44px 0 0;background:linear-gradient(#fff,#F1F6FF);text-align:center}
.notch{position:absolute;top:13px;width:78px;height:22px;border-radius:99px;background:var(--ink)}
.tick{display:grid;place-items:center;width:112px;height:112px;margin:14px 0 18px;border-radius:50%;background:var(--ok);box-shadow:0 0 0 14px var(--ok-s);color:var(--ink);animation:pop .6s .45s var(--spring) both}
.tick .i{width:52px;height:52px;stroke-width:2.6}
@keyframes pop{from{transform:scale(.4);opacity:0}}
.word{font-family:var(--script);font-size:64px;line-height:1.05}
.screen strong{margin-top:6px;font-size:17px;font-weight:800;letter-spacing:-.01em}
.screen small{font-size:14.5px;font-weight:600;color:var(--muted)}
.device{position:absolute;left:0;bottom:54px;width:236px;height:236px;filter:drop-shadow(0 18px 24px rgba(26,79,219,.18))}
.say{position:relative;z-index:2;padding-top:22px}
.say p{font-size:clamp(30px,3vw,42px);font-weight:800;letter-spacing:-.04em;line-height:1.1}
.say span{display:block;margin-top:12px;font-size:16.5px;font-weight:600;color:var(--ink-2)}

.side2{position:relative;z-index:2;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:18px;min-width:0;padding:0 24px}
.gate{display:flex;flex-direction:column;gap:16px;width:min(440px,100%);padding:34px 32px 32px;border-radius:34px;box-shadow:var(--shadow-up)}
.gate .logo{display:none;font-size:46px}
.gate h1{text-wrap:balance;font-size:30px;font-weight:800;letter-spacing:-.035em;line-height:1.12}
.lead{margin-top:-10px;font-weight:600;color:var(--muted)}
.who{color:var(--ink);overflow-wrap:anywhere}
.gate .btn{min-height:52px}
.google{margin-top:4px}
.g{display:grid;place-items:center;width:30px;height:30px;margin-left:-8px;border-radius:50%;background:#fff}
.g svg{width:18px;height:18px}
.or{display:flex;align-items:center;gap:12px;font-size:13.5px;font-weight:600;color:var(--muted)}
.or::before,.or::after{content:"";flex:1;height:1px;background:var(--line)}
.forgot{margin:4px 0 -6px -12px}
.note{width:min(440px,100%);padding:0 8px}
.emu{margin:0}
@media (max-width:1240px){
  .phone{right:0;width:270px}
  .device{width:196px;height:196px}
  .rings{left:98px;bottom:-405px}
}
@media (max-height:760px){
  .phone{mask-image:linear-gradient(#000 calc(100% - 80px),transparent)}
  .screen{padding-top:44px}
  .tick{width:84px;height:84px;margin:12px 0 14px;box-shadow:0 0 0 10px var(--ok-s)}
  .tick .i{width:40px;height:40px}
  .word{font-size:52px}
  .art{min-height:300px}
  .device{bottom:20px;width:190px;height:190px}
  .rings{left:95px;bottom:-440px}
  .gate{gap:13px;padding:26px 30px}
}
@media (max-width:1020px){
  .enter{grid-template-columns:minmax(0,1fr)}
  .scene{display:none}
  .gate .logo{display:block}
  .side2{padding:0}
}
@media (max-width:760px){
  .gate{padding:28px 22px 24px}
}
</style>
