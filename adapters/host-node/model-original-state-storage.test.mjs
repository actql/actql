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

async function fixture(t, current) {
  const state = await mkdtemp(join(tmpdir(), 'actql-model-state-storage-'));
  t.after(() => rm(state, {recursive: true, force: true}));
  await createPrivateEvidenceKey(state);
  const key = await loadPrivateEvidenceKey(state);
  const evidence = openContinuationEvidence({stateDirectory: state,
    ...key, contractControl: runtimeCore(moon).publicationControl,
    preparation: () => current,
    isTerminalRunOutcome: runtime.runOutcomeTerminal});
  t.after(() => evidence.close());
  return {state, evidence, ledgerPath: id => join(state, 'attempts', `${id}.json`)};
}

test('Original Model state role stays held through retryable sibling cleanup failure', async t => {
  const f = await fixture(t, {status: 'run_created', runStatus: 'cancelled'});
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
