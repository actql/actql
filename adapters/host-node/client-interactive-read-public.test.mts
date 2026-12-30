import assert from 'node:assert/strict';
import test from 'node:test';
import {spawnSync} from 'node:child_process';
import {DatabaseSync, StatementSync} from 'node:sqlite';
import {readFileSync} from 'node:fs';
import {access, mkdtemp, readFile, realpath, rm, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import type {Server} from 'node:https';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {connect} from '../../packages/node/index.mjs';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import {createHostObservationConnection} from '@actql/local-node/observation';
import {localSqliteCombinedFormat} from '../store-local/local-sqlite-format.generated.mjs';
import {fixtureCertificates} from '../site-node/https-exchange-fixture.mjs';
import {observeCombinedRunJournal, registerSqliteOpenRecorder} from './fixtures/sqlite-open-record.fixture.mjs';
import {inputOnlyProgram, runSql, expectedRows} from './fixtures/interactive-read-program.mjs';
import {adoptValuesHost} from './fixtures/adopted-values-host.mjs';
import {assertCommittedExecutionReopens} from './fixtures/committed-execution-reopen.fixture.mjs';
import {withPackedAdoptedHost} from '../../scripts/fixtures/packed-adopted-source-free.mjs';
import {adoptNativeLocalForTest} from '../../scripts/fixtures/native-local-adoption.mjs';
import {canonicalText} from '../../scripts/check-canonical-json.mjs';
import {residentSourceFixturePermission, writeFiniteValuesOperatorFixture} from '../../scripts/test-native-local-source-result.mjs';
import {getSubmissionOutcome} from '../../packages/sdk/index.mjs';
import {contentCid} from '../../packages/sdk/checkpoints.mjs';
import type {Client, Execution, RunReference} from '../../packages/sdk/index.mjs';
import type {HostObservationConnection, ObservationRecord} from '../../packages/local-node/observation.js';

type RemoteHost = Awaited<ReturnType<typeof openInstalledRemoteHttpHost>>;

async function drain(observation: HostObservationConnection) {
  // The existing finite queue pumps one record per event-loop turn. No sleep
  // or sampling is used as evidence that the actual execution entry was idle.
  for (let i = 0; i < 512; i++) {
    const status = observation.status();
    assert(status);
    if (status.queued === 0 && status.active === 0 && status.activeSegments === 0) {
      for (const field of ['dropped', 'deliveryFailed', 'budgetUnavailable',
        'queueOverflow', 'limited'] as const) assert.equal(status[field], 0, field);
      assert.deepEqual(status.loss, {});
      return;
    }
    await new Promise(resolve => setImmediate(resolve));
  }
  assert.fail('The finite observation queue did not drain');
}

function starts(records: readonly ObservationRecord[], physicalStarts: number) {
  return {physical: physicalStarts, source: records.filter(r =>
    r.operation === 'source' && r.event === 'attempt_started').length,
  compute: records.filter(r => r.operation === 'compute' && r.event === 'task_started').length,
  model: records.filter(r => r.operation === 'infer' && r.event === 'attempt_started').length,
  effect: records.filter(r => r.operation === 'effect' && r.event === 'application_observed').length};
}

test('Local wait can time out or abort without changing the saved Result', {timeout: 15000}, async t => {
  const root = await mkdtemp(join(await realpath(tmpdir()), 'actql-wait-publication-'));
  const directory = join(root, 'host');
  t.after(() => rm(root, {recursive: true, force: true}));
  await adoptValuesHost(directory, {resultNames: ['main']});
  const physicalStarts: RunReference[] = [];
  const client = await connect({mode: 'local', owner: 'local', durability: 'durable',
    installation: {directory, authorization: {
      observe(operation, {ref}) {if (operation === 'physical_start_reserved') physicalStarts.push(ref);},
    }}});
  try {
    const run = await client.run(runSql, {format: 'sql',
      submissionRef: client.newSubmission({nonce: 'wait-before-publication'})});
    const available = await run.wait({signal: AbortSignal.timeout(5000)});
    const completed = available.control?.physical_stop === 'unknown'
      ? await run.wait({since: available.revision, signal: AbortSignal.timeout(5000)})
      : available;
    assert.equal(completed.status, 'succeeded');
    assert.equal(completed.control?.physical_stop, 'confirmed');

    // An exact saved revision makes both interruption cases independent of
    // whether the Run reaches publication before the first poll.
    const deadline = new AbortController();
    const timer = setTimeout(() => deadline.abort(new DOMException('Timed out', 'TimeoutError')), 250);
    try {
      await assert.rejects(run.wait({since: completed.revision, signal: deadline.signal}), {code: 'WaitTimeout'});
    } finally {clearTimeout(timer);}

    const controller = new AbortController();
    const interrupted = assert.rejects(
      run.wait({since: completed.revision, signal: controller.signal}), {code: 'WaitAborted'});
    await new Promise<void>(resolve => setImmediate(resolve));
    controller.abort();
    await interrupted;

    assert.equal((await run.status()).revision, completed.revision);
    assert.deepEqual(await run.result('main').all(), expectedRows);
    assert.deepEqual(physicalStarts, [run.ref]);
  } finally {await client.close();}
});

for (const entrance of ['local', 'https'] as const) {
  test(`${entrance}: a cold Host retains the saved Plan and execution attempt when Facts are refused`, async t => {
    const root = await mkdtemp(join(await realpath(tmpdir()), 'actql-saved-execution-attempt-'));
    let completed = false;
    t.after(async () => {
      if (completed) await rm(root, {recursive: true, force: true});
      else t.diagnostic(`Failure custody retained at ${root}`);
    });
    const directory = join(root, 'host');
    await adoptValuesHost(directory, {configuredHttps: entrance === 'https', resultNames: ['main']});
    const tls = entrance === 'https' ? await fixtureCertificates(root) : undefined;
    if (tls !== undefined) {
      const trust = getCACertificates('default');
      setDefaultCACertificates([...trust, tls.ca.toString('utf8')]);
      t.after(() => setDefaultCACertificates(trust));
    }
    const ingress = tls === undefined ? {mode: 'local' as const} : {mode: 'remote' as const, tls};
    const explanationLimits = {maxWireBytes: 65_536, maxNodes: 10_000, maxDepth: 64};
    const physicalStarts: RunReference[] = [];
    const withClient = <T,>(use: (client: Client) => Promise<T>) =>
      withPackedAdoptedHost({...ingress, directory, realization: 'source-free-values',
        observe(operation, {ref}) {if (operation === 'physical_start_reserved') physicalStarts.push(ref);}},
      async options => {
        const client = await connect(options);
        try {return await use(client);}
        finally {await client.close();}
      });

    const {reference, original} = await withClient(async client => {
      const run = await client.run('SELECT 1 AS n', {format: 'sql',
        submissionRef: client.newSubmission({nonce: 'single-row-execution-attempt'})});
      assert.equal((await run.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
      const explanation = await run.explain(explanationLimits);
      assert.deepEqual(explanation.run_ref, run.ref);
      assert.ok(explanation.plan_view);
      assert.equal(explanation.explanation.state, 'projected');
      const attempts = explanation.execution_attempts;
      assert.ok(attempts);
      assert.equal(attempts.length, 1);
      assert.equal(attempts[0]?.site, 'local');
      assert.equal(attempts[0]?.candidates.filter(candidate => candidate.state === 'selected').length, 1);
      return {reference: run.ref, original: explanation};
    });
    assert.deepEqual(physicalStarts, [reference]);

    const assertColdReply = (expected: typeof original) => withClient(async client => {
      const run = await client.attach(reference);
      assert.deepEqual(run.ref, reference);
      assert.equal((await run.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
      assert.deepEqual(await run.explain(explanationLimits), expected);
      assert.deepEqual(await run.result('main').all(), [{n: 1}]);
      assert.deepEqual(physicalStarts, [reference]);
    });
    await assertColdReply(original);

    const namespace = 'client_run_explanation_originals';
    const journalPath = join(directory, 'state/client.sqlite3');
    const originalFacts = (() => {
      const journal = new DatabaseSync(journalPath);
      try {
        const rows = journal.prepare('SELECT record_key, body FROM actql_records WHERE namespace=?').all(namespace);
        assert.equal(rows.length, 1);
        const row = rows[0];
        assert(typeof row.record_key === 'string' && row.body instanceof Uint8Array);
        return {key: row.record_key, body: Buffer.from(row.body)};
      } finally {journal.close();}
    })();
    const replaceFacts = (body: Uint8Array) => {
      const journal = new DatabaseSync(journalPath);
      try {
        const update = journal.prepare('UPDATE actql_records SET body=? WHERE namespace=? AND record_key=?');
        assert.equal(update.run(body, namespace, originalFacts.key).changes, 1);
      } finally {journal.close();}
    };
    try {
      for (const [body, code] of [
        [Buffer.alloc(0), 'RunExplanationEncodingRejected'],
        [originalFacts.body.subarray(0, -1), 'RunExplanationEncodingRejected'],
        [Buffer.from('{}'), 'RunExplanationEncodingRejected'],
        [Buffer.alloc(explanationLimits.maxWireBytes + 1, 0x20), 'RunExplanationReadLimit'],
        [Buffer.alloc(1_000_001, 0x20), 'RunExplanationReadLimit'],
      ] as const) {
        replaceFacts(body);
        await assertColdReply({...original, explanation: {state: 'refused', code}});
      }
    } finally {replaceFacts(originalFacts.body);}
    await assertColdReply(original);
    completed = true;
  });
}

test('Local confirms a lost execution attempt reply and completes the same Run', async t => {
  const root = await mkdtemp(join(await realpath(tmpdir()), 'actql-execution-attempt-commit-'));
  const directory = join(root, 'host');
  await adoptValuesHost(directory, {resultNames: ['main']});
  const namespace = 'client_run_execution_decisions';
  const execute = DatabaseSync.prototype.exec;
  const write = StatementSync.prototype.run;
  const point = StatementSync.prototype.get;
  const batch = StatementSync.prototype.iterate;
  let key: string | undefined, pending = false, completed = false;
  let savedBody: Uint8Array | undefined;
  let writes = 0, lostReplies = 0, exactReads = 0;
  const bindings = (args: unknown[]): unknown[] => args[0] !== null && typeof args[0] === 'object'
    ? Object.values(args[0]) : args;
  StatementSync.prototype.run = function(this: StatementSync, ...args: unknown[]) {
    const result = Reflect.apply(write, this, args);
    const operands = bindings(args);
    if (operands[0] === namespace && typeof operands[1] === 'string' && /INSERT/iu.test(this.sourceSQL)) {
      assert(operands[2] instanceof Uint8Array);
      key = operands[1];
      savedBody = Buffer.from(operands[2]);
      pending = true;
      writes++;
    }
    return result;
  };
  const observeExactRead = (args: unknown[]) => {
    const [originalNamespace, originalKey, revision, body] = bindings(args);
    if (lostReplies > 0 && originalNamespace === namespace && originalKey === key &&
        (revision === 0 || revision === 0n) && savedBody !== undefined &&
        body instanceof Uint8Array && Buffer.compare(body, savedBody) === 0) exactReads++;
  };
  StatementSync.prototype.get = function(this: StatementSync, ...args: unknown[]) {
    observeExactRead(args);
    return Reflect.apply(point, this, args);
  };
  StatementSync.prototype.iterate = function(this: StatementSync, ...args: unknown[]) {
    observeExactRead(args);
    return Reflect.apply(batch, this, args);
  };
  DatabaseSync.prototype.exec = function(this: DatabaseSync, sql: string) {
    const result = Reflect.apply(execute, this, [sql]);
    if (pending && /^COMMIT\s*;?$/iu.test(sql.trim())) {
      pending = false;
      lostReplies++;
      throw new Error('Lost acknowledgement after the attempt was written');
    }
    return result;
  };
  t.after(async () => {
    DatabaseSync.prototype.exec = execute;
    StatementSync.prototype.run = write;
    StatementSync.prototype.get = point;
    StatementSync.prototype.iterate = batch;
    if (completed) await rm(root, {recursive: true, force: true});
    else t.diagnostic(`Failure custody retained at ${root}`);
  });
  const physicalStarts: RunReference[] = [];
  const client = await connect({mode: 'local', owner: 'local', durability: 'durable', installation: {directory,
    authorization: {observe(operation, {ref}) {if (operation === 'physical_start_reserved') physicalStarts.push(ref);}},
  }});
  const original = await (async () => {
    try {
      const submissionRef = client.newSubmission({nonce: 'lost-execution-attempt-reply'});
      const run = await client.run(runSql, {format: 'sql', submissionRef});
      const status = await run.wait({signal: AbortSignal.timeout(15000)});
      assert.equal(status.status, 'succeeded');
      assert.deepEqual(physicalStarts, [run.ref]);
      assert.deepEqual({writes, lostReplies, exactReads}, {writes: 1, lostReplies: 1, exactReads: 1});
      const result = run.result('main');
      assert.deepEqual(await result.all(), expectedRows);
      const attempts = (await run.explain()).execution_attempts;
      assert.equal(attempts?.length, 1);
      return {submissionRef, ref: run.ref, status, attempts, result: await result.describe(), rows: expectedRows};
    } finally {await client.close();}
  })();
  assertCommittedExecutionReopens(directory, runSql, original);
  completed = true;
});

for (const entrance of ['local', 'https'] as const) {
  test(`${entrance}: installed compiler Plan reads without starting a Run`, async t => {
    const root = await mkdtemp(join(tmpdir(), 'actql-installed-static-plan-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const directory = join(root, 'host');
    await adoptValuesHost(directory, {configuredHttps: entrance === 'https', resultNames: ['main']});
    const trust = getCACertificates('default');
    const tls = entrance === 'https' ? await fixtureCertificates(root) : undefined;
    if (tls !== undefined) {
      setDefaultCACertificates([...trust, tls.ca.toString('utf8')]);
      t.after(() => setDefaultCACertificates(trust));
    }
    let starts = 0;
    const ingress = tls === undefined ? {mode: 'local' as const} : {mode: 'remote' as const, tls};
    await withPackedAdoptedHost({...ingress, directory, realization: 'source-free-values',
      observe(operation) {if (operation === 'physical_start_reserved') starts++;}}, async options => {
      const client = await connect(options);
      try {
        const plan = (await client.explain(inputOnlyProgram)).plan;
        assert(plan.version === 'actql-plan-view/0.1');
        assert.equal(plan.observation, 'static'); assert.equal(plan.provider_io, 0);
        assert.equal(plan.capabilities.static_plan, true); assert.equal(plan.capabilities.inspect, true);
        assert.equal(Object.hasOwn(plan.capabilities, 'debug_entry'), false);
        assert.deepEqual(plan.logical_map.steps.map(s => s.operator), ['values', null]);
        const receiving = plan.logical_map.steps[1];
        assert.deepEqual(receiving.key.occurrence, {kind: 'input_output', input_port_ordinal: 0});
        assert.deepEqual(receiving.ports.map(p => p.role), ['input', 'output']);
        for (const port of receiving.ports) {
          assert.deepEqual(port.source, {kind: 'stage_input', stage_ordinal: 1, input_port_ordinal: 0});
          assert.equal(port.can_sample, false);
        }
        assert.equal(receiving.ports[0].carrier_contract_cid, receiving.ports[1].carrier_contract_cid);
        assert.deepEqual((await client.explain(inputOnlyProgram)).plan, plan);
        await assert.rejects(client.explain(inputOnlyProgram, {maxNodes: 0}), {code: 'InvalidClientStaticExplanationRequest'});
        const invalid = structuredClone(inputOnlyProgram);
        invalid.stages[1].results.rows.fields = ['not_declared'];
        await assert.rejects(client.explain(invalid), {code: 'ClientProgramInvalidInput'});
        assert.equal(starts, 0);
        const run = await client.run(runSql, {format: 'sql'});
        assert.equal((await run.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
        assert.deepEqual(await run.result('main').all(), expectedRows);
        assert.equal((await run.inspect()).capabilities.static_plan, true);
        assert.deepEqual((await run.explain()).run_ref, run.ref);
        const attached = await client.attach(run.ref);
        assert.deepEqual(attached.ref, run.ref);
        const missing = {...run.ref, runDefinitionCid: `sha256:${'0'.repeat(64)}`};
        await assert.rejects(client.attach(missing), {code: 'RunStateAccessDenied', status: 403});
        assert.equal(starts, 1);
      } finally {await client.close();}
    });
  });
}

for (const entrance of ['local', 'https'] as const) {
  test(`${entrance}: original Run Inspect is read-only`, async t => {
    const root = await mkdtemp(join(await realpath(tmpdir()), 'actql-interactive-read-public-'));
    let completed = false;
    t.after(async () => {
      if (completed) await rm(root, {recursive: true, force: true});
      else t.diagnostic(`Failure custody retained at ${root}`);
    });
    const directory = join(root, 'host');
    await adoptValuesHost(directory, {configuredHttps: entrance === 'https', resultNames: ['main']});
    const tls = entrance === 'https' ? await fixtureCertificates(root) : undefined;
    const trust = getCACertificates('default');
    if (tls !== undefined) {
      setDefaultCACertificates([...trust, tls.ca.toString('utf8')]);
      t.after(() => setDefaultCACertificates(trust));
    }
    const physicalStarts: RunReference[] = [];
    const ingress = tls === undefined ? {mode: 'local' as const} : {mode: 'remote' as const, tls};
    await withPackedAdoptedHost({...ingress, directory, realization: 'source-free-values',
      observe(operation, {ref}) {if (operation === 'physical_start_reserved') physicalStarts.push(ref);}},
    async options => {
      const client = await connect(options);
      try {
        assert.deepEqual(physicalStarts, []);
        const run = await client.run(runSql, {format: 'sql',
          submissionRef: client.newSubmission({nonce: 'interactive-original'})});
        const published = await run.wait({signal: AbortSignal.timeout(15000)});
        assert.equal(published.status, 'succeeded');
        // Compare Observe and Inspect after the dispatch has recorded its physical stop.
        const state = published.control?.physical_stop === 'unknown'
          ? await run.wait({since: published.revision, signal: AbortSignal.timeout(15000)})
          : published;
        assert.equal(state.status, 'succeeded');
        assert.equal(state.control?.physical_stop, 'confirmed');
        assert.deepEqual(await run.result('main').all(), expectedRows);
        assert.deepEqual(physicalStarts, [run.ref]);

        // Automatic first admission retained the original opaque compiler map.
        // Public read/attach below must never compile a replacement for that Run.
        const originalPlan = await run.explain();
        assert(originalPlan.plan_view);
        assert.deepEqual(originalPlan.run_ref, run.ref);
        assert.equal(originalPlan.plan_view.observation, 'static');
        assert.equal(originalPlan.plan_view.provider_io, 0);
        assert.equal(originalPlan.plan_view.logical_map.compiled_plan_cid,
          originalPlan.plan_view.compiled_plan_cid);
        assert.deepEqual(await run.explain(), originalPlan);
        const attached = await client.attach(run.ref);
        assert.deepEqual(await attached.explain(), originalPlan);
        const savedExplanation = await run.explain();
        assert.deepEqual(savedExplanation.run_ref, run.ref);
        const attempts = savedExplanation.execution_attempts;
        assert.ok(attempts);
        assert.equal(attempts.length, 1);
        const originalSteps = new Set(originalPlan.plan_view.logical_map.steps.map(value => value.step_id));
        assert.ok(attempts.some(attempt => attempt.logical_step_ids.some(id => originalSteps.has(id))));
        for (const attempt of attempts) {
          assert.equal(attempt.site, 'local');
          assert.equal(attempt.candidates.filter(value => value.state === 'selected').length, 1);
          assert.ok(attempt.quantities.some(value => value.name === 'memory_reserved' && value.kind === 'bound'));
          assert.ok(attempt.quantities.some(value => value.name === 'temporary_disk_peak' && value.kind === 'estimate'));
        }
        assert.deepEqual((await attached.explain()).execution_attempts, attempts);
        const planBytes = Buffer.byteLength(JSON.stringify(originalPlan));
        assert.deepEqual(await attached.explain({maxWireBytes: planBytes}), originalPlan);
        await assert.rejects(attached.explain({maxWireBytes: planBytes - 1}));
        await assert.rejects(run.explain({maxNodes: 0}), {code: 'InvalidRunExplanationRequest'});

        assert(state.control);
        for (let i = 0; i < 2; i++) {
          const view = await run.inspect();
          assert.deepEqual(view.run_ref, run.ref);
          assert.equal(view.run_state.run_id, state.run_id);
          assert.equal(view.run_state.status, 'succeeded');
          assert.equal(view.run_state.control_revision, state.control.revision);
          assert.equal(view.run_state.legacy_state?.control?.revision, state.control.revision);
          for (const field of ['pause_pending', 'expiry_pending', 'cleanup_pending']) {
            assert.equal(Object.hasOwn(view.run_state, field), false);
          }
          assert.equal(view.consistency, 'non_atomic'); assert.equal(view.observation_scope, 'owner_local');
          assert.equal(view.logical_map_cid, null);
          assert.deepEqual(view.available_operations, ['inspect']);
          assert.deepEqual(view.sample, {state: 'unavailable', reason: 'not_supported'});
          assert.equal(view.capabilities.inspect, true);
          assert.equal(view.capabilities.static_plan, true);
          for (const field of ['durable_control', 'cost_guard', 'execution_batch'] as const) {
            assert.equal(view.capabilities[field], false);
          }
          assert.deepEqual(view.capabilities.sample_capture, []);
          assert.deepEqual(view.capabilities.full_intermediate_retention, []);
          assert.equal((await run.status()).control?.revision, state.control.revision);
          assert.deepEqual(await run.result('main').all(), expectedRows);
        }
        await assert.rejects(run.inspect({maxDepth: 0}), {code: 'InvalidRunInspectRequest'});
        assert.deepEqual(physicalStarts, [run.ref]);
        assert.deepEqual((await run.explain()).execution_attempts, attempts);
      } finally {await client.close();}
    });
    completed = true;
  });
}

const debugProgram = {
  version: 'actql/0.1', id: 'fixture.original_debug',
  stages: [{id: 'main', inputs: {}, steps: [
    {values: {schema: {n: {type: 'number', nullable: false}}, rows: [{n: 1}, {n: 2}]}, as: 'rows'},
    {from: 'rows', filter: {gt: [{field: 'n'}, {literal: 1}]}, as: 'selected'},
  ], results: {rows: {from: 'selected', fields: ['n']}}}],
  results: {main: {from: {stage: 'main', result: 'rows'}}},
};

async function inspectLivePause(run: Execution, minimumRevision: number, deadline: number) {
  let last;
  while (Date.now() < deadline) {
    last = await run.inspect();
    if (last.run_state.status === 'paused' && last.run_state.control_revision >= minimumRevision) return last;
    assert.ok(['preparing', 'running', 'paused'].includes(last.run_state.status), JSON.stringify(last.run_state));
    await new Promise(resolve => setTimeout(resolve, 10));
  }
  assert.fail('No original live pause before deadline: ' + JSON.stringify(last?.run_state));
}

async function expectStoppedDebug(run: Execution, expected: 'needs_reconciliation' | 'cancelled' | 'failed') {
  const state = await run.wait({signal: AbortSignal.timeout(15000)});
  assert.equal(state.status, expected);
  assert.equal(state.control?.physical_stop, 'confirmed');
  assert.equal(state.result_available, false);
  for (let read = 0; read < 2; read++) {
    const restored = await run.inspect();
    assert.equal(restored.run_state.status, expected);
    assert.ok(!restored.available_operations.includes('resume'));
  }
}

const readColdDebugOriginal = `
  const {default: assert} = await import('node:assert/strict');
  ${inspectLivePause.toString()}
  ${expectStoppedDebug.toString()}
  ${drain.toString()}
  ${starts.toString()}
  const {connect} = await import(process.argv[1]);
  const {createHostObservationConnection} = await import(process.argv[2]);
  const chunks = [];
  for await (const chunk of process.stdin) chunks.push(chunk);
  const {installation, ref, stepId, operation, entry, stoppedTask} = JSON.parse(Buffer.concat(chunks));
  const records = [];
  let physical = 0;
  installation.authorization = {observe(operation) {
    if (operation === 'physical_start_reserved') physical++;
  }};
  const observation = createHostObservationConnection({deliver: record => {records.push(record);}});
  const client = await connect({mode: 'local', owner: 'local', durability: 'durable',
    installation: {...installation, observation}});
  let answer;
  try {
    const run = await client.attach(ref);
    if (stoppedTask) {
      await expectStoppedDebug(run, 'needs_reconciliation');
      answer = {pid: process.pid, ref: run.ref};
    } else if (entry === undefined) {
      answer = {pid: process.pid, ref: run.ref,
        sample: await run.sample({step: {by: 'id', step_id: stepId}, role: 'output'}),
        control: await run.lookupControlOperation(operation)};
    } else {
      const original = await run.inspect();
      assert.deepEqual(original.run_ref, ref);
      assert.equal(original.run_state.control_revision, entry.revision);
      assert.equal(original.run_state.stop_reason, 'entry');
      assert.equal(original.run_state.boundary.step_id, entry.stepId);
      assert.equal(original.logical_map_cid, entry.logicalMapCid);
      assert.deepEqual(original.available_operations, ['inspect', 'resume']);
      const stale = await run.prepareResume({operationId: 'cold-stale',
        expectedRevision: entry.revision - 1, until: 'step'});
      await assert.rejects(run.resume(stale), {code: 'ClientRunDebugEntryRevisionConflict', status: 409});
      await drain(observation);
      const before = starts(records, physical);
      assert.deepEqual(before, {physical: 0, source: 0, compute: 0, model: 0, effect: 0});
      const step = await run.prepareResume({operationId: 'cold-first-step',
        expectedRevision: entry.revision, until: 'step'});
      const accepted = await run.resume(step);
      assert.equal(accepted.state, 'found');
      assert.equal(accepted.receipt.observed_state.control_revision, entry.revision + 1);
      const paused = await inspectLivePause(run, entry.revision + 2, Date.now() + 15000);
      assert.equal(paused.run_state.boundary.step_id, entry.nextStepId);
      await drain(observation);
      assert.deepEqual(starts(records, physical), {physical: 1, source: 0, compute: 1, model: 0, effect: 0});
      const sample = await run.sample({step: {by: 'id', step_id: entry.stepId}, role: 'output'});
      assert.equal(sample.state, 'available');
      assert.deepEqual(sample.data.rows.map(row => row[0].value), [1, 2]);
      const finish = await run.prepareResume({operationId: 'cold-continue',
        expectedRevision: paused.run_state.control_revision, until: 'terminal'});
      assert.equal((await run.resume(finish)).state, 'found');
      assert.equal((await run.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
      assert.deepEqual(await run.result('main').all(), [{n: 2}]);
      assert.deepEqual(await run.lookupControlOperation(accepted.receipt.operation_ref), accepted);
      answer = {pid: process.pid, ref: run.ref, before, receipt: accepted.receipt};
    }
  } finally {
    await client.close();
  }
  for (let turn = 0; turn < 512; turn++) {
    const status = observation.status();
    if (status.queued === 0 && status.active === 0 && status.activeSegments === 0) {
      process.stdout.write(JSON.stringify({...answer, physical, firstClose: true,
        starts: records.filter(record => record.event === 'task_started' ||
          record.event === 'attempt_started' || record.event === 'application_observed').length,
        loss: status.loss}));
      break;
    }
    await new Promise(resolve => setImmediate(resolve));
  }
`;

function debugSampleStarts(directory: string, ref: RunReference) {
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const db = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile), {readOnly: true});
  try {
    return db.prepare("SELECT body FROM actql_records WHERE namespace = 'client_relation_sample_starts'")
      .all().filter(({body}) => body instanceof Uint8Array && Buffer.from(body).includes(ref.runDefinitionCid)).length;
  } finally {db.close();}
}

function readDebugJournalCustody(directory: string, debugRef: RunReference, normalRef: RunReference) {
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const db = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile), {readOnly: true});
  try {
    const runs = db.prepare("SELECT record_key, revision, CAST(body AS TEXT) AS wire FROM actql_records " +
      "WHERE namespace = 'client_runs' ORDER BY record_key").all();
    const samples = db.prepare("SELECT record_key, body FROM actql_records " +
      "WHERE namespace = 'client_relation_sample_adoptions' ORDER BY record_key").all();
    const definition = (wire: unknown) => JSON.parse(JSON.parse(String(wire)).run_definition).run_definition_cid;
    const ids = [debugRef.runDefinitionCid, normalRef.runDefinitionCid];
    const physical = runs.filter(({wire}) => ids.includes(definition(wire))).map(({wire, record_key, revision}) => ({
      runDefinitionCid: definition(wire), key: record_key, revision,
      reserved: JSON.parse(String(wire)).physical_start_claimed,
    }));
    const count = (ref: RunReference) => samples.filter(row => Buffer.isBuffer(row.body) || row.body instanceof Uint8Array)
      .filter(row => Buffer.from(row.body as Uint8Array).includes(ref.runDefinitionCid)).length;
    return {physical, debugSamples: count(debugRef), normalSamples: count(normalRef), samples: samples.length};
  } finally {db.close();}
}

async function adoptDebugHost(directory: string, configuredHttps: boolean, allowDebug: boolean) {
  const runtime = await realpath(fileURLToPath(new URL('../../packages/local-node/_build/local-runtime/', import.meta.url)));
  const artifact = JSON.parse(await readFile(join(runtime, 'artifact.json'), 'utf8'));
  const configurationDirectory = await writeFiniteValuesOperatorFixture({
    artifactDirectory: runtime, artifact, directory, configuredHttps, cancellation: true, resultNames: ['main'],
  });
  const accountConfig = join(configurationDirectory, 'account.json');
  const account = JSON.parse(await readFile(accountConfig, 'utf8'));
  if (allowDebug) {
    account.entries.push(residentSourceFixturePermission('debug-control', 'run', ['pause', 'resume']),
      residentSourceFixturePermission('sample-access', 'sample', ['capture', 'read']));
    account.entries.sort((a: {entry_id: string}, b: {entry_id: string}) => a.entry_id.localeCompare(b.entry_id));
    await writeFile(accountConfig, canonicalText(account));
  }
  await adoptNativeLocalForTest({runtime, directory, configurationDirectory});
  return accountConfig;
}

const debugCases = [
  ['live', 'installed Local SDK Debug steps one original and a cold process reads its Sample and receipt'],
  ['host', 'installed Local SDK steps the retained unstarted Debug entry after Host reopen'],
  ['process', 'a detached Local SDK process attaches and steps the retained unstarted Debug entry'],
  ['task-close', 'a detached Local SDK process observes the confirmed stop of a parked Debug task'],
  ['task-cancel', 'a cancelled Debug task reports its confirmed stop through Local SDK Inspect'],
  ['task-expiry', 'an expired Debug task reports its confirmed stop through Local SDK Inspect'],
] as const;
for (const [reopening, name] of debugCases) test(name, async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-interactive-debug-public-'));
  const records: ObservationRecord[] = [];
  let observation = createHostObservationConnection({deliver: record => {records.push(record);}});
  let client: Client | undefined;
  let physicalStarts = 0, completed = false;
  let boundary = 'connect';
  const directory = join(root, 'host');
  const installation = {directory, authorization: {
    observe(operation: string) {if (operation === 'physical_start_reserved') physicalStarts++;},
  }};
  t.after(async () => {
    if (reopening === 'task-expiry') t.mock.timers.reset();
    await client?.close();
    if (completed) await rm(root, {recursive: true, force: true});
    else t.diagnostic(JSON.stringify({failedAt: boundary, physicalStarts, original: root}));
  });
  await adoptDebugHost(directory, false, true);
  client = await connect({mode: 'local', owner: 'local', durability: 'durable',
    installation: {...installation, observation}});
  const deadline = Date.now() + 15000;
  boundary = 'read_eligible_static_debug';
  const staticPlan = (await client.explain(debugProgram)).plan;
  assert.equal(staticPlan.version, 'actql-plan-view/0.1');
  assert.equal(staticPlan.capabilities.debug_entry, true);
  const explanation = await client.explain(debugProgram);
  assert.equal(explanation.plan.version, 'actql-plan-view/0.1');
  assert.equal(explanation.plan.capabilities.debug_entry, true);
  assert.equal(explanation.plan.logical_map.program_definition_cid, staticPlan.logical_map.program_definition_cid);
  assert.equal(physicalStarts, 0);
  boundary = 'submit_debug';
  let run = await client.run(debugProgram, {executionProfile: 'debug',
    submissionRef: client.newSubmission({nonce: 'interactive-debug-original'})});
  boundary = 'observe_entry_pause';
  const entry = await inspectLivePause(run, 1, deadline);
  assert.deepEqual(entry.run_ref, run.ref);
  assert.equal(entry.run_state.stop_reason, 'entry');
  assert.deepEqual(entry.available_operations, ['inspect', 'resume']);
  assert.equal(entry.run_state.boundary?.position, 'before');
  assert.equal(physicalStarts, 0);
  assert.equal(debugSampleStarts(directory, run.ref), 0);
  boundary = 'read_original_plan';
  const plan = (await run.explain()).plan_view;
  assert(plan);
  assert.equal(entry.compiled_plan_cid, plan.compiled_plan_cid);
  assert.equal(entry.logical_map_cid, plan.logical_map.self_cid);
  const revision = entry.run_state.control_revision;
  const firstStep = plan.logical_map.steps[0].step_id;
  assert.equal(entry.run_state.boundary?.step_id, firstStep);
  assert.deepEqual(entry.available_operations, ['inspect', 'resume']);
  type ColdAccess = Readonly<{entry: {revision: number; logicalMapCid: string; stepId: string; nextStepId: string}}> |
    Readonly<{stepId: string; operation: unknown}> | Readonly<{stoppedTask: true}>;
  const coldAccess = (input: ColdAccess) => spawnSync(process.execPath, ['--input-type=module', '--eval', readColdDebugOriginal,
    new URL('../../packages/node/index.mjs', import.meta.url).href,
    import.meta.resolve('@actql/local-node/observation')], {
    input: JSON.stringify({installation, ref: run.ref, ...input}),
    encoding: 'utf8', timeout: 45000, maxBuffer: 128 * 1024,
  });
  if (reopening === 'host' || reopening === 'process') {
    boundary = 'reopen_unstarted_debug_entry';
    await client.close();
    client = undefined;
    await drain(observation);
    assert.deepEqual(starts(records, physicalStarts), {physical: 0, source: 0, compute: 0, model: 0, effect: 0});
    if (reopening === 'process') {
      const cold = coldAccess({entry: {revision, logicalMapCid: plan.logical_map.self_cid,
        stepId: firstStep, nextStepId: plan.logical_map.steps[1].step_id}});
      assert.equal(cold.status, 0, cold.error?.message ?? cold.stderr);
      const reopened = JSON.parse(cold.stdout);
      assert.notEqual(reopened.pid, process.pid);
      assert.deepEqual(reopened.ref, run.ref);
      assert.deepEqual(reopened.receipt.operation_ref.run_ref, run.ref);
      assert.deepEqual(reopened.before, {physical: 0, source: 0, compute: 0, model: 0, effect: 0});
      assert.deepEqual({physical: reopened.physical, starts: reopened.starts, loss: reopened.loss},
        {physical: 1, starts: 2, loss: {}});
      assert.equal(reopened.firstClose, true);
      t.diagnostic(JSON.stringify({producerPid: process.pid, resumePid: reopened.pid, originalRevision: revision,
        physicalBeforeStep: reopened.before.physical, physicalAfterContinue: reopened.physical,
        tasksAfterContinue: reopened.starts, firstCloses: true}));
      completed = true;
      return;
    }
    observation = createHostObservationConnection({deliver: record => {records.push(record);}});
    client = await connect({mode: 'local', owner: 'local', durability: 'durable',
      installation: {...installation, observation}});
    run = await client.attach(entry.run_ref);
    const restored = await run.inspect();
    assert.equal(restored.run_state.control_revision, revision);
    assert.equal(restored.run_state.stop_reason, 'entry');
    assert.equal(restored.run_state.boundary?.step_id, firstStep);
    assert.equal(restored.logical_map_cid, plan.logical_map.self_cid);
    assert.deepEqual(restored.available_operations, ['inspect', 'resume']);
    assert.equal(physicalStarts, 0);
  }
  const stale = await run.prepareResume({operationId: 'stale-entry', expectedRevision: revision - 1, until: 'step'});
  await assert.rejects(run.resume(stale), {code: 'ClientRunDebugEntryRevisionConflict', status: 409});
  assert.equal(physicalStarts, 0);
  const command = await run.prepareResume({operationId: 'first-step', expectedRevision: revision, until: 'step'});
  await assert.rejects(run.prepareResume({operationId: 'negative-zero', expectedRevision: -0, until: 'step'}),
    {name: 'TypeError', message: 'InvalidCanonicalNumber'});
  await assert.rejects(run.prepareResume({operationId: 'unpaired-\ud800', expectedRevision: revision, until: 'step'}),
    {name: 'TypeError', message: 'InvalidCanonicalText'});
  const commandBody = {version: 'actql-control-command/0.1', operation: 'resume',
    run_ref: run.ref, operation_id: 'first-step', expected_control_revision: revision,
    interval: {until: 'step', guards: null}};
  assert.deepEqual(command, {...commandBody, self_cid: await contentCid(commandBody)});
  boundary = 'resume_first_step';
  const expiresFirstStep = reopening === 'task-expiry';
  let expireTask: (() => void) | undefined;
  if (expiresFirstStep) {
    assert(entry.run_state.status === 'paused' && typeof entry.run_state.expires_at === 'string');
    const expiresAt = Date.parse(entry.run_state.expires_at);
    t.mock.timers.enable({apis: ['Date'], now: Date.now()});
    const schedule = globalThis.setTimeout;
    t.mock.method(globalThis, 'setTimeout', (callback: (...args: unknown[]) => void,
        delay?: number, ...args: unknown[]) => {
      if (delay === expiresAt - Date.now()) expireTask = () => callback(...args);
      return schedule(callback, delay, ...args);
    });
  }
  const accepted = await run.resume(command);
  assert(accepted.state === 'found');
  assert.equal(accepted.receipt.observed_state.control_revision, revision + 1);
  boundary = 'observe_step_pause';
  const paused = await inspectLivePause(run, revision + 2, deadline);
  assert.equal(paused.run_state.stop_reason, 'step');
  assert.equal(paused.run_state.boundary?.position, 'before');
  const [produced, next] = plan.logical_map.steps;
  assert.equal(paused.run_state.boundary?.step_id, next.step_id);
  assert.equal(debugSampleStarts(directory, run.ref), 1);
  assert.equal(physicalStarts, 1);
  if (reopening === 'task-close' || reopening === 'task-cancel' || expiresFirstStep) {
    boundary = reopening;
    if (reopening === 'task-close') {
      await client.close();
      client = undefined;
      await drain(observation);
      const cold = coldAccess({stoppedTask: true});
      assert.equal(cold.status, 0, cold.error?.message ?? cold.stderr);
      const reopened = JSON.parse(cold.stdout);
      assert.notEqual(reopened.pid, process.pid);
      assert.deepEqual(reopened.ref, paused.run_ref);
      assert.equal(reopened.firstClose, true);
      assert.deepEqual({physical: reopened.physical, starts: reopened.starts, loss: reopened.loss},
        {physical: 0, starts: 0, loss: {}});
      completed = true;
      return;
    } else if (reopening === 'task-cancel') {
      const state = await run.status();
      assert(state.control);
      assert.equal((await run.cancel({cancelId: 'stop-parked-task', expectedRevision: state.control.revision})).kind, 'accepted');
    } else {
      assert(paused.run_state.status === 'paused' && typeof paused.run_state.expires_at === 'string');
      assert(expireTask, 'The parked task scheduled its retained deadline');
      t.mock.timers.setTime(Date.parse(paused.run_state.expires_at) + 1);
      // The awakened task rechecks the original deadline asynchronously.
      // Keep the clock advanced through stop confirmation until t.after.
      expireTask();
    }
    await expectStoppedDebug(run, reopening === 'task-cancel' ? 'cancelled' : 'failed');
    assert.equal(physicalStarts, 1);
    completed = true;
    return;
  }
  boundary = 'read_sample';
  const sample = await run.sample({step: {by: 'id', step_id: produced.step_id}, role: 'output'});
  assert(sample.state === 'available', JSON.stringify(sample));
  assert.equal(sample.capture.sampled_items, '2');
  assert(sample.data.kind === 'relation');
  assert.deepEqual(sample.data.rows.map(row => {
    assert(row[0].presence === 'present');
    return row[0].value;
  }), [1, 2]);
  const input = next.ports.find(port => port.role === 'input' && port.carrier === 'relation');
  assert(input);
  const selector = {step: {by: 'id', step_id: next.step_id}, role: 'input', input_port_id: input.port_id} as const;
  const nextRevision = paused.run_state.control_revision;
  const borrowed = await run.sample(selector, {nextRevision});
  assert(borrowed.state === 'available', JSON.stringify(borrowed));
  assert.deepEqual(borrowed.data, sample.data);
  assert.deepEqual(borrowed.capture, sample.capture);
  boundary = 'continue_original';
  const attached = await client.attach(run.ref);
  const finish = await attached.prepareResume({operationId: 'continue-original',
    expectedRevision: paused.run_state.control_revision, until: 'terminal'});
  assert.equal((await attached.resume(finish)).state, 'found');
  assert.equal((await attached.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
  assert.deepEqual(await attached.result('main').all(), [{n: 2}]);
  assert.equal(physicalStarts, 1);
  await assert.rejects(attached.sample(selector, {nextRevision}), {code: 'ClientRunDebugEntryRevisionConflict'});
  const after = await attached.lookupControlOperation(accepted.receipt.operation_ref);
  assert.deepEqual(after, accepted);
  await drain(observation);
  assert.deepEqual(starts(records, physicalStarts), {physical: 1, source: 0, compute: 2, model: 0, effect: 0});
  assert.equal((await attached.status()).control?.physical_stop, 'confirmed');

  boundary = 'submit_normal';
  const normal = await client.run(debugProgram, {
    submissionRef: client.newSubmission({nonce: 'interactive-normal-original'})});
  assert.notDeepEqual(normal.ref, run.ref);
  assert.equal((await normal.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
  assert.deepEqual(await normal.lookupControlOperation({...accepted.receipt.operation_ref, run_ref: normal.ref}),
    {state: 'unknown', reason: 'control_operation_unobserved'});
  assert.deepEqual(await normal.result('main').all(), [{n: 2}]);
  const normalPlan = (await normal.explain()).plan_view;
  assert(normalPlan);
  const normalStep = normalPlan.logical_map.steps.find(step => step.ports.some(port =>
    port.role === 'output' && port.carrier === 'relation'));
  assert.ok(normalStep);
  assert.deepEqual(await normal.sample({step: {by: 'id', step_id: normalStep.step_id}, role: 'output'}),
    {state: 'unavailable', reason: 'not_retained'});
  await drain(observation);
  assert.equal((await normal.status()).control?.physical_stop, 'confirmed');
  await client.close();
  client = undefined;
  await drain(observation);

  await assert.rejects(access(join(installation.directory, 'requests', 'client-requests.sqlite3')), {code: 'ENOENT'});
  const before = readDebugJournalCustody(installation.directory, run.ref, normal.ref);
  assert.equal(before.physical.length, 2);
  assert.ok(before.physical.every(row => row.reserved === true));
  assert.ok(before.debugSamples > 0);
  assert.equal(before.normalSamples, 0);
  assert.ok(before.samples >= before.debugSamples);

  boundary = 'reopen_same_original';
  const cold = coldAccess({stepId: produced.step_id, operation: accepted.receipt.operation_ref});
  assert.equal(cold.status, 0, cold.error?.message ?? cold.stderr);
  const observed = JSON.parse(cold.stdout);
  assert.notEqual(observed.pid, process.pid);
  assert.deepEqual(observed.ref, run.ref);
  assert.deepEqual(observed.sample, sample);
  assert.equal(observed.firstClose, true);
  assert.deepEqual(observed.control, accepted);
  assert.deepEqual({physical: observed.physical, starts: observed.starts, loss: observed.loss},
    {physical: 0, starts: 0, loss: {}});
  assert.deepEqual(readDebugJournalCustody(installation.directory, run.ref, normal.ref), before);
  t.diagnostic(JSON.stringify({firstClose: 'returned', detachedProcess: true, debugSamples: before.debugSamples,
    normalSamples: before.normalSamples, coldPhysicalStarts: observed.physical, coldTaskStarts: observed.starts}));
  completed = true;
});

const debugAccountInstallations = [
  ['Local file Account retains public Debug park, resume, and receipt lookup', 'local-file'],
  ['HTTPS file Account retains public Debug park, resume, and receipt lookup', 'https-file'],
  ['HTTPS reopened with inline Account retains public Debug park, resume, and receipt lookup', 'https-reopened'],
  ['HTTPS inline Account retains public Debug park, resume, and receipt lookup', 'https-inline'],
  ['HTTPS inline Account without Debug permission refuses a Debug start', 'https-denied'],
  ['Local file Account without Debug permission refuses a Debug start', 'local-denied'],
] as const;
for (const [name, installation] of debugAccountInstallations) {
  test(name, {timeout: 30000}, async t => {
    const root = await mkdtemp(join(await realpath(tmpdir()), 'actql-debug-file-account-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const directory = join(root, 'state');
    const principal = 'operator';
    const local = installation === 'local-file' || installation === 'local-denied';
    const accountConfig = await adoptDebugHost(directory, !local, installation !== 'https-denied' && installation !== 'local-denied');
    const accountConfiguration = await readFile(accountConfig);
    const fileAccount = () => readFileSync(accountConfig);
    const inlineAccount = () => accountConfiguration;

    async function withHttps(currentAccount: () => Uint8Array, use: (client: Client) => Promise<void>) {
      const certificates = await fixtureCertificates(root);
      const trust = getCACertificates('default');
      setDefaultCACertificates([...trust, certificates.ca.toString('utf8')]);
      let host: RemoteHost | undefined, listener: Server | undefined, client: Client | undefined;
      try {
        host = await openInstalledRemoteHttpHost({directory, authorization: {
          principal, connection: 'cli', realization: 'source-free-values',
          currentAccount: subject => subject === principal ? currentAccount() : undefined,
        }, authenticate: header => header === 'Bearer owner' ? principal : undefined});
        listener = createServer({key: certificates.key, cert: certificates.cert}, host.handler);
        const server = listener;
        await new Promise<void>(resolve => server.listen(0, '127.0.0.1', resolve));
        const address = server.address();
        assert(address !== null && typeof address === 'object');
        client = await connect({mode: 'remote', endpoint: `https://127.0.0.1:${address.port}/`,
          token: 'owner', durability: 'durable'});
        await use(client);
      } finally {
        try {await client?.close();}
        finally {
          try {
            if (listener !== undefined) {
              const server = listener;
              server.closeAllConnections();
              await new Promise<void>((resolve, reject) => server.close(error => error ? reject(error) : resolve()));
            }
          } finally {
            try {await host?.close();}
            finally {setDefaultCACertificates(trust);}
          }
        }
      }
    }

    async function assertDebug(client: Client) {
      const run = await client.run(debugProgram, {executionProfile: 'debug'});
      const entry = await inspectLivePause(run, 1, Date.now() + 15000);
      assert.equal(entry.run_state.stop_reason, 'entry');
      let revision = entry.run_state.control_revision;
      if (installation === 'https-inline') {
        const step = await run.resume(await run.prepareResume({operationId: 'step-retained-installation',
          expectedRevision: revision, until: 'step'}));
        assert(step.state === 'found');
        const paused = await inspectLivePause(run, revision + 2, Date.now() + 15000);
        assert.equal(paused.run_state.stop_reason, 'step');
        const plan = (await run.explain()).plan_view;
        assert(plan);
        assert.deepEqual((await run.explain()).run_ref, run.ref);
        assert.deepEqual((await run.explainContext()).run_ref, run.ref);
        const [first, next] = plan.logical_map.steps;
        assert.equal(entry.run_state.boundary?.step_id, first.step_id);
        assert.equal(paused.run_state.boundary?.step_id, next.step_id);
        const output = {step: {by: 'id', step_id: first.step_id}, role: 'output'} as const;
        const sample = await run.sample(output);
        assert(sample.state === 'available' && sample.data.kind === 'relation');
        assert.deepEqual(sample.data.rows.map(row => {
          assert(row[0].presence === 'present');
          return row[0].value;
        }), [1, 2]);
        const maxWireBytes = Buffer.byteLength(JSON.stringify(sample));
        assert(maxWireBytes < Buffer.byteLength(JSON.stringify(plan)));
        await assert.rejects(run.explain({maxWireBytes}));
        assert.deepEqual(await run.sample(output, {maxWireBytes}), sample);
        assert.deepEqual(await run.sample(output, {maxWireBytes: maxWireBytes - 1}),
          {state: 'unavailable', reason: 'capacity'});
        for (const limit of [{maxNodes: 5}, {maxDepth: 2}]) {
          assert.deepEqual(await run.sample(output, limit), {state: 'unavailable', reason: 'capacity'});
        }
        assert.deepEqual(await run.lookupControlOperation(step.receipt.operation_ref), step);
        revision = paused.run_state.control_revision;
      }
      const receipt = await run.resume(await run.prepareResume({operationId: 'resume-retained-installation',
        expectedRevision: revision, until: 'terminal'}));
      assert(receipt.state === 'found');
      assert.equal((await run.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
      assert.deepEqual(await run.result('main').all(), [{n: 2}]);
      const {plan_view} = await run.explain();
      assert(plan_view);
      const [first] = plan_view.logical_map.steps;
      const sample = await run.sample({step: {by: 'id', step_id: first.step_id}, role: 'output'});
      assert(sample.state === 'available', JSON.stringify(sample));
      assert.equal(sample.capture.sampled_items, '2');
      assert.equal(sample.data.kind, 'relation');
      assert.deepEqual(await run.lookupControlOperation(receipt.receipt.operation_ref), receipt);
    }

    async function assertDenied(client: Client) {
      const ordinary = await client.run(debugProgram);
      assert.equal((await ordinary.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
      assert.deepEqual(await ordinary.result('main').all(), [{n: 2}]);
      const plan = (await client.explain(debugProgram)).plan;
      assert.equal(plan.version, 'actql-plan-view/0.1');
      assert.equal(Object.hasOwn(plan.capabilities, 'debug_entry'), false);
      const submissionRef = client.newSubmission({nonce: 'debug-pause-denied'});
      const denied = (attemptId: string) => client.run(debugProgram,
        {executionProfile: 'debug', submissionRef, attemptId}).then(() => assert.fail('unexpected Run'), error => {
        assert(error instanceof Error && 'code' in error);
        assert.equal(error.code, 'SubmissionNotAccepted');
        const outcome = getSubmissionOutcome(error);
        assert.equal(outcome?.kind, 'not_accepted');
        assert.equal(outcome.problem.code, 'ClientConnectionDenied');
        assert.equal(outcome.problem.classification, 'operation_failed');
        assert.equal(Object.hasOwn(outcome, 'admission'), false);
        assert.deepEqual(outcome.submissionRef, submissionRef);
        return outcome;
      });
      const refused = await denied('first');
      assert.deepEqual(await client.lookupSubmission(submissionRef), refused);
      assert.deepEqual(await denied('second'), refused);
      const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
      const db = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile), {readOnly: true});
      try {
        const runs = db.prepare("SELECT body FROM actql_records WHERE namespace = 'client_runs'").all();
        assert.equal(runs.length, 1);
        assert(Buffer.from(runs[0].body as Uint8Array).includes(ordinary.ref.runDefinitionCid));
      } finally {db.close();}
    }

    const recorder = registerSqliteOpenRecorder();
    t.after(() => recorder.deregister());
    const assertJournalOpens = observeCombinedRunJournal(directory);
    if (local) {
      const client = await connect({mode: 'local', owner: 'local', durability: 'durable',
        installation: {directory}});
      try {await (installation === 'local-denied' ? assertDenied : assertDebug)(client);}
      finally {await client.close();}
    } else if (installation === 'https-file') {
      await withHttps(fileAccount, assertDebug);
    } else if (installation === 'https-reopened') {
      let originalRef: RunReference | undefined;
      await withHttps(fileAccount, async client => {
        const run = await client.run(debugProgram);
        assert.equal((await run.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
        originalRef = run.ref;
      });
      assert(originalRef);
      const ref = originalRef;
      await withHttps(inlineAccount, async client => {
        const retained = await client.attach(ref);
        assert.deepEqual(await retained.result('main').all(), [{n: 2}]);
        await assertDebug(client);
      });
    } else if (installation === 'https-inline') {
      await withHttps(inlineAccount, assertDebug);
    } else {
      await withHttps(inlineAccount, assertDenied);
    }
    t.diagnostic(JSON.stringify(assertJournalOpens()));
  });
}

test('an interrupted Debug entry commits its receipt, physical claim and Sample start together', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-debug-claim-'));
  const directory = join(root, 'host');
  t.after(() => rm(root, {recursive: true, force: true}));
  await adoptDebugHost(directory, false, true);
  const options = {mode: 'local', owner: 'local', durability: 'durable', installation: {directory}} as const;
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const issuer = await connect(options);
  const submissionRef = issuer.newSubmission({nonce: 'interrupted-debug-acceptance'});
  await issuer.close();
  const submission = {executionProfile: 'debug', submissionRef} as const;
  const interrupt = `
    import {DatabaseSync, StatementSync} from 'node:sqlite';
    const {connect} = await import(process.argv[1]);
    const {options, ref, revision, after, debugProgram, submission, binding} = JSON.parse(process.argv[2]);
    const client = await connect(options);
    const namespace = submission ? 'client_runs' : 'client_run_control_receipts';
    const write = StatementSync.prototype.run, execute = DatabaseSync.prototype.exec;
    let written = false;
    StatementSync.prototype.run = function(...args) {
      const result = Reflect.apply(write, this, args);
      const values = typeof args[0] === 'object' ? Object.values(args[0]) : args;
      if (values[0] === namespace && (binding ? /UPDATE/iu : /INSERT/iu).test(this.sourceSQL)) written = true;
      return result;
    };
    DatabaseSync.prototype.exec = function(sql) {
      if (written && /^COMMIT\\s*;?$/iu.test(sql.trim())) {
        if (binding) {
          written = false;
          const row = this.prepare("SELECT CAST(body AS TEXT) AS wire FROM actql_records WHERE namespace = 'client_runs'").get();
          if (JSON.parse(row.wire).publication_binding === null) return execute.call(this, sql);
        }
        if (after) execute.call(this, sql);
        process.exit(binding ? 83 : submission ? 80 : after ? 82 : 81);
      }
      return execute.call(this, sql);
    };
    if (submission) {
      await client.run(debugProgram, submission);
    } else {
      const run = await client.attach(ref);
      const command = await run.prepareResume({operationId: 'interrupted-step',
        expectedRevision: revision, until: 'step'});
      await run.resume(command);
    }
    throw new Error('missed original Write to ' + namespace);
  `;
  const interruptWrite = (input: object) => spawnSync(process.execPath, ['--input-type=module', '--eval', interrupt,
    new URL('../../packages/node/index.mjs', import.meta.url).href,
    JSON.stringify({options, ...input})], {encoding: 'utf8', timeout: 45000});
  function interruptAdmission(binding: boolean) {
    const child = interruptWrite({debugProgram, submission, after: true, binding});
    assert.equal(child.status, binding ? 83 : 80, child.error?.message ?? child.stderr);
    const journal = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile), {readOnly: true});
    try {
      const rows = journal.prepare("SELECT CAST(body AS TEXT) AS wire FROM actql_records WHERE namespace = 'client_runs'").all();
      assert.equal(rows.length, 1);
      const body = JSON.parse(String(rows[0].wire));
      assert.equal(body.dispatch_reserved, false);
      assert.equal(body.physical_start_claimed, false);
      assert.equal(Object.hasOwn(body, 'debug_park'), false);
      if (binding) assert.equal(typeof body.publication_binding, 'string');
      else assert.equal(body.publication_binding, null);
      return body;
    } finally {journal.close();}
  }
  const accepted = interruptAdmission(false);
  const bound = interruptAdmission(true);
  assert.equal(bound.request, accepted.request);
  assert.equal(bound.run_definition, accepted.run_definition);
  const original = JSON.parse(accepted.run_definition).run_definition_cid;
  const client = await connect(options);
  const {ref, revision} = await (async () => {
    try {
      const run = await client.run(debugProgram, submission);
      assert.equal(run.ref.runDefinitionCid, original);
      const entry = await inspectLivePause(run, 1, Date.now() + 15000);
      assert.equal(entry.run_state.stop_reason, 'entry');
      const duplicate = await client.run(debugProgram, submission);
      assert.deepEqual(duplicate.ref, run.ref);
      assert.deepEqual((await duplicate.inspect()).run_state, entry.run_state);
      assert.equal(debugSampleStarts(directory, run.ref), 0);
      return {ref: run.ref, revision: entry.run_state.control_revision};
    } finally {await client.close();}
  })();
  for (const after of [false, true]) {
    const child = interruptWrite({ref, revision, after});
    assert.equal(child.status, after ? 82 : 81, child.error?.message ?? child.stderr);
    const db = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile), {readOnly: true});
    try {
      const rows = (namespace: string) => db.prepare(
        'SELECT CAST(body AS TEXT) AS wire, revision FROM actql_records WHERE namespace = ?').all(namespace);
      const runs = rows('client_runs');
      assert.equal(runs.length, 1);
      const body = JSON.parse(String(runs[0].wire));
      assert.equal(JSON.parse(body.run_definition).run_definition_cid, ref.runDefinitionCid);
      assert.equal(body.publication_binding, bound.publication_binding);
      assert.equal(runs[0].revision, after ? revision + 2 : revision);
      assert.equal(body.physical_start_claimed, after);
      assert.equal(Object.hasOwn(body, 'debug_park'), !after);
      assert.equal(rows('client_run_control_receipts').length, Number(after));
      assert.equal(debugSampleStarts(directory, ref), Number(after));
    } finally {db.close();}
  }
  let starts = 0;
  const reopened = await connect({...options, installation: {directory, authorization: {
    observe(operation) {if (operation === 'physical_start_reserved') starts++;},
  }}});
  try {
    const run = await reopened.attach(ref);
    assert.deepEqual(run.ref, ref);
    // Process death after COMMIT provides no physical-stop confirmation.
    const state = await run.wait({signal: AbortSignal.timeout(15000)});
    assert.equal(state.status, 'needs_reconciliation');
    assert.equal(state.control?.physical_stop, 'unknown');
    assert.equal(state.result_available, false);
    const inspection = await run.inspect();
    assert.equal(inspection.run_state.status, 'needs_reconciliation');
    assert.ok(!inspection.available_operations.includes('resume'));
    assert.equal(starts, 0);
    assert.equal(debugSampleStarts(directory, ref), 1);
  } finally {await reopened.close();}
});
