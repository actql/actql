import assert from 'node:assert/strict';
import test from 'node:test';
import {retainInstalledHostInitializationFailure} from './installed-host-cleanup.mjs';

test('initialization observes the captured control acknowledgement once', async () => {
  let closeCalls = 0, observationReads = 0;
  const observed = Object.freeze({get pending() {
    assert.equal(this, observed);
    observationReads++;
    return false;
  }});
  const control = {close() {
    assert.equal(this, control);
    closeCalls++;
    return observed;
  }};
  const primary = new Error('OriginalPreparationFailed');
  const retaining = retainInstalledHostInitializationFailure(primary, {initialControl: control});
  control.close = () => {assert.fail('Do not replace the captured original');};
  const failure = await retaining;
  assert.equal(failure.primaryFailure, primary);
  assert.deepEqual(failure.cleanupHandle.status(), {pending: false, owners: [], errors: []});
  assert.deepEqual(await failure.cleanupHandle.retry(), {pending: false, owners: [], errors: []});
  assert.equal(closeCalls, 1);
  assert.equal(observationReads, 1);
});

test('initialization keeps the original control until it explicitly confirms return', async () => {
  const primary = new Error('OriginalPreparationFailed');
  let reads = 0, closes = 0, observation;
  const control = {get close() {
    reads++;
    return async function () {assert.equal(this, control); closes++; return observation;};
  }};
  const failure = await retainInstalledHostInitializationFailure(primary, {initialControl: control});
  assert.equal(failure.primaryFailure, primary);
  const {status, retry} = failure.cleanupHandle;
  Object.defineProperty(control, 'close', {value() {assert.fail('Replacement control');}});
  function assertPending() {
    const pending = status();
    assert.deepEqual(pending.owners, ['initial-control']);
    assert.equal(pending.errors.at(-1).error.message, 'InstalledHostInitialControlCleanupPending');
  }
  assertPending();
  for (observation of [{}, {pending: true}, {pending: null}, {pending: 0}]) {
    await retry();
    assertPending();
  }
  observation = {pending: false};
  assert.equal((await retry()).pending, false);
  await retry();
  assert.equal(reads, 1);
  assert.equal(closes, 6);
});

test('initialization captures original control close before a preceding child await', async () => {
  let enter, release, pending = true, originals = 0, replacements = 0;
  const entered = new Promise(resolve => {enter = resolve;});
  const child = new Promise(resolve => {release = resolve;});
  const primary = Object.freeze(Object.assign(new Error('OriginalPreparationFailed'), {
    cleanupHandle: {status: () => ({pending: false}), async retry() {enter(); await child;}},
  }));
  const control = {close() {assert.equal(this, control); originals++; return {pending};}};
  const retaining = retainInstalledHostInitializationFailure(primary, {initialControl: control});
  await entered;
  assert.equal(originals, 0);
  control.close = () => {replacements++; return {pending: false};};
  release();
  const failure = await retaining;
  assert.equal(failure.primaryFailure, primary);
  assert.equal(originals, 1); assert.equal(replacements, 0);
  assert.equal(failure.cleanupHandle.status().pending, true);
  assert.deepEqual(failure.cleanupHandle.status().owners, ['initial-control']);
  pending = false; await failure.cleanupHandle.retry();
  assert.equal(originals, 2); assert.equal(replacements, 0);
  assert.equal(failure.cleanupHandle.status().pending, false);
});

test('initialization retains an unobserved throwing control getter for retry', async () => {
  let readable = false, reads = 0, closes = 0;
  const originalError = new Error('OriginalControlGetterPending');
  const control = {get close() {
    reads++;
    if (!readable) throw originalError;
    return function () {assert.equal(this, control); closes++; return {pending: false};};
  }};
  const primary = Object.freeze(new Error('OriginalPreparationFailed'));
  const failure = await retainInstalledHostInitializationFailure(primary, {initialControl: control});
  assert.equal(failure.primaryFailure, primary);
  assert.equal(failure.cleanupHandle.status().pending, true);
  assert.equal(failure.cleanupHandle.status().errors.at(-1).error, originalError);
  readable = true; await failure.cleanupHandle.retry();
  assert.equal(failure.cleanupHandle.status().pending, false);
  assert.equal(closes, 1); assert.ok(reads >= 2);
});

test('throwing initialization cleanup getters retain the already acquired control holding', async () => {
  let readable = false, pending = true, retries = 0, closes = 0;
  const child = {status: () => ({pending, errors: []}), retry() {retries++;}};
  const original = Object.freeze({get cleanupHandle() {
    if (!readable) throw new Error('OriginalCleanupGetterPending');
    return child;
  }, get primaryFailure() {throw new Error('OriginalDiagnosticGetter');}});
  const control = {close() {closes++; return {pending: false};}};
  const failure = await retainInstalledHostInitializationFailure(original, {initialControl: control});
  assert.equal(failure.primaryFailure, original);
  assert.equal(failure.cleanupHandle.status().pending, true);
  assert.equal(closes, 0);
  readable = true; await failure.cleanupHandle.retry();
  assert.equal(failure.cleanupHandle.status().pending, true);
  assert.equal(retries, 1); assert.equal(closes, 0);
  pending = false; await failure.cleanupHandle.retry();
  assert.equal(failure.cleanupHandle.status().pending, false);
  assert.equal(retries, 2); assert.equal(closes, 1);
});

test('a successfully absent original cleanup cannot be replaced to acknowledge its pending duty', async () => {
  let closes = 0;
  const original = {cleanupHandle: undefined, cleanupPending: true};
  const control = {close() {closes++; return {pending: false};}};
  const failure = await retainInstalledHostInitializationFailure(original, {initialControl: control});
  original.cleanupHandle = {status: () => ({pending: false}), retry() {
    assert.fail('Do not use a replacement cleanup owner');
  }};
  await failure.cleanupHandle.retry();
  assert.equal(failure.cleanupHandle.status().pending, true);
  assert.equal(closes, 0);
});

test('completed initialization retains its original diagnostics through control cleanup', async () => {
  const diagnostic = Object.freeze({owner: 'original-child', error: new Error('OriginalCloseFailure')});
  const original = Object.freeze({cleanupPending: false, cleanupErrors: [diagnostic]});
  const failure = await retainInstalledHostInitializationFailure(original,
    {initialControl: {close: () => ({pending: false})}});
  assert.equal(failure.cleanupHandle.status().pending, false);
  assert.equal(failure.cleanupHandle.status().errors[0], diagnostic);
});

test('initialization preserves child-first control custody through the same retry', async () => {
  let pending = true, childRetries = 0, controlCloses = 0;
  const child = {status: () => ({pending}), retry() {childRetries++;}};
  const primary = Object.freeze(Object.assign(new Error('OriginalPreparationFailed'),
    {cleanupHandle: child, cleanupPending: true}));
  const control = {close() {controlCloses++; return {pending: false};}};
  const failure = await retainInstalledHostInitializationFailure(primary, {initialControl: control});
  assert.equal(failure.primaryFailure, primary); assert.equal(controlCloses, 0);
  assert.equal(failure.cleanupHandle.status().pending, true);
  pending = false; await failure.cleanupHandle.retry();
  assert.equal(controlCloses, 1); assert.equal(childRetries, 2);
  assert.equal(failure.cleanupHandle.status().pending, false);
  await failure.cleanupHandle.retry(); assert.equal(controlCloses, 1);
});

test('initialization keeps control while the retained Journal has not returned', async () => {
  let pending = true, closes = 0, observation;
  const control = {close() {closes++; return observation;}};
  const journal = await retainInstalledHostInitializationFailure(new Error('OriginalFailure'),
    {journal: {close() {if (pending) throw new Error('JournalReturnPending');}}});
  const failure = await retainInstalledHostInitializationFailure(journal, {initialControl: control});
  assert.equal(closes, 0);
  pending = false; observation = {pending: true};
  await failure.cleanupHandle.retry();
  assert.equal(closes, 1); assert.equal(failure.cleanupHandle.status().pending, true);
  observation = {pending: false}; await failure.cleanupHandle.retry();
  assert.equal(closes, 2); assert.equal(failure.cleanupHandle.status().pending, false);
});


test('pending initialization keeps bounded first and latest original phase diagnostics', async () => {
  let sequence = 0, pending = true;
  const failures = [];
  const control = {close() {
    if (!pending) return {pending: false};
    const failure = new Error(`OriginalControlClose${++sequence}`);
    failures.push(failure); throw failure;
  }};
  const primary = Object.freeze(new Error('OriginalPreparationFailure'));
  const failure = await retainInstalledHostInitializationFailure(primary, {initialControl: control});
  for (let retry = 0; retry < 8; retry++) await failure.cleanupHandle.retry();
  assert.equal(failure.primaryFailure, primary);
  assert.equal(failure.cleanupHandle.status().pending, true);
  assert.deepEqual(failure.cleanupHandle.status().errors.map(item => item.error),
    [failures[0], failures.at(-1)]);
  pending = false; await failure.cleanupHandle.retry();
  assert.equal(failure.cleanupHandle.status().pending, false);
  assert.deepEqual(failure.cleanupHandle.status().errors.map(item => item.error),
    [failures[0], failures.at(-1)]);
});
