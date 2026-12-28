// Prepare the same adopted Operator originals used by the public SDK fixture.
import assert from 'node:assert/strict';
import {execFileSync, spawnSync} from 'node:child_process';
import {createHash, generateKeyPairSync} from 'node:crypto';
import {copyFile, mkdir, readFile, readdir, realpath, rename, writeFile} from 'node:fs/promises';
import {join, resolve} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {installedLocalRuntimeEnvironment} from '../../packages/native-cli/lib/local-runtime.mjs';
import {canonicalText} from '../check-canonical-json.mjs';
import {prepareNativeNumericOperator} from '../test-native-cli-source-free-install.mjs';

type ModelField = 'string' | 'number' | 'boolean';
type Task = Readonly<{
  task: string;
  denyRawCapture?: boolean;
  provider: string;
  selector: string;
  providerKind: string;
  credential: string;
  endpoint: string;
  apiMode?: string;
  sampling?: Readonly<{temperature: number; topP: number}>;
  maxOutputTokens?: number;
  adapterCid: string;
  sdk: Readonly<{packageName: string; version: string; lockCid: string}>;
  instructions: string;
  input: Readonly<Record<string, ModelField>>;
  output: Readonly<Record<string, ModelField>>;
}>;
type Handling = {cid: string; body: {accepted_classifications: string[]; allowed_regions: string[];
  retention: string; training_use: string}};
type Plan = {configuredHttps?: boolean; tasks: Task[]; resultNames: string[]; handling: Handling};

const cid = (value: unknown) => 'sha256:' + createHash('sha256').update(canonicalText(value)).digest('hex');
const seal = <Body extends object>(body: Body) => ({...body, self_cid: cid(body)});
const original = async (name: string) => JSON.parse(await readFile(name, 'utf8'));
const write = (name: string, value: unknown) => writeFile(name, canonicalText(value), {mode: 0o600, flag: 'wx'});
const principal = 'numeric-operator', connection = 'cli';
const reviewer = 'registered-model-reviewer', reviewerKey = 'registered-model-reviewer-key';
const hostKey = 'registered-model-host-key', issuer = 'registered-model-issuer', attester = 'registered-model-attester';
const native = (kind: string, body: object) => ({version: 'actql-config/0.1', native: {[kind]: body}});
const allow = (id: string, resource: string, operation: string, channel = connection, subject = principal) => ({
  entry_id: id, outcome: 'allow', principal: {any_of: [subject]}, connection: {any_of: [channel]},
  resource: {any_of: [resource]}, operation: {any_of: [operation]}, exclusions: [],
});

export function registeredTaskOriginals(task: Task, handling: Handling, template: {
  limits: Record<string, number>; observations: string[]; controls: object;
}) {
  const contract = (fields: Readonly<Record<string, ModelField>>) => ({
    type: 'object', nullable: false, additional_properties: false,
    fields: Object.fromEntries(Object.entries(fields).map(([name, type]) => [name, {type, nullable: false}])),
  });
  const input = contract(task.input), output = contract(task.output);
  const maxOutputTokens = task.maxOutputTokens ?? 100;
  const prompt = seal({version: 'actql-model-prompt/0.1',
    payload: {format: 'actql.openai_chat_prompt/0.1', instructions: task.instructions}});
  const body = {schema: 'actql.model_task/0.1', task_id: task.task, version: task.task,
    connector_id: task.provider, authored_model_selector: task.selector, task_kind: 'structured_generate',
    input_contract: input, input_schema_cid: cid(input), output_contract: output, output_schema_cid: cid(output),
    prompt_template_cid: prompt.self_cid, generation_config: {max_output_tokens: maxOutputTokens,
      temperature: task.sampling?.temperature ?? 0, top_p: task.sampling?.topP ?? 1},
    max_items: 2, tool_policy: 'none', retrieval_policy: 'none', streaming: false,
    data_handling: {...handling.body, contract_cid: handling.cid}};
  const normalized = {...body, contract_cid: cid(body)};
  const retry = seal({version: 'actql-model-retry-policy/0.1', retryable_failures: []});
  const backoff = seal({version: 'actql-model-backoff/0.1', delays_ms: []});
  const execution = seal({version: 'actql-model-execution-contract/0.1',
    model_task_contract_cid: normalized.contract_cid, retry_classification_contract_cid: retry.self_cid,
    backoff_contract_cid: backoff.self_cid, max_attempts_per_slot: 1, max_total_attempts: 2,
    max_total_cost_units: 0, max_total_duration_ms: 6000, max_total_wire_bytes: 262144,
    max_total_token_reservation: 2048, media_input_contracts: {}, default_publication: 'outcomes'});
  const codec = task.apiMode === 'responses' ? 'actql/openai-responses-envelope' : 'actql/registered-sdk-output';
  const profile = seal({version: 'actql-model-response-profile/0.1',
    adapter: {builder_id: 'actql/registered-sdk', builder_revision: '1', codec_id: codec,
      codec_revision: '1', build_artifact_cid: task.adapterCid, port_abi: 'model-physical-port/1',
      sdk: {package: task.sdk.packageName, version: task.sdk.version, interface: 'v4', lock_artifact_cid: task.sdk.lockCid}},
    operation: {endpoint: task.endpoint, method: 'POST', streaming: false},
    task: {contract_cid: normalized.contract_cid, kind: normalized.task_kind,
      input_schema_cid: normalized.input_schema_cid, output_schema_cid: normalized.output_schema_cid},
    completion: {validator_id: codec, validator_revision: '1', validator_artifact_cid: task.adapterCid,
      basis: 'generation_finish', transport_eof: true, endpoint_envelope: true, output_contract: true},
    probability: null, observations: template.observations, controls: template.controls,
    limits: {...template.limits, request_bytes: 32768, response_bytes: 65536, header_bytes: 4096,
      chunk_bytes: 4096, adapter_holding_bytes: 131072, adapter_workspace_bytes: 65536,
      active_slots: 1, unsettled_slots: 1}});
  const document = {task: task.task, model: {provider: task.provider, name: task.selector},
    instructions: task.instructions, input: task.input, output: task.output,
    limits: {max_items: 2, max_output_tokens: maxOutputTokens}};
  return {normalized, document, profile, execution: {contract_cid: execution.self_cid,
    contract: canonicalText(execution), prompt: canonicalText(prompt), retry_policy: canonicalText(retry),
    backoff: canonicalText(backoff)}};
}

async function prepare(project: string, cert: string, expectedSha: string, plan: Plan, checkProgram?: string) {
  const cli = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
  assert(cli, 'The registered Model fixture requires the same-cohort Native adopter');
  const runtime = await realpath('node_modules/@actql/local-node/_build/local-runtime');
  const {sourceSha, platform, localRuntime, binarySha256} = await original(join(runtime, 'artifact.json'));
  assert.equal(sourceSha, expectedSha);
  assert.equal(createHash('sha256').update(await readFile(cli)).digest('hex'), binarySha256);
  const runtimeWire = await readFile(join(runtime, localRuntime.path), 'utf8');
  const libraries = JSON.parse(runtimeWire).libraries as {role: string; path: string}[];
  const library = (role: string) => {
    const matches = libraries.filter(member => member.role === role);
    assert.equal(matches.length, 1, role);
    return join(runtime, matches[0].path);
  };
  const names = ['environment', 'fragment', 'ordered', 'registry', 'result-policy', 'values'] as const;
  const assets = Object.fromEntries(await Promise.all(names.map(async name =>
    [name, await readFile(join(runtime, 'data', name + '.json'), 'utf8')]))) as Record<typeof names[number], string>;
  await prepareNativeNumericOperator({project, assets, libraries: {sqlite: library('sqlite'), crypto: library('crypto')},
    runtimeWire, maxRows: 32, additionalResultNames: plan.resultNames});
  const source = join(project, 'source');
  await mkdir(source, {mode: 0o700});
  for (const name of await readdir(project)) {
    if (name !== 'source') await rename(join(project, name), join(source, name === 'operator.json' ? 'config.json' : name));
  }
  const material = (name: string, value: unknown) => write(join(source, name), value);
  const caPath = join(project, 'provider.crt');
  await copyFile(cert, caPath);
  const [{wire: retention}, {wire: metadata}, {wire: clock}] = await original(join(source, 'retention.json'));
  const rawPolicies = {'model-retention.json': retention, 'model-metadata.json': metadata,
    'model-clock.json': clock, 'model-data.json': assets['result-policy']};
  for (const [name, wire] of Object.entries(rawPolicies)) {
    await writeFile(join(source, name), wire, {mode: 0o600, flag: 'wx'});
  }
  await material('model-policy.json', {ca_path: caPath, connect_timeout_ms: 1000, operation_timeout_ms: 4000,
    credential_expires_at_ms: Date.now() + 172800000, max_projection_frames: 1000,
    attempt_tokens: 1024, attempt_cost_units: 0, input_classification: 'public', provider_region: 'global',
    provider_retention: true, provider_training_use: false, retention_contract_file: 'model-retention.json',
    metadata_retention_file: 'model-metadata.json', clock_contract_file: 'model-clock.json',
    data_policy_file: 'model-data.json', available_until: '2099-01-01T00:00:00.000Z',
    delete_by: '2099-01-02T00:00:00.000Z', extension_ceiling_at: '2099-01-02T00:00:00.000Z',
    metadata_delete_by: '2099-01-03T00:00:00.000Z'});
  const template = (await original(fileURLToPath(new URL('../../portability/corpus/model-response-profiles.json', import.meta.url)))).cases[0].body;
  const tasks = [], models = [], modelFiles = ['actql.config.json', 'model-tasks.json', 'model-policy.json', ...Object.keys(rawPolicies)];
  for (const [index, task] of plan.tasks.entries()) {
    const {normalized, document, profile, execution} = registeredTaskOriginals(task, plan.handling, template);
    const taskFile = `task-${index}.json`, profileFile = `model-response-${index}.json`, executionFile = `model-execution-${index}.json`;
    await material(taskFile, document);
    await material(profileFile, profile);
    await material(executionFile, execution);
    tasks.push(normalized);
    modelFiles.push(taskFile, profileFile, executionFile);
    models.push({transport: 'registered_sdk', task_id: task.task, provider_id: task.provider,
      response_profile: profileFile, response_profile_cid: profile.self_cid,
      execution_file: executionFile, run_policy_file: 'model-policy.json'});
  }
  await material('actql.config.json', {version: 'actql-config/0.1', model_tasks: './model-tasks.json'});
  await material('model-tasks.json', {version: 'actql-model-tasks/0.1',
    tasks: Object.fromEntries(plan.tasks.map((task, index) => [task.task, `./task-${index}.json`])),
    providers: Object.fromEntries(plan.tasks.map(task => [task.provider, {type: task.providerKind, api_key_env: task.credential}]))});

  async function signing(key: string, purpose: string, signer: string) {
    const pem = generateKeyPairSync('ed25519');
    const publicKey = pem.publicKey.export({type: 'spki', format: 'pem'});
    await writeFile(join(source, key + '.pem'), pem.privateKey.export({type: 'pkcs8', format: 'pem'}), {mode: 0o600, flag: 'wx'});
    await material(key + '.json', native('signing_key', {checkpoint_kinds: ['model_invocation'],
      connection, enabled: true, key_id: key, principal: signer, private_key_file: key + '.pem',
      public_key_pem: publicKey, purpose, resource: 'key/' + key}));
    return publicKey;
  }
  const reviewPublicKey = await signing(reviewerKey, 'reviewer_proof', principal);
  await signing(hostKey, 'host_attestation', attester);
  const authorization = {
    'model-authorization.json': native('model_authorization', {answering_authorities: [reviewer],
      host_key_file: hostKey + '.json', issuer_file: 'model-issuer.json', review_readers: [principal],
      reviewers: [{reviewer_file: 'model-reviewer.json', signing_key_file: reviewerKey + '.json'}]}),
    'model-reviewer.json': native('model_reviewer', {connection, enabled: true, key_id: reviewerKey,
      principal, public_key_pem: reviewPublicKey, reviewer_id: reviewer}),
    'model-issuer.json': native('credential_issuer', {connection, enabled: true,
      expires_at: '2099-01-01T00:00:00.000Z', issuer_authority: issuer, max_uses: 2, principal}),
  };
  for (const [name, body] of Object.entries(authorization)) await material(name, body);
  const environment = await original(join(source, 'environment.json'));
  // CheckEnvironment orders whole members, including their own contract_cid.
  // Keep the authored task order for the matching installations and grants.
  environment.model_task_contracts = tasks.map(task => ({task, member: cid(task)}))
    .sort((a, b) => a.member < b.member ? -1 : a.member > b.member ? 1 : 0).map(({task}) => task);
  Object.assign(environment.host_policy_profile.capacity, {
    max_model_request_bytes_per_item: 32768, max_model_input_tokens_per_item: 256, max_model_total_duration_ms: 6000,
  });
  delete environment.evidence_bundle_cid;
  environment.evidence_bundle_cid = cid(environment);
  const configuration = await original(join(source, 'config.json'));
  configuration.native.check_environment.evidence_bundle_cid = environment.evidence_bundle_cid;
  Object.assign(configuration.native.local, {model_http_installations: models, model_authorization_file: 'model-authorization.json'});
  configuration.native.local.installation_files.push(...modelFiles, ...Object.keys(authorization), hostKey + '.json', reviewerKey + '.json');
  const account = await original(join(source, 'account.json'));
  if (plan.configuredHttps) account.entries.push(allow('compute-write', 'source-free-values', 'write'));
  account.entries.push(allow('registered-issuer', 'credential/' + issuer, 'issue'),
    allow('registered-resolve', 'run', 'resolve'), allow('registered-sign', 'key/' + hostKey, 'sign', connection, attester));
  for (const [index, task] of tasks.entries()) {
    const raw = allow('registered-raw-' + index, task.contract_cid, 'model_raw_capture', task.connector_id);
    account.entries.push(plan.tasks[index].denyRawCapture ? {...raw, outcome: 'deny'} : raw,
      {...allow('registered-task-' + index, task.contract_cid, 'infer', task.connector_id), outcome: 'delegate'});
  }
  account.entries.sort((left: {entry_id: string}, right: {entry_id: string}) => left.entry_id.localeCompare(right.entry_id));
  for (const [name, body] of [['environment.json', environment], ['config.json', configuration], ['account.json', account]] as const) {
    await writeFile(join(source, name), canonicalText(body), {mode: 0o600});
  }
  await mkdir(join(project, 'results'), {mode: 0o700});
  const {header} = process.report.getReport() as {header: {glibcVersionRuntime?: string}};
  const macOS = process.platform === 'darwin' ? execFileSync('/usr/bin/sw_vers', ['-productVersion'], {encoding: 'utf8'}).trim() : undefined;
  const env = installedLocalRuntimeEnvironment({root: runtime,
    expected: {sourceSha, platform, localRuntimeSha256: localRuntime.sha256},
    metadata: localRuntime, platformFacts: {macOS, glibc: header.glibcVersionRuntime}, environment: process.env});
  const adopted = execFileSync(cli, ['--mode', 'local', '--config-root', source, '--config-file', 'config.json',
    'adopt', '--initialize-signing', '--json'], {cwd: project, env, timeout: 15000, encoding: 'utf8'});
  assert.equal(JSON.parse(adopted).kind, 'local_host_adopted');
  if (checkProgram !== undefined) {
    const filename = 'unavailable-model.json';
    await writeFile(join(project, filename), await readFile(checkProgram), {mode: 0o600, flag: 'wx'});
    const args = ['--mode', 'local', '--config-root', source, '--config-file', 'config.json', '--input-root', project];
    const invoke = (command: string[]) => execFileSync(cli, [...args, ...command],
      {cwd: project, env, timeout: 15000, encoding: 'utf8'});
    const check = JSON.parse(invoke(['check', '--program-file', filename, '--format', 'json', '--json']));
    assert.equal(check.outcome, 'completed');
    assert.equal(check.report.verdict, 'verified');
    assert.deepEqual(check.report.runnable, {verdict: 'no', reasons: [{code: 'implementation_limit'}]});

    const nonce = 'registered-model-without-native-runtime';
    const reference = 'unavailable-model-submission.json';
    await writeFile(join(project, reference), invoke(['new-submission', '--request-id', nonce]),
      {mode: 0o600, flag: 'wx'});
    const run = spawnSync(cli, [...args, 'run', '--program-file', filename, '--format', 'json', '--json',
      '--submission-ref-file', reference, '--request-id', nonce, '--operation-attempt-id', nonce],
      {cwd: project, env, timeout: 15000, encoding: 'utf8'});
    assert.ifError(run.error);
    assert.equal(run.status, 1);
    assert.match(run.stderr, /LocalValuesExecutionProfileNotSupported/u);
  }
}

if (process.argv[1] !== undefined && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  const [project, certificate, sourceSha, plan, checkProgram] = process.argv.slice(2);
  assert(project && certificate && sourceSha && plan);
  await prepare(project, certificate, sourceSha, await original(plan), checkProgram);
}
