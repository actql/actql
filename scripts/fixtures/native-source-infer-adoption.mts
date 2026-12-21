import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFile, realpath, writeFile} from 'node:fs/promises';
import {join, resolve} from 'node:path';
import {canonicalText} from '../check-canonical-json.mjs';
import {configureModelTask} from '../native-cli-model-scenario.mjs';
import {residentSourceFixturePermission, writeFiniteValuesOperatorFixture} from '../test-native-local-source-result.mjs';
import {writeAdoptedModelAuthorization} from './adopted-model-authorization.mjs';
import {configuration} from './installed-infer-fixture.mjs';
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
const {installation} = configuration(base);
const [original] = JSON.parse(installation.environmentWire).model_task_contracts;
const inputLimit = options.includes('--host-infer-items');
const declaredFile = options.includes('--declared-file');
const heldProvider = options.includes('--hold-provider');
const itemOption = options.find(option => option.startsWith('--model-items='));
const itemCount = itemOption === undefined ? undefined : Number(itemOption.slice('--model-items='.length));
if (itemCount !== undefined) assert(Number.isSafeInteger(itemCount) && itemCount > 0);
const filePolicy = declaredFile ? nativeFileModelEffectPolicy() : undefined;
const capacity = inputLimit
  ? {...base.host_policy_profile.capacity, max_infer_items: 1}
  : base.host_policy_profile.capacity;
const source = await writeFiniteValuesOperatorFixture({
  artifactDirectory: runtime, artifact, directory, configuredHttps: mode === 'remote', capacity,
  // Use the Model fixture's object allowance for the saved evidence and Result.
  storeObjects: 32, cancellation: options.includes('--allow-run-cancellation'),
  ...(options.includes('--result-answer') ? {resultName: 'answer'} : {}),
});
const prompt = {
  version: 'actql-model-prompt/0.1',
  payload: {format: 'actql.openai_chat_prompt/0.1', instructions: 'Classify urgency.'},
};
const cid = (body: unknown) => 'sha256:' + createHash('sha256').update(canonicalText(body)).digest('hex');
const task = {...original, prompt_template_cid: cid(prompt), data_handling: {
  ...original.data_handling, allowed_regions: ['explicit-fixture-region'],
}};
const configured = await configureModelTask({
  project: source, endpoint, certPath: resolve(certificate),
  dataPolicy: filePolicy === undefined
    ? await readFile(join(runtime, 'data', 'result-policy.json'), 'utf8')
    : canonicalText(filePolicy.modelRawDataPolicy),
  runtimeSha256: artifact.localRuntime.sha256,
  selection: {prefix: 'model', taskId: task.task_id, model: task.authored_model_selector,
    token: 'packed-infer-fixture-token', provider: task.connector_id, apiMode: 'chat-completions'},
  executionLimits: inputLimit
    ? {attempts: 2, requestBytes: 2000, tokens: 66, durationMs: 1000}
    : {attempts: itemCount ?? 1, requestBytes: 1000, tokens: 33, durationMs: heldProvider ? 6000 : 500},
  itemCount: itemCount ?? task.max_items, projectRegistry: false, originalTask: {task, prompt: {...prompt, self_cid: cid(prompt)}},
});
const {evidence_bundle_cid: _, ...environment} = await read(join(source, 'environment.json'));
assert.deepEqual(environment.host_policy_profile.capacity, capacity);
environment.model_task_contracts = [configured.task];
const authorization = await writeAdoptedModelAuthorization(source, 'operator', 'cli');
const config = await read(join(source, 'config.json'));
config.native.check_environment.evidence_bundle_cid = cid(environment);
config.native.local.model_http_installations = [configured.installation];
config.native.local.model_authorization_file = authorization.file;
config.native.local.installation_files.push(...configured.files, ...authorization.files);
config.native.local.installation_files.sort();
const account = await read(join(source, 'account.json'));
if (filePolicy !== undefined) {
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
  const readInstallation = await read(join(source, 'read-installation.json'));
  readInstallation.native.result_read.data_policy_cids = [cid(filePolicy.finalResultPolicy)];
  await writeFile(join(source, 'read-installation.json'), canonicalText(readInstallation));
}
const permit = residentSourceFixturePermission;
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
