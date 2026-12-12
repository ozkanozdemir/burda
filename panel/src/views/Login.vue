<script setup>
import { ref } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { GoogleAuthProvider, signInWithEmailAndPassword, signInWithPopup, sendPasswordResetEmail } from 'firebase/auth';
import Icon from '../components/Icon.vue';
import { auth, emulator } from '../firebase.js';
import { session, reload, logout } from '../session.js';

const route = useRoute();
const router = useRouter();
const email = ref(emulator ? 'ogretmen@burda.test' : '');
const password = ref(emulator ? 'burda-test-1234' : '');
const show = ref(false);
const busy = ref(false);
const error = ref('');
const info = ref('');

const MESSAGES = {
  'auth/invalid-credential': 'E-posta ya da şifre yanlış.',
  'auth/wrong-password': 'E-posta ya da şifre yanlış.',
  'auth/user-not-found': 'E-posta ya da şifre yanlış.',
  'auth/invalid-email': 'E-posta adresi geçerli değil.',
  'auth/too-many-requests': 'Çok fazla deneme. Biraz sonra tekrar deneyin.',
  'auth/popup-closed-by-user': 'Google penceresi kapatıldı.',
  'auth/operation-not-allowed': 'Bu giriş yöntemi kurumda açık değil.',
  'auth/network-request-failed': 'Bağlantı yok.',
};

async function done() {
  // Claim'ler setClaims tetikleyicisiyle gelir; ilk girişte tokeni tazeleyip yeniden oku.
  await reload();
  if (!session.staff) {
    error.value = 'Bu hesabın panel yetkisi yok. Panel öğretim elemanları ve yöneticiler içindir; öğrenciler uygulamayı kullanır.';
    await logout();
    return;
  }
  router.replace(typeof route.query.r === 'string' ? route.query.r : '/');
}

async function run(fn) {
  busy.value = true;
  error.value = '';
  info.value = '';
  try {
    await fn();
    await done();
  } catch (e) {
    error.value = MESSAGES[e.code] ?? `Giriş yapılamadı (${e.code ?? e.message}).`;
  } finally {
    busy.value = false;
  }
}

const withEmail = () => run(() => signInWithEmailAndPassword(auth, email.value.trim(), password.value));
const withGoogle = () => run(() => signInWithPopup(auth, new GoogleAuthProvider()));

async function reset() {
  error.value = '';
  if (!email.value.trim()) {
    error.value = 'Önce e-posta adresini yazın.';
    return;
  }
  try {
    await sendPasswordResetEmail(auth, email.value.trim());
    info.value = 'Şifre sıfırlama bağlantısı gönderildi.';
  } catch (e) {
    error.value = MESSAGES[e.code] ?? 'Bağlantı gönderilemedi.';
  }
}
</script>

<template>
  <div class="lwrap">
    <form class="login" @submit.prevent="withEmail">
      <span class="logo">burda</span>
      <h3>Panele giriş</h3>
      <p class="sub">Öğretim elemanları ve yöneticiler için</p>
      <button type="button" class="btn blue wide" :disabled="busy" @click="withGoogle">Google ile giriş yap</button>
      <div class="or">ya da e-postayla</div>
      <div class="fld">
        <label for="l-mail">E-posta</label>
        <div class="inp"><Icon name="mail" /><input id="l-mail" v-model="email" type="email" autocomplete="username" required></div>
      </div>
      <div class="fld">
        <label for="l-pass">Şifre</label>
        <div class="inp">
          <Icon name="lock" />
          <input id="l-pass" v-model="password" :type="show ? 'text' : 'password'" autocomplete="current-password" required>
          <button type="button" class="r" style="font-size:13.5px;font-weight:800;color:var(--brand-d)" @click="show = !show">{{ show ? 'Gizle' : 'Göster' }}</button>
        </div>
      </div>
      <p class="lrow"><a href="#" @click.prevent="reset">Şifremi unuttum</a></p>
      <p v-if="error" class="err" role="alert"><Icon name="alert" small />{{ error }}</p>
      <p v-if="info" class="chip ok" role="status">{{ info }}</p>
      <button class="btn ghost wide" :disabled="busy">{{ busy ? 'Giriş yapılıyor…' : 'E-postayla giriş yap' }}</button>
    </form>
    <p class="lnote"><Icon name="shield" small />Hesaplar kurum yöneticisinin davetiyle açılır. Birden çok rolünüz varsa hepsi tek hesapta görünür.</p>
    <p v-if="emulator" class="synth">Emulator · demo-burda · test hesabı dolu</p>
  </div>
</template>
