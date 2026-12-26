import test from 'node:test';
import assert from 'node:assert/strict';
import {fileURLToPath} from 'node:url';
import {sourceEvidenceOriginalAccess} from '../connectors/duckdb/node/source-evidence-original.mjs';
import {authorizeLocalDatabase, revokeLocalDatabase} from '../connectors/duckdb/node/session.mjs';
import {createPublicationValidationControls} from '../host-common/runtime-publication-validation-control.mjs';

test('typed validation always cancels its tracked continuation after finish or failed start',async()=>{
  const program = {}, captured = {}, handle = {}, seen = [];
  const bindingQuantum = 37;
  const limits = {maxWireBytes: 8192, maxNodes: 32, maxDepth: 8};
  const ok = value => ({$tag: 1, _0: value});
  let failure;
  const control = createPublicationValidationControls({
    strategyPublicationWorkQuantum: () => bindingQuantum,
    clientProgramPrepareChainValidation(original) {
      assert.equal(original, program);
      return ok(handle);
    },
    clientProgramStartValidation(value) {
      assert.equal(value, handle);
      if (failure) throw failure;
      seen.push('start');
      return ok(value);
    },
    clientProgramAdvanceValidation(value, quantum) {
      assert.equal(value, handle);
      assert.equal(quantum, bindingQuantum);
      return ok([true, 1]);
    },
    clientProgramFinishValidation(value) {
      assert.equal(value, handle);
      seen.push('finish');
      return ok(undefined);
    },
    clientProgramCancelValidation(value) {
      assert.equal(value, handle);
      seen.push('cancel');
    },
  }, {
    capturedComputationPreparations: new WeakMap([[captured, {program}]]),
    token: value => value,
    issuanceLimits: value => value,
  });
  const run = () => control.effectFreeChainValid({}, {}, [], [], {}, {}, captured, limits);
  assert.equal(await run(), true);
  assert.deepEqual(seen, ['start', 'finish', 'cancel']);
  failure = new Error('foreign');
  await assert.rejects(run(), error => error === failure);
  assert.deepEqual(seen, ['start', 'finish', 'cancel', 'cancel']);
});

test('Store publication validation rechecks currentness after each yield and cancels before rejection', async () => {
  const handle = {}, events = [];
  const bindingQuantum = 53;
  const closed = new Error('Store closed');
  const ok = value => ({$tag: 1, _0: value});
  let advances = 0, current = true;
  const control = createPublicationValidationControls({
    strategyPublicationWorkQuantum: () => bindingQuantum,
    clientStoreBeginOriginalCommitValidation() {
      events.push('begin');
      return ok(handle);
    },
    clientStoreAdvanceOriginalValidation(value, quantum) {
      assert.strictEqual(value, handle);
      assert.equal(quantum, bindingQuantum);
      events.push('advance');
      if (++advances === 2) setImmediate(() => {current = false;});
      return ok([advances > 2, 1]);
    },
    clientStoreFinishOriginalValidation() {assert.fail('closed Store cannot finish validation');},
    clientStoreCancelOriginalValidation(value) {
      assert.strictEqual(value, handle);
      events.push('cancel');
    },
  }, {
    capturedComputationPreparations: new WeakMap(),
    token: value => value,
  });
  const validating = control.effectFreeStoredCommitValid({}, {}, [], [], [], [], [], [], {}, {}, {}, {}, {}, {}, () => {
    events.push('current');
    if (!current) throw closed;
  });
  await assert.rejects(validating, error => error === closed);
  assert.deepEqual(events, ['current', 'begin', 'current', 'advance', 'current', 'advance', 'current', 'cancel']);
});

test('DuckDB original evidence transfer retains the same issuer value and rejects pending or retired access', async t => {
  const original = {}, capture = {}, seen = [];
  const sourceRef = 'connector://fixture/main/records';
  const options = {context: {}, identity: {}, logicalInput: {}, authorityScopeCid: 'authority',
    effectiveDataPolicyCid: 'policy'};
  let live = true, complete;
  class Failure extends Error {constructor(code) {super(code); this.code = code;}}
  const grant = await authorizeLocalDatabase(fileURLToPath(import.meta.url), {sourceRef, authorization: {
    authorize() {
      seen.push(sourceRef);
      return new Promise(resolve => {complete = () => resolve({action: 'dispatch'});});
    },
  }});
  t.after(() => revokeLocalDatabase(grant));
  const access = sourceEvidenceOriginalAccess(grant,
    () => {if (!live) throw new Failure('ClosedSourceCapture');},
    () => capture, held => {assert.equal(held, capture); return sourceRef;},
    (held, context, identity, logicalInput, authorityScopeCid, effectiveDataPolicyCid) => {
      assert.equal(held, capture);
      assert.equal(context, options.context);
      assert.equal(identity, options.identity);
      assert.equal(logicalInput, options.logicalInput);
      assert.equal(authorityScopeCid, options.authorityScopeCid);
      assert.equal(effectiveDataPolicyCid, options.effectiveDataPolicyCid);
      return {$tag: 1, _0: original};
    },
    () => assert.fail('Original evidence does not request a wire form'));
  const preparing = access.prepare(options);
  assert.equal(access.pending(), true);
  assert.throws(() => access.retire(), {code: 'SourceEvidencePending'});
  assert.throws(() => access.take(), {code: 'SourceEvidenceUnavailable'});
  await assert.rejects(access.prepare(options), {code: 'SourceEvidencePending'});
  complete(); await preparing;
  assert.equal(access.pending(), false);
  assert.equal(access.take(), original);
  assert.throws(() => access.take(), {code: 'SourceEvidenceUnavailable'});
  const next = access.prepare(options);
  live = false; complete();
  await assert.rejects(next, {code: 'ClosedSourceCapture'});
  assert.throws(() => access.take(), {code: 'ClosedSourceCapture'});
  // No successful physical retirement was inferred from the failed prepare.
  live = true;
  const retained = access.prepare(options); complete(); await retained;
  access.retire();
  assert.throws(() => access.take(), {code: 'SourceEvidenceUnavailable'});
  assert.equal(seen.length, 3);
});
