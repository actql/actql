import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {parse} from 'acorn';

const {clientNodeProjectInstalledRunCapacity, clientNodeProjectInstalledModelCapacity} =
  await import(new URL('../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js',
    import.meta.url).href) as {
      clientNodeProjectInstalledRunCapacity(values: unknown, current: () => void): object;
      clientNodeProjectInstalledModelCapacity(values: unknown, current: () => void,
        retainBudget: (budget: object) => void): object;
    };

const source = readFileSync(new URL('./embedded-local.mjs', import.meta.url), 'utf8');
const ast = parse(source, {ecmaVersion: 'latest', sourceType: 'module'});
type LocatedNode = {start: number; end: number};
type Shape = LocatedNode & {type: string; name?: string;
  id: {name: string}; body: Shape & {body: Shape[]};
  argument: Shape; callee: Shape; object?: Shape; property?: Shape;
  arguments: (Shape & {properties?: Property[]})[]};
type Property = {key: {name: string}; value: LocatedNode};

const declaration = (name: string) => ast.body.map(node => (node as {declaration?: unknown}).declaration ?? node)
  .find(node => (node as Shape).type === 'FunctionDeclaration' && (node as Shape).id.name === name) as Shape;
const text = (node: LocatedNode) => source.slice(node.start, node.end);
function visit(node: unknown, fn: (node: Shape) => void) {
  if (!node || typeof node !== 'object') return;
  fn(node as Shape);
  for (const child of Object.values(node)) {
    if (Array.isArray(child)) for (const value of child) visit(value, fn);
    else if (child && typeof child === 'object') visit(child, fn);
  }
}
function normalMode() {
  const entry=declaration('connectEmbeddedLocal').body.body;
  assert.equal(entry.length,1);
  assert.equal(entry[0].type,'ReturnStatement');
  assert.equal(entry[0].argument.callee.name,'openPreparedInstalledHost');
  assert.deepEqual(entry[0].argument.arguments.map(value=>value.name),['options','initialEntry']);
  const values: LocatedNode[] = [];
  visit(declaration('openPreparedInstalledHost').body, node => {
    if (node.type !== 'CallExpression' || node.callee?.object?.name !== 'Object' ||
        node.callee?.property?.name !== 'assign' || node.arguments[0]?.name !== 'originalInstallation') return;
    // Select Local Project initialization, independently of the same helper's
    // Remote initialization and its separate retained-output argument.
    if (!node.arguments[1]?.properties?.some(p=>p.key.name==='project')) return;
    const property = node.arguments[1].properties!.find(p => p.key.name === 'retainedRelationOutput');
    if (property) values.push(property.value);
  });
  assert.equal(values.length, 1);
  return new Function('installation', `return ${text(values[0])};`) as (installation: unknown) => boolean;
}
function requirements(mode: unknown) {
  const prepared = {}, control = {}, admission = {}, sequence = {}, calls: unknown[][] = [];
  const contracts = {initialControl: control, values: 'values', expression: 'fragment', ordered: 'ordered'};
  const run: {prepared: object; runtime: object | undefined; closed: boolean; preparedSequences?: object} =
    {prepared, runtime: undefined, closed: false};
  const moon = {
    clientNodeProjectInstalledRunCapacity,
    clientProgramInstalledManagedRunRequirements() {assert.fail('No raw fallback');},
    clientProgramInstalledManagedRunIssueIsUnsupported: () => false,
    clientProgramPrepareInstalledManagedSourceFreeWithContracts(...args: unknown[]) {
      assert.strictEqual(this, moon);
      calls.push(args);
      return sequence;
    },
    clientProgramPreparedInstalledManagedSourceFreeRequirements(value: unknown) {
      assert.strictEqual(value, sequence);
      assert.strictEqual(run.preparedSequences, sequence);
      return [1n, 2n, 3n, 4n, 5n, 6n];
    },
  };
  run.runtime = moon;
  const originals = {installation: {initialControl: control, projectRuntime: moon,
    retainedRelationOutput: mode, computeRuns: new WeakMap([[prepared, run]]),
    managedRunContracts: contracts,
    sequenceContractOriginal: {moon, control, contracts, admission}}};
  const read = new Function('assertSourceManagedHostPreparation', 'originalSourceManagedHostRequest',
    'installedManagedRunContracts', 'prepareInstalledSequenceContractOriginal', 'checked',
    'clientOperationError', 'runtimeIsError', text(declaration('readManagedComputeRunRequirements')) +
      ';return readManagedComputeRunRequirements;')(
    (value: unknown) => assert.strictEqual(value, originals),
    (value: unknown, program: unknown) => {assert.strictEqual(value, originals); assert.strictEqual(program, prepared);},
    () => contracts, () => originals.installation.sequenceContractOriginal,
    (value: unknown) => value, (code: string) => Object.assign(new Error(code), {code}), () => false);
  return {read: () => read(originals, prepared), calls, prepared, admission, run, sequence};
}

test('normal installed output mode is explicit before the same source-free preparation quote', () => {
  const normalize = normalMode();
  for (const [installation, expected] of [[undefined, false], [{}, false],
    [{retainedRelationOutput: false}, false], [{retainedRelationOutput: true}, true]]) {
    const selected = normalize(installation);
    assert.equal(selected, expected);
    const f = requirements(selected);
    assert.deepEqual(f.read(), {planningWork: 1, attempts: 2, holdings: 3,
      transferBytes: 4n, retainedBytes: 5n, executionBytes: 6n});
    assert.deepEqual(f.calls, [[f.prepared, f.admission, 'values', 'fragment', 'ordered', expected]]);
    f.read();
    assert.equal(f.calls.length, 1, 'The existing record retains its one original preparation');
  }
});

test('source-free quote refuses a missing or non-Boolean original mode before construction', () => {
  for (const mode of [undefined, null, 0, 'false', {}]) {
    const f = requirements(mode);
    assert.throws(f.read, {code: 'NodeManagedRunRuntimeUnavailable'});
    assert.deepEqual(f.calls, []);
    assert.equal(f.run.preparedSequences, undefined);
  }
});

test('installed capacity projection preserves count bounds and arbitrary original byte values', () => {
  const byteCount = 9223372036854775808n;
  const values = [2147483647n, 2n, 3n, byteCount, 5n, 6n];
  let checks = 0;
  const quote = clientNodeProjectInstalledRunCapacity(values, () => {checks++;});
  assert.deepEqual(quote, {planningWork: 2147483647, attempts: 2, holdings: 3,
    transferBytes: byteCount, retainedBytes: 5n, executionBytes: 6n});
  assert(Object.isFrozen(quote));
  assert.equal(checks, 1);

  for (const invalid of [[2147483648n, ...values.slice(1)], [1, ...values.slice(1)], values.slice(1)]) {
    assert.throws(() => clientNodeProjectInstalledRunCapacity(invalid, () => {checks++;}),
      {code: 'InvalidHostRuntimeResult'});
  }
  assert.equal(checks, 1);
});

test('the original is rechecked before retaining the exact Model budget', () => {
  const values = [1n, 2n, 3n, 4n, 5n, 6n, 7n, 8n, 9n, 10n, 11n, 12n, 13n, 14n, 2147483647n];
  const cause = new Error('original closed');
  let budget: object | undefined;
  const retain = (original: object) => {budget = original;};
  assert.throws(() => clientNodeProjectInstalledModelCapacity(values, () => {throw cause;}, retain),
    error => error === cause);
  assert.equal(budget, undefined);
  const invalid = [...values.slice(0, 14), 2147483648n];
  assert.throws(() => clientNodeProjectInstalledModelCapacity(invalid, () => {throw cause;}, retain),
    {code: 'InvalidHostRuntimeResult'});
  const quote = clientNodeProjectInstalledModelCapacity(values, () => assert.equal(budget, undefined), retain);
  assert.deepEqual(budget, {bootstrapRetainedBytes: 7n, bootstrapExecutionBytes: 8n,
    readRetainedBytes: 9n, readExecutionBytes: 10n, modelRetainedBytes: 11n, modelExecutionBytes: 12n,
    maxReservations: 13, maxHoldings: 14, maxDelegations: 2147483647});
  assert(Object.isFrozen(budget));
  assert.deepEqual(quote, {planningWork: 1, attempts: 2, holdings: 3, transferBytes: 4n,
    retainedBytes: 5n, executionBytes: 6n});
});
