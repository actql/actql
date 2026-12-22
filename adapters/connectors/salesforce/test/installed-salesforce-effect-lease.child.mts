import assert from 'node:assert/strict';
import {createPrivateKey, createPublicKey, sign} from 'node:crypto';
import {realpathSync} from 'node:fs';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {setTimeout as delay} from 'node:timers/promises';
import {openSalesforceValuesHost} from './installed-salesforce-effect.fixture.mjs';
import {loadSalesforceValuesInWorker, type effectProgram} from './installed-salesforce-provider.fixture.mjs';
import {localSqliteCombinedFormat} from '../../../store-local/local-sqlite-format.generated.mjs';

export type LeaseFixtureInput = {
  installation: Parameters<typeof loadSalesforceValuesInWorker>[0];
  document: ReturnType<typeof effectProgram>;
  keys: {host: string; reviewer: string};
  leaseMs: number;
  checkpointTtlMs: number;
};

const {installation, document, keys, leaseMs, checkpointTtlMs} =
  await new Promise<LeaseFixtureInput>(resolve => process.once('message', resolve));

const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
const journalPath = join(realpathSync(installation.root), 'host', stateDirectory, journalDatabaseFile);
const execute = DatabaseSync.prototype.exec;
DatabaseSync.prototype.exec = function(sql) {
  const result = execute.call(this, sql);
  if (sql === 'COMMIT' && this.location('main') === journalPath &&
      this.prepare('SELECT 1 FROM actql_records WHERE namespace = ?')
        .get('client_effect_row_receipt')) {
    // The first provider response and its receipt are durable. Stop the
    // process before the next row can dispatch or Host shutdown can clean up.
    process.exit(77);
  }
  return result;
};

const keyPair = (wire: string) => {
  const privateKey = createPrivateKey(wire);
  return {privateKey, publicKey: createPublicKey(privateKey)};
};
const reviewer = keyPair(keys.reviewer);
const {client} = await openSalesforceValuesHost(loadSalesforceValuesInWorker(installation),
  {host: keyPair(keys.host), reviewer}, {https: true, leaseMs, checkpointTtlMs});
const run = await client.startSource(JSON.stringify(document), {
  format: 'json', submissionRef: client.newSubmission({nonce: 'partial-effect-lease'}),
});
process.send!(run.ref);
const deadline = performance.now() + 10_000;
let checkpoint: Awaited<ReturnType<typeof client.checkpoints>>['items'][number] | undefined;
while (performance.now() < deadline) {
  [checkpoint] = (await client.checkpoints()).items;
  if (checkpoint !== undefined) break;
  await delay(25);
}
assert(checkpoint, JSON.stringify(await run.status()));
assert.equal(checkpoint.kind, 'effect_set');
const approval = await client.resolveCheckpoints([{checkpoint, decision: 'approved'}], {
  signer: {keyId: 'reviewer', reviewerId: 'reviewer', authorityScopeCid: run.ref.authorityScopeCid,
    sign: bytes => sign(null, bytes, reviewer.privateKey)},
});
assert.equal(approval.results[0]?.status, 'committed');
const state = await run.wait({signal: AbortSignal.timeout(10_000)});
throw new Error(`Expected a process stop after the first receipt, reached ${state.status}`);
