<script setup>
// Cihaz ekle ve Anahtarı yenile (PROJE.md §3.5, K7, K14): kart USB ile bağlanır (Web Serial; Chrome ya da Edge), IT numarası
// yazılır; ağ adı numaradan verilir (7 → burda-007), etikete de bu yazılır. Kart anahtarını kendisi üretir (`key new`),
// panel anahtarı provisionDevice'a aktarır ve saklamaz. Dönen ağ adı ve şifre (`ap`) ile saat (`time`) karta yazılır.
import { computed, onUnmounted, ref } from 'vue';
import { useRoute } from 'vue-router';
import Icon from '../components/Icon.vue';
import { session } from '../session.js';
import { provisionDevice, watchDevices } from '../data.js';
import { deviceError } from '../format.js';
import { DeviceLink, parseKey, serialSupported } from '../serial.js';

const route = useRoute();
const devices = ref([]);
const offDevices = watchDevices((v) => (devices.value = v));
const supported = serialSupported();

const link = ref(null);
const info = ref(null); // kartın status'u
const no = ref(null);
const busy = ref('');
const error = ref('');
const result = ref(null);
const log = ref([]);
onUnmounted(() => {
  offDevices();
  link.value?.close();
});

const renew = computed(() => route.query.yenile ?? null);
const known = computed(() => devices.value.find((d) => d.id === info.value?.deviceId) ?? null);
const ssid = computed(() => (Number.isInteger(no.value) && no.value >= 1 && no.value <= 999 ? `burda-${String(no.value).padStart(3, '0')}` : null));
const taken = computed(() => devices.value.find((d) => d.no === no.value && d.id !== info.value?.deviceId) ?? null);

const step = computed(() => (result.value ? 4 : !info.value ? 1 : !ssid.value || taken.value ? 2 : 3));
const problems = computed(() => {
  const p = [];
  if (!supported) p.push('Bu tarayıcı USB ile cihaz kuramaz. Chrome ya da Edge kullanın.');
  if (renew.value && info.value && info.value.deviceId !== renew.value) p.push(`Bağlı kart ${info.value.deviceId}; yenilenecek cihaz ${renew.value}. Doğru kartı bağlayın.`);
  if (taken.value) p.push(`${taken.value.ssid ?? taken.value.id} bu numarayı kullanıyor.`);
  if (info.value && !info.value.deviceId) p.push('Kartın kimliği okunamadı. Firmware güncel mi?');
  return p;
});

async function connect() {
  error.value = '';
  busy.value = 'connect';
  try {
    await link.value?.close();
    link.value = await DeviceLink.open();
    info.value = await link.value.status();
    if (known.value?.no) no.value = known.value.no;
  } catch (e) {
    error.value = deviceError(e);
    link.value = null;
  } finally {
    busy.value = '';
  }
}

async function install() {
  if (problems.value.length || !ssid.value) return;
  error.value = '';
  busy.value = 'install';
  log.value = [];
  const l = link.value;
  const say = (t) => log.value.push(t);
  try {
    // 1. Yeni anahtar: sürüm kayıtlıdan büyük olmalı (eski anahtara dönülmez); kart her `key new`de bir artırır.
    const floor = known.value?.keyVersion ?? 0;
    let k = null;
    for (let i = 0; i < 20 && (!k || k.kv <= floor); i++) {
      const out = await l.command(info.value.hasKey || k ? 'key new onay' : 'key new', /^KEY kv=\d+ \S+/m, 5000);
      k = parseKey(out);
      if (!k) throw Object.assign(new Error('anahtar okunamadı'), { reason: 'format:key' });
    }
    say(`Kart yeni anahtar üretti (kv ${k.kv}).`);
    // 2. Backend: anahtar, numara ve ağ şifresi kaydedilir.
    const r = await provisionDevice({ deviceId: info.value.deviceId, key: k.key, kv: k.kv, no: no.value });
    k = null; // anahtar bellekte kalmasın
    say(`${r.ssid} ${r.status === 'rekeyed' ? 'anahtarı yenilendi' : 'kaydedildi'}.`);
    // 3. Karta yoklama ağı ve saat.
    await l.command(`ap ${r.ssid} ${r.psk}`, /> ap /, 4000);
    await l.settle(600, 4000);
    await l.command(`time ${Math.floor(Date.now() / 1000)}`, /saat\s/, 4000);
    say('Ağ adı, şifre ve saat karta yazıldı.');
    // 4. Doğrula.
    const s = await l.status();
    if (s.ssid !== r.ssid || s.kv !== r.kv) throw Object.assign(new Error('doğrulanamadı'), { reason: `Kart ${s.ssid ?? '?'} / kv ${s.kv} gösteriyor` });
    info.value = s;
    result.value = r;
  } catch (e) {
    error.value = deviceError(e);
  } finally {
    busy.value = '';
  }
}
</script>

<template>
  <RouterLink class="back" to="/cihazlar"><Icon name="back" small />Cihazlar</RouterLink>
  <div class="ptop">
    <div class="t"><h3>{{ renew ? 'Anahtarı yenile' : 'Cihaz ekle' }}</h3><span>Cihazlar · USB ile kurulum · Chrome ya da Edge</span></div>
    <RouterLink class="btn ghost sm" to="/cihazlar">{{ result ? 'Kapat' : 'Vazgeç' }}</RouterLink>
    <button class="btn blue sm" :disabled="step !== 3 || !!problems.length || !!busy || !session.instAdmin" @click="install">{{ busy === 'install' ? 'Kuruluyor…' : renew || known ? 'Anahtarı yenile' : 'Kur' }}</button>
  </div>

  <ol class="wiz">
    <li :class="step > 1 ? 'ok' : 'on'"><span class="k"><Icon v-if="step > 1" name="check" /><template v-else>1</template></span><span>USB ile bağla<small class="num">{{ info?.deviceId ?? 'ESP32-S3' }}</small></span></li>
    <li :class="step > 2 ? 'ok' : step === 2 ? 'on' : ''"><span class="k"><Icon v-if="step > 2" name="check" /><template v-else>2</template></span><span>Numara<small class="num">{{ ssid ?? 'IT numarasından ağ adı' }}</small></span></li>
    <li :class="step > 3 ? 'ok' : step === 3 ? 'on' : ''"><span class="k"><Icon v-if="step > 3" name="check" /><template v-else>3</template></span><span>Cihaza yaz<small>Anahtar, ağ, saat</small></span></li>
    <li :class="step === 4 ? 'ok' : ''"><span class="k"><Icon v-if="step === 4" name="check" /><template v-else>4</template></span><span>Dene<small>İlk ders yüklemesi</small></span></li>
  </ol>
  <p v-if="error" class="err">{{ error }}</p>

  <div class="formgrid">
    <div class="card fs">
      <div class="fld">
        <span class="lb">Bağlı cihaz</span>
        <div v-if="info" class="rsum">
          <span class="ic ok"><Icon name="device" /></span>
          <div><b class="num">{{ info.deviceId ?? 'Kimlik okunamadı' }}</b><span>USB ile bağlı · {{ info.hasKey ? `anahtar kv ${info.kv}` : 'anahtar yok' }} · ağ {{ info.ssid ?? '—' }}{{ known ? ` · kurulu: ${known.ssid}` : ' · ilk kurulum' }}</span></div>
          <span class="chip ok"><span class="d"></span>Bağlı</span>
        </div>
        <button v-if="!result" class="padd" :disabled="!supported || !!busy" @click="connect"><Icon name="device" />{{ busy === 'connect' ? 'Bağlanıyor…' : info ? 'Başka kart bağla' : 'USB ile bağla' }}</button>
        <p class="help">Kartı USB kablosuyla bilgisayara takın; tarayıcı portu sorar. Kart portu başka bir programdaysa (seri monitör) önce onu kapatın.</p>
      </div>
      <div class="fld">
        <label for="c-no">IT numarası</label>
        <div class="inp"><Icon name="wave" /><input id="c-no" v-model.number="no" type="number" min="1" max="999" class="num" placeholder="7" :disabled="!info || !!result"></div>
        <p class="help">Ağ adı numaradan verilir: <b class="num">{{ ssid ?? 'burda-007' }}</b>. Etikete de bu yazılır. Şifre cihaz başına sabittir ve uygulamalara iner.</p>
      </div>
      <div v-if="log.length" class="fld">
        <span class="lb">Kurulum</span>
        <ul class="tl"><li v-for="(t, i) in log" :key="i"><time class="num">{{ i + 1 }}</time><span>{{ t }}</span><Icon name="check" /></li></ul>
      </div>
      <div v-if="result" class="rsum">
        <span class="ic ok"><Icon name="check" /></span>
        <div><b class="num">{{ result.ssid }} hazır</b><span>Etikete {{ result.ssid }} yazın. Denemek için öğretmen uygulamasında Cihaza yükle ile bir ders yükleyin, bir öğrenci telefonuyla burda!'ya basın.</span></div>
      </div>
    </div>

    <aside class="prev" aria-live="polite">
      <small>Kurulacak</small>
      <p class="dname num">{{ ssid ?? 'burda-###' }}</p>
      <ul class="dates">
        <li>Kart<span class="num">{{ info?.deviceId ?? '—' }}</span></li>
        <li>Anahtar<span class="num">{{ known?.keyVersion ? `kv ${known.keyVersion} → yeni` : 'yeni' }}</span></li>
        <li>Saat<span>Bilgisayardan yazılır</span></li>
        <li>Sınıf<span>Bağlı değil, öğretmen taşır</span></li>
      </ul>
      <div class="ssid"><Icon name="shield" /><span>Cihaz kendi anahtarını üretir. Anahtar Firebase'de saklanır, panelde tutulmaz. Kaybolursa Cihazlar'dan devre dışı bırakılır.</span></div>
      <div class="ssid"><Icon name="sync" /><span>Ders cihaza öğretmenin telefonundan yüklenir; öğrenci listesi cihaza inmez.</span></div>
      <p v-for="p in problems" :key="p" class="pv-warn"><Icon name="alert" /><span>{{ p }}</span></p>
    </aside>
  </div>
</template>
