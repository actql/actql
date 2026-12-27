import assert from 'node:assert/strict';
import test from 'node:test';
import {instantiate} from '../../_build/workers/modules/finite_bridge.mjs';
import {bindWorkersFiniteHost as bindOriginalWorkersFiniteHost} from './finite.mjs';
import type {ExecutionSiteHostCleanup} from '../host-common/execution-sites.mjs';

// ABI-shape tests only. Real compilation/execution is in finite-runtime.test.mjs.
type FixturePreparation = {program: object; template: object; compiledPlan: object};
type FixtureOwner = {admission: object; definition: {identity?: string}; ledger: object};
type FixtureHost = {
  prepare(document: unknown): FixturePreparation;
  open(preparation: FixturePreparation, owner: FixtureOwner, authorization: unknown): object;
  usage(setup: object): unknown;
  createLedger(): object;
  withExecution(setup: object, authorization: unknown, consume: (() => unknown) | null): Promise<unknown>;
  admitMaterials(wire: unknown, identity: string): {preparation: FixturePreparation; admission: object; definition: {identity?: string}};
};
// Exercise the actual shape boundary with explicit stand-ins for owned Common
// values. The negative controls intentionally pass invalid arguments.
const bindWorkersFiniteHost = bindOriginalWorkersFiniteHost as unknown as
  (runtime: object, configuration: unknown) => FixtureHost;

const {workersFiniteRunOwner, workersFiniteRememberPreparation, workersFiniteOpenOwnedRun,
  workersFiniteStartOwnedRun, workersFiniteCheckUsage, workersFiniteFinishExecution,
  workersFiniteDriveOriginal, workersFiniteReleaseOriginal, workersFiniteOriginalCleanup,
  workersFiniteOriginalFailureIssue} = instantiate({hashSeed: 0});

function fixture() {
  const bounds = {max_nodes: 10, max_text_bytes: 100, max_depth: 10, max_work: 1000};
  const configuration = {
    environment: {wire: '{}', cid: 'environment',
      expressions: {text_time: false, veca: false},
      operations: {rela: true, sga: false, tea: false, calendar: false, text_rank: false}},
    contracts: {registry: '{}', values: '{}', grammar: '{}', barriers: '{}'},
    sequence: {max_steps: 10, max_rows: 10, max_cells: 100,
      max_bindings: 10, max_name_bytes: 100,
      expressions: {max_nodes: 10, max_work: 1000, max_depth: 10,
        max_literal_nodes: 10, max_literal_text_bytes: 100}},
    execution: {rows: {max_rows: 10, metadata_entries: 100,
      retained_entries: 100, operation_entries: 100,
      input_values: {...bounds}, output_values: {...bounds}}, max_work: 1000, max_frames: 100},
    measurement: {max_work: 1000, max_bytes: 1000, max_nodes: 100, max_depth: 10},
    capacity: {contract_cid: 'capacity', max_rows: 10, max_value_bytes: 1000},
    search: {max_offers: 10, max_strategies: 10, max_work: 1000, max_revisions: 3},
    ledger: {planning_work: 10000, attempts: 10, holdings: 10, transfer_bytes: 300000n,
      retained_bytes: 32000000n, execution_bytes: 134217728n},
    milliseconds: 1n, max_work: 1000, max_entries: 100,
  };
  const calls: {name: string; args: unknown[]}[] = [];
  const ok = (value: unknown) => ({$tag: 1, _0: value});
  const runtime = Object.fromEntries(['Environment', 'Contracts', 'Manifests', 'Prepare', 'Compile', 'Open', 'Ledger', 'AdmitMaterials']
    .map(name => [`workersFinite${name}`, (...args: unknown[]) => {
      calls.push({name, args}); return ok({name});
    }]));
  Object.assign(runtime, {workersFiniteRunOwner, workersFiniteRememberPreparation,
    workersFiniteOpenOwnedRun, workersFiniteStartOwnedRun, workersFiniteCheckUsage, workersFiniteFinishExecution,
    workersFiniteDriveOriginal, workersFiniteReleaseOriginal, workersFiniteOriginalCleanup, workersFiniteOriginalFailureIssue,
    workersFiniteTemplate: () => ({}), workersFiniteCompiledPlan: () => ({}),
    strategyRemoteManagedOutputEvidenceKind: () => 'fixture-only',
    strategyHostAuthorizeActivation() {}, strategyHostRequireActivation() {},
    strategyModule_local_Registration: () => ({}), strategyHostRegistrationSelectionKey: () => 'local',
    strategyPublicationContractIdentity: (definition: {identity?: string}) => definition.identity ?? 'original-run',
    strategyHostUsage: (setup: object) => ({setup}), strategyHostProgramDefinitionCid() {}});
  const authorization = {authorize() {}, cover() {}, isProtectedSite: (site: string) => site === 'in-process-default'};
  return {configuration, runtime, calls, authorization};
}

test('finite installation requires explicit complete finite bounds and runtime exports', () => {
  const {configuration, runtime} = fixture();
  type InvalidConfiguration = Omit<typeof configuration,'capacity'|'milliseconds'> &
    {capacity?: typeof configuration.capacity & {inferred?: boolean}; milliseconds: bigint | number};
  for (const mutate of [value => { delete value.capacity; },
    value => { value.capacity!.inferred = true; },
    value => { value.milliseconds = 1; },
    value => { value.milliseconds = 9223372036854775808n; },
    value => { value.execution.max_work = NaN; },
    value => { value.search.max_offers = -1; }] satisfies ((value: InvalidConfiguration) => void)[]) {
    const candidate = structuredClone(configuration); mutate(candidate);
    assert.throws(() => bindWorkersFiniteHost(runtime, candidate), /InvalidWorkersFiniteInstallation/);
  }
  assert.throws(() => bindWorkersFiniteHost({}, configuration), /InvalidWorkersFiniteInstallation/);
});

test('finite installation snapshots trusted configuration and runtime before preparation', () => {
  const {configuration, runtime, calls} = fixture();
  const host = bindWorkersFiniteHost(runtime, configuration);
  assert.deepEqual(calls.map(call => call.name), ['Environment', 'Contracts', 'Manifests']);
  configuration.sequence.max_rows = 999;
  runtime.workersFiniteCompile = () => assert.fail('mutated runtime');
  const prepared = host.prepare('{}');
  assert.ok(Object.isFrozen(prepared));
  assert.equal((calls.find(call => call.name === 'Compile')!.args[2] as {max_rows: number}).max_rows, 10);
  assert.throws(() => host.prepare({}), /InvalidWorkersFiniteDocument/);
});

test('finite Ledger creation uses all six original installation bounds after caller mutation', () => {
  const {configuration, runtime, calls} = fixture();
  const original = {...configuration.ledger};
  const host = bindWorkersFiniteHost(runtime, configuration);
  for (const key of ['planning_work', 'attempts', 'holdings'] as const) configuration.ledger[key] = 0;
  for (const key of ['transfer_bytes', 'retained_bytes', 'execution_bytes'] as const) configuration.ledger[key] = 0n;
  host.createLedger();
  configuration.ledger = {...original, attempts: 2147483647};
  host.createLedger();
  const ledgers = calls.filter(call => call.name === 'Ledger');
  assert.equal(ledgers.length, 2);
  for (const {args} of ledgers) {
    assert.deepEqual(args, [original]);
    assert.ok(Object.isFrozen(args[0]));
  }
  assert.equal(ledgers[0].args[0], ledgers[1].args[0]);
});

test('finite open requires an owned preparation and protected authorization before charging', () => {
  const {configuration, runtime, calls, authorization} = fixture();
  const host = bindWorkersFiniteHost(runtime, configuration);
  const preparation = host.prepare('{}');
  const owner = {admission: {}, definition: {}, ledger: {}};
  for (const gate of [undefined, {}, {...authorization, isProtectedSite: () => false}]) {
    assert.throws(() => host.open(preparation, owner, gate), /WorkersFiniteProtectedAuthorizationRequired/);
  }
  assert.throws(() => host.open({...preparation}, owner, authorization), /InvalidWorkersFiniteInstallation/);
  assert.equal(calls.filter(call => call.name === 'Open').length, 0);
});

test('finite open forwards the original owners exactly once without minting replacements', () => {
  const {configuration, runtime, calls, authorization} = fixture();
  const host = bindWorkersFiniteHost(runtime, configuration);
  const preparation = host.prepare('{}');
  const owner = {admission: {}, definition: {}, ledger: {}};
  const setup = host.open(preparation, owner, authorization);
  const opened = calls.find(call => call.name === 'Open')!.args;
  assert.equal(opened[2], owner.admission);
  assert.equal(opened[3], owner.definition);
  assert.equal(opened[9], owner.ledger);
  assert.deepEqual(host.usage(setup), {setup});
  assert.throws(() => host.open(preparation, owner, authorization), /WorkersFiniteRunAlreadyOpened/);
  assert.throws(() => host.usage({}), /InvalidWorkersFiniteInstallation/);
  assert.throws(() => host.withExecution(setup, {...authorization}, () => {}), /InvalidWorkersFiniteInstallation/);
  assert.throws(() => host.withExecution({}, authorization, () => {}), /InvalidWorkersFiniteInstallation/);
  assert.throws(() => host.withExecution(setup, authorization, null), /scoped consumer/);
  assert.equal(calls.filter(call => call.name === 'Open').length, 1);
});

test('failed finite open preserves the refusal and never automatically creates another attempt', () => {
  const {configuration, runtime, authorization} = fixture();
  const refusal = {};
  let attempts = 0;
  runtime.workersFiniteOpen = () => { attempts++; return {$tag: 0, _0: refusal}; };
  const host = bindWorkersFiniteHost(runtime, configuration);
  const preparation = host.prepare('{}');
  const owner = {admission: {}, definition: {}, ledger: {}};
  assert.throws(() => host.open(preparation, owner, authorization), error => (error as Error).cause === refusal);
  assert.throws(() => host.open(preparation, owner, authorization), /WorkersFiniteRunAlreadyOpened/);
  assert.equal(attempts, 1);
});

test('an invocation binding preserves its first original Run identity after a successful open', () => {
  const {configuration, runtime, calls, authorization} = fixture();
  const host = bindWorkersFiniteHost(runtime, configuration);
  const preparation = host.prepare('{}');
  const original = {admission: {}, definition: {identity: 'first-run'}, ledger: {}};
  const setup = host.open(preparation, original, authorization);
  host.usage(setup);
  assert.throws(() => host.open(preparation, {...original,
    definition: {identity: 'first-run'}}, authorization), /WorkersFiniteRunAlreadyOpened/);
  assert.throws(() => host.open(preparation, {...original,
    definition: {identity: 'second-run'}}, authorization), /InvalidWorkersFiniteInstallation/);
  assert.equal(calls.filter(call => call.name === 'Open').length, 1);
});

test('a charged open refusal retains the same invocation binding without opening a different Run', () => {
  const {configuration, runtime, authorization} = fixture();
  const refusal = {}, ledger = {observedCalls: 0};
  runtime.workersFiniteOpen = (...args: unknown[]) => {
    assert.equal(args[9], ledger);
    ledger.observedCalls++;
    return {$tag: 0, _0: refusal};
  };
  const host = bindWorkersFiniteHost(runtime, configuration);
  const preparation = host.prepare('{}');
  const original = {admission: {}, definition: {identity: 'first-run'}, ledger};
  assert.throws(() => host.open(preparation, original, authorization), error => (error as Error).cause === refusal);
  assert.throws(() => host.open(preparation, {...original,
    definition: {identity: 'second-run'}}, authorization), /InvalidWorkersFiniteInstallation/);
  assert.throws(() => host.open(preparation, original, authorization), /WorkersFiniteRunAlreadyOpened/);
  assert.equal(ledger.observedCalls, 1);
});

test('pre-open authorization and foreign preparation refusals do not bind another Run', () => {
  const {configuration, runtime, calls, authorization} = fixture();
  const host = bindWorkersFiniteHost(runtime, configuration);
  const preparation = host.prepare('{}');
  const original = {admission: {}, definition: {identity: 'refused-before-open'}, ledger: {}};
  assert.throws(() => host.open(preparation, original, {}), /WorkersFiniteProtectedAuthorizationRequired/);
  assert.throws(() => host.open({...preparation}, original, authorization), /InvalidWorkersFiniteInstallation/);
  host.open(preparation, {...original, definition: {identity: 'selected-run'}}, authorization);
  assert.equal(calls.filter(call => call.name === 'Open').length, 1);
});

test('preparation metadata and Ledger creation do not select an invocation Run before open', () => {
  const {configuration, runtime, calls, authorization} = fixture();
  const host = bindWorkersFiniteHost(runtime, configuration);
  const unused = host.prepare('{}');
  const selected = host.prepare('{}');
  assert.ok(unused.template && unused.compiledPlan && selected.template && selected.compiledPlan);
  const ledger = host.createLedger();
  const original = {admission: {}, definition: {identity: 'selected-run'}, ledger};
  host.open(selected, original, authorization);
  assert.throws(() => host.open(unused, {...original,
    definition: {identity: 'unused-run'}}, authorization), /InvalidWorkersFiniteInstallation/);
  assert.equal(calls.filter(call => call.name === 'Open').length, 1);
});


test('materials admission uses frozen installation limits and refuses copied preparation or duplicate Run identity', () => {
  const {configuration, runtime, authorization} = fixture();
  const original = {_0: {}, _1: {}, _2: {}, _3: {identity: 'original-run'}};
  let received: unknown[] | undefined;
  runtime.workersFiniteAdmitMaterials = (...args: unknown[]) => {
    received = args;
    return {$tag: 1, _0: {...original, _3: {...original._3}}};
  };
  const host = bindWorkersFiniteHost(runtime, configuration);
  configuration.sequence.max_rows = 999;
  const restored = host.admitMaterials('original-body', 'original-run');
  assert.equal(received![0], 'original-body');
  assert.equal(received![1], 'original-run');
  assert.equal((received![5] as {max_rows: number}).max_rows, 10);
  assert.equal(restored.admission, original._2);
  assert.equal(restored.preparation.program, original._0);
  const ledger = host.createLedger();
  const second = host.admitMaterials('original-body', 'original-run');
  host.open(restored.preparation, {...restored, ledger}, authorization);
  assert.throws(() => host.open(second.preparation, {...second, ledger}, authorization),
    /WorkersFiniteRunAlreadyOpened/);
  assert.throws(() => host.admitMaterials({}, 'original-run'), /InvalidWorkersFiniteMaterials/);
});

test('finite completion retains the original failures and pending cleanup without repeating consumption', async () => {
  const consumerFailure = new Error('consumer');
  const stopFailure = new Error('stop');
  const releasePending = new Error('release pending');
  const order: string[] = [];
  const reply = await workersFiniteFinishExecution(true,
    async () => { order.push('consume'); throw consumerFailure; },
    () => assert.fail('the original Run finished'),
    () => { order.push('stop'); throw stopFailure; },
    async () => { order.push('cleanup'); return false; },
    () => true,
    () => releasePending,
    (errors: unknown[], pending: boolean) => ({errors, pending}),
  );
  assert.deepEqual(order, ['consume', 'stop', 'cleanup']);
  assert.equal(reply.$tag, 0);
  assert.deepEqual(reply._0, {errors: [consumerFailure, stopFailure, releasePending], pending: true});
});

test('a synchronous cleanup pass releases its flight before a new original responsibility arrives', async () => {
  const moon = instantiate({hashSeed: 0}) as unknown as {strategyHostOpenCleanup(): ExecutionSiteHostCleanup};
  const owner = moon.strategyHostOpenCleanup();
  assert.equal(await owner.reclaim(), true);
  let pending = true, retries = 0;
  owner.rememberRecovery({
    status: () => ({pending}),
    retry() { retries++; pending = false; },
  });
  const retry = owner.reclaim();
  assert.equal(retry, owner.reclaim());
  assert.equal(await retry, true);
  assert.equal(owner.pending(), false);
  assert.equal(retries, 1);
});
