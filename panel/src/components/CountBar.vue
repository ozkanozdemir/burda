<script setup>
// "16 / 24 geldi" ve altında kimin nerede olduğunu gösteren çubuk (uygulamadaki LiveCard). dark: koyu kahraman kartta,
// iri rakam ve sayılı lejantla; beyaz kartta lejant listenin süzgeçleridir.
import { computed, ref, watch } from 'vue';

const props = defineProps({ view: { type: Object, required: true }, p: { type: String, required: true }, dark: Boolean });
const done = computed(() => props.p === 'done');
const parts = computed(() => {
  const v = props.view;
  return [
    { k: 'ok', label: 'Burda', n: v.present },
    { k: 'late', label: 'Geç', n: v.late },
    { k: 'exc', label: 'Mazeretli', n: v.excused },
    { k: 'way', label: 'Yolda', n: v.waiting },
    done.value ? { k: 'bad', label: 'Gelmedi', n: v.absent } : { k: 'none', label: 'Henüz yok', n: v.absent },
  ];
});
const filled = computed(() => parts.value.filter((x) => x.n > 0));
// Burda ve gelmeyen hep yazar; ötekiler ancak varsa.
const legend = computed(() => parts.value.filter((x, i) => x.n > 0 || i === 0 || i === 4));
const label = computed(() => `${props.view.total} öğrenciden ${props.view.came} kişi geldi. ${filled.value.map((x) => `${x.label} ${x.n}`).join(', ')}`);

// Sayı artınca aşağıdan yuvarlanır; ilk yüklemede ve azalınca yuvarlanmaz.
const roll = ref(false);
watch(
  () => props.view.came,
  (v, o) => (roll.value = v > o),
);
</script>

<template>
  <div :class="['cb', { dark }]" role="img" :aria-label="label">
    <p class="cnt num"><span class="win"><b :key="view.came" :class="{ roll }">{{ view.came }}</b></span><i>/ {{ view.total }}</i><span>geldi</span></p>
    <div class="bar"><i v-for="x in filled" :key="x.k" :class="x.k" :style="{ flexGrow: x.n }" /></div>
    <ul v-if="dark" class="leg num">
      <li v-for="x in legend" :key="x.k"><b><i :class="x.k" />{{ x.n }}</b>{{ x.label }}</li>
    </ul>
  </div>
</template>

<style scoped>
.cnt{display:flex;align-items:baseline;gap:10px;font-weight:800;letter-spacing:-.02em}
.cnt b{display:block;font-variant-numeric:normal;font-size:64px;font-weight:800;letter-spacing:-.055em;line-height:1}
.cnt i{font-style:normal;font-size:26px;letter-spacing:-.04em;color:var(--muted)}
.cnt > span:last-child{font-size:17px;font-weight:700}
.win{overflow:hidden;padding-right:.04em}
.roll{animation:roll .6s var(--ease)}
@keyframes roll{from{transform:translateY(100%)}}
.bar{display:flex;gap:2px;height:12px;margin-top:14px;border-radius:999px;background:#E8EDF4;overflow:hidden}
/* tek kişilik dilim de görünür: her dilim önce 7px alır, kalan yer sayıya göre bölünür */
.bar i{flex:0 0 7px;transition:flex-grow .8s var(--ease)}
.ok{background:var(--ok-fill)}
.late{background:var(--warn-fill)}
.exc{background:var(--ctl)}
.way{background:var(--stripe-hot)}
.bad{background:var(--bad)}
.dark .cnt{gap:12px}
.dark .cnt b{font-size:104px}
.dark .cnt i{font-size:34px;color:var(--dark-muted)}
.dark .cnt > span:last-child{font-size:20px}
.dark .bar{height:16px;margin-top:16px;background:var(--dark-line)}
.dark .ok{background:var(--ok)}
.dark .late{background:var(--warn)}
.dark .exc{background:var(--dark-none)}
.dark .bad{background:var(--dark-bad)}
.leg{display:flex;flex-wrap:wrap;gap:12px 28px;margin-top:16px;font-size:13px;font-weight:600;color:var(--dark-muted)}
.leg b{display:flex;align-items:center;gap:7px;font-size:20px;font-weight:800;line-height:1.25;color:#fff}
.leg i{width:11px;height:11px;border-radius:3.5px}
.leg .none{box-shadow:inset 0 0 0 1.5px var(--dark-none)}
@media (max-width:760px){
  .cnt b{font-size:56px}
  .dark .cnt b{font-size:88px}
  .leg{gap:12px 20px}
}
</style>
