import test from 'node:test';
import {execFile} from 'node:child_process';
import {promisify} from 'node:util';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {mkdir, mkdtemp, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {setImmediate as nextTurn, setTimeout as delay} from 'node:timers/promises';
import {DatabaseSync, StatementSync} from 'node:sqlite';
import {realpathSync} from 'node:fs';
import {localSqliteFormat} from '../store-local/local-sqlite-format.generated.mjs';
import {canonicalJson} from '../../packages/sdk/host-port.mjs';
import {connect, open} from '../../packages/node/index.mjs';
import {getSubmissionOutcome, RequestHeld} from '../../packages/sdk/index.mjs';
import {adoptValuesHost} from './fixtures/adopted-values-host.mjs';
import {adoptNativeLocalForTest, nativeLocalAdoptionRuntimeForTest} from '../../scripts/fixtures/native-local-adoption.mjs';
const program = (n: number) => ({version:'actql/0.1',id:'custody-public',stages:[{id:'main',inputs:{},
  steps:[{as:'v',values:{schema:{x:{type:'number',nullable:false}},rows:[{x:n}]}}],
  results:{rows:{from:'v',fields:['x']}}}],results:{answer:{from:{stage:'main',result:'rows'}}}});
async function adoptPreparationFixture(prefix: string) {
  const root = realpathSync(await mkdtemp(join(tmpdir(),prefix)));
  const stateDir = join(root,'install');
  const cleanup = () => rm(root,{recursive:true,force:true});
  try {
    await adoptNativeLocalForTest({directory: stateDir});
    return {stateDir, cleanup};
  } catch (error) {
    await cleanup();
    throw error;
  }
}
test('retired Pure preparation preserves saved plan and original lookup after reopen', async () => {
  const {stateDir, cleanup} = await adoptPreparationFixture('actql-preparation-retire-');
  let db = await open({stateDir});
  try {
    const original = program(7), submissionRef = db.newSubmission({nonce:'preparation-custody-original'});
    const run = await db.run(original,{submissionRef,attemptId:'first'});
    assert.equal((await run.wait()).status,'succeeded');
    const before = await run.explain();
    const ref = run.ref;
    assert.deepEqual(await run.result('answer').all(),[{x:7}]);
    await db.close(); db = await open({stateDir});
    const retained = await db.attach(ref);
    assert.deepEqual(await retained.explain(),before);
    assert.deepEqual(await retained.result('answer').all(),[{x:7}]);
    const lookup = await db.lookupSubmission(submissionRef);
    assert.equal(lookup.kind,'ready'); assert.deepEqual(lookup.admission.ref,ref);
    assert.equal(original.stages[0].steps[0].values.rows[0].x,7);
  } finally {await db.close();await cleanup();}
});
test('concurrent Pure preparation owners cannot retire each other', async t => {
  const {stateDir, cleanup} = await adoptPreparationFixture('actql-preparation-concurrent-');
  t.after(cleanup);
  const db = await open({stateDir});
  try {
    const runs = await Promise.all(Array.from({length:4},(_,n)=>db.run(program(n))));
    await Promise.all(runs.map(async(run,n)=>{
      assert.equal((await run.wait()).status,'succeeded');
      assert.deepEqual(await run.result('answer').all(),[{x:n}]);
      await run.explain();
    }));
  } finally {await db.close();}
});
test('aborting a waiting saved Result read leaves the live delivery and Journal intact', async t => {
  const {stateDir, cleanup} = await adoptPreparationFixture('actql-delivery-turn-');
  const host = await open({stateDir});
  t.after(async () => {await host.close(); await cleanup();});
  const input = program(0);
  const expected = Array.from({length:16}, (_, x) => ({x}));
  input.stages[0].steps[0].values.rows = expected;
  const run = await host.run(input);
  assert.equal((await run.wait()).status,'succeeded');
  const result = run.result('answer');
  const active = result.rows()[Symbol.asyncIterator]();
  const journal = new DatabaseSync(join(stateDir, 'state/client.sqlite3'), {readOnly: true});
  try {
    assert.deepEqual(await active.next(), {done:false,value:expected[0]});
    const attempts = journal.prepare("SELECT COUNT(*) AS n FROM actql_records WHERE namespace='delivery_attempt'");
    const before = attempts.get()!.n;
    const controller = new AbortController();
    const queued = result.rows({signal:controller.signal});
    const stopped = assert.rejects(queued[Symbol.asyncIterator]().next(), {code:'ResultReadUnknown'});
    await nextTurn();
    controller.abort();
    assert.equal(await Promise.race([stopped.then(() => true), delay(3000,false,{ref:false})]), true);
    assert.equal(queued.rowsYielded(), 0);
    assert.equal(attempts.get()!.n, before);
    const remaining = [];
    for (let row = await active.next(); !row.done; row = await active.next()) remaining.push(row.value);
    assert.deepEqual(remaining, expected.slice(1));
    assert.deepEqual(await result.all(), expected);
  } finally {
    await active.return?.();
    journal.close();
  }
});
test('demanded scalar failure retires the same Pure preparation without poisoning the next query', async () => {
  const {stateDir, cleanup} = await adoptPreparationFixture('actql-preparation-failure-');
  const db = await open({stateDir});
  try {
    const run = await db.run('SELECT 1 / 0 AS x',{format:'sql'});
    assert.equal((await run.wait({signal:AbortSignal.timeout(10000)})).status,'failed');
    await run.explain();
    assert.deepEqual(await db.sql('SELECT 9 AS x').all(),[{x:9}]);
  } finally {await db.close();await cleanup();}
});

// Whole-Run policy maxima no longer imply a pre-admission body deficit.
// Real exhaustion/cleanup remains covered by metadata_capacity_refusal_wbtest:
// "actual metadata growth exhaustion preserves the same Run attempt and cleanup".
test('source-free incremental preparation preserves original submissions across small UNION and aggregate plans', {timeout:30000}, async () => {
  const {stateDir, cleanup} = await adoptPreparationFixture('actql-source-free-capacity-');
  let db=await open({stateDir});
  const accepted=[];
  let success=false;
  try {
    for(const [aggregate,count] of [[false,4],[false,5],[true,3],[true,4]] as const) {
      const branches=Array.from({length:count},(_,i)=>`SELECT ${i+1} AS x`).join(' UNION ALL ');
      const query=`SELECT ${aggregate?'SUM(x) AS v':'x'} FROM (${branches})`;
      const submissionRef=db.newSubmission({nonce:`capacity-${aggregate?'sum':'select'}-${count}`});
      const run=await db.run(query,{format:'sql',submissionRef});
      const ref=run.ref;
      const expected=aggregate?[{v:count*(count+1)/2}]:Array.from({length:count},(_,i)=>({x:i+1}));
      assert.equal((await run.wait({signal:AbortSignal.timeout(10000)})).status,'succeeded');
      assert.deepEqual(await run.result('main').all(),expected);
      const outcome=await db.lookupSubmission(submissionRef);
      assert.equal(outcome.kind,'ready');assert.deepEqual(outcome.admission.ref,ref);
      accepted.push({submissionRef,ref,outcome,expected});
    }
    assert.deepEqual(await db.sql('SELECT 9 AS x').all(),[{x:9}]);
    await db.close(); db=await open({stateDir});
    for(const {submissionRef,ref,outcome,expected} of accepted) {
      assert.deepEqual(await db.lookupSubmission(submissionRef),outcome);
      const restored=await db.attach(ref);
      assert.deepEqual(restored.ref,ref);
      assert.equal((await restored.wait({signal:AbortSignal.timeout(10000)})).status,'succeeded');
      assert.deepEqual(await restored.result('main').all(),expected);
    }
    success=true;
  } finally {
    await db.close();
    if(success) await cleanup();
    else console.error('preserved incremental preparation state',stateDir);
  }
});

test('the selected Run Plan refuses replaced compiler bytes without rebuilding the saved original', async t => {
  const {stateDir, cleanup} = await adoptPreparationFixture('actql-retained-plan-original-');
  const host = await open({stateDir});
  t.after(async () => {await host.close(); await cleanup();});
  const original = await host.run(program(7));
  assert.equal((await original.wait({signal: AbortSignal.timeout(10000)})).status, 'succeeded');
  const first = await original.explain();
  const sqlite = new DatabaseSync(join(stateDir, 'state/client.sqlite3'));
  try {
    const rows = sqlite.prepare(`SELECT record_key AS key, revision, CAST(body AS TEXT) AS body
      FROM actql_records WHERE namespace = 'client_runs'`).all();
    assert.equal(rows.length, 1);
    const {key, body, revision} = rows[0]!;
    assert(typeof key === 'string' && typeof body === 'string' && typeof revision === 'number');
    const retained = JSON.parse(body);
    const representation = retained.run_observation_originals;
    const evidence = typeof representation === 'string' ? JSON.parse(representation) : representation;
    const plan = JSON.parse(evidence.plan);
    const view = JSON.parse(plan.plan_view);
    assert.deepEqual(view, first.plan_view);
    const exact = sqlite.prepare("UPDATE actql_records SET body = ? WHERE namespace = 'client_runs' AND record_key = ?");
    const selected = sqlite.prepare("SELECT revision, CAST(body AS TEXT) AS body FROM actql_records WHERE namespace = 'client_runs' AND record_key = ?");
    for (const wire of [canonicalJson({...view, provider_io: 1}, {dataKeys: true}), 'x'.repeat(65537)]) {
      const replacedEvidence = {...evidence, plan: canonicalJson({...plan, plan_view: wire}, {dataKeys: true})};
      const replaced = canonicalJson({...retained, run_observation_originals: typeof representation === 'string'
        ? canonicalJson(replacedEvidence, {dataKeys: true}) : replacedEvidence}, {dataKeys: true});
      assert.equal(exact.run(Buffer.from(replaced), key).changes, 1);
      await assert.rejects(original.explain(), {code: 'ClientHostFailure'});
      assert.deepEqual({...selected.get(key)}, {revision, body: replaced});
    }
    assert.equal(exact.run(Buffer.from(body), key).changes, 1);
    assert.deepEqual(await original.explain(), first);
    assert.equal((await original.status()).status, 'succeeded');
  } finally {sqlite.close();}
});

test('a refused combined Run Write rolls back its original plan and admission together', async t => {
  const {stateDir, cleanup} = await adoptPreparationFixture('actql-retained-plan-write-');
  const path = join(stateDir, 'state/client.sqlite3');
  const prepare = DatabaseSync.prototype.prepare;
  const run = StatementSync.prototype.run;
  const statements = new WeakSet<StatementSync>();
  let refused = 0, stagedPlan = false, allow = false;
  t.mock.method(DatabaseSync.prototype, 'prepare', function(this: DatabaseSync, sql: string) {
    const statement = prepare.call(this, sql);
    if (/^INSERT INTO (?:main\.)?actql_records\(/u.test(sql) && this.location('main') === path) {
      statements.add(statement);
    }
    return statement;
  });
  t.mock.method(StatementSync.prototype, 'run', function(this: StatementSync, ...args: Parameters<StatementSync['run']>) {
    if (!allow && statements.has(this)) {
      const first = args[0];
      const namespace = typeof first === 'object' && first !== null && '?1' in first ? first['?1'] : first;
      if (namespace === 'client_run_reference_index' && stagedPlan) {
        refused++;
        throw Object.assign(new Error('FixtureRunPlanWriteRefused'), {code: 'EIO'});
      }
      if (namespace === 'client_runs') {
        const body = typeof first === 'object' && first !== null && '?3' in first ? first['?3'] : args[2];
        assert(body instanceof Uint8Array);
        const record = JSON.parse(Buffer.from(body).toString('utf8'));
        assert.equal(typeof JSON.parse(record.run_observation_originals).plan, 'string');
        const written = Reflect.apply(run, this, args);
        assert.equal(Number(written.changes), 1);
        stagedPlan = true;
        return written;
      }
    }
    return Reflect.apply(run, this, args);
  });
  const host = await open({stateDir});
  t.after(async () => {await host.close(); await cleanup();});
  const submissionRef = host.newSubmission({nonce: 'original-plan-rollback'});
  await assert.rejects(host.run(program(3), {submissionRef}), {code: 'SubmissionUnknown'});
  assert.equal(refused, 1);
  const sqlite = new DatabaseSync(join(stateDir, 'state/client.sqlite3'), {readOnly: true});
  try {
    const count = sqlite.prepare('SELECT COUNT(*) as n FROM actql_records WHERE namespace = ?');
    for (const namespace of ['client_runs', 'client_run_id_index', 'client_run_reference_index']) {
      assert.equal(count.get(namespace)?.n, 0, namespace);
    }
    const preserved = await host.lookupSubmission(submissionRef);
    assert.equal(preserved.kind, 'preparing');
    allow = true;
    const successor = await host.run(program(3));
    assert.equal((await successor.wait()).status, 'succeeded');
    assert.deepEqual((await successor.explain()).run_ref, successor.ref);
    assert.equal(count.get('client_runs')?.n, 1);
    assert.equal(count.get('client_run_reference_index')?.n, 1);
  } finally {sqlite.close();}
});

test('cold Explanation refuses foreign Facts and bounds the physical read before copying', async t => {
  const {stateDir, cleanup} = await adoptPreparationFixture('actql-retained-facts-read-');
  let host: Awaited<ReturnType<typeof open>> | undefined;
  let journal: DatabaseSync | undefined;
  t.after(async () => {
    try { await host?.close(); }
    finally {
      journal?.close();
      await cleanup();
    }
  });
  host = await open({stateDir});
  const original = await host.run(program(7));
  const initial = await original.wait({signal: AbortSignal.timeout(10000)});
  assert.equal(initial.status, 'succeeded');
  const expected = await original.explain();
  assert(expected.plan_view);
  const description = await original.result('answer').describe();
  assert.equal(expected.explanation.state, 'projected');
  await host.close();

  const sqlite = journal = new DatabaseSync(join(stateDir, 'state/client.sqlite3'));
  const namespace = 'client_run_explanation_originals';
  const select = sqlite.prepare('SELECT record_key AS key, revision, body FROM actql_records WHERE namespace=?');
  const retained = select.get(namespace);
  assert(typeof retained?.key === 'string' && retained.body instanceof Uint8Array && select.all(namespace).length === 1);
  const originalBody = Buffer.from(retained.body);
  const facts = JSON.parse(originalBody.toString('utf8'));
  const foreign = 'sha256:' + 'f'.repeat(64);
  assert.match(facts.parameter_values_cid, /^sha256:[0-9a-f]{64}$/u);
  assert.notEqual(facts.parameter_values_cid, foreign);
  const foreignFacts = {...facts, parameter_values_cid: foreign};
  const substituted = Buffer.from(canonicalJson(foreignFacts, {dataKeys: true}));
  const {self_cid: _selfCid, ...foreignBody} = foreignFacts;
  const foreignCid = 'sha256:' + createHash('sha256').update(canonicalJson(foreignBody, {dataKeys: true})).digest('hex');
  const sealedForeign = Buffer.from(canonicalJson({...foreignBody, self_cid: foreignCid}, {dataKeys: true}));
  assert.equal(substituted.length, originalBody.length, 'the substitution passes the length check');
  assert.equal(sealedForeign.length, originalBody.length);
  const {key} = retained;
  const update = sqlite.prepare('UPDATE actql_records SET body=? WHERE namespace=? AND record_key=?');
  const replace = (body: Uint8Array) => assert.equal(update.run(body, namespace, key).changes, 1);
  const savedRows = sqlite.prepare(`SELECT namespace, record_key, revision, body FROM actql_records
    WHERE namespace IN ('client_runs', 'committed_result', 'public_index', 'result_schema')
    ORDER BY namespace, record_key`);
  const originals = savedRows.all();
  assert.deepEqual(originals.map(row => row.namespace), ['client_runs', 'committed_result', 'public_index', 'result_schema']);

  const iterate = StatementSync.prototype.iterate;
  let readingExplanation = false;
  const reads: {kind: 'size' | 'body'; bytes: number}[] = [];
  t.mock.method(StatementSync.prototype, 'iterate', function(this: StatementSync,
    ...params: Parameters<StatementSync['iterate']>) {
    const cursor: ReturnType<StatementSync['iterate']> = Reflect.apply(iterate, this, params);
    if (!readingExplanation || !params.includes(namespace) || !params.includes(key)) return cursor;
    const kind = this.sourceSQL.startsWith('SELECT revision, length(body),') ? 'size'
      : this.sourceSQL === localSqliteFormat.copyExactRecord ? 'body' : undefined;
    assert(kind, this.sourceSQL);
    const next = cursor.next;
    cursor.next = (...args) => {
      const result = Reflect.apply(next, cursor, args);
      if (!result.done) {
        const values = Object.values(result.value);
        const body = values.find(value => value instanceof Uint8Array);
        if (kind === 'size') {
          assert.equal(body, undefined);
          reads.push({kind, bytes: Number(values[1])});
        } else {
          assert(body instanceof Uint8Array);
          reads.push({kind, bytes: body.byteLength});
        }
      }
      return result;
    };
    return cursor;
  });

  for (const [body, copies, code] of [
    [originalBody, 1, undefined],
    [substituted, 1, 'RunExplanationEncodingRejected'],
    [sealedForeign, 1, 'RunExplanationEncodingRejected'],
    [Buffer.alloc(1_000_000, 0x20), 1, 'RunExplanationReadLimit'],
    [Buffer.alloc(1_000_001, 0x20), 0, 'RunExplanationReadLimit'],
  ] as const) {
    replace(body);
    host = await open({stateDir});
    const saved = await host.attach(original.ref);
    reads.length = 0;
    readingExplanation = true;
    try {
      const observed = await saved.explain();
      assert.deepEqual(observed, code === undefined ? expected : {
        ...expected, explanation: {state: 'refused', code},
      });
      assert.deepEqual(observed.plan_view, expected.plan_view);
      assert.deepEqual(observed.execution_attempts, expected.execution_attempts);
    } finally {
      readingExplanation = false;
    }
    assert.deepEqual(reads, [{kind: 'size', bytes: body.length},
      ...(copies === 1 ? [{kind: 'body', bytes: body.length}] : [])]);
    assert.deepEqual(saved.ref, original.ref);
    const state = await saved.status();
    assert.equal(state.run_id, initial.run_id);
    assert.equal(state.status, initial.status);
    assert.deepEqual(state.control, initial.control);
    const result = saved.result('answer');
    assert.deepEqual(await result.describe(), description);
    assert.deepEqual(await result.all(), [{x: 7}]);
    assert.deepEqual(savedRows.all(), originals);
    const observed = select.get(namespace);
    assert.equal(observed?.revision, retained.revision);
    assert.deepEqual(Buffer.from(observed?.body as Uint8Array), body);
    t.diagnostic(JSON.stringify({code: code ?? 'projected', bytes: body.length, copies, sameRun: true, sameResult: true}));
    await host.close();
  }
  replace(originalBody);
  host = await open({stateDir});
  const reopened = await host.attach(original.ref);
  assert.deepEqual(await reopened.explain(), expected);
  assert.deepEqual(await reopened.result('answer').all(), [{x: 7}]);
  assert.deepEqual(savedRows.all(), originals);
});


test('a signed preparation admits only the saved attempt across processes', t => signedPreparation(t, 'initial'));
for (const mode of ['registered-sdk', 'registered-cli', 'missing-key'] as const) {
  test('adopted RunScope reviewer across processes / ' + mode, t => signedPreparation(t, mode));
}

async function preparationProcess(directory: string, data: object) {
  const {stdout} = await promisify(execFile)(process.execPath, ['--input-type=module', '--eval', `
    import assert from 'node:assert/strict';
    import {connect} from ${JSON.stringify(new URL('../../packages/node/index.mjs', import.meta.url).href)};
    import {getSubmissionOutcome, RequestHeld} from ${JSON.stringify(new URL('../../packages/sdk/index.mjs', import.meta.url).href)};
    const [directory, body] = process.argv.slice(1);
    const {input, requestId, missingKey, ref, submissionRef, signed} = JSON.parse(body);
    let starts = 0, submitted;
    const db = await connect({mode: 'local', owner: 'local', durability: 'durable',
      installation: {directory, authorization: {observe(event) {
        if (event === 'physical_start_reserved') starts++;
      }}}});
    try {
      if (input) {
        const identity = missingKey ? {submissionRef: db.newSubmission({nonce: requestId})} : {requestId};
        await assert.rejects(db.run(input, {...identity, attemptId: 'original-preparation'}), error => {
          if (!missingKey) assert(error instanceof RequestHeld);
          submitted = getSubmissionOutcome(error);
          assert.equal(submitted?.kind, missingKey ? 'preparation_failed' : 'held');
          if (missingKey) {
            assert.deepEqual(submitted.submissionRef, identity.submissionRef);
            assert.equal(submitted.problem.code, 'ACTQL_E_DELEGATION_UNAVAILABLE');
          }
          return true;
        });
        assert.deepEqual(await db.lookupSubmission(submitted.submissionRef), submitted);
        if (missingKey) assert.deepEqual((await db.checkpoints()).items, []);
      } else {
        const before = await db.lookupSubmission(submissionRef);
        assert.equal(before.kind, 'ready');
        assert.deepEqual(before.admission.ref, ref);
        if (signed) {
          const replay = await db.resolveCheckpoints([signed]);
          assert.deepEqual(replay.results.map(result => result.status), ['duplicate']);
        }
        const run = await db.attach(ref);
        assert.equal((await run.status()).status, 'succeeded');
        assert.deepEqual(await run.result('answer').all(), [{x: 17}]);
      }
    } finally {await db.close();}
    console.log(JSON.stringify({pid: process.pid, starts, submitted}));
  `, directory, JSON.stringify(data)], {timeout: 30_000});
  const result: {pid: number; starts: number; submitted?: ReturnType<typeof getSubmissionOutcome>} = JSON.parse(stdout);
  assert.notEqual(result.pid, process.pid);
  assert.equal(result.starts, 0);
  return result;
}

async function signedPreparation(t: import('node:test').TestContext,
  mode: 'initial' | 'registered-sdk' | 'registered-cli' | 'missing-key') {
  const root = realpathSync(await mkdtemp(join(tmpdir(), 'actql-run-scope-')));
  const directory = join(root, 'install');
  t.after(() => rm(root, {recursive: true, force: true}));
  const home = process.env.HOME;
  process.env.HOME = root;
  t.after(() => {
    if (home === undefined) delete process.env.HOME;
    else process.env.HOME = home;
  });
  const operator = join(root, '.config', 'actql');
  await mkdir(operator, {recursive: true, mode: 0o700});
  await writeFile(join(operator, 'host.json'), canonicalJson({version: 'actql-host/0.1'}),
    {flag: 'wx', mode: 0o600});
  await adoptValuesHost(directory, {resultNames: ['answer'], signedPreparation:
    mode === 'initial' ? true : mode === 'missing-key' ? mode : 'registered'});
  let starts = 0;
  const openHost = () => connect({mode: 'local', owner: 'local', durability: 'durable',
    installation: {directory, authorization: {observe(event) {
      if (event === 'physical_start_reserved') starts++;
    }}}});
  const requestId = 'signed-preparation';
  const input = program(17);
  // The registered SDK approver must recover the Preparation after its
  // submitter has exited. A missing key must also stay refused on reopen.
  const producer = mode === 'registered-sdk' || mode === 'missing-key'
    ? await preparationProcess(directory, {input, requestId, missingKey: mode === 'missing-key'}) : undefined;
  let db = await openHost();
  t.after(() => db.close());
  const counts = () => {
    const journal = new DatabaseSync(join(directory, 'state', 'client.sqlite3'), {readOnly: true});
    try {
      const facts = journal.prepare(`SELECT COUNT(*) AS runs,
        COALESCE(SUM(json_extract(CAST(body AS TEXT), '$.dispatch_reserved')), 0) AS dispatch,
        COALESCE(SUM(json_extract(CAST(body AS TEXT), '$.physical_start_claimed')), 0) AS physical
        FROM actql_records WHERE namespace = 'client_runs'`).get();
      return {...facts, starts};
    } finally {journal.close();}
  };
  const before = {runs: 0, dispatch: 0, physical: 0, starts: 0};
  if (mode === 'missing-key') {
    const refused = producer?.submitted;
    assert.equal(refused?.kind, 'preparation_failed');
    assert.equal(refused.problem.code, 'ACTQL_E_DELEGATION_UNAVAILABLE');
    assert.deepEqual(await db.lookupSubmission(refused.submissionRef), refused);
    assert.deepEqual((await db.checkpoints()).items, []);
    assert.deepEqual(counts(), before);
    return;
  }
  const submitted = producer ? producer.submitted : await db.run(input, {requestId, attemptId: 'original-preparation'}).then(
    () => assert.fail('no Run before a confirmed resolution'), error => {
      if (error instanceof RequestHeld) return getSubmissionOutcome(error);
      throw error;
    });
  assert.equal(submitted?.kind, 'held');
  const {submissionRef, held} = submitted;
  assert.equal(held.requestId, submissionRef.nonce);
  assert.equal(held.state, 'waiting_checkpoint');
  assert.equal(held.prepareAttemptId, 'original-preparation');
  assert.equal(held.checkpoint?.kind, 'run_scope');
  assert.equal('ref' in held, false);
  assert.deepEqual(counts(), before);
  const lookup = await db.lookupSubmission(submissionRef);
  assert.equal(lookup.kind, 'held');
  assert.deepEqual(lookup.held, held);
  assert.deepEqual(await db.lookupRequest(requestId), {...held, requestId});
  const {items} = await db.checkpoints({checkpointId: held.checkpoint.checkpointId});
  assert.equal(items.length, 1);
  assert.equal(items[0].checkpointCid, held.checkpoint.checkpointCid);
  assert.deepEqual(counts(), before);
  const review = await db.reviewCheckpoint(items[0]);
  assert.equal(review.checkpointCid, held.checkpoint.checkpointCid);
  assert.equal(review.artifactCid, items[0].reviewProjectionCid);
  assert.deepEqual(counts(), before);
  const approve = async () => {
    if (mode === 'registered-cli') {
      await db.close();
      const cli = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
      assert(cli);
      const runtime = await nativeLocalAdoptionRuntimeForTest();
      await promisify(execFile)(cli, ['--mode', 'local', '--config-root', join(directory, 'source'),
        '--config-file', 'config.json', '--input-root', root, 'approve', items[0].checkpointId, '--wait', '--json'],
      {cwd: root, env: {...process.env, ACTQL_NATIVE_LOCAL_RUNTIME: runtime}, timeout: 30_000});
      db = await openHost();
      return;
    }
    const answer = await db.approve(items[0].checkpointId);
    assert.deepEqual(answer.results.map(result => result.status), ['committed']);
    const signed = answer.signed[0];
    const resolution = JSON.parse(signed.resolutionWire);
    assert.equal(resolution.prepare_attempt_id, held.prepareAttemptId);
    assert.equal(resolution.run_id, undefined);
    assert.equal(resolution.run_definition_cid, undefined);
    assert.equal(resolution.checkpoint_cid, items[0].checkpointCid);
    assert.equal(JSON.parse(signed.approvalEvidenceWire).compatibility_approval.prepared_invocation_cid,
      resolution.required_artifact_cid);
    return {signed, resolution};
  };
  const proof = await approve();
  const signed = proof?.signed;
  const signal = AbortSignal.timeout(20_000);
  let accepted = await db.lookupSubmission(submissionRef, {signal});
  while (accepted.kind === 'held' && accepted.held.state === 'resuming' && !signal.aborted) {
    await delay(30, undefined, {signal});
    accepted = await db.lookupSubmission(submissionRef, {signal});
  }
  assert.equal(accepted.kind, 'ready');
  assert.deepEqual(accepted.submissionRef, submissionRef);
  const ref = accepted.admission.ref;
  const run = await db.attach(ref, {signal});
  assert.equal((await run.wait({signal})).status, 'succeeded');
  assert.deepEqual(await run.result('answer').all(), [{x: 17}]);
  const byName = await db.lookupRequest(requestId);
  assert.equal(byName.kind, 'found');
  assert.deepEqual(byName.ref, ref);
  assert.deepEqual((await db.checkpoints()).items, []);
  const once = {runs: 1, dispatch: 1, physical: 1, starts: mode === 'registered-cli' ? 0 : 1};
  assert.deepEqual(counts(), once);
  await db.close();
  const originals = () => {
    const journal = new DatabaseSync(join(directory, 'state', 'client.sqlite3'), {readOnly: true});
    try {
      return journal.prepare(`SELECT namespace, record_key, revision, body FROM actql_records
        WHERE namespace IN ('client_local_grant_originals', 'client_local_signing_result_originals',
          'client_local_signing_candidate_originals', 'client_local_host_attestation_prepared_originals',
          'client_checkpoint_id_index', 'client_runs')
        ORDER BY namespace, record_key`).all();
    } finally {journal.close();}
  };
  const beforeReplay = originals();
  const cli = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
  assert(cli);
  await writeFile(join(root, 'run.json'), canonicalJson(ref), {flag: 'wx', mode: 0o600});
  await writeFile(join(root, 'submission.json'), canonicalJson(submissionRef), {flag: 'wx', mode: 0o600});
  const runtime = await nativeLocalAdoptionRuntimeForTest();
  const observed = await promisify(execFile)(cli, ['--mode', 'local', '--config-root',
    join(directory, 'source'), '--config-file', 'config.json', '--input-root', root,
    'status', '--ref-file', 'run.json', '--submission-ref-file', 'submission.json', '--json'],
  {cwd: root, env: {...process.env, ACTQL_NATIVE_LOCAL_RUNTIME: runtime}, timeout: 15_000});
  const status = JSON.parse(observed.stdout);
  assert.deepEqual(status.ref, ref);
  assert.deepEqual(status.submissionRef, submissionRef);
  assert.equal(status.state.status, 'succeeded');
  assert.equal(beforeReplay.filter(row => row.namespace === 'client_local_grant_originals').length, 3);
  const hostPreparations = beforeReplay.filter(row => row.namespace === 'client_local_host_attestation_prepared_originals');
  assert.equal(hostPreparations.length, 1);
  assert.match(String(hostPreparations[0]!.record_key), /\/host-prepared$/u);
  assert(beforeReplay.filter(row => row.namespace === 'client_local_signing_candidate_originals')
    .every(row => !String(row.record_key).endsWith('/host-prepared')));
  if (mode !== 'initial') {
    const grants = beforeReplay.filter(row => row.namespace === 'client_local_grant_originals')
      .map(row => JSON.parse(Buffer.from(row.body as Uint8Array).toString('utf8')))
      .filter(row => row.signing_purpose === 'reviewer_proof');
    assert.equal(grants.length, 2);
    for (const row of grants) {
      assert.equal(row.initial_issue, undefined);
      const grant = JSON.parse(row.grant);
      assert.equal(grant.key_id, 'preparation-key');
      assert.equal(grant.checkpoint_kind, 'run_scope');
      assert.equal(grant.prepare_attempt_id, held.prepareAttemptId);
      assert.equal(grant.checkpoint_cid, held.checkpoint.checkpointCid);
    }
  }
  const replay = await preparationProcess(directory, {ref, submissionRef, signed});
  if (producer) assert.notEqual(replay.pid, producer.pid);
  assert.deepEqual(counts(), once);
  assert.deepEqual(originals(), beforeReplay);
  if (mode !== 'initial') {
    t.diagnostic(JSON.stringify({mode, sameRun: true, starts, replayStarts: replay.starts,
      submitterPid: producer?.pid ?? process.pid, sdkPid: process.pid, replayPid: replay.pid}));
    return;
  }
  assert(proof);
  const {resolution} = proof;
  const other = await connect({mode: 'local', owner: 'local', durability: 'durable',
    installation: {directory, authorization: {observe(event) {
      if (event === 'physical_start_reserved') starts++;
    }}}});
  try {
    const refusal = await other.run(input, {requestId: 'refuse-preparation',
      attemptId: 'other-preparation'}).then(() => assert.fail('a new attempt requires its own answer'),
      error => {
        if (error instanceof RequestHeld) return getSubmissionOutcome(error);
        throw error;
      });
    assert.equal(refusal?.kind, 'held');
    const checkpoint = refusal.held.checkpoint;
    assert(checkpoint && checkpoint.checkpointCid !== proof.signed.checkpointCid);
    const waiting = originals();
    const wrong = await other.resolveCheckpoints([{...proof.signed, checkpointCid: checkpoint.checkpointCid,
      resolutionWire: canonicalJson({...resolution, checkpoint_id: checkpoint.checkpointId,
        checkpoint_cid: checkpoint.checkpointCid})}]);
    assert.deepEqual(wrong.results.map(result => result.status), ['invalid']);
    assert.deepEqual(originals(), waiting);
    assert.deepEqual(counts(), once);
    const rejected = await other.reject(checkpoint.checkpointId);
    assert.deepEqual(rejected.results.map(result => result.status), ['committed']);
    const ended = await other.lookupSubmission(refusal.submissionRef);
    assert.equal(ended.kind, 'held');
    assert.equal(ended.held.state, 'ended');
    assert.equal(ended.held.endReason, 'rejected');
    const final = originals();
    const repeated = await other.resolveCheckpoints(rejected.signed);
    assert.deepEqual(repeated.results.map(result => result.status), ['duplicate']);
    assert.deepEqual(originals(), final);
    assert.deepEqual((await other.checkpoints()).items, []);
    assert.deepEqual(counts(), once);
  } finally {await other.close();}
  t.diagnostic(JSON.stringify({sameRun: true, starts, replayStarts: replay.starts,
    sdkPid: process.pid, replayPid: replay.pid}));
}
