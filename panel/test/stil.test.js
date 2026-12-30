// Kullanılan her renk değişkeni tanımlı mı? Tanımsız var(--x) sessizce saydam çizilir.
import assert from 'node:assert/strict';
import { readdirSync, readFileSync } from 'node:fs';
import { test } from 'node:test';

const src = new URL('../src/', import.meta.url);
const files = readdirSync(src, { recursive: true }).filter((f) => /\.(css|vue|js)$/.test(f));
const all = files.map((f) => [f, readFileSync(new URL(f, src), 'utf8')]);

test('her CSS değişkeni tanımlı', () => {
  const defined = new Set(all.flatMap(([, s]) => [...s.matchAll(/(--[a-z0-9-]+)['"]?\s*:/g)].map((m) => m[1])));
  const missing = all.flatMap(([f, s]) => [...s.matchAll(/var\((--[a-z0-9-]+)\)/g)].filter((m) => !defined.has(m[1])).map((m) => `${f}: ${m[1]}`));
  assert.deepEqual(missing, []);
});

test('her ikon sprite içinde', () => {
  const html = readFileSync(new URL('../index.html', import.meta.url), 'utf8');
  const names = all.flatMap(([f, s]) => [...s.matchAll(/<Icon name="([a-z]+)"/g)].map((m) => [f, m[1]]));
  assert.deepEqual(names.filter(([, n]) => !html.includes(`id="i-${n}"`)), []);
});
