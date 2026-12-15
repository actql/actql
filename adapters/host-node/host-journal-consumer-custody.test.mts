import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {compileFunction} from 'node:vm';
import {parse} from 'acorn';
import type {AnyNode, CallExpression, FunctionDeclaration, Identifier, Property, VariableDeclarator} from 'acorn';
import * as compiledMoon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import type {HostInitializationFlightsRuntime} from './embedded-local.mjs';

const moon = compiledMoon as typeof compiledMoon & HostInitializationFlightsRuntime;

test('checkpoint recovery uses the same UTC instant as the physical wall clock', () => {
  for (const milliseconds of [-8.64e15, -62167219200001, -62167219200000, -1, 0,
    Date.UTC(2000, 1, 29), 253402300799999, 253402300800000, 8.64e15]) {
    const instant = new Date(milliseconds);
    let wake: () => void = () => assert.fail('The clock did not arm');
    let observed: number | undefined, retired: string | undefined;
    const clock = moon.clientNewNodeCheckpointClock({
      sample_wall: () => milliseconds,
      monotonic_ms: () => 0,
      timer(_delay: number, fire: () => void) { wake = fire; return () => {}; },
      retire_models(utc: string) { retired = utc; return 1000; },
      recover_sources() {},
    });
    moon.clientStartNodeCheckpointClock(clock);
    moon.clientScheduleNodeRunRecovery(clock, 'run', milliseconds, (value: number) => { observed = value; });
    wake();
    assert.equal(retired, instant.toISOString());
    assert.equal(observed, instant.getTime());
  }
  const invalid = moon.clientNewNodeCheckpointClock({sample_wall: () => NaN, monotonic_ms: () => 0});
  assert.throws(() => moon.clientStartNodeCheckpointClock(invalid), RangeError);
});

test('the Host operation table preserves its handlers, Debug availability, and ingress precedence', () => {
  const check = () => 'check', attach = () => 'attach', resumeRun = () => 'resume';
  const deliverResult = () => 'delivery', localDelivery = () => 'local wrapper';
  const symbol = Symbol('connection');
  const connections = {[symbol]: check};
  const local = {attach: check, deliveryAttempt: check};
  const results = {deliverResult: localDelivery};
  const bindings = {check, attach, deliverResult, resumeRun: undefined, runSample: check};
  const ordinary = moon.clientNodeHostOperationTables(connections, local, results, bindings);
  assert.equal(ordinary.host_operations[symbol], check);
  assert.equal(ordinary.host_operations.attach, attach);
  assert.equal(ordinary.host_operations.deliverResult, deliverResult);
  assert.equal(ordinary.ingress.attach, attach);
  assert.equal(ordinary.ingress.deliverResult, localDelivery);
  assert.equal(ordinary.ingress.deliveryAttempt, undefined);
  assert.equal(Object.hasOwn(ordinary.host_operations, 'resumeRun'), false);
  assert.equal(Object.hasOwn(ordinary.host_operations, 'runSample'), false);
  const debug = moon.clientNodeHostOperationTables(connections, local, results,
    {...bindings, resumeRun, runSample: undefined});
  assert.equal(debug.ingress.resumeRun, resumeRun);
  assert.equal(Object.hasOwn(debug.host_operations, 'runSample'), true);
  assert.equal(debug.host_operations.runSample, undefined);
});

test('approved recovery releases the exact page scope before propagating its original failure', () => {
  const events: string[] = [], physical = {}, cause = new Error('unavailable');
  const connection = moon.clientNodeHostRecoveryConnection('remote', 'workspace');
  assert.deepEqual(connection, {mode: 'remote', owner: 'remote', consentRefs: [], runners: [], workspaceId: 'workspace'});
  const clock = moon.clientNewNodeCheckpointClock({
    sample_wall() { events.push('sample'); return 0; },
  });
  const scope = {}, target = {run_definition_cid: 'run'};
  const work = {principalId: 'principal', connection, after: '', limit: 16};
  let activeWork: unknown;
  const fund = () => {};
  const ports = {
    observe_physical() { events.push('physical'); return physical; },
    begin_page(value: unknown) { assert.deepEqual(value, work); activeWork = value; events.push('begin'); },
    funding(value: unknown) {
      assert.equal(value, activeWork);
      events.push('funding');
      return {body: fund, run: fund, nested: fund, construction: fund, submission: fund};
    },
    current() { events.push('current'); },
    read_page(value: unknown, after: string, access: {current(): boolean; fund_submission: typeof fund}) {
      assert.equal(value, physical);
      assert.equal(after, '');
      assert.equal(access.fund_submission, fund);
      assert.equal(access.current(), true);
      events.push('read');
      return {next: '', effects: [], targets: [], models: [], waiting_reviews: [{ready_at_ms: 0n, target}]};
    },
    dispatch_operation(ref: unknown) { assert.deepEqual(ref, {runDefinitionCid: 'run'}); return undefined; },
    close_waiting(value: unknown, utc: string, stopped: boolean) {
      assert.equal(value, target);
      assert.equal(utc, '1970-01-01T00:00:00.000Z');
      assert.equal(stopped, true);
      events.push('close waiting');
      throw cause;
    },
    finish_page(value: unknown) { assert.equal(value, activeWork); events.push('finish'); },
  };
  moon.clientRecoverNodeHostApprovedContinuations(clock, false, true, true, 'principal', connection, scope, ports);
  assert.deepEqual(events, []);
  assert.throws(() => moon.clientRecoverNodeHostApprovedContinuations(
    clock, true, true, true, 'principal', connection, scope, ports), error => error === cause);
  assert.deepEqual(events, ['physical', 'sample', 'begin', 'funding', 'current', 'read', 'close waiting', 'finish']);
});

test('eager publication exposes the selected Local and HTTPS operations', async () => {
  const selection = {deferred: false, remote: false, read_only: false, configured_source_only: false,
    checkpoint_signer: true};
  const ingress = {}, hostOperations = {}, port = {};
  const answerScopedCheckpoint = async () => {};
  const inspectAcquisition = async () => {};
  const lifespan = {closeRequestJournal() {}};
  const metadata = () => assert.fail('Eager publication has no deferred metadata');
  const ports = {
    initialize: async () => ({ingress, hostOperations, answerScopedCheckpoint, inspectAcquisition, lifespan}),
    current: () => assert.fail('Eager publication does not enter deferred activation'),
    probe_retirement: () => assert.fail('Eager publication does not probe deferred retirement'),
    bind_eager_local(actual: unknown, answer: unknown) {
      assert.equal(actual, ingress);
      assert.equal(answer, answerScopedCheckpoint);
      return port;
    },
    bind_deferred_local: () => assert.fail('Eager publication cannot bind deferred handlers'),
    stop_model: () => assert.fail('The returned lifespan owns shutdown'),
  };
  const local = {};
  const opened = await moon.clientOpenNodeHostPublication(local, selection, metadata, ports);
  assert.equal(opened.port, port);
  assert.equal(opened.closeRequestJournal, lifespan.closeRequestJournal);
  assert.equal(opened, local);
  await moon.clientOpenNodeHostPublication({}, {...selection, read_only: true}, metadata, {...ports,
    bind_eager_local(actual: unknown, answer: unknown) { assert.equal(actual, ingress); assert.equal(answer, undefined); return port; },
  });
  const configuredRemote = await moon.clientOpenNodeHostPublication({}, {...selection,
    remote: true, configured_source_only: true}, metadata, ports);
  assert.equal(configuredRemote.hostOperations, hostOperations);
  assert.equal(configuredRemote.inspectAcquisition, inspectAcquisition);
  const remote = await moon.clientOpenNodeHostPublication({}, {...selection, remote: true}, metadata, ports);
  assert.equal(remote.hostOperations, hostOperations);
  await assert.rejects(remote.inspectAcquisition(), {message: 'AcquisitionInspectionDenied'});
});

test('deferred Local publishes after the first authorized operation and closes the original Store', async () => {
  const events: string[] = [];
  const ingress = {}, closeRequestJournal = () => {}, host = {};
  const selection = {deferred: true, remote: false, read_only: false, configured_source_only: false, checkpoint_signer: true};
  const active = {ingress,
    answerScopedCheckpoint: async (...args: unknown[]) => { events.push('answer'); return args; },
    lifespan: {
      async prepareShutdown() { events.push('shutdown'); },
      closePublicationStore() { events.push('store'); return true; },
    },
  };
  const ports = {
    initialize: async () => { events.push('initialize'); return active; },
    probe_retirement: () => { events.push('probe'); return false; },
    current: () => { events.push('current'); },
    bind_eager_local: () => assert.fail('Deferred Local cannot bind eager handlers'),
    bind_deferred_local(
      start: (operation: object, perform: (handlers: unknown) => Promise<unknown>) => Promise<unknown>,
      read: () => unknown,
      answer: ((...args: unknown[]) => Promise<unknown>) | undefined,
    ) { events.push('bind'); return {start, read, answer}; },
    stop_model: () => { events.push('stop'); },
  };
  const metadata = () => { events.push('metadata'); return {closeRequestJournal}; };
  const opened = await moon.clientOpenNodeHostPublication(host, selection, metadata, ports);
  assert.equal(opened.port.read(), undefined);
  assert.equal(opened.closePublicationStore(), undefined);
  assert.deepEqual(events, ['probe', 'bind', 'metadata']);
  const argumentsToAnswer = [{}, {}];
  const [performed, answered] = await Promise.all([
    opened.port.start({}, async (actual: unknown) => { events.push('perform'); return actual; }),
    opened.port.answer(...argumentsToAnswer),
  ]);
  assert.equal(performed, ingress);
  assert.deepEqual(answered, argumentsToAnswer);
  assert.equal(opened.port.read(), ingress);
  assert.equal(opened.closeRequestJournal, closeRequestJournal);
  await opened.prepareShutdown();
  assert.equal(opened.closePublicationStore(), true);
  assert.equal(opened, host);
  assert.deepEqual(events, ['probe', 'bind', 'metadata', 'current', 'initialize', 'current',
    'perform', 'answer', 'stop', 'shutdown', 'store']);

  events.length = 0;
  const unsigned = await moon.clientOpenNodeHostPublication({}, {...selection, checkpoint_signer: false},
    metadata, {...ports, probe_retirement: () => true});
  assert.equal(unsigned.port.answer, undefined);
  assert.equal(unsigned.port.read(), ingress);
  assert.deepEqual(events, ['current', 'initialize', 'bind', 'metadata']);
});

type CloseStatus = {pending: boolean};
type JournalView = {assertCurrent(): void; close(): CloseStatus};
type FixtureInput = {
  view: JournalView;
  source?: {close(): CloseStatus | Promise<CloseStatus>};
  prepare?: () => JournalView;
  retire?: () => void;
  controlClose?: () => CloseStatus;
  closeSelectedValuesJournal?: () => Promise<CloseStatus>;
  closeCapture?: () => Promise<boolean>;
};

const source=readFileSync(new URL('./embedded-local.mjs',import.meta.url),'utf8');
const ast=parse(source,{ecmaVersion:'latest',sourceType:'module'}),nodes: AnyNode[]=[];
function collect(node: unknown){
  if(node===null||typeof node!=='object')return;
  nodes.push(node as AnyNode);
  for(const value of Object.values(node)){
    if(Array.isArray(value))value.forEach(collect);
    else if(value!==null&&typeof value==='object')collect(value);
  }
}
collect(ast);
const methods=nodes.filter((node): node is Property=>node.type==='Property'&&node.method&&
  ['prepareHostJournal','openCanonicalValuesInstallation','closeManagedRunInventory'].includes((node.key as Identifier).name));
const controls=nodes.filter((node): node is VariableDeclarator & {init: CallExpression}=>node.type==='VariableDeclarator'&&
  (node.id as Identifier).name==='initialControl'&&node.init?.type==='CallExpression'&&
  source.slice(node.start,node.end).includes('clientNodeCloseHostJournal'));
assert.equal(methods.length,3);assert.equal(controls.length,1);
const owner = nodes.find((node): node is FunctionDeclaration=>node.type==='FunctionDeclaration'&&
  node.id?.name==='initializationOwner')!;
const retireReferences = nodes.find((node): node is FunctionDeclaration=>node.type==='FunctionDeclaration'&&
  node.id?.name==='retirePreparationReferences')!;
const make=compileFunction(`
  let initializationFlights,observedClose;
  let moon=input.moon;
  let sourceManaged=input.source,sourceManagedClose=input.source?.close;
  let computeManaged,computeManagedClose,sourceInitializationServices;
  let resultReadWorkspace;
  let hostInitialization,sourceInitializationSelection;
  let control={},controlClose=input.controlClose,originals=input.originals;
  let originalInstallation={},duty;
  const record={},adopted=true,host={};
  let referencesRetired=false,referenceRetirement=input.retire;
  let mockPreparation,projectSourcePreparation,project,projectProfile;
  let mockAnswers,mockModelProfile,mockModelProfileRetire,mockModelFlight;
  if (input.closeCapture !== undefined) record.computeLiveRuns = new Set([{
    preparationKind: 'effect-capture-recovery', resources: {close: input.closeCapture},
  }]);
  const profiles={retainedMockPreparation(){},retirePreparation(){throw Error('AlreadyAdoptedFixture');}};
  ${source.slice(retireReferences.start,retireReferences.end)}
  ${source.slice(owner.start,owner.end)}
  const initialControl=${source.slice(controls[0].init.start,controls[0].init.end)};
  const preparation={${methods.map(method => source.slice(method.start,method.end)).join(',')}};
  return {preparation,initialControl,openValues:()=>preparation.openCanonicalValuesInstallation(undefined,{moon}),
    held:()=>initializationFlights===undefined?undefined:moon.clientNodeHostJournalOriginal(initializationFlights,undefined)};`,
  ['input','prepareHostJournalInstallation','assertInitialControlHostPreparation',
    'clientOperationError']) as
  (input: Omit<FixtureInput,'view'|'prepare'> & {originals: object; retire: () => void; controlClose: () => CloseStatus;
    moon: typeof moon | undefined},
    prepare: (original: object) => JournalView, assertCurrent: (original: object) => void,
    error: (code: string) => Error) => {
      preparation: {prepareHostJournal(): Promise<JournalView>};
      initialControl: {close(): Promise<CloseStatus>};
      openValues(): Promise<unknown>;
      held(): JournalView | undefined;
    };

// Exact actual Host consumer/lifecycle statements, with explicit stopping
// supplier/child ports. These tests issue no SQLite facility or resource grant.
function fixture({view,source:child,prepare,retire=()=>{},controlClose=()=>({pending:false}),
    closeSelectedValuesJournal, closeCapture}: FixtureInput, runtime: typeof moon | null = moon){
  const originals=Object.freeze({}),input={source:child,originals,retire,controlClose,
    closeCapture,moon: runtime ?? undefined};
  if (closeSelectedValuesJournal !== undefined) Object.assign(view, {
    async openCanonicalValuesInstallation() {return {};},
    closeValuesJournal: closeSelectedValuesJournal,
  });
  let prepares=0;
  const f=make(input,held=>{assert.strictEqual(held,originals);prepares++;
    return prepare===undefined?view:prepare();},held=>assert.strictEqual(held,originals),
    code=>Object.assign(new Error(code),{code}));
  return {...f,prepares:()=>prepares};
}

test('initial shutdown before runtime loading releases the original control', async () => {
  let closes = 0;
  const f = fixture({view: {assertCurrent() {}, close() {assert.fail('Journal was never opened');}},
    controlClose() {closes++; return {pending: false};}}, null);
  assert.deepEqual(await f.initialControl.close(), {pending: false});
  assert.equal(closes, 1);
  assert.equal(f.prepares(), 0);
});

test('canonical Journal uses the original profile, scope, and Account at its opening port', async () => {
  const source = {principal: 'identity'};
  const account = Object.freeze({principal: 'account'});
  const subjects = {controlConnection: 'control', configuredConnections: [], modelTasks: [],
    requestTarget: ['control', 'project'] as const};
  const settings = {remote: false, retained_checkpoints: false, retained_effect_root: true, has_source_paths: true};
  let visits = 0;
  const withSubjects: Parameters<HostInitializationFlightsRuntime['clientNodeOpenCanonicalHost']>[5] = open => {
    visits++;
    return open(subjects);
  };
  const open: Parameters<HostInitializationFlightsRuntime['clientNodeOpenCanonicalHost']>[6] = async request => request;
  const connection = () => 'checkpoint-connection';
  assert.deepEqual(await moon.clientNodeOpenCanonicalHost(
    {...settings, retained_checkpoints: true}, source, account, 'scope', connection, withSubjects, open),
  {...source, profile: 'retained-checkpoints', connection: 'checkpoint-connection', httpsScope: 'scope'});
  assert.deepEqual(await moon.clientNodeOpenCanonicalHost(
    settings, source, account, 'scope', connection, withSubjects, open),
  {...source, profile: 'configured', httpsScope: undefined, retainedOtherTransportScope: 'scope',
    retainedSourceAdoption: {authorityScopeCid: 'scope'},
    currentAuthorization: {...account, siteKey: 'actql-remote-host'}});
  assert.deepEqual(await moon.clientNodeOpenCanonicalHost(
    {...settings, remote: true}, source, {...account, siteKey: 'site'}, 'scope', connection, withSubjects, open),
  {...source, profile: 'configured', httpsScope: 'scope', retainedOtherTransportScope: 'scope',
    currentAuthorization: {...account, siteKey: 'site'}});
  assert.equal(visits, 0);
  assert.deepEqual(await moon.clientNodeOpenCanonicalHost(
    settings, source, undefined, 'scope', connection, withSubjects, open),
  {...source, profile: 'standard', subjects});
  assert.equal(visits, 1);
});

test('standard subjects reserve original counts, retain checkpoint identity, and finish the same frame', async () => {
  const events: unknown[] = [];
  const models = [{providerId: 'm', taskCid: 'b'}, {providerId: 'm', taskCid: 'a'}];
  const inventory = Object.freeze(['already sorted', 'retained']);
  const cause = Error('Original Journal could not be opened');
  const frame = {
    record(units: bigint, slots: bigint, depth: bigint) {events.push([units, slots, depth]);},
    hold() {events.push('hold');},
    failure(original: unknown) {events.push(original);},
    finish(accepted: boolean) {events.push(accepted);},
  };
  const ports = {
    begin() {events.push('begin'); return frame;},
    checkpoint_connections() {return inventory;},
    model_tasks() {return models;},
    validated_accesses: () => assert.fail('Only use the selected original connections'),
    control_connection: () => 'control',
  };
  const result = await moon.clientNodeWithStandardAccountSubjects('plan', [
    {connection: 'z'}, {connection: '😀'}, {connection: 'z'},
  ], undefined, ports, async subjects => {
    events.push('open');
    return subjects;
  });
  assert.deepEqual(result, {controlConnection: 'control', configuredConnections: ['z', '😀'],
    modelTasks: [['m', 'a'], ['m', 'b']], requestTarget: ['control', 'plan']});
  assert.deepEqual(events, ['begin', [520n, 144n, 4n], 'open', 'hold', true]);
  events.length = 0;
  await assert.rejects(moon.clientNodeWithStandardAccountSubjects('plan', undefined, undefined, ports, async subjects => {
    assert.strictEqual(subjects.configuredConnections, inventory);
    throw cause;
  }), error => error === cause);
  assert.deepEqual(events, ['begin', [538n, 128n, 4n], cause, false]);
});

test('a Values constructor claims its cleanup before running and cannot open a second time', async () => {
  const owner = moon.clientNodeHostInitializationFlightsOpen();
  const events: string[] = [];
  const failure = Error('Values did not open');
  const refuse = () => {throw Error('Values constructor unavailable');};
  const matches = () => {events.push('match'); return true;};
  const retain = (): undefined => {events.push('retain cleanup');};
  const prepare = async () => {events.push('prepare'); throw failure;};
  assert.throws(() => moon.clientNodeInitializeHostValues(owner, false, true, matches, retain, prepare, refuse),
    /Values constructor unavailable/);
  assert.deepEqual(events, []);
  const first = moon.clientNodeInitializeHostValues(owner, true, true, matches, retain, prepare, refuse);
  assert.deepEqual(events, ['match', 'retain cleanup']);
  assert.strictEqual(moon.clientNodeHostInitializationValuesFlight(owner, undefined), first);
  await assert.rejects(first, error => error === failure);
  moon.clientNodeFinishHostJournalInitialization(owner);
  assert.equal(moon.clientNodeHostInitializationValuesFlight(owner, undefined), undefined);
  assert.throws(() => moon.clientNodeInitializeHostValues(owner, true, true, matches, retain, prepare, refuse),
    /Values constructor unavailable/);
  assert.deepEqual(events, ['match', 'retain cleanup', 'prepare']);
});

test('the Journal owner opens Values once with its captured receiver and close operation', async () => {
  const owner = moon.clientNodeHostInitializationFlightsOpen();
  const events: string[] = [];
  const refuse = (code: string): never => {throw Object.assign(new Error(code), {code});};
  const publisher = {authorityInScope() {assert.strictEqual(this, publisher); events.push('authority');}};
  const values = {async openPublisher() {assert.strictEqual(this, values); return publisher;}} as unknown as Awaited<
    ReturnType<HostInitializationFlightsRuntime['clientNodeOpenHostJournalValues']>>;
  const args = [{}] as unknown as Parameters<HostInitializationFlightsRuntime['clientNodeOpenHostJournalValues']>[1];
  const journal = {
    assertCurrent() {},
    close: async () => ({pending: false}),
    async openCanonicalValuesInstallation(value: unknown) {
      assert.strictEqual(this, journal);
      assert.strictEqual(value, args[0]);
      events.push('open');
      return values;
    },
    async closeValuesJournal() {
      assert.strictEqual(this, journal);
      events.push('close');
      return {pending: false};
    },
  };
  await moon.clientNodePrepareHostJournal(owner, async () => journal as unknown as Awaited<
    ReturnType<HostInitializationFlightsRuntime['clientNodePrepareHostJournal']>>, () => {}, refuse);
  const current = () => {events.push('current');};
  assert.throws(() => moon.clientNodeOpenHostJournalValues(owner, args, () => false, current, refuse),
    {code: 'HostResultPublicationUnavailable'});
  assert.deepEqual(events, []);
  const opening = moon.clientNodeOpenHostJournalValues(owner, args, () => true, current, refuse);
  assert.deepEqual(events, []);
  const installed = await opening;
  assert.throws(() => moon.clientNodeAssertHostValuesPublication(owner, 'PublicationUnavailable', refuse),
    {code: 'PublicationUnavailable'});
  assert.strictEqual(await installed.openPublisher(), publisher);
  moon.clientNodeAssertHostValuesPublication(owner, 'PublicationUnavailable', refuse);
  journal.closeValuesJournal = async () => assert.fail('Close receiver changed');
  assert.throws(() => moon.clientNodeOpenHostJournalValues(owner, args, () => true, current, refuse),
    {code: 'HostResultPublicationUnavailable'});
  await moon.clientNodeCloseHostJournalValues(owner, refuse);
  assert.equal(moon.clientNodeCloseHostJournalValues(owner, refuse), undefined);
  assert.throws(() => moon.clientNodeAssertHostValuesPublication(owner, 'PublicationUnavailable', refuse),
    {code: 'PublicationUnavailable'});
  assert.deepEqual(events, ['current', 'open', 'current', 'current', 'authority', 'close']);
});

test('Compute callers share the rejection and can initialize again after the observed close', async () => {
  const owner = moon.clientNodeHostInitializationFlightsOpen();
  const failure = Error('Compute was refused');
  let attempts = 0;
  const prepare = async () => {attempts++; throw failure;};
  const first = moon.clientNodeInitializeHostCompute(owner, prepare);
  assert.strictEqual(moon.clientNodeInitializeHostCompute(owner, prepare), first);
  await assert.rejects(first, error => error === failure);
  assert.strictEqual(moon.clientNodeInitializeHostCompute(owner, prepare), first);
  assert.equal(attempts, 1);
  moon.clientNodeFinishHostComputeInitialization(owner);
  const second = moon.clientNodeInitializeHostCompute(owner, prepare);
  assert.notStrictEqual(first, second);
  await assert.rejects(second, error => error === failure);
  assert.equal(attempts, 2);
});

test('initial shutdown waits for the same combined Journal before releasing its parent',async()=>{
  const called: string[]=[];
  let first=true;
  const f=fixture({view:{assertCurrent(){},close(){called.push('journal-parent');return {pending:false};}},
    async closeSelectedValuesJournal(){
      called.push('journal-child');
      const pending=first;
      first=false;
      return {pending};
    },
    controlClose(){called.push('control');return {pending:false};}});
  await f.preparation.prepareHostJournal();
  await f.openValues();
  await assert.rejects(f.initialControl.close(),{code:'InstalledHostJournalCleanupPending'});
  assert.deepEqual(called,['journal-child']);
  assert.deepEqual(await f.initialControl.close(),{pending:false});
  assert.deepEqual(called,['journal-child','journal-child','journal-parent','control']);
});

test('initial shutdown retains the Source and Journal until Effect capture acknowledges cleanup', async () => {
  const events: string[] = [];
  let allowClose = false;
  const f = fixture({
    view: {assertCurrent() {}, close() {events.push('journal'); return {pending: false};}},
    source: {close() {events.push('source'); return {pending: false};}},
    async closeCapture() {events.push('effect capture'); return allowClose;},
    controlClose() {events.push('control'); return {pending: false};},
  });
  await f.preparation.prepareHostJournal();
  await assert.rejects(f.initialControl.close(), {code: 'EffectCaptureResourceCleanupPending'});
  assert.deepEqual(events, ['effect capture']);
  allowClose = true;
  assert.deepEqual(await f.initialControl.close(), {pending: false});
  assert.deepEqual(events, ['effect capture', 'effect capture', 'source', 'journal', 'control']);
});

test('initial shutdown can retry the original control after releasing the runtime', async () => {
  const events: string[] = [];
  const pending = {pending: true}, acknowledged = {pending: false};
  let controls = 0;
  const f = fixture({
    view: {assertCurrent() {}, close() {events.push('journal'); return acknowledged;}},
    retire() {events.push('retire references');},
    controlClose() {events.push('control'); return controls++ === 0 ? pending : acknowledged;},
  });
  await f.preparation.prepareHostJournal();
  assert.strictEqual(await f.initialControl.close(), pending);
  assert.strictEqual(await f.initialControl.close(), acknowledged);
  assert.strictEqual(await f.initialControl.close(), acknowledged);
  assert.deepEqual(events, ['journal', 'retire references', 'control', 'control']);
});

test('actual Host awaits the Journal facility after subject retention and before first root-format I/O',()=>{
  const host=ast.body.map(node=>(node as typeof node & {declaration?: AnyNode}).declaration??node).find((node): node is FunctionDeclaration=>
    node.type==='FunctionDeclaration'&&node.id!.name==='openInstalledHost');
  const statements=host!.body.body.find(node=>node.type==='TryStatement')!.block.body;
  const held=statements.findIndex(node=>source.slice(node.start,node.end)
    .includes('preparation?.retainHostJournalPreparation('));
  const prepared=statements.findIndex(node=>node.type==='VariableDeclaration'&&
    source.slice(node.start,node.end).includes('await preparation.prepareHostJournal()'));
  const written=statements.findIndex(node=>
    source.slice(node.start,node.end).includes('.prepareCanonicalRoot('));
  assert.ok(held>=0&&prepared>held&&written>prepared);
});

test('Host retains the same Journal facility before final current refusal and does not reprepare',async()=>{
  const failure=new Error('OriginalCurrentRefused');let closes=0;
  const view={assertCurrent(){assert.strictEqual(this,view);throw failure;},
    close(){assert.strictEqual(this,view);closes++;return {pending:false};}};
  const f=fixture({view});
  const first=f.preparation.prepareHostJournal();
  assert.strictEqual(f.preparation.prepareHostJournal(),first);
  await assert.rejects(first,error=>error===failure);
  assert.strictEqual(f.held(),view);assert.equal(f.prepares(),1);
  await assert.rejects(f.preparation.prepareHostJournal(),error=>error===failure);
  assert.equal((await f.initialControl.close()).pending,false);
  assert.equal(closes,1);assert.equal(f.held(),undefined);
});

test('Host captures the original Journal close before preceding Source child awaits',async()=>{
  const order: string[]=[];let release: () => void,replaced=0;
  let ready: () => void;
  const sourceClosing = new Promise<void>(resolve => {ready = resolve;});
  const view={assertCurrent(){assert.strictEqual(this,view);},close(){
    assert.strictEqual(this,view);order.push('journal');return {pending:false};}};
  const child={async close(){order.push('source');await new Promise<void>(resolve=>{release=resolve; ready!();});
    order.push('source-closed');return {pending:false};}};
  const f=fixture({view,source:child,retire:()=>order.push('retire'),
    controlClose:()=>{order.push('control');return {pending:false};}});
  await f.preparation.prepareHostJournal();
  const closing=f.initialControl.close();
  await sourceClosing;
  view.close=()=>{replaced++;return {pending:false};};release!();
  assert.equal((await closing).pending,false);
  assert.equal(replaced,0);
  assert.deepEqual(order,['source','source-closed','journal','retire','control']);
});

test('Host Journal pending observation retains the same facility and original cleanup on retry',async()=>{
  let closes=0,replaced=0,controls=0;
  const view={assertCurrent(){},close(){closes++;return {pending:closes===1};}};
  const f=fixture({view,controlClose:()=>{controls++;return {pending:false};}});
  await f.preparation.prepareHostJournal();
  await assert.rejects(f.initialControl.close(),{code:'HostJournalInstallationCleanupPending'});
  assert.strictEqual(f.held(),view);assert.equal(controls,0);
  view.close=()=>{replaced++;return {pending:false};};
  assert.equal((await f.initialControl.close()).pending,false);
  assert.equal(closes,2);assert.equal(replaced,0);assert.equal(controls,1);
});

test('unobserved Journal close getter failure retains the original until its own cleanup can be observed',async()=>{
  let gets=0,closes=0;
  const failure=new Error('OriginalCloseGetterRefused');
  const view={assertCurrent(){},get close(){if(++gets===1)throw failure;
    return function(this: JournalView){assert.strictEqual(this,view);closes++;return {pending:false};};}};
  const f=fixture({view});
  await assert.rejects(f.preparation.prepareHostJournal(),error=>error===failure);
  assert.strictEqual(f.held(),view);
  assert.equal((await f.initialControl.close()).pending,false);
  assert.equal(gets,2);assert.equal(closes,1);
});
