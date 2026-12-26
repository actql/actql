// Actual Store custody and directory ACK faults. The preparation/confirmation
// ports below are explicit boundary doubles, not genuine Core admission.
import test from 'node:test';
import type {TestContext} from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {mkdtemp, readFile, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {openPhysicalPublication} from '../store-local/fixtures/physical-store.fixture.mjs';
import {interceptContentDirectorySync} from '../store-local/fixtures/publication-sync.fixture.mjs';
import {preparePrivatePublicationHolding} from './private-publication-holding.mjs';
import {cidHex, exactUtf8WireMatches, PublicationStoreError} from '../store-local/publication-store-io.mjs';
import {createPrivatePublicationEvidence} from '../store-local/publication-store-private-evidence.mjs';

type HoldingStore = Parameters<typeof preparePrivatePublicationHolding>[0];
type HoldingOwner = ReturnType<typeof preparePrivatePublicationHolding>;
type PrepareRaw = NonNullable<HoldingStore['prepareModelRawEvidence']>;
type RawBinding = Parameters<PrepareRaw>[0];
type Binding = Parameters<typeof preparePrivatePublicationHolding>[1];
type FixtureBinding = Exclude<Binding, RawBinding> |
  (RawBinding & Readonly<{name: 'model_raw_response'}>);
type HoldingRecord = Parameters<HoldingStore['commitPhysicalHolding']>[0];
type CustodyFailure = Error & Readonly<{code?: string; cleanupPending?: boolean; cleanupHandle?: unknown}>;

const cid = (bytes: string | Uint8Array) => `sha256:${createHash('sha256').update(bytes).digest('hex')}`;

async function fixture(t: TestContext, raw: boolean) {
  const directory = await mkdtemp(join(tmpdir(), 'actql-c-private-pending-'));
  const binding = {name: raw ? 'model_raw_response' as const : 'effect_preview' as const,
    semanticCid: cid('pending original semantic'), holdingCid: cid('pending original holding'),
    wire: '{"original":null}', ...(raw ? {contentCid: cid('raw'), byteCount: 3} : {})};
  // The original fixture uses the same flag for the name, raw fields and bytes.
  const ownerBinding = binding as FixtureBinding;
  const lostAck = Object.assign(new Error('IndependentDirectoryAckFailure'), {code: 'EIO'});
  let failSync = false;
  const {content: store, raw: publication, close} = await openPhysicalPublication({directory, namespace: 'publication-private',
    capacityBytes: 65536, maxObjectBytes: 4096, maxObjects: 8, privateEvidenceKey: Buffer.alloc(32, 7)});
  interceptContentDirectorySync(t, directory, 'physical-holdings', async sync => {
    if (failSync) throw lostAck;
    await sync();
  });
  const object = await store.preparePrivateEvidence(raw ? 'model_raw_content' : binding.name,
    raw ? 'raw' : binding.wire, binding.semanticCid);
  const record: HoldingRecord = {version: 'actql-local-physical-holding/0.1', namespace: 'publication-private',
    holding_cid: binding.holdingCid, manifest_cid: binding.semanticCid,
    objects: [{cid: object.physicalCid, byte_count: object.bytes}]};
  failSync = true;
  await assert.rejects(store.commitPhysicalHolding(record, [object.prepared]), error => error === lostAck);
  const objectPath = join(directory, 'publication', 'objects', object.physicalCid.slice(7));
  const holdingPath = join(directory, 'publication', 'physical-holdings', binding.holdingCid.slice(7) + '.json');
  const originalBytes = await readFile(objectPath), originalHolding = await readFile(holdingPath);
  assert.equal(await object.prepared.release(), false);
  assert.equal(object.prepared.status().pending, true);
  // Never remove an unresolved original Store. If same-operation reconciliation
  // or close fails, the test teardown itself fails and leaves the directory.
  t.after(async () => {
    failSync = false;
    await store.commitPhysicalHolding(record, []);
    await store.retirePhysicalHolding(binding.holdingCid);
    assert.equal(await close(), true);
    await rm(directory, {recursive: true, force: true});
  });
  const counts = {prepare: 0, commit: 0};
  const constructionFailure = Object.assign(new Error('IndependentDescriptorConstructionFailure'),
    {cleanupPending: true, cleanupHandle: object.prepared});
  const boundary = raw ? {
    async confirmModelRawEvidence() { return undefined; },
    async prepareModelRawEvidence() { counts.prepare++; throw constructionFailure; },
    async commitPhysicalHolding() { counts.commit++; throw lostAck; },
  } : {
    async confirmPrivateEvidence() { return undefined; },
    async preparePrivateEvidence() { counts.prepare++; return object; },
    async commitPhysicalHolding() { counts.commit++; throw lostAck; },
  };
  const owner = ownerBinding.name === 'model_raw_response'
    ? preparePrivatePublicationHolding(boundary, ownerBinding, Buffer.from('raw'))
    : preparePrivatePublicationHolding(boundary, ownerBinding, undefined);
  const checkBytes = async () => {
    assert.deepEqual(await readFile(objectPath), originalBytes);
    assert.deepEqual(await readFile(holdingPath), originalHolding);
    assert.equal(object.prepared.status().pending, true);
    await assert.rejects(publication.close(), {code: 'PublicationStoreCleanupPending'});
  };
  const reconcile = async () => {
    failSync = false;
    const confirmed = await store.commitPhysicalHolding(record, []);
    assert.equal(confirmed.created, false);
    assert.equal(object.prepared.status().pending, false);
    // Already adopted handles legitimately return false with pending=false.
    assert.equal(await object.prepared.release(), false);
  };
  return {owner, object, counts, checkBytes, reconcile, constructionFailure, binding: ownerBinding};
}

const pending = (owner: HoldingOwner) => (error: unknown) => {
  assert.equal((error as CustodyFailure).code, 'PrivatePublicationHoldingCleanupPending');
  assert.equal((error as CustodyFailure).cleanupPending, true);
  assert.equal((error as CustodyFailure).cleanupHandle, owner);
  return true;
};

test('private holding: false construction cleanup keeps same custody and blocks new preparation', async t => {
  const f = await fixture(t, true);
  await assert.rejects(f.owner.commit(), error => error === f.constructionFailure);
  const retry = f.owner.commit();
  assert.equal(f.owner.commit(), retry);
  await assert.rejects(retry, pending(f.owner));
  assert.equal(f.counts.prepare, 1);
  assert.equal(f.counts.commit, 0);
  assert.equal(f.owner.status().preparedPending, true);
  assert.equal(f.owner.status().abandoned, false);
  await f.checkBytes();
  await f.reconcile();
  assert.equal(await f.owner.abort(), true);
  assert.equal(f.owner.status().preparedPending, false);
});

test('private holding: false construction cleanup cannot report abort complete or lose retry handle', async t => {
  const f = await fixture(t, true);
  await assert.rejects(f.owner.commit(), error => error === f.constructionFailure);
  const first = f.owner.abort();
  assert.equal(f.owner.abort(), first);
  await assert.rejects(first, pending(f.owner));
  assert.equal(f.owner.status().preparedPending, true);
  assert.equal(f.owner.status().abandoned, false);
  await f.checkBytes();
  await assert.rejects(f.owner.abort(), pending(f.owner));
  assert.equal(f.counts.prepare, 1);
  await f.reconcile();
  assert.equal(await f.owner.abort(), true);
  assert.equal(f.owner.status().preparedPending, false);
});

test('private holding: visible unknown prepared output keeps abort pending until same ACK reconciliation', async t => {
  const f = await fixture(t, false);
  await assert.rejects(f.owner.commit(), {cleanupPending: true, cleanupHandle: f.owner});
  await assert.rejects(f.owner.abort(), pending(f.owner));
  assert.equal(f.owner.status().abandoned, false);
  assert.equal(f.owner.status().preparedPending, true);
  await f.checkBytes();
  await f.reconcile();
  assert.equal(await f.owner.abort(), true);
  assert.equal(f.owner.status().preparedPending, false);
  assert.deepEqual(f.counts, {prepare: 1, commit: 1});
});

// Exercise the shared preparation directly with the real pending content
// holder. The injected descriptor refusal occurs before its writer exists.
function rawPreparation(f: Awaited<ReturnType<typeof fixture>>, primary: unknown) {
  let writingContent = true;
  const unexpected = () => assert.fail('Raw preparation must not borrow an unrelated read or cleanup');
  return createPrivatePublicationEvidence({
    storeAuthorityCid: cid('test raw preparation'),
    maxObjectBytes: 4096,
    privateEvidenceKey: Buffer.alloc(32, 7),
  }, [], {
    active() {},
    cidHex,
    readPhysicalHolding: unexpected,
    readPhysicalHoldingDeletion: unexpected,
    consumeSelectedPhysicalHolding: unexpected,
    retainPhysicalHoldingReader: unexpected,
    confirmPhysicalHoldingDirectory: unexpected,
    materialRetentionCurrent: unexpected,
    retainMaterialOperation: unexpected,
    exactUtf8WireMatches,
    createPreparedObjectWriter(bytes) {
      if (!writingContent) throw primary;
      writingContent = false;
      assert.equal(bytes, f.object.bytes);
      return {
        async append(envelope) { assert.equal(envelope.byteLength, f.object.bytes); },
        async seal() { return {cid: f.object.physicalCid, bytes: f.object.bytes, prepared: f.object.prepared}; },
        cancel: unexpected,
        status: unexpected,
      };
    },
  }).prepareModelRawEvidence;
}

const rawBinding = ({semanticCid, holdingCid, wire, contentCid, byteCount}: RawBinding) =>
  ({semanticCid, holdingCid, wire, contentCid, byteCount});

test('private holding: actual raw preparation catch exports false-release cleanup custody', async t => {
  const f = await fixture(t, true);
  const primary = new PublicationStoreError('PublicationObjectLimit');
  await assert.rejects(rawPreparation(f, primary)(rawBinding(f.binding as RawBinding), Buffer.from('raw')), error => {
    assert.equal(error, primary);
    assert.equal((error as CustodyFailure).code, 'PublicationObjectLimit');
    assert.equal((error as CustodyFailure).cleanupPending, true);
    assert.equal((error as CustodyFailure).cleanupHandle, f.object.prepared);
    return true;
  });
  await f.checkBytes();
  await f.reconcile();
});

test('private holding: frozen raw preparation primary retains cause and same cleanup custody', async t => {
  const f = await fixture(t, true);
  const primary = Object.freeze(new PublicationStoreError('PublicationObjectLimit'));
  await assert.rejects(rawPreparation(f, primary)(rawBinding(f.binding as RawBinding), Buffer.from('raw')), error => {
    assert.equal((error as CustodyFailure).code, 'PublicationObjectLimit');
    assert.equal((error as CustodyFailure).cause, primary);
    assert.equal((error as CustodyFailure).cleanupPending, true);
    assert.equal((error as CustodyFailure).cleanupHandle, f.object.prepared);
    return true;
  });
  await f.checkBytes();
  await f.reconcile();
});
