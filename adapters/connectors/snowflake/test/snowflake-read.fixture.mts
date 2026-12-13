import {ledgerUsageFieldsFor} from '../../../host-node/fixtures/ledger-usage.mjs';
// Controlled physical boundary: genuine Common contracts, Account authority,
// credential control, SQLite use journal and loopback TLS. No live Snowflake,
// installed release, normal funding profile or Python runtime is claimed.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {generateKeyPairSync, randomUUID} from 'node:crypto';
import {mkdir, mkdtemp, readFile, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import type {IncomingMessage, OutgoingHttpHeaders, ServerResponse} from 'node:http';
import type {AddressInfo} from 'node:net';
import type {Duplex} from 'node:stream';
import type {TestContext} from 'node:test';
import {join} from 'node:path';
import * as runtime from '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {runtimeField} from '../../../host-common/compiler-binding.generated.mjs';
import {checked} from '../../../host-common/runtime-result.mjs';
import {runtimeCore} from '../../../host-common/runtime-core.mjs';
import {rowSourceCheckEnvironment} from '../../../host-node/installed-row-source.mjs';
import {canonicalJson, createLocalAuthorizationGate} from '../../../host-node/local-account-config.mjs';
import {openSqliteCredentialJournal} from '../../../site-node/sqlite-credential-journal.mjs';
import {signRemoteCredentialGrant} from '../../../site-node/remote-credential-signature.mjs';
import {createInstalledCredentialSourceReader} from '../../../host-node/fixtures/installed-source-reader.fixture.mjs';
import {callHttpsCredentialResource, openHttpsCredentialBinding,
  closeHttpsCredentialBinding} from '../../../site-node/https-credential-resource.mjs';
import {prepareSnowflakeManagedRead, SNOWFLAKE_SQL_READ_OPERATION} from '../site/snowflake-sql-read.mjs';
import type {loadInstalledSnowflakeSource} from '../host/installed-snowflake-source.mjs';
import type {createInstalledLoaderParent} from '../../../host-node/fixtures/installed-loader-parent.fixture.mjs';
import type {loadInstalledSource} from '../../../host-node/installed-source.mjs';

type SnowflakeReadOptions = Parameters<typeof prepareSnowflakeManagedRead>[0];
type FixtureRuntime = typeof runtime &
  Parameters<typeof loadInstalledSnowflakeSource>[1]['moon'] &
  Parameters<typeof createInstalledLoaderParent>[0]['moon'] &
  Parameters<typeof loadInstalledSource>[1]['moon'] & {
    clientProgramRowSourcePrepareAcquisition(declaration: unknown, requirement: unknown, query: string, evidence: string): unknown;
    clientProgramRowSourceBorrowResponses(run: unknown, acquisition: unknown): unknown;
    clientProgramRowSourceBindResponseCleanup(borrow: unknown, cleanup: () => boolean): unknown;
    clientProgramRowSourceColumns(acquisition: unknown): readonly string[];
    clientProgramRowSourceConsumeObservationCharge(run: unknown, charge: unknown): unknown;
    clientProgramRowSourceChargePage(run: unknown, bytes: ArrayBufferView): unknown;
  };
const moon = runtime as FixtureRuntime;

type FixtureTestContext = Pick<TestContext, 'after' | 'diagnostic'>;
type AccountOutcome = 'allow' | 'deny';
type SnowflakeRequest = {method: string | undefined; path: string | undefined; headers: IncomingMessage['headers']; body: string};
type SnowflakeResponse = {body: string | Buffer; status?: number; headers?: OutgoingHttpHeaders};
type FixtureState = {requests: SnowflakeRequest[]; sockets: Set<Duplex>; secret: string;
  resolutions: number; currentCalls: number; responseBytes: number;
  onRequest?: (entry: SnowflakeRequest, request: IncomingMessage, response: ServerResponse) => SnowflakeResponse | void | Promise<SnowflakeResponse | void>;
  resolve?: () => unknown; beforeCurrent?: (call: number) => unknown};
type Declared = Parameters<typeof rowSourceCheckEnvironment>[1] & {views: {source_ref: string; view_cid: string; carrier_schema_cid: string}[]};

type AcquisitionSize = Parameters<FixtureRuntime['clientProgramAcquisitionLedger']>[2];

const repo = new URL('../../../../', import.meta.url).pathname;
const read = (name: string) => readFile(join(repo, name), 'utf8');
const cid = (digit: string) => `sha256:${digit.repeat(64)}`;
import {decimal38, readLimits, pending, resultBody, metadataBody} from './snowflake-response.fixture.mjs';
export {decimal38, readLimits, pending, resultBody, metadataBody};

async function originalRowOwner(descriptionBody: Buffer) {
  const responseLimits = moon.clientProgramSnowflakeResponseLimits(4096, 1000,
    16, 16, 256, 128, 4, 3, 3n);
  const descriptionLimits = moon.clientProgramSnowflakeDescriptionLimits(16,
    4096, 4096, 1000, 16);
  const declarationLimits = moon.clientProgramSnowflakeDeclarationLimits(200000,
    20000, 32, 1, 3);
  const description = checked(moon.clientProgramSnowflakeDescribeTable('PRODUCT',
    'USAGE', 'USAGE_30D', [descriptionBody], responseLimits, descriptionLimits));
  const declaration = checked(moon.clientProgramSnowflakeGenerateReadDeclaration(
    description, 'usage_30d', 'snowflake', 'snowflake/0.1', descriptionLimits, declarationLimits));
  const declared = JSON.parse(moon.clientProgramRowSourceDeclarationJson(declaration)) as Declared;
  const environment = rowSourceCheckEnvironment((await read('spec/local-check-environment.json')).trimEnd(), declared);
  const check = moon.clientProgramCheckEnvironment(environment.wire,
    environment.evidenceCid, false, false, true, false, false, false, false);
  assert.ok(check);
  const view = declared.views[0];
  const publication = JSON.stringify({environmentCid: environment.evidenceCid,
    aliases: [{name: 'snowflake.usage_30d', sourceRef: view.source_ref,
      sourceViewContractCid: view.view_cid, schemaContractCid: view.carrier_schema_cid}]});
  // This fixture uses QueryMaterial, which requires a scan-filter-select prefix.
  const outcome = moon.clientProgramPrepareSourceWithParameters(
    'SELECT ACCOUNT_ID, ACTIVE_USERS, TREND FROM snowflake.usage_30d WHERE TRUE',
    'sql', check, publication, undefined, undefined);
  const program = moon.clientProgramPreparationReady(outcome);
  assert.ok(program, `ordinary SQL must prepare the original declared input: ${
    moon.clientProgramPreparationIssueCode(outcome)}`);
  const [registry, aoa, query, evidence] = await Promise.all([
    read('spec/dependencies/aoa-pipeline-registry.json'),
    read('spec/contracts/actql-aoa.json').then(JSON.parse),
    read('spec/contracts/actql-query-acquisition.json'),
    read('spec/contracts/actql-query-process-evidence.json')]);
  const values = JSON.stringify(aoa.execution_contracts['REL.values']);
  const fragment = JSON.stringify(aoa.execution_contracts['ACTQL.expression_fragment/0.1']);
  const ordered = JSON.stringify(aoa.execution_contracts['REL.derive.ordered']);
  // The native preparation accepts the original admitted sequence contracts,
  // not the registry's raw JSON spelling in that nominal argument position.
  const contracts = checked(moon.clientPrepareInstalledSequenceContracts(registry, values, fragment, ordered));
  const requirement = checked(moon.clientProgramPrepareLocalQueryRequirement(
    program, 0, 0, contracts, values, fragment, ordered));
  const acquisition = checked(moon.clientProgramRowSourcePrepareAcquisition(
    declaration, requirement, query, evidence));
  // Explicit test units, not normal product prices. This is the same ledger
  // and original run consumed by the physical driver, never a second root.
  const ledger = checked(moon.clientProgramAcquisitionLedger(1, 1, 8192n as AcquisitionSize,
    100000000n as AcquisitionSize, 100000000n as AcquisitionSize, 0));
  const requestId = randomUUID();
  const run = checked(moon.clientProgramRowSourceStartAccounted(acquisition,
    requestId, () => true, ledger, 8192n as AcquisitionSize, 4096n as AcquisitionSize));
  checked(moon.clientProgramRowSourceBegin(run, 4096, 2, 2, undefined));
  return {acquisition, run, ledger, requestId, requirement,
    originals: {description, declaration, declared, environment, program, responseLimits,
      descriptionLimits, declarationLimits, registry: contracts, values, fragment, ordered},
    usage: () => moon.clientProgramMultiCapturedLedgerUsage(ledger),
    assertNoCapture: () => assert.throws(() => checked(moon.clientProgramRowSourceCapture(run)),
      {code: 'MoonBitHostFailure'}),
    captureRows() {
      checked(moon.clientProgramRowSourceFinish(run));
      checked(moon.clientProgramRowSourceCaptureBegin(run));
      let done = false;
      for (let advance = 0; advance < 1000 && !done; advance += 1) {
        const progress = checked(moon.clientProgramRowSourceCaptureAdvance(run, 1));
        done = runtimeField(progress, 0) === true;
      }
      assert.ok(done, 'the original capture completes within the fixture work bound');
      const captured = checked(moon.clientProgramRowSourceCapture(run));
      const source = checked(moon.clientProgramRowSourceCaptureSource(captured));
      const exported = checked(moon.clientProgramExportSourceCapture(source,
        requirement, 'snowflake-original-row-test'));
      return moon.clientProgramSourceCaptureExportRows(exported);
    },
    close: () => checked(moon.clientProgramRowSourceCloseAccounted(run))};
}

export async function snowflakeFixture(t: FixtureTestContext, {accountOutcome = 'allow',
  descriptionBody = metadataBody(), pollDelayMs = readLimits.pollDelayMs}: {
  accountOutcome?: AccountOutcome; descriptionBody?: Buffer; pollDelayMs?: number;
} = {}) {
  const originalDescription = Buffer.from(descriptionBody);
  const parent = join(repo, '_build/snowflake-read-fixtures');
  await mkdir(parent, {recursive: true});
  const root = await mkdtemp(join(parent, 'original-'));
  execFileSync('openssl', ['req', '-x509', '-newkey', 'rsa:2048', '-nodes',
    '-keyout', 'server.key', '-out', 'server.crt', '-days', '1', '-subj', '/CN=localhost',
    '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'], {cwd: root, stdio: 'ignore'});
  const [key, ca] = await Promise.all([readFile(join(root, 'server.key')),
    readFile(join(root, 'server.crt'))]);
  const state: FixtureState = {requests: [], sockets: new Set(), secret: 'snowflake-fixture-secret',
    resolutions: 0, currentCalls: 0, responseBytes: 0, onRequest: undefined,
    resolve: undefined, beforeCurrent: undefined};
  const server = createServer({key, cert: ca}, async (request, response) => {
    const chunks: Buffer[] = [];
    for await (const chunk of request) chunks.push(chunk);
    const entry = {method: request.method, path: request.url,
      headers: {...request.headers}, body: Buffer.concat(chunks).toString('utf8')};
    state.requests.push(entry);
    try {
      const answer = state.onRequest ? await state.onRequest(entry, request, response)
        : {body: resultBody()};
      if (answer === undefined) return;
      const body = Buffer.from(answer.body);
      state.responseBytes += body.byteLength;
      response.writeHead(answer.status ?? 200, {'content-type': 'application/json',
        ...(answer.headers ?? {})});
      response.end(body);
    } catch (error) { response.destroy(error as Error); }
  });
  server.on('connection', socket => {
    state.sockets.add(socket); socket.once('close', () => state.sockets.delete(socket));
  });
  let row: Awaited<ReturnType<typeof originalRowOwner>>, journal: ReturnType<typeof openSqliteCredentialJournal>;
  t.after(async () => {
    // Retained SQLite/certificates are new owned fixtures; never old Run/DBs.
    row?.close();
    if (row) assert.deepEqual(ledgerUsageFieldsFor(row.usage(), ["reservedTransferBytes","heldBytes","reservedRetentionBytes","reservedExecutionBytes"]), [0n, 0n, 0n, 0n]);
    journal?.close();
    // The peer server's close callback can precede its sockets' close events.
    // Observe those exact events too; do not erase the set or infer peer stop
    // from the client's independently confirmed binding retirement.
    const peerStops = Promise.all([...state.sockets].map(socket =>
      new Promise<boolean>(resolve => socket.once('close', resolve))));
    await new Promise<Error | undefined>(resolve => server.close(resolve));
    await peerStops;
    assert.equal(state.sockets.size, 0);
    t.diagnostic(`Retained Snowflake physical fixture: ${root}`);
  });
  await new Promise<void>((resolve, reject) => {
    server.once('error', reject); server.listen(0, '127.0.0.1', resolve);
  });
  row = await originalRowOwner(originalDescription);
  const control = runtimeCore(moon).remoteCredentialControl;
  const authority = generateKeyPairSync('ed25519');
  journal = openSqliteCredentialJournal(join(root, 'credential-journal'), {
    credentialAuthorities: new Map([['snowflake-fixture', new Map([['key', authority.publicKey]])]])});
  const frame = Object.freeze({acquisition: row.acquisition, run: row.run,
    requestId: row.requestId, runInvocationCid: cid('b'), dispatchRequestCid: cid('c')});
  const scope = Object.freeze({issuerAuthority: 'snowflake-fixture', principal: 'operator',
    namespaceId: 'fixture', environment: 'test', siteKey: 'site', siteGeneration: 1,
    runtimeBundleCid: cid('a'), connectorRegistration: 'snowflake',
    connectorRevision: 'snowflake/0.1', resourceOrigin: `https://127.0.0.1:${(server.address() as AddressInfo).port}`,
    operation: SNOWFLAKE_SQL_READ_OPERATION, runInvocationCid: frame.runInvocationCid,
    taskAttempt: 1, dispatchRequestCid: frame.dispatchRequestCid,
    expiresUnixMilliseconds: BigInt(Date.now() + 60000), maxUses: 8});
  const grant = control.prepare(scope);
  journal.acceptGrant(signRemoteCredentialGrant(grant, control,
    {keyId: 'key', privateKey: authority.privateKey}), control);
  const accountPath = join(root, 'account.json');
  const writeAccount = (outcome: AccountOutcome) => writeFile(accountPath, canonicalJson({
    version: 'actql-execution-account-config/0.1', account_id: 'fixture', entries: [{
      entry_id: 'table-read', outcome, principal: {all: true},
      connection: {any_of: ['snowflake:fixture']}, resource: {any_of: ['usage_30d']},
      operation: {any_of: ['read']}, exclusions: []}]}));
  await writeAccount(accountOutcome);
  const gate = await createLocalAuthorizationGate({accountConfig: accountPath,
    principal: 'operator', context: {principal: 'operator', contextCid: cid('d')}});
  const verifyRead = async () => {
    state.currentCalls++;
    await state.beforeCurrent?.(state.currentCalls);
    const decision = await gate.authorize('acquisition',
      {connection: 'snowflake:fixture', resource: 'usage_30d', operation: 'read'},
      {subjectCid: scope.runInvocationCid});
    if (decision.action !== 'dispatch') throw Object.assign(new Error('ExecutionAuthorizationDenied'),
      {code: 'ExecutionAuthorizationDenied', decision});
  };
  const resolveSecret = async () => {
    state.resolutions++;
    await state.resolve?.();
    return state.secret;
  };
  const options = {moon, limits: Object.freeze({...readLimits, pollDelayMs}),
    authorizationFor: async (sequence: number) => ({grant, scope, useId: `statement-${sequence}`}),
    credential: {control, journal, resolveSecret, ca}, verifyRead};
  const originalAuthorization = Object.freeze({grant, scope});
  async function read(overrides?: Partial<typeof options> & {
    callResource?: typeof callHttpsCredentialResource; signal?: AbortSignal;
  }) {
    const selected = {...options, ...overrides};
    const originalSite = Object.freeze({site: Object.freeze({}),
      referenceCurrent: () => true,
      authorizationPurpose: () => ({kind: 'read'}),
      bindRunAcquisition(_authorization: unknown, current: {observeCurrent(): unknown}) {
        const binding = openHttpsCredentialBinding({...selected.credential, scope,
          maxSecretBytes: selected.limits.maxSecretBytes});
        return Object.freeze({credential: Object.freeze({...selected.credential, binding,
          currentBeforeSend: current.observeCurrent}),
          close: () => closeHttpsCredentialBinding(binding)});
      },
      readChildCredential: (acquisition: ReturnType<typeof originalSite.bindRunAcquisition>) => acquisition.credential,
      callResource: selected.callResource ?? callHttpsCredentialResource});
    const {description, descriptionLimits, responseLimits} = row.originals;
    const factory = createInstalledCredentialSourceReader({capacity: Object.freeze({}),
      originalSite, assertCurrent() {}, maxResponses: selected.limits.maxRequests,
      maxRequestBytes: selected.limits.maxRequestBytes, maxResponseBytes: selected.limits.maxBytes,
      prepareReadSequence(input: SnowflakeReadOptions['input']) {
        return prepareSnowflakeManagedRead({moon: selected.moon, description, descriptionLimits,
          input, limits: selected.limits, responseBound: responseLimits, warehouse: 'ANALYTICS',
          role: 'READER', authenticationType: 'OAUTH'});
      }});
    const borrow = checked(moon.clientProgramRowSourceBorrowResponses(row.run, row.acquisition));
    let reader: ReturnType<typeof factory.prepare> | undefined;
    checked(moon.clientProgramRowSourceBindResponseCleanup(borrow, () => {
      if (reader === undefined) return false;
      reader.requestStop();
      return reader.observe().cleanupConfirmed;
    }));
    reader = factory.prepare(Object.freeze({resource: 'usage_30d',
      columns: moon.clientProgramRowSourceColumns(row.acquisition), preparedRead: frame.requestId,
      ...(selected.signal === undefined ? {} : {signal: selected.signal}),
      originalAuthorization, verifyRead: selected.verifyRead,
      authorizationFor: selected.authorizationFor,
      async authorizeReadChild(_operation: string, index: number) {
        const authorization = await selected.authorizationFor(index);
        return {originalAuthorization, authorization};
      },
      consumePage() {throw new Error('Expected original charged response');},
      consumeObservation: (charge: unknown) => checked(moon.clientProgramRowSourceConsumeObservationCharge(row.run, charge)),
      chargePage: (bytes: ArrayBufferView) => checked(moon.clientProgramRowSourceChargePage(row.run, bytes)),
    }), undefined, undefined, borrow);
    let failed = false, primary: unknown;
    try {return await reader.read();}
    catch (cause) {failed = true; primary = cause; throw cause;}
    finally {
      try {reader.requestStop();}
      catch (cleanupFailure) {
        if (!failed) throw cleanupFailure;
        Object.defineProperty(primary as object, 'cleanupFailure', {value: cleanupFailure});
      }
    }
  }
  return {root, moon, state, row, frame, scope, grant, control, journal, options,
    writeAccount, read};
}
