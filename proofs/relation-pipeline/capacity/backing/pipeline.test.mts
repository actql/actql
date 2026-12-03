import test from 'node:test';
import assert from 'node:assert/strict';
import { pipelineBounds, inspectPipelineBacking } from './pipeline.mjs';
import { inputs } from '../model.mjs';
import { fixedCorpus } from '../../corpus.mjs';
// The restricted capacity proof retains the complete six-descriptor cohort.
import { corpusBaseline as registry } from '../../registry.mjs';
import { registrations } from '../../obligations.mjs';
import type {Case} from '../../engine.mjs';
import { mapBounds } from './maps.mjs';
import { nativeUnitFixture, nativeArrayUnitFixture } from './native-unit-fixture.mjs';
const cases = fixedCorpus(registry, registrations).filter(c => c.steps.filter(s => s.op === 'distinct').length === 1);
function observation(c: Case, target: string) {
  const b = pipelineBounds(c, registry, target);
  const arrayCapacity = Object.fromEntries(Object.entries(b).map(([k, v]) => [k, Number(v)])) as Record<keyof typeof b, number>;
  const maps = mapBounds(c, registry);
  const { keep, terms, outputRows, outputCells } = inputs(c, registry)[0];
  return { faults: [{ kind: 'capacity observation', event: 'checkpoint', arrayCapacity,
    metadataPreparation: { stepped: false, lookup: false, source: false, generatedField: -1, generatedSeen: 0, termColumn: false, nameCharge: false, snapshotEntries: 0, sourceEntries: 0,
      portPreparation: true, pendingPortNames: 0, completedPortNames: 0 } as Record<string, unknown>,
    mapCapacity: maps.capacity, mapEntries: maps.entries,
    ...(target === 'native' ? { nativeMaps: nativeUnitFixture(maps), nativeArrays: nativeArrayUnitFixture(b) } : {}),
    mapAliases: { inputBinding: false, inputProjection: false, bindingProjection: false },
    keep: Number(keep), terms: Number(terms),
    outputRows: Number(outputRows), outputCells: Number(outputCells) }] };
}
test('current buffer bounds follow the executed DISTINCT input, not realized duplicate counts or labels', () => {
  for (const c of cases) for (const target of ['js', 'wasm', 'native']) {
    const o = observation(c, target);
    const claim = inspectPipelineBacking(c, o, registry, target, target);
    assert.equal(claim.allocationBytes, false);
    assert.equal(claim.uniqueAllocationSum, false);
    assert.equal(claim.units, 'current fixed-buffer slots');
    const expanded = structuredClone(o);
    expanded.faults[0].arrayCapacity.keep += 1;
    assert.throws(() => inspectPipelineBacking(c, expanded, registry, target, target), /keep capacity exceeds independent input bound/);
  }
});
test('missing capacity, an expanded schema and a foreign execution are refused', () => {
  const c = cases[0], o = observation(c, 'native');
  assert.throws(() => inspectPipelineBacking(c, o, registry, 'wasm', 'native'), /another target/);
  const missing = structuredClone(o); delete (missing.faults[0] as Partial<typeof missing.faults[number]>).arrayCapacity;
  assert.throws(() => inspectPipelineBacking(c, missing, registry, 'native', 'native'), /Missing real state/);
  const expanded = structuredClone(o); expanded.faults[0].arrayCapacity.inputNames += 1;
  assert.throws(() => inspectPipelineBacking(c, expanded, registry, 'native', 'native'), /inputNames capacity exceeds/);
});
test('JS slot counts remain separate from independently bounded filled entries', () => {
  const c = cases.find(c => inputs(c, registry)[0].keep > 0n)!;
  const o = observation(c, 'js');
  const event = o.faults[0];
  assert(event.arrayCapacity.keep > event.keep);
  inspectPipelineBacking(c, o, registry, 'js', 'js');
  event.keep += 1;
  assert.throws(() => inspectPipelineBacking(c, o, registry, 'js', 'js'), /keep filled entries exceed independent input bound/);
  event.keep -= 1;
  event.arrayCapacity.keep = event.keep - 1;
  assert.throws(() => inspectPipelineBacking(c, o, registry, 'js', 'js'), /keep filled entries exceed observed slots/);
});

test('new retained metadata work is not silently admitted into the small DISTINCT byte scope', () => {
  const c = cases[0];
  for (const field of ['stepped', 'lookup', 'source', 'generatedField', 'generatedSeen', 'termColumn', 'nameCharge', 'snapshotEntries', 'sourceEntries']) {
    const o = observation(c, 'native');
    o.faults[0].metadataPreparation[field] = field === 'generatedField' ? 0 : field === 'generatedSeen' || field.endsWith('Entries') ? 1 : true;
    assert.throws(() => inspectPipelineBacking(c, o, registry, 'native', 'native'), /outside the admitted DISTINCT pilot/);
  }
});


test('completion-port name telemetry retains the separately reviewed width and transfer bounds', () => {
  const c = cases.find(c => pipelineBounds(c, registry, 'js').outputNames > 1n);
  assert(c);
  const width = Number(pipelineBounds(c, registry, 'js').outputNames);
  for (let names = 0; names <= width; names++) {
    const o = observation(c, 'js');
    o.faults[0].metadataPreparation.pendingPortNames = names;
    inspectPipelineBacking(c, o, registry, 'js', 'js');
  }
  const finished = observation(c, 'js');
  Object.assign(finished.faults[0].metadataPreparation,
    {portPreparation: false, pendingPortNames: 0, completedPortNames: width});
  inspectPipelineBacking(c, finished, registry, 'js', 'js');
  for (const change of [
    m => delete m.portPreparation,
    m => { m.portPreparation = 'true'; },
    m => { m.pendingPortNames = -1; },
    m => { m.pendingPortNames = 0.5; },
    m => { m.pendingPortNames = width + 1; },
    m => { m.completedPortNames = width + 1; },
    m => { m.completedPortNames = width; },
    m => { m.portPreparation = false; m.pendingPortNames = 1; },
    m => { m.portPreparation = false; m.completedPortNames = width - 1; },
    m => { m.unreviewedMetadataOwner = 0; },
  ] satisfies ((metadata: Record<string, unknown>) => unknown)[]) {
    const o = observation(c, 'js');
    change(o.faults[0].metadataPreparation);
    assert.throws(() => inspectPipelineBacking(c, o, registry, 'js', 'js'));
  }
});
