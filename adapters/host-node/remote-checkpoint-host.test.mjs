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
      'physicalHoldingReaders', 'semanticReaders', 'physicalRecordWriters'];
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




const tableCaptureCrashTest = 'HTTPS cold start retires a Table capture committed before its Checkpoint';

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










function signedObservedDebugAuthorization() {
  const account = JSON.parse(runAcceptanceConfiguration('allow'));
  account.entries.unshift({entry_id: 'debug-control', outcome: 'allow',
    principal: {any_of: [owner]}, connection: {any_of: ['actql-remote-host']},
    resource: {any_of: ['run']}, operation: {any_of: ['pause', 'resume']}, exclusions: []});
  return protectedHost('allow', {accountConfiguration: canonicalJson(account)});
}











const oldStoreMarker = ['publication/store.json',
  canonicalJson({version: 'actql-local-publication-store/0.1', isolation: 'execution-namespace',
    store_authority_cid: 'sha256:' + '0'.repeat(64)})];




// DCI-R8 intent conflict belongs to the supported epoch-bound operation.
// Historical bare lookup is observation only and cannot replace this control.

// Child-only test for the original constructor and its retained cleanup.
