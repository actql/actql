// Real original Core selection and encrypted Store; synthetic physical amounts
// are not a normal profile, complete funding, Provider send or public M1 PASS.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {mkdir, mkdtemp, open, readFile, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {currentResourceFixture} from './model-current-resource.fixture.mjs';
import {openContinuationEvidence} from './fixtures/retired-continuation-evidence.fixture.mjs';

const version = 'actql-local-continuation-retention/0.1';
const unavailable = {code: 'InferOriginalMetadataAcquisitionUnavailable'};
const sha = wire => `sha256:${createHash('sha256').update(wire).digest('hex')}`;
async function fixture(t) {
  const state = await mkdtemp(join(tmpdir(), 'actql-c-original-state-save-'));
  await mkdir(join(state, 'attempts'));
  const control = runtimeCore(moon).publicationControl;
  const original = await currentResourceFixture(moon, control, 'meta', {
    storeBootstrap: {maxWireBytes: 4096, maxDirectoryEntries: 128},
    metadataAcquisition: {metadata: {maxWireBytes: 1024, maxLedgerEntries: 8},
      directory: {maxWireBytes: 1024, maxDirectoryEntries: 8},
      retainedBytes: 7000n, workspaceBytes: 3000n},
  });
  const park = original.operation.parkOriginalResources();
  const acquisition = original.operation.originalMetadataAcquisition(park);
  const key = Buffer.alloc(32, 7);
  const keyId = sha(key);
  const ledger = {version, prepare_attempt_id: 'model-meta',
    request_cid: original.runDefinition.identity, key_id: keyId, holdings: []};
  const path = join(state, 'attempts', 'model-meta.json');
  const before = Buffer.from(JSON.stringify(ledger));
  await writeFile(path, before);
  const evidence = openContinuationEvidence({stateDirectory: state,
    key, keyId, contractControl: control,
    preparation: () => ({status: 'run_created', runStatus: 'needs_reconciliation'}),
    isTerminalRunOutcome: () => false});
  let successful = false;
  t.after(async () => {
    await evidence.close();
    assert.equal(original.sends(), 0);
    // The Core remains parked without a real journal invalidation receipt.
    // Delete only successful tests' synthetic Store/metadata after FD cleanup.
    if (successful) await rm(state, {recursive: true});
    else console.error('Preserved original state save diagnostic: ' + state);
  });
  return {...original, state, path, before, evidence, acquisition, park,
    done() { successful = true; }};
}

test('selected metadata write keeps same failed FD and retries close only', async t => {
  const f = await fixture(t);
  const probe = await open(f.path, 'r');
  const prototype = Object.getPrototypeOf(probe), write = prototype.writeFile;
  await probe.close();
  let original, close, deny = true, attempts = 0, failure;
  prototype.writeFile = function(data, ...args) {
    if (original === undefined && Buffer.isBuffer(data) && data.includes(Buffer.from(version))) {
      original = this; close = this.close;
      this.close = async function() {
        assert.strictEqual(this, original); attempts++;
        if (deny) return false;
        return Reflect.apply(close, this, []);
      };
    }
    return Reflect.apply(write, this, [data, ...args]);
  };
  try {
    await assert.rejects(f.evidence.holdOriginalModelState('model-meta',
      f.runDefinition.identity, 'null', f.acquisition), error => {
      failure = error;
      return error.code === 'ContinuationWriteCleanupPending' && error.cleanupHandle.status().pending;
    });
    assert.ok(original.fd >= 0);
    assert.equal(attempts, 1);
    await assert.rejects(f.evidence.openOriginalModelState('model-meta', f.acquisition), error => error === failure);
    assert.equal(attempts, 1);
    await assert.rejects(f.evidence.close(), error => error === failure);
    assert.equal(attempts, 2);
    assert.deepEqual(await readFile(f.path), f.before);
    deny = false;
    await f.evidence.close();
    assert.equal(original.fd, -1);
    assert.equal(failure.cleanupHandle.status().pending, false);
    assert.equal(attempts, 3);
    await f.evidence.close();
    assert.equal(attempts, 3);
    assert.deepEqual(await readFile(f.path), f.before);
    f.done();
  } finally {
    prototype.writeFile = write;
    deny = false;
    if (failure?.cleanupHandle.status().pending) await failure.cleanupHandle.retry();
    else if (original?.fd >= 0) await Reflect.apply(close, original, []);
  }
});
