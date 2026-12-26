// Public Model/Checkpoint acceptance in fresh processes. Reuse the existing
// execution fixture; only the independent OTLP collector is added here.
import test from 'node:test';
import assert from 'node:assert/strict';
import {spawn, execFileSync} from 'node:child_process';
import {mkdtemp, readFile, rm, writeFile} from 'node:fs/promises';
import {createServer} from 'node:http';
import {once} from 'node:events';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {DatabaseSync} from 'node:sqlite';
import {records, attributes} from './test/otlp-fixture.mjs';

import type {AddressInfo} from 'node:net';
import type {CollectorPacket} from './test/otlp-fixture.mjs';

type PhaseReport = {status: string; error?: unknown; calls: number; rows?: unknown;
  ref: {runDefinitionCid: string}; databases?: {combined: number; legacy: string[]}};
type ObservationBudgetRow = {records: number; bytes: number};

const url = (path: string) => new URL(path, import.meta.url).href;
const runtime = {
  client: url('../node/index.mjs'), httpHost: url('../local-node/http-host.mjs'),
  observation: url('./index.mjs'),
  contextApi: url('./node_modules/@opentelemetry/api/build/src/index.js'),
  contextManager: url('./node_modules/@opentelemetry/context-async-hooks/build/src/index.js'),
  inferFixture: url('../../scripts/fixtures/installed-infer-fixture.mjs'),
  providerFixture: url('../../scripts/fixtures/model-provider-binding-fixture.mjs'),
  journalObserver: url('../../scripts/fixtures/packed-query-journal.mjs'),
  environment: fileURLToPath(new URL('../../spec/local-check-environment.json', import.meta.url)),
  sourceObserver: url('../../scripts/fixtures/two-source-public-query.mjs'),
  sourceEnvironment: fileURLToPath(new URL('../../adapters/host-node/fixtures/query-amount-environment.json', import.meta.url)),
  duckdbPackage: url('../../adapters/connectors/duckdb/node/package.json'),
};
const processFixture = fileURLToPath(new URL('../../scripts/fixtures/model-resume-public-process.mjs', import.meta.url));
const modelAdopter = fileURLToPath(new URL('../../scripts/fixtures/native-source-infer-adoption.mjs', import.meta.url));
const parent = {traceId: '5'.repeat(32), spanId: '6'.repeat(16), traceFlags: 1};
const recoveredParent = {traceId: '7'.repeat(32), spanId: '8'.repeat(16), traceFlags: 1};
const expectedRows = [{id: '1', outcome: 'ok', value: {reason: null, risk: 'high'}}];
async function phase(root: string, endpoint: string, name: 'wait' | 'approve' | 'resume-again' | 'cancel',
  {observeSourceModelBoundary = false, permitCancellation = false}: {
    observeSourceModelBoundary?: boolean; permitCancellation?: boolean;
  } = {}): Promise<PhaseReport> {
  const env: NodeJS.ProcessEnv = {...process.env, ACTQL_TEST_INFER_SOURCE_ADOPTER: modelAdopter};
  for (const key of ['ACTQL_LOCAL_STATE_DIR', 'ACTQL_LOCAL_SOURCE_PROFILE',
    'ACTQL_LOCAL_EFFECT_PROFILE']) delete env[key];
  const child = spawn(process.execPath, [processFixture], {stdio: ['pipe', 'ignore', 'pipe'],
    env});
  const timeout = setTimeout(() => child.kill('SIGKILL'), 45000);
  let error = '';
  child.stderr.on('data', bytes => { if (error.length < 65536) error += bytes.toString(); });
  const caller = name === 'wait' ? parent : recoveredParent;
  child.stdin.end(JSON.stringify({root, transport: 'https', phase: name, runtime,
    observation: {endpoint, parent: caller}, observeSourceModelBoundary, permitCancellation}));
  try { assert.equal((await once(child, 'exit'))[0], 0, error); }
  finally { clearTimeout(timeout); }
  const report = JSON.parse(await readFile(join(root, `${name}-result.json`), 'utf8'));
  assert.equal(report.error, undefined);
  if (observeSourceModelBoundary) assert.deepEqual(report.databases, {combined: 1, legacy: []});
  const status = JSON.parse(await readFile(join(root, `${name}-telemetry.json`), 'utf8'));
  assert.equal(status.projection.budgetUnavailable, 0);
  return report;
}
function custody<Value>(root: string, action: (database: DatabaseSync) => Value): Value {
  const database = new DatabaseSync(join(root, 'host/state/client.sqlite3'));
  try { return action(database); } finally { database.close(); }
}
function settledAttempts(root: string) {
  return custody(root, db => db.prepare(`SELECT entry.record_key AS attempt FROM actql_records ordinal
    JOIN actql_records entry ON entry.namespace = 'client_model_call_originals' AND entry.record_key = CAST(ordinal.body AS TEXT)
    JOIN actql_records settlement ON settlement.namespace = 'client_model_call_settlements' AND settlement.record_key = entry.record_key
    WHERE ordinal.namespace = 'client_model_call_ordinals'`).all().map(row => row.attempt));
}
const transportRecords = (packets: readonly CollectorPacket[]) => records(packets, 'logs').filter(record =>
  attributes(record, 6)['actql.event'] === 'transport_completed');
function assertNoInventedModelInterval(packets: readonly CollectorPacket[]) {
  assert.equal(records(packets, 'traces').filter(record =>
    attributes(record, 9)['actql.event'] === 'transport_completed').length, 0,
  'post-invocation diagnostic delivery times cannot measure a physical Model interval');
}
test('public https: sampled approval restart retains capture and consumption', async () => {
  const root = await mkdtemp(join(tmpdir(), 'actql-otel-recovery-'));
  const packets: CollectorPacket[] = [];
  const collected: CollectorPacket[] = [];
  let succeeded = false;
  const server = createServer(async (request, response) => {
    const chunks: Buffer[] = [];
    for await (const chunk of request) chunks.push(chunk);
    const packet = {path: request.url, body: Buffer.concat(chunks)};
    packets.push(packet);
    collected.push(packet);
    response.end();
  }).listen(0, '127.0.0.1');
  await once(server, 'listening');
  try {
    execFileSync('openssl', ['req', '-x509', '-nodes',
      '-newkey', 'rsa:2048', '-keyout', 'host.key', '-out', 'host.crt', '-days', '1',
      '-subj', '/CN=localhost', '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'],
    {cwd: root, stdio: 'ignore'});
    const endpoint = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
    const observation = {observeSourceModelBoundary: true};
    const waiting = await phase(root, endpoint, 'wait', observation);
    assert.equal(waiting.status, 'waiting_checkpoint');
    assert.equal(waiting.calls, 0);
    const waitingPackets = packets.splice(0);
    const waitingBudget = custody(root, db => db.prepare('SELECT records, bytes FROM client_observation_runs').get() as ObservationBudgetRow);
    assert.ok(waitingPackets.some(packet => packet.body.includes(Buffer.from('waiting_checkpoint'))));
    const approved = await phase(root, endpoint, 'approve', observation);
    assert.deepEqual(approved.ref, waiting.ref);
    assert.equal(approved.calls, 1);
    assert.equal(approved.status, 'succeeded');
    assert.deepEqual(approved.rows, expectedRows);
    assert.ok(packets.some(packet => packet.body.includes(Buffer.from('actql.model.attempt_cid'))),
      'the physical Model attempt uses its Owner-issued identity');
    const calls = transportRecords(packets);
    assert.equal(calls.length, 1, 'one actual invoke emits one original Model entry fact');
    assert.equal(attributes(calls[0], 6)['actql.outcome'], 'confirmed',
      'returned is a physical observation, not Run or capture success');
    assert.match(attributes(calls[0], 6)['actql.model.attempt_cid'] as string, /^sha256:[a-f0-9]{64}$/u);
    const originalAttempts = settledAttempts(root);
    assert.deepEqual(originalAttempts, [attributes(calls[0], 6)['actql.model.attempt_cid']]);
    assert.equal(attributes(calls[0], 6)['actql.run.definition_cid'], approved.ref.runDefinitionCid);
    assertNoInventedModelInterval(packets);
    const approvedBudget = custody(root, db => db.prepare('SELECT records, bytes FROM client_observation_runs').get() as ObservationBudgetRow);
    assert.ok(approvedBudget.records > waitingBudget.records);
    assert.ok(approvedBudget.bytes > waitingBudget.bytes);
    assert.ok(packets.some(packet => packet.body.includes(Buffer.from('checkpoint_resolved'))));
    assert.ok(packets.some(packet => packet.path === '/v1/traces' &&
      packet.body.includes(Buffer.from(parent.traceId, 'hex')) &&
      packet.body.includes(Buffer.from(recoveredParent.traceId, 'hex'))), 'recovery links the saved caller');
    const replayed = await phase(root, endpoint, 'resume-again', observation);
    assert.deepEqual(replayed.ref, approved.ref);
    assert.deepEqual(replayed.rows, expectedRows);
    assert.deepEqual(settledAttempts(root), originalAttempts);
    assert.equal(replayed.calls, 1, 'observation/recovery never resends the Model call');
    assert.equal(transportRecords(packets).length, 1,
      'a saved response replay cannot manufacture another physical invocation fact');
    assertNoInventedModelInterval(packets);
    succeeded = true;
  } finally {
    await new Promise<Error | undefined>(resolve => server.close(resolve));
    if (succeeded) await rm(root, {recursive: true, force: true});
    else {
      await writeFile(join(root, 'failed-telemetry.json'), JSON.stringify(
        collected.map(packet => ({path: packet.path,
          body: packet.body.toString('base64')}))));
      console.error(`Retained failed observation acceptance: ${root}`);
    }
  }
});

test('public https: cancellation while waiting preserves Owner-confirmed outcome without dispatch', async () => {
  const root = await mkdtemp(join(tmpdir(), 'actql-otel-cancel-'));
  const packets: CollectorPacket[] = [];
  const server = createServer(async (request, response) => {
    const chunks: Buffer[] = [];
    for await (const chunk of request) chunks.push(Buffer.from(chunk));
    packets.push({path: request.url, body: Buffer.concat(chunks)});
    response.end();
  }).listen(0, '127.0.0.1');
  await once(server, 'listening');
  try {
    execFileSync('openssl', ['req', '-x509', '-nodes',
      '-newkey', 'rsa:2048', '-keyout', 'host.key', '-out', 'host.crt', '-days', '1',
      '-subj', '/CN=localhost', '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'],
    {cwd: root, stdio: 'ignore'});
    const endpoint = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
    const authorization = {permitCancellation: true};
    const waiting = await phase(root, endpoint, 'wait', authorization);
    assert.equal(waiting.status, 'waiting_checkpoint');
    packets.length = 0;
    const cancelled = await phase(root, endpoint, 'cancel', authorization);
    assert.equal(cancelled.status, 'cancelled');
    assert.equal(cancelled.calls, 0);
    assert.equal(cancelled.rows, undefined);
    assert.deepEqual(cancelled.ref, waiting.ref);
    const cancellations = records(packets, 'logs').map(record => attributes(record, 6))
      .filter(fields => fields['actql.event'] === 'cancellation_requested');
    assert.deepEqual(cancellations.map(fields => fields['actql.run.definition_cid']), [waiting.ref.runDefinitionCid]);
    assert.equal(transportRecords(packets).length, 0);
    assert.equal(custody(root, db => db.prepare(
      "SELECT record_key FROM actql_records WHERE namespace = 'client_model_call_originals'").all()).length, 0);
  } finally {
    await new Promise<Error | undefined>(resolve => server.close(resolve));
    await rm(root, {recursive: true, force: true});
  }
});
