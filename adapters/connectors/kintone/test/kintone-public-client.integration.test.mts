// Actual public callers over source-qualified runtime loans, not a release gate.
import assert from 'node:assert/strict';
import test, {type TestContext} from 'node:test';
import {inspect} from 'node:util';
import {execFile} from 'node:child_process';
import {promisify} from 'node:util';
import {readFile, writeFile} from 'node:fs/promises';
import {basename, dirname, join} from 'node:path';
import {createServer, type Server} from 'node:https';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {connect} from '../../../../packages/sdk/index.mjs';
import {adoptHttpsSiteForTest} from '../../../../scripts/fixtures/native-https-site-adoption.mjs';
import {ledgerUsageSnapshot, ledgerUsageSnapshotHasPendingResources} from '../../../host-common/ledger-usage.mjs';
import {observeInstalledRowRunLedgers} from '../../../host-node/fixtures/installed-row-run-ledger-observer.fixture.mjs';
import * as originalCommon from '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';

type LedgerUsage = ReturnType<typeof ledgerUsageSnapshot>;
let observeRunLedger: ((ledger: unknown, read: () => LedgerUsage) => void) | undefined;
test.after(observeInstalledRowRunLedgers((ledger, read) => observeRunLedger?.(ledger, read)));
const {installedKintoneFixture} = await import('./installed-kintone.fixture.mjs');
const {connect: connectLocal} = await import('@actql/node');
const {openInstalledRemoteHttpHost} = await import('@actql/local-node/http-host');

type Client = import('@actql/sdk').Client;
type Host = Awaited<ReturnType<typeof openInstalledRemoteHttpHost>>;
type Entrance = 'Local' | 'HTTPS' | 'LocalJSON';
type InitializationFailure = Readonly<{name?: unknown; code?: unknown; message?: unknown;
  cause?: unknown; cleanupHandle?: {status(): {pending: boolean}; retry(): Promise<unknown>}}>;
type Observation = [name: string, detail: unknown];
type SourceSchema = {source_ref: string; source_view_contract_cid: string; carrier_schema_contract_cid: string};
const common = originalCommon as typeof originalCommon & Readonly<{
  clientProgramPrepareSourceComputationWithParameters(program: string, format: string, environment: unknown,
    sourcePublication: string, input: unknown, parameters: unknown, effectful: boolean, inputs: readonly unknown[]): unknown;
  clientProgramCheckingEnvironmentCid(environment: unknown): string;
  clientProgramSourceComputationPure(outcome: unknown): unknown;
}>;
const executeFile = promisify(execFile);
const source = 'SELECT `$id`, Subject, Tags, RecordNumber FROM kintone.inquiries |> RESULT records';
// The direct authored source selector follows the genuine WholeInput route,
// matching the native installed_kintone_whole_source_js fixture. It is not SQL
// translated into a document or a pre-acquired Query requirement.
const wholeSource = JSON.stringify({version: 'actql/0.1', id: 'kintone-public-whole',
  stages: [{id: 'scan', inputs: {remote: {connector: 'kintone', resource: 'inquiries'}},
    steps: [{select: ['$id', 'Subject', 'Tags', 'RecordNumber'], as: 'selected'}],
    results: {r: {from: 'selected', fields: ['$id', 'Subject', 'Tags', 'RecordNumber']}}}],
  results: {records: {from: {stage: 'scan', result: 'r'}}}});
const columns = [
  {name: '$id', contract: {type: 'string', nullable: false}},
  {name: 'Subject', contract: {type: 'string', nullable: false}},
  {name: 'Tags', contract: {type: 'array', nullable: false, items: {type: 'string', nullable: false}}},
  {name: 'RecordNumber', contract: {type: 'string', nullable: false}},
];
const expected = ['9007199254740992', '9007199254740993', '9007199254740994'].map((id, i) => ({
  $id: id, Subject: '東京\r\nnext', Tags: ['red', '東京', 'red'], RecordNumber: `APP-${i + 7}`}));

async function fixture(t: TestContext, entrance: Entrance) {
  const f = await installedKintoneFixture(t);
  // Alias publication uses the admitted original declaration's evidence, never
  // reconstructed contract identities or an example provider row.
  const declared = await f.load();
  const environment: {schema_snapshots: SourceSchema[]} = JSON.parse(declared.environmentWire);
  const access = declared.sourceReadAccesses?.[0];
  assert.ok(access);
  const view = environment.schema_snapshots.find(value => value.source_ref === access.sourceRef);
  await declared.close();
  assert.ok(view);
  const profile = {...f.profile, queryAliases: [{
    name: 'kintone.inquiries', sourceRef: view.source_ref,
    sourceViewContractCid: view.source_view_contract_cid,
    schemaContractCid: view.carrier_schema_contract_cid}]};
  await writeFile(f.path, JSON.stringify(profile));
  const selected = await f.load();
  const adoptedEnvironment = selected.environmentWire;
  await selected.close();
  const directory = join(f.root, 'public-host');
  const realization = 'row-source-acquired';
  const account = await adoptHttpsSiteForTest({directory, profile, site: f.site,
    siteFile: basename(f.sitePath), environment: adoptedEnvironment, realization,
    sourceConnection: 'kintone:kintone', resources: ['form', 'inquiries'], results: ['records']});
  const observations: Observation[] = [];
  const observe = (name: string, detail: unknown) => {observations.push([name, detail]);};
  const ledgers = new Map<unknown, () => LedgerUsage>();
  observeRunLedger = (ledger, read) => {ledgers.set(ledger, read);};
  t.after(() => {observeRunLedger = undefined;});
  let client: Client | undefined;
  let host: Host | undefined;
  let server: Server | undefined;
  let priorCa: string[] | undefined;
  t.after(async () => {
    await client?.close();
    if (server?.listening) {
      const original = server;
      original.closeAllConnections();
      await new Promise<void>(resolve => original.close(() => resolve()));
    }
    await host?.close();
    if (priorCa !== undefined) setDefaultCACertificates(priorCa);
  });
  try {
    if (entrance !== 'HTTPS') {
      client = await connectLocal({mode: 'local', owner: 'local', durability: 'durable',
        installation: {directory, resolveSourceSecret: f.resolveSecret, authorization: {observe}}});
    } else {
      const [key, cert] = await Promise.all(['resource.key', 'resource.crt'].map(name => readFile(join(dirname(f.tls.caPath), name))));
      assert.ok(key && cert);
      priorCa = getCACertificates('default'); setDefaultCACertificates([...priorCa, f.tls.ca.toString('utf8')]);
      host = await openInstalledRemoteHttpHost({directory, resolveSourceSecret: f.resolveSecret,
        authenticate: header => header === 'Bearer kintone-public-test' ? 'operator' : undefined,
        authorization: {principal: 'operator', connection: 'cli', realization,
          currentAccount: principal => principal === 'operator' ? account : undefined, observe}});
      server = createServer({key, cert}, host.handler);
      const original = server;
      await new Promise<void>((resolve, reject) => {
        original.once('error', reject);
        original.listen(0, '127.0.0.1', resolve);
      });
      const address = original.address();
      assert.ok(address && typeof address !== 'string');
      client = await connect({mode: 'remote', endpoint: `https://127.0.0.1:${address.port}/`,
        token: 'kintone-public-test', durability: 'durable'});
    }
  } catch (error) {
    const causes = [];
    for (let cause = error as InitializationFailure | undefined; cause && causes.length < 8;
      cause = cause.cause as InitializationFailure | undefined) {
      causes.push({name: cause.name, code: cause.code, message: cause.message});
    }
    const cleanup = (error as InitializationFailure | undefined)?.cleanupHandle;
    t.diagnostic(inspect({initializationFailure: causes, cleanup: cleanup?.status?.()}, {depth: 8}));
    if (cleanup?.status?.().pending) t.after(async () => {
      await cleanup.retry();
      assert.equal(cleanup.status().pending, false);
    });
    throw error;
  }
  const originalClient = client;
  assert.ok(originalClient);
  const closeHost = async () => {
    await originalClient.close();
    if (server?.listening) {
      const original = server;
      original.closeAllConnections();
      await new Promise<void>(resolve => original.close(() => resolve()));
    }
    await host?.close();
  };
  return {...f, client: originalClient, observations, directory, ledgers, closeHost};
}

for (const {entrance, format, program} of [
  {entrance: 'Local', format: 'sql', program: source},
  {entrance: 'HTTPS', format: 'sql', program: source},
  {entrance: 'LocalJSON', format: 'json', program: wholeSource},
] as const) test(
  `public ${entrance} kintone preserves full values through Named Result and original Run lookup`, async t => {
    const f = await fixture(t, entrance);
    const outcome = format === 'json'
      ? await f.client.check(JSON.parse(program) as Record<string, unknown>, {kind: 'program', scope: 'bound_input'})
      : await f.client.check(program, {kind: 'text', scope: 'bound_input', format});
    const report = 'report' in outcome ? outcome.report : undefined;
    if (format === 'sql' && report?.verdict !== 'verified') {
      const declared = await f.load(), data = JSON.parse(declared.environmentWire);
      const environment = common.clientProgramCheckEnvironment(declared.environmentWire,
        data.evidence_bundle_cid, false, false, true, false, false, false, false);
      const outcome = common.clientProgramPrepareSourceComputationWithParameters(program, format,
        environment, JSON.stringify({environmentCid: common.clientProgramCheckingEnvironmentCid(environment),
          aliases: declared.queryAliases}), undefined, undefined, false, []);
      t.diagnostic(inspect({originalPreparationIssue: common.clientProgramPreparationIssue(
        common.clientProgramSourceComputationPure(outcome))}, {depth: 12}));
      await declared.close();
    }
    if (format === 'json') {
      // A raw authored Source selector has no public alias evidence. Advisory
      // Check preserves that protected boundary; the actual installed Run must
      // resolve the SAME selector and its original Account decision below.
      assert.equal(report?.verdict, 'undetermined', inspect(outcome, {depth: 8}));
      assert.deepEqual(report?.coverage, {limits: [], unresolved: [
        {boundary: 'source_resolution', reason: 'unresolved_protected'}]});
      assert.deepEqual(report?.runnable, {verdict: 'no', reasons: [{code: 'unresolved_protected'}]});
    } else {
      assert.equal(report?.verdict, 'verified', inspect(outcome, {depth: 8}));
      assert.deepEqual(report?.runnable, {verdict: 'yes', reasons: []});
    }
    assert.equal(f.tls.seen().length, 0); assert.equal(f.state.resolutions, 0);
    const submissionRef = f.client.newSubmission({nonce: `kintone-public-${entrance.toLowerCase()}`});
    const execution = await f.client.startSource(program, {format, submissionRef});
    const state = await execution.wait({signal: AbortSignal.timeout(20000)});
    if (state.status !== 'succeeded') t.diagnostic(inspect({state, observations: f.observations},
      {depth: 8, maxStringLength: 3000}));
    assert.equal(state.status, 'succeeded', inspect(state, {depth: 8}));
    const result = execution.result('records');
    assert.deepEqual((await result.describe()).columns, columns);
    assert.deepEqual(await result.all(), expected);
    assert.deepEqual(await result.all(), expected);
    const attached = await f.client.attach(execution.ref);
    assert.deepEqual(await attached.result('records').all(), expected);
    const original = await f.client.startSource(program, {format, submissionRef});
    assert.deepEqual(original.ref, execution.ref);
    assert.deepEqual(await original.result('records').all(), expected);
    assert.deepEqual(f.tls.seen().map(value => value.pathname), [
      '/k/v1/app/form/fields.json', '/k/v1/records.json', '/k/v1/app/form/fields.json',
      '/k/v1/records.json', '/k/v1/app/form/fields.json']);
    assert.equal(f.state.resolutions, 5, 'result and original Run lookup cannot replay provider acquisition');
    await f.client.close();
    assert.equal(f.ledgers.size, 1, 'both reader bindings borrow the same original Run Ledger');
    const [readUsage] = f.ledgers.values();
    assert.ok(readUsage);
    const usage = readUsage();
    assert.equal(ledgerUsageSnapshotHasPendingResources(usage), false, inspect(usage));
    assert(usage.transferredBytes > 0n, 'returning holdings preserves consumed transfer');
    if (entrance !== 'HTTPS') {
      await f.closeHost();
      const restartPath = join(f.root, 'original-host-restart.json');
      await writeFile(restartPath, JSON.stringify({directory: f.directory,
        ref: execution.ref}), {flag: 'wx', mode: 0o600});
      const launched = executeFile(process.execPath,
        ['adapters/connectors/kintone/test/kintone-client-restart.fixture.mjs', restartPath],
        {cwd: new URL('../../../../', import.meta.url), timeout: 10000,
          killSignal: 'SIGTERM', maxBuffer: 1024 * 1024});
      let child;
      try {child = await launched;}
      catch (error) {
        const failure = error as Partial<Record<'stdout' | 'stderr', string>>;
        await Promise.all((['stdout', 'stderr'] as const).map(stream => writeFile(
          join(f.root, `restart-child.${stream}.log`), failure[stream] ?? '',
          {flag: 'wx', mode: 0o600})));
        throw error;
      }
      await Promise.all((['stdout', 'stderr'] as const).map(stream => writeFile(
        join(f.root, `restart-child.${stream}.log`), child[stream],
        {flag: 'wx', mode: 0o600})));
      await writeFile(join(f.root, 'restart-child-result.json'), JSON.stringify({
        pid: launched.child.pid, exitCode: 0, secretResolutions: 0,
        source: 'kintone-client-restart.fixture.mjs'}), {flag: 'wx', mode: 0o600});
      const restored = JSON.parse(child.stdout);
      assert.deepEqual(restored, {sameRun: true, secretResolutions: 0,
        columns, rows: expected});
      assert.equal(f.tls.seen().length, 5, 'a fresh process restores the original capture without Provider replay');
    }
    t.diagnostic(inspect({entrance, format, providerRequests: f.tls.seen().length,
      sameRunLookup: true, repeatedRead: true, usage}));
  });
