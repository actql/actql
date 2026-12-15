import assert from 'node:assert/strict';
import test from 'node:test';
import {createHash} from 'node:crypto';
import {compileFunction} from 'node:vm';
import {parse} from 'acorn';
import {prepareOriginalEffectReadRequest, runWithEffectReadInput} from './installed-model-originals.mjs';
import {originalModelRunWire} from './installed-model-originals.mjs';
import {assertEffectTargetReadBinding, effectTargetReadContinuation, isEffectTargetReadRefusal} from './effect-target-read-continuation.mjs';
import {checkpointApprovalFacts} from '../host-common/checkpoint-approval.mjs';

const cid = digit => `sha256:${digit.repeat(64)}`;
const tuple = resource => ({connection: 'crm', resource, operation: 'read'});
const inventory = () => ['Account', 'Contact', 'Account'].map((resource, index) => ({
  readTuple: tuple(resource), physicalBinding: {
    version: 'fixture-target/0.1', resource, member: index, mapping: cid(String(index + 1))},
}));
function fixture() {
  const records = [];
  const decisions = new Map();
  const current = new Map();
  const approvals = new Map();
  const events = [];
  let entered = 0;
  const checkpoints = {journal: {
    committedApprovalAt(checkpointCid) {
      const value = approvals.get(checkpointCid);
      if (value === undefined) throw Object.assign(new Error('ResolutionNotCommitted'),
        {code: 'ResolutionNotCommitted'});
      return {current: value};
    },
    completeResume(claim, {checkpoint}) { events.push(['next', claim, checkpoint]); },
  }, async inspectEffectTargetApprovals() { return records; },
  async effectTargetAuthorization(options) {
    const index = options.target.index;
    const resource = options.target.readTuple.resource;
    const scopeCid = cid(String(index + 7));
    return {scopeCid, configurationCid: cid('a'), contextCid: cid('b'),
      async authorize() {
        events.push(['authorize', resource]);
        const action = decisions.get(resource) ?? 'waiting';
        if (action === 'waiting') {
          await options.beforeDefer();
          records.push({view: {checkpointCid: `checkpoint-${index}`,
            closure: 'open', requiredArtifact: {cid: scopeCid},
            subject: {unit_id: 'effect'}}, continuation: JSON.parse(await options.continuation())});
          return {action, checkpoint: {checkpointCid: `checkpoint-${index}`}};
        }
        return {action, basis: 'account'};
      },
      async resume() { events.push(['resume', resource]);
        return {action: 'dispatch', admission: {enter() { entered++; }}}; },
      async current() {
        events.push(['current', resource]);
        return current.get(resource) ?? {action: 'unsupported',
          basis: 'delegate', reason: 'decision_function_not_configured', boundary: 'acquisition'};
      },
      close() { events.push(['close', resource]); },
    };
  }};
  const options = {checkpoints, runId: 'run', runDefinitionCid: cid('c'),
    unitId: 'effect', declaredResults: ['answer'],
    submission: {input: 'the original Program', requestId: 'request'},
    inventory: inventory(), principalId: 'owner'};
  const approve = index => { records[index].view.closure = 'resolved';
    approvals.set(records[index].view.checkpointCid, true); };
  const resume = index => ({view: records[index].view,
    continuation: records[index].continuation, claim: {intentId: `intent-${index}`},
    assertCurrent() { events.push(['fence']); }});
  return {options, records, decisions, current, approvals, events, approve, resume,
    entered: () => entered};
}

function originalTargetReadRefusal() {
  try { assertEffectTargetReadBinding(undefined); }
  catch (error) {
    assert.equal(error.code, 'EffectTargetBindingChanged');
    return Object.freeze(error);
  }
  assert.fail('Expected a Target Read binding refusal');
}

test('Target Read preparation only gives the original refusal priority over authorization', async () => {
  const original = originalTargetReadRefusal();
  const lookalike = Object.assign(new Error(original.message), {code: original.code});

  function continuation(decision) {
    const f = fixture();
    return effectTargetReadContinuation({...f.options, inventory: [inventory()[0]],
      async firstTargetAuthorization(input) {
        const gate = await f.options.checkpoints.effectTargetAuthorization(input);
        return {...gate, authorize: async () => decision};
      }});
  }

  const refused = await continuation({action: 'dispatch', error: original});
  try {
    await assert.rejects(refused.prepare(), error => error === original);
  } finally { refused.close(); }

  const accepted = await continuation({action: 'dispatch', error: lookalike});
  try {
    assert.deepEqual(await accepted.prepare(), {status: 'ready'});
  } finally { accepted.close(); }

  const denied = await continuation({action: 'deny', error: lookalike});
  try {
    await assert.rejects(denied.prepare(),
      error => error !== lookalike && error.code === 'ExecutionAuthorizationDenied');
  } finally { denied.close(); }
});

test('Target Read cleanup preserves the original refusal through a pending close', async () => {
  const original = originalTargetReadRefusal();
  const lookalike = Object.freeze(Object.assign(new Error(original.message), {code: original.code}));

  for (const failure of [original, lookalike]) {
    const f = fixture();
    let closes = 0;
    let cleanup;
    await assert.rejects(effectTargetReadContinuation({...f.options,
      async firstTargetAuthorization(input) {
        if (input.target.index === 1) throw failure;
        const gate = await f.options.checkpoints.effectTargetAuthorization(input);
        return {...gate, close: () => ++closes > 1};
      }}), error => {
        assert.notEqual(error, failure);
        assert.equal(error.cause, failure);
        assert.equal(isEffectTargetReadRefusal(error), failure === original);
        cleanup = error.cleanupHandle;
        return true;
      });
    assert.equal(cleanup.status().pending, true);
    assert.equal((await cleanup.retry()).pending, false);
    assert.equal(closes, 2);
  }
});

test('distinct read tuples require separate approvals before any read can dispatch', async () => {
  const f = fixture();
  const first = await effectTargetReadContinuation(f.options);
  assert.equal((await first.prepare()).checkpoint.checkpointCid, 'checkpoint-0');
  await assert.rejects(first.authorize(tuple('Account')), {code: 'EffectTargetReadNotPrepared'});
  first.close();
  f.approve(0);
  const second = await effectTargetReadContinuation({...f.options, resume: f.resume(0)});
  assert.equal((await second.prepare()).checkpoint.checkpointCid, 'checkpoint-1');
  assert.equal(f.entered(), 0);
  assert.deepEqual(f.records[1].continuation.targets.map(target =>
    [target.readTuple.resource, target.physicalBindings.length]), [['Account', 2], ['Contact', 1]]);
  second.close();
  f.approve(1);
  const third = await effectTargetReadContinuation({...f.options, resume: f.resume(1)});
  assert.deepEqual(await third.prepare(), {status: 'ready'});
  const a = checkpointApprovalFacts(await third.authorize(tuple('Account')));
  const b = checkpointApprovalFacts(await third.authorize(tuple('Contact')));
  assert.equal(a.checkpointCid, 'checkpoint-0');
  assert.equal(b.checkpointCid, 'checkpoint-1');
  a.assertCurrent(); b.assertCurrent();
  assert.equal(f.entered(), 0, 'admission is consumed only at the provider-use fence');
  a.enter(); b.enter();
  assert.equal(f.entered(), 1);
  third.close();
  assert.throws(a.assertCurrent, {code: 'EffectTargetReadOwnerClosed'});
});

test('changed target binding and changed submission refuse restart', async () => {
  const f = fixture();
  const first = await effectTargetReadContinuation(f.options);
  await first.prepare(); first.close(); f.approve(0);
  const changed = inventory(); changed[0].physicalBinding.mapping = cid('d');
  await assert.rejects(effectTargetReadContinuation({...f.options,
    inventory: changed, resume: f.resume(0)}), {code: 'EffectTargetBindingChanged'});
  await assert.rejects(effectTargetReadContinuation({...f.options,
    submission: {...f.options.submission, input: 'different'}, resume: f.resume(0)}),
  {code: 'EffectTargetBindingChanged'});
});

test('target continuation forwards the exact private authority without retaining or serializing it', async () => {
  const f = fixture();
  const authority = {toJSON() { assert.fail('Authority tokens must never be serialized'); }};
  const received = [];
  const authorize = f.options.checkpoints.effectTargetAuthorization;
  f.options.checkpoints.effectTargetAuthorization = options => {
    received.push(options.effectTargetAuthority);
    return authorize(options);
  };
  const owner = await effectTargetReadContinuation({...f.options, effectTargetAuthority: authority});
  assert.deepEqual(received, [authority, authority]);
  assert.ok(received.every(value => value === authority));
  assert.equal((await owner.prepare()).status, 'waiting_checkpoint');
  assert.equal(Object.hasOwn(owner.captureBinding(), 'effectTargetAuthority'), false);
  assert.equal(Object.hasOwn(f.records[0].continuation, 'effectTargetAuthority'), false);
  owner.close();
});

test('expired or rejected earlier target approval cannot be carried forward', async () => {
  const f = fixture();
  const first = await effectTargetReadContinuation(f.options);
  await first.prepare(); first.close(); f.approve(0);
  f.approvals.set('checkpoint-0', false);
  await assert.rejects(effectTargetReadContinuation({...f.options, resume: f.resume(0)}),
    {code: 'ApprovalExpired'});
  f.approvals.delete('checkpoint-0');
  await assert.rejects(effectTargetReadContinuation({...f.options, resume: f.resume(0)}),
    {code: 'ResolutionNotCommitted'});
  assert.equal(f.entered(), 0);
});

test('current denial and another tuple cannot use a retained target approval', async () => {
  const f = fixture();
  f.decisions.set('Contact', 'dispatch');
  const first = await effectTargetReadContinuation(f.options);
  await first.prepare(); first.close(); f.approve(0);
  const restored = await effectTargetReadContinuation({...f.options, resume: f.resume(0)});
  await restored.prepare();
  f.current.set('Account', {action: 'deny', reason: 'account_denied'});
  assert.equal((await restored.authorize(tuple('Account'))).action, 'deny');
  await assert.rejects(restored.authorize(tuple('Opportunity')), {code: 'EffectTargetBindingChanged'});
  assert.equal(f.entered(), 0); restored.close();
});

test('an archived Target approval cannot authorize an expired or different read scope', async () => {
  const f = fixture();
  const first = await effectTargetReadContinuation(f.options);
  await first.prepare();
  first.close();
  f.approve(0);
  const {view, continuation} = f.records[0];
  const original = {view: {checkpoint_cid: view.checkpointCid, scope_cid: view.requiredArtifact.cid,
    unit_id: view.subject.unit_id, approved: true}, continuation};
  const current = () => f.approvals.get(original.view.checkpoint_cid) === true;
  const selected = records => effectTargetReadContinuation({...f.options,
    firstTargetAuthorization: f.options.checkpoints.effectTargetAuthorization,
    retainedApprovals: {records(runId, indices) {
      assert.equal(runId, 'run');
      assert.deepEqual(indices, [0, 1]);
      return records;
    }, current},
  });
  await assert.rejects(selected([{...original, view: {...original.view,
    scope_cid: cid('e')}}]), {code: 'EffectTargetBindingChanged'});
  await assert.rejects(selected([{...original, continuation: {...original.continuation,
    run_definition_cid: cid('e')}}]), {code: 'EffectTargetBindingChanged'});
  f.approvals.set(original.view.checkpoint_cid, false);
  await assert.rejects(selected([original]), {code: 'ApprovalExpired'});
  assert.deepEqual(f.events.filter(([event]) => event === 'authorize'), [['authorize', 'Account']]);
  assert.equal(f.entered(), 0);
});

async function openInventory(inventory) {
  const {options} = fixture();
  const targets = [];
  const owner = await effectTargetReadContinuation({...options, inventory,
    firstTargetAuthorization(input) {
      targets.push(input.target);
      return options.checkpoints.effectTargetAuthorization(input);
    }});
  try {
    return {targets, inventoryCid: owner.inventoryCid};
  } finally {
    owner.close();
  }
}

test('target inventory is immutable, bounded, and does not coalesce distinct bindings', async () => {
  const original = inventory();
  const bound = await openInventory(original);
  assert.deepEqual(bound.targets.map(target => [target.index, target.readTuple.resource,
    target.physicalBindings.map(binding => binding.member)]), [[0, 'Account', [0, 2]], [1, 'Contact', [1]]]);
  original[0].physicalBinding.mapping = cid('e');
  assert.equal(bound.targets[0].physicalBindings[0].mapping, cid('1'));
  assert.ok(Object.isFrozen(bound.targets[0].physicalBindings));
  assert.notEqual((await openInventory(original)).inventoryCid, bound.inventoryCid);
  await assert.rejects(openInventory([]), {code: 'InvalidEffectTargetReadInventory'});
  await assert.rejects(openInventory([{readTuple: {...tuple('Account'), operation: 'effect'},
    physicalBinding: {version: 'fixture/0.1'}}]), {code: 'InvalidEffectTargetReadInventory'});
  await assert.rejects(openInventory([{readTuple: {...tuple('Account'), extra: true},
    physicalBinding: {version: 'fixture/0.1'}}]), {code: 'InvalidEffectTargetReadInventory'});
  await assert.rejects(openInventory([{readTuple: tuple('Account'),
    physicalBinding: {version: 'fixture/0.1', text: 'é'.repeat(128 * 1024)}}]),
  {code: 'InvalidEffectTargetReadInventory'});
});


const originalText = 'e\u0301\r\nline\rreturn\n' + JSON.stringify({nested: 'e\u0301'});
const exactSubmission = () => ({requestId: 'original-request',
  input: {format: 'json', text: JSON.stringify({document: originalText})},
  parameters: {text: originalText}});
const exactInventory = () => [{readTuple: tuple('Account'), physicalBinding: {
  version: 'fixture-target/0.1', nested: {text: originalText}}}];

test('target inventory retains opaque data and hashes its exact retained preimage', async () => {
  const bound = await openInventory(exactInventory());
  assert.equal(bound.targets[0].physicalBindings[0].nested.text, originalText);
  // Independently ordered envelope, not the product's encoder or CID helper.
  const preimage = JSON.stringify({targets: [{index: 0,
    physicalBindings: [{nested: {text: originalText}, version: 'fixture-target/0.1'}],
    readTuple: {connection: 'crm', operation: 'read', resource: 'Account'}}],
  version: 'actql-effect-target-read-inventory/0.1'});
  assert.equal(bound.inventoryCid,
    `sha256:${createHash('sha256').update(preimage).digest('hex')}`);
  for (const changed of [originalText.normalize('NFC'), originalText.replace(/\r\n?/gu, '\n')]) {
    const other = exactInventory(); other[0].physicalBinding.nested.text = changed;
    assert.notEqual((await openInventory(other)).inventoryCid, bound.inventoryCid);
  }
});

test('target continuation and capture retain exact submitted strings', async () => {
  const f = fixture();
  f.options.submission = exactSubmission(); f.options.inventory = exactInventory();
  const owner = await effectTargetReadContinuation(f.options);
  assert.deepEqual(owner.captureBinding().submission, exactSubmission());
  await owner.prepare(); owner.close();
  assert.deepEqual(f.records[0].continuation.submission, exactSubmission());
  assert.deepEqual(f.records[0].continuation.targets[0].physicalBindings,
    [exactInventory()[0].physicalBinding]);
});

for (const mismatch of ['submission', 'binding']) {
  test(`normalization-distinct ${mismatch} refuses target resumption before entry`, async () => {
    const f = fixture();
    f.options.submission = exactSubmission(); f.options.inventory = exactInventory();
    const first = await effectTargetReadContinuation(f.options);
    await first.prepare(); first.close(); f.approve(0);
    const current = structuredClone(f.options[mismatch === 'submission' ? 'submission' : 'inventory']);
    if (mismatch === 'submission') current.parameters.text = current.parameters.text.normalize('NFC');
    else current[0].physicalBinding.nested.text = current[0].physicalBinding.nested.text.normalize('NFC');
    let sends = 0;
    await assert.rejects(async () => {
      const owner = await effectTargetReadContinuation({...f.options,
        [mismatch === 'submission' ? 'submission' : 'inventory']: current,
        resume: f.resume(0)});
      await owner.prepare();
      owner.enterComputation();
      sends++;
    }, {code: 'EffectTargetBindingChanged'});
    assert.equal(sends, 0); assert.equal(f.entered(), 0);
  });
}

test('commit target binding comparison does not fold Unicode data', async () => {
  const f = fixture(); f.options.submission = exactSubmission();
  const owner = await effectTargetReadContinuation(f.options);
  const bound = owner.captureBinding();
  const changed = structuredClone(bound);
  changed.submission.parameters.text = changed.submission.parameters.text.normalize('NFC');
  assert.throws(() => assertEffectTargetReadBinding(changed, bound),
    {code: 'EffectTargetBindingChanged'});
  owner.close();
});


test('the same original text remains unchanged in the existing Model envelope', () => {
  const compiled = {template: {wire: originalText}, preparedEvidence: {wire: originalText},
    authorization: {wire: originalText}, compiledPlan: {wire: originalText}};
  const saved = JSON.parse(originalModelRunWire(compiled, {wire: originalText}));
  assert.deepEqual(Object.values(saved), Array(5).fill(originalText));
});


const exactKeys = () => ({'é': 'composed', 'e\u0301': 'decomposed',
  '\r': 'CR', '\n': 'LF', '\r\n': 'CRLF'});

test('target custody preserves raw JSON keys in submission and opaque bindings', async () => {
  const f = fixture();
  f.options.submission.input = {literal: exactKeys()};
  f.options.inventory = exactInventory();
  f.options.inventory[0].physicalBinding.json = exactKeys();
  const owner = await effectTargetReadContinuation(f.options);
  await owner.prepare();
  const captured = owner.captureBinding();
  assert.deepEqual(captured.submission, f.options.submission);
  assert.deepEqual(captured.targets[0].physicalBindings,
    [f.options.inventory[0].physicalBinding]);
  assert.deepEqual(f.records[0].continuation.submission, f.options.submission);
  owner.close(); f.approve(0);
  const resumed = await effectTargetReadContinuation({...f.options, resume: f.resume(0)});
  assert.deepEqual(await resumed.prepare(), {status: 'ready'});
  assert.deepEqual(resumed.captureBinding(), captured);
  resumed.close();
});

for (const member of ['submission', 'binding']) {
  test(`legacy normalized JSON ${member} refuses resume before entering computation`, async () => {
    const f = fixture();
    const payload = {'e\u0301\r\n': 'value'};
    f.options.submission.input = {literal: payload};
    f.options.inventory = exactInventory();
    f.options.inventory[0].physicalBinding.json = payload;
    const first = await effectTargetReadContinuation(f.options);
    await first.prepare(); first.close(); f.approve(0);
    const resume = f.resume(0);
    if (member === 'submission') resume.continuation.submission.input.literal = {'é\n': 'value'};
    else resume.continuation.targets[0].physicalBindings[0].json = {'é\n': 'value'};
    let cleanup;
    await assert.rejects(effectTargetReadContinuation({...f.options, resume}),
      {code: 'EffectTargetBindingChanged'});
    assert.equal(f.entered(), 0);
  });
}

test('opaque binding identity distinguishes exact keys and ignores insertion order', async () => {
  const first = exactInventory(); first[0].physicalBinding.json = exactKeys();
  const reversed = structuredClone(first);
  reversed[0].physicalBinding.json = Object.fromEntries(Object.entries(exactKeys()).reverse());
  assert.equal((await openInventory(first)).inventoryCid, (await openInventory(reversed)).inventoryCid);
  const changed = exactInventory(); changed[0].physicalBinding.json = {'é': 'decomposed'};
  const original = exactInventory(); original[0].physicalBinding.json = {'e\u0301': 'decomposed'};
  assert.notEqual((await openInventory(changed)).inventoryCid, (await openInventory(original)).inventoryCid);
});


// Use the same retained Request preparation and return as the approved read flight.
function capturedReadResumeFixture({rejectPrepare = false, failFinish = false} = {}) {
  const events = [], captured = Object.freeze({kind: 'program', input: {original: 'authored input'}, parameters: null});
  const prepared = {}, accepted = {ref: {runDefinitionCid: 'same-definition'}};
  const ref = accepted.ref, claim = {}, view = {checkpointCid: 'same-checkpoint', runId: 'same-run'};
  let retainedRequest, held = false, preparing = 0, finishAttempts = 0;
  const primary = undefined, cleanupFailure = new Error('OriginalInputRetirementPending');
  const input = {finish(terminal) {
    assert.equal(this, input);assert.equal(held, true);events.push(['finish', terminal]);finishAttempts++;
    if (failFinish && finishAttempts <= 2) throw cleanupFailure;
    held = false;
  }};
  const preparation = {
    retainEffectRequestInput(runtime, request, intent, original) {
      assert.equal(runtime, moon);assert.equal(intent, undefined);assert.equal(original, captured);
      assert.equal(retainedRequest, undefined);retainedRequest = request;held = true;events.push('retain');return input;
    },
    bindSourceRequest(request, actual) {
      assert.equal(request, retainedRequest);assert.equal(actual, prepared);assert(held);events.push('bind');
    },
  };
  const moon = {}, checkpoints = {async runUnitReadContinuation(actual) {
    assert.equal(actual, view);return {version: 'target', submission: captured};
  }, journal: {
    currentResume() {return {state: 'open'};}, renewResume() {},
    admitResume(actual, options) {assert.equal(actual, claim);assert.equal(options.checkpointCid, view.checkpointCid);return {};},
    refuseUnsentReadResume() {events.push('refuse');assert(held);return {outcome: 'unknown'};},
    getRunState() {return undefined;},
  }};
  const prepareCapturedSubmission = async (request, actualRef) => {
    preparing++;assert.equal(request, retainedRequest, 'same captured Request must be retained before preparation');
    assert.equal(actualRef, ref);assert(held);events.push('prepare');if (rejectPrepare) throw primary;return prepared;
  };
  const localPreparationCustody = {
    adopt(actual, request) {assert.equal(actual, prepared);assert.equal(request, retainedRequest);events.push('adopt');return actual;},
    attach(request, actual) {assert.equal(request, retainedRequest);assert.equal(actual, prepared);request.preparedProgram = actual;events.push('attach');},
  };
  const retained = Object.freeze({ref});
  const execute = () => runWithEffectReadInput(async retainInput => {
    const continuation = await checkpoints.runUnitReadContinuation(view);
    const request = {...continuation.submission};
    try {
      await prepareOriginalEffectReadRequest(request, moon, retained, {
        retain: original => preparation.retainEffectRequestInput(moon, original, undefined, captured),
        retainInput,
        prepare: original => prepareCapturedSubmission(original, ref),
        attach: (original, value) => localPreparationCustody.attach(original, localPreparationCustody.adopt(value, original)),
        bind: original => preparation.bindSourceRequest(original, original.preparedProgram),
        check: original => {
          assert.equal(original, retainedRequest);assert.equal(original.preparedProgram, prepared);
          return undefined;
        },
      });
      assert(held);events.push('definition');
      assert.equal(continuation.version, 'target');assert(held);
      checkpoints.journal.admitResume(claim, {checkpointCid: view.checkpointCid});
      events.push('execute');
    } catch (cause) {
      checkpoints.journal.refuseUnsentReadResume();
      throw cause;
    }
  }, () => {events.push('clear');});
  return {execute, events, primary, cleanupFailure, held: () => held, preparing: () => preparing};
}

test('actual read-access resume retains its same captured Request through preparation and dispatch', async () => {
  const f = await capturedReadResumeFixture();await f.execute();
  assert.deepEqual(f.events.filter(value => value !== 'clear'),
    ['retain', 'prepare', 'adopt', 'attach', 'bind', 'definition', 'execute', ['finish', 'returned']]);
  assert.equal(f.held(), false);assert.equal(f.preparing(), 1);
});

test('actual read-access resume keeps thrown undefined and original failed-input retirement', async () => {
  const f = await capturedReadResumeFixture({rejectPrepare: true});
  let rejected = false;
  try {await f.execute();}
  catch (cause) {rejected = true;assert.strictEqual(cause, f.primary);}
  assert.equal(rejected, true);
  assert.deepEqual(f.events.filter(value => value !== 'clear'),
    ['retain', 'prepare', 'refuse', ['finish', 'failed']]);
  assert.equal(f.held(), false);assert.equal(f.preparing(), 1);
});

test('actual read-access resume retains the same input retirement retry without preparing again', async () => {
  const f = await capturedReadResumeFixture({failFinish: true});
  let failure;
  try {await f.execute();} catch (cause) {failure = cause;}
  assert.strictEqual(failure.primaryFailure, f.cleanupFailure);
  assert.strictEqual(failure.cause, f.cleanupFailure);assert.equal(f.held(), true);
  assert.equal(failure.cleanupHandle.status().pending, true);
  assert.equal((await failure.cleanupHandle.retry()).pending, false);
  assert.equal(f.held(), false);assert.equal(f.preparing(), 1);
  assert.deepEqual(f.events.filter(Array.isArray),
    [['finish', 'returned'], ['finish', 'returned'], ['finish', 'returned']]);
});
