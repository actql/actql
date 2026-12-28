import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFile, realpath, writeFile} from 'node:fs/promises';
import {join, resolve} from 'node:path';
import {canonicalText} from '../check-canonical-json.mjs';
import {configureModelTask} from '../native-cli-model-scenario.mjs';
import {residentSourceFixturePermission} from '../test-native-local-source-result.mjs';
import {writeAdoptedModelAuthorization} from './adopted-model-authorization.mjs';
import {configureAcquiredInferSource} from './installed-acquired-infer-fixture.mjs';
import {adoptNativeLocalForTest} from './native-local-adoption.mjs';
import {writeNativeDuckDbSources, type AdoptedDuckDbSources} from './native-duckdb-query-adoption.mjs';
import {modelConfiguration, scenarios, type FixtureEnvironment} from './source-multi-infer-evidence.mjs';

const [root, transport, database, certificate, baseEnvironment, sourceEnvironment, firstEndpoint, secondEndpoint,
  scenarioName = 'unicode', selection] =
  process.argv.slice(2);
assert(transport === 'local' || transport === 'https');
assert(selection === undefined ||
  ['--delegate-first-model', '--delegate-second-model', '--allow-cancellation'].includes(selection));
assert(scenarioName === 'unicode' || scenarioName === 'A' || scenarioName === 'B' || scenarioName === 'final');
const scenario = scenarios[scenarioName];
const directory = join(root, 'host');
const packageDirectory = resolve('node_modules/@actql/local-node');
const runtime = await realpath(join(packageDirectory, '_build/local-runtime'));
const read = async (file: string) => JSON.parse(await readFile(file, 'utf8'));
const artifact = await read(join(runtime, 'artifact.json'));
const cli = process.env.ACTQL_TEST_NATIVE_LOCAL_CLI;
assert(cli);
assert.equal(createHash('sha256').update(await readFile(cli)).digest('hex'), artifact.binarySha256);
const base = await read(baseEnvironment);
type AcquiredEnvironment = FixtureEnvironment & NonNullable<AdoptedDuckDbSources['checkedEnvironment']>;
const acquired = configureAcquiredInferSource<AcquiredEnvironment>(await read(sourceEnvironment), base.host_policy_profile);
const {configurationDirectory: source} = await writeNativeDuckDbSources({
  directory, sources: [{sourceRef: 'connector://crm/main/r#v', database, schema: 'main', table: 'records',
    acquisitionPlanning: {policy: 'priority', priority: ['nativeQuery', 'broadQuery']}}],
  checkedEnvironment: acquired.environment, capacity: base.host_policy_profile.capacity, resultNames: ['answer'],
  configuredHttps: transport === 'https', standardResultStore: true, cancellation: selection === '--allow-cancellation',
}, packageDirectory);
const {tasks} = modelConfiguration(base, scenario);
const dataPolicy = canonicalText(acquired.dataPolicy);
const configured = [];
for (const [index, endpoint, instructions] of [
  [0, firstEndpoint, scenario.firstInstructions],
  [1, secondEndpoint, scenario.secondInstructions],
] as const) {
  const prompt = {version: 'actql-model-prompt/0.1',
    payload: {format: 'actql.openai_chat_prompt/0.1', instructions}};
  const promptCid = 'sha256:' + createHash('sha256').update(canonicalText(prompt)).digest('hex');
  const task = {...tasks[index], prompt_template_cid: promptCid,
    data_handling: {...tasks[index].data_handling, allowed_regions: ['explicit-fixture-region']}};
  configured.push(await configureModelTask({project: source, endpoint, certPath: certificate, dataPolicy,
    runtimeSha256: artifact.localRuntime.sha256, selection: {prefix: 'evidence-model-' + index,
      taskId: task.task_id, model: task.authored_model_selector, provider: task.connector_id,
      token: 'packed-infer-fixture-token', apiMode: 'chat-completions'}, itemCount: 2, projectRegistry: false,
    executionLimits: {attempts: 2, requestBytes: 1000, tokens: 33, durationMs: 500},
    originalTask: {task, prompt: {...prompt, self_cid: promptCid}},
  }));
}
const authorization = await writeAdoptedModelAuthorization(source, 'operator', 'cli');
const config = await read(join(source, 'config.json'));
const {evidence_bundle_cid: _, ...environment} = await read(join(source, 'environment.json'));
// Environment order is the CID of the complete member, including its contract CID.
environment.model_task_contracts = configured.map(({task}) => ({
  task, memberCid: createHash('sha256').update(canonicalText(task)).digest('hex'),
})).sort((left, right) => left.memberCid.localeCompare(right.memberCid)).map(({task}) => task);
config.native.check_environment.evidence_bundle_cid =
  'sha256:' + createHash('sha256').update(canonicalText(environment)).digest('hex');
config.native.local.model_http_installations = configured.map(({installation}) => installation);
config.native.local.model_authorization_file = authorization.file;
config.native.local.installation_files.push(...configured.flatMap(({files}) => files), ...authorization.files);
config.native.local.installation_files.sort();
const account = await read(join(source, 'account.json'));
const permit = residentSourceFixturePermission;
account.entries.push(permit('model-issuer', 'credential/' + authorization.issuer, 'issue'),
  permit('model-resolve', 'run', 'resolve'),
  {...permit('model-attest', 'key/' + authorization.hostKey, 'sign'), principal: {any_of: [authorization.attester]}});
for (const [index, {task}] of configured.entries()) for (const operation of ['infer', 'model_raw_capture']) {
  account.entries.push({...permit(`model-${index}-${operation}`, task.contract_cid!, operation),
    connection: {any_of: [task.connector_id]},
    ...(operation === 'infer' && selection === (index === 0 ? '--delegate-first-model' : '--delegate-second-model')
      ? {outcome: 'delegate'} : {})});
}
account.entries.sort((left: {entry_id: string}, right: {entry_id: string}) => left.entry_id.localeCompare(right.entry_id));
for (const [name, value] of Object.entries({'config.json': config, 'account.json': account,
  'environment.json': {...environment, evidence_bundle_cid: config.native.check_environment.evidence_bundle_cid},
})) await writeFile(join(source, name), canonicalText(value));
await adoptNativeLocalForTest({runtime, directory, configurationDirectory: source, cwd: directory,
  initializeSigning: true});
