import assert from 'node:assert/strict';
import test from 'node:test';
import {bindInstalledManagedSources} from './installed-managed-source.mjs';

test('whole Source capacity facade captures the original method and receiver without issuing a new Run', () => {
  const selection = {}, prepared = {}, contracts = {}, selected = {};
  const facts = {preparedProgram: prepared, sourceSelection: selection, installedContracts: contracts};
  const source = {prepare() {assert.fail('Capacity must not prepare a Source');},
    ledgerCapacity() {assert.fail('Capacity must not read a different reservation');}, managedCaptureCapacity() {},
    managedWholeSourceCapacity(value: unknown) {assert.equal(this, source); assert.equal(value, facts); return selected;}};
  const bound = bindInstalledManagedSources(source, () => assert.fail('Pre-Plan capacity cannot issue/adopt a Run'));
  source.managedWholeSourceCapacity = () => assert.fail('Original fixed method must be retained');
  assert.ok(bound && typeof bound.managedWholeSourceCapacity === 'function');
  assert.equal(Reflect.apply(bound.managedWholeSourceCapacity, bound, [facts]), selected);
});

type InstalledComputeRun = {value?: unknown; prepared: object; failure?: unknown};
const {clientNodePrepareManagedComputeWithInventory} = await import(new URL(
  '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', import.meta.url).href) as {
  clientNodePrepareManagedComputeWithInventory(record: object, installation: object,
    installedRuntime: object, runtime: object, prepared: object, request: object,
    manager: object, profile: object | undefined, ports: Readonly<{
      assert_current(): void;
      check(run: InstalledComputeRun, value: unknown): void;
      prepare(run: InstalledComputeRun): unknown;
    }>): unknown;
};

function computeInventoryFixture() {
  const installedRuntime = {}, manager = {}, prepared = {}, request = {}, value = {};
  const record: {computeRuns?: WeakMap<object, InstalledComputeRun>; computeLiveRuns?: Set<InstalledComputeRun>} = {};
  const installation: Pick<typeof record, 'computeRuns'> = {};
  let prepares = 0;
  const events: string[] = [];
  const register = (ports: Readonly<{
    assert_current?(): void;
    check?(run: InstalledComputeRun, live: unknown): void;
    prepare?(run: InstalledComputeRun): unknown;
  }> = {}, requested = request) => clientNodePrepareManagedComputeWithInventory(record, installation,
    installedRuntime, installedRuntime, prepared, requested, manager, undefined, {
      assert_current() {
        events.push('current');
        ports.assert_current?.();
      },
      check(run, actual) {
        assert.strictEqual(actual, value);
        events.push('check');
        ports.check?.(run, actual);
      },
      prepare(run) {
        prepares++;
        events.push('prepare');
        assert.strictEqual(record.computeRuns!.get(prepared), run);
        assert.strictEqual(installation.computeRuns, record.computeRuns);
        assert(record.computeLiveRuns!.has(run));
        if (ports.prepare !== undefined) return ports.prepare(run);
        run.value = value;
        return value;
      },
    });
  return {record, installedRuntime, prepared, request, value, events, register, prepares: () => prepares};
}

test('Compute keeps one original in the weak lookup and live inventory before preparation and during reuse', () => {
  const f = computeInventoryFixture();
  assert.strictEqual(f.register(), f.value);
  assert.deepEqual(f.events, ['current', 'prepare']);
  assert.strictEqual(f.register(), f.value);
  assert.deepEqual(f.events, ['current', 'prepare', 'current', 'check', 'current']);
  assert.throws(() => f.register({}, {}), {code: 'ForeignInstalledComputeRun'});
  assert.throws(() => f.register({check: () => {f.record.computeLiveRuns!.clear();}}),
    {code: 'ForeignInstalledComputeRun'});
  assert.equal(f.prepares(), 1);
});

test('Compute retains even an undefined preparation failure on its original live record', () => {
  for (const cause of [undefined, new Error('original prepare failure')]) {
    const f = computeInventoryFixture();
    for (let attempt = 0; attempt < 2; attempt++) {
      let rejected = false;
      try {
        f.register({prepare: () => {throw cause;}});
      } catch (error) {
        rejected = true;
        assert.strictEqual(error, cause);
      }
      assert.equal(rejected, true);
    }
    const original = f.record.computeRuns!.get(f.prepared)!;
    assert(Object.hasOwn(original, 'failure'));
    assert(f.record.computeLiveRuns!.has(original));
    assert.equal(f.prepares(), 1);
  }
});

test('Compute uses the last existing live slot and refuses a new original when that slot is filled', () => {
  const at = computeInventoryFixture();
  at.record.computeLiveRuns = new Set(Array.from({length: 4095}, () => ({prepared: {}})));
  assert.strictEqual(at.register(), at.value);
  assert.equal(at.record.computeLiveRuns.size, 4096);
  assert.strictEqual(at.register(), at.value);
  const full = computeInventoryFixture();
  full.record.computeLiveRuns = new Set(at.record.computeLiveRuns);
  assert.throws(full.register, {code: 'InstalledComputeRunLimit'});
  assert.equal(full.record.computeLiveRuns.size, 4096);
  assert.equal(full.record.computeRuns!.has(full.prepared), false);
  assert.equal(full.prepares(), 0);
});
