// Adapter connection tests only. Real candidate eligibility, reservations and
// provider lifecycle are exercised by the shared two-source public harness.
import assert from 'node:assert/strict';
import test from 'node:test';
import {inspect} from 'node:util';
import {prepareCapturedDuckDBSource, capturedDuckDBConfiguration,
  capturedDuckDBPhysicalCapacity} from '../../../../host-node/captured-duckdb-source.mjs';
import {installNodeClientDispatchOwner} from '../../../../host-node/client-dispatch-owner.mjs';
import {acquisitionFailure} from '../../../../host-common/acquisition-outcome.mjs';
import {runtimeCore} from '../../../../host-common/runtime-core.mjs';
import {ledgerUsageFields} from '../../../../host-common/ledger-contract.generated.mjs';
import * as cancellationMoon from
  '../../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';

type CaptureOptions = Parameters<typeof prepareCapturedDuckDBSource>[0];
type CapturedSource = Awaited<ReturnType<typeof prepareCapturedDuckDBSource>>;
type SourceAccess = CaptureOptions['sourceAccess'];
type SourceOccurrence = NonNullable<CaptureOptions['occurrence']>;
type DispatchOptions = Parameters<typeof installNodeClientDispatchOwner>[0];
type DispatchOwner = ReturnType<typeof installNodeClientDispatchOwner>;
type DispatchStart = Parameters<DispatchOwner['start']>;
type DispatchRef = Parameters<DispatchOwner['cancel']>[0];
type Adapter = NonNullable<DispatchStart[3]['preparedSources']>[number]['adapter'];
type AdapterOpen = NonNullable<Adapter['open']>;
type SelectionOptions = Readonly<{
  decision?: 'dispatch' | 'hold' | 'deny';
  selected?: 'nativeQuery' | 'broadQuery' | null;
}>;
type SelectionCall = Readonly<{estimate?: unknown[]; selection?: unknown[]}>;

const ok = (value: unknown) => ({$tag: 1, _0: value});
const limits = {maxRows: 100, maxCells: 200, maxTransportBytes: 10000,
  maxSqlBytes: 10000, maxParameters: 10, maxColumns: 2,
  memoryBytes: 1024 * 1024, threads: 1};
const sourceRef = 'connector://fixture/records#v';
function fixture({decision = 'dispatch', selected = 'nativeQuery'}: SelectionOptions = {}) {
  const calls: SelectionCall[] = [];
  const preparedProgram = {}, preparedEffect = {}, requirement = {};
  const native = {}, broad = {};
  const moon = {
    clientProgramAcquisitionCount: () => 2,
    clientProgramRequiresAcquisitionResultPublication(actual: unknown) {
      assert.strictEqual(actual, preparedProgram);
      // This fixture publishes a later Compute Result, never either input.
      return false;
    },
    clientProgramPrepareQueryAcquisition: () => ok({}),
    clientProgramEffectPrepareQueryAcquisition: () => ok({}),
    clientProgramPrepareLocalQueryRequirement: () => ok(requirement),
    clientProgramEffectPrepareLocalQueryRequirement: () => ok(requirement),
    clientProgramQueryRequirementSourceEvidenceFacts: () => ok([
      sourceRef, 'contract', 'schema', 'policy', 'internal', 'view']),
    clientProgramQueryRequirementCid: () => 'sha256:' + 'a'.repeat(64),
    clientProgramQueryRequirementInputContractCid: () => 'input',
    clientProgramQueryRequirementOutputContractCid: () => 'output',
    clientProgramPrepareDuckDBSourceEvidenceContext: () => ok({}),
    clientProgramDuckDBAcquisitionEstimate: (...args: unknown[]) => { calls.push({estimate: args}); return ok({}); },
    clientProgramSelectDuckDBAcquisition: (...args: unknown[]) => {
      calls.push({selection: args}); return ok({});
    },
    clientProgramDuckDBSelectionDocument: () => JSON.stringify({
      status: selected === undefined ? 'deferred' : 'selected',
      selectedCandidate: selected, missing: [],
      candidates: [{candidate: 'nativeQuery'}, {candidate: 'broadQuery'}]}),
    clientProgramDuckDBSelectionNative: () => selected === 'nativeQuery' ? native : undefined,
    clientProgramDuckDBSelectionBroad: () => selected === 'broadQuery' ? broad : undefined,
    clientProgramCapturedNativeConfiguration: (value: unknown) => ({kind: 'native', value}),
    clientProgramCapturedBroadConfiguration: (value: unknown) => ({kind: 'broad', value}),
    clientProgramPrepareDuckDBAcquisition() { assert.fail('plural execution must use common selection'); },
  };
  // The incomplete gate injects a hold directly to exercise the adapter's
  // defensive path, bypassing the production AuthorizationGate projection.
  const sourceAccess = {
    sourceRef, authorization: {authorize: async () => ({action: decision})},
  } as unknown as SourceAccess;
  // The injected runtime implements only the plural planning methods exercised
  // here. Selection must not fall back to the single-input runtime.
  const options = {
    moon, preparedProgram, registry: '{}', values: '{}', fragment: '{}', ordered: '{}',
    database: '/fixture.db', schema: 'main', table: 'records', sourceAccess,
    transportLimits: limits, acquisitionPlanning: {policy: 'priority', priority: ['nativeQuery', 'broadQuery']},
  } as unknown as CaptureOptions;
  return {moon, calls, native, broad, preparedProgram, preparedEffect, options};
}

for (const selected of ['nativeQuery', 'broadQuery'] as const) {
  test(`pure and Effect two-input preparation keep the selected ${selected} owner`, async () => {
    const f = fixture({selected});
    for (const effectful of [false, true]) for (const task of [0, 1]) {
      const prepared = await prepareCapturedDuckDBSource({...f.options,
        ...(effectful ? {preparedProgram: undefined, preparedEffect: f.preparedEffect} : {}),
        occurrence: {stage: task, input: 0, task}});
      const selection = prepared.selection;
      assert(selection && 'selectedCandidate' in selection);
      assert.equal(selection.selectedCandidate, selected);
      assert.deepEqual(capturedDuckDBConfiguration(prepared),
        {kind: selected === 'nativeQuery' ? 'native' : 'broad', value: selected === 'nativeQuery' ? f.native : f.broad});
      assert.ok(capturedDuckDBPhysicalCapacity(prepared).executionBytes > 0n);
    }
    assert.equal(f.calls.filter(call => call.selection).length, 4);
    for (const call of f.calls.filter(call => call.estimate)) {
      assert.deepEqual(call.estimate, [[], [], [undefined, undefined, undefined]],
        'explicit priority does not fabricate estimated cost or quantities');
    }
  });
}

test('held and denied plural reads cannot select or manufacture a configuration', async () => {
  const held = fixture({decision: 'hold'});
  const prepared = await prepareCapturedDuckDBSource(held.options);
  assert.equal(prepared.selection, undefined);
  assert.equal(held.calls.length, 0);
  assert.throws(() => capturedDuckDBConfiguration(prepared), {message: 'InstalledSourceSelectionRequired'});
  assert.throws(() => capturedDuckDBConfiguration({}), {message: 'InstalledSourcePreparationMismatch'});
  const denied = fixture({decision: 'deny'});
  await assert.rejects(prepareCapturedDuckDBSource(denied.options));
  assert.equal(denied.calls.length, 0);
});

test('unknown plural comparison stays deferred instead of taking the old Native shortcut', async () => {
  const f = fixture({selected: null});
  f.moon.clientProgramDuckDBSelectionDocument = () => JSON.stringify({status: 'deferred',
    candidates: [{candidate: 'nativeQuery'}, {candidate: 'broadQuery'}], missing: ['cost']});
  await assert.rejects(prepareCapturedDuckDBSource({...f.options, acquisitionPlanning: undefined}),
    {code: 'InstalledSourceSelectionDeferred'});
  assert.equal(f.calls.filter(call => call.selection).length, 1);
});

test('resumed two-input preparations size one ledger before opening and keep first cleanup on second failure', async () => {
  const f = fixture({decision: 'hold', selected: 'broadQuery'});
  const sourceAccess = f.options.sourceAccess;
  const accesses = [0, 1].map<SourceAccess>(() => ({...sourceAccess,
    authorization: {authorize: async () => ({action: 'dispatch'})}}));
  const preparedSources = [];
  const order: string[] = [], closes: number[] = [];
  const stopped: [DispatchRef, unknown][] = [];
  const diagnostics: {event: unknown; detail: unknown}[] = [];
  const ledger = {}, ref = {runDefinitionCid: 'run'} as DispatchRef;
  const capacities = [Object.freeze({}), Object.freeze({})];
  let cleanupBlocked = true;
  let selections: readonly unknown[] | undefined;
  let frame = Object.freeze({cancellationRequested: false, revision: 1,
    physicalCloseConfirmed: false as boolean, runDefinition: {wire: 'definition'}});
  const sourceOriginals = new Map<object, {evidence: object; prepared: boolean}>();
  for (let task = 0; task < 2; task++) {
    const occurrence = {stage: task, input: 0, task};
    preparedSources.push({occurrence, sourceAccess,
      prepared: await prepareCapturedDuckDBSource({...f.options, occurrence}),
      adapter: {ledgerCapacity(prepared: CapturedSource) {
        assert.deepEqual(capturedDuckDBConfiguration(prepared), {kind: 'broad', value: f.broad});
        return {...capturedDuckDBPhysicalCapacity(prepared), capacity: capacities[task]};
      }, async open(options: Parameters<AdapterOpen>[0]) {
        order.push(`open-${task}`); assert.equal(options.ledger, ledger);
        assert.equal(options.sourceAccess, accesses[task]);
        const configuration = capturedDuckDBConfiguration(options.preparedSource) as Readonly<{value: unknown}>;
        assert.equal(configuration.value, f.broad);
        if (task === 1) throw acquisitionFailure(new Error('second source failed'), 'stopped');
        const capture = {}, original = {evidence: {}, prepared: false};
        sourceOriginals.set(capture, original);
        return {capture, occurrence, checkedSource: {sourceDataPolicyCid: 'policy'},
          acquisition: {selection: options.preparedSource.selection},
          async prepareSourceEvidenceOriginal(options: Readonly<{effectiveDataPolicyCid: string}>) {
            assert.equal(options.effectiveDataPolicyCid, 'policy');
            assert.equal(original.prepared, false);
            original.prepared = true;
          },
          async close() { closes.push(0); if (cleanupBlocked) throw new Error('cleanup pending'); }};
      }}});
  }
  const moon = {...f.moon,
    clientProgramPrepareMultiCapturedLocalInstalledLedger(_owner: unknown,
      configurations: readonly unknown[], transfers: readonly bigint[], execution: readonly bigint[]) {
      order.push('ledger'); selections = configurations;
      assert.equal(configurations.length, 2);
      assert.ok(transfers.every(value => value > 0n));
      assert.ok(execution.every(value => value > 0n));
      return ledger;
    },
    clientProgramMultiCapturedLedgerUsage(value: unknown) {
      assert.equal(value, ledger);
      return ledgerUsageFields.map(() => 0n);
    },
  };
  // This partial dispatch fixture exercises acquisition failure and cleanup.
  const owner = installNodeClientDispatchOwner({moon,
    control: {runDefinitionRunId: () => 'run',
      takeSourceEvidenceOriginal(capture: object) {
        const original = sourceOriginals.get(capture);
        assert(original);
        assert.equal(original.prepared, true);
        sourceOriginals.delete(capture);
        return original.evidence;
      },
      runCancellationConfirmed: runtimeCore(cancellationMoon).publicationControl.runCancellationConfirmed},
    journal: {reservePhysicalStart: () => true,
      lookupRunDefinition: () => frame,
      lookupReconciliationState: () => undefined,
      markPhysicalClose(actualRef: DispatchRef, outcome: unknown, original: typeof frame) {
        assert.strictEqual(original, frame);
        stopped.push([actualRef, outcome]);
        frame = Object.freeze({...frame, physicalCloseConfirmed: true});
      }},
    store: {confirmCommittedIndex: async () => undefined},
    startRun: async () => ({kind: 'reserved', ref}), hostConnection: () => true,
    observed(event: unknown, detail: unknown) {diagnostics.push({event, detail});}, planFor: () => ({runDefinition: {wire: 'definition'}}),
    sourceProfile: {sources: []}, registry: '{}', values: '{}', fragment: '{}', ordered: '{}',
    now: () => '2026-10-03T00:00:00Z',
    checkpoints: {heldOrigin: () => undefined, acquisitionAccess: (_request: unknown, base: SourceAccess, occurrence?: SourceOccurrence) => {
      if (occurrence === undefined) return undefined;
      assert.equal(base, sourceAccess); return accesses[occurrence.task]; }, releaseAcquisition() {}},
    prepareAcquisition: async (_program: unknown, access: SourceAccess, occurrence: SourceOccurrence) => {
      order.push(`prepare-${occurrence.task}`);
      return prepareCapturedDuckDBSource({...f.options, sourceAccess: access, occurrence});
    },
    runPublished() { assert.fail('second-source failure cannot start computation'); },
  } as unknown as DispatchOptions);
  assert.equal(await owner.start({preparedProgram: f.preparedProgram, principalId: 'owner',
    connection: {}, requestId: 'request'}, {}, {ref, runDefinition: {wire: 'definition'},
    dispatchReserved: false, cancellationRequested: false} as DispatchStart[2],
  {preparedSources} as unknown as DispatchStart[3]), 'started');
  await owner.operation(ref);
  assert.deepEqual(order, ['prepare-0', 'prepare-1', 'ledger', 'open-0', 'open-1'],
    inspect(diagnostics, {depth: 3}));
  assert(selections);
  assert.equal(selections.length, capacities.length);
  for (const [index, capacity] of capacities.entries()) {
    assert.equal(selections[index], capacity);
  }
  assert.deepEqual(stopped, []);
  await assert.rejects(owner.drain(), {code: 'ClientDispatchCleanupPending'});
  cleanupBlocked = false;
  await owner.drain();
  assert.equal(stopped.length, 1);
  const closeCount = closes.length;
  await owner.drain();
  assert.equal(closes.length, closeCount);
  assert.deepEqual(order, ['prepare-0', 'prepare-1', 'ledger', 'open-0', 'open-1'],
    'cleanup retries do not reselect, reopen or recredit acquisition');
});
