import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {parse, type AnyNode, type Identifier} from 'acorn';
import {runtimeCore} from '../host-common/runtime-core.mjs';

// Execute the actual installed method with its closed surrounding originals.
// Nominal Core ports below check forwarding/order only, never grant a Run.
const text = readFileSync(new URL('./ordinary-source-managed.mjs', import.meta.url), 'utf8');
const ast = parse(text, {ecmaVersion: 'latest', sourceType: 'module'});
let method: string | undefined, keyedReadMethod: string | undefined;
function visit(node: unknown) {
  if (!node || typeof node !== 'object') return;
  const value = node as AnyNode;
  if (value.type === 'Property' && value.method && (value.key as Identifier).name === 'adoptEffectPreparation') {
    assert.equal(method, undefined); method = text.slice(value.start, value.end);
  }
  if (value.type === 'Property' && value.method && (value.key as Identifier).name === 'prepareKeyedRead') {
    assert.equal(keyedReadMethod, undefined); keyedReadMethod = text.slice(value.start, value.end);
  }
  for (const child of Object.values(value)) {
    if (Array.isArray(child)) child.forEach(visit);
    else if (child && typeof child === 'object') visit(child);
  }
}
visit(ast); assert.equal(typeof method, 'string');
function fixture({refuse = false} = {}) {
  const prepared = {}, request = {}, identity = {}, plan = {}, holder = {}, receipt = {},
    parent = {}, original = {}, value = {}, compiled = {}, definition = {}, compilation = {},
    acquisition = {}, graph = {}, runtime = {};
  const events: string[] = [];
  const runs = new WeakMap<object, object>(), liveRuns = new Set<object>();
  const producer: {receipt: object; liveRuns: number; preparation?: object} = {receipt, liveRuns: 0};
  const state: {prepared: object; holder: object; compilationKind: string; context: {runtime: object};
    parent: object; original: object; effectKeyedPlan: object; preparationFailed?: boolean;
    effectBorrowMethods?: {clientProgramEffectPreparationInputRead: (holder: unknown) => object;
      clientProgramPrepareRequestEffectKeyedOriginal(): void;
      clientProgramCompleteRequestEffectPreparation(...args: unknown[]): {_0: undefined};
      clientProgramAdoptRequestEffectPreparation(...args: unknown[]): {_0: object}}} = {prepared, holder, compilationKind: 'effectful', context: {runtime},
    parent, original, effectKeyedPlan: graph};
  producer.preparation = state;
  state.effectBorrowMethods = {
    clientProgramEffectPreparationInputRead: h => {assert.strictEqual(h, holder); return prepared;},
    clientProgramPrepareRequestEffectKeyedOriginal: () => {},
    clientProgramCompleteRequestEffectPreparation: (...args: unknown[]) => {
      assert.deepEqual(args, [parent, receipt, plan]); events.push('complete'); return {_0: undefined};
    },
    clientProgramAdoptRequestEffectPreparation: (...args: unknown[]) => {
      assert.deepEqual(args, [parent, identity]); events.push('adopt'); return {_0: value};
    },
  };
  const ports = {current() {}, producerForRequest: (actual: unknown) => {assert.strictEqual(actual, request); return producer;},
    fail: (code: string) => {throw Object.assign(new Error(code), {code});}, runs, liveRuns,
    pendingRunRegistrations: new Set(), checked: <T,>(result: {_0: T}) => result._0,
    runtimeCore: (actual: unknown) => {
      assert.strictEqual(actual, runtime);
      return {publicationControl: {bindCheckedClientRequestEffectKeyedOriginal(...args: unknown[]) {
        assert.deepEqual(args, [parent, receipt, plan, compilation, compiled, definition,
          graph, acquisition, state.effectBorrowMethods!.clientProgramPrepareRequestEffectKeyedOriginal]);
        events.push('bind'); if (refuse) throw undefined;
      }}};
    }};
  const invoke: (...args: object[]) => {value: object} = new Function(...Object.keys(ports), 'return ({' + method + '}).adoptEffectPreparation;')(...Object.values(ports));
  const args = [prepared, request, identity, plan, {graph, acquisition, compiled, compilation, runDefinition: definition}];
  return {invoke: () => invoke(...args), events, value, state, runs, prepared, liveRuns};
}

test('keyed Effect adoption borrows its same runtime before binding and original completion', () => {
  const f = fixture(), run = f.invoke();
  assert.strictEqual(run.value, f.value);
  assert.strictEqual(f.runs.get(f.prepared), run);
  assert.deepEqual(f.events, ['bind', 'complete', 'adopt']);
});

test('keyed Effect adoption retains undefined original bind failure and cannot retry completion', () => {
  const f = fixture({refuse: true});
  let caught = false;
  try {f.invoke();} catch (cause) {caught = true; assert.strictEqual(cause, undefined);}
  assert(caught); assert.equal(f.state.preparationFailed, true);
  assert.throws(f.invoke, cause => cause === undefined);
  assert.deepEqual(f.events, ['bind']); assert.equal(f.liveRuns.size, 0);
});


function keyedReadFixture({replace = false} = {}) {
  const prepared = {}, identity = {}, original = {}, operationPlan = {}, declaration = {}, request = {};
  const keyedPreparation: Readonly<{requestIdentity?: object}> = Object.freeze({requestIdentity: identity});
  const run = {effectful: true, purpose: 'source-compute', model: undefined, keyedPreparation,
    value: original, operationPlan, children: [] as {request: object}[],
    producer: {preparation: {effectPlan: operationPlan, context: {runtime: {
      clientProgramInstalledEffectManagedOperationPlan(value: unknown, actual: unknown, key: unknown) {
        assert.deepEqual([value, actual, key], [original, prepared, identity]);
        if (replace) run.keyedPreparation = {};
        return {_0: operationPlan};
      },
    }}}}};
  const ports = {runFor: (actual: unknown) => {assert.strictEqual(actual, prepared); return run;},
    project: true, bundle: {sources: [{declaration}]}, checked: <T,>(result: {_0: T}) => result._0,
    fail: (code: string) => {throw Object.assign(new Error(code), {code});},
    closeChild: async (child: {closed?: boolean}) => {child.closed = true; return {pending: false};},
    captureReader: () => {}, readBytes: () => assert.fail('No file read belongs to control construction')};
  const invoke: (...args: object[]) => {status(): {pending: boolean}; retainChild(value: object): void;
    close(): Promise<{pending: boolean}>} = new Function(...Object.keys(ports), 'return ({' + keyedReadMethod + '}).prepareKeyedRead;')(...Object.values(ports));
  return {run, invoke: () => invoke(prepared, declaration, original, request), request};
}

test('Source-only keyed child uses the same current managed parent without a Model Scope', async () => {
  const f = keyedReadFixture(), child = f.invoke();
  assert.equal(f.run.children.length, 1);
  assert.strictEqual(f.run.children[0].request, f.request);
  assert.equal(child.status().pending, true);
  child.retainChild({});
  assert.equal((await child.close()).pending, false);
});

test('Source-only keyed child refuses a replaced parent tuple before retaining a child', () => {
  const f = keyedReadFixture({replace: true});
  assert.throws(f.invoke, {code: 'InstalledSourcePreparationMismatch'});
  assert.deepEqual(f.run.children, []);
});

const ok = (value: unknown) => ({$tag: 1, _0: value});

function capturedInputFixture() {
  const native = {}, definitionToken = {}, admission = {}, allowed = {},
    parent = {}, prepared = {}, request = {}, graph = {}, keyed = {}, original = {}, read = {};
  const calls: string[] = [];
  const limits = {maxEntries: 2, maxNameBytes: 32, maxBytes: 4096, maxWork: 1000};
  // The runtime ports supply opaque Core originals. The real adapter owns the
  // Definition and compilation views and unwraps them at capture ingress.
  const control = runtimeCore({
    strategyRemoteManagedOutputEvidenceKind: () => 'fixture metadata',
    clientProgramAllowedEffectRunAdmission(value: unknown) {
      assert.strictEqual(value, allowed);
      return admission;
    },
    strategyPublicationContractName: () => 'run_definition',
    strategyPublicationContractIdentityField: () => 'cid',
    strategyPublicationContractIdentity: () => 'sha256:' + '1'.repeat(64),
    strategyPublicationContractJson: () => '{}',
    clientProgramEffectAllowedKeyedRun(value: unknown, plan: unknown, definition: unknown) {
      assert.strictEqual(value, allowed);
      assert.strictEqual(plan, graph);
      assert.strictEqual(definition, definitionToken);
      return ok(native);
    },
    clientProgramCheckCompiledRunDefinition(value: unknown, definition: unknown) {
      return value === native && definition === definitionToken;
    },
    clientProgramStartInstalledEffectKeyedCaptureInput(...args: unknown[]) {
      calls.push('start');
      const expected = [parent, prepared, request, native, definitionToken, graph, keyed];
      expected.forEach((value, index) => assert.strictEqual(args[index], value));
      const captures = args[7] as readonly unknown[];
      assert.equal(captures.length, 1);
      assert.strictEqual(captures[0], original);
      assert.deepEqual(args.slice(8), [2, 32, 4096, 1000]);
      return ok(read);
    },
  }).publicationControl;
  const {runDefinition} = control.originalCheckedClientEffectPublication(
    allowed, definitionToken, {maxWireBytes: 1000, maxNodes: 100, maxDepth: 10});
  const compiled = control.adoptCheckedClientEffectKeyedRun(allowed, runDefinition, graph);
  type Capture = Parameters<typeof control.startInstalledEffectKeyedCaptureInput>[7];
  return {compiled, original, read, calls,
    invoke: (captures: readonly {inputKind?: string; capture: object}[], actual = compiled) =>
      control.startInstalledEffectKeyedCaptureInput(
        parent, prepared, request, actual, runDefinition, graph, keyed, captures as Capture, limits)};
}

test('Whole keyed capture ingress borrows its same RowSourceCapture without querying a Query original', () => {
  const f = capturedInputFixture(); let reads = 0;
  const capture = {originalWholeInput() {assert.strictEqual(this, capture); reads++; return f.original;},
    get originalRowCapture() {return assert.fail('Whole input has no Query capture');},
    originalCapturedInput() {assert.fail('A supplied read cannot replace the original RowSourceCapture');}};
  assert.strictEqual(f.invoke([{inputKind: 'whole-input', capture}]), f.read);
  assert.equal(reads, 1); assert.deepEqual(f.calls, ['start']);
});

test('Whole keyed capture ingress refuses missing original methods and foreign compiled custody before Core start', () => {
  const f = capturedInputFixture();
  assert.throws(() => f.invoke([{inputKind: 'whole-input', capture: {}}]), TypeError);
  assert.throws(() => f.invoke([{inputKind: 'whole-input', capture: {
    originalWholeInput() {assert.fail('Foreign compilation cannot borrow the capture');}}}], {...f.compiled}), TypeError);
  assert.deepEqual(f.calls, []);
});

test('Query keyed capture ingress retains its same original without a Whole substitution', () => {
  const f = capturedInputFixture(); let reads = 0;
  const capture = {originalRowCapture() {assert.strictEqual(this, capture); reads++; return f.original;},
    get originalWholeInput() {return assert.fail('A Query input has no Whole capture');}};
  assert.strictEqual(f.invoke([{capture}]), f.read);
  assert.equal(reads, 1); assert.deepEqual(f.calls, ['start']);
});
