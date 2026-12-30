// Author only project originals. Adoption is performed by the verified Native
// launcher; the separate packed consumer uses the installed public Node SDK.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash, generateKeyPairSync} from 'node:crypto';
import {copyFile, mkdir, readFile, readdir, realpath, rename, writeFile} from 'node:fs/promises';
import {join, resolve} from 'node:path';
import {installedLocalRuntimeEnvironment} from '../../packages/native-cli/lib/local-runtime.mjs';
import {canonicalText} from '../check-canonical-json.mjs';
import {configureModelTask} from '../native-cli-model-scenario.mjs';
import {writeAdoptedModelAuthorization} from './adopted-model-authorization.mjs';
import {prepareNativeNumericOperator} from '../test-native-cli-source-free-install.mjs';
import {adoptedDirectModelCredential, adoptedDirectModelProfile, directModelMetadataPeer, isAdoptedDirectModelCase,
  type adoptedDirectModelCases} from './direct-model-physical.fixture.mjs';

const cid = (value: unknown) => 'sha256:' + createHash('sha256').update(canonicalText(value)).digest('hex');
const json = async (name: string) => JSON.parse(await readFile(name, 'utf8'));
const write = (name: string, value: unknown) => writeFile(name, canonicalText(value), {mode: 0o600});
const taskId = 'model-task:first.v1', provider = 'models/http';
const principal = 'numeric-operator', connection = 'cli';
const permit = (id: string, resource: string, operations: string[], selected = connection, subject = principal) => ({
  entry_id: id, outcome: 'allow', principal: {any_of: [subject]}, connection: {any_of: [selected]},
  resource: {any_of: [resource]}, operation: {any_of: operations}, exclusions: [],
});

async function prepareDirectModelProject(project: string, peer: string, expectedSha: string,
  caseId: typeof adoptedDirectModelCases[number], certificate: string, sources?: 'file' | 'file-rest' | 'file-store' | 'declared' | 'declared-file-store' | 'csv' | 'csv-file-store' | 'lookup-file-store' | 'resident-lookup-file-store' | 'declared-lookup-file-store',
  runtimeDirectory = 'node_modules/@actql/local-node/_build/local-runtime', omitExecutionSelection = false, omitResourceClassifications = false) {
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
  await prepareNativeNumericOperator({project, assets, libraries: {sqlite: library('sqlite'), crypto: library('crypto')},
    runtimeWire, maxRows: 32, additionalResultNames: ['answer']});
  const directory = join(project, 'source');
  await mkdir(directory, {mode: 0o700});
  for (const name of await readdir(project)) {
    if (name !== 'source') await rename(join(project, name), join(directory, name === 'operator.json' ? 'config.json' : name));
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
    certPath, dataPolicy: assets['result-policy'], runtimeSha256: localRuntime.sha256,
    selection: {prefix: 'model', taskId, model, token: adoptedDirectModelCredential, provider, apiMode}, itemCount: 1, projectRegistry: false, originalTask: {prompt, task}});

  const metadataPeers = caseId === 'direct-project-https' ? [directModelMetadataPeer] : [];
  const authorization = await writeAdoptedModelAuthorization(directory, principal, connection, metadataPeers);

  const environment = await json(join(directory, 'environment.json'));
  const resident = sources === 'resident-lookup-file-store' ? await json(project + '.resident.json') : undefined;
  if (resident) {
    const {host_policy_profile} = environment;
    Object.assign(environment, resident.environment, {host_policy_profile});
    await rename(resident.database, join(project, resident.source.database_file));
  }
  environment.model_task_contracts = [configured.task];
  Object.assign(environment.host_policy_profile.capacity, {
    max_model_request_bytes_per_item: 32768, max_model_input_tokens_per_item: 256, max_model_total_duration_ms: 6000,
  });
  delete environment.evidence_bundle_cid;
  environment.evidence_bundle_cid = cid(environment);
  const configuration = await json(join(directory, 'config.json'));
  configuration.native.check_environment.evidence_bundle_cid = environment.evidence_bundle_cid;
  const {execution_file, ...withoutExecution} = configured.installation;
  const installation = omitExecutionSelection ? withoutExecution : {...withoutExecution, execution_file};
  Object.assign(configuration.native.local, {model_http_installations: [installation],
    model_authorization_file: authorization.file});
  configuration.native.local.installation_files.push(...configured.files, ...authorization.files);
  const account = await json(join(directory, 'account.json'));
  account.entries.push(permit('direct-issuer', 'credential/' + authorization.issuer, ['issue']),
    {...permit('direct-raw', configured.task.contract_cid!, ['model_raw_capture'], provider),
      outcome: caseId === 'direct-raw-denied' ? 'deny' : 'allow'},
    permit('direct-resolve', 'run', ['resolve']),
    permit('direct-sign', 'key/' + authorization.hostKey, ['sign'], connection, authorization.attester),
    {...permit('direct-task', configured.task.contract_cid!, ['infer'], provider), outcome: 'delegate'});
  if (caseId === 'direct-project-https') {
    account.entries.push(permit('direct-https-submit', 'source-free-values', ['write']));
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
  if (sources !== undefined) {
    assert.equal(caseId, 'direct-project');
    const withStore = sources.endsWith('file-store');
    if (resident) {
      configuration.native.local.source_file = 'source-installation.json';
      configuration.native.local.installation_files.push('source-installation.json');
      await write(join(directory, 'source-installation.json'), {version: 'actql-config/0.1', native: {source: resident.source}});
      account.entries.push(permit('ph1-query', resident.source.source_ref, ['read']));
    }
    if (sources === 'lookup-file-store' || resident) account.entries.push(permit('ph1-content', 'contents', ['read'], 'local'));
    if (sources === 'declared' || sources === 'declared-file-store' || sources === 'declared-lookup-file-store') {
      const {projectTemplateFiles} = await import('../../packages/native-cli/lib/project-template.mjs');
      const template = projectTemplateFiles('deal-review-mock');
      const driveOnly = (name: 'connectors.json' | 'mock/catalog.json') => {
        const document = JSON.parse(template[name]);
        return canonicalText({...document, connections: {drive: document.connections.drive}});
      };
      const {drive} = JSON.parse(template['mock/data.json']);
      const [row] = drive.files.rows;
      if (sources === 'declared-lookup-file-store') account.entries.push(permit('ph1-lookup', 'contents', ['read'], 'drive'));
      drive.files.rows = sources === 'declared-lookup-file-store' ? [{...row, name: 'first'}] : Array.from({length: 256}, (_, i) =>
        ({...row, id: 'item-' + i, name: i === 0 ? 'first' : 'other-' + i}));
      const data = join(project, 'drive.json');
      await write(data, {drive});
      configuration.native.local.source_file = 'config.json';
      configuration.native.source = {kind: 'declared_file', data_file: data,
        connections: driveOnly('connectors.json'), catalog: driveOnly('mock/catalog.json')};
      account.entries.push(permit('ph1-listing', 'files', ['read'], 'drive'));
    }
    const resourceClassifications = sources === 'csv' || sources === 'csv-file-store'
      ? {events: 'internal'}
      : sources === 'lookup-file-store' || resident
        ? {files: 'internal', contents: 'internal'}
        : sources === 'file-store' ? {files: 'internal'} : undefined;
    const connections = {local: {connector: 'local', root: '../data',
      ...(!omitResourceClassifications && resourceClassifications ? {resourceClassifications} : {}), tables: {events: {
      format: 'csv', path: 'events.csv', key: ['id'], columns: {id: 'int64', name: 'string'},
    }}}, ...(withStore ? {destination: {connector: 'local', root: '../destination'}} : {}),
      ...(sources === 'file-rest' ? {unused_calendar: {
      connector: 'calendar', api_origin: endpoint.origin, ca_path: certPath,
      credentials: {token: {path: './calendar.token'}},
    }} : {})};
    account.entries.push(permit('ph1-file', 'files', ['read'], 'local'));
    configuration.native.local.installation_files.push('actql.config.json', 'connectors.json');
    await mkdir(join(project, 'data'), {mode: 0o700});
    await writeFile(join(project, 'data/events.csv'), 'id,name\n1,A\n', {mode: 0o600});
    if (sources === 'csv' || sources === 'csv-file-store') {
      account.entries.push(permit('ph1-file-table', 'events', ['read'], 'local'));
      const rows = Array.from({length: 256}, (_, i) => [i + 1, i === 0 ? 'first' : 'other-' + i].join(','));
      await writeFile(join(project, 'data/events.csv'), ['id,name', ...rows, ''].join('\n'));
    }
    if (withStore) {
      await mkdir(join(project, 'destination'), {mode: 0o700});
      await writeFile(join(project, 'data/first'), 'input', {flag: 'wx'});
      await write(join(directory, 'host.json'), {version: 'actql-host/0.1'});
      configuration.native.local.initial_host_signing = {principal, connection, resource: 'key/initial-host-attestation'};
      configuration.native.local.effect_review_readers = [principal];
      account.entries.push(permit('store-sign', 'key/initial-host-attestation', ['sign']),
        permit('store-destination', 'files', ['effect', 'files.write', 'read'], 'destination'));
      const read = await json(join(directory, 'read.json'));
      delete read.native.result_read.data_policy_cids;
      read.native.result_read.accepted_run_policy = true;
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
  const adopted = execFileSync(cli, ['--mode', 'local', '--config-root', directory, '--config-file', 'config.json',
    'adopt', '--initialize-signing', '--json'], {cwd: project, env, timeout: 15000, encoding: 'utf8'});
  assert.equal(JSON.parse(adopted).kind, 'local_host_adopted');
}

const [project, endpoint, sha, caseId, certificate = 'provider.crt', sourceArgument, runtimeDirectory, selection] = process.argv.slice(2);
const sources = sourceArgument === 'none' ? undefined : sourceArgument;
assert(isAdoptedDirectModelCase(caseId));
assert(sources === undefined || sources === 'file' || sources === 'file-rest' || sources === 'file-store' ||
  sources === 'csv' || sources === 'csv-file-store' || sources === 'declared' || sources === 'declared-file-store' ||
  sources === 'lookup-file-store' || sources === 'resident-lookup-file-store' || sources === 'declared-lookup-file-store');
assert(selection === undefined || selection === '--omit-execution-selection' || selection === '--omit-resource-classifications');
await prepareDirectModelProject(project, endpoint, sha, caseId, certificate, sources, runtimeDirectory,
  selection === '--omit-execution-selection', selection === '--omit-resource-classifications');
