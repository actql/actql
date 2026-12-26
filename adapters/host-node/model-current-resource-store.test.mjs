// Exercise the checked Model originals and bounded Resource codec at the Node bridge.
import assert from 'node:assert/strict';
import test from 'node:test';
import {createHash} from 'node:crypto';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {currentResourceFixture} from './model-current-resource.fixture.mjs';
import {selectOriginalInferMetadataAcquisition, selectOriginalInferResourceCodecAcquisition,
  selectOriginalInferStoreBootstrapAcquisition}
  from './infer-operation.mjs';
import {canonicalText} from '../../scripts/check-canonical-json.mjs';

const cid = c => `sha256:${c.repeat(64)}`;
const digest = wire => `sha256:${createHash('sha256').update(wire).digest('hex')}`;
const originFields = ['run_id', 'run_definition_cid', 'prepared_invocation_cid',
  'host_policy_cid', 'execution_context_cid', 'program_definition_cid',
  'parameter_values_cid', 'barrier_cid', 'runtime_artifact_cid',
  'layout_artifact_cid', 'response_profile_cid', 'storage_binding_cid'];
const decoderLimits = {
  parse: {max_input_bytes: 10000, max_nodes: 1000, max_depth: 20},
  tree: {max_nodes: 1000, max_depth: 20, max_string_bytes: 10000, max_total_string_bytes: 10000},
  maxWork: 20000,
};

test('original Model origin and Resource comparison use the selected document and codec bounds', async () => {
  const control = runtimeCore(moon).publicationControl;
  const documentLimits = {maxWireBytes: 10000, maxNodes: 1000, maxDepth: 20};
  const authority = cid('1');
  const contract = JSON.stringify({version: 'actql-local-publication-store/0.1',
    isolation: 'execution-namespace', store_authority_cid: authority});
  const selectedStorage = control.sealRunEvidence('model_original_storage_binding', canonicalText({
    version: 'actql-model-original-storage-binding/0.1', store_authority_cid: authority,
    private_namespace: 'local-continuation-private', key_generation_cid: cid('2'),
    store_contract_wire: contract, store_contract_cid: digest(contract),
  }), documentLimits);
  const f = await currentResourceFixture(moon, control, 'current-store', {
    currentStateCodec: {quantum: 1, comparisonWork: 5, decode: decoderLimits},
    storeBootstrap: {maxWireBytes: 4096, maxDirectoryEntries: 21},
    metadataAcquisition: {
      metadata: {maxWireBytes: 2048, maxLedgerEntries: 3},
      directory: {maxWireBytes: 1024, maxDirectoryEntries: 8},
      retainedBytes: 7000n, workspaceBytes: 3000n,
    },
  });
  const origin = Object.fromEntries(originFields.map(field => [field,
    control.checkedClientInferOriginalResourceOriginField(f.compiled,
      f.runDefinition, f.graph, f.scope, f.selected, selectedStorage, field)]));
  const selectOrigin = (compiled, definition, storage) =>
    control.checkedClientInferOriginalResourceOriginField(compiled, definition, f.graph, f.scope,
      f.selected, storage, 'run_id');
  assert.equal(selectOrigin(f.compiled, f.runDefinition, selectedStorage), 'current-store');
  for (const [compiled, definition, storage] of [
    [{...f.compiled}, f.runDefinition, selectedStorage],
    [f.compiled, {...f.runDefinition}, selectedStorage],
    [f.compiled, f.runDefinition, {...selectedStorage}],
  ]) {
    assert.throws(() => selectOrigin(compiled, definition, storage), TypeError);
  }
  const park = f.operation.parkOriginalResourcesForStateWrite();
  const acquisition = f.operation.originalMetadataAcquisition(park);
  const originalOwner = 'model-current-store';
  const definitionCid = f.runDefinition.identity;
  assert.deepEqual(selectOriginalInferStoreBootstrapAcquisition(acquisition, originalOwner, definitionCid),
    {maxWireBytes: 4096, maxDirectoryEntries: 21});
  assert.deepEqual(selectOriginalInferResourceCodecAcquisition(acquisition, originalOwner, definitionCid).decode.parse,
    decoderLimits.parse);
  for (const foreign of [undefined, true, definitionCid, {...acquisition}]) {
    assert.throws(() => selectOriginalInferStoreBootstrapAcquisition(foreign, originalOwner, definitionCid),
      {code: 'InferOriginalMetadataAcquisitionUnavailable'});
    assert.throws(() => selectOriginalInferResourceCodecAcquisition(foreign, originalOwner, definitionCid),
      {code: 'InferOriginalMetadataAcquisitionUnavailable'});
  }
  for (const [ownerId, referencedDefinition] of [
    ['model-other', definitionCid], [originalOwner, cid('9')],
  ]) {
    assert.throws(() => selectOriginalInferStoreBootstrapAcquisition(acquisition, ownerId, referencedDefinition),
      {code: 'InferOriginalMetadataAcquisitionUnavailable'});
  }
  assert.throws(() => selectOriginalInferResourceCodecAcquisition(acquisition, originalOwner, cid('9')),
    {code: 'InferOriginalMetadataAcquisitionUnavailable'});
  assert.equal(f.operation.originalParkedReadCapacityAvailable(park, 7000n, 3000n), true);
  assert.equal(f.operation.originalParkedReadCapacityAvailable(park, 7001n, 3000n), false);
  assert.equal(f.operation.originalParkedReadCapacityAvailable(park, 7000n, 3001n), false);
  const writer = f.operation.prepareOriginalCurrentStateWriter(park,
    {maxWireBytes: 10000, maxNodes: 1000, maxDepth: 20});
  assert.equal(f.operation.advanceOriginalCurrentStateWriter(park, writer, 19).kind, 'complete');
  const stateWire = f.operation.finishOriginalCurrentStateWriter(park, writer);
  // Independent unlinked cut-shaped DATA only. It never enters a journal
  // issuer or supplies originalModelStateSaved/current-cut/restore authority.
  const bodyWire = canonicalText({version: 'actql-model-original-resource-state/0.1',
    origin, resource_state: JSON.parse(stateWire), resource_state_cid: digest(stateWire),
    resource_phase: 'parked', cut: {scope_cid: cid('8'), input_artifact_cid: cid('7'),
      fixed_input_receipt_cid: cid('6'), run_version: 1, continuation: null, slots: []}});
  const loaded = control.readModelOriginalResourceDocument(bodyWire, documentLimits);
  assert.equal(loaded.wire, bodyWire);
  const compareOrigin = (value, selected = f.selected, storage = selectedStorage) =>
    control.checkCheckedClientInferOriginalParkedStorageOrigin(f.compiled, f.runDefinition,
      f.graph, f.scope, park, value, selected, storage);
  compareOrigin(loaded);
  assert.throws(() => compareOrigin(loaded, {...f.selected, layout: undefined}),
    {code: 'MoonBitHostFailure'});
  assert.throws(() => compareOrigin(loaded, f.selected, {...selectedStorage}), TypeError);
  assert.throws(() => control.readModelOriginalResourceDocument(bodyWire, {
    ...documentLimits, maxWireBytes: Buffer.byteLength(bodyWire) - 1,
  }), {code: 'MoonBitHostFailure'});
  const changed = control.readModelOriginalResourceDocument(canonicalText({
    ...JSON.parse(bodyWire), origin: {...origin, layout_artifact_cid: cid('5')}}),
  documentLimits);
  assert.throws(() => compareOrigin(changed), {code: 'MoonBitHostFailure'});
  assert.throws(() => compareOrigin({...loaded}), TypeError);
  const decoder = f.operation.startOriginalCurrentStateDecode(park, loaded.wire, decoderLimits);
  let document;
  for (let i = 0; i < 20000; i++) {
    const poll = f.operation.advanceOriginalCurrentStateDecode(park, decoder, 1);
    if (poll.kind === 'complete') {document = poll.document; break;}
    assert.equal(poll.kind, 'continue');
  }
  assert.notEqual(document, undefined);
  const comparison = f.operation.startOriginalCurrentStateComparison(park, document, 5);
  assert.equal(f.operation.advanceOriginalCurrentStateComparison(park, comparison, 5).kind, 'complete');
  f.operation.retireOriginalCurrentStateDocument(document);
  assert.strictEqual(f.operation.originalResourceParkCurrent(park), park);
  assert.equal(f.sends(), 0);
  await assert.rejects(f.operation.close(), error => error.code === 'MoonBitHostFailure');
  assert.equal(f.operation.cleanupPending(), true);
  assert.throws(() => selectOriginalInferResourceCodecAcquisition(acquisition, originalOwner, definitionCid),
    {code: 'InferOriginalMetadataAcquisitionUnavailable'});
  assert.equal(f.sends(), 0);
});

test('Model metadata alone cannot select the original Store bootstrap role', async () => {
  const bounds = {maxWireBytes: 4096, maxDirectoryEntries: 8};
  const metadataAcquisition = {metadata: {maxWireBytes: 1024, maxLedgerEntries: 8},
    directory: {maxWireBytes: 1024, maxDirectoryEntries: 8}, retainedBytes: 7000n, workspaceBytes: 3000n};
  const control = runtimeCore(moon).publicationControl;
  const original = await currentResourceFixture(moon, control, 'store-original', {metadataAcquisition, storeBootstrap: bounds});
  const metadataOnly = await currentResourceFixture(moon, control, 'metadata-only', {metadataAcquisition});
  const originalHandle = original.operation.originalMetadataAcquisition(original.operation.parkOriginalResources());
  const metadataHandle = metadataOnly.operation.originalMetadataAcquisition(metadataOnly.operation.parkOriginalResources());
  assert.deepEqual(selectOriginalInferMetadataAcquisition(metadataHandle,
    'model-metadata-only', metadataOnly.runDefinition.identity), metadataAcquisition);

  const owner = 'model-store-original', definition = original.runDefinition.identity;
  for (const [handle, requestedOwner, requestedDefinition] of [
    [originalHandle, owner, metadataOnly.runDefinition.identity],
    [metadataHandle, 'model-metadata-only', metadataOnly.runDefinition.identity],
  ]) {
    assert.throws(() => selectOriginalInferStoreBootstrapAcquisition(handle, requestedOwner, requestedDefinition),
      {code: 'InferOriginalMetadataAcquisitionUnavailable'});
  }
  assert.deepEqual(selectOriginalInferStoreBootstrapAcquisition(originalHandle, owner, definition), bounds);
  for (const [fixture, handle, requestedOwner] of [
    [original, originalHandle, owner], [metadataOnly, metadataHandle, 'model-metadata-only'],
  ]) {
    await assert.rejects(fixture.operation.close(), {code: 'MoonBitHostFailure'});
    assert.equal(fixture.operation.cleanupPending(), true);
    assert.throws(() => selectOriginalInferMetadataAcquisition(handle, requestedOwner, fixture.runDefinition.identity),
      {code: 'InferOriginalMetadataAcquisitionUnavailable'});
  }
  assert.throws(() => selectOriginalInferStoreBootstrapAcquisition(originalHandle, owner, definition),
    {code: 'InferOriginalMetadataAcquisitionUnavailable'});
  assert.equal(original.sends() + metadataOnly.sends(), 0);
});
