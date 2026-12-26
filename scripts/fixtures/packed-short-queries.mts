// Fresh external consumers exercise the real installed Local and TLS HTTPS
// owners. Expected rows and physical starts are checked independently.
import assert from 'node:assert/strict';
import {spawn} from 'node:child_process';
import {readFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {join, resolve} from 'node:path';
import test, {type TestContext} from 'node:test';
import {setImmediate, setTimeout as delay} from 'node:timers/promises';
import {connect, open} from '@actql/node';
import {getSubmissionInput, getSubmissionOutcome} from '@actql/sdk';
import type {Client, ClientError, DynamicRow, StandardSchemaV1, RunReference,
  CheckScopeOptions, CheckTextOptions} from '@actql/sdk';
import {openInstalledRemoteHttpHost, type LocalRunObserver} from '@actql/local-node/http-host';
import {assertObservedTransition, observedRevision,
  observeSettledResult, publishedFacts} from './run-revision-assertions.mjs';
import {withFixtureClientCleanup} from './client-cleanup.mjs';
import {checkOrderedInlineStringAgg} from './packed-ordered-inline-string-agg.mjs';

type SqlCheckOptions = CheckScopeOptions & Pick<CheckTextOptions, 'parameterDeclarations' | 'signal'>;

function observePhysicalStarts() {
  const starts: RunReference[] = [];
  const observe: LocalRunObserver = (event, {ref}) => {
    if (event === 'physical_start_reserved') starts.push(ref);
  };
  return {starts, observe};
}
type PhysicalStarts = ReturnType<typeof observePhysicalStarts>;

await test('default Local open', async () => {
  const defaults = await open();
  await withFixtureClientCleanup(defaults, async () => {
    assert.equal(defaults.info.stateDir, resolve('.actql'));
    assert.deepEqual(await defaults.sql('SELECT 0 AS id').all(), [{id: 0}]);
  });
});

await test('ordered inline STRING_AGG', async () => {
  await checkOrderedInlineStringAgg(resolve('ordered-inline-string-agg-state'));
});

async function checkRunnable(db: Client, counter: PhysicalStarts, label: string) {
  const before = counter.starts.length;
  const check = (text: string, options: SqlCheckOptions) => db.check(text, {kind: 'text', format: 'sql', ...options});
  const plain = await check('SELECT 1 AS id', {scope: 'bound_input'});
  assert.equal(plain.outcome, 'completed');
  assert.equal(plain.report!.verdict, 'verified');
  assert.deepEqual(plain.report!.runnable, {verdict: 'yes', reasons: []});
  const parameterDeclarations = {id: {type: 'number'}};
  const template = await check('SELECT @id AS id', {scope: 'template_only', parameterDeclarations});
  assert.equal(template.outcome, 'completed');
  assert.equal(template.report!.verdict, 'verified');
  assert.equal(template.report!.runnable!.verdict, 'no');
  assert.ok(template.report!.runnable!.reasons.some(reason => reason.code === 'parameter_value_required'));
  const bound = await check('SELECT @id AS id', {scope: 'bound_input',
    parameterDeclarations, parameters: {id: 1}});
  assert.equal(bound.outcome, 'completed');
  assert.equal(bound.report!.verdict, 'verified');
  assert.deepEqual(bound.report!.runnable, {verdict: 'yes', reasons: []});
  const invalid = await check('SELECT @id AS id', {scope: 'bound_input',
    parameterDeclarations, parameters: {id: 'not-a-number'}});
  assert.equal(invalid.outcome, 'completed');
  assert.equal(invalid.report!.verdict, 'invalid');
  assert.equal(invalid.report!.runnable!.verdict, 'no');
  assert.ok(invalid.report!.runnable!.reasons.length > 0);
  const program: unknown = JSON.parse(await readFile('values.json', 'utf8'));
  assert.ok(program && typeof program === 'object' && !Array.isArray(program));
  const structured = await db.check(Object.fromEntries(Object.entries(program)), {kind: 'program', scope: 'bound_input'});
  assert.equal(structured.outcome, 'completed');
  assert.equal(structured.report!.verdict, 'verified');
  assert.deepEqual(structured.report!.runnable, {verdict: 'yes', reasons: []});
  assert.equal(counter.starts.length, before, `${label}: check must not execute the Program`);
  console.log(JSON.stringify({kind: 'current-wire-check', transport: label,
    runnable: {plain: 'yes', templateWithoutValue: 'no', bound: 'yes', invalid: 'no', structured: 'yes'},
    additionalCompute: counter.starts.length - before}));
}

async function exercise(db: Client, counter: PhysicalStarts, label: string) {
  await checkRunnable(db, counter, label);
  const query = db.sql('SELECT 1 AS id UNION ALL SELECT 2 AS id ORDER BY id', undefined,
    {submissionRef: db.newSubmission({nonce: `${label}-original`})});
  const savedId = query.requestId;
  assert.ok(query instanceof Promise);
  const [first, repeated] = await Promise.all([query, query]);
  assert.equal(first, repeated);
  assert.equal(Reflect.get(first, 'then'), undefined);
  const input = getSubmissionInput(first);
  assert.ok(input?.submissionRef);
  assert.equal(input.requestId, savedId);
  const recovery = db.recoverRequest(first);
  assert.equal(recovery.target.operation, 'lookupSubmission');
  assert.equal(recovery.target.submissionRef.nonce, savedId);
  const lookup = await recovery.lookup();
  assert.equal(lookup.kind, 'ready');
  assert.deepEqual((await recovery.attach(lookup)).ref, first.execution.ref);
  await assert.rejects(recovery.attach({...lookup}), {code: 'InvalidRequestRecoveryObservation'});
  assert.deepEqual(await query.all(), [{id: 1}, {id: 2}]);
  const schema: StandardSchemaV1<DynamicRow, {label: string; at: Date}> = {'~standard': {version: 1, vendor: 'packed-test', async validate(value) {
    if (value === null || typeof value !== 'object' || !('id' in value) || typeof value.id !== 'number') {
      return {issues: [{message: 'Expected numeric id', path: ['id']}]};
    }
    return {value: {label: `id-${value.id}`, at: new Date(value.id)}};
  }}};
  const expected = [{label: 'id-1', at: new Date(1)}, {label: 'id-2', at: new Date(2)}];
  assert.deepEqual(await query.all(schema), expected);
  assert.deepEqual(await first.all(schema), expected);
  const typedRows = first.rows(schema);
  assert.deepEqual(await Array.fromAsync(typedRows), expected);
  assert.equal(typedRows.rowsYielded(), 2); assert.equal(typedRows.state(), 'complete');
  const rejectsSecond: StandardSchemaV1<DynamicRow, string> = {'~standard': {version: 1, vendor: 'packed-test', validate(value) {
    return value !== null && typeof value === 'object' && 'id' in value && value.id === 1 ? {value: 'first'} :
      {issues: [{message: 'Second row refused', path: ['id']}]};
  }}};
  await assert.rejects(query.all(rejectsSecond), (error: ClientError) =>
    error.code === 'ResultValidationFailed' && error.validationKind === 'issues' &&
    error.rowIndex === 1 && error.rowsYielded === 0 &&
    error.resultRef!.resultName === first.ref.resultName &&
    error.resultRef!.run.runDefinitionCid === first.ref.run.runDefinitionCid &&
    error.issues![0].path![0] === 'id');
  const invalid = first.rows(rejectsSecond), iterator = invalid[Symbol.asyncIterator]();
  assert.deepEqual(await iterator.next(), {done: false, value: 'first'});
  await assert.rejects(iterator.next(), {code: 'ResultValidationFailed',
    attemptId: invalid.attemptId, rowIndex: 1, rowsYielded: 1});
  let validates = 0;
  const mutates: StandardSchemaV1<DynamicRow, null> = {'~standard': {version: 1, vendor: 'packed-test', validate(value) {
    validates++;
    assert.ok(value && typeof value === 'object');
    assert.equal(Reflect.deleteProperty(value, 'id'), true);
    return {value: null};
  }}};
  await assert.rejects(query.all(mutates, {maxRetainedValueBytes: 270}),
    {code: 'ResultRetainedLimit', rowsYielded: 0});
  assert.equal(validates, 1, `${label}: raw collection charge precedes mutation`);

  assert.deepEqual(await query.all(), [{id: 1}, {id: 2}]);
  const one = first.rows(), two = first.rows();
  assert.notEqual(one.attemptId, two.attemptId);
  assert.deepEqual(await Array.fromAsync(one), [{id: 1}, {id: 2}]);
  assert.deepEqual(await Array.fromAsync(two), [{id: 1}, {id: 2}]);
  await assert.rejects(query.all({maxRows: 1}), {code: 'ResultRetainedLimit', rowsYielded: 0});
  assert.deepEqual(await Array.fromAsync(first.rows()), [{id: 1}, {id: 2}]);
  const directLookup = await db.lookupSubmission(input.submissionRef);
  assert.equal(directLookup.kind, 'ready');
  assert.deepEqual(directLookup.admission.ref, first.execution.ref);
  assert.deepEqual(await (await db.attach(first.ref.run)).result(first.ref.resultName).all(),
    [{id: 1}, {id: 2}]);
  await setImmediate();
  assert.equal(counter.starts.length, 1, `${label}: repeated awaits/reads must not repeat physical dispatch`);
  const named = await db.aql('SELECT @id AS id |> RESULT named', {id: 3},
    {submissionRef: db.newSubmission({nonce: `${label}-named`}), result: 'named', parameterDeclarations: {id: {type: 'number'}}});
  assert.deepEqual(await named.all(), [{id: 3}]);
  assert.equal(named.ref.resultName, 'named');
  await setImmediate();
  assert.equal(counter.starts.length, 2);
  const state = await first.execution.status();
  return {ref: first.ref, target: recovery.target,
    runId: state.run_id, stateRevision: observedRevision(state, label)};
}

async function exerciseWait(db: Client, counter: PhysicalStarts, label: string, t: TestContext) {
  const before = counter.starts.length;
  const low = await db.startSource('SELECT 4 AS id',
    {format: 'sql', submissionRef: db.newSubmission({nonce: `${label}-low`})});
  const firstTerminal = await low.wait({signal: AbortSignal.timeout(5000)});
  assert.equal(firstTerminal.status, 'succeeded');
  await setImmediate();
  assert.deepEqual(counter.starts.slice(before), [low.ref], `${label}: one start for the original Run`);
  await t.test('terminal status reports the observed physical stop', () => {
    const stop = firstTerminal.control!.physical_stop;
    assert.ok(stop === 'unknown' || stop === 'confirmed', `${label}: terminal physical stop ${stop}`);
  });
  const firstTerminalRevision = observedRevision(firstTerminal, label);
  const immediate = await low.status();
  assertObservedTransition(firstTerminal, immediate, `${label}: immediate status`);
  const completed = await observeSettledResult(low, immediate, 'main', label,
    AbortSignal.timeout(5000));
  const completedRevision = observedRevision(completed, label);
  assertObservedTransition(firstTerminal, completed, `${label}: terminal to settled`);
  const earlierRevision = Math.min(firstTerminalRevision, completedRevision - 1);
  const reread = await low.status();
  assertObservedTransition(completed, reread, `${label}: settled no-op status`);
  assert.deepEqual(publishedFacts(reread), publishedFacts(completed));
  let newerRevision: number | undefined;
  await t.test('earlier since returns the advanced revision', async () => {
    assert.ok(earlierRevision >= 0 && completedRevision > earlierRevision &&
      completedRevision < Number.MAX_SAFE_INTEGER,
    `${label}: earlier revision ${earlierRevision}, settled revision ${completedRevision}`);
    const newer = await low.wait({since: earlierRevision, signal: AbortSignal.timeout(5000)});
    assert.equal(newer.run_id, completed.run_id);
    assertObservedTransition(completed, newer, `${label}: earlier since`);
    newerRevision = observedRevision(newer, label);
    assert.equal(newerRevision, completedRevision);
  });
  await t.test('settled wait timeouts, abort and Result', async () => {
    await assert.rejects(low.wait({since: completedRevision, signal: AbortSignal.timeout(250)}),
      {code: 'WaitTimeout'});
    await assert.rejects(low.wait({since: completedRevision + 1, signal: AbortSignal.timeout(5000)}),
      {code: 'InvalidWaitRevision'});
    const abort = new AbortController();
    const waiting = low.wait({since: completedRevision, signal: abort.signal});
    const aborted = assert.rejects(waiting, {code: 'WaitAborted'});
    await setImmediate();
    abort.abort();
    await aborted;
    const afterWait = await low.status();
    assertObservedTransition(completed, afterWait, `${label}: timeout/abort do not change facts`);
    assert.equal(observedRevision(afterWait, label), completedRevision);
    console.log(JSON.stringify({kind: 'current-wire-wait', transport: label,
      firstTerminalRevision, earlierRevision, stateRevision: completedRevision, newerRevision,
      equalSince: 'WaitTimeout', futureSince: 'InvalidWaitRevision', aborted: 'WaitAborted'}));
    assert.deepEqual(await low.result('main').all(), [{id: 4}]);
    await setImmediate();
    assert.equal(counter.starts.length, before + 1);
  });
}

const localStarts = observePhysicalStarts();
const localOptions = {stateDir: resolve('short-local'), installation: {
  authorization: {observe: localStarts.observe}}};
let saved: Awaited<ReturnType<typeof exercise>> | undefined;
await test('Local query and wait', async t => {
  const local = await open(localOptions);
  await withFixtureClientCleanup(local, async () => {
    assert.equal(local.info.stateDir, localOptions.stateDir);
    await t.test('check, rows, same Run and named result', async () => {
      saved = await exercise(local, localStarts, 'local');
    });
    await t.test('wait, status and abort', async wait => {
      await exerciseWait(local, localStarts, 'local', wait);
    });
  });
});

await test('Local reopen, original status and wait', async () => {
  assert.ok(saved, 'The original Local query must complete before reopening');
  const original = saved;
  const local = await open(localOptions);
  await withFixtureClientCleanup(local, async () => {
    const recovery = local.recoverRequest(JSON.parse(JSON.stringify(original.target)));
    const observed = await recovery.lookup();
    assert.equal(observed.kind, 'ready');
    assert.deepEqual((await recovery.attach(observed)).ref, original.ref.run);
    assert.deepEqual(await (await local.attach(original.ref.run)).result(original.ref.resultName).all(),
      [{id: 1}, {id: 2}]);
    const attached = await local.attach(original.ref.run);
    const restored = await attached.status();
    assert.equal(restored.run_id, original.runId);
    assert.equal(restored.status, 'succeeded');
    assert.ok(observedRevision(restored, 'local restart') >= original.stateRevision);
    const reread = await attached.status();
    assertObservedTransition(restored, reread, 'local restart reread');
    assert.equal(observedRevision(reread, 'local reread'), restored.revision,
      'A stable original Run read must not advance its revision');
    await assert.rejects(attached.wait({since: restored.revision, signal: AbortSignal.timeout(250)}),
      {code: 'WaitTimeout'});
    assert.equal(localStarts.starts.length, 3, 'reopen/attach/wait must not repeat physical dispatch');
  });
});

async function exerciseLostReply(remote: Client, counter: PhysicalStarts) {
  const before = counter.starts.length;
  const originalFetch = globalThis.fetch;
  let lost = false;
  globalThis.fetch = async (...args) => {
    const response = await originalFetch(...args);
    if (!lost && new URL(args[0] instanceof Request ? args[0].url : args[0]).pathname.endsWith('/submit-intent')) {
      lost = true; await response.body!.cancel();
      throw new TypeError('Test-owned acceptance reply lost');
    }
    return response;
  };
  try {
    const query = remote.sql('SELECT 5 AS id', undefined, {submissionRef: remote.newSubmission({nonce: 'https-lost'})});
    let original: unknown;
    await assert.rejects(query, (error: ClientError) => {
      original = error; assert.equal(error.code, 'SubmissionUnknown');
      assert.equal(getSubmissionInput(error)!.requestId, 'https-lost'); return true;
    });
    await assert.rejects(query.all(), error => error === original);
    await assert.rejects(Reflect.apply(query.all, query, [{'~standard': {}}]), error => error === original);
    await assert.rejects(query.one({get maxRows(): never {throw new Error('local capture');}}),
      error => error === original);
    const recovery = remote.recoverRequest(original);
    const found = await recovery.lookup();
    assert.equal(found.kind, 'ready');
    const execution = await recovery.attach(found);
    assert.equal((await execution.wait()).status, 'succeeded');
    assert.deepEqual(await execution.result('main').all(), [{id: 5}]);
    await setImmediate();
    assert.deepEqual(counter.starts.slice(before), [execution.ref], 'lost reply must not cause resubmission');
    assert.equal(counter.starts.length, 4);
  } finally {globalThis.fetch = originalFetch;}
}

async function exerciseSdkOnly(entry: string, endpoint: string, counter: PhysicalStarts) {
  await new Promise<void>((resolve, reject) => {
    const child = spawn(process.execPath, [entry], {stdio: 'inherit',
      env: {...process.env, ACTQL_RELEASE_TEST_ENDPOINT: endpoint}});
    const timeout = setTimeout(() => child.kill('SIGTERM'), 60_000);
    child.once('error', error => {clearTimeout(timeout); reject(error);});
    child.once('close', code => {
      clearTimeout(timeout);
      code === 0 ? resolve() : reject(Error('SDKOnlyConsumerFailed:' + code));
    });
  });
  await setImmediate();
  assert.equal(counter.starts.length, 6, 'SDK-only README, reads and lookup must not repeat physical dispatch');
}

await test('adopted HTTPS Host', async t => {
  const counter = observePhysicalStarts();
  const directory = resolve('short-remote');
  const account = await readFile(join(directory, 'source/account.json'));
  const tls = {key: await readFile('remote.key'), cert: await readFile('remote.crt')};
  const host = await openInstalledRemoteHttpHost({directory, authorization: {
    principal: 'operator', connection: 'cli', realization: 'source-free-values',
    currentAccount: principal => principal === 'operator' ? account : undefined,
    observe: counter.observe,
  }, authenticate: header => header === 'Bearer short-token' ? 'operator' : undefined});
  const server = createServer(tls, host.handler);
  try {
    await new Promise<void>((done, reject) => {
      server.once('error', reject);
      server.listen(0, '127.0.0.1', done);
    });
    const address = server.address();
    assert.ok(address && typeof address !== 'string');
    const endpoint = `https://127.0.0.1:${address.port}/`;
    const remote = await connect({mode: 'remote', endpoint, token: 'short-token'});
    await withFixtureClientCleanup(remote, async () => {
      await t.test('check, rows, same Run and named result', async () => {
        await exercise(remote, counter, 'https');
      });
      await t.test('wait, status and abort', async wait => {
        await exerciseWait(remote, counter, 'https', wait);
      });
      await t.test('lost acceptance reply and original recovery', async () => {
        await exerciseLostReply(remote, counter);
      });
      const entry = process.env.ACTQL_SDK_ONLY_ACCEPTANCE;
      if (entry) await t.test('SDK-only HTTPS consumer', async () => {
        await exerciseSdkOnly(entry, endpoint, counter);
      });
    });
  } finally {
    server.closeAllConnections();
    try {
      if (server.listening) await new Promise<void>((done, reject) =>
        server.close(error => error ? reject(error) : done()));
    } finally {
      const closeDeadline = new AbortController();
      try {
        await Promise.race([host.close(), delay(5000, undefined, {signal: closeDeadline.signal}).then(() => {
          assert.fail('HTTPS Host did not finish closing after the cancelled reads');
        })]);
      } finally {closeDeadline.abort();}
    }
  }
});

await test('Local delegated preparation refusal', async () => {
  const heldStarts = observePhysicalStarts();
  const held = await open({stateDir: resolve('short-held'), installation: {
    authorization: {observe: heldStarts.observe}}});
  await withFixtureClientCleanup(held, async () => {
    const query = held.sql('SELECT 6 AS id', undefined, {submissionRef: held.newSubmission({nonce: 'held-query'})});
    let original: unknown;
    await assert.rejects(query, (error: ClientError) => {
      original = error; assert.equal(error.code, 'SubmissionPreparationFailed');
      const outcome = getSubmissionOutcome(error);
      assert.equal(outcome?.kind, 'preparation_failed');
      assert.equal(outcome.problem.code, 'ACTQL_E_DELEGATION_UNAVAILABLE');
      assert.equal(error.execution, undefined); assert.equal(error.executionRef, undefined);
      assert.equal(getSubmissionInput(error)!.requestId, 'held-query'); return true;
    });
    await assert.rejects(query, error => error === original);
    await assert.rejects(Reflect.apply(query.all, query, [{'~standard': {}}]), error => error === original);
    await assert.rejects(query.scalar({get maxRows(): never {throw new Error('local capture');}}),
      error => error === original);
    const recovery = held.recoverRequest(original);
    const observation = await recovery.lookup();
    assert.equal(observation.kind, 'preparation_failed');
    assert.deepEqual(observation, getSubmissionOutcome(original));
    // Exercise the JavaScript-only invalid call through the installed SDK.
    await assert.rejects(Reflect.apply(recovery.attach, recovery, [observation]),
      {code: 'InvalidRequestRecoveryObservation'});
    assert.deepEqual((await held.checkpoints()).items, []);
    assert.equal(heldStarts.starts.length, 0);
  });
});
