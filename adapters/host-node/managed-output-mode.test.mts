import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {parse} from 'acorn';

const {clientNodeProjectInstalledRunCapacity, clientNodeProjectInstalledModelCapacity,
  clientNodeCollectInstalledSourceCapacityInputs, clientNodeCollectInstalledComputeQuoteInputs,
  clientNodeProjectInstalledDirectSourceOccurrence} =
  await import(new URL('../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js',
    import.meta.url).href) as {
      clientNodeProjectInstalledRunCapacity(values: unknown, current: () => void): object;
      clientNodeProjectInstalledDirectSourceOccurrence(coordinates: unknown, count: () => number,
        index: number): object;
      clientNodeCollectInstalledComputeQuoteInputs(inputs: readonly object[]): object;
      clientNodeCollectInstalledSourceCapacityInputs(count: unknown, configured: boolean,
        prepare: () => (stage: number) => unknown, sources: () => readonly unknown[]): object;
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
function requirements(mode: unknown, capture?: ReadonlyArray<object>) {
  const prepared = {}, control = {}, admission = {}, sequence = {}, calls: unknown[][] = [];
  const contracts = {initialControl: control, values: 'values', expression: 'fragment', ordered: 'ordered'};
  const sourceProfile = capture === undefined ? undefined : {};
  const run: {prepared: object; runtime: object | undefined; closed: boolean; preparedSequences?: object;
    sourceProfile?: object} = {prepared, runtime: undefined, closed: false, sourceProfile};
  const moon = {
    clientNodeProjectInstalledRunCapacity, clientNodeCollectInstalledComputeQuoteInputs,
    clientProgramInstalledManagedCaptureRunRequirements(...args: unknown[]) {
      assert.strictEqual(this, moon);
      calls.push(args);
      return [1n, 2n, 3n, 4n, 5n, 6n];
    },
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
    retainedRelationOutput: mode, computeRuns: new WeakMap([[prepared, run]]), managedSourceProfile: sourceProfile,
    managedRunContracts: contracts,
    sequenceContractOriginal: {moon, control, contracts, admission}}};
  const read = new Function('assertSourceManagedHostPreparation', 'originalSourceManagedHostRequest',
    'installedManagedRunContracts', 'prepareInstalledSequenceContractOriginal', 'checked',
    'clientOperationError', 'runtimeIsError', 'retainedManagedCaptureInventory',
    text(declaration('readManagedComputeRunRequirements')) +
      ';return readManagedComputeRunRequirements;')(
    (value: unknown) => assert.strictEqual(value, originals),
    (value: unknown, program: unknown) => {assert.strictEqual(value, originals); assert.strictEqual(program, prepared);},
    () => contracts, () => originals.installation.sequenceContractOriginal,
    (value: unknown) => value, (code: string) => Object.assign(new Error(code), {code}), () => false,
    (owner: unknown, record: unknown) => {
      assert.strictEqual(owner, originals); assert.strictEqual(record, run);
      assert(capture); return capture;
    });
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

test('installed Source capacity preserves occurrence order and original transport and document amounts', () => {
  const csv = {declaration: {}, wire: '{"views":[{"source_ref":"csv"}]}',
    csvTransports: {csv: {transferBytes: 31n, executionBytes: 19n}}, limits: {maxPages: 2, maxPageBytes: 7}};
  const pages = {declaration: {}, wire: '{"views":[{"source_ref":"pages"}]}',
    csvTransports: {}, limits: {maxPages: 5, maxPageBytes: 11}};
  const requested = ['pages', 'csv', 'pages'];
  let prepareCalls = 0;
  const visits: number[] = [];
  const prepare = () => {
    prepareCalls++;
    return (stage: number) => {visits.push(stage); return requested[stage];};
  };
  const sources = () => [csv, pages];
  const declarations = [pages.declaration, csv.declaration, pages.declaration];
  const installed = clientNodeCollectInstalledSourceCapacityInputs(3, true, prepare, sources);
  assert.deepEqual(installed, {declarations, transfers: [55n, 31n, 55n], executions: [11n, 19n, 11n]});
  const mock = clientNodeCollectInstalledSourceCapacityInputs(3, false, prepare, sources);
  assert.deepEqual(mock, {declarations, transfers: [1048576n, 1048576n, 1048576n],
    executions: [1048576n, 1048576n, 1048576n]});
  assert.deepEqual(visits, [0, 1, 2, 0, 1, 2]);
  assert.equal(prepareCalls, 2);
});

test('installed Source capacity rejects bad counts before preparation and refuses ambiguous or missing Sources', () => {
  const source = {declaration: {}, wire: '{"views":[{"source_ref":"csv"}]}'};
  const noPrepare = () => assert.fail('Invalid count must refuse before reading the original');
  const noSources = () => assert.fail('Invalid count must refuse before reading installed Sources');
  for (const count of [0, 33, 1.5, 1n, '1', NaN]) {
    assert.throws(() => clientNodeCollectInstalledSourceCapacityInputs(count, false, noPrepare, noSources),
      {code: 'InstalledSourcePreparationMismatch'});
  }
  const installed = clientNodeCollectInstalledSourceCapacityInputs(32, false, () => () => 'csv', () => [source]);
  assert.deepEqual(installed, {declarations: Array(32).fill(source.declaration),
    transfers: Array(32).fill(1048576n), executions: Array(32).fill(1048576n)});
  for (const sources of [[], [source, source]]) {
    assert.throws(() => clientNodeCollectInstalledSourceCapacityInputs(1, false, () => () => 'csv', () => sources),
      {code: 'InstalledSourcePreparationMismatch'});
  }
});

test('installed Compute quote keeps capture order and requests the original Query quote only for Query inputs', () => {
  const first = {}, second = {};
  const captures = [
    {kind: 'query', capacity: first, transferBytes: 12n, executionBytes: 31n},
    {kind: 'query', capacity: second, transferBytes: 23n, executionBytes: 44n},
  ];
  const query = requirements(undefined, captures);
  assert.deepEqual(query.read(), {planningWork: 1, attempts: 2, holdings: 3,
    transferBytes: 4n, retainedBytes: 5n, executionBytes: 6n});
  assert.deepEqual(query.calls, [[query.prepared, [first, second], [12n, 23n], [31n, 44n],
    query.admission, 'values', 'fragment', 'ordered']]);
  const whole = requirements(undefined, [captures[0], {kind: 'whole-input',
    get capacity() {return assert.fail('The independent quote cannot borrow the Whole input capacity');}}]);
  assert.throws(whole.read, {code: 'InstalledWholeSourceRequestPreparationRequired'});
  assert.deepEqual(whole.calls, []);
});

test('installed Source occurrence validates the complete inventory before returning its selected coordinate', () => {
  const project = clientNodeProjectInstalledDirectSourceOccurrence;
  const positions = [[4, 2, 0, 6], [7, 3, 1, 1]];
  let countReads = 0;
  const count = () => {countReads++; return 2;};
  const first = project(positions, count, 0), second = project(positions, count, 1);
  assert.deepEqual(first, {stage: 4, input: 2, task: 0, computeTask: 6});
  assert.deepEqual(second, {stage: 7, input: 3, task: 1});
  assert(Object.isFrozen(first));
  assert(Object.isFrozen(second));
  assert.equal(countReads, 2);
  assert.throws(() => project(undefined, () => assert.fail('Invalid inventory before count'), 0),
    {code: 'InstalledSourcePreparationMismatch'});
  for (const invalid of [positions.slice(0, 1), [positions[0], [7, 3, 0, 1]],
    [positions[0], [-7, 3, 1, 1]], [positions[0], [7, 3, 1, 1.5]]]) {
    assert.throws(() => project(invalid, count, 0), {code: 'InstalledSourcePreparationMismatch'});
  }
  assert.throws(() => project(positions, count, 2), {code: 'InstalledSourcePreparationMismatch'});
});
