import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {parse, type AnyNode, type Identifier} from 'acorn';

// Execute the actual Host closure with explicit service ports. This establishes
// optional capability ordering, not an initialized Host or a physical signature.
const source = readFileSync(new URL('./embedded-local.mjs', import.meta.url), 'utf8');
const tree = parse(source, {ecmaVersion: 'latest', sourceType: 'module'});
let initializer: string | undefined;
function visit(node: unknown) {
  if (node === null || typeof node !== 'object') return;
  const value = node as AnyNode;
  if (value.type === 'VariableDeclarator' && (value.id as Identifier).name === 'answerLocalCheckpoint') {
    assert.equal(initializer, undefined);
    initializer = source.slice(value.init!.start, value.init!.end);
  }
  for (const child of Object.values(value)) {
    if (Array.isArray(child)) child.forEach(visit);
    else if (child !== null && typeof child === 'object') visit(child);
  }
}
visit(tree);
assert.equal(typeof initializer, 'string');
const instantiate = new Function('ports', `
  const {assertProjectRuntime, mode, mockAccount, clientOperationError, preparation,
    runtimeCore, moon, createLocalCheckpointAnswer, checkpoints, store,
    authorityScopeCid, principalId, namespaceId, control, journal, createLocalSigningOriginalReader,
    restoreEffectManagedPreparation, recoverEffectCapture, localSigningRecoveries,
    releaseLocalSigningRecovery} = ports;
  let localCheckpointAnswer, localSigningMetadata;
  return (${initializer});
`);
type FixtureOptions = {reviewer?: boolean; checkpoints?: boolean; currentFailure?: Error};
type Answer = (summary: object, decision: 'approved' | 'rejected', signal?: AbortSignal) =>
  {summary: object; decision: 'approved' | 'rejected'; signal: AbortSignal | undefined};

function fixture({reviewer = true, checkpoints = true, currentFailure}: FixtureOptions = {}) {
  const calls: string[] = [];
  const moon = {}, store = {}, metadata = {}, checkpointOwner = {}, control = {}, journal = {};
  const restoreEffectManagedPreparation = () => assert.fail('unexpected restore');
  const recoverEffectCapture = () => assert.fail('unexpected recovery');
  const releaseLocalSigningRecovery = () => assert.fail('unexpected release');
  const localSigningRecoveries = new Set();
  const loadRunOriginal = () => assert.fail('capability selection does not load a Run');
  const account = Object.freeze(reviewer ? {reviewer: Object.freeze({resource: 'original-reviewer'})} : {});
  const answer: Answer = (summary, decision, signal) => ({summary, decision, signal});
  const selected: Answer = instantiate({mode: 'local', mockAccount: account,
    checkpoints: checkpoints ? checkpointOwner : undefined, store, moon,
    authorityScopeCid: 'original-authority', principalId: 'original-principal', namespaceId: 'original-namespace',
    control, journal, restoreEffectManagedPreparation, recoverEffectCapture, localSigningRecoveries,
    releaseLocalSigningRecovery,
    createLocalSigningOriginalReader(originals: {namespaceId: string; authorityScopeCid: string;
        moon: unknown; journal: unknown; control: unknown; localSigningRecoveries: unknown;
        restoreEffectManagedPreparation: unknown; recoverEffectCapture: unknown; releaseLocalSigningRecovery: unknown}) {
      calls.push('bind-signing-reader');
      assert.equal(originals.namespaceId, 'original-namespace');
      assert.equal(originals.authorityScopeCid, 'original-authority');
      assert.strictEqual(originals.moon, moon);
      assert.strictEqual(originals.control, control);
      assert.strictEqual(originals.journal, journal);
      assert.strictEqual(originals.localSigningRecoveries, localSigningRecoveries);
      assert.strictEqual(originals.restoreEffectManagedPreparation, restoreEffectManagedPreparation);
      assert.strictEqual(originals.recoverEffectCapture, recoverEffectCapture);
      assert.strictEqual(originals.releaseLocalSigningRecovery, releaseLocalSigningRecovery);
      return loadRunOriginal;
    },
    assertProjectRuntime() {calls.push('current'); if (currentFailure) throw currentFailure;},
    clientOperationError: (code: string) => Object.assign(new Error(code), {code}),
    preparation: {assertResultPublicationCurrent() {calls.push('publication-current');}},
    runtimeCore(actual: unknown) {assert.strictEqual(actual, moon); return {localSigningMetadata() {calls.push('metadata'); return metadata;}};},
    createLocalCheckpointAnswer(options: {mockAccount: object; checkpoints: object; store: object;
        metadata: object; loadRunOriginal: unknown}) {
      calls.push('create-answer');
      assert.strictEqual(options.mockAccount, account);
      assert.strictEqual(options.checkpoints, checkpointOwner);
      assert.strictEqual(options.store, store);
      assert.strictEqual(options.metadata, metadata);
      assert.strictEqual(options.loadRunOriginal, loadRunOriginal);
      return answer;
    },
  });
  return {calls, answer: selected};
}
test('Account-only Host refuses explicit checkpoint answer before signing preparation', () => {
  const f = fixture({reviewer: false, checkpoints: false});
  assert.throws(() => f.answer({}, 'approved'), {code: 'CheckpointSignerUnavailable'});
  assert.deepEqual(f.calls, ['current']);
});
test('Checkpoint service cannot substitute for an absent actual Local Reviewer', () => {
  const f = fixture({reviewer: false});
  assert.throws(() => f.answer({}, 'rejected'), {code: 'CheckpointSignerUnavailable'});
  assert.deepEqual(f.calls, ['current']);
});
test('Local checkpoint answer retains the original available signer service', () => {
  const f = fixture(), summary = {}, signal = new AbortController().signal;
  assert.deepEqual(f.answer(summary, 'approved', signal), {summary, decision: 'approved', signal});
  assert.deepEqual(f.answer(summary, 'rejected', signal), {summary, decision: 'rejected', signal});
  assert.equal(f.calls.filter(value => value === 'create-answer').length, 1);
  assert.equal(f.calls.filter(value => value === 'bind-signing-reader').length, 1);
  assert(f.calls.indexOf('bind-signing-reader') < f.calls.indexOf('create-answer'));
  assert.equal(f.calls.filter(value => value === 'metadata').length, 1);
});
test('Original Host current refusal precedes optional signing capability selection', () => {
  const failure = new Error('OriginalHostChanged');
  const f = fixture({reviewer: false, checkpoints: false, currentFailure: failure});
  assert.throws(() => f.answer({}, 'approved'), error => error === failure);
  assert.deepEqual(f.calls, ['current']);
});
