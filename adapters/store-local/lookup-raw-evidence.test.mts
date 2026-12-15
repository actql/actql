// Real encrypted Store and holding owner; semantic Core admission is a
// separate boundary. The descriptor below is explicit authored test DATA.
import assert from 'node:assert/strict';
import test from 'node:test';
import {createHash} from 'node:crypto';
import fs, {mkdtemp, readFile, rm} from 'node:fs/promises';
import {join} from 'node:path';
import {syncBuiltinESMExports} from 'node:module';
import {tmpdir} from 'node:os';
import {openCombinedWorkspaceContent} from '../host-node/fixtures/workspace-combined-content-store.fixture.mjs';
import {preparePrivatePublicationHolding} from '../host-common/private-publication-holding.mjs';

const cid = (value: string | Uint8Array) => `sha256:${createHash('sha256').update(value).digest('hex')}`;
async function fixture(t: test.TestContext) {
  const directory = await mkdtemp(join(tmpdir(), 'actql-lookup-raw-'));
  const configuration = {directory, capacityBytes: 1048576,
    maxObjectBytes: 16384, maxObjects: 40, maxContractNodes: 1000, maxContractDepth: 30};
  const open = () => openCombinedWorkspaceContent(configuration, {privateEvidence: true});
  const store = await open();
  const stores = [store];
  let passed = false;
  t.after(async () => {
    for (const current of stores) assert.equal(await current.close(), true);
    if (passed) await rm(directory, {recursive:true, force:true});
    else t.diagnostic(`Preserved lookup raw Store failure: ${directory}`);
  });
  return {store, directory, open, stores, pass() {passed = true;}};
}
const transport = Buffer.from('{"files":[{"id":"original","text":"raw transport, not projected ContentRef"}]}\r\n');
const binding = () => ({name:'lookup_raw_response' as const, semanticCid:cid('original raw metadata'),
  holdingCid:cid('original lookup holding'), wire:'{"version":"actql-lookup-raw-response/0.1"}',
  contentCid:cid(transport), byteCount:transport.byteLength});
const readBinding = ({semanticCid, holdingCid, wire, contentCid, byteCount}: ReturnType<typeof binding>) =>
  ({semanticCid, holdingCid, wire, contentCid, byteCount});

test('lookup raw holding encrypts original bytes and restores the same descriptor after cold reopen', async t => {
  const f = await fixture(t), original = binding();
  const owner = preparePrivatePublicationHolding(f.store, original, transport);
  const record = await owner.commit();
  assert.equal(owner.status().committed, true);
  assert.equal(owner.status().preparedPending, false);
  assert.equal(record.holding_cid, original.holdingCid);
  assert.equal(record.manifest_cid, original.semanticCid);
  assert.equal(record.objects.length, 2);
  for (const object of record.objects) {
    const hex = object.cid.slice(7);
    const stored = await readFile(join(f.directory, 'publication', 'objects', hex));
    assert.equal(cid(stored), object.cid);
    assert.equal(stored.includes(transport), false);
    assert.equal(stored.includes(Buffer.from(original.wire)), false);
  }
  assert.equal(await f.store.close(), true);
  const cold = await f.open(); f.stores.push(cold);
  const restored = await cold.confirmLookupRawEvidence(readBinding(original));
  assert.deepEqual(restored!.bytes, transport);
  assert.equal(restored!.record.holding_cid, original.holdingCid);
  await assert.rejects(cold.confirmModelRawEvidence(readBinding(original)),
    {code:'PublicationPrivateEvidenceCorrupt'});
  const retained = preparePrivatePublicationHolding(cold, original, transport);
  assert.equal((await retained.commit()).holding_cid, original.holdingCid);
  assert.equal(retained.status().preparedPending, false);
  f.pass();
});

test('lookup raw Store rejects changed physical bytes before reserving a writer', async t => {
  const f = await fixture(t), original = readBinding(binding()), before = f.store.status();
  const originalOpen = fs.open;
  const staging = join(f.directory, 'publication', 'staging', 'object-');
  let writers = 0;
  const open = t.mock.method(fs, 'open', async (...args: Parameters<typeof originalOpen>) => {
    if (String(args[0]).startsWith(staging)) writers++;
    return originalOpen(...args);
  });
  syncBuiltinESMExports();
  t.after(() => { open.mock.restore(); syncBuiltinESMExports(); });
  await assert.rejects(f.store.prepareLookupRawEvidence(original, Buffer.from('different')),
    {code:'PublicationModelRawContentMismatch'});
  assert.equal(writers, 0);
  assert.deepEqual(f.store.status(), before);
  assert.equal(await f.store.confirmLookupRawEvidence(original), undefined);
  f.pass();
});

for (const {name, confirm} of [
  {name: 'model_raw_response', confirm: 'confirmModelRawEvidence'},
  {name: 'lookup_raw_response', confirm: 'confirmLookupRawEvidence'},
] as const) {
  test(`${name} confirmation reads the original descriptor and ciphertext once`, async t => {
    const f = await fixture(t);
    const original = binding();
    const record = await preparePrivatePublicationHolding(f.store,
      {...original, name}, transport).commit();
    const selected = readBinding(original);
    const publication = join(f.directory, 'publication');
    const directory = join(publication, 'physical-holdings');
    const holding = join(directory, `${original.holdingCid.slice(7)}.json`);
    const payloads = new Map(record.objects.map(object => [
      join(publication, 'objects', object.cid.slice(7)), 0,
    ]));
    let holdingReads = 0;
    let acknowledgements = 0;
    const originalOpen = fs.open;
    const open = t.mock.method(fs, 'open', async (...args: Parameters<typeof originalOpen>) => {
      const [file] = args;
      const handle = await originalOpen(...args);
      if (file === holding) holdingReads++;
      if (typeof file === 'string' && payloads.has(file)) {
        payloads.set(file, (payloads.get(file) ?? 0) + 1);
      }
      if (file === directory) {
        const sync = handle.sync.bind(handle);
        handle.sync = async () => {
          await sync();
          acknowledgements++;
        };
      }
      return handle;
    });
    syncBuiltinESMExports();
    try {
      const confirmation = f.store[confirm](selected);
      selected.wire = '{"descriptor":"later change"}';
      const observed = await confirmation;
      assert.deepEqual(observed?.bytes, transport);
      assert.deepEqual(observed?.record, record);
      assert.deepEqual([...payloads.values()], [1, 1]);
      assert.equal(holdingReads, 1);
      assert.equal(acknowledgements, 1);
    } finally {
      open.mock.restore();
      syncBuiltinESMExports();
    }
    await assert.rejects(f.store[confirm](selected), {code: 'PublicationPrivateEvidenceConflict'});
    f.pass();
  });
}
