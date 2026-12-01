import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {modelConfiguration, registerCompositionModel} from './fixtures/composed-infer-effect-input.mjs';
import {createHash, type BinaryLike} from 'node:crypto';
import {installModelProviders} from '../adapters/host-node/installed-model.mjs';
import {bindInferOriginalReadRecipe} from '../adapters/host-node/infer-original-installation.mjs';
import {prepareInstalledEffectManagedPlanRun} from '../adapters/host-node/installed-effect-managed-run.mjs';
import {readInstalledModelExecution} from '../adapters/host-node/installed-model.mjs';
import {effectBoundaryFailureData, effectCheckpointTerminalData} from
  './fixtures/packed-infer-preparation-diagnostic.mjs';

type MoonCause = {$tag: number; _0?: MoonCause};
type ReadExecution = Parameters<typeof readInstalledModelExecution>;
type ShapeProfile = {self_cid: string; task: {contract_cid: string}; adapter: {sdk: unknown}; operation: {endpoint: string}};
type ProviderRuntime = Parameters<typeof installModelProviders>[0];
type DemandOptions = Parameters<typeof prepareInstalledEffectManagedPlanRun>[0];

test('Effect baseline failure evidence retains only bounded original callback labels and tags', () => {
  let reads = 0;
  const privateGetter = {get() {reads++; throw new Error('private');}};
  const cause = {$tag: 3, _0: {$tag: 8, _0: {$tag: 1}}};
  Object.defineProperty(cause, 'message', privateGetter);
  const data = effectBoundaryFailureData('effect_start_failed', {
    code: 'MoonBitHostFailure', issueTag: 7, nestedIssueTag: 2, cause,
    ref: 'private', body: 'private', toJSON() {assert.fail('No original serialization');},
  });
  assert.deepEqual(data, {event: 'effect_start_failed', code: 'MoonBitHostFailure',
    issueTag: 7, nestedIssueTag: 2, causeTags: [3, 8, 1]});
  assert(Object.isFrozen(data)); assert(Object.isFrozen(data!.causeTags));
  const accessor = {};
  for (const key of ['code', 'primaryCode', 'issueTag', 'nestedIssueTag', 'cause']) {
    Object.defineProperty(accessor, key, privateGetter);
  }
  assert.deepEqual(effectBoundaryFailureData('effect_start_failed', accessor),
    {event: 'effect_start_failed'});
  const proxy = new Proxy({}, {get() {reads++; throw new Error('private');},
    getOwnPropertyDescriptor() {reads++; throw new Error('private');}});
  assert.deepEqual(effectBoundaryFailureData('effect_start_failed', proxy),
    {event: 'effect_start_failed'});
  assert.deepEqual(effectBoundaryFailureData('effect_settlement_failed', {
    code: 'sha256:' + 'a'.repeat(64), primaryCode: 'x'.repeat(97),
    issueTag: -1, nestedIssueTag: 65536, cause: proxy,
  }), {event: 'effect_settlement_failed'});
  assert.deepEqual(effectBoundaryFailureData('effect_start_failed', {
    code: 'CustomerRecord42', primaryCode: 'PrivateWorkspaceToken42', cause: {$tag: 3},
  }), {event: 'effect_start_failed', causeTags: [3]},
  'Plausible private code labels are omitted while original enum tags remain');
  assert.deepEqual(effectBoundaryFailureData('effect_start_failed', {
    code: 'ForeignInstalledSourceProducer', primaryCode: 'InvalidHostRuntimeResult',
  }), {event: 'effect_start_failed', code: 'ForeignInstalledSourceProducer',
    primaryCode: 'InvalidHostRuntimeResult'});
  assert.equal(effectBoundaryFailureData('unrelated', proxy), undefined);
  let chain: MoonCause | undefined;
  for (let tag = 15; tag >= 0; tag--) chain = {$tag: tag, _0: chain};
  assert.deepEqual(effectBoundaryFailureData('source_resume_failed', {cause: chain})!.causeTags,
    [0, 1, 2, 3, 4, 5, 6, 7]);
  const cycle: MoonCause = {$tag: 4}; cycle._0 = cycle;
  assert.deepEqual(effectBoundaryFailureData('effect_resume_failed', {cause: cycle})!.causeTags, [4]);
  assert.equal(reads, 0);
});

test('Effect capture terminal evidence preserves public failure without waiting or disclosing Run data', () => {
  for (const status of ['failed', 'cancelled', 'needs_reconciliation', 'succeeded']) {
    const data = effectCheckpointTerminalData({status,
      terminal_error: {code: 'ACTQL_E_UNPUBLISHED_RUN', message: 'private'},
      run_id: 'private', input: 'private'});
    assert.deepEqual(data, {status, terminalCode: 'ACTQL_E_UNPUBLISHED_RUN'});
    assert(Object.isFrozen(data));
  }
  for (const status of ['preparing', 'running', 'resuming', 'waiting_checkpoint', 'unknown']) {
    assert.equal(effectCheckpointTerminalData({status}), undefined);
  }
  let reads = 0;
  const state = {status: 'failed', get terminal_error() {reads++; throw new Error('private');}};
  assert.deepEqual(effectCheckpointTerminalData(state), {status: 'failed'});
  assert.deepEqual(effectCheckpointTerminalData({status: 'failed',
    terminal_error: {code: 'PrivateWorkspaceToken42'}}), {status: 'failed'},
  'A plausible caller-selected terminal code is not diagnostic evidence');
  const proxy = new Proxy({}, {getOwnPropertyDescriptor() {reads++; throw new Error('private');}});
  assert.equal(effectCheckpointTerminalData(proxy), undefined);
  assert.equal(reads, 0);
});

// Actual fixture and installed reader; constructor/reservation ports are
// explicit controls, not a compiled ABI, Model grant or provider invocation.
test('packed Salesforce composition retains its original Model materials before the Request read', async () => {
  const base = JSON.parse(readFileSync(new URL(
    '../adapters/host-node/fixtures/two-source/two-source.environment.json', import.meta.url), 'utf8'));
  const model = await modelConfiguration(base);
  const prepared = {}, execution = {}, events: string[] = [];
  const original = model.installation.executionContracts[0];
  const moon = {
    clientProgramSelectedInferStep(actual: unknown) {
      assert.equal(actual, prepared);return 0;
    },
    clientProgramInferModelTaskCid(actual: unknown, step: number) {
      assert.equal(actual, prepared);assert.equal(step, 0);return model.taskCid;
    },
    clientProgramReadInferModelExecution(actual: unknown, step: number, wire: string, cid: string) {
      assert.equal(this, moon);assert.equal(actual, prepared);assert.equal(step, 0);
      assert.equal(wire, original.bodyWire);assert.equal(cid, original.cid);
      assert.deepEqual(events, ['reserve']);events.push('read');
      return {$tag: 1, _0: execution};
    },
  };
  const beforeRead: ReadExecution[4] = (count, wireAt, containers) => {
    assert.equal(count, 1);assert.equal(wireAt(0), original.bodyWire);
    assert.equal(containers, model.installation.executionContracts.length +
      model.installation.dependencyBodies.length);
    events.push('reserve');
  };
  assert.equal(readInstalledModelExecution(moon as ReadExecution[0], prepared, model.installation,
    undefined, beforeRead)!.execution, execution);
  assert.deepEqual(events, ['reserve', 'read']);
  assert(Object.isFrozen(model.installation));
  for (const originals of [model.installation.executionContracts,
    model.installation.dependencyBodies]) {
    assert(Object.isFrozen(originals));
    assert(originals.every(Object.isFrozen));
  }
  assert.throws(() => readInstalledModelExecution(moon as ReadExecution[0], prepared,
    {...model.installation}, undefined, beforeRead), {
    name: 'TypeError', message: 'InstalledModelMaterialOriginalUnavailable',
  });
  assert.deepEqual(events, ['reserve', 'read'], 'Mutable copies never enter either port');
});


// Original fixture -> installed registration -> checked recipe binding ->
// actual strict Effect caller. Native/profile/constructor ports are explicit;
// reaching the demand port is not compiled or physical Runtime acceptance.
test('packed composition physical supplier retains its own read profile before Effect demand', async () => {
  const base = JSON.parse(readFileSync(new URL(
    '../spec/local-check-environment.json', import.meta.url), 'utf8'));
  const model = await modelConfiguration(base), profile = {}, events: string[] = [];
  const runtimeSource = readFileSync(new URL('../adapters/host-node/infer-operation.mjs', import.meta.url));
  const hash = (bytes: BinaryLike) => `sha256:${createHash('sha256').update(bytes).digest('hex')}`;
  let captured!: ShapeProfile, cleanups = 0, sends = 0;
  const prepared = {}, request = {}, graph = {}, occurrence = {}, compiled = {}, definition = {},
    compilation = {}, runDefinition = {identity: undefined, wire: ""}, bounds = {};
  const moon = {
    clientProgramInstallModelProvider(id: string) {assert.equal(id, 'models/composition');return {};},
    clientProgramInferPlanProgramCid(g: unknown) {assert.equal(g, graph);return `sha256:${'1'.repeat(64)}`;},
    clientProgramInferPlanParametersCid(g: unknown) {assert.equal(g, graph);return `sha256:${'2'.repeat(64)}`;},
    clientProgramInferPlanBoundary(g: unknown) {assert.equal(g, graph);return {_3: `sha256:${'3'.repeat(64)}`};},
    clientProgramModelRequestPreflight(start: unknown, cleanup: unknown) {return {start, cleanup};},
    clientProgramModelPhysicalRequestPlan(actual: unknown, ...args: unknown[]) {
      assert.equal(actual, request);assert.deepEqual(args.slice(0, 4), [1000n, 33n, 0n, 500n]);
      events.push('physical-plan');return {$tag: 1, _0: {send: args[4]}};
    },
    clientProgramModelRequestInput(actual: unknown, field: string) {assert.equal(actual, request);assert.equal(field, 'score');return '200';},
    clientProgramModelResponse(actual: unknown, wire: string, selector: string) {
      assert.equal(actual, request);assert.equal(wire, '{"risk":"high"}');
      assert.equal(selector, 'composition-risk-model');return {};
    },
  };
  const control = {readInstalledModelResponseProfile(wire: string, cid: string) {
    captured = JSON.parse(wire);const {self_cid, ...body} = captured;
    assert.equal(self_cid, cid);
    const canonical = (value: unknown): string => Array.isArray(value) ? '[' + value.map(canonical).join(',') + ']'
      : value !== null && typeof value === 'object' ? '{' + Object.keys(value).sort()
        .map(key => JSON.stringify(key) + ':' + canonical((value as Record<string, unknown>)[key])).join(',') + '}' : JSON.stringify(value);
    assert.equal(cid, hash(canonical(body)));events.push('profile');return profile;
  }};
  const register = () => registerCompositionModel(moon, model.taskCid, score => {
    assert.equal(score, 200);sends++;
  }, {installation: model.installation, runtimeSource, publicationControl: control,
    cleanup() {cleanups++;return false;}});
  const entry = register()[0];
  assert.equal(entry.localMock, undefined);
  assert.deepEqual(entry.quantityCapacity, {limits: {tokens: 66n, costUnits: 0n, durationMs: 1000n},
    perAttempt: {tokens: 33n, costUnits: 0n, durationMs: 500n}});
  assert.equal(captured.task.contract_cid, model.taskCid);
  assert.equal(captured.adapter.sdk, null);
  assert.equal(captured.operation.endpoint, JSON.parse(entry.bindingOriginals.configuration.wire).endpoint);
  const providerRuntime: Partial<ProviderRuntime> = moon;
  const selected = installModelProviders(providerRuntime as ProviderRuntime, () => [entry]).get('models/composition')!;
  const recipe = selected.originalReadRecipe!;
  assert.equal(recipe.nodeInstallation.layout.response_profile, profile);
  assert.equal(recipe.nodeInstallation.runtimeArtifactCid, hash(runtimeSource));
  assert.equal(recipe.nodeInstallation.layout.prepared_rows, 2n);
  const native = [11n, 12n, 13n, 14n, 15n, 16n, 9n, 10n, 11n];
  const original = bindInferOriginalReadRecipe(moon, recipe, graph, native, [15n, 16n]);
  assert.equal(original.nodeInstallation.layout.retained_bytes, (recipe.nodeInstallation.layout.retained_bytes as bigint) + 13n);
  assert.equal(original.modelRetainedBytes, recipe.modelRetainedBytes + 15n);
  assert.equal(original.nodeInstallation.layout.response_profile, profile);
  assert.throws(() => bindInferOriginalReadRecipe(moon, {...recipe}, graph, native, [15n, 16n]),
    {code: 'InferOriginalReadRecipeUnavailable'});
  const facts = Object.freeze({prepared, identity: request, compilation, definition, allowed: {},
    queryTimePreparation: undefined, modelCompiled: compiled, runDefinition});
  const demandBoundary = new Error('OriginalDemandBoundary');
  const runtime: object = moon;
  const publicationControl: Partial<NonNullable<DemandOptions['publicationControl']>> = {
    prepareCheckedClientNodeEffectModelDemand(...args) {
      assert.deepEqual(args, [prepared, compiled, compilation, runDefinition, occurrence, graph, bounds, original]);
      events.push('demand');throw demandBoundary;
    },
  };
  const options = {runs: new WeakMap(), liveRuns: new Set(), runtime: runtime as DemandOptions['runtime'], manager: {},
    prepared, request, requestInput: {}, selection: {}, facts, inputs: {}, sourceProfile: undefined,
    model: Object.freeze({kind: 'installed-model', compiled, definition, occurrence, graph}),
    modelSelection: {occurrence, graph, provider: undefined, selectedBounds: bounds, originalReadInstallation: original},
    publicationControl: publicationControl as NonNullable<DemandOptions['publicationControl']>,
    assertCurrent() {}, checked() {assert.fail('no native Result is synthesized by this boundary');}};
  assert.throws(() => prepareInstalledEffectManagedPlanRun({...options,
    runs: new WeakMap(), liveRuns: new Set(), modelSelection: {occurrence, graph, provider: undefined, selectedBounds: bounds}} as DemandOptions),
  {code: 'InstalledEffectModelRuntimeUnavailable'});
  assert.deepEqual(events, ['profile']);
  assert.throws(() => prepareInstalledEffectManagedPlanRun(options as DemandOptions), error => error === demandBoundary);
  assert.throws(() => prepareInstalledEffectManagedPlanRun(options as DemandOptions), error => error === demandBoundary);
  assert.deepEqual(events, ['profile', 'demand'], 'Failed same Run cannot select a second demand');
  assert.equal(sends, 0);
  const preflight = entry.physicalPreflight(request);
  assert.equal(sends, 0);assert.equal(preflight.cleanup(), false);assert.equal(cleanups, 1);
  const physical = preflight.start();assert.equal(sends, 0);
  physical._1.send();assert.equal(sends, 1);
});

test('packed Model recovery diagnostics retain bounded labels without original custody or exception data', () => {
  const source = readFileSync(new URL('./test-packed-salesforce-source.mjs', import.meta.url), 'utf8');
  const start = source.indexOf("  if (name === 'model_resume_failed' || name === 'model_recovery_failed') {");
  const end = source.indexOf("  if (optionalKind && name === 'acquisition_completed') {", start);
  assert(start > 0 && end > start);
  const observe = new Function('name', 'detail', 'resumeFailures', source.slice(start, end));
  const failures: {name: string; code?: string}[] = [];
  const cause = {toJSON() {assert.fail('No original exception serialization');}};
  observe('model_resume_failed', {code: 'InstalledHostPreparationChanged',
    scopeCid: 'private', ref: {run: 'private'}, cause}, failures);
  observe('model_recovery_failed', {code: 'sha256:' + 'a'.repeat(64), cause}, failures);
  assert.deepEqual(failures, [{name: 'model_resume_failed', code: 'InstalledHostPreparationChanged'},
    {name: 'model_recovery_failed'}]);
  const getter = {get code(): never {return assert.fail('No exception getter');}};
  observe('model_resume_failed', getter, failures);
  for (let index = 0; index < 30; index++) observe('model_recovery_failed', {code: 'OriginalRefusal'}, failures);
  assert.equal(failures.length, 16);
  assert.deepEqual(Object.keys(failures[0]).sort(), ['code', 'name']);
  assert.equal(JSON.stringify(failures).includes('private'), false);
});
