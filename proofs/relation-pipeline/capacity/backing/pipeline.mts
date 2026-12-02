import assert from 'node:assert/strict';
import { inputs } from '../model.mjs';
import { currentSlotsCeiling } from './model.mjs';
import { inspectPipelineMaps, type MapFault } from './maps.mjs';
import type {Case, Registry} from '../../engine.mjs';
import { inspectNativeArrays, type ArrayName } from './native-array.mjs';
// Dimensions come from the independent oracle applied to the executed case.
// Each bound concerns a current container, not a sum of unique allocations.
type ArrayBounds = Record<ArrayName | 'keep' | 'terms' | 'outputRows' | 'outputCells' |
  'outputMaxRow' | 'values' | 'slotRoots' | 'outputRow' | 'checkedRow' | 'captureRow', bigint>;
function pipelineInput(testCase: Case, registry: Registry) {
  const obligations = inputs(testCase, registry);
  assert.equal(obligations.length, 1);
  return obligations[0];
}
function arrayBounds({ rows: n, width: w }: ReturnType<typeof pipelineInput>): ArrayBounds {
  const grown = currentSlotsCeiling;
  return {
    inputNames: BigInt(w), outputNames: BigInt(w), snapshot: 0n, rowSources: 0n,
    keep: grown(n), terms: grown(w), sortedIndices: grown(n),
    outputRows: grown(n), outputCells: BigInt(n) * grown(w),
    outputMaxRow: n === 0 ? 0n : grown(w),
    values: grown(w), slotRoots: grown(w), outputRow: grown(w),
    checkedRow: grown(w), captureRow: grown(w),
  };
}
export function pipelineBounds(testCase: Case, registry: Registry, target: string): ArrayBounds {
  assert(['js', 'wasm', 'native'].includes(target));
  return arrayBounds(pipelineInput(testCase, registry));
}

type PipelineFault = MapFault & Readonly<{
  metadataPreparation?: Readonly<Record<string, unknown>>;
  arrayCapacity?: Record<keyof ReturnType<typeof pipelineBounds>, number>;
  nativeArrays?: Parameters<typeof inspectNativeArrays>[0];
}>;
type PipelineObservation = Readonly<{faults: readonly PipelineFault[]}>;
type PipelineInspection = {target: string; observations: number; units: string;
  uniqueAllocationSum: boolean; allocationBytes: boolean;
  conditionalNativeRequestedExtent?: ReturnType<typeof inspectPipelineMaps>['conditionalNativeRequestedExtent'];
  selectedNativeArrayExtents?: ReturnType<typeof inspectNativeArrays>[]};
export function inspectPipelineBacking(testCase: Case, observation: PipelineObservation, registry: Registry,
  requestedTarget: string, executionTarget: string): PipelineInspection {
  assert.equal(executionTarget, requestedTarget, 'Backing execution belongs to another target');
  const maps = inspectPipelineMaps(testCase, observation, registry, requestedTarget, executionTarget);
  const input = pipelineInput(testCase, registry);
  const bounds = arrayBounds(input);
  const events = observation.faults.filter(e => e.kind === 'capacity observation' &&
    (['start', 'checkpoint', 'before-cleanup', 'after-cleanup'] as readonly unknown[]).includes(e.event));
  assert(events.length > 0, 'Missing actual container-capacity observations');
  const selectedArrayExtents: ReturnType<typeof inspectNativeArrays>[] = [];
  for (const e of events) {
    const { portPreparation, pendingPortNames, completedPortNames, ...metadataPreparation } = e.metadataPreparation!;
    assert.deepEqual(metadataPreparation, { stepped: false, lookup: false, source: false, generatedField: -1, generatedSeen: 0, termColumn: false, nameCharge: false,
      snapshotEntries: 0, sourceEntries: 0 }, 'Metadata preparation lies outside the admitted DISTINCT pilot');
    // The reviewed completionPreparationScope keeps port-name backing outside
    // this selected Array census. Check its existing width/transfer law without
    // weakening the exact refusal of other unmodeled metadata work above.
    assert.equal(typeof portPreparation, 'boolean', 'Missing completion-port preparation state');
    for (const count of [pendingPortNames, completedPortNames]) {
      assert(Number.isSafeInteger(count) && (count as number) >= 0, 'Invalid completion-port name count');
    }
    assert(BigInt(pendingPortNames as number) + BigInt(completedPortNames as number) <= bounds.outputNames,
      'Completion-port names exceed independent schema width');
    assert(portPreparation ? completedPortNames === 0 : pendingPortNames === 0,
      'Completion-port names have overlapping preparation/finished owners');
    assert(completedPortNames === 0 || BigInt(completedPortNames as number) === bounds.outputNames,
      'Finished completion-port names differ from independent schema width');
    assert(e.arrayCapacity, 'Missing real state Array capacity');
    assert.deepEqual(Object.keys(e.arrayCapacity).sort(), Object.keys(bounds).sort());
    for (const [name, ceiling] of Object.entries(bounds)) {
      const actual = e.arrayCapacity[name as keyof typeof bounds];
      assert(Number.isSafeInteger(actual) && actual >= 0, 'Invalid observed capacity');
      assert(BigInt(actual) <= ceiling, `${name} capacity exceeds independent input bound`);
    }
    // makei(width, ...) has exactly width slots on every admitted target.
    assert.equal(BigInt(e.arrayCapacity.inputNames), bounds.inputNames);
    assert.equal(BigInt(e.arrayCapacity.outputNames), bounds.outputNames);
    if (requestedTarget === 'native') {
      selectedArrayExtents.push(inspectNativeArrays(e.nativeArrays, e.arrayCapacity, bounds));
    } else assert.equal(e.nativeArrays, undefined, 'Native Array descriptors belong to another target');
    for (const name of ['keep', 'terms', 'outputRows', 'outputCells'] as const) {
      const filled = e[name];
      assert(filled !== undefined && Number.isSafeInteger(filled) && filled >= 0, 'Invalid filled entry count');
      assert(BigInt(filled) <= input[name], `${name} filled entries exceed independent input bound`);
      assert(filled <= e.arrayCapacity[name], `${name} filled entries exceed observed slots`);
    }
  }
  return { target: requestedTarget, observations: events.length,
    units: 'current fixed-buffer slots',
    uniqueAllocationSum: false, allocationBytes: false,
    ...(maps.conditionalNativeRequestedExtent ? {
      conditionalNativeRequestedExtent: maps.conditionalNativeRequestedExtent,
      selectedNativeArrayExtents: selectedArrayExtents,
    } : {}) };
}
