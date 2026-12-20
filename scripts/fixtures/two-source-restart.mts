// An owned fresh process. The source driver and the pack-once driver supply
// entry-point URLs; this file and its public acceptance helper stay unchanged.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {writeFileSync} from 'node:fs';
import {copyFile, readFile, writeFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {userInfo} from 'node:os';
import {basename, resolve} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {canonical, expectedTwoSourceResults, loadTwoSourceFixtures, observeTwoSourceProvider,
  readTwoSourceJournal, openTwoSourcePublicHost, exerciseTwoSourcePublicQuery, adoptTwoSourceFixture,
  readCommittedRunSourceEvidence,
  verifyTwoSourceRetained} from './two-source-public-query.mjs';

import {withPackedAdoptedHost} from './packed-adopted-source-free.mjs';
import type {Client, Execution, NodeConnectionOptions, RunReference} from '@actql/node';

type PublicHostInput = Parameters<typeof openTwoSourcePublicHost>[0];
type Installation = Awaited<ReturnType<typeof import('./two-source-public-query.mjs').installTwoSourceFixtures>>;
type SubmissionRef = ReturnType<Client['newSubmission']>;
type Journal = ReturnType<typeof readTwoSourceJournal>;
type Configuration = {
  root: string; fixtureDirectory: string; installation: Installation;
  authorization: PublicHostInput['authorization'];
  runtime: {sdk: string; local: string; embeddedLocal: boolean; duckdbPackage: string};
};
type RunOriginal = {mode: PublicHostInput['mode']; ref: RunReference; submissionRef: SubmissionRef};
type ResourceUsage = {
  reservedTransferBytes: string; heldBytes: string; reservedRetentionBytes: string;
  reservedExecutionBytes: string; uncertainTransferBytes: string;
  holdings: string; attempts: string; peakRetentionBytes: string;
};
type ObservationDetail = {
  task?: number; ref?: RunReference; resourceUsage?: ResourceUsage;
  acquisition?: {selection: {selectedCandidate: string}};
};
type Observation = ObservationDetail & {name: string};
type InspectAcquisition = (input: {requestId: string; principalId: string;
  connection: {mode: 'remote'; owner: 'remote'}}) => Promise<{state: string; ref?: RunReference}>;
type CrashReport = {submissionRef: SubmissionRef; ref: RunReference; journal: Journal};
type ProviderFailure = Error & {code?: string};
type SubmissionFailure = ProviderFailure & {submissionRef?: SubmissionRef; cause?: {code: string}};
type CleanupFailure = Error & {code?: string; cleanupPending?: boolean;
  failures: {primary: ProviderFailure; cleanup: ProviderFailure}[]};
const [configurationPath, action, caseName = action] = process.argv.slice(2);
const configuration: Configuration = JSON.parse(await readFile(configurationPath, 'utf8'));
const {root, fixtureDirectory, runtime, installation, authorization: baseAuthorization} = configuration;
for (const key of ['ACTQL_LOCAL_SOURCE_PROFILE', 'ACTQL_LOCAL_EFFECT_PROFILE', 'ACTQL_LOCAL_STATE_DIR']) {
  assert.equal(process.env[key], undefined, `${key} must not leak into acceptance`);
}
const beforeDispatch = caseName === 'before-dispatch' || caseName === 'local-before-dispatch';
const reservedExact = caseName === 'exact-inventory' || caseName === 'local-exact-inventory';
const changedSecondBinding = caseName === 'changed-second-binding' || caseName === 'local-changed-second-binding';
const changedSecondGeneration = caseName === 'changed-second-generation' || caseName === 'local-changed-second-generation';
const adoptedRecovery = beforeDispatch || reservedExact ? 'recover-exact'
  : changedSecondBinding ? 'recover-changed-binding'
  : changedSecondGeneration ? 'recover-changed-generation' : undefined;
const afterFirstAcquisition = caseName === 'first-acquisition-crash' || caseName === 'local-first-acquisition-crash';
const adoptedRestart = (adoptedRecovery !== undefined && (action === 'crash-before' || action === adoptedRecovery)) ||
  (afterFirstAcquisition && ['crash-first', 'recover-started', 'recover-started-drift'].includes(action));
const adoptedSecondSourceFailure = (caseName === 'failure-second' || caseName === 'broad-failure-second') &&
  (action === 'failure-second' || action === 'recover-failure-second');
const adoptedAcceptance = action === 'public-success' || action === 'retained' || adoptedRestart ||
  adoptedSecondSourceFailure;
const sdk: Pick<typeof import('@actql/node'), 'connect'> = await import(adoptedAcceptance ? '@actql/node' : runtime.sdk);
const local: {
  connectEmbeddedLocal: (options: NodeConnectionOptions) => Promise<Client>;
  openInstalledRemoteHttpHost: PublicHostInput['openInstalledRemoteHttpHost'];
} = await import(adoptedAcceptance ? '@actql/local-node/http-host' : runtime.local);
const connect: PublicHostInput['connect'] = !adoptedAcceptance && runtime.embeddedLocal
  ? options => options.mode === 'local' ? local.connectEmbeddedLocal(options) : sdk.connect(options)
  : sdk.connect;
const {openInstalledRemoteHttpHost} = local;
const duckdb = createRequire(runtime.duckdbPackage)('@duckdb/node-api');
const fixture = await loadTwoSourceFixtures(fixtureDirectory);
const tls = {key: await readFile(resolve(root, 'remote.key')),
  cert: await readFile(resolve(root, 'remote.crt'))};
setDefaultCACertificates([...getCACertificates('default'), tls.cert.toString('utf8')]);
const provider = observeTwoSourceProvider(duckdb, installation.databases);
const reportPath = resolve(root, `${caseName}.${action}.json`);
const report = (value: unknown) => writeFile(reportPath, JSON.stringify(value, null, 2) + '\n');
const noIo = () => {
  assert.deepEqual(provider.snapshot().sourceProviderOpens, [], 'recovery must not open either provider');
  assert.equal(provider.snapshot().sourceIo, 0, 'recovery must not execute Native provider SQL');
};
const pause = (milliseconds: number) => new Promise<void>(resolve => setTimeout(resolve, milliseconds));
async function until<T>(check: () => T | Promise<T>, label: string) {
  const deadline = Date.now() + 30_000;
  while (Date.now() < deadline) {
    const value = await check();
    if (value) return value;
    await pause(10);
  }
  throw new Error(`Timed out: ${label}`);
}
function zeroRetained(usage: ResourceUsage | undefined) {
  assert.ok(usage, 'cleanup reports the actual shared acquisition ledger');
  for (const key of ['reservedTransferBytes', 'heldBytes', 'reservedRetentionBytes',
    'reservedExecutionBytes', 'uncertainTransferBytes'] as const) assert.equal(usage[key], '0', key);
  assert.equal(usage.holdings, '0', 'all original live acquisition holdings were returned');
  assert.ok(BigInt(usage.peakRetentionBytes) > 0n, 'the fixture exercised positive acquisition retention');
}
function readReservedTwoSourceOriginal(directory: string) {
  const db = new DatabaseSync(resolve(directory, 'state/client.sqlite3'), {readOnly: true});
  try {
    const body = db.prepare('SELECT CAST(body AS TEXT) AS wire FROM actql_records WHERE namespace = ? AND record_key = ?');
    const runs = db.prepare("SELECT CAST(body AS TEXT) AS wire FROM actql_records WHERE namespace = 'client_runs'").all();
    assert.equal(runs.length, 1);
    const {request, run_definition, local_run_policy_originals, run_observation_originals} = JSON.parse(String(runs[0].wire));
    const definition = JSON.parse(run_definition);
    const ref: RunReference = {namespaceId: definition.scope_id, runDefinitionCid: definition.run_definition_cid,
      authorityScopeCid: JSON.parse(request).authority_scope_cid};
    const source = body.get('client_local_settings', 'file:source-installation.json')?.wire;
    assert(typeof source === 'string');
    const manifest = JSON.parse(String(body.get('client_local_settings', 'manifest')?.wire));
    const bound = manifest.files.find((file: {name: string}) => file.name === 'source-installation.json');
    const sourceCid = 'sha256:' + createHash('sha256').update(source).digest('hex');
    assert.equal(bound.content_cid, sourceCid, 'the original installation binds the exact Source settings');
    const {source_ref, database_file, schema, table, additional_sources} = JSON.parse(source).native.source;
    const files = [{source_ref, database_file, schema, table}, ...additional_sources.map(
      (value: {source_ref: string; database_file: string; schema: string; table: string}) =>
        ({source_ref: value.source_ref, database_file: value.database_file, schema: value.schema, table: value.table}))];
    const attempts = db.prepare("SELECT CAST(body AS TEXT) AS wire FROM actql_records " +
      "WHERE namespace = 'client_submission_preparing_attempt'").all();
    assert.equal(attempts.length, 1, 'the Run keeps its first submission attempt');
    return {ref, request, run_definition, local_run_policy_originals, run_observation_originals,
      preparingAttempt: attempts[0].wire, sourceCid, files};
  } finally {db.close();}
}

function withNewRightGeneration(): typeof fixture {
  const environment = structuredClone(fixture.checkedEnvironment);
  const sourceRef = fixture.environments.right.schema_snapshots[0].source_ref;
  const capability = environment.connector_capabilities.find(item => item.source_ref === sourceRef);
  const original = environment.source_views.find(item => item.contract_cid === capability?.source_contract_cid);
  assert.ok(original);
  const catalog = environment.connector_catalogs.find(item => item.connector_id === original.connector_id);
  assert.ok(catalog);
  const {contract_cid: previous, ...view} = original;
  const connector_version = 'fixture-generation-2';
  const cid = (value: unknown) => 'sha256:' + createHash('sha256').update(canonical(value)).digest('hex');
  const revisedView = {...view, connector_version};
  const source = {...revisedView, contract_cid: cid(revisedView)};
  const {catalog_cid: _, ...catalogBody} = catalog;
  const revisedCatalog = {...catalogBody, connector_version, source_views: [source]};
  environment.connector_catalogs[environment.connector_catalogs.indexOf(catalog)] =
    {...revisedCatalog, catalog_cid: cid(revisedCatalog)};
  environment.source_views[environment.source_views.indexOf(original)] = source;
  for (const member of [...environment.schema_snapshots, ...environment.connector_capabilities]) {
    if ('source_contract_cid' in member && member.source_contract_cid === previous) {
      Object.assign(member, {source_contract_cid: source.contract_cid, source_view_contract_cid: source.contract_cid});
    }
  }
  const {evidence_bundle_cid, ...body} = environment;
  return {...fixture, checkedEnvironment: {...body, evidence_bundle_cid: cid(body)}};
}

async function exerciseAdoptedFirstStart() {
  const mode = caseName.startsWith('local-') ? 'local' : 'https';
  const directory = resolve(root, `${caseName}-state`);
  const crash = action === 'crash-before' || action === 'crash-first';
  const expected = expectedTwoSourceResults(fixture, 'distinct').joined;
  const databases = crash
    ? await adoptTwoSourceFixture({directory, mode, fixture, installation, duckdbPackage: runtime.duckdbPackage,
      resultNames: ['joined']})
    : {left: resolve(directory, basename(installation.databases.left)),
      right: resolve(directory, basename(installation.databases.right))};
  const transport = mode === 'local' ? {mode} as const : {mode: 'remote', tls} as const;
  let replacement: {source_ref: string; source_contract_cid: string; table: string} | undefined;
  if (changedSecondGeneration && !crash) {
    const changedFixture = withNewRightGeneration();
    const control = resolve(root, `${caseName}-generation-control`);
    const controlDatabases = await adoptTwoSourceFixture({directory: control, mode, fixture: changedFixture, installation,
      duckdbPackage: runtime.duckdbPackage, resultNames: ['joined']});
    // Prove the new generation works on its own adopted installation.
    const controlProvider = observeTwoSourceProvider(duckdb, controlDatabases);
    try {
      const controlRef = await withPackedAdoptedHost({...transport, directory: control,
        realization: 'duckdb-acquired'}, async options => {
        const client = await connect(options);
        try {
          const run = await client.startSource(fixture.program, {format: 'json',
            submissionRef: client.newSubmission({nonce: 'generation-preflight'})});
          assert.equal((await run.wait({signal: AbortSignal.timeout(30_000)})).status, 'succeeded');
          assert.deepEqual(await run.result('joined').all(), expected.rows);
          return run.ref;
        } finally {await client.close();}
      });
      const sources = readCommittedRunSourceEvidence(control, controlRef.runDefinitionCid);
      assert.equal(sources.length, 2);
      assert.deepEqual(controlProvider.snapshot().sourceProviderOpens.slice().sort(), Object.values(controlDatabases).sort());
      const installed = JSON.parse(await readFile(resolve(control, 'source/source-installation.json'), 'utf8'));
      replacement = installed.native.source.additional_sources[0];
    } finally {controlProvider.restore();}
  }
  const acquired = observeTwoSourceProvider(duckdb, databases);
  const originalBindings = (captured: ReturnType<typeof readReservedTwoSourceOriginal>) => {
    assert.deepEqual(captured.files, [
      {source_ref: fixture.environments.left.schema_snapshots[0].source_ref,
        database_file: basename(databases.left), schema: 'main', table: 'records'},
      {source_ref: fixture.environments.right.schema_snapshots[0].source_ref,
        database_file: basename(databases.right), schema: 'main', table: 'records'},
    ]);
  };
  const {prepare, exec} = DatabaseSync.prototype;
  let submissionRef: SubmissionRef;
  let starts = 0;
  const stop = (physicalClaim: boolean) => {
    const journal = readTwoSourceJournal(directory);
    assert.equal(journal.length, 1);
    assert.equal(journal[0].dispatch_reserved, Number(!beforeDispatch));
    assert.equal(journal[0].physical_start_reserved, Number(physicalClaim));
    assert.equal(journal[0].physical_close_confirmed, 0);
    assert.equal(starts, Number(physicalClaim));
    const observed = acquired.snapshot();
    assert.deepEqual(observed.sourceProviderOpens, physicalClaim ? [databases.left] : []);
    assert.equal(observed.sourceReadSessions, Number(physicalClaim));
    if (physicalClaim) {
      assert.deepEqual(observed.sourceReadCommands.map(command => command.database), [databases.left]);
    }
    const original = readReservedTwoSourceOriginal(directory);
    originalBindings(original);
    writeFileSync(reportPath, JSON.stringify({pid: process.pid, submissionRef, journal,
      ref: original.ref, original, starts, provider: observed}) + '\n', {flag: 'wx'});
    process.kill(process.pid, 'SIGKILL');
  };
  if (action === 'crash-first') {
    const create = duckdb.DuckDBInstance.create;
    duckdb.DuckDBInstance.create = function(database?: string, ...args: unknown[]) {
      if (database === databases.right) stop(true);
      return Reflect.apply(create, this, [database, ...args]);
    };
  } else if (crash) {
    const originalWrite = new WeakSet<DatabaseSync>();
    const journalPath = resolve(directory, 'state/client.sqlite3');
    DatabaseSync.prototype.prepare = function(sql) {
      const statement = prepare.call(this, sql);
      if (this.location() === journalPath && /^\s*(UPDATE|INSERT)\b/iu.test(sql)) {
        const run = statement.run;
        const database = this;
        statement.run = function(...values) {
          const result: ReturnType<typeof run> = Reflect.apply(run, this, values);
          if (values[0] === 'client_runs' && Number(result.changes) > 0) {
            const wire = values.findLast(value => value instanceof Uint8Array);
            if (wire !== undefined) {
              const record = JSON.parse(Buffer.from(wire).toString('utf8'));
              if (record.dispatch_reserved === !beforeDispatch && !record.physical_start_claimed) originalWrite.add(database);
            }
          }
          return result;
        };
      }
      return statement;
    };
    DatabaseSync.prototype.exec = function(sql) {
      const result = exec.call(this, sql);
      if (sql === 'ROLLBACK') originalWrite.delete(this);
      // The acceptance or reservation is durable before physical admission.
      if (sql === 'COMMIT' && originalWrite.delete(this)) stop(false);
      return result;
    };
  }
  const withHost = <Value,>(use: (options: NodeConnectionOptions) => Promise<Value>) =>
    withPackedAdoptedHost({...transport, directory, realization: 'duckdb-acquired', observe: name => {
      if (name === 'physical_start_reserved') starts++;
    }}, use);
  try {
    let refusalCode: string | undefined;
    if (!crash && (changedSecondBinding || changedSecondGeneration || action === 'recover-started-drift')) {
      const settings = resolve(directory, 'source/source-installation.json');
      const originalSettings = await readFile(settings);
      const changed = JSON.parse(originalSettings.toString('utf8'));
      const right = changed.native.source.additional_sources[0];
      assert.equal(right.source_ref, fixture.environments.right.schema_snapshots[0].source_ref);
      assert.equal(right.table, 'records');
      if (replacement === undefined) {
        right.table = 'a_different_table';
      } else {
        assert.equal(replacement.source_ref, right.source_ref);
        assert.equal(replacement.table, right.table);
        assert.notEqual(replacement.source_contract_cid, right.source_contract_cid);
        right.source_contract_cid = replacement.source_contract_cid;
      }
      const before = acquired.snapshot();
      const journal = readTwoSourceJournal(directory);
      const original = readReservedTwoSourceOriginal(directory);
      // The adopted file is fenced at open, before the Run can resume.
      await writeFile(settings, canonical(changed));
      try {
        await assert.rejects(withHost(async options => {
          const client = await connect(options);
          await client.close();
        }), {code: 'LocalHostOpeningUnavailable'});
        refusalCode = 'LocalHostOpeningUnavailable';
        assert.equal(starts, 0);
        assert.deepEqual(acquired.snapshot(), before, 'changed Source opens neither provider');
        assert.deepEqual(readTwoSourceJournal(directory), journal);
        assert.deepEqual(readReservedTwoSourceOriginal(directory), original);
      } finally {await writeFile(settings, originalSettings);}
    }
    await withHost(async options => {
      const client = await connect(options);
      try {
        const custody = resolve(directory, 'submission-ref.json');
        if (crash) {
          submissionRef = client.newSubmission({nonce: caseName});
          await writeFile(custody, JSON.stringify(submissionRef) + '\n', {flag: 'wx', mode: 0o600});
          await client.startSource(fixture.program, {format: 'json', submissionRef});
          assert.fail('expected process loss after the original first-start boundary');
        }
        const previous: CrashReport & {pid: number; original: ReturnType<typeof readReservedTwoSourceOriginal>} =
          JSON.parse(await readFile(resolve(root, `${caseName}.${afterFirstAcquisition ? 'crash-first' : 'crash-before'}.json`), 'utf8'));
        assert.notEqual(process.pid, previous.pid);
        submissionRef = JSON.parse(await readFile(custody, 'utf8'));
        assert.deepEqual(submissionRef, previous.submissionRef);
        assert.deepEqual(readTwoSourceJournal(directory), previous.journal);
        assert.deepEqual(readReservedTwoSourceOriginal(directory), previous.original);
        const lookup = await client.lookupSubmission(submissionRef);
        assert.equal(lookup.kind, 'ready');
        assert.deepEqual(lookup.admission.ref, previous.ref);
        const attached = await client.attach(previous.ref);
        assert.equal((await attached.status()).status, beforeDispatch ? 'preparing' : 'running');
        assert.equal(starts, 0);
        assert.equal(acquired.snapshot().sourceIo, 0);
        const resumed = await client.startSource(fixture.program, {format: 'json', submissionRef});
        assert.deepEqual(resumed.ref, previous.ref);
        if (afterFirstAcquisition) {
          const status = await resumed.reconcile();
          assert.equal(status.status, 'running');
          assert.equal(status.control?.physical_stop, 'unknown');
          await assert.rejects(attached.result('joined').all(), {code: 'ResultAccessDenied'});
          assert.equal(starts, 0);
          const provider = acquired.snapshot();
          assert.equal(provider.sourceIo, 0);
          assert.deepEqual(provider.sourceProviderOpens, []);
          const journal = readTwoSourceJournal(directory);
          assert.deepEqual(journal, previous.journal, 'an unknown physical start remains claimed');
          assert.deepEqual(readReservedTwoSourceOriginal(directory), previous.original);
          await report({pid: process.pid, ref: resumed.ref, status, starts, provider, journal});
          return;
        }
        assert.equal((await resumed.wait({signal: AbortSignal.timeout(30_000)})).status, 'succeeded');
        assert.deepEqual(await resumed.result('joined').all(), expected.rows);
        assert.deepEqual((await resumed.result('joined').describe()).columns, expected.columns);
        assert.equal(starts, 1);
        const byDatabase = Object.values(databases).sort();
        const settled = acquired.snapshot();
        assert.deepEqual(settled.sourceProviderOpens.slice().sort(), byDatabase);
        assert.equal(settled.sourceReadSessions, 2);
        assert.deepEqual(settled.sourceReadCommands.map(command => command.database).sort(), byDatabase);
        const sources = readCommittedRunSourceEvidence(directory, resumed.ref.runDefinitionCid);
        assert.deepEqual(sources.map(item => item.source_ref).sort(),
          previous.original.files.map(file => file.source_ref).sort());
        assert.equal(new Set(sources.map(item => item.source_evidence_cid)).size, 2);
        const repeat = await client.startSource(fixture.program, {format: 'json', submissionRef});
        assert.deepEqual(repeat.ref, resumed.ref);
        assert.equal(starts, 1);
        assert.deepEqual(acquired.snapshot(), settled);
        assert.deepEqual(readReservedTwoSourceOriginal(directory), previous.original);
        const journal = readTwoSourceJournal(directory);
        assert.equal(journal.length, 1);
        assert.equal(journal[0].physical_start_reserved, 1);
        await report({pid: process.pid, ref: resumed.ref, journal, starts, provider: settled,
          ...(refusalCode === undefined ? {} : {refusalCode})});
      } finally {await client.close();}
    });
  } finally {
    acquired.restore();
    DatabaseSync.prototype.prepare = prepare;
    DatabaseSync.prototype.exec = exec;
  }
}

async function exerciseAdoptedSecondSourceFailure() {
  const initial = action === 'failure-second';
  const broad = caseName === 'broad-failure-second';
  const directory = resolve(root, `${caseName}-state`);
  const databases = initial
    ? await adoptTwoSourceFixture({directory, mode: 'https', fixture, installation, duckdbPackage: runtime.duckdbPackage,
      resultNames: ['joined'], broad})
    : {left: resolve(directory, basename(installation.databases.left)),
      right: resolve(directory, basename(installation.databases.right))};
  if (initial) {
    const database = await duckdb.DuckDBInstance.create(databases.right, {storage_compatibility_version: 'v1.0.0'});
    try {
      const connection = await database.connect();
      try {await connection.run('ALTER TABLE records RENAME TO missing_records');}
      finally {connection.closeSync();}
    } finally {database.closeSync();}
  } else {
    // Restoring the provider cannot restart an already failed Run.
    await copyFile(installation.databases.right, databases.right);
  }

  const captured = observeTwoSourceProvider(duckdb, databases);
  const starts: RunReference[] = [], cleanups: {ref: RunReference; resourceUsage?: Readonly<Record<string, string>>}[] = [];
  try {
    await withPackedAdoptedHost({mode: 'remote', tls, directory, realization: 'duckdb-acquired',
      observe(name, detail) {
        if (name === 'physical_start_reserved') starts.push(detail.ref);
        if (name === 'dispatch_cleanup_completed') cleanups.push(detail);
      }}, async options => {
      const client = await connect(options);
      try {
        const custody = resolve(directory, 'submission-ref.json');
        const submissionRef: SubmissionRef = initial ? client.newSubmission({nonce: caseName})
          : JSON.parse(await readFile(custody, 'utf8'));
        if (initial) await writeFile(custody, JSON.stringify(submissionRef), {flag: 'wx', mode: 0o600});
        const run = await client.startSource(fixture.program, {format: 'json', submissionRef});
        const status = await run.wait({signal: AbortSignal.timeout(30_000)});
        assert.equal(status.status, 'failed');
        assert.equal(status.control?.physical_stop, 'confirmed');
        assert.equal(status.result_available, false);
        await assert.rejects(run.result('joined').all(), {code: 'ResultAccessDenied'});
        const found = await client.lookupSubmission(submissionRef);
        assert.equal(found.kind, 'ready');
        assert.deepEqual(found.admission.ref, run.ref);
        const observed = captured.snapshot();
        const journal = readTwoSourceJournal(directory);
        const original = readReservedTwoSourceOriginal(directory);
        if (initial) {
          assert.deepEqual(observed.sourceProviderOpens, [databases.left, databases.right]);
          assert.equal(observed.sourceReadSessions, 1);
          assert.deepEqual(observed.sourceReadCommands.map(command => command.database), [databases.left]);
          assert.equal(/\bWHERE\b/u.test(observed.sourceReadCommands[0].sql ?? ''), !broad);
          assert.deepEqual(starts, [run.ref]);
          assert.equal(cleanups.length, 1);
          assert.deepEqual(cleanups[0].ref, run.ref);
          assert.ok(cleanups[0].resourceUsage);
        } else {
          const previous: {pid: number; ref: RunReference; journal: Journal; original: typeof original} =
            JSON.parse(await readFile(resolve(root, `${caseName}.failure-second.json`), 'utf8'));
          assert.notEqual(process.pid, previous.pid);
          assert.deepEqual(run.ref, previous.ref);
          assert.deepEqual(journal, previous.journal);
          assert.deepEqual(original, previous.original);
          assert.equal(observed.sourceIo, 0);
          assert.deepEqual(observed.sourceProviderOpens, []);
          assert.deepEqual(starts, []);
          assert.deepEqual(cleanups, []);
        }
        await report({pid: process.pid, ref: run.ref, status, provider: observed, journal, original});
      } finally {await client.close();}
    });
  } finally {captured.restore();}
}

if (adoptedRestart) {
  provider.restore();
  await exerciseAdoptedFirstStart();
} else if (adoptedSecondSourceFailure) {
  provider.restore();
  await exerciseAdoptedSecondSourceFailure();
} else if (action.startsWith('combined-')) {
  const directory = resolve(root, `${caseName}-state`);
  const journalPath = resolve(directory, 'state/client.sqlite3');
  const mode = caseName.startsWith('local-') ? 'local' : 'https';
  const profilePath = resolve(root, `${caseName}.profile.json`);
  const sameProfile = caseName.includes('same-profile');
  const distinctProfiles = caseName.includes('two-profiles');
  const delegated = caseName === 'https-delegated-source';
  const single = !sameProfile && !distinctProfiles;
  const program = JSON.parse(single ? fixture.leftOnly : fixture.program);
  if (sameProfile) {
    program.stages[1].inputs.remote.connector = program.stages[0].inputs.remote.connector;
    program.stages[1].steps[0].filter = 'id >= 1';
  }
  const document = JSON.stringify(program);
  const crashFirst = caseName.endsWith('started');
  let submissionRef: SubmissionRef;
  let decisions = 0;
  function journalRows() {
    const db = new DatabaseSync(journalPath, {readOnly: true});
    try {
      return db.prepare('SELECT namespace, record_key, revision, body FROM actql_records WHERE namespace IN (?, ?) ORDER BY namespace')
        .all('client_runs', 'client_source_acquisition_originals') as {namespace: string; record_key: string; revision: number; body: Uint8Array}[];
    } finally {db.close();}
  }
  if (action === 'combined-crash') {
    const profile = JSON.parse(await readFile(installation.profiles.left, 'utf8'));
    const account = JSON.parse(profile.accountConfigurationWire);
    // Keep authorization independent of the tuple CID comparison.
    const database = installation.databases.left;
    account.entries[0].resource = {any_of: [database, database + '-alternate-resource']};
    if (delegated) account.entries[0].outcome = 'delegate';
    profile.accountConfigurationWire = canonical(account);
    await writeFile(profilePath, canonical(profile));
  } else if (action === 'combined-refuse-tuple') {
    const [run, original] = journalRows();
    assert.equal(run.namespace, 'client_runs');
    assert.equal(original.namespace, 'client_source_acquisition_originals');
    const saved = JSON.parse(Buffer.from(original.body).toString('utf8'));
    const binding = saved.acquisitions[0].physical_binding_cid;
    const tupleCid = (resource: string) => 'sha256:' + createHash('sha256')
      .update(canonical({connection: 'local-database', resource, operation: 'read'})).digest('hex');
    assert.equal(saved.acquisitions[0].read_tuple_cid, tupleCid(installation.databases.left));
    // Simulate the same immutable original acquired with the other Account-
    // allowed resource. Neither the target CID nor the selected provider changes.
    saved.acquisitions[0].read_tuple_cid = tupleCid(installation.databases.left + '-alternate-resource');
    assert.equal(saved.acquisitions[0].physical_binding_cid, binding);
    const db = new DatabaseSync(journalPath);
    try {
      assert.equal(db.prepare('UPDATE actql_records SET body = ? WHERE namespace = ? AND record_key = ? AND revision = 0')
        .run(Buffer.from(JSON.stringify(saved)), original.namespace, original.record_key).changes, 1);
    } finally {db.close();}
  }
  const authorization: PublicHostInput['authorization'] = {...baseAuthorization,
    ...(delegated ? {answeringAuthorities: ['host-policy'],
      decide(view: {subject: Readonly<Record<string, string>>}) {
      decisions++;
      return {decision: 'permit', subject: view.subject, authority: 'host-policy'};
    }} : {}),
    async faultInjection(name: string, detail: ObservationDetail) {
    if (action !== 'combined-crash' || (crashFirst
      ? name !== 'acquisition_completed' || detail.task !== 0 : name !== 'dispatch_reserved')) return;
    const [run, original] = journalRows();
    assert.equal(run.namespace, 'client_runs');
    const state = JSON.parse(Buffer.from(run.body).toString('utf8'));
    assert.equal(state.dispatch_reserved, true);
    assert.equal(state.physical_start_claimed, crashFirst);
    assert.equal(original.namespace, 'client_source_acquisition_originals');
    assert.equal(original.revision, 0);
    const source = JSON.parse(Buffer.from(original.body).toString('utf8'));
    assert.equal(source.acquisitions.length, single ? 1 : 2);
    if (crashFirst) assert.equal(provider.snapshot().sourceReadSessions, 1);
    else noIo();
    if (delegated) assert.equal(decisions, 1);
    writeFileSync(reportPath, JSON.stringify({ref: detail.ref, submissionRef,
      requestId: JSON.parse(state.request).caller_request_id, provider: provider.snapshot()}));
    process.kill(process.pid, 'SIGKILL');
    await new Promise(() => {});
  }};
  const running = await openTwoSourcePublicHost({connect, openInstalledRemoteHttpHost, mode, directory,
    ...(distinctProfiles ? {sourceProfilePaths: [profilePath, installation.profiles.right] as [string, string]} : {sourceProfilePath: profilePath}),
    tls, authorization, hostCapacityPolicy: installation.hostCapacityPolicy});
  const client = await running.connect();
  try {
    if (action === 'combined-crash') {
      submissionRef = client.newSubmission({nonce: caseName});
      const run = await client.startSource(document, {format: 'json', submissionRef});
      await run.wait({signal: AbortSignal.timeout(30_000)});
      throw new Error('Source crash checkpoint did not run');
    }
    const crash = JSON.parse(await readFile(resolve(root, `${caseName}.combined-crash.json`), 'utf8'));
    const lookup = await client.lookupSubmission(crash.submissionRef);
    assert.equal(lookup.kind, 'ready');
    assert.deepEqual(lookup.admission.ref, crash.ref);
    const inspect = running.host?.inspectAcquisition as InspectAcquisition | undefined;
    const inspectOriginal = () => inspect?.({requestId: crash.requestId, principalId: userInfo().username,
      connection: {mode: 'remote', owner: 'remote'}});
    if (inspect !== undefined) assert.equal((await inspectOriginal())?.state, crashFirst ? 'started_unknown' : 'not_started');
    if (action === 'combined-refuse-tuple') {
      await assert.rejects(client.startSource(document, {format: 'json', submissionRef: crash.submissionRef}), error => {
        assert.equal((error as SubmissionFailure).code, 'SubmissionUnknown');
        assert.equal((error as SubmissionFailure).cause?.code, 'ClientRunStartDenied');
        return true;
      });
      noIo();
    } else if (action === 'combined-cancel') {
      const attached = await client.attach(crash.ref);
      await attached.cancel();
      const state = await attached.status();
      assert.equal(state.status, 'cancelled');
      assert.equal(state.control?.physical_stop, 'confirmed');
      noIo();
    } else {
      const run = await client.startSource(document, {format: 'json', submissionRef: crash.submissionRef});
      assert.deepEqual(run.ref, crash.ref);
      if (crashFirst) {
        noIo();
        if (inspect !== undefined) assert.equal((await inspectOriginal())?.state, 'started_unknown');
        const state = await run.reconcile();
        assert.equal(state.status, 'needs_reconciliation');
        assert.equal(state.control?.physical_stop, 'unknown');
        noIo();
      } else if (delegated) {
        const state = await run.wait({signal: AbortSignal.timeout(30_000)});
        assert.equal(state.status, 'failed');
        assert.equal(state.control?.physical_stop, 'confirmed');
        assert.equal(decisions, 0, 'replay must use the original admission without asking again');
        noIo();
      } else {
        assert.equal((await run.wait({signal: AbortSignal.timeout(30_000)})).status, 'succeeded');
        const result = await run.result(single ? 'single_source' : 'joined').all();
        if (sameProfile) assert.equal(result.length, 6);
        else assert.deepEqual(result, single ? expectedTwoSourceResults(fixture, 'unused-right').single_source.rows : fixture.expected.rows);
        assert.equal(provider.snapshot().sourceReadSessions, single ? 1 : 2);
        if (inspect !== undefined) assert.equal((await inspectOriginal())?.state, 'completed_retained');
      }
    }
    assert.equal(journalRows().filter(row => row.namespace === 'client_runs').length, 1);
    await report({ref: crash.ref, provider: provider.snapshot()});
  } finally {client.close(); await running.close();}
} else if (action === 'public-success') {
  provider.restore();
  const accepted = await exerciseTwoSourcePublicQuery({connect, root, fixture, installation,
    duckdb, duckdbPackage: runtime.duckdbPackage, tls});
  const {retained} = accepted;
  await writeFile(resolve(root, 'retained-two-source.json'), JSON.stringify(retained, null, 2) + '\n');
  await report({cases: retained.length, provider: accepted.provider});
} else if (action === 'retained') {
  provider.restore();
  const retained = JSON.parse(await readFile(resolve(root, 'retained-two-source.json'), 'utf8'));
  const reopened = await verifyTwoSourceRetained({connect, fixture, retained, duckdb, tls});
  await report({cases: retained.length, ...reopened});
} else if (action === 'retained-output-success' || action === 'retained-output-replay') {
  const records: RunOriginal[] = [];
  for (const mode of ['local', 'https'] as const) {
    const directory = resolve(root, `retained-output-${mode}-state`);
    const requestId = `two-source-retained-output-${mode}`;
    const representations: {representation: string}[] = [];
    const authorization = {...baseAuthorization, observe(name: string, detail: {outputRepresentations: typeof representations}) {
      if (name === 'computed') representations.push(...detail.outputRepresentations);
    }};
    const running = await openTwoSourcePublicHost({connect, openInstalledRemoteHttpHost,
      mode, directory, sourceProfilePaths: [installation.profiles.left, installation.profiles.right],
      tls, authorization, hostCapacityPolicy: installation.hostCapacityPolicy, retainedRelationOutput: true});
    let client: Client | undefined;
    try {
      client = await running.connect();
      const previous: RunOriginal | undefined = action === 'retained-output-replay'
        ? (JSON.parse(await readFile(resolve(root, 'retained-output-success.retained-output-success.json'), 'utf8')) as
          {records: RunOriginal[]}).records.find(item => item.mode === mode)
        : undefined;
      const submissionRef: SubmissionRef = previous === undefined
        ? client.newSubmission({nonce: requestId}) : previous.submissionRef;
      const custodyPath = resolve(directory, 'submission-ref.json');
      if (previous === undefined) {
        await writeFile(custodyPath, JSON.stringify(submissionRef) + '\n', {flag: 'wx', mode: 0o600});
      } else {
        assert.deepEqual(JSON.parse(await readFile(custodyPath, 'utf8')), submissionRef);
      }
      const execution: Execution = previous === undefined
        ? await client.startSource(fixture.program, {format: 'json', submissionRef})
        : await client.attach(previous.ref);
      assert.equal((await execution.wait({signal: AbortSignal.timeout(30_000)})).status, 'succeeded');
      const expected: ReturnType<typeof expectedTwoSourceResults>[string] = expectedTwoSourceResults(fixture, 'distinct').joined;
      assert.deepEqual(await execution.result('joined').all(), expected.rows);
      assert.deepEqual((await execution.result('joined').describe()).columns, expected.columns);
      if (previous === undefined) {
        assert.ok(representations.some(value => value.representation === 'retained-file'));
      } else {
        noIo();
      }
      const before = provider.snapshot();
      const attached = await client.attach(execution.ref);
      assert.deepEqual(await attached.result('joined').all(), expected.rows);
      const lookup = await client.lookupSubmission(submissionRef);
      assert.equal(lookup.kind, 'ready');
      assert.deepEqual(lookup.submissionRef, submissionRef);
      assert.deepEqual(lookup.admission.ref, execution.ref);
      const resent = await client.startSource(fixture.program, {format: 'json', submissionRef});
      assert.deepEqual(resent.ref, execution.ref);
      assert.deepEqual(provider.snapshot(), before, 'Result reuse never reacquires either source');
      records.push({mode, ref: execution.ref, submissionRef});
    } finally { client?.close(); await running.close(); }
  }
  await report({records, provider: provider.snapshot()});
} else {
  const directory = resolve(root, `${caseName}-state`), requestId = `two-source-${caseName}`;
  const mode = caseName.startsWith('local-') ? 'local' : 'https';
  let sourceProfilePaths: [string, string, ...string[]] = [installation.profiles.left, installation.profiles.right];
  const events: Observation[] = [], faults: Observation[] = [];
  let releaseSecond!: () => void, reachedSecond!: () => void, reachedCleanup!: () => void;
  const secondReached = new Promise<void>(resolve => { reachedSecond = resolve; });
  const cleanupReached = new Promise<void>(resolve => { reachedCleanup = resolve; });
  const secondBarrier = new Promise<void>(resolve => { releaseSecond = resolve; });
  let rejectCleanup = action === 'cleanup-retry';
  if (action === 'cleanup-retry') {
    sourceProfilePaths = [installation.profiles.left, installation.profiles.right_missing];
  }
  if (caseName.startsWith('broad-')) {
    sourceProfilePaths = [installation.profiles.left_broad, installation.profiles[
      action === 'cleanup-retry' ? 'right_missing_broad' : 'right_broad']];
  }
  const authorization = {...baseAuthorization,
    observe: (name: string, detail: ObservationDetail) => events.push({name, ...detail}),
    async faultInjection(name: string, detail: ObservationDetail) {
      faults.push({name, ...detail});
      if (action === 'cancel-second-boundary' && name === 'acquisition_started' && detail.task === 1) {
        reachedSecond(); await secondBarrier;
      }
      if (action === 'cleanup-retry' && name === 'acquisition_cleanup_started' && detail.task === 0) {
        assert.ok(BigInt(detail.resourceUsage!.heldBytes) > 0n, 'failed cleanup retains real positive acquisition holding');
        reachedCleanup();
        if (rejectCleanup) throw new Error('FixtureFirstAcquisitionCloseFailed');
      }
    }};
  const running = await openTwoSourcePublicHost({connect, openInstalledRemoteHttpHost,
    mode, directory, sourceProfilePaths, tls, authorization,
    hostCapacityPolicy: installation.hostCapacityPolicy});
  const client = await running.connect();
  try {
    const custodyPath = resolve(directory, 'submission-ref.json');
    const submissionRef = client.newSubmission({nonce: requestId});
    await writeFile(custodyPath, JSON.stringify(submissionRef) + '\n', {flag: 'wx', mode: 0o600});
    const lookupOriginal = async () => {
      const found = await client.lookupSubmission(submissionRef);
      assert.equal(found.kind, 'ready');
      assert.deepEqual(found.submissionRef, submissionRef);
      return found.admission;
    };
    const execution = await client.startSource(fixture.program, {format: 'json', submissionRef});
    if (action === 'cancel-second-boundary') {
      await secondReached;
      assert.equal(provider.snapshot().sourceReadSessions, 1);
      await execution.cancel(); releaseSecond();
    }
    if (action === 'cleanup-retry') {
      await cleanupReached;
      const beforeRetry = provider.snapshot();
      let firstClose!: CleanupFailure;
      await assert.rejects(running.host!.close(), error => {
        firstClose = error as CleanupFailure;
        assert.equal((error as CleanupFailure).code, 'ClientDispatchCleanupPending');
        assert.equal((error as CleanupFailure).cleanupPending, true);
        assert.equal((error as CleanupFailure).failures.length, 1);
        assert.ok((error as CleanupFailure).failures[0].primary, 'real second-provider failure is preserved');
        assert.ok((error as CleanupFailure).failures[0].cleanup, 'first acquisition cleanup failure is independently preserved');
        assert.notEqual((error as CleanupFailure).failures[0].primary, (error as CleanupFailure).failures[0].cleanup);
        assert.match((error as CleanupFailure).failures[0].primary.message, /missing_records/u);
        assert.equal((error as CleanupFailure).failures[0].cleanup.message, 'ClientSourceCleanupPending');
        return true;
      });
      const attemptsBeforeRetry = faults.filter(event => event.name === 'acquisition_cleanup_started');
      assert.ok(attemptsBeforeRetry.length >= 2);
      for (const event of attemptsBeforeRetry) assert.ok(BigInt(event.resourceUsage!.heldBytes) > 0n);
      rejectCleanup = false;
      await running.host!.close();
      assert.deepEqual(provider.snapshot(), beforeRetry, 'cleanup retry never reacquires either source');
      const completed = events.filter(event => event.name === 'acquisition_cleanup_completed' && event.task === 0);
      assert.equal(completed.length, 1, 'one close receipt releases the original holding exactly once');
      assert.equal(completed[0].resourceUsage!.heldBytes, '0');
      assert.equal(BigInt(completed[0].resourceUsage!.holdings),
        BigInt(attemptsBeforeRetry[0].resourceUsage!.holdings) - 1n,
        'the one original acquisition holding is returned before parent retirement');
      for (const event of attemptsBeforeRetry) assert.equal(event.resourceUsage!.holdings,
        attemptsBeforeRetry[0].resourceUsage!.holdings, 'retry does not issue another acquisition holding');
      assert.equal(completed[0].resourceUsage!.attempts,
        attemptsBeforeRetry[0].resourceUsage!.attempts, 'retry does not admit another acquisition');
      const final = events.filter(event => event.name === 'dispatch_cleanup_completed');
      assert.ok(final.length > 0); zeroRetained(final.at(-1)!.resourceUsage);
      const row = readTwoSourceJournal(directory)[0];
      assert.equal(row.physical_close_confirmed, 1); assert.equal(row.observed_terminal_outcome, 'failed');
      assert.equal(events.find(event => event.name === 'acquisition_completed')!.acquisition!.selection.selectedCandidate,
        caseName.startsWith('broad-') ? 'broadQuery' : 'nativeQuery');
      await report({journal: [row], provider: provider.snapshot(), events, faults,
        failures: firstClose.failures.map(item => ({primary: item.primary.code ?? item.primary.message,
          cleanup: item.cleanup.code ?? item.cleanup.message}))});
    } else {
      const expected = action === 'cancel-second-boundary' ? 'cancelled' : 'failed';
      assert.equal((await execution.wait({signal: AbortSignal.timeout(30_000)})).status, expected);
      await until(() => events.find(event => event.name === 'dispatch_cleanup_completed'), 'dispatch cleanup receipt');
      assert.deepEqual(faults.filter(event => event.name === 'acquisition_started').map(event => event.task), [0, 1]);
      assert.deepEqual(faults.filter(event => event.name === 'acquisition_completed').map(event => event.task), [0]);
      assert.equal(provider.snapshot().sourceReadSessions, 1);
      assert.ok(BigInt(events.find(event => event.name === 'acquisition_completed')!.resourceUsage!.holdings) > 0n,
        'the original acquisition retained a positive holding before cleanup');
      zeroRetained(events.filter(event => event.name === 'dispatch_cleanup_completed').at(-1)!.resourceUsage);
      assert.equal(events.find(event => event.name === 'acquisition_completed')!.acquisition!.selection.selectedCandidate,
        caseName.startsWith('broad-') ? 'broadQuery' : 'nativeQuery');
      const beforeRead = provider.snapshot();
      await assert.rejects(execution.result('joined').all(), {code: 'ResultAccessDenied'});
      assert.equal((await (await client.attach(execution.ref)).status()).status, expected);
      assert.deepEqual((await lookupOriginal()).ref, execution.ref);
      assert.deepEqual((await client.startSource(fixture.program, {format: 'json', submissionRef})).ref, execution.ref);
      assert.deepEqual(provider.snapshot(), beforeRead);
      if (action === 'cancel-second-boundary') {
        assert.ok(provider.snapshot().sourceProviderOpens.every(database => database === installation.databases.left),
          'cancellation at the awaited second-acquisition boundary prevents its provider open');
      } else {
        assert.ok(provider.snapshot().sourceProviderOpens.includes(installation.databases.right),
          'the authorized second provider opens and fails on the missing table');
      }
      await report({journal: readTwoSourceJournal(directory), provider: provider.snapshot(), events, faults});
    }
  } finally { releaseSecond(); client.close(); await running.close(); }
}
provider.restore();
console.log(`Two-source process passed: ${caseName}/${action}`);
