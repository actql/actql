import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {mkdtemp, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {setImmediate as nextTurn, setTimeout as delay} from 'node:timers/promises';
import {DatabaseSync, StatementSync} from 'node:sqlite';
import {realpathSync} from 'node:fs';
import {localSqliteFormat} from '../store-local/local-sqlite-format.generated.mjs';
import {canonicalJson} from '../../packages/sdk/host-port.mjs';
import {open} from '../../packages/node/index.mjs';
import {adoptNativeLocalForTest} from '../../scripts/fixtures/native-local-adoption.mjs';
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
    const run = await db.start(original,{submissionRef,attemptId:'first'});
    assert.equal((await run.wait()).status,'succeeded');
    const before = await run.plan();
    const ref = run.ref;
    assert.deepEqual(await run.result('answer').all(),[{x:7}]);
    await db.close(); db = await open({stateDir});
    const retained = await db.attach(ref);
    assert.deepEqual(await retained.plan(),before);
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
    const runs = await Promise.all(Array.from({length:4},(_,n)=>db.start(program(n))));
    await Promise.all(runs.map(async(run,n)=>{
      assert.equal((await run.wait()).status,'succeeded');
      assert.deepEqual(await run.result('answer').all(),[{x:n}]);
      await run.plan();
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
  const run = await host.start(input);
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
    const run = await db.startSource('SELECT 1 / 0 AS x',{format:'sql'});
    assert.equal((await run.wait({signal:AbortSignal.timeout(10000)})).status,'failed');
    await run.plan();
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
      const run=await db.startSource(query,{format:'sql',submissionRef});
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
  const original = await host.start(program(7));
  assert.equal((await original.wait({signal: AbortSignal.timeout(10000)})).status, 'succeeded');
  const first = await original.plan();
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
      await assert.rejects(original.plan(), {code: 'ClientHostFailure'});
      assert.deepEqual({...selected.get(key)}, {revision, body: replaced});
    }
    assert.equal(exact.run(Buffer.from(body), key).changes, 1);
    assert.deepEqual(await original.plan(), first);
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
  await assert.rejects(host.start(program(3), {submissionRef}), {code: 'SubmissionUnknown'});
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
    const successor = await host.start(program(3));
    assert.equal((await successor.wait()).status, 'succeeded');
    assert.deepEqual((await successor.plan()).run_ref, successor.ref);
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
  const original = await host.start(program(7));
  const initial = await original.wait({signal: AbortSignal.timeout(10000)});
  assert.equal(initial.status, 'succeeded');
  const expected = await original.explain();
  const plan = await original.plan();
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
      if (code === undefined) assert.deepEqual(await saved.explain(), expected);
      else await assert.rejects(saved.explain(), {code});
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
    assert.deepEqual(await saved.plan(), plan);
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
