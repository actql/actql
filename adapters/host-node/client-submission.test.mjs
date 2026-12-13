import assert from 'node:assert/strict';
import {mkdtemp, readFile, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {localSqliteCombinedFormat} from '../store-local/local-sqlite-format.generated.mjs';
import test from 'node:test';
import {DatabaseSync} from 'node:sqlite';
import {connectInProcess} from '../../packages/sdk/host-port.mjs';
const moon = await import(process.env.ACTQL_TEST_COMMON_RUNTIME ?? new URL(
  '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', import.meta.url));
import {boundedPrimarySql} from './client-request-journal-sql.mjs';
import {createNodeInProcessClientHost} from './in-process-client.mjs';
import {validCheckOutcome} from '../../packages/client-wire/index.mjs';
import {installNodeClientCheck} from './client-check.mjs';
import {canonicalText} from '../../scripts/check-canonical-json.mjs';
import {prepareOrdinarySourceManagedInstallation} from './ordinary-source-managed.mjs';

const valuesWire = JSON.parse(await readFile(new URL(
  '../../packages/sdk/fixtures/values.environment.json', import.meta.url), 'utf8'));
const valuesEnvironment = moon.clientProgramCheckEnvironment(canonicalText(valuesWire),
  valuesWire.evidence_bundle_cid, false, false, true, false, false, false, false);
assert.ok(valuesEnvironment);

const principalId = 'submission-principal';

async function lookupClient(t, f, observe = value => f.service.lookupSubmission(value), ingress = {}) {
  const profile = {version: 'actql-client-host/0.1', mode: 'local', owner: 'local',
    durability: 'durable', scopeRef: 'submission-test', capabilities: [],
    submissionEpoch: f.ref.epoch, limits: {maxReadWireBytes: 4096,
      maxRowWireBytes: 1024, maxRowRetainedValueBytes: 1024,
      maxRetainedValueBytes: 4096, maxRows: 10, maxBatchRows: 10,
      maxBatchRetainedValueBytes: 2048}};
  const client = await connectInProcess({mode: 'local', owner: 'local'},
    createNodeInProcessClientHost({authenticate: () => principalId,
      authorizeConnection: () => true, negotiate: () => profile,
      lookupSubmission: observe, maxRowBytes: 65536, ...ingress}));
  t.after(() => client.close());
  return client;
}

async function acceptedLookupFixture(t) {
  const root = await mkdtemp(join(tmpdir(), 'combined-installed-lookup-'));
  const directory = join(root, 'host');
  const {connectEmbeddedLocal} = await import('./embedded-local.mjs');
  const open = () => connectEmbeddedLocal({mode: 'local', owner: 'local', durability: 'durable',
    installation: {directory}});
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const client = await open();
  t.after(async () => {
    await client?.close();
    await rm(root, {recursive: true, force: true});
  });
  const ref = client.newSubmission({nonce: 'original'});
  const f = {ref,
    service: {lookupSubmission: ({submissionRef}) => client.lookupSubmission(submissionRef)},
    get counts() {
      const db = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile), {readOnly: true});
      try {
        const {preparations, submissions} = db.prepare(`SELECT
          (SELECT COUNT(*) FROM actql_records WHERE namespace = 'client_submitted_intents') AS preparations,
          (SELECT COUNT(*) FROM actql_records WHERE namespace = 'client_runs') AS submissions`).get();
        return {preparations, submissions};
      } finally {db.close();}
    }};
  const run = await client.startSource('SELECT 1 AS value', {format: 'sql', submissionRef: ref});
  assert.equal((await run.wait()).status, 'succeeded');
  const original = await client.lookupSubmission(ref);
  assert.equal(original.kind, 'ready');
  return {f, original};
}

test('public submission lookup keeps live signals outside the canonical request and original identity', async t => {
  const {f, original} = await acceptedLookupFixture(t);
  const snapshots = [];
  const client = await lookupClient(t, f, value => {
    assert.equal(Object.hasOwn(value, 'signal'), false);
    assert.ok(Object.isFrozen(value));
    snapshots.push(value);
    return f.service.lookupSubmission(value);
  });
  for (const kind of ['omitted-before', 'plain', 'timeout', 'omitted-after']) {
    const signal = kind === 'plain' ? new AbortController().signal :
      kind === 'timeout' ? AbortSignal.timeout(15000) : undefined;
    const started = performance.now();
    const found = await client.lookupSubmission(f.ref, signal === undefined ? undefined : {signal});
    t.diagnostic(JSON.stringify({kind, durationMs: performance.now() - started}));
    assert.equal(signal?.aborted ?? false, false);
    assert.deepEqual(found, original);
    assert.deepEqual(found.admission.ref, original.admission.ref);
  }
  assert.equal(snapshots.length, 4);
  assert.deepEqual(f.counts, {preparations: 1, submissions: 1}, 'lookup never resubmits the original');
  assert.deepEqual(await client.lookupSubmission(f.ref), original);
});

test('public submission lookup rejects pre-abort without entering its handler', async t => {
  const {f, original} = await acceptedLookupFixture(t);
  let calls = 0;
  const client = await lookupClient(t, f, value => {calls++; return f.service.lookupSubmission(value);});
  const started = performance.now();
  await assert.rejects(client.lookupSubmission(f.ref, {signal: AbortSignal.abort()}),
    {code: 'ClientHostFailure'});
  t.diagnostic(JSON.stringify({kind: 'already-aborted', durationMs: performance.now() - started}));
  assert.equal(calls, 0);
  assert.deepEqual(await client.lookupSubmission(f.ref), original);
  assert.deepEqual(f.counts, {preparations: 1, submissions: 1});
});

test('public submission lookup observes later abort after handler settlement without cancelling the original', async t => {
  const {f, original} = await acceptedLookupFixture(t);
  let enter, release, settled = false, returned = false;
  const entered = new Promise(resolve => {enter = resolve;});
  const gate = new Promise(resolve => {release = resolve;});
  const client = await lookupClient(t, f, async value => {
    enter();
    await gate;
    const found = await f.service.lookupSubmission(value);
    assert.deepEqual(found, original);
    settled = true;
    return found;
  });
  const controller = new AbortController();
  const reference = structuredClone(f.ref);
  const started = performance.now();
  const pending = client.lookupSubmission(reference, {signal: controller.signal});
  const rejected = assert.rejects(pending, error => {
    assert.equal(settled, true, 'the original handler retains custody until it settles');
    returned = true;
    return error.code === 'ClientHostFailure';
  });
  try {
    await entered;
    reference.nonce = 'caller-mutation-after-intake';
    controller.abort();
    await Promise.resolve();
    assert.equal(returned, false, 'this is not an interruptible service or early custody release');
  } finally {release();}
  await rejected;
  t.diagnostic(JSON.stringify({kind: 'later-aborted-after-settlement', durationMs: performance.now() - started}));
  assert.deepEqual(await client.lookupSubmission(f.ref), original);
  assert.deepEqual(f.counts, {preparations: 1, submissions: 1});
});

for (const stage of ['authenticate', 'authorizeConnection']) {
  test(`public submission lookup abort during awaited ${stage} never enters the handler`,
    {timeout: 5000}, async t => {
      const {f, original} = await acceptedLookupFixture(t);
      let enter, release, paused = false, calls = 0;
      const entered = new Promise(resolve => {enter = resolve;});
      const gate = new Promise(resolve => {release = resolve;});
      const client = await lookupClient(t, f, value => {
        calls++;
        return f.service.lookupSubmission(value);
      }, {[stage]: async () => {
        if (paused) {enter(); await gate;}
        return stage === 'authenticate' ? principalId : true;
      }});
      paused = true;
      const controller = new AbortController();
      const started = performance.now();
      // Ordinary abort reasons keep the existing sanitized error taxonomy;
      // this does not introduce a cancellation wire code or interrupt the gate.
      const rejected = assert.rejects(client.lookupSubmission(f.ref,
        {signal: controller.signal}), {code: 'ClientHostFailure'});
      try {await entered; controller.abort();}
      finally {release();}
      await rejected;
      t.diagnostic(JSON.stringify({kind: `abort-during-${stage}`, durationMs: performance.now() - started}));
      assert.equal(calls, 0);
      paused = false;
      assert.deepEqual(await client.lookupSubmission(f.ref), original);
      assert.deepEqual(f.counts, {preparations: 1, submissions: 1});
    });
}

test('public submission lookup preserves sanitized handler rejection when its signal also aborts',
  {timeout: 5000}, async t => {
    const {f, original} = await acceptedLookupFixture(t);
    let enter, release, rejectHandler = true, calls = 0;
    const entered = new Promise(resolve => {enter = resolve;});
    const gate = new Promise(resolve => {release = resolve;});
    const privateFailure = Object.assign(new Error('private lookup details'),
      {code: 'ClientRequestLookupDenied', cause: new Error('private cause'), stack: 'private handler stack'});
    const client = await lookupClient(t, f, async value => {
      calls++;
      if (!rejectHandler) return f.service.lookupSubmission(value);
      enter();
      await gate;
      throw privateFailure;
    });
    const controller = new AbortController();
    const started = performance.now();
    const rejected = assert.rejects(client.lookupSubmission(f.ref, {signal: controller.signal}), error => {
      assert.notStrictEqual(error, privateFailure);
      assert.equal(error.code, 'ClientRequestLookupDenied');
      assert.equal(error.status, 403);
      assert.equal(error.cause, undefined);
      assert.doesNotMatch(error.stack ?? '', /private handler stack/);
      assert.doesNotMatch(error.message, /private/);
      return true;
    });
    try {await entered; controller.abort();}
    finally {release();}
    await rejected;
    t.diagnostic(JSON.stringify({kind: 'handler-rejection-and-abort', durationMs: performance.now() - started}));
    assert.equal(calls, 1);
    rejectHandler = false;
    assert.deepEqual(await client.lookupSubmission(f.ref), original);
    assert.deepEqual(f.counts, {preparations: 1, submissions: 1});
  });

test('selected Journal metadata envelope derives durable/inspection policy and SQL operands share one total', async () => {
  const {default: recipe} = await import('./host-journal-service-recipe.cjs');
  const selected = recipe.declareHostJournalServiceRecipe(Object.freeze({}));
  assert.equal(selected.numericalBackingClaim, false);
  const limits = selected.journal;
  assert.equal(limits.primaryExecutionLimits.maxParameterBytes,
    Math.min(limits.maxDatabaseBytes, limits.maxInspectionBytes));
  assert.equal(limits.maxRunDefinitionWireBytes, limits.primaryExecutionLimits.maxParameterBytes);
  const database = new DatabaseSync(':memory:');
  const sql = boundedPrimarySql(database,
    {maxPreparedStatements: 1, maxSqlBytes: 64, maxTotalSqlBytes: 64},
    {maxParameters: 4, maxParameterBytes: 16, maxResultRows: 1});
  try {
    const statement = sql.database.prepare('SELECT ? AS left_value, ? AS right_value');
    assert.equal(statement.get('12345678', '12345678').right_value, '12345678');
    assert.throws(() => statement.get('12345678', '123456789'), {code: 'ClientRequestJournalSqlUnavailable'});
    assert.equal(statement.get('猫'.repeat(5), 'x').right_value, 'x');
    assert.throws(() => statement.get('猫'.repeat(5), 'xx'), {code: 'ClientRequestJournalSqlUnavailable'});
  } finally {
    database.close();
    sql.retireClosedNativeAliases();
  }
});

test('original Request compiled Check observation uses actual parent preparation report and retirement', async () => {
  const publication = {environmentCid: moon.clientProgramCheckingEnvironmentCid(valuesEnvironment), aliases: []};
  const preparedEnvironment = moon.clientProgramPreparePublicSourceEnvironment(valuesEnvironment, JSON.stringify(publication));
  assert.ok(preparedEnvironment);
  const registry = await readFile(new URL('../../spec/dependencies/aoa-pipeline-registry.json', import.meta.url), 'utf8');
  const contracts = JSON.parse(await readFile(new URL('../../spec/contracts/actql-aoa.json', import.meta.url), 'utf8'));
  const {checked} = await import('../host-common/runtime-result.mjs');
  const admission = checked(moon.clientPrepareInstalledSequenceContracts(registry,
    JSON.stringify(contracts.execution_contracts['REL.values']), undefined, undefined));
  const context = Object.freeze({runtime: moon, environment: valuesEnvironment,
    preparedEnvironment, retainedRelationOutput: false});
  const originals = {installation: {sequenceContractOriginal: {moon, admission}}};
  const view = await prepareOrdinarySourceManagedInstallation(originals, {
    validator(actual) {assert.strictEqual(actual, originals);},
    preparationContext(actual) {assert.strictEqual(actual, originals); return context;},
  }, false);
  const checker = installNodeClientCheck({moon, environment: valuesEnvironment, publication});
  // Independent invalid operator argument, checked by the real original Core.
  const program = {version: 'actql/0.1', id: 'original-observation', stages: [{id: 's', inputs: {},
    steps: [{values: {schema: {id: {type: 'number', nullable: false}}, rows: []}, as: 'v'},
      {take: -1, as: 'bad'}], results: {rows: {from: 'bad', fields: ['id']}}}],
    results: {rows: {from: {stage: 's', result: 'rows'}}}};
  const originalConnection = Object.freeze({mode: 'local', owner: 'local',
    consentRefs: Object.freeze([]), runners: Object.freeze([])});
  const request = {};
  const receipt = view.beforeSourceSnapshot('program', program, {parameters: null}, originalConnection);
  const {snapshotClientRequest} = await import('../../packages/client-wire/index.mjs');
  const body = view.captureSourceSnapshot(receipt, {kind: 'program', input: program, parameters: null}, snapshotClientRequest);
  view.bindSourceSnapshot(receipt, body); view.bindSourceRequest(receipt, body, request);
  let failure;
  try {
    await assert.rejects(view.fundedPreparation(request, valuesEnvironment), error => {
      assert.equal(error.code, 'ClientProgramInvalidInput'); failure = error; return true;
    });
    const outcome = await view.observeOriginalCheckOutcome(request, failure, project =>
      checker.projectOriginal({principalId, kind: 'program', scope: 'bound_input',
        input: body.input, parameters: body.parameters}, project));
    assert.equal(validCheckOutcome(outcome), true); assert.equal(outcome.report.verdict, 'invalid');
    assert.equal(outcome.report.scope.kind, 'bound_input');
    assert.equal(outcome.report.inputs[0].byte_length, Buffer.byteLength(JSON.stringify(body.input)));
    assert.equal(view.observeOriginalCheckOutcome(request, new Error('foreign failure'), () =>
      assert.fail('No metadata for a foreign failure')), undefined);
    view.finishSourceProducer(receipt, 'failed');
    assert.equal(await view.observeOriginalCheckOutcome(request, failure, () =>
      assert.fail('No metadata after original retirement')), undefined);
  } finally {await view.close();}
});

async function combinedRetirementProcess(t) {
  const {execFile} = await import('node:child_process');
  const {promisify} = await import('node:util');
  const {fileURLToPath} = await import('node:url');
  const location = fileURLToPath(new URL('./fixtures/combined-submission-retirement-process.fixture.mjs', import.meta.url));
  const root = await mkdtemp(join(tmpdir(), 'actql-combined-submitted-retirement-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const run = phase => promisify(execFile)(process.execPath, [location, root, phase]);
  const withRows = observe => {
    const db = new DatabaseSync(join(root, 'state', 'client.sqlite3'));
    try {return observe(db);}
    finally {db.close();}
  };
  const counts = () => withRows(db => ({...db.prepare(`SELECT
    (SELECT count(*) FROM actql_records WHERE namespace='client_submitted_intents') AS live,
    (SELECT CAST(body AS TEXT) FROM actql_records WHERE namespace='client_submitted_intent_custody') AS issued,
    (SELECT CAST(body AS TEXT) FROM actql_records WHERE namespace='client_submitted_intent_retirement') AS retired,
    (SELECT count(*) FROM actql_records WHERE namespace='client_submission_restarts' AND record_key<>'issued') AS links,
    (SELECT count(*) FROM actql_records WHERE namespace='client_runs') AS runs`).get()}));
  await run('prepare');
  return {run, withRows, counts};
}

const originalCombinedCounts = {live: 1, issued: '1', retired: null, links: 0, runs: 0};
for (const [phase, expected] of [
  ['before', originalCombinedCounts],
  ['after', {live: 1, issued: '2', retired: '1', links: 1, runs: 0}],
  ['standalone-before', originalCombinedCounts],
  ['standalone-after', {live: 0, issued: '1', retired: '1', links: 0, runs: 0}],
]) {
  test(`combined submitted ${phase.startsWith('standalone') ? 'retirement alone' : 'retirement and restart'} is atomic if the Host stops ${phase.split('-').at(-1)} COMMIT`, async t => {
    const {run, counts} = await combinedRetirementProcess(t);
    await assert.rejects(run(phase), {signal: 'SIGKILL'});
    await run(`inspect-${phase}`);
    assert.deepEqual(counts(), expected);
  });
}

test('combined submitted retirement refuses a different owner, a wrong revision, and a public acknowledgement alone', async t => {
  const {run, counts} = await combinedRetirementProcess(t);
  for (const probe of ['wrong-owner', 'wrong-revision']) {
    await run(probe);
    assert.deepEqual(counts(), originalCombinedCounts);
  }
});

test('combined retirement and restart replays its committed binding after kill without another Write', async t => {
  const {run, counts} = await combinedRetirementProcess(t);
  await assert.rejects(run('after'), {signal: 'SIGKILL'});
  const before = counts();
  assert.deepEqual(before, {live: 1, issued: '2', retired: '1', links: 1, runs: 0});
  await run('retry-after');
  assert.deepEqual(counts(), before);
});

test('combined standalone retirement retains restart custody after the last live submission is retired', async t => {
  const {run, counts} = await combinedRetirementProcess(t);
  await run('retire-only');
  await run('inspect-archived');
  assert.deepEqual(counts(), {live: 0, issued: '2', retired: '2', links: 1, runs: 0});
});

for (const [problem, mutate] of [
  ['only the usage revision advances', db => {
    const updated = db.prepare(`UPDATE actql_records SET revision=revision+1
      WHERE namespace='client_submitted_intent_usage' AND record_key='retained'`).run();
    assert.equal(updated.changes, 1);
  }],
  ['the retirement tally is absent', db => db.exec("DELETE FROM actql_records WHERE namespace='client_submitted_intent_retirement'")],
  ['the restart link and its tally are absent', db => db.exec("DELETE FROM actql_records WHERE namespace='client_submission_restarts'")],
  ['the restart link differs with the same byte count', db => {
    const {key, body} = db.prepare("SELECT record_key AS key, body FROM actql_records WHERE namespace='client_submission_restarts' AND record_key <> 'issued'").get();
    const previous = JSON.parse(Buffer.from(body).toString('utf8'));
    const alternative = previous.actor.startsWith('x') ? 'y' : 'x';
    const changed = Buffer.from(JSON.stringify({...previous, actor: alternative.repeat(Buffer.byteLength(previous.actor))}));
    assert.equal(changed.byteLength, body.byteLength);
    db.prepare("UPDATE actql_records SET body=? WHERE namespace='client_submission_restarts' AND record_key=?").run(changed, key);
  }],
]) {
  test(`combined Host refuses to open when ${problem}`, async t => {
    const {run, withRows} = await combinedRetirementProcess(t);
    await assert.rejects(run('after'), {signal: 'SIGKILL'});
    await run('inspect-after');
    withRows(mutate);
    await run('corrupt');
  });
}
