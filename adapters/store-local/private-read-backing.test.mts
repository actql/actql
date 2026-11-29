// Actual encrypted Store and Node crypto; portable contract control is a
// double. Exact backing extent is not a complete Model funding declaration.
import assert from 'node:assert/strict';
import test from 'node:test';
import crypto from 'node:crypto';
import type {DecipherGCM} from 'node:crypto';
import {mkdtemp, rm} from 'node:fs/promises';
import {syncBuiltinESMExports} from 'node:module';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {openLocalPublicationStore} from './publication-store.mjs';
import {createPublicationContractControlFixture} from
  '../host-common/publication-contract-control.fixture.mjs';

const cid = (value: string | Uint8Array) => `sha256:${crypto.createHash('sha256').update(value).digest('hex')}`;
const name = 'model_invocation_evidence';

async function fixture(t: test.TestContext,
  selected: {capacityBytes?: number; maxObjectBytes?: number} = {}) {
  const directory = await mkdtemp(join(tmpdir(), 'actql-c-private-read-backing-'));
  const store = await openLocalPublicationStore({directory,
    storeAuthorityCid: cid('private read backing authority'), privateEvidenceKey: Buffer.alloc(32, 7),
    capacityBytes: 1048576, maxObjectBytes: 16384, maxObjects: 32,
    maxContractNodes: 4096, maxContractDepth: 64, ...selected}, createPublicationContractControlFixture());
  let passed = false;
  t.after(async () => {
    assert.equal(await store.close(), true);
    if (passed) await rm(directory, {recursive: true, force: true});
    else t.diagnostic(`Preserved original read-backing failure: ${directory}`);
  });
  return {store, pass() { passed = true; }};
}

type Store = Awaited<ReturnType<typeof openLocalPublicationStore>>;
type Sealed = Awaited<ReturnType<ReturnType<Store['createPreparedObjectWriter']>['seal']>>;
type PrivateSealed = Awaited<ReturnType<Store['preparePrivateEvidence']>>;
async function commit(store: Store, object: Sealed | PrivateSealed, semanticCid: string, holdingCid: string) {
  await store.commitPhysicalHolding({version: 'actql-local-physical-holding/0.1',
    namespace: 'publication-private', holding_cid: holdingCid, manifest_cid: semanticCid,
    objects: [{cid: 'physicalCid' in object ? object.physicalCid : object.cid, byte_count: object.bytes}]},
  [object.prepared]);
}

type KeyMaterial = {key: Buffer; nonce: Buffer; tag?: Buffer; ciphertext?: Buffer};
function observeDecipher(t: test.TestContext) {
  const original = crypto.createDecipheriv;
  const inputs: KeyMaterial[] = [];
  const observe = (...args: Parameters<typeof original>) => {
    const [algorithm, key, nonce] = args;
    assert.ok(algorithm === 'aes-256-gcm' && Buffer.isBuffer(key) && Buffer.isBuffer(nonce));
    const entry: KeyMaterial = {key, nonce};
    inputs.push(entry);
    // The algorithm was checked above. Reflect.apply keeps the binary native
    // overload's exact arguments, including whether options were supplied.
    const decipher = Reflect.apply(original, crypto, args) as DecipherGCM;
    const update = decipher.update, setTag = decipher.setAuthTag;
    decipher.setAuthTag = function(this: DecipherGCM, ...tag: Parameters<typeof setTag>) {
      assert.ok(Buffer.isBuffer(tag[0]));
      entry.tag = tag[0];
      return Reflect.apply(setTag, this, tag);
    };
    function observeUpdate(this: DecipherGCM, ...parameters: unknown[]) {
      assert.ok(Buffer.isBuffer(parameters[0]));
      entry.ciphertext = parameters[0];
      return Reflect.apply(update, this, parameters);
    }
    // This test observes the existing AES-GCM binary overload only.
    decipher.update = observeUpdate as typeof update;
    return decipher;
  };
  crypto.createDecipheriv = observe as typeof original;
  syncBuiltinESMExports();
  const restore = () => { crypto.createDecipheriv = original; syncBuiltinESMExports(); };
  t.after(restore);
  return {inputs, restore};
}

test('private read key and Base64 fields have exact dedicated backings and original key retirement', async t => {
  const f = await fixture(t);
  const probe = observeDecipher(t);
  try {
    for (const [index, wire] of ['', 'a', '{"p":null,"text":"e\u0301"}\r\n'].entries()) {
      const semantic = cid(`private read semantic ${index}`);
      const holding = cid(`private read original holding ${index}`);
      const object = await f.store.preparePrivateEvidence(name, wire, semantic);
      await commit(f.store, object, semantic, holding);
      const restored = await f.store.readPrivateEvidence(name, semantic, holding);
      assert.deepEqual(restored, Buffer.from(wire, 'utf8'));
      const original = probe.inputs.at(-1);
      assert.ok(original && original.tag && original.ciphertext);
      for (const [field, length] of [['key', 32], ['nonce', 12], ['tag', 16],
        ['ciphertext', Buffer.byteLength(wire, 'utf8')]] as const) {
        const value: Buffer | undefined = original[field];
        assert.ok(value);
        assert.equal(value.byteLength, length);
        assert.equal(value.byteOffset, 0, `${field} must not borrow a pool slice`);
        assert.equal(value.buffer.byteLength, length,
          `${field} backing must match the independent extent`);
      }
      assert.deepEqual(original.key, Buffer.alloc(32), 'same temporary key is zeroed after read');
      assert.notEqual(original.key.buffer, original.nonce.buffer);
      assert.notEqual(original.nonce.buffer, original.tag.buffer);
    }
  } finally { probe.restore(); }
  f.pass();
  // Instrumentation extends these buffer references through test completion.
  // It does not prove production GC, a Store ACK or a whole-phase upper bound.
});

test('large authenticated private evidence round-trips without a Base64 validator stack limit', async t => {
  const f = await fixture(t, {capacityBytes: 32 * 1024 * 1024, maxObjectBytes: 8 * 1024 * 1024});
  const wire = 'original private evidence\n'.repeat(180000);
  assert(Buffer.byteLength(wire, 'utf8') > 4 * 1024 * 1024);
  const semantic = cid('large private evidence semantic');
  const holding = cid('large private evidence holding');
  const object = await f.store.preparePrivateEvidence(name, wire, semantic);
  await commit(f.store, object, semantic, holding);
  const restored = await f.store.readPrivateEvidence(name, semantic, holding);
  assert.deepEqual(restored, Buffer.from(wire, 'utf8'));
  f.pass();
});

test('private read still rejects malformed and noncanonical Base64 before crypto', async t => {
  const f = await fixture(t);
  const probe = observeDecipher(t);
  try {
    // Independently authored closed shape. Physical bytes/CID/holding are
    // genuine; invalid encrypted fields must fail before the crypto decoder.
    const original = {version: 'actql-private-publication-evidence/0.1',
      nonce: 'AAAAAAAAAAAAAAAA', tag: 'AAAAAAAAAAAAAAAAAAAAAA==', ciphertext: ''};
    for (const [index, [field, value]] of [
      ['nonce', 'AAA='], ['tag', 'AAAA'], ['ciphertext', 'AAA'],
      ['ciphertext', 'AB=='], ['ciphertext', 'AA A='],
      ['ciphertext', 'AA=A'], ['ciphertext', '===='],
      ['ciphertext', 'AAA\n'], ['ciphertext', 'AAA😀AAA'],
    ].entries()) {
      const bytes = Buffer.from(JSON.stringify({...original, [field]: value}));
      const writer = f.store.createPreparedObjectWriter(bytes.length);
      await writer.append(bytes);
      const object = await writer.seal();
      const semantic = cid(`invalid Base64 semantic ${index}`);
      const holding = cid(`invalid Base64 original holding ${index}`);
      await commit(f.store, object, semantic, holding);
      await assert.rejects(f.store.readPrivateEvidence(name, semantic, holding),
        {code: 'PublicationPrivateEvidenceCorrupt'});
      assert.equal(probe.inputs.length, 0);
    }
  } finally { probe.restore(); }
  f.pass();
});
