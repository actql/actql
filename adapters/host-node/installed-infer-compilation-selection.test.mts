import assert from 'node:assert/strict';
import test from 'node:test';
import {compileHostModelOriginal} from '../host-common/runtime-model-preparation-control.mjs';

const moon = await import(new URL(
  '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', import.meta.url).href);

type Plan = {compiled: object; inferGraph: unknown};
type PlanOptions = {inferGraph: unknown; compilationOriginal?: object};
type FixtureOptions = {composed?: boolean; multiple?: boolean; modelArtifact?: object};

function fixture({composed = false, multiple = false, modelArtifact}: FixtureOptions = {}) {
  const prepared = {}, occurrence = {}, one = {}, two = {}, compiled = {};
  const graph = multiple ? [one, two] : one;
  const selection = {graph, ...(composed ? {occurrence} : {})};
  const calls: PlanOptions[] = [];
  const run = (): Plan => compileHostModelOriginal(
    moon.clientNodeCompileModelOriginal, {preparedProgram: prepared}, selection, false, modelArtifact,
    (options: PlanOptions) => {
      calls.push(options);
      return Object.freeze({compiled, inferGraph: options.inferGraph});
    },
    () => assert.fail('This selection does not retain a Model artifact'));
  return {prepared, graph, compiled, calls, run};
}
test('Host selects the composed compiler for its retained single INFER occurrence', () => {
  const f = fixture({composed: true}), plan = f.run();
  assert(Array.isArray(f.calls[0].inferGraph));
  assert.equal(f.calls[0].inferGraph.length, 1);
  assert.strictEqual(f.calls[0].inferGraph[0], f.graph);
  assert.strictEqual(plan.inferGraph, f.graph);
  assert.strictEqual(plan.compiled, f.compiled);
});
test('Host preserves the legacy INFER compiler without a composed occurrence', () => {
  const f = fixture(), plan = f.run();
  assert.strictEqual(f.calls[0].inferGraph, f.graph);
  assert.strictEqual(plan.inferGraph, f.graph);
});
test('Host preserves the original multiple INFER component array', () => {
  const f = fixture({composed: true, multiple: true}), plan = f.run();
  assert.strictEqual(f.calls[0].inferGraph, f.graph);
  assert.strictEqual(plan.inferGraph, f.graph);
});


test('Host Model admission forwards the same original Request artifact into its existing plan consumer', () => {
  const artifact = {}, f = fixture({composed: true, modelArtifact: artifact});
  f.run(); assert.equal(f.calls.length, 1);
  assert.equal(f.calls[0].compilationOriginal, artifact);
});

function inputSelectionFixture({acquisitions = 1, managed = true, physical = true, serialized = false,
  restored = false, retain = true} = {}) {
  const occurrence = {}, prefix = {}, suffix = {}, serialization = {};
  const calls: string[] = [];
  const error = new Error('OriginalUnbackedInputSegmentConstructor');
  const notSelected = () => assert.fail('This constructor does not own the requested Model');
  const result = moon.clientNodeSelectModelComputeRoute(
    occurrence, restored ? {graph: {}} : undefined, undefined, false, managed, retain,
    physical ? {} : undefined, undefined, () => serialized, notSelected,
    () => undefined, notSelected, () => serialization, () => acquisitions, () => 1,
    () => {
      calls.push('segments');
      if (restored) assert.fail('Saved input must not prepare another prefix');
      if (acquisitions === 1 && managed && physical && !serialized) throw error;
      return {prefix, suffix};
    },
    () => {calls.push('checked suffix'); return suffix;}, notSelected,
    (segments: {suffix: object}) => segments.suffix);
  return {select: {segments: result.segments, computeSuffix: result.computeSuffix}, calls, prefix, suffix, error};
}

test('managed acquired Node Model defers input segments to its same Request module before any standalone constructor', () => {
  for (const physical of [false, true]) {
    const f = inputSelectionFixture({physical});
    assert.deepEqual(f.select, {segments: undefined, computeSuffix: undefined});
    assert.deepEqual(f.calls, []);
  }
});

test('existing sourcefree legacy and serialized Model segment selection keep their actual original ports', () => {
  for (const options of [{acquisitions: 0}, {managed: false}]) {
    const f = inputSelectionFixture(options);
    assert.equal(f.select.segments!.prefix, f.prefix); assert.equal(f.select.computeSuffix, f.suffix);
    assert.deepEqual(f.calls, ['segments']);
  }
  const content = inputSelectionFixture({serialized: true});
  assert.equal(content.select.segments, undefined); assert.equal(content.select.computeSuffix, content.suffix);
  assert.deepEqual(content.calls, ['checked suffix']);
});

test('restored Model defers checked segments until its funded original Read without preparing saved input again', () => {
  const f = inputSelectionFixture({acquisitions: 0, physical: false, restored: true});
  assert.equal(f.select.segments, undefined);
  assert.equal(f.select.computeSuffix, undefined);
  assert.deepEqual(f.calls, [], 'Saved input cannot issue segments before retaining its funded original Read');
});


test('checked Pure group defers every captured generic input and suffix to the one original module', () => {
  for (const acquisitions of [1, 2]) for (const physical of [false, true]) {
    const f = inputSelectionFixture({acquisitions, physical, retain: false});
    assert.deepEqual(f.select, {segments: undefined, computeSuffix: undefined});
    assert.deepEqual(f.calls, []);
  }
});

test('checked Pure Mock group does not lower its input before the same Request indexed module', () => {
  const graph = {}, occurrence = {}, prefix = {}, suffix = {};
  let calls = 0;
  const notSelected = () => assert.fail('Serialization is absent');
  const select = (effectful: boolean, managed: boolean, retain: boolean) =>
    moon.clientNodeSelectMockModelRoute(occurrence, undefined, undefined,
      effectful, managed, retain, () => false, notSelected,
      () => {calls++; return [prefix, suffix];},
      (values: object[], index: number) => values[index], (values: object[], index: number) => values[index],
      () => graph, () => graph);
  const deferred = select(false, true, false);
  assert.equal(deferred.computePrefix, undefined);
  assert.equal(deferred.computeSuffix, undefined);
  assert.equal(calls, 0);
  for (const [effectful, managed, retain] of [[false, true, true], [true, true, false], [false, false, false]]) {
    const selected = select(effectful, managed, retain);
    assert.equal(selected.computePrefix, prefix);
    assert.equal(selected.computeSuffix, suffix);
    assert.equal(selected.graph, graph);
  }
  assert.equal(calls, 3, 'singular, Effect and independently owned legacy selection remain unchanged');
});
