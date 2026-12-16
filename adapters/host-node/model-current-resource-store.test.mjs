// Compare the checked Model originals and the bounded Resource document at
// the Node bridge. The combined Store tests exercise the physical file
// and exact Journal provenance separately.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import {link, mkdir, mkdtemp, readFile, rm, stat, writeFile} from 'node:fs/promises';
import {syncBuiltinESMExports} from 'node:module';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import {createHash} from 'node:crypto';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {currentResourceFixture} from './model-current-resource.fixture.mjs';
import {prepareCombinedWorkspacePublication} from './fixtures/workspace-combined-content-store.fixture.mjs';
import {selectOriginalInferMetadataAcquisition, selectOriginalInferResourceCodecAcquisition,
  selectOriginalInferStoreBootstrapAcquisition}
  from './infer-operation.mjs';
import {canonicalText} from '../../scripts/check-canonical-json.mjs';
import {assertStoreOwnerHeld, observeStoreOwnerAcquisitions}
  from '../store-local/fixtures/publication-owner-lock.fixture.mjs';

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

test('combined Model Store checks the exact Store role before opening retained evidence', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-model-store-original-role-'));
  const {journal, openPublisher} = prepareCombinedWorkspacePublication({directory, capacityBytes: 65536,
    maxObjectBytes: 16384, maxObjects: 8, maxContractNodes: 4096, maxContractDepth: 64});
  t.after(async () => {
    assert.equal((await journal.close()).pending, false);
    await rm(directory, {recursive: true});
  });
  const publisher = await openPublisher();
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

  const filename = join(directory, 'checkpoints', 'private-evidence.key');
  const pending = join(directory, 'checkpoints', 'private-store', 'pending');
  await mkdir(pending, {recursive: true, mode: 0o700});
  const open = fs.promises.open;
  const opendir = fs.opendirSync;
  let keys = 0, directories = 0, uses = 0;
  const keyHook = t.mock.method(fs.promises, 'open', (path, ...args) => {
    if (path === filename) keys++;
    return open(path, ...args);
  });
  const directoryHook = t.mock.method(fs, 'opendirSync', (path, ...args) => {
    if (path === pending) directories++;
    return opendir(path, ...args);
  });
  syncBuiltinESMExports();
  try {
    const loan = publisher.bindModelResourceCutEvidenceKey(undefined);
    const borrow = (handle, owner, definition) => loan(bounds, () => {
      assert.deepEqual(selectOriginalInferStoreBootstrapAcquisition(handle, owner, definition), bounds);
    }, () => ++uses);
    const owner = 'model-store-original', definition = original.runDefinition.identity;
    for (const [handle, requestedOwner, requestedDefinition] of [
      [undefined, owner, definition],
      [{...originalHandle}, owner, definition],
      [originalHandle, 'model-other', definition],
      [originalHandle, owner, metadataOnly.runDefinition.identity],
      [metadataHandle, 'model-metadata-only', metadataOnly.runDefinition.identity],
    ]) {
      await assert.rejects(borrow(handle, requestedOwner, requestedDefinition),
        {code: 'InferOriginalMetadataAcquisitionUnavailable'});
      assert.deepEqual({keys, directories, uses}, {keys: 0, directories: 0, uses: 0});
    }
    assert.equal(await borrow(originalHandle, owner, definition), 1);
    assert.deepEqual({keys, directories, uses}, {keys: 1, directories: 1, uses: 1});
    assert.equal(original.sends() + metadataOnly.sends(), 0);
  } finally {
    keyHook.mock.restore();
    directoryHook.mock.restore();
    syncBuiltinESMExports();
  }
});

test('combined Model Store respects the selected directory entry allowance', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-model-store-entry-allowance-'));
  const configuration = {directory, capacityBytes: 65536, maxObjectBytes: 16384, maxObjects: 8,
    maxContractNodes: 4096, maxContractDepth: 64};
  const journals = [];
  async function open() {
    const {journal, openPublisher} = prepareCombinedWorkspacePublication(configuration);
    journals.push(journal);
    return {journal, publisher: await openPublisher()};
  }
  t.after(async () => {
    for (const journal of journals) assert.equal((await journal.close()).pending, false);
    await rm(directory, {recursive: true});
  });
  const first = await open();
  const control = runtimeCore(moon).publicationControl;
  let uses = 0;
  async function borrow(publisher, maxDirectoryEntries) {
    const bounds = {maxWireBytes: 4096, maxDirectoryEntries};
    const original = await currentResourceFixture(moon, control, 'meta', {
      storeBootstrap: bounds,
      metadataAcquisition: {metadata: {maxWireBytes: 1024, maxLedgerEntries: 8},
        directory: {maxWireBytes: 1024, maxDirectoryEntries: 8}, retainedBytes: 7000n, workspaceBytes: 3000n},
    });
    const park = original.operation.parkOriginalResources();
    const acquisition = original.operation.originalMetadataAcquisition(park);
    const current = () => assert.deepEqual(selectOriginalInferStoreBootstrapAcquisition(
      acquisition, 'model-meta', original.runDefinition.identity), bounds);
    const selected = publisher.bindModelResourceCutEvidenceKey(undefined);
    try {return await selected(bounds, current, () => ++uses);}
    finally {assert.equal(original.sends(), 0);}
  }

  const root = join(directory, 'checkpoints', 'private-store');
  const pending = join(root, 'pending');
  await mkdir(pending, {recursive: true, mode: 0o700});
  const name = [cid('a'), cid('b'), cid('c')].join(':').replace(':', '-');
  const unpublished = join(root, name);
  const cleanup = join(pending, name);
  const bytes = Buffer.from('unpublished Model state');
  await writeFile(unpublished, bytes, {flag: 'wx', mode: 0o600});
  await link(unpublished, cleanup);
  const before = await stat(unpublished, {bigint: true});

  await assert.rejects(borrow(first.publisher, 0), error =>
    error.code === 'MoonBitHostFailure' && error.cause?.code === 'PublicationStoreBootstrapEntriesLimit');
  assert.equal(uses, 0);
  assert.deepEqual(await readFile(unpublished), bytes);
  assert.deepEqual(await readFile(cleanup), bytes);
  assert.equal((await stat(cleanup, {bigint: true})).ino, before.ino);

  assert.equal((await first.journal.close()).pending, false);
  const reopened = await open();
  assert.equal(await borrow(reopened.publisher, 1), 1);
  await assert.rejects(stat(unpublished), {code: 'ENOENT'});
  await assert.rejects(stat(cleanup), {code: 'ENOENT'});
});

for (const boundary of ['open', 'stat']) {
  test(`combined Model Store rechecks Scope after evidence key ${boundary}`, async t => {
    const directory = await mkdtemp(join(tmpdir(), 'actql-model-store-current-'));
    const configuration = {directory, capacityBytes: 65536, maxObjectBytes: 16384, maxObjects: 8,
      maxContractNodes: 4096, maxContractDepth: 64};
    const {journal, openPublisher} = prepareCombinedWorkspacePublication(configuration);
    t.after(async () => {
      assert.equal((await journal.close()).pending, false);
      await rm(directory, {recursive: true});
    });
    const publisher = await openPublisher();
    const bounds = {maxWireBytes: 4096, maxDirectoryEntries: 8};
    const original = await currentResourceFixture(moon, runtimeCore(moon).publicationControl, 'meta', {
      storeBootstrap: bounds,
      metadataAcquisition: {metadata: {maxWireBytes: 1024, maxLedgerEntries: 8},
        directory: {maxWireBytes: 1024, maxDirectoryEntries: 8}, retainedBytes: 7000n, workspaceBytes: 3000n},
    });
    const park = original.operation.parkOriginalResources();
    const acquisition = original.operation.originalMetadataAcquisition(park);
    const current = () => assert.deepEqual(selectOriginalInferStoreBootstrapAcquisition(
      acquisition, 'model-meta', original.runDefinition.identity), bounds);
    const filename = join(directory, 'checkpoints', 'private-evidence.key');
    const before = await stat(filename, {bigint: true});
    const open = fs.promises.open;
    let selected, stopped, opens = 0, uses = 0;
    const hook = t.mock.method(fs.promises, 'open', async (path, ...args) => {
      const physical = await open(path, ...args);
      if (path === filename) {
        opens++;
        if (selected === undefined) {
          selected = physical;
          async function stopScope() {
            stopped = assert.rejects(original.operation.close(), {code: 'MoonBitHostFailure'});
            await stopped;
          }
          if (boundary === 'open') await stopScope();
          else {
            const stat = physical.stat.bind(physical);
            physical.stat = async (...options) => {
              const fact = await stat(...options);
              await stopScope();
              return fact;
            };
          }
        }
      }
      return physical;
    });
    syncBuiltinESMExports();
    try {
      const borrow = publisher.bindModelResourceCutEvidenceKey(undefined);
      const unavailable = {code: 'InferOriginalMetadataAcquisitionUnavailable'};
      await assert.rejects(borrow(bounds, current, () => ++uses), unavailable);
      assert.ok(stopped, 'the original Scope stops while its acquired file is open');
      assert.equal(selected.fd, -1);
      await assert.rejects(borrow(bounds, current, () => ++uses), unavailable);
      assert.equal(opens, 1, 'the stopped Scope cannot acquire a replacement file');
      assert.equal(uses, 0);
      assert.equal(original.sends(), 0);
      assert.equal(original.operation.cleanupPending(), true);
      assert.strictEqual(original.operation.originalResourceParkCurrent(park), park);
      const after = await stat(filename, {bigint: true});
      assert.equal(after.ino, before.ino);
      assert.equal(after.mtimeNs, before.mtimeNs);
    } finally {
      hook.mock.restore();
      syncBuiltinESMExports();
      if (selected?.fd >= 0) await selected.close();
    }
    assert.equal(await publisher.withCheckpointEvidenceKey(() => true), true);
    assert.equal((await journal.close()).pending, false);
  });
}

for (const operation of ['Model input', 'retirement']) {
  test(`combined ${operation} keeps the failed recovery directory close with its Publisher`, async t => {
    const directory = await mkdtemp(join(tmpdir(), 'actql-model-recovery-directory-close-'));
    const configuration = {directory, capacityBytes: 65536, maxObjectBytes: 16384,
      maxObjects: 8, maxContractNodes: 4096, maxContractDepth: 64};
    const journals = [];
    async function open() {
      const {journal, openPublisher} = prepareCombinedWorkspacePublication(configuration);
      journals.push(journal);
      return {journal, publisher: await openPublisher()};
    }
    t.after(async () => {
      for (const journal of journals) assert.equal((await journal.close()).pending, false);
      await rm(directory, {recursive: true});
    });

    const acquisitions = observeStoreOwnerAcquisitions(t.mock);
    const {journal, publisher} = await open();
    assert.equal(acquisitions.length, 1);
    const [originalOwner] = acquisitions;
    const publication = join(directory, 'publication');
    const pending = join(directory, 'checkpoints', 'private-store', 'pending');
    await mkdir(pending, {recursive: true, mode: 0o700});
    const opendir = fs.opendirSync;
    const opened = [], closeAttempts = [];
    const refusal = Object.assign(new Error('Original recovery directory close failed'), {code: 'EIO'});
    let denyClose = true, uses = 0;
    const hook = t.mock.method(fs, 'opendirSync', function(path, ...options) {
      const handle = Reflect.apply(opendir, fs, [path, ...options]);
      if (path === pending) {
        const close = handle.closeSync.bind(handle);
        opened.push({handle, close});
        handle.closeSync = () => {
          closeAttempts.push(handle);
          if (denyClose) throw refusal;
          return close();
        };
      }
      return handle;
    });
    syncBuiltinESMExports();

    const borrow = {
      'Model input': owner => owner.bindModelResourceCutEvidenceKey(undefined)(
        {maxWireBytes: 4096, maxDirectoryEntries: 8}, () => undefined, () => ++uses),
      retirement: async owner => {
        owner.prepareOriginalModelRetirement(() => true);
        return ++uses;
      },
    };
    const use = borrow[operation];
    const other = borrow[operation === 'Model input' ? 'retirement' : 'Model input'];

    try {
      await assert.rejects(use(publisher), error => error.cause === refusal);
      assert.equal(opened.length, 1);
      const [{handle}] = opened;
      assert.equal(handle.readSync(), null);
      await assert.rejects(use(publisher));
      assert.equal(opened.length, 1, 'a pending close cannot acquire a replacement directory');
      await assert.rejects(other(publisher));
      assert.equal(opened.length, 1, 'the other entrance cannot acquire a replacement directory');
      assert.equal(uses, 0);
      await assert.rejects(journal.close(), {code: 'PublicationStoreCleanupPending'});
      assert.equal(originalOwner.isOpen, true);
      assertStoreOwnerHeld(publication);
      assert.deepEqual(acquisitions, [originalOwner]);
      assert.equal(handle.readSync(), null);
      assert.equal(closeAttempts.length, 2);
      assert.ok(closeAttempts.every(attempt => attempt === handle));

      denyClose = false;
      assert.equal((await journal.close()).pending, false);
      assert.equal(opened.length, 1, 'Publisher close retries only the original directory');
      assert.equal(closeAttempts.length, 3);
      assert.equal(closeAttempts[2], handle);
      assert.throws(() => handle.readSync(), {code: 'ERR_DIR_CLOSED'});
      assert.equal(originalOwner.isOpen, false);

      const reopened = await open();
      assert.equal(acquisitions.length, 2);
      assert.notStrictEqual(acquisitions[1], originalOwner);
      assert.equal(await use(reopened.publisher), 1);
      assert.equal(opened.length, 2);
      assert.throws(() => opened[1].handle.readSync(), {code: 'ERR_DIR_CLOSED'});
    } finally {
      hook.mock.restore();
      syncBuiltinESMExports();
      for (const {close} of opened) {
        try { close(); }
        catch (error) { if (error.code !== 'ERR_DIR_CLOSED') throw error; }
      }
    }
  });
}
