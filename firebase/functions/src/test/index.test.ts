// Dağıtım ayarları. Ayrı dosya: index.js yüklenince initializeApp çağırır.
import assert from 'node:assert/strict';
import { it } from 'node:test';

it('summarize hata alınca yeniden çağrılır', async () => {
  process.env.GCLOUD_PROJECT ??= 'demo-burda';
  const { summarize } = await import('../index.js');
  assert.equal((summarize as unknown as { __endpoint: { eventTrigger: { retry: boolean } } }).__endpoint.eventTrigger.retry, true);
});
