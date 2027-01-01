import {salesforceReadProfile} from './adopted-salesforce-source-adoption.fixture.mjs';
import assert from 'node:assert/strict';
import {fork} from 'node:child_process';
import {once} from 'node:events';
import {createHash, createPrivateKey, createPublicKey, generateKeyPairSync, sign} from 'node:crypto';
import {mkdir, mkdtemp, readFile, realpath, rm, writeFile} from 'node:fs/promises';
import {tmpdir, userInfo} from 'node:os';
import {basename, join} from 'node:path';
import type {TestContext} from 'node:test';
import {setTimeout as sleep} from 'node:timers/promises';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath} from 'node:url';
import {connect, type RunReference} from '@actql/node';
import {type HostDecider, publishEffect, publishSource} from '@actql/local-node';
import {ClientError, type SignedCheckpointAnswer, type SubmissionReference} from '@actql/sdk';
import {committedEffectApprovalExit, observeEffectRetirement, stopAfterCommittedEffectApproval}
  from '../../../../scripts/fixtures/committed-effect-approval.fixture.mjs';
import {adoptNativeLocalForTest} from '../../../../scripts/fixtures/native-local-adoption.mjs';
import {writeDeclaredQuerySource} from '../../../../scripts/fixtures/native-file-query-adoption.mjs';
import {writeNativeDuckDbSources} from '../../../../scripts/fixtures/native-duckdb-query-adoption.mjs';
import {combineSourceFixtureEnvironments, declaredSourceFixtureEnvironment, type FixtureSourceDeclaration}
  from '../../../../scripts/fixtures/declared-source-environment.mjs';
import {observeLegacyModelDatabaseOpens} from '../../../../scripts/fixtures/model-resource-cut.fixture.mjs';
import {residentSourceFixturePermission, writeFiniteValuesOperatorFixture} from '../../../../scripts/test-native-local-source-result.mjs';
import {canonicalJson} from '../../../../scripts/fixtures/configuration-wire.mjs';
import {fixtureCertificates} from '../../../site-node/https-exchange-fixture.mjs';
import {openAdoptedSalesforceHttps, salesforceLocalPackage, salesforceSourceRealization}
  from './adopted-salesforce-source.fixture.mjs';
import {readComputeEffectProgram, storedRecords} from './read-compute-effect.program.fixture.mjs';
import {openSalesforceEffectSiteFixture} from './salesforce-effect-site.fixture.mjs';
import {prepareSalesforceQueryModel, salesforceQueryModelEnvironment}
  from './adopted-salesforce-query-model.fixture.mjs';

const resource = 'Test_Record__c';
const principal = userInfo().username;
const connection = 'cli';
const realization = 'source-free-values';
const attestation = 'key/initial-host-attestation';

type RequestMemory = import('../../../../scripts/test-native-local-source-result.mjs').FixtureRequestMemory;
type UpdateHost = Readonly<{directory: string; key: string; cert: string; ca: string; accountPath: string;
  source?: boolean}>;
const token = 'operator-token';
const secret = async () => 'test-only-secret';
const terminalStates = ['cancelled', 'failed', 'needs_reconciliation', 'succeeded'];

async function openUpdateHost({directory, key, cert, accountPath, source = false}: UpdateHost,
    resolveSecret = secret) {
  const account = await readFile(accountPath);
  return openAdoptedSalesforceHttps({directory,
    authenticate: header => header === `Bearer ${token}` ? principal : undefined,
    resolveEffectSecret: resolveSecret, ...(source ? {resolveSourceSecret: resolveSecret} : {}),
    authorization: {principal, connection, realization: source ? salesforceSourceRealization : realization,
      currentAccount: (name: string) => name === principal ? account : undefined}}, {key, cert});
}

type Transport = 'local' | 'https';

type PublishedMapping = Readonly<{resource: string; mappingRef: string; mappingCid: string}>;
type PublishedSiteBinding = Readonly<{
  site_key: string; site_generation: number; connection_revision: string;
}>;
type PublishedSource = Readonly<{declared: Omit<FixtureSourceDeclaration, 'view_bodies'> & {
  catalog_cid: string; source_views: readonly string[]; evidence: {observationJson: string};
}}>;

async function openUpdateClient(input: UpdateHost, transport: Transport, decide?: HostDecider,
    resolveSecret = secret) {
  if (transport === 'local') {
    const client = await connect({mode: 'local', owner: 'local', durability: 'durable',
      installation: {directory: input.directory, resolveSourceSecret: resolveSecret, resolveEffectSecret: resolveSecret,
        ...(decide === undefined ? {} : {authorization: {decide}})}});
    return {client, close: () => client.close()};
  }
  const host = await openUpdateHost(input, resolveSecret);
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
  'onQueryRequest' | 'onQuery' | 'onTargetRead' | 'queryFailureStatus' | 'rejectWrites' | 'storedRecords'
  | 'holdWrites' | 'onHeldWrite' | 'loseReplyAfterApply' | 'rateLimitWriteOnce'
  | 'numberFields' | 'numberNativeType' | 'temporalFields' | 'patchFields' | 'writeReplies' | 'multiPicklistFields'
  | 'geolocationFields' | 'addressFields' | 'addressCustom'>;
type DeclaredFile = Pick<Parameters<typeof writeDeclaredQuerySource>[0], 'connection' | 'sources'>;
type ProjectCsv = {csv: string};
type UpdateOptions = Readonly<{
  requestMemory?: RequestMemory;
  valuesIds?: readonly string[];
  valuesProgram?: (mappingRef: string) => string;
  effectFields?: readonly string[];
  effectReviewReaders?: readonly string[];
  create?: boolean | 'two-sites'; upsert?: boolean;
  distinctCliAliases?: boolean;
  sourceProvider?: SourceProviderOptions;
  sourceReadOutcome?: 'deny' | 'delegate';
  targetReadOutcome?: 'allow' | 'delegate';
  namedReadReviewer?: boolean;
  decide?: HostDecider;
  commitOutcome?: 'allow' | 'delegate' | 'deny';
  hostSignOutcome?: 'allow' | 'deny';
  independentEffect?: boolean;
  sourceResultName?: string;
  cancellation?: boolean;
  observeRetirement?: boolean;
  storeObjects?: number;
  secondUpdateMapping?: boolean;
  selectedUpdateResource?: string;
  conflictingCatalog?: boolean; conflictingSite?: boolean; otherSourceFirst?: boolean;
  withSource?: boolean; catalogDatabase?: string; loseWriteReplyOnce?: boolean; initialTransport?: Transport;
  inferQuery?: boolean; declaredFile?: DeclaredFile | ProjectCsv;
  sourceProgram?: Parameters<typeof readComputeEffectProgram>[1];
}>;

async function installAdoptedSalesforceUpdate(t: TestContext, {withSource, catalogDatabase, declaredFile, inferQuery, loseWriteReplyOnce, sourceProvider,
  sourceReadOutcome, independentEffect, sourceResultName, cancellation, conflictingCatalog, conflictingSite, otherSourceFirst,
  requestMemory, storeObjects, secondUpdateMapping = false, selectedUpdateResource = resource, effectFields = ['Name'],
  create = false, upsert = false, commitOutcome = 'delegate', targetReadOutcome = 'allow',
  hostSignOutcome = 'allow', effectReviewReaders, distinctCliAliases, namedReadReviewer}: UpdateOptions) {
  const org = await openSalesforceEffectSiteFixture(t, {statefulRecords: true, loseWriteReplyOnce,
    ...(upsert ? {writeOperation: 'upsert'} : {}),
    ...(withSource ? {storedRecords: storedRecords.map(record => ({...record}))} : {}), ...sourceProvider,
    ...(secondUpdateMapping ? {writableObjects: ['Other_Record__c']} : {}),
    ...(conflictingCatalog || otherSourceFirst ? {extraObjects: ['Other_Record__c']} : {})});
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
  if (!namedReadReviewer) {
    await writeFile(join(operatorConfig, 'host.json'), canonicalJson({version: 'actql-host/0.1'}), {mode: 0o600});
  }
  process.env.HOME = operatorHome;
  const runtime = fileURLToPath(new URL('./_build/local-runtime', salesforceLocalPackage));
  const artifact = JSON.parse(await readFile(join(runtime, 'artifact.json'), 'utf8'));
  assert(!inferQuery || (catalogDatabase !== undefined && !withSource));
  const modelSource = inferQuery ? await salesforceQueryModelEnvironment() : undefined;
  const resultName = withSource ? sourceResultName ?? 'updates' : 'answer';
  const source = catalogDatabase === undefined
    ? await writeFiniteValuesOperatorFixture({artifactDirectory: runtime, artifact,
      directory, configuredHttps: true, cancellation, resultName, storeObjects, requestMemory,
      ...(independentEffect ? {resultNames: ['answer', resultName]} : {})})
    : (await writeNativeDuckDbSources({directory, configuredHttps: true, resultNames: [resultName], requestMemory,
      sources: [{database: catalogDatabase, schema: 'main', table: 'records'}],
      ...(modelSource ? {checkedEnvironment: modelSource.environment, standardResultStore: true} : {}),
    }, fileURLToPath(salesforceLocalPackage), undefined, runtime)).configurationDirectory;
  const accountPath = join(source, 'account.json');
  const account = JSON.parse(await readFile(accountPath, 'utf8'));
  account.account_id = 'salesforce-update-rejection';
  const configPath = join(source, 'config.json');
  const config = JSON.parse(await readFile(configPath, 'utf8'));
  if (declaredFile) {
    assert(!catalogDatabase);
    if ('sources' in declaredFile) {
      await writeDeclaredQuerySource({
        source, directory, local: config.native.local, account, ...declaredFile,
      });
      account.entries = account.entries.filter((entry: {entry_id: string}) => entry.entry_id !== 'read-answer');
    } else {
      const data = join(directory, 'project-data');
      await mkdir(data, {mode: 0o700});
      const connectors = {version: 'actql-connectors/0.1', connections: {
        local: {connector: 'local', root: '../project-data', tables: {orders: {
          path: 'orders.csv', columns: {id: 'int64', payload: 'string', tag: 'int64'}, key: ['id'],
        }}},
      }};
      await Promise.all([
        writeFile(join(data, 'orders.csv'), declaredFile.csv, {flag: 'wx'}),
        writeFile(join(source, 'actql.config.json'), canonicalJson({
          version: 'actql-config/0.1', connectors: 'connectors.json',
        }), {flag: 'wx'}),
        writeFile(join(source, 'connectors.json'), canonicalJson(connectors), {flag: 'wx'}),
      ]);
      config.native.local.installation_files.push('actql.config.json', 'connectors.json');
      account.entries.push({...residentSourceFixturePermission('read-project-csv-orders', 'orders', 'read'),
        connection: {any_of: ['local']}});
    }
  }
  const permission = residentSourceFixturePermission;
  const readSigner = namedReadReviewer ? await stageReadReviewer(source, operatorConfig) : undefined;
  const model = modelSource ? await prepareSalesforceQueryModel(t, root, source, modelSource,
    artifact.localRuntime.sha256, principal, connection) : undefined;
  const modelAccess = model ? [
    {...permission('query-model-infer', model.configured.task.contract_cid!, 'infer'),
      connection: {any_of: [model.configured.task.connector_id]}, principal: {any_of: [principal]}},
    {...permission('query-model-raw', model.configured.task.contract_cid!, 'model_raw_capture'),
      connection: {any_of: [model.configured.task.connector_id]}, principal: {any_of: [principal]}},
    {...permission('query-model-issue', 'credential/' + model.authorization.issuer, 'issue'),
      principal: {any_of: [principal]}},
    {...permission('query-model-attest', 'key/' + model.authorization.hostKey, 'sign'),
      principal: {any_of: [model.authorization.attester]}},
  ] : [];
  const organizations = [org];
  if (create === 'two-sites') {
    organizations.push(await openSalesforceEffectSiteFixture(t, {
      statefulRecords: true, orgId: '00D000000000002EAA', writeOperation: 'create',
    }));
  }
  const sites = await Promise.all(organizations.map(async (provider, index) => {
    const suffix = index === 0 ? '' : '-second';
    const site = JSON.parse(await readFile(provider.profilePath, 'utf8'));
    const siteOriginal = {...site, journalRoot: join(root, 'credential-journal' + suffix),
      ...(distinctCliAliases ? {cliAlias: site.cliAlias + suffix} : {}),
      ...(index === 0 ? {} : {siteKey: 'site-b', namespaceId: 'namespace-b',
        credentialAuthorityId: 'credential-authority-b', credentialKeyId: 'credential-key-b'})};
    return {provider, siteOriginal, suffix, connectorId: index === 0 ? 'crm-main' : 'crm-second',
      field: create === 'two-sites' ? (index === 0 ? 'left' : 'right') : 'id',
      siteFile: `salesforce-site${suffix}.json`, profileFile: `salesforce-effect${suffix}.json`,
      publicationFile: `salesforce-publication${suffix}.json`};
  }));
  account.entries = [...account.entries,
    ...sites.flatMap(({provider, siteOriginal, suffix}) => [
      {...permission('salesforce-update' + suffix, resource, 'effect'), outcome: commitOutcome,
        connection: {any_of: [`salesforce:${provider.orgId}`]}},
      {...permission('salesforce-target-read' + suffix, resource, 'read'),
        connection: {any_of: [`salesforce:${provider.orgId}`]}},
      permission('effect-issuer' + suffix, 'credential/' + siteOriginal.credentialAuthorityId, 'issue'),
    ]),
    ...(secondUpdateMapping ? [
      {...permission('salesforce-other-update', 'Other_Record__c', 'effect'), outcome: commitOutcome,
        connection: {any_of: [`salesforce:${org.orgId}`]}},
      {...permission('salesforce-other-read', 'Other_Record__c', 'read'),
        connection: {any_of: [`salesforce:${org.orgId}`]}},
    ] : []),
    ...(withSource ? [permission('source-write', salesforceSourceRealization, 'write')] : []),
    ...(conflictingCatalog || otherSourceFirst ? [{...permission('source-extra-read', 'Other_Record__c', 'read'),
      connection: {any_of: [`salesforce:${org.orgId}`]}}] : []),
    permission('reviewer-run', 'run', 'resolve'),
    {...permission('host-attestation', attestation, 'sign'), outcome: hostSignOutcome},
    ...(readSigner === undefined ? [] : [permission('read-reviewer-sign', readSigner.resource, 'sign')]),
  ].map(entry => ({...entry, principal: {any_of: [principal]}}))
    .concat(modelAccess)
    .sort((left, right) => left.entry_id.localeCompare(right.entry_id));
  // Publishing the Describe has its own explicit read permission. The
  // installation below selects the runtime policy before its first adoption.
  const configuration = canonicalJson(account);
  const runtimeAccount = targetReadOutcome === 'allow' ? configuration : canonicalJson({...account,
    entries: account.entries.map((entry: {entry_id: string}) =>
      entry.entry_id === 'salesforce-target-read' ? {...entry, outcome: targetReadOutcome} : entry)});
  await writeFile(accountPath, runtimeAccount, {mode: 0o600});

  const members = [];
  for (const {provider, siteOriginal, suffix, siteFile, profileFile, publicationFile, field, connectorId} of sites) {
    // A mismatching Site must fail at opening before an issuer is selected.
    const issuerFile = conflictingSite ? undefined : `effect-issuer${suffix}.json`;
    if (issuerFile !== undefined) {
      await writeFile(join(source, issuerFile), canonicalJson({
        version: 'actql-config/0.1', native: {credential_issuer: {enabled: true,
          issuer_authority: siteOriginal.credentialAuthorityId, principal, connection,
          max_uses: 1, expires_at: '2099-01-01T00:00:00.000Z'}},
      }), {mode: 0o600});
    }
    await writeFile(join(source, siteFile), canonicalJson(siteOriginal));
    const effectSiteFile = conflictingSite ? 'salesforce-effect-site.json' : siteFile;
    if (conflictingSite) {
      await writeFile(join(source, effectSiteFile), canonicalJson({...siteOriginal, cliAlias: 'another-explicit-alias'}));
    }
    const profile = join(source, profileFile);
    const effectProfile = {
      version: 'actql-installed-salesforce-effect/0.1', connectorId,
      siteProfilePath: join(source, effectSiteFile), publicationPath: join(source, publicationFile),
      accountConfigurationWire: configuration, writes: [create
        ? {resource, kind: 'createFromResult', sources: ['External_Key__c', 'Name'].map(target =>
            ({target, field, nullBehavior: 'reject'}))}
        : upsert ? {resource, kind: 'upsert', key: 'External_Key__c', fields: effectFields}
          : {resource, kind: 'update', fields: effectFields}, ...(secondUpdateMapping
        ? [{resource: 'Other_Record__c', kind: 'update', fields: effectFields}] : [])],
    };
    await writeFile(profile, canonicalJson(effectProfile));
    const published = await publishEffect({effectProfilePath: profile, directory, resolveEffectSecret: secret}) as {
      mappings: readonly PublishedMapping[];
    };
    if (targetReadOutcome === 'delegate') {
      await writeFile(profile, canonicalJson({...effectProfile, accountConfigurationWire: runtimeAccount}));
    }
    assert.equal(published.mappings.length, secondUpdateMapping ? 2 : 1);
    const mapping = published.mappings.find(candidate => candidate.resource === selectedUpdateResource);
    assert.ok(mapping);
    const installation = {profile_file: profileFile, site_file: effectSiteFile, publication_file: publicationFile,
      ...(issuerFile === undefined ? {} : {issuer_file: issuerFile})};
    members.push({provider, connectorId, mapping, installation});
  }
  const {siteOriginal, siteFile, publicationFile} = sites[0]!;
  const {mapping} = members[0]!;
  const retainedPath = join(source, 'read-installation.json');
  const retained = JSON.parse(await readFile(retainedPath, 'utf8'));
  retained.native.result_read.principal = principal;
  if (declaredFile) {
    delete retained.native.result_read.data_policy_cids;
    retained.native.result_read.accepted_run_policy = true;
  }
  if (withSource) {
    const profilePath = join(source, 'salesforce-query.json');
    const sourceProfile = {version: 'actql-installed-salesforce-source/0.1', connectorId: 'crm-main',
      ...salesforceReadProfile,
      siteProfilePath: join(source, siteFile), publicationPath: join(source, 'salesforce-query-publication.json'),
      resources: conflictingCatalog ? [resource, 'Other_Record__c'] : [resource], accountConfigurationWire: configuration};
    await writeFile(profilePath, JSON.stringify(sourceProfile));
    const {declared} = await publishSource({sourceProfilePath: profilePath, directory,
      resolveSourceSecret: secret}) as PublishedSource;
    if (conflictingCatalog) {
      const {source: effectPublication} = JSON.parse(await readFile(join(source, publicationFile), 'utf8')) as
        {source: {connector_id: string; catalog_cid: string; binding: PublishedSiteBinding}};
      const {binding: sourceBinding} = JSON.parse(declared.evidence.observationJson) as
        {binding: PublishedSiteBinding};
      assert.equal(effectPublication.connector_id, sourceProfile.connectorId);
      assert.equal(effectPublication.binding.site_key, sourceBinding.site_key);
      assert.equal(effectPublication.binding.site_generation, sourceBinding.site_generation);
      assert.equal(effectPublication.binding.connection_revision, sourceBinding.connection_revision);
      assert.match(effectPublication.catalog_cid, /^sha256:[a-f0-9]{64}$/u);
      assert.match(declared.catalog_cid, /^sha256:[a-f0-9]{64}$/u);
      assert.notEqual(declared.catalog_cid, effectPublication.catalog_cid);
    }
    if (sourceReadOutcome !== undefined) {
      sourceProfile.accountConfigurationWire = canonicalJson({...account,
        entries: account.entries.map((entry: {entry_id: string}) =>
          entry.entry_id === 'salesforce-target-read' ? {...entry, outcome: sourceReadOutcome} : entry)});
    }
    await writeFile(profilePath, JSON.stringify(sourceProfile));
    const environmentPath = join(source, 'environment.json');
    const base = await readFile(environmentPath, 'utf8');
    let environment = declaredSourceFixtureEnvironment(base, {...declared, view_bodies: declared.source_views}).wire;
    config.native.local.installation_files.push(basename(sourceProfile.publicationPath));
    const selection = {site_file: siteFile, profile_wire: JSON.stringify(sourceProfile)};
    // The Operator document already lives in the adopted roster.
    if (!declaredFile) config.native.local.source_file = 'config.json';
    if (otherSourceFirst) {
      // The first Source has its own connector identity. Only the second
      // selects the connector of the published Effect.
      const otherSite = 'salesforce-other-site.json';
      const otherProfile = join(source, 'salesforce-other-query.json');
      const other = {...sourceProfile, connectorId: 'crm-other', resources: ['Other_Record__c'],
        siteProfilePath: join(source, otherSite), publicationPath: join(source, 'salesforce-other-publication.json')};
      await writeFile(other.siteProfilePath, canonicalJson({...siteOriginal,
        siteKey: 'salesforce-site-other', journalRoot: join(root, 'other-credential-journal')}));
      await writeFile(otherProfile, JSON.stringify(other));
      const {declared: extra} = await publishSource({sourceProfilePath: otherProfile, directory,
        resolveSourceSecret: secret}) as PublishedSource;
      const secondary = declaredSourceFixtureEnvironment(base, {...extra, view_bodies: extra.source_views});
      environment = combineSourceFixtureEnvironments(base, secondary.wire, environment);
      config.native.local.installation_files.push(otherSite, basename(other.publicationPath));
      config.native.source = {kind: 'https_site', sites: [
        {site_file: otherSite, profile_wire: JSON.stringify(other)}, selection,
      ]};
    } else {
      config.native.source = {kind: 'https_site', ...selection};
    }
    await writeFile(environmentPath, environment);
    config.native.check_environment.evidence_bundle_cid = JSON.parse(environment).evidence_bundle_cid;
    delete retained.native.result_read.data_policy_cids;
    retained.native.result_read.accepted_run_policy = true;
  }
  await writeFile(retainedPath, canonicalJson(retained));
  config.native.local.account_id = account.account_id;
  config.native.local.principal = principal;
  if (effectReviewReaders !== undefined) config.native.local.effect_review_readers = effectReviewReaders;
  if (readSigner !== undefined) config.native.local.reviewer_file = readSigner.reviewerFile;
  if (model) {
    config.native.check_environment.evidence_bundle_cid = model.environmentCid;
    config.native.local.model_http_installations = [model.configured.installation];
    config.native.local.model_authorization_file = model.authorization.file;
    config.native.local.installation_files.push(...model.configured.files, ...model.authorization.files);
  }
  const installations = members.map(member => member.installation);
  config.native.local.effect_http_installation = installations.length === 1 ? installations[0] : installations;
  config.native.local.initial_host_signing = {principal, connection, resource: attestation};
  config.native.local.installation_files = [
    ...config.native.local.installation_files, ...installations.flatMap(item => Object.values(item)), 'host.json',
    ...(conflictingSite ? [siteFile] : []),
    ...(readSigner === undefined ? [] : [readSigner.reviewerFile, readSigner.signingFile]),
  ].sort();
  await writeFile(configPath, canonicalJson(config));
  await adoptNativeLocalForTest({runtime, directory, configurationDirectory: source, initializeSigning: true});

  const {ca, cert, key} = await fixtureCertificates(root);
  setDefaultCACertificates([...priorCa, ca.toString('utf8')]);
  const hostInput = {directory, accountPath, ca: ca.toString('utf8'), cert: cert.toString('utf8'), key: key.toString('utf8'),
    source: withSource};
  let credentialRequests = 0;
  const open = async (transport: Transport = 'https', input = hostInput, decide?: HostDecider) => {
    const original = await openUpdateClient(input, transport, decide, () => {
      credentialRequests++;
      return secret();
    });
    closeHosts.push(original.close);
    return original;
  };
  return {directory, configurationDirectory: source, hostInput, mapping, members, open, org, model, readSigner,
    credentialRequests: () => credentialRequests};
}

async function stageReadReviewer(directory: string, operatorDirectory: string) {
  const {privateKey, publicKey} = generateKeyPairSync('ed25519');
  const pem = publicKey.export({format: 'pem', type: 'spki'});
  const reviewerId = 'salesforce-read-reviewer', keyId = 'salesforce-read-reviewer-key';
  const signingResource = 'key/' + keyId;
  const privateFile = 'read-reviewer.key.pem', publicFile = 'read-reviewer.pub.pem';
  const reviewerFile = 'read-reviewer.json', signingFile = 'read-reviewer-signing.json';
  const checkpointKinds = ['read_access'];
  const reviewer = {principal, connection, enabled: true, key_id: keyId, public_key_pem: pem};
  const host = {version: 'actql-host/0.1', signers: {
    [reviewerId]: {principal, key_id: keyId, private_key: './' + privateFile, public_key: './' + publicFile,
      checkpoint_kinds: checkpointKinds},
  }};
  const files = {
    [reviewerFile]: canonicalJson({version: 'actql-config/0.1',
      native: {effect_reviewer: {...reviewer, reviewer_id: reviewerId}}}),
    [signingFile]: canonicalJson({version: 'actql-config/0.1', native: {signing_key: {...reviewer,
      private_key_file: privateFile, checkpoint_kinds: checkpointKinds, purpose: 'reviewer_proof',
      resource: signingResource,
    }}}),
  };
  const hostConfiguration = join(operatorDirectory, 'host.json');
  const privateKeyPath = join(operatorDirectory, privateFile);
  await Promise.all([
    ...Object.entries(files).map(([file, contents]) =>
      writeFile(join(directory, file), contents, {mode: 0o600, flag: 'wx'})),
    writeFile(privateKeyPath, privateKey.export({format: 'pem', type: 'pkcs8'}),
      {mode: 0o600, flag: 'wx'}),
    writeFile(join(operatorDirectory, publicFile), pem, {mode: 0o600, flag: 'wx'}),
    writeFile(hostConfiguration, canonicalJson(host), {mode: 0o600, flag: 'wx'}),
  ]);
  return {reviewerFile, signingFile, privateKeyPath, resource: signingResource,
    reviewerId, keyId, sign: (bytes: Uint8Array) => sign(null, bytes, privateKey)};
}

async function holdAdoptedSalesforceUpdate(t: TestContext, nonce: string, options: UpdateOptions = {},
    fixture?: Awaited<ReturnType<typeof installAdoptedSalesforceUpdate>>,
    nativeSubmit?: (document: string) => Promise<{ref: RunReference; submissionRef: SubmissionReference}>) {
  fixture ??= await installAdoptedSalesforceUpdate(t, options);
  const {withSource} = options;
  const {directory, mapping, members, open} = fixture;
  t.after(observeLegacyModelDatabaseOpens(join(directory, 'state', 'client.sqlite3')));
  const writes = () => members.flatMap(({provider}) => provider.seen.filter(item => item.method === 'PATCH' || item.method === 'POST'));
  const ids = options.valuesIds ?? ['a00000000000001', 'a00000000000002'];
  const document = withSource
    ? readComputeEffectProgram(mapping.mappingRef, options.sourceProgram)
    : options.valuesProgram?.(mapping.mappingRef) ?? salesforceValuesUpdateDocument(mapping.mappingRef, ids);
  const observe = options.observeRetirement ? observeEffectRetirement(directory) : undefined;
  const native = await nativeSubmit?.(document);
  const first = await open(options.initialTransport, undefined, options.decide);
  const submissionRef = native?.submissionRef ?? first.client.newSubmission({nonce});
  const run = native ? await first.client.attach(native.ref) :
    await first.client.run(document, {format: 'json', submissionRef});
  const deadline = AbortSignal.timeout(12_000);
  let held = await run.status();
  while (held.status !== 'waiting_checkpoint' && !terminalStates.includes(held.status)) {
    await sleep(50, undefined, {signal: deadline});
    held = await run.status();
  }
  assert.equal(held.status, 'waiting_checkpoint', JSON.stringify(held));
  assert.ok(held.checkpoint);
  assert.equal(writes().length, 0);
  const assertRetired = observe?.(run.ref.runDefinitionCid, held.run_id, held.checkpoint.checkpoint_cid);
  await first.close();
  const signer = await salesforceUpdateSigner(directory, run.ref.authorityScopeCid);

  return {...fixture, document, ids, run, held, writes, signer, submissionRef, assertRetired};
}

type Column = {type: string; nullable?: boolean; precision?: number; scale?: number; items?: Column};
type Schema = Readonly<Record<string, Column>>;

// A Values Program whose one Unit writes `rows` through each named Effect.
export function effectProgram(effects: Record<string, unknown>, rows: readonly unknown[], schema: Schema = {id: {type: 'string',
  nullable: false}}, fields = Object.keys(schema)) {
  return {version: 'actql/0.1', id: 'client-values', stages: [{
    id: 'source', inputs: {},
    steps: [{values: {schema, rows}, as: 'selected'}],
    results: {rows: {from: 'selected', fields}},
    effects}],
    results: {answer: {from: {stage: 'source', result: 'rows'}}}};
}

function salesforceValuesUpdateDocument(mappingRef: string, ids: readonly string[], targetResource = resource) {
  return JSON.stringify({version: 'actql/0.1', id: 'client-values',
    stages: [{id: 'source', inputs: {},
      steps: [{values: {schema: {id: {type: 'string', nullable: false}},
        rows: ids.map(id => ({id}))}, as: 'selected'}],
      results: {rows: {from: 'selected', fields: ['id']}},
      effects: {save_0: {update: {target: `connector://crm-main/${targetResource}`, mapping: mappingRef,
        from: {result: 'rows'}, id: 'id', set: {Name: {field: 'id'}}}}}}],
    results: {answer: {from: {stage: 'source', result: 'rows'}}}});
}

async function salesforceUpdateSigner(directory: string, authorityScopeCid: string) {
  const signingKey = createPrivateKey(await readFile(join(directory, 'state', 'local-signing-key.pem')));
  const publicKey = createPublicKey(signingKey).export({format: 'der', type: 'spki'}).subarray(-32);
  const keyId = 'sha256:' + createHash('sha256').update(canonicalJson({algorithm: 'ed25519',
    public_key: publicKey.toString('base64'), version: 'actql-local-signing-public-key/0.1'})).digest('hex');
  return {keyId, reviewerId: principal, authorityScopeCid,
    sign: (bytes: Uint8Array) => sign(null, bytes, signingKey)};
}

// Stop at the existing approval COMMIT before the reviewer can claim dispatch.
// The next public Host must recover the same approved Run.
async function commitSalesforceUpdateApprovalBeforeRestart(
    fixture: Awaited<ReturnType<typeof holdAdoptedSalesforceUpdate>>) {
  const {hostInput, run, held, signer, writes} = fixture;
  const checkpoint = held.checkpoint;
  assert.ok(checkpoint);
  const child = fork(fileURLToPath(import.meta.url), ['salesforce-update-review']);
  const exited = once(child, 'close');
  let reviewer: Awaited<ReturnType<typeof connect>> | undefined;
  try {
    const listening = Promise.race([
      once(child, 'message', {signal: AbortSignal.timeout(45_000)}).then(([message]) => {
        assert.equal(typeof message?.endpoint, 'string');
        return message.endpoint;
      }),
      exited.then(exit => {throw new Error(`Salesforce reviewer exited before opening: ${exit}`);}),
    ]);
    child.send({host: hostInput, definition: run.ref.runDefinitionCid});
    reviewer = await connect({mode: 'remote', endpoint: await listening, token, durability: 'durable'});
    const attached = await reviewer.attach(run.ref);
    const waiting = await attached.status();
    assert.equal(waiting.run_id, held.run_id);
    assert.deepEqual(waiting.checkpoint, checkpoint);
    const {items} = await reviewer.checkpoints({checkpointId: checkpoint.checkpoint_id});
    assert.equal(items.length, 1);
    assert.equal(items[0]?.kind, 'effect_set');
    assert.equal(items[0].checkpointCid, checkpoint.checkpoint_cid);
    let signed: readonly SignedCheckpointAnswer[] | undefined;
    await assert.rejects(reviewer.resolveCheckpoints([{checkpoint: items[0], decision: 'approved'}], {signer}),
      error => {
        assert.ok(error instanceof ClientError);
        assert.equal(error.code, 'ResolutionUnknown');
        assert.ok(error.signed);
        signed = error.signed;
        return true;
      });
    assert.ok(signed);
    assert.deepEqual(await exited, [committedEffectApprovalExit, null]);
    assert.equal(writes().length, 0);
    return signed;
  } finally {
    if (child.exitCode === null && child.signalCode === null) child.kill('SIGTERM');
    await exited;
    await reviewer?.close();
  }
}

if (process.argv[2] === 'salesforce-update-review') {
  const [{host, definition}] = await once(process, 'message');
  const listening = await openUpdateHost(host);
  stopAfterCommittedEffectApproval(host.directory, definition);
  process.send!({endpoint: listening.endpoint});
  await once(process, 'disconnect');
  throw new Error('Salesforce reviewer did not stop at the approval COMMIT');
}

export {commitSalesforceUpdateApprovalBeforeRestart, holdAdoptedSalesforceUpdate, installAdoptedSalesforceUpdate, openUpdateClient, openUpdateHost,
  principal, resource, salesforceUpdateSigner, salesforceValuesUpdateDocument, terminalStates, token};
export type {Transport, UpdateHost, UpdateOptions};
