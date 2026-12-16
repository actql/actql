// The installed Remote Host with Run-acceptance protection, driven through
// the public Client over HTTPS: allow, deny and missing configuration,
// immediate Host answers, and approval and recovery of admitted Runs.
// The packed, multi-process acceptance is
// scripts/test-packed-client-checkpoint.mjs.
import assert from 'node:assert/strict';
import {execFileSync, spawnSync} from 'node:child_process';
import {nodeTestArguments} from '../../scripts/test-execution.mjs';
import {observeEffectInput} from '../../scripts/fixtures/observe-effect-input-retirement.mjs';
import {assertPartialEffectSeedExit} from './fixtures/effect-crash-evidence.mjs';
import {referenceEffectManagedFixture} from './fixtures/reference-effect-managed.fixture.mjs';
import {unusedNotionFixture} from './fixtures/unused-notion-source.fixture.mjs';
import {createHash, createPrivateKey, createPublicKey, generateKeyPairSync, sign} from 'node:crypto';
import fsPromises, {access, copyFile, lstat, mkdir, mkdtemp, readFile, readdir, realpath, rm, writeFile} from
  'node:fs/promises';
import {readFileSync, writeFileSync} from 'node:fs';
import {createServer} from 'node:https';
import {createRequire} from 'node:module';
import {DatabaseSync} from 'node:sqlite';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {userInfo} from 'node:os';
import {dirname, join} from 'node:path';
import test, {after} from 'node:test';
import {fileURLToPath} from 'node:url';
import {types as utilTypes} from 'node:util';
import {errorMonitor} from 'node:events';
import {connect, getSubmissionOutcome, getSubmissionAttempt} from '../../packages/sdk/index.mjs';
import {reviewBytesMatchCid, signedAnswer} from '../../packages/sdk/checkpoints.mjs';
import {resumeControlOperationRef} from '../../packages/client-wire/index.mjs';
import {connectEmbeddedLocal, openInstalledRemoteHttpHost} from './embedded-local.mjs';
import {createInstalledEffectSite} from './installed-effect-site.mjs';
import {createHostObservationConnection} from '../host-common/observation.mjs';
import {checked} from '../host-common/runtime-result.mjs';
import {withFixtureConnector} from
  '../host-common/connector-manifest.fixture.mjs';
import {canonicalJson} from './local-account-config.mjs';
import {exercisePublicQueryInput} from '../../scripts/fixtures/public-query-input.mjs';
import {assertNoLegacyModelDatabases} from '../../scripts/fixtures/model-resource-cut.fixture.mjs';
import {registerSqliteOpenRecorder, sqliteOpens} from './fixtures/sqlite-open-record.fixture.mjs';
import {submittedRequestId} from './fixtures/submitted-request-id.mjs';
import {observeSourceRequestJournal} from './fixtures/source-request-journal-observation.mjs';
import {loadTwoSourceFixtures, installTwoSourceFixtures, observeTwoSourceProvider}
  from '../../scripts/fixtures/two-source-public-query.mjs';
import {localSqliteCombinedFormat} from '../store-local/local-sqlite-format.generated.mjs';
import {observeConfiguredSourceJournal} from './fixtures/configured-source-journal.fixture.mjs';
import {tableCatalogFixture} from './fixtures/table-catalog-public.fixture.mjs';

const repository = fileURLToPath(new URL('../../', import.meta.url));
const scratch = join(repository, '_build', 'remote-checkpoint-host');
await mkdir(scratch, {recursive: true});
const tlsRoot = await mkdtemp(join(scratch, 'tls-'));
execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
  '-keyout', 'remote.key', '-out', 'remote.crt', '-days', '1',
  '-subj', '/CN=localhost',
  '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'],
{cwd: tlsRoot, stdio: 'ignore'});
const tlsKey = await readFile(join(tlsRoot, 'remote.key'));
const tlsCertificate = await readFile(join(tlsRoot, 'remote.crt'));
setDefaultCACertificates([...getCACertificates('default'),
  tlsCertificate.toString('utf8')]);
after(() => rm(tlsRoot, {recursive: true, force: true}));
const document = await readFile(join(repository,
  'packages/sdk/fixtures/values.json'), 'utf8');
const readDocument = await readFile(join(repository,
  'adapters/connectors/duckdb/node/examples/program.json'), 'utf8');
const duckdb = createRequire(join(repository,
  'adapters/connectors/duckdb/node/package.json'))('@duckdb/node-api');
const {DuckDBInstance, DuckDBPreparedStatement} = duckdb;
const contentCid = value => `sha256:${createHash('sha256')
  .update(canonicalJson(value)).digest('hex')}`;
const withoutCid = (value, key) => {
  const body = {...value};
  delete body[key];
  return contentCid(body);
};
async function installedReadFixture(directory, outcome = 'allow') {
  const database = join(directory, 'records.duckdb');
  const instance = await DuckDBInstance.create(database);
  const connection = await instance.connect();
  try {
    await connection.run('CREATE TABLE records(id DOUBLE, amount DOUBLE)');
    await connection.run('INSERT INTO records VALUES (3,30),(1,NULL),' +
      '(2,20),(3,30)');
  } finally {
    connection.closeSync();
    instance.closeSync();
  }
  const environment = JSON.parse(await readFile(join(repository,
    'adapters/host-node/fixtures/query-amount-environment.json'), 'utf8'));
  const base = JSON.parse(await readFile(join(repository,
    'spec/local-check-environment.json'), 'utf8'));
  environment.host_policy_profile = base.host_policy_profile;
  environment.evidence_bundle_cid = withoutCid(environment,
    'evidence_bundle_cid');
  const profilePath = join(directory, 'source-profile.json');
  await writeFile(profilePath, JSON.stringify({
    acquisitionPlanning: {policy: 'priority', priority: ['nativeQuery', 'broadQuery']},
    version: 'actql-installed-duckdb-source/0.1', database,
    schema: 'main', table: 'records',
    sourceRef: 'connector://crm/main/r#v',
    checkEnvironmentWire: canonicalJson(environment),
    accountConfigurationWire: canonicalJson({
      version: 'actql-execution-account-config/0.1',
      account_id: 'coinstalled-read-account',
      entries: [{entry_id: 'read', outcome,
        principal: {all: true}, connection: {all: true},
        resource: {all: true}, operation: {any_of: ['read']},
        exclusions: []}],
    }),
  }));
  return profilePath;
}

test('public HTTP source text uses the installed alias and existing Run owner', async t => {
  const directory = await mkdtemp(join(scratch, 'source-text-'));
  const profilePath = await installedReadFixture(directory);
  const profile = JSON.parse(await readFile(profilePath, 'utf8'));
  const environment = JSON.parse(profile.checkEnvironmentWire);
  const view = environment.source_views[0];
  profile.queryAliases = [{name: 'records', sourceRef: profile.sourceRef,
    sourceViewContractCid: view.contract_cid,
    schemaContractCid: view.output.schema.cid}];
  await writeFile(profilePath, JSON.stringify(profile));
  const authorization = protectedHost('allow');
  const account = JSON.parse(authorization.accountConfiguration);
  account.entries.find(entry => entry.entry_id === 'run-acceptance')
    .resource.any_of = ['duckdb-acquired'];
  account.entries.find(entry => entry.entry_id === 'owner-read')
    .resource.any_of = ['result/main', 'run'];
  authorization.accountConfiguration = canonicalJson(account);
  const journal = observeSourceRequestJournal(t, join(directory, 'state'));
  const host = await remoteHost(t, authorization,
    {directory, sourceProfilePath: profilePath,
      hostCapacityPolicy: environment.host_policy_profile.capacity}).catch(error => {
      t.diagnostic(String(error.cause?.stack ?? error));
      throw error;
    });
  t.after(async () => { await host.close(); await rm(directory, {recursive: true, force: true}); });
  // Count actual native query execution, not a best-effort diagnostic or
  // dispatch reservation. This also catches any extra DuckDB computation.
  let sourceIo = 0;
  const stream = DuckDBPreparedStatement.prototype.stream;
  t.mock.method(DuckDBPreparedStatement.prototype, 'stream', function(...args) {
    sourceIo++;
    return Reflect.apply(stream, this, args);
  });
  const observe = () => ({sourceIo, acceptedRuns: journal.counts().runs});
  await exercisePublicQueryInput(connect, host.options('owner-token'),
    {requestPrefix: 'source', observe, primaryResultName: 'main'});
  assert.equal(observe().acceptedRuns, 5);
  assert.ok(sourceIo >= 5, 'successful queries must exercise the I/O probe');
});
async function effectFixture({twoMembers = false} = {}) {
  const environment = JSON.parse(await readFile(join(repository,
    'packages/sdk/fixtures/values.environment.json'), 'utf8'));
  const base = JSON.parse(await readFile(join(repository,
    'spec/local-check-environment.json'), 'utf8'));
  // Author this new Effect publication against the same complete Host policy
  // as its Source before hashing/installing it; older fixture bytes stay fixed.
  environment.host_policy_profile = structuredClone(base.host_policy_profile);
  const target = 'connector://crm/account';
  const schema = {additional_properties: false, fields: {
    Id: {nullable: false, type: 'number'},
    Name: {nullable: true, type: 'number'},
  }, nullable: false, type: 'object'};
  const mapping = {connector_manifest_cid: withFixtureConnector(environment,
    target), conversions: [], mapping_contract_cid: '',
    mapping_ref: 'mapping:crm.account.v1', minimum_approval: 'none',
    permission_rules: [{effect_kind: 'update', permissions: ['scope:update'],
      selector_class: 'id', write_fields: ['Name']}],
    primary_identity: 'Id', required_fields: [], required_permissions: [],
    resource_identity_cid: contentCid({resource: target}),
    row_mapping: {Name: {field: 'id', null_behavior: 'reject'}},
    schema: 'actql.mapping_contract/0.1', target_ref: target,
    target_schema: schema, target_schema_identity: contentCid(schema),
    version: 'fixture-v1', writable_fields: ['Name']};
  mapping.mapping_contract_cid = withoutCid(mapping,
    'mapping_contract_cid');
  const secondTarget = 'connector://crm/secondary';
  const secondMapping = twoMembers ? {...mapping,
    connector_manifest_cid: withFixtureConnector(environment, secondTarget),
    mapping_ref: 'mapping:crm.secondary.v1',
    resource_identity_cid: contentCid({resource: secondTarget}),
    target_ref: secondTarget, mapping_contract_cid: ''} : undefined;
  if (secondMapping !== undefined) {
    secondMapping.mapping_contract_cid = withoutCid(secondMapping,
      'mapping_contract_cid');
  }
  environment.mapping_contracts = secondMapping === undefined
    ? [mapping] : [mapping, secondMapping];
  environment.evidence_bundle_cid = withoutCid(environment,
    'evidence_bundle_cid');
  const program = JSON.parse(document);
  program.stages[0].effects = {save: {update: {target,
    mapping: mapping.mapping_ref, from: {result: 'rows'}, id: 'id',
    set: {Name: {field: 'id'}}}}};
  if (secondMapping !== undefined) {
    program.stages[0].effects.save_again = {update: {
      target: secondTarget, mapping: secondMapping.mapping_ref,
      from: {result: 'rows'}, id: 'id',
      set: {Name: {field: 'id'}}}};
  }
  return {document: canonicalJson(program), effectIds: Object.keys(program.stages[0].effects), mappingCid:
    mapping.mapping_contract_cid,
    mappingCids: environment.mapping_contracts.map(value =>
      value.mapping_contract_cid),
    environmentWire: canonicalJson(environment)};
}
const owner = userInfo().username;
const crashFixtureKeys = process.env.ACTQL_TEST_HOST_CRASH_KEYS === undefined
  ? undefined : JSON.parse(await readFile(process.env.ACTQL_TEST_HOST_CRASH_KEYS, 'utf8'));
const fixtureKeyPair = name => {
  if (crashFixtureKeys === undefined) return generateKeyPairSync('ed25519');
  const privateKey = createPrivateKey(crashFixtureKeys[name]);
  return {privateKey, publicKey: createPublicKey(privateKey)};
};
const reviewerKeys = fixtureKeyPair('reviewer');
const hostKeys = fixtureKeyPair('host');
const pem = key => key.export({type: key.type === 'private' ? 'pkcs8'
  : 'spki', format: 'pem'});

export function runAcceptanceConfiguration(outcome, {siteKey =
  'actql-remote-host'} = {}) {
  return canonicalJson({
    version: 'actql-execution-account-config/0.1',
    account_id: 'remote-account',
    entries: [{entry_id: 'owner-read', outcome: 'allow',
      principal: {any_of: [owner]}, connection: {any_of: [siteKey]},
      resource: {any_of: ['result/answer', 'run']}, operation: {any_of: ['read']}, exclusions: []},
    {entry_id: 'run-acceptance', outcome,
      principal: {all: true}, connection: {any_of: [siteKey]},
      resource: {any_of: ['source-free-values']},
      operation: {any_of: ['write']}, exclusions: []}],
  });
}

function effectCommitConfiguration(targetRead = 'allow', commit = 'delegate', resultNames = ['answer']) {
  return canonicalJson({version: 'actql-execution-account-config/0.1',
    account_id: 'remote-effect-account', entries: [
      {entry_id: 'effect-commit', outcome: commit,
        principal: {all: true}, connection: {any_of: ['reference']},
        resource: {any_of: ['records']},
        operation: {any_of: ['effect']}, exclusions: []},
      {entry_id: 'run-acceptance', outcome: 'allow',
        principal: {all: true},
        connection: {any_of: ['actql-remote-host']},
        resource: {any_of: ['source-free-values']},
        operation: {any_of: ['write']}, exclusions: []},
      {entry_id: 'target-read', outcome: targetRead,
        principal: {all: true}, connection: {any_of: ['reference']},
        resource: {any_of: ['records']},
        operation: {any_of: ['read']}, exclusions: []},
      {entry_id: 'terminal-owner-read', outcome: 'allow',
        principal: {any_of: [owner]}, connection: {any_of: ['actql-remote-host']},
        resource: {any_of: [...resultNames.map(name => `result/${name}`), 'run']},
        operation: {any_of: ['read']}, exclusions: []},
    ]});
}

const tokens = new Map([['owner-token', owner],
  ['reviewer-token', 'reviewer-principal'],
  ['reader-token', 'reader-principal'],
  ['stranger-token', 'stranger-principal']]);


// Fixture server shutdown does not acknowledge its Host's physical cleanup.
// Retain the same Host after refusal and join overlapping calls to its flight.
function remoteHostClose(server, selectHost) {
  let serverClosed = false, closed = false, flight, selectedHost;
  return () => {
    if (closed) return Promise.resolve();
    // Historical seeding replaces the fixture Host before teardown begins.
    // Select once, then keep that exact owner through pending close retries.
    selectedHost ??= selectHost();
    flight ??= (async () => {
      if (!serverClosed) {
        server.closeAllConnections?.();
        await new Promise(resolve => server.close(resolve));
        serverClosed = true;
      }
      const result = await selectedHost.close();
      closed = true;
      return result;
    })().finally(() => {flight = undefined;});
    return flight;
  };
}

// Closed diagnostic DATA from the original close carrier, never its payload,
// message, stack, references or replacement cleanup owner.
function firstHostCloseFailureDiagnostic(error) {
  const owners = new Set(['stop', 'drain', 'retire', 'checkpoint', 'journal',
    'source', 'effect', 'store', 'publicationOwnership', 'ownerViews',
    'diagnostic', 'observation', 'initialControl', 'finalize']);
  const codes = new Set(['InstalledHostCleanupPending', 'PublicationStoreCleanupPending',
    'ClientDispatchCleanupPending', 'InstalledHostJournalCleanupPending',
    'InstalledHostPublicationOwnershipCleanupPending', 'EffectCaptureCleanupPending',
    'InstalledEffectConstructionCleanupPending']);
  const own = (value, key) => {
    if (value === null || typeof value !== 'object' || utilTypes.isProxy(value)) return undefined;
    const field = Object.getOwnPropertyDescriptor(value, key);
    return field && Object.hasOwn(field, 'value') ? field.value : undefined;
  };
  const closed = (value, allowed) => allowed.has(value) ? value : 'unrecognized';
  const bounded = (value, project) => Array.isArray(value) && !utilTypes.isProxy(value)
    ? Array.from({length: Math.min(value.length, 16)}, (_, index) => project(own(value, String(index))))
    : null;
  const storeResources = error => {
    const detail = own(error, 'cleanupDiagnostic');
    if (own(detail, 'kind') !== 'publication-store-close') return undefined;
    const resources = own(detail, 'resources');
    const names = ['physicalRemovalOriginals', 'physicalRemovalAcquisitions',
      'clockObservations', 'reservedObjects', 'preparedObjects', 'preparedSchemas',
      'reclaimableCustodies', 'resultDeletions', 'metadataDeletions',
      'uncommittedMetadataCleanups', 'physicalHoldingDeletions', 'resultReaders',
      'physicalHoldingReaders', 'modelStorageBindingReaders',
      'installationPublicationStorageBindingReaders', 'semanticReaders', 'physicalRecordWriters'];
    return names.flatMap(name => {
      const count = own(resources, name);
      return Number.isSafeInteger(count) && count > 0 ? [{resource: name, count}] : [];
    });
  };
  let pendingOwners = null;
  try {
    const original = own(error, 'cleanupHandle'), status = own(original, 'status');
    if (typeof status === 'function') pendingOwners = bounded(
      own(Reflect.apply(status, original, []), 'pending'), name => closed(name, owners));
  } catch { /* Unavailable diagnostics never replace the original close failure. */ }
  return {phase: 'original_host_first_close_failure',
    code: closed(own(error, 'code'), codes),
    cleanupPending: own(error, 'cleanupPending') === true,
    storeCleanupPending: own(error, 'storeCleanupPending') === true,
    cleanupErrors: bounded(own(error, 'cleanupErrors'), entry => {
      const owner = own(entry, 'owner'), failure = own(entry, 'error');
      const resources = owner === 'store' ? storeResources(failure) : undefined;
      return {owner: closed(owner, owners), code: closed(own(failure, 'code'), codes),
        ...(resources === undefined ? {} : {storeResources: resources})};
    }), pendingOwners};
}

async function closeRetainedStoreFixtureHost(host, t,
  {observeFirstClose = false, requireFirstClose = false} = {}) {
  try { return await host.close(); }
  catch (original) {
    const diagnostic = value => {
      try { t.diagnostic(JSON.stringify(value)); }
      catch { /* Diagnostics cannot replace the original close failure. */ }
    };
    if (observeFirstClose) {
      try { diagnostic(firstHostCloseFailureDiagnostic(original)); }
      catch { /* Unavailable projection cannot replace the original failure. */ }
    }
    const pendingStore = error => error?.code === 'InstalledHostCleanupPending' &&
      error.cleanupPending === true && error.storeCleanupPending === true &&
      Array.isArray(error.cleanupErrors) && error.cleanupErrors.length === 1 &&
      error.cleanupErrors[0].owner === 'store' &&
      error.cleanupErrors[0].error?.code === 'PublicationStoreCleanupPending';
    if (!pendingStore(original)) throw original;
    diagnostic({phase: 'original_host_close_pending',
      owner: 'store', code: 'PublicationStoreCleanupPending'});
    // Continue only this retained Store cleanup, never reopen or resend.
    const cleanup = original.cleanupHandle;
    try {
      assert.equal(typeof cleanup?.retry, 'function');
      assert.equal(typeof cleanup?.status, 'function');
      await waitFor(async () => {
        try { await cleanup.retry(); }
        catch (error) {
          if (!pendingStore(error)) throw error;
          return undefined;
        }
        return cleanup.status().pending.length === 0;
      });
      assert.deepEqual(cleanup.status().pending, []);
      diagnostic({phase: 'original_host_close_confirmed', pendingOwners: []});
    } catch (cause) {
      if (requireFirstClose) throw original;
      // Keep the first refusal if its SAME owner cannot confirm cleanup.
      throw new AggregateError([original, cause], 'OriginalHostCleanupUnconfirmed',
        {cause: original});
    }
    // This named acceptance requires its ordinary first close to succeed.
    // Eventual SAME-owner cleanup is hygiene, not a replacement positive.
    if (requireFirstClose) throw original;
  }
}

test('Remote Host fixture retains its same close owner after refusal and joins one flight', async t => {
  const child = Object.assign(new Error('PublicationStoreCleanupPending'), {code: 'PublicationStoreCleanupPending'});
  let released = false, retries = 0, privateReads = 0;
  Object.defineProperty(child, 'privatePayload', {get() {privateReads++; throw new Error('PRIVATE');}});
  const cleanup = Object.freeze({
    status() {return {pending: released ? [] : ['store']};},
    async retry() {
      assert.equal(this, cleanup, 'retry must retain its original cleanup receiver');
      if (++retries === 1) throw original;
      released = true;
    },
  });
  const original = Object.freeze(Object.assign(new AggregateError([child], 'InstalledHostCleanupPending'), {
    code: 'InstalledHostCleanupPending', cleanupPending: true, storeCleanupPending: true,
    cleanupErrors: [{owner: 'store', error: child}], cleanupHandle: cleanup,
  }));
  const confirmed = Object.freeze({pendingRetention: []});
  let servers = 0, connections = 0, closes = 0;
  const close = remoteHostClose({
    closeAllConnections() {connections++;},
    close(done) {servers++; queueMicrotask(done);},
  }, () => ({async close() {closes++; if (!released) throw original; return confirmed;}}));
  const first = close();
  assert.equal(close(), first, 'overlapping close must join the original flight');
  await assert.rejects(first, error => error === original);
  assert.deepEqual(cleanup.status().pending, ['store']);
  const observations = [];
  await closeRetainedStoreFixtureHost({close}, {diagnostic(value) {
    observations.push(JSON.parse(value)); t.diagnostic(value);
  }}, {observeFirstClose: true});
  assert.deepEqual(observations[0], {phase: 'original_host_first_close_failure',
    code: 'InstalledHostCleanupPending', cleanupPending: true, storeCleanupPending: true,
    cleanupErrors: [{owner: 'store', code: 'PublicationStoreCleanupPending'}], pendingOwners: ['store']});
  child.cleanupDiagnostic = Object.freeze({kind: 'publication-store-close',
    resources: Object.freeze({semanticReaders: 2, reservedObjects: 0,
      physicalRecordWriters: -1, privatePayload: 'PRIVATE'})});
  assert.deepEqual(firstHostCloseFailureDiagnostic(original).cleanupErrors,
    [{owner: 'store', code: 'PublicationStoreCleanupPending',
      storeResources: [{resource: 'semanticReaders', count: 2}]}]);
  delete child.cleanupDiagnostic;
  assert.equal(privateReads, 0);
  assert(!JSON.stringify(observations).includes('PRIVATE'));
  assert.deepEqual(firstHostCloseFailureDiagnostic({code: 'private-run-id',
    cleanupErrors: [{owner: 'private-key', error: {code: 'private-payload'}}]}), {
    phase: 'original_host_first_close_failure', code: 'unrecognized', cleanupPending: false,
    storeCleanupPending: false, cleanupErrors: [{owner: 'unrecognized', code: 'unrecognized'}], pendingOwners: null});
  assert.equal(retries, 2, 'pending retries must continue the same original handle to its ACK');
  assert.equal(original.cleanupHandle, cleanup);
  assert.equal(original.errors[0], child);
  assert.deepEqual(cleanup.status().pending, []);
  assert.equal(await close(), confirmed, 'Host cleanup must remain callable after the first refusal');
  await close();
  assert.equal(closes, 3, 'a confirmed Host must not close twice');
  assert.equal(servers, 1);
  assert.equal(connections, 1);

  const foreign = Object.assign(new Error('InstalledHostCleanupPending'), {
    ...original, cleanupErrors: [{owner: 'source', error: child}],
  });
  await assert.rejects(closeRetainedStoreFixtureHost({async close() {throw foreign;}},
    {diagnostic() {throw new Error('DiagnosticUnavailable');}}, {observeFirstClose: true}), error => error === foreign);
  assert.equal(retries, 2, 'a different owner must never enter the Store continuation');
  for (const unavailableDiagnostic of [false, true]) {
    let confirmed = false, retryCalls = 0;
    const handle = Object.freeze({
      status() {return {pending: confirmed ? [] : ['store']};},
      async retry() {assert.equal(this, handle); retryCalls++; confirmed = true;},
    });
    const firstFailure = Object.freeze(Object.assign(new AggregateError([child], 'InstalledHostCleanupPending'), {
      code: 'InstalledHostCleanupPending', cleanupPending: true, storeCleanupPending: true,
      cleanupErrors: [{owner: 'store', error: child}], cleanupHandle: handle,
    }));
    await assert.rejects(closeRetainedStoreFixtureHost({async close() {throw firstFailure;}}, {
      diagnostic() {if (unavailableDiagnostic) throw new Error('DiagnosticUnavailable');},
    }, {observeFirstClose: true, requireFirstClose: true}), error => error === firstFailure);
    assert.equal(retryCalls, 1, 'required first-close failure still completes SAME-handle cleanup');
    assert.equal(firstFailure.cleanupHandle, handle);
    assert.deepEqual(handle.status().pending, []);
  }
  assert.equal(await closeRetainedStoreFixtureHost({async close() {return confirmed;}}, t,
    {requireFirstClose: true}), confirmed, 'ordinary first-close success remains the positive outcome');
  const retryFailure = new Error('OriginalRetryFailed');
  const failing = Object.assign(new Error('InstalledHostCleanupPending'), {...original,
    cleanupHandle: {status: cleanup.status, async retry() {throw retryFailure;}},
  });
  await assert.rejects(closeRetainedStoreFixtureHost({async close() {throw failing;}}, t), error =>
    error instanceof AggregateError && error.cause === failing &&
    error.errors[0] === failing && error.errors[1] === retryFailure);
});

async function remoteHost(t, authorization, {directory,
  effectInstallation, effectProfilePath, connectorTable, sourceProfilePath, sourceProfilePaths, resolveSourceSecret, beforeDispatch,
  hostCapacityPolicy, httpObserver, observation, singleRequestConnections = false} = {}) {
  const root = directory ?? await mkdtemp(join(scratch, 'host-'));
  let dispatches = 0;
  const openHost = () => openInstalledRemoteHttpHost({
    directory: join(root, 'state'),
    authenticate: header => tokens.get(header?.replace(/^Bearer /u, '')),
    beforeDispatch: async ref => {
      dispatches++;
      await beforeDispatch?.(ref);
    },
    authorization, effectInstallation, effectProfilePath, connectorTable, sourceProfilePath, sourceProfilePaths, resolveSourceSecret,
    hostCapacityPolicy, observation,
  });
  const host = await openHost().catch(error => {
    const failure = error.primaryFailure ?? error.cause ?? error;
    t.diagnostic(JSON.stringify({phase: 'open_host', code: error.code,
      primaryCode: failure.code, primaryName: failure.name,
      primaryMessage: /^[A-Za-z][A-Za-z0-9_ ]{0,100}$/u.test(failure.message ?? '')
        ? failure.message : undefined,
      frames: failure.stack?.split('\n').slice(1, 5)}));
    throw error;
  });
  const responses = [];
  const server = createServer({key: tlsKey, cert: tlsCertificate},
    (request, response) => {
      try { httpObserver?.response(request, response); }
      catch { /* Optional diagnostics do not change the original handler. */ }
      response.once('finish', () => responses.push({
        path: request.url, status: response.statusCode}));
      return host.handler(request, response);
    });
  if (singleRequestConnections) server.maxRequestsPerSocket = 1;
  try { httpObserver?.server(server); }
  catch { /* Optional diagnostics do not change the original server. */ }
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  const close = remoteHostClose(server, () => host);
  // Close the Host (and its Store owner) before removing its state.
  t.after(async () => {
    await close();
    if (directory === undefined) {
      await rm(root, {recursive: true, force: true});
    }
  });
  const endpoint = `https://127.0.0.1:${server.address().port}/`;
  const options = token => ({mode: 'remote', endpoint, token,
    durability: 'durable'});
  const as = token => connect(options(token));
  return {as, options, dispatches: () => dispatches, responses, close};
}

const reviewers = [{keyId: 'reviewer-key', reviewerId: 'reviewer',
  principalId: 'reviewer-principal', publicKey: pem(reviewerKeys.publicKey)}];
const hostKey = {keyId: 'host-key', privateKey: pem(hostKeys.privateKey)};
const signer = {keyId: 'reviewer-key', reviewerId: 'reviewer',
  sign: bytes => sign(null, bytes, reviewerKeys.privateKey)};
function missingEffectCheckpoint(sampleTime) {
  const asCid = digit => 'sha256:' + digit.repeat(64);
  return {checkpointId: 'missing-effect-commit', checkpointCid: asCid('1'),
    kind: 'effect_set', phase: 'commit', subject: {
      kind: 'run_unit', runId: 'missing-run', runDefinitionCid: asCid('2'),
    }, requiredArtifact: {type: 'effect_set_preview', cid: asCid('3')},
    reviewProjectionCid: asCid('4'), requirements: ['effect_scope_approved'],
    humanSummary: 'No matching original', createdAt: new Date(sampleTime - 1000).toISOString(),
    expiresAt: new Date(sampleTime + 60000).toISOString()};
}
const protectedHost = (outcome, extra = {}) => ({
  ...(outcome === undefined ? {} :
    {accountConfiguration: runAcceptanceConfiguration(outcome)}),
  reviewers, reviewReaders: ['reader-principal'], hostKey, ...extra,
});

test('the installed Journal lists Checkpoints for registered reviewers without granting Run access', async t => {
  const host = await remoteHost(t, protectedHost('allow'));
  const client = await host.as('owner-token');
  assert.ok(client.newSubmission({nonce: 'owner'}));
  assert.deepEqual((await client.checkpoints()).items, []);
  for (const token of ['reader-token', 'reviewer-token']) {
    const reviewer = await host.as(token);
    assert.deepEqual((await reviewer.checkpoints()).items, []);
    assert.throws(() => reviewer.newSubmission({nonce: token}), {code: 'SubmissionEpochUnavailable'});
    await assert.rejects(reviewer.lookupRequest('owner-request'), {code: 'ClientConnectionDenied'});
    await reviewer.close();
  }
  await assert.rejects(host.as('stranger-token'), {code: 'ClientConnectionDenied'});
  assert.equal(host.dispatches(), 0);
  await client.close();
});

test('HTTPS owner cancellation and lookup bind the live connection and Scope independently of the Account', async t => {
  const accountRoot = await mkdtemp(join(scratch, 'owner-cancel-account-'));
  t.after(() => rm(accountRoot, {recursive: true, force: true}));
  const accountConfig = join(accountRoot, 'account.json');
  await writeFile(accountConfig, runAcceptanceConfiguration('allow'), {mode: 0o600});
  let transactions = 0;
  const exec = DatabaseSync.prototype.exec;
  t.mock.method(DatabaseSync.prototype, 'exec', function (sql) {
    if (/^BEGIN(?:\s|$)/u.test(sql)) transactions++;
    return exec.call(this, sql);
  });
  const host = await remoteHost(t, protectedHost(undefined, {accountConfig}));
  const token = 'owner-cancel-account-token';
  tokens.set(token, owner);
  try {
    const client = await host.as(token);
    try {
      const run = await client.startSource('SELECT 19 AS id |> RESULT answer;', {format: 'aql'});
      const requestId = submittedRequestId(run);
      assert.equal((await run.wait()).status, 'succeeded');
      // Publication can become visible before the Host records the physical stop.
      // Capture the cancellation revision after that last control transition.
      const state = await waitFor(async () => {
        const current = await run.status();
        return current.control?.physical_stop === 'confirmed' ? current : undefined;
      });
      await writeFile(accountConfig, '{invalid JSON');
      const cancelId = 'owner-cancel';
      const expectedRevision = state.control.revision;
      const beforeOwnerCancellation = transactions;
      const receipt = await run.cancel({cancelId, expectedRevision});
      assert.equal(receipt.kind, 'already_satisfied');
      assert(transactions > beforeOwnerCancellation, 'the successful cancellation starts a real Journal transaction');
      const {cancellation} = receipt;
      assert.deepEqual(await run.lookupCancellation(cancellation.cancelRef), {kind: 'found', cancellation});
      assert.equal((await client.cancelRequest(requestId)).kind, 'already_terminal');

      const dispatches = host.dispatches(), beforeRefusals = transactions;
      const connection = {mode: 'remote', owner: 'remote', durability: 'durable', consentRefs: [], runners: []};
      async function refuse(credential, ref, code) {
        const target = {connection, ref, cancelId, expectedRevision};
        for (const [operation, body] of [
          ['cancel', {...target, attemptRef: {operation: 'cancel', attemptId: 'owner-denied'}}],
          ['lookup-cancellation', target],
          ...(ref === run.ref ? [['cancel-request', {connection, requestId}]] : []),
        ]) {
          const response = await fetch(new URL('actql/client/0.1/' + operation, host.options(credential).endpoint), {
            method: 'POST', headers: {authorization: 'Bearer ' + credential, 'content-type': 'application/json'},
            body: JSON.stringify(body),
          });
          assert.equal(response.status, 403, operation);
          assert.equal((await response.json()).code, code, operation);
        }
      }
      await refuse('reviewer-token', run.ref, 'ClientConnectionDenied');
      await refuse(token, {...run.ref, authorityScopeCid: 'sha256:' + 'f'.repeat(64)}, 'ClientConnectionDenied');
      tokens.delete(token);
      await refuse(token, run.ref, 'ClientAuthenticationDenied');
      assert.equal(transactions - beforeRefusals, 0);
      assert.equal(host.dispatches(), dispatches);
    } finally {await client.close();}
  } finally {tokens.delete(token);}
});

test('HTTPS review and answers require the original Checkpoint and their own roles (combined)', async t => {
  const host = await remoteHost(t, protectedHost('allow'));
  const reviewer = await host.as('reviewer-token');
  const reader = await host.as('reader-token');
  const sampleTime = Date.now();
  const summary = missingEffectCheckpoint(sampleTime);
  const signing = {...signer, authorityScopeCid: reviewer.profile.scopeRef};
  const decidedAt = new Date(sampleTime).toISOString();
  const signed = await signedAnswer(summary, 'rejected', signing, decidedAt);
  await assert.rejects(reviewer.reviewCheckpoint(summary), {code: 'CheckpointReviewDenied'});
  await assert.rejects(reader.reviewCheckpoint(summary), {code: 'CheckpointReviewDenied'});
  await assert.rejects(reader.resolveCheckpoints([signed]), {code: 'CheckpointAnswerDenied'});
  assert.deepEqual((await reviewer.resolveCheckpoints([signed])).results, [{
    checkpointCid: summary.checkpointCid, status: 'invalid', reason: 'CheckpointNotFound',
  }]);
  const wrongActor = await signedAnswer(summary, 'rejected', {...signing, reviewerId: 'foreign'}, decidedAt);
  assert.deepEqual((await reviewer.resolveCheckpoints([wrongActor])).results, [{
    checkpointCid: summary.checkpointCid, status: 'invalid', reason: 'CheckpointNotFound',
  }]);
  assert.deepEqual((await reviewer.checkpoints()).items, []);
  assert.equal(host.dispatches(), 0);
  await reviewer.close();
  await reader.close();
});

// A bounded wait for a Host-driven outcome (lease retries and restarts take
// real time on a loaded machine). This bounds waiting, never a count.
async function waitFor(check) {
  for (let attempt = 0; attempt < 400; attempt++) {
    const value = await check();
    if (value) return value;
    await new Promise(resolve => setTimeout(resolve, 50));
  }
  throw new Error('Timeout');
}

function tableJournalPath(directory) {
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  return join(directory, 'state', stateDirectory, journalDatabaseFile);
}

function readTableJournal(directory, read) {
  const database = new DatabaseSync(tableJournalPath(directory), {readOnly: true});
  try {return read(database);}
  finally {database.close();}
}

async function withTableCatalogHost(t, directory, fixture, resumeAfterAnswer, action, observe) {
  const {accountConfiguration, connectorTable, effectProfilePath, checkpointTtlMs} = fixture;
  const host = await remoteHost(t, protectedHost(undefined, {
    accountConfiguration, resumeAfterAnswer, reviewReaders: ['reviewer-principal'], observe,
    ...(checkpointTtlMs === undefined ? {} : {checkpointTtlMs}),
  }), {directory, ...(fixture.installTable === false ? {} : {connectorTable, effectProfilePath})});
  const clients = [];
  try {
    return await action(async token => {
      const client = await host.as(token);
      clients.push(client);
      return client;
    }, host.responses);
  } finally {
    try {await Promise.all(clients.map(client => client.close()));}
    finally {await host.close();}
  }
}

test('HTTPS expiry returns the original Review capacity and preserves HTTP 410 after reopen', async t => {
  t.mock.timers.enable({apis: ['Date'], now: Date.now()});
  const directory = await mkdtemp(join(scratch, 'table-expiry-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const assertCombinedJournal = observeConfiguredSourceJournal(t);
  const fixture = {...await tableCatalogFixture(directory, owner, 'succeeded'),
    checkpointTtlMs: 1000};
  await withTableCatalogHost(t, directory, {...fixture, installTable: false}, false,
    as => as('owner-token'));
  const {ref, checkpoint} = await withTableCatalogHost(t, directory, fixture, false, async as => {
    const submitter = await as('owner-token');
    const run = await submitter.startSource(fixture.document, {format: 'json',
      submissionRef: submitter.newSubmission({nonce: 'table-capture-expiry'})});
    await waitFor(async () => (await run.status()).status === 'waiting_checkpoint');
    const [checkpoint] = (await (await as('reviewer-token')).checkpoints()).items;
    assert.equal(checkpoint.kind, 'effect_set');
    return {ref: run.ref, checkpoint};
  });
  const readCustody = database => {
    const review = database.prepare(`SELECT length(body) AS bytes, hex(body) AS ciphertext FROM actql_records
      WHERE namespace = 'effect_review_custody' AND record_key = ?`).get(checkpoint.checkpointCid);
    const reservation = database.prepare(`SELECT reserved_bytes AS bytes, reserved_objects AS objects
      FROM actql_capacity WHERE namespace = 'publication_payload' AND reservation_key = ?`)
      .get('effect-review:' + checkpoint.checkpointCid);
    const marker = database.prepare(`SELECT revision, CAST(body AS TEXT) AS body FROM actql_records
      WHERE namespace = 'expired_checkpoint_review' AND record_key = ?`).get(checkpoint.checkpointCid);
    return {review, reservation, marker};
  };
  const custody = () => readTableJournal(directory, readCustody);
  const before = custody();
  assert.ok(before.review.bytes > 0);
  assert.deepEqual({...before.reservation}, {bytes: before.review.bytes, objects: 1});
  assert.equal(before.marker, undefined);
  const holdings = join(directory, 'state', 'publication', 'physical-holdings');
  assert.ok((await readdir(holdings)).length > 0);
  await assert.rejects(fixture.sentRequests(), {code: 'ENOENT'});

  const exec = DatabaseSync.prototype.exec;
  let refused, restored;
  t.mock.method(DatabaseSync.prototype, 'exec', function(sql) {
    if (this.location('main') !== tableJournalPath(directory)) return exec.call(this, sql);
    if (sql === 'COMMIT' && refused === undefined) {
      const pending = readCustody(this);
      if (pending.marker !== undefined) {
        assert.equal(pending.review, undefined);
        assert.equal(pending.reservation, undefined);
        refused = this;
        throw Object.assign(new Error('test rejected expiry COMMIT'), {code: 'EIO'});
      }
    }
    const result = exec.call(this, sql);
    if (this === refused && sql === 'ROLLBACK' && restored === undefined) restored = custody();
    return result;
  });
  t.mock.timers.setTime(Date.parse(checkpoint.expiresAt));
  await assert.rejects(withTableCatalogHost(t, directory, fixture, true,
    () => assert.fail('the refused expiry COMMIT must stop this Host from opening')),
    {code: 'InstalledHostInitializationFailed'});
  assert.ok(refused, 'the fault must be at the expiry marker COMMIT');
  assert.deepEqual(restored, before, 'a refused Write preserves the exact Review, charge and absent marker');
  assert.deepEqual(custody(), before);

  const observeExpiredReview = async (as, responses) => {
    const submitter = await as('owner-token');
    const run = await submitter.attach(ref);
    assert.deepEqual(run.ref, ref);
    await waitFor(async () => ['failed', 'cancelled'].includes((await run.status()).status));
    const reviewer = await as('reviewer-token');
    await assert.rejects(reviewer.reviewCheckpoint(checkpoint), {code: 'CheckpointReviewUnavailable'});
    assert.equal(responses.at(-1).status, 410);
    await assert.rejects(submitter.reviewCheckpoint(checkpoint), {code: 'CheckpointReviewDenied'});
    assert.equal(responses.at(-1).status, 403);
    await assert.rejects(reviewer.reviewCheckpoint('sha256:' + 'f'.repeat(64)), {code: 'CheckpointReviewDenied'});
    assert.equal(responses.at(-1).status, 403);
    const {review, reservation, marker} = custody();
    assert.equal(review, undefined);
    assert.equal(reservation, undefined);
    assert.deepEqual({...marker}, {revision: 0, body: 'expired\n' + checkpoint.checkpointId});
  };
  await withTableCatalogHost(t, directory, fixture, true, observeExpiredReview);
  await withTableCatalogHost(t, directory, fixture, true, observeExpiredReview);
  assert.deepEqual(await readdir(holdings), []);
  await assert.rejects(fixture.sentRequests(), {code: 'ENOENT'});
  assertCombinedJournal(join(directory, 'state'));
});

for (const [terminalStatus, sharedSource] of [['succeeded', false], ['failed', false], ['succeeded', true]]) {
  const catalogTest = sharedSource
    ? 'HTTPS cold approval writes the same TableInput to two destinations once'
    : 'HTTPS reconciles the original Table Catalog reply without resending: ' + terminalStatus;
  test(catalogTest, async t => {
    const resumeDirectory = process.env.ACTQL_TEST_TABLE_CATALOG_RECOVERY;
    const directory = resumeDirectory ?? await mkdtemp(join(scratch, 'table-catalog-'));
    if (resumeDirectory === undefined) t.after(() => rm(directory, {recursive: true, force: true}));
    const assertCombinedJournal = observeConfiguredSourceJournal(t);
    const fixture = await tableCatalogFixture(directory, owner, terminalStatus, {sharedSource});
    const {document, catalogReceipt, sentRequests, lookups} = fixture;
    const failures = [];
    const withHost = (resumeAfterAnswer, action, installTable = true) =>
      withTableCatalogHost(t, directory, {...fixture, installTable}, resumeAfterAnswer, action, (name, detail) => {
        if (name === 'dispatch_failed' || name === 'effect_preflight_failed') {
          const {code, issueTag, nestedIssueTag} = detail;
          failures.push({name, code, issueTag, nestedIssueTag});
        }
      });

    const refPath = join(directory, 'table-run-ref.json');
    if (resumeDirectory !== undefined) {
      const ref = JSON.parse(await readFile(refPath, 'utf8'));
      await withHost(true, async as => {
        const run = await (await as('owner-token')).attach(ref);
        assert.deepEqual(run.ref, ref);
        const expected = sharedSource ? 'succeeded' : 'needs_reconciliation';
        await waitFor(async () => (await run.status()).status === expected);
        if (sharedSource) assert.deepEqual(await run.result('answer').all(), [{id: 1}, {id: 2}]);
      });
      if (!sharedSource) assert.ok((await catalogReceipt()).result.request_cid);
      assertCombinedJournal(join(directory, 'state'));
      assert.deepEqual(lookups, []);
      return;
    }

    // Open the combined root before installing the Effect provider.
    await withHost(false, as => as('owner-token'), false);
    const {ref, checkpoint, originalReview} = await withHost(false, async as => {
      const client = await as('owner-token');
      const run = await client.startSource(document, {
        format: 'json', submissionRef: client.newSubmission({nonce: 'original-table-catalog'}),
      });
      await waitFor(async () => {
        const state = await run.status();
        assert(!['failed', 'needs_reconciliation', 'cancelled'].includes(state.status),
          JSON.stringify({status: state.status, failures}));
        return state.status === 'waiting_checkpoint';
      });
      const reviewer = await as('reviewer-token');
      const [checkpoint] = (await reviewer.checkpoints()).items;
      assert.equal(checkpoint.kind, 'effect_set');
      const originalReview = await reviewer.reviewCheckpoint(checkpoint);
      assert.ok(originalReview.bytes.byteLength);
      if (sharedSource) {
        const maxBytes = originalReview.bytes.byteLength;
        for (const invalid of [0, -1, 1.5]) {
          await assert.rejects(reviewer.reviewCheckpoint(checkpoint, {maxBytes: invalid}), {code: 'InvalidReviewLimit'});
        }
        await assert.rejects(reviewer.reviewCheckpoint(checkpoint, {maxBytes: maxBytes - 1}),
          {code: 'CheckpointReviewTooLarge'});
        const foreign = 'sha256:' + 'f'.repeat(64);
        await assert.rejects(reviewer.reviewCheckpoint(foreign, {maxBytes}), {code: 'CheckpointReviewDenied'});
        assert.deepEqual(await reviewer.reviewCheckpoint(checkpoint, {maxBytes}), originalReview);
        await assert.rejects(sentRequests(), {code: 'ENOENT'});
      }
      return {ref: run.ref, checkpoint, originalReview};
    });
    if (sharedSource) {
      const holdings = readTableJournal(directory, database => database.prepare(
        "SELECT record_key FROM actql_records WHERE namespace = 'effect_source_custody' ORDER BY record_key",
      ).all().map(row => row.record_key));
      assert.equal(holdings.filter(key => key.endsWith('/shared')).length, 1);
      assert.equal(holdings.filter(key => !key.endsWith('/shared')).length, 2);
    }
    await withHost(false, async as => {
      const reviewer = await as('reviewer-token');
      const answered = await reviewer.resolveCheckpoints([{checkpoint, decision: 'approved'}],
        {signer: {...signer, authorityScopeCid: ref.authorityScopeCid}});
      assert.deepEqual(answered.results.map(result => result.status), ['committed']);
      assert.deepEqual(await reviewer.reviewCheckpoint(checkpoint), originalReview);
    });
    await assert.rejects(catalogReceipt(), {code: 'ENOENT'});
    await assert.rejects(sentRequests(), {code: 'ENOENT'});
    await writeFile(refPath, JSON.stringify(ref), {flag: 'wx'});
    const {NODE_TEST_CONTEXT: _outerContext, ...environment} = process.env;
    const resumed = spawnSync(process.execPath, nodeTestArguments(['--test-name-pattern',
      '^' + catalogTest + '$', fileURLToPath(import.meta.url)]), {
      cwd: repository, encoding: 'utf8', timeout: 60_000,
      env: {...environment, ACTQL_TEST_TABLE_CATALOG_RECOVERY: directory},
    });
    assert.ifError(resumed.error);
    assert.equal(resumed.status, 0, resumed.stdout + resumed.stderr);
    if (sharedSource) {
      assert.deepEqual((await sentRequests()).sort(), ['archive', 'report']);
      await withHost(true, async as => {
        const run = await (await as('owner-token')).attach(ref);
        assert.deepEqual(run.ref, ref);
        assert.equal((await run.status()).status, 'succeeded');
        assert.deepEqual(await run.result('answer').all(), [{id: 1}, {id: 2}]);
      });
      assert.deepEqual((await sentRequests()).sort(), ['archive', 'report']);
      assert.deepEqual(lookups, []);
      assertCombinedJournal(join(directory, 'state'));
      return;
    }
    const sent = await catalogReceipt();
    assert.deepEqual(lookups, []);

    await withHost(true, async as => {
      const run = await (await as('owner-token')).attach(ref);
      assert.deepEqual(run.ref, ref);
      const replies = await Promise.all([run.reconcile(), run.reconcile()]);
      assert.deepEqual(replies.map(state => state.status), [terminalStatus, terminalStatus]);
      if (terminalStatus === 'succeeded') assert.deepEqual(await run.result('answer').all(), [{id: 1}, {id: 2}]);
      else await assert.rejects(run.result('answer').all());
    });
    if (terminalStatus === 'failed') {
      assert.deepEqual(await readdir(join(directory, 'state', 'publication', 'physical-holdings')), []);
    }
    await withHost(true, async as => {
      const run = await (await as('owner-token')).attach(ref);
      assert.equal((await run.reconcile()).status, terminalStatus);
    });
    assert.deepEqual(await sentRequests(), [sent.result.request_cid]);
    assert.deepEqual(lookups, [sent.result.request_cid]);
    assert.deepEqual(await catalogReceipt(), sent);
    assertCombinedJournal(join(directory, 'state'));
    const files = await readdir(join(directory, 'state'), {recursive: true});
    assert.deepEqual(files.filter(name =>
      /(?:^|\/)(?:client-requests|checkpoint-journal|effect-ledger|delivery-attempts)\.sqlite3$/u.test(name)), []);
  });
}

const tableCaptureCrashTest = 'HTTPS cold start retires a Table capture committed before its Checkpoint';
test(tableCaptureCrashTest, async t => {
  const crashDirectory = process.env.ACTQL_TEST_TABLE_CAPTURE_CRASH;
  const directory = crashDirectory ?? await mkdtemp(join(scratch, 'table-capture-crash-'));
  if (crashDirectory === undefined) t.after(() => rm(directory, {recursive: true, force: true}));
  const assertCombinedJournal = observeConfiguredSourceJournal(t);
  const fixture = await tableCatalogFixture(directory, owner, 'succeeded');
  const holdings = join(directory, 'state', 'publication', 'physical-holdings');
  const crashProof = join(directory, 'table-capture-crash.json');
  const withHost = (action, installTable = true) =>
    withTableCatalogHost(t, directory, {...fixture, installTable}, false, action);

  if (crashDirectory !== undefined) {
    const prepare = DatabaseSync.prototype.prepare;
    t.mock.method(DatabaseSync.prototype, 'prepare', function(sql) {
      const statement = prepare.call(this, sql);
      if (!sql.startsWith('INSERT INTO main.actql_records(') || this.location() !== tableJournalPath(directory)) return statement;
      const database = this;
      const run = statement.run;
      statement.run = function(...values) {
        const namespace = typeof values[0] === 'object' ? values[0]['?1'] : values[0];
        if (namespace === 'client_checkpoint_id_index') {
          const captures = database.prepare("SELECT body FROM actql_records WHERE namespace = 'effect_capture_custody'").all();
          assert.equal(captures.length, 1);
          const name = Buffer.from(captures[0].body).subarray(0, 32).toString('hex') + '.json';
          const physical = JSON.parse(readFileSync(join(holdings, name), 'utf8'));
          assert.equal(physical.namespace, 'publication-private');
          assert.equal(physical.objects.length, 1);
          assertCombinedJournal(join(directory, 'state'));
          const [object] = physical.objects;
          writeFileSync(crashProof, JSON.stringify({name, byteCount: object.byte_count, ciphertext: object.cid}));
          process.exit(77);
        }
        return Reflect.apply(run, this, values);
      };
      return statement;
    });
    await withHost(async as => {
      const client = await as('owner-token');
      const run = await client.startSource(fixture.document, {
        format: 'json', submissionRef: client.newSubmission({nonce: 'table-capture-before-checkpoint'}),
      });
      await run.wait({signal: AbortSignal.timeout(15_000)});
      assert.fail('the fixture must stop before the Checkpoint Write');
    });
    return;
  }

  await withHost(as => as('owner-token'), false);
  const {NODE_TEST_CONTEXT: _outerContext, ...environment} = process.env;
  const file = fileURLToPath(import.meta.url);
  const crashed = spawnSync(process.execPath, nodeTestArguments(['--test-name-pattern', '^' + tableCaptureCrashTest + '$', file]), {
    cwd: repository, encoding: 'utf8', timeout: 60_000,
    env: {...environment, ACTQL_TEST_TABLE_CAPTURE_CRASH: directory},
  });
  assertPartialEffectSeedExit(crashed, file);
  const {name, byteCount, ciphertext} = JSON.parse(await readFile(crashProof, 'utf8'));
  assert(byteCount > 0);
  await access(join(holdings, name));
  const captureObject = join(directory, 'state', 'publication', 'objects', ciphertext.slice('sha256:'.length));
  await access(captureObject);
  const captureRevisions = () => readTableJournal(directory, database => database.prepare(
    "SELECT revision FROM actql_records WHERE namespace = 'effect_capture_custody'",
  ).all().map(row => row.revision));
  assert.deepEqual(captureRevisions(), [0]);
  const installation = join(directory, 'state');
  const sourceBefore = observeEffectInput(installation);
  assert.equal(sourceBefore.completed, false);
  assert(sourceBefore.reservation.bytes > 0);
  assert.equal(sourceBefore.generationPresent, true);
  await withHost(async as => {
    const reviewer = await as('reviewer-token');
    await waitFor(() => captureRevisions().length === 0);
    assert.deepEqual((await reviewer.checkpoints()).items, []);
  });
  assert.deepEqual(await readdir(holdings), []);
  await assert.rejects(access(captureObject), {code: 'ENOENT'});
  const sourceAfter = observeEffectInput(installation, sourceBefore.material);
  assert.equal(sourceAfter.completed, true);
  assert.equal(sourceAfter.state, 'reclaimed');
  assert.equal(sourceAfter.reservation, null);
  assert.equal(sourceAfter.generationPresent, false);
  assert.equal(sourceAfter.allocationPresent, false);
  t.diagnostic(JSON.stringify({sourceBytesReturned: sourceBefore.reservation.bytes, captureBytesReturned: byteCount}));
  await assert.rejects(fixture.sentRequests(), {code: 'ENOENT'});
  assertCombinedJournal(join(directory, 'state'));
});

async function assertPreparationRefused(client, text, submissionRef, code, options = {}) {
  let outcome;
  await assert.rejects(client.startSource(text, {format: 'json', ...options, submissionRef}), error => {
    assert.equal(error.code, 'SubmissionPreparationFailed');
    outcome = getSubmissionOutcome(error);
    assert.equal(outcome.kind, 'preparation_failed');
    assert.deepEqual(outcome.submissionRef, submissionRef);
    assert.equal(outcome.problem.code, code);
    assert.equal(Object.hasOwn(outcome, 'admission'), false);
    return true;
  });
  assert.deepEqual(await client.lookupSubmission(submissionRef), outcome);
}

test('allow runs without a Checkpoint; an explicit Account denial starts nothing',
  async t => {
    const allowed = await remoteHost(t, protectedHost('allow'));
    const client = await allowed.as('owner-token');
    const execution = await client.startSource(document, {format: 'json',
      submissionRef: client.newSubmission({nonce: 'allow-a'})});
    assert.equal((await execution.wait()).status, 'succeeded');
    assert.deepEqual(await execution.result('answer').all(),
      [{id: 1}, {id: 2}]);
    assert.deepEqual((await (await allowed.as('reviewer-token'))
      .checkpoints()).items, []);
    const host = await remoteHost(t, protectedHost('deny'));
    const denied = await host.as('owner-token');
    const submissionRef = denied.newSubmission({nonce: 'deny-a'});
    const code = 'ACTQL_E_ACCOUNT_DENIED';
    await assertPreparationRefused(denied, document, submissionRef, code);
    assert.equal(host.dispatches(), 0);
    const original = await denied.lookupSubmission(submissionRef);
    assert.deepEqual(original.problem, {code, classification: 'operation_failed'});
    const reviewer = await host.as('reviewer-token');
    await assert.rejects(reviewer.lookupSubmission(submissionRef), {code: 'ClientConnectionDenied'});
    await reviewer.close();
  });

test('observed HTTPS with an Account publishes and reopens the same Run', async t => {
  const directory = await mkdtemp(join(scratch, 'observed-account-'));
  const physicalDirectory = await realpath(directory);
  const recorder = registerSqliteOpenRecorder();
  t.after(() => recorder.deregister());
  const firstOpen = sqliteOpens.length;
  const authorization = {accountConfiguration: runAcceptanceConfiguration('allow')};
  const records = [];
  const observation = createHostObservationConnection({deliver: record => records.push(record)});
  const first = await remoteHost(t, authorization, {directory, observation});
  t.after(async () => { await first.close(); await rm(directory, {recursive: true, force: true}); });
  const client = await first.as('owner-token');
  const plan = await client.plan('SELECT 17 AS id', {format: 'sql'});
  assert.ok(plan.compiled_plan_cid);
  const run = await client.startSource('SELECT 17 AS id |> RESULT answer;', {format: 'aql'});
  assert.equal((await run.wait()).status, 'succeeded');
  assert.deepEqual(await run.result('answer').all(), [{id: 17}]);
  await waitFor(() => records.some(record => record.event === 'segment_ended' &&
    record.attributes['http.response.status_code'] === 200));
  await client.close();
  await first.close();
  assert.equal(observation.status().closed, true);
  const reopened = await remoteHost(t, authorization, {directory,
    observation: createHostObservationConnection({deliver() {}})});
  const again = await reopened.as('owner-token');
  const attached = await again.attach(run.ref);
  assert.deepEqual(attached.ref, run.ref);
  assert.deepEqual(await attached.result('answer').all(), [{id: 17}]);
  assert.equal(first.dispatches() + reopened.dispatches(), 1);
  await again.close();
  await reopened.close();
  const paths = sqliteOpens.slice(firstOpen).filter(path => path.startsWith(physicalDirectory + '/'));
  assert(paths.includes(join(physicalDirectory, 'state', 'state', 'client.sqlite3')));
  assert.deepEqual(paths.filter(path => /\/(client-requests|checkpoint-journal|effect-ledger|delivery-attempts)\.sqlite3$/u.test(path)), []);
});

for (const transport of ['Local', 'HTTPS']) {
  test(`public ${transport} admits Account Allow without a signer and refuses incomplete signing settings`, async t => {
    const root = await mkdtemp(join(scratch, 'unsigned-account-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const authorization = {accountConfiguration: runAcceptanceConfiguration('allow')};
    const open = async (base, auth) => {
      if (transport === 'Local') {
        const client = await connectEmbeddedLocal({mode: 'local', owner: 'local',
          installation: {directory: join(base, 'state'), authorization: auth}});
        return {client};
      }
      const host = await remoteHost(t, auth, {directory: base});
      return {host, client: await host.as('owner-token')};
    };
    const journal = observeSourceRequestJournal(t, join(root, 'state'));
    const {host, client} = await open(root, authorization);
    try {
      const submissionRef = client.newSubmission({nonce: 'account-without-signer'});
      const run = await client.startSource(document, {format: 'json', submissionRef});
      assert.equal((await run.wait()).status, 'succeeded');
      assert.deepEqual(await run.result('answer').all(), [{id: 1}, {id: 2}]);
      assert.deepEqual((await client.checkpoints()).items, []);
      const counts = journal.counts();
      assert.equal(counts.runs, 1);
      assert.equal(counts.submissions, 1);
      assert.equal(counts.physicalReservations, 1);
      if (host) assert.equal(host.dispatches(), 1);
    } finally {await client.close(); await host?.close();}
    t.mock.reset();

    const partial = join(root, 'partial');
    await mkdir(partial);
    const refusedJournal = observeSourceRequestJournal(t, join(partial, 'state'));
    await assert.rejects(async () => {
      const more = await open(partial, {...authorization, reviewers, checkpointTtlMs: 1000});
      try {await more.client.close();} finally {await more.host?.close();}
    }, error => (error.primaryFailure ?? error.cause ?? error).code === 'ClientExecutionProfileUnsupported');
    const refused = refusedJournal.countsForReadOnly();
    assert.equal(refused.runs, 0);
    assert.equal(refused.submissions, 0);
    assert.equal(refused.physicalReservations, 0);
  });
}

test('unsigned HTTPS Account rechecks the configured file before accepting more work', async t => {
  const directory = await mkdtemp(join(scratch, 'unsigned-account-current-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const accountConfig = join(directory, 'account.json');
  await writeFile(accountConfig, runAcceptanceConfiguration('allow'), {mode: 0o600});
  const host = await remoteHost(t, {accountConfig}, {directory});
  const client = await host.as('owner-token');
  const allowed = await client.startSource(document, {format: 'json'});
  assert.equal((await allowed.wait()).status, 'succeeded');
  assert.deepEqual((await client.checkpoints()).items, []);
  const laterRef = client.newSubmission({nonce: 'unsigned-after-config-change'});
  await writeFile(accountConfig, runAcceptanceConfiguration('deny'), {mode: 0o600});
  await assert.rejects(client.startSource(document, {format: 'json', submissionRef: laterRef}),
    error => {
      const attempt = getSubmissionAttempt(error);
      assert.equal(error.code, 'SubmissionRefused');
      assert.equal(attempt.kind, 'refused');
      assert.equal(attempt.reason, 'authorization');
      assert.equal(attempt.guarantee, 'attempt_uncommitted_unconsumed');
      return true;
    });
  assert.equal(host.dispatches(), 1);
  await client.close();
});

test('unsigned HTTPS Account rejects a nonfunction diagnostic observer before a Run can open', async t => {
  const directory = await mkdtemp(join(scratch, 'unsigned-account-observer-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  for (const observe of [null, {}]) {
    await assert.rejects(remoteHost(t, {accountConfiguration: runAcceptanceConfiguration('allow'), observe}, {directory}),
      error => {
        const failure = error.primaryFailure ?? error.cause;
        return failure instanceof TypeError && failure.message === 'InvalidDiagnosticObserver';
      });
  }
});

test('HTTPS without an Account does not issue an epoch or send a submission', async t => {
  const allowed = await remoteHost(t, protectedHost('allow'));
  const issuer = await allowed.as('owner-token');
  const previousReference = issuer.newSubmission({nonce: 'issued-to-allowed-host'});
  await issuer.close();
  const input = {kind: 'aql', input: {text: document, format: 'json'}, parameters: null};
  const intentCid = contentCid({version: 'actql-submitted-intent/0.1', intent: input});

  let signedMetadata;
  for (const [name, authorization, observed] of [
    ['omitted', undefined, false],
    ['empty', {}, false],
    ['signed', protectedHost(undefined), false],
    ['signed with observation', protectedHost(undefined), true],
  ]) {
    await t.test(name, async t => {
      const directory = await mkdtemp(join(scratch, 'no-account-'));
      const warnings = [];
      const emitWarning = process.emitWarning;
      t.mock.method(process, 'emitWarning', function(warning, type, ...args) {
        if (type === 'SubmissionEpochUnavailable') warnings.push(warning);
        else emitWarning.call(this, warning, type, ...args);
      });
      const recorder = registerSqliteOpenRecorder();
      t.after(() => recorder.deregister());
      const firstOpen = sqliteOpens.length;
      const physicalDirectory = await realpath(directory);
      const records = [];
      const observation = observed ? createHostObservationConnection({
        include: ['run', 'check'], deliver: record => records.push(record),
      }) : undefined;
      const host = await remoteHost(t, authorization, {directory, observation});
      t.after(async () => { await host.close(); await rm(directory, {recursive: true, force: true}); });
      let commits = 0;
      const exec = DatabaseSync.prototype.exec;
      t.mock.method(DatabaseSync.prototype, 'exec', function(sql) {
        const result = exec.call(this, sql);
        if (sql === 'COMMIT') commits++;
        return result;
      });
      const owner = await host.as('owner-token');
      assert.equal(owner.profile.submissionEpoch, undefined);
      assert.throws(() => owner.newSubmission(), {code: 'SubmissionEpochUnavailable'});
      await assert.rejects(owner.startSource(document, {format: 'json'}),
        {code: 'SubmissionEpochUnavailable'});
      await assert.rejects(owner.startSource(document, {format: 'json', submissionRef: previousReference}),
        {code: 'SubmissionEpochUnavailable'});
      await assert.rejects(owner.lookupSubmission(previousReference), {code: 'ClientConnectionDenied'});
      assert.equal(commits, 0, 'connecting, refusing submission and denying lookup do not commit');
      assert(host.responses.every(response => !/\/submit(?:-|$)/u.test(response.path)));

      const response = await fetch(new URL('actql/client/0.1/submit-intent', host.options('owner-token').endpoint), {
        method: 'POST',
        headers: {authorization: 'Bearer owner-token', 'content-type': 'application/json'},
        body: JSON.stringify({
          connection: {mode: 'remote', owner: 'remote', consentRefs: [], runners: []},
          submissionRef: previousReference, attemptRef: {operation: 'submit', attemptId: 'missing-account-direct'},
          ...input, intentCid,
        }),
      });
      assert.equal(response.status, 403);
      assert.deepEqual(await response.json(), {code: 'ClientConnectionDenied'});
      assert.equal(commits, 0, 'refusing a direct submission does not commit');
      const plan = await owner.plan('SELECT 17 AS id', {format: 'sql'});
      assert.ok(plan.compiled_plan_cid);
      if (authorization?.hostKey !== undefined) {
        const reader = await host.as('reader-token');
        const reviewer = await host.as('reviewer-token');
        const time = Date.now();
        const missing = missingEffectCheckpoint(time);
        const answer = await signedAnswer(missing, 'rejected', {...signer, authorityScopeCid: reviewer.profile.scopeRef},
          new Date(time).toISOString());
        const checkpoints = await owner.checkpoints();
        assert.deepEqual(checkpoints.items, []);
        assert.deepEqual((await reader.checkpoints()).items, []);
        if (observed) assert.deepEqual({plan, checkpoints}, signedMetadata);
        else signedMetadata = {plan, checkpoints};
        await assert.rejects(reader.reviewCheckpoint(missing), {code: 'CheckpointReviewDenied'});
        await assert.rejects(reader.resolveCheckpoints([answer]), {code: 'CheckpointAnswerDenied'});
        assert.deepEqual((await reviewer.resolveCheckpoints([answer])).results, [{
          checkpointCid: missing.checkpointCid, status: 'invalid', reason: 'CheckpointNotFound',
        }]);
        await reader.close();
        await reviewer.close();
      } else {
        await assert.rejects(owner.checkpoints(), {code: 'ClientConnectionDenied'});
      }
      if (observation !== undefined) {
        await owner.check('SELECT 17 AS id', {kind: 'text', scope: 'bound_input', format: 'sql'});
        await waitFor(() => records.some(record =>
          record.operation === 'check' && record.event === 'check_completed') &&
          records.some(record => record.event === 'segment_ended' &&
            record.attributes['http.response.status_code'] === 200));
      }
      await owner.close();
      await host.close();
      if (observation !== undefined) assert.equal(observation.status().closed, true);
      assert.equal(host.dispatches(), 0);
      assert.deepEqual(sqliteOpens.slice(firstOpen).filter(path =>
        (path.startsWith(directory + '/') || path.startsWith(physicalDirectory + '/')) &&
        /\/(client|client-requests|checkpoint-journal|effect-ledger|delivery-attempts)\.sqlite3$/u.test(path)), []);
      await assertNoLegacyModelDatabases(join(directory, 'state'));
      await assert.rejects(access(join(directory, 'state', 'state', 'client.sqlite3')), {code: 'ENOENT'});
      assert.deepEqual(warnings, [name === 'omitted' ? 'authorization_omitted' : 'account_missing']);
      assert.deepEqual(host.responses.filter(response => /\/submit(?:-|$)/u.test(response.path)),
        [{path: '/actql/client/0.1/submit-intent', status: 403}]);
    });
  }
});

test('accountless HTTPS opens signed Checkpoint settings without a Run journal', async t => {
  let expectedPlan;
  for (const [name, settings] of [
    ['signed control', {}],
    ['sweep and claims', {sweepPage: 1, effectRequiredClaims: ['effect_scope_approved']}],
    ['decider', {decide() {assert.fail('metadata never asks a decider to prepare a Run');},
      answeringAuthorities: ['reviewer']}],
  ]) {
    await t.test(name, async t => {
      const directory = await mkdtemp(join(scratch, 'accountless-checkpoints-'));
      const physical = await realpath(directory);
      const recorder = registerSqliteOpenRecorder();
      const firstOpen = sqliteOpens.length;
      t.after(() => recorder.deregister());
      const authorization = protectedHost(undefined, settings);
      for (let boot = 0; boot < 2; boot++) {
        const host = await remoteHost(t, authorization, {directory});
        try {
          const owner = await host.as('owner-token');
          const reader = await host.as('reader-token');
          const reviewer = await host.as('reviewer-token');
          try {
            const plan = await owner.plan('SELECT 17 AS id', {format: 'sql'});
            assert.ok(plan.compiled_plan_cid);
            expectedPlan ??= plan;
            assert.deepEqual(plan, expectedPlan);
            assert.deepEqual((await owner.checkpoints()).items, []);
            assert.deepEqual((await reader.checkpoints()).items, []);
            assert.deepEqual((await reviewer.checkpoints()).items, []);
            assert.equal(owner.profile.submissionEpoch, undefined);
            assert.throws(() => owner.newSubmission(), {code: 'SubmissionEpochUnavailable'});
            const missing = missingEffectCheckpoint(Date.now());
            const answer = await signedAnswer(missing, 'rejected',
              {...signer, authorityScopeCid: reviewer.profile.scopeRef}, new Date().toISOString());
            await assert.rejects(reader.reviewCheckpoint(missing), {code: 'CheckpointReviewDenied'});
            await assert.rejects(reader.resolveCheckpoints([answer]), {code: 'CheckpointAnswerDenied'});
            assert.deepEqual((await reviewer.resolveCheckpoints([answer])).results, [{
              checkpointCid: missing.checkpointCid, status: 'invalid', reason: 'CheckpointNotFound',
            }]);
            assert.equal(host.dispatches(), 0);
          } finally {
            await Promise.all([owner.close(), reader.close(), reviewer.close()]);
          }
        } finally { await host.close(); }
      }
      const paths = sqliteOpens.slice(firstOpen).filter(path =>
        path.startsWith(physical + '/') || path.startsWith(directory + '/'));
      t.diagnostic(`Run database opens: ${JSON.stringify(paths.filter(path =>
        /\/(client|client-requests|checkpoint-journal|effect-ledger|delivery-attempts)\.sqlite3$/u.test(path)))}`);
      assert.deepEqual(paths.filter(path =>
        /\/(client|client-requests|checkpoint-journal|effect-ledger|delivery-attempts)\.sqlite3$/u.test(path)), []);
      await rm(directory, {recursive: true, force: true});
    });
  }
});

test('accountless HTTPS still refuses invalid signed Checkpoint settings', async t => {
  for (const [name, settings, causeCode] of [
    ['missing key', {hostKey: undefined, sweepPage: 1}, 'InvalidRemoteHostKey'],
    ['invalid sweep size', {sweepPage: 0}, 'InvalidRemoteHostAuthorization'],
  ]) {
    await t.test(name, async t => {
      const directory = await mkdtemp(join(scratch, 'invalid-accountless-checkpoints-'));
      t.after(() => rm(directory, {recursive: true, force: true}));
      await assert.rejects(remoteHost(t, protectedHost(undefined, settings), {directory}), error => {
        assert.equal(error.code, 'InstalledHostInitializationFailed');
        assert.equal((error.primaryFailure ?? error.cause).code, causeCode);
        return true;
      });
      await assertNoLegacyModelDatabases(join(directory, 'state'));
    });
  }
});

test('a claimed start with lost execution observation reconciles after restart',
  async t => {
    const childDirectory = process.env.ACTQL_TEST_CLAIMED_START_CRASH_DIRECTORY;
    const directory = childDirectory ?? await mkdtemp(join(scratch, 'unknown-run-'));
    if (childDirectory !== undefined) {
      const first = await remoteHost(t, protectedHost('allow', {
        faultInjection(name, detail) {
          if (name === 'physical_start_reserved') {
            writeFileSync(join(directory, 'reserved-run.json'), JSON.stringify(detail.ref));
            // A real process loss leaves the durable reservation unresolved.
            // Throwing here instead lets the setup owner confirm cleanup.
            process.exit(77);
          }
        },
      }), {directory});
      const client = await first.as('owner-token');
      const submissionRef = client.newSubmission({nonce: 'unknown-start'});
      writeFileSync(join(directory, 'original-submission.json'), JSON.stringify(submissionRef));
      await client.startSource(document, {format: 'json', submissionRef});
      await new Promise(resolve => setTimeout(resolve, 20000));
      assert.fail('The child must terminate at the physical reservation');
    }
    t.after(() => rm(directory, {recursive: true, force: true}));
    const file = fileURLToPath(import.meta.url);
    const keyFile = join(directory, 'host-crash-keys.json');
    await writeFile(keyFile, JSON.stringify({host: pem(hostKeys.privateKey),
      reviewer: pem(reviewerKeys.privateKey)}), {mode: 0o600});
    const {NODE_TEST_CONTEXT: _outerContext, ...environment} = process.env;
    const crashed = spawnSync(process.execPath, nodeTestArguments([
      '--test-name-pattern', '^a claimed start with lost execution observation reconciles after restart$', file]),
    {cwd: repository, encoding: 'utf8', timeout: 90000, killSignal: 'SIGKILL',
      maxBuffer: 4 * 1024 * 1024,
      env: {...environment, ACTQL_TEST_CLAIMED_START_CRASH_DIRECTORY: directory,
        ACTQL_TEST_HOST_CRASH_KEYS: keyFile}});
    assertPartialEffectSeedExit(crashed, file);
    const ref = JSON.parse(await readFile(join(directory, 'reserved-run.json'), 'utf8'));
    const submissionRef = JSON.parse(await readFile(join(directory, 'original-submission.json'), 'utf8'));
    const hostRoot = join(directory, 'state');
    await assert.rejects(access(join(hostRoot, 'requests', 'client-requests.sqlite3')), {code: 'ENOENT'});
    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    const db = new DatabaseSync(join(hostRoot, stateDirectory, journalDatabaseFile), {readOnly: true});
    try {
      const originals = db.prepare("SELECT namespace, CAST(body AS TEXT) AS wire FROM actql_records WHERE namespace IN " +
        "('client_runs', 'client_local_execution_owners', 'client_submitted_intents') ORDER BY namespace").all();
      assert.deepEqual(originals.map(row => row.namespace), ['client_local_execution_owners', 'client_runs', 'client_submitted_intents']);
      const [owner, run, submitted] = originals.map(row => JSON.parse(row.wire));
      assert.equal(owner.run_definition_cid, ref.runDefinitionCid);
      assert.equal(JSON.parse(run.run_definition).run_definition_cid, ref.runDefinitionCid);
      assert.equal(run.dispatch_reserved, true);
      assert.equal(run.physical_start_claimed, true);
      assert.equal(Object.hasOwn(submitted, 'run_state_original'), false, 'the combined Journal has no confirmed close');
    } finally {db.close();}
    const restarted = await remoteHost(t, protectedHost('allow'), {directory});
    const client = await restarted.as('owner-token');
    const original = await client.lookupSubmission(submissionRef);
    assert.equal(original.kind, 'ready');
    assert.deepEqual(original.admission.ref, ref);
    const attached = await client.attach(ref);
    const unknown = await attached.status();
    assert.equal(unknown.status, 'needs_reconciliation');
    assert.deepEqual(unknown.next_action,
      {kind: 'reconcile_run', reason: 'execution_unknown'});
    assert.equal(unknown.control.physical_stop, 'unknown');
    const ownerDatabase = new DatabaseSync(join(hostRoot, stateDirectory, journalDatabaseFile));
    try {
      const rows = ownerDatabase.prepare(`SELECT record_key, revision, body FROM actql_records
        WHERE namespace = 'client_local_execution_owners'`).all();
      assert.equal(rows.length, 1);
      const [actual] = rows;
      const owner = JSON.parse(Buffer.from(actual.body).toString('utf8'));
      const foreign = '00000000-0000-0000-0000-000000000000';
      assert.notEqual(owner.anchor_identity, foreign);
      const changed = Buffer.from(JSON.stringify({...owner, anchor_identity: foreign}));
      assert.equal(changed.length, actual.body.byteLength);
      const replace = ownerDatabase.prepare(`UPDATE actql_records SET body = ?
        WHERE namespace = 'client_local_execution_owners' AND record_key = ? AND revision = ?`);
      assert.equal(replace.run(changed, actual.record_key, actual.revision).changes, 1);
      try {
        const unchanged = await attached.reconcile();
        assert.equal(unchanged.status, 'needs_reconciliation');
        assert.deepEqual(unchanged.control, unknown.control);
        assert.equal(restarted.dispatches(), 0);
      } finally {
        assert.equal(replace.run(actual.body, actual.record_key, actual.revision).changes, 1);
      }
    } finally {ownerDatabase.close();}
    const reconciled = await attached.reconcile();
    assert.equal(reconciled.status, 'failed');
    assert.equal(reconciled.result_available, false);
    assert.deepEqual(reconciled.next_action, {kind: 'none'});
    assert.deepEqual(reconciled.control, {revision: unknown.control.revision + 1,
      cancellation_requested: false, physical_stop: 'confirmed'});
    assert.deepEqual(await attached.reconcile(), reconciled);
    assert.equal(restarted.dispatches(), 0);
    await restarted.close();
  });

function signedObservedDebugAuthorization() {
  const account = JSON.parse(runAcceptanceConfiguration('allow'));
  account.entries.unshift({entry_id: 'debug-control', outcome: 'allow',
    principal: {any_of: [owner]}, connection: {any_of: ['actql-remote-host']},
    resource: {any_of: ['run']}, operation: {any_of: ['pause', 'resume']}, exclusions: []});
  return protectedHost('allow', {accountConfiguration: canonicalJson(account)});
}

test('a signed observed Host resumes the original Debug Run and reopens its receipt',
  async t => {
    const directory = await mkdtemp(join(scratch, 'observed-debug-'));
    let activeHost;
    t.after(async () => {
      await activeHost?.close();
      await rm(directory, {recursive: true, force: true});
    });
    const authorization = signedObservedDebugAuthorization();
    const open = async () => activeHost = await remoteHost(t, authorization, {directory,
      observation: createHostObservationConnection({deliver() {}})});
    const host = await open();
    const client = await host.as('owner-token');
    const run = await client.start(JSON.parse(document), {executionProfile: 'debug'});
    const parked = await waitFor(async () => {
      const view = await run.inspect();
      return view.run_state.status === 'paused' ? view : undefined;
    });
    assert.equal(parked.run_state.stop_reason, 'entry');
    assert.deepEqual(parked.available_operations, ['inspect', 'resume']);
    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    const hostRoot = join(directory, 'state');
    await assert.rejects(access(join(hostRoot, 'requests', 'client-requests.sqlite3')), {code: 'ENOENT'});
    const combined = new DatabaseSync(join(hostRoot, stateDirectory, journalDatabaseFile), {readOnly: true});
    t.after(() => combined.close());
    const count = namespace => combined.prepare('SELECT COUNT(*) AS records FROM actql_records WHERE namespace = ?')
      .get(namespace).records;
    assert.equal(count('client_local_execution_owners'), 0);
    assert.equal(count('client_run_control_receipts'), 0);
    await client.close();
    await host.close();

    const reopened = await open();
    const resumedClient = await reopened.as('owner-token');
    const pausedRun = await resumedClient.attach(run.ref);
    const originalPark = await pausedRun.inspect();
    assert.equal(originalPark.run_state.status, 'paused');
    assert.equal(originalPark.run_state.stop_reason, 'entry');
    assert.equal(originalPark.run_state.control_revision, parked.run_state.control_revision);
    assert.deepEqual(originalPark.run_state.boundary, parked.run_state.boundary);
    assert.equal(originalPark.logical_map_cid, parked.logical_map_cid);
    assert.equal(reopened.dispatches(), 0);

    const command = await pausedRun.prepareResume({operationId: 'resume-entry',
      expectedRevision: parked.run_state.control_revision, until: 'terminal'});
    const connection = {mode: 'remote', owner: 'remote', durability: 'durable', consentRefs: [], runners: []};
    const limits = {maxWireBytes: 65536, maxNodes: 10000, maxDepth: 64};
    const beforeRefusals = combined.prepare('PRAGMA data_version').get().data_version;
    for (const [token, ref, control] of [
      ['reader-token', run.ref, command],
      ['owner-token', {...run.ref, authorityScopeCid: 'sha256:' + 'f'.repeat(64)}, undefined],
    ]) {
      const denied = await fetch(new URL('actql/client/0.1/' + (control ? 'resume-run' : 'lookup-control-operation'),
        reopened.options(token).endpoint), {
        method: 'POST', headers: {authorization: 'Bearer ' + token, 'content-type': 'application/json'},
        body: JSON.stringify({connection, ref, ...limits, ...(control ? {command: control} : {
          operationRef: {...resumeControlOperationRef(command), run_ref: ref},
        })}),
      });
      assert.equal(denied.status, 403);
    }
    assert.equal(combined.prepare('PRAGMA data_version').get().data_version, beforeRefusals);
    assert.equal(count('client_local_execution_owners'), 0);
    assert.equal(count('client_run_control_receipts'), 0);

    const accepted = await pausedRun.resume(command);
    assert.equal(accepted.state, 'found');
    assert.equal((await pausedRun.wait()).status, 'succeeded');
    assert.equal(count('client_local_execution_owners'), 1);
    assert.equal(count('client_run_control_receipts'), 1);
    assert.deepEqual(await pausedRun.result('answer').all(), [{id: 1}, {id: 2}]);
    await resumedClient.close();
    await reopened.close();

    const restarted = await open();
    const next = await restarted.as('owner-token');
    try {
      const restored = await next.attach(run.ref);
      assert.deepEqual(await restored.lookupControlOperation(accepted.receipt.operation_ref), accepted);
      assert.deepEqual(await restored.result('answer').all(), [{id: 1}, {id: 2}]);
      assert.equal(restarted.dispatches(), 0);
      assert.equal(count('client_local_execution_owners'), 1);
      assert.equal(count('client_run_control_receipts'), 1);
    } finally {
      await next.close();
      await restarted.close();
    }
  });

test('signed HTTPS rejects Debug serialization before creating a Run or entering Compute',
  {timeout: 30000}, async t => {
    const directory = await mkdtemp(join(scratch, 'debug-unsupported-serialization-'));
    const host = await remoteHost(t, signedObservedDebugAuthorization(), {directory,
      observation: createHostObservationConnection({deliver() {}})});
    const client = await host.as('owner-token');
    t.after(async () => {
      await client.close();
      await host.close();
      await rm(directory, {recursive: true, force: true});
    });
    const program = {version: 'actql/0.1', id: 'debug-unsupported-serialization', stages: [{
      id: 'source', inputs: {}, steps: [
        {values: {schema: {id: {type: 'number', nullable: false}}, rows: [{id: 1}]}, as: 'selected'},
        {serialize: {format: 'jsonl', fields: ['id'], name: 'one.jsonl', preserve_order: true}, as: 'attachment'},
      ], results: {answer: {from: 'attachment', fields: ['content', 'name', 'media_type', 'size_bytes', 'row_count']}},
    }], results: {answer: {from: {stage: 'source', result: 'answer'}}}};
    await assert.rejects(client.start(program, {executionProfile: 'debug'}), error => {
      assert.equal(error.code, 'SubmissionNotAccepted');
      assert.equal(error.outcome?.problem?.code, 'ClientProgramUnsupported');
      return true;
    });
    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    const db = new DatabaseSync(join(directory, 'state', stateDirectory, journalDatabaseFile), {readOnly: true});
    try {
      const {records} = db.prepare("SELECT COUNT(*) AS records FROM actql_records " +
        "WHERE namespace IN ('client_runs', 'client_local_execution_owners')").get();
      assert.equal(records, 0);
    } finally {db.close();}
    assert.equal(host.dispatches(), 0);
  });

test('a disconnected HTTPS resume still wakes the original Debug owner after receipt COMMIT',
  {timeout: 30000}, async t => {
    let resumeResponse, disconnected = false;
    const exec = DatabaseSync.prototype.exec;
    t.mock.method(DatabaseSync.prototype, 'exec', function (sql) {
      const result = exec.call(this, sql);
      if (resumeResponse === undefined || disconnected || sql !== 'COMMIT') return result;
      if (this.prepare("SELECT 1 FROM sqlite_schema WHERE name = 'actql_records'").get() === undefined) return result;
      if (this.prepare("SELECT 1 FROM actql_records WHERE namespace = 'client_run_control_receipts'").get() === undefined) {
        return result;
      }
      disconnected = true;
      // Notify the real HTTP observer synchronously before the Journal
      // returns this committed acceptance to the original Driver.
      resumeResponse.destroy();
      resumeResponse.emit('close');
      return result;
    });

    const host = await remoteHost(t, signedObservedDebugAuthorization(), {
      observation: createHostObservationConnection({deliver() {}}),
      httpObserver: {response(request, response) {
        if (request.url === '/actql/client/0.1/resume-run') resumeResponse = response;
      }},
    });
    const original = await host.as('owner-token');
    const resumer = await host.as('owner-token');
    t.after(async () => {await Promise.all([original.close(), resumer.close()]);});

    const run = await original.start(JSON.parse(document), {executionProfile: 'debug'});
    const park = await waitFor(async () => {
      const view = await run.inspect();
      return view.run_state.status === 'paused' ? view : undefined;
    });
    const attached = await resumer.attach(run.ref);
    const command = await attached.prepareResume({operationId: 'resume-with-disconnected-reply',
      expectedRevision: park.run_state.control_revision, until: 'terminal'});
    await assert.rejects(attached.resume(command));
    assert.equal(disconnected, true);
    const receipt = await run.lookupControlOperation(resumeControlOperationRef(command));
    assert.equal(receipt.state, 'found');
    assert.equal((await run.wait({signal: AbortSignal.timeout(15000)})).status, 'succeeded');
    assert.deepEqual(await run.result('answer').all(), [{id: 1}, {id: 2}]);
    assert.equal(host.dispatches(), 1);
  });

test('a committed Debug resume receipt survives process exit before the original claim', {timeout: 60000}, async t => {
  const fixture = process.env.ACTQL_TEST_COMMITTED_DEBUG_DIRECTORY;
  const open = directory => remoteHost(t, signedObservedDebugAuthorization(), {directory,
    observation: createHostObservationConnection({deliver() {}})});
  if (fixture !== undefined) {
    let armed = false;
    const exec = DatabaseSync.prototype.exec;
    t.mock.method(DatabaseSync.prototype, 'exec', function (sql) {
      const result = exec.call(this, sql);
      if (!armed || sql !== 'COMMIT') return result;
      const table = this.prepare("SELECT 1 FROM sqlite_schema WHERE name = 'actql_records'").get();
      if (table === undefined) return result;
      const receipts = this.prepare("SELECT COUNT(*) AS records FROM actql_records " +
        "WHERE namespace = 'client_run_control_receipts'").get().records;
      if (receipts === 1) process.exit(77);
      return result;
    });
    const host = await open(fixture);
    const client = await host.as('owner-token');
    const run = await client.start(JSON.parse(document), {executionProfile: 'debug'});
    const parked = await waitFor(async () => {
      const view = await run.inspect();
      return view.run_state.status === 'paused' ? view : undefined;
    });
    const command = await run.prepareResume({operationId: 'resume-before-process-exit',
      expectedRevision: parked.run_state.control_revision, until: 'terminal'});
    writeFileSync(join(fixture, 'debug-operation.json'), JSON.stringify(resumeControlOperationRef(command)));
    armed = true;
    await run.resume(command);
    assert.fail('The process must exit after the receipt COMMIT');
  }
  const directory = await mkdtemp(join(scratch, 'debug-resume-commit-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const file = fileURLToPath(import.meta.url);
  const keyFile = join(directory, 'host-crash-keys.json');
  await writeFile(keyFile, JSON.stringify({host: pem(hostKeys.privateKey),
    reviewer: pem(reviewerKeys.privateKey)}), {mode: 0o600});
  const {NODE_TEST_CONTEXT: _outerContext, ...environment} = process.env;
  const crashed = spawnSync(process.execPath, nodeTestArguments([
    '--test-name-pattern', '^a committed Debug resume receipt survives process exit before the original claim$', file]), {
    cwd: repository, encoding: 'utf8', timeout: 45000, killSignal: 'SIGKILL', maxBuffer: 4 * 1024 * 1024,
    env: {...environment, ACTQL_TEST_COMMITTED_DEBUG_DIRECTORY: directory, ACTQL_TEST_HOST_CRASH_KEYS: keyFile},
  });
  assertPartialEffectSeedExit(crashed, file);
  const operation = JSON.parse(await readFile(join(directory, 'debug-operation.json'), 'utf8'));
  const reopened = await open(directory);
  const client = await reopened.as('owner-token');
  try {
    const original = await client.attach(operation.run_ref);
    const answer = await original.lookupControlOperation(operation);
    assert.equal(answer.state, 'found');
    assert.deepEqual(answer.receipt.operation_ref, operation);
    assert.equal(reopened.dispatches(), 0);
    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    const db = new DatabaseSync(join(directory, 'state', stateDirectory, journalDatabaseFile), {readOnly: true});
    try {
      assert.deepEqual(db.prepare("SELECT namespace FROM actql_records WHERE namespace IN " +
        "('client_local_execution_owners', 'client_run_control_receipts') ORDER BY namespace").all()
        .map(row => row.namespace), ['client_run_control_receipts']);
      const {wire} = db.prepare("SELECT CAST(body AS TEXT) AS wire FROM actql_records WHERE namespace = 'client_runs'").get();
      assert.equal(JSON.parse(wire).physical_start_claimed, false);
      assert.equal(Object.hasOwn(JSON.parse(wire), 'debug_park'), false);
    } finally {db.close();}
  } finally {
    await client.close();
    await reopened.close();
  }
});

test('a late Host observation failure does not overwrite publication',
  async t => {
    const host = await remoteHost(t, protectedHost('allow', {
      faultInjection(name) {
        if (name === 'computed') throw new Error('LateObservationFailure');
      },
    }));
    const client = await host.as('owner-token');
    const execution = await client.startSource(document, {format: 'json',
      submissionRef: client.newSubmission({nonce: 'late-observation'})});
    assert.equal((await execution.wait()).status, 'succeeded');
    assert.deepEqual(await execution.result('answer').all(),
      [{id: 1}, {id: 2}]);
    assert.equal(host.dispatches(), 1);
  });

test('installed Host bounds unfinished decisions across distinct requests',
  async t => {
    let finish;
    let calls = 0;
    const host = await remoteHost(t, protectedHost('delegate', {
      decisionTimeoutMs: 10, maxInFlightDecisions: 1,
      decide: () => {
        calls++;
        return new Promise(resolve => { finish = resolve; });
      },
    }));
    const client = await host.as('owner-token');
    for (const requestId of ['unfinished-one', 'unfinished-two']) {
      const submissionRef = client.newSubmission({nonce: requestId});
      await assertPreparationRefused(client, document, submissionRef, 'ACTQL_E_DELEGATION_UNAVAILABLE');
    }
    assert.equal(calls, 1);
    assert.equal(host.dispatches(), 0);
    finish({decision: 'unavailable'});
    await new Promise(resolve => setImmediate(resolve));
    await assertPreparationRefused(client, document,
      client.newSubmission({nonce: 'unfinished-three'}), 'ACTQL_E_DELEGATION_UNAVAILABLE');
    assert.equal(calls, 2);
    finish({decision: 'unavailable'});
  });

test('delegate immediate permit runs and immediate reject records nothing',
  async t => {
    let answer = 'permit';
    let authority = 'host-policy';
    let calls = 0;
    const host = await remoteHost(t, protectedHost('delegate', {
      decide(view) {
        calls++;
        assert.equal(view.boundary, 'preparation');
        assert.deepEqual(view.answeringAuthorities, ['host-policy']);
        return {decision: answer, subject: view.subject, authority};
      },
      answeringAuthorities: ['host-policy']}));
    const client = await host.as('owner-token');
    const permitted = await client.startSource(document, {format: 'json',
      submissionRef: client.newSubmission({nonce: 'permit-a'})});
    assert.equal((await permitted.wait()).status, 'succeeded');
    answer = 'reject';
    await assertPreparationRefused(client, document,
      client.newSubmission({nonce: 'reject-a'}), 'ACTQL_E_DELEGATION_REJECTED');
    answer = 'defer';
    await assertPreparationRefused(client, document,
      client.newSubmission({nonce: 'defer-a'}), 'ACTQL_E_DELEGATION_UNAVAILABLE');
    answer = 'permit';
    authority = 'other-policy';
    await assertPreparationRefused(client, document,
      client.newSubmission({nonce: 'foreign-permit-a'}), 'ACTQL_E_DELEGATION_UNAVAILABLE');
    assert.equal(calls, 4);
    assert.equal(host.dispatches(), 1);
    assert.deepEqual((await (await host.as('reviewer-token'))
      .checkpoints()).items, []);
  });

for (const sourceBacked of [false, true]) {
test(`a completed Host decision returns its capacity while its ${sourceBacked ? 'Source' : 'Values'} Run is still active`, async t => {
  const entered = Promise.withResolvers();
  const release = Promise.withResolvers();
  let calls = 0;
  let starts = 0;
  let input = document, installation = {}, accountConfiguration;
  if (sourceBacked) {
    const directory = await mkdtemp(join(scratch, 'source-decision-capacity-'));
    t.after(() => rm(directory, {recursive: true, force: true}));
    const fixture = await loadTwoSourceFixtures(join(repository, 'adapters/host-node/fixtures/two-source'));
    const {profiles, hostCapacityPolicy} = await installTwoSourceFixtures({root: directory, fixture, duckdb});
    const profile = JSON.parse(await readFile(profiles.left, 'utf8'));
    const sourceAccount = JSON.parse(profile.accountConfigurationWire);
    sourceAccount.entries[0].outcome = 'delegate';
    profile.accountConfigurationWire = canonicalJson(sourceAccount);
    await writeFile(profiles.left, canonicalJson(profile));
    const hostAccount = JSON.parse(runAcceptanceConfiguration('allow'));
    hostAccount.entries[0].resource.any_of = ['result/single_source', 'run'];
    hostAccount.entries[1].resource = {all: true};
    hostAccount.entries[1].connection = {all: true};
    accountConfiguration = canonicalJson(hostAccount);
    installation = {directory, sourceProfilePath: profiles.left, hostCapacityPolicy};
    input = fixture.leftOnly;
  }
  const host = await remoteHost(t, protectedHost('delegate', {
    ...(accountConfiguration === undefined ? {} : {accountConfiguration}),
    maxRetainedDecisions: 1,
    answeringAuthorities: ['host-policy'],
    decide(view) {
      calls++;
      return {decision: 'permit', subject: view.subject, authority: 'host-policy'};
    },
  }), {...installation, async beforeDispatch() {
    if (++starts === 1) {
      entered.resolve();
      await release.promise;
    }
  }});
  const client = await host.as('owner-token');
  const signal = AbortSignal.timeout(10000);
  const submit = nonce => client.startSource(input, {format: 'json',
    submissionRef: client.newSubmission({nonce}), signal});
  const first = submit('held-dispatch');
  void first.catch(entered.reject);
  const didEnter = await Promise.race([entered.promise.then(() => true),
    new Promise(resolve => signal.addEventListener('abort', () => resolve(false), {once: true}))]);
  let second;
  try {
    assert.equal(didEnter, true);
    second = await submit('independent-dispatch');
    assert.equal(calls, 2);
  } finally {
    release.resolve();
  }
  const original = await first;
  for (const run of [original, second]) {
    assert.equal((await run.wait({signal})).status, 'succeeded');
  }
  assert.notDeepEqual(original.ref, second.ref);
  assert.equal(host.dispatches(), 2);
  assert.equal(calls, 2);
  await client.close();
  await host.close();
});
}

test('an accepted Host permit starts only on explicit cold resubmission, at most once', {timeout: 60000}, async t => {
  const childDirectory = process.env.ACTQL_TEST_STOP_ACCEPTED_PERMIT;
  if (childDirectory !== undefined) {
    let calls = 0;
    const exec = DatabaseSync.prototype.exec;
    t.mock.method(DatabaseSync.prototype, 'exec', function (sql) {
      const result = exec.call(this, sql);
      if (sql !== 'COMMIT') return result;
      let rows;
      try {
        rows = this.prepare("SELECT CAST(body AS TEXT) AS wire FROM actql_records WHERE namespace = 'client_runs'").all();
      } catch (cause) {
        if (!/no such table: actql_records/u.test(cause.message)) throw cause;
      }
      if (rows?.length !== 1) return result;
      const run = JSON.parse(rows[0].wire);
      assert.equal(calls, 1);
      assert.equal(run.dispatch_reserved, false);
      assert.equal(run.physical_start_claimed, false);
      writeFileSync(join(childDirectory, 'accepted-permit.json'), run.run_definition);
      // The acceptance Write has committed, but dispatch has no reservation.
      process.exit(77);
    });
    const host = await remoteHost(t, protectedHost('delegate', {
      answeringAuthorities: ['host-policy'],
      decide(view) {
        calls++;
        return {decision: 'permit', subject: view.subject, authority: 'host-policy'};
      },
    }), {directory: childDirectory});
    const owner = await host.as('owner-token');
    const submissionRef = owner.newSubmission({nonce: 'cold-permit'});
    writeFileSync(join(childDirectory, 'original-submission.json'), JSON.stringify(submissionRef));
    await owner.startSource(document, {format: 'json', submissionRef});
    assert.fail('The child must stop after the Run admission COMMIT');
  }
  const directory = await mkdtemp(join(scratch, 'accepted-permit-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const file = fileURLToPath(import.meta.url);
  const keyFile = join(directory, 'host-crash-keys.json');
  await writeFile(keyFile, JSON.stringify({host: pem(hostKeys.privateKey),
    reviewer: pem(reviewerKeys.privateKey)}), {mode: 0o600});
  const {NODE_TEST_CONTEXT: _outerContext, ...environment} = process.env;
  const crashed = spawnSync(process.execPath, nodeTestArguments([
    '--test-name-pattern', '^an accepted Host permit starts only on explicit cold resubmission, at most once$', file]),
  {cwd: repository, encoding: 'utf8', timeout: 30000, killSignal: 'SIGKILL',
    maxBuffer: 4 * 1024 * 1024,
    env: {...environment, ACTQL_TEST_STOP_ACCEPTED_PERMIT: directory, ACTQL_TEST_HOST_CRASH_KEYS: keyFile}});
  assertPartialEffectSeedExit(crashed, file);
  const definition = JSON.parse(await readFile(join(directory, 'accepted-permit.json'), 'utf8'));
  const submissionRef = JSON.parse(await readFile(join(directory, 'original-submission.json'), 'utf8'));
  let calls = 0;
  const authorization = protectedHost('delegate', {
    answeringAuthorities: ['host-policy'],
    decide(view) {
      calls++;
      return {decision: 'reject', subject: view.subject, authority: 'host-policy'};
    },
  });
  const host = await remoteHost(t, authorization, {directory});
  const owner = await host.as('owner-token');
  const ready = await owner.lookupSubmission(submissionRef);
  assert.equal(ready.kind, 'ready');
  assert.equal(ready.admission.ref.runDefinitionCid, definition.run_definition_cid);
  await (await owner.attach(ready.admission.ref)).status();
  assert.equal(calls, 0);
  assert.equal(host.dispatches(), 0);
  const replay = () => owner.startSource(document, {format: 'json', submissionRef});
  const executions = await Promise.all([replay(), replay()]);
  for (const execution of executions) {
    assert.deepEqual(execution.ref, ready.admission.ref);
    assert.equal((await execution.wait()).status, 'succeeded');
    assert.deepEqual(await execution.result('answer').all(), [{id: 1}, {id: 2}]);
  }
  assert.equal(calls, 0);
  assert.equal(host.dispatches(), 1);
  await host.close();
  const startedHost = await remoteHost(t, authorization, {directory});
  const startedOwner = await startedHost.as('owner-token');
  const reused = await startedOwner.startSource(document, {format: 'json', submissionRef});
  assert.deepEqual(reused.ref, ready.admission.ref);
  assert.equal((await reused.wait()).status, 'succeeded');
  assert.equal(calls, 0);
  assert.equal(startedHost.dispatches(), 0);
  await startedHost.close();
});

for (const account of ['inline Delegate', 'a live Account file', 'an Account file starting at Delegate']) {
  test(`signed HTTPS preserves preparation refusal for ${account}`, async t => {
    const directory = await mkdtemp(join(scratch, 'signed-delegate-'));
    t.after(() => rm(directory, {recursive: true, force: true}));
    const physicalDirectory = await realpath(directory);
    const recorder = registerSqliteOpenRecorder();
    t.after(() => recorder.deregister());
    const firstOpen = sqliteOpens.length;
    const accountConfig = account === 'inline Delegate' ? undefined : join(directory, 'account.json');
    if (accountConfig !== undefined) {
      const startup = account === 'a live Account file' ? 'allow' : 'delegate';
      await writeFile(accountConfig, runAcceptanceConfiguration(startup), {mode: 0o600});
    }
    const authorization = accountConfig === undefined
      ? protectedHost('delegate') : protectedHost(undefined, {accountConfig});
    const host = await remoteHost(t, authorization, {directory});
    const client = await host.as('owner-token');
    t.after(() => client.close());
    const submissionRef = client.newSubmission({nonce: 'signed-delegate'});
    if (account === 'a live Account file') {
      await writeFile(accountConfig, runAcceptanceConfiguration('delegate'), {mode: 0o600});
    }
    await assert.rejects(client.startSource(document, {format: 'json', submissionRef}),
      {code: 'SubmissionPreparationFailed'});
    assert.equal(host.dispatches(), 0);
    await assertNoLegacyModelDatabases(join(directory, 'state'));
    assert.deepEqual(sqliteOpens.slice(firstOpen).filter(path => path.startsWith(physicalDirectory + '/') &&
      /(?:client-requests|checkpoint-journal|effect-ledger|delivery-attempts)\.sqlite3$/u.test(path)), []);
    await client.close();
  });
}

const oldStoreMarker = ['publication/store.json',
  canonicalJson({version: 'actql-local-publication-store/0.1', isolation: 'execution-namespace',
    store_authority_cid: 'sha256:' + '0'.repeat(64)})];
for (const transport of ['Local', 'HTTPS']) {
  for (const [kind, files, code] of [
    ['a standalone Store marker', [oldStoreMarker], 'LocalAccountJournalOriginalUnavailable'],
    ['an unrecognized file', [['unknown.bin', Buffer.from([0, 1, 255])]], 'LocalAccountJournalOriginalUnavailable'],
    ['a standalone Store with a legacy owner lease', [oldStoreMarker,
      ['publication/owner-lease', '12345678-1234-1234-1234-123456789abc']], 'LegacyPublicationStoreFormat'],
  ]) {
    test(`public ${transport} refuses ${kind} without changing the Host root`, async t => {
      const root = await mkdtemp(join(scratch, 'refused-host-root-'));
      t.after(() => rm(root, {recursive: true, force: true}));
      for (const [path, bytes] of files) {
        const original = join(root, path);
        await mkdir(dirname(original), {recursive: true});
        await writeFile(original, bytes);
      }
      const snapshot = async () => {
        const paths = ['.', ...(await readdir(root, {recursive: true})).sort()];
        return Promise.all(paths.map(async path => {
          const original = join(root, path);
          const stat = await lstat(original, {bigint: true});
          return {path, dev: stat.dev, ino: stat.ino, mode: stat.mode, mtimeNs: stat.mtimeNs,
            bytes: stat.isFile() ? await readFile(original) : undefined};
        }));
      };
      const before = await snapshot();
      const recorder = registerSqliteOpenRecorder();
      t.after(() => recorder.deregister());
      const firstOpen = sqliteOpens.length;
      const authorization = {accountConfiguration: runAcceptanceConfiguration('allow')};
      const open = () => transport === 'Local'
        ? connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {directory: root, authorization}})
        : openInstalledRemoteHttpHost({directory: root, authorization, authenticate: () => owner});
      await assert.rejects(open(), error =>
        (error.primaryFailure ?? error.cause ?? error).code === code);
      assert.deepEqual(sqliteOpens.slice(firstOpen), []);
      assert.deepEqual(await snapshot(), before);
    });
  }
}

test('signed HTTPS refuses a root with both existing Journal layouts', async t => {
  const legacy = await mkdtemp(join(scratch, 'mixed-legacy-'));
  const combined = await mkdtemp(join(scratch, 'mixed-combined-'));
  t.after(() => Promise.all([legacy, combined].map(root => rm(root, {recursive: true, force: true}))));
  const combinedHost = await remoteHost(t, {accountConfiguration: runAcceptanceConfiguration('allow')},
    {directory: combined});
  await combinedHost.close();
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const legacyRoot = join(legacy, 'state');
  const marker = join(legacyRoot, 'host-format.json');
  const legacyDatabases = [join(legacyRoot, 'requests', 'client-requests.sqlite3'),
    join(legacyRoot, 'checkpoints', 'journal', 'checkpoint-journal.sqlite3')];
  for (const file of legacyDatabases) {
    await mkdir(dirname(file), {recursive: true});
    await writeFile(file, 'retired journal');
  }
  await writeFile(marker, JSON.stringify({version: 'actql-local-host-root/0.1',
    isolation: 'execution-namespace'}));
  const mixedState = join(legacyRoot, stateDirectory);
  await mkdir(mixedState);
  const combinedDatabase = join(mixedState, journalDatabaseFile);
  await copyFile(join(combined, 'state', stateDirectory, journalDatabaseFile), combinedDatabase);
  const originals = [marker, combinedDatabase, ...legacyDatabases];
  const before = await Promise.all(originals.map(path => readFile(path)));
  const recorder = registerSqliteOpenRecorder();
  t.after(() => recorder.deregister());
  const firstOpen = sqliteOpens.length;
  await assert.rejects(openInstalledRemoteHttpHost({
    directory: legacyRoot, authorization: protectedHost('deny'),
    authenticate: () => userInfo().username,
    beforeDispatch: () => assert.fail('a mixed root must not dispatch'),
  }), error => (error.primaryFailure ?? error.cause ?? error).code === 'UnknownHostRootFormat');
  assert.deepEqual(await Promise.all(originals.map(path => readFile(path))), before);
  assert.deepEqual(sqliteOpens.slice(firstOpen), []);
});

for (const readDecision of ['deny']) {
  test(`acquired Effect read ${readDecision} ends without Preview or write`,
    async t => {
      const directory = await mkdtemp(join(scratch, 'acquired-effect-refusal-'));
      t.after(() => rm(directory, {recursive: true, force: true}));
      const sourceProfilePath = await installedReadFixture(directory,
        readDecision);
      const fixture = await effectFixture();
      const program = JSON.parse(readDocument);
      delete program.params;
      program.stages = program.stages.slice(0, 2);
      program.stages[0].steps[0].filter = 'id > 1';
      program.stages[1].effects = JSON.parse(fixture.document).stages[0].effects;
      program.stages[1].effects.save.update.from.result = 'r';
      program.results = {answer: {from: {stage: 'compute_a', result: 'r'}}};
      let providerPreparations = 0;
      const managed = referenceEffectManagedFixture(await import(new URL('../../_build/js/release/build/' +
        'connectors_builtin_node/connectors_builtin_node.js', import.meta.url)), fixture.effectIds,
      program.stages.findIndex(stage => stage.effects !== undefined));
      const effectInstallation = createInstalledEffectSite({
        prepareManagedPlan: managed.prepareManagedPlan,
        environmentWire: fixture.environmentWire,
        prepareCaptured() {
          providerPreparations++;
          assert.fail('Read refusal must precede Effect preparation');
        },
        prepareRecovered() { assert.fail('No resumable captured Effect'); },
        prepareJournalRecovery() { assert.fail('Read refusal must leave no approved Effect to recover'); },
      });
      const diagnostics = [];
      const configuration = JSON.parse(effectCommitConfiguration());
      configuration.entries[1].connection = {all: true};
      configuration.entries[1].resource = {all: true};
      const authorization = () => protectedHost(undefined, {
        accountConfiguration: canonicalJson(configuration),
        observe: (name, detail) => diagnostics.push({name, detail}),
      });
      const options = {directory, sourceProfilePath, effectInstallation};
      const first = await remoteHost(t, authorization(), options);
      const client = await first.as('owner-token');
      const submitted = await client.startSource(canonicalJson(program), {
        format: 'json', submissionRef: client.newSubmission({nonce: `acquired-effect-${readDecision}`})});
      await waitFor(async () => (await submitted.status()).status === 'failed');
      assert.equal(providerPreparations, 0);
      assert.deepEqual((await (await first.as('reviewer-token'))
        .checkpoints()).items, []);
      assert.ok(diagnostics.some(({name, detail}) =>
        name === 'dispatch_failed' && detail.ref.runDefinitionCid === submitted.ref.runDefinitionCid &&
        detail.code ===
          (readDecision === 'deny' ? 'ExecutionAuthorizationDenied'
            : 'ExecutionAuthorizationDeferralUnsupported')),
      JSON.stringify(diagnostics));
      await first.close();
      const restarted = await remoteHost(t, authorization(), options);
      const retained = await (await restarted.as('owner-token'))
        .attach(submitted.ref);
      assert.equal((await retained.status()).status, 'failed');
      assert.equal(providerPreparations, 0);
      await restarted.close();
      await assertNoLegacyModelDatabases(join(directory, 'state'));
    });
}

test('public HTTPS refuses an Effect Site without journal capture and recovery', async t => {
  const fixture = await effectFixture();
  const directory = await mkdtemp(join(scratch, 'effect-without-recovery-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const physicalDirectory = await realpath(directory);
  const recorder = registerSqliteOpenRecorder();
  t.after(() => recorder.deregister());
  const firstOpen = sqliteOpens.length;
  const effectInstallation = {
    environmentWire: fixture.environmentWire,
    execute() { assert.fail('an unsupported Effect Site must not execute'); },
    resume() { assert.fail('an unsupported Effect Site must not resume'); },
  };
  await assert.rejects(remoteHost(t, {
    ...protectedHost(undefined), accountConfiguration: effectCommitConfiguration(),
  }, {directory, effectInstallation}), {code: 'ClientExecutionProfileUnsupported'});
  assert.deepEqual(sqliteOpens.slice(firstOpen).filter(path =>
    path.startsWith(physicalDirectory + '/')), []);
});

// DCI-R8 intent conflict belongs to the supported epoch-bound operation.
// Historical bare lookup is observation only and cannot replace this control.
test('same submitted identity preserves one Run and refuses changed intent', async t => {
  const host = await remoteHost(t, protectedHost('allow'));
  const client = await host.as('owner-token');
  const submissionRef = client.newSubmission({nonce: 'same-original-intent'});
  const first = await client.startSource(document, {format: 'json', submissionRef});
  assert.equal((await first.wait()).status, 'succeeded');
  assert.deepEqual(await first.result('answer').all(), [{id: 1}, {id: 2}]);
  const original = await client.lookupSubmission(submissionRef);
  assert.equal(original.kind, 'ready');
  assert.deepEqual(original.admission.ref, first.ref);
  assert.deepEqual((await client.startSource(document, {format: 'json', submissionRef})).ref, first.ref);
  const changed = JSON.parse(document);
  changed.stages[0].steps[0].values.rows = [{id: 999}];
  const changedText = JSON.stringify(changed);
  const changedAttempt = {operation: 'submit', attemptId: 'changed-intent-attempt'};
  const changedIntentCid = contentCid({version: 'actql-submitted-intent/0.1',
    intent: {kind: 'aql', input: {text: changedText, format: 'json'}, parameters: null}});
  await assert.rejects(client.startSource(changedText,
    {format: 'json', submissionRef, attemptId: changedAttempt.attemptId}), error => {
    // The Owner's invocation-bound conflict is distinct from transport
    // uncertainty and leaves the original durable submission untouched.
    assert.equal(error.code, 'SubmissionConflict');
    assert.equal(error.cause, undefined);
    assert.deepEqual(getSubmissionAttempt(error), {
      kind: 'conflict', reason: 'intent', attemptRef: changedAttempt,
      submissionRef, intentCid: changedIntentCid});
    assert.deepEqual(error.attemptRef, changedAttempt);
    assert.notEqual(changedIntentCid, original.intentCid);
    assert.equal(getSubmissionOutcome(error), undefined);
    // The closed typed response uses the ordinary control transport; an HTTP
    // success status does not convert its conflict into submission acceptance.
    assert.deepEqual(host.responses.at(-1), {
      path: '/actql/client/0.1/submit-intent', status: 200});
    assert.deepEqual(error.submissionRef, submissionRef);
    return true;
  });
  assert.deepEqual(await client.lookupSubmission(submissionRef), original);
  assert.deepEqual(await (await client.attach(first.ref)).result('answer').all(), [{id: 1}, {id: 2}]);
  assert.equal(host.dispatches(), 1);
});

// Child-only test for the original constructor and its retained cleanup.
if (process.env.ACTQL_TEST_EFFECT_CONSTRUCTOR_FAILURE === '1') {
  test('combined Effect constructor cleanup fixture', async t => {
    const directory = process.env.ACTQL_TEST_HOST_CRASH_ROOT;
    const fixture = await effectFixture();
    const constructorPrimary = new Error('ReferenceCaptureUnavailable');
    let constructorOwner, constructorRejected, retirement;
    let allowInputRelease = false, allowDispose = false, inputReleases = 0, resourceCloses = 0;
    const managed = referenceEffectManagedFixture(await import(new URL('../../_build/js/release/build/' +
      'connectors_builtin_node/connectors_builtin_node.js', import.meta.url)));
    const effectInstallation = createInstalledEffectSite({
      prepareManagedPlan: managed.prepareManagedPlan,
      environmentWire: fixture.environmentWire,
      privateEvidenceKey: Buffer.alloc(32, 74),
      prepareJournalRecovery() { assert.fail('An uncompleted constructor has no recoverable Effect'); },
      targetReadAuthorization: {accountConfiguration: effectCommitConfiguration(),
        context: {principal: owner, contextCid: contentCid({targetFixture: directory})}},
      targetReadInventory: () => [{readTuple: {connection: 'reference', resource: 'records', operation: 'read'},
        physicalBinding: {version: 'fixture-effect-target/0.1', mappings: [...fixture.mappingCids]}}],
      async prepareCaptured(facts) {
        assert.equal(typeof facts.retainEffectCapture, 'function');
        const constructorRun = facts.managedEffect;
        try {
          return await managed.stage({...facts, retainConstructionOwner(owner) {
            constructorOwner = owner;
            facts.retainConstructionOwner({...owner, async close() {
              const before = checked(facts.moon.clientProgramInstalledManagedRunAccounting(constructorRun.value));
              const closed = await owner.close();
              if (closed) {
                retirement = {before,
                  after: checked(facts.moon.clientProgramInstalledManagedRunAccounting(constructorRun.value))};
                assert.equal(await owner.close(), true);
                assert.deepEqual(checked(facts.moon.clientProgramInstalledManagedRunAccounting(constructorRun.value)),
                  retirement.after);
              }
              return closed;
            }});
          }}, false, async owned => {
            const inputs = checked(facts.moon.clientProgramPinEffectSources(facts.checkedHost, 2));
            owned.retainInputCleanup(() => {
              inputReleases++;
              if (!allowInputRelease) return false;
              facts.moon.clientProgramReleaseEffectInputs(inputs);
              return true;
            });
            owned.controlConstruction.retainInputs(inputs);
            owned.beginConstruction();
            const resource = await fsPromises.open(join(directory, 'constructor-resource'), 'wx');
            owned.retainStageCleanup(async () => {
              resourceCloses++;
              if (!allowDispose) return false;
              await resource.close();
              assert.equal(resource.fd, -1);
              return true;
            });
            throw constructorPrimary;
          });
        } catch (error) {
          constructorRejected = error;
          throw error;
        }
      },
      prepareRecovered() { assert.fail('An uncompleted constructor has no recovered Stage'); },
    });
    const configuration = JSON.parse(effectCommitConfiguration('allow', 'delegate'));
    configuration.entries.push({entry_id: 'partial-run-observation', outcome: 'allow',
      principal: {any_of: [owner]}, connection: {any_of: ['actql-remote-host']},
      resource: {any_of: ['result/rows', 'run']}, operation: {any_of: ['read']}, exclusions: []});
    configuration.entries.sort((left, right) => left.entry_id < right.entry_id ? -1 : left.entry_id > right.entry_id ? 1 : 0);
    const host = await remoteHost(t, protectedHost(undefined, {
      accountConfiguration: canonicalJson(configuration), checkpointTtlMs: 30000, resumeAfterAnswer: false,
    }), {directory, effectInstallation});
    const client = await host.as('owner-token');
    const submissionRef = client.newSubmission({nonce: 'effect-constructor-failure'});
    await client.startSource(fixture.document, {format: 'json', submissionRef});
    await waitFor(() => constructorRejected !== undefined);
    assert.equal(constructorRejected, constructorPrimary);
    assert.equal(constructorOwner.status().pending, true);
    await assert.rejects(host.close(), {code: 'ClientDispatchCleanupPending'});
    assert.equal(resourceCloses, 0, 'live input pins precede physical cleanup');
    allowInputRelease = true;
    await assert.rejects(host.close(), {code: 'ClientDispatchCleanupPending'});
    assert.equal(constructorOwner.status().pending, true);
    assert.equal(retirement, undefined, 'a refused resource close never refunds the real constructor');
    allowDispose = true;
    await host.close();
    assert.equal(constructorOwner.status().pending, false);
    assert(inputReleases >= 2);
    assert.equal(resourceCloses, 2, 'the same original resource is retried, never reopened');
    assert.equal(retirement.after[10], retirement.before[10] - 1n,
      'exactly the original constructor reservation retired');
    assert.equal(retirement.before[9], retirement.after[9], 'cleanup does not rewrite actual Holding count');
    assert(retirement.before[15] + retirement.before[16] > retirement.after[15] + retirement.after[16],
      'its retained backing retired');
    assert(retirement.before[17] > retirement.after[17], 'its execution backing retired');
    assert.deepEqual(retirement.before.slice(6, 8), retirement.after.slice(6, 8),
      'cleanup never resets cumulative planning or attempts');
    await host.close();
    assert.equal(resourceCloses, 2, 'another Host close does not close the original resource again');
    const root = join(directory, 'state');
    await assertNoLegacyModelDatabases(root);
    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    const database = new DatabaseSync(join(root, stateDirectory, journalDatabaseFile), {readOnly: true});
    try {
      assert.equal(database.prepare('SELECT count(*) AS count FROM actql_records WHERE namespace = ?')
        .get('client_effect_ledger_entries').count, 0, 'the failed constructor does not reserve a physical dispatch');
    } finally { database.close(); }
  });
}

test('HTTPS reopens the original Table Review and refuses its artifact and byte CIDs', async t => {
  t.mock.timers.enable({apis: ['Date'], now: Date.now()});
  const directory = await mkdtemp(join(scratch, 'table-review-reopen-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const fixture = await tableCatalogFixture(directory, owner, 'succeeded');
  await withTableCatalogHost(t, directory, {...fixture, installTable: false}, false,
    as => as('owner-token'));
  const {checkpoint, review, bytesCid} = await withTableCatalogHost(t, directory, fixture, false, async as => {
    const submitter = await as('owner-token');
    const run = await submitter.startSource(fixture.document, {format: 'json',
      submissionRef: submitter.newSubmission({nonce: 'table-review-reopen'})});
    await waitFor(async () => (await run.status()).status === 'waiting_checkpoint');
    const reviewer = await as('reviewer-token');
    const [checkpoint] = (await reviewer.checkpoints()).items;
    assert.equal(checkpoint.kind, 'effect_set');
    const review = await reviewer.reviewCheckpoint(checkpoint);
    const bytesCid = 'sha256:' + createHash('sha256').update(review.bytes).digest('hex');
    assert.equal(review.checkpointCid, checkpoint.checkpointCid);
    assert.equal(review.artifactCid, checkpoint.reviewProjectionCid);
    assert.equal(await reviewBytesMatchCid(review.bytes, review.artifactCid), true);
    assert.notEqual(bytesCid, review.artifactCid);
    return {checkpoint, review, bytesCid};
  });
  const custody = () => readTableJournal(directory, database => {
    const entries = database.prepare(`SELECT record_key, revision, body FROM actql_records
      WHERE namespace = 'effect_review_custody' ORDER BY record_key`).all();
    return entries.map(({record_key, revision, body}) => ({
      checkpointCid: record_key, revision, storedBytes: body.length,
      storedDigest: createHash('sha256').update(body).digest('hex'),
    }));
  });
  const before = custody();
  assert.equal(before.length, 1);
  assert.equal(before[0].checkpointCid, checkpoint.checkpointCid);
  assert.ok(before[0].storedBytes > review.bytes.length);
  await withTableCatalogHost(t, directory, fixture, false, async as => {
    const reviewer = await as('reviewer-token');
    assert.deepEqual(await reviewer.reviewCheckpoint(checkpoint, {maxBytes: review.bytes.length}), review);
    await assert.rejects(reviewer.reviewCheckpoint(checkpoint, {maxBytes: review.bytes.length - 1}),
      {code: 'CheckpointReviewTooLarge'});
    for (const cid of [bytesCid, review.artifactCid, checkpoint.requiredArtifact.cid]) {
      await assert.rejects(reviewer.reviewCheckpoint(cid), {code: 'CheckpointReviewDenied'});
    }
    for (const cid of [bytesCid, checkpoint.requiredArtifact.cid]) {
      await assert.rejects(reviewer.reviewCheckpoint({...checkpoint, reviewProjectionCid: cid}),
        {code: 'ReviewIntegrityFailed'});
    }
    assert.deepEqual(await reviewer.reviewCheckpoint(checkpoint), review);
  });
  assert.deepEqual(custody(), before, 'bounds and other artifact identities cannot replace the original holding');
  await assert.rejects(fixture.sentRequests(), {code: 'ENOENT'});
});
