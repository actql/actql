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
const {clientNodePrepareManagedComputeWithInventory, clientNodePrepareManagedComputeOriginal, clientNodeCloseManagedRunInventory,
  clientNodeRetireManagedComputeWithInventory, clientNodeRetireUnfundedManagedCompute,
  clientNodeCleanupManagedComputePreparation} = await import(new URL(
  '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', import.meta.url).href) as {
  clientNodeRetireManagedComputeWithInventory(record: object, runtime: object, prepared: object,
    retire: (run: object, runs: object, live: object, original: {model: boolean; content: boolean}) => unknown): unknown;
  clientNodeRetireUnfundedManagedCompute(record: object, prepared: object, run: object, ports: Readonly<{
    finish_scope(): void;
    retire_value(value: object): void;
    cleanup_admission(admission: object): void;
    retire_original(original: object): void;
  }>): void;
  clientNodeCleanupManagedComputePreparation(run: object, ports: Readonly<{
    retire_explanation(): void;
    cleanup_serialization(value: object, serialization: object): unknown;
  }>): void;
  clientNodeCloseManagedRunInventory(record: object, ports: Readonly<{
    close_capture(resource: Readonly<{name: string}>): Promise<unknown>;
    close_content(resource: Readonly<{name: string}>): Promise<unknown>;
    content_pending(resource: Readonly<{name: string}>): boolean;
    finish_retirement(run: Readonly<{name: string}>): void;
    retire_plan(prepared: Readonly<{name: string}>): void;
    finish_scope(run: Readonly<{name: string}>): void;
    retire_value(run: Readonly<{name: string}>, value: unknown): void;
    cleanup_admission(run: Readonly<{name: string}>, admission: unknown): void;
  }>): Promise<void>;
  clientNodePrepareManagedComputeWithInventory(record: object, installation: object,
    installedRuntime: object, runtime: object, prepared: object, request: object,
    manager: object, profile: object | undefined, ports: Readonly<{
      assert_current(): void;
      check(run: InstalledComputeRun, value: unknown): void;
      prepare(run: InstalledComputeRun): unknown;
    }>): unknown;
  clientNodePrepareManagedComputeOriginal(run: Record<string, unknown>, runtime: object, prepared: object,
    request: object, manager: object, profile: object | undefined, invocation: unknown,
    journal: unknown, ports: Readonly<{
      original_request(): object;
      retain_capture(run: object): object;
      return_capture(run: object): void;
      assert_current(): void;
      checked(value: unknown): unknown;
    }>): unknown;
};

test('managed Compute uses the funded capture or the original admission with the same receivers', () => {
  const run: Record<string, unknown> = {};
  const events: string[] = [];
  const prepared = {}, request = {}, originalRequest = {}, acquisition = {}, admission = {}, value = {}, profile = {},
    journal = {}, retained = {}, artifact = {}, queryTimePreparation = {};
  const runtime = {
    clientProgramInstalledManagedRunRetire() {},
    clientProgramNodeManagedRunCleanup() {},
    clientProgramInstalledManagedRunCheck(held: object, input: object, requested: object) {
      assert.strictEqual(this, runtime);
      assert.deepEqual([held, input, requested], [value, prepared, request]);
      events.push('check');
    },
    clientProgramNodeManagedRunPrepare(original: object, input: object) {
      assert.strictEqual(this, runtime);
      assert.deepEqual([original, input], [acquisition, prepared]);
      events.push('prepare');
      return admission;
    },
    clientProgramInstalledManagedSourceFreeBegin(held: object, input: object, requested: object) {
      assert.strictEqual(this, runtime);
      assert.deepEqual([held, input, requested], [admission, prepared, request]);
      events.push('begin');
      return value;
    },
  };
  const ports = {
    original_request() {return originalRequest;},
    retain_capture(actual: object) {assert.strictEqual(actual, run); return retained;},
    return_capture(actual: object) {assert.strictEqual(actual, run); events.push('return capture');},
    assert_current() {events.push('current');},
    checked: (actual: unknown) => actual,
  };
  const manager = {
    adoptCapturePreparation(input: object, original: object, requested: object,
      use: () => object, invocation: (artifact: object) => object, witness: object) {
      assert.strictEqual(this, manager);
      assert.deepEqual([input, original, requested, witness], [prepared, originalRequest, request, journal]);
      assert.strictEqual(use(), retained);
      assert.strictEqual(invocation(artifact), acquisition);
      events.push('adopt');
      return {original: acquisition, value};
    },
    prepareRun(input: object) {
      assert.strictEqual(this, manager);
      assert.strictEqual(input, prepared);
      events.push('prepare original');
      return acquisition;
    },
  };
  const invocation = (input: object, requested: object, originalArtifact: object, holder: Record<string, unknown>) => {
    assert.deepEqual([input, requested, originalArtifact], [prepared, request, artifact]);
    assert.strictEqual(run.queryInvocation, holder);
    holder.queryTimePreparation = queryTimePreparation;
    return {retained: holder, original: acquisition};
  };
  assert.strictEqual(clientNodePrepareManagedComputeOriginal(run, runtime, prepared, request,
    manager, profile, invocation, journal, ports), value);
  assert.strictEqual(run.preparationFunded, true);
  assert.strictEqual(run.queryTimePreparation, queryTimePreparation);
  assert.deepEqual(events, ['adopt', 'return capture', 'current', 'check']);
  events.length = 0;
  const unfunded = {};
  assert.strictEqual(clientNodePrepareManagedComputeOriginal(unfunded, runtime, prepared, request,
    manager, undefined, undefined, undefined, ports), value);
  assert.deepEqual(events, ['prepare original', 'current', 'prepare', 'begin', 'current', 'check']);
});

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

test('Compute shutdown closes captures first and keeps the live order and branches of original children', async () => {
  const events: string[] = [];
  const closedContent = {name: 'closed content', closed: true, contentCleanup: {name: 'content'}};
  const closedCapture = {preparationKind: 'effect-capture-recovery', closed: true, resources: {name: 'closed capture'}};
  const readyCapture = {preparationKind: 'effect-capture-recovery', resources: {name: 'capture'}};
  const finishing = {name: 'finishing', finishRetirement() {}};
  const planned = {name: 'plan', preparationKind: 'model-plan', prepared: {name: 'plan original'}};
  const computed = {name: 'compute', value: {}, preAdmissionRefusal: {}};
  const admitted = {name: 'admission', admission: {}, preAdmissionRefusal: {}};
  const live = new Set<object>([closedContent, finishing, computed, closedCapture, readyCapture, admitted]);
  await clientNodeCloseManagedRunInventory({computeLiveRuns: live}, {
    async close_capture(resource) {events.push(resource.name); return true;},
    async close_content(resource) {events.push(resource.name); return true;},
    content_pending(resource) {events.push(resource.name + ' checked'); return false;},
    finish_retirement(run) {events.push(run.name); live.delete(run); live.add(planned);},
    retire_plan(prepared) {events.push(prepared.name);},
    finish_scope(run) {events.push(run.name + ' scope');},
    retire_value(run, value) {assert.strictEqual(value, computed.value); events.push(run.name + ' retired');},
    cleanup_admission(run, admission) {assert.strictEqual(admission, admitted.admission); events.push(run.name + ' returned');},
  });
  assert.deepEqual(events, ['capture', 'content', 'content checked', 'finishing', 'compute scope',
    'compute retired', 'admission scope', 'admission returned', 'plan original']);
  assert.deepEqual(computed, {name: 'compute', value: computed.value, closed: true, preAdmissionRefusal: undefined});
  assert.deepEqual(admitted, {name: 'admission', admission: admitted.admission, closed: true, preAdmissionRefusal: undefined});
});

test('Compute shutdown preserves the original refusal and does not start later child cleanup', async () => {
  const marker = new Error('original physical refusal');
  const run = {preparationKind: 'effect-capture-recovery', resources: {name: 'capture'}};
  const live = new Set([run, {preparationKind: 'keyed-content-plan', resources: {name: 'plan'}}]);
  const unchanged = () => assert.fail('Do not close later children');
  const refused = async () => {throw marker;};
  const ports = {
    close_capture: refused,
    close_content: unchanged,
    content_pending: unchanged,
    finish_retirement: unchanged,
    retire_plan: unchanged,
    finish_scope: unchanged,
    retire_value: unchanged,
    cleanup_admission: unchanged,
  };
  await assert.rejects(clientNodeCloseManagedRunInventory({computeLiveRuns: live}, ports), error => error === marker);
  assert(live.has(run));
  await assert.rejects(clientNodeCloseManagedRunInventory({computeLiveRuns: live}, {
    ...ports, close_capture: async () => false,
  }), {code: 'EffectCaptureResourceCleanupPending'});
  assert.equal(live.size, 2);
});

test('Unfunded retirement leaves a failed same-Request Effect parent with its producer', () => {
  const prepared = {}, original = {}, admission = {}, value = {};
  const marker = new Error('physical cleanup pending');
  const run: {preparationKind: string; original: object; admission: object; requestInput: object; value?: object} = {
    preparationKind: 'effect-plan', original, admission, requestInput: {},
  };
  const record = {computeRuns: new WeakMap([[prepared, run]]), computeLiveRuns: new Set([run])};
  const events: string[] = [];
  const ports = {
    finish_scope() {events.push('scope');},
    retire_value(retired: object) {assert.strictEqual(retired, value); events.push('value');},
    cleanup_admission(returned: object) {assert.strictEqual(returned, admission); events.push('admission');},
    retire_original(retired: object) {assert.strictEqual(retired, original); events.push('original');},
  };
  assert.throws(() => clientNodeRetireUnfundedManagedCompute(record, prepared, run, {
    ...ports, cleanup_admission() {throw marker;},
  }), error => error === marker);
  assert.strictEqual(record.computeRuns.get(prepared), run);
  assert.ok(record.computeLiveRuns.has(run));
  assert.strictEqual(run.original, original);
  clientNodeRetireUnfundedManagedCompute(record, prepared, run, ports);
  assert.deepEqual(events.splice(0), ['scope', 'scope', 'admission']);
  assert.ok(!record.computeRuns.has(prepared) && !record.computeLiveRuns.has(run));

  Object.assign(run, {preparationKind: 'effect-plan', original, admission, value, requestInput: {}});
  record.computeRuns.set(prepared, run); record.computeLiveRuns.add(run);
  clientNodeRetireUnfundedManagedCompute(record, prepared, run, ports);
  assert.deepEqual(events, ['scope', 'value', 'original']);
  assert.ok(!record.computeRuns.has(prepared) && !record.computeLiveRuns.has(run));
});

test('Funded Model retirement records an acknowledged serialization cleanup only once', () => {
  const value = {}, serialization = {};
  const run = {preparationKind: 'model-plan', value, serialization, serializationCleaned: false};
  const events: string[] = [];
  let acknowledgment: unknown = {truthy: true};
  const ports = {
    retire_explanation() {events.push('explanation');},
    cleanup_serialization(observed: object, prefix: object) {
      assert.strictEqual(observed, value);
      assert.strictEqual(prefix, serialization);
      events.push('serialization');
      return acknowledgment;
    },
  };
  assert.throws(() => clientNodeCleanupManagedComputePreparation(run, ports),
    {code: 'InstalledContentRunCleanupPending'});
  assert.equal(run.serializationCleaned, false);
  acknowledgment = true;
  clientNodeCleanupManagedComputePreparation(run, ports);
  assert.equal(run.serializationCleaned, true);
  clientNodeCleanupManagedComputePreparation(run, ports);
  assert.deepEqual(events, ['explanation', 'serialization', 'explanation', 'serialization', 'explanation']);
});

test('Compute retirement checks all guards before marking and releases the original markers after refusal', () => {
  const runtime = {}, prepared = {}, contentPreparation = {}, marker = new Error('original retirement failure');
  const run: {runtime: object; prepared: object; preparationKind: string; contentPreparation: object;
    retiringContent: boolean; retiringModel?: boolean} = {
    runtime, prepared, preparationKind: 'model-plan', contentPreparation, retiringContent: true,
  };
  const computeRuns = new WeakMap([[prepared, run]]), computeLiveRuns = new Set([run]);
  const record = {computeRuns, computeLiveRuns};
  const unexpected = () => assert.fail('A pending retirement must not call physical cleanup');
  assert.throws(() => clientNodeRetireManagedComputeWithInventory(record, runtime, prepared, unexpected),
    {code: 'InstalledContentRunCleanupPending'});
  assert.equal(Object.hasOwn(run, 'retiringModel'), false);

  run.retiringContent = false;
  assert.throws(() => clientNodeRetireManagedComputeWithInventory(record, runtime, prepared,
    (original, runs, live, phase) => {
      assert.strictEqual(original, run);
      assert.strictEqual(runs, computeRuns);
      assert.strictEqual(live, computeLiveRuns);
      assert(phase.model && phase.content);
      assert.equal(run.retiringModel, true);
      assert.equal(run.retiringContent, true);
      assert.throws(() => clientNodeRetireManagedComputeWithInventory(record, runtime, prepared, unexpected),
        {code: 'InstalledModelCleanupPending'});
      run.preparationKind = 'serialization-plan';
      throw marker;
    }), cause => cause === marker);
  assert.equal(run.retiringModel, false);
  assert.equal(run.retiringContent, false);
});
