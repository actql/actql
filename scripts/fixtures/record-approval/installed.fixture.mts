// The ordinary runner requires a verified installation. Its product/runtime
// originals come from that installation; the shared TLS opener below is
// fixture-only and loads no Host, Common or installed product.
import assert from 'node:assert/strict';
import {readFile, writeFile, mkdir, mkdtemp} from 'node:fs/promises';
import {isAbsolute, join} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {generateKeyPairSync} from 'node:crypto';
import type {KeyObject} from 'node:crypto';
import {execFile} from 'node:child_process';
import type {TestContext} from 'node:test';
import {promisify} from 'node:util';
import {openHttpsExchangeFixture} from '../../../adapters/site-node/https-exchange-fixture.mjs';
import {recordApprovalFixtureResultNames} from './host-account.fixture.mjs';
import {recordUpdateFixtureState, recordUpdateReplyLossFaults} from './cases.mjs';
import type {RecordApprovalFixtureState, RecordFixtureKind, RecordMutationFixtureSeed} from './cases.mjs';
import {canonicalJson} from '../configuration-wire.mjs';
import {readAuthoredCase} from './command.mjs';
import {recordApprovalReplyLossExpectation} from './workflow.mjs';
export {recordApprovalReplyLossExpectationFromEnvironment as installedRecordReplyLossExpectation} from './workflow.mjs';

type Decision = 'approved' | 'rejected';
type ExchangeOptions = NonNullable<Parameters<typeof openHttpsExchangeFixture>[1]>;
type Rows = RecordApprovalFixtureState;
type Snapshot = Rows & {
  writes: number;
  requests: readonly {method: string; pathname: string}[];
  failures: readonly unknown[];
};
type Provider = {
  routes: NonNullable<ExchangeOptions['routes']>;
  snapshot: () => Snapshot;
  writeRequest: {method: string; pathname: string; methodOverride?: string | null; bodyIncludes?: string};
};
type OriginalFixture = {
  connectorId: string;
  resource: string;
  alias: string;
  selection: RecordMutationFixtureSeed;
  provider: Provider;
  metadata: Record<string, unknown>;
  source: Record<string, unknown>;
  write: unknown;
};
type FixtureOptions = {
  casePath?: string;
  decision?: Decision;
  faults?: ExchangeOptions['faults'];
  replyLossExpectation?: unknown;
  authorizedResultNames?: readonly string[];
};
type AuthoredFixtureInput = {
  casePath: string;
  selection?: never;
  provider?: never;
  createInstallation(seed: RecordMutationFixtureSeed, kind: RecordFixtureKind): OriginalFixture;
};
type FixtureInput = FixtureOptions & (
  (OriginalFixture & {selection: Parameters<typeof recordUpdateFixtureState>[0]}) | AuthoredFixtureInput);
type SourceView = {
  source_ref: string;
  source_view_contract_cid: string;
  carrier_schema_contract_cid: string;
};
export function installedRecordDecision(env = process.env): Decision {
  const decision = env.ACTQL_RECORD_APPROVAL_DECISION ?? 'approved';
  assert(['approved', 'rejected'].includes(decision), 'Invalid installed record fixture decision');
  return decision as Decision;
}

type HttpCase<Path extends string | undefined> = Readonly<{casePath: Path; authorizedResultNames?: readonly string[]}>;
export function installedRecordHttpCase(defaultCasePath: string, env?: NodeJS.ProcessEnv): HttpCase<string>;
export function installedRecordHttpCase(defaultCasePath?: string, env?: NodeJS.ProcessEnv): HttpCase<string | undefined>;
export function installedRecordHttpCase(defaultCasePath?: string, env = process.env): HttpCase<string | undefined> {
  const path = env.ACTQL_RECORD_APPROVAL_HTTP_CASE;
  assert(path === undefined || typeof path === 'string' && isAbsolute(path), 'Use an absolute authored HTTP case path');
  const wire = env.ACTQL_RECORD_APPROVAL_RESULT_NAMES;
  if (wire === undefined) return {casePath: path ?? defaultCasePath};
  assert(path !== undefined, 'Explicit fixture Result names require an authored HTTP case');
  try {
    assert(typeof wire === 'string' && wire.length <= 4096);
    return {casePath: path, authorizedResultNames: recordApprovalFixtureResultNames(JSON.parse(wire))};
  } catch {
    throw new TypeError('InvalidRecordApprovalFixtureResultNames');
  }
}

const execute = promisify(execFile);
const pem = (key: KeyObject) => key.export({format: 'pem', type: key.type === 'private' ? 'pkcs8' : 'spki'});
type FailureView = {name?: unknown; code?: unknown; message?: unknown} | undefined;
const safe = (error: unknown) => ({name: (error as FailureView)?.name,
  code: (error as FailureView)?.code, message: (error as FailureView)?.message});
const privateFile = {mode: 0o600, flag: 'wx'};

// Same existing transport/fault seam for the ordinary harness and direct TLS
// protocol controls. This helper never classifies a public Run outcome.
export function openRecordApprovalExchange(t: Parameters<typeof openHttpsExchangeFixture>[0], fixture: {
  provider: Pick<Provider, 'routes'>;
  faults?: ExchangeOptions['faults'];
}) {
  return openHttpsExchangeFixture(t, {routes: fixture.provider.routes, faults: fixture.faults ?? []});
}

export function assertRecordApprovalTarget(snapshot: Pick<Rows, 'target'>, expected: Pick<Rows, 'target'>) {
  const target = snapshot.target === null ? null : {id: snapshot.target.id, name: snapshot.target.name};
  assert.deepEqual(target, expected.target, 'Independent provider target state');
}

function assertRecordApprovalControl(snapshot: Pick<Rows, 'control'>, expected: Pick<Rows, 'control'>) {
  const {id, name} = snapshot.control;
  assert.deepEqual({id, name}, expected.control, 'Independent provider control state');
}

export function assertRecordApprovalSourceSchema(view: SourceView, expected: unknown) {
  const observed = {sourceRef: view.source_ref, sourceViewContractCid: view.source_view_contract_cid,
    carrierSchemaContractCid: view.carrier_schema_contract_cid};
  assert.deepEqual(observed, expected, 'Independent provider Source View and schema');
  return observed;
}

// Share the ordinary signed adoption while leaving each provider in control
// of its own HTTP routes and ordered writes.
export async function adoptRecordApprovalSite(
  root: string,
  tls: Pick<Awaited<ReturnType<typeof openRecordApprovalExchange>>, 'origin' | 'caPath'>,
  fixture: Pick<OriginalFixture, 'connectorId' | 'resource' | 'alias' | 'source' | 'metadata' | 'write'> &
    Pick<FixtureOptions, 'authorizedResultNames'>,
  expectedSchema?: unknown,
) {
  const {connectorId, resource, alias} = fixture;
  const stateRoot = join(root, 'host'), credentialRoot = join(root, 'credentials');
  const home = join(root, 'home'), operator = join(home, '.config', 'actql');
  await mkdir(operator, {recursive: true, mode: 0o700});
  let fixtureSourceSchema: ReturnType<typeof assertRecordApprovalSourceSchema> | undefined;
  const local = new URL('./', import.meta.resolve('@actql/local-node'));
  assert(connectorId === 'hubspot' || connectorId === 'kintone');
  const adopter = process.env.ACTQL_TEST_RECORD_APPROVAL_SITE_ADOPTER ?? '';
  assert(isAbsolute(adopter), 'Select the checkout Native adoption fixture');
  const {adoptHttpsSiteForTest}: typeof import('../native-https-site-adoption.mjs') =
    await import(pathToFileURL(adopter).href);
  const credential = generateKeyPairSync('ed25519'), reviewer = generateKeyPairSync('ed25519');
  const principal = 'operator', reviewerId = 'reviewer';
  const issuer = connectorId + '-tls-fixture', attestation = 'key/initial-host-attestation';
  const kintone = connectorId === 'kintone';
  const siteFile = 'site.json', readMetadataFile = 'read-metadata.json';
  const effectMetadataFile = 'effect-metadata.json', effectFile = 'effect.json';
  const sourceFile = 'source.json', issuerFile = 'issuer.json', reviewerFile = 'reviewer.json';
  const sourceDirectory = join(stateRoot, 'source');
  const sourcePath = (file: string) => join(sourceDirectory, file);
  await writeFile(join(root, 'credential.key'), pem(credential.privateKey), privateFile);
  // The SDK supplies an external proof. Its adopted Host must select that
  // same reviewer and verify the public key for the Effect checkpoint.
  const reviewerKey = join(root, 'reviewer.key');
  const reviewerPublicKey = pem(reviewer.publicKey);
  const hostConfiguration = canonicalJson({version: 'actql-host/0.1', signers: {
    [reviewerId]: {principal, key_id: reviewerId, private_key: reviewerKey,
      public_key: './reviewer.pub.pem', checkpoint_kinds: ['effect_set']},
  }});
  await Promise.all([
    writeFile(reviewerKey, pem(reviewer.privateKey), privateFile),
    writeFile(join(operator, 'reviewer.pub.pem'), reviewerPublicKey, privateFile),
    writeFile(join(operator, 'host.json'), hostConfiguration, privateFile),
  ]);
  const site = {version: `actql-installed-${connectorId}-site/0.1`, apiOrigin: tls.origin,
    credentialAuthorityId: issuer, credentialKeyId: 'key',
    credentialPrivateKeyPath: join(root, 'credential.key'), environment: 'test', journalRoot: credentialRoot,
    namespaceId: issuer, siteGeneration: 1, siteKey: issuer,
    tokenEnvironment: 'ACTQL_RECORD_APPROVAL_TLS_FIXTURE_TOKEN', caPath: tls.caPath};
  const metadata = canonicalJson({...fixture.metadata, connectorId, apiOrigin: tls.origin});
  const environment = kintone
    ? await (await import('../../../adapters/connectors/kintone/test/kintone-check-environment.fixture.mjs'))
      .kintoneCheckEnvironment(local, (fixture.write as {kind?: unknown}).kind === 'upsert' ? 'keyed' : 'update')
    : await (await import('../../../adapters/connectors/hubspot/test/hubspot-check-environment.fixture.mjs'))
      .hubSpotCheckEnvironment(local, 'approval');
  const {schema_snapshots: snapshots} = JSON.parse(environment) as {schema_snapshots: SourceView[]};
  const view = snapshots.find(value => value.source_ref === `connector://${connectorId}/${resource}#records`);
  assert(view, 'Select the original provider Source View');
  if (expectedSchema !== undefined) fixtureSourceSchema = assertRecordApprovalSourceSchema(view, expectedSchema);
  const queryAliases = [{name: alias, sourceRef: view.source_ref,
    sourceViewContractCid: view.source_view_contract_cid, schemaContractCid: view.carrier_schema_contract_cid}];
  const profile = {...fixture.source, version: `actql-installed-${connectorId}-source/0.1`,
    connectorId, queryAliases, metadataPath: sourcePath(readMetadataFile), siteProfilePath: sourcePath(siteFile),
    accountConfigurationWire: '{}'};
  const connection = connectorId + ':' + connectorId;
  const resultNames = recordApprovalFixtureResultNames(fixture.authorizedResultNames ?? ['main', 'updates']);
  await adoptHttpsSiteForTest({directory: stateRoot, profile, site, siteFile, environment, principal,
    realization: 'row-source-acquired', sourceConnection: connection,
    resources: kintone ? ['form', resource] : ['account', 'properties', resource], results: resultNames,
    sourceInOperatorConfig: true, initializeSigning: true,
    artifactDirectory: fileURLToPath(new URL('_build/local-runtime', local)),
    adoptionEnvironment: {...process.env, HOME: home},
    // The adopted Source and linked Effect have distinct retained file roles.
    // Both fixture files carry the original metadata bytes for the same Site.
    selectedConfiguration: {[readMetadataFile]: metadata, [effectMetadataFile]: metadata},
    async prepareOperator(directory) {
      assert.equal(directory, sourceDirectory);
      const configPath = sourcePath('config.json'), accountPath = sourcePath('account.json');
      const [config, account] = await Promise.all([configPath, accountPath]
        .map(path => readFile(path, 'utf8').then(JSON.parse)));
      const authorization = (entry_id: string, authorizedConnection: string, target: string,
        operation: string, outcome = 'allow') =>
        ({entry_id, outcome, exclusions: [], principal: {any_of: [principal]},
          connection: {any_of: [authorizedConnection]}, resource: {any_of: [target]}, operation: {any_of: [operation]}});
      account.entries = [...account.entries,
        authorization('effect', connection, resource, 'effect', 'delegate'),
        authorization('write', connection, resource, 'write'),
        authorization('approve', 'cli', 'run', 'resolve'),
        authorization('host-attestation', 'cli', attestation, 'sign'),
        authorization('credential-issuer', 'cli', 'credential/' + issuer, 'issue'),
      ].sort((left, right) => left.entry_id.localeCompare(right.entry_id));
      const accountWire = canonicalJson(account);
      const readWire = {...profile, accountConfigurationWire: accountWire};
      config.native.source.profile_wire = JSON.stringify(readWire);
      const effectSourceWire = JSON.stringify({...readWire, metadataPath: sourcePath(effectMetadataFile)});
      const selection = config.native.local;
      selection.effect_http_installation = {profile_file: effectFile, site_file: siteFile,
        publication_file: effectMetadataFile, issuer_file: issuerFile};
      selection.initial_host_signing = {principal, connection: 'cli', resource: attestation};
      selection.effect_review_readers = [principal];
      selection.reviewer_file = reviewerFile;
      selection.installation_files.push(sourceFile, effectFile, issuerFile, reviewerFile, 'host.json');
      selection.installation_files.sort();
      const effect = {version: `actql-installed-${connectorId}-effect/0.1`, connectorId,
        sourceProfilePath: sourcePath(sourceFile), writes: [fixture.write]};
      const issuerConfig = {version: 'actql-config/0.1', native: {credential_issuer: {
        enabled: true, issuer_authority: issuer, principal, connection: 'cli',
        max_uses: 1, expires_at: '2099-01-01T00:00:00.000Z',
      }}};
      const reviewerConfig = {version: 'actql-config/0.1', native: {effect_reviewer: {
        enabled: true, principal, connection: 'cli', key_id: reviewerId, reviewer_id: reviewerId,
        public_key_pem: reviewerPublicKey,
      }}};
      await Promise.all([
        writeFile(configPath, canonicalJson(config), {mode: 0o600}),
        writeFile(accountPath, accountWire, {mode: 0o600}),
        writeFile(sourcePath(sourceFile), effectSourceWire, privateFile),
        writeFile(sourcePath(effectFile), canonicalJson(effect), privateFile),
        writeFile(sourcePath(issuerFile), canonicalJson(issuerConfig), privateFile),
        writeFile(sourcePath(reviewerFile), canonicalJson(reviewerConfig), privateFile),
        writeFile(sourcePath('host.json'), hostConfiguration, privateFile),
      ]);
    }});
  return {home, stateRoot, credentialRoot, fixtureSourceSchema};
}

export async function runInstalledRecordApprovalFixture(t: Pick<TestContext, 'diagnostic'>, input: FixtureInput) {
  const authored = input.casePath === undefined ? undefined : await readAuthoredCase(input.casePath);
  const authoredFixture = authored?.fixture;
  let fixture = input as FixtureOptions & OriginalFixture;
  if (authoredFixture !== undefined) {
    assert(authored !== undefined && !('effects' in authored.review), 'Select a single-record provider seed');
    assert.equal(typeof (input as AuthoredFixtureInput).createInstallation,
      'function', 'Select an original provider fixture adapter');
    assert(input.selection === undefined && input.provider === undefined, 'Select one original provider seed');
    const kind = authored.review.kind ?? 'update';
    fixture = {...input, ...(input as AuthoredFixtureInput).createInstallation(authoredFixture.seed, kind)};
    assert.equal((fixture.write as {kind?: unknown} | undefined)?.kind ?? 'update', kind,
      'The provider admits the original authored effect kind');
  }
  const {connectorId, selection, provider, decision = 'approved'} = fixture;
  assert(['approved', 'rejected'].includes(decision));
  const rejecting = decision === 'rejected';
  const expected = authoredFixture?.expected ?? recordUpdateFixtureState(selection as Parameters<typeof recordUpdateFixtureState>[0]);
  if (authoredFixture !== undefined) {
    const original = provider.snapshot();
    assertRecordApprovalTarget(original, expected.before);
    assertRecordApprovalControl(original, expected.before);
  }
  const faults = authoredFixture?.faults;
  if (faults !== undefined) {
    assert(fixture.replyLossExpectation === undefined && fixture.faults === undefined, 'Select one original fixture fault schedule');
  }
  const loss = recordApprovalReplyLossExpectation(faults === undefined ? fixture.replyLossExpectation : faults[0]?.expected);
  assert(!rejecting || (loss === undefined && fixture.faults === undefined), 'The rejection case selects only the ordinary provider');
  if (loss !== undefined) assert.equal(fixture.faults, undefined, 'Select one original reply-loss fault only');
  assert.equal(process.env.ACTQL_TEST_PRESERVE_SCRATCH, '1', 'Preserve original state on every outcome');
  const parent = join(process.cwd(), connectorId + '-approval-original-roots');
  await mkdir(parent, {recursive: true});
  const root = await mkdtemp(join(parent, 'approval-'));
  t.diagnostic(`Retained ${connectorId} approval original root: ${root}`);
  const phases: Record<string, unknown>[] = [], cleanup: unknown[] = [], parentState = {};
  let tls: Awaited<ReturnType<typeof openRecordApprovalExchange>> | undefined, parentClosed = false, failed = false, primary: unknown;
  try {
    tls = await openRecordApprovalExchange(undefined, loss === undefined ? fixture
      : {...fixture, faults: recordUpdateReplyLossFaults(provider)});
    const {home, stateRoot, credentialRoot, fixtureSourceSchema} =
      await adoptRecordApprovalSite(root, tls, fixture, authoredFixture?.schema);
    parentClosed = true;
    assert.equal(tls.seen().length, 0);
    const configuration = join(root, 'configuration.json');
    const casePath = 'case.json';
    if (authored !== undefined) await writeFile(join(root, casePath), JSON.stringify(authored), privateFile);
    await writeFile(configuration, JSON.stringify({connect: {mode: 'local', owner: 'local', durability: 'durable',
      installation: {directory: stateRoot}},
      ...(authored === undefined ? {selection} : {casePath}), operatorModulePath: 'operator.mjs',
      ...(rejecting ? {decision} : {}),
      signer: {keyId: 'reviewer', reviewerId: 'reviewer', privateKeyPath: 'reviewer.key'}}), privateFile);
    await writeFile(join(root, 'operator.mjs'),
      "export const configureConnection = options => ({...options, installation: {...options.installation,\n" +
      "  resolveSourceSecret: () => 'loopback-only-record-approval-token', resolveEffectSecret: () => 'loopback-only-record-approval-token'}});\n",
      privateFile);
    const env: NodeJS.ProcessEnv = {...process.env, HOME: home, NODE_OPTIONS: '', NODE_PATH: ''};
    for (const key of ['ACTQL_LOCAL_SOURCE_PROFILE', 'ACTQL_LOCAL_EFFECT_PROFILE',
      'ACTQL_RECORD_APPROVAL_DECISION']) delete env[key];
    delete env.ACTQL_RECORD_APPROVAL_REPLY_LOSS_EXPECTATION;
    delete env.ACTQL_RECORD_APPROVAL_SOURCE_SCHEMA;
    if (loss !== undefined) env.ACTQL_RECORD_APPROVAL_REPLY_LOSS_EXPECTATION = JSON.stringify(loss);
    if (fixtureSourceSchema !== undefined) env.ACTQL_RECORD_APPROVAL_SOURCE_SCHEMA = JSON.stringify(fixtureSourceSchema);
    for (const phase of ['capture', rejecting ? 'reject' : 'approve', 'recover']) {
      const before = provider.snapshot(), startedAt = new Date().toISOString();
      const args = [fileURLToPath(new URL('./installed-child.mjs', import.meta.url)),
        connectorId, phase, configuration, join(root, 'receipt'), stateRoot, credentialRoot];
      let result;
      try {
        result = await execute(process.execPath, args,
          {cwd: process.cwd(), env, encoding: 'utf8', timeout: 30000, maxBuffer: 8 * 1024 ** 2});
      } catch (error) {
        await writeFile(join(root, phase + '.stdout'), (error as {stdout?: string}).stdout ?? '', privateFile);
        await writeFile(join(root, phase + '.stderr'), (error as {stderr?: string}).stderr ?? '', privateFile);
        throw error;
      }
      await writeFile(join(root, phase + '.stdout'), result.stdout, privateFile);
      await writeFile(join(root, phase + '.stderr'), result.stderr, privateFile);
      const outcome = JSON.parse(result.stdout);
      assert.equal(outcome.status, 'passed');
      assert.equal(outcome.decision, rejecting ? decision : undefined);
      assert.deepEqual(outcome.replyLossExpectation, loss, 'The child retains the exact selected fixture expectation');
      assert.equal(outcome.publicClientClose, 'returned');
      assert.deepEqual(outcome.descriptors.before.openPaths, []);
      assert.deepEqual(outcome.descriptors.after.openPaths, []);
      const after = provider.snapshot();
      assert.deepEqual(after.control, before.control);
      const writesExpected = rejecting || phase === 'capture' ? 0 : 1;
      assert.equal(after.writes, writesExpected);
      const expectedState = writesExpected === 0 ? expected.before : expected.after;
      assertRecordApprovalTarget(after, expectedState);
      assertRecordApprovalControl(after, expectedState);
      if (rejecting) assert.deepEqual(after.target, before.target, 'A rejected checkpoint preserves the entire target and revision');
      if (phase === 'recover' && loss === undefined) assert.equal(after.requests.length, before.requests.length,
        'Saved first sends no provider request');
      if (loss !== undefined) {
        assert.equal(tls.remainingFaults(), phase === 'capture' ? 1 : 0);
      }
      const {method, pathname, methodOverride, bodyIncludes} = provider.writeRequest;
      const writeCount: number = tls.seen().filter(request => request.method === method && request.pathname === pathname &&
        (methodOverride === undefined || (request.headers['x-http-method-override'] ?? null) === methodOverride) &&
        (bodyIncludes === undefined || request.body.includes(bodyIncludes))).length;
      assert.equal(writeCount, writesExpected, 'Count every selected write request, including refused attempts');
      phases.push({phase, startedAt, endedAt: new Date().toISOString(), ...outcome,
        requestsBefore: before.requests.length, requestsAfter: after.requests.length, writes: after.writes});
    }
  } catch (error) {failed = true; primary = error;}
  finally {
    if (tls) try {await tls.close();} catch (error) {cleanup.push(error);}
    const snapshot = provider.snapshot();
    const summary = {qualification: rejecting
      ? 'Owned TLS rejection: one original resolution, unchanged provider state and separate-process lookup'
      : loss === undefined
      ? 'Owned TLS functional consumer of the selected installed cohort; no real provider authentication, performance or physical cleanup ACK claim'
      : 'Owned TLS applied-write reply-loss consumer: original public outcome and separate-process same-Run lookup only; expected Unknown is not success, Result, physical stop or cleanup ACK',
      ...(rejecting ? {decision} : {}),
      ...(loss === undefined ? {} : {replyLossExpectation: loss, remainingFaults: tls?.remainingFaults()}),
      passed: !failed && cleanup.length === 0 && snapshot.failures.length === 0, phases, provider: snapshot,
      publicFailure: failed ? safe(primary) : null, cleanup: cleanup.map(safe), bootstrapClosed: parentClosed};
    await writeFile(join(root, 'summary.json'), JSON.stringify(summary, null, 2) + '\n', privateFile);
  }
  if (failed && cleanup.length) throw new AggregateError([primary, ...cleanup],
    'RecordApprovalFixtureCleanupUnconfirmed', {cause: primary});
  if (failed) throw primary;
  assert.deepEqual(cleanup, [], 'Original fixture cleanup remains owned');
  assert.deepEqual(provider.snapshot().failures, [], 'No rejected provider route may be hidden by later success');
}
