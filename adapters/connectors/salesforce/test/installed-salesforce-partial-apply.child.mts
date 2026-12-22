import assert from 'node:assert/strict';
import {createPrivateKey, createPublicKey, sign} from 'node:crypto';
import {setTimeout as delay} from 'node:timers/promises';
import {openSalesforceValuesHost} from './installed-salesforce-effect.fixture.mjs';
import {loadSalesforceValuesInWorker, type effectProgram} from './installed-salesforce-provider.fixture.mjs';

export type PartialApplyInput = {
  installation: Parameters<typeof loadSalesforceValuesInWorker>[0];
  document: ReturnType<typeof effectProgram>;
  keys: {host: string; reviewer: string};
  leaseMs: number;
  https?: boolean;
  checkpointTtlMs?: number;
};

const {installation, document, keys, leaseMs, https, checkpointTtlMs} = await new Promise<PartialApplyInput>(resolve =>
  process.once('message', resolve));
const keyPair = (wire: string) => {
  const privateKey = createPrivateKey(wire);
  return {privateKey, publicKey: createPublicKey(privateKey)};
};
const reviewer = keyPair(keys.reviewer);
const host = await openSalesforceValuesHost(loadSalesforceValuesInWorker(installation),
  {host: keyPair(keys.host), reviewer}, {leaseMs, https, checkpointTtlMs, beforeRecoveredDispatch(memberIndex, rowIndex) {
    if (memberIndex !== 0 || rowIndex !== 1) return;
    // The first dispatch already stored its outcome. Stop before the
    // next dispatch can take a claim, with no normal Host cleanup.
    host.verifyDatabases();
    process.exit(77);
  }});
const run = await host.start(document, 'partial-resume');
const deadline = performance.now() + 8_000;
let checkpoint: Awaited<ReturnType<typeof host.client.checkpoints>>['items'][number] | undefined;
while (performance.now() < deadline) {
  [checkpoint] = (await host.client.checkpoints()).items;
  if (checkpoint !== undefined) break;
  await delay(25);
}
assert.equal(checkpoint?.kind, 'effect_set');
process.send!({ref: run.ref, checkpointExpiresAt: checkpoint.expiresAt});
const answer = await host.client.resolveCheckpoints([{checkpoint, decision: 'approved'}], {
  signer: {keyId: 'reviewer', reviewerId: 'reviewer', authorityScopeCid: run.ref.authorityScopeCid,
    sign: bytes => sign(null, bytes, reviewer.privateKey)},
});
assert.equal(answer.results[0]?.status, 'committed');
await run.wait({signal: AbortSignal.timeout(8_000)});
throw new Error('Salesforce partial apply fixture reached wait completion');
