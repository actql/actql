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

type PrepareInput = Parameters<typeof prepareCapturedDuckDBSource>[0];
type PrepareMoon = PrepareInput['moon'];
type DispatchInput = Parameters<typeof installNodeClientDispatchOwner>[0];
type DispatchMoon = DispatchInput['moon'];
type Writable<Port> = {-readonly [Name in keyof Port]: Port[Name]};
type LocalFixtureMoon = Writable<PrepareMoon & Partial<DispatchMoon>>;
type Dispatch = ReturnType<typeof installNodeClientDispatchOwner>;
type RunRef = Parameters<Dispatch['operation']>[0];
type Origin = Awaited<ReturnType<typeof prepareCapturedDuckDBSource>>;
type CaptureOccurrence = NonNullable<PrepareInput['occurrence']>;
type TestFrame = Readonly<{cancellationRequested: boolean; revision: number; physicalCloseConfirmed: boolean; runDefinition: {wire: string}}>;
type SourceOriginal = {evidence: object; prepared: boolean};

const ok = (value: unknown) => ({$tag: 1, _0: value});
const limits = {maxRows: 100, maxCells: 200, maxTransportBytes: 10000,
  maxSqlBytes: 10000, maxParameters: 10, maxColumns: 2,
  memoryBytes: 1024 * 1024, threads: 1};
const sourceRef = 'connector://fixture/records#v';
function fixture({decision = 'dispatch', selected = 'nativeQuery'}:
  {decision?: 'dispatch' | 'hold' | 'deny'; selected?: string | null} = {}) {
  const calls: {selection: unknown[]}[] = [], preparedProgram = {}, preparedEffect = {}, requirement = {};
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
    clientProgramCheckInstalledDuckDBPlanning: cancellationMoon.clientProgramCheckInstalledDuckDBPlanning,
    duckdbNodeCapacityQuote: cancellationMoon.duckdbNodeCapacityQuote,
    clientProgramSelectInstalledDuckDBAcquisition: (...args: unknown[]) => {
      calls.push({selection: args}); return ok({});
    },
    clientProgramInstalledDuckDBSelectionDocument: () => JSON.stringify({
      status: selected === undefined ? 'deferred' : 'selected',
      selectedCandidate: selected, missing: [],
      candidates: [{candidate: 'nativeQuery'}, {candidate: 'broadQuery'}]}),
    clientProgramInstalledDuckDBDispatch: () => selected === 'nativeQuery' ? {acquisition: native, broad: false}
      : selected === 'broadQuery' ? {acquisition: broad, broad: true} : {code: 'InstalledSourceSelectionDeferred'},
    clientProgramCapturedNativeConfiguration: (value: unknown) => ({kind: 'native', value}),
    clientProgramCapturedBroadConfiguration: (value: unknown) => ({kind: 'broad', value}),
    clientProgramPrepareDuckDBAcquisition() { assert.fail('plural execution must use common selection'); },
  } as unknown as LocalFixtureMoon;
  const sourceAccess = {sourceRef, authorization: {authorize: async () => ({action: decision})}};
  const options = {moon, preparedProgram, registry: '{}', values: '{}', fragment: '{}', ordered: '{}',
    database: '/fixture.db', schema: 'main', table: 'records', sourceAccess,
    transportLimits: limits, acquisitionPlanning: {policy: 'priority', priority: ['nativeQuery', 'broadQuery']}} as unknown as PrepareInput;
  return {moon, calls, native, broad, preparedProgram, preparedEffect, options};
}

for (const selected of ['nativeQuery', 'broadQuery']) {
  test(`pure and Effect two-input preparation keep the selected ${selected} owner`, async () => {
    const f = fixture({selected});
    for (const effectful of [false, true]) for (const task of [0, 1]) {
      const prepared = await prepareCapturedDuckDBSource({...f.options,
        ...(effectful ? {preparedProgram: undefined, preparedEffect: f.preparedEffect} : {}),
        occurrence: {stage: task, input: 0, task}});
      assert.equal((prepared.selection as typeof prepared.selection & {selectedCandidate: string}).selectedCandidate, selected);
      assert.deepEqual(capturedDuckDBConfiguration(prepared),
        {kind: selected === 'nativeQuery' ? 'native' : 'broad', value: selected === 'nativeQuery' ? f.native : f.broad});
      assert.ok(capturedDuckDBPhysicalCapacity(prepared).executionBytes > 0n);
    }
    assert.equal(f.calls.filter(call => call.selection).length, 4);
    for (const {selection} of f.calls) {
      assert.deepEqual(selection.slice(1, 5), ['/fixture.db', 'main', 'records', sourceRef]);
      assert.notEqual(selection[8], undefined, 'the original checked priority reaches Common selection');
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
  f.moon.clientProgramInstalledDuckDBSelectionDocument = () => JSON.stringify({status: 'deferred',
    candidates: [{candidate: 'nativeQuery'}, {candidate: 'broadQuery'}], missing: ['cost']});
  await assert.rejects(prepareCapturedDuckDBSource({...f.options, acquisitionPlanning: undefined}),
    {code: 'InstalledSourceSelectionDeferred'});
  assert.equal(f.calls.filter(call => call.selection).length, 1);
});

test('resumed two-input preparations size one ledger before opening and keep first cleanup on second failure', async () => {
  const f = fixture({decision: 'hold', selected: 'broadQuery'});
  const sourceAccess = f.options.sourceAccess;
  const accesses = [0, 1].map(() => ({...sourceAccess,
    authorization: {authorize: async () => ({action: 'dispatch'})}}));
  const preparedSources: {occurrence: CaptureOccurrence; sourceAccess: PrepareInput['sourceAccess']; prepared: Origin;
    adapter: {ledgerCapacity(prepared: object): object; open(options: {ledger: unknown; sourceAccess: unknown; preparedSource: Origin}): Promise<unknown>}}[] = [];
  const order: string[] = [], closes: number[] = [], stopped: unknown[][] = [],
    diagnostics: {event: unknown; detail: unknown}[] = [], ledger = {}, ref = {runDefinitionCid: 'run'} as RunRef;
  const capacities = [Object.freeze({}), Object.freeze({})];
  let cleanupBlocked = true, selections: readonly unknown[];
  let frame: TestFrame = Object.freeze({cancellationRequested: false, revision: 1,
    physicalCloseConfirmed: false, runDefinition: {wire: 'definition'}});
  const sourceOriginals = new Map<object,SourceOriginal>();
  for (let task = 0; task < 2; task++) {
    const occurrence = {stage: task, input: 0, task};
    preparedSources.push({occurrence, sourceAccess,
      prepared: await prepareCapturedDuckDBSource({...f.options, occurrence}),
      adapter: {ledgerCapacity(prepared) {
        assert.deepEqual(capturedDuckDBConfiguration(prepared), {kind: 'broad', value: f.broad});
        return {...capturedDuckDBPhysicalCapacity(prepared), capacity: capacities[task]};
      }, async open(options) {
        order.push(`open-${task}`); assert.equal(options.ledger, ledger);
        assert.equal(options.sourceAccess, accesses[task]);
        assert.equal((capturedDuckDBConfiguration(options.preparedSource) as {value: object}).value, f.broad);
        if (task === 1) throw acquisitionFailure(new Error('second source failed'), 'stopped');
        const capture = {}, original = {evidence: {}, prepared: false};
        sourceOriginals.set(capture, original);
        return {capture, occurrence, checkedSource: {sourceDataPolicyCid: 'policy'},
          acquisition: {selection: options.preparedSource.selection},
          async prepareSourceEvidenceOriginal(options: {effectiveDataPolicyCid: string}) {
            assert.equal(options.effectiveDataPolicyCid, 'policy');
            assert.equal(original.prepared, false);
            original.prepared = true;
          },
          async close() { closes.push(0); if (cleanupBlocked) throw new Error('cleanup pending'); }};
      }}});
  }
  f.moon.clientProgramPrepareMultiCapturedLocalInstalledLedger = (_owner: unknown, configurations: readonly unknown[], transfers: readonly bigint[], execution: readonly bigint[]) => {
    order.push('ledger'); selections = configurations;
    assert.equal(configurations.length, 2);
    assert.ok(transfers.every(value => value > 0n));
    assert.ok(execution.every(value => value > 0n));
    return ledger;
  };
  f.moon.clientProgramMultiCapturedLedgerUsage = (value: unknown) => {
    assert.equal(value, ledger);
    return ledgerUsageFields.map(() => 0n);
  };
  const owner = installNodeClientDispatchOwner({moon: f.moon,
    control: {runDefinitionRunId: () => 'run',
      takeSourceEvidenceOriginal(capture: object) {
        const original = sourceOriginals.get(capture);
        assert.equal(original?.prepared, true);
        sourceOriginals.delete(capture);
        return original.evidence;
      },
      runCancellationConfirmed: runtimeCore(cancellationMoon).publicationControl.runCancellationConfirmed},
    journal: {reservePhysicalStart: () => true,
      lookupRunDefinition: () => frame,
      lookupReconciliationState: () => undefined,
      markPhysicalClose(actualRef: unknown, outcome: unknown, original: TestFrame) {
        assert.strictEqual(original, frame);
        stopped.push([actualRef, outcome]);
        frame = Object.freeze({...frame, physicalCloseConfirmed: true});
      }},
    store: {confirmCommittedIndex: async () => undefined},
    startRun: async () => ({kind: 'reserved', ref}), hostConnection: () => true,
    observed(event: unknown, detail: unknown) {diagnostics.push({event, detail});}, planFor: () => ({runDefinition: {wire: 'definition'}}),
    sourceProfile: {sources: []}, registry: '{}', values: '{}', fragment: '{}', ordered: '{}',
    now: () => '2026-10-03T00:00:00Z',
    checkpoints: {heldOrigin: () => undefined, acquisitionAccess: (_request: unknown, base: unknown, occurrence: CaptureOccurrence | undefined) => {
      if (occurrence === undefined) return undefined;
      assert.equal(base, sourceAccess); return accesses[occurrence.task]; }, releaseAcquisition() {}},
    prepareAcquisition: async (_program: unknown, access: PrepareInput['sourceAccess'], occurrence: CaptureOccurrence) => {
      order.push(`prepare-${occurrence.task}`);
      return prepareCapturedDuckDBSource({...f.options, sourceAccess: access, occurrence});
    },
    runPublished() { assert.fail('second-source failure cannot start computation'); },
  } as unknown as DispatchInput);
  assert.equal(await owner.start({preparedProgram: f.preparedProgram, principalId: 'owner',
    connection: {}, requestId: 'request'}, {}, {ref, runDefinition: {wire: 'definition'},
    dispatchReserved: false, cancellationRequested: false} as Parameters<typeof owner.start>[2], {preparedSources} as unknown as Parameters<typeof owner.start>[3]), 'started');
  await owner.operation(ref);
  assert.deepEqual(order, ['prepare-0', 'prepare-1', 'ledger', 'open-0', 'open-1'],
    inspect(diagnostics, {depth: 3}));
  assert.equal(selections!.length, capacities.length);
  for (const [index, capacity] of capacities.entries()) {
    assert.equal(selections![index], capacity);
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
