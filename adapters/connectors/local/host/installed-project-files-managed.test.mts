import assert from 'node:assert/strict';
import test from 'node:test';
import {createHash} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {parse, type Identifier, type FunctionDeclaration} from 'acorn';
import {canonicalJson} from '../../../../packages/sdk/host-port.mjs';
import {checked} from '../../../host-common/runtime-result.mjs';
import {runtimeOptionalField} from '../../../host-common/compiler-binding.generated.mjs';
import {AcquisitionOpenError} from '../../../host-common/acquisition-outcome.mjs';
import {defaultFileMediaType as mime} from '../../../host-common/file-media-type.mjs';
import {createInstalledRowSource} from '../../../host-node/installed-row-source.mjs';
import type {installPreparedProjectLocalFiles} from './installed-project-files.mjs';
import {physicalReadChild} from '../site/root-filesystem.mjs';

// Exact Local installer with explicit original Host/Core ports. No test here
// issues a real Resource admission, Native filesystem or public Run.
type Install = typeof installPreparedProjectLocalFiles;
type Profile = Awaited<ReturnType<Install>>;
type PrepareRun = Parameters<NonNullable<Parameters<Install>[0]['prepareManagedRun']>>[0];
type SourceOptions = Parameters<typeof createInstalledRowSource>[0];
type ReadFacts = Parameters<NonNullable<SourceOptions['prepareSourceRead']>>[0];
type ReadOptions = {
  prepareSourceRead(facts: Omit<ReadFacts, 'requirement'>): unknown;
  closeSourceRead(read: Parameters<NonNullable<SourceOptions['closeSourceRead']>>[0]): Promise<unknown>;
};
type Occurrence = ReadFacts['occurrence'];
type OriginalUnknown = AcquisitionOpenError & {recovery: {cleanupPending(): boolean; cleanup(): Promise<boolean>}};
type Scenario = {pendingClose?: boolean; currentAfterRead?: boolean; closeGate?: Promise<void>; expectedInvocation?: unknown};
type RowScenario = {pending?: boolean; empty?: boolean; readFailure?: 'owned' | 'unowned' | 'getter';
  recoveryGate?: Promise<void>; accountFailureAfterClose?: boolean};

const moduleUrl = new URL('./installed-project-files.mjs', import.meta.url);
const source = await readFile(moduleUrl, 'utf8');
const ast = parse(source, {ecmaVersion: 'latest', sourceType: 'module'});
const selected = new Set(['fail', 'canonical', 'cid', 'positive', 'text',
  'acknowledged', 'installPreparedProjectLocalFiles']);
const statements = ast.body.flatMap(node => {
  const value = node.type === 'ExportNamedDeclaration' ? node.declaration : node;
  const names = value?.type === 'VariableDeclaration'
    ? value.declarations.map(item => (item.id as Identifier).name) : [(value as FunctionDeclaration | undefined)?.id?.name];
  if (!names.some(name => selected.has(name!))) return [];
  names.forEach(name => assert(selected.delete(name!), name));
  return [source.slice(value!.start, value!.end)];
});
assert.equal(selected.size, 0);
const factory = new Function('createHash', 'canonicalJson', 'checked', 'runtimeOptionalField',
  'readFile', 'moduleUrl', 'createInstalledRowSource', 'rowSourceCheckEnvironment',
  'composeInstalledCheckEnvironment', 'retainInstalledHostInitializationFailure',
  'AcquisitionOpenError', 'openLocalFileRoot', 'mime', 'physicalReadChild',
  statements.join('\n').replaceAll('import.meta.url', 'moduleUrl') + '\nreturn installPreparedProjectLocalFiles;');
const ok = <T = undefined,>(value?: T) => ({$tag: 1, _0: value});

async function fixture({pendingClose = false, currentAfterRead = true, closeGate, expectedInvocation}: Scenario = {}) {
  const prepared = {}, request = {}, managed = {}, declaration = {}, admission = {}, oldOriginal = {};
  const calls: string[] = [], scopeCid = 'sha256:' + 'a'.repeat(64), contextCid = 'sha256:' + 'b'.repeat(64);
  let options: ReadOptions, valid = true, closeAllowed = !pendingClose;
  const entry = {connection: 'local', rootPath: '/not-opened', declaration, scopeCid,
    tables: [], csvTransports: {},
    limits: {maxReadBytes: 4096, maxPages: 4, maxPageBytes: 1024, maxFileBytes: 1024,
      maxPageRows: 4, maxFiles: 8},
    queryAliases: [{name: 'local', resource: 'files'}],
    wire: JSON.stringify({views: [{resource: 'files', source_ref: 'local:files',
      view_cid: 'view', carrier_schema_cid: 'schema'}]})};
  const bundle = {sources: [entry], realizationKey: 'installed-multi-acquired'};
  const moon = {clientProgramLocalFileTimestamp() {}, clientProgramResourceReferenceIssuer: () => ({}),
    clientProgramNodeManagedRunPrepare(value: unknown, owner: unknown) {
      assert.strictEqual(value, oldOriginal); assert.strictEqual(owner, prepared);
      calls.push('legacy-admission'); return ok(admission);
    },
    clientProgramInstalledManagedRunBegin(value: unknown, owner: unknown, intent: unknown) {
      assert.strictEqual(value, admission); assert.strictEqual(owner, prepared);
      assert.strictEqual(intent, request); calls.push('legacy-begin'); return ok(managed);
    },
    clientProgramInstalledManagedRunCheck: () => ok(),
    clientProgramInstalledSourceReadRetire() {calls.push('core-read-retire'); return ok();},
  };
  const newRaw = () => {
    const raw = {retainChild() {assert.fail('No Native constructor selected');},
      close() {assert.strictEqual(this, raw); calls.push('same-raw-close');
        return closeGate === undefined ? {pending: !closeAllowed} : closeGate.then(() => ({pending: !closeAllowed}));}};
    return raw;
  };
  const sourceManaged = {assertCurrent() {if (!valid) throw new Error('OriginalProjectSourceChanged');},
    prepareRun() {calls.push('legacy-root'); return oldOriginal;},
    prepareRead(owner: unknown, selected: unknown, parent: unknown, occurrence: Occurrence, intent: unknown) {
      assert.strictEqual(owner, prepared); assert.strictEqual(selected, declaration);
      assert.strictEqual(parent, managed); assert.strictEqual(intent, request);
      assert.equal(occurrence.stage, 0);
      assert.equal(occurrence.input, occurrence.task);
      assert.equal(occurrence.computeTask ?? occurrence.task, 0);
      assert(occurrence.task < 2);
      calls.push('same-native-parent'); valid = currentAfterRead; return newRaw();
    }};
  let profile: Profile;
  const install = factory(createHash, canonicalJson, checked, runtimeOptionalField, readFile, moduleUrl,
    async (value: ReadOptions) => {options = value; return {connectorBindings: [], admitsSource: () => true};}, () => ({wire: '{}'}),
    () => '{}', async (cause: unknown) => cause, AcquisitionOpenError,
    () => assert.fail('No Native constructor selected'), mime, physicalReadChild);
  profile = await install({moon, preparation: {originalsForRuntime: () => bundle}, sourceManaged,
    baseEnvironmentWire: '{}', authorizationFor: async () => ({context: {contextCid}, assertAccountCurrent() {}}),
    prepareManagedRun({preparedProgram: owner, requestIdentity: intent, sourceProfile: originalProfile, prepareInvocation: invocation}: PrepareRun) {
      assert.strictEqual(owner, prepared); assert.strictEqual(intent, request);
      assert.strictEqual(originalProfile, profile); assert.strictEqual(invocation, expectedInvocation); calls.push('same-host-parent'); return managed;
    }});
  return {profile, prepared, request, managed, declaration, calls, get options() {return options;},
    allowClose() {closeAllowed = true;}, prepareRead(originalRead = {}, occurrence: Occurrence = {stage: 0, input: 0, task: 0}) {
      return options.prepareSourceRead({checkedOwner: prepared, effectful: false, declaration,
        occurrence, managedRun: managed, originalRead, requestIdentity: request});
    }};
}

test('ordinary Local Files delegates to the same Host Run without creating another Root or admission', async () => {
  const f = await fixture();
  f.profile.prepareManagedRun({preparedProgram: f.prepared, requestIdentity: f.request});
  assert.deepEqual(f.calls, ['same-host-parent']);
});

test('Local Files returns its same retained Host Run to the original submission caller', async () => {
  const f = await fixture();
  assert.strictEqual(f.profile.prepareManagedRun({preparedProgram: f.prepared, requestIdentity: f.request}), f.managed);
  assert.strictEqual(f.profile.prepareManagedRun({preparedProgram: f.prepared, requestIdentity: f.request}), f.managed);
  assert.deepEqual(f.calls, ['same-host-parent', 'same-host-parent']);
});

test('Local planned read keeps the same Core tuple and closes only its original external child', async () => {
  const f = await fixture(); f.profile.prepareManagedRun({preparedProgram: f.prepared, requestIdentity: f.request});
  const original = {};
  assert.strictEqual(f.prepareRead(original), original);
  assert.throws(() => f.prepareRead(original), {code: 'LocalFilesSourcePreparationMismatch'});
  assert.deepEqual(await f.options.closeSourceRead(original), {pending: false});
  assert.deepEqual(await f.options.closeSourceRead(original), {pending: false});
  await f.profile.close();
  assert.deepEqual(f.calls, ['same-host-parent', 'same-native-parent', 'same-raw-close']);
});

test('Local planned second input keeps its distinct Source slot in the same Unit and parent', async () => {
  const f = await fixture(); f.profile.prepareManagedRun({preparedProgram: f.prepared, requestIdentity: f.request});
  const first = {}, second = {};
  const firstTuple = {stage: 0, input: 0, task: 0, computeTask: 0};
  const secondTuple = {stage: 0, input: 1, task: 1, computeTask: 0};
  assert.strictEqual(f.prepareRead(first, firstTuple), first);
  assert.strictEqual(f.prepareRead(second, secondTuple), second);
  assert.throws(() => f.prepareRead({}, secondTuple), {code: 'LocalFilesSourcePreparationMismatch'});
  assert.deepEqual(await f.options.closeSourceRead(first), {pending: false});
  assert.deepEqual(await f.options.closeSourceRead(second), {pending: false});
  await f.profile.close();
  assert.equal(f.calls.filter(value => value === 'same-native-parent').length, 2);
  assert.equal(f.calls.filter(value => value === 'same-raw-close').length, 2);
});

test('Local planned Source refuses swapped coordinates and foreign request or declaration before a new child', async () => {
  const f = await fixture(); f.profile.prepareManagedRun({preparedProgram: f.prepared, requestIdentity: f.request});
  const facts = {checkedOwner: f.prepared, effectful: false, declaration: f.declaration,
    occurrence: {stage: 0, input: 1, task: 1, computeTask: 0}, managedRun: f.managed,
    originalRead: {}, requestIdentity: f.request};
  assert.throws(() => f.options.prepareSourceRead({...facts, requestIdentity: {}}),
    {code: 'LocalFilesSourcePreparationMismatch'});
  assert.throws(() => f.options.prepareSourceRead({...facts, declaration: {}}),
    {code: 'LocalFilesSourcePreparationMismatch'});
  assert.throws(() => f.options.prepareSourceRead({...facts, occurrence: {...facts.occurrence, task: 0}}));
  assert.throws(() => f.options.prepareSourceRead({...facts, occurrence: {...facts.occurrence, computeTask: 1}}));
  assert.strictEqual(f.options.prepareSourceRead(facts), facts.originalRead);
  assert.deepEqual(await f.options.closeSourceRead(facts.originalRead), {pending: false});
  await f.profile.close();
  assert.equal(f.calls.filter(value => value === 'same-native-parent').length, 1);
});

test('Local planned read keeps pending cleanup and never acknowledges or reopens its consumed occurrence', async () => {
  const f = await fixture({pendingClose: true}); f.profile.prepareManagedRun({preparedProgram: f.prepared, requestIdentity: f.request});
  const original = f.prepareRead();
  await assert.rejects(f.options.closeSourceRead(original), {code: 'LocalFileCleanupPending'});
  assert.throws(() => f.prepareRead(), {code: 'LocalFilesSourcePreparationMismatch'});
  f.allowClose();
  assert.deepEqual(await f.options.closeSourceRead(original), {pending: false});
  await f.profile.close();
  assert.equal(f.calls.filter(value => value === 'same-native-parent').length, 1);
  assert.equal(f.calls.filter(value => value === 'core-read-retire').length, 0);
});

test('Local partial read retains original cleanup before a post-acquisition current refusal', async () => {
  const f = await fixture({currentAfterRead: false}); f.profile.prepareManagedRun({preparedProgram: f.prepared, requestIdentity: f.request});
  assert.throws(() => f.prepareRead(), /OriginalProjectSourceChanged/u);
  await f.profile.close();
  assert.deepEqual(f.calls, ['same-host-parent', 'same-native-parent', 'same-raw-close', 'core-read-retire']);
});

test('Local concurrent closes await the same original external cleanup without releasing twice', async () => {
  let release: () => void;
  const closeGate = new Promise<void>(resolve => {release = resolve;});
  const f = await fixture({closeGate}); f.profile.prepareManagedRun({preparedProgram: f.prepared, requestIdentity: f.request});
  const original = f.prepareRead();
  const first = f.options.closeSourceRead(original), second = f.options.closeSourceRead(original);
  release!();
  assert.deepEqual(await Promise.all([first, second]), [{pending: false}, {pending: false}]);
  assert.equal(f.calls.filter(value => value === 'same-raw-close').length, 1);
  await f.profile.close();
});

// Actual shared Source and RowRun consumer, with explicit nominal Core ports.
// This checks routing/retirement; it does not issue a Ledger or file authority.
async function rowFixture({pending = false, empty = true, readFailure, recoveryGate, accountFailureAfterClose = false}: RowScenario = {}) {
  const owner = {}, request = {}, parent = {}, declaration = {}, originalRead = {}, requirement = {};
  const acquisition = {}, capacity = {}, ledger = {}, row = {}, captured = {}, source = {}, identity = {};
  const calls: string[] = [], occurrence = {stage: 0, input: 0, task: 0};
  let closeAllowed = !pending;
  const originalRecovery = {
    async cleanup() {assert.strictEqual(this, originalRecovery); calls.push('original-native-recovery');
      if (recoveryGate !== undefined) await recoveryGate; return closeAllowed;},
    cleanupPending() {assert.strictEqual(this, originalRecovery); return !closeAllowed;},
    close() {assert.fail('No substitute close request');},
  };
  if (readFailure === 'getter') Object.defineProperty(originalRecovery, 'cleanup', {
    get() {calls.push('original-recovery-getter'); throw new Error('OriginalRecoveryGetterFailed');},
  });
  const originalFailure = new AcquisitionOpenError(new Error('OriginalNativeUnknown'), 'unknown',
    readFailure === 'unowned' ? undefined : originalRecovery);
  const accountFailure = new AcquisitionOpenError(new Error('OriginalAccountUnknown'), 'unknown');
  const moon = {
    clientProgramInstalledManagedRunCheck: () => ok(),
    clientProgramDirectSourceCoordinates(checked: unknown) {
      assert.strictEqual(checked, owner); return ok([[0, 0, 0, 0]]);
    },
    clientProgramInstalledManagedSourceOccurrence(run: unknown, checked: unknown, intent: unknown, task: number) {
      assert.strictEqual(run, parent); assert.strictEqual(checked, owner);
      assert.strictEqual(intent, request); assert.equal(task, occurrence.task);
      return ok({_0: occurrence.stage, _1: occurrence.input, _2: occurrence.task});
    },
    clientProgramInstalledManagedSourceInputKind(run: unknown, checked: unknown, intent: unknown) {
      assert.strictEqual(run, parent); assert.strictEqual(checked, owner);
      assert.strictEqual(intent, request); return ok('query');
    },
    clientProgramInstalledManagedCaptureSourceRead(run: unknown, checked: unknown, intent: unknown, selected: unknown, index: number) {
      assert.deepEqual([run, checked, intent, selected, index], [parent, owner, request, declaration, 0]);
      calls.push('same-plan-tuple'); return ok({_0: originalRead, _1: requirement, _2: acquisition, _3: capacity});
    },
    clientProgramInstalledSourceReadCheckCurrent: () => assert.fail('Bind already checks the same current boundary'),
    clientProgramInstalledSourceReadBindProgram(read: unknown, checked: unknown) {
      assert.strictEqual(read, originalRead); assert.strictEqual(checked, owner); calls.push('bind-original'); return ok();
    },
    clientProgramInstalledSourceReadBindEffectProgram: () => assert.fail('No Effect'),
    clientProgramInstalledSourceReadAttachAcquisition: () => assert.fail('No second acquisition'),
    clientProgramQueryRequirementSourceEvidenceFacts: () => ok(['local:files', 'source', 'schema', 'policy', 'class', 'view']),
    clientProgramRowSourceTarget: () => ok(['files', 'path']),
    clientProgramQueryRequirementCid: () => 'requirement',
    clientProgramQueryRequirementInputContractCid: () => 'input',
    clientProgramQueryRequirementOutputContractCid: () => 'output',
    clientProgramInstalledRowCaptureCapacity: () => assert.fail('No repeated capacity construction'),
    clientProgramRowSourceColumns: () => ['path'],
    clientProgramInstalledSourceReadCheckLedger(read: unknown, actual: unknown) {
      assert.strictEqual(read, originalRead); assert.strictEqual(actual, ledger); return ok();
    },
    clientProgramInstalledSourceReadStartRows: () => ok(row),
    clientProgramRowSourceRequestWire: () => ok('{}'),
    clientProgramRowSourceBegin: () => ok(),
    clientProgramRowSourceIsListing: () => true,
    clientProgramRowSourceListingComplete: () => empty,
    clientProgramRowSourceFinish() {calls.push('finish-row'); return ok();},
    clientProgramRowSourceAttempt: () => ({}),
    clientProgramRowSourceCaptureBegin: () => ok(),
    clientProgramRowSourceCaptureAdvance: () => ok({_0: true}),
    clientProgramRowSourceCapture: () => ok(captured),
    clientProgramRowSourceCaptureSource: () => ok(source),
    clientProgramCapturedTaskSourceMatches: () => true,
    clientProgramIdentifyRowCaptureSourceRelation(selected: unknown, output: unknown) {
      assert.strictEqual(selected, source); assert.strictEqual(output, captured); return ok(identity);
    },
    clientProgramIssueCapturedTaskSourceLogical(checked: unknown, selected: unknown, original: unknown, plan: unknown, task: number) {
      assert.strictEqual(checked, owner); assert.strictEqual(selected, source);
      assert.strictEqual(original, identity); assert.strictEqual(plan, requirement); assert.equal(task, 0);
      return ok({});
    },
    clientProgramRowSourceCloseAccounted() {calls.push('close-row'); return ok();},
    clientProgramRowSourceCaptureCleanup: () => ok(true),
    clientProgramInstalledSourceReadRetire(read: unknown) {
      assert.strictEqual(read, originalRead); assert(closeAllowed); calls.push('retire-core'); return ok();
    },
    clientProgramRowSourceCaptureCleanupAdvance: () => ok(true),
  };
  const adapter = await createInstalledRowSource({moon: moon as unknown as SourceOptions['moon'], declaration,
    declared: {views: [{resource: 'files', source_ref: 'local:files'}]} as unknown as SourceOptions['declared'],
    environmentWire: '{}', connectorId: 'local', connectorRegistration: 'local', connectorRevision: 'local/0.1',
    bindingCid: 'sha256:' + 'c'.repeat(64), site: {connection: 'local', close() {},
      issueReadGrant() {assert.fail('No native credential grant');}},
    authorization: {context: {}, authorize: async () => {
      if (accountFailureAfterClose && calls.includes('close-native')) throw accountFailure;
      return {action: 'dispatch'} as Awaited<ReturnType<SourceOptions['authorization']['authorize']>>;
    }},
    readOperation: 'read', physicalTarget: () => ({root: '/not-opened'}),
    limits: {maxPages: 2, maxPageBytes: 1024, maxPageRows: 4, maxCaptureRows: 4},
    prepareSourceRead(facts) {
      assert.strictEqual(facts.managedRun, parent); assert.strictEqual(facts.originalRead, originalRead);
      assert.strictEqual(facts.requirement, requirement); calls.push('retain-native'); return originalRead;
    },
    async closeSourceRead(read) {
      assert.strictEqual(read, originalRead); calls.push('close-native'); return {pending: !closeAllowed};
    },
    async readPages() {calls.push('read-native'); if (readFailure !== undefined) throw originalFailure;},
  });
  const prepared = await adapter.prepare({preparedProgram: owner, requestIdentity: request, managedRun: parent, occurrence} as Parameters<typeof adapter.prepare>[0]);
  return {calls, capacity, adapter, prepared, originalRecovery, originalFailure, accountFailure, allowClose() {closeAllowed = true;},
    open: () => adapter.openCapture!({preparedProgram: owner, preparedSource: prepared, ledger, occurrence})};
}

test('shared native Source uses its retained Plan tuple and closes empty listing control before completion', async () => {
  const f = await rowFixture();
  assert.strictEqual(f.adapter.ledgerCapacity(f.prepared).capacity, f.capacity);
  const capture = await f.open();
  assert.deepEqual(f.calls, ['same-plan-tuple', 'retain-native', 'bind-original', 'close-native', 'finish-row']);
  capture.close();
  assert.deepEqual(f.calls.slice(-2), ['close-row', 'retire-core']);
});

test('shared native Source never retires Core rows before original external cleanup acknowledgment', async () => {
  const f = await rowFixture({pending: true});
  let failure: OriginalUnknown | undefined;
  await assert.rejects(f.open(), error => {failure = error as OriginalUnknown; return (error as OriginalUnknown).outcome === 'unknown';});
  assert.equal(f.calls.includes('close-row'), false);
  assert.equal(f.calls.filter(value => value === 'close-native').length, 1);
  assert.equal(failure!.recovery.cleanupPending(), true);
  f.allowClose(); assert.equal(await failure!.recovery.cleanup(), true);
  assert.equal(failure!.recovery.cleanupPending(), false);
  assert.deepEqual(f.calls.slice(-3), ['close-native', 'close-row', 'retire-core']);
});

test('shared native Source closes its actual selected read before completing a nonempty capture', async () => {
  const f = await rowFixture({empty: false});
  const capture = await f.open();
  assert.deepEqual(f.calls, ['same-plan-tuple', 'retain-native', 'bind-original',
    'read-native', 'close-native', 'finish-row']);
  capture.close();
  assert.deepEqual(f.calls.slice(-2), ['close-row', 'retire-core']);
});

test('shared native Source retains its original unknown recovery without an automatic second close', async () => {
  const f = await rowFixture({empty: false, pending: true, readFailure: 'owned'});
  let failure: OriginalUnknown | undefined;
  await assert.rejects(f.open(), error => {failure = error as OriginalUnknown; return (error as OriginalUnknown).outcome === 'unknown';});
  assert.equal(f.calls.includes('close-native'), false);
  assert.equal(f.calls.includes('original-native-recovery'), false);
  assert.equal(f.calls.includes('close-row'), false);
  // The existing RowRun owner must retain original methods and receiver,
  // rather than discover replacement callbacks during a later cleanup.
  f.originalRecovery.cleanup = f.originalRecovery.cleanupPending = () => assert.fail('No replacement recovery');
  assert.equal(await failure!.recovery.cleanup(), false);
  assert.equal(failure!.recovery.cleanupPending(), true);
  assert.equal(f.calls.includes('close-row'), false);
  f.allowClose();
  assert.equal(await failure!.recovery.cleanup(), true);
  assert.equal(await failure!.recovery.cleanup(), true);
  assert.equal(failure!.recovery.cleanupPending(), false);
  assert.deepEqual(f.calls.slice(-3), ['original-native-recovery', 'close-row', 'retire-core']);
  assert.equal(f.calls.filter(value => value === 'original-native-recovery').length, 2);
});

test('shared native Source preserves an unknown without a recovery instead of inferring stop from another close', async () => {
  const f = await rowFixture({empty: false, readFailure: 'unowned'});
  let failure: OriginalUnknown | undefined;
  await assert.rejects(f.open(), error => {failure = error as OriginalUnknown; return (error as OriginalUnknown).outcome === 'unknown';});
  assert.equal(f.calls.includes('close-native'), false);
  assert.equal(await failure!.recovery.cleanup(), false);
  assert.equal(failure!.recovery.cleanupPending(), true);
  assert.equal(f.calls.includes('close-row'), false);
});

test('shared native Source retains uncertain cleanup when original recovery method capture throws', async () => {
  const f = await rowFixture({empty: false, readFailure: 'getter'});
  let failure: OriginalUnknown | undefined;
  await assert.rejects(f.open(), error => {failure = error as OriginalUnknown; return (error as OriginalUnknown).outcome === 'unknown';});
  assert.equal(await failure!.recovery.cleanup(), false);
  assert.equal(failure!.recovery.cleanupPending(), true);
  assert.equal(f.calls.filter(value => value === 'original-recovery-getter').length, 1);
  assert.equal(f.calls.includes('close-native'), false);
  assert.equal(f.calls.includes('close-row'), false);
});

test('shared native Source concurrent recovery awaits one original operation before one Core close', async () => {
  let release: () => void;
  const recoveryGate = new Promise<void>(resolve => {release = resolve;});
  const f = await rowFixture({empty: false, pending: true, readFailure: 'owned', recoveryGate});
  let failure: OriginalUnknown | undefined;
  await assert.rejects(f.open(), error => {failure = error as OriginalUnknown; return (error as OriginalUnknown).outcome === 'unknown';});
  f.allowClose();
  const first = failure!.recovery.cleanup(), second = failure!.recovery.cleanup();
  release!();
  assert.deepEqual(await Promise.all([first, second]), [true, true]);
  assert.equal(f.calls.filter(value => value === 'original-native-recovery').length, 1);
  assert.equal(f.calls.filter(value => value === 'close-row').length, 1);
  assert.equal(failure!.recovery.cleanupPending(), false);
});

test('shared native Source keeps post-close Account uncertainty separate from native recovery', async () => {
  const f = await rowFixture({accountFailureAfterClose: true});
  let failure: OriginalUnknown | undefined;
  await assert.rejects(f.open(), error => {failure = error as OriginalUnknown; return (error as OriginalUnknown).outcome === 'unknown';});
  assert.equal(f.calls.includes('close-row'), true);
  assert.equal(f.calls.includes('retire-core'), true);
  assert.equal(f.calls.includes('original-native-recovery'), false);
  assert.strictEqual(failure, f.accountFailure);
});

test('timed original Local wrapper forwards the same Host invocation constructor without invoking it',async()=>{
  const original=()=>assert.fail('Local must not invoke the Host constructor');
  const f=await fixture({expectedInvocation:original});f.profile.prepareManagedRun({preparedProgram:f.prepared,requestIdentity:f.request,prepareInvocation:original});
  assert.deepEqual(f.calls,['same-host-parent']);await f.profile.close();
});

// Actual Local installation and shared RowSource preparation, with explicit
// nominal Core/Host ports. No file, Ledger, Resource or public Run is opened.
async function effectSourceFixture({pending = false, changedAfterRead = false} = {}) {
  const owner = {}, request = {}, parent = {}, declaration = {}, read = {};
  const requirement = {}, acquisition = {}, capacity = {}, calls: string[] = [];
  const occurrence = Object.freeze({stage: 0, input: 0, task: 0});
  let valid = true, closeAllowed = !pending;
  const scopeCid = 'sha256:' + 'a'.repeat(64), contextCid = 'sha256:' + 'b'.repeat(64);
  const declared = {views: [{resource: 'files', source_ref: 'local:files',
    view_cid: 'view', carrier_schema_cid: 'schema'}]};
  const entry = {connection: 'local', connectorId: 'local', rootPath: '/not-opened', declaration, scopeCid,
    tables: [], csvTransports: {},
    limits: {maxReadBytes: 4096, maxPages: 4, maxPageBytes: 1024, maxFileBytes: 1024,
      maxPageRows: 4, maxFiles: 8}, queryAliases: [{name: 'local', resource: 'files'}],
    wire: JSON.stringify(declared)};
  const bundle = {sources: [entry], realizationKey: 'installed-multi-acquired'};
  const raw = {retainChild() {assert.fail('No native filesystem selected');},
    close() {assert.strictEqual(this, raw); calls.push('same-raw-close'); return {pending: !closeAllowed};}};
  const moon = {
    clientProgramLocalFileTimestamp() {}, clientProgramResourceReferenceIssuer: () => ({}),
    clientProgramInstalledManagedRunCheck: () => assert.fail('Effect must not select the Pure Run check'),
    clientProgramInstalledKeyedSourceReadCheckCurrent: () => assert.fail('No keyed read'),
    clientProgramInstalledKeyedSourceReadAcquisition: () => assert.fail('No keyed read'),
    clientProgramInstalledKeyedSourceReadRetire: () => assert.fail('No keyed read'),
    clientProgramInstalledSourceReadCheckCurrent: () => assert.fail('No repeated current before binding'),
    clientProgramInstalledSourceReadBindProgram: () => assert.fail('No Pure input'),
    clientProgramInstalledSourceReadAttachAcquisition: () => assert.fail('No replacement acquisition'),
    clientProgramEffectDirectSourceCoordinates(checkedOwner: unknown) {
      assert.strictEqual(checkedOwner, owner); return ok([[0, 0, 0, 0]]);
    },
    clientProgramInstalledEffectManagedSourceOccurrence(run: unknown, checkedOwner: unknown, intent: unknown, task: number) {
      assert.strictEqual(run, parent); assert.strictEqual(checkedOwner, owner);
      if (intent !== request) throw new Error('OriginalEffectRequestMismatch');
      assert.equal(task, occurrence.task);
      return ok({_0: occurrence.stage, _1: occurrence.input, _2: occurrence.task});
    },
    clientProgramInstalledEffectManagedSourceInputKind(run: unknown, checkedOwner: unknown, intent: unknown, index: number) {
      assert.strictEqual(run, parent); assert.strictEqual(checkedOwner, owner);
      assert.strictEqual(intent, request); assert.equal(index, 0); return ok('query');
    },
    clientProgramInstalledEffectManagedRunCheck(run: unknown, checkedOwner: unknown, intent: unknown) {
      assert.strictEqual(run, parent); assert.strictEqual(checkedOwner, owner);
      if (intent !== request) throw new Error('OriginalEffectRequestMismatch');
      calls.push('effect-current'); return ok();
    },
    clientProgramInstalledEffectManagedSourceRead(run: unknown, selected: unknown, index: number) {
      assert.strictEqual(run, parent); assert.strictEqual(selected, declaration); assert.equal(index, 0);
      calls.push('same-plan-read'); return ok({_0: read, _1: requirement, _2: acquisition, _3: capacity});
    },
    clientProgramInstalledSourceReadBindEffectProgram(original: unknown, checkedOwner: unknown) {
      assert.strictEqual(original, read); assert.strictEqual(checkedOwner, owner); return ok();
    },
    clientProgramQueryRequirementSourceEvidenceFacts: () => ok(['local:files', 'source', 'schema', 'policy', 'class', 'view']),
    clientProgramRowSourceTarget: () => ok(['files', 'path']),
    clientProgramQueryRequirementCid: () => 'requirement',
    clientProgramQueryRequirementInputContractCid: () => 'input',
    clientProgramQueryRequirementOutputContractCid: () => 'output',
    clientProgramInstalledSourceReadRetire(original: unknown) {assert.strictEqual(original, read); calls.push('core-read-retire'); return ok();},
  };
  const sourceManaged = {assertCurrent() {if (!valid) throw new Error('OriginalProjectSourceChanged');},
    prepareRead(checkedOwner: unknown, selected: unknown, run: unknown, occurrence: Occurrence) {
      assert.strictEqual(checkedOwner, owner); assert.strictEqual(selected, declaration);
      assert.strictEqual(run, parent); assert.deepEqual(occurrence, {stage: 0, input: 0, task: 0});
      calls.push('same-host-read'); valid = !changedAfterRead; return raw;
    }};
  const install = factory(createHash, canonicalJson, checked, runtimeOptionalField, readFile, moduleUrl,
    createInstalledRowSource, () => ({wire: '{}'}), () => '{}', async (cause: unknown) => cause,
    AcquisitionOpenError, () => assert.fail('No native filesystem selected'), mime, physicalReadChild);
  const profile: Profile = await install({moon, preparation: {originalsForRuntime: () => bundle}, sourceManaged,
    baseEnvironmentWire: '{}', authorizationFor: async () => ({context: {contextCid}, assertAccountCurrent() {},
      authorize: async () => ({action: 'dispatch'})}),
    prepareManagedRun: () => assert.fail('Already adopted Effect must not issue a Pure Run')});
  const prepare = (intent = request, managedRun = parent) => profile.sources[0].prepare({
    preparedEffect: owner, requestIdentity: intent, managedRun, occurrence} as Parameters<Profile['sources'][number]['prepare']>[0]);
  return {profile, calls, prepare, allowClose() {closeAllowed = true;}};
}

test('Local Effect Source consumes its same adopted Host Run and original read without a second admission', async () => {
  const f = await effectSourceFixture();
  const selected = await f.prepare();
  assert.equal((selected as {readTuple: {resource: string}}).readTuple.resource, 'files');
  assert.deepEqual(f.calls, ['effect-current', 'same-plan-read', 'same-host-read', 'effect-current']);
  await f.profile.close();
  assert.deepEqual(f.calls.slice(-2), ['same-raw-close', 'core-read-retire']);
});

test('Local Effect Source rejects a foreign Request before acquiring a native child', async () => {
  const f = await effectSourceFixture();
  await assert.rejects(f.prepare({}), /OriginalEffectRequestMismatch/u);
  assert.deepEqual(f.calls, []);
  await f.prepare();
  // An existing local provenance record must not replace a supplied foreign
  // tuple with its original, thereby hiding the mismatch from Core.
  await assert.rejects(f.prepare({}), {code: 'LocalFilesSourcePreparationMismatch'});
  assert.equal(f.calls.filter(value => value === 'same-host-read').length, 1);
  await f.profile.close();
});

test('Local Effect Source preserves pending original cleanup and its consumed occurrence', async () => {
  const f = await effectSourceFixture({pending: true});
  await f.prepare();
  await assert.rejects(f.prepare(), {code: 'LocalFilesSourcePreparationMismatch'});
  await assert.rejects(f.profile.close(), {message: 'LocalFilesCleanupPending'});
  assert.equal(f.calls.includes('core-read-retire'), false);
  f.allowClose(); await f.profile.close();
  assert.equal(f.calls.filter(value => value === 'same-host-read').length, 1);
  assert.deepEqual(f.calls.slice(-2), ['same-raw-close', 'core-read-retire']);
});

test('Local Effect Source retains its actual child before post-acquisition current refusal', async () => {
  const f = await effectSourceFixture({changedAfterRead: true});
  await assert.rejects(f.prepare(), /OriginalProjectSourceChanged/u);
  assert.equal(f.calls.filter(value => value === 'same-host-read').length, 1);
  await f.profile.close();
  assert.equal(f.calls.filter(value => value === 'same-raw-close').length, 1);
});
