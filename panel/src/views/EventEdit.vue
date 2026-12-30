<script setup>
// Oturumu düzenle ve Yeni etkinlik (PROJE.md §3.5): tek oturumun saatini ya da sınıfını değiştirir ya da nedenli iptal eder
// (isteğe bağlı telafiyle); Yeni etkinlik dersin listesiyle tek seferlik telafi ya da ek oturum açar. Dersin haftalık
// saatine dokunmaz. Yazmayı editEvent Function'ı yapar; buradaki denetimler onun kurallarının aynısıdır (schedule.ts).
import { computed, nextTick, onBeforeUnmount, onUnmounted, reactive, ref, watch } from 'vue';
import { onBeforeRouteLeave, useRoute, useRouter } from 'vue-router';
import Field from '../components/Field.vue';
import Icon from '../components/Icon.vue';
import PageHead from '../components/PageHead.vue';
import Seg from '../components/Seg.vue';
import Skel from '../components/Skel.vue';
import StateCard from '../components/StateCard.vue';
import { cancelText, openAt } from '../attendance.js';
import { addEvent, cancelEvent, moveEvent, watchCourseEvents, watchCourses, watchEventsBetween, watchRooms, watchTerms } from '../data.js';
import { dayLabel, editError, errorText, holidayNames, isoDay, lessonCode, lessonName, localParts, minutesText, ms, range, shortDate, time } from '../format.js';
import { session } from '../session.js';
import { ask, now, toast } from '../ui.js';
import { useEvent } from '../useEvent.js';

const route = useRoute();
const router = useRouter();
const DAY = 86_400_000;
const at = (date, hm) => Date.parse(`${date}T${hm}:00+03:00`);
const addDays = (iso, n) => new Date(Date.parse(`${iso}T00:00:00Z`) + n * DAY).toISOString().slice(0, 10);
const weekday = (iso) => (new Date(`${iso}T00:00:00Z`).getUTCDay() + 6) % 7; // 0 = Pazartesi
const mins = (hm) => Number(hm.slice(0, 2)) * 60 + Number(hm.slice(3));
const hhmm = (m) => `${String(Math.floor(m / 60)).padStart(2, '0')}:${String(m % 60).padStart(2, '0')}`;

// ---------- veri ----------
const eventId = ref(null); // null: yeni etkinlik
const adding = computed(() => !eventId.value);
const { event, view, error: eventError, gone, retry } = useEvent(eventId);
const courses = ref(null); // null: henüz gelmedi. watchCourses yalnız yönetebildiği dersleri verir.
const rooms = ref(null);
const terms = ref(null);
const sessions = ref(null); // dersin bütün oturumları
const around = ref(null); // seçilen günün görebildiği oturumları
let offs = [];
let offSessions = null;
let offAround = null;
const failed = reactive({}); // hangi liste neden gelmedi
/** Yetki yoksa liste boştur; sunucuya ulaşılamazsa bilinmez, hata yazar. Veri sonradan gelirse hata kendiliğinden kalkar. */
function follow(name, list, watchList) {
  failed[name] = '';
  return watchList(
    (v) => ((list.value = v), (failed[name] = '')),
    (e) => (/permission-denied/.test(e.code) ? (list.value ??= []) : (failed[name] = errorText(e, 'Dersler yüklenemedi'))),
  );
}
function load() {
  offs.forEach((f) => f());
  offs = [follow('courses', courses, watchCourses), follow('rooms', rooms, watchRooms), follow('terms', terms, watchTerms)];
}
function loadSessions() {
  offSessions?.();
  offSessions = null;
  sessions.value = null;
  failed.sessions = '';
  const id = courseId.value;
  if (id) offSessions = follow('sessions', sessions, (ok, no) => watchCourseEvents(id, ok, no));
}
/** Tekrar dene: her şey baştan okunur, yazılanlar kalır. */
function reload() {
  ready.value = false;
  retry();
  load();
  loadSessions();
}
load();
onUnmounted(() => {
  offs.forEach((f) => f());
  offSessions?.();
  offAround?.();
});

// ---------- form ----------
const blank = () => ({ date: '', start: '', end: '', roomId: '', dur: 110 });
/** main: oturumun yeni yeri (taşıma, yeni etkinlik). makeup: iptalle birlikte açılan telafi. */
const form = reactive({ mode: 'move', courseId: '', why: '', other: '', withMakeup: false, main: blank(), makeup: blank() });
const touched = reactive({ date: false, time: false, room: false, course: false });
const base = ref(null); // oturumun şimdiki yeri
const tried = ref(false);
const saving = ref(false);
const saveError = ref('');
const saved = ref(false);
const ready = ref(false); // form bir kez açıldıktan sonra ders değişirken kapanmaz
// İki adres aynı bileşendir (iptal edilmiş oturumdan Yeni etkinlik'e geçince); her adreste form baştan başlar.
watch(
  () => route.fullPath,
  () => {
    if (!['event-new', 'event-edit'].includes(route.name)) return;
    eventId.value = route.params.id ?? null;
    Object.assign(form, { mode: 'move', courseId: String(route.query.ders ?? ''), why: '', other: '', withMakeup: false, main: blank(), makeup: blank() });
    Object.assign(touched, { date: false, time: false, room: false, course: false });
    base.value = null;
    saveError.value = '';
    tried.value = saving.value = saved.value = ready.value = false;
  },
  { immediate: true },
);
const REASONS = ['Bölüm toplantısı', 'Öğretmen izinli', 'Öğretmen hasta', 'Resmî tatil'];

const loadError = computed(() => eventError.value || Object.values(failed).find(Boolean) || '');
// Olmayan belgede de kurallar yetki hatası verir; ikisi ayrılamaz.
const missing = computed(() => !adding.value && (gone.value || eventError.value === errorText({ code: 'permission-denied' })));
const locked = computed(() => {
  const e = event.value;
  if (!e || adding.value) return null;
  if (e.status === 'cancelled') return 'cancelled';
  if (!['planned', 'open'].includes(e.status)) return 'closed';
  return view.value?.rows.some((r) => r.att) ? 'taken' : null;
});
/** Yoklaması açılan oturum taşınmaz (öğrenci makbuz alıyor olabilir), kaydı yoksa iptal edilebilir. */
const movable = computed(() => event.value?.status === 'planned' && openAt(event.value) > now.value);
const mode = computed(() => (adding.value ? 'add' : movable.value ? form.mode : 'cancel'));
const w = computed(() => (mode.value === 'cancel' ? form.makeup : form.main));
const picking = computed(() => mode.value !== 'cancel' || form.withMakeup); // gün ve saat alanları açık mı

const courseId = computed(() => (adding.value ? form.courseId : event.value?.courseId) ?? '');
const course = computed(() => courses.value?.find((c) => c.id === courseId.value) ?? null);
const termOf = (c) => terms.value?.find((t) => t.id === c?.termId) ?? null;
/** Bitmemiş dönemlerin dersleri; hepsi bittiyse hepsi. Adresteki ders her zaman vardır. */
const options = computed(() => {
  const all = courses.value ?? [];
  const going = all.filter((c) => c.id === route.query.ders || !(termOf(c)?.endDate < isoDay(now.value)));
  return going.length ? going : all;
});
const manyTerms = computed(() => new Set(options.value.map((c) => c.termId)).size > 1);
const roomName = (id) => rooms.value?.find((r) => r.id === id)?.code ?? id ?? '';
const students = computed(() => (adding.value ? course.value?.activeCount : event.value?.roster?.length) ?? null);

watch(courseId, loadSessions, { immediate: true });
// Yeni etkinlikte ilk ders: içinde bulunulan dönemin ilk dersi.
watch([options, terms], () => {
  if (!adding.value || !terms.value || !options.value.length || options.value.some((c) => c.id === form.courseId)) return;
  const today = isoDay(now.value);
  form.courseId = (options.value.find((c) => termOf(c)?.startDate <= today && termOf(c)?.endDate >= today) ?? options.value[0]).id;
});
/** Oturumun yeri okundu ya da başka yerde değişti: dokunulmamış alan yenilenir. Başlangıç ve bitiş birlikte sayılır, süre bozulmaz. */
function place() {
  const e = event.value;
  if (!e || adding.value || saving.value || saved.value) return; // kaydederken gelen kendi değişikliğimizdir
  const [a, b] = [localParts(e.startAt), localParts(e.endAt)];
  const next = { date: a.date, start: a.time, end: b.time, roomId: e.roomId ?? '' };
  const was = base.value;
  const same = (...keys) => !was || keys.every((k) => form.main[k] === was[k]);
  if (was && Object.keys(next).every((k) => next[k] === was[k])) return;
  if (same('date')) form.main.date = next.date;
  if (same('start', 'end')) Object.assign(form.main, { start: next.start, end: next.end, dur: mins(next.end) - mins(next.start) });
  if (same('roomId')) form.main.roomId = next.roomId;
  base.value = next;
  if (was) toast('Bu oturum az önce başka yerde değişti, sayfa yenilendi.', { tone: 'info' });
}
watch(event, place);

const holidays = computed(() => holidayNames(terms.value));
/** Dersin iptal edilmemiş, kesişen oturumu (düzenlenen oturumun kendisi hariç). */
const clash = (a, b) => sessions.value?.find((s) => s.id !== eventId.value && s.status !== 'cancelled' && ms(s.startAt) < b && a < ms(s.endAt));
/** Verilen günden sonraki ilk uygun gün: tatil, hafta sonu ve dersin kendi oturumu değil. */
function freeDay(from, start, end) {
  const weekend = sessions.value.some((s) => s.kind === 'regular' && weekday(isoDay(s.startAt)) > 4);
  for (let i = 1; i < 60; i++) {
    const d = addDays(from, i);
    if (!holidays.value.has(d) && (weekend || weekday(d) < 5) && !clash(at(d, start), at(d, end))) return d;
  }
  return addDays(from, 1);
}
// Elle değiştirilmemiş alanlar dersten (yeni etkinlik) ya da oturumun kendisinden (telafi) gelir.
watch([course, sessions, terms, base], () => {
  if (!sessions.value || !terms.value) return;
  const c = course.value;
  const slot = c?.schedule?.[0];
  const src = adding.value ? { start: '10:00', end: '11:50', ...slot, roomId: slot?.roomId || c?.roomId || '' } : base.value;
  if (!src || (adding.value && !c)) return;
  const x = adding.value ? form.main : form.makeup;
  if (!touched.time) Object.assign(x, { start: src.start, end: src.end, dur: Math.max(5, mins(src.end) - mins(src.start)) });
  if (!touched.room) x.roomId = src.roomId;
  if (!touched.date) x.date = freeDay([isoDay(now.value), adding.value ? '' : src.date].sort().at(-1), x.start || src.start, x.end || src.end);
});

/** Başlangıç değişince ders aynı uzunlukta kalır. */
function setStart(v) {
  touched.time = true;
  w.value.start = v;
  if (v) w.value.end = hhmm(Math.min(23 * 60 + 59, mins(v) + w.value.dur));
}
function setEnd(v) {
  touched.time = true;
  w.value.end = v;
  if (v && w.value.start && mins(v) > mins(w.value.start)) w.value.dur = mins(v) - mins(w.value.start);
}

// ---------- seçilen gün: çakışma ve doluluk ----------
const goodDate = computed(() => /^20\d\d-\d\d-\d\d$/.test(w.value.date));
watch(
  () => (picking.value && goodDate.value ? w.value.date : ''),
  (d) => {
    offAround?.();
    offAround = null;
    around.value = null;
    if (d) offAround = watchEventsBetween(at(d, '00:00'), at(d, '00:00') + DAY, (v) => (around.value = v), () => {});
  },
);
const slot = computed(() => {
  const x = w.value;
  if (!goodDate.value || !x.start || !x.end) return null;
  return { a: at(x.date, x.start), b: at(x.date, x.end) };
});
const others = computed(() => (around.value ?? []).filter((e) => e.id !== eventId.value && e.status !== 'cancelled'));
const teachers = computed(() => course.value?.instructorUids ?? event.value?.instructorUids ?? []);
const mine = computed(() => teachers.value.includes(session.user.uid));
const inRoom = computed(() => others.value.filter((e) => w.value.roomId && e.roomId === w.value.roomId));
const withTeacher = computed(() => others.value.filter((e) => (e.instructorUids ?? []).some((u) => teachers.value.includes(u))));
const hits = (list) => (slot.value ? list.filter((e) => ms(e.startAt) < slot.value.b && slot.value.a < ms(e.endAt)) : []);

/** Günün çizelgesi: sınıfın bütün dersleri yalnız kurum yöneticisinde bilinir, ötekilerde satır çizilmez. */
const tracks = computed(() => {
  if (!around.value || !slot.value || slot.value.b <= slot.value.a) return null;
  const rows = [{ label: mine.value ? 'Derslerin' : 'Öğretmen', items: withTeacher.value }];
  if (session.instAdmin && w.value.roomId) rows.push({ label: roomName(w.value.roomId), items: inRoom.value });
  const hour = (t) => (t - at(w.value.date, '00:00')) / 3600_000;
  const all = rows.flatMap((r) => r.items).flatMap((e) => [hour(ms(e.startAt)), hour(ms(e.endAt))]);
  const lo = Math.floor(Math.min(8, hour(slot.value.a), ...all));
  const hi = Math.min(24, Math.ceil(Math.max(18, hour(slot.value.b), ...all)));
  const box = (a, b) => ({ left: `${((hour(a) - lo) / (hi - lo)) * 100}%`, width: `${((Math.min(24, hour(b)) - hour(a)) / (hi - lo)) * 100}%` });
  return {
    pick: box(slot.value.a, slot.value.b),
    bad: hits(rows.flatMap((r) => r.items)).length > 0,
    ticks: Array.from({ length: Math.floor((hi - lo) / 2) + 1 }, (_, i) => ({ h: lo + i * 2, left: `${((i * 2) / (hi - lo)) * 100}%` })),
    rows: rows.map((r) => ({ label: r.label, items: r.items.map((e) => ({ id: e.id, style: box(ms(e.startAt), ms(e.endAt)), text: lessonCode(e), full: `${lessonCode(e)} ${range(e)} ${roomName(e.roomId)}` })) })),
  };
});

// ---------- denetim ----------
const reason = computed(() => form.other.trim() || form.why);
const changed = computed(() => !!base.value && ['date', 'start', 'end', 'roomId'].some((k) => form.main[k] !== base.value[k]));
const empty = computed(() => {
  const e = {};
  if (mode.value === 'add' && !form.courseId) e.course = 'Dersi seç.';
  if (mode.value === 'cancel' && !reason.value) e.why = 'Nedeni seç ya da yaz.';
  if (!picking.value) return e;
  if (!w.value.date) e.date = 'Tarihi seç.';
  if (!w.value.start) e.start = 'Başlangıcı yaz.';
  if (!w.value.end) e.end = 'Bitişi yaz.';
  return e;
});
const wrong = computed(() => {
  const e = {};
  if (!picking.value || (mode.value === 'move' && !changed.value)) return e;
  const { date, start, end } = w.value;
  const today = isoDay(now.value);
  if (date && date < today) e.date = 'Geçmiş bir gün seçilemez.';
  else if (date && date > addDays(today, 400)) e.date = 'En çok bir yıl ilerisi seçilebilir.';
  else if (slot.value && slot.value.a <= now.value) e.start = 'Bu saat geçti.';
  if (start && end && mins(end) <= mins(start)) e.end = 'Bitiş başlangıçtan sonra olmalı.';
  else if (start && end && mins(end) - mins(start) > 480) e.end = 'Bir oturum en çok 8 saat sürer.';
  if (Object.keys(e).length || !slot.value) return e;
  const hit = clash(slot.value.a, slot.value.b);
  // Telafinin kimliği ders, gün ve başlangıçtan oluşur: iptal edilmiş ya da taşınmış olanın yerine ikincisi açılamaz.
  const same = mode.value !== 'move' && sessions.value?.find((s) => s.id === `${courseId.value}-telafi-${date}-${start.replace(':', '')}`);
  if (hit) e.slot = `Dersin ${shortDate(isoDay(hit.startAt))} ${range(hit)} oturumuyla çakışıyor. Başka bir gün ya da saat seç.`;
  else if (same) e.slot = `Bu saatte daha önce açılıp ${same.status === 'cancelled' ? 'iptal edilen' : 'taşınan'} bir telafi var. Başlangıcı birkaç dakika değiştir.`;
  return e;
});
const err = (k) => wrong.value[k] ?? (tried.value ? empty.value[k] : '') ?? '';
/** Kaydı engellemeyen uyarılar. */
const warnings = computed(() => {
  const out = [];
  if (!picking.value || !slot.value || wrong.value.date || wrong.value.slot) return out;
  const { date, roomId } = w.value;
  const day = shortDate(date);
  const name = holidays.value.get(date);
  if (name) out.push([name === 'Tatil' ? `${day} tatil` : `${day} tatil (${name})`, 'Haftalık dersler o gün yapılmaz, bu oturum yine de açılır.']);
  const term = termOf(course.value);
  if (term && (date < term.startDate || date > term.endDate)) out.push(['Dönemin dışında bir gün', `${term.name}: ${shortDate(term.startDate)} – ${shortDate(term.endDate)}.`]);
  const say = (e) => `${lessonName(e)}, ${range(e)}`;
  const full = hits(inRoom.value);
  if (full.length) out.push([`${roomName(roomId)} o saatte dolu`, `${full.map(say).join('. ')}.`]);
  const busy = hits(withTeacher.value).filter((e) => e.courseId !== courseId.value && !full.includes(e));
  if (busy.length) out.push([mine.value ? 'Aynı saatte başka dersin var' : 'Öğretmenin aynı saatte başka dersi var', `${busy.map((e) => `${say(e)}, ${roomName(e.roomId)}`).join('. ')}.`]);
  const cap = rooms.value?.find((r) => r.id === roomId)?.capacity;
  if (cap && students.value > cap) out.push([`${roomName(roomId)} bu derse küçük`, `Sınıf ${cap} kişilik, listede ${students.value} öğrenci var.`]);
  return out;
});

// ---------- önizleme ----------
const placeOf = (x) => ({ day: x.date && !Number.isNaN(at(x.date, '12:00')) ? dayLabel(at(x.date, '12:00')) : 'Gün seçilmedi', hours: x.start && x.end ? `${x.start}–${x.end}` : 'Saat seçilmedi', room: roomName(x.roomId) });
const was = computed(() => (base.value ? placeOf(base.value) : null));
const next = computed(() => (picking.value && (mode.value !== 'move' || changed.value) ? placeOf(w.value) : null));
/** Dersin dönemdeki oturum sayısı ve ondan çıkan devamsızlık hakkı (summarize.ts summaryFrom ile aynı): önce, sonra. */
const effect = computed(() => {
  if (!sessions.value || !courseId.value) return null;
  const a = sessions.value.filter((s) => s.status !== 'cancelled').length;
  const b = a + (mode.value === 'add' ? 1 : mode.value === 'cancel' ? (form.withMakeup ? 0 : -1) : 0);
  const right = (n) => Math.floor((n * (session.instDoc?.absenceLimitPct ?? 30)) / 100);
  return { a, b, ra: right(a), rb: right(b) };
});
const title = computed(() => (adding.value ? 'Yeni etkinlik' : 'Oturumu düzenle'));
const goLabel = computed(() => (saving.value ? 'Kaydediliyor' : mode.value === 'add' ? 'Etkinliği oluştur' : mode.value === 'move' ? 'Değişikliği kaydet' : form.withMakeup ? 'İptal et, telafi ekle' : 'Oturumu iptal et'));
const sub = computed(() => {
  const e = event.value;
  return e ? `${course.value?.code ?? lessonCode(e)} · ${lessonName(e)}` : '\u00a0';
});

// ---------- kaydet ----------
const formEl = ref(null);
const dirty = computed(() => !saved.value && !locked.value && (adding.value ? Object.values(touched).some(Boolean) : changed.value || !!reason.value || form.withMakeup));
const back = computed(() => (eventId.value && !missing.value ? { to: `/oturum/${eventId.value}`, label: 'Oturum' } : route.query.ders ? { to: `/dersler/${route.query.ders}`, label: 'Ders' } : { to: '/etkinlikler', label: 'Etkinlikler' }));
let left = false; // kaydederken başka sayfaya geçildi: geç gelen cevap geri çekmez
onUnmounted(() => (left = true));
/** Gelinen sayfaya tarayıcının geri adımıyla, yoksa verilen adrese. */
function leave(to) {
  if (left) return;
  const from = String(window.history.state?.back ?? '').split('?')[0];
  if (from === to) router.back();
  else router.replace(to);
}
async function save() {
  if (saving.value) return;
  tried.value = true;
  saveError.value = '';
  if (Object.keys(empty.value).length || Object.keys(wrong.value).length) {
    await nextTick();
    (formEl.value.querySelector('[aria-invalid="true"]') ?? formEl.value.querySelector('[data-bad]'))?.focus();
    return;
  }
  const id = eventId.value;
  const kind = mode.value;
  const x = w.value;
  const body = { date: x.date, start: x.start, end: x.end, roomId: x.roomId || null };
  if (kind === 'move' && !changed.value) return;
  const to = next.value; // kaydedince oturum listesi tazelenir, önizleme bir sonraki uygun güne kayar
  const makeup = form.withMakeup;
  if (kind === 'cancel') {
    const text = `${was.value.day}, ${was.value.hours} dersi iptal olur ve geri alınamaz.${makeup ? ` Telafi: ${to.day}, ${to.hours}.` : ''}`;
    if (!(await ask({ title: 'Oturum iptal edilsin mi?', text, yes: 'İptal et', danger: true }))) return;
  }
  saving.value = true;
  try {
    if (kind === 'add') {
      const r = await addEvent(form.courseId, body);
      saved.value = true;
      toast(`Etkinlik açıldı: ${to.day}, ${body.start}`, { action: { label: 'Aç', run: () => router.push(`/oturum/${r.eventId}`) } });
      if (route.query.ders) leave(`/dersler/${route.query.ders}`);
      else if (!left) router.replace({ path: '/etkinlikler', query: { hafta: addDays(body.date, -weekday(body.date)), gun: body.date } });
    } else if (kind === 'move') {
      await moveEvent(id, body);
      saved.value = true;
      toast(`Oturum değişti: ${[to.day, to.hours, to.room].filter(Boolean).join(', ')}`);
      leave(`/oturum/${id}`);
    } else {
      const r = await cancelEvent(id, reason.value, makeup ? body : null);
      saved.value = true;
      toast(r.makeupId ? `Oturum iptal edildi. Telafi: ${to.day}, ${body.start}` : 'Oturum iptal edildi', r.makeupId ? { action: { label: 'Telafiyi aç', run: () => router.push(`/oturum/${r.makeupId}`) } } : {});
      leave(`/oturum/${id}`);
    }
  } catch (e) {
    saveError.value = editError(e);
    if (left) toast(`${course.value?.code ?? 'Oturum'}: ${saveError.value}`, { tone: 'bad' });
    await nextTick();
    document.getElementById('save-error')?.scrollIntoView({ block: 'nearest' });
  } finally {
    saving.value = false;
    place();
  }
}
onBeforeRouteLeave(async () => saving.value || !dirty.value || (await ask({ title: 'Değişiklikler kaydedilmedi', text: 'Bu sayfadan çıkarsan yazdıkların silinir.', yes: 'Çık', no: 'Sayfada kal', danger: true })));
const onUnload = (e) => dirty.value && e.preventDefault();
addEventListener('beforeunload', onUnload);
onBeforeUnmount(() => removeEventListener('beforeunload', onUnload));

watch(
  [eventId, courses, rooms, terms, sessions, view],
  () => {
    if (courses.value && rooms.value && terms.value && (adding.value ? !courses.value.length || sessions.value : view.value && sessions.value)) ready.value = true;
  },
  { immediate: true },
);
const LOCKED = {
  cancelled: 'Bu oturum iptal edilmiş',
  closed: 'Bu oturumun yoklaması kapandı',
  taken: 'Bu oturumda yoklama alındı',
};
</script>

<template>
  <PageHead :title="title" :sub="adding ? 'Telafi ya da ek oturum, tek sefer' : sub" :back="back" />

  <StateCard v-if="missing" icon="cal" title="Bu oturum yok ya da yetkin yok" text="Bağlantı eski olabilir ya da ders başka bir öğretmenindir."><RouterLink class="btn blue sm" to="/etkinlikler">Etkinliklere dön</RouterLink></StateCard>
  <StateCard v-else-if="loadError" error :title="adding ? 'Dersler yüklenemedi' : 'Oturum yüklenemedi'" :text="loadError" :retry="reload" />
  <div v-else-if="!ready" class="formgrid"><Skel :rows="4" title /><Skel :h="320" /></div>

  <StateCard v-else-if="adding && !courses.length" icon="book" title="Yönettiğin ders yok" text="Etkinlik bir dersin öğrenci listesiyle açılır. Yöneticin seni bir dersin öğretmeni yapınca buradan telafi ya da ek oturum açabilirsin." />
  <StateCard v-else-if="locked" :icon="locked === 'cancelled' ? 'cal' : 'lock'" :title="LOCKED[locked]" :text="locked === 'cancelled' ? [cancelText(event) && `Neden: ${cancelText(event)}.`, 'İptal geri alınamaz.', event.makeupId ? 'Telafisi açıldı.' : 'Yerine yeni bir etkinlik açabilirsin.'].filter(Boolean).join(' ') : 'Saati ve sınıfı değişmez, iptal edilemez. Yanlış kaydı yoklama listesinden düzelt.'">
    <template v-if="locked === 'cancelled'">
      <RouterLink v-if="event.makeupId" class="btn blue sm" :to="`/oturum/${event.makeupId}`">Telafiye git</RouterLink>
      <RouterLink v-else class="btn blue sm" :to="`/etkinlikler/yeni?ders=${event.courseId}`">Yeni etkinlik</RouterLink>
    </template>
    <RouterLink v-else class="btn blue sm" :to="`/oturum/${eventId}`">Yoklama listesine git</RouterLink>
  </StateCard>

  <form v-else ref="formEl" class="formgrid" novalidate @submit.prevent="save">
    <div class="card form">
      <Field v-if="adding" label="Ders" :error="err('course')" v-slot="f" :help="course ? `${students == null ? 'Öğrenci listesi' : `${students} öğrencinin listesi`} dersten gelir. Haftalık dersler programdan kendiliğinden oluşur.` : ''">
        <div :class="['inp', { bad: err('course') }]">
          <Icon name="book" />
          <select :id="f.id" v-model="form.courseId" v-bind="f.aria" @change="touched.course = true">
            <option v-for="c in options" :key="c.id" :value="c.id">{{ c.code }} · {{ c.name }}{{ manyTerms && termOf(c) ? ` (${termOf(c).name})` : '' }}</option>
          </select>
        </div>
      </Field>
      <div v-else>
        <Seg v-if="movable" v-model="form.mode" flat label="Ne değişecek" :items="[{ v: 'move', label: 'Saat ya da sınıf' }, { v: 'cancel', label: 'İptal' }]" />
        <p v-else class="box"><Icon name="lock" /><span>Yoklama {{ time(openAt(event)) }} itibarıyla açıldı, saat ve sınıf artık değişmez.<small>Henüz kayıt yok, oturum iptal edilebilir.</small></span></p>
        <p v-if="movable" class="help">Yalnız bu oturum değişir, dersin haftalık saati aynı kalır.</p>
      </div>

      <template v-if="mode === 'cancel'">
        <Field label="Neden" help="Öğrenciler bu nedeni uygulamada görür." :error="err('why')" v-slot="f">
          <div class="picks" role="group" aria-label="Hazır nedenler">
            <button v-for="r in REASONS" :key="r" type="button" class="pick" :aria-pressed="!form.other.trim() && form.why === r" @click="((form.why = r), (form.other = ''))">{{ r }}</button>
          </div>
          <div :class="['inp', { bad: err('why') }]"><Icon name="pen" /><input :id="f.id" v-model="form.other" v-bind="f.aria" maxlength="80" autocomplete="off" placeholder="Ya da kendin yaz"></div>
        </Field>
        <label class="opt mk">
          <span><b>Telafi ekle</b><small>Aynı öğrenci listesiyle, tek sefer</small></span>
          <input v-model="form.withMakeup" type="checkbox" role="switch" class="tg">
        </label>
      </template>

      <template v-if="picking">
        <div class="when">
          <Field :label="mode === 'cancel' ? 'Telafinin günü' : 'Tarih'" :error="err('date')" v-slot="f">
            <div :class="['inp', { bad: err('date') }]"><Icon name="cal" /><input :id="f.id" v-model="w.date" v-bind="f.aria" type="date" class="num" :min="isoDay(now)" required @input="touched.date = true"></div>
          </Field>
          <Field label="Başlangıç" :error="err('start')" v-slot="f">
            <div :class="['inp', { bad: err('start') }]"><Icon name="clock" /><input :id="f.id" :value="w.start" v-bind="f.aria" type="time" class="num" required @input="setStart($event.target.value)"></div>
          </Field>
          <Field label="Bitiş" :error="err('end')" v-slot="f" :help="w.start && w.end ? minutesText(mins(w.end) - mins(w.start)) : ''">
            <div :class="['inp', { bad: err('end') }]"><Icon name="clock" /><input :id="f.id" :value="w.end" v-bind="f.aria" type="time" class="num" required @input="setEnd($event.target.value)"></div>
          </Field>
        </div>
        <p v-if="err('slot')" class="box bad" role="alert" tabindex="-1" data-bad><Icon name="alert" />{{ err('slot') }}</p>

        <figure v-if="tracks" class="day">
          <figcaption>{{ placeOf(w).day }}<span v-if="!tracks.rows.some((r) => r.items.length)">{{ mine ? 'O gün başka dersin yok' : 'O gün başka dersi yok' }}</span></figcaption>
          <div class="plan">
            <template v-for="r in tracks.rows" :key="r.label">
              <b class="cut">{{ r.label }}</b>
              <ul class="tr"><li v-for="e in r.items" :key="e.id" class="num" :style="e.style" :title="e.full"><span class="sr">{{ e.full }}</span><span aria-hidden="true">{{ e.text }}</span></li></ul>
            </template>
            <div class="over" aria-hidden="true"><i :class="{ bad: tracks.bad || wrong.slot }" :style="tracks.pick" /></div>
            <div class="ticks num" aria-hidden="true"><span v-for="t in tracks.ticks" :key="t.h" :style="{ left: t.left }">{{ String(t.h).padStart(2, '0') }}</span></div>
          </div>
        </figure>

        <Field label="Sınıf" v-slot="f" :help="course?.roomId ? `Dersin sınıfı ${roomName(course.roomId)}.${session.instAdmin ? '' : ' Başka öğretmenlerin dersleri burada görünmez, sınıfın boş olduğunu bölümünden doğrula.'}` : ''">
          <div class="inp">
            <Icon name="door" />
            <select :id="f.id" v-model="w.roomId" v-bind="f.aria" @change="touched.room = true">
              <option v-if="!w.roomId" value="">Sınıf seçilmedi</option>
              <option v-for="r in rooms" :key="r.id" :value="r.id">{{ r.code ?? r.id }}{{ r.capacity ? ` · ${r.capacity} kişilik` : '' }}</option>
            </select>
          </div>
        </Field>
        <div v-if="warnings.length" class="warns" role="status">
          <div v-for="[t, x] in warnings" :key="t" class="box warn"><Icon name="alert" /><div>{{ t }}<p>{{ x }}</p></div></div>
        </div>
      </template>
    </div>

    <aside class="dcard stick" aria-label="Ne değişecek">
      <div v-if="was" :class="['slot', { off: mode === 'cancel', now: !next && mode !== 'cancel' }]">
        <small>{{ mode === 'cancel' ? 'İptal' : next ? 'Eski' : 'Şimdi' }}</small>
        <b>{{ was.day }}</b><span class="num">{{ was.hours }}<template v-if="was.room"> · {{ was.room }}</template></span>
      </div>
      <p v-if="mode === 'cancel' && reason" class="txt">{{ reason }}</p>
      <Icon v-if="was && next" name="arrow" class="to" />
      <div v-if="next" class="slot now">
        <small v-if="mode !== 'move'">{{ mode === 'add' ? 'Yeni oturum' : 'Telafi' }}</small><small v-else>Yeni</small>
        <b>{{ next.day }}</b><span class="num">{{ next.hours }}<template v-if="next.room"> · {{ next.room }}</template></span>
      </div>
      <p v-else-if="mode === 'move'" class="txt">Henüz bir şey değişmedi. Yeni günü, saati ya da sınıfı seç.</p>

      <template v-if="effect && mode !== 'move'">
        <hr>
        <div class="facts num">
          <div><b class="big">{{ effect.a === effect.b ? effect.b : `${effect.a} → ${effect.b}` }}</b><small>oturum, bu dönem</small></div>
          <div><b class="big">{{ effect.ra === effect.rb ? effect.rb : `${effect.ra} → ${effect.rb}` }}</b><small>devamsızlık hakkı</small></div>
        </div>
      </template>
      <template v-if="mode !== 'move' || next">
        <hr>
        <ul class="says">
          <li v-if="students !== 0"><Icon name="bell" /><span>{{ students == null ? 'Öğrenciler' : `${students} öğrenci` }} {{ mode === 'add' ? 'yeni oturumu' : mode === 'move' ? 'yeni saati' : form.withMakeup ? 'iptali, nedenini ve telafiyi' : 'iptali ve nedenini' }} uygulamadaki Bildirimler ekranında görür. Telefona ayrıca bildirim gitmez.</span></li>
          <li v-if="next"><Icon name="device" /><span>{{ mode === 'move' && event.deviceIds?.length ? 'Ders cihaza yüklenmişti, yeni saatte yeniden yüklenmesi gerekir.' : mine ? 'Dersten önce uygulamadan cihaza yükle.' : 'Öğretmen dersten önce uygulamadan cihaza yükler.' }}</span></li>
          <li v-if="mode === 'move'"><Icon name="check" /><span>Oturum sayısı ve devamsızlık hakkı değişmez.</span></li>
        </ul>
      </template>

      <p v-if="saveError" id="save-error" class="box bad" role="alert"><Icon name="alert" />{{ saveError }}</p>
      <button type="submit" :class="['btn wide', mode === 'cancel' ? 'red' : 'blue']" :disabled="mode === 'move' && !changed" :aria-busy="saving">{{ goLabel }}</button>
      <RouterLink class="cancel" :to="back.to" @click.prevent="leave(back.to)">Vazgeç</RouterLink>
    </aside>
  </form>
</template>

<style scoped>
.when{display:grid;grid-template-columns:minmax(0,1.35fr) repeat(2,minmax(0,1fr));gap:12px}
.picks + .inp{margin-top:10px}
.mk{padding:14px 16px;border-radius:18px;background:var(--soft)}
.warns{display:flex;flex-direction:column;gap:8px}
.box small{display:block;margin-top:2px;font-size:13px;font-weight:600;color:var(--muted)}

/* seçilen günün çizelgesi: satırlar öğretmenin ve sınıfın dersleri, üstlerindeki çerçeve seçilen saat */
.day figcaption{display:flex;flex-wrap:wrap;gap:2px 10px;margin-bottom:8px;font-size:13.5px;font-weight:800}
.day figcaption span{font-weight:600;color:var(--muted)}
.plan{position:relative;display:grid;grid-template-columns:78px minmax(0,1fr);gap:6px 10px;align-items:center;padding-bottom:22px}
.plan > b{font-size:12.5px;font-weight:700;color:var(--muted)}
.tr{position:relative;height:36px;border-radius:12px;background:var(--soft)}
.tr li{position:absolute;top:0;bottom:0;display:grid;place-items:center;overflow:hidden;border-radius:10px;background:#D5DEEA;font-size:12px;font-weight:800;box-shadow:0 0 0 1px #fff}
.tr [aria-hidden]{position:relative;z-index:1}
.over{position:absolute;left:88px;right:0;top:-3px;bottom:19px;pointer-events:none}
.over i{position:absolute;top:0;bottom:0;border-radius:12px;background:rgba(36,102,245,.16);box-shadow:inset 0 0 0 2px var(--brand);transition:left .3s var(--ease),width .3s var(--ease)}
.over i.bad{background:rgba(217,119,6,.16);box-shadow:inset 0 0 0 2px var(--warn-fill)}
.ticks{position:absolute;left:88px;right:0;bottom:0;height:16px;font-size:12px;font-weight:600;color:var(--muted)}
.ticks span{position:absolute;transform:translateX(-50%)}
.ticks span:first-child{transform:none}
.ticks span:last-child{transform:translateX(-100%)}

.dcard{display:flex;flex-direction:column;gap:14px}
.slot small{display:block;font-size:12.5px;font-weight:700;color:var(--dark-muted)}
.slot{color:var(--dark-text)}
.slot b{display:block;font-size:17px;font-weight:800;letter-spacing:-.02em;line-height:1.25}
.slot span{font-weight:700}
.slot.now b{font-size:25px;letter-spacing:-.035em;line-height:1.15}
.slot.now{color:#fff}
.slot.now span{font-size:17px}
.slot.off b{text-decoration:line-through}
.to{transform:rotate(90deg);color:var(--dark-muted)}
.says{display:flex;flex-direction:column;gap:10px;font-size:13.5px;font-weight:600;color:var(--dark-text)}
.says li{display:flex;gap:10px}
.says .i{width:18px;height:18px;margin-top:1px;color:var(--dark-muted)}
.dcard .btn{margin-top:4px}
.cancel{align-self:center;padding:6px 16px;border-radius:999px;font-size:14px;font-weight:700;color:var(--dark-text);text-decoration:none}
.cancel:hover{color:#fff}
@media (max-width:760px){
  .cancel{padding:12px 16px}
  .when{grid-template-columns:repeat(2,minmax(0,1fr))}
  .when > :first-child{grid-column:1/-1}
  .plan{grid-template-columns:62px minmax(0,1fr);gap:6px 8px}
  .over,.ticks{left:70px}
  .tr li{font-size:11px}
}
/* en dar telefonda saat bütün görünsün diye alanın ikonu kalkar */
@media (max-width:359px){
  .when .inp{padding:0 12px}
  .when .inp > .i{display:none}
}
</style>
