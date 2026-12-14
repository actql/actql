import assert from 'node:assert/strict';
import {chmod, mkdtemp, readFile, readdir, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {loadCheckpointRuntime} from './checkpoint-runtime.mjs';
import {openContinuationEvidence} from './fixtures/retired-continuation-evidence.fixture.mjs';
import {createPrivateEvidenceKey, loadPrivateEvidenceKey} from './fixtures/raw-private-evidence-key.fixture.mjs';

const runtime = await loadCheckpointRuntime();
const role = 'original_model_state';
const owner = 'model-state-run';
const requestCid = `sha256:${'2'.repeat(64)}`;
// Independently authored existing document bytes. Storage does not admit a
// Ledger or derive a new token, current cut, response or dispatch grant.
const wire = '["actql-original-ledger-state/0.1",["17","2","3","11","7003","3002"],["17","0","0","0","0","0","0","7003","3002","7003"],["0","0","0"],null,[["0","0","0"],["0","0","0"],["0","0","0"]],"-3",["1","0","0",true,true,false,"reading",true],["-1","0","3","2",true,false,null,null,[false,false,false],null],[["-2","0","7000","3000",true,false,null,null,[false,false,false],null]],[],[]]';

async function fixture(t, {current = {status: 'waiting_checkpoint'}} = {}) {
  const state = await mkdtemp(join(tmpdir(), 'actql-model-state-storage-'));
  t.after(() => rm(state, {recursive: true, force: true}));
  await createPrivateEvidenceKey(state);
  const key = await loadPrivateEvidenceKey(state);
  const observations = {current};
  const open = () => openContinuationEvidence({stateDirectory: state,
    ...key, contractControl: runtimeCore(moon).publicationControl,
    preparation: () => observations.current,
    isTerminalRunOutcome: runtime.runOutcomeTerminal});
  let evidence = open();
  t.after(() => evidence.close());
  return {state, observations, get evidence() { return evidence; },
    async restart() { await evidence.close(); evidence = open(); },
    ledgerPath: id => join(state, 'attempts', `${id}.json`)};
}

test('Original Model state role preserves custody without exact release evidence', async t => {
  const f = await fixture(t);
  const [cid] = await f.evidence.hold(owner, requestCid, [{name: role, wire}]);
  for (const status of ['running', 'waiting_checkpoint', 'resuming',
    'needs_reconciliation', 'succeeded', 'failed', 'cancelled', 'unknown']) {
    f.observations.current = {status: 'run_created', runStatus: status};
    const result = await f.evidence.settle();
    assert.deepEqual(result, {retired: [], pending: []});
    assert.equal((await (await f.evidence.open(owner)).bytes(role, cid)).toString(), wire);
  }
  // Missing observation after restart or an abandoned preparation is not an
  // original Model/token release acknowledgement.
  f.observations.current = undefined;
  await f.evidence.abandon(owner);
  await f.restart();
  assert.deepEqual(await f.evidence.settle(), {retired: [], pending: []});
  assert.equal((await (await f.evidence.open(owner)).bytes(role, cid)).toString(), wire);
});

test('Original Model state role stays held through retryable sibling cleanup failure', async t => {
  const f = await fixture(t, {current: {status: 'run_created', runStatus: 'cancelled'}});
  const [cid] = await f.evidence.hold(owner, requestCid,
    [{name: role, wire}, {name: 'source_capture', wire: '{"rows":[1]}'}]);
  const path = join(f.state, 'private-store', 'physical-holdings');
  await chmod(path, 0o500);
  t.after(() => chmod(path, 0o700).catch(() => {}));
  const failed = await f.evidence.settle();
  assert.equal(failed.retired.length, 0);
  assert.equal(failed.pending.length, 1);
  assert.equal(failed.pending[0].code, 'EACCES');
  const pending = JSON.parse(await readFile(f.ledgerPath(owner), 'utf8'));
  assert.equal(pending.holdings[0].state, 'held');
  assert.equal(pending.holdings[1].state, 'retiring');
  await chmod(path, 0o700);
  const retried = await f.evidence.settle();
  assert.equal(retried.retired.length, 1);
  assert.deepEqual(retried.pending, []);
  assert.equal((await (await f.evidence.open(owner)).bytes(role, cid)).toString(), wire);
  assert.equal((await readdir(path)).length, 1);
});
