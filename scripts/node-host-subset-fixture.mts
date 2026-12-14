// Run only in a copied tree with no installed Connector dependencies.
import assert from 'node:assert/strict';
import {runCapturedInternalStrategy, runCapturedStrategy} from
  '../adapters/host-node/entry.mjs';
import {checked} from '../adapters/host-common/runtime-result.mjs';
import {runtimeCore} from '../adapters/host-common/runtime-core.mjs';
import {installCompletionObserver} from '../adapters/host-common/completion-observer.mjs';

type SubsetFixture = {
  prepareSubset(mode: number): unknown;
  prepareSortTake(): unknown;
  prepareEventsSession(): unknown;
  subsetHost(selection: unknown): object;
  closeSubset(selection: unknown): void;
};
const fixture: SubsetFixture = await import(new URL(
  '../_build/js/release/build/node_host_conformance/node_host_conformance.js', import.meta.url).href);
const moon: unknown = await import(new URL(
  '../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', import.meta.url).href);
type Execution = Awaited<ReturnType<typeof runCapturedStrategy>>;
type FixtureUsage = {transferredBytes: bigint; heldBytes: bigint; reservedExecutionBytes: bigint};

// The named Result selects the same original producer in the managed and
// reference-only modes. Read while the original execution still owns it.
const resultLimits = Object.freeze({
  maxRows: 100, maxValueNodes: 1000, maxValueTextBytes: 10000,
  maxValueDepth: 20, maxValueWork: 100000, maxWireBytes: 100000,
  maxWireNodes: 1000, maxWireDepth: 20, maxColumns: 20, maxOrderWork: 10000,
  maxLogicalWireBytes: 100000, maxLogicalWireNodes: 1000,
  maxLogicalWireDepth: 20, maxSchemaFields: 20, maxSchemaBytes: 10000,
  maxSchemaNodes: 1000, maxSchemaDepth: 20, maxBatchBytes: 4096,
  maxResultFields: 20, maxResultMappingWork: 1000, maxResultOrderWork: 1000,
  maxResultWorkspaceEntries: 1000,
});
const {outputExportControl} = runtimeCore(moon);
const resultIndex = 1;
const resultOccurrence = Object.freeze({name: 'c', task: 3});
type RetainedRead = (accept: (row: string) => void) => Promise<unknown>;

function observeNamedResult() {
  let readRetained: RetainedRead | undefined;
  const observer = installCompletionObserver((event: Readonly<{task: number; readRetained?: RetainedRead}>) => {
    if (event.task === resultOccurrence.task) readRetained = event.readRetained;
  });
  return {observer, async read(setup: object, execution: Execution): Promise<unknown> {
    assert.deepEqual(execution.resultInventory[resultIndex], resultOccurrence);
    if (readRetained !== undefined) {
      const rows: unknown[] = [];
      await readRetained(row => { rows.push(JSON.parse(row)); });
      return rows;
    }
    // The reference-only producer already owns an exportable checked Result.
    const original = await outputExportControl.beginResult(setup, resultIndex, resultLimits);
    try {
      const batches: string[] = [];
      for (let batch = outputExportControl.next(original); batch !== undefined; batch = outputExportControl.next(original)) {
        batches.push(batch);
      }
      batches.push(outputExportControl.finish(original));
      return JSON.parse(batches.join(''));
    } finally {
      outputExportControl.cancel(original);
    }
  }};
}

for (const mode of [0,1,2]) {
  const scenario = checked(fixture.prepareSubset(mode));
  const setup = fixture.subsetHost(scenario);
  const selected = observeNamedResult();
  let result;
  try {
    const unused = new Proxy({}, {get() { assert.fail('unused configuration inspected'); }});
    result = await runCapturedStrategy(setup, {duckdb: unused}, undefined, selected.observer);
    assert.equal(result.status,'host-tasks-completed');
    assert.equal(result.completed.length,3);
    // Task 3 publishes Named Result c.
    assert.deepEqual(await selected.read(setup, result), [{id: 3}]);
    // Managed Local bridges its inputs; the reference module reads in place.
    if (mode === 1) assert.equal((result.usage() as FixtureUsage).transferredBytes, 0n);
    else assert.ok((result.usage() as FixtureUsage).transferredBytes > 0n);
  } finally { result?.close(); fixture.closeSubset(scenario); }
  assert.equal(await result.cleanup(),true);
  assert.equal((result.usage() as FixtureUsage).heldBytes,0n);
  assert.equal((result.usage() as FixtureUsage).reservedExecutionBytes,0n);
}
console.log('Local-only, reference-only and mixed standard entry passed without DuckDB dependencies.');
const sorted = checked(fixture.prepareSortTake());
const sortedSetup = fixture.subsetHost(sorted);
const sortedSelection = observeNamedResult();
let sortedResult;
try {
  sortedResult = await runCapturedStrategy(sortedSetup, undefined, undefined, sortedSelection.observer);
  assert.equal(sortedResult.status, 'host-tasks-completed');
  assert.equal(sortedResult.completed.length, 3);
  // Task 3 consumes the sorted take of task 1 and publishes it unchanged.
  assert.deepEqual(sortedResult.completed.map(item => item.outputRows),
    [2, 4, 2]);
  assert.deepEqual(await sortedSelection.read(sortedSetup, sortedResult), [{id: 4}, {id: 4}]);
  assert.ok((sortedResult.usage() as FixtureUsage).transferredBytes > 0n);
} finally { sortedResult?.close(); fixture.closeSubset(sorted); }
assert.equal(await sortedResult.cleanup(), true);
assert.equal((sortedResult.usage() as FixtureUsage).heldBytes, 0n);
assert.equal((sortedResult.usage() as FixtureUsage).reservedExecutionBytes, 0n);
console.log('Checked sort/take and downstream consumer passed through the standard Local-only Host.');

const events = checked(fixture.prepareEventsSession());
let eventsResult;
try {
  eventsResult = await runCapturedInternalStrategy(
    fixture.subsetHost(events),
  );
  assert.equal(eventsResult.status, 'host-tasks-completed');
  // The session stays fused with its Relation projection, so no Carrier
  // task boundary remains.
  assert.deepEqual(
    eventsResult.completed.map(item => item.outputRepresentation),
    Array(4).fill('managed-local-memory'),
  );
  assert.deepEqual(
    eventsResult.completed.map(item => item.task),
    [1, 2, 3, 4],
  );
  assert.deepEqual(
    eventsResult.completed.map(item => item.outputRows),
    [3, 3, 3, 3],
  );
} finally {
  eventsResult?.close();
  fixture.closeSubset(events);
}
assert.equal(await eventsResult.cleanup(), true);
assert.equal((eventsResult.usage() as FixtureUsage).heldBytes, 0n);
assert.equal((eventsResult.usage() as FixtureUsage).reservedExecutionBytes, 0n);
console.log('Checked a registered Events provider through the standard Host.');
