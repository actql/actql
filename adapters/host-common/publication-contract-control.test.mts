import assert from 'node:assert/strict';
import test from 'node:test';
import {runtimeCore} from './runtime-core.mjs';

const moon = await import(process.env.ACTQL_TEST_COMMON_RUNTIME ?? new URL(
  '../../_build/js/release/build/client_values_host_abi/client_values_host_abi.js',
  import.meta.url).href);

type Control = ReturnType<typeof runtimeCore>['publicationControl'];
type Contract = ReturnType<Control['seal']>;

const cid = (digit: string) => `sha256:${digit.repeat(64)}`;
const limits = Object.freeze({
  maxWireBytes: 64 * 1024,
  maxNodes: 4096,
  maxDepth: 64,
});

test('portable dependency payload custody retains Table and Result roots with exact coverage', () => {
  const metadataMoon = {...moon,
    strategyPublicationAdmit(name: string, wire: string) { return {$tag: 1, _0: {name, wire}}; },
    strategyPublicationContractName: (value: Pick<Contract, 'name'>) => value.name,
    strategyPublicationContractIdentityField: () => 'captured_run_cid',
    strategyPublicationContractIdentity: () => cid('f'),
    strategyPublicationContractJson: (value: Pick<Contract, 'wire'>) => value.wire};
  const control = runtimeCore(metadataMoon).publicationControl;
  const capture = (inventory: readonly {kind: string; cid: string}[]) => control.admit('captured_run', JSON.stringify({
    effect_context: {effect_dependency_inventory: inventory}}), limits);
  const table = {artifact_cid: cid('a'), physical_cid: cid('c'), byte_count: 13};
  const result = {artifact_cid: cid('b'), physical_cid: cid('d'), byte_count: 21};
  const inventory = [{kind: 'table_input_artifact', cid: table.artifact_cid},
    {kind: 'result_artifact', cid: result.artifact_cid},
    {kind: 'relation_schema', cid: cid('e')}];
  const captured = capture(inventory);
  const bind = (values: Parameters<Control['capturedEffectDependencyPayloadBindings']>[1]) => control.capturedEffectDependencyPayloadBindings(captured, values);
  assert.deepEqual(bind([table, result]), [table, result]);
  assert.deepEqual(bind([result, table]), [result, table]);
  assert.deepEqual(control.capturedEffectDependencyPayloadBindings(capture([]), []), []);
  assert.deepEqual(control.capturedEffectDependencyPayloadBindings(
    capture([{kind: 'result_artifact', cid: result.artifact_cid}]), [result]), [result]);
  assert.deepEqual(control.capturedEffectDependencyPayloadBindings(
    capture([{kind: 'table_input_artifact', cid: table.artifact_cid}]), [table]), [table]);
  for (const omitted of [[table], [result], []]) {
    assert.throws(() => bind(omitted), /IncompleteEffectDependencyPayloadBindings/);
  }
  for (const changed of [[table, result, result], [{...table, artifact_cid: cid('e')}, result],
    [{...table, extra: true}, result], [{...table, byte_count: -1}, result],
    [{...table, physical_cid: 'not-a-cid'}, result]]) {
    assert.throws(() => bind(changed), /InvalidEffectDependencyPayloadBindings/);
  }
  assert.throws(() => control.capturedEffectDependencyPayloadBindings({...captured}, [table, result]),
    /Foreign publication contract/);
  assert(Object.isFrozen(bind([table, result])));
  assert(bind([table, result]).every(Object.isFrozen));
});
