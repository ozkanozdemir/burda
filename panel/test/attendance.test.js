// Yoklama kuralları (attendance.js) ve biçimler (format.js): `npm test`.
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { classify, eventView, missingLabel, phase, phaseWord, rowWord, taken } from '../src/attendance.js';
import { dayLabel, errorText, initials, leftText, lessonCode, lessonMeta, lessonName, maskNo, relDay } from '../src/format.js';

const at = (s) => Date.parse(`${s}+03:00`);
const start = at('2026-12-30T10:15:00');
const end = at('2026-12-30T12:05:00');
const live = at('2026-12-30T10:34:00');
const event = (o = {}) => ({ id: 'e', courseId: 'bm305', startAt: start, endAt: end, roster: ['s-1', 's-2', 's-3', 'n-20260000777'], deviceIds: ['esp-1'], ...o });
const enrollments = [
  { id: 's-1', name: 'Zeynep Ak', no: '20230000001' },
  { id: 's-2', name: 'Çağla Er', no: '20230000002' },
  { id: 's-3', name: 'Cem Ay', no: '20230000003' },
];
const rec = (id, o = {}) => ({ id, deviceTime: start - 60_000, phoneKeyId: `k-${id}`, ...o });
const view = (o = {}, now = live) => eventView({ event: event(o.event), enrollments, attendance: [], issued: [], requests: [], ...o, ...(o.event ? { event: event(o.event) } : {}) }, now);

test('kayıt yokken söz: yoklama alınmadan Gelmedi denmez', () => {
  const none = view({ event: { deviceIds: [] } });
  assert.equal(none.held, false);
  assert.deepEqual(none.rows.map((r) => r.status), [null, null, null, null]);
  assert.equal(none.missing.length, 4);
  assert.equal(missingLabel(none, 'live'), 'Henüz yok');
  assert.equal(missingLabel(none, 'done'), 'Kayıt yok');
  // Tek elle kayıt yoklamayı alınmış sayar.
  const one = view({ event: { deviceIds: [] }, attendance: [rec('s-1', { deviceTime: null, source: 'manual', status: 'present', reason: 'Cihaz sorunu' })] });
  assert.equal(one.held, true);
  assert.equal(missingLabel(one, 'done'), 'Gelmedi');
  assert.equal(one.manual, 1);
});

test('yolda: kaydı olmayanlardan çok olamaz, 48 saatte biter, kimin olduğu bilinmez', () => {
  const v = view({ attendance: [rec('s-1')], issued: ['k-s-1', 'x', 'y', 'z', 'q'] });
  assert.equal(v.waiting, 3);
  assert.equal(v.absent, 0);
  assert.equal(missingLabel(v, 'done'), 'Kayıt yok');
  assert.equal(rowWord(v, v.missing[0], 'live').text, 'Kayıt yok');
  assert.equal(view({ issued: ['x'] }, end + 49 * 3600_000).waiting, 0);
});

test('durum: geç sınırı, listede yok, derse eklenen, mazeretli oran dışında', () => {
  assert.equal(classify(rec('s-1', { deviceTime: start + 15 * 60_000 }), event(), true), 'present');
  assert.equal(classify(rec('s-1', { deviceTime: start + 15 * 60_000 + 1 }), event(), true), 'late');
  assert.equal(classify(rec('u-1'), event(), false), 'unlisted');
  assert.equal(classify(rec('u-1', { listed: true }), event(), false), 'present');
  const v = view({ attendance: [rec('s-1'), rec('s-2', { status: 'excused', reason: 'Belgeli mazeret' }), rec('u-1', { name: 'Ali Öz', listed: true }), rec('u-2', { name: 'Su Er' })] });
  assert.equal(v.total, 5);
  assert.equal(v.came, 2);
  assert.equal(v.unlisted, 1);
  assert.equal(v.rate, 2 / 4);
});

test('adlar: Türkçe sıra, adı olmayan öğrencinin numarası kimliğinden', () => {
  const v = view();
  assert.deepEqual(v.missing.map((r) => r.name), ['Adı yok', 'Cem Ay', 'Çağla Er', 'Zeynep Ak']);
  assert.equal(v.missing[0].no, '20260000777');
});

test('elle Gelmedi kesindir, başlamamış ve iptal derste söz yazılmaz', () => {
  const v = view({ attendance: [rec('s-1', { status: 'absent', reason: 'Diğer' })] });
  assert.deepEqual(rowWord(v, v.rows.find((r) => r.sid === 's-1'), 'live'), { text: 'Gelmedi', tone: 'bad' });
  assert.equal(rowWord(v, v.rows.find((r) => r.sid === 's-2'), 'soon'), null);
  assert.deepEqual(rowWord(v, v.rows.find((r) => r.sid === 's-2'), 'live'), { text: 'Henüz yok', tone: '' });
});

test('istekler: açık olan önce, eskisi üstte', () => {
  const v = view({ requests: [{ id: 's-1', status: 'closed', createdAt: 1 }, { id: 's-2', status: 'open', createdAt: 9 }, { id: 's-3', status: 'open', createdAt: 5 }] });
  assert.deepEqual(v.requests.map((q) => q.sid), ['s-3', 's-2', 's-1']);
  assert.equal(v.requests[0].name, 'Cem Ay');
});

test('oturumun hâli', () => {
  assert.equal(phase(event(), start - 11 * 60_000), 'soon');
  assert.equal(phase(event(), start - 10 * 60_000), 'live');
  assert.equal(phase(event(), end), 'done');
  assert.equal(phase(event({ status: 'cancelled' }), live), 'cancelled');
  assert.equal(phaseWord(event({ deviceIds: [] }), live).text, 'Yüklenmedi');
  assert.equal(phaseWord(event({ status: 'closed', untaken: true }), end).text, 'Alınmadı');
  assert.deepEqual(phaseWord(event({ deviceIds: [] }), end), { text: 'Bitti', tone: '' });
  assert.equal(phaseWord(event({ status: 'closed', untaken: true, counts: { present: 1, late: 0, excused: 0 } }), end).text, 'Bitti');
  assert.equal(taken(event({ status: 'closed' })), true);
});

test('biçimler', () => {
  assert.equal(initials('Dr. Öğr. Üyesi Murat Kaya'), 'MK');
  assert.equal(initials('ışıl'), 'I');
  assert.equal(initials('s-22'), 'S');
  assert.equal(initials(''), '');
  assert.equal(maskNo('20230001045'), '2023•••045');
  assert.equal(maskNo('1234567'), '1234567');
  assert.equal(dayLabel(start), 'Çarşamba, 30 Aralık');
  assert.equal(relDay(start, live), 'Bugün');
  assert.equal(relDay(at('2026-12-31T00:30:00'), at('2026-12-30T23:50:00')), 'Yarın');
  assert.equal(relDay(at('2027-01-04T10:00:00'), live), 'Pazartesi');
  assert.equal(relDay(at('2027-01-06T10:00:00'), live), '6 Ocak');
  assert.equal(leftText(61_000), '2 dk');
  assert.equal(leftText(80 * 60_000), '1 sa 20 dk');
  assert.equal(lessonName({ title: 'Nesnelerin İnterneti · telafi' }), 'Nesnelerin İnterneti');
  assert.equal(lessonCode({ courseId: 'bm305-2027-bahar', termId: '2027-bahar' }), 'BM305');
  assert.equal(lessonCode({ courseId: 'tur-101-2027-bahar', termId: '2027-bahar', code: 'TÜR 101' }), 'TÜR 101');
  assert.equal(lessonMeta({ ...event(), roomId: 'B204', kind: 'makeup' }), 'BM305 · B204 · 10:15–12:05 · telafi');
  assert.equal(errorText({ code: 'permission-denied' }), 'Bu işlem için yetkin yok.');
  assert.match(errorText({ code: 'unavailable' }), /İnternete ulaşılamadı/);
});
