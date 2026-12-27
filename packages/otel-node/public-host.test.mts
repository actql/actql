import test, {after} from 'node:test';
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createServer as httpsServer} from 'node:https';
import {createServer as httpServer} from 'node:http';
import {mkdtemp, readFile, realpath, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {once} from 'node:events';
import {DatabaseSync} from 'node:sqlite';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {context, trace, ROOT_CONTEXT, propagation} from '@opentelemetry/api';
import {AsyncLocalStorageContextManager} from '@opentelemetry/context-async-hooks';
import {createNodeHostObservability} from './index.mjs';
import {connect as localConnect} from '@actql/node';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import {connect as remoteConnect, getSubmissionCheckObservation, getSubmissionOutcome,
  getCheckInput, resolveCheckLocation} from '../sdk/index.mjs';
import {canonicalJson} from '../sdk/host-port.mjs';
import {adoptValuesHost} from '../../adapters/host-node/fixtures/adopted-values-host.mjs';
import {finiteValuesOperatorAccount} from '../../scripts/test-native-local-source-result.mjs';
import {localSqliteCombinedFormat} from '../../adapters/store-local/local-sqlite-format.generated.mjs';
import {observeCombinedRunJournal, registerSqliteOpenRecorder} from
  '../../adapters/host-node/fixtures/sqlite-open-record.fixture.mjs';
import {records, attributes, field, assertNoMetricExemplars} from './test/otlp-fixture.mjs';

import type {AddressInfo} from 'node:net';
import type {Server} from 'node:https';
import type {TestContext} from 'node:test';
import type {CollectorPacket} from './test/otlp-fixture.mjs';

type Client = Awaited<ReturnType<typeof localConnect | typeof remoteConnect>>;
type ReportedCheck = Extract<Awaited<ReturnType<Client['check']>>, {report: unknown}>;
type StructureReason = ReportedCheck['report']['reasons'][number] & Readonly<{
  facts: Readonly<{issue: string}>;
  location: Readonly<{kind: 'structured'; pointer: string}>;
}>;
type RejectedSubmission = Extract<NonNullable<ReturnType<typeof getSubmissionOutcome>>, {problem: unknown}>;
type Host = Awaited<ReturnType<typeof openInstalledRemoteHttpHost>>;
type Code = Readonly<{code?: string; cause?: Readonly<{code?: string}>}>;

const sqliteRecorder = registerSqliteOpenRecorder();
after(() => sqliteRecorder.deregister());

const sentinel = 'SECRET_SENTINEL';
const parent = {traceId: '3'.repeat(32), spanId: '4'.repeat(16), traceFlags: 1};
const program = JSON.stringify({version: 'actql/0.1', id: 'private-program', stages: [{
  id: 'source', inputs: {}, steps: [{as: 'selected', values: {
    schema: {id: {type: 'number', nullable: false}, secret: {type: 'string', nullable: false}},
    rows: [{id: 1, secret: sentinel}, {id: 2, secret: sentinel}],
  }}], results: {rows: {from: 'selected', fields: ['id', 'secret']}},
}], results: {answer: {from: {stage: 'source', result: 'rows'}}}});

async function collect(t: TestContext, failure = false) {
  const packets: CollectorPacket[] = [];
  const server = httpServer(async (request, response) => {
    const chunks: Buffer[] = [];
    for await (const chunk of request) chunks.push(chunk);
    packets.push({path: request.url, body: Buffer.concat(chunks)});
    if (failure && request.url === '/v1/traces') response.statusCode = 503;
    response.end();
  }).listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(() => new Promise<Error | undefined>(resolve => server!.close(resolve)));
  return {packets, endpoint: `http://127.0.0.1:${(server.address() as AddressInfo).port}`};
}
function journalCount(path: string, sql: string) {
  const database = new DatabaseSync(path, {readOnly: true});
  try { return database.prepare(sql).get()!.n; }
  finally { database.close(); }
}

for (const [transport, mode] of [['local', 'normal'], ['https', 'normal'],
  ['local', 'export-failure'], ['local', 'overflow'], ['local', 'disabled'],
  ['https', 'unsampled-parent'], ['local', 'denied-run-read'],
  ['https', 'export-failure'], ['https', 'denied-run-read'],
  ['local', 'observation-commit-lost'], ['local', 'row-diagnostics'],
  ['local', 'check-only'], ['https', 'check-only'], ['https', 'check-only-unsampled'],
  ['local', 'check-only-export-failure'], ['https', 'check-only-export-failure']]) {
test(`public ${transport} Host: ${mode} observations preserve execution`, async t => {
  const root = await realpath(await mkdtemp(join(tmpdir(), 'actql-otel-public-')));
  let diagnosticRunCid: string | undefined;
  let observationCommitLosses = 0;
  let runWriter: DatabaseSync | undefined;
  let observationWriter: DatabaseSync | undefined;
  if (mode === 'observation-commit-lost') {
    const writesObservation = new WeakSet<DatabaseSync>();
    const prepare = DatabaseSync.prototype.prepare;
    const exec = DatabaseSync.prototype.exec;
    t.mock.method(DatabaseSync.prototype, 'prepare', function(this: DatabaseSync, sql: string) {
      const statement = Reflect.apply(prepare, this, [sql]);
      const observationInsert = /^INSERT INTO (?:main\.)?client_observation_runs\b/u.test(sql.trim());
      if (observationInsert || /^INSERT INTO (?:main\.)?actql_records\b/u.test(sql.trim())) {
        const database = this, run = statement.run;
        statement.run = function (...args: unknown[]) {
          const result = Reflect.apply(run, statement, args);
          if (observationInsert) {
            observationWriter = database;
            writesObservation.add(database);
          } else if (args[0] === 'client_runs') runWriter = database;
          return result;
        };
      }
      return statement;
    });
    t.mock.method(DatabaseSync.prototype, 'exec', function(this: DatabaseSync, sql: string) {
      const result = Reflect.apply(exec, this, [sql]);
      if (sql === 'COMMIT' && writesObservation.delete(this) && observationCommitLosses === 0) {
        observationCommitLosses++;
        throw new Error('ObservationCommitResponseLostForTest');
      }
      return result;
    });
  }
  const checkOnly = mode.startsWith('check-only');
  const exportFailure = mode.endsWith('export-failure');
  const unsampled = mode === 'unsampled-parent' || mode === 'check-only-unsampled';
  const sink = await collect(t, exportFailure);
  const openObservation = () => createNodeHostObservability(mode === 'disabled' ? {} : {endpoint: sink.endpoint,
    metrics: {endpoint: `${sink.endpoint}/v1/metrics`},
    logs: {endpoint: `${sink.endpoint}/v1/logs`},
    ...(['row-diagnostics', 'denied-run-read'].includes(mode) ? {events: {level: 'diagnostic'},
      measurements: {include: ['duration', 'resources', 'rows']}} : {}),
    ...(mode === 'overflow' ? {projectionLimits: {queueRecords: 1}} : {})});
  const adapter = openObservation();
  const directory = join(root, 'host');
  const installation = {directory, observation: adapter.connection};
  const owner = 'operator';
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const journal = join(installation.directory, stateDirectory, journalDatabaseFile);
  const runRows = () => journalCount(journal,
    "SELECT count(*) AS n FROM actql_records WHERE namespace = 'client_runs'");
  let client: Client | undefined, host: Host | undefined, server: Server | undefined;
  const manager = new AsyncLocalStorageContextManager().enable();
  assert.equal(context.setGlobalContextManager(manager), true);
  t.after(() => { context.disable(); manager.disable(); });
  t.after(async () => {
    await client?.close();
    if (server) await new Promise<Error | undefined>(resolve => server!.close(resolve));
    await host?.close(); await adapter.close();
    await rm(root, {recursive: true, force: true});
  });
  const accountPath = await adoptValuesHost(directory, {
    configuredHttps: transport === 'https',
    resultNames: ['answer'],
  });
  let account = await readFile(accountPath);
  const observeJournal = observeCombinedRunJournal(installation.directory);
  const caller = {...parent, traceFlags: unsampled ? 0 : 1};
  let current = trace.setSpanContext(ROOT_CONTEXT, caller);
  current = propagation.setBaggage(current, propagation.createBaggage({secret: {value: sentinel}}));
  const closeHost = async () => {
    await client?.close();
    if (server) { await new Promise<Error | undefined>(resolve => server!.close(resolve)); server = undefined; }
    await host?.close(); host = undefined;
  };
  await context.with(current, async () => {
    if (transport === 'https') {
      execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
        '-keyout', 'host.key', '-out', 'host.crt', '-days', '1', '-subj', '/CN=localhost',
        '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'], {cwd: root, stdio: 'ignore'});
      const trusted = getCACertificates('default');
      setDefaultCACertificates([...trusted, await readFile(join(root, 'host.crt'), 'utf8')]);
      t.after(() => setDefaultCACertificates(trusted));
      host = await openInstalledRemoteHttpHost({...installation,
        authenticate: header => header === `Bearer ${sentinel}` ? owner : undefined,
        authorization: {principal: owner, connection: 'cli', realization: 'source-free-values',
          currentAccount: subject => subject === owner ? account : undefined}});
      server = httpsServer({key: await readFile(join(root, 'host.key')),
        cert: await readFile(join(root, 'host.crt'))}, host.handler).listen(0, '127.0.0.1');
      await once(server, 'listening');
      client = await remoteConnect({mode: 'remote', durability: 'durable',
        endpoint: `https://127.0.0.1:${(server.address() as AddressInfo).port}/`, token: sentinel,
        traceContext: adapter.currentContext});
    } else client = await localConnect({mode: 'local', owner: 'local',
      durability: 'durable', installation});
    const check = await client.check(`SELECT ${sentinel} FROM`, {kind: 'text', scope: 'bound_input', format: 'sql'});
    assert.equal((check as ReportedCheck).report.verdict, 'invalid');
    assert.equal(runRows(), 0, 'checking creates no Run');
    if (checkOnly) {
      await closeHost();
      return;
    }
    if (mode === 'normal') {
      const typed = await client.check('SELECT @id AS id', {kind: 'text', scope: 'bound_input', format: 'sql',
        parameterDeclarations: {id: {type: 'number'}},
        parameters: {id: 'not-a-number'}});
      assert.equal((typed as ReportedCheck).report.verdict, 'invalid');
      assert.equal(runRows(), 0, 'a value/schema mismatch creates no Run');
      const original = {version: 'actql/0.1', id: sentinel};
      let rejected;
      try { await client.start(original); }
      catch (error) { rejected = error; }
      const checked = getSubmissionCheckObservation(rejected) as ReportedCheck | undefined;
      assert.equal(checked?.report.verdict, 'invalid',
        `structured submission diagnostics survive observation wiring (${(rejected as Code | undefined)?.code}; ${(getSubmissionOutcome(rejected) as RejectedSubmission | undefined)?.problem?.code}; ${(rejected as Code | undefined)?.cause?.code})`);
      const reason = checked!.report.reasons.find(reason =>
        reason.code === 'program_structure_invalid') as StructureReason | undefined;
      assert.equal(reason?.facts.issue, 'missing_field');
      assert.equal(reason!.location.kind, 'structured');
      assert.equal(reason!.location.pointer, '');
      assert.deepEqual((getCheckInput(checked!, 'program') as {value: unknown}).value, original);
      assert.equal((resolveCheckLocation(checked!, reason!.location) as {pointer: string}).pointer, '');
      assert.equal(runRows(), 0,
        'a rejected structured submission creates no Run');
    }
    const other = mode === 'row-diagnostics' ? await client.startSource(program, {format: 'json',
      submissionRef: client.newSubmission({nonce: 'other-observed-run'})}) : undefined;
    if (other !== undefined) assert.equal((await other.wait()).status, 'succeeded');
    const run = await client.startSource(program, {format: 'json',
      submissionRef: client.newSubmission({nonce: 'first-observed-run'})});
    if (mode === 'denied-run-read') {
      assert.equal(runRows(), 1, 'the original submission admits one Run');
      const revoked = Buffer.from(canonicalJson(finiteValuesOperatorAccount('run-read', false, 'answer')));
      if (transport === 'https') {
        account = revoked;
      } else {
        // Local holds the adopted file. A change must refuse the open
        // original without adopting the new bytes or widening its scope.
        await writeFile(accountPath, revoked);
      }
      await assert.rejects(run.wait(),
        {code: transport === 'https' ? 'ClientConnectionDenied' : 'RunStateObservationUnavailable'},
        'observation never supplies the missing original Run read permission');
      assert.equal(runRows(), 1, 'the refused Wait does not create another Run');
    } else {
      assert.equal((await run.wait()).status, 'succeeded');
      assert.deepEqual(await run.result('answer').all(),
        [{id: 1, secret: sentinel}, {id: 2, secret: sentinel}]);
      assert.equal(runRows(), other === undefined ? 1 : 2);
      if (other !== undefined) {
        assert.notEqual(run.ref.runDefinitionCid, other.ref.runDefinitionCid);
        diagnosticRunCid = run.ref.runDefinitionCid;
        assert.equal((await run.status()).status, 'succeeded');
      }
      if (mode === 'normal') {
        assert.equal((await run.status()).status, 'succeeded');
        const before = adapter.status().projection!.repeated;
        for (let n = 0; n < 2; n++) assert.equal((await run.status()).status, 'succeeded');
        assert.equal(adapter.status().projection!.repeated, before + 2,
          'each unchanged public status suppresses the same Owner fact');
        if (transport === 'local') {
          const ref = run.ref;
          const key = [ref.namespaceId, ref.authorityScopeCid, ref.runDefinitionCid] as const;
          const readBudget = () => {
            const database = new DatabaseSync(journal, {readOnly: true});
            try {
              return database.prepare(`SELECT records, bytes, owner_fact_key, configuration_revision FROM client_observation_runs
                WHERE namespace_id = ? AND authority_scope_cid = ? AND run_definition_cid = ?`)
                .get(...key);
            } finally {database.close();}
          };
          const budget = readBudget();
          assert(typeof budget?.owner_fact_key === 'string');
          await closeHost();
          const reopenedObservation = openObservation();
          try {
            client = await localConnect({mode: 'local', owner: 'local', durability: 'durable',
              installation: {...installation, observation: reopenedObservation.connection}});
            const restored = await client.attach(ref);
            assert.deepEqual(restored.ref, ref);
            assert.equal((await restored.status()).status, 'succeeded');
            assert.ok(reopenedObservation.status().projection!.repeated > 0);
            assert.deepEqual(readBudget(), budget);
            const setBudgetOriginal = (ownerFact: string, revision: string) => {
              const database = new DatabaseSync(journal);
              try {
                const updated = database.prepare(`UPDATE client_observation_runs
                  SET owner_fact_key = ?, configuration_revision = ?
                  WHERE namespace_id = ? AND authority_scope_cid = ? AND run_definition_cid = ?`)
                  .run(ownerFact, revision, ...key);
                assert.equal(updated.changes, 1);
              } finally {database.close();}
            };
            const originalFact = budget.owner_fact_key;
            const originalRevision = budget.configuration_revision;
            assert(typeof originalRevision === 'string');
            try {
              for (const [ownerFact, revision] of [['invalid-owner-fact', originalRevision],
                [originalFact, `${originalRevision}-foreign`]] as const) {
                setBudgetOriginal(ownerFact, revision);
                const rejectedBudget = readBudget();
                const before = reopenedObservation.status().projection!.budgetUnavailable;
                assert.equal((await restored.status()).status, 'succeeded');
                assert.ok(reopenedObservation.status().projection!.budgetUnavailable > before);
                assert.deepEqual(readBudget(), rejectedBudget);
              }
            } finally {setBudgetOriginal(originalFact, originalRevision);}
            assert.equal(runRows(), 1);
          } finally {await closeHost(); await reopenedObservation.close();}
        }
      }
    }
    await closeHost();
  });
  const databaseOpens = observeJournal();
  t.diagnostic(`Run Journal SQLite opens: ${JSON.stringify(databaseOpens)}`);
  const logs = Buffer.concat(sink.packets.filter(packet => packet.path === '/v1/logs').map(packet => packet.body));
  for (const packet of sink.packets) assert.equal(packet.body.includes(Buffer.from(sentinel)), false);
  if (checkOnly) {
    const checkFacts = records(sink.packets, 'logs').map(record => attributes(record, 6));
    assert.deepEqual(checkFacts, [{
      'actql.operation': 'check',
      'actql.event': 'check_completed',
      'actql.observation.version': 'actql-observation/0.1',
      'actql.check.verdict': 'invalid',
      'actql.outcome': 'failed',
    }]);
    const spans = records(sink.packets, 'traces');
    if (unsampled) {
      assert.deepEqual(spans, []);
    } else {
      assert.ok(spans.length >= 1);
      for (const span of spans) {
        const traceId = field(span, 1), parentSpanId = field(span, 4);
        assert.ok(Buffer.isBuffer(traceId) && Buffer.isBuffer(parentSpanId));
        assert.equal(traceId.toString('hex'), parent.traceId);
        assert.equal(parentSpanId.toString('hex'), parent.spanId);
        assert.equal(field(span, 5)?.toString(), 'actql.check');
        const started = field(span, 7), finished = field(span, 8);
        assert.ok(Buffer.isBuffer(started) && Buffer.isBuffer(finished));
        assert.ok(finished.readBigUInt64LE() > started.readBigUInt64LE());
        assert.deepEqual(attributes(span, 9), checkFacts[0]);
      }
      if (exportFailure) assert.ok(adapter.status().signals.traces.failed > 0);
      else assert.equal(spans.length, 1);
    }
    return;
  }
  if (mode === 'observation-commit-lost') {
    assert.equal(observationCommitLosses, 1);
    assert.ok(runWriter);
    assert.equal(observationWriter, runWriter, 'the observation Write used the original Run Journal connection');
    assert.ok(adapter.status().projection!.budgetUnavailable > 0);
    t.diagnostic('observation COMMIT response lost once; public wait and Result still succeeded');
    return;
  }
  if (mode === 'denied-run-read') {
    const facts = records(sink.packets, 'logs').map(record => attributes(record, 6));
    assert.equal(facts.some(values => ['owner_observed', 'selected_rows_observed']
      .includes(values['actql.event'] as string)), false);
    return;
  }
  if (mode === 'disabled') {
    assert.equal(sink.packets.length, 0);
    assert.equal(adapter.status().projection!.dropped, 0);
    // The combined schema includes this table without allocating any observation custody.
    assert.equal(journalCount(journal, 'SELECT count(*) AS n FROM client_observation_runs'), 0,
      'disabled observation does not allocate custody');
    return;
  }
  if (mode === 'overflow') {
    assert.ok(adapter.status().projection!.queueOverflow > 0);
    return;
  }
  if (mode === 'export-failure') assert.ok(adapter.status().signals.traces.failed > 0);
  for (const event of ['check_completed', 'task_started', 'task_completed',
    'result_committed', 'cleanup_completed', 'owner_observed']) {
    assert.equal(logs.includes(Buffer.from(event)), true, event);
  }
  const logRecords = records(sink.packets, 'logs');
  const checks = logRecords.filter(record =>
    field(field(record, 5) as Buffer, 1)!.toString() === 'check_completed');
  assert.ok(checks.length > 0);
  for (const record of checks) {
    const values = attributes(record, 6);
    assert.equal(values['actql.check.verdict'], 'invalid');
    assert.equal(Object.keys(values).some(key => /run|program/iu.test(key)), false,
      'actual pre-Run checker records have no invented Run or Program identity');
  }
  const ownerRecords = logRecords.map(record => attributes(record, 6))
    .filter(values => values['actql.event'] === 'owner_observed');
  assert.ok(ownerRecords.some(values => values['actql.outcome'] === 'succeeded' &&
    /^sha256:[a-f0-9]{64}$/u.test(values['actql.run.definition_cid'] as string)));
  if (mode === 'row-diagnostics') {
    assert.ok(diagnosticRunCid);
    const facts = logRecords.map(record => attributes(record, 6))
      .filter(values => values['actql.run.definition_cid'] === diagnosticRunCid);
    assert.ok(facts.some(values => values['actql.event'] === 'owner_observed' &&
      values['actql.outcome'] === 'succeeded'));
    assert.ok(facts.some(values => values['actql.event'] === 'resources_observed' &&
      values['actql.resource.scope'] === 'managed-run-ledger'));
    const rowObservations = facts.filter(values => values['actql.event'] === 'selected_rows_observed');
    assert.equal(rowObservations.length, 1, 'reading the same succeeded state emits one selected-row fact');
    assert.ok(rowObservations.some(values => !Object.hasOwn(values, 'actql.rows.owner') &&
      values['actql.rows.selection'] === 'run-definition' &&
      values['actql.rows.kind'] === 'run' &&
      values['actql.rows.returned'] === 1n &&
      !Object.hasOwn(values, 'actql.rows.unrelated') &&
      values['actql.rows.coverage'] === 'selected-returned'));
  }
  assertNoMetricExemplars(sink.packets);
  assert.equal(logs.includes(Buffer.from('actql.check.verdict')), true);
  assert.equal(logs.includes(Buffer.from('invalid')), true);
  assert.equal(sink.packets.some(packet => packet.path === '/v1/traces' &&
    packet.body.includes(Buffer.from(parent.traceId, 'hex'))), !unsampled,
    'caller sampling decision reaches Host without affecting execution');
  for (const packet of sink.packets) {
    assert.equal(packet.body.includes(Buffer.from(sentinel)), false, packet.path);
    if (packet.path === '/v1/metrics') assert.equal(packet.body.includes(Buffer.from('actql.run.id')), false);
  }
  assert.equal(adapter.status().projection!.budgetUnavailable, 0);
});
}
