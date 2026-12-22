import assert from 'node:assert/strict';
import {fork} from 'node:child_process';
import {once} from 'node:events';
import {createHash, createPrivateKey, createPublicKey, sign} from 'node:crypto';
import {writeFileSync} from 'node:fs';
import {mkdir, mkdtemp, readFile, realpath, rm, unlink, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import test, {type TestContext} from 'node:test';
import {setTimeout as sleep} from 'node:timers/promises';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath} from 'node:url';
import {connect, type RunReference} from '@actql/node';
import {signCheckpointAnswer, type SignedCheckpointAnswer} from '@actql/sdk';
import {getSubmissionOutcome} from '@actql/sdk';
import * as commonMoon from '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import * as salesforceMoon from '../../../../_build/js/release/build/connectors/salesforce/host_node/host_node.js';
import {committedEffectApprovalExit, stopAfterCommittedEffectApproval}
  from '../../../../scripts/fixtures/committed-effect-approval.fixture.mjs';
import {adoptNativeLocalForTest} from '../../../../scripts/fixtures/native-local-adoption.mjs';
import {withHttpsSiteSourceFixture} from '../../../../scripts/fixtures/native-https-site-adoption.mjs';
import {assertNoLegacyModelDatabases, observeLegacyModelDatabaseOpens}
  from '../../../../scripts/fixtures/model-resource-cut.fixture.mjs';
import {residentSourceFixturePermission, writeFiniteValuesOperatorFixture} from '../../../../scripts/test-native-local-source-result.mjs';
import {canonicalJson} from '../../../host-node/local-account-config.mjs';
import {submittedReferenceId} from '../../../host-node/fixtures/submitted-request-id.mjs';
import {fixtureCertificates} from '../../../site-node/https-exchange-fixture.mjs';
import {localSqliteCombinedFormat, localSqlitePublicationFormat} from '../../../store-local/local-sqlite-format.generated.mjs';
import type {publishInstalledSalesforceEffect} from '../host/installed-salesforce-effect.mjs';
import type {ObservationBinding} from '../host/installed-salesforce-site.mjs';
import {INSTALLED_SALESFORCE_SOURCE_VERSION, publishInstalledSalesforceSource}
  from '../host/installed-salesforce-source.mjs';
import {openAdoptedSalesforceHttps, salesforceLocalPackage, salesforceSourceRealization}
  from './adopted-salesforce-source.fixture.mjs';
import {readComputeEffectProgram, storedRecords, fourRecords, expectedBodies, expectedUpdates, expectedOrgAfterSuccess,
  multiSelectSalesforceUpdateProgram, temporalSalesforceUpdateFields, temporalSalesforceUpdateProgram,
  typedSalesforceUpdateFields, typedSalesforceUpdateProgram}
  from './read-compute-effect.program.fixture.mjs';
import {openSalesforceEffectSiteFixture, typedSalesforceUpdateRecords} from './salesforce-effect-site.fixture.mjs';

const resource = 'Test_Record__c';
const principal = 'operator';
const connection = 'cli';
const realization = 'source-free-values';
const attestation = 'key/initial-host-attestation';

type UpdateHost = Readonly<{directory: string; key: string; cert: string; ca: string; accountPath: string; source?: boolean}>;
const token = 'operator-token';
const secret = async () => 'test-only-secret';
const terminalStates = ['cancelled', 'failed', 'needs_reconciliation', 'succeeded'];

async function openUpdateHost({directory, key, cert, accountPath, source = false}: UpdateHost) {
  const account = await readFile(accountPath);
  return openAdoptedSalesforceHttps({directory,
    authenticate: header => header === `Bearer ${token}` ? principal : undefined,
    resolveEffectSecret: secret, ...(source ? {resolveSourceSecret: secret} : {}),
    authorization: {principal, connection, realization: source ? salesforceSourceRealization : realization,
      currentAccount: name => name === principal ? account : undefined}}, {key, cert});
}

type Transport = 'local' | 'https';

async function openUpdateClient(input: UpdateHost, transport: Transport) {
  if (transport === 'local') {
    const client = await connect({mode: 'local', owner: 'local', durability: 'durable',
      installation: {directory: input.directory, resolveSourceSecret: secret, resolveEffectSecret: secret}});
    return {client, close: () => client.close()};
  }
  const host = await openUpdateHost(input);
  try {
    const client = await host.client(token);
    return {client, async close() {
      try {await client.close();}
      finally {await host.close();}
    }};
  } catch (cause) {
    await host.close();
    throw cause;
  }
}

type SourceProviderOptions = Pick<Parameters<typeof openSalesforceEffectSiteFixture>[1],
  'multiPicklistFields' |
  'onQuery' | 'queryFailureStatus' | 'rejectWrites' | 'storedRecords' | 'holdWrites' | 'onHeldWrite' | 'loseReplyAfterApply'
  | 'numberFields' | 'temporalFields' | 'patchFields' | 'writeReplies'>;
type UpdateOptions = Readonly<{
  valuesIds?: readonly string[];
  valuesProgram?: (mappingRef: string) => string;
  effectFields?: readonly string[];
  sourceProvider?: SourceProviderOptions;
  sourceReadOutcome?: 'deny' | 'delegate';
  independentEffect?: boolean;
  cancellation?: boolean;
  conflictingCatalog?: boolean; conflictingSite?: boolean;
  withSource?: boolean; loseWriteReplyOnce?: boolean; initialTransport?: Transport;
  sourceProgram?: Parameters<typeof readComputeEffectProgram>[1];
}>;

async function installAdoptedSalesforceUpdate(t: TestContext, {withSource, loseWriteReplyOnce, sourceProvider,
  sourceReadOutcome, independentEffect, cancellation, conflictingCatalog, conflictingSite, effectFields = ['Name']}: UpdateOptions) {
  type ProviderRuntime = Parameters<typeof openSalesforceEffectSiteFixture>[1]['salesforceMoon'];
  const org = await openSalesforceEffectSiteFixture(t, {commonMoon,
    salesforceMoon: salesforceMoon as typeof salesforceMoon & ProviderRuntime,
    runInvocationCid: 'sha256:' + '1'.repeat(64), dispatchRequestCid: 'sha256:' + '2'.repeat(64), statefulRecords: true, loseWriteReplyOnce,
    ...(withSource ? {storedRecords: storedRecords.map(record => ({...record}))} : {}), ...sourceProvider,
    ...(conflictingCatalog ? {extraObjects: ['Other_Record__c']} : {})});
  const root = await realpath(await mkdtemp(join(tmpdir(), 'actql-adopted-salesforce-update-')));
  const closeHosts: (() => Promise<void>)[] = [];
  const priorHome = process.env.HOME;
  const priorCa = getCACertificates('default');
  t.after(async () => {
    try {
      for (const close of closeHosts.reverse()) await close();
      if (process.env.ACTQL_TEST_PRESERVE_SCRATCH === '1') t.diagnostic(`Adopted Salesforce UPDATE fixture: ${root}`);
      else await rm(root, {recursive: true, force: true});
    } finally {
      if (priorHome === undefined) delete process.env.HOME;
      else process.env.HOME = priorHome;
      setDefaultCACertificates(priorCa);
    }
  });
  const directory = join(root, 'state');
  const operatorHome = join(root, 'operator');
  const operatorConfig = join(operatorHome, '.config', 'actql');
  await mkdir(operatorConfig, {recursive: true, mode: 0o700});
  await writeFile(join(operatorConfig, 'host.json'), canonicalJson({version: 'actql-host/0.1'}), {mode: 0o600});
  process.env.HOME = operatorHome;
  const runtime = fileURLToPath(new URL('./_build/local-runtime', salesforceLocalPackage));
  const artifact = JSON.parse(await readFile(join(runtime, 'artifact.json'), 'utf8'));
  const resultName = withSource ? 'updates' : 'answer';
  const source = await writeFiniteValuesOperatorFixture({artifactDirectory: runtime, artifact,
    directory, configuredHttps: true, cancellation, resultName,
    ...(independentEffect ? {resultNames: ['answer', resultName]} : {})});
  const accountPath = join(source, 'account.json');
  const account = JSON.parse(await readFile(accountPath, 'utf8'));
  account.account_id = 'salesforce-update-rejection';
  const permission = residentSourceFixturePermission;
  const site = JSON.parse(await readFile(org.profilePath, 'utf8'));
  // The mismatching Site is refused during opening, before any grant is issued.
  const issuerFile = conflictingSite ? undefined : 'effect-issuer.json';
  if (issuerFile !== undefined) {
    await writeFile(join(source, issuerFile), canonicalJson({
      version: 'actql-config/0.1', native: {credential_issuer: {enabled: true,
        issuer_authority: site.credentialAuthorityId, principal, connection,
        max_uses: 1, expires_at: '2099-01-01T00:00:00.000Z'}},
    }), {mode: 0o600});
  }
  account.entries = [...account.entries,
    {...permission('salesforce-update', resource, 'effect'), outcome: 'delegate',
      connection: {any_of: [`salesforce:${org.orgId}`]}},
    {...permission('salesforce-target-read', resource, 'read'),
      connection: {any_of: [`salesforce:${org.orgId}`]}},
    ...(withSource ? [permission('source-write', salesforceSourceRealization, 'write')] : []),
    ...(conflictingCatalog ? [{...permission('source-extra-read', 'Other_Record__c', 'read'),
      connection: {any_of: [`salesforce:${org.orgId}`]}}] : []),
    permission('reviewer-run', 'run', 'resolve'),
    permission('host-attestation', attestation, 'sign'),
    permission('effect-issuer', 'credential/' + site.credentialAuthorityId, 'issue'),
  ].sort((left, right) => left.entry_id.localeCompare(right.entry_id));
  const configuration = canonicalJson(account);
  await writeFile(accountPath, configuration, {mode: 0o600});

  const profileFile = 'salesforce-effect.json', siteFile = 'salesforce-site.json';
  const publicationFile = 'salesforce-publication.json';
  const siteOriginal = {...site, journalRoot: join(root, 'credential-journal')};
  await writeFile(join(source, siteFile), canonicalJson(siteOriginal));
  const effectSiteFile = conflictingSite ? 'salesforce-effect-site.json' : siteFile;
  if (conflictingSite) {
    await writeFile(join(source, effectSiteFile), canonicalJson({...siteOriginal, cliAlias: 'another-explicit-alias'}));
  }
  const profile = join(source, profileFile);
  await writeFile(profile, canonicalJson({
    version: 'actql-installed-salesforce-effect/0.1', connectorId: 'crm-main',
    siteProfilePath: join(source, effectSiteFile), publicationPath: join(source, publicationFile),
    accountConfigurationWire: configuration, writes: [{resource, kind: 'update', fields: effectFields}],
  }));
  const runtimeUrl = new URL(import.meta.resolve('@actql/local-node/runtime'));
  const {publishInstalledEffectProfile}: typeof import('../../../host-node/installed-effect.mjs') =
    await import(new URL('./adapters/host-node/installed-effect.mjs', salesforceLocalPackage).href);
  const published = await publishInstalledEffectProfile(profile, {root: directory, principalId: principal,
    moon: await import(runtimeUrl.href), runtimeUrl, resolveSecret: secret,
    baseEnvironmentWire: await readFile(new URL('./spec/local-check-environment.json', salesforceLocalPackage), 'utf8'),
  }) as Awaited<ReturnType<typeof publishInstalledSalesforceEffect>>;
  const [mapping] = published.mappings;
  assert.ok(mapping);
  const configPath = join(source, 'config.json');
  const config = JSON.parse(await readFile(configPath, 'utf8'));
  if (withSource) {
    const profilePath = join(source, 'salesforce-query.json');
    const sourceProfile = {version: INSTALLED_SALESFORCE_SOURCE_VERSION, connectorId: 'crm-main',
      siteProfilePath: join(source, siteFile), publicationPath: join(source, 'salesforce-query-publication.json'),
      resources: conflictingCatalog ? [resource, 'Other_Record__c'] : [resource], accountConfigurationWire: configuration};
    const bundle = 'sha256:' + createHash('sha256').update(await readFile(runtimeUrl)).digest('hex');
    const sourcePublication = await publishInstalledSalesforceSource(sourceProfile, {root: directory, principalId: principal,
      moon: await import(runtimeUrl.href), providerMoon: salesforceMoon as typeof salesforceMoon & ProviderRuntime,
      runtimeBundleCid: bundle, resolveSecret: secret});
    if (conflictingCatalog) {
      const {source: effectPublication} = JSON.parse(await readFile(join(source, publicationFile), 'utf8')) as
        {source: {connector_id: string; catalog_cid: string; binding: ObservationBinding}};
      const {binding: sourceBinding} = JSON.parse(sourcePublication.declared.evidence.observationJson) as
        {binding: ObservationBinding};
      assert.equal(effectPublication.connector_id, sourceProfile.connectorId);
      assert.equal(effectPublication.binding.site_key, sourceBinding.site_key);
      assert.equal(effectPublication.binding.site_generation, sourceBinding.site_generation);
      assert.equal(effectPublication.binding.connection_revision, sourceBinding.connection_revision);
      assert.match(effectPublication.catalog_cid, /^sha256:[a-f0-9]{64}$/u);
      assert.match(sourcePublication.declared.catalog_cid, /^sha256:[a-f0-9]{64}$/u);
      assert.notEqual(sourcePublication.declared.catalog_cid, effectPublication.catalog_cid);
    }
    if (sourceReadOutcome !== undefined) {
      sourceProfile.accountConfigurationWire = canonicalJson({...account,
        entries: account.entries.map((entry: {entry_id: string}) =>
          entry.entry_id === 'salesforce-target-read' ? {...entry, outcome: sourceReadOutcome} : entry)});
    }
    await writeFile(profilePath, JSON.stringify(sourceProfile));
    const environment = await withHttpsSiteSourceFixture({profilePath,
      packageDirectory: fileURLToPath(salesforceLocalPackage), principalId: principal, resolveSecret: secret},
    material => material.environmentWire);
    await writeFile(join(source, 'environment.json'), environment);
    config.native.check_environment.evidence_bundle_cid = JSON.parse(environment).evidence_bundle_cid;
    const selection = {kind: 'https_site', site_file: siteFile, profile_wire: JSON.stringify(sourceProfile)};
    if (conflictingSite) {
      // The Operator document can select the Source without a separate locator file.
      config.native.local.source_file = 'config.json';
      config.native.source = selection;
    } else {
      const sourceFile = 'source-installation.json';
      config.native.local.source_file = sourceFile;
      config.native.local.installation_files.push(sourceFile);
      await writeFile(join(source, sourceFile),
        JSON.stringify({version: 'actql-config/0.1', native: {source: selection}}));
    }
    const retainedPath = join(source, 'read-installation.json');
    const retained = JSON.parse(await readFile(retainedPath, 'utf8'));
    delete retained.native.result_read.data_policy_cids;
    retained.native.result_read.accepted_run_policy = true;
    await writeFile(retainedPath, canonicalJson(retained));
  }
  config.native.local.account_id = account.account_id;
  config.native.local.effect_http_installation = {profile_file: profileFile,
    site_file: effectSiteFile, publication_file: publicationFile,
    ...(issuerFile === undefined ? {} : {issuer_file: issuerFile})};
  config.native.local.initial_host_signing = {principal, connection, resource: attestation};
  config.native.local.installation_files = [
    ...config.native.local.installation_files, profileFile, siteFile, publicationFile, 'host.json',
    ...(issuerFile === undefined ? [] : [issuerFile]),
    ...(conflictingSite ? [effectSiteFile] : []),
  ].sort();
  await writeFile(configPath, canonicalJson(config));
  await adoptNativeLocalForTest({runtime, directory, configurationDirectory: source, initializeSigning: true});

  const {ca, cert, key} = await fixtureCertificates(root);
  setDefaultCACertificates([...priorCa, ca.toString('utf8')]);
  const hostInput = {directory, accountPath, ca: ca.toString('utf8'), cert: cert.toString('utf8'), key: key.toString('utf8'), source: withSource};
  const open = async (transport: Transport = 'https', input = hostInput) => {
    const original = await openUpdateClient(input, transport);
    closeHosts.push(original.close);
    return original;
  };
  return {directory, hostInput, mapping, open, org};
}

async function holdAdoptedSalesforceUpdate(t: TestContext, nonce: string, options: UpdateOptions = {},
    fixture?: Awaited<ReturnType<typeof installAdoptedSalesforceUpdate>>) {
  fixture ??= await installAdoptedSalesforceUpdate(t, options);
  const {withSource} = options;
  const {directory, mapping, open, org} = fixture;
  t.after(observeLegacyModelDatabaseOpens(join(directory, 'state', 'client.sqlite3')));
  const writes = () => org.seen.filter(item => item.method === 'PATCH' || item.method === 'POST');
  const ids = options.valuesIds ?? ['a00000000000001', 'a00000000000002'];
  const program = {version: 'actql/0.1', id: 'client-values',
    stages: [{id: 'source', inputs: {},
      steps: [{values: {schema: {id: {type: 'string', nullable: false}},
        rows: ids.map(id => ({id}))}, as: 'selected'}],
      results: {rows: {from: 'selected', fields: ['id']}},
      effects: {save_0: {update: {target: `connector://crm-main/${resource}`, mapping: mapping.mappingRef,
        from: {result: 'rows'}, id: 'id', set: {Name: {field: 'id'}}}}}}],
    results: {answer: {from: {stage: 'source', result: 'rows'}}}};
  const first = await open(options.initialTransport);
  const submissionRef = first.client.newSubmission({nonce});
  const document = withSource
    ? readComputeEffectProgram(mapping.mappingRef, options.sourceProgram)
    : options.valuesProgram?.(mapping.mappingRef) ?? JSON.stringify(program);
  const run = await first.client.startSource(document, {format: 'json', submissionRef});
  const deadline = AbortSignal.timeout(12_000);
  let held = await run.status();
  while (held.status !== 'waiting_checkpoint' && !terminalStates.includes(held.status)) {
    await sleep(50, undefined, {signal: deadline});
    held = await run.status();
  }
  assert.equal(held.status, 'waiting_checkpoint', JSON.stringify(held));
  assert.ok(held.checkpoint);
  assert.equal(writes().length, 0);
  await first.close();

  const signingKey = createPrivateKey(await readFile(join(directory, 'state', 'local-signing-key.pem')));
  const publicKey = createPublicKey(signingKey).export({format: 'der', type: 'spki'}).subarray(-32);
  const keyId = 'sha256:' + createHash('sha256').update(canonicalJson({algorithm: 'ed25519',
    public_key: publicKey.toString('base64'), version: 'actql-local-signing-public-key/0.1'})).digest('hex');
  const signer = {keyId, reviewerId: principal, authorityScopeCid: run.ref.authorityScopeCid,
    sign: (bytes: Uint8Array) => sign(null, bytes, signingKey)};

  return {...fixture, document, ids, run, held, writes, signer, submissionRef};
}

type UpdateClient = Awaited<ReturnType<typeof connect>>;

async function updateCheckpoint(client: UpdateClient, checkpointId: string, checkpointCid: string) {
  const {items} = await client.checkpoints({checkpointId: checkpointId});
  assert.equal(items.length, 1);
  const [checkpoint] = items;
  assert.equal(checkpoint?.kind, 'effect_set');
  assert.equal(checkpoint.checkpointCid, checkpointCid);
  assert.equal(checkpoint.phase, 'commit');
  return checkpoint;
}

function stopAtCaptureCommit(directory: string, at: CaptureStop) {
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const journal = join(directory, stateDirectory, journalDatabaseFile);
  const execute = DatabaseSync.prototype.exec;
  DatabaseSync.prototype.exec = function(sql) {
    if (sql === 'COMMIT' && this.location('main') === journal &&
        this.prepare("SELECT 1 FROM actql_records WHERE namespace = 'effect_capture_custody'").get() !== undefined) {
      if (at === 'after-capture-commit') execute.call(this, sql);
      process.exit(committedEffectApprovalExit);
    }
    return execute.call(this, sql);
  };
}

type ResponseStop = 'dispatching' | 'raw-response' | 'typed-receipt';
type CaptureStop = 'before-capture-commit' | 'after-capture-commit';

type UpdateCut = {host: UpdateHost} & (
  {at: 'approval'; ref: RunReference} | {at: ResponseStop; ref: RunReference; mark: string} | {at: CaptureStop}
);

async function withStoppedUpdateHost<T>(input: UpdateCut, use: (client: UpdateClient) => Promise<T>) {
  const child = fork(fileURLToPath(import.meta.url), ['stop-at-update-commit']);
  const closed = once(child, 'close');
  let client: UpdateClient | undefined;
  try {
    const listening = Promise.race([
      once(child, 'message').then(([message]) => message as {endpoint: string}),
      closed.then(exit => {throw new Error(`Salesforce Host stopped before listening: ${exit}`);}),
    ]);
    child.send(input);
    const {endpoint} = await listening;
    client = await connect({mode: 'remote', endpoint, token, durability: 'durable'});
    const result = await use(client);
    assert.deepEqual(await closed, [committedEffectApprovalExit, null]);
    return result;
  } finally {
    if (child.exitCode === null && child.signalCode === null) child.kill();
    await closed;
    await client?.close();
  }
}

async function stopAfterApproval(fixture: Awaited<ReturnType<typeof holdAdoptedSalesforceUpdate>>) {
  const {hostInput, run, held, signer, writes} = fixture;
  const original = held.checkpoint;
  assert.ok(original);
  const signed = await withStoppedUpdateHost({host: hostInput, ref: run.ref, at: 'approval'}, async client => {
    const attached = await client.attach(run.ref);
    const waiting = await attached.status();
    assert.equal(waiting.run_id, held.run_id);
    assert.deepEqual(waiting.checkpoint, original);
    const checkpoint = await updateCheckpoint(client, original.checkpoint_id, original.checkpoint_cid);
    // The child loses the reply after COMMIT, before the Run claims dispatch.
    let request: Parameters<UpdateClient['resolveCheckpoints']>[0] | undefined;
    await assert.rejects(client.resolveCheckpoints([{checkpoint, decision: 'approved'}], {signer}), error => {
      const reply = error as {code?: string; signed?: Parameters<UpdateClient['resolveCheckpoints']>[0]};
      assert.equal(reply.code, 'ResolutionUnknown');
      assert.ok(reply.signed);
      request = reply.signed;
      return true;
    });
    assert.ok(request);
    return request;
  });
  assert.deepEqual(writes(), []);
  return signed;
}

function claimedUpdateLeaseExpiry(database: DatabaseSync, runDefinitionCid: string) {
  const original = database.prepare(`SELECT CAST(body AS TEXT) AS wire FROM actql_records WHERE namespace = 'client_runs'
    AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?`).get(runDefinitionCid);
  assert.equal(typeof original?.wire, 'string');
  const {checkpoint} = JSON.parse(String(original!.wire));
  const resume = JSON.parse(JSON.parse(checkpoint).resume_intent);
  assert.equal(resume.state, 'claimed');
  const expiry = Number(resume.lease_expires_ms);
  assert.ok(Number.isSafeInteger(expiry) && expiry > Date.now());
  return expiry;
}

// Select the physical crash at the original COMMIT. Outside this hook the
// client verifies recovery and the provider's requests through public calls.
function stopAfterFirstResponse(directory: string, runDefinitionCid: string, at: ResponseStop, mark: string) {
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const journal = join(directory, stateDirectory, journalDatabaseFile);
  const execute = DatabaseSync.prototype.exec;
  DatabaseSync.prototype.exec = function(sql) {
    const result = execute.call(this, sql);
    if (sql !== 'COMMIT' || this.location('main') !== journal) return result;
    if (at === 'dispatching') {
      const dispatching = this.prepare(`SELECT 1 FROM actql_records AS entry JOIN actql_records AS run
        ON run.record_key = json_extract(CAST(entry.body AS TEXT), '$.logical_request_scope_cid')
        WHERE entry.namespace = 'client_effect_ledger_entries' AND run.namespace = 'client_runs'
        AND json_extract(json_extract(CAST(run.body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?
        AND json_extract(CAST(entry.body AS TEXT), '$.state') = 'dispatching'`).get(runDefinitionCid);
      if (dispatching === undefined) return result;
    } else {
      const rows = (namespace: string) => this.prepare('SELECT body FROM actql_records WHERE namespace = ?').all(namespace);
      const selected = at === 'typed-receipt' ? 'client_effect_row_receipt' : 'client_effect_response_meta';
      if (rows(selected).length === 0) return result;
      const metadata = rows('client_effect_response_meta');
      const raw = rows('client_effect_response_bytes');
      assert.equal(metadata.length, 1);
      assert.equal(raw.length, 1);
      assert.equal(Buffer.from(metadata[0]!.body as Uint8Array).toString('utf8').split('\n')[1], '204');
      assert.equal(Buffer.from(raw[0]!.body as Uint8Array).byteLength, 0);
      assert.equal(rows('client_effect_row_receipt').length, at === 'typed-receipt' ? 1 : 0);
    }
    const expiry = claimedUpdateLeaseExpiry(this, runDefinitionCid);
    writeFileSync(mark, String(expiry), {flag: 'wx', mode: 0o600});
    process.exit(committedEffectApprovalExit);
  };
}

// Fault injection selects the single sealed upstream Result owned by this Run.
async function damageRetainedEffectResult(directory: string, runDefinitionCid: string, damage: 'missing' | 'altered') {
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const database = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile), {readOnly: true});
  let owner: string;
  try {
    const rows = database.prepare(`SELECT record_key FROM actql_records
      WHERE namespace = 'effect_result_payload_owner' AND json_extract(CAST(body AS TEXT), '$[1]') = ?`).all(runDefinitionCid);
    assert.equal(rows.length, 1);
    owner = String(rows[0]!.record_key);
    assert.match(owner, /^sha256:[a-f0-9]{64}$/u);
  } finally {database.close();}
  const file = join(directory, localSqlitePublicationFormat.storeLocation.resultsDirectory, 'payload-' + owner.slice(7));
  if (damage === 'missing') {
    await unlink(file);
    return;
  }
  const body = await readFile(file);
  assert.ok(body.length > 0);
  body[body.length - 1]! ^= 1;
  await writeFile(file, body);
}

type ColdUpdate = Readonly<{host: UpdateHost; ref: RunReference; expectedRunId: string;
  transport: Transport; physicalStop?: 'confirmed' | 'unknown'} & (
  {status: 'succeeded'; rows: typeof expectedUpdates} |
  {status: 'needs_reconciliation'; result?: 'answer' | 'updates'} |
  {status: 'failed'; result: 'answer' | 'updates'; code: string | undefined}
)>;

async function verifyColdUpdate(input: ColdUpdate) {
  const child = fork(fileURLToPath(import.meta.url), ['read-committed-source-update']);
  const closed = once(child, 'close');
  child.send(input);
  assert.deepEqual(await closed, [0, null]);
}

if (process.argv[2] === 'read-committed-source-update') {
  const [input] = await once(process, 'message') as [ColdUpdate];
  const {host, ref, expectedRunId, transport} = input;
  setDefaultCACertificates([...getCACertificates('default'), host.ca]);
  const {client, close} = await openUpdateClient(host, transport);
  try {
    const run = await client.attach(ref);
    assert.deepEqual(run.ref, ref);
    const state = await run.status();
    assert.equal(state.run_id, expectedRunId);
    assert.equal(state.status, input.status);
    if (input.physicalStop) assert.equal(state.control?.physical_stop, input.physicalStop);
    if (input.status === 'succeeded') {
      assert.deepEqual(await run.result('updates').all(), input.rows);
    } else {
      if (input.status === 'failed') assert.equal(state.terminal_error?.code, input.code);
      assert.deepEqual(await run.reconcile(), state);
      await assert.rejects(run.result(input.result ?? 'updates').all(),
        {code: 'ResultUnavailable', rowsYielded: 0});
    }
  } finally {await close();}
} else if (process.argv[2] === 'approve-local-update-with-lost-reply') {
  const [input] = await once(process, 'message') as [{host: UpdateHost; ref: RunReference; answer: SignedCheckpointAnswer}];
  setDefaultCACertificates([...getCACertificates('default'), input.host.ca]);
  const local = await openUpdateClient(input.host, 'local');
  let dispositions: readonly string[];
  try {
    const run = await local.client.attach(input.ref);
    assert.deepEqual(run.ref, input.ref);
    const resolution = await local.client.resolveCheckpoints([input.answer]);
    dispositions = resolution.results.map(result => result.status);
    const state = await run.wait({signal: AbortSignal.timeout(12_000)});
    assert.equal(state.status, 'needs_reconciliation');
    assert.equal(state.control?.physical_stop, 'confirmed');
  } finally {await local.close();}
  process.send!(dispositions);
  process.disconnect();
} else if (process.argv[2] === 'stop-at-update-commit') {
  const [input] = await once(process, 'message') as [UpdateCut];
  const {host, at} = input;
  const listening = await openUpdateHost(host);
  if (!('ref' in input)) stopAtCaptureCommit(host.directory, input.at);
  else if (input.at === 'approval') stopAfterCommittedEffectApproval(host.directory, input.ref.runDefinitionCid);
  else stopAfterFirstResponse(host.directory, input.ref.runDefinitionCid, input.at, input.mark);
  process.send!({endpoint: listening.endpoint});
  await once(process, 'disconnect');
  throw new Error(`The Salesforce Host did not stop at the ${at} COMMIT`);
} else {
  test('a rejected Salesforce Effect Set writes nothing', async t => {
    const {directory, held, open, run, signer, writes} = await holdAdoptedSalesforceUpdate(t, 'salesforce-set-rejected');
    assert.ok(held.checkpoint);
    const reviewing = await open();
    const checkpoint = await updateCheckpoint(reviewing.client,
      held.checkpoint.checkpoint_id, held.checkpoint.checkpoint_cid);
    const answer = await reviewing.client.resolveCheckpoints([{checkpoint, decision: 'rejected'}], {signer});
    assert.deepEqual(answer.results.map(result => result.status), ['committed']);
    assert.equal(writes().length, 0);
    await reviewing.close();

    const reopened = await open();
    const saved = await reopened.client.attach(run.ref);
    assert.deepEqual(saved.ref, run.ref);
    const rejected = await saved.status();
    assert.ok(['failed', 'cancelled'].includes(rejected.status), JSON.stringify(rejected));
    const retry = await reopened.client.resolveCheckpoints(answer.signed);
    assert.deepEqual(retry.results.map(result => result.status), ['duplicate']);
    const conflict = await reopened.client.resolveCheckpoints([{checkpoint, decision: 'approved'}], {signer});
    assert.deepEqual(conflict.results, [{checkpointCid: checkpoint.checkpointCid,
      status: 'conflicting', reason: 'CheckpointResolutionConflict'}]);
    assert.deepEqual(await saved.status(), rejected);
    assert.equal(writes().length, 0);
    await reopened.close();
    await assertNoLegacyModelDatabases(directory);
  });

  for (const transport of ['local', 'https'] as const) {
    test(`an expired adopted Source-backed Salesforce approval writes nothing (${transport})`, async t => {
      const {held, open, org, run, submissionRef, writes} = await holdAdoptedSalesforceUpdate(
        t, `source-effect-expired-${transport}`, {withSource: true, initialTransport: transport});
      assert.ok(held.checkpoint);
      const entered = await open(transport);
      const checkpoint = await updateCheckpoint(entered.client,
        held.checkpoint.checkpoint_id, held.checkpoint.checkpoint_cid);
      await entered.close();
      const expiresAt = Date.parse(checkpoint.expiresAt);
      assert.ok(Number.isFinite(expiresAt) && expiresAt > Date.now());
      assert.equal(org.seen.filter(({path}) => path?.startsWith('/services/data/v62.0/query?')).length, 1);
      const requests = org.seen.length;
      t.mock.timers.enable({apis: ['Date'], now: expiresAt + 500});

      const reopened = await open(transport === 'local' ? 'https' : 'local');
      const found = await reopened.client.lookupSubmission(submissionRef);
      assert.equal(found.kind, 'ready');
      assert.deepEqual(found.admission.ref, run.ref);
      const same = await reopened.client.attach(run.ref);
      const state = await same.wait({signal: AbortSignal.timeout(12_000)});
      assert.equal(state.run_id, held.run_id);
      assert.ok(['failed', 'cancelled'].includes(state.status), JSON.stringify(state));
      assert.equal(state.result_available, false);
      assert.deepEqual((await reopened.client.checkpoints()).items, []);
      await reopened.close();
      assert.deepEqual(writes(), []);
      assert.equal(org.seen.length, requests);
    });
  }

  for (const outcome of ['cancelled', 'rejected'] as const) {
    test(`a waiting Source-backed Salesforce Effect keeps its cancelled Run after ${outcome === 'rejected' ? 'rejection' : 'cancellation'} and reopening`, async t => {
      const {held, open, org, run, signer, submissionRef, writes} = await holdAdoptedSalesforceUpdate(
        t, `salesforce-waiting-source-${outcome}`, {withSource: true, cancellation: true});
      assert.ok(held.checkpoint);
      const providerRequests = org.seen.length;
      assert.equal(org.seen.filter(item => item.path?.startsWith('/services/data/v62.0/query?')).length, 1);
      assert.deepEqual(writes(), []);

      const reviewing = await open('https');
      const original = await reviewing.client.attach(run.ref);
      assert.deepEqual(original.ref, run.ref);
      const checkpoint = await updateCheckpoint(reviewing.client,
        held.checkpoint.checkpoint_id, held.checkpoint.checkpoint_cid);
      if (outcome === 'cancelled') {
        assert.equal((await original.cancel()).kind, 'accepted');
      } else {
        const answer = await reviewing.client.resolveCheckpoints([{checkpoint, decision: 'rejected'}], {signer});
        assert.deepEqual(answer.results.map(result => result.status), ['committed']);
      }
      assert.equal((await original.wait({signal: AbortSignal.timeout(12_000)})).status, 'cancelled');
      await reviewing.close();

      const cold = await open('https');
      const found = await cold.client.lookupSubmission(submissionRef);
      assert.equal(found.kind, 'ready');
      assert.deepEqual(found.submissionRef, submissionRef);
      assert.deepEqual(found.admission.ref, run.ref);
      const restored = await cold.client.attach(run.ref);
      assert.deepEqual(restored.ref, run.ref);
      const state = await restored.status();
      assert.equal(state.run_id, held.run_id);
      assert.equal(state.status, 'cancelled');
      assert.equal(state.result_available, false);
      assert.deepEqual((await cold.client.checkpoints()).items, []);
      await cold.close();
      assert.deepEqual(writes(), []);
      assert.equal(org.seen.length, providerRequests);
    });
  }

  for (const withSource of [false, true]) {
  test(`an approved Salesforce Effect Set resumes after a restart and publishes once${withSource ? ' with an adopted Source' : ''}`, async t => {
    let installed: Awaited<ReturnType<typeof installAdoptedSalesforceUpdate>> | undefined;
    if (withSource) {
      installed = await installAdoptedSalesforceUpdate(t, {withSource, independentEffect: true});
      const {mapping, open, org} = installed;
      const first = await open();
      const before = org.seen.length;
      const acquisition = JSON.parse(readComputeEffectProgram(mapping.mappingRef));
      delete acquisition.stages[1].effects;
      const source = await first.client.startSource(JSON.stringify(acquisition), {
        format: 'json', submissionRef: first.client.newSubmission({nonce: 'coinstalled-salesforce-read'}),
      });
      assert.equal((await source.wait()).status, 'succeeded');
      assert.deepEqual(await source.result('updates').all(), expectedUpdates);
      const invalid = JSON.parse(readComputeEffectProgram(mapping.mappingRef));
      invalid.stages[1].effects.save.update.id = 'next_name';
      const invalidRef = first.client.newSubmission({nonce: 'invalid-acquired-effect-selectors'});
      const run = await first.client.startSource(JSON.stringify(invalid), {format: 'json', submissionRef: invalidRef});
      assert.equal((await run.wait()).status, 'failed');
      const found = await first.client.lookupSubmission(invalidRef);
      assert.equal(found.kind, 'ready');
      assert.deepEqual(found.admission.ref, run.ref);
      assert.equal(org.seen.slice(before).filter(item => item.path?.startsWith('/services/data/v62.0/query?')).length, 2);
      assert.deepEqual(org.seen.slice(before).filter(item => item.method === 'PATCH'), []);
      await first.close();
    }
    const fixture = await holdAdoptedSalesforceUpdate(t, 'salesforce-set-restored', {}, installed);
    const {directory, document, held, ids, open, org, run, submissionRef, writes} = fixture;
    const signed = await stopAfterApproval(fixture);
    const second = await open();
    const original = await second.client.attach(run.ref);
    assert.deepEqual(original.ref, run.ref);
    assert.equal((await original.status()).run_id, held.run_id);
    assert.deepEqual(writes(), []);
    await original.reconcile();
    const terminal = await original.wait({signal: AbortSignal.timeout(12_000)});
    assert.equal(terminal.status, 'succeeded', JSON.stringify(terminal));
    assert.equal(terminal.run_id, held.run_id);
    assert.deepEqual(writes().map(({method, path}) => [method, path]), ids.map(id =>
      ['PATCH', `/services/data/v62.0/sobjects/${resource}/${id}`]));
    assert.deepEqual(await original.result('answer').all(), ids.map(id => ({id})));
    const providerRequests = org.seen.length;
    const repeated = await second.client.startSource(document, {format: 'json', submissionRef});
    assert.deepEqual(repeated.ref, run.ref);
    const replay = await second.client.resolveCheckpoints(signed);
    assert.deepEqual(replay.results.map(result => result.status), ['duplicate']);
    assert.equal(writes().length, 2);
    await second.close();

    const cold = await open();
    const saved = await cold.client.attach(run.ref);
    assert.deepEqual(saved.ref, run.ref);
    const state = await saved.status();
    assert.equal(state.run_id, terminal.run_id);
    assert.equal(state.revision, terminal.revision);
    assert.equal(state.status, 'succeeded');
    assert.deepEqual(await saved.result('answer').all(), ids.map(id => ({id})));
    assert.equal(writes().length, 2);
    await cold.close();
    assert.equal(org.seen.length, providerRequests);
    await assertNoLegacyModelDatabases(directory);
  });
  }

  for (const {title, nonce, options, applied} of [
    {title: 'a lost Salesforce UPDATE reply preserves the same Run without resending',
      nonce: 'salesforce-lost', options: {loseWriteReplyOnce: true}, applied: false},
    {title: 'an adopted Salesforce UPDATE applied before reply loss is never resent',
      nonce: 'update-lost-reply', options: {valuesIds: ['a00000000000001'], sourceProvider: {loseReplyAfterApply: [1]}},
      applied: true},
  ] satisfies {title: string; nonce: string; options: UpdateOptions; applied: boolean}[]) test(title, async t => {
    const fixture = await holdAdoptedSalesforceUpdate(t, nonce, options);
    const {directory, document, held, ids, open, org, run, submissionRef, writes} = fixture;
    assert.ok(held.checkpoint);
    const before = org.records()!.find(record => record.Id === ids[0]);
    assert.ok(before);
    const expectedName = applied ? ids[0] : before.Name;
    const signed = await stopAfterApproval(fixture);
    let providerRequests: number | undefined;
    for (let restart = 0; restart < 2; restart++) {
      const host = await open();
      const beforeReopen = org.seen.length;
      const original = await host.client.attach(run.ref);
      assert.deepEqual(original.ref, run.ref);
      if (restart === 0) {
        // A lost transport reply can leave reconciliation unconfirmed at the
        // call boundary. Read the original Run to establish its durable state.
        await original.reconcile().catch((issue: {code?: string}) => {
          if (issue?.code !== 'RunStateObservationUnavailable') throw issue;
        });
      }
      const afterReconcile = org.seen.length;
      const state = await original.wait({signal: AbortSignal.timeout(12_000)});
      assert.equal(state.status, 'needs_reconciliation', JSON.stringify(state));
      assert.equal(state.run_id, held.run_id);
      assert.equal(state.result_available, false);
      await assert.rejects(original.result('answer').all());
      const found = await host.client.lookupSubmission(submissionRef);
      assert.equal(found.kind, 'ready');
      assert.deepEqual(found.admission.ref, run.ref);
      const duplicates = await host.client.resolveCheckpoints(signed);
      assert.deepEqual(duplicates.results.map(result => result.status), ['duplicate']);
      const repeated = await host.client.startSource(document, {format: 'json', submissionRef});
      assert.deepEqual(repeated.ref, run.ref);
      assert.deepEqual(writes().map(({method, path}) => [method, path]), [
        ['PATCH', `/services/data/v62.0/sobjects/${resource}/${ids[0]}`],
      ]);
      assert.equal(org.records()!.find(record => record.Id === ids[0])?.Name, expectedName);
      await host.close();
      assert.equal(org.seen.length, afterReconcile);
      if (providerRequests !== undefined) {
        assert.equal(beforeReopen, providerRequests);
        assert.equal(org.seen.length, providerRequests);
      }
      providerRequests = org.seen.length;
    }
    await assertNoLegacyModelDatabases(directory);
  });

  for (const [transport, cancellation] of [
    ['local', 'run'], ['local', 'request'], ['https', 'run'], ['https', 'request'],
  ] as const) {
    test(`cancel by ${cancellation} fences the remaining Salesforce UPDATE after the first PATCH over ${transport}`, async t => {
      const firstWrite = Promise.withResolvers<() => void>();
      const fixture = await holdAdoptedSalesforceUpdate(t, `salesforce-cancel-${cancellation}-${transport}`, {
        cancellation: true, initialTransport: transport,
        sourceProvider: {holdWrites: [1], onHeldWrite(sequence, loseReply) {
          assert.equal(sequence, 1);
          firstWrite.resolve(loseReply);
        }},
      });
      const {open, run, writes, submissionRef} = fixture;
      await stopAfterApproval(fixture);
      const active = await open(transport);
      const original = await active.client.attach(run.ref);
      const deadline = AbortSignal.timeout(12_000);
      const onTimeout = () => firstWrite.reject(deadline.reason);
      deadline.addEventListener('abort', onTimeout, {once: true});
      const completing = original.reconcile({signal: deadline}).then(value => ({value}), issue => ({issue}));
      const loseReply = await Promise.race([
        firstWrite.promise,
        completing.then(outcome => {
          if ('issue' in outcome) throw outcome.issue;
          throw new Error('UPDATE reconciled before reaching its first provider request');
        }),
      ]);
      try {
        assert.equal(writes().length, 1);
        assert.deepEqual((await active.client.checkpoints()).items, []);
        if (cancellation === 'run') {
          const receipt = await original.cancel({signal: deadline});
          assert.equal(receipt.kind, 'accepted');
          assert.deepEqual(await original.lookupCancellation(receipt.cancellation.cancelRef),
            {kind: 'found', cancellation: receipt.cancellation});
        } else {
          const receipt = await active.client.cancelRequest(submittedReferenceId(submissionRef), {signal: deadline});
          assert.equal(receipt.kind, 'accepted');
          assert.deepEqual(receipt.ref, run.ref);
        }
        assert.equal((await original.status()).control?.cancellation_requested, true);
      } finally {
        deadline.removeEventListener('abort', onTimeout);
        loseReply();
        await completing;
      }
      assert.equal((await original.wait({signal: deadline})).status, 'needs_reconciliation');
      await active.close();
      const cold = await open(transport === 'local' ? 'https' : 'local');
      const saved = await cold.client.attach(run.ref);
      assert.deepEqual(saved.ref, run.ref);
      const observed = await saved.status();
      assert.equal(observed.status, 'needs_reconciliation');
      assert.equal(observed.control?.cancellation_requested, true);
      assert.equal((await saved.reconcile()).status, 'needs_reconciliation');
      assert.equal(writes().length, 1);
      await cold.close();
    });
  }

  test('a Salesforce UPDATE interrupted after Dispatching COMMIT reconciles without resending', async t => {
    const fixture = await holdAdoptedSalesforceUpdate(t, 'salesforce-dispatching-crash', {withSource: true});
    const {directory, document, held, hostInput, open, org, run, submissionRef, writes} = fixture;
    const signed = await stopAfterApproval(fixture);
    const mark = join(dirname(directory), 'dispatching.lease-expiry');
    await withStoppedUpdateHost({host: hostInput, ref: run.ref, at: 'dispatching', mark}, async client => {
      const original = await client.attach(run.ref);
      assert.deepEqual(original.ref, run.ref);
      await assert.rejects(original.reconcile());
    });
    assert.deepEqual(writes(), []);
    assert.deepEqual(org.records(), storedRecords);

    const expiry = Number(await readFile(mark, 'utf8'));
    t.mock.timers.enable({apis: ['Date'], now: expiry + 1});
    const resumed = await open();
    const original = await resumed.client.attach(run.ref);
    assert.deepEqual(original.ref, run.ref);
    const signal = AbortSignal.timeout(12_000);
    const state = await original.reconcile({signal});
    assert.equal(state.status, 'needs_reconciliation', JSON.stringify(state));
    assert.equal(state.run_id, held.run_id);
    assert.equal(state.result_available, false);
    await assert.rejects(original.result('updates').all(), {code: 'ResultUnavailable', rowsYielded: 0});
    const lookup = await resumed.client.lookupSubmission(submissionRef);
    assert.equal(lookup.kind, 'ready');
    assert.deepEqual(lookup.admission.ref, run.ref);
    assert.deepEqual((await resumed.client.startSource(document, {format: 'json', submissionRef})).ref, run.ref);
    const duplicate = await resumed.client.resolveCheckpoints(signed);
    assert.deepEqual(duplicate.results.map(result => result.status), ['duplicate']);
    await resumed.close();

    const traffic = org.seen.length;
    await verifyColdUpdate({host: hostInput, ref: run.ref, expectedRunId: held.run_id,
      transport: 'https', status: 'needs_reconciliation'});
    assert.equal(org.seen.length, traffic);
    assert.equal(org.seen.filter(({path}) => path?.startsWith('/services/data/v62.0/query?')).length, 1);
    assert.deepEqual(writes(), []);
    assert.deepEqual(org.records(), storedRecords);
  });

  for (const at of ['raw-response', 'typed-receipt'] as const) {
    test(`a saved Salesforce ${at} resumes only the unsent UPDATE row`, async t => {
      const fixture = await holdAdoptedSalesforceUpdate(t, `salesforce-restore-${at}`);
      const {directory, held, hostInput, ids, open, org, run, writes} = fixture;
      const signed = await stopAfterApproval(fixture);
      const mark = join(dirname(directory), `${at}.lease-expiry`);
      await withStoppedUpdateHost({host: hostInput, ref: run.ref, at, mark}, async client => {
        const original = await client.attach(run.ref);
        assert.deepEqual(original.ref, run.ref);
        await assert.rejects(original.reconcile());
      });
      const expectedWrites = ids.map(id => ['PATCH', `/services/data/v62.0/sobjects/${resource}/${id}`,
        JSON.stringify({Name: id})]);
      const writeLog = () => writes().map(({method, path, body}) => [method, path, body]);
      assert.deepEqual(writeLog(), [expectedWrites[0]]);
      assert.deepEqual(org.records()!.map(({Name}) => Name), [ids[0], 'record-2', 'record-3']);
      const expiry = Number(await readFile(mark, 'utf8'));

      const waiting = await open();
      const originalBeforeExpiry = await waiting.client.attach(run.ref);
      assert.deepEqual(originalBeforeExpiry.ref, run.ref);
      assert.equal((await originalBeforeExpiry.status()).status, 'resuming');
      assert.deepEqual(writeLog(), [expectedWrites[0]]);
      await waiting.close();

      t.mock.timers.enable({apis: ['Date'], now: expiry + 1});
      const alreadySent = org.seen.length;
      const resumed = await open();
      const original = await resumed.client.attach(run.ref);
      assert.deepEqual(original.ref, run.ref);
      await original.reconcile();
      const state = await original.wait({signal: AbortSignal.timeout(12_000)});
      assert.equal(state.status, 'succeeded', JSON.stringify(state));
      assert.equal(state.run_id, held.run_id);
      assert.deepEqual(await original.result('answer').all(), ids.map(id => ({id})));
      assert.deepEqual(writeLog(), expectedWrites);
      assert.ok(org.seen.slice(alreadySent).every(({path}) => !path?.endsWith('/' + ids[0])));
      assert.deepEqual(org.records()!.map(({Name}) => Name), [...ids, 'record-3']);
      const replay = await resumed.client.resolveCheckpoints(signed);
      assert.deepEqual(replay.results.map(result => result.status), ['duplicate']);
      await resumed.close();

      const traffic = org.seen.length;
      const cold = await open();
      const restored = await cold.client.attach(run.ref);
      assert.deepEqual(restored.ref, run.ref);
      assert.deepEqual(await restored.status(), state);
      assert.deepEqual(await restored.result('answer').all(), ids.map(id => ({id})));
      await cold.close();
      assert.equal(org.seen.length, traffic);
      await assertNoLegacyModelDatabases(directory);
    });
  }

  for (const transport of ['local', 'https'] as const) {
    test(`a nullable Salesforce assignment is refused before admission (${transport})`, async t => {
      const {mapping, open, org} = await installAdoptedSalesforceUpdate(t, {
        effectFields: typedSalesforceUpdateFields,
        sourceProvider: {numberFields: true, temporalFields: true, patchFields: typedSalesforceUpdateFields,
          storedRecords: typedSalesforceUpdateRecords.map(record => ({...record}))},
      });
      const {client, close} = await open(transport);
      const program = (name: string | null) => typedSalesforceUpdateProgram(mapping.mappingRef, [
        {id: 'a00000000000001', amount: '1.00', at: '2024-06-01T09:30:00.000Z', name},
      ], name === null);
      const traffic = org.seen.length;
      const submissionRef = client.newSubmission({nonce: 'salesforce-nullable-assignment'});
      await assert.rejects(client.startSource(program(null), {format: 'json', submissionRef}), error => {
        assert.ok(error instanceof Error && 'code' in error);
        assert.equal(error.code, 'SubmissionNotAccepted');
        const outcome = getSubmissionOutcome(error);
        assert.equal(outcome?.kind, 'not_accepted');
        assert.deepEqual(outcome.problem, {code: 'ClientProgramRejected', classification: 'operation_failed'});
        assert.deepEqual(outcome.submissionRef, submissionRef);
        return true;
      });
      const refused = await client.lookupSubmission(submissionRef);
      assert.equal(refused.kind, 'not_accepted');
      assert.deepEqual(refused.problem, {code: 'ClientProgramRejected', classification: 'operation_failed'});
      assert.deepEqual((await client.checkpoints()).items, []);
      assert.equal(org.seen.length, traffic);
      await close();

      const cold = await open(transport === 'local' ? 'https' : 'local');
      assert.deepEqual(await cold.client.lookupSubmission(submissionRef), refused);
      assert.equal(org.seen.length, traffic);
      const validRef = cold.client.newSubmission({nonce: 'salesforce-required-assignment'});
      const accepted = await cold.client.startSource(program('one'), {format: 'json', submissionRef: validRef});
      const held = await accepted.status();
      assert.equal(held.status, 'waiting_checkpoint');
      const found = await cold.client.lookupSubmission(validRef);
      assert.equal(found.kind, 'ready');
      assert.deepEqual(found.admission.ref, accepted.ref);
      assert.equal(org.seen.filter(item => item.method === 'PATCH' || item.method === 'POST').length, 0);
      await cold.close();
    });
  }

  for (const {damage, withSource, transport, result} of [
    {damage: 'missing', withSource: false, transport: 'local', result: 'answer'},
    {damage: 'altered', withSource: false, transport: 'https', result: 'answer'},
    {damage: 'missing', withSource: true, transport: 'local', result: 'updates'},
    {damage: 'altered', withSource: true, transport: 'https', result: 'updates'},
  ] as const) {
    const origin = withSource ? 'Source' : 'Values';
    test(`an unsent Salesforce ${origin} UPDATE fails when its retained input is ${damage} (${transport})`, async t => {
      const fixture = await holdAdoptedSalesforceUpdate(t, `salesforce-${origin}-${damage}-approved-input`,
        {withSource, initialTransport: transport});
      const {held, hostInput, open, org, run, submissionRef, writes} = fixture;
      const sourceReads = () => org.seen.filter(({path}) =>
        path?.startsWith('/services/data/v62.0/query?')).length;
      assert.equal(sourceReads(), withSource ? 1 : 0);
      const signed = await stopAfterApproval(fixture);
      assert.deepEqual(writes(), []);
      const traffic = org.seen.length;
      await damageRetainedEffectResult(hostInput.directory, run.ref.runDefinitionCid, damage);

      const resumed = await open(transport);
      const found = await resumed.client.lookupSubmission(submissionRef);
      assert.equal(found.kind, 'ready');
      assert.deepEqual(found.admission.ref, run.ref);
      const original = await resumed.client.attach(run.ref);
      const failed = await original.reconcile();
      const code = 'ACTQL_E_RESUME_REVALIDATION_FAILED';
      assert.equal(failed.status, 'failed');
      assert.equal(failed.run_id, held.run_id);
      assert.equal(failed.terminal_error?.code, code);
      assert.equal(failed.result_available, false);
      assert.deepEqual((await resumed.client.resolveCheckpoints(signed)).results.map(item => item.status), ['duplicate']);
      await resumed.close();
      await verifyColdUpdate({host: hostInput, ref: run.ref, expectedRunId: held.run_id,
        transport: transport === 'local' ? 'https' : 'local', status: 'failed', result, code});
      assert.deepEqual(writes(), []);
      assert.equal(sourceReads(), withSource ? 1 : 0);
      assert.equal(org.seen.length, traffic);
    });
  }

  test('a cold Salesforce UPDATE retains its first receipt when the next target changes', async t => {
    const fixture = await holdAdoptedSalesforceUpdate(t, 'salesforce-resume-stale-unsent-target', {
      valuesIds: ['a00000000000001', 'a00000000000002', 'a00000000000003'],
    });
    const {directory, held, hostInput, ids, open, org, run, submissionRef, writes} = fixture;
    const signed = await stopAfterApproval(fixture);
    const mark = join(dirname(directory), 'stale-target-receipt.lease-expiry');
    await withStoppedUpdateHost({host: hostInput, ref: run.ref, at: 'typed-receipt', mark}, async client => {
      const original = await client.attach(run.ref);
      assert.deepEqual(original.ref, run.ref);
      await assert.rejects(original.reconcile());
    });
    const paths = ids.map(id => `/services/data/v62.0/sobjects/${resource}/${id}`);
    const firstPatch = ['PATCH', paths[0], JSON.stringify({Name: ids[0]})];
    const patches = () => writes().map(({method, path, body}) => [method, path, body]);
    assert.deepEqual(patches(), [firstPatch]);
    org.setRecord(ids[1]!, {Name: 'changed-while-stopped'});
    const expectedRecords = [ids[0], 'changed-while-stopped', 'record-3'];
    assert.deepEqual(org.records()!.map(({Name}) => Name), expectedRecords);

    const expiry = Number(await readFile(mark, 'utf8'));
    t.mock.timers.enable({apis: ['Date'], now: expiry + 1});
    const traffic = org.seen.length;
    const resumed = await open();
    const original = await resumed.client.attach(run.ref);
    assert.deepEqual(original.ref, run.ref);
    const failed = await original.reconcile();
    assert.equal(failed.status, 'failed', JSON.stringify(failed));
    assert.equal(failed.run_id, held.run_id);
    assert.equal(failed.terminal_error?.code, 'ACTQL_E_RESUME_REVALIDATION_FAILED');
    assert.equal(failed.result_available, false);
    assert.deepEqual(patches(), [firstPatch]);
    const observed = org.seen.slice(traffic);
    assert.equal(observed.filter(({method, path}) => method === 'GET' && path === paths[1]).length, 1);
    assert.ok(observed.every(({path}) => path !== paths[0]));
    await resumed.close();

    const afterRefusal = org.seen.length;
    const cold = await open();
    const found = await cold.client.lookupSubmission(submissionRef);
    assert.equal(found.kind, 'ready');
    assert.deepEqual(found.admission.ref, run.ref);
    const restored = await cold.client.attach(run.ref);
    assert.deepEqual(await restored.status(), failed);
    assert.deepEqual(await restored.reconcile(), failed);
    await assert.rejects(restored.result('answer').all());
    assert.deepEqual((await cold.client.resolveCheckpoints(signed)).results.map(result => result.status), ['duplicate']);
    assert.equal(org.seen.length, afterRefusal);
    assert.deepEqual(patches(), [firstPatch]);
    assert.deepEqual(org.records()!.map(({Name}) => Name), expectedRecords);
    await cold.close();
    await assertNoLegacyModelDatabases(directory);
  });

  for (const boundary of ['capture', 'preview'] as const) {
    test(`a Salesforce Source-backed UPDATE ${boundary} failure leaves no answerable checkpoint`, async t => {
      const fixture = await installAdoptedSalesforceUpdate(t, {withSource: true,
        sourceProvider: boundary === 'capture' ? {queryFailureStatus: 503}
          : {onQuery: () => fixture.org.setNameUpdateable(false)}});
      const {mapping, open, org} = fixture;
      const first = await open();
      const seen = org.seen.length;
      const submissionRef = first.client.newSubmission({nonce: `salesforce-rce-${boundary}-failure`});
      const run = await first.client.startSource(readComputeEffectProgram(mapping.mappingRef),
        {format: 'json', submissionRef});
      const deadline = AbortSignal.timeout(12_000);
      let state = await run.status();
      while (state.status !== 'waiting_checkpoint' && !terminalStates.includes(state.status)) {
        await sleep(50, undefined, {signal: deadline});
        state = await run.status();
      }
      assert.equal(state.status, 'failed', JSON.stringify(state));
      assert.equal(state.result_available, false);
      assert.deepEqual((await first.client.checkpoints()).items, []);
      await assert.rejects(run.result('updates').all());
      const requests = org.seen.slice(seen);
      assert.equal(requests.filter(item => item.method === 'GET' &&
        item.path?.startsWith('/services/data/v62.0/query')).length, 1);
      assert.equal(requests.filter(item => item.method === 'PATCH' || item.method === 'POST').length, 0);
      await first.close();

      const reopened = await open();
      const found = await reopened.client.lookupSubmission(submissionRef);
      assert.equal(found.kind, 'ready');
      assert.deepEqual(found.admission.ref, run.ref);
      const restored = await reopened.client.attach(run.ref);
      assert.deepEqual(await restored.status(), state);
      assert.deepEqual((await reopened.client.checkpoints()).items, []);
      await assert.rejects(restored.result('updates').all());
      assert.deepEqual(org.seen.slice(seen), requests);
      await reopened.close();
    });
  }

  for (const at of ['before-capture-commit', 'after-capture-commit'] as const) {
    test(`cold Salesforce reconciliation observes an unconfirmed stop after a crash at ${at}`, async t => {
      const {open, org, mapping, hostInput} = await installAdoptedSalesforceUpdate(t, {withSource: true});
      const providerRequestsBefore = org.seen.length;
      const document = readComputeEffectProgram(mapping.mappingRef);
      const submissionRef = await withStoppedUpdateHost({host: hostInput, at}, async client => {
        const ref = client.newSubmission({nonce: `salesforce-source-effect-${at}`});
        await assert.rejects(client.startSource(document, {format: 'json', submissionRef: ref}),
          {code: 'SubmissionUnknown'});
        return ref;
      });

      const cold = await open('https');
      const found = await cold.client.lookupSubmission(submissionRef);
      assert.equal(found.kind, 'ready');
      const run = await cold.client.attach(found.admission.ref);
      const status = await run.status();
      assert.equal(status.status, 'running');
      assert.equal(status.control?.physical_stop, 'unknown');
      assert.equal(status.result_available, false);
      const replay = await cold.client.startSource(document, {format: 'json', submissionRef});
      assert.deepEqual(replay.ref, run.ref);
      assert.deepEqual(await replay.status(), status);

      const observation = await run.reconcile();
      assert.equal(observation.run_id, status.run_id);
      assert.equal(observation.status, 'needs_reconciliation');
      assert.equal(observation.next_action.kind, 'reconcile_run');
      assert.equal(observation.control?.physical_stop, 'unknown');
      assert.equal(observation.result_available, false);
      assert.deepEqual(await run.reconcile(), observation);
      assert.deepEqual(await run.status(), status);
      assert.deepEqual((await cold.client.checkpoints()).items, []);
      await cold.close();

      const requests = org.seen.slice(providerRequestsBefore);
      assert.equal(requests.filter(item => item.path?.startsWith('/services/data/v62.0/query?')).length, 1);
      assert.equal(requests.filter(item => item.method === 'PATCH').length, 0);
    });
  }

  for (const [name, sourceReadOutcome, transport] of [
    ['a denied Salesforce Source leaves the same failed Run without provider I/O', 'deny', 'https'],
    ['an unanswered Salesforce Source delegation fails before computation or provider I/O (local)', 'delegate', 'local'],
    ['an unanswered Salesforce Source delegation fails before computation or provider I/O (https)', 'delegate', 'https'],
  ] as const) {
    test(name, async t => {
      const {open, org, mapping} = await installAdoptedSalesforceUpdate(t, {withSource: true, sourceReadOutcome});
      const traffic = org.seen.length;
      const first = await open(transport);
      const submissionRef = first.client.newSubmission({nonce: `salesforce-source-read-${sourceReadOutcome}-${transport}`});
      const run = await first.client.startSource(readComputeEffectProgram(mapping.mappingRef), {format: 'json', submissionRef});
      const failed = await run.wait({signal: AbortSignal.timeout(12_000)});
      assert.equal(failed.status, 'failed', JSON.stringify(failed));
      assert.equal(failed.result_available, false);
      if (sourceReadOutcome === 'delegate') {
        assert.equal(failed.terminal_error?.code, 'ACTQL_E_DELEGATION_UNAVAILABLE');
      }
      assert.deepEqual((await run.explain()).execution_attempts ?? [], []);
      assert.equal(org.seen.length, traffic);
      assert.deepEqual((await first.client.checkpoints()).items, []);
      await first.close();

      const cold = await open(transport === 'https' ? 'local' : 'https');
      const found = await cold.client.lookupSubmission(submissionRef);
      assert.equal(found.kind, 'ready');
      assert.deepEqual(found.admission.ref, run.ref);
      const saved = await cold.client.attach(run.ref);
      assert.deepEqual(saved.ref, run.ref);
      assert.deepEqual(await saved.status(), failed);
      assert.deepEqual((await cold.client.checkpoints()).items, []);
      await assert.rejects(saved.result('updates').all());
      assert.equal(org.seen.length, traffic);
      await cold.close();
    });
  }

  test('a Salesforce target changed after a Source-backed Preview is refused before any write', async t => {
    const fixture = await holdAdoptedSalesforceUpdate(t, 'salesforce-rce-stale-preview', {withSource: true});
    const {held, open, org, run, submissionRef, writes} = fixture;
    const queries = () => org.seen.filter(item => item.path?.startsWith('/services/data/v62.0/query?'));
    assert.equal(queries().length, 1);
    org.setRecord('a00000000000003', {Name: 'changed-after-preview'});
    const signed = await stopAfterApproval(fixture);
    assert.deepEqual(writes(), []);

    const resumed = await open();
    const attached = await resumed.client.attach(run.ref);
    assert.deepEqual(attached.ref, run.ref);
    await attached.reconcile();
    const failed = await attached.wait({signal: AbortSignal.timeout(12_000)});
    assert.equal(failed.status, 'failed', JSON.stringify(failed));
    assert.equal(failed.run_id, held.run_id);
    assert.equal(failed.result_available, false);
    assert.deepEqual(writes(), []);
    assert.equal(queries().length, 1);
    assert.equal(org.records()![0]!.Name, 'record-1');
    assert.equal(org.records()!.find(record => record.Id === 'a00000000000003')?.Name, 'changed-after-preview');
    const traffic = org.seen.length;
    await resumed.close();

    const cold = await open();
    const found = await cold.client.lookupSubmission(submissionRef);
    assert.equal(found.kind, 'ready');
    assert.deepEqual(found.admission.ref, run.ref);
    const saved = await cold.client.attach(run.ref);
    assert.deepEqual(await saved.status(), failed);
    await assert.rejects(saved.result('updates').all());
    const replay = await cold.client.resolveCheckpoints(signed);
    assert.deepEqual(replay.results.map(result => result.status), ['duplicate']);
    assert.equal(org.seen.length, traffic);
    await cold.close();
  });

  test('an adopted Salesforce UPDATE uses the target observed after Source acquisition', async t => {
    const options: UpdateOptions = {withSource: true, sourceProvider: {onQuery: () => {
      orgFixture.org.setRecord('a00000000000001', {Name: 'changed-outside'});
    }}};
    const orgFixture = await installAdoptedSalesforceUpdate(t, options);
    const fixture = await holdAdoptedSalesforceUpdate(t, 'salesforce-rce-pre-preview', options, orgFixture);
    const {held, open, org, run, submissionRef, writes} = fixture;
    const queries = () => org.seen.filter(item => item.path?.startsWith('/services/data/v62.0/query?'));
    assert.equal(queries().length, 1);
    assert.equal(org.records()![0]!.Name, 'changed-outside');
    const signed = await stopAfterApproval(fixture);
    assert.deepEqual(writes(), []);

    const resumed = await open();
    const original = await resumed.client.attach(run.ref);
    assert.deepEqual(original.ref, run.ref);
    await original.reconcile();
    const published = await original.wait({signal: AbortSignal.timeout(12_000)});
    assert.equal(published.status, 'succeeded', JSON.stringify(published));
    assert.equal(published.run_id, held.run_id);
    assert.deepEqual(writes().map(({method, path, body}) => [method, path, body]),
      expectedUpdates.map(({Id, next_name}) =>
        ['PATCH', `/services/data/v62.0/sobjects/${resource}/${Id}`, JSON.stringify({Name: next_name})]));
    assert.deepEqual(org.records(), expectedOrgAfterSuccess);
    assert.deepEqual(await original.result('updates').all(), expectedUpdates);
    assert.equal(queries().length, 1);
    const traffic = org.seen.length;
    await resumed.close();

    const cold = await open();
    const found = await cold.client.lookupSubmission(submissionRef);
    assert.equal(found.kind, 'ready');
    assert.deepEqual(found.admission.ref, run.ref);
    const restored = await cold.client.attach(run.ref);
    const observed = await restored.status();
    assert.equal(observed.status, 'succeeded');
    assert.equal(observed.run_id, published.run_id);
    assert.equal(observed.revision, published.revision);
    assert.equal(observed.result_available, true);
    assert.deepEqual(await restored.result('updates').all(), expectedUpdates);
    assert.deepEqual((await cold.client.resolveCheckpoints(signed)).results.map(result => result.status), ['duplicate']);
    assert.equal(org.seen.length, traffic);
    await cold.close();
  });

  for (const revokedBy of ['account', 'catalog'] as const) {
    test(`an approved Salesforce Source-backed UPDATE stops when the ${revokedBy} denies the commit`, async t => {
      const fixture = await holdAdoptedSalesforceUpdate(t, `salesforce-rce-commit-${revokedBy}`, {withSource: true});
      const {directory, held, hostInput, open, org, run, submissionRef, writes} = fixture;
      const queries = () => org.seen.filter(item => item.path?.startsWith('/services/data/v62.0/query?'));
      assert.equal(queries().length, 1);
      await stopAfterApproval(fixture);
      assert.deepEqual(writes(), []);

      let current = hostInput;
      if (revokedBy === 'account') {
        const account = JSON.parse(await readFile(hostInput.accountPath, 'utf8'));
        const commit = account.entries.find((entry: {entry_id: string}) => entry.entry_id === 'salesforce-update');
        assert.equal(commit?.outcome, 'delegate');
        commit.outcome = 'deny';
        const accountPath = join(directory, 'current-account.json');
        await writeFile(accountPath, canonicalJson(account), {mode: 0o600});
        current = {...hostInput, accountPath};
      } else {
        org.setNameUpdateable(false);
      }

      const resumed = await open('https', current);
      const same = await resumed.client.attach(run.ref);
      assert.deepEqual(same.ref, run.ref);
      await same.reconcile();
      const failed = await same.wait({signal: AbortSignal.timeout(12_000)});
      assert.equal(failed.status, 'failed', JSON.stringify(failed));
      assert.equal(failed.run_id, held.run_id);
      assert.equal(failed.result_available, false);
      assert.deepEqual(writes(), []);
      assert.equal(queries().length, 1);
      await assert.rejects(same.result('updates').all());
      const traffic = org.seen.length;
      await resumed.close();

      const cold = await open('https', current);
      const found = await cold.client.lookupSubmission(submissionRef);
      assert.equal(found.kind, 'ready');
      assert.deepEqual(found.admission.ref, run.ref);
      const restored = await cold.client.attach(run.ref);
      assert.deepEqual(await restored.status(), failed);
      await assert.rejects(restored.result('updates').all());
      assert.equal(org.seen.length, traffic);
      await cold.close();
    });
  }

  test('an adopted Salesforce Catalog outage preserves its approved Source-backed UPDATE', async t => {
    const fixture = await holdAdoptedSalesforceUpdate(t, 'salesforce-rce-catalog-outage', {withSource: true});
    const {directory, held, open, org, run, submissionRef, writes} = fixture;
    const queries = () => org.seen.filter(item => item.path?.startsWith('/services/data/v62.0/query?'));
    assert.equal(queries().length, 1);
    await stopAfterApproval(fixture);
    assert.deepEqual(writes(), []);

    // Keep the same claim lease across the outage and the cold retry.
    t.mock.timers.enable({apis: ['Date'], now: Date.now()});
    org.setDescribeStatus(503);
    const beforeOutage = org.seen.length;
    const resumed = await open();
    const attached = await resumed.client.attach(run.ref);
    assert.deepEqual(attached.ref, run.ref);
    await assert.rejects(attached.reconcile(), {code: 'RunStateObservationUnavailable'});
    const duringOutage = org.seen.slice(beforeOutage);
    assert.equal(duringOutage.filter(item => item.method === 'GET' &&
      item.path === `/services/data/v62.0/sobjects/${resource}/describe`).length, 1);
    const resuming = await attached.status();
    assert.equal(resuming.run_id, held.run_id);
    assert.equal(resuming.status, 'resuming');
    assert.equal(resuming.result_available, false);
    assert.deepEqual(writes(), []);
    assert.equal(queries().length, 1);
    await resumed.close();

    org.setDescribeStatus(200);
    const traffic = org.seen.length;
    const cold = await open();
    const found = await cold.client.lookupSubmission(submissionRef);
    assert.equal(found.kind, 'ready');
    assert.deepEqual(found.admission.ref, run.ref);
    const restored = await cold.client.attach(run.ref);
    const observation = await restored.status();
    assert.equal(observation.status, 'resuming');
    assert.equal(observation.run_id, resuming.run_id);
    assert.equal(observation.revision, resuming.revision);
    assert.equal(observation.result_available, false);
    assert.deepEqual(writes(), []);
    assert.equal(queries().length, 1);
    await assert.rejects(restored.reconcile(), {code: 'RunStateObservationUnavailable'});
    assert.deepEqual(await restored.status(), observation);
    assert.equal(org.seen.length, traffic);
    await cold.close();

    // Read the original lease only to position the test clock. The public
    // Run, Result, and provider transcript establish what actually happened.
    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    const database = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile), {readOnly: true});
    try {
      t.mock.timers.setTime(claimedUpdateLeaseExpiry(database, run.ref.runDefinitionCid) + 1);
    } finally {
      database.close();
    }
    const retry = await open();
    const same = await retry.client.attach(run.ref);
    assert.deepEqual(same.ref, run.ref);
    await same.reconcile();
    const completed = await same.wait({signal: AbortSignal.timeout(12_000)});
    assert.equal(completed.status, 'succeeded', JSON.stringify(completed));
    assert.equal(completed.run_id, held.run_id);
    assert.deepEqual(await same.result('updates').all(), expectedUpdates);
    assert.deepEqual(writes().map(({method, path, body}) => [method, path, body]),
      expectedUpdates.map(({Id, next_name}) =>
        ['PATCH', `/services/data/v62.0/sobjects/${resource}/${Id}`, JSON.stringify({Name: next_name})]));
    assert.equal(queries().length, 1);
    await retry.close();

    const completedTraffic = org.seen.length;
    const final = await open();
    const saved = await final.client.attach(run.ref);
    await saved.reconcile();
    assert.deepEqual(await saved.status(), completed);
    assert.deepEqual(await saved.result('updates').all(), expectedUpdates);
    assert.equal(org.seen.length, completedTraffic);
    await final.close();
  });

  for (const transport of ['local', 'https'] as const)
  test(`adopted Salesforce halts a Values UPDATE on the first rejected row (${transport})`, async t => {
    const ids = ['a00000000000001', 'a00000000000003'];
    const fixture = await holdAdoptedSalesforceUpdate(t, 'update-first-refused', {
      valuesIds: ids,
      initialTransport: transport,
      sourceProvider: {rejectWrites: [1], storedRecords: storedRecords.map(record => ({...record}))},
    });
    const {held, hostInput, open, org, run, submissionRef, writes} = fixture;
    const signed = await stopAfterApproval(fixture);
    assert.deepEqual(writes(), []);

    const resumed = await open(transport);
    const original = await resumed.client.attach(run.ref);
    assert.deepEqual(original.ref, run.ref);
    const reconciled = await original.reconcile();
    const failed = await original.wait({signal: AbortSignal.timeout(12_000)});
    assert.equal(failed.status, 'failed', JSON.stringify(failed));
    assert.equal(failed.control?.physical_stop, 'confirmed');
    assert.equal(failed.run_id, held.run_id);
    assert.equal(failed.result_available, false);
    assert.deepEqual(reconciled, failed);
    assert.deepEqual(writes().map(({method, path, body}) => [method, path, body]), [
      ['PATCH', `/services/data/v62.0/sobjects/${resource}/${ids[0]}`, JSON.stringify({Name: ids[0]})],
    ]);
    assert.deepEqual(org.records()!.map(record => record.Name), ['record-1', 'record-2', 'record-3']);
    const traffic = org.seen.length;
    await resumed.close();

    const coldTransport = transport === 'local' ? 'https' : 'local';
    const cold = await open(coldTransport);
    const found = await cold.client.lookupSubmission(submissionRef);
    assert.equal(found.kind, 'ready');
    assert.deepEqual(found.admission.ref, run.ref);
    const saved = await cold.client.attach(run.ref);
    assert.deepEqual(await saved.reconcile(), failed);
    assert.deepEqual(await saved.status(), failed);
    await assert.rejects(saved.result('answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
    assert.deepEqual((await cold.client.resolveCheckpoints(signed)).results.map(result => result.status), ['duplicate']);
    await cold.close();
    await verifyColdUpdate({host: hostInput, ref: run.ref, expectedRunId: held.run_id,
      transport: coldTransport, status: 'failed', result: 'answer', code: failed.terminal_error?.code,
      physicalStop: 'confirmed'});
    assert.equal(org.seen.length, traffic);
  });

  test('a Salesforce UPDATE with a server error retains uncertainty after its transport closes', async t => {
    const fixture = await holdAdoptedSalesforceUpdate(t, 'update-server-error', {
      valuesIds: ['a00000000000001'],
      sourceProvider: {writeReplies: {1: {status: 500, body: [
        {errorCode: 'SERVER_UNAVAILABLE', message: 'unavailable'},
      ]}}},
    });
    const {held, hostInput, open, org, run, writes} = fixture;
    await stopAfterApproval(fixture);
    assert.deepEqual(writes(), []);
    const resumed = await open();
    const original = await resumed.client.attach(run.ref);
    const state = await original.reconcile();
    assert.equal(state.status, 'needs_reconciliation');
    assert.equal(state.run_id, held.run_id);
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.deepEqual(await original.status(), state);
    assert.equal(writes().length, 1);
    const traffic = org.seen.length;
    await resumed.close();
    await verifyColdUpdate({host: hostInput, ref: run.ref, expectedRunId: held.run_id,
      transport: 'local', status: 'needs_reconciliation', result: 'answer', physicalStop: 'confirmed'});
    assert.equal(org.seen.length, traffic);
  });

  for (const {label, choices, representable} of [
    {label: 'a singleton empty item', choices: [''], representable: false},
    {label: 'a separator inside an item', choices: ['a;b'], representable: false},
    {label: 'representable items', choices: ['red', '東京', 'red'], representable: true},
  ]) test(`adopted Salesforce checks multi-select UPDATE before sending: ${label}`, async t => {
    const fields = ['Choices__c'];
    const {mapping, open, org} = await installAdoptedSalesforceUpdate(t, {
      effectFields: fields,
      sourceProvider: {multiPicklistFields: true, patchFields: fields,
        storedRecords: storedRecords.map(record => ({...record, Choices__c: 'old;元'}))},
    });
    const {client, close} = await open();
    const program = multiSelectSalesforceUpdateProgram(`connector://crm-main/${resource}`, mapping.mappingRef, [
      {id: 'a00000000000001', choices},
    ]);
    const submissionRef = client.newSubmission({nonce: `salesforce-multi-select-${representable ? 'valid' : 'invalid'}`});
    const run = await client.startSource(JSON.stringify(program), {format: 'json', submissionRef});
    if (representable) {
      const held = await run.status();
      assert.equal(held.status, 'waiting_checkpoint');
      assert.ok(held.checkpoint);
      await updateCheckpoint(client, held.checkpoint.checkpoint_id, held.checkpoint.checkpoint_cid);
    } else {
      const failed = await run.wait({signal: AbortSignal.timeout(12_000)});
      assert.equal(failed.status, 'failed');
      assert.equal(failed.terminal_error?.code, 'ACTQL_E_EFFECT_TARGET_UNAVAILABLE');
      assert.equal(failed.result_available, false);
      assert.deepEqual((await client.checkpoints()).items, []);
      await assert.rejects(run.result('answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
    }
    await close();
    assert.equal(org.seen.filter(({method}) => method === 'PATCH' || method === 'POST').length, 0);
  });

  for (const {label, due, at} of [
    {label: 'subsecond timestamp', due: '2024-06-01', at: '2024-06-01T09:30:00.500Z'},
    {label: 'date outside the provider range', due: '4001-01-01', at: '2024-06-01T09:30:00.000Z'},
    {label: 'timestamp outside the provider range', due: '2024-06-01', at: '4000-12-31T00:00:01.000Z'},
  ]) test(`adopted Salesforce refuses a ${label} before any UPDATE`, async t => {
    const {mapping, open, org} = await installAdoptedSalesforceUpdate(t, {
      effectFields: temporalSalesforceUpdateFields,
      sourceProvider: {temporalFields: true, patchFields: temporalSalesforceUpdateFields},
    });
    const {client, close} = await open();
    const program = temporalSalesforceUpdateProgram(`connector://crm-main/${resource}`, mapping.mappingRef, [
      {id: 'a00000000000001', due: '2024-06-02', at: '2024-06-02T00:00:00.000Z'},
      {id: 'a00000000000002', due, at},
    ]);
    const submissionRef = client.newSubmission({nonce: 'salesforce-temporal-refusal'});
    const run = await client.startSource(JSON.stringify(program), {format: 'json', submissionRef});
    const failed = await run.wait({signal: AbortSignal.timeout(12_000)});
    assert.equal(failed.status, 'failed');
    assert.equal(failed.terminal_error?.code, 'ACTQL_E_EFFECT_TARGET_UNAVAILABLE');
    assert.equal(failed.result_available, false);
    assert.deepEqual((await client.checkpoints()).items, []);
    await assert.rejects(run.result('answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
    await close();
    assert.equal(org.seen.filter(({method}) => method === 'PATCH' || method === 'POST').length, 0);
  });

  test('Local Salesforce retains the applied UPDATE after its reply is lost and the process restarts', async t => {
    const id = 'a00000000000001';
    const fixture = await holdAdoptedSalesforceUpdate(t, 'update-local-lost', {
      initialTransport: 'local', valuesIds: [id], sourceProvider: {loseReplyAfterApply: [1]},
    });
    const {held, hostInput, open, org, run, signer, submissionRef, writes} = fixture;
    assert.ok(held.checkpoint);
    const reading = await open('local');
    const checkpoint = await updateCheckpoint(reading.client, held.checkpoint.checkpoint_id, held.checkpoint.checkpoint_cid);
    const answer = await signCheckpointAnswer(checkpoint, 'approved', signer);
    await reading.close();
    assert.deepEqual(writes(), []);

    const child = fork(fileURLToPath(import.meta.url), ['approve-local-update-with-lost-reply']);
    const closed = once(child, 'close');
    const reply = Promise.race([
      once(child, 'message').then(([reply]) => reply),
      closed.then(exit => {throw new Error(`Local approval process stopped before confirming closure: ${exit}`);}),
    ]);
    try {
      child.send({host: hostInput, ref: run.ref, answer});
      assert.deepEqual(await reply, ['committed']);
      assert.deepEqual(await closed, [0, null]);
    } finally {
      if (child.exitCode === null && child.signalCode === null) child.kill();
      await closed;
    }
    assert.equal(org.records()!.find(record => record.Id === id)?.Name, id);
    assert.deepEqual(writes().map(({method, path, body}) => [method, path, body]), [
      ['PATCH', `/services/data/v62.0/sobjects/${resource}/${id}`, JSON.stringify({Name: id})],
    ]);
    const traffic = org.seen.length;

    const cold = await open('local');
    const found = await cold.client.lookupSubmission(submissionRef);
    assert.equal(found.kind, 'ready');
    assert.deepEqual(found.admission.ref, run.ref);
    const saved = await cold.client.attach(run.ref);
    const state = await saved.reconcile();
    assert.equal(state.status, 'needs_reconciliation');
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.equal(state.run_id, held.run_id);
    assert.deepEqual((await cold.client.resolveCheckpoints([answer])).results.map(result => result.status), ['duplicate']);
    await cold.close();
    await verifyColdUpdate({host: hostInput, ref: run.ref, expectedRunId: held.run_id, transport: 'local',
      status: 'needs_reconciliation', result: 'answer', physicalStop: 'confirmed'});
    assert.equal(org.seen.length, traffic);
  });

  test('adopted Salesforce preserves approved decimal, timestamp and null update values across restarts', async t => {
    const fixture = await holdAdoptedSalesforceUpdate(t, 'update-typed', {
      effectFields: typedSalesforceUpdateFields,
      sourceProvider: {numberFields: true, temporalFields: true, patchFields: typedSalesforceUpdateFields,
        storedRecords: typedSalesforceUpdateRecords.map(record => ({...record}))},
      valuesProgram: mapping => typedSalesforceUpdateProgram(mapping, [
        {id: 'a00000000000001', amount: '12.50', at: '2024-06-01T09:30:00.000Z', name: 'one'},
        {id: 'a00000000000002', amount: null, at: null, name: 'two'},
      ]),
    });
    const {held, open, org, run, submissionRef, writes} = fixture;
    assert.deepEqual(writes(), []);
    const signed = await stopAfterApproval(fixture);
    assert.deepEqual(writes(), []);

    const resumed = await open('https');
    const attached = await resumed.client.attach(run.ref);
    const reconciled = await attached.reconcile();
    const done = await attached.wait({signal: AbortSignal.timeout(12_000)});
    assert.equal(reconciled.run_id, held.run_id);
    assert.equal(reconciled.status, 'succeeded');
    assert.equal(done.status, 'succeeded', JSON.stringify(done));
    assert.equal(done.run_id, held.run_id);
    assert.deepEqual(writes().map(({method, path, body}) =>
      [method, decodeURIComponent(path!.split('/').at(-1)!), body]).sort(), [
      ['PATCH', 'a00000000000001',
        '{"Amount__c":12.50,"Due_At__c":"2024-06-01T09:30:00.000Z","Name":"one"}'],
      ['PATCH', 'a00000000000002',
        '{"Amount__c":null,"Due_At__c":null,"Name":"two"}'],
    ]);
    assert.deepEqual(org.records()!.map(record => [record.Id, record.Name, record.Due_At__c]), [
      ['a00000000000001', 'one', '2024-06-01T09:30:00.000Z'],
      ['a00000000000002', 'two', null],
    ]);
    const savedRows = await attached.result('answer').all();
    assert.equal(savedRows.length, 2);
    const traffic = org.seen.length;
    await resumed.close();

    const cold = await open('local');
    const found = await cold.client.lookupSubmission(submissionRef);
    assert.equal(found.kind, 'ready');
    assert.deepEqual(found.admission.ref, run.ref);
    const saved = await cold.client.attach(run.ref);
    const coldState = await saved.status();
    assert.equal(coldState.status, 'succeeded');
    assert.equal(coldState.run_id, held.run_id);
    assert.equal(coldState.revision, done.revision);
    assert.deepEqual(await saved.result('answer').all(), savedRows);
    assert.deepEqual((await cold.client.resolveCheckpoints(signed)).results.map(result => result.status), ['duplicate']);
    await cold.close();
    assert.equal(writes().length, 2);
    assert.equal(org.seen.length, traffic);
  });

  for (const transport of ['local', 'https'] as const) {
    for (const policy of ['halt', 'continue'] as const) {
      test(`an adopted Source-backed Salesforce UPDATE honors ${policy} after a definite row failure (${transport})`, async t => {
        const fixture = await holdAdoptedSalesforceUpdate(t, `salesforce-row-${policy}-${transport}`, {
          withSource: true, initialTransport: transport,
          sourceProvider: {rejectWrites: [2], storedRecords: fourRecords.map(record => ({...record}))},
          sourceProgram: policy === 'continue' ? {onItemFailure: 'continue'} : undefined,
        });
        const {held, hostInput, open, org, run, submissionRef, writes} = fixture;
        const queries = () => org.seen.filter(item => item.path?.startsWith('/services/data/v62.0/query?'));
        assert.equal(queries().length, 1);
        const signed = await stopAfterApproval(fixture);
        assert.deepEqual(writes(), []);

        const resumed = await open(transport);
        const attached = await resumed.client.attach(run.ref);
        assert.deepEqual(attached.ref, run.ref);
        const reconciled = await attached.reconcile();
        const failed = await attached.wait({signal: AbortSignal.timeout(12_000)});
        assert.equal(failed.status, 'failed', JSON.stringify(failed));
        assert.equal(failed.run_id, held.run_id);
        assert.equal(failed.result_available, false);
        assert.deepEqual(reconciled, failed);
        const requests = writes();
        assert.equal(requests.length, policy === 'halt' ? 2 : 3);
        const targets = requests.map(({method, path, body}) => {
          assert.equal(method, 'PATCH');
          const target = decodeURIComponent(path!.split('/').at(-1)!) as keyof typeof expectedBodies;
          assert.ok(Object.hasOwn(expectedBodies, target));
          assert.equal(body, expectedBodies[target]);
          return target;
        });
        assert.equal(new Set(targets).size, requests.length);
        assert.deepEqual(org.records(), fourRecords.map(record => {
          const target = record.Id as keyof typeof expectedBodies;
          const index = targets.indexOf(target);
          return index >= 0 && index !== 1 ? {...record, Name: JSON.parse(expectedBodies[target]).Name} : record;
        }));
        assert.equal(queries().length, 1);
        const traffic = org.seen.length;
        await resumed.close();

        const coldTransport = transport === 'local' ? 'https' : 'local';
        const cold = await open(coldTransport);
        const found = await cold.client.lookupSubmission(submissionRef);
        assert.equal(found.kind, 'ready');
        assert.deepEqual(found.admission.ref, run.ref);
        const saved = await cold.client.attach(run.ref);
        assert.deepEqual(await saved.reconcile(), failed);
        assert.deepEqual(await saved.status(), failed);
        await assert.rejects(saved.result('updates').all(), {code: 'ResultUnavailable', rowsYielded: 0});
        assert.deepEqual((await cold.client.resolveCheckpoints(signed)).results.map(result => result.status), ['duplicate']);
        await cold.close();
        await verifyColdUpdate({host: hostInput, ref: run.ref, expectedRunId: failed.run_id,
          transport: coldTransport, status: 'failed', result: 'updates', code: failed.terminal_error?.code});
        assert.equal(org.seen.length, traffic);
      });
    }
  }

  for (const {title, initialTransport, orderUpdates} of [
    {title: 'an adopted Salesforce Source feeds the approved UPDATE on the same Run (local)', initialTransport: 'local'},
    {title: 'an adopted Salesforce Source feeds the approved UPDATE on the same Run (https)', initialTransport: 'https'},
    {title: 'an adopted Source-backed Salesforce UPDATE retains its ordered Result across restarts',
      initialTransport: 'https', orderUpdates: true},
  ] satisfies {title: string; initialTransport: Transport; orderUpdates?: boolean}[]) {
    test(title, async t => {
      const expectedResult = orderUpdates ? [...expectedUpdates].reverse() : expectedUpdates;
      const fixture = await holdAdoptedSalesforceUpdate(t, `salesforce-query-update-${initialTransport}`,
        {withSource: true, initialTransport, sourceProgram: {orderUpdates}});
      const {directory, document, held, hostInput, open, org, run, submissionRef, writes} = fixture;
      const queries = () => org.seen.filter(item => item.path?.startsWith('/services/data/v62.0/query?'));
      assert.equal(queries().length, 1);
      assert.match(decodeURIComponent(queries()[0]!.path!), / FROM Test_Record__c(?:&|$)/u);
      assert.deepEqual(writes(), []);
      assert.deepEqual(org.records(), storedRecords);
      assert.equal(held.control?.physical_stop, 'confirmed');
      const waitingTraffic = org.seen.length;
      const observing = await open(initialTransport);
      try {
        const original = await observing.client.attach(run.ref);
        assert.deepEqual(original.ref, run.ref);
        const waiting = await original.status();
        assert.equal(waiting.status, 'waiting_checkpoint');
        assert.equal(waiting.run_id, held.run_id);
        assert.equal(waiting.revision, held.revision);
        assert.deepEqual(waiting.control, held.control);
        assert.deepEqual(waiting.checkpoint, held.checkpoint);
      } finally {
        await observing.close();
      }
      assert.equal(org.seen.length, waitingTraffic);
      const signed = await stopAfterApproval(fixture);
      assert.equal(queries().length, 1);
      assert.deepEqual(writes(), []);

      const resumed = await open();
      const sameRun = await resumed.client.attach(run.ref);
      assert.deepEqual(sameRun.ref, run.ref);
      assert.equal((await sameRun.status()).run_id, held.run_id);
      await sameRun.reconcile();
      const terminal = await sameRun.wait({signal: AbortSignal.timeout(12_000)});
      assert.equal(terminal.status, 'succeeded', JSON.stringify(terminal));
      assert.equal(terminal.run_id, held.run_id);
      assert.equal(queries().length, 1);
      assert.deepEqual(writes().map(({method, path, body}) => [method, path, body]),
        expectedUpdates.map(({Id, next_name}) =>
          ['PATCH', `/services/data/v62.0/sobjects/${resource}/${Id}`, JSON.stringify({Name: next_name})]));
      assert.deepEqual(org.records(), expectedOrgAfterSuccess);
      assert.deepEqual(await sameRun.result('updates').all(), expectedResult);
      const traffic = org.seen.length;
      const repeated = await resumed.client.startSource(document, {format: 'json', submissionRef});
      assert.deepEqual(repeated.ref, run.ref);
      const replay = await resumed.client.resolveCheckpoints(signed);
      assert.deepEqual(replay.results.map(result => result.status), ['duplicate']);
      await resumed.close();

      await verifyColdUpdate({host: hostInput, ref: run.ref, expectedRunId: terminal.run_id,
        transport: initialTransport === 'local' ? 'https' : 'local', status: 'succeeded', rows: expectedResult});
      assert.equal(org.seen.length, traffic);
      await assertNoLegacyModelDatabases(directory);
    });
  }
  test('equal coinstalled Salesforce Catalogs cannot mask another adopted Site binding', async t => {
    const {open, org} = await installAdoptedSalesforceUpdate(t, {withSource: true, conflictingSite: true});
    const requests = org.seen.length;
    await assert.rejects(open(), error => {
      const failure = error as {code?: string; cleanupPending?: boolean; cause?: {code?: string; cause?: unknown}};
      assert.equal(failure.code, 'InstalledHostInitializationFailed');
      assert.equal(failure.cleanupPending, false);
      assert.equal(failure.cause?.code, 'InstalledCheckEnvironmentConflict');
      assert.equal(failure.cause?.cause, 'ConnectorBinding');
      return true;
    });
    assert.equal(org.seen.length, requests);
  });

  test('adopted Salesforce Source and Effect on the same Site reject unequal Catalogs before provider I/O', async t => {
    const {open, org} = await installAdoptedSalesforceUpdate(t, {withSource: true, conflictingCatalog: true});
    const requests = org.seen.length;
    for (let attempt = 0; attempt < 2; attempt++) {
      await assert.rejects(open('https'), error => {
        const failure = error as {code?: string; cleanupPending?: boolean; cause?: {code?: string}};
        assert.equal(failure.code, 'InstalledHostInitializationFailed');
        assert.equal(failure.cleanupPending, false);
        assert.equal(failure.cause?.code, 'InstalledCheckEnvironmentConflict');
        return true;
      });
      assert.equal(org.seen.length, requests);
    }
  });

  for (const transport of ['local', 'https'] as const) {
    for (const policy of ['halt', 'continue'] as const) {
      test(`a lost second adopted Salesforce UPDATE reply honors ${policy} over ${transport}`, async t => {
        const fixture = await holdAdoptedSalesforceUpdate(t, `salesforce-lost-second-${policy}-${transport}`, {
          withSource: true, initialTransport: transport,
          sourceProvider: {loseReplyAfterApply: [2], storedRecords: fourRecords.map(record => ({...record}))},
          sourceProgram: policy === 'continue' ? {onItemFailure: 'continue'} : undefined,
        });
        const {document, held, hostInput, open, org, run, submissionRef, writes} = fixture;
        const queries = () => org.seen.filter(({path}) => path?.startsWith('/services/data/v62.0/query?'));
        const targets = Object.entries(expectedBodies).map(([id, body]) => ({id, body,
          path: `/services/data/v62.0/sobjects/${resource}/${id}`}));
        const expectedSends = policy === 'halt' ? [1, 1, 0] : [1, 1, 1];
        assert.equal(targets.length, expectedSends.length);
        assert.equal(queries().length, 1);
        const signed = await stopAfterApproval(fixture);
        assert.deepEqual(writes(), []);

        const resumed = await open(transport);
        const attached = await resumed.client.attach(run.ref);
        assert.deepEqual(attached.ref, run.ref);
        const signal = AbortSignal.timeout(12_000);
        await attached.reconcile({signal}).catch((issue: {code?: string}) => {
          if (issue?.code !== 'RunStateObservationUnavailable') throw issue;
        });
        const uncertain = await attached.wait({signal});
        assert.equal(uncertain.status, 'needs_reconciliation', JSON.stringify(uncertain));
        assert.equal(uncertain.run_id, held.run_id);
        assert.equal(uncertain.result_available, false);
        const requests = writes();
        assert.equal(queries().length, 1);
        const traffic = org.seen.length;
        await resumed.close();

        const cold = await open(transport === 'local' ? 'https' : 'local');
        const found = await cold.client.lookupSubmission(submissionRef);
        assert.equal(found.kind, 'ready');
        assert.deepEqual(found.admission.ref, run.ref);
        const saved = await cold.client.attach(run.ref);
        assert.deepEqual(saved.ref, run.ref);
        assert.deepEqual(await saved.status(), uncertain);
        assert.equal((await saved.reconcile()).status, 'needs_reconciliation');
        await assert.rejects(saved.result('updates').all(), {code: 'ResultUnavailable', rowsYielded: 0});
        const replay = await cold.client.startSource(document, {format: 'json', submissionRef});
        assert.deepEqual(replay.ref, run.ref);
        const duplicate = await cold.client.resolveCheckpoints(signed);
        assert.deepEqual(duplicate.results.map(result => result.status), ['duplicate']);
        assert.deepEqual(await saved.status(), uncertain);
        await cold.close();
        const coldInput: ColdUpdate = {host: hostInput, ref: run.ref, expectedRunId: uncertain.run_id,
          transport: transport === 'local' ? 'https' : 'local', status: 'needs_reconciliation'};
        await verifyColdUpdate(coldInput);
        assert.equal(org.seen.length, traffic);
        if (policy === 'halt' && transport === 'https') {
          await damageRetainedEffectResult(hostInput.directory, run.ref.runDefinitionCid, 'altered');
          await verifyColdUpdate(coldInput);
          assert.equal(org.seen.length, traffic);
        }
        assert.deepEqual(targets.map(({path}) => requests.filter(request => request.path === path).length), expectedSends);
        const sent = targets.filter((_, index) => expectedSends[index] === 1);
        assert.deepEqual(requests.map(({method, path, body}) => [method, path, body]),
          sent.map(({path, body}) => ['PATCH', path, body]));
        assert.deepEqual(org.records(), fourRecords.map(record => {
          const applied = sent.find(({id}) => id === record.Id);
          return applied === undefined ? record : {...record, Name: JSON.parse(applied.body).Name};
        }));
      });
    }
  }
}
