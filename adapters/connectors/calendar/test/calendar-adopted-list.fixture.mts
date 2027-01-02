import {declaredSourceFixtureEnvironment, combineSourceFixtureEnvironments} from '../../../../scripts/fixtures/declared-source-environment.mjs';
// One adopted Calendar Site for both public launchers and their cold readers.
import assert from 'node:assert/strict';
import {execFile, spawnSync, type SpawnSyncReturns} from 'node:child_process';
import {createHash} from 'node:crypto';
import fs, {readFile, realpath, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import type {AddressInfo} from 'node:net';
import {createRequire, syncBuiltinESMExports} from 'node:module';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import {DatabaseSync, StatementSync} from 'node:sqlite';
import test, {type TestContext} from 'node:test';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {promisify} from 'node:util';
import type {CheckOutcome, Client, Execution, RunReference, RunState, SubmissionReference} from '@actql/sdk';
import {canonicalJson} from '../../../../scripts/fixtures/configuration-wire.mjs';
import {configureModelTask} from '../../../../scripts/native-cli-model-scenario.mjs';
import {writeAdoptedModelAuthorization} from '../../../../scripts/fixtures/adopted-model-authorization.mjs';
import {configuration as inferConfiguration, instructions as inferInstructions} from
  '../../../../scripts/fixtures/installed-acquired-infer-fixture.mjs';
import {packedInferHttpPeer} from '../../../../scripts/fixtures/packed-infer-http-peer.mjs';
import {fixtureCertificates, openHttpsExchangeFixture} from '../../../site-node/https-exchange-fixture.mjs';
import {testAdoptedHttpSourceContract, unorderedSourceTarget, type AdoptedHttpSourceProbe}
  from '../../../../scripts/fixtures/adopted-http-source-contract.mjs';
import {writeDeclaredQuerySource} from '../../../../scripts/fixtures/native-file-query-adoption.mjs';
import {adoptHttpsSiteForTest} from '../../../../scripts/fixtures/native-https-site-adoption.mjs';
import {writeNativeDuckDbSources} from '../../../../scripts/fixtures/native-duckdb-query-adoption.mjs';
import {adoptNativeLocalForTest, nativeLocalAdoptionRuntimeForTest} from '../../../../scripts/fixtures/native-local-adoption.mjs';
import {nativeFiniteGraphConstructionCapacity, nativeFixtureContractCid}
  from '../../../../scripts/fixtures/native-finite-run-policy.mjs';
import {inspectNativeLocalSourceFixture, residentSourceFixturePermission, selectFixtureCompute, writeFiniteValuesOperatorFixture} from
  '../../../../scripts/test-native-local-source-result.mjs';
import {createOwnedScratch} from '../../../../scripts/owned-scratch.mjs';
import {assertUnobservedSourcePlan, readCommittedRunSourceEvidence} from '../../../../scripts/fixtures/two-source-public-query.mjs';
import {fileRowsReachedJoin, observeDuckDbCompute} from './duckdb-compute-observation.fixture.mjs';
import {calendarModelContentFilename, calendarModelDataPolicy, calendarModelSerialization, calendarSourceSite,
  connectorId, internalCalendarDeclaration, listPath, resource, type CalendarModelSnapshot}
  from './calendar-model-source.fixture.mjs';
import declaration from './calendar-read-declaration.fixture.json' with {type: 'json'};

const execute = promisify(execFile);
const consumer = process.env.ACTQL_TEST_CALENDAR_CONSUMER;
assert(consumer, 'Select the installed CLI and SDK consumer');
const resolveInstalled = createRequire(join(consumer, 'package.json')).resolve;
const localPackage = new URL('.', pathToFileURL(resolveInstalled('@actql/local-node')));
async function connectInstalled(): Promise<typeof import('@actql/node')> {
  return import(pathToFileURL(resolveInstalled('@actql/node')).href);
}
const coldMode = 'calendar-cold-read';
const modelColdMode = 'calendar-model-cold-read';
type CalendarModelCase = 'internal' | 'delegated' | 'unclassified' | 'weak-original';
const fileComputeColdMode = 'calendar-file-compute-cold-read';
const resultName = 'calendars';
const fields = ['id', 'summary', 'time_zone', 'access_role'];
const columns = fields.map(name => ({name, contract: {nullable: false, type: 'string'}}));
const cursor = 'opaque/+ =';
const rows = [{id: 'one', summary: 'First calendar', time_zone: 'UTC', access_role: 'reader'},
  {id: 'two', summary: 'Second calendar', time_zone: 'UTC', access_role: 'reader'}];
const pages = rows.map(({id, summary, time_zone, access_role}, index) => ({
  kind: 'calendar#calendarList',
  items: [{id, summary, timeZone: time_zone, accessRole: access_role}],
  ...(index === 0 ? {nextPageToken: cursor} : {}),
}));
const fixedQuery = 'showHidden=true&showDeleted=false&fields=kind%2Citems%28id%2Csummary%2CtimeZone%2CaccessRole%2Cdeleted%29%2CnextPageToken';
const targets = [`${listPath}?maxResults=2&${fixedQuery}`,
  `${listPath}?maxResults=1&${fixedQuery}&pageToken=opaque%2F%2B%20%3D`].map(unorderedSourceTarget);

// The captured 51 rows fit a 100-row acquisition. The separate Artifact
// capacity lets the common Host publish all 102 UNPIVOT rows.
const unpivotSourceRows = Array.from({length: 51}, (_, index) => ({
  id: String(51 - index).padStart(2, '0'), summary: 'title', timeZone: 'UTC', accessRole: 'reader',
}));
const unpivotPages = [{kind: 'calendar#calendarList', items: unpivotSourceRows}];
const unpivotTargets = [unorderedSourceTarget(`${listPath}?maxResults=100&${fixedQuery}`)];
const unpivotArtifact = {max_artifact_rows: 102, max_artifact_bytes: 8192};

async function calendarEnvironment(graphConstruction = false, selected = declaration,
  artifactCapacity?: typeof unpivotArtifact) {
  const base = await readFile(new URL('../../../../spec/local-check-environment.json', import.meta.url), 'utf8');
  let environment = base.trimEnd();
  if (graphConstruction || artifactCapacity !== undefined) {
    const original = JSON.parse(environment);
    delete original.evidence_bundle_cid;
    original.host_policy_profile.capacity = {
      ...(graphConstruction ? nativeFiniteGraphConstructionCapacity : {}),
      ...original.host_policy_profile.capacity, ...artifactCapacity,
    };
    environment = JSON.stringify({...original, evidence_bundle_cid: nativeFixtureContractCid(original)});
  }
  return declaredSourceFixtureEnvironment(environment, selected).wire;
}

function listProgram(id: string) {
  return JSON.stringify({
    version: 'actql/0.1', id, stages: [{id: 'scan',
      inputs: {calendar: {connector: connectorId, resource, view: 'records'}},
      steps: [{filter: 'true', as: 'all'}, {select: fields, as: 'selected'}],
      results: {calendars: {from: 'selected', fields}}}],
    results: {calendars: {from: {stage: 'scan', result: 'calendars'}}},
  });
}

function mixedProgram(id: string) {
  const fields = ['calendar_id', 'record_id'];
  return {version: 'actql/0.1', id, stages: [{id: 'combine', inputs: {
    calendars: {connector: connectorId, resource, view: 'records'},
    records: {connector: 'crm/main', resource: 'r', view: 'v'},
  }, steps: [
    {from: 'calendars', as: 'joined', cross_join: {with: 'records', max_output_rows: 4,
      select: {calendar_id: 'left.id', record_id: 'right.id'}}},
    {from: 'joined', assert_rows: {unique_by: fields}, as: 'keyed'},
    {from: 'keyed', as: 'ordered', sort: [{field: 'calendar_id', dir: 'asc', nulls: 'last'},
      {field: 'record_id', dir: 'asc', nulls: 'last'}]},
  ], results: {main: {from: 'ordered', fields}}}],
  results: {main: {from: {stage: 'combine', result: 'main'}}}};
}

function assertClean(state: RunState) {
  assert.equal(state.status, 'succeeded', JSON.stringify(state));
  assert.equal(state.control?.physical_stop, 'confirmed');
  assert.equal(state.terminal_error, undefined);
  assert.equal(state.checkpoint, undefined);
}

async function assertSdkResult(execution: Execution) {
  const result = execution.result(resultName);
  assert.deepEqual((await result.describe()).columns, columns);
  assert.deepEqual(await result.all(), rows);
}

async function assertCalendarContent(execution: Execution, result: string, filename: string, bytes: Buffer) {
  return assertCalendarContentRows(await execution.result(result).all(), filename, bytes, rows.length);
}

function assertCalendarContentRows(result: unknown[], filename: string, bytes: Buffer, rowCount: number) {
  const [row, extra] = result;
  assert(row && typeof row === 'object' && extra === undefined);
  assert.equal(Reflect.get(row, 'name'), filename);
  assert.equal(Reflect.get(row, 'media_type'), 'application/x-ndjson');
  assert.equal(Reflect.get(row, 'row_count'), rowCount);
  assert.equal(Reflect.get(row, 'size_bytes'), bytes.length);
  const content = Reflect.get(row, 'content');
  if (content === null || typeof content !== 'object') throw new TypeError('Expected saved Content reference');
  assert.equal(Reflect.get(content, '$actql_ref'), 'content');
  const metadata = Reflect.get(content, 'metadata');
  if (metadata === null || typeof metadata !== 'object') throw new TypeError('Expected saved Content metadata');
  assert.equal(metadata.content_cid, 'sha256:' + createHash('sha256').update(bytes).digest('hex'));
  assert.equal(metadata.size_bytes, bytes.length);
  assert.equal(metadata.truncated, false);
  return row;
}

type CalendarColdResult = {kind: 'serialized'; row: unknown} | {kind: 'graph'; rows: unknown[]}
  | {kind: 'cancelled'; revision: number; controlRevision: number};

async function readCold(inputPath: string) {
  const {directory, ref, runId, result}: {directory: string; ref: RunReference; runId: string;
    result?: CalendarColdResult} = JSON.parse(await readFile(inputPath, 'utf8'));
  const {connect} = await connectInstalled();
  let credentialReads = 0;
  const client = await connect({mode: 'local', owner: 'local', durability: 'durable',
    installation: {directory, resolveSourceSecret() {
      credentialReads++;
      throw new Error('UnexpectedCalendarSourceReplay');
    }}});
  try {
    const execution = await client.attach(ref);
    assert.deepEqual(execution.ref, ref);
    const state = await execution.status();
    assert.equal(state.run_id, runId);
    if (result?.kind === 'cancelled') {
      assert.equal(state.status, 'cancelled');
      assert.equal(state.revision, result.revision);
      assert.equal(state.control?.physical_stop, 'confirmed');
      assert.equal(state.control?.revision, result.controlRevision);
      assert.equal(state.result_available, false);
      await assert.rejects(execution.result(resultName).all(), {code: 'ResultUnavailable', rowsYielded: 0});
    } else {
      assertClean(state);
      if (result?.kind === 'serialized') assert.deepEqual(await execution.result(resultName).all(), [result.row]);
      else if (result?.kind === 'graph') assert.deepEqual(await execution.result(resultName).all(), result.rows);
      else await assertSdkResult(execution);
    }
  } finally {
    await client.close();
  }
  assert.equal(credentialReads, 0);
  process.stdout.write(JSON.stringify({pid: process.pid, runId, credentialReads}));
}

function calendarNative(configuration: string) {
  const cli = join(consumer!, 'node_modules/actql/bin/actql.mjs');
  return (...args: string[]) => execute(process.execPath, [cli, '--mode', 'local',
    '--config-root', configuration, '--config-file', 'config.json', ...args],
  {cwd: configuration, timeout: 30_000, maxBuffer: 64 * 1024});
}

async function runNativeCalendarText({configuration, requests, expectedRequests}:
  Pick<Awaited<ReturnType<typeof adoptCalendar>>, 'configuration' | 'requests' | 'expectedRequests'>,
  nonce: string, program: string) {
  const native = calendarNative(configuration);
  const before = [...requests()];
  const submissionFile = `${nonce}-submission.json`;
  const programFile = `${nonce}.aql`;
  const {stdout: submission} = await native('new-submission', '--request-id', nonce);
  await Promise.all([
    writeFile(join(configuration, submissionFile), submission, {flag: 'wx'}),
    writeFile(join(configuration, programFile), program, {flag: 'wx'}),
  ]);
  const check = await native('check', programFile, '--format', 'aql-text', '--json');
  assert.equal(JSON.parse(check.stdout).report.runnable.verdict, 'yes');
  assert.deepEqual(requests(), before);

  const submissionArgs = ['--submission-ref-file', submissionFile];
  const started = native('run', '--program-file', programFile, '--format', 'aql-text', '--json',
    ...submissionArgs, '--request-id', nonce, '--operation-attempt-id', nonce);
  const producerPid = started.child.pid;
  assert(producerPid !== undefined);
  await started;
  const acquired = [...before, ...expectedRequests];
  assert.deepEqual(requests(), acquired);
  const lookup: {phase: string; ref: RunReference; submissionRef: SubmissionReference} =
    JSON.parse((await native('lookup-submission', ...submissionArgs)).stdout);
  assert.equal(lookup.phase, 'ready');
  assert.deepEqual(lookup.submissionRef, JSON.parse(submission));

  const refFile = `${nonce}-run.json`;
  await writeFile(join(configuration, refFile), JSON.stringify(lookup.ref), {flag: 'wx'});
  const observed: {kind: string; ref: RunReference; state: RunState} =
    JSON.parse((await native('status', '--ref-file', refFile, ...submissionArgs, '--json')).stdout);
  assert.equal(observed.kind, 'local_saved_run_state');
  assert.deepEqual(observed.ref, lookup.ref);
  assertClean(observed.state);
  const runId = observed.state.run_id;
  const result = await native('result', runId, '--result', resultName, '--format', 'jsonl');
  const published: unknown[] = result.stdout.trimEnd().split('\n').map(line => JSON.parse(line));
  assert.deepEqual(requests(), acquired);
  return {ref: lookup.ref, runId, producerPid, published};
}

async function assertColdNativeCalendar(path: string, directory: string,
  {ref, runId, producerPid}: Pick<Awaited<ReturnType<typeof runNativeCalendarText>>, 'ref' | 'runId' | 'producerPid'>,
  result: CalendarColdResult) {
  await writeFile(path, JSON.stringify({directory, ref, runId, result}), {flag: 'wx'});
  const cold = execute(process.execPath, [fileURLToPath(import.meta.url), coldMode, path], {timeout: 30_000});
  assert(cold.child.pid !== undefined);
  assert.notEqual(cold.child.pid, producerPid);
  assert.notEqual(cold.child.pid, process.pid);
  assert.deepEqual(JSON.parse((await cold).stdout), {pid: cold.child.pid, runId, credentialReads: 0});
}

function calendarSourceReceipts(journal: DatabaseSync) {
  return journal.prepare(`SELECT namespace, record_key, revision, CAST(body AS TEXT) AS evidence
    FROM actql_records WHERE namespace LIKE 'native-credential-use:%'
      OR namespace LIKE 'native-credential-outcome:%' ORDER BY namespace, record_key`);
}

async function adoptCalendar(t: TestContext, {
  holdFirstReply, retryAfterSeconds, cancellation = false, probe, withDatabase = false, withFile = false,
  graphConstruction = false, model, unpivot = false, readLimits,
}: {
  holdFirstReply?: () => Promise<void>;
  retryAfterSeconds?: number;
  cancellation?: boolean;
  probe?: AdoptedHttpSourceProbe;
  withDatabase?: boolean;
  withFile?: boolean;
  graphConstruction?: boolean;
  model?: CalendarModelCase;
  unpivot?: boolean;
  readLimits?: {maxPages: number; maxRequests: number};
} = {}) {
  const nativeBinary = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
  assert(nativeBinary, 'Select the installed Native CLI platform package');
  const runtime = dirname(dirname(nativeBinary));
  const [nativeArtifact, sdkArtifact] = await Promise.all([
    readFile(join(runtime, 'artifact.json'), 'utf8').then(JSON.parse),
    readFile(new URL('_build/local-runtime/artifact.json', localPackage), 'utf8').then(JSON.parse),
  ]);
  assert.equal(nativeArtifact.sourceSha, sdkArtifact.sourceSha);
  assert.equal(nativeArtifact.localRuntime.sha256, sdkArtifact.localRuntime.sha256);
  const scratch = await createOwnedScratch({parent: tmpdir(), prefix: 'actql-calendar-adopted-',
    label: 'Adopted Calendar List'});
  const pageTargets = unpivot ? unpivotTargets : targets;
  const responsePages = unpivot ? unpivotPages : pages;
  const provider = await openHttpsExchangeFixture(t, {credential: probe?.credential(), routes: [{method: 'GET', pathname: listPath,
    async handle(request) {
      assert(request.authorized, 'Calendar must use the adopted credential');
      const target = unorderedSourceTarget(request.path ?? '');
      const page = responsePages[pageTargets.indexOf(target)];
      assert(page, `Unexpected Calendar target ${request.path}`);
      if (target === pageTargets[0]) {
        await holdFirstReply?.();
        if (retryAfterSeconds !== undefined) {
          return {status: 429, headers: {'retry-after': String(retryAfterSeconds)}, body: {rateLimited: true}};
        }
      }
      return probe ? probe.page('items', () => ({body: page})) : {body: page};
    }}]});
  const modelPeer = model === undefined ? undefined : await openCalendarModel(t, scratch.path);
  t.after(() => t.diagnostic(JSON.stringify({requests: provider.seen().map(({method, path}) => ({method, path}))})));
  // Closing an unconfirmed scratch throws. Both HTTPS listeners must close first.
  t.after(() => scratch.close());

  const directory = join(scratch.path, 'public-host');
  const configuration = join(directory, 'source');
  const classified = model === 'internal' || model === 'delegated';
  const environment = await calendarEnvironment(graphConstruction,
    classified ? internalCalendarDeclaration() : declaration, unpivot ? unpivotArtifact : undefined);
  const {connection, profile: calendarProfile, site, siteFile, snapshot} = await calendarSourceSite({
    root: scratch.path, configuration, provider, environment, classified: classified || model === 'weak-original', probe,
  });
  const limits = {...calendarProfile.limits, ...readLimits,
    ...(unpivot ? {maxRows: 100, perPage: 100, maxValueNodes: 512, maxRowsWireBytes: 8192, maxRowsWireNodes: 512} : {})};
  const profile = {...calendarProfile, limits};
  const prepareOperator = modelPeer === undefined ? undefined : (source: string) =>
    adoptCalendarModel(source, modelPeer, snapshot, classified, model === 'delegated',
      nativeArtifact.localRuntime.sha256);
  // The launcher admits the Native package's original library paths.
  const account = withDatabase ? await adoptCalendarWithDatabase({
    directory, scratch: scratch.path, runtime, profile, site, siteFile, environment, connection,
  }) : await adoptHttpsSiteForTest({directory, profile, site, siteFile,
    environment, artifactDirectory: runtime,
    realization: 'row-source-acquired', sourceConnection: connection, resources: [resource], cancellation,
    results: [model ? 'answer' : withFile ? 'main' : resultName], sourceInOperatorConfig: withFile || model !== undefined,
    // The existing adopted INFER fixture reserves one Model Run's evidence and Result.
    storeObjects: model === 'internal' ? 32 : undefined,
    initializeSigning: model !== undefined,
    prepareOperator: withFile ? source => declareCalendarFile(source, directory) : prepareOperator});
  assert.deepEqual(provider.seen(), []);

  const expectedRequests = pageTargets.map(path => ({method: 'GET', path, authorized: true}));
  const requests = () => provider.seen().map(({method, path, authorized}) => ({method, path: unorderedSourceTarget(path ?? ''), authorized}));
  return {scratch, account, directory, configuration, requests, expectedRequests, provider, modelPeer, snapshot};
}

async function adoptCalendarWithDatabase({directory, scratch, runtime, profile, site, siteFile,
  environment, connection}: {
  directory: string; scratch: string; runtime: string; profile: object; site: object; siteFile: string;
  environment: string; connection: string;
}) {
  const packageDirectory = fileURLToPath(localPackage);
  const base = (await readFile(new URL('spec/local-check-environment.json', localPackage), 'utf8')).trimEnd();
  const fixture = await inspectNativeLocalSourceFixture();
  const database = join(scratch, 'records.duckdb');
  const instance = await createRequire(join(consumer!, 'package.json'))('@duckdb/node-api').DuckDBInstance.create(database);
  const client = await instance.connect();
  try {
    await client.run('CREATE TABLE records(id DOUBLE NOT NULL, amount DOUBLE)');
    await client.run('INSERT INTO records VALUES (1, 10), (3, NULL)');
  } finally {
    client.closeSync();
    instance.closeSync();
  }
  const {configurationDirectory} = await writeNativeDuckDbSources({directory,
    sources: [{database, schema: 'main', table: 'records', alias: 'crm.records'}],
    checkedEnvironment: fixture.environment, configuredHttps: true, resultNames: ['main'],
  }, packageDirectory, join(consumer!, 'package.json'), runtime);
  const read = async (name: string) => JSON.parse(await readFile(join(configurationDirectory, name), 'utf8'));
  const write = (name: string, value: object) => writeFile(join(configurationDirectory, name), canonicalJson(value));
  const residentEnvironment = await readFile(join(configurationDirectory, 'environment.json'), 'utf8');
  const combined = combineSourceFixtureEnvironments(base, residentEnvironment, environment);
  const config = await read('config.json');
  config.native.check_environment.evidence_bundle_cid = JSON.parse(combined).evidence_bundle_cid;
  config.native.local.installation_files.push(siteFile);
  config.native.local.installation_files.sort();
  config.native.source = {kind: 'https_site', profile_wire: JSON.stringify(profile), site_file: siteFile};
  const account = await read('account.json');
  const calendarRead = {...residentSourceFixturePermission('calendar-read', resource, 'read'),
    connection: {any_of: [connection]}};
  account.entries = [...account.entries.map((entry: typeof calendarRead) => entry.entry_id === 'write-source'
    ? {...entry, resource: {any_of: ['row-source-acquired']}} : entry), calendarRead]
    .sort((left, right) => left.entry_id.localeCompare(right.entry_id));
  await Promise.all([write('config.json', config), write('account.json', account), write(siteFile, site),
    writeFile(join(configurationDirectory, 'environment.json'), combined)]);
  await adoptNativeLocalForTest({directory, configurationDirectory, runtime});
  return readFile(join(configurationDirectory, 'account.json'));
}

async function openCalendarClients(transport: 'local' | 'https', fixture: {
  scratch: {path: string}; account: Buffer; directory: string;
}, subject: {principal: string; connection: string; observe?: (event: string) => void} =
  {principal: 'operator', connection: 'cli'}) {
  const {scratch, account, directory} = fixture;
  const {connect} = await connectInstalled();
  if (transport === 'local') {
    const {openLocalHost}: typeof import('@actql/local-node') =
      await import(pathToFileURL(resolveInstalled('@actql/local-node')).href);
    const installation = subject.observe === undefined ? {directory} : {directory, authorization: {observe: subject.observe}};
    return openLocalHost({mode: 'local', owner: 'local', durability: 'durable', installation});
  }

  const {openInstalledRemoteHttpHost}: typeof import('@actql/local-node/http-host') =
    await import(pathToFileURL(resolveInstalled('@actql/local-node/http-host')).href);
  // The adopted Model policy keeps its CA path for execution and cold open.
  const certificates = await fixtureCertificates(await fs.mkdtemp(join(scratch.path, 'host-tls-')));
  const token = 'calendar-active-source-control';
  const host = await openInstalledRemoteHttpHost({directory,
    authenticate: value => value === `Bearer ${token}` ? subject.principal : undefined,
    authorization: {...subject, realization: 'row-source-acquired',
      currentAccount: name => name === subject.principal ? account : undefined}});
  const server = createServer({key: certificates.key, cert: certificates.cert}, host.handler);
  const priorCa = getCACertificates('default');
  const closeHost = async () => {
    try {
      if (server.listening) {
        server.closeAllConnections();
        await new Promise<void>((resolve, reject) => server.close(error => error ? reject(error) : resolve()));
      }
    } finally {
      try {
        await host.close();
      } finally {
        setDefaultCACertificates(priorCa);
      }
    }
  };
  try {
    setDefaultCACertificates([...priorCa, certificates.ca.toString('utf8')]);
    await new Promise<void>((resolve, reject) => {
      server.once('error', reject);
      server.listen(0, '127.0.0.1', resolve);
    });
    const endpoint = `https://127.0.0.1:${(server.address() as AddressInfo).port}/`;
    return {
      endpoint, token, ca: certificates.ca.toString('utf8'),
      connect: () => connect({mode: 'remote', endpoint, token, durability: 'durable'}),
      close: closeHost,
    };
  } catch (failure) {
    await closeHost();
    throw failure;
  }
}

async function openProjectCalendarFixture(t: TestContext, label: string,
  initialAliases: readonly string[] = ['work_calendar']) {
  const scratch = await createOwnedScratch({parent: tmpdir(), prefix: 'actql-calendar-project-',
    label});
  const directory = join(scratch.path, 'store');
  const token = 'calendar-project-test-token';
  const provider = await openHttpsExchangeFixture(t, {
    credential: {name: 'authorization', value: `Bearer ${token}`},
    routes: [{method: 'GET', pathname: listPath, handle(request) {
      assert(request.authorized);
      assert.equal(request.query.showHidden, 'true');
      assert.equal(request.query.showDeleted, 'false');
      const cursor = request.query.pageToken;
      assert(cursor === undefined || cursor === 'opaque/+ =');
      return {body: pages[cursor === undefined ? 0 : 1]};
    }}],
  });
  t.after(() => scratch.close());
  const requests = () => provider.seen().map(request => request.query.pageToken ?? null);
  const connection = {connector: 'calendar', api_origin: provider.origin, ca_path: provider.caPath,
    credentials: {token: {path: './calendar.token'}}};
  const connections = (...aliases: string[]) => writeFile(join(scratch.path, 'connectors.json'),
    JSON.stringify({version: 'actql-connectors/0.1',
      connections: Object.fromEntries(aliases.map(alias => [alias, connection]))}), {mode: 0o600});
  await Promise.all([
    connections(...initialAliases),
    writeFile(join(scratch.path, 'actql.config.json'), JSON.stringify({
      version: 'actql-config/0.1', state_dir: './store', connectors: './connectors.json',
    }), {mode: 0o600, flag: 'wx'}),
    writeFile(join(scratch.path, 'calendar.token'), token, {mode: 0o600, flag: 'wx'}),
  ]);
  const cli = join(consumer!, 'node_modules/actql/bin/actql.mjs');
  const native = (...args: string[]) => execute(process.execPath, [cli, '--mode', 'local', ...args],
    {cwd: scratch.path, timeout: 30_000, maxBuffer: 64 * 1024});
  return {scratch, directory, native, connections, requests};
}

function projectCalendarQuery(alias: string) {
  return `SELECT id, summary, time_zone, access_role FROM ${alias}.calendars |> RESULT calendars`;
}

function projectCalendarRunRecords(directory: string) {
  const journal = new DatabaseSync(join(directory, 'state', 'client.sqlite3'), {readOnly: true});
  try {
    return journal.prepare(`SELECT namespace, record_key, revision, body FROM actql_records
      WHERE namespace IN ('client_runs', 'client_run_execution_decisions')
      ORDER BY namespace, record_key`).all();
  } finally {
    journal.close();
  }
}

async function testProjectCalendarReadoption(t: TestContext) {
  const {scratch, directory, native, connections, requests} =
    await openProjectCalendarFixture(t, 'Project Calendar adoption', []);
  const oldQuery = projectCalendarQuery('work_calendar'), newQuery = projectCalendarQuery('new_calendar');
  await Promise.all([
    writeFile(join(scratch.path, 'old.sql'), oldQuery),
    writeFile(join(scratch.path, 'new.sql'), newQuery),
  ]);
  const initial = JSON.parse((await native('adopt', '--json')).stdout);
  assert.equal(initial.kind, 'local_host_adopted');
  const accountPath = join(directory, 'source', 'account.json');
  const account = await readFile(accountPath);
  await connections('work_calendar');
  const check = () => native('check', 'old.sql', '--format', 'sql', '--json');
  assert.notEqual(JSON.parse((await check()).stdout).report.verdict, 'verified');
  assert.deepEqual(JSON.parse((await native('adopt', '--json')).stdout), initial,
    'Adopting Calendar preserves the standard Host and Account');
  assert.equal(JSON.parse((await check()).stdout).report.verdict, 'verified');
  assert.deepEqual(requests(), [], 'Adoption and Check perform no Calendar GETs');
  const {ClientError, connect} = await connectInstalled();
  const credentialPaths = new Set([join(scratch.path, 'calendar.token'),
    join(await realpath(scratch.path), 'calendar.token')]);
  const open = fs.open;
  let credentialOpens = 0;
  const credentials = t.mock.method(fs, 'open', (...args: Parameters<typeof open>) => {
    const [path] = args;
    if (typeof path === 'string' && credentialPaths.has(path)) credentialOpens++;
    return open(...args);
  });
  syncBuiltinESMExports();
  t.after(() => {
    credentials.mock.restore();
    syncBuiltinESMExports();
  });
  const oneRead = [null, cursor];
  const reference = await (async () => {
    await using oldSelection = await connect({mode: 'local', owner: 'local', durability: 'durable',
      installation: {directory}});
    const submission = oldSelection.newSubmission({nonce: 'calendar-project-before'});
    const execution = await oldSelection.run(oldQuery, {format: 'sql', submissionRef: submission});
    const completed = await execution.wait({until: 'terminal', signal: AbortSignal.timeout(30_000)});
    assertClean(completed);
    await assertSdkResult(execution);
    assert.deepEqual(requests(), oneRead);
    assert(credentialOpens > 0, 'The completed Run exercises the counted credential file');

    await connections('new_calendar');
    const before = await native('check', 'old.sql', '--format', 'sql', '--json');
    assert.equal(JSON.parse(before.stdout).report.verdict, 'verified');
    assert.match(before.stderr, /connections file has changed.*actql adopt/u);
    const pending = await oldSelection.check(newQuery, {kind: 'text', scope: 'bound_input', format: 'sql'});
    assert(pending.outcome !== 'completed' || pending.report.verdict !== 'verified');
    assert.deepEqual(requests(), oneRead);

    const adopted = native('adopt', '--json');
    assert.notEqual(adopted.child.pid, process.pid);
    await adopted;
    const saved = projectCalendarRunRecords(directory);
    assert(saved.some(record => record.namespace === 'client_runs'));
    const credentialBaseline = credentialOpens;
    const stale = oldSelection.newSubmission({nonce: 'calendar-project-stale'});
    await assert.rejects(oldSelection.run(oldQuery, {format: 'sql', submissionRef: stale}), error => {
      assert(error instanceof ClientError);
      t.diagnostic(`Stale selection submission: ${error.code}`);
      return true;
    });
    assert.deepEqual(projectCalendarRunRecords(directory), saved, 'The stale submission creates no Run or execution decision');

    const retained = await oldSelection.attach(execution.ref);
    assert.deepEqual(retained.ref, execution.ref);
    const status = await retained.status();
    assertClean(status);
    assert.equal(status.run_id, completed.run_id);
    await assertSdkResult(retained);
    assert.equal(credentialOpens, credentialBaseline, 'The stale submission and retained read borrow no credential');
    assert.deepEqual(requests(), oneRead);
    return {submission, run: execution.ref, runId: completed.run_id};
  })();
  assert.deepEqual(await readFile(accountPath), account, 'The adopted Account original is unchanged');
  const after = await native('check', 'new.sql', '--format', 'sql', '--json');
  assert.equal(JSON.parse(after.stdout).report.verdict, 'verified');
  assert.doesNotMatch(after.stderr, /connections file has changed/u);
  await writeFile(join(scratch.path, 'old-run.json'), JSON.stringify(reference.run), {flag: 'wx'});
  await writeFile(join(scratch.path, 'old-submission.json'), JSON.stringify(reference.submission), {flag: 'wx'});
  const cold = native('read', '--ref-file', 'old-run.json', '--submission-ref-file', 'old-submission.json',
    '--result-name', resultName, '--attempt-id', 'calendar-cold-after-adopt', '--purpose', 'cli-read',
    '--format', 'jsonl', '--max-output-bytes', '65536');
  assert.notEqual(cold.child.pid, process.pid);
  assert.deepEqual((await cold).stdout.trimEnd().split('\n').map(line => JSON.parse(line)), rows);
  assert.deepEqual(requests(), oneRead, 'The retained Run does not use the newly adopted connection');

  const savedFile = join(scratch.path, 'old-result.jsonl');
  const file = native('result', reference.runId, '--result', resultName, '--format', 'jsonl', '--output', savedFile);
  assert(file.child.pid);
  assert.notEqual(file.child.pid, process.pid);
  assert.notEqual(file.child.pid, cold.child.pid);
  await file;
  assert.deepEqual((await readFile(savedFile, 'utf8')).trimEnd().split('\n').map(line => JSON.parse(line)), rows);
  assert.deepEqual(requests(), oneRead, 'The retained File result adds no Calendar GETs');

  const started = JSON.parse((await native('run', 'new.sql', '--format', 'sql', '--json')).stdout);
  assertClean(started);
  const remote = await openCalendarClients('https', {scratch, account, directory},
    {principal: 'local-cli', connection: 'local'});
  try {
    await using client = await remote.connect();
    const execution = await client.run(newQuery, {format: 'sql',
      submissionRef: client.newSubmission({nonce: 'calendar-project-https'})});
    assertClean(await execution.wait({until: 'terminal', signal: AbortSignal.timeout(30_000)}));
    assert.deepEqual(await execution.result(resultName).all(), rows);
  } finally {
    await remote.close();
  }
  assert.deepEqual(requests(), [...oneRead, ...oneRead, ...oneRead]);
  scratch.passed();
}

function assertProjectCalendarSourceProtected(check: CheckOutcome) {
  assert.equal(check.outcome, 'completed');
  assert.equal(check.report.verdict, 'undetermined');
  assert.deepEqual(check.report.coverage, {limits: [], unresolved: [
    {boundary: 'source_resolution', reason: 'unresolved_protected'},
  ]});
  assert.deepEqual(check.report.runnable, {verdict: 'no', reasons: [{code: 'unresolved_protected'}]});
}

async function testProjectCalendarExplicitAccount(t: TestContext) {
  const {scratch, directory, native, connections, requests} =
    await openProjectCalendarFixture(t, 'Project Calendar explicit Account');
  const nativeBinary = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
  assert(nativeBinary, 'Select the installed Native CLI platform package');
  const artifactDirectory = dirname(dirname(nativeBinary));
  const artifact = JSON.parse(await readFile(join(artifactDirectory, 'artifact.json'), 'utf8'));
  const configurationDirectory = await writeFiniteValuesOperatorFixture({artifactDirectory, artifact, directory});
  const accountPath = join(configurationDirectory, 'account.json');
  const account = await readFile(accountPath);
  await adoptNativeLocalForTest({runtime: artifactDirectory, directory, configurationDirectory, cwd: scratch.path});
  const initial = JSON.parse((await native('adopt', '--json')).stdout);
  assert.equal(initial.kind, 'local_host_adopted');
  assert.equal(initial.accountId, 'operator');
  assert.deepEqual(await readFile(accountPath), account);

  const selectionRevision = () => {
    const journal = new DatabaseSync(join(directory, 'state', 'client.sqlite3'), {readOnly: true});
    try {
      const row = journal.prepare(`SELECT revision FROM actql_records
        WHERE namespace = 'client_local_settings' AND record_key = 'project-source-selection'`).get();
      assert(typeof row?.revision === 'number', 'Explicit adoption must retain the project selection');
      return row.revision;
    } finally {
      journal.close();
    }
  };
  const earlierSelection = selectionRevision();
  const newQuery = projectCalendarQuery('new_calendar');
  await writeFile(join(scratch.path, 'new.sql'), newQuery, {flag: 'wx'});
  const check = (name: string) => native('check', name, '--format', 'sql', '--json');
  assertProjectCalendarSourceProtected(JSON.parse((await check('new.sql')).stdout));

  await connections('work_calendar', 'new_calendar');
  const adopted = JSON.parse((await native('adopt', '--json')).stdout);
  assert.deepEqual(adopted, initial, 'The same explicit Account and Host remain adopted');
  assert.equal(selectionRevision(), earlierSelection + 1);
  assert.deepEqual(await readFile(accountPath), account);
  assertProjectCalendarSourceProtected(JSON.parse((await check('new.sql')).stdout));

  const {ClientError, connect} = await connectInstalled();
  {
    await using client = await connect({mode: 'local', owner: 'local', durability: 'durable', installation: {directory}});
    const options = {kind: 'text', scope: 'bound_input', format: 'sql'} as const;
    const values = await client.check('SELECT 1 AS n', options);
    assert.equal(values.outcome, 'completed');
    assert.equal(values.report.verdict, 'verified', 'The explicit Account can Check an ordinary query');
    assertProjectCalendarSourceProtected(await client.check(newQuery, options));
    const submissionRef = client.newSubmission({nonce: 'calendar-project-explicit-account'});
    await assert.rejects(client.run(newQuery, {format: 'sql', submissionRef}), ClientError);
  }
  assert.deepEqual(await readFile(accountPath), account);
  assert.deepEqual(requests(), [], 'The newly adopted connection performs no physical GET');
  assert.deepEqual(projectCalendarRunRecords(directory), [], 'The protected query creates no Run or execution decision');
  scratch.passed();
}

const fileConnection = 'files/calendar-fixture';
const fileRows = [{key: 'file-a5-17', role: 'reader', value: 17}, {key: 'file-a5-29', role: 'reader', value: 29}];
const fileComputeColumns = [
  {name: 'calendar_id', contract: {nullable: false, type: 'string'}},
  {name: 'file_id', contract: {nullable: false, type: 'string'}},
  {name: 'value', contract: {nullable: false, type: 'number'}},
];
const fileComputeRows = [
  {calendar_id: 'one', file_id: 'file-a5-17', value: 17},
  {calendar_id: 'one', file_id: 'file-a5-29', value: 29},
  {calendar_id: 'two', file_id: 'file-a5-17', value: 17},
  {calendar_id: 'two', file_id: 'file-a5-29', value: 29},
];

async function declareCalendarFile(source: string, directory: string) {
  const configPath = join(source, 'config.json');
  const accountPath = join(source, 'account.json');
  const runPath = join(source, 'run-installation.json');
  const [config, account, run] = await Promise.all(
    [configPath, accountPath, runPath].map(path => readFile(path, 'utf8').then(JSON.parse)));
  await writeDeclaredQuerySource({source, directory, connection: fileConnection, local: config.native.local, account,
    sources: [{resource: 'records', alias: 'files.records', rows: fileRows,
      schema: {key: {nullable: false, type: 'string'}, role: {nullable: false, type: 'string'},
        value: {nullable: false, type: 'number'}}, facts: {relation_keys: {candidate_keys: [['key']]}}}]});
  type Entry = ReturnType<typeof residentSourceFixturePermission>;
  account.entries = account.entries.filter(({entry_id}: Entry) => entry_id !== 'read-answer')
    .sort((left: Entry, right: Entry) => left.entry_id.localeCompare(right.entry_id));
  const {sourceOriginal} = await inspectNativeLocalSourceFixture();
  const duckdbApi = createRequire(resolveInstalled('@duckdb/node-api'));
  const bindings = createRequire(duckdbApi.resolve('@duckdb/node-bindings'));
  const component = bindings.resolve(`@duckdb/node-bindings-${process.platform}-${process.arch}/package.json`);
  const library = join(dirname(component), process.platform === 'darwin' ? 'libduckdb.dylib' : 'libduckdb.so');
  run.native.run.compute_engine = selectFixtureCompute(sourceOriginal.native.source, library);
  await Promise.all([
    writeFile(configPath, canonicalJson(config)), writeFile(accountPath, canonicalJson(account)),
    writeFile(runPath, canonicalJson(run)),
  ]);
}

function fileComputeProgram() {
  return {version: 'actql/0.1', id: 'calendar-file-compute', stages: [{id: 'combine', inputs: {
    calendars: {connector: connectorId, resource, view: 'records'},
    records: {connector: fileConnection, resource: 'records', view: 'records'},
  }, steps: [{from: 'calendars', as: 'joined', join: {with: 'records', kind: 'inner', max_output_rows: 4,
    on: [{left: 'access_role', right: 'role'}], select: {calendar_id: 'left.id', file_id: 'right.key', value: 'right.value'}}}],
  results: {main: {from: 'joined', fields: fileComputeColumns.map(({name}) => name)}}}],
  results: {main: {from: {stage: 'combine', result: 'main'}}}};
}

async function fileComputeResult(execution: Execution) {
  const result = execution.result('main');
  const {resultArtifactCid, resultSchemaCid, columns} = await result.describe();
  assert.match(resultArtifactCid, /^sha256:[0-9a-f]{64}$/u);
  assert.deepEqual(columns, fileComputeColumns);
  const actualRows = await result.all();
  assert.deepEqual(actualRows, fileComputeRows);
  return {resultArtifactCid, resultSchemaCid, rows: actualRows};
}

async function readFileComputeCold(inputPath: string) {
  const {endpoint, token, submissionRef}: {endpoint: string; token: string; submissionRef: SubmissionReference} =
    JSON.parse(await readFile(inputPath, 'utf8'));
  const {connect} = await connectInstalled();
  await using client = await connect({mode: 'remote', endpoint, token, durability: 'durable'});
  const lookup = await client.lookupSubmission(submissionRef);
  assert.equal(lookup.kind, 'ready');
  assert.deepEqual(lookup.submissionRef, submissionRef);
  const execution = await client.attach(lookup.admission.ref);
  const state = await execution.status();
  assertClean(state);
  process.stdout.write(JSON.stringify({pid: process.pid, ref: execution.ref, runId: state.run_id,
    result: await fileComputeResult(execution)}));
}

async function testFileCompute(t: TestContext) {
  const fixture = await adoptCalendar(t, {withFile: true});
  const {scratch, configuration, directory, requests, expectedRequests} = fixture;
  const dataPath = join(directory, 'query-source.json');
  const data = await readFile(dataPath);
  const requireInstalled = createRequire(new URL('adapters/connectors/duckdb/node/native-runtime.mjs', localPackage));
  const physical = observeDuckDbCompute(requireInstalled('@duckdb/node-api'));
  t.after(() => physical.restore());
  t.after(() => t.diagnostic(JSON.stringify(physical.executions().map(({kind, rows}) => ({kind, rows})))));

  const remote = await openCalendarClients('https', fixture);
  let original: {ref: RunReference; runId: string; result: Awaited<ReturnType<typeof fileComputeResult>>};
  let submissionRef: SubmissionReference;
  try {
    await using client = await remote.connect();
    const program = fileComputeProgram();
    const check = await client.check(program, {kind: 'program', scope: 'bound_input'});
    assert.equal(check.outcome, 'completed', JSON.stringify(check));
    assert.equal(check.report.verdict, 'verified', JSON.stringify(check.report));
    assert.deepEqual(requests(), []);
    assert.equal(physical.attempts(), 0);
    submissionRef = client.newSubmission({nonce: program.id});
    const execution = await client.run(JSON.stringify(program), {format: 'json', submissionRef});
    const state = await execution.wait({until: 'terminal', signal: AbortSignal.timeout(30_000)});
    assertClean(state);
    assert.equal(state.result_available, true);
    original = {ref: execution.ref, runId: state.run_id, result: await fileComputeResult(execution)};
  } finally {
    await remote.close();
  }
  assert.deepEqual(requests(), expectedRequests);

  assert(fileRowsReachedJoin(physical.executions(), fileRows, fileComputeRows.length),
    'DuckDB must execute the File-bound INSERTs and read their relation in the four-row JOIN on the same connection');
  const physicalCount = physical.attempts();

  const coldHost = await openCalendarClients('https', fixture);
  try {
    assert('endpoint' in coldHost);
    const inputPath = join(configuration, 'file-compute-cold.json');
    const caPath = join(configuration, 'file-compute-cold-ca.pem');
    await Promise.all([
      writeFile(inputPath, JSON.stringify({endpoint: coldHost.endpoint, token: coldHost.token, submissionRef}), {flag: 'wx'}),
      writeFile(caPath, coldHost.ca, {flag: 'wx'}),
    ]);
    const child = execute(process.execPath, [fileURLToPath(import.meta.url), fileComputeColdMode, inputPath], {
      env: {...process.env, NODE_EXTRA_CA_CERTS: caPath}, timeout: 30_000, maxBuffer: 64 * 1024,
    });
    assert.notEqual(child.child.pid, process.pid);
    assert.deepEqual(JSON.parse((await child).stdout), {pid: child.child.pid, ...original});
  } finally {
    await coldHost.close();
  }
  assert.deepEqual(requests(), expectedRequests, 'Cold SDK adds zero Calendar requests');
  assert.equal(physical.attempts(), physicalCount, 'Cold SDK adds zero DuckDB INSERTs or JOINs');
  assert.deepEqual(await readFile(dataPath), data);
  scratch.passed();
}


const fixtureCid = (body: unknown) => `sha256:${createHash('sha256').update(canonicalJson(body)).digest('hex')}`;

async function openCalendarModel(t: TestContext, root: string) {
  const {key, cert, caPath} = await fixtureCertificates(root);
  const texts: string[] = [];
  const model = 'packed-acquired-risk-model';
  const peer = packedInferHttpPeer({key, cert}, text => {
    assert(rows.some(row => row.summary === text));
    assert(!texts.includes(text));
    texts.push(text);
    return {id: `calendar-model-${texts.length}`, risk: 'high'};
  }, {model, instructions: inferInstructions});
  let posts = 0;
  let connections = 0;
  let tls = 0;
  peer.server.prependListener('request', () => { posts++; });
  peer.server.on('connection', () => { connections++; });
  peer.server.on('secureConnection', () => { tls++; });
  await new Promise<void>((resolve, reject) => {
    peer.server.once('error', reject);
    peer.server.listen(0, '127.0.0.1', resolve);
  });
  t.after(() => {
    peer.server.closeAllConnections();
    return new Promise<void>((resolve, reject) => peer.server.close(error => error ? reject(error) : resolve()));
  });
  const endpoint = `https://127.0.0.1:${(peer.server.address() as AddressInfo).port}/v1/chat/completions`;
  return {endpoint, caPath, model, texts, healthy: peer.assertHealthy, counts: () => ({posts, connections, tls})};
}

async function adoptCalendarModel(source: string, peer: Awaited<ReturnType<typeof openCalendarModel>>,
  snapshot: CalendarModelSnapshot, classified: boolean, delegated: boolean, runtimeSha256: string) {
  const read = async (name: string) => JSON.parse(await readFile(join(source, name), 'utf8'));
  const {evidence_bundle_cid: _previous, ...environment} = await read('environment.json');
  const {installation} = inferConfiguration(environment);
  const [original] = JSON.parse(installation.environmentWire).model_task_contracts;
  const prompt = {version: 'actql-model-prompt/0.1',
    payload: {format: 'actql.openai_chat_prompt/0.1', instructions: inferInstructions}};
  const task = {...original, prompt_template_cid: fixtureCid(prompt), data_handling: {
    ...original.data_handling, allowed_regions: ['explicit-fixture-region'],
  }};
  const dataPolicy = calendarModelDataPolicy(snapshot, classified);
  const configured = await configureModelTask({project: source, endpoint: peer.endpoint, certPath: peer.caPath,
    dataPolicy, runtimeSha256, selection: {prefix: 'model', taskId: task.task_id, model: peer.model,
      token: 'packed-infer-fixture-token', provider: task.connector_id, apiMode: 'chat-completions'},
    executionLimits: {attempts: 2, requestBytes: 1000, tokens: 66, durationMs: 500},
    itemCount: 2, projectRegistry: false, originalTask: {task, prompt: {...prompt, self_cid: fixtureCid(prompt)}},
  });
  environment.model_task_contracts = [configured.task];
  const authorization = await writeAdoptedModelAuthorization(source, 'operator', 'cli');
  const config = await read('config.json');
  config.native.check_environment.evidence_bundle_cid = fixtureCid(environment);
  config.native.local.model_http_installations = [configured.installation];
  config.native.local.model_authorization_file = authorization.file;
  config.native.local.installation_files.push(...configured.files, ...authorization.files);
  config.native.local.installation_files.sort();
  const permit = residentSourceFixturePermission;
  const account = await read('account.json');
  account.entries.push(permit('model-issuer', `credential/${authorization.issuer}`, 'issue'),
    permit('model-resolve', 'run', 'resolve'),
    {...permit('model-attest', `key/${authorization.hostKey}`, 'sign'), principal: {any_of: [authorization.attester]}},
    ...['infer', 'model_raw_capture'].map(operation => ({
      ...permit(`model-${operation}`, configured.task.contract_cid!, operation),
      ...(delegated && operation === 'infer' ? {outcome: 'delegate'} : {}),
      connection: {any_of: [task.connector_id]},
    })));
  account.entries.sort((left: {entry_id: string}, right: {entry_id: string}) => left.entry_id.localeCompare(right.entry_id));
  await Promise.all(Object.entries({
    'environment.json': {...environment, evidence_bundle_cid: config.native.check_environment.evidence_bundle_cid},
    'config.json': config, 'account.json': account,
  }).map(([name, body]) => writeFile(join(source, name), canonicalJson(body))));
}

const calendarModelProgram = {version: 'actql/0.1', id: 'calendar-classified-model', stages: [{
  id: 'infer', inputs: {calendar: {connector: connectorId, resource, view: 'records'}},
  steps: [{filter: 'true'}, {select: ['id', 'summary']}, {assert_rows: {unique_by: ['id']}},
    {infer: {contract: 'model-task:packed-acquired-risk.v1', key: 'id',
      input: {text: {field: 'summary'}}}, as: 'answers'}],
  results: {answers: {from: 'answers', fields: ['id', 'outcome', 'value']}},
}], results: {answer: {from: {stage: 'infer', result: 'answers'}}}};
const calendarModelRows = rows.map(({id}) => ({id, outcome: 'ok', value: {reason: null, risk: 'high'}}));

const calendarModelContentProgram = {
  ...calendarModelProgram,
  id: 'calendar-classified-model-content',
  stages: [{
    ...calendarModelProgram.stages[0],
    steps: [...calendarModelProgram.stages[0].steps, calendarModelSerialization.step],
    results: calendarModelSerialization.results,
  }],
};

const calendarModelGraphProgram = {
  ...calendarModelProgram,
  id: 'calendar-classified-model-graph',
  stages: [{
    ...calendarModelProgram.stages[0],
    steps: [...calendarModelProgram.stages[0].steps,
      {from: 'answers', filter: "outcome = 'ok'", as: 'successful'},
      {from: 'successful', derive: {
        calendar_id: 'id', risk: {property: {value: {field: 'value'}, name: 'risk'}},
      }, as: 'classified'},
      {graph: {version: 'actql-graph-constructor/0.1', nodes: [{
        name: 'Calendar', from: 'classified', key: ['calendar_id'], labels: [{
          name: 'Calendar', properties: {mode: 'columns', columns: [{from: 'risk', to: 'risk'}]},
        }],
      }], edges: []}, as: 'classified_graph'},
      {from: 'classified_graph', node_rows: {definition: 'Calendar'}, as: 'nodes'},
      {from: 'nodes', sort: [{calendar_id: 'asc'}], as: 'ordered'}],
    results: {answers: {from: 'ordered', fields: ['calendar_id', 'risk']}},
  }],
};

const calendarModelPrograms = {
  rows: calendarModelProgram,
  content: calendarModelContentProgram,
  graph: calendarModelGraphProgram,
};
type CalendarModelOutput = keyof typeof calendarModelPrograms;

async function assertCalendarModelOutput(run: Execution, output: CalendarModelOutput) {
  if (output === 'rows') {
    assert.deepEqual(await run.result('answer').all(), calendarModelRows);
    return;
  }
  if (output === 'graph') {
    assert.deepEqual(await run.result('answer').all(), [
      {calendar_id: 'one', risk: 'high'},
      {calendar_id: 'two', risk: 'high'},
    ]);
    return;
  }
  const lines = calendarModelRows.toSorted((left, right) => right.id.localeCompare(left.id))
    .map(({id, outcome}) => JSON.stringify({id, outcome}));
  await assertCalendarContent(run, 'answer', calendarModelContentFilename, Buffer.from(lines.join('\n') + '\n'));
}

function assertCalendarModelSettled(directory: string, ref: RunReference, compareColdWork = false) {
  const store = new DatabaseSync(join(directory, 'state/client.sqlite3'), {readOnly: true});
  try {
    const count = store.prepare('SELECT count(*) AS total FROM actql_records WHERE namespace = ?');
    assert.equal(count.get('client_runs')?.total, 1);
    const read = store.prepare('SELECT record_key, body FROM actql_records WHERE namespace = ? ORDER BY record_key');
    const entries = new Map(read.all('client_model_call_originals')
      .map(row => [row.record_key, createHash('sha256').update(row.body as Uint8Array).digest('hex')]));
    const settlements = read.all('client_model_call_settlements');
    assert.equal(entries.size, rows.length);
    assert.deepEqual(settlements.map(row => row.record_key), [...entries.keys()]);
    const receipts = settlements.map(row => {
      const body = Buffer.from(row.body as Uint8Array);
      const settled = JSON.parse(body.toString('utf8')) as {
        attempt_cid: string; entry_digest: string; run_definition_cid: string; scope_cid: string; slot: number;
      };
      assert.equal(settled.attempt_cid, row.record_key);
      assert.equal(settled.entry_digest, 'sha256:' + entries.get(row.record_key));
      assert.equal(settled.run_definition_cid, ref.runDefinitionCid);
      assert.match(settled.scope_cid, /^sha256:[a-f0-9]{64}$/u);
      return {scope: settled.scope_cid, slot: settled.slot, digest: createHash('sha256').update(body).digest('hex')};
    });
    assert.equal(new Set(receipts.map(receipt => receipt.scope)).size, 1);
    assert.deepEqual(receipts.map(receipt => receipt.slot).toSorted((a, b) => a - b), rows.map((_, index) => index));
    const coldWork = compareColdWork ? store.prepare(`
      SELECT namespace, count(*) AS records, sum(revision) AS revisions
      FROM actql_records
      WHERE namespace IN ('client_run_execution_decisions', 'credential-source-read-grants-v1')
        OR namespace GLOB 'native-credential-use:*'
        OR namespace GLOB 'native-credential-outcome:*'
      GROUP BY namespace ORDER BY namespace
    `).all() : undefined;
    if (coldWork) {
      assert(coldWork.some(row => row.namespace === 'client_run_execution_decisions' && Number(row.records) > 0));
      assert(coldWork.some(row => row.namespace === 'credential-source-read-grants-v1' && Number(row.records) > 0));
    }
    return {receipts, coldWork};
  } finally {
    store.close();
  }
}

function assertCalendarModelSucceeded(state: RunState) {
  assert.equal(state.status, 'succeeded');
  assert.equal(state.terminal_error, undefined);
  assert.equal(state.checkpoint, undefined);
}

function assertCalendarModelResult(state: RunState) {
  assertCalendarModelSucceeded(state);
  assert.equal(state.result_availability?.answer?.reason, 'confirmed_present');
}

async function readCalendarModelReview(client: Client, run: Execution, state: RunState) {
  assert.equal(state.status, 'waiting_checkpoint');
  assert.equal(state.result_available, false);
  const {items: [summary, extra]} = await client.checkpoints();
  assert(summary && extra === undefined);
  assert.equal(summary.kind, 'model_invocation');
  assert.equal(summary.subject.kind, 'run_unit');
  assert.equal(summary.subject.runDefinitionCid, run.ref.runDefinitionCid);
  assert.equal(summary.subject.runId, state.run_id);
  const review = JSON.parse(new TextDecoder().decode((await client.reviewCheckpoint(summary)).bytes));
  assert.equal(review.displayed_scope.model_invocation_scope_cid, summary.requiredArtifact.cid);
  assert.equal(review.displayed_scope.model_call_slot_cids.length, rows.length);
  return {checkpointId: summary.checkpointId, checkpointCid: summary.checkpointCid,
    artifactCid: summary.requiredArtifact.cid};
}

type SavedCalendarModel = {directory: string; submission: SubmissionReference; ref: RunReference; runId: string;
  output: CalendarModelOutput;
  remote?: {endpoint: string; token: string};
  approval?: Awaited<ReturnType<typeof readCalendarModelReview>>};

async function readCalendarModelCold(path: string) {
  const original: SavedCalendarModel =
    JSON.parse(await readFile(path, 'utf8'));
  const {connect} = await connectInstalled();
  let credentialReads = 0;
  let physicalStarts = 0;
  const client = original.remote === undefined
    ? await connect({mode: 'local', owner: 'local', durability: 'durable', installation: {
      directory: original.directory,
      resolveSourceSecret() { credentialReads++; throw new Error('UnexpectedCalendarSourceReplay'); },
      authorization: {observe(event) { if (event === 'physical_start_reserved') physicalStarts++; }},
    }})
    : await connect({mode: 'remote', durability: 'durable', ...original.remote});
  try {
    const outcome = await client.lookupSubmission(original.submission);
    assert.equal(outcome.kind, 'ready');
    assert.deepEqual(outcome.admission.ref, original.ref);
    const run = await client.attach(original.ref);
    const state = await run.status();
    assert.equal(state.run_id, original.runId);
    if (original.approval) {
      assert.deepEqual(await readCalendarModelReview(client, run, state), original.approval);
    } else {
      assertCalendarModelResult(state);
      if (original.output !== 'rows') assert.equal(state.control?.physical_stop, 'confirmed');
      await assertCalendarModelOutput(run, original.output);
    }
  } finally { await client.close(); }
  assert.equal(credentialReads, 0);
  if (original.output === 'graph') assert.equal(physicalStarts, 0);
  process.stdout.write(JSON.stringify({pid: process.pid, closed: true}));
}

async function testCalendarModel(t: TestContext, positive: 'internal' | 'delegated' = 'internal',
  output: CalendarModelOutput = 'rows', transport: 'local' | 'https' = 'local') {
  const returnsDerivedResult = output !== 'rows';
  const cases = returnsDerivedResult ? [positive] as const : [positive, 'unclassified', 'weak-original'] as const;
  for (const model of cases) await t.test(model, async subtest => {
    const fixture = await adoptCalendar(subtest, {model, graphConstruction: output === 'graph'});
    const {scratch, directory, configuration, requests, expectedRequests, modelPeer, snapshot} = fixture;
    assert(modelPeer);
    const {ClientError, connect} = await connectInstalled();
    const open = () => connect({mode: 'local', owner: 'local', durability: 'durable', installation: {directory}});
    if (model === 'weak-original') {
      const environment = join(configuration, 'environment.json');
      const original = await readFile(environment);
      await assert.rejects(async () => {
        const client = await open();
        await client.close();
      }, {code: 'InstalledSourceInitializationUnavailable'});
      assert.deepEqual(await readFile(environment), original);
      assert.equal(snapshot.source_view_contract_cid, declaration.views[0].view_cid);
      assert.equal(snapshot.source_data_policy_cid, declaration.views[0].data_policy_cid);
      assert.deepEqual(requests(), []);
      assert.deepEqual(modelPeer.counts(), {posts: 0, connections: 0, tls: 0});
      subtest.diagnostic(JSON.stringify({model, viewCid: snapshot.source_view_contract_cid,
        policyCid: snapshot.source_data_policy_cid, calendarGets: 0, modelPosts: 0, modelConnections: 0}));
      scratch.passed();
      return;
    }
    const remote = transport === 'https' ? await openCalendarClients('https', fixture) : undefined;
    let saved: SavedCalendarModel | undefined;
    try {
      await using client = await (remote?.connect() ?? open());
      const program = calendarModelPrograms[output];
      const checked = await client.check(program, {kind: 'program', scope: 'bound_input'});
      if (returnsDerivedResult) {
        assert.equal(checked.outcome, 'completed');
        assert.equal(checked.report.runnable.verdict, 'yes');
        assert.deepEqual(requests(), []);
        assert.deepEqual(modelPeer.counts(), {posts: 0, connections: 0, tls: 0});
      }
      subtest.diagnostic(JSON.stringify({model, check: checked.outcome,
        runnable: checked.outcome === 'completed' ? checked.report.runnable : undefined}));
      const submission = client.newSubmission({nonce: `calendar-model-${model}`});
      const outcome = await client.run(program, {submissionRef: submission}).then(async run => ({
        run, state: await run.wait({
          ...(model === 'delegated' ? {} : {until: 'terminal'}), signal: AbortSignal.timeout(15_000),
        }),
      }), error => {
        assert(error instanceof ClientError);
        return {error};
      });
      if ('error' in outcome) {
        const retained = await client.lookupSubmission(submission);
        subtest.diagnostic(JSON.stringify({code: outcome.error.code, submission: retained.kind,
          problem: retained.kind === 'preparation_failed' ? retained.problem.code : undefined,
          cause: typeof outcome.error.cause === 'object' && outcome.error.cause !== null &&
            'code' in outcome.error.cause ? outcome.error.cause.code : undefined,
          requests: requests().length, ...modelPeer.counts()}));
      }
      if (model === positive) {
        assert('run' in outcome, 'Classified View must be accepted');
        const {run, state} = outcome;
        saved = {directory, submission, ref: run.ref, runId: state.run_id, output};
        assert.deepEqual(requests(), expectedRequests);
        if (model === 'delegated') {
          saved.approval = await readCalendarModelReview(client, run, state);
          assert.deepEqual(modelPeer.counts(), {posts: 0, connections: 0, tls: 0});
        } else {
          assertCalendarModelResult(state);
          if (returnsDerivedResult) assert.equal(state.control?.physical_stop, 'confirmed');
          await assertCalendarModelOutput(run, output);
          assert.deepEqual(modelPeer.texts, rows.map(row => row.summary));
          assert.equal(modelPeer.counts().posts, rows.length);
        }
      } else {
        assert('error' in outcome);
        assert.equal(outcome.error.code, 'SubmissionPreparationFailed');
        const original = await client.lookupSubmission(submission);
        assert.equal(original.kind, 'preparation_failed');
        assert.deepEqual(original.submissionRef, submission);
        assert.equal(original.problem.code, 'ACTQL_E_EGRESS_PROVENANCE_UNKNOWN');
        assert.deepEqual(modelPeer.counts(), {posts: 0, connections: 0, tls: 0});
      }
    } finally { await remote?.close(); }
    modelPeer.healthy();
    const before = modelPeer.counts();
    if (saved) {
      const settled = returnsDerivedResult ? assertCalendarModelSettled(directory, saved.ref, output === 'graph') : undefined;
      const coldHost = transport === 'https' ? await openCalendarClients('https', fixture) : undefined;
      try {
        if (coldHost !== undefined) {
          assert('endpoint' in coldHost && typeof coldHost.endpoint === 'string');
          assert('token' in coldHost && typeof coldHost.token === 'string');
          assert('ca' in coldHost && typeof coldHost.ca === 'string');
          await assertColdCalendarModel(scratch.path, saved, process.pid,
            {endpoint: coldHost.endpoint, token: coldHost.token, ca: coldHost.ca});
        } else {
          await assertColdCalendarModel(scratch.path, saved);
        }
      } finally { await coldHost?.close(); }
      if (settled) assert.deepEqual(assertCalendarModelSettled(directory, saved.ref, output === 'graph'), settled);
      assert.deepEqual(requests(), expectedRequests);
    }
    assert.deepEqual(modelPeer.counts(), before);
    subtest.diagnostic(JSON.stringify({model, viewCid: snapshot.source_view_contract_cid,
      policyCid: snapshot.source_data_policy_cid, calendarGets: requests().length, modelPosts: before.posts,
      modelConnections: before.connections, modelTls: before.tls, modelApproval: saved?.approval !== undefined,
      coldAdditional: saved === undefined ? undefined : 0,
      coldGraph: output === 'graph' && saved ? {sameRun: true, closed: true, additionalStarts: 0, additionalCredentials: 0} : undefined}));
    scratch.passed();
  });
}

async function assertColdCalendarModel(scratch: string, saved: SavedCalendarModel, producer = process.pid,
  remote?: {endpoint: string; token: string; ca: string}) {
  const retained = join(scratch, 'calendar-model-original.json');
  const env = {...process.env};
  if (remote !== undefined) {
    const {endpoint, token, ca} = remote;
    const caPath = join(scratch, 'calendar-model-cold-ca.pem');
    await writeFile(caPath, ca, {mode: 0o600, flag: 'wx'});
    env.NODE_EXTRA_CA_CERTS = caPath;
    saved = {...saved, remote: {endpoint, token}};
  }
  await writeFile(retained, JSON.stringify(saved), {mode: 0o600, flag: 'wx'});
  const cold = execute(process.execPath, [fileURLToPath(import.meta.url), modelColdMode, retained],
    {env, timeout: 30_000, maxBuffer: 64 * 1024});
  assert(cold.child.pid !== undefined);
  assert.notEqual(cold.child.pid, producer);
  assert.deepEqual(JSON.parse((await cold).stdout), {pid: cold.child.pid, closed: true});
}

async function testNativeCalendarModel(t: TestContext, output: CalendarModelOutput = 'rows') {
  const returnsDerivedResult = output !== 'rows';
  const {scratch, directory, configuration, requests, expectedRequests, modelPeer, snapshot} =
    await adoptCalendar(t, {model: 'internal', graphConstruction: output === 'graph'});
  assert(modelPeer);
  const cli = join(consumer!, 'node_modules', 'actql', 'bin', 'actql.mjs');
  const native = (...args: string[]) => execute(process.execPath, [cli, '--mode', 'local',
    '--config-root', configuration, '--config-file', 'config.json', ...args],
  {cwd: configuration, timeout: 30_000, maxBuffer: 64 * 1024});
  const nonce = 'calendar-classified-model-native';
  const original = await native('new-submission', '--request-id', nonce);
  const submission: SubmissionReference = JSON.parse(original.stdout);
  const refArgs = ['--submission-ref-file', 'calendar-model-submission.json'];
  const filename = 'calendar-model-program.json';
  await Promise.all([
    writeFile(join(configuration, refArgs[1]), original.stdout, {mode: 0o600, flag: 'wx'}),
    writeFile(join(configuration, filename), JSON.stringify(calendarModelPrograms[output]),
      {mode: 0o600, flag: 'wx'}),
  ]);
  const checked = JSON.parse((await native('check', filename, '--format', 'aql-json', '--json')).stdout);
  assert.equal(checked.report.runnable.verdict, 'yes');
  assert.deepEqual(requests(), []);
  assert.deepEqual(modelPeer.counts(), {posts: 0, connections: 0, tls: 0});
  const started = native('run', '--program-file', filename, '--format', 'aql-json', '--json',
    ...refArgs, '--request-id', nonce, '--operation-attempt-id', nonce);
  const pid = started.child.pid;
  assert(pid !== undefined);
  await started.catch(issue => {
    const counts = modelPeer.counts();
    t.diagnostic(JSON.stringify({stage: 'native-run', calendarGets: requests().length,
      modelConnections: counts.connections, modelTls: counts.tls, modelPosts: counts.posts}));
    throw issue;
  });
  const found = JSON.parse((await native('lookup-submission', ...refArgs)).stdout);
  assert(found.ref, 'The Native submission must retain its original Run reference');
  assert.deepEqual(found.submissionRef, submission);
  const ref: RunReference = found.ref;
  await writeFile(join(configuration, 'calendar-model-run.json'), JSON.stringify(ref), {mode: 0o600, flag: 'wx'});
  const observed = JSON.parse((await native('status', '--ref-file', 'calendar-model-run.json', ...refArgs, '--json')).stdout);
  assert.equal(observed.kind, 'local_saved_run_state');
  assert.deepEqual(observed.ref, ref);
  const saved: RunState = observed.state;
  assertCalendarModelSucceeded(saved);
  if (returnsDerivedResult) assert.equal(saved.control?.physical_stop, 'confirmed');
  const availability = saved.result_availability?.answer;
  assert(availability);
  // The Native status reads the saved observation. The cold SDK read below
  // confirms availability and checks all Result rows in a separate process.
  if (availability.reason === 'verification_pending') {
    assert.equal(availability.state, 'unknown');
    assert.equal(saved.result_available, false);
  } else {
    assert.equal(availability.reason, 'confirmed_present');
    assert.equal(availability.state, 'available');
    assert.equal(saved.result_available, true);
  }
  assert.deepEqual(requests(), expectedRequests);
  assert.deepEqual(modelPeer.texts, rows.map(row => row.summary));
  const before = modelPeer.counts();
  assert.equal(before.posts, rows.length);
  const settled = returnsDerivedResult ? assertCalendarModelSettled(directory, ref, output === 'graph') : undefined;
  await assertColdCalendarModel(scratch.path, {directory, ref, submission, runId: observed.state.run_id, output}, pid);
  if (settled) assert.deepEqual(assertCalendarModelSettled(directory, ref, output === 'graph'), settled);
  assert.deepEqual(requests(), expectedRequests);
  assert.deepEqual(modelPeer.counts(), before);
  modelPeer.healthy();
  t.diagnostic(JSON.stringify({viewCid: snapshot.source_view_contract_cid, policyCid: snapshot.source_data_policy_cid,
    calendarGets: requests().length, modelPosts: before.posts, modelConnections: before.connections, coldAdditional: 0,
    coldGraph: output === 'graph' ? {sameRun: true, closed: true, additionalStarts: 0, additionalCredentials: 0} : undefined}));
  scratch.passed();
}

if (process.argv[2] === modelColdMode) {
  assert(process.argv[3]);
  await readCalendarModelCold(process.argv[3]);
} else if (process.argv[2] === coldMode) {
  assert(process.argv[3]);
  await readCold(process.argv[3]);
} else if (process.argv[2] === fileComputeColdMode) {
  assert(process.argv[3]);
  await readFileComputeCold(process.argv[3]);
} else {
  const modelQualification = process.env.ACTQL_TEST_CALENDAR_MODEL_CLASSIFICATION;
  if (modelQualification === '1' || modelQualification === 'exact') {
    test('adopted Calendar model receives only rows from the original classified View',
      t => testCalendarModel(t, 'internal'));
  }
  if (modelQualification === 'approval' || modelQualification === 'exact') {
    test('adopted Calendar reaches Model approval and retains its original classified View',
      t => testCalendarModel(t, 'delegated'));
  }
  if (modelQualification === 'exact') {
    test('Native classified Calendar Model Run is retained for a cold SDK process', t => testNativeCalendarModel(t));
  }
  if (modelQualification === 'serialization' || modelQualification === 'exact') {
    test('SDK serializes classified Calendar Model output and reopens the same Content', t =>
      testCalendarModel(t, 'internal', 'content'));
    test('Native serializes classified Calendar Model output and a cold SDK reopens it', t =>
      testNativeCalendarModel(t, 'content'));
    test('HTTPS SDK serializes classified Calendar Model output and reopens the same Content', t =>
      testCalendarModel(t, 'internal', 'content', 'https'));
  }
  if (modelQualification === 'graph' || modelQualification === 'exact') {
    test('Calendar Model output produces a same-stage Graph Result', async t => {
      await t.test('SDK and cold SDK', subtest => testCalendarModel(subtest, 'internal', 'graph'));
      await t.test('Native and cold SDK', subtest => testNativeCalendarModel(subtest, 'graph'));
    });
  }
  async function checkCalendarSerialization(t: TestContext, unpivot: boolean) {
    const fixture = await adoptCalendar(t, {unpivot});
    const {scratch, directory, configuration, requests, expectedRequests} = fixture;
    const {connect} = await connectInstalled();
    const filename = unpivot ? 'calendar-unpivot.jsonl' : 'calendar.jsonl';
    const output = unpivot ? unpivotSourceRows.toReversed().flatMap(({id, summary, accessRole}) => [
      {id, metric: 'access_role', cell_value: accessRole},
      {id, metric: 'summary', cell_value: summary},
    ]) : rows.map(({id, summary}) => ({id, summary}));
    const bytes = Buffer.from(output.map(row => JSON.stringify(row)).join('\n') + '\n');
    if (unpivot) assert.equal(output.length, unpivotArtifact.max_artifact_rows);
    const prefix = unpivot ? 'FROM calendar.calendars |> SELECT id, summary, access_role' +
      ' |> UNPIVOT INCLUDE NULLS(cell_value FOR metric IN(summary, access_role))' +
      ' |> SELECT id, metric, cell_value' +
      ' |> ASSERT UNIQUE BY (id, metric)' :
      'FROM calendar.calendars |> SELECT id, summary |> ASSERT UNIQUE BY (id)';
    const order = unpivot ? 'id, metric' : 'id';
    const maxBytes = unpivot ? unpivotArtifact.max_artifact_bytes : 512;
    const source = prefix + ` |> SERIALIZE FORMAT JSONL ORDER BY ${order}` +
      ` OPTIONS (name = '${filename}', max_rows = ${output.length}, max_bytes = ${maxBytes})` +
      ' |> RESULT ' + resultName;
    const original = join(scratch.path, 'serialized-run.json');
    const saved = await (async () => {
      await using client = await connect({mode: 'local', owner: 'local', durability: 'durable',
        installation: {directory}});
      if (unpivot) {
        const check = await client.check(source, {kind: 'text', format: 'aql-text', scope: 'bound_input'});
        assert(check.outcome === 'completed', JSON.stringify(check));
        assert.equal(check.report.verdict, 'verified');
        assert.equal(check.report.runnable.verdict, 'yes');
        assert.deepEqual(requests(), []);
      }
      const submissionRef = client.newSubmission({nonce: 'calendar-serialize'});
      const execution = await client.run(source, {format: 'aql-text', submissionRef});
      const state = await execution.wait({until: 'terminal', signal: AbortSignal.timeout(30_000)});
      assertClean(state);
      const serialized = assertCalendarContentRows(await execution.result(resultName).all(),
        filename, bytes, output.length);
      return {directory, ref: execution.ref, runId: state.run_id, serialized};
    })();
    await writeFile(original, JSON.stringify({directory, ref: saved.ref, runId: saved.runId,
      result: {kind: 'serialized', row: saved.serialized} satisfies CalendarColdResult}), {flag: 'wx'});
    assert.deepEqual(requests(), expectedRequests);
    const {stdout} = await execute(process.execPath, [fileURLToPath(import.meta.url), coldMode, original],
      {timeout: 30_000});
    const {pid: coldPid, runId, credentialReads} = JSON.parse(stdout);
    assert.notEqual(coldPid, process.pid);
    assert.equal(credentialReads, 0);
    assert.equal(runId, saved.runId);
    const result = calendarNative(configuration)('result', runId, '--result', resultName, '--format', 'jsonl');
    assert(result.child.pid);
    assert.notEqual(result.child.pid, coldPid);
    assert.deepEqual((await result).stdout.trimEnd().split('\n').map(line => JSON.parse(line)), [saved.serialized]);
    assert.deepEqual(requests(), expectedRequests);

    const native = await runNativeCalendarText(fixture, 'calendar-serialize-native', source);
    assert.notDeepEqual(native.ref, saved.ref);
    assert.notEqual(native.runId, runId);
    const nativeContent = assertCalendarContentRows(native.published, filename, bytes, output.length);
    await assertColdNativeCalendar(join(scratch.path, 'native-serialized-run.json'), directory, native,
      {kind: 'serialized', row: nativeContent});
    assert.deepEqual(requests(), [...expectedRequests, ...expectedRequests]);
    if (unpivot) {
      const store = join(directory, 'results');
      const holdings = (await fs.readdir(store)).filter(name => /^captured-content-[0-9a-f]{64}$/u.test(name));
      assert(holdings.length > 0);
      for (const holding of holdings) assert.deepEqual(await readFile(join(store, holding)), bytes);
    }
    scratch.passed();
  }
  test('adopted Calendar SERIALIZE publishes the same Content after a cold read', t =>
    checkCalendarSerialization(t, false));
  test('adopted Calendar UNPIVOT publishes all 102 rows through CLI and SDK and keeps the cold Content', t =>
    checkCalendarSerialization(t, true));
  test('CLI adopts Calendar for Local SDK and HTTPS and preserves the old Run on readoption',
    testProjectCalendarReadoption);
  test('CLI readoption does not grant Calendar read to an explicit Account', testProjectCalendarExplicitAccount);
  test('Calendar and declared File rows reach a physical DuckDB JOIN and the same cold Result', testFileCompute);
  testAdoptedHttpSourceContract({
    connector: 'Calendar', connect: (await connectInstalled()).connect,
    program: listProgram('calendar-contract'), format: 'json', result: resultName,
    secret: 'calendar-fixture-secret', paths: targets, unorderedQuery: true, firstPage: 0, secondPage: 1,
    assertRows: actual => assert.deepEqual(actual, rows),
    adopt: (t, probe) => adoptCalendar(t, {probe}),
  });
  test('Calendar HTTP and DuckDB publish the same mixed Run through CLI and SDK', async t => {
    const fixture = await adoptCalendar(t, {withDatabase: true});
    const {directory, configuration, requests, expectedRequests, scratch} = fixture;
    const expected = [{calendar_id: 'one', record_id: 1}, {calendar_id: 'one', record_id: 3},
      {calendar_id: 'two', record_id: 1}, {calendar_id: 'two', record_id: 3}];
    const cli = join(consumer, 'node_modules/actql/bin/actql.mjs');
    const native = (...args: string[]) => execute(process.execPath, [cli, '--mode', 'local',
      '--config-root', configuration, '--config-file', 'config.json', ...args],
    {cwd: configuration, timeout: 30_000, maxBuffer: 64 * 1024});

    const remote = await openCalendarClients('https', fixture);
    let submissionRef: SubmissionReference;
    let original: Execution;
    try {
      await using client = await remote.connect();
      const program = mixedProgram('calendar-database-sdk');
      const checked = await client.check(program, {kind: 'program', scope: 'bound_input'});
      assert.equal(checked.outcome, 'completed', JSON.stringify(checked));
      assert.equal(checked.report.verdict, 'verified', JSON.stringify(checked.report));
      assert.deepEqual(requests(), []);
      submissionRef = client.newSubmission({nonce: 'calendar-database-sdk'});
      original = await client.run(JSON.stringify(program), {format: 'json', submissionRef});
      assertClean(await original.wait({until: 'terminal', signal: AbortSignal.timeout(30_000)}));
      assert.deepEqual(await original.result('main').all(), expected);
    } finally {
      await remote.close();
    }
    assert.deepEqual(requests(), expectedRequests);

    await writeFile(join(configuration, 'sdk-submission.json'), JSON.stringify(submissionRef), {flag: 'wx'});
    await writeFile(join(configuration, 'sdk-run.json'), JSON.stringify(original.ref), {flag: 'wx'});
    const coldNative = await native('read', '--ref-file', 'sdk-run.json',
      '--submission-ref-file', 'sdk-submission.json', '--result-name', 'main',
      '--attempt-id', 'mixed-sdk-cold', '--purpose', 'inspection', '--format', 'jsonl',
      '--max-output-bytes', '65536');
    assert.deepEqual(coldNative.stdout.trimEnd().split('\n').map(line => JSON.parse(line)), expected);
    assert.deepEqual(requests(), expectedRequests);

    const nativeId = 'calendar-database-native';
    const nativeSubmission = await native('new-submission', '--request-id', nativeId);
    await writeFile(join(configuration, 'native-submission.json'), nativeSubmission.stdout, {flag: 'wx'});
    await writeFile(join(configuration, 'mixed.json'), JSON.stringify(mixedProgram(nativeId)), {flag: 'wx'});
    const nativeCheck = JSON.parse((await native('check', 'mixed.json', '--format', 'aql-json', '--json')).stdout);
    assert.equal(nativeCheck.report.verdict, 'verified', JSON.stringify(nativeCheck.report));
    assert.deepEqual(requests(), expectedRequests);
    const started = native('run', '--program-file', 'mixed.json', '--format', 'aql-json', '--json',
      '--submission-ref-file', 'native-submission.json', '--request-id', nativeId,
      '--operation-attempt-id', 'calendar-database-once');
    assert.notEqual(started.child.pid, process.pid);
    await started;
    const lookup = JSON.parse((await native('lookup-submission',
      '--submission-ref-file', 'native-submission.json')).stdout);
    assert.equal(lookup.phase, 'ready');
    const {connect} = await connectInstalled();
    await using reopened = await connect({mode: 'local', owner: 'local', installation: {directory}});
    const cold = await reopened.attach(lookup.ref as RunReference);
    assert.deepEqual(cold.ref, lookup.ref);
    assertClean(await cold.status());
    assert.deepEqual(await cold.result('main').all(), expected);
    assert.deepEqual(requests(), [...expectedRequests, ...expectedRequests]);
    scratch.passed();
  });

  test('adopted Calendar rows produce a Graph-derived Result', async t => {
    const fixture = await adoptCalendar(t, {graphConstruction: true});
    const {directory, configuration, expectedRequests, requests, scratch} = fixture;
    const {connect} = await connectInstalled();
    const program = 'WITH n AS (SELECT id, summary FROM calendar.calendars), ' +
      'g AS (GRAPH (NODE TABLES (n AS C KEY (id) LABEL Calendar PROPERTIES (summary)))) ' +
      'FROM GRAPH g |> MATCH (c:Calendar) |> SELECT c.summary AS summary |> ORDER BY summary |> RESULT calendars';
    const expected = rows.map(({summary}) => ({summary}));
    const runId = await (async () => {
      await using client = await connect({mode: 'local', owner: 'local', durability: 'durable',
        installation: {directory}});
      const submissionRef = client.newSubmission({nonce: 'calendar-graph-output'});
      const run = await client.run(program, {format: 'aql-text', submissionRef});
      const state = await run.wait({until: 'terminal', signal: AbortSignal.timeout(30_000)});
      assertClean(state);
      assert.deepEqual(await run.result(resultName).all(), expected);
      return state.run_id;
    })();
    assert.deepEqual(requests(), expectedRequests);
    const result = calendarNative(configuration)('result', runId, '--result', resultName, '--format', 'jsonl');
    assert(result.child.pid && result.child.pid !== process.pid);
    assert.deepEqual((await result).stdout.trimEnd().split('\n').map(line => JSON.parse(line)), expected);
    assert.deepEqual(requests(), expectedRequests);

    const native = await runNativeCalendarText(fixture, 'calendar-graph-native', program);
    assert.notEqual(native.runId, runId);
    assert.deepEqual(native.published, expected);
    await assertColdNativeCalendar(join(scratch.path, 'native-graph-run.json'), directory, native,
      {kind: 'graph', rows: expected});
    assert.deepEqual(requests(), [...expectedRequests, ...expectedRequests]);
    scratch.passed();
  });

  test('Native Calendar keeps the original request and page limit diagnostics after reopening', async t => {
    for (const example of [
      {limit: 'request', maxRequests: 1, maxPages: 2},
      {limit: 'page', maxRequests: 2, maxPages: 1},
    ]) {
      await t.test(example.limit, async subtest => {
        const {scratch, configuration, requests, expectedRequests} = await adoptCalendar(subtest, {
          readLimits: {maxPages: example.maxPages, maxRequests: example.maxRequests},
        });
        const native = calendarNative(configuration);
        const nonce = 'calendar-' + example.limit + '-limit';
        const submissionPath = 'submission.json';
        const original = await native('new-submission', '--request-id', nonce);
        const submission: SubmissionReference = JSON.parse(original.stdout);
        await Promise.all([
          writeFile(join(configuration, submissionPath), original.stdout, {flag: 'wx'}),
          writeFile(join(configuration, 'list.json'), listProgram(nonce), {flag: 'wx'}),
        ]);
        const submissionArgs = ['--submission-ref-file', submissionPath];
        const started = native('run', '--program-file', 'list.json', '--format', 'aql-json', '--json',
          ...submissionArgs, '--request-id', nonce, '--operation-attempt-id', nonce);
        const code = 'ACTQL_E_EXECUTION_LIMIT';
        const message = `Source read exceeded its ${example.limit} limit`;
        const failure = await started.then(
          () => assert.fail('The Calendar Run must stop at the selected limit'),
          (error: Error & {stderr?: string}) => error,
        );
        assert.deepEqual(requests(), expectedRequests.slice(0, 1));
        const lookup = JSON.parse((await native('lookup-submission', ...submissionArgs)).stdout);
        assert.equal(lookup.phase, 'ready');
        assert.deepEqual(lookup.submissionRef, submission);
        assert(lookup.ref);
        await writeFile(join(configuration, 'run.json'), JSON.stringify(lookup.ref), {flag: 'wx'});
        const replay = native('status', '--ref-file', 'run.json', ...submissionArgs, '--json');
        const saved: {kind: string; ref: RunReference; submissionRef: SubmissionReference; state: RunState} =
          JSON.parse((await replay).stdout);
        assert.ok(started.child.pid);
        assert.ok(replay.child.pid);
        assert.notEqual(replay.child.pid, started.child.pid);
        assert.equal(saved.kind, 'local_saved_run_state');
        assert.deepEqual(saved.ref, lookup.ref);
        assert.deepEqual(saved.submissionRef, submission);
        assert.equal(saved.state.status, 'failed');
        assert.equal(saved.state.control?.physical_stop, 'confirmed');
        assert.equal(saved.state.result_available, false);
        assert.deepEqual(saved.state.terminal_error, {code, message});
        assert.ok(failure.stderr?.includes(`${code}: ${message}`), failure.stderr ?? failure.message);
        assert.deepEqual(requests(), expectedRequests.slice(0, 1));
        scratch.passed();
      });
    }
  });

  test('Calendar Native and SDK each acquire once and the opposite launcher reads the retained Run', async t => {
    const cli = join(consumer, 'node_modules/actql/bin/actql.mjs');
    const fixture = await adoptCalendar(t);
    const {scratch, directory, configuration, requests, expectedRequests, snapshot} = fixture;
    const native = (...args: string[]) => execute(process.execPath, [cli, '--mode', 'local',
      '--config-root', configuration, '--config-file', 'config.json', ...args],
    {cwd: configuration, timeout: 30_000, maxBuffer: 64 * 1024});

    const nativeId = 'calendar-list-native';
    const document = listProgram(nativeId);
    await writeFile(join(configuration, 'list.json'), document, {flag: 'wx'});

    const cliExplanation: Awaited<ReturnType<Client['explain']>> = JSON.parse((await native(
      'explain', 'list.json', '--format', 'aql-json', '--explanation-json')).stdout);
    assert(cliExplanation.plan.version === 'actql-plan-view/0.1');
    let sdkPhysicalStartsDuringExplain = 0;
    for (const transport of ['local', 'https'] as const) {
      const host = await openCalendarClients(transport, fixture, {
        principal: 'operator', connection: 'cli',
        observe(event) {
          if (event === 'physical_start_reserved') sdkPhysicalStartsDuringExplain++;
        },
      });
      try {
        await using client = await host.connect();
        const explained: Awaited<ReturnType<Client['explain']>> =
          await client.explain(JSON.parse(document), {kind: 'program'});
        assert(explained.plan.version === 'actql-plan-view/0.1');
        assertUnobservedSourcePlan(explained.plan);
        assert.equal(explained.plan.compiled_plan_cid, cliExplanation.plan.compiled_plan_cid);
        assert.deepEqual(explained.plan.logical_map, cliExplanation.plan.logical_map);
        assert.deepEqual(explained.context.items.filter(item => item.kind === 'source'),
          cliExplanation.context.items.filter(item => item.kind === 'source'));
      } finally { await host.close(); }
      assert.equal(sdkPhysicalStartsDuringExplain, 0, transport);
    }
    assertUnobservedSourcePlan(cliExplanation.plan);
    const [source, extra] = cliExplanation.context.items.filter(item => item.kind === 'source');
    assert(source && extra === undefined);
    // The adopted paginated reader supplies all rows. It does not implement
    // the checked Relation projection, even though the Site declares it.
    assert.equal(source.acquisition_method, 'whole');
    assert.equal(source.not_delegated_reason, 'implementation_unavailable');
    assert.equal(source.source_view?.contract_cid, snapshot.source_view_contract_cid);
    assert.deepEqual(requests(), []);
    assert.deepEqual(projectCalendarRunRecords(directory), []);
    const journal = new DatabaseSync(join(directory, 'state', 'client.sqlite3'), {readOnly: true});
    try {
      assert.equal(journal.prepare(`SELECT 1 FROM actql_records
        WHERE namespace LIKE 'native-credential-use:%'
        OR namespace = 'credential-source-read-grants-v1' LIMIT 1`).get(), undefined);
    } finally { journal.close(); }

    const submission = await native('new-submission', '--request-id', nativeId);
    const nativeSubmission: SubmissionReference = JSON.parse(submission.stdout);
    await writeFile(join(configuration, 'submission.json'), submission.stdout, {flag: 'wx'});
    const validation = await native('check', 'list.json', '--format', 'aql-json', '--json');
    const nativeCheck = JSON.parse(validation.stdout).report;
    assert.equal(nativeCheck.verdict, 'verified', JSON.stringify(nativeCheck));
    assert.deepEqual(requests(), []);
    const started = native('run', '--program-file', 'list.json', '--format', 'aql-json', '--json',
      '--submission-ref-file', 'submission.json', '--request-id', nativeId,
      '--operation-attempt-id', 'calendar-list-once');
    const producerPid = started.child.pid;
    assert(producerPid !== undefined);
    await started;
    const original = await native('lookup-submission', '--submission-ref-file', 'submission.json');
    const {ref}: {ref: RunReference} = JSON.parse(original.stdout);
    assert(ref);
    const nativeState = await readNative(ref, nativeSubmission, 'native');
    const savedPlan = JSON.parse((await native('explain', '--run', nativeState.run_id, '--json')).stdout);
    assert.deepEqual(savedPlan.run_ref, ref);
    assert.equal(savedPlan.plan_view.compiled_plan_cid, cliExplanation.plan.compiled_plan_cid);
    const receipts = readCommittedRunSourceEvidence(directory, ref.runDefinitionCid, []);
    assert.deepEqual(receipts.map(receipt => [receipt.source_contract_cid, receipt.completeness]),
      [[snapshot.source_view_contract_cid, 'complete']]);
    assert.deepEqual(requests(), expectedRequests);

    const childInput = join(configuration, 'cold.json');
    await writeFile(childInput, JSON.stringify({directory, ref, runId: nativeState.run_id}), {flag: 'wx'});
    const cold = execute(process.execPath, [fileURLToPath(import.meta.url), coldMode, childInput],
      {timeout: 30_000, maxBuffer: 64 * 1024});
    const child: {pid: number; runId: string; credentialReads: number} = JSON.parse((await cold).stdout);
    assert.deepEqual(child, {pid: cold.child.pid, runId: nativeState.run_id, credentialReads: 0});
    assert.notEqual(child.pid, process.pid);
    assert.notEqual(child.pid, producerPid);
    assert.deepEqual(requests(), expectedRequests, 'Cold SDK adds zero HTTP requests');

    const {connect} = await connectInstalled();
    const client = await connect({mode: 'local', owner: 'local', durability: 'durable', installation: {directory}});
    const sdkId = 'calendar-list-sdk';
    let sdkRef: RunReference;
    let sdkSubmission: SubmissionReference;
    let sdkState: RunState;
    try {
      const validation = await client.check(JSON.parse(listProgram(sdkId)),
        {kind: 'program', scope: 'bound_input'});
      assert.equal(validation.outcome, 'completed');
      assert.equal(validation.report.verdict, 'verified');
      assert.deepEqual(requests(), expectedRequests);
      sdkSubmission = client.newSubmission({nonce: sdkId});
      const execution = await client.run(listProgram(sdkId), {format: 'json', submissionRef: sdkSubmission});
      sdkRef = execution.ref;
      assert.notDeepEqual(sdkRef, ref);
      sdkState = await execution.wait({until: 'terminal', signal: AbortSignal.timeout(30_000)});
      assertClean(sdkState);
      assert.notEqual(sdkState.run_id, nativeState.run_id);
      await assertSdkResult(execution);
    } finally {
      await client.close();
    }
    const allRequests = [...expectedRequests, ...expectedRequests];
    assert.deepEqual(requests(), allRequests);

    const observed = await readNative(sdkRef, sdkSubmission, 'sdk');
    assert.equal(observed.run_id, sdkState.run_id);
    assert.deepEqual(requests(), allRequests, 'Cold Native adds zero HTTP requests');
    t.diagnostic(JSON.stringify({case: 'calendar-static-source-explanation',
      explained: ['cli', 'sdk-local', 'https'], compiledPlanCid: cliExplanation.plan.compiled_plan_cid,
      savedCompiledPlanCid: savedPlan.plan_view.compiled_plan_cid,
      runDefinitionCid: ref.runDefinitionCid, runId: nativeState.run_id, coldRunId: child.runId,
      submitPid: producerPid, coldPid: child.pid,
      sourceViewContractCid: source.source_view?.contract_cid,
      sourceReceipts: receipts.map(({source_contract_cid, source_evidence_cid, completeness}) =>
        ({contractCid: source_contract_cid, evidenceCid: source_evidence_cid, completeness})),
      acquisition: source.acquisition_method, reason: source.not_delegated_reason,
      providerIo: 0, runsDuringExplain: 0, sdkPhysicalStartsDuringExplain, coldAdditional: 0}));
    scratch.passed();

    async function readNative(originalRef: RunReference, submissionRef: SubmissionReference, label: string) {
      const refFile = `${label}-run.json`;
      const submissionFile = `${label}-submission.json`;
      await writeFile(join(configuration, refFile), JSON.stringify(originalRef), {flag: 'wx'});
      await writeFile(join(configuration, submissionFile), JSON.stringify(submissionRef), {flag: 'wx'});
      const original = ['--ref-file', refFile, '--submission-ref-file', submissionFile];
      const status = await native('status', ...original, '--json');
      const saved: {kind: string; ref: RunReference; submissionRef: SubmissionReference; state: RunState} =
        JSON.parse(status.stdout);
      assert.equal(saved.kind, 'local_saved_run_state');
      assert.deepEqual(saved.ref, originalRef);
      assert.deepEqual(saved.submissionRef, submissionRef);
      const {state} = saved;
      assertClean(state);
      const delivery = native('read', ...original, '--result-name', resultName,
        '--attempt-id', `calendar-${label}-read`, '--purpose', 'inspection', '--format', 'jsonl',
        '--max-output-bytes', '65536');
      assert(delivery.child.pid !== undefined);
      assert.notEqual(delivery.child.pid, process.pid);
      assert.deepEqual((await delivery).stdout.trimEnd().split('\n').map(line => JSON.parse(line)), rows);
      return state;
    }
  });

  for (const transport of ['local', 'https'] as const) test(
    `Calendar ${transport} stops after the first successful receipt through Native CLI cancellation`, async t => {
      const waiting = Promise.withResolvers<void>();
      const release = Promise.withResolvers<void>();
      const fixture = await adoptCalendar(t, {cancellation: true, async holdFirstReply() {
        waiting.resolve();
        await release.promise;
      }});
      const {directory, scratch, configuration, requests, expectedRequests} = fixture;
      const executable = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
      assert.ok(executable);
      const runtime = await nativeLocalAdoptionRuntimeForTest(dirname(dirname(executable)));
      const journal = new DatabaseSync(join(directory, 'state', 'client.sqlite3'), {readOnly: true});
      t.after(() => journal.close());
      const receipts = calendarSourceReceipts(journal);
      const publications = journal.prepare("SELECT count(*) AS count FROM actql_records WHERE namespace = 'public_index'");
      assert.deepEqual(receipts.all(), []);
      const host = await openCalendarClients(transport, fixture);
      const client = await host.connect();
      let returned = false;
      const close = async () => {
        if (returned) return;
        await client.close();
        await host.close();
        returned = true;
      };
      t.after(close);

      let runId: string | undefined;
      let cancellation: {process: SpawnSyncReturns<string>; receiptCount: number;
        rowsBefore: ReturnType<typeof receipts.all>; rowsAfter: ReturnType<typeof receipts.all>} | undefined;
      const runStatement = StatementSync.prototype.run;
      const receiptWrite = t.mock.method(StatementSync.prototype, 'run', function(this: StatementSync,
        ...args: unknown[]) {
        const result = Reflect.apply(runStatement, this, args);
        if (runId === undefined || cancellation !== undefined ||
          !args.some(arg => typeof arg === 'string' && arg.startsWith('native-credential-outcome:'))) return result;

        // A separate SQLite reader can see the response only after it commits.
        // Keep the producer on this turn until the public CLI returns its cancellation.
        const rowsBefore = receipts.all();
        if (rowsBefore[0]?.evidence !== 'succeeded\n200') return result;
        const receiptCount = requests().length;
        const child = spawnSync(executable, ['--mode', 'local', '--config-root', configuration,
          '--config-file', 'config.json', 'cancel', runId, '--json'], {
          env: {...process.env, ACTQL_NATIVE_LOCAL_RUNTIME: runtime},
          cwd: scratch.path, timeout: 6_000, encoding: 'utf8',
        });
        cancellation = {process: child, receiptCount, rowsBefore, rowsAfter: receipts.all()};
        return result;
      });

      const signal = AbortSignal.timeout(20_000);
      const submissionRef = client.newSubmission({nonce: `calendar-stop-after-ok-${transport}`});
      const submitted = client.run(listProgram('cancel-after-successful-receipt'), {format: 'json', submissionRef, signal});
      try {
        await Promise.race([waiting.promise, submitted.then(() => assert.fail('Source finished before its held reply'))]);
        assert.deepEqual(requests(), expectedRequests.slice(0, 1));
        const accepted = await client.lookupSubmission(submissionRef, {signal});
        assert.equal(accepted.kind, 'ready');
        const run = await client.attach(accepted.admission.ref, {signal});
        const original = await run.status({signal});
        assert.equal(original.status, 'running');
        runId = original.run_id;
        release.resolve();
        assert.deepEqual((await submitted).ref, run.ref);
        assert.ok(cancellation, 'The first successful receipt was never observed by the separate Journal reader');
        assert.equal(cancellation.receiptCount, 1);
        const {process: cancelled, rowsBefore, rowsAfter} = cancellation;
        assert.equal(cancelled.error, undefined);
        assert.equal(cancelled.status, 0, cancelled.stderr);
        assert.ok(cancelled.pid > 0 && cancelled.pid !== process.pid);
        const reply = JSON.parse(cancelled.stdout);
        assert.equal(reply.action, 'accepted');
        assert.deepEqual(reply.ref, run.ref);
        assert.deepEqual(rowsBefore.map(row => row.record_key), ['source-read-0', 'source-read-0']);
        const [outcome, use] = rowsBefore.map(row => row.namespace);
        assert.ok(typeof outcome === 'string' && typeof use === 'string');
        assert.equal(outcome.replace('native-credential-outcome:', 'native-credential-use:'), use);
        assert.deepEqual(rowsAfter, rowsBefore);

        const stopped = await run.wait({until: 'terminal', signal});
        assert.equal(stopped.status, 'cancelled');
        assert.ok(stopped.control);
        assert.equal(stopped.control.physical_stop, 'confirmed');
        assert.equal(stopped.result_available, false);
        await assert.rejects(run.result(resultName).all({signal}), {code: 'ResultUnavailable', rowsYielded: 0});
        assert.deepEqual(receipts.all(), []);
        assert.equal(publications.get()?.count, 0);
        await close();

        await assertColdNativeCalendar(join(scratch.path, 'cancelled-successful-receipt.json'), directory,
          {ref: run.ref, runId, producerPid: cancelled.pid}, {kind: 'cancelled', revision: stopped.revision, controlRevision: stopped.control.revision});
        assert.deepEqual(requests(), expectedRequests.slice(0, 1));
        assert.deepEqual(receipts.all(), []);
        assert.equal(publications.get()?.count, 0);
        scratch.passed();
      } finally {
        release.resolve();
        receiptWrite.mock.restore();
        await submitted.catch(() => {});
      }
    });

  for (const transport of ['local', 'https'] as const) test(
    `Calendar ${transport} cancels the original Source after a durably received retry response`, async t => {
      const retryAfterSeconds = 4;
      const fixture = await adoptCalendar(t, {retryAfterSeconds, cancellation: true});
      const {directory, requests, expectedRequests, scratch} = fixture;
      const host = await openCalendarClients(transport, fixture);
      const client = await host.connect();
      let returned = false;
      const close = async () => {
        if (returned) return;
        await client.close();
        await host.close();
        returned = true;
      };
      t.after(close);
      const journal = new DatabaseSync(join(directory, 'state', 'client.sqlite3'), {readOnly: true});
      t.after(() => journal.close());
      const uses = calendarSourceReceipts(journal);
      const publications = journal.prepare("SELECT count(*) AS count FROM actql_records WHERE namespace = 'public_index'");
      assert.deepEqual(uses.all(), []);
      const waiting = Promise.withResolvers<void>();
      const release = Promise.withResolvers<void>();
      const schedule = globalThis.setTimeout;
      let waitingForRetry = false;
      const timer = t.mock.method(globalThis, 'setTimeout', (...args: Parameters<typeof schedule>) => {
        const [callback, delay, ...parameters] = args;
        if (!waitingForRetry && delay === retryAfterSeconds * 1000 && requests().length === 1) {
          waitingForRetry = true;
          waiting.resolve();
          return schedule(() => { void release.promise.then(() => callback(...parameters)); }, 0);
        }
        return schedule(...args);
      });
      const signal = AbortSignal.timeout(20_000);
      const submissionRef = client.newSubmission({nonce: `calendar-stop-during-retry-${transport}`});
      const submitted = client.run(listProgram('cancel-after-receipt'), {format: 'json', submissionRef, signal});
      try {
        await Promise.race([waiting.promise, submitted.then(() => assert.fail('Source finished before the retry wait'))]);
        assert.deepEqual(requests(), expectedRequests.slice(0, 1));
        const beforeStop = uses.all();
        assert.equal(beforeStop.length, 2);
        assert.equal(beforeStop[0].record_key, 'source-read-0');
        assert.equal(beforeStop[0].evidence, 'failed\n429');
        assert.equal(beforeStop[1].record_key, 'source-read-0');
        const [outcome, use] = beforeStop.map(row => row.namespace);
        assert.ok(typeof outcome === 'string' && typeof use === 'string');
        assert.equal(outcome.replace('native-credential-outcome:', 'native-credential-use:'), use);
        assert.equal(publications.get()?.count, 0);
        const accepted = await client.lookupSubmission(submissionRef, {signal});
        assert.equal(accepted.kind, 'ready');
        const run = await client.attach(accepted.admission.ref, {signal});
        assert.equal((await run.status({signal})).status, 'running');
        assert.equal((await run.cancel({signal})).kind, 'accepted');
        assert.deepEqual(uses.all(), beforeStop);
        release.resolve();
        assert.deepEqual((await submitted).ref, run.ref);
        const stopped = await run.wait({until: 'terminal', signal});
        assert.equal(stopped.status, 'cancelled');
        assert.ok(stopped.control);
        assert.equal(stopped.control.physical_stop, 'confirmed');
        assert.equal(stopped.result_available, false);
        await assert.rejects(run.result(resultName).all({signal}), {code: 'ResultUnavailable', rowsYielded: 0});
        assert.deepEqual(requests(), expectedRequests.slice(0, 1));
        assert.deepEqual(uses.all(), []);
        assert.equal(publications.get()?.count, 0);
        await close();

        const coldFile = join(scratch.path, 'cancelled-run.json');
        const result: CalendarColdResult = {kind: 'cancelled', revision: stopped.revision,
          controlRevision: stopped.control.revision};
        const runId = stopped.run_id;
        await writeFile(coldFile, JSON.stringify({directory, ref: run.ref, runId, result}), {flag: 'wx'});
        const cold = execute(process.execPath, [fileURLToPath(import.meta.url), coldMode, coldFile], {timeout: 20_000});
        assert.ok(cold.child.pid !== undefined && cold.child.pid !== process.pid);
        assert.deepEqual(JSON.parse((await cold).stdout), {pid: cold.child.pid, runId, credentialReads: 0});
        assert.deepEqual(requests(), expectedRequests.slice(0, 1));
        assert.deepEqual(uses.all(), []);
        assert.equal(publications.get()?.count, 0);
        scratch.passed();
      } finally {
        release.resolve();
        timer.mock.restore();
        await submitted.catch(() => {});
      }
    });

  for (const transport of ['local', 'https'] as const) test(
    `Calendar ${transport} reads the same active Source Run 128 times before publication`, async t => {
    const entered = Promise.withResolvers<void>();
    const release = Promise.withResolvers<void>();
    const fixture = await adoptCalendar(t, {async holdFirstReply() {
      entered.resolve();
      await release.promise;
    }});
    const {scratch, requests, expectedRequests} = fixture;
    const host = await openCalendarClients(transport, fixture);
    t.after(() => host.close());
    const client = await host.connect();
    const signal = AbortSignal.timeout(30_000);
    const id = `calendar-active-${transport}`;
    const submissionRef = client.newSubmission({nonce: id});
    const submitted = client.run(listProgram(id), {format: 'json', submissionRef, signal});
    let observations = 0;
    try {
      await Promise.race([
        entered.promise,
        submitted.then(() => assert.fail('Source submit returned before the first reply was held')),
      ]);
      assert.deepEqual(requests(), expectedRequests.slice(0, 1));
      const accepted = await client.lookupSubmission(submissionRef, {signal});
      assert.equal(accepted.kind, 'ready');
      assert.deepEqual(accepted.submissionRef, submissionRef);
      const run = await client.attach(accepted.admission.ref, {signal});
      let runId: string | undefined;
      while (observations < 128) {
        const state = await run.status({signal});
        assert.equal(state.status, 'running', `status observation ${observations + 1}`);
        assert.equal(state.result_available, false);
        runId ??= state.run_id;
        assert.equal(state.run_id, runId);
        observations++;
      }
      assert(runId);
      assert.deepEqual(requests(), expectedRequests.slice(0, 1), 'Status reads cannot advance the held Source');
      release.resolve();

      const completed = await submitted;
      assert.deepEqual(completed.ref, run.ref);
      const state = await completed.wait({until: 'terminal', signal});
      assert.equal(state.run_id, runId);
      assertClean(state);
      await assertSdkResult(completed);
      assert.deepEqual(requests(), expectedRequests);
    } finally {
      t.diagnostic(JSON.stringify({transport, activeStatusReads: observations}));
      release.resolve();
      await submitted.catch(() => undefined);
      await client.close();
    }
    scratch.passed();
  });

  for (const transport of ['local', 'https'] as const) test(
    `Calendar ${transport} waits for the original Source Run before another submission`, async t => {
    const entered = Promise.withResolvers<void>();
    const release = Promise.withResolvers<void>();
    const fixture = await adoptCalendar(t, {async holdFirstReply() {
      entered.resolve();
      await release.promise;
    }});
    const {scratch, requests, expectedRequests} = fixture;
    const host = await openCalendarClients(transport, fixture);
    const clients: Client[] = [];
    t.after(async () => {
      const closed = await Promise.allSettled(clients.map(client => client.close()));
      await host.close();
      for (const result of closed) if (result.status === 'rejected') throw result.reason;
    });
    const first = await host.connect();
    clients.push(first);
    const other = await host.connect();
    clients.push(other);
    const signal = AbortSignal.timeout(30_000);
    const stop = new AbortController();
    const start = (client: typeof first, name: string, submissionRef: SubmissionReference, signal: AbortSignal) =>
      client.run(listProgram(name), {format: 'json', submissionRef, signal});
    const firstRef = first.newSubmission({nonce: 'first'});
    const otherRef = other.newSubmission({nonce: 'next'});
    const stoppedRef = other.newSubmission({nonce: 'stopped'});
    const original = start(first, 'first', firstRef, signal);
    let waiting: Promise<Execution> | undefined;
    try {
      await Promise.race([entered.promise, original.then(() => assert.fail('The first Source was released early'))]);
      waiting = start(other, 'next', otherRef, signal);
      let returned = false;
      void waiting.then(() => {returned = true;}, () => {returned = true;});
      const stopped = start(other, 'stopped', stoppedRef, AbortSignal.any([signal, stop.signal]));
      const refused = transport === 'local'
        ? assert.rejects(stopped, {code: 'SubmissionNotSent'})
        : assert.rejects(stopped);
      void refused.catch(() => undefined);
      try {
        assert.equal((await other.lookupSubmission(otherRef, {signal})).kind, 'unresolvable');
        assert.equal((await other.lookupSubmission(stoppedRef, {signal})).kind, 'unresolvable');
        assert.equal(returned, false);
        assert.deepEqual(requests(), expectedRequests.slice(0, 1));
      } finally {
        stop.abort();
      }
      await refused;
      assert.deepEqual(requests(), expectedRequests.slice(0, 1));
      release.resolve();
      const [a, b] = await Promise.all([original, waiting]);
      assert.notDeepEqual(b.ref, a.ref);
      assertClean(await a.wait({until: 'terminal', signal}));
      assertClean(await b.wait({until: 'terminal', signal}));
      await assertSdkResult(a);
      await assertSdkResult(b);
      assert.deepEqual(requests(), [...expectedRequests, ...expectedRequests]);
      assert.equal((await other.lookupSubmission(stoppedRef, {signal})).kind, 'unresolvable');
      scratch.passed();
    } finally {
      stop.abort();
      release.resolve();
      await Promise.allSettled([original, waiting]);
    }
  });
}
