// Original Request refusal and audience projection are separate original
// observations. The execution installer never invokes an independent checker.
import assert from 'node:assert/strict';
import test from 'node:test';
import {readFile} from 'node:fs/promises';
import {installNodeClientProgramPreparation, checkedRequestProgramPreparation,
  checkedRequestSnapshotPreparation, requestProgramCapacityRefusal, retainPreparedSubmissionFailure} from './client-program-preparation.mjs';
import {createDiagnosticObserver} from '../host-common/diagnostic-observer.mjs';
import {clientValuesDiscloseSubmitProblem, clientValuesSupportsSubmittedCheck} from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {createSubmissionDisclosure, observeSubmittedCheck} from './client-submission.mjs';
import {validCheckOutcome} from '../../packages/client-wire/index.mjs';

const invalid = JSON.parse(await readFile(new URL('../../packages/client-wire/fixtures/check-default-type.invalid.json', import.meta.url), 'utf8'));
const verified = JSON.parse(await readFile(new URL('../../packages/client-wire/fixtures/check-outcome-pins.verified.json', import.meta.url), 'utf8'));
const failed = JSON.parse(await readFile(new URL('../../packages/client-wire/fixtures/check-reporting-failure.json', import.meta.url), 'utf8'));
const sourceRequest = {principalId: 'original-audience', connection: {}, kind: 'aql',
  input: {format: 'sql', text: 'SELECT 1 AS n', parameterDeclarations: {minimum: {type: 'number', default: 'bad'}}},
  parameters: {raw: 'e\u0301\r\n'}};

test('prepared submission catch retains original first and observer throw cannot replace primary or touch cleanup', () => {
  const failures = new WeakMap(), requested = {}, sourceRefusal = {}, prepared = {};
  const submission = {preparedProgram: prepared};
  const primary = Object.assign(new Error('MoonBitHostFailure'), {code: 'MoonBitHostFailure'});
  let forbidden = 0, cleaned = 0, caught;
  const observed = [];
  for (const key of ['cause', 'cleanupHandle']) Object.defineProperty(primary, key, {
    get() {forbidden++;throw Error('Private failed-owner accessor');}});
  const observe = (event, detail) => {
    observed.push({event, detail, retained: failures.get(submission)});
    throw Error('Optional observer failed');
  };
  try {retainPreparedSubmissionFailure(failures, submission, primary, requested, sourceRefusal, observe);}
  catch (error) {caught = error;}
  finally {cleaned++;assert.strictEqual(failures.get(submission).error, primary);}
  assert.strictEqual(caught, primary); assert.equal(observed.length, 1); assert.equal(cleaned, 1); assert.equal(forbidden, 0);
  const {event, detail, retained} = observed[0];
  assert.equal(event, 'preparation_failed'); assert.strictEqual(retained.error, primary);
  assert.strictEqual(retained.prepared, prepared); assert.strictEqual(retained.requested, requested);
  assert.strictEqual(retained.sourceRefusal, sourceRefusal); assert(Object.isFrozen(retained));
  assert.equal(detail.boundary, 'request_admission'); assert.equal(detail.primaryDiagnostic.kind, 'code_site');
  assert.equal(detail.available, true); assert.equal(Object.hasOwn(detail, 'cause'), false);
  assert(detail.primaryDiagnostic.message.split('\n').every(site => /^(?:adapters|packages|_build)\//u.test(site)));
});

test('prepared submission catch keeps undefined and unavailable foreign errors without invoking accessors', () => {
  let touched = 0;
  const proxy = new Proxy({}, {get() {touched++;throw Error('Private get');},
    getOwnPropertyDescriptor() {touched++;throw Error('Private descriptor');}});
  for (const original of [undefined, new TypeError('Private arbitrary text'), proxy]) {
    const failures = new WeakMap(), submission = {preparedProgram: {}}, observed = [];
    let threw = false;
    try {retainPreparedSubmissionFailure(failures, submission, original, undefined, undefined,
      (event, detail) => observed.push({event, detail}));}
    catch (error) {threw = true;assert.strictEqual(error, original);}
    assert(threw); assert.strictEqual(failures.get(submission).error, original);
    assert.deepEqual(observed, [{event: 'preparation_failed', detail: {boundary: 'request_admission', available: false}}]);
  }
  assert.equal(touched, 0);
});

test('prepared submission catch forwards only existing original typed capacity projection', () => {
  // Explicit typed-result port isolates the catch transport, not actual Core
  // funding, normal failure cause or a real Request/Host admission.
  const issue = {}, result = {$tag: 0, _0: issue};
  const moon = {clientProgramRequestSnapshotCapacityRefusal(value) {
    assert.strictEqual(value, result); return {_0: 'request_snapshot', _1: 'retention',
      _2: 9n, _3: 11n, _4: 8n, _5: 12n};
  }};
  let primary;
  try {checkedRequestSnapshotPreparation(moon, result);} catch (error) {primary = error;}
  const original = requestProgramCapacityRefusal(primary), failures = new WeakMap(), submission = {preparedProgram: {}};
  assert(original); assert(Object.isFrozen(original));
  let observed;
  assert.throws(() => retainPreparedSubmissionFailure(failures, submission, primary, {}, undefined,
    (_event, detail) => {observed = detail;}), error => error === primary);
  assert.strictEqual(observed.capacity, original);
  const foreign = Object.assign(Error('Private copied capacity'), {capacity: {...original}});
  assert.equal(requestProgramCapacityRefusal(foreign), undefined);
});

test('prepared submission catch uses existing bounded observer without awaiting its failed callback', async () => {
  const failures = new WeakMap(), submission = {preparedProgram: {}}, primary = {};
  let entered, release, actual;
  const delivered = new Promise(resolve => {entered = resolve;});
  const held = new Promise(resolve => {release = resolve;});
  const observer = createDiagnosticObserver(async (event, detail) => {
    actual = {event, detail, retained: failures.get(submission)}; entered();
    await held;
    throw Error('Optional async delivery failed');
  });
  assert.throws(() => retainPreparedSubmissionFailure(failures, submission, primary, {}, undefined, observer),
    error => error === primary);
  await delivered;
  assert.strictEqual(failures.get(submission).error, primary);
  assert.equal(actual.event, 'preparation_failed'); assert.equal(actual.detail.available, false);
  assert.strictEqual(actual.retained.error, primary);
  assert.equal(observer.status().active, 1);
  release();
  // Observe the existing queue's rejection/finally settlement after this
  // turn, rather than assuming a number of Promise-assimilation microtasks.
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(observer.status().failures, 1);
  assert.equal(observer.status().active, 0); observer.close();
});

// Typed result ports isolate JS refusal transport. The actual audience-bound
// same-Request projection below is exercised separately, never fabricated by
// attaching one of these report fixtures to the error or repeating preparation.
function installation(category) {
  let checks = 0, preparations = 0;
  const issue = {private: 'original Request preparation issue'}, result = {$tag: 0, _0: issue};
  const owner = {}, moon = {clientProgramRequestPreparationIssueCode(actual) {
    assert.strictEqual(actual, result); return category;
  }};
  const options = {moon, environment: owner, getFundedPreparation(actual, environment) {
    assert.strictEqual(environment, owner); preparations++;
    return checkedRequestProgramPreparation(moon, result);
  }};
  Object.defineProperty(options, 'check', {get() {
    checks++; assert.fail('Execution must not acquire an independent diagnostic checker');
  }});
  const prepare = installNodeClientProgramPreparation(options);
  return {prepare, get checks() {return checks;}, get preparations() {return preparations;}, issue, moon, owner};
}

for (const [category, code] of [
  ['check_invalid_input', 'ClientProgramInvalidInput'],
  ['check_compile_limit', 'ClientProgramAnalysisLimit'],
  ['check_unsupported', 'ClientProgramImplementationLimit'],
  ['source_rejected', 'ClientProgramRejected'],
  ['source_limit', 'ClientProgramRejected'],
  ['source_unsupported', 'ClientProgramRejected'],
  ['effect_not_supported', 'ClientProgramUnsupported'],
]) test(`original Request ${category} retains its typed code without diagnostic rechecking`, async () => {
  const f = installation(category);
  await assert.rejects(f.prepare(sourceRequest), error => {
    assert.equal(error.code, code, '[request-source-category-private]'); assert.strictEqual(error.cause, f.issue); return true;
  });
  assert.equal(f.preparations, 1); assert.equal(f.checks, 0);
});

for (const [label, report] of [['invalid', invalid], ['partial', {...failed, partial_report: invalid.report}], ['verified', verified], ['failed', failed]]) {
  test(`an unrelated ${label} report cannot replace the original Request refusal`, async () => {
    assert.equal(validCheckOutcome(report), true);
    const f = installation('source_rejected');
    const request = {...sourceRequest, get diagnosticReport() {
      assert.fail('Only the original audience-bound projection may disclose a report');
    }};
    await assert.rejects(f.prepare(request), {code: 'ClientProgramRejected'});
    assert.equal(f.preparations, 1); assert.equal(f.checks, 0);
  });
}

test('successful original Request keeps its owner without serializing or consulting diagnostics', async () => {
  const owner = {}, prepared = {}, cursor = {};
  const prepare = installNodeClientProgramPreparation({moon: {}, environment: owner,
    getFundedPreparation(request, environment) {
      assert.strictEqual(environment, owner);
      return {kind: 'effect_free', prepared, originalInputs: {environment, parametersCursor: cursor}};
    }});
  const request = {...sourceRequest, input: {toJSON() {assert.fail('No second serializer');}}};
  assert.strictEqual(await prepare(request), prepared);
  prepare.assertOwned(prepared); assert.equal(prepare.kindOf(prepared), 'effect_free');
  assert.strictEqual(prepare.originalInputs(prepared).parametersCursor, cursor);
  assert.throws(() => prepare.assertOwned({}), /Foreign/);
});

// Use the current preparation and lookup observations without a standalone
// Journal record. The installed SDK tests exercise the durable boundary.
function refusalDisclosure({report = invalid, throwObservation = false, changeScope = false} = {}) {
  const scope = {authorityScopeCid: 'sha256:' + 'a'.repeat(64), namespaceId: 'unit'};
  const intent = {intentWire: JSON.stringify({
    kind: sourceRequest.kind, input: sourceRequest.input, parameters: sourceRequest.parameters,
  })};
  const outcome = {kind: 'not_accepted',
    problem: {code: 'ClientProgramInvalidInput', classification: 'invalid_input'}};
  const failure = Object.assign(new Error('original typed refusal'), {code: 'ClientProgramInvalidInput'});
  let observes = 0, checks = 0;
  const disclose = createSubmissionDisclosure(clientValuesDiscloseSubmitProblem, async actual => {
    assert.deepEqual(actual, {principalId: sourceRequest.principalId, connection: sourceRequest.connection,
      kind: 'text', scope: 'bound_input', input: sourceRequest.input, parameters: sourceRequest.parameters});
    checks++;
    return report;
  }, async (actual, selected) => {
    assert.strictEqual(actual, sourceRequest);
    assert.strictEqual(selected, scope);
    if (changeScope && observes > 0) throw Object.assign(Error('Scope changed'), {code: 'ClientRequestLookupDenied'});
  });
  const observe = () => observeSubmittedCheck(clientValuesSupportsSubmittedCheck, (error, actual) => {
    assert.strictEqual(error, failure);
    assert.strictEqual(actual, sourceRequest);
    observes++;
    if (throwObservation) throw Error('Reporting unavailable');
    return report;
  }, failure, sourceRequest);
  return {outcome, observe, disclose: observation => disclose(sourceRequest, outcome, scope, intent, observation),
    counts: () => ({observes, checks})};
}

test('fresh original refusal projects the same checked result without a semantic recheck', async () => {
  const report = structuredClone(invalid);
  const f = refusalDisclosure({report});
  const original = await f.observe();
  assert.strictEqual(original, report);
  assert.strictEqual(await f.disclose(original), f.outcome);
  assert.deepEqual(f.counts(), {observes: 1, checks: 0});
});

for (const missing of ['unavailable', 'throw']) {
  test(`fresh original ${missing} projection cannot select a public semantic recheck`, async () => {
    const f = refusalDisclosure({report: null, throwObservation: missing === 'throw'});
    const original = await f.observe();
    assert.equal(original, null);
    const result = await f.disclose(original);
    assert.deepEqual(result, {kind: 'not_accepted',
      problem: {code: 'ClientProgramRejected', classification: 'operation_failed'}});
    assert.deepEqual(f.counts(), {observes: 1, checks: 0});
  });
}

test('fresh original audience change refuses disclosure and never rechecks the Program', async () => {
  const f = refusalDisclosure({changeScope: true});
  await assert.rejects(f.disclose(await f.observe()), {code: 'ClientRequestLookupDenied'});
  assert.deepEqual(f.counts(), {observes: 1, checks: 0});
});

test('retained disclosure remains a separate current-audience check-only boundary', async () => {
  const f = refusalDisclosure();
  assert.strictEqual(await f.disclose(), f.outcome);
  assert.deepEqual(f.counts(), {observes: 0, checks: 1});
});
