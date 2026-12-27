import assert from 'node:assert/strict';
import {createHash, generateKeyPairSync} from 'node:crypto';
import {readFile, realpath, writeFile} from 'node:fs/promises';
import {join, resolve} from 'node:path';
import {canonicalText} from '../check-canonical-json.mjs';
import {configureModelTask} from '../native-cli-model-scenario.mjs';
import {residentSourceFixturePermission, writeFiniteValuesOperatorFixture} from '../test-native-local-source-result.mjs';
import {writeAdoptedModelAuthorization, type AdoptedModelAuthorizationLimits} from './adopted-model-authorization.mjs';
import {modelMetadataOnlyPrincipal, modelMetadataReadPermission} from './model-custody-fixture.mjs';
import {configuration} from './installed-infer-fixture.mjs';
import {configuration as acquiredConfiguration, configureAcquiredInferSource,
  instructions as acquiredInstructions, sourceRef as acquiredSourceRef} from './installed-acquired-infer-fixture.mjs';
import {writeNativeDuckDbSources, type AdoptedDuckDbSources} from './native-duckdb-query-adoption.mjs';
import type {FixtureEnvironment} from './source-multi-infer-evidence.mjs';
import {nativeFileModelEffectPolicy} from './native-file-model-effect-policy.mjs';
import {writeDeclaredQuerySource} from './native-file-query-adoption.mjs';
import {adoptNativeLocalForTest} from './native-local-adoption.mjs';

const [directory, endpoint, mode, certificate, ...options] = process.argv.slice(2);
assert(mode === 'local' || mode === 'remote');
const runtime = await realpath('node_modules/@actql/local-node/_build/local-runtime');
const read = async (file: string) => JSON.parse(await readFile(file, 'utf8'));
const artifact = await read(join(runtime, 'artifact.json'));
const cli = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
assert(cli);
assert.equal(createHash('sha256').update(await readFile(cli)).digest('hex'), artifact.binarySha256,
  'Source INFER adopts with the Native producer of the installed runtime');
const baseOption = options.find(option => option.startsWith('--base-environment='));
const base = await read(baseOption?.slice('--base-environment='.length) ?? 'base-environment.json');
const sourceEnvironment = options.find(option => option.startsWith('--source-environment='))
  ?.slice('--source-environment='.length) ?? 'source-environment.json';
const acquiredDatabase = options.find(option => option.startsWith('--acquired-duckdb='))?.slice('--acquired-duckdb='.length);
const restrictedSource = options.includes('--restricted-acquired-source');
const egressRefusal = options.find(option => option.startsWith('--egress-refusal='))
  ?.slice('--egress-refusal='.length);
assert(!restrictedSource || acquiredDatabase !== undefined);
assert(egressRefusal === undefined || acquiredDatabase !== undefined && !restrictedSource &&
  ['region', 'retention', 'training'].includes(egressRefusal));
const {installation} = acquiredDatabase === undefined ? configuration(base) : acquiredConfiguration(base);
const [original] = JSON.parse(installation.environmentWire).model_task_contracts;
const inputLimit = options.includes('--host-infer-items');
const projectFiles = options.includes('--project-files');
const projectWithDeclaredFile = options.includes('--project-with-declared-file');
assert(!projectWithDeclaredFile || projectFiles);
const projectListingView = options.find(option => option.startsWith('--project-listing-view='))
  ?.slice('--project-listing-view='.length);
assert(projectListingView === undefined || (projectFiles && /^sha256:[a-f0-9]{64}$/.test(projectListingView)));
const declaredFile = options.includes('--declared-file');
const heldProvider = options.includes('--hold-provider');
const observeHeldProvider = options.includes('--observe-held-provider');
const providerDurationMs = observeHeldProvider ? 15_000 : heldProvider ? 6000 : 500;
const itemOption = options.find(option => option.startsWith('--model-items='));
const itemCount = itemOption === undefined ? undefined : Number(itemOption.slice('--model-items='.length));
if (itemCount !== undefined) assert(Number.isSafeInteger(itemCount) && itemCount > 0);
const retainedRunsOption = options.find(option => option.startsWith('--retained-model-runs='));
const retainedRuns = retainedRunsOption === undefined ? 1 : Number(retainedRunsOption.slice('--retained-model-runs='.length));
assert(Number.isSafeInteger(retainedRuns) && retainedRuns > 0 &&
  (retainedRunsOption === undefined || acquiredDatabase === undefined));
const retainedEvidenceOption = options.find(option => option.startsWith('--retained-model-evidence-objects='));
const retainedEvidenceObjects = retainedEvidenceOption === undefined ? 0 :
  Number(retainedEvidenceOption.slice('--retained-model-evidence-objects='.length));
if (retainedEvidenceOption !== undefined) {
  assert(retainedRunsOption !== undefined && Number.isSafeInteger(retainedEvidenceObjects) && retainedEvidenceObjects > 0);
}
const storeObjects = 32 * retainedRuns + retainedEvidenceObjects;
assert(Number.isSafeInteger(storeObjects));
const secondModelScope = options.includes('--second-model-scope');
const filePolicy = declaredFile ? nativeFileModelEffectPolicy() : undefined;
const capacity = inputLimit
  ? {...base.host_policy_profile.capacity, max_infer_items: 1}
  : base.host_policy_profile.capacity;
assert(acquiredDatabase === undefined || (!declaredFile && !inputLimit));
type AcquiredEnvironment = FixtureEnvironment & NonNullable<AdoptedDuckDbSources['checkedEnvironment']>;
const acquired = acquiredDatabase === undefined ? undefined : {
  ...configureAcquiredInferSource<AcquiredEnvironment>(await read(sourceEnvironment), base.host_policy_profile,
    restrictedSource ? 'restricted' : 'public'),
  database: acquiredDatabase,
};
const source = acquired !== undefined
  ? (await writeNativeDuckDbSources({
    directory, sources: [{sourceRef: acquiredSourceRef, database: acquired.database, schema: 'main', table: 'records',
      acquisitionPlanning: {policy: 'priority', priority: ['nativeQuery', 'broadQuery']}}],
    checkedEnvironment: acquired.environment, resultNames: ['answer'], configuredHttps: mode === 'remote',
    capacity, standardResultStore: true, cancellation: options.includes('--allow-run-cancellation'),
    sourceRead: options.includes('--deny-acquired-source-read') ? 'deny' : 'allow',
  }, resolve('node_modules/@actql/local-node'))).configurationDirectory
  : await writeFiniteValuesOperatorFixture({
    artifactDirectory: runtime, artifact, directory, configuredHttps: mode === 'remote', capacity,
    // Keep the ordinary per-Run allowance alongside the evidence series under test.
    storeObjects, cancellation: options.includes('--allow-run-cancellation'),
    ...(retainedEvidenceObjects === 0 ? {} : {storeCapacityRuns: retainedRuns}),
    ...(options.includes('--delegate-preparation') ? {computeOutcome: 'delegate'} : {}),
    ...(options.includes('--result-answer') ? {resultName: 'answer'} : {}),
    ...(projectFiles ? {resultNames: ['answer', 'main']} : {}),
    ...(secondModelScope || options.includes('--result-other') ? {resultNames: ['answer', 'other']} : {}),
  });
if (options.includes('--signing-only')) {
  assert.equal(mode, 'remote');
  const config = await read(join(source, 'config.json'));
  const account = await read(join(source, 'account.json'));
  const reviewer = 'checkpoint-reviewer', reader = 'checkpoint-reader';
  const file = 'effect-reviewer.json';
  const {publicKey} = generateKeyPairSync('ed25519');
  const reviewerFile = {version: 'actql-config/0.1', native: {effect_reviewer: {
    enabled: true, principal: reviewer, connection: 'cli', key_id: 'reviewer', reviewer_id: 'reviewer',
    public_key_pem: publicKey.export({type: 'spki', format: 'pem'}),
  }}};
  config.native.local.reviewer_file = file;
  config.native.local.effect_review_readers = [reader];
  config.native.local.installation_files.push(file);
  config.native.local.installation_files.sort();
  for (const subject of [reader, reviewer]) {
    account.entries.push({...residentSourceFixturePermission(subject, 'run', 'read'), principal: {any_of: [subject]}});
  }
  account.entries.sort((left: {entry_id: string}, right: {entry_id: string}) =>
    left.entry_id.localeCompare(right.entry_id));
  for (const [name, value] of Object.entries({[file]: reviewerFile, 'config.json': config, 'account.json': account})) {
    await writeFile(join(source, name), canonicalText(value));
  }
  await adoptNativeLocalForTest({runtime, directory, configurationDirectory: source, cwd: directory, initializeSigning: true});
  process.exit(0);
}
const instructions = options.find(option => option.startsWith('--instructions='))?.slice('--instructions='.length);
const prompt = {
  version: 'actql-model-prompt/0.1',
  payload: {format: 'actql.openai_chat_prompt/0.1', instructions: acquired === undefined ? instructions ?? 'Classify urgency.' : acquiredInstructions},
};
const cid = (body: unknown) => 'sha256:' + createHash('sha256').update(canonicalText(body)).digest('hex');
const task = {...original, prompt_template_cid: cid(prompt), data_handling: {
  ...original.data_handling, allowed_regions: ['explicit-fixture-region'],
}};
const projectListingPolicy = (view: string) => {
  const source_ref = 'connector://files/files#records';
  const source_data_policy_cid = cid({schema: 'actql.contract/0.1', id: 'files/files/records/policy',
    version: 'local/0.1', kind: 'data_policy', body: {
      version: 'actql-source-data-policy/0.1', source_ref, classification: 'internal',
    }});
  const response = cid({version: 'actql-source-response-policy/0.1', classification: 'internal',
    minimum_classification: null, source_data_policy_cid, source_ref, source_view_contract_cid: view});
  return canonicalText({version: 'actql-effective-data-policy/0.1', classification: 'unknown',
    unknown_provenance: true, source_data_policy_cids: [source_data_policy_cid], source_response_policy_cids: [response]});
};
const configured = await configureModelTask({
  project: source, endpoint, certPath: resolve(certificate),
  dataPolicy: projectListingView !== undefined ? projectListingPolicy(projectListingView)
    : acquired !== undefined ? canonicalText(acquired.dataPolicy) : filePolicy === undefined
    ? await readFile(join(runtime, 'data', 'result-policy.json'), 'utf8')
    : canonicalText(filePolicy.modelRawDataPolicy),
  runtimeSha256: artifact.localRuntime.sha256,
  selection: {prefix: 'model', taskId: task.task_id, model: task.authored_model_selector,
    token: 'packed-infer-fixture-token', provider: task.connector_id, apiMode: 'chat-completions'},
  executionLimits: inputLimit
    ? {attempts: 2, requestBytes: 2000, tokens: 66, durationMs: 1000}
    : {attempts: (itemCount ?? 1) + (secondModelScope ? 1 : 0), requestBytes: 1000,
      tokens: 33, durationMs: providerDurationMs},
  itemCount: itemCount ?? task.max_items, projectRegistry: false, originalTask: {task, prompt: {...prompt, self_cid: cid(prompt)}},
});
if (egressRefusal !== undefined) {
  const file = join(source, 'model-policy.json');
  const policy = await read(file);
  if (egressRefusal === 'region') policy.provider_region = 'other-fixture-region';
  if (egressRefusal === 'retention') policy.provider_retention = true;
  if (egressRefusal === 'training') policy.provider_training_use = true;
  await writeFile(file, canonicalText(policy));
}
if (restrictedSource) {
  assert.deepEqual(task.data_handling.accepted_classifications, ['public', 'internal']);
  const {model_defaults: {models: [model]}} = await read(join(source, 'model-provider.json'));
  const {contract_cid: _contract, ...handling} = task.data_handling;
  assert.deepEqual(model.data_handling.body, handling);
  const {provider_region, provider_retention, provider_training_use} = await read(join(source, 'model-policy.json'));
  assert.deepEqual(handling.allowed_regions, [provider_region]);
  assert.equal(handling.retention, 'none');
  assert.equal(handling.training_use, 'forbidden');
  assert.equal(provider_retention, false);
  assert.equal(provider_training_use, false);
}
const {evidence_bundle_cid: _, ...environment} = await read(join(source, 'environment.json'));
assert.deepEqual(environment.host_policy_profile.capacity, capacity);
environment.model_task_contracts = [configured.task];
const authorizationOption = options.find(option => option.startsWith('--model-authorization-limits='));
const authorizationLimits: AdoptedModelAuthorizationLimits | undefined = authorizationOption === undefined
  ? undefined : JSON.parse(authorizationOption.slice('--model-authorization-limits='.length));
const authorization = await writeAdoptedModelAuthorization(source, 'operator', 'cli', [], authorizationLimits);
const config = await read(join(source, 'config.json'));
config.native.check_environment.evidence_bundle_cid = cid(environment);
config.native.local.model_http_installations = [configured.installation];
config.native.local.model_authorization_file = authorization.file;
config.native.local.installation_files.push(...configured.files, ...authorization.files);
config.native.local.installation_files.sort();
const account = await read(join(source, 'account.json'));
if (projectFiles) {
  for (const name of ['actql.config.json', 'connectors.json']) {
    await writeFile(join(source, name), canonicalText(await read(join(directory, '..', name))), {flag: 'wx'});
    config.native.local.installation_files.push(name);
  }
  config.native.local.installation_files.sort();
  const readInstallation = await read(join(source, 'read-installation.json'));
  const {data_policy_cids: _, ...resultRead} = readInstallation.native.result_read;
  readInstallation.native.result_read = {...resultRead, accepted_run_policy: true};
  await writeFile(join(source, 'read-installation.json'), canonicalText(readInstallation));
  account.entries.push({...residentSourceFixturePermission('read-project-files', 'files', 'read'),
    connection: {any_of: ['files']}});
}
if (filePolicy !== undefined || projectWithDeclaredFile) {
  // Use the existing Native File Model's declared View and raw-policy original.
  const text = {type: 'string', nullable: false};
  await writeDeclaredQuerySource({source, directory, local: config.native.local, account,
    connection: 'drive', sources: [{
      resource: 'files', alias: 'drive.files', identity: 'id',
      schema: {id: text, notes: text, active_users: {type: 'int64', nullable: false}, trend: text},
      facts: {relation_keys: {candidate_keys: [['id']]}},
      rows: [{id: 'ticket-1', notes: 'urgent', active_users: '17', trend: 'stable'}],
    }],
  });
  if (filePolicy !== undefined) {
    const readInstallation = await read(join(source, 'read-installation.json'));
    readInstallation.native.result_read.data_policy_cids = [cid(filePolicy.finalResultPolicy)];
    await writeFile(join(source, 'read-installation.json'), canonicalText(readInstallation));
  }
}
const permit = residentSourceFixturePermission;
if (options.includes('--model-metadata-peer')) {
  assert.equal(mode, 'remote');
  config.native.local.effect_review_readers = [
    ...(config.native.local.effect_review_readers ?? []), modelMetadataOnlyPrincipal,
  ];
  account.entries.push({...permit(modelMetadataReadPermission, 'run', 'read'),
    principal: {any_of: [modelMetadataOnlyPrincipal]}});
}
account.entries.push(permit('model-issuer', 'credential/' + authorization.issuer, 'issue'),
  permit('model-resolve', 'run', 'resolve'),
  {...permit('model-attest', 'key/' + authorization.hostKey, 'sign'), principal: {any_of: [authorization.attester]}});
for (const operation of ['infer', 'model_raw_capture']) {
  account.entries.push({...permit(`model-${operation}`, configured.task.contract_cid!, operation),
    connection: {any_of: [task.connector_id]},
    ...(operation === 'infer' && options.includes('--delegate-model') ? {outcome: 'delegate'} : {})});
}
account.entries.sort((left: {entry_id: string}, right: {entry_id: string}) =>
  left.entry_id.localeCompare(right.entry_id));
for (const [name, body] of Object.entries({
  'environment.json': {...environment, evidence_bundle_cid: config.native.check_environment.evidence_bundle_cid},
  'config.json': config,
  'account.json': account,
})) {
  await writeFile(join(source, name), canonicalText(body));
}
await adoptNativeLocalForTest({runtime, directory, configurationDirectory: source, cwd: directory,
  initializeSigning: true});
