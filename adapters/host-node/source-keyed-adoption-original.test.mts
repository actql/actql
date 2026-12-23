import assert from 'node:assert/strict';
import test from 'node:test';
import {runtimeCore} from '../host-common/runtime-core.mjs';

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

test('Whole keyed capture ingress borrows the same RowSourceCapture without converting it to a supplied input', () => {
  const f = capturedInputFixture(); let reads = 0;
  const capture = {originalCapture() {assert.strictEqual(this, capture); reads++; return f.original;},
    originalCapturedInput() {assert.fail('A supplied read cannot replace the original RowSourceCapture');}};
  assert.strictEqual(f.invoke([{inputKind: 'whole-input', capture}]), f.read);
  assert.equal(reads, 1); assert.deepEqual(f.calls, ['start']);
});

test('Whole keyed capture ingress refuses missing original methods and foreign compiled custody before Core start', () => {
  const f = capturedInputFixture();
  assert.throws(() => f.invoke([{inputKind: 'whole-input', capture: {}}]), TypeError);
  assert.throws(() => f.invoke([{inputKind: 'whole-input', capture: {
    originalCapture() {assert.fail('Foreign compilation cannot borrow the capture');}}}], {...f.compiled}), TypeError);
  assert.deepEqual(f.calls, []);
});

test('Query keyed capture ingress borrows the same RowSourceCapture', () => {
  const f = capturedInputFixture(); let reads = 0;
  const capture = {originalCapture() {assert.strictEqual(this, capture); reads++; return f.original;},
    originalCapturedInput() {assert.fail('A supplied read cannot replace the original RowSourceCapture');}};
  assert.strictEqual(f.invoke([{capture}]), f.read);
  assert.equal(reads, 1); assert.deepEqual(f.calls, ['start']);
});
