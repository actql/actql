import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {mkdir, mkdtemp, readFile, realpath} from 'node:fs/promises';
import {createServer} from 'node:https';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import type {AddressInfo} from 'node:net';
import type {Client} from '@actql/node';
import {connect} from '@actql/node';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import type {WireRunPlanView} from '../packages/client-wire/index.mjs';
import type {ResultDescription} from '../packages/sdk/index.mjs';
import {observeGraphSnapshotFiles} from './fixtures/graph-snapshot-observation.mjs';

const packed = process.env.ACTQL_GRAPH_PACKED === '1';
const scratch = new URL(packed ? './source-snapshot-state/'
  : '../_build/graph-source-snapshot/', import.meta.url);
await mkdir(scratch, {recursive: true});

// Authored source and oracle: two independently keyed self-loops allow exactly
// two ordered TRAIL paths of length two. Neither parser output nor a product
// snapshot encoder is used to construct this expectation.
const source = `
WITH n AS (SELECT 1 AS id)
, e AS (SELECT 10 AS key, 1 AS src, 1 AS dst
  UNION ALL SELECT 11 AS key, 1 AS src, 1 AS dst)
, g AS (GRAPH (
  NODE TABLES (n AS N KEY (id) LABEL Node NO PROPERTIES)
  EDGE TABLES (e AS E KEY (key)
    SOURCE KEY (src) REFERENCES N DESTINATION KEY (dst) REFERENCES N
    LABEL R NO PROPERTIES)
))
FROM GRAPH g |> MATCH p = TRAIL (:Node)-[:R]->(:Node)-[:R]->(:Node)
  |> SELECT PATH_LENGTH(p) AS depth |> RESULT paths
`;
const expectedRows = [{depth: 2}, {depth: 2}];
const expectedColumns = [{name: 'depth', contract: {type: 'number', nullable: false}}];

type LogicalStep = WireRunPlanView['plan_view']['logical_map']['steps'][number];
type TaskAttempt = NonNullable<WireRunPlanView['execution_attempts']>[number];
type Snapshots = ReturnType<ReturnType<typeof observeGraphSnapshotFiles>>;

function checkRelationInputs(consumer: LogicalStep, producers: readonly LogicalStep[]) {
  const sources = producers.map((producer, portOrdinal) => {
    const output = producer.ports.find(port => port.role === 'output' && port.port_ordinal === 0);
    assert(output);
    assert.equal(output.carrier, 'relation');
    return {portOrdinal, carrier: 'relation',
      source: {kind: 'logical_output', step_id: producer.step_id, output_port_id: output.port_id}};
  });
  assert.deepEqual(consumer.ports.filter(port => port.role === 'input').map(port => ({
    portOrdinal: port.port_ordinal, carrier: port.carrier, source: port.source,
  })), sources);
}

function checkSnapshotTasks(journal: string, result: ResultDescription, snapshots: Snapshots) {
  const database = new DatabaseSync(journal, {readOnly: true});
  try {
    const readOriginal = (namespace: string) => {
      const records = database.prepare('SELECT body FROM actql_records WHERE namespace = ?').all(namespace);
      assert.equal(records.length, 1, namespace);
      assert(records[0].body instanceof Uint8Array);
      return JSON.parse(Buffer.from(records[0].body).toString('utf8'));
    };
    const run = readOriginal('client_runs');
    const definition = JSON.parse(run.run_definition);
    const runCid = result.ref.runDefinitionCid;
    assert.equal(definition.run_definition_cid, runCid);
    const {plan_view: planWire} = JSON.parse(JSON.parse(run.run_observation_originals).plan);
    const plan: WireRunPlanView['plan_view'] = JSON.parse(planWire);
    assert.equal(plan.compiled_plan_cid, definition.compiled_plan_cid);
    const stepsById = new Map(plan.logical_map.steps.map(step => [step.step_id, step]));
    const taskSteps = new Map<number, readonly string[]>();
    for (const row of database.prepare(`
      SELECT record_key, revision, body FROM actql_records WHERE namespace = 'client_run_execution_decisions'
    `).all()) {
      assert(row.body instanceof Uint8Array);
      const [digest, owner, wire, ...extra] = Buffer.from(row.body).toString('utf8').split('\n');
      assert.equal(extra.length, 0);
      assert.equal(owner, runCid);
      assert.equal(digest, createHash('sha256').update(owner + '\n' + wire).digest('hex'));
      const attempt: TaskAttempt = JSON.parse(wire);
      assert.equal(row.revision, 0);
      assert.equal(attempt.attempt, 1);
      assert(String(row.record_key).endsWith(`:${attempt.task}:${attempt.attempt}`));
      assert(!taskSteps.has(attempt.task), 'each Task has one original attempt');
      taskSteps.set(attempt.task, attempt.logical_step_ids);
    }
    const task = (ordinal: number, first: number, end: number) => {
      const original = taskSteps.get(ordinal);
      assert(original, `missing Task ${ordinal}`);
      assert.equal(original.length, end - first, `Task ${ordinal} interval [${first},${end})`);
      return original.map((stepId, offset) => {
        const step = stepsById.get(stepId);
        assert(step);
        assert.equal(step.key.stage_ordinal, 0);
        assert.deepEqual(step.key.occurrence, {kind: 'operation', operation_ordinal: first + offset});
        return step;
      });
    };
    const [, , nodes] = task(0, 0, 3);
    const [, , left, , , right, edges] = task(1, 3, 10);
    const [graph] = task(2, 10, 11);
    const [trail] = task(4, 12, 13);
    const [depth, projection, terminal] = task(5, 13, 16);
    assert.equal(nodes.operator, 'select');
    assert.equal(edges.operator, 'append');
    assert.equal(graph.operator, 'graph');
    checkRelationInputs(edges, [left, right]);
    checkRelationInputs(graph, [nodes, edges]);
    assert.equal(trail.operator, 'traverse');
    assert.deepEqual([depth.operator, projection.operator, terminal.operator], ['derive', 'select', 'select']);
    checkRelationInputs(depth, [trail]);
    checkRelationInputs(projection, [depth]);
    checkRelationInputs(terminal, [projection]);

    assert.deepEqual(snapshots.map(snapshot => {
      assert(snapshot.original);
      return {task: snapshot.original.task, rows: snapshot.rowCount};
    }).sort((left, right) => left.task - right.task), [
      {task: 0, rows: 1}, // Node relation at Graph input 0.
      {task: 1, rows: 2}, // Both UNION ALL operands share one Task and hand off at Graph input 1.
      {task: 2, rows: undefined},
      {task: 5, rows: expectedRows.length}, // Terminal projection supplying the named Result.
    ]);
    const terminalSnapshot = snapshots.find(snapshot => snapshot.original?.task === 5);
    assert(terminalSnapshot);
    const payload = readOriginal('publication_payload');
    const request = JSON.parse(payload.request_json);
    assert.equal(result.resultName, 'paths');
    assert.equal(request.result_definition_cid, result.resultDefinitionCid);
    assert.equal(payload.state, 'sealed');
    assert.equal(payload.physical_digest, terminalSnapshot.cid);
    assert.equal(payload.actual_bytes, String(terminalSnapshot.bytes));
  } finally {
    database.close();
  }
}

for (const mode of ['local', 'remote'] as const) {
  test(`authored Graph source preserves parallel edges through snapshot and ${mode} Result`,
    {timeout: 60_000}, async t => {
      const starts: string[] = [];
      const observe: NonNullable<Parameters<typeof openInstalledRemoteHttpHost>[0]['authorization']['observe']> =
        (operation, detail) => {
          if (operation === 'physical_start_reserved') starts.push(detail.ref.runDefinitionCid);
        };
      const directory = packed ? fileURLToPath(new URL(mode, scratch)) : join(
        await mkdtemp(fileURLToPath(new URL(`${mode}-`, scratch))), 'adopted');
      if (!packed) {
        const {adoptNativeGraphResultFixture} = await import('./fixtures/native-graph-source-host.mjs');
        await adoptNativeGraphResultFixture(fileURLToPath(new URL('../', import.meta.url)), directory, 'paths');
      }
      const journal = join(directory, 'state', 'client.sqlite3');
      const snapshotFiles = observeGraphSnapshotFiles(t.mock, await realpath(join(directory, 'results')), journal);
      t.after(snapshotFiles.close);
      let client: Client;
      if (mode === 'local') {
        client = await connect({mode, owner: 'local', installation: {directory, authorization: {observe}}});
      } else {
        const account = await readFile(join(directory, 'source', 'account.json'));
        const host = await openInstalledRemoteHttpHost({directory, authorization: {
          principal: 'operator', connection: 'cli', realization: 'source-free-values',
          currentAccount: subject => subject === 'operator' ? account : undefined, observe,
        }, authenticate: header => header === 'Bearer fixture-token' ? 'operator' : undefined});
        t.after(() => host.close());
        let material;
        if (packed) {
          const read = (name: string) => readFile(new URL(`./tls/${name}`, import.meta.url));
          material = {ca: await read('ca.crt'), siteKey: await read('site.key'),
            siteCertificate: await read('site.crt')};
        } else {
          const {certificates} = await import('../adapters/site-node/https-test-certificates.mjs');
          material = await certificates(await mkdtemp(fileURLToPath(new URL('tls-', scratch))));
        }
        const previousCAs = getCACertificates('default');
        setDefaultCACertificates([...previousCAs, material.ca.toString('utf8')]);
        t.after(() => setDefaultCACertificates(previousCAs));
        const server = createServer({key: material.siteKey, cert: material.siteCertificate}, host.handler);
        await new Promise<void>((resolve, reject) => {
          server.once('error', reject);
          server.listen(0, '127.0.0.1', resolve);
        });
        t.after(async () => {
          server.closeAllConnections();
          await new Promise<Error | undefined>(resolve => server.close(resolve));
        });
        client = await connect({mode, endpoint: `https://127.0.0.1:${(server.address() as AddressInfo).port}/`,
          token: 'fixture-token'});
      }
      t.after(() => client.close());
      const submissionRef = client.newSubmission({nonce: `source-snapshot-${mode}`});
      const options = {format: 'aql-text' as const, submissionRef};
      const run = await client.run(source, options);
      const state = await run.wait();
      assert.equal(state.status, 'succeeded', JSON.stringify(state));
      assert.deepEqual(await run.result('paths').all(), expectedRows);
      const result = await run.result('paths').describe();
      assert.deepEqual(result.columns, expectedColumns);
      const snapshots = snapshotFiles();
      for (const snapshot of snapshots) {
        assert.equal(snapshot.original?.run, run.ref.runDefinitionCid);
        assert.match(snapshot.cid, /^sha256:[0-9a-f]{64}$/u);
        assert.ok(snapshot.bytes > 0);
        assert.equal(snapshot.verifiedReadBytes, snapshot.bytes);
        assert.equal(snapshot.reclaimed, true, 'the exact file and its allocation have been reclaimed');
      }
      checkSnapshotTasks(journal, result, snapshots);
      assert.deepEqual(starts, [run.ref.runDefinitionCid]);
      assert.deepEqual(await (await client.attach(run.ref)).result('paths').all(), expectedRows);
      assert.deepEqual((await client.run(source, options)).ref, run.ref);
      assert.deepEqual(starts, [run.ref.runDefinitionCid], 'read/attach/request reuse dispatches no new work');
      assert.deepEqual(snapshotFiles(), snapshots);
      t.diagnostic('Authored source → ordinary Host → saved/restored Graph → TRAIL Named Result; no independent exact snapshot CID claim');
    });
}
