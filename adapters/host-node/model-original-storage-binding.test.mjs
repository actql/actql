import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {mkdtemp, readFile, rm, stat, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {tmpdir} from 'node:os';
import test from 'node:test';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {prepareOrdinaryHostJournal} from './ordinary-host-journal.mjs';
import {observeOriginalLocalPublisherDatabase} from '../store-local/original-publication-database.mjs';
import {localSqliteCombinedFormat} from '../store-local/local-sqlite-format.generated.mjs';

const cid = n => `sha256:${n.repeat(64)}`;
const digest = wire => `sha256:${createHash('sha256').update(wire).digest('hex')}`;
const authority = cid('1');
const selectedStoreWire = '{"version":"actql-local-publication-store/0.1","isolation":"execution-namespace","store_authority_cid":"sha256:1111111111111111111111111111111111111111111111111111111111111111"}';
const selectedStoreCid = 'sha256:247d00ffcfddef53c9631b096e4ee3dfd37e2f83a035e0bcf6f7559b852476df';
const control = runtimeCore(moon).publicationControl;
const limits = {maxWireBytes: 2048, maxNodes: 32, maxDepth: 2};

async function fixture(t) {
  const parent = await mkdtemp(join(tmpdir(), 'actql-original-storage-binding-'));
  const root = join(parent, 'original');
  const journals = [];
  t.after(async () => {
    for (const journal of journals) assert.equal((await journal.close()).pending, false);
    await rm(parent, {recursive: true, force: true});
  });
  async function open(directory = root) {
    const journal = prepareOrdinaryHostJournal({host: {}, installation: {root: directory}, generation: {}});
    journals.push(journal);
    const {openPublisher} = await journal.openCanonicalValuesInstallation({
      directory: join(directory, 'publication'), capacityBytes: 4096,
      maxObjectBytes: 2048, maxObjects: 8, maxContractNodes: 32, maxContractDepth: 4,
    }, {profile: 'standard', moon, principal: 'ordinary-test', observedAt: '2026-10-13T00:00:04.000Z',
      subjects: {controlConnection: 'actql-remote-host', configuredConnections: [], modelTasks: []}});
    return {journal, publisher: await openPublisher()};
  }
  return {root, open, foreignRoot: join(parent, 'foreign')};
}

test('combined Publisher observes its own SQLite original and refuses copied or retired bindings', async t => {
  const f = await fixture(t);
  const {journal, publisher} = await f.open();
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const database = await stat(join(f.root, stateDirectory, journalDatabaseFile), {bigint: true});
  const {connection, ...observation} = observeOriginalLocalPublisherDatabase(publisher.view, publisher.owner);
  assert.deepEqual(observation, {
    authorityCid: publisher.authorityInScope(), device: database.dev, inode: database.ino,
  });
  assert.strictEqual(observeOriginalLocalPublisherDatabase(publisher.view, publisher.owner).connection, connection);
  assert.throws(() => observeOriginalLocalPublisherDatabase({...publisher.view}, publisher.owner),
    {code: 'PublicationStoreOwnershipLost'});
  const foreign = await f.open(f.foreignRoot);
  assert.throws(() => observeOriginalLocalPublisherDatabase(foreign.publisher.view, publisher.owner),
    {code: 'PublicationStoreOwnershipLost'});
  assert.equal((await journal.close()).pending, false);
  assert.throws(() => observeOriginalLocalPublisherDatabase(publisher.view, publisher.owner),
    {code: 'HostJournalPreparationUnavailable'});

  const reopened = await f.open();
  const {connection: reopenedConnection, ...reopenedObservation} =
    observeOriginalLocalPublisherDatabase(reopened.publisher.view, reopened.publisher.owner);
  assert.deepEqual(reopenedObservation, observation);
  assert.notStrictEqual(reopenedConnection, connection);
  assert.throws(() => observeOriginalLocalPublisherDatabase(reopened.publisher.view, publisher.owner),
    {code: 'PublicationStoreOwnershipLost'});
});

test('combined Publisher refuses modified Store metadata after original issuance', async t => {
  const f = await fixture(t);
  const {journal, publisher} = await f.open();
  const {connection, ...original} = observeOriginalLocalPublisherDatabase(publisher.view, publisher.owner);
  const path = join(f.root, 'source', 'store.json');
  const wire = await readFile(path);
  try {
    await writeFile(path, Buffer.concat([wire, Buffer.from(' ')]));
    assert.throws(() => observeOriginalLocalPublisherDatabase(publisher.view, publisher.owner),
      {code: 'LocalAccountJournalOriginalChanged'});
  } finally {
    await writeFile(path, wire);
  }
  assert.equal((await journal.close()).pending, false);
  const reopened = await f.open();
  const {connection: reopenedConnection, ...reopenedOriginal} =
    observeOriginalLocalPublisherDatabase(reopened.publisher.view, reopened.publisher.owner);
  assert.deepEqual(reopenedOriginal, original);
  assert.notStrictEqual(reopenedConnection, connection);
});

test('original storage binding independent canonical vector and contradictions use actual Common validator', () => {
  const body = {key_generation_cid: cid('2'), private_namespace: 'local-continuation-private',
    store_authority_cid: authority, store_contract_cid: selectedStoreCid,
    store_contract_wire: selectedStoreWire, version: 'actql-model-original-storage-binding/0.1'};
  const expected = 'sha256:78c803436a1ff3cb68ebd954f539a2353049544615e942931d7aa0ab6839e2a3';
  assert.equal(digest(JSON.stringify(body)), expected);
  const admitted = control.sealRunEvidence('model_original_storage_binding', JSON.stringify(body), limits);
  assert.equal(admitted.identity, expected);
  for (const change of [{store_contract_cid: cid('3')}, {store_authority_cid: cid('3')},
    {store_contract_wire: selectedStoreWire.replace('execution-namespace', 'shared')},
    {private_namespace: 'publication-private'}, {key_generation_cid: null},
    {holding_cid: cid('4')}, {artifact_cid: cid('4')}, {path: '/test/not-a-binding'}]) {
    assert.throws(() => control.sealRunEvidence('model_original_storage_binding',
      JSON.stringify({...body, ...change}), limits));
  }
});
