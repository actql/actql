// Author only project originals. Adoption is performed by the verified Native
// launcher; the separate packed consumer uses the installed public Node SDK.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash, generateKeyPairSync} from 'node:crypto';
import {copyFile, mkdir, readFile, readdir, realpath, rename, writeFile} from 'node:fs/promises';
import {homedir} from 'node:os';
import {join, resolve} from 'node:path';
import {installedLocalRuntimeEnvironment} from '../../packages/native-cli/lib/local-runtime.mjs';
import {canonicalText} from '../check-canonical-json.mjs';
import {configureModelTask} from '../native-cli-model-scenario.mjs';
import {adoptedSourcePolicy, modelObservationPolicy} from './native-file-model-effect-policy.mjs';
import {writeAdoptedModelAuthorization} from './adopted-model-authorization.mjs';
import {nativeDependentModelOutputPolicy, type ModelDependencyPositions} from './native-dependent-model-run.mjs';
import {projectFileStorePermissions, projectFileStoreReviewer, writeProjectFileStoreReviewer}
  from './project-file-store-reviewer.mjs';
import {writeDeclaredQuerySource} from './native-file-query-adoption.mjs';
import {readNativeProductStoreDefaults} from './native-local-adoption.mjs';
import {prepareNativeNumericOperator} from '../test-native-cli-source-free-install.mjs';
import {adoptedDirectModelCredential, adoptedDirectModelProfile, directModelMetadataPeer, isAdoptedDirectModelCase,
  type adoptedDirectModelCases} from './direct-model-physical.fixture.mjs';

const cid = (value: unknown) => 'sha256:' + createHash('sha256').update(canonicalText(value)).digest('hex');
const json = async (name: string) => JSON.parse(await readFile(name, 'utf8'));
const write = (name: string, value: unknown) => writeFile(name, canonicalText(value), {mode: 0o600});
type FixtureSourceIdentity = {source_ref: string; source_contract_cid: string};
type FixtureSourceEvidence = FixtureSourceIdentity & {source_view_contract_cid: string};
type ResidentEvidenceEnvironment = {
  schema_snapshots: FixtureSourceEvidence[];
  connector_capabilities: FixtureSourceEvidence[];
  source_views: {connector_id: string; contract_cid: string}[];
  connector_catalogs: {connector_id: string; source_views: unknown[]; commands: unknown[]; contracts: {cid: string}[]}[];
  contract_registry: {cid: string}[];
};
function appendResidentEvidence(environment: ResidentEvidenceEnvironment, original: ResidentEvidenceEnvironment,
  source: FixtureSourceIdentity): void {
  const sameSource = (item: FixtureSourceEvidence) =>
    item.source_ref === source.source_ref && item.source_contract_cid === source.source_contract_cid;
  const snapshots = original.schema_snapshots.filter(sameSource);
  const capabilities = original.connector_capabilities.filter(sameSource);
  assert.equal(snapshots.length, 1);
  assert.equal(capabilities.length, 1);
  const viewCid = snapshots[0].source_view_contract_cid;
  assert.equal(capabilities[0].source_view_contract_cid, viewCid);
  const views = original.source_views.filter(view => view.contract_cid === viewCid);
  assert.equal(views.length, 1);
  const catalogs = original.connector_catalogs.filter(catalog => catalog.connector_id === views[0].connector_id);
  assert.equal(catalogs.length, 1);
  assert.deepEqual(catalogs[0].source_views, views);
  assert.equal(catalogs[0].commands.length, 0);
  const contractIds = new Set(catalogs[0].contracts.map(contract => contract.cid));
  const contracts = original.contract_registry.filter(contract => contractIds.has(contract.cid));
  assert.equal(contracts.length, catalogs[0].contracts.length);

  environment.schema_snapshots.push(...snapshots);
  environment.connector_capabilities.push(...capabilities);
  environment.source_views.push(...views);
  environment.connector_catalogs.push(...catalogs);
  environment.contract_registry.push(...contracts);
}

const taskId = 'model-task:first.v1', provider = 'models/http';
const principal = 'numeric-operator', connection = 'cli';

type ProjectModelProgram = {file: string; format: 'sql' | 'json' | 'aql'; source: string;
  fixture?: {modelItems: number; resultPayloadBytes?: number; modelDataPolicy?: unknown; secondTable?: boolean;
    dependentModel?: ModelDependencyPositions | 'explain'; storeReview?: 'initial-local' | 'external-signature';
    additionalResultNames?: readonly string[];
    resultName?: string;
    csvInputs?: {events: string; labels: string; extras?: string};
    engineCsvRows?: number;
    terminalCapacityRows?: number;
    engineStoreDefaultsFile?: string;
    terminalParity?: 'activation' | 'raw' | 'ordinary'; omitResourceClassifications?: true;
    settledEffectRecovery?: true;
    expireLaterSourceApproval?: true;
    logicalStoreOnly?: boolean;
    modelCancellation?: 'approval' | 'allow';
    lookupAuthority?: {lookup: 'declared' | 'site'; denied: boolean}}};
type SourceView = {connector: string; resource: string; contract_cid: string};
const permit = (id: string, resource: string, operations: string[], selected = connection, subject = principal) => ({
  entry_id: id, outcome: 'allow', principal: {any_of: [subject]}, connection: {any_of: [selected]},
  resource: {any_of: [resource]}, operation: {any_of: operations}, exclusions: [],
});

async function prepareDirectModelProject(project: string, peer: string, expectedSha: string,
  caseId: typeof adoptedDirectModelCases[number], certificate: string, sources?: 'file' | 'file-rest' | 'file-store' | 'declared' | 'declared-file-store' | 'csv' | 'csv-file-store' | 'lookup-file-store' | 'resident-lookup-file-store' | 'declared-lookup-file-store',
  runtimeDirectory = 'node_modules/@actql/local-node/_build/local-runtime', selection?: '--omit-execution-selection' | '--omit-resource-classifications' | '--mismatched-model-policy' | '--eight-row-source',
  modelProgram?: ProjectModelProgram) {
  const {model, apiMode, path} = adoptedDirectModelProfile(caseId);
  const endpoint = new URL(peer);
  assert.equal(endpoint.protocol, 'https:');
  assert(['localhost', '127.0.0.1'].includes(endpoint.hostname));
  assert.match(endpoint.port, /^[0-9]+$/u);
  assert.equal(endpoint.pathname, path);
  assert.equal(endpoint.href, endpoint.origin + endpoint.pathname);
  const cli = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
  assert(cli, 'The direct Model fixture requires the same-run Native adopter');
  const runtime = await realpath(runtimeDirectory);
  const {sourceSha, platform, localRuntime, binarySha256} = await json(join(runtime, 'artifact.json'));
  assert.equal(sourceSha, expectedSha);
  assert.equal(createHash('sha256').update(await readFile(cli)).digest('hex'), binarySha256);
  const runtimeWire = await readFile(join(runtime, localRuntime.path), 'utf8');
  const files = JSON.parse(runtimeWire) as {
    libraries: {role: string; path: string}[]; inputs?: unknown;
  };
  const library = (role: string) => {
    const matches = files.libraries.filter(member => member.role === role);
    assert.equal(matches.length, 1, role);
    return join(runtime, matches[0].path);
  };
  const names = ['environment', 'fragment', 'ordered', 'registry', 'result-policy', 'values'] as const;
  const assets = Object.fromEntries(await Promise.all(names.map(async name =>
    [name, await readFile(join(runtime, 'data', name + '.json'), 'utf8')]))) as Record<typeof names[number], string>;
  const eightRows = selection === '--eight-row-source';
  const fixture = modelProgram?.fixture;
  const declareResources = selection !== '--omit-resource-classifications' && !fixture?.omitResourceClassifications;
  const fixtureRows = fixture?.engineCsvRows;
  const configuredRowLimit = fixture?.terminalCapacityRows ??
    (fixtureRows === undefined ? 32 : fixtureRows + 1);
  await prepareNativeNumericOperator({project, assets, libraries: {sqlite: library('sqlite'), crypto: library('crypto')},
    runtimeWire, maxRows: configuredRowLimit,
    maxArtifactRows: configuredRowLimit,
    additionalResultNames: [fixture?.resultName ?? 'answer', ...(fixture?.additionalResultNames ?? [])],
    resultPayloadBytes: fixture?.resultPayloadBytes});
  const directory = join(project, 'source');
  await mkdir(directory, {mode: 0o700});
  for (const name of await readdir(project)) {
    if (name !== 'source') await rename(join(project, name), join(directory, name === 'operator.json' ? 'config.json' : name));
  }
  if (fixture?.engineStoreDefaultsFile !== undefined) {
    const originals = await readNativeProductStoreDefaults(fixture.engineStoreDefaultsFile);
    const path = join(directory, 'run.json');
    const run = await json(path);
    Object.assign(run.native.run, originals);
    await write(path, run);
  }

  const original = await json(resolve(import.meta.dirname, 'public-model-task-signed64.json'));
  const contract = (name: string, type: string) => ({type: 'object', nullable: false,
    additional_properties: false, fields: {[name]: {type, nullable: false}}});
  const input = contract('text', 'string'), output = contract('answer', 'boolean');
  const promptBody = {version: 'actql-model-prompt/0.1',
    payload: {format: 'actql.openai_chat_prompt/0.1', instructions: 'Return the exact boolean.'}};
  const prompt = {...promptBody, self_cid: cid(promptBody)};
  const task = {...original.task, input_contract: input, input_schema_cid: cid(input),
    output_contract: output, output_schema_cid: cid(output), prompt_template_cid: prompt.self_cid};
  const certPath = join(project, 'provider.crt');
  await copyFile(resolve(certificate), certPath);
  const configured = await configureModelTask({project: directory, endpoint: endpoint.href,
    certPath, dataPolicy: fixture?.modelDataPolicy === undefined ? assets['result-policy'] : canonicalText(fixture.modelDataPolicy),
    runtimeSha256: localRuntime.sha256,
    selection: {prefix: 'model', taskId, model, token: adoptedDirectModelCredential, provider, apiMode},
    itemCount: fixture?.modelItems ?? 1, projectRegistry: false, originalTask: {prompt, task}});
  const writeDependentModelPolicy = async (positions: ModelDependencyPositions) => {
    const {task, installation, binding} = configured;
    const identity = {
      task: task.contract_cid, profile: installation.response_profile_cid, binding, outputSchema: task.output_schema_cid,
    };
    const upstream = nativeDependentModelOutputPolicy(identity, identity, positions);
    const policyPath = join(directory, installation.run_policy_file);
    await write(policyPath, {...await json(policyPath), upstream_model_outputs: upstream});
  };
  const dependentModel = fixture?.dependentModel;
  if (dependentModel && dependentModel !== 'explain') await writeDependentModelPolicy(dependentModel);

  const metadataPeers = caseId === 'direct-project-https' ? [directModelMetadataPeer] : [];
  const authorization = await writeAdoptedModelAuthorization(directory, principal, connection, metadataPeers);

  const environment = await json(join(directory, 'environment.json'));
  if (fixture?.logicalStoreOnly) {
    // Borrow the existing static STORE Catalog without installing its writer.
    // Keep the ordinary adopted Project, Model, Account and Read/Store limits.
    const original = await readFile(new URL(
      '../../src/run_publication_host/client_published_store_selection_wbtest.mbt', import.meta.url), 'utf8');
    const logicalWire = original.match(/^\s*#\|(\{"command_contracts":.+\})$/mu)?.[1];
    assert(logicalWire, 'Expected the original published STORE Catalog fixture');
    const logical = JSON.parse(logicalWire);
    for (const field of ['command_contracts', 'connector_catalogs', 'contract_registry', 'mapping_contracts']) {
      assert.deepEqual(environment[field], []);
      environment[field] = logical[field];
    }
    assert.equal(environment.connector_manifest, undefined);
    environment.connector_manifest = logical.connector_manifest;
  }
  const resident = sources === 'resident-lookup-file-store' ? await json(project + '.resident.json') : undefined;
  if (resident) {
    appendResidentEvidence(environment, resident.environment, resident.source);
    await rename(resident.database, join(project, resident.source.database_file));
  }
  environment.model_task_contracts = [configured.task];
  Object.assign(environment.host_policy_profile.capacity, {
    max_model_request_bytes_per_item: 32768, max_model_input_tokens_per_item: 256,
    max_model_total_duration_ms: 6000 * (fixtureRows ?? 1),
  });
  delete environment.evidence_bundle_cid;
  environment.evidence_bundle_cid = cid(environment);
  const configuration = await json(join(directory, 'config.json'));
  configuration.native.check_environment.evidence_bundle_cid = environment.evidence_bundle_cid;
  const {execution_file, ...withoutExecution} = configured.installation;
  const installation = selection === '--omit-execution-selection' ? withoutExecution : {...withoutExecution, execution_file};
  Object.assign(configuration.native.local, {model_http_installations: [installation],
    model_authorization_file: authorization.file});
  configuration.native.local.installation_files.push(...configured.files, ...authorization.files);
  const account = await json(join(directory, 'account.json'));
  account.entries.push(permit('direct-issuer', 'credential/' + authorization.issuer, ['issue']),
    {...permit('direct-raw', configured.task.contract_cid, ['model_raw_capture'], provider),
      outcome: caseId === 'direct-raw-denied' || fixture?.terminalParity === 'raw' ? 'deny' : 'allow'},
    permit('direct-resolve', 'run', ['resolve']),
    permit('direct-sign', 'key/' + authorization.hostKey, ['sign'], connection, authorization.attester),
    {...permit('direct-task', configured.task.contract_cid, ['infer'], provider),
      outcome: fixture?.terminalParity === 'activation' ? 'deny'
        : fixture?.settledEffectRecovery || fixture?.modelCancellation === 'allow' ? 'allow' : 'delegate'});
  if (fixture?.modelCancellation !== undefined) {
    const runEntry = account.entries.find((entry: ReturnType<typeof permit>) =>
      entry.resource.any_of.includes('run') && entry.operation.any_of.includes('cancel'));
    if (runEntry === undefined) account.entries.push(permit('direct-cancel', 'run', ['cancel']));
  }
  if (caseId === 'direct-project-https' || fixture?.terminalParity !== undefined) {
    account.entries.push(permit('direct-https-submit', 'source-free-values', ['write']));
  }
  if (fixtureRows !== undefined) {
    account.entries.push(permit('engine-acceptance-https-submit', 'https-source-query', ['write']));
  }
  if (caseId === 'direct-project-https') {
    account.entries.push(permit('direct-metadata-read', 'run', ['read'], connection, directModelMetadataPeer));
    const effectReviewer = 'effect-reviewer.json';
    const {publicKey} = generateKeyPairSync('ed25519');
    await write(join(directory, effectReviewer), {version: 'actql-config/0.1', native: {
      effect_reviewer: {enabled: true, principal: directModelMetadataPeer, connection,
        key_id: 'direct-effect-reviewer-key', reviewer_id: directModelMetadataPeer,
        public_key_pem: publicKey.export({type: 'spki', format: 'pem'})},
    }});
    Object.assign(configuration.native.local, {reviewer_file: effectReviewer, effect_review_readers: metadataPeers});
    configuration.native.local.installation_files.push(effectReviewer);
  }
  const declaredPolicies = new Map<string, ReturnType<typeof adoptedSourcePolicy>>();
  const sourceKey = (connector: string, resource: string) => `${connector}/${resource}`;
  const addDeclaredPolicy = (connector: string, resource: string, version: string, classification: string) => {
    declaredPolicies.set(sourceKey(connector, resource), adoptedSourcePolicy(connector, resource, version, classification));
  };
  if (sources !== undefined) {
    assert(caseId === 'direct-project' || (caseId === 'direct-project-https' && sources === 'csv-file-store'),
      `Unsupported Project sources for this fixture: ${caseId}, ${sources}`);
    const withStore = sources.endsWith('file-store');
    if (resident) {
      configuration.native.local.source_file = 'source-installation.json';
      configuration.native.local.installation_files.push('source-installation.json');
      await write(join(directory, 'source-installation.json'), {version: 'actql-config/0.1', native: {source: resident.source}});
      account.entries.push(permit('ph1-query', resident.source.source_ref, ['read']));
    }
    if (fixture?.expireLaterSourceApproval) {
      assert(withStore && !resident);
      const resource = 'labels', connector = 'records';
      const original = adoptedSourcePolicy(connector, resource, 'declared_file/0.1', 'internal');
      await writeDeclaredQuerySource({source: directory, directory: project, connection: connector,
        sources: [{resource, alias: 'records.labels', identity: 'name',
          schema: {name: {type: 'string', nullable: false}},
          rows: [{name: 'engine-row-1'}, {name: 'engine-row-2'}],
          facts: {relation_keys: {candidate_keys: [['name']]}}}],
        local: configuration.native.local, account: {entries: []}});
      declaredPolicies.set(sourceKey(connector, resource), original);
      account.entries.push({...permit('ph1-deferred-labels', resource, ['read'], connector), outcome: 'delegate'});
      configuration.native.local.source_acquisition_answering_authorities = [{
        source_ref: original.sourceRef,
        answering_authorities: [projectFileStoreReviewer.id],
      }];
    }
    if (sources === 'lookup-file-store' || resident) account.entries.push(permit('ph1-content', 'contents', ['read'], 'local'));
    if (sources === 'declared' || sources === 'declared-file-store' || sources === 'declared-lookup-file-store') {
      const {projectTemplateFiles} = await import('../../packages/native-cli/lib/project-template.mjs');
      const template = projectTemplateFiles('deal-review-mock');
      const driveOnly = (name: 'connectors.json' | 'mock/catalog.json') => {
        const document = JSON.parse(template[name]);
        return canonicalText({...document, connections: {drive: document.connections.drive}});
      };
      for (const {resource, data_classification} of JSON.parse(template['mock/catalog.json']).connections.drive.views) {
        addDeclaredPolicy('drive', resource, 'declared_file/0.1', data_classification);
      }
      const {drive} = JSON.parse(template['mock/data.json']);
      const [row] = drive.files.rows;
      if (sources === 'declared-lookup-file-store') account.entries.push(permit('ph1-lookup', 'contents', ['read'], 'drive'));
      drive.files.rows = sources === 'declared-lookup-file-store' ? [{...row, name: 'first'}] : Array.from({length: 200}, (_, i) =>
        ({...row, id: 'item-' + i, name: i === 0 ? 'first' : 'other-' + i}));
      const data = join(project, 'drive.json');
      await write(data, {drive});
      configuration.native.local.source_file = 'config.json';
      configuration.native.source = {kind: 'declared_file', data_file: data,
        connections: driveOnly('connectors.json'), catalog: driveOnly('mock/catalog.json')};
      account.entries.push(permit('ph1-listing', 'files', ['read'], 'drive'));
    }
    if (fixture?.lookupAuthority?.lookup === 'site') {
      const resource = 'labels', connector = 'records';
      await writeDeclaredQuerySource({source: directory, directory: project, connection: connector,
        sources: [{resource, alias: 'records.labels', identity: 'name',
          schema: {name: {type: 'string', nullable: false}}, rows: [{name: 'first'}],
          facts: {relation_keys: {candidate_keys: [['name']]}}}],
        local: configuration.native.local, account: {entries: []}});
      addDeclaredPolicy(connector, resource, 'declared_file/0.1', 'internal');
      account.entries.push(permit('ph1-lookup-authority-direct', resource, ['read'], connector));
    }
    const csvSources = fixture?.lookupAuthority?.lookup === 'declared' ||
      sources === 'csv' || sources === 'csv-file-store' ||
      (sources === 'lookup-file-store' && fixture?.csvInputs !== undefined) ||
      (resident && fixtureRows !== undefined);
    const resourceClassifications = {
      ...(csvSources ? {events: 'internal'} : {}),
      ...(sources === 'lookup-file-store' || resident
        ? {files: 'internal', contents: 'internal'}
        : sources === 'file-store' ? {files: 'internal'} : {}),
    };
    if (declareResources) {
      for (const [resource, classification] of Object.entries(resourceClassifications)) {
        addDeclaredPolicy('local', resource, 'local/0.1', classification);
      }
    }
    const tables = {events: {
      format: 'csv', path: 'events.csv', key: ['id'], columns: {id: 'int64', name: 'string'},
    }};
    const additionalTables = [
      ...(fixture?.secondTable ? ['labels' as const] : []),
      ...(fixture?.csvInputs?.extras !== undefined ? ['extras' as const] : []),
    ];
    for (const name of additionalTables) {
      assert(csvSources);
      addDeclaredPolicy('local', name, 'local/0.1', 'internal');
      Object.assign(resourceClassifications, {[name]: 'internal'});
      Object.assign(tables, {[name]: {...tables.events, path: name + '.csv'}});
      account.entries.push(permit('ph1-file-' + name, name, ['read'], 'local'));
    }
    const connections = {local: {connector: 'local', root: '../data',
      ...(declareResources && declaredPolicies.size > 0 ? {resourceClassifications} : {}), tables},
      ...(withStore ? {destination: {connector: 'local', root: '../destination'}} : {}),
      ...(sources === 'file-rest' ? {unused_calendar: {
      connector: 'calendar', api_origin: endpoint.origin, ca_path: certPath,
      credentials: {token: {path: './calendar.token'}},
    }} : {})};
    account.entries.push(permit('ph1-file', 'files', ['read'], 'local'));
    configuration.native.local.installation_files.push('actql.config.json', 'connectors.json');
    await mkdir(join(project, 'data'), {mode: 0o700});
    await writeFile(join(project, 'data/events.csv'), 'id,name\n1,A\n', {mode: 0o600});
    if (csvSources) {
      account.entries.push(permit('ph1-file-table', 'events', ['read'], 'local'));
      const rows = fixtureRows === undefined
        ? Array.from({length: eightRows ? 8 : 256}, (_, i) =>
          [i + 1, i === 0 ? 'first' : 'other-' + i + (eightRows ? 'x'.repeat(244) : '')].join(','))
        : Array.from({length: fixtureRows + 1}, (_, i) =>
          (i + 1) + ',' + (i === fixtureRows ? 'excluded' : 'engine-row-' + (i + 1)));
      const csv = ['id,name', ...rows, ''].join('\n');
      if (eightRows && fixtureRows === undefined) assert.equal(Buffer.byteLength(csv), 1794);
      await writeFile(join(project, 'data/events.csv'), fixture?.lookupAuthority?.lookup === 'declared'
        ? 'id,name\n1,first\n' : fixture?.csvInputs?.events ?? csv);
      const labels = fixtureRows === undefined ? 'id,name\n1,first\n2,other\n'
        : 'id,name\n1,engine-row-1\n2,engine-row-2\n';
      for (const name of additionalTables) {
        await writeFile(join(project, 'data', name + '.csv'), fixture?.csvInputs?.[name] ?? labels,
          {mode: 0o600, flag: 'wx'});
      }
    }
    if (withStore) {
      await mkdir(join(project, 'destination'), {mode: 0o700});
      await writeFile(join(project, 'data/first'), 'input', {flag: 'wx'});
      await write(join(directory, 'host.json'), {version: 'actql-host/0.1'});
      configuration.native.local.initial_host_signing = {principal, connection, resource: 'key/initial-host-attestation'};
      configuration.native.local.effect_review_readers = [principal, ...metadataPeers].sort();
      account.entries.push(permit('store-sign', 'key/initial-host-attestation', ['sign']));
      if (fixture?.storeReview !== undefined) {
        assert.equal(caseId, 'direct-project');
        if (fixture.storeReview === 'external-signature') {
          await writeProjectFileStoreReviewer(directory, join(homedir(), '.config', 'actql'), principal, connection,
            fixture.expireLaterSourceApproval ? ['read_access', 'effect_set'] : ['effect_set']);
          configuration.native.local.reviewer_file = projectFileStoreReviewer.selectionFile;
          configuration.native.local.installation_files.push('host.json', projectFileStoreReviewer.selectionFile);
        }
        account.entries.push(...projectFileStorePermissions(principal, true));
      } else {
        account.entries.push(permit('store-destination', 'files', ['effect', 'files.write', 'read'], 'destination'));
      }
      const read = await json(join(directory, 'read.json'));
      delete read.native.result_read.data_policy_cids;
      read.native.result_read.accepted_run_policy = true;
      if (fixture?.resultPayloadBytes !== undefined) read.native.result_read.max_bytes = fixture.resultPayloadBytes;
      await write(join(directory, 'read.json'), read);
    }
    await write(join(directory, 'actql.config.json'), {version: 'actql-config/0.1', connectors: 'connectors.json'});
    await write(join(directory, 'connectors.json'), {version: 'actql-connectors/0.1', connections});
    if (sources === 'file-rest') {
      account.entries.push(permit('ph1-file-table', 'events', ['read'], 'local'));
      await writeFile(join(directory, 'calendar.token'), 'actql-synthetic-unused-calendar', {mode: 0o600});
    }
    configuration.native.local.installation_files.sort();
  }
  account.entries.sort((left: {entry_id: string}, right: {entry_id: string}) => left.entry_id.localeCompare(right.entry_id));
  await write(join(directory, 'environment.json'), environment);
  await write(join(directory, 'config.json'), configuration);
  await write(join(directory, 'account.json'), account);
  await mkdir(join(project, 'results'), {mode: 0o700});

  const {header} = process.report.getReport() as {header: {glibcVersionRuntime?: string}};
  const macOS = process.platform === 'darwin' ? execFileSync('/usr/bin/sw_vers', ['-productVersion'], {encoding: 'utf8'}).trim() : undefined;
  const env = installedLocalRuntimeEnvironment({root: runtime,
    expected: {sourceSha, platform, localRuntimeSha256: localRuntime.sha256},
    metadata: localRuntime, platformFacts: {macOS, glibc: header.glibcVersionRuntime}, environment: process.env});
  const cliOptions = {cwd: project, env, timeout: 15000, encoding: 'utf8'} as const;
  const call = (...args: string[]) => JSON.parse(execFileSync(cli,
    ['--mode', 'local', '--config-root', directory, '--config-file', 'config.json', ...args], cliOptions));
  const adopt = () => assert.equal(call('adopt', '--initialize-signing', '--json').kind, 'local_host_adopted');

  if (modelProgram) {
    await writeFile(join(project, modelProgram.file), modelProgram.source, {mode: 0o600, flag: 'wx'});
    const explainSourcePolicy = declareResources && fixture?.modelDataPolicy === undefined &&
      selection !== '--mismatched-model-policy';
    if (dependentModel === 'explain') assert(explainSourcePolicy);
    if (explainSourcePolicy) {
      // Explain against the same Source inputs in a disposable Journal and Store.
      const probe = join(project, 'policy-observation');
      await mkdir(probe, {mode: 0o700});
      const probeConfiguration = structuredClone(configuration);
      Object.assign(probeConfiguration.native.local, {state_parent: probe, managed_root: probe});
      const configPath = join(directory, 'config.json');
      const runPath = join(directory, 'run.json');
      const storePath = join(directory, 'store.json');
      const [originalConfig, originalRun, originalStore] = await Promise.all([
        readFile(configPath, 'utf8'), readFile(runPath, 'utf8'), readFile(storePath, 'utf8'),
      ]);
      const probeRun = JSON.parse(originalRun);
      const probeStore = JSON.stringify({...JSON.parse(originalStore), root: join(probe, 'results')});
      probeRun.native.run.store_authority_cid = 'sha256:' + createHash('sha256').update(probeStore).digest('hex');
      await mkdir(join(probe, 'results'), {mode: 0o700});
      let plan;
      try {
        await write(configPath, probeConfiguration);
        await write(runPath, probeRun);
        await writeFile(storePath, probeStore, {mode: 0o600});
        adopt();
        plan = call('--input-root', project, 'explain', '--format', modelProgram.format,
          '--program-file', modelProgram.file, '--explanation-json');
      } finally {
        await writeFile(configPath, originalConfig);
        await writeFile(runPath, originalRun);
        await writeFile(storePath, originalStore);
      }
      assert.equal(plan.plan.provider_io, 0);
      if (dependentModel === 'explain') {
        const steps: readonly {operator: string | null; key: {stage_ordinal: number;
          occurrence: {kind: 'operation'; operation_ordinal: number} | {kind: string}}}[] =
          plan.plan.logical_map.steps;
        const positions = steps.filter(step => step.operator === 'infer').map(({key}) => {
          const occurrence = key.occurrence;
          assert(occurrence.kind === 'operation' && 'operation_ordinal' in occurrence);
          return {stage: key.stage_ordinal, step: occurrence.operation_ordinal};
        }).sort((left, right) => left.stage - right.stage || left.step - right.step);
        assert.equal(positions.length, 2);
        const [producer, receiver] = positions;
        assert(producer.stage < receiver.stage);
        await writeDependentModelPolicy({producer, receiver});
      }
      const views: SourceView[] = plan.context.items.filter((item: {kind: string}) => item.kind === 'source')
        .map((item: {source_view: SourceView}) => item.source_view);
      const admitted = views.map(view => {
        const snapshot = resident?.environment.schema_snapshots.find((value: {
          source_view_contract_cid: string;
        }) => value.source_view_contract_cid === view.contract_cid);
        const original = snapshot ? {
          sourceRef: snapshot.source_ref, dataPolicyCid: snapshot.source_data_policy_cid,
          classification: snapshot.data_classification,
        } : declaredPolicies.get(sourceKey(view.connector, view.resource));
        assert(original, `Missing fixture policy for ${view.connector}/${view.resource}`);
        return {...original, viewCid: view.contract_cid};
      });
      const policy = modelObservationPolicy(admitted);
      await writeFile(join(directory, 'model-data.json'), policy, {mode: 0o600});
      if (views.length > 0 && configuration.native.local.read_file) {
        const read = await json(join(directory, 'read.json'));
        delete read.native.result_read.data_policy_cids;
        read.native.result_read.accepted_run_policy = true;
        await write(join(directory, 'read.json'), read);
      }
    }
  }
  // The disposable Explain obtains model policy from the original views.
  // Adopt the execution installation with the selected Lookup read denied.
  if (fixture?.lookupAuthority?.denied) {
    const entryId = fixture.lookupAuthority.lookup === 'declared' ? 'ph1-lookup' : 'ph1-content';
    const target = account.entries.filter((entry: ReturnType<typeof permit>) => entry.entry_id === entryId);
    assert.equal(target.length, 1);
    assert.deepEqual(target[0].resource.any_of, ['contents']);
    assert.deepEqual(target[0].operation.any_of, ['read']);
    target[0].outcome = 'deny';
    await write(join(directory, 'account.json'), account);
  }
  adopt();
}

const [project, endpoint, sha, caseId, certificate = 'provider.crt', sourceArgument, runtimeDirectory, selection, modelProgram] = process.argv.slice(2);
const sources = sourceArgument === 'none' ? undefined : sourceArgument;
assert(isAdoptedDirectModelCase(caseId));
assert(sources === undefined || sources === 'file' || sources === 'file-rest' || sources === 'file-store' ||
  sources === 'csv' || sources === 'csv-file-store' || sources === 'declared' || sources === 'declared-file-store' ||
  sources === 'lookup-file-store' || sources === 'resident-lookup-file-store' || sources === 'declared-lookup-file-store');
assert(selection === undefined || selection === '--match-model-policy' || selection === '--omit-execution-selection' ||
  selection === '--omit-resource-classifications' || selection === '--mismatched-model-policy' || selection === '--eight-row-source');
await prepareDirectModelProject(project, endpoint, sha, caseId, certificate, sources, runtimeDirectory,
  selection === '--match-model-policy' ? undefined : selection, modelProgram === undefined ? undefined : await json(modelProgram));
