<script setup>
// Cihaz ağı: uygulamalara inen ağ adları. Şifreyi provisionDevice üretir, cihaz başına sabittir; burada gösterilmez.
import { computed } from 'vue';
import Icon from '../../components/Icon.vue';
import PageHead from '../../components/PageHead.vue';
import Skel from '../../components/Skel.vue';
import StateCard from '../../components/StateCard.vue';
import Chip from '../../components/Chip.vue';
import { watchDevices, watchNetwork } from '../../data.js';
import { errorText } from '../../format.js';
import { useList } from './ortak.js';

const devices = useList(watchDevices);
const network = useList((cb, onError) => watchNetwork((v) => cb(v?.aps ?? []), onError));
const retry = () => [devices, network].forEach((x) => x.retry());
const rows = computed(() =>
  devices.list.map((d) => {
    const on = network.list.some((a) => a.no === d.no);
    const off = d.enabled === false;
    return { id: d.id, name: d.ssid ?? d.name ?? `Cihaz ${d.no ?? ''}`, off, w: off ? { text: 'Devre dışı', tone: 'bad' } : on ? { text: 'Uygulamalarda', tone: 'ok' } : { text: 'Uygulamalara inmedi', tone: 'late' } };
  }),
);
const live = computed(() => rows.value.filter((r) => r.w.tone === 'ok').length);
</script>

<template>
  <div>
    <PageHead title="Cihaz ağı" tab="Ayarlar · Cihaz ağı" sub="Telefonlar sınıftaki cihaza bu ağlarla bağlanır">
      <RouterLink to="/cihazlar" class="btn ghost sm">Cihazlar<Icon name="arrow" small /></RouterLink>
    </PageHead>
    <StateCard v-if="devices.error || network.error" title="Cihaz ağı yüklenemedi" :text="errorText(devices.error ?? network.error, 'Ağ bilgisi okunamadı')" error :retry="retry" />
    <Skel v-else-if="devices.loading || network.loading" title :rows="4" />
    <StateCard v-else-if="!rows.length" icon="wifi" title="Henüz cihaz yok" text="İlk cihazı kurunca ağ adı ve şifresi kendiliğinden oluşur, uygulamalara iner.">
      <RouterLink to="/cihazlar/ekle" class="btn blue sm"><Icon name="plus" small />Cihaz ekle</RouterLink>
    </StateCard>
    <template v-else>
      <section class="card" aria-labelledby="a-ag">
        <div class="card-h"><h2 id="a-ag">{{ live }} ağ uygulamalarda</h2><p>Kimse ağ adı ya da şifre yazmaz; uygulama doğru cihaza kendisi bağlanır.</p></div>
        <ul class="rows tap">
          <li v-for="r in rows" :key="r.id">
            <RouterLink :to="`/cihazlar/${r.id}`" class="row"><span :class="['disc', { soft: r.off }]"><Icon name="wifi" /></span><b class="grow num">{{ r.name }}</b><Chip :w="r.w" /><Icon name="chev" small /></RouterLink>
          </li>
        </ul>
      </section>
      <section class="card" aria-labelledby="a-nasil">
        <div class="card-h"><h2 id="a-nasil">Ağ nasıl çalışır?</h2></div>
        <ul class="how">
          <li><Icon name="device" /><div><b>Adı numarasından gelir</b><p>Cihazın etiketindeki numara ağ adının sonundadır: 7 numaralı cihaz burda-007 ağını açar.</p></div></li>
          <li><Icon name="lock" /><div><b>Şifresi cihaza özeldir</b><p>Kurulurken üretilir ve değişmez. Öğrenci ve öğretmen uygulamalarına kendiliğinden iner.</p></div></li>
          <li><Icon name="shield" /><div><b>Okul ağı gerekmez</b><p>Cihaz internetsiz çalışır, öğrenci listesi taşımaz. Yoklamayı telefon kendi internetiyle gönderir.</p></div></li>
        </ul>
      </section>
    </template>
  </div>
</template>

<style scoped>
.row{color:inherit;text-decoration:none}
.how{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:22px}
.how .i{color:var(--brand)}
.how b{display:block;margin:8px 0 3px;font-weight:800}
.how p{font-size:14px;font-weight:500;color:var(--muted)}
@media (max-width:1300px){
  .how{grid-template-columns:minmax(0,1fr);gap:18px}
  .how li{display:flex;gap:14px}
  .how b{margin-top:0}
}
@media (max-width:360px){
  .row .disc{display:none}
}
</style>
