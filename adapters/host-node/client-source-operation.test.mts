import assert from 'node:assert/strict';
import fs from 'node:fs';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {DatabaseSync} from 'node:sqlite';
import test from 'node:test';
import type {TestContext} from 'node:test';
import {openClientRequestJournal} from './client-request-journal.mjs';
import {openLocalPublicationStore} from '../store-local/publication-store.mjs';
import {prepareLocalPublicationStoreOwnership, closePreparedLocalPublicationStoreOwnership} from '../store-local/prepared-publication-store-ownership.mjs';
import {createPublicationContractControlFixture} from '../host-common/publication-contract-control.fixture.mjs';
import {request, requestControl, controls, definition, options}
  from './fixtures/original-plan-journal.mjs';

type Journal = ReturnType<typeof openClientRequestJournal>;
type MutableInventory = {acquisitions: number; infer: object[]; serialization: number[][];
  effects: boolean; graphCarrier: boolean};
type InventoryChange = {[Key in keyof MutableInventory]: [Key, MutableInventory[Key]]}[keyof MutableInventory];
type MutableInventoryFields = Record<keyof MutableInventory, MutableInventory[keyof MutableInventory]>;

// Physical SQLite/Store originals are real; semantic compiler controls below
// are explicit stand-ins. Public process-kill tests separately exercise Common.
async function localOwnerFixture(t: TestContext, {standalone = false, beforeOpen}:
  Readonly<{standalone?: boolean; beforeOpen?: (directory: string) => void | Promise<void>}> = {}) {
  const parent = fileURLToPath(new URL('../../_build/local-owner-journal-fixtures/', import.meta.url));
  fs.mkdirSync(parent, {recursive: true});
  const root = fs.mkdtempSync(join(parent, 'case-'));
  const publicationDirectory = join(root, 'publication'), directory = join(root, 'requests');
  fs.mkdirSync(publicationDirectory, {mode: 0o700});
  const storeConfiguration = {directory: publicationDirectory,
    storeAuthorityCid: 'sha256:' + 'a'.repeat(64), capacityBytes: 1024 * 1024,
    maxObjectBytes: 64 * 1024, maxObjects: 100, maxContractNodes: 4096, maxContractDepth: 64};
  const storeControl = createPublicationContractControlFixture();
  const program = {}, compiled = {}, inventory: MutableInventory = {acquisitions: 0, infer: [], serialization: [], effects: false, graphCarrier: false};
  const {publication: previous} = controls();
  const publication = {...previous,
    checkClientCompiledRunOwner(value: unknown, actual: unknown) {assert.equal(value, compiled); assert.equal(actual, program);},
    checkClientCompiledRunDefinition(value: unknown, actual: typeof definition) {assert.equal(value, compiled); assert.equal(actual.identity, definition.identity);},
    checkClientCompiledLocalExecutionOwner(value: unknown, actual: typeof definition) {
      assert.equal(value, compiled); assert.equal(actual.identity, definition.identity);
      assert.equal(inventory.effects, false); assert.equal(inventory.graphCarrier, false);
    }};
  const control = {...requestControl,
    clientProgramMatchesRequestIdentity: (actual: unknown, identity: unknown) => actual === program && identity === request,
    clientProgramAcquisitionCount: (actual: unknown) => {assert.equal(actual, program); return inventory.acquisitions;},
    clientProgramSerializationOccurrences: (actual: unknown) => {assert.equal(actual, program); return inventory.serialization;},
    clientProgramComposedInferOccurrences: (actual: unknown) => {assert.equal(actual, program); return {$tag: 1, _0: inventory.infer};},
    clientRunStartAction: (_identity: unknown, _retained: unknown, _run: unknown, _cid: unknown, reserved: boolean, current: boolean) => !current ? 5 : reserved ? 1 : 0,
    clientRunPhysicalStartWithCancellationAction: (_identity: unknown, _retained: unknown, _run: unknown, _cid: unknown, reserved: boolean, fresh: boolean, current: boolean, cancelled: boolean) =>
      !current ? 5 : reserved && fresh && !cancelled ? 1 : 0};
  if (beforeOpen !== undefined) await beforeOpen(publicationDirectory);
  let owner = await prepareLocalPublicationStoreOwnership(publicationDirectory);
  let journal: Journal = openClientRequestJournal(directory, {}, standalone ? undefined : owner);
  let store = await openLocalPublicationStore(storeConfiguration, storeControl,
    undefined, undefined, owner);
  const accepted = journal.acceptDefinition(request, options, control, publication);
  journal.reserveDispatch(request, {namespaceId: options.namespaceId, currentAuthorization: true}, control, publication);
  const ref = accepted.ref;
  t.after(async () => {journal.close(); await store.close();
    assert.equal((await closePreparedLocalPublicationStoreOwnership(owner)).pending, false);});
  return {root, directory, ref, program, compiled, inventory, control, publication,
    get journal() {return journal;},
    start(value = {program, compiled}) {return journal.reservePhysicalStart(request,
      {namespaceId: options.namespaceId, ref, currentAuthorization: true, localExecutionOwner: value}, control, publication);},
    frame() {return journal.lookupRunDefinition(ref, control, publication)!;},
    rows() {const db = new DatabaseSync(join(directory, 'client-requests.sqlite3'));
      try {return db.prepare('SELECT * FROM client_local_execution_lock_receipts').all();} finally {db.close();}},
    mutate(sql: string) {const db = new DatabaseSync(join(directory, 'client-requests.sqlite3'));
      try {db.exec(sql);} finally {db.close();}},
    async reopen(beforeReopen?: (directory: string) => void | Promise<void>) {journal.close(); await store.close();
      assert.equal((await closePreparedLocalPublicationStoreOwnership(owner)).pending, false);
      if (beforeReopen !== undefined) await beforeReopen(publicationDirectory);
      owner = await prepareLocalPublicationStoreOwnership(publicationDirectory);
      journal = openClientRequestJournal(directory, {}, owner);
      store = await openLocalPublicationStore(storeConfiguration, storeControl,
        undefined, undefined, owner);}};
}

test('local execution owner receipt atomically binds the original start and only a successor can observe it stopped', async t => {
  const f = await localOwnerFixture(t);
  assert.equal(f.start(), true); assert.equal(f.rows().length, 1);
  const frame = f.frame();
  assert.equal(f.journal.observeStoppedLocalExecutionOwner(f.ref, frame), false);
  assert.throws(() => f.journal.observeStoppedLocalExecutionOwner(f.ref, {...frame}), {code: 'ForeignRunStateObservation'});
  assert.throws(() => f.journal.observeStoppedLocalExecutionOwner({...f.ref, namespaceId: 'foreign'}, frame), {code: 'ForeignRunStateObservation'});
  assert.equal(f.start(), false); assert.equal(f.rows().length, 1);
  await f.reopen();
  const restored = f.frame();
  assert.equal(f.journal.observeStoppedLocalExecutionOwner(f.ref, restored), true);
  assert.equal(f.journal.observeStoppedLocalExecutionOwner(f.ref, restored), true);
  assert.equal(f.frame().revision, restored.revision);
  assert.equal(f.frame().physicalCloseConfirmed, false);
  assert.equal(f.frame().observedTerminalOutcome, null);
});

test('local execution owner receipt rejects foreign and external-work originals before the physical claim', async t => {
  const f = await localOwnerFixture(t);
  for (const value of [{program: {}, compiled: f.compiled}, {program: f.program, compiled: {}}]) {
    assert.throws(() => f.start(value), {code: 'ForeignClientLocalExecutionOwner'});
  }
  for (const [key, value] of [['acquisitions', 1], ['infer', [{}]], ['serialization', [[0, 0]]], ['effects', true], ['graphCarrier', true]] satisfies InventoryChange[]) {
    const previous = f.inventory[key]; (f.inventory as MutableInventoryFields)[key] = value;
    assert.throws(() => f.start(), {code: 'ForeignClientLocalExecutionOwner'});
    (f.inventory as MutableInventoryFields)[key] = previous;
  }
  assert.equal(f.frame().physicalStartReserved, false); assert.equal(f.rows().length, 0);
});

test('local execution owner receipt rolls back with an uncommitted physical-start claim', async t => {
  const f = await localOwnerFixture(t);
  f.mutate("CREATE TRIGGER refuse_physical_start BEFORE UPDATE OF physical_start_reserved ON client_requests BEGIN SELECT RAISE(ABORT, 'fixture'); END");
  assert.throws(() => f.start());
  assert.equal(f.frame().physicalStartReserved, false); assert.equal(f.rows().length, 0);
  f.mutate('DROP TRIGGER refuse_physical_start');
  assert.equal(f.start(), true); assert.equal(f.rows().length, 1);
});

test('owned Journal refuses to add a missing execution-owner table during reopen', async t => {
  const f = await localOwnerFixture(t, {standalone: true});
  assert.equal(f.start(), true);
  f.journal.close();
  const original = () => fs.readdirSync(f.directory).sort()
    .map(name => [name, fs.readFileSync(join(f.directory, name))]);
  const before = original();
  await assert.rejects(f.reopen(), {code: 'UnknownClientRequestJournalFormat'});
  assert.deepEqual(original(), before);
  const standalone = openClientRequestJournal(f.directory);
  try {
    const frame = standalone.lookupRunDefinition(f.ref, f.control, f.publication)!;
    assert.equal(frame.physicalStartReserved, true);
    assert.equal(standalone.observeStoppedLocalExecutionOwner(f.ref, frame), false);
  } finally {standalone.close();}
});

test('local execution owner observation rejects a changed retained frame instead of overwriting a stop', async t => {
  const f = await localOwnerFixture(t); f.start(); await f.reopen();
  const frame = f.frame(); assert.equal(f.journal.observeStoppedLocalExecutionOwner(f.ref, frame), true);
  f.journal.markPhysicalClose(f.ref, 'failed', frame);
  assert.throws(() => f.journal.observeStoppedLocalExecutionOwner(f.ref, frame), {code: 'ClientRunStopObservationChanged'});
  assert.equal(f.journal.observeStoppedLocalExecutionOwner(f.ref, f.frame()), false);
});


test('a different stored anchor cannot certify the original local execution stopped', async t => {
  const f = await localOwnerFixture(t); f.start();
  f.mutate("UPDATE client_local_execution_lock_receipts SET anchor_identity = '00000000-0000-0000-0000-000000000000'");
  await f.reopen();
  assert.equal(f.journal.observeStoppedLocalExecutionOwner(f.ref, f.frame()), false);
  assert.equal(f.frame().physicalCloseConfirmed, false);
});


test('a malformed lock database is refused without resetting its original', async t => {
  const f = await localOwnerFixture(t);
  const original = Buffer.from('malformed SQLite original');
  const name = ['.actql-publication-owner', 'sqlite3'].join('.');
  let selected!: string;
  await assert.rejects(f.reopen(directory => {
    selected = join(directory, name);
    fs.writeFileSync(selected, original);
  }), {code: 'PublicationStoreLeaseUnavailable'});
  assert.deepEqual(fs.readFileSync(selected), original);
});

test('a replacement SQLite lock UUID cannot certify the original local execution stopped', async t => {
  const f = await localOwnerFixture(t);
  assert.equal(f.start(), true);
  const [original] = f.rows();
  assert.ok(original);
  await f.reopen(directory => {
    const name = ['.actql-publication-owner', 'sqlite3'].join('.');
    fs.renameSync(join(directory, name), join(f.root, 'historical-owner.sqlite3'));
  });
  assert.deepEqual(f.rows(), [original]);
  assert.equal(f.journal.observeStoppedLocalExecutionOwner(f.ref, f.frame()), false);
  assert.equal(f.frame().physicalCloseConfirmed, false);
  assert.equal(f.frame().observedTerminalOutcome, null);
});
