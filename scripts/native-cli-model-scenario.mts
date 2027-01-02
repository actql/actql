// Controlled HTTPS Providers for the installed CLI and SDK acceptance cases.
import assert from 'node:assert/strict';
import localSqliteFormat from './local-sqlite-format.json' with {type: 'json'};
import {execFileSync} from 'node:child_process';
import {createHash, randomUUID} from 'node:crypto';
import {once} from 'node:events';
import {constants} from 'node:fs';
import {lstat, mkdir, open, readFile, realpath, rename, rmdir, unlink, writeFile} from 'node:fs/promises';
import {createServer, type Server} from 'node:https';
import type {IncomingMessage, ServerResponse} from 'node:http';
import type {Duplex} from 'node:stream';
import {join} from 'node:path';
import {canonicalText} from './check-canonical-json.mjs';
import {checkDecisionRequest, decisionPeerAnswers, expectedDecisionValue} from './fixtures/direct-model-physical.fixture.mjs';
import {nativeFileModelEffect, requireNativeFileModelEffectTrace} from './fixtures/native-file-model-effect.mjs';
import {nativeFileModelEffectPolicy} from './fixtures/native-file-model-effect-policy.mjs';
import {nativeJoinedModelRun, requireModelAttempts, requireNativeJoinedDelivery} from './fixtures/native-joined-model-run.mjs';
import {dropNativeDependentModelReply, nativeDependentModelDocument, nativeDependentModelInput, nativeDependentModelOutputPolicy,
  nativeDependentModelRun, nativeModelBindingIdentity} from './fixtures/native-dependent-model-run.mjs';
import {inspectNativeModelCustody, withMissingNativeModelFixtureCell} from './fixtures/native-model-custody-observation.mjs';
import {assertRunSourcesRetired, observeRunSourceRetirement} from './fixtures/observe-effect-input-retirement.mjs';
import {requireNativeModelAccounting, requireNativeRawReceipts, splitNativeModelConfirmations}
  from './fixtures/native-model-confirmation-observation.mjs';
import {providerBindingOriginals} from './fixtures/model-provider-binding-fixture.mjs';
import {captureNativeMockCommand, nativeProjectAcceptanceObservations}
  from './native-cli-mock-scenario.mjs';

type FileModelEffect = ReturnType<typeof nativeFileModelEffect>;
type FileEffectPolicy = ReturnType<typeof nativeFileModelEffectPolicy>;
type ModelAssets = Readonly<Record<string, string>> & {'result-policy': string};
type PrepareProject = (path: string) => Promise<{configuration: readonly string[]}>;
type DependentMode = 'completed' | 'rate-limited' | 'lost-reply';
type ModelApiMode = 'chat-completions' | 'typesafe-decision' | 'responses' | 'anthropic-messages' | 'gemini-generate-content';
type StandardProviderApiMode = Exclude<ModelApiMode, 'chat-completions'>;
export const nativeStandardModelApiModes = ['responses', 'anthropic-messages', 'gemini-generate-content'] as const;
type ModelSelection = {
  prefix: string; taskId: string; model: string; token: string; provider: string; receivesModelOutput?: boolean;
  apiMode: ModelApiMode;
};
type ModelTask = {
  task_id: string; connector_id: string; input_contract: unknown; input_schema_cid: string; output_schema_cid: string;
  generation_config?: Record<string, unknown>; contract_cid?: string;
};
type TaskFixture = {
  task: ModelTask; output_schema: Parameters<typeof nativeDependentModelInput>[0]; document: string; prompt: unknown;
  profile: {model_defaults: {default_model: string; models: [{model: string}, ...{model: string}[]]}};
};
type ResponseProfile = {adapter: {sdk: unknown}; completion: {basis: string}; operation: {endpoint: string};
  task: {kind: string}; limits: object; probability?: {source: string} | null};
type ConfigureModelTask = {
  project: string; endpoint: string; certPath: string; dataPolicy: string; runtimeSha256: string;
  selection: ModelSelection; itemCount: number; projectRegistry: boolean;
  originalTask?: Pick<TaskFixture, 'task' | 'prompt'>;
  executionLimits?: {attempts: number; requestBytes: number; tokens: number; durationMs: number};
};
type BundledEnvironment = {
  model_task_contracts: ModelTask[]; host_policy_profile: {capacity: object}; evidence_bundle_cid?: string;
};
type OriginalRead = {native: {result_read: {data_policy_cids: string[]; result_names: string[]}}};
type OperatorConfiguration = {
  native: {check_environment: {evidence_bundle_cid: string};
    local: {principal: string; connection: string; installation_files: string[];
      model_http_installations?: Awaited<ReturnType<typeof configureModelTask>>['installation'][];
      source_file?: string; initial_host_signing?: {principal: string; connection: string; resource: string}}};
};
type AccountEntry = Record<string, unknown> & {entry_id: string};
type OriginalAccount = {account_id: string; entries: AccountEntry[]};
type ConfigureModelProject = {
  project: string; endpoints: ReadonlyMap<string, string>; certPath: string; assets: ModelAssets; runtimeSha256: string;
  selections: readonly ModelSelection[]; joined?: ReturnType<typeof nativeJoinedModelRun> | null;
  dependent?: DependentMode | null; fileEffect?: {fixture: FileModelEffect; policy: FileEffectPolicy};
  omitUsageRead?: boolean; itemCount?: number; mismatchedProviderKind?: boolean; adoptedTasks?: boolean;
};
type PrepareFileModelEffect = Pick<ConfigureModelTask, 'project' | 'endpoint' | 'certPath' | 'runtimeSha256'> & {
  prepareProject: PrepareProject; assets: ModelAssets;
  selection: Omit<ModelSelection, 'provider' | 'apiMode'> & {provider?: string};
  receiver?: {selection: ModelSelection; endpoint: string};
  fixture?: FileModelEffect;
};
type ModelOriginals = Awaited<ReturnType<typeof configureModelProject>>;
type Diagnostic = {code: string; message: string};
const recordNativeFailure = Symbol('record Native command failure');
type ExpectedFailure = string | RegExp | Diagnostic | typeof recordNativeFailure;
type Usage = {input_tokens: number | null; output_tokens: number | null};
type ModelTerminal = {status: number; items: number; body: string; usage: Usage; diagnostic: Diagnostic};
type ModelInvocation<Image extends {role: string}> = {
  root: string; binary: string; modelImage?: Image; prepareProject: PrepareProject;
  environment: NodeJS.ProcessEnv; runtimeSha256: string; assets: ModelAssets; records: {push(record: CommandRecord): unknown};
  joinedFile?: boolean; terminal?: ModelTerminal | null; referenceControl?: boolean;
  missingCredentialValue?: boolean;
  dependent?: DependentMode | null; fileModelEffect?: boolean; includeReview?: boolean; standardProviderPair?: boolean;
  standardApiMode?: StandardProviderApiMode; mismatchedProviderKind?: boolean; queryEndpoint?: boolean;
  installedClientJoin?: {
    adopt(project: string): Promise<void>;
    verify(project: string, certPath: string, fixture: ReturnType<typeof nativeJoinedModelRun>,
      providerCalls: () => number): Promise<unknown>;
  };
  installedClientEffect?: {
    sourceResultImport?: boolean;
    withoutInfer?: boolean;
    refusedBeforeProvider?: boolean;
    adopt(project: string): Promise<void>;
    verify(project: string, certPath: string, fixture: FileModelEffect,
      providerCalls: () => number): Promise<unknown>;
  };
};
type Custody = Awaited<ReturnType<typeof inspectNativeModelCustody>>;
type ChatRequest = {model: string; messages?: readonly {role: unknown; content: unknown}[]};
type ResponsesRequest = {model: string; store: boolean;
  input: [{role: string; content: string}, {role: string; content: [{type: string; text: string}]}];
  text: {format: {type: string; strict: boolean; name: string; schema: {type: string}}}};
type AnthropicRequest = {model: string; messages: [{role: string; content: [{type: string; text: string}]}]};
type GeminiRequest = {contents: [{role: string; parts: [{text: string}]}]};
type ObservedRequest = {method: string | undefined; path: string | undefined; authorized: boolean; model: string; notesMatch: boolean};
type Counter = {tag: number; count: number; name: string};
type PhaseTiming = {name: string; begins: number; ends: number; active: number; unmatched_end: number};
type NativeEvents = ReturnType<typeof nativeProjectAcceptanceObservations>[number]['events'];
type Phase = {
  phase: string; pid: number; firstClose: true; events: NativeEvents; physicalRequests: number;
  connections: {tcp: number; tls: number}; runWork?: {phases: string[]; counters: Counter[]}; sqliteOpenCalls?: number;
};
type CommandRecord = {
  phase: string; args: readonly string[]; physicalRequests: number;
  stdout?: string; stderr?: string; pid?: number; code?: number | null; signal?: string | null;
};
type CommandFailure = {
  pid?: number; code?: string | number; exitCode?: number | null; signal?: string | null;
  stdout?: string; stderr?: string; killed?: boolean;
};
type CommandOptions = {cwd?: string; config?: readonly string[]; expectedFailure?: ExpectedFailure; expectedCode?: 0 | 1;
  connectionReports?: number};
type ModelCommand = Phase & {stdout: string} & Omit<ReturnType<typeof splitNativeModelConfirmations>, 'timing'>;
type ReplyReceipt = {content: string; bytes: number; status: number; eof: true};
type Delivery = Parameters<typeof requireNativeJoinedDelivery>[0];
type ResultManifest = Delivery['runReceipt']['result_manifest'] & {result_manifest_cid: string; results: Record<string,
  Delivery['runReceipt']['result_manifest']['results'][string] & {result_artifact_cid: string}>};
type RunReceipt = Delivery['runReceipt'] & {receipt_identity_cid: string; result_manifest: ResultManifest};
type FileEffectTrace = Parameters<typeof requireNativeFileModelEffectTrace>[0];
type PublicationContract = {identity: string; wire: string};
type Lookup = {
  kind: string; history: string; phase: string; requestId: string; ref: Readonly<Record<string, unknown>>;
  submissionRef: unknown; runDefinitionCid: string; controlRevision: string;
};
type SavedReference = {
  kind: string; ref: unknown; submissionRef: unknown; state: Delivery['report']['run']; controlRevision: string;
};
type ProtectedCheck = {phase: string; pid: number; firstClose: true; verdict: string; coverage: unknown; runnable: unknown};
type NamedSaved = {pid: number; rows: unknown[]; artifactCid: string};
type RunObservation = {
  runId: string; rows: unknown[]; coldPid: number; additionalSaved?: Record<string, NamedSaved>;
  attempts?: string[]; custody?: Custody | null; accounting?: ReturnType<typeof requireNativeModelAccounting> | null;
  raw?: ReturnType<typeof requireNativeRawReceipts> | null; delivery?: ReturnType<typeof requireNativeJoinedDelivery> | null;
  call?: string;
};
type CheckReport = {outcome: string; report: {
  verdict: string; runnable: {verdict: string}; coverage: unknown; reasons: unknown;
}};

const requestBytes = 32_768;
const selectedModels = [
  {prefix: 'model', taskId: 'model-task:churn-risk.v1', model: 'controlled-chat'},
  {prefix: 'confirm', taskId: 'model-task:churn-risk-confirm.v1', model: 'controlled-confirm'},
];
const sharedProvider = 'models/http';
const modelProtocols = {
  'chat-completions': {codec: 'actql/openai-chat-envelope', builder: 'actql/native-portable-chat',
    credentialHeader: 'authorization', credentialPrefix: 'Bearer ', type: 'openai'},
  'typesafe-decision': {codec: 'actql/typesafe-decision-envelope', builder: 'actql/native-portable-http',
    credentialHeader: 'authorization', credentialPrefix: 'Bearer ', type: 'typesafe'},
  responses: {codec: 'actql/openai-responses-envelope', builder: 'actql/native-portable-http',
    credentialHeader: 'authorization', credentialPrefix: 'Bearer ', type: 'openai'},
  'anthropic-messages': {codec: 'actql/anthropic-messages-envelope', builder: 'actql/native-portable-http',
    credentialHeader: 'x-api-key', credentialPrefix: '', type: 'anthropic'},
  'gemini-generate-content': {codec: 'actql/gemini-generate-content-envelope', builder: 'actql/native-portable-http',
    credentialHeader: 'x-goog-api-key', credentialPrefix: '', type: 'google'},
} as const;
function modelRequestPath(selection: ModelSelection) {
  switch (selection.apiMode) {
    case 'chat-completions': return '/v1/chat/completions';
    case 'typesafe-decision': return '/systemone';
    case 'responses': return '/v1/responses';
    case 'anthropic-messages': return '/v1/messages';
    case 'gemini-generate-content': return `/v1beta/models/${selection.model}:generateContent`;
  }
}

function structuredModelRequestInput(body: unknown, selection: ModelSelection) {
  if (selection.apiMode === 'responses') {
    const {input, store, text: {format}} = body as ResponsesRequest;
    assert.equal(store, false);
    assert.deepEqual(input.map(item => item.role), ['system', 'user']);
    assert.equal(typeof input[0].content, 'string');
    assert.equal(input[1].content.length, 1);
    assert.equal(input[1].content[0].type, 'input_text');
    assert.equal(format.name, 'actql_output');
    assert.equal(format.type, 'json_schema');
    assert.equal(format.strict, true);
    assert.equal(format.schema.type, 'object');
    return JSON.parse(input[1].content[0].text);
  }
  if (selection.apiMode === 'anthropic-messages') {
    const [message, ...rest] = (body as AnthropicRequest).messages;
    assert.equal(rest.length, 0);
    assert.equal(message.role, 'user');
    const [part, ...extra] = message.content;
    assert.equal(extra.length, 0);
    assert.equal(part.type, 'text');
    return JSON.parse(part.text);
  }
  if (selection.apiMode === 'gemini-generate-content') {
    const [content, ...rest] = (body as GeminiRequest).contents;
    assert.equal(rest.length, 0);
    assert.equal(content.role, 'user');
    const [part, ...extra] = content.parts;
    assert.equal(extra.length, 0);
    return JSON.parse(part.text);
  }
  const {messages} = body as ChatRequest;
  assert(Array.isArray(messages), 'File-backed request did not contain the admitted Chat messages');
  assert.deepEqual(messages.map(message => message?.role), ['system', 'user']);
  const [{content: system}, {content: user}] = messages;
  assert.equal(typeof system, 'string');
  assert.equal(typeof user, 'string');
  return JSON.parse(user);
}

function modelReply(selection: ModelSelection, n: number, reply: unknown, usage: Usage) {
  const text = JSON.stringify(reply);
  const id = `controlled-${n}`;
  const tokenUsage = {
    ...(usage.input_tokens === null ? {} : {input_tokens: usage.input_tokens}),
    ...(usage.output_tokens === null ? {} : {output_tokens: usage.output_tokens}),
  };
  if (selection.apiMode === 'typesafe-decision') {
    return {id, model: selection.model, answers: decisionPeerAnswers, usage: tokenUsage};
  }
  if (selection.apiMode === 'responses') {
    return {id, model: selection.model, status: 'completed', incomplete_details: null,
      output: [{type: 'message', role: 'assistant', content: [{type: 'output_text', text}]}], usage: tokenUsage};
  }
  if (selection.apiMode === 'anthropic-messages') {
    return {id, model: selection.model, type: 'message', role: 'assistant', stop_reason: 'end_turn',
      content: [{type: 'text', text}], usage: tokenUsage};
  }
  if (selection.apiMode === 'gemini-generate-content') {
    return {responseId: id, modelVersion: selection.model, candidates: [{finishReason: 'STOP',
      content: {role: 'model', parts: [{text}]}}], usageMetadata: {
        ...(usage.input_tokens === null ? {} : {promptTokenCount: usage.input_tokens}),
        ...(usage.output_tokens === null ? {} : {candidatesTokenCount: usage.output_tokens}),
      }};
  }
  return {id, model: selection.model, object: 'chat.completion',
    choices: [{index: 0, message: {role: 'assistant', content: text}, finish_reason: 'stop'}],
    usage: {prompt_tokens: usage.input_tokens,
      ...(usage.output_tokens === null ? {} : {completion_tokens: usage.output_tokens})}};
}
const answer = (n: number) => ({level: n === 1 ? 'low' : 'high', reason: `controlled reply ${n}`});
const joinedUsage: [Usage, Usage] = [{input_tokens: 0, output_tokens: 8}, {input_tokens: 15, output_tokens: null}];
const cid = (body: unknown) => 'sha256:' + createHash('sha256').update(canonicalText(body)).digest('hex');
const seal = <Body extends object,>(body: Body) => ({...body, self_cid: cid(body)});
const json = async <Value,>(path: string | URL): Promise<Value> => JSON.parse(await readFile(path, 'utf8')) as Value;
const write = (path: string, body: unknown, flag = 'wx') => writeFile(path, canonicalText(body), {mode: 0o600, flag});

// Use the admitted Decision contracts directly. The public generation
// shorthand has no Decision prompt, probability profile or distribution.
async function controlledDecisionTask(base: ModelTask) {
  const {task} = await json<{task: {
    schema: string; task_kind: string; decision_config: object; output_contract: {fields: Record<string, object>};
  }}>(new URL('../portability/corpus/decision-contracts.json', import.meta.url));
  const fields = task.output_contract.fields;
  const output = {...task.output_contract, fields: {
    routing: fields['__proto__'], priority: fields.constructor, enabled: fields.enabled,
  }};
  const input = {type: 'object', nullable: false, additional_properties: false,
    fields: {text: {type: 'string', nullable: false}}};
  const prompt = seal({version: 'actql-model-prompt/0.1', payload: {
    format: 'actql.decision_prompt/0.1', state_input: 'text', questions: [
      {id: 'routing', type: 'choice', instructions: 'Select a route.',
        options: [{id: 'send', description: 'Send'}, {id: 'hold', description: 'Hold'}]},
      {id: 'priority', type: 'score', instructions: 'Score priority.', levels: ['low', 'high']},
      {id: 'enabled', type: 'boolean', instructions: 'Is this enabled?'},
    ],
  }});
  const original = {...base};
  delete original.generation_config;
  return {task: {...original, schema: task.schema, task_kind: task.task_kind, decision_config: task.decision_config,
    input_contract: input, input_schema_cid: cid(input), output_contract: output,
    output_schema_cid: cid(output), prompt_template_cid: prompt.self_cid}, prompt};
}

export async function configureModelTask({
  project, endpoint, certPath, dataPolicy, runtimeSha256, selection, itemCount, projectRegistry, originalTask,
  executionLimits,
}: ConfigureModelTask) {
  const {prefix, taskId, model, token, provider} = selection;
  const file = (suffix: string) => `${prefix}-${suffix}.json`;
  const keyFile = `${prefix}.key`;
  const fixture = await json<TaskFixture>(new URL('./fixtures/public-model-task-signed64.json', import.meta.url));
  const decision = selection.apiMode === 'typesafe-decision';
  const original: Pick<TaskFixture, 'task' | 'prompt'> = decision ? await controlledDecisionTask(fixture.task) : originalTask ?? fixture;
  const task = {...original.task, task_id: taskId, version: taskId, connector_id: provider,
    authored_model_selector: model, max_items: itemCount};
  if (!decision) {
    task.generation_config = (executionLimits && originalTask?.task.generation_config) ??
      {...fixture.task.generation_config, max_output_tokens: 100};
  }
  const dependentInput = selection.receivesModelOutput ? nativeDependentModelInput(fixture.output_schema) : undefined;
  if (dependentInput) {
    task.input_contract = dependentInput;
    task.input_schema_cid = cid(task.input_contract);
  }
  delete task.contract_cid;
  const boundTask = Object.assign(task, {contract_cid: cid(task)});

  const vendor = providerBindingOriginals(provider, {selector: model, endpoint});
  const responseFixture = await json<{cases: {accepted: boolean; body: ResponseProfile}[]}>(
    new URL('../portability/corpus/model-response-profiles.json', import.meta.url));
  const responseProfile = responseFixture.cases.find(({accepted, body}) => accepted && (decision
    ? body.task.kind === 'decision' && body.completion.basis === 'native_decision' && body.probability?.source === 'native'
    : body.task.kind === 'structured_generate' && body.completion.basis === 'generation_finish' && body.adapter.sdk === null))?.body;
  assert(responseProfile, 'Missing admitted response profile for the selected model operation');
  const artifactIdentity = 'sha256:' + runtimeSha256;
  const protocol = modelProtocols[selection.apiMode];
  Object.assign(responseProfile.adapter, {builder_id: protocol.builder, sdk: null,
    codec_id: protocol.codec, build_artifact_cid: artifactIdentity});
  Object.assign(responseProfile.completion, {validator_id: protocol.codec,
    validator_artifact_cid: artifactIdentity});
  responseProfile.operation.endpoint = endpoint;
  Object.assign(responseProfile.task, {contract_cid: boundTask.contract_cid,
    input_schema_cid: task.input_schema_cid, output_schema_cid: task.output_schema_cid});
  const requestLimit = executionLimits?.requestBytes ?? requestBytes;
  const attempts = executionLimits?.attempts ?? itemCount;
  const tokens = executionLimits?.tokens ?? 1024;
  const durationMs = executionLimits?.durationMs ?? 6000;
  Object.assign(responseProfile.limits, {request_bytes: requestLimit, response_bytes: 65536,
    header_bytes: 4096, adapter_holding_bytes: 131072, adapter_workspace_bytes: 65536,
    active_slots: 1, unsettled_slots: 1, chunk_bytes: 4096});
  const profile = seal(responseProfile);
  const defaults = fixture.profile.model_defaults;
  defaults.default_model = model;
  defaults.models[0].model = model;
  const retry = seal({version: 'actql-model-retry-policy/0.1', retryable_failures: []});
  const backoff = seal({version: 'actql-model-backoff/0.1', delays_ms: []});
  const execution = seal({version: 'actql-model-execution-contract/0.1',
    model_task_contract_cid: boundTask.contract_cid, retry_classification_contract_cid: retry.self_cid,
    backoff_contract_cid: backoff.self_cid, max_attempts_per_slot: 1, max_total_attempts: attempts,
    max_total_cost_units: 0, max_total_duration_ms: durationMs * attempts,
    max_total_wire_bytes: (executionLimits ? requestLimit + 65536 : 131072) * attempts,
    max_total_token_reservation: tokens * attempts, media_input_contracts: {}, default_publication: 'outcomes'});
  const files = {
    [file('credential')]: {version: 'actql-config/0.1', native: {preparation_credential: {
      credential_file: keyFile, provider_file: file('provider')}}},
    [file('profile')]: profile,
    [file('provider')]: {...JSON.parse(vendor.configuration.wire) as Record<string, unknown>,
      installation_revision_cid: vendor.installationRevision.cid,
      configuration_contract_cid: vendor.configurationContract.cid,
      response_profile_cid: profile.self_cid, model_id: model, credential_ref: `file:${keyFile}`,
      adapter_kind: 'portable-http', api_mode: selection.apiMode, ...(decision ? {} : {model_defaults: defaults})},
    [file('execution')]: {contract_cid: execution.self_cid, contract: canonicalText(execution),
      prompt: canonicalText(original.prompt), retry_policy: canonicalText(retry), backoff: canonicalText(backoff)},
    [file('policy')]: {ca_path: certPath, connect_timeout_ms: Math.min(1500, durationMs),
      operation_timeout_ms: Math.min(4000, durationMs),
      credential_expires_at_ms: Date.now() + 172800000, max_projection_frames: 1000,
      attempt_tokens: tokens, attempt_cost_units: 0, input_classification: 'internal',
      provider_region: 'explicit-fixture-region', provider_retention: false, provider_training_use: false,
      retention_contract_file: file('retention'), metadata_retention_file: file('metadata'),
      clock_contract_file: file('clock'), data_policy_file: file('data'),
      available_until: '2099-01-01T00:00:00.000Z', delete_by: '2099-01-02T00:00:00.000Z',
      extension_ceiling_at: '2099-01-02T00:00:00.000Z', metadata_delete_by: '2099-01-03T00:00:00.000Z'},
  };
  for (const [name, body] of Object.entries(files)) await write(join(project, name), body);
  const retention = await json<readonly {wire: string}[]>(join(project, 'retention.json'));
  const originalWires = {
    [file('revision')]: vendor.installationRevision.wire,
    [file('contract')]: vendor.configurationContract.wire,
    [file('retention')]: retention[0].wire,
    [file('metadata')]: retention[1].wire,
    [file('clock')]: retention[2].wire,
    [file('data')]: dataPolicy,
  };
  for (const [name, body] of Object.entries(originalWires))
    await writeFile(join(project, name), body, {mode: 0o600, flag: 'wx'});
  await writeFile(join(project, keyFile), token, {mode: 0o600, flag: 'wx'});

  let taskFile;
  if (projectRegistry) {
    taskFile = `${taskId.slice('model-task:'.length)}.yaml`;
    let document = fixture.document.replace(`task: ${fixture.task.task_id}`, `task: ${taskId}`)
      .replace('provider: openai, name: "<model id>"', `provider: "${provider}", name: "${model}"`)
      .replace('max_items: 5000', `max_items: ${itemCount}`).replace('max_output_tokens: 200', 'max_output_tokens: 100');
    assert(document.includes(`task: ${taskId}\nmodel: { provider: "${provider}", name: "${model}" }`));
    if (dependentInput) document = nativeDependentModelDocument(document, dependentInput);
    await writeFile(join(project, taskFile), document, {mode: 0o600, flag: 'wx'});
  }
  return {task: boundTask, taskFile, binding: nativeModelBindingIdentity(provider, vendor, files[file('provider')]), files: [...Object.keys(files), ...Object.keys(originalWires)], installation: {
    task_id: taskId, provider_id: provider, credential_installation: file('credential'),
    installation_revision: file('revision'), configuration_contract: file('contract'),
    response_profile: file('profile'), response_profile_cid: profile.self_cid,
    execution_file: file('execution'), run_policy_file: file('policy'),
  }};
}

async function configureModelProject({project, endpoints, certPath, assets, runtimeSha256, selections,
  joined, dependent, fileEffect, omitUsageRead = false, itemCount = 1,
  mismatchedProviderKind = false, adoptedTasks = false}: ConfigureModelProject) {
  const decision = selections.some(selection => selection.apiMode === 'typesafe-decision');
  const environmentPath = join(project, 'environment.json');
  const environment = await json<BundledEnvironment>(environmentPath);
  assert.deepEqual(environment.model_task_contracts, []);
  Object.assign(environment.host_policy_profile.capacity, {
    max_model_request_bytes_per_item: requestBytes, max_model_input_tokens_per_item: 256,
    max_model_total_duration_ms: 6000 * itemCount,
  });
  const policies = joined ?? fileEffect?.policy;
  const dataPolicy = policies ? canonicalText(policies.modelRawDataPolicy) : assets['result-policy'];
  if (policies) {
    const expectedFinalPolicyCid = cid(policies.finalResultPolicy);
    for (const file of ['read.json', 'file-read.json']) {
      const path = join(project, file);
      const original = await json<OriginalRead>(path);
      const read = original.native.result_read;
      assert.deepEqual(read.data_policy_cids, [cid(JSON.parse(assets['result-policy']))]);
      read.data_policy_cids = [expectedFinalPolicyCid];
      await write(path, original, 'w');
    }
  }
  const configured = [];
  for (const selection of selections) {
    const endpoint = endpoints.get(selection.provider);
    assert(endpoint);
    configured.push(await configureModelTask({project, endpoint, certPath, dataPolicy, runtimeSha256,
      selection, itemCount, projectRegistry: fileEffect === undefined && !decision}));
  }
  const originals = configured.map(({task, installation, binding}) => ({
    task: task.contract_cid, profile: installation.response_profile_cid, binding, outputSchema: task.output_schema_cid,
    provider: task.connector_id,
  }));
  if (dependent) {
    const path = join(project, configured[1].installation.run_policy_file);
    await write(path, {...await json<Record<string, unknown>>(path),
      upstream_model_outputs: nativeDependentModelOutputPolicy(originals[0], originals[1], {
        producer: {stage: 1, step: 1}, receiver: {stage: 2, step: 1},
      })}, 'w');
  }
  if (fileEffect || adoptedTasks || decision) {
    environment.model_task_contracts = configured.map(({task}) => task)
      .sort((left, right) => cid(left).localeCompare(cid(right)));
  }
  delete environment.evidence_bundle_cid;
  environment.evidence_bundle_cid = cid(environment);
  await write(environmentPath, environment, 'w');
  const configPath = join(project, 'operator.json');
  const config = await json<OperatorConfiguration>(configPath);
  config.native.check_environment.evidence_bundle_cid = environment.evidence_bundle_cid;
  const local = config.native.local;
  local.installation_files.push(...configured.flatMap(({files}) => files));
  local.model_http_installations = configured.map(({installation}) => installation);

  const accountPath = join(project, 'account.json');
  const account = await json<OriginalAccount>(accountPath);
  const allow = (entry_id: string, connection: string, resource: string, operations: readonly string[]) => ({
    entry_id, outcome: 'allow', principal: {any_of: [account.account_id]},
    connection: {any_of: [connection]}, resource: {any_of: [resource]},
    operation: {any_of: operations}, exclusions: [],
  });
  const modelGrants = configured.map(({task}, index) => allow(index === 0 ? 'bounded-native-model' :
    'bounded-native-model-confirm', task.connector_id, task.contract_cid, ['infer', 'model_raw_capture']));
  if (joined) {
    const dataFile = join(project, 'source-data.json');
    await write(dataFile, joined.payload);
    await write(join(project, 'source-installation.json'), {version: 'actql-config/0.1', native: {source: {
      kind: 'declared_file', connections: canonicalText(joined.connections), catalog: canonicalText(joined.catalog),
      data_file: dataFile,
    }}});
    local.source_file = 'source-installation.json';
    local.installation_files.push(local.source_file);
    const readable = omitUsageRead ? joined.resources.filter(resource => resource !== 'usage') : joined.resources;
    if (omitUsageRead) assert.deepEqual(readable, ['accounts']);
    account.entries.unshift(...readable.map(resource => allow(`bounded-file-${resource}`, joined.connection,
      resource, ['read'])));
  }
  if (fileEffect) {
    const {fixture} = fileEffect;
    const {principal, connection} = local;
    const resource = 'key/initial-host-attestation';
    assert.equal(principal, account.account_id);
    local.initial_host_signing = {principal, connection, resource};
    local.installation_files.push('host.json');
    await write(join(project, 'host.json'), {version: 'actql-host/0.1'});
    account.entries = [
      allow('bounded-effect-file', 'drive', 'files', ['read']),
      allow('bounded-effect-result', connection, 'result/' + fixture.resultName, ['read']),
      allow('bounded-effect-run', connection, 'run', ['cancel', 'publish', 'read', 'resolve', 'submit']),
      allow('bounded-effect-signer', connection, resource, ['sign']),
      {...allow('bounded-effect-target', 'salesforce', 'Opportunity', ['effect']), outcome: 'delegate'},
      allow('bounded-effect-target-read', 'salesforce', 'Opportunity', ['read']),
      ...modelGrants,
    ];
    for (const name of ['read.json', 'file-read.json']) {
      const path = join(project, name);
      const original = await json<OriginalRead>(path);
      original.native.result_read.result_names = [fixture.resultName];
      await write(path, original, 'w');
    }
  } else account.entries.unshift(...modelGrants);
  account.entries.sort((left, right) =>
    left.entry_id < right.entry_id ? -1 : left.entry_id > right.entry_id ? 1 : 0);
  await write(configPath, config, 'w');
  await write(accountPath, account, 'w');

  if (fileEffect) {
    await mkdir(join(project, 'mock'), {mode: 0o700});
    for (const [name, body] of Object.entries(fileEffect.fixture.files)) {
      await writeFile(join(project, name), body, {mode: 0o600, flag: 'wx'});
    }
  } else if (decision) {
    await write(join(project, 'actql.config.json'), {version: 'actql-config/0.1',
      state_dir: './' + localSqliteFormat.storeLocation.stateDirectory});
  } else {
    await write(join(project, 'actql.config.json'), {version: 'actql-config/0.1',
      state_dir: './' + localSqliteFormat.storeLocation.stateDirectory, model_tasks: './model-tasks.json'});
    await write(join(project, 'model-tasks.json'), {version: 'actql-model-tasks/0.1',
      providers: Object.fromEntries(selections.map(({provider, apiMode}) => [provider,
        {type: mismatchedProviderKind ? 'openai' : modelProtocols[apiMode].type}])),
      tasks: Object.fromEntries(configured.map(({task, taskFile}) => [task.task_id, './' + taskFile])),
      default_provider: selections[0].provider});
  }
  return originals;
}

// Same physical operator preparation as the existing installed Model cases.
// The separate Project supplies only the bounded File Source and Effect.
export async function prepareControlledNativeFileModelEffect({
  project, prepareProject, endpoint, certPath, assets, runtimeSha256, selection, receiver,
  fixture = nativeFileModelEffect(selection.taskId, {receiver: receiver?.selection.taskId}),
}: PrepareFileModelEffect) {
  const {configuration} = await prepareProject(project);
  assert.equal(await realpath(project), project, 'Select the physical File Effect project root');
  const policy = nativeFileModelEffectPolicy(fixture.withoutInfer);
  const selected: ModelSelection = {provider: sharedProvider, ...selection, apiMode: 'chat-completions'};
  const endpoints = new Map([[selected.provider, endpoint]]);
  const selections = [selected];
  if (receiver) {
    selections.push(receiver.selection);
    endpoints.set(receiver.selection.provider, receiver.endpoint);
  }
  const originals = await configureModelProject({project, endpoints, certPath, assets, runtimeSha256,
    selections, fileEffect: {fixture, policy}, dependent: receiver ? 'completed' : null});
  return {fixture, policy, original: originals[0], originals,
    configuration: [...configuration, '--host-config', join(project, 'host.json')]};
}

function program(contract: string, n: number, decision = false) {
  const rows = [{id: `row${n}`, notes: `original input ${n}`, active_users: String(n), trend: 'stable'}];
  const infer: {contract: string; key: string; input: Record<string, {field: string}>; on_non_success?: 'fail'} = {
    contract, key: 'id', input: {notes: {field: 'notes'}, active_users: {field: 'active_users'}, trend: {field: 'trend'}},
  };
  if (decision) infer.input = {text: {field: 'notes'}};
  return {version: 'actql/0.1', id: 'native-direct-model-qualification', stages: [
    {id: 'model', inputs: {}, steps: [
      {values: {schema: {id: {type: 'string', nullable: false}, notes: {type: 'string', nullable: false},
        active_users: {type: 'int64', nullable: false}, trend: {type: 'string', nullable: false}},
      rows}, as: 'seed'},
      {assert_rows: {unique_by: ['id']}},
      {infer, as: 'inferred'}] as const,
    results: {rows: {from: 'inferred', fields: ['id', 'outcome', 'value']}}}] as const,
  results: {answer: {from: {stage: 'model', result: 'rows'}}}};
}

async function readNativeFixtureFile(path: string) {
  const file = await open(path, constants.O_RDONLY | constants.O_NOFOLLOW);
  try {
    const original = await file.stat({bigint: true});
    assert(original.isFile() && original.size > 0n && original.size <= 65_536n);
    const bytes = Buffer.alloc(Number(original.size));
    const {bytesRead} = await file.read(bytes, 0, bytes.length, 0);
    assert.equal(bytesRead, bytes.length);
    const current = await lstat(path, {bigint: true});
    assert.deepEqual([current.dev, current.ino, current.size, current.mtimeNs, current.ctimeNs],
      [original.dev, original.ino, original.size, original.mtimeNs, original.ctimeNs]);
    return {bytes, original};
  } finally {
    await file.close();
  }
}

async function readJoinedOutput(path: string) {
  return (await readNativeFixtureFile(path)).bytes;
}

export async function effectTargetSnapshot(path: string) {
  const {bytes, original} = await readNativeFixtureFile(path);
  return {bytes: new TextDecoder('utf-8', {fatal: true}).decode(bytes),
    sha256: createHash('sha256').update(bytes).digest('hex'),
    device: String(original.dev), inode: String(original.ino), size: String(original.size),
    mtimeNs: String(original.mtimeNs), ctimeNs: String(original.ctimeNs)};
}

export function requireNativeFileModelDeletePreview(stdout: string, fixture: FileModelEffect) {
  const lines = stdout.trimEnd().split('\n');
  const own = (prefix: string) => {
    const selected = lines.filter(line => line.startsWith(prefix));
    assert.equal(selected.length, 1, 'Missing or repeated saved Preview field');
    return JSON.parse(selected[0].slice(prefix.length)) as string;
  };
  const header = 'Stored Effect Preview (read-only; not approval):';
  const start = lines.indexOf(header);
  assert(start >= 0 && start === lines.lastIndexOf(header));
  const [{id}] = fixture.rows;
  const stored = JSON.parse(fixture.before) as {salesforce: {Opportunity: {rows: readonly {id: string}[]}}};
  const before = stored.salesforce.Opportunity.rows.find(row => row.id === id);
  assert(before);
  assert.deepEqual(lines.slice(start + 1).map(line => {
    const field = /^      (Before|After): (.+)$/u.exec(line);
    return field ? [field[1], JSON.parse(field[2])] : line;
  }), [
    '  Effect: "delete"  Target: "connector://salesforce/Opportunity"',
    '  Items: 1', '  Preview strength: "full_diff"', '  Changes:', `    Row: ${JSON.stringify(id)}`,
    ['Before', {state: 'present', value: before}], ['After', {state: 'absent'}],
  ]);
  return {run_id: own('Run: '), status: own('State: '),
    checkpoint: {checkpoint_id: own('Checkpoint: '), checkpoint_cid: own('  Original CID: ')}};
}

async function modelCustodyOptions(project: string, originals: ModelOriginals, count: number) {
  const tasks = originals.map(({task}) => task);
  assert.equal(new Set(tasks).size, count);
  const {native: {run}} = await json<{native: {run: {store_authority_cid: string; namespace_id: string}}}>(
    join(project, 'run.json'));
  const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
  const journalPath = join(project, stateDirectory, journalDatabaseFile);
  return {
    journalPath,
    storePath: journalPath,
    authority: run.store_authority_cid, namespace: run.namespace_id, provider: sharedProvider, tasks,
    providerByTask: new Map(originals.map(({task, provider}) => [task, provider])),
  };
}

// Match the single ordinary primary diagnostic, then let the existing Native
// parser verify every remaining row and its End marker unmodified.
export function requireNativeModelCommandFailure(timing: string, expected: ExpectedFailure) {
  const lines = timing.split('\n');
  const reported = lines.slice(0, -1).filter(line => !line.startsWith('ACTQL_NATIVE_'));
  if (expected === recordNativeFailure) {
    // The caller records the full stderr. Check the original observation rows
    // and the recovered Run even when Native reports a secondary failure.
    return [...lines.slice(0, -1).filter(line => line.startsWith('ACTQL_NATIVE_')), lines.at(-1)].join('\n');
  }
  assert.equal(reported.length, 1, 'Missing or competing Native failure diagnostics');
  if (typeof expected === 'string') assert.equal(reported[0], expected);
  else if (expected instanceof RegExp) assert.match(reported[0], expected);
  else assert.deepEqual(JSON.parse(reported[0]), expected);
  return lines.filter(line => line !== reported[0]).join('\n');
}

export async function observeInstalledModel<Image extends {role: string}>({root, binary, modelImage, prepareProject,
  environment, runtimeSha256, assets, records, joinedFile = false, terminal = null, referenceControl = false,
  missingCredentialValue = false,
  dependent = null, fileModelEffect = false, includeReview = false, standardProviderPair = false,
  standardApiMode, mismatchedProviderKind = false, queryEndpoint = false, installedClientJoin,
  installedClientEffect}: ModelInvocation<Image>) {
  assert(!includeReview || joinedFile);
  assert(!standardProviderPair || joinedFile);
  assert(!mismatchedProviderKind || (standardApiMode && !joinedFile && !dependent));
  assert(installedClientJoin === undefined || standardProviderPair || dependent === 'lost-reply' || dependent === 'completed');
  assert(installedClientEffect === undefined || fileModelEffect);
  assert(installedClientJoin || installedClientEffect || modelImage?.role === 'model-http',
    'Use the installed Model HTTPS member or the installed client’s adopted HTTP providers');
  assert(!fileModelEffect || !joinedFile);
  assert(!fileModelEffect || dependent === null ||
    ((dependent === 'completed' || dependent === 'lost-reply') &&
      installedClientEffect !== undefined && terminal === null));
  await mkdir(root, {mode: 0o700});
  if (fileModelEffect) root = await realpath(root);
  const project = join(root, 'project');
  const tls = join(root, 'tls');
  await mkdir(tls, {mode: 0o700});
  execFileSync('/usr/bin/openssl', ['req', '-x509', '-newkey', 'rsa:2048', '-nodes',
    '-days', '2', '-subj', '/CN=ActQL Controlled Model', '-addext',
    'subjectAltName=IP:127.0.0.1', '-keyout', 'key.pem', '-out', 'cert.pem'],
  {cwd: tls, stdio: 'ignore', timeout: 30_000});
  const certPath = join(tls, 'cert.pem');
  assert(dependent === null || ['completed', 'rate-limited', 'lost-reply'].includes(dependent));
  assert(!(dependent && joinedFile));
  const selections: ModelSelection[] = ((joinedFile || dependent) ? selectedModels : selectedModels.slice(0, 1))
    .map((selection, index) => ({
    ...selection, receivesModelOutput: dependent !== null && index === 1,
    provider: standardProviderPair ? (index === 0 ? 'models/anthropic' : 'models/gemini') :
      dependent ? (index === 0 ? 'models/r6-producer' : 'models/r6-receiver') : sharedProvider,
    apiMode: standardProviderPair ? (index === 0 ? 'anthropic-messages' : 'gemini-generate-content') :
      dependent && index === 0 ? 'chat-completions' : standardApiMode ?? 'chat-completions',
    token: 'synthetic-controlled-model-' + randomUUID(),
  }));
  const decision = standardApiMode === 'typesafe-decision';
  if (decision) {
    assert(!joinedFile && !dependent && !fileModelEffect);
    selections[0].model = 'jev-latest';
  }
  const taskIds = selections.map(({taskId}) => taskId);
  const receiverRateLimited = dependent === 'rate-limited';
  const dependentRun = dependent && !fileModelEffect ?
    nativeDependentModelRun(taskIds[0], taskIds[1], {receiverRateLimited}) : null;
  const joined = dependentRun ??
    (joinedFile ? nativeJoinedModelRun(taskIds[0], taskIds[1], {includeReview}) : null);
  const effect = fileModelEffect ?
    nativeFileModelEffect(selections[0].taskId, {failOnNonSuccess: terminal !== null,
      receiver: dependent === null ? undefined : taskIds[1],
      sourceResultImport: installedClientEffect?.sourceResultImport,
      withoutInfer: installedClientEffect?.withoutInfer}) : null;
  assert(!(joined && (terminal || referenceControl)));
  assert(!(effect && referenceControl));
  assert(!missingCredentialValue || !(joined || terminal || referenceControl || installedClientEffect));
  const unusedProvider = missingCredentialValue || installedClientEffect?.withoutInfer ||
    installedClientEffect?.refusedBeforeProvider;
  const expectedSends = unusedProvider ? 0 : joined || effect ? selections.length : terminal ? 1 : 3;
  const calls: ObservedRequest[] = [];
  const fixtures = new Map<string, ReplyReceipt>();
  let effectInput: unknown;
  const phases: Phase[] = [];
  const connections = {tcp: 0, tls: 0};
  const sockets = new Set<Duplex>();
  let serverFailure: unknown;
  let receiverReplyCut: {ordinal: number; producer: string; receiver: string} | undefined;
  const tlsOptions = {cert: await readFile(certPath), key: await readFile(join(tls, 'key.pem')),
    requestTimeout: 5000};
  const providers = [...new Set(selections.map(({provider}) => provider))];
  const peers = new Map(providers.map(id => [id, {tcp: 0, tls: 0, posts: 0}]));
  const endpoints = new Map<string, string>();
  const servers = new Map<string, Server>();
  const observeRequest = async (peer: string, request: IncomingMessage, response: ServerResponse) => {
    try {
      const chunks: Buffer[] = [];
      let bytes = 0;
      for await (const chunk of request) {
        bytes += chunk.length;
        assert(bytes <= requestBytes, 'Controlled request exceeded the admitted body bound');
        chunks.push(chunk);
      }
      const n = calls.length + 1;
      const body = JSON.parse(Buffer.concat(chunks).toString('utf8')) as ChatRequest;
      const selected = selections.find(selection => selection.provider === peer &&
        (selection.apiMode === 'gemini-generate-content' ? body.model === undefined : selection.model === body.model));
      assert(selected, 'Request reached a different Provider endpoint');
      const observedPeer = peers.get(peer);
      observedPeer!.posts++;
      let notesMatch;
      if (selected.apiMode === 'typesafe-decision') {
        checkDecisionRequest(body, selected.model, `original input ${n}`);
        notesMatch = true;
      } else if (joined || effect) {
        const input: unknown = structuredModelRequestInput(body, selected);
        const expected = selected.receivesModelOutput ?
          (effect ? {prior: effect.producerReply} : dependentRun!.expectedReceiverInput) :
          joined?.expectedInput ?? effect?.input;
        assert.deepEqual(input, expected);
        if (effect) effectInput = input;
        notesMatch = true;
      } else {
        const messages = selected.apiMode === 'chat-completions' ? JSON.stringify(body.messages) :
          JSON.stringify(structuredModelRequestInput(body, selected));
        notesMatch = typeof messages === 'string' && messages.includes(`original input ${n}`);
      }
      const {credentialHeader, credentialPrefix} = modelProtocols[selected.apiMode];
      const credential = request.headersDistinct[credentialHeader] ?? [];
      const authorized = credential.length === 1 && credential[0] === credentialPrefix + selected.token;
      if (selected.apiMode !== 'chat-completions') {
        for (const other of Object.values(modelProtocols)) {
          if (other.credentialHeader !== credentialHeader)
            assert.equal(request.headersDistinct[other.credentialHeader], undefined);
        }
        assert.deepEqual(request.headersDistinct['anthropic-version'], selected.apiMode === 'anthropic-messages' ?
          ['2023-06-01'] : undefined);
      }
      const call = {method: request.method, path: request.url, authorized, model: selected.model, notesMatch};
      calls.push(call);
      assert.deepEqual(call, {method: 'POST', path: modelRequestPath(selected), authorized: true, model: selected.model,
        notesMatch: true});
      assert(n <= expectedSends, 'Unexpected Model resend');
      const selectedIndex = selections.indexOf(selected);
      if (joined) assert(!calls.slice(0, -1).some(request => request.model === selected.model), 'Repeated Model selection');
      if (dependent) {
        assert.equal(selectedIndex, n - 1, 'The dependent Model started outside the checked Task order');
        if (dependent === 'lost-reply' && selected.receivesModelOutput) {
          assert.equal(receiverReplyCut, undefined);
          // The installed Journal is exclusive while the original command
          // runs. Observe the live reply here and verify custody after close.
          receiverReplyCut = await dropNativeDependentModelReply(request, response, () => ({
            ordinal: n, producer: calls[0].model, receiver: call.model,
          }));
          return;
        }
      }
      const reply = joined ? joined.answers[selectedIndex] :
        effect ? (selectedIndex === 0 ? effect.producerReply ?? effect.reply : effect.reply) : answer(n);
      const reported = joined ? joinedUsage[selectedIndex] : {input_tokens: n === 1 ? 0 : 15, output_tokens: 8};
      const rateLimited = receiverRateLimited && selected.receivesModelOutput;
      const payload = rateLimited ? 'controlled receiver quota exhausted' :
        terminal?.body ?? JSON.stringify(modelReply(selected, n, reply, reported));
      const status = rateLimited ? 429 : terminal?.status ?? 200;
      if (joined || terminal || effect) fixtures.set(selected.model, {
        content: 'sha256:' + createHash('sha256').update(payload).digest('hex'),
        bytes: Buffer.byteLength(payload), status, eof: true,
      });
      response.writeHead(status, {'content-type': 'application/json',
        'content-length': Buffer.byteLength(payload), connection: 'close'});
      response.end(payload);
    } catch (error) {
      serverFailure ??= error;
      response.destroy();
    }
  };
  try {
    for (const id of providers) {
      const server = createServer(tlsOptions, (request, response) => observeRequest(id, request, response));
      servers.set(id, server);
      const peer = peers.get(id);
      assert(peer);
      server.on('error', error => {serverFailure ??= error;});
      server.on('connection', socket => {
        connections.tcp++;
        peer.tcp++;
        sockets.add(socket);
        socket.once('close', () => sockets.delete(socket));
      });
      server.on('secureConnection', () => {
        connections.tls++;
        peer.tls++;
      });
      const listening = once(server, 'listening');
      server.listen({host: '127.0.0.1', port: 0});
      await listening;
      const address = server.address();
      const selection = selections.find(selection => selection.provider === id);
      assert(selection);
      const route = modelRequestPath(selection) + (queryEndpoint ? '?mode=extra' : '');
      endpoints.set(id, `https://127.0.0.1:${(address as import('node:net').AddressInfo).port}${route}`);
    }
    if (dependent || standardProviderPair) {
      assert.equal(providers.length, 2);
      assert.equal(new Set(endpoints.values()).size, 2);
      assert.equal(new Set(selections.map(({token}) => token)).size, 2);
    }
    const observePeers = () => providers.map(provider => ({provider, endpoint: endpoints.get(provider), ...peers.get(provider)}));
    let configuration: readonly string[];
    let originals: ModelOriginals;
    let effectPolicy: FileEffectPolicy | undefined;
    if (effect) {
      const endpoint = endpoints.get(selections[0].provider);
      assert(endpoint);
      const receiver = selections[1];
      const receiverEndpoint = receiver && endpoints.get(receiver.provider);
      assert(!receiver || receiverEndpoint);
      const selected = await prepareControlledNativeFileModelEffect({project, prepareProject,
        endpoint, certPath, assets, runtimeSha256,
        selection: selections[0], fixture: effect,
        receiver: receiver && receiverEndpoint ? {selection: receiver, endpoint: receiverEndpoint} : undefined});
      ({configuration, policy: effectPolicy} = selected);
      originals = selected.originals;
    } else {
      ({configuration} = await prepareProject(project));
      originals = await configureModelProject({project, endpoints, certPath, assets, runtimeSha256,
        selections, joined, dependent, itemCount: terminal?.items ?? 1, mismatchedProviderKind,
        adoptedTasks: installedClientJoin !== undefined});
    }
    if (installedClientJoin || installedClientEffect) {
      const adoption = installedClientJoin ?? installedClientEffect;
      assert(adoption);
      await adoption.adopt(project);
      assert.equal(calls.length, 0);
      const providerCalls = () => calls.length;
      let evidence: unknown;
      if (installedClientJoin) {
        assert(joined);
        evidence = await installedClientJoin.verify(project, certPath, joined, providerCalls);
      } else {
        assert(installedClientEffect && effect);
        evidence = await installedClientEffect.verify(project, certPath, effect, providerCalls);
      }
      if (serverFailure) throw serverFailure;
      assert.equal(calls.length, expectedSends);
      const callsPerPeer = unusedProvider ? 0 : 1;
      for (const peer of peers.values()) {
        assert.deepEqual(peer, {tcp: callsPerPeer, tls: callsPerPeer, posts: callsPerPeer});
      }
      if (dependent === 'lost-reply') {
        assert.deepEqual(receiverReplyCut, {ordinal: 2, producer: selections[0].model, receiver: selections[1].model});
      }
      return {fixture: 'controlled-installed-client', evidence, calls, peers: observePeers(),
        ...(receiverReplyCut === undefined ? {} : {receiverReplyCut})};
    }
    const tasks = originals.map(({task}) => task);
    const custodyOptions = joined || terminal || effect ?
      await modelCustodyOptions(project, originals, joined ? 2 : 1) : null;
    async function cli(phase: string, args: readonly string[],
      {cwd = project, config = configuration, expectedFailure, expectedCode = expectedFailure ? 1 : 0,
        connectionReports}: CommandOptions = {}): Promise<ModelCommand> {
      const record: CommandRecord = {phase, args, physicalRequests: calls.length};
      records.push(record);
      const confirmations = ((joined || terminal) && phase === 'run-1') || (effect && phase === 'run');
      try {
        // Reference issuance, lookup and cancellation use the adopted operator.
        // Check, Run and supported Saved reads also select the Project.
        // Decision Tasks are already in the adopted CheckEnvironment. The
        // state-only Project supplies no portable Model declaration.
        const operatorOnly = decision || ['adopt', 'new-submission', 'lookup-submission', 'cancel'].includes(args[0]);
        const projectSelection = operatorOnly ? [] : ['--config', 'actql.config.json'];
        const result = await captureNativeMockCommand(binary, [...config, ...projectSelection, ...args], {
          cwd, env: confirmations ?
            {...environment, ACTQL_NATIVE_ACCEPTANCE_OBSERVATIONS: 'model-confirmations'} : environment,
          stderrPath: join(root, `${phase}.stderr`),
          timeout: 90_000, maxBuffer: 65_536,
        });
        Object.assign(record, result, {code: 0, signal: null, physicalRequests: calls.length});
      } catch (error) {
        const failure = error as CommandFailure;
        Object.assign(record, {pid: failure.pid, code: failure.exitCode, signal: failure.signal,
          stdout: failure.stdout, stderr: failure.stderr, physicalRequests: calls.length});
        if (expectedCode !== 1 || failure.code !== 1 || failure.exitCode !== 1 || failure.signal !== null || failure.killed)
          throw serverFailure ?? error;
      }
      if (serverFailure) throw serverFailure;
      assert.equal(record.code, expectedCode);
      assert(typeof record.stderr === 'string' && typeof record.stdout === 'string' && typeof record.pid === 'number');
      const {timing, accounting, raw} = splitNativeModelConfirmations(record.stderr, record.pid);
      if (!confirmations) assert.deepEqual([...accounting, ...raw], []);
      const nativeTiming = expectedFailure ? requireNativeModelCommandFailure(timing, expectedFailure) : timing;
      if (expectedFailure) assert.equal(record.stdout, '');
      const groups = nativeProjectAcceptanceObservations(nativeTiming);
      if (connectionReports !== undefined) {
        const prefix = 'ACTQL_PROFILE ';
        const connections = nativeTiming.split('\n').filter(line => line.startsWith(prefix))
          .map(line => JSON.parse(line.slice(prefix.length)) as {mode: string; connection?: string})
          .filter(row => row.mode === 'LOCAL' && row.connection !== undefined);
        assert.equal(connections.length, connectionReports, phase);
      }
      assert.equal(groups.length, 1);
      assert.equal(groups[0].pid, record.pid);
      const phaseRows = record.stderr.split('\n').filter(line => line.startsWith('ACTQL_NATIVE_PHASE '))
        .map(line => JSON.parse(line.slice('ACTQL_NATIVE_PHASE '.length)) as PhaseTiming);
      const [close, ...duplicateClose] = phaseRows.filter(row => row.name === 'close');
      assert.deepEqual(duplicateClose, []);
      assert.deepEqual([close?.begins, close?.ends, close?.active, close?.unmatched_end], [1, 1, 0, 0]);
      const observed: Phase = {phase, pid: record.pid, firstClose: true, events: groups[0].events,
        physicalRequests: calls.length, connections: {...connections}};
      if ((joined && phase.startsWith('saved-')) || (dependent && phase.startsWith('status-')) ||
          (effect && ['saved-status', 'saved-result'].includes(phase))) {
        const runPhases = ['preparation', 'execution', 'save'];
        for (const name of runPhases) {
          const rows = phaseRows.filter(row => row.name === name);
          assert.equal(rows.length, 1);
          const [row] = rows;
          assert.deepEqual([row.begins, row.ends, row.active, row.unmatched_end], [0, 0, 0, 0]);
        }
        const counters = timing.split('\n').filter(line => line.startsWith('ACTQL_NATIVE_COUNTER '))
          .map(line => JSON.parse(line.slice('ACTQL_NATIVE_COUNTER '.length)) as Counter)
          .filter(row => [66, 67, 68, 69].includes(row.tag)).sort((left, right) => left.tag - right.tag);
        assert.deepEqual(counters.map(({tag, count}) => [tag, count]), [[66, 0], [67, 0], [68, 0], [69, 0]]);
        observed.runWork = {phases: runPhases, counters};
      }
      if (terminal || referenceControl || dependent === 'lost-reply') {
        const counters = nativeTiming.split('\n')
          .filter(line => line.startsWith('ACTQL_NATIVE_COUNTER '))
          .map(line => JSON.parse(line.slice('ACTQL_NATIVE_COUNTER '.length)) as Counter);
        const [counter, ...duplicates] = counters.filter(row => row.name === 'sqlite_open_calls');
        assert.deepEqual(duplicates, []);
        assert(counter);
        observed.sqliteOpenCalls = counter.count;
        if (terminal && phase === 'status-id') {
          // Count entered Saved Model Store Reads and authenticated evidence leaves.
          const settlement = counters.filter(row => row.tag === 60 || row.tag === 61);
          assert.deepEqual(settlement.map(({tag, count}) => [tag, count]), [[60, 1], [61, 4]]);
        }
      }
      phases.push(observed);
      return {stdout: record.stdout, ...observed, accounting, raw};
    }
    const runs: RunObservation[] = [];
    const requireSends = (n: number) => {
      assert.equal(calls.length, n);
      assert.deepEqual(connections, {tcp: n, tls: n});
      if (dependent || standardProviderPair) {
        assert(n === 0 || n === 2);
        for (const peer of peers.values()) {
          assert.deepEqual(peer, {tcp: n / 2, tls: n / 2, posts: n / 2});
        }
      }
    };
    if (missingCredentialValue) {
      const {native: {local}} = await json<OperatorConfiguration>(join(project, 'operator.json'));
      const [installation] = local.model_http_installations ?? [];
      assert(installation);
      const {native: {preparation_credential: {credential_file: file, provider_file: provider}}} =
        await json<{native: {preparation_credential: {credential_file: string; provider_file: string}}}>(
          join(project, installation.credential_installation));
      assert.equal((await json<{credential_ref: string}>(join(project, provider))).credential_ref, `file:${file}`);
      // Adopt the same private file reference. A line ending alone supplies
      // no credential value to the Native reader immediately before send.
      await writeFile(join(project, file), '\n', {flag: 'w'});
    }
    if (queryEndpoint) {
      // Adoption validates the installed HTTP configuration before a Run can start.
      const refusal = await cli('adopt-query-endpoint', ['adopt', '--initialize-signing', '--json'],
        {expectedFailure: 'actql-native-client: LocalHostCustodyLost', connectionReports: 0});
      assert.deepEqual(refusal.events, []);
      requireSends(0);
      return {image: modelImage, fixture: 'controlled-loopback-query-endpoint-refusal', phases, calls, connections};
    }
    assert.equal(JSON.parse((await cli('adopt', ['adopt', '--initialize-signing', '--json'])).stdout).kind,
      'local_host_adopted');
    if (mismatchedProviderKind) {
      const file = 'mismatched-provider.json';
      await write(join(project, file), program(selections[0].taskId, 1, decision));
      const refusal = await cli('run-mismatched-provider', ['run', file, '--format', 'json'],
        {expectedFailure: 'actql-native-client: LocalProjectBindingsUnavailable'});
      assert.deepEqual(refusal.events, []);
      requireSends(0);
      return {image: modelImage, fixture: 'controlled-loopback-provider-kind-mismatch', phases, calls, connections};
    }
    if (missingCredentialValue) {
      const file = effect?.document ?? 'missing-credential-value.json';
      const format = effect?.format ?? 'json';
      const target = effect === null ? undefined : join(project, 'mock/data.json');
      const before = target === undefined ? undefined : await effectTargetSnapshot(target);
      if (effect === null) {
        await write(join(project, file), program(selections[0].taskId, 1, decision));
      } else {
        assert.equal(before?.bytes, effect.before);
        const checked = JSON.parse((await cli('check-missing-effect-credential',
          ['check', file, '--format', format, '--json'])).stdout);
        assert.equal(checked.outcome, 'completed');
        assert.equal(checked.report.runnable.verdict, 'yes');
      }
      const selected = await prepareReference('mk1-missing-model-credential');
      requireSends(0);
      const attempted = await cli('run-missing-credential-value',
        ['run', file, '--format', format, ...selected.options, '--json'], {expectedCode: 1});
      const state = JSON.parse(attempted.stdout);
      assert.equal(state.version, 'actql-run-state/0.1');
      assert.equal(state.status, 'failed');
      assert.equal(state.control.physical_stop, 'confirmed');
      assert.equal(state.result_available, false);
      assert.deepEqual(state.terminal_error, {code: 'ACTQL_E_CREDENTIAL_UNAVAILABLE',
        message: 'The configured Model credential is unavailable'});
      requireSends(0);
      const lookup = await recoverReference(selected);
      const cold = await cli('status-missing-credential-value', referenceArgs('run-ref.json'));
      const saved = JSON.parse(cold.stdout) as SavedReference;
      assert.equal(saved.kind, 'local_saved_run_state');
      assert.deepEqual(saved.ref, lookup.ref);
      assert.deepEqual(saved.submissionRef, selected.submission);
      assert.equal(saved.controlRevision, lookup.controlRevision);
      assert.deepEqual(saved.state, state);
      assert.deepEqual(cold.events, []);
      assert.notEqual(cold.pid, attempted.pid);
      requireSends(0);
      if (target !== undefined) assert.deepEqual(await effectTargetSnapshot(target), before);
      return {image: modelImage,
        fixture: effect === null ? 'controlled-loopback-missing-credential-value' : 'controlled-file-effect-missing-credential-value',
        submissionRef: selected.submission, ref: lookup.ref, state, phases, calls, connections};
    }
    if (effect) {
      assert(custodyOptions && effectPolicy);
      const policy = effectPolicy;
      const target = join(project, 'mock/data.json');
      const before = await effectTargetSnapshot(target);
      assert.equal(before.bytes, effect.before);
      const check = await cli('check', ['check', effect.document, '--format', effect.format, '--json']);
      const checked = JSON.parse(check.stdout);
      assert.equal(checked.outcome, 'completed');
      assert.equal(checked.report.verdict, 'verified');
      assert.equal(checked.report.runnable.verdict, 'yes');
      assert.deepEqual(check.events, []);
      assert.deepEqual(await effectTargetSnapshot(target), before);
      requireSends(0);
      if (terminal) {
        const selected = await prepareReference();
        const failed = await cli('run',
          ['run', effect.document, '--format', effect.format, '--stop-before', 'commit', ...selected.options, '--json'],
          {expectedFailure: 'actql-native-client: LocalOriginalModelExecutionUnavailable'});
        requireNativeTerminalModelAttempt(failed.events, terminal);
        requireSends(1);
        const original = await recoverReference(selected);
        await unlink(join(project, effect.document));
        const cold = await cli('saved-status',
          ['status', '--ref-file', 'run-ref.json', '--submission-ref-file', 'submission.json', '--json']);
        const saved = JSON.parse(cold.stdout);
        assert.deepEqual(saved.ref, original.ref);
        assert.equal(saved.state.status, 'failed');
        assert.deepEqual(saved.state.terminal_error, terminal.diagnostic);
        assert.equal(saved.state.result_available, false);
        assert.deepEqual(cold.events, []);
        assert.notEqual(cold.pid, failed.pid);
        assert.deepEqual(await effectTargetSnapshot(target), before);
        requireSends(1);
        return {image: modelImage, fixture: 'controlled-file-model-effect-terminal', phases, calls, connections,
          state: saved.state};
      }
      const started = await cli('run',
        ['run', effect.document, '--format', effect.format, '--stop-before', 'commit', '--json']);
      const waiting = JSON.parse(started.stdout) as FileEffectTrace['waiting'] & {version: string};
      assert.equal(waiting.version, 'actql-run-state/0.1');
      assert.equal(waiting.status, 'waiting_checkpoint');
      assert.match(waiting.checkpoint.checkpoint_cid, /^sha256:[0-9a-f]{64}$/u);
      requireSends(1);
      const attempts = requireModelAttempts(started.events, 1);
      const observeCustody = (capturedSources: readonly (readonly [number, number])[]) =>
        inspectNativeModelCustody({...custodyOptions,
          runId: waiting.run_id, attempts, publicationContracts: [], singleEffect: true, capturedSources,
          expectedPolicyWire: canonicalText(policy.modelRawDataPolicy),
          expectedResponseViews: policy.modelRawResponseViews});
      // The authored drive.files occurrence is the Source body held while this
      // Run waits for Effect approval. It is separate from the Model settlement.
      const custody = await observeCustody([[0, 0]]);
      const {sourceEvidence, ...originalModelCustody} = custody;
      assert(sourceEvidence && sourceEvidence.length === 1);
      const {DatabaseSync} = await import('node:sqlite');
      const observeSourceRetirement = () => {
        const journal = new DatabaseSync(custodyOptions.journalPath, {readOnly: true});
        try {
          journal.exec('BEGIN');
          return observeRunSourceRetirement(journal, custody.definition);
        } finally { journal.close(); }
      };
      const heldSource = observeSourceRetirement();
      assert.deepEqual(heldSource.sources, sourceEvidence.map(({holding, holdingBodyCid}) =>
        ({key: 'model-source:' + holding, ciphertext: holdingBodyCid})));
      assert.equal(heldSource.retired, false);
      const accounting = requireNativeModelAccounting(started.accounting, custody,
        new Map([[tasks[0], {input_tokens: 0, output_tokens: 8}]]));
      const reply = fixtures.get(selections[0].model);
      assert(reply);
      const raw = requireNativeRawReceipts(started.raw, custody,
        new Map([[tasks[0], {profile: originals[0].profile, ...reply}]]));
      await unlink(join(project, effect.document));
      await unlink(join(project, 'model-tasks.json'));
      const preview = requireNativeFileModelDeletePreview(
        (await cli('waiting-status', ['status', waiting.run_id])).stdout, effect);
      const pending = await effectTargetSnapshot(target);
      assert.equal(preview.run_id, waiting.run_id);
      assert.equal(preview.status, 'waiting_checkpoint');
      assert.equal(preview.checkpoint.checkpoint_id, waiting.checkpoint.checkpoint_id);
      assert.equal(preview.checkpoint.checkpoint_cid, waiting.checkpoint.checkpoint_cid);
      assert.deepEqual(pending, before, 'Refuse approval if Preview changed the target');
      await cli('approve', ['approve', waiting.checkpoint.checkpoint_id, '--wait', '--json']);
      await assert.rejects(lstat(target + '.actql-write.lock'), {code: 'ENOENT'});
      const applied = await effectTargetSnapshot(target);
      await unlink(join(project, 'mock/catalog.json'));
      await unlink(join(project, 'connectors.json'));
      const savedStatus = await cli('saved-status', ['status', waiting.run_id, '--json']);
      const completed = JSON.parse(savedStatus.stdout) as FileEffectTrace['completed'];
      const saved = await cli('saved-result', ['result', waiting.run_id, '--result', effect.resultName, '--format', 'jsonl']);
      const savedRows = saved.stdout.trimEnd().split('\n').map(line => JSON.parse(line));
      const afterSaved = await effectTargetSnapshot(target);
      const accepted = requireNativeFileModelEffectTrace({fixture: effect, phases, input: effectInput,
        waiting, preview, completed, savedRows, before, pending, applied, afterSaved});
      const retiredSource = observeSourceRetirement();
      assertRunSourcesRetired(heldSource, retiredSource);
      assert.deepEqual(await observeCustody([]), originalModelCustody, 'Approval or Saved changed original Model evidence');
      return {image: modelImage, fixture: 'controlled-file-model-effect', phases, calls, connections, ...accepted,
        custody, sourceRetirement: {held: heldSource, completed: retiredSource}, accounting, raw, savedRows};
    }
    async function prepareReference(requestId = dependent ? 'r6-dependent-model-reference' : 'r13-reference-oracle') {
      const issued = await cli('new-submission', ['new-submission', '--request-id', requestId]);
      const submission = JSON.parse(issued.stdout);
      assert.deepEqual(issued.events, []);
      await write(join(project, 'submission.json'), submission);
      return {submission, options: ['--submission-ref-file', 'submission.json',
        '--operation-attempt-id', dependent ? 'r6-original-attempt' : 'r13-original-attempt']};
    }
    async function recoverReference(selected: Awaited<ReturnType<typeof prepareReference>>) {
      const observed = await cli('lookup-submission', ['lookup-submission', '--submission-ref-file', 'submission.json']);
      assert.deepEqual(observed.events, []);
      const lookup = JSON.parse(observed.stdout) as Lookup;
      assert.equal(lookup.kind, 'local_submission_lookup');
      assert.equal(lookup.history, 'retained');
      assert.equal(lookup.phase, 'ready');
      assert.deepEqual(lookup.submissionRef, selected.submission);
      assert.match(lookup.requestId, /^sha256:[0-9a-f]{64}$/u);
      await write(join(project, 'run-ref.json'), lookup.ref);
      return lookup;
    }
    function referenceArgs(file: string) {
      return ['status', '--ref-file', file, '--submission-ref-file', 'submission.json', '--json'];
    }
    async function referenceStatus(lookup: Lookup) {
      await write(join(project, 'foreign-run-ref.json'), {
        ...lookup.ref, runDefinitionCid: cid('different original definition'),
      });
      const args = referenceArgs;
      const before = calls.length;
      const foreign = await cli('status-foreign-ref', args('foreign-run-ref.json'),
        {expectedFailure: {code: 'ACTQL_E_COMMAND_FAILED', message: 'LocalOriginalRunReferenceMismatch'}});
      assert.equal(foreign.physicalRequests, before);
      const saved = await cli('status-ref', args('run-ref.json'));
      assert.equal(saved.physicalRequests, before);
      assert.deepEqual(foreign.events, []);
      assert.deepEqual(saved.events, []);
      const wrapper = JSON.parse(saved.stdout) as SavedReference;
      assert.equal(wrapper.kind, 'local_saved_run_state');
      assert.deepEqual(wrapper.ref, lookup.ref);
      assert.deepEqual(wrapper.submissionRef, lookup.submissionRef);
      assert(typeof saved.sqliteOpenCalls === 'number' && typeof foreign.sqliteOpenCalls === 'number');
      if (terminal || dependent === 'lost-reply') {
        assert.deepEqual([foreign.sqliteOpenCalls, saved.sqliteOpenCalls], [1, 1]);
        // Both commands already hold the same Journal. Block only Publication
        // admission to prove it happens after both references have matched.
        const lock = join(project, 'results', '.actql-publication.lock');
        const originalLock = join(root, 'publication-observation.lock');
        await rename(lock, originalLock);
        try {
          await mkdir(lock, {mode: 0o700});
          try {
            for (const [phase, file, message] of [
              ['status-foreign-ref-store-blocked', 'foreign-run-ref.json', 'LocalOriginalRunReferenceMismatch'],
              ['status-ref-store-blocked', 'run-ref.json', 'LocalRunObservationStoreCleanupPending'],
            ] as const) {
              const blocked = await cli(phase, args(file), {expectedFailure: {code: 'ACTQL_E_COMMAND_FAILED', message}});
              assert.equal(blocked.physicalRequests, before);
              assert.deepEqual(blocked.events, []);
            }
          } finally {
            await rmdir(lock);
          }
        } finally {
          await rename(originalLock, lock);
        }
      }
      return {wrapper, opened: saved.sqliteOpenCalls, foreignOpened: foreign.sqliteOpenCalls};
    }
    const protectedChecks: ProtectedCheck[] = [];
    async function checkJoinedSource(phase: string, file: string, selection?: CommandOptions) {
      const observed = await cli(phase, ['check', file, '--format', 'json', '--json'], selection);
      const check = JSON.parse(observed.stdout) as CheckReport;
      assert.equal(check.outcome, 'completed');
      assert.deepEqual(check.report.reasons, []);
      assert.deepEqual(observed.events, []);
      requireSends(0);
      return {phase, pid: observed.pid, firstClose: observed.firstClose,
        verdict: check.report.verdict, coverage: check.report.coverage, runnable: check.report.runnable};
    }
    async function requireProtectedCheck(phase: string, file: string, selection?: CommandOptions) {
      const check = await checkJoinedSource(phase, file, selection);
      assert.equal(check.verdict, 'undetermined');
      assert.deepEqual(check.coverage, {
        limits: [], unresolved: [{boundary: 'source_resolution', reason: 'unresolved_protected'}],
      });
      assert.deepEqual(check.runnable, {reasons: [{code: 'unresolved_protected'}], verdict: 'no'});
      protectedChecks.push(check);
    }
    if (joinedFile) {
      assert(joined);
      const omittedView = structuredClone(joined.program);
      delete (omittedView.stages[0].inputs.usage as {view?: string}).view;
      const omittedFile = 'joined-omitted-view.json';
      await write(join(project, omittedFile), omittedView);
      // The admitted Catalog has exactly one usage view, visible to this Account.
      const selected = await checkJoinedSource('check-omitted-view', omittedFile);
      assert.equal(selected.verdict, 'verified');
      assert.deepEqual(selected.coverage, {limits: [], unresolved: []});
      assert.deepEqual(selected.runnable, {reasons: [], verdict: 'yes'});
      await unlink(join(project, omittedFile));

      // Adoption precedes Check on this independently scoped refused Account.
      const deniedProject = join(root, 'denied-file-read-project');
      const {configuration: deniedConfig} = await prepareProject(deniedProject);
      const deniedSelection = {cwd: deniedProject, config: deniedConfig};
      await configureModelProject({project: deniedProject, endpoints, certPath, assets,
        runtimeSha256, selections, joined, omitUsageRead: true});
      assert.equal(JSON.parse((await cli('adopt-denied-file-read',
        ['adopt', '--initialize-signing', '--json'], deniedSelection)).stdout).kind, 'local_host_adopted');
      requireSends(0);
      await write(join(deniedProject, 'joined.json'), joined.program);
      await requireProtectedCheck('check-denied-file-read', 'joined.json', deniedSelection);
      await write(join(deniedProject, omittedFile), omittedView);
      await requireProtectedCheck('check-denied-omitted-view', omittedFile, deniedSelection);
    }
    if (terminal) {
      assert(custodyOptions);
      const file = 'terminal.json';
      const authored = program(selections[0].taskId, 1, decision);
      authored.stages[0].steps[2].infer.on_non_success = 'fail';
      if (terminal.items === 2) {
        authored.stages[0].steps[0].values.rows.push(program(selections[0].taskId, 2, decision).stages[0].steps[0].values.rows[0]);
      }
      await write(join(project, file), authored);
      const checked = await cli('check-1', ['check', file, '--format', 'json', '--json']);
      const check = JSON.parse(checked.stdout);
      assert.equal(check.outcome, 'completed');
      assert.equal(check.report.verdict, 'verified');
      assert.equal(check.report.runnable.verdict, 'yes');
      assert.deepEqual(checked.events, []);
      const selected = await prepareReference();
      requireSends(0);
      const started = await cli('run-1', ['run', file, '--format', 'json', ...selected.options, '--json'],
        {expectedFailure: terminal.diagnostic});
      const attempts = requireNativeTerminalModelAttempt(started.events, terminal);
      requireSends(1);
      await unlink(join(project, file));
      const lookup = await recoverReference(selected);
      const observeCustody = () => inspectNativeModelCustody({...custodyOptions, attempts, publicationContracts: [],
        expectedPolicyWire: assets['result-policy'], expectedResponseViews: new Map(),
        terminal: {submissionId: lookup.requestId, diagnostic: terminal.diagnostic}});
      const custody = await observeCustody();
      const {terminalRun} = custody;
      assert(terminalRun);
      assert.equal(custody.definition, lookup.runDefinitionCid);
      assert.equal(terminalRun.controlRevision, lookup.controlRevision);
      const [{task, profile}] = originals;
      const accounting = requireNativeModelAccounting(started.accounting, custody, new Map([[task, terminal.usage]]));
      const reply = fixtures.get(selections[0].model);
      assert(reply);
      const raw = requireNativeRawReceipts(started.raw, custody, new Map([[task, {profile, ...reply}]]));
      const id = await cli('status-id', ['status', custody.runId, '--json']);
      assert.deepEqual(id.events, []);
      assert.deepEqual(JSON.parse(id.stdout), terminalRun.state);
      requireSends(1);
      const {wrapper, opened, foreignOpened} = await referenceStatus(lookup);
      assert.deepEqual(wrapper.state, terminalRun.state);
      assert.equal(wrapper.controlRevision, terminalRun.controlRevision);
      const [settlement] = custody.observed;
      assert.equal(custody.observed.length, 1);
      // Cold status must re-open the original settlement and verify each encrypted leaf.
      for (const role of ['model_attempt_accounting', 'model_attempt_outcome', 'model_slot_capture', 'model_raw_response']) {
        const original = settlement.evidence.find(leaf => leaf.role === role);
        assert(original);
        const status: ModelCommand = await withMissingNativeModelFixtureCell(custodyOptions.storePath, original.holding,
          () => cli(`status-missing-${role}`, ['status', custody.runId, '--json'], {
            expectedFailure: {code: 'ACTQL_E_COMMAND_FAILED', message: 'LocalOriginalRunStateCustodyUnavailable'},
          }));
        assert.deepEqual(status.events, []);
        requireSends(1);
      }
      assert.deepEqual(await observeCustody(), custody, 'Cold status changed original Run or Model custody');
      const cancel = await cli('cancel-terminal', ['cancel', '--ref-file', 'run-ref.json',
        '--submission-ref-file', 'submission.json', '--cancel-id', 'original-model-terminal',
        '--expected-revision', terminalRun.controlRevision, '--operation-attempt-id', 'model-terminal-cancel']);
      const cancelled = JSON.parse(cancel.stdout);
      assert.equal(cancelled.action, 'already_terminal');
      assert.equal(cancelled.recordedControlRevision, terminalRun.controlRevision);
      assert.deepEqual(cancel.events, []);
      const afterCancel = await cli('status-after-terminal-cancel', referenceArgs('run-ref.json'));
      const retained = JSON.parse(afterCancel.stdout) as SavedReference;
      assert.deepEqual(retained.state, wrapper.state);
      assert.equal(retained.controlRevision, terminalRun.controlRevision);
      assert.notEqual(cancel.pid, started.pid);
      assert.deepEqual(afterCancel.events, []);
      requireSends(1);
      assert.equal(new Set(phases.map(phase => phase.pid)).size, phases.length);
      return {image: modelImage, fixture: 'controlled-loopback-tls-terminal', status: terminal.status, admittedItems: terminal.items,
        phases, calls, connections, custody, accounting, raw, coldReferences: {opened, foreignOpened}};
    }
    if (dependent === 'lost-reply') {
      assert(joined && custodyOptions);
      const file = 'dependent.json';
      await write(join(project, file), joined.program);
      const checked = await cli('check-1', ['check', file, '--format', 'json', '--json']);
      const check = JSON.parse(checked.stdout);
      assert.equal(check.outcome, 'completed');
      assert.equal(check.report.verdict, 'verified');
      assert.equal(check.report.runnable.verdict, 'yes');
      assert.deepEqual(checked.events, []);
      const selected = await prepareReference();
      requireSends(0);
      const dependencyCustody = {
        ...custodyOptions, publicationContracts: [],
        capturedSources: [[0, 0], [0, 1]] as const,
        expectedPolicyWire: canonicalText(joined.finalResultPolicy),
        expectedResponseViews: joined.modelRawResponseViews,
      };
      const started = await cli('run-1', ['run', file, '--format', 'json', ...selected.options, '--json'], {
        expectedFailure: recordNativeFailure,
      });
      const byAttempt = new Map<string, number[]>();
      for (const {identity, tag, ordinal} of started.events) {
        assert.match(identity, /^sha256:[0-9a-f]{64}$/u);
        assert.equal(ordinal, 0);
        const tags = byAttempt.get(identity);
        if (tags) tags.push(tag);
        else byAttempt.set(identity, [tag]);
      }
      assert.deepEqual([...byAttempt.values()], [[0, 1, 2], [0, 1]]);
      const [producerAttempt, receiverAttempt] = byAttempt.keys();
      // BeforeInvoke follows the original Entry ACK. The first Model must
      // have returned before the admitted receiver can cross that boundary.
      assert.deepEqual(started.events.map(({identity, tag}) => [identity, tag]), [
        [producerAttempt, 0], [producerAttempt, 1], [producerAttempt, 2],
        [receiverAttempt, 0], [receiverAttempt, 1],
      ]);
      assert.deepEqual(receiverReplyCut, {ordinal: 2, producer: selections[0].model, receiver: selections[1].model});
      requireSends(2);
      await unlink(join(project, file));
      await unlink(join(project, 'source-data.json'));
      const lookup = await recoverReference(selected);
      const observeCustody = (enteredRawAbsent = false) => inspectNativeModelCustody({
        ...dependencyCustody, attempts: [...byAttempt.keys()], enteredRawAbsent,
        dependent: {loss: true, submissionId: lookup.requestId},
      });
      const custody = await observeCustody();
      const {terminalRun} = custody;
      assert(terminalRun && custody.receiver);
      assert.equal(custody.definition, lookup.runDefinitionCid);
      assert.equal(terminalRun.controlRevision, lookup.controlRevision);
      assert.equal(custody.observed[0].attempt, producerAttempt);
      assert.equal(custody.receiver.attempt, receiverAttempt);
      const [{task, profile}] = originals;
      const accounting = requireNativeModelAccounting(started.accounting, custody, new Map([[task, joinedUsage[0]]]));
      const reply = fixtures.get(selections[0].model);
      assert(reply);
      const raw = requireNativeRawReceipts(started.raw, custody, new Map([[task, {profile, ...reply}]]));
      const id = await cli('status-id', ['status', custody.runId, '--json']);
      assert.deepEqual(id.events, []);
      assert.deepEqual(JSON.parse(id.stdout), terminalRun.state);
      const {wrapper, opened, foreignOpened} = await referenceStatus(lookup);
      assert.deepEqual(wrapper.state, terminalRun.state);
      assert.equal(wrapper.controlRevision, terminalRun.controlRevision);
      assert.deepEqual(await observeCustody(), custody, 'Cold status changed original Run or Model custody');
      const [producer] = custody.observed;
      const readStatus = (phase: string, options?: CommandOptions): Promise<ModelCommand> =>
        cli(phase, ['status', custody.runId, '--json'], options);
      const absentEnteredRaw = await withMissingNativeModelFixtureCell(custodyOptions.storePath, producer.rawHolding,
        async () => {
          const omitted = await observeCustody(true);
          assert.deepEqual(omitted, {...custody, observed: [{...producer, rawRecordCid: null}]});
          const read = await readStatus('status-no-entered-raw');
          assert.deepEqual(read.events, []);
          assert.deepEqual(JSON.parse(read.stdout), terminalRun.state);
          assert.deepEqual(await observeCustody(true), omitted);
          requireSends(2);
          return {pid: read.pid, status: 'needs_reconciliation'};
        });
      const missingSettled = [];
      for (const role of ['model_invocation_evidence', 'model_raw_response', 'model_capture_bundle']) {
        const original = producer.evidence.find(leaf => leaf.role === role);
        assert(original);
        const read: ModelCommand = await withMissingNativeModelFixtureCell(custodyOptions.storePath, original.holding,
          () => readStatus(`status-missing-${role}`, {
            expectedFailure: {code: 'ACTQL_E_COMMAND_FAILED', message: 'LocalOriginalRunStateCustodyUnavailable'},
          }));
        assert.deepEqual(read.events, []);
        requireSends(2);
        missingSettled.push({role, pid: read.pid});
      }
      assert.deepEqual(await observeCustody(), custody, 'Fixture controls changed original Run or Model custody');
      requireSends(2);
      assert.equal(new Set(phases.map(phase => phase.pid)).size, phases.length);
      return {image: modelImage, fixture: 'controlled-loopback-tls-dependent-lost-reply',
        phases, calls, connections, peers: observePeers(), receiverReplyCut, custody, raw, accounting,
        coldReferences: {opened, foreignOpened}, fixtureOmissionControls: {absentEnteredRaw, missingSettled}};
    }
    const programs = joined ? [{file: 'joined.json', program: joined.program, rows: joined.expectedRows,
      sends: expectedSends}] : [1, 2, 3].map(n => ({
      file: `infer-${n}.json`, program: program(selections[0].taskId, n, decision),
      rows: [{id: `row${n}`, outcome: 'ok', value: decision ? expectedDecisionValue : answer(n)}], sends: 1,
    }));
    let sends = 0;
    for (const [index, scenario] of programs.entries()) {
      const n = index + 1;
      const {file} = scenario;
      await write(join(project, file), scenario.program);
      if (standardProviderPair && n === 1) {
        const humanCheck = await cli('check-connection-report', ['check', file, '--format', 'json'],
          {connectionReports: 1});
        assert.deepEqual(humanCheck.events, []);
        requireSends(sends);
      }
      const checked = await cli(`check-${n}`, ['check', file, '--format', 'json', '--json']);
      const check = JSON.parse(checked.stdout);
      assert.equal(check.outcome, 'completed');
      assert.equal(check.report.verdict, 'verified');
      assert.equal(check.report.runnable.verdict, 'yes');
      assert.deepEqual(checked.events, []);
      requireSends(sends);
      const runReceiptPath = join(root, 'joined-run-receipt.json');
      const outputPaths = joined ? Object.fromEntries(Object.keys(joined.program.results).map(name =>
        [name, join(root, `joined-${name}.jsonl`)])) : {};
      const presentation = joined ? [
        ...Object.entries(outputPaths).flatMap(([name, path]) => ['--deliver', `${name}=jsonl:${path}`]),
        '--receipt', runReceiptPath,
      ] : [];
      const selected = referenceControl && n === 1 ? await prepareReference() : null;
      if (selected) requireSends(sends);
      const started = await cli(`run-${n}`, ['run', file, '--format', 'json', ...presentation,
        ...(selected?.options ?? []), '--json']);
      const startedJson: unknown = JSON.parse(started.stdout);
      const report = joined ? startedJson as Delivery['report'] : null;
      const state = report === null ? startedJson as Delivery['report']['run'] : report.run;
      assert.equal(state.status, 'succeeded');
      assert.match(state.run_id, /^sha256:[0-9a-f]{64}$/u);
      const attempts = requireModelAttempts(started.events, scenario.sends);
      sends += scenario.sends;
      requireSends(sends);
      const outputs: Delivery['outputs'] = {};
      let runReceipt: RunReceipt | undefined;
      let publicationContracts: PublicationContract[] | undefined;
      if (joined) {
        for (const [name, path] of Object.entries(outputPaths)) {
          outputs[name] = {path, payload: await readJoinedOutput(path)};
        }
        const runReceiptWire = new TextDecoder('utf-8', {fatal: true}).decode(await readJoinedOutput(runReceiptPath));
        runReceipt = JSON.parse(runReceiptWire) as RunReceipt;
        assert.equal(canonicalText(runReceipt), runReceiptWire, 'Run receipt export changed the original canonical bytes');
        const {result_manifest: manifest} = runReceipt;
        publicationContracts = [
          {identity: runReceipt.receipt_identity_cid, wire: runReceiptWire},
          {identity: manifest.result_manifest_cid, wire: canonicalText(manifest)},
          ...Object.values(manifest.results).map(artifact =>
            ({identity: artifact.result_artifact_cid, wire: canonicalText(artifact)})),
        ];
      }
      const originalContracts = publicationContracts;
      const observeCustody = custodyOptions && joined && originalContracts ? (): Promise<Custody> => inspectNativeModelCustody({
        ...custodyOptions, runId: state.run_id, attempts, publicationContracts: originalContracts,
        expectedPolicyWire: canonicalText(joined.finalResultPolicy), expectedResponseViews: joined.modelRawResponseViews,
        ...(dependent ? {dependent: {loss: false, receiverRateLimited}} : {}),
      }) : null;
      const custody = observeCustody ? await observeCustody() : null;
      const accounting = custody ? requireNativeModelAccounting(started.accounting, custody,
        new Map(tasks.map((task, index) => [task, receiverRateLimited && index === 1 ? noUsage : joinedUsage[index]]))) : null;
      const raw = custody ? requireNativeRawReceipts(started.raw, custody,
        new Map(originals.map(({task, profile}, index) => {
          const reply = fixtures.get(selections[index].model);
          assert(reply);
          return [task, {profile, ...reply}];
        }))) : null;
      let delivery = null;
      if (joined) {
        assert(report && runReceipt && custody);
        delivery = requireNativeJoinedDelivery({report, runReceipt, outputs,
          rows: scenario.rows, policyCid: cid(joined.finalResultPolicy), custody,
          additionalResults: joined.additionalResults,
          failedModelTask: receiverRateLimited ? tasks[1] : null});
        const dataPath = join(project, 'source-data.json');
        assert.equal(await readFile(dataPath, 'utf8'), canonicalText(joined.payload));
        await unlink(dataPath);
        await unlink(join(project, file));
      }
      if (selected) {
        const lookup = await recoverReference(selected);
        const store = join(project, 'results');
        const excluded = join(project, 'results-reference-control');
        const {wrapper} = await referenceStatus(lookup);
        assert.equal(wrapper.state.run_id, state.run_id);
        assert.equal(wrapper.state.status, 'succeeded');
        assert.deepEqual(wrapper.state, state);
        requireSends(sends);

        await rename(store, excluded);
        try {
          const before = calls.length;
          for (const [phase, file] of [['status-foreign-ref-without-store', 'foreign-run-ref.json'],
            ['status-ref-without-store', 'run-ref.json']] as const) {
            const refused = await cli(phase, referenceArgs(file), {expectedFailure: {code: 'ACTQL_E_COMMAND_FAILED',
              message: 'LocalCommandPreparationUnavailable:adoption-open:adoption-capture:AdoptionOriginal:CustodyLost'}});
            assert.equal(refused.physicalRequests, before);
            assert.deepEqual(refused.events, []);
          }
          await assert.rejects(lstat(store), {code: 'ENOENT'});
          requireSends(sends);
        } finally { await rename(excluded, store); }
      }
      // Fresh-process delivery reads the original Run after its authored inputs
      // are unavailable in the joined case.
      const saved = await cli(`saved-${n}`, ['result', state.run_id, '--result', 'answer', '--format', 'jsonl']);
      const rows = saved.stdout.trim().split('\n').map(line => JSON.parse(line));
      assert.deepEqual(rows, scenario.rows);
      assert.deepEqual(saved.events, []);
      requireSends(sends);
      const additionalSaved: Record<string, NamedSaved> = {};
      if (joined) {
        assert(runReceipt && observeCustody);
        assert.deepEqual(Buffer.from(saved.stdout, 'utf8'), outputs.answer.payload, 'Cold Saved returned different answer JSONL');
        for (const [name, expected] of Object.entries(joined.additionalResults ?? {})) {
          const observed = await cli(`saved-${n}-${name}`,
            ['result', state.run_id, '--result', name, '--format', 'jsonl']);
          const rows = observed.stdout.trim().split('\n').map(line => JSON.parse(line));
          assert.deepEqual(rows, expected);
          assert.deepEqual(Buffer.from(observed.stdout, 'utf8'), outputs[name].payload,
            'Cold Saved returned different named Result JSONL');
          assert.deepEqual(observed.events, []);
          requireSends(sends);
          additionalSaved[name] = {pid: observed.pid, rows,
            artifactCid: runReceipt.result_manifest.results[name].result_artifact_cid};
        }
        for (const {path, payload} of Object.values(outputs)) {
          assert.deepEqual(await readJoinedOutput(path), payload, 'Cold Saved changed the delivered file');
        }
        assert.deepEqual(await observeCustody(), custody, 'Cold Saved changed the original publication or Model custody');
      }
      runs.push({runId: state.run_id, ...(joined ? {attempts, custody, accounting, raw, delivery} : {call: attempts[0]}), rows,
        ...(includeReview ? {additionalSaved} : {}),
        coldPid: saved.pid});
    }
    assert.equal(new Set(runs.map(run => run.runId)).size, programs.length);
    assert.equal(new Set(runs.flatMap(run => run.attempts ?? [run.call])).size, expectedSends);
    assert.equal(new Set(phases.map(phase => phase.pid)).size, phases.length);
    return {image: modelImage, fixture: receiverRateLimited ? 'controlled-loopback-tls-dependent-rate-limit' :
      'controlled-loopback-tls', phases, runs, calls, connections,
    ...(joined ? {protectedChecks} : {}), ...((dependent || standardProviderPair) ? {peers: observePeers()} : {})};
  } finally {
    for (const socket of sockets) socket.destroy();
    await Promise.all([...servers.values()].filter(server => server.listening)
      .map(server => new Promise<unknown>(resolve => server.close(resolve))));
  }
}

const providerError = {code: 'ACTQL_E_MODEL_PROVIDER_ERROR', message: 'The Model provider returned an HTTP error'};
const noUsage = {input_tokens: null, output_tokens: null};

export function requireNativeTerminalModelAttempt(events: NativeEvents, terminal: Pick<ModelTerminal, 'status'>) {
  // A complete 2xx response returns before its nested answer is decoded.
  // The typed rejection is then observed on the same Attempt.
  const expectedTags = terminal.status === 200 ? [0, 1, 2, 3] : [0, 1, 2];
  return requireModelAttempts(events, 1, expectedTags);
}

// Independent authored response bytes. The peer sends these originals once;
// the native Raw receipt must agree with their known bytes and complete EOF.
export const nativeModelTerminalCases: readonly ModelTerminal[] = [
  {status: 429, items: 2, body: 'gateway rejected', usage: noUsage, diagnostic: {
    code: 'ACTQL_E_MODEL_RATE_LIMIT', message: 'The Model provider rate-limited the request',
  }},
  {status: 401, items: 1, body: 'gateway rejected', usage: noUsage, diagnostic: providerError},
  {status: 503, items: 1, body: 'gateway rejected', usage: noUsage, diagnostic: providerError},
  {status: 200, items: 1, usage: {input_tokens: 0, output_tokens: null},
    body: '{"id":"r13-schema-invalid","model":"controlled-chat","object":"chat.completion","choices":[{"index":0,"message":{"role":"assistant","content":"{"},"finish_reason":"stop"}],"usage":{"prompt_tokens":0}}',
    diagnostic: {
      code: 'ACTQL_E_MODEL_SCHEMA_INVALID', message: 'The Model response did not match the output contract',
    }},
];
