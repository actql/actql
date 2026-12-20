// An owned fresh process. The source driver and the pack-once driver supply
// entry-point URLs; this file and its public acceptance helper stay unchanged.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {writeFileSync} from 'node:fs';
import {access, copyFile, readFile, writeFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {userInfo} from 'node:os';
import {basename, resolve} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {setTimeout as delay} from 'node:timers/promises';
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
type ObservationDetail = {task?: number; ref?: RunReference};
type InspectAcquisition = (input: {requestId: string; principalId: string;
  connection: {mode: 'remote'; owner: 'remote'}}) => Promise<{state: string; ref?: RunReference}>;
type CrashReport = {submissionRef: SubmissionRef; ref: RunReference; journal: Journal};
type ProviderFailure = Error & {code?: string};
type SubmissionFailure = ProviderFailure & {submissionRef?: SubmissionRef; cause?: {code: string}};
const [configurationPath, action, caseName = action, replayLane] = process.argv.slice(2);
const configuration: Configuration = JSON.parse(await readFile(configurationPath, 'utf8'));
const {root, fixtureDirectory, runtime, installation, authorization: baseAuthorization} = configuration;
for (const key of ['ACTQL_LOCAL_SOURCE_PROFILE', 'ACTQL_LOCAL_EFFECT_PROFILE', 'ACTQL_LOCAL_STATE_DIR']) {
  assert.equal(process.env[key], undefined, `${key} must not leak into acceptance`);
}
const namedSourceReplay = caseName === 'named-source-before-dispatch' || caseName === 'local-named-source-before-dispatch';
const beforeDispatch = namedSourceReplay || caseName === 'before-dispatch' || caseName === 'local-before-dispatch';
const namedValuesReplay = caseName === 'named-values-before-dispatch' || caseName === 'local-named-values-before-dispatch';
const valuesReplay = namedValuesReplay || caseName === 'values-before-dispatch' || caseName === 'local-values-before-dispatch';
const concurrentReplay = caseName === 'concurrent-replay';
const repeatedSource = caseName === 'https-same-profile';
const changedSourceTuple = caseName === 'local-changed-tuple' || caseName === 'https-changed-tuple';
const reservedExact = caseName === 'exact-inventory' || caseName === 'local-exact-inventory' || concurrentReplay || repeatedSource;
const changedSecondBinding = caseName === 'changed-second-binding' || caseName === 'local-changed-second-binding';
const changedSecondGeneration = caseName === 'changed-second-generation' || caseName === 'local-changed-second-generation';
const adoptedRecovery = concurrentReplay ? 'recover-concurrent'
  : beforeDispatch || reservedExact ? 'recover-exact'
  : changedSecondBinding ? 'recover-changed-binding'
  : changedSourceTuple ? 'recover-changed-tuple'
  : changedSecondGeneration ? 'recover-changed-generation' : undefined;
const afterFirstAcquisition = caseName === 'first-acquisition-crash' || caseName === 'local-first-acquisition-crash';
const adoptedRestart = (adoptedRecovery !== undefined && (action === 'crash-before' || action === adoptedRecovery)) ||
  (concurrentReplay && action === 'verify-concurrent') ||
  (namedSourceReplay && action === 'verify-source') ||
  (afterFirstAcquisition && ['crash-first', 'recover-started', 'recover-started-drift'].includes(action));
const failedRightSource = caseName === 'failure-second' || caseName === 'broad-failure-second';
const stoppedBeforeRightSource = caseName === 'cancel-second-boundary' || caseName === 'broad-cancel-second-boundary';
const pendingRightCleanup = caseName === 'cleanup-retry' || caseName === 'broad-cleanup-retry';
const adoptedSecondSourceInterruption =
  (pendingRightCleanup && ['cleanup-retry', 'recover-cleanup-retry'].includes(action)) ||
  (failedRightSource && ['failure-second', 'recover-failure-second'].includes(action)) ||
  (stoppedBeforeRightSource && ['cancel-second-boundary', 'recover-cancelled-second'].includes(action));
const adoptedAcceptance = action === 'public-success' || action === 'retained' || adoptedRestart || valuesReplay ||
  adoptedSecondSourceInterruption;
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
const reportPath = resolve(root, `${caseName}.${action}${replayLane === undefined ? '' : `.${replayLane}`}.json`);
const report = (value: unknown) => writeFile(reportPath, JSON.stringify(value, null, 2) + '\n');
const noIo = () => {
  assert.deepEqual(provider.snapshot().sourceProviderOpens, [], 'recovery must not open either provider');
  assert.equal(provider.snapshot().sourceIo, 0, 'recovery must not execute Native provider SQL');
};

function observeCommittedUnstartedRun(directory: string, reserved: boolean, observe: () => void) {
  const {prepare, exec} = DatabaseSync.prototype;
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
            if (record.dispatch_reserved === reserved && !record.physical_start_claimed) originalWrite.add(database);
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
    if (sql === 'COMMIT' && originalWrite.delete(this)) observe();
    return result;
  };
  return () => {
    DatabaseSync.prototype.prepare = prepare;
    DatabaseSync.prototype.exec = exec;
  };
}

async function exerciseAdoptedValuesReplay() {
  const directory = resolve(root, `${caseName}-state`);
  const custody = resolve(directory, 'submission-ref.json');
  const transport = caseName.startsWith('local-') ? {mode: 'local'} as const : {mode: 'remote', tls} as const;
  const crash = action === 'crash-before';
  const cold = action === 'verify-values';
  assert(crash || cold || action === 'recover-values');
  if (crash) {
    const adopt = process.env.ACTQL_TEST_INPUT_STAGE_ADOPTER;
    assert(adopt, 'Packed Values need their same-version Native adopter');
    execFileSync(process.execPath, [adopt, directory, '--source-only', '["main"]'], {timeout: 30_000});
  }
  let starts = 0;
  let restore: (() => void) | undefined;
  try {
    await withPackedAdoptedHost({...transport, directory, realization: 'source-free-values',
      observe: name => { if (name === 'physical_start_reserved') starts++; }}, async options => {
      const client = await connect(options);
      try {
        const submissionRef: SubmissionRef | undefined = namedValuesReplay ? undefined
          : crash ? client.newSubmission({nonce: caseName})
          : JSON.parse(await readFile(custody, 'utf8'));
        const identity = namedValuesReplay ? {requestId: caseName} : {submissionRef};
        const submit = (sql = 'SELECT 1 AS value') => client.startSource(sql, {format: 'sql', ...identity});
        if (crash) {
          if (submissionRef !== undefined) {
            await writeFile(custody, JSON.stringify(submissionRef), {flag: 'wx', mode: 0o600});
          }
          restore = observeCommittedUnstartedRun(directory, false, () => {
            const journal = readTwoSourceJournal(directory);
            assert.equal(journal.length, 1);
            assert.equal(journal[0].dispatch_reserved, 0);
            assert.equal(journal[0].physical_start_reserved, 0);
            assert.equal(starts, 0);
            noIo();
            writeFileSync(reportPath, JSON.stringify({pid: process.pid, submissionRef, journal, starts,
              provider: provider.snapshot()}) + '\n', {flag: 'wx'});
            process.kill(process.pid, 'SIGKILL');
          });
          await submit();
          assert.fail('expected process loss after the Values Run was accepted');
        }
        const original: {submissionRef?: SubmissionRef; journal: Journal; pid: number} =
          JSON.parse(await readFile(resolve(root, `${caseName}.crash-before.json`), 'utf8'));
        assert.notEqual(process.pid, original.pid);
        if (cold) {
          const recovered: {pid: number} =
            JSON.parse(await readFile(resolve(root, `${caseName}.recover-values.json`), 'utf8'));
          assert.notEqual(process.pid, recovered.pid);
        }
        assert.deepEqual(submissionRef, original.submissionRef);
        const ref = submissionRef === undefined
          ? await client.lookupRequest(caseName).then(lookup => {
            assert.equal(lookup.kind, 'found');
            return lookup.ref;
          })
          : await client.lookupSubmission(submissionRef).then(lookup => {
            assert.equal(lookup.kind, 'ready');
            return lookup.admission.ref;
          });
        assert.equal(ref.runDefinitionCid, original.journal[0].run_definition_cid);
        const attached = await client.attach(ref);
        assert.equal((await attached.status()).status, cold ? 'succeeded' : 'preparing');
        if (namedValuesReplay && !cold) {
          await assert.rejects(submit('SELECT 2 AS value'), {code: 'RequestConflict'});
          assert.deepEqual(readTwoSourceJournal(directory), original.journal);
        }
        assert.equal(starts, 0);
        const resumed = await submit();
        assert.deepEqual(resumed.ref, attached.ref);
        assert.equal((await resumed.wait({signal: AbortSignal.timeout(30_000)})).status, 'succeeded');
        assert.deepEqual(await resumed.result('main').all(), [{value: 1}]);
        assert.deepEqual((await submit()).ref, attached.ref);
        assert.equal(starts, cold ? 0 : 1);
        const journal = readTwoSourceJournal(directory);
        assert.equal(journal.length, 1);
        assert.equal(journal[0].physical_start_reserved, 1);
        assert.equal(journal[0].caller_request_id, original.journal[0].caller_request_id);
        noIo();
        await report({pid: process.pid, ref: attached.ref, journal, starts, provider: provider.snapshot()});
      } finally {await client.close();}
    });
  } finally {restore?.();}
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
  let document = changedSourceTuple ? fixture.leftOnly : fixture.program;
  if (repeatedSource) {
    const program = JSON.parse(document);
    program.stages[1].inputs.remote.connector = program.stages[0].inputs.remote.connector;
    program.stages[1].steps[0].filter = 'id >= 1';
    document = JSON.stringify(program);
    expected.rows = [
      {id: 1, left_amount: null, right_amount: null},
      {id: 2, left_amount: 20, right_amount: 20},
      ...Array.from({length: 4}, () => ({id: 3, left_amount: 30, right_amount: 30})),
    ];
  }
  const rightDatabase = changedSourceTuple ? installation.databases.left : installation.databases.right;
  const databases = crash
    ? await adoptTwoSourceFixture({directory, mode, fixture, installation, duckdbPackage: runtime.duckdbPackage,
      sharedDatabase: changedSourceTuple, resultNames: [changedSourceTuple ? 'single_source' : 'joined']})
    : {left: resolve(directory, basename(installation.databases.left)),
      right: resolve(directory, basename(rightDatabase))};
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
      const sources = readCommittedRunSourceEvidence(control, controlRef.runDefinitionCid, Object.values(controlDatabases));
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
  let submissionRef: SubmissionRef | undefined;
  let starts = 0;
  let restore: (() => void) | undefined;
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
    restore = observeCommittedUnstartedRun(directory, !beforeDispatch, () => stop(false));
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
        if (!namedSourceReplay) {
          submissionRef = crash ? client.newSubmission({nonce: caseName}) : JSON.parse(await readFile(custody, 'utf8'));
        }
        const identity = namedSourceReplay ? {requestId: caseName} : {submissionRef};
        const submit = (text = document) => client.startSource(text, {format: 'json', ...identity});
        if (crash) {
          if (submissionRef !== undefined) {
            await writeFile(custody, JSON.stringify(submissionRef) + '\n', {flag: 'wx', mode: 0o600});
          }
          await submit();
          assert.fail('expected process loss after the original first-start boundary');
        }
        const previous: Omit<CrashReport, 'submissionRef'> & {submissionRef?: SubmissionRef;
          pid: number; original: ReturnType<typeof readReservedTwoSourceOriginal>} =
          JSON.parse(await readFile(resolve(root, `${caseName}.${afterFirstAcquisition ? 'crash-first' : 'crash-before'}.json`), 'utf8'));
        assert.notEqual(process.pid, previous.pid);
        assert.deepEqual(submissionRef, previous.submissionRef);
        assert.deepEqual(readReservedTwoSourceOriginal(directory), previous.original);
        const reference = submissionRef;
        const lookupOriginal = () => reference === undefined ? client.lookupRequest(caseName) : client.lookupSubmission(reference);
        const lookup = await lookupOriginal();
        assert(lookup.kind === 'found' || lookup.kind === 'ready');
        assert.deepEqual(lookup.kind === 'found' ? lookup.ref : lookup.admission.ref, previous.ref);
        const attached = await client.attach(previous.ref);
        if (action === 'verify-concurrent' || action === 'verify-source') {
          assert.equal((await attached.status()).status, 'succeeded');
          assert.deepEqual(await attached.result('joined').all(), expected.rows);
          const journal = readTwoSourceJournal(directory);
          assert.equal(journal.length, 1);
          assert.equal(journal[0].physical_start_reserved, 1);
          assert.equal(journal[0].run_definition_cid, previous.ref.runDefinitionCid);
          assert.equal(journal[0].caller_request_id, previous.journal[0].caller_request_id);
          assert.equal(starts, 0);
          assert.equal(acquired.snapshot().sourceIo, 0);
          await report({pid: process.pid, ref: attached.ref, starts, journal, provider: acquired.snapshot()});
          return;
        }
        assert.deepEqual(readTwoSourceJournal(directory), previous.journal);
        assert.equal((await attached.status()).status, beforeDispatch ? 'preparing' : 'running');
        assert.equal(starts, 0);
        assert.equal(acquired.snapshot().sourceIo, 0);
        if (namedSourceReplay) {
          await assert.rejects(submit(fixture.leftOnly), {code: 'RequestConflict'});
          assert.equal(starts, 0);
          assert.equal(acquired.snapshot().sourceIo, 0);
          assert.deepEqual(readTwoSourceJournal(directory), previous.journal);
        }
        if (action === 'recover-changed-tuple') {
          const [left, right] = previous.original.files;
          assert.notEqual(left.source_ref, right.source_ref);
          assert.equal(left.database_file, right.database_file);
          assert.equal(left.schema, right.schema);
          assert.equal(left.table, right.table);
          const alternate = JSON.parse(fixture.leftOnly);
          alternate.stages[0].inputs.remote.connector = JSON.parse(fixture.program).stages[1].inputs.remote.connector;
          const alternateDocument = JSON.stringify(alternate);

          await assert.rejects(submit(alternateDocument),
            {code: 'SubmissionConflict'});
          const refused = acquired.snapshot();
          assert.equal(refused.sourceIo, 0);
          assert.equal(starts, 0);
          assert.deepEqual(readTwoSourceJournal(directory), previous.journal);
          assert.deepEqual(readReservedTwoSourceOriginal(directory), previous.original);
          assert.deepEqual(await lookupOriginal(), lookup);

          // The alternate Source is independently readable using the same adopted Account and file.
          const control = await client.startSource(alternateDocument, {format: 'json',
            submissionRef: client.newSubmission({nonce: 'alternate-source-control'})});
          assert.notDeepEqual(control.ref, previous.ref);
          assert.equal((await control.wait({signal: AbortSignal.timeout(30_000)})).status, 'succeeded');
          assert.deepEqual(await control.result('single_source').all(),
            expectedTwoSourceResults(fixture, 'unused-right').single_source.rows);
          assert.deepEqual(acquired.snapshot().sourceProviderOpens, [databases.left]);
          const controlSources = readCommittedRunSourceEvidence(directory, control.ref.runDefinitionCid, [databases.left]);
          assert.deepEqual(controlSources.map(evidence => evidence.source_ref), [right.source_ref]);

          const resumed = await submit();
          assert.deepEqual(resumed.ref, previous.ref);
          assert.equal((await resumed.wait({signal: AbortSignal.timeout(30_000)})).status, 'succeeded');
          assert.deepEqual(await resumed.result('single_source').all(),
            expectedTwoSourceResults(fixture, 'unused-right').single_source.rows);
          const resumedSources = readCommittedRunSourceEvidence(directory, resumed.ref.runDefinitionCid, [databases.left]);
          assert.deepEqual(resumedSources.map(evidence => evidence.source_ref), [left.source_ref]);
          assert.notEqual(resumedSources[0].source_contract_cid, controlSources[0].source_contract_cid);
          assert.notEqual(resumedSources[0].snapshot_ref, controlSources[0].snapshot_ref);
          assert.deepEqual(acquired.snapshot().sourceProviderOpens, [databases.left, databases.left]);
          await report({pid: process.pid, ref: previous.ref, starts: 0, provider: refused,
            journal: previous.journal, refusalCode: 'SubmissionConflict'});
          return;
        }
        if (action === 'recover-concurrent') {
          assert(replayLane === 'first' || replayLane === 'second');
          const release = resolve(root, `${caseName}.release`);
          const deadline = AbortSignal.timeout(30_000);
          await writeFile(`${reportPath}.ready`, String(process.pid), {flag: 'wx'});
          while (!(await access(release).then(() => true, () => false))) {
            await delay(10, undefined, {signal: deadline});
          }
          try {
            const resumed = await submit();
            assert.deepEqual(resumed.ref, previous.ref);
          } catch (error) {
            // The competing physical-start claim can leave this response
            // uncertain. It must never allocate another Run or open a Source.
            assert(error instanceof Error && 'code' in error && error.code === 'SubmissionUnknown');
            assert.equal(starts, 0);
          }
          await report({pid: process.pid, ref: previous.ref, starts, provider: acquired.snapshot()});
          return;
        }
        const resumed = await submit();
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
        const byDatabase = repeatedSource ? [databases.left, databases.left] : Object.values(databases).sort();
        const settled = acquired.snapshot();
        assert.deepEqual(settled.sourceProviderOpens.slice().sort(), byDatabase);
        assert.equal(settled.sourceReadSessions, 2);
        assert.deepEqual(settled.sourceReadCommands.map(command => command.database).sort(), byDatabase);
        const sources = readCommittedRunSourceEvidence(directory, resumed.ref.runDefinitionCid, Object.values(databases));
        const originalSources = repeatedSource ? [previous.original.files[0], previous.original.files[0]] : previous.original.files;
        assert.deepEqual(sources.map(item => item.source_ref).sort(),
          originalSources.map(file => file.source_ref).sort());
        const originalContracts = originalSources.map(file => fixture.checkedEnvironment.connector_capabilities
          .find(capability => capability.source_ref === file.source_ref)?.source_contract_cid);
        assert.deepEqual(sources.map(item => item.source_contract_cid).sort(), originalContracts.sort());
        assert.equal(new Set(sources.map(item => item.source_evidence_cid)).size, 2);
        const repeat = await submit();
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
    restore?.();
  }
}

async function exerciseAdoptedSecondSourceInterruption() {
  const initial = action === 'failure-second' || action === 'cancel-second-boundary' || action === 'cleanup-retry';
  const cancellation = stoppedBeforeRightSource;
  const broad = caseName.startsWith('broad-');
  const directory = resolve(root, `${caseName}-state`);
  const databases = initial
    ? await adoptTwoSourceFixture({directory, mode: 'https', fixture, installation, duckdbPackage: runtime.duckdbPackage,
      resultNames: ['joined'], broad, cancellation})
    : {left: resolve(directory, basename(installation.databases.left)),
      right: resolve(directory, basename(installation.databases.right))};
  if (initial && !cancellation) {
    const database = await duckdb.DuckDBInstance.create(databases.right, {storage_compatibility_version: 'v1.0.0'});
    try {
      const connection = await database.connect();
      try {await connection.run('ALTER TABLE records RENAME TO missing_records');}
      finally {connection.closeSync();}
    } finally {database.closeSync();}
  } else if (!initial && !cancellation) {
    // Restoring the provider cannot restart an already failed Run.
    await copyFile(installation.databases.right, databases.right);
  }

  const captured = observeTwoSourceProvider(duckdb, databases);
  const atSourceEnd = Promise.withResolvers<void>();
  const returnSourceEnd = Promise.withResolvers<void>();
  if (initial && cancellation) {
    const statements = (duckdb as typeof import('@duckdb/node-api')).DuckDBPreparedStatement.prototype;
    const stream = statements.stream;
    statements.stream = async function() {
      const result = await stream.call(this);
      if (captured.snapshot().sourceReadSessions === 1) {
        const fetchChunk = result.fetchChunk;
        result.fetchChunk = async function() {
          const chunk = await fetchChunk.call(this);
          if (chunk == null || chunk.rowCount === 0) {
            atSourceEnd.resolve();
            await returnSourceEnd.promise;
          }
          return chunk;
        };
      }
      return result;
    };
  }
  const cleanup = {held: initial && pendingRightCleanup, attempts: 0, closed: 0};
  if (cleanup.held) {
    const instance = (duckdb as typeof import('@duckdb/node-api')).DuckDBInstance;
    const create = instance.create;
    instance.create = async function(path, options) {
      const opened = await create.call(this, path, options);
      if (path === databases.right) {
        const connect = opened.connect;
        opened.connect = async function() {
          const connection = await connect.call(this);
          const close = connection.closeSync;
          connection.closeSync = function() {
            cleanup.attempts++;
            if (cleanup.held) throw new Error('FixtureDuckDBConnectionClosePending');
            close.call(this);
            cleanup.closed++;
          };
          return connection;
        };
      }
      return opened;
    };
  }
  const starts: RunReference[] = [], cleanups: {ref: RunReference; resourceUsage?: Readonly<Record<string, string>>}[] = [];
  try {
    await withPackedAdoptedHost({mode: 'remote', tls, directory, realization: 'duckdb-acquired',
      observe(name, detail) {
        if (name === 'physical_start_reserved') starts.push(detail.ref);
        if (name === 'dispatch_cleanup_completed') cleanups.push(detail);
      }}, async (options, closeHost) => {
      const client = await connect(options);
      try {
        const custody = resolve(directory, 'submission-ref.json');
        const submissionRef: SubmissionRef = initial ? client.newSubmission({nonce: caseName})
          : JSON.parse(await readFile(custody, 'utf8'));
        if (initial) await writeFile(custody, JSON.stringify(submissionRef), {flag: 'wx', mode: 0o600});
        const signal = AbortSignal.timeout(30_000);
        const started = client.startSource(fixture.program, {format: 'json', submissionRef, signal});
        if (initial && cancellation) {
          await Promise.race([atSourceEnd.promise, started.then(() => assert.fail('the left Source has to wait'))]);
          try {
            const original = await client.lookupSubmission(submissionRef, {signal});
            assert.equal(original.kind, 'ready');
            const active = await client.attach(original.admission.ref, {signal});
            assert.equal((await active.cancel({signal})).kind, 'accepted');
          } finally {returnSourceEnd.resolve();}
        }
        if (initial && pendingRightCleanup) {
          assert.ok(closeHost);
          await assert.rejects(started, {code: 'SubmissionUnknown'});
          // There is no active control Read after the failed task returned.
          await assert.rejects(client.lookupSubmission(submissionRef, {signal}), {code: 'ClientHostFailure'});
          await assert.rejects(closeHost(), {code: 'ClientCleanupPending'});
          assert.equal(cleanup.closed, 0);
          assert.equal(cleanups.length, 0);
          assert.ok(cleanup.attempts > 0);
          const acquired = captured.snapshot();
          assert.deepEqual(acquired.sourceProviderOpens, [databases.left, databases.right]);
          assert.equal(acquired.sourceReadSessions, 1);
          assert.deepEqual(acquired.sourceReadCommands.map(command => command.database), [databases.left]);
          assert.equal(/\bWHERE\b/u.test(acquired.sourceReadCommands[0].sql ?? ''), !broad);
          cleanup.held = false;
          for (;;) {
            try {
              await closeHost();
              break;
            } catch (error) {
              assert.equal((error as ProviderFailure).code, 'ClientCleanupPending');
              await delay(10, undefined, {signal});
            }
          }
          // A Host close can discard queued diagnostics. The native close
          // acknowledgement and the retained terminal cover this boundary.
          assert.equal(cleanup.closed, 1);
          assert.deepEqual(captured.snapshot(), acquired);
          const journal = readTwoSourceJournal(directory);
          assert.equal(journal[0].physical_close_confirmed, 1);
          assert.equal(journal[0].observed_terminal_outcome, 'failed');
          const original = readReservedTwoSourceOriginal(directory);
          assert.deepEqual(starts, [original.ref]);
          await report({pid: process.pid, ref: original.ref, journal, original, provider: acquired});
          return;
        }
        const run = await started;
        const status = await run.wait({signal});
        assert.equal(status.status, cancellation ? 'cancelled' : 'failed');
        assert.equal(status.control?.cancellation_requested, cancellation);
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
          assert.deepEqual(observed.sourceProviderOpens, cancellation ? [databases.left] : [databases.left, databases.right]);
          assert.equal(observed.sourceReadSessions, 1);
          assert.deepEqual(observed.sourceReadCommands.map(command => command.database), [databases.left]);
          assert.equal(/\bWHERE\b/u.test(observed.sourceReadCommands[0].sql ?? ''), !broad);
          assert.deepEqual(starts, [run.ref]);
          assert.equal(cleanups.length, 1);
          assert.deepEqual(cleanups[0].ref, run.ref);
          assert.ok(cleanups[0].resourceUsage);
        } else {
          const previous: {pid: number; ref: RunReference; journal: Journal; original: typeof original} =
            JSON.parse(await readFile(resolve(root, `${caseName}.${pendingRightCleanup ? 'cleanup-retry' : cancellation ? 'cancel-second-boundary' : 'failure-second'}.json`), 'utf8'));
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
      } finally {
        cleanup.held = false;
        await client.close();
      }
    });
  } finally {captured.restore();}
}

if (valuesReplay) {
  await exerciseAdoptedValuesReplay();
} else if (adoptedRestart) {
  provider.restore();
  await exerciseAdoptedFirstStart();
} else if (adoptedSecondSourceInterruption) {
  provider.restore();
  await exerciseAdoptedSecondSourceInterruption();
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
  assert.fail(`unknown two-Source action: ${action}`);
}

provider.restore();
console.log(`Two-source process passed: ${caseName}/${action}`);
