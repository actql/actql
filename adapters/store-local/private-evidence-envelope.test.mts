// Encoding witnesses, not Core admission or a whole-phase capacity profile.
import test from 'node:test';
import type {TestContext} from 'node:test';
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import type {BinaryLike, CipherGCM} from 'node:crypto';
import {readFileSync} from 'node:fs';
import fs, {mkdtemp, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join, sep} from 'node:path';
import {runInNewContext} from 'node:vm';
import {syncBuiltinESMExports} from 'node:module';
import {openCombinedWorkspaceContent} from '../host-node/fixtures/workspace-combined-content-store.fixture.mjs';
import {encodePrivateEvidenceEnvelope} from './publication-store-private-evidence.mjs';

const hash = (bytes: BinaryLike) => crypto.createHash('sha256').update(bytes).digest('hex');
const cid = (bytes: BinaryLike) => `sha256:${hash(bytes)}`;
const name = 'model_invocation_evidence';
const semanticCid = cid('independent envelope input');
const aad = (name: string, semanticCid: string) => Buffer.from(
  `actql-private-publication-evidence/0.1\0${name}\0${semanticCid}`, 'utf8');
// Verbatim accepted main dc5fac54ad4ffa6ed5710117a29a8f89cb987817 function.
// This original remains fixed when the production encoder changes.
const originalSource = readFileSync(new URL(
  './private-evidence-envelope-original.fixture.txt', import.meta.url), 'utf8');
assert.equal(hash(originalSource),
  '29b84639d41ef2a68e673c3995cca107b9aa687c5dd46b2a7fafe4963536d879');
function cipherWithOptionalFinal(createCipheriv: () => CipherGCM, splitFinal: boolean) {
  const cipher = createCipheriv();
  if (!splitFinal) return cipher;
  // Return part of the real authenticated ciphertext through final().
  let tail: Buffer | undefined;
  const update = cipher.update.bind(cipher), final = cipher.final.bind(cipher);
  // Both selected encoders use the byte-buffer overload.
  cipher.update = ((bytes: Uint8Array) => {
    const result = (update as (bytes: Uint8Array) => Buffer<ArrayBuffer>)(bytes);
    tail = result.subarray(-1);
    return result.subarray(0, -1);
  }) as CipherGCM['update'];
  cipher.final = (() => {
    assert.equal(final().length, 0);
    return tail!;
  }) as CipherGCM['final'];
  return cipher;
}

type Input = string | Uint8Array;
type CipherArguments = [
  algorithm: 'aes-256-gcm', key: crypto.CipherKey, iv: BinaryLike, options?: crypto.CipherGCMOptions,
];
async function oldEnvelope(input: Input, {splitFinal = false} = {}) {
  let envelope: Buffer | undefined;
  // Evaluate only the frozen historical input. The current encoder and Store
  // run through their real imports below.
  const prepare: (evidenceName: string, input: Input, cid: string, wire: boolean) =>
    Promise<{physicalCid: string}> = runInNewContext(originalSource + '\npreparePrivateEvidenceInput;', {
    Buffer, Uint8Array, JSON,
    active() {}, configuration: {maxObjectBytes: 16384},
    cidHex(value: unknown) { assert.equal(value, semanticCid); },
    fail(code: string) { throw Object.assign(new Error(code), {code}); },
    privateEvidenceKey: () => Buffer.alloc(32, 7), privateEvidenceAad: aad,
    randomBytes: (size: number) => { assert.equal(size, 12); return Buffer.alloc(12, 9); },
    createCipheriv: (...args: CipherArguments) => cipherWithOptionalFinal(
      () => crypto.createCipheriv(...args), splitFinal),
    createPreparedObjectWriter(expected: number) {
      return {
        async append(bytes: Uint8Array) {
          assert.equal(bytes.length, expected);
          envelope = Buffer.from(bytes);
        },
        async seal() { return {cid: cid(envelope!), bytes: expected, prepared: {}}; },
      };
    },
  });
  const prepared = await prepare(name, input, semanticCid, typeof input === 'string');
  assert.equal(prepared.physicalCid, cid(envelope!));
  return envelope!;
}

function expectedEnvelope(input: Input, key: Uint8Array, role = name) {
  const nonce = Buffer.alloc(12, 9);
  const cipher = crypto.createCipheriv('aes-256-gcm', key, nonce);
  cipher.setAAD(aad(role, semanticCid));
  const ciphertext = Buffer.concat([
    typeof input === 'string' ? cipher.update(input, 'utf8') : cipher.update(input),
    cipher.final(),
  ]);
  return Buffer.from(JSON.stringify({version: 'actql-private-publication-evidence/0.1',
    nonce: nonce.toString('base64'), tag: cipher.getAuthTag().toString('base64'),
    ciphertext: ciphertext.toString('base64')}));
}

type Counts = {jsonEnvelope: number; stringEnvelopeCopy: number; crypto: number};

async function observeEncoding<T>(operation: (counts: Counts) => T | Promise<T>, {splitFinal = false} = {}) {
  const {randomBytes, createCipheriv} = crypto;
  const stringify = JSON.stringify, from = Buffer.from;
  const counts = {jsonEnvelope: 0, stringEnvelopeCopy: 0, crypto: 0};
  // The observed encoder uses the synchronous randomBytes overload.
  crypto.randomBytes = ((size: number) =>
    size === 12 ? Buffer.alloc(12, 9) : randomBytes(size)) as typeof randomBytes;
  crypto.createCipheriv = ((...args: CipherArguments) => {
    counts.crypto++;
    return cipherWithOptionalFinal(() => createCipheriv(...args), splitFinal);
  }) as typeof createCipheriv;
  JSON.stringify = function(value: unknown, ...args: unknown[]) {
    if ((value as {version?: string} | undefined)?.version === 'actql-private-publication-evidence/0.1') counts.jsonEnvelope++;
    return Reflect.apply(stringify, JSON, [value, ...args]);
  };
  Buffer.from = function(...args: unknown[]) {
    if (typeof args[0] === 'string' && args[0].startsWith(
      '{"version":"actql-private-publication-evidence/0.1"')) counts.stringEnvelopeCopy++;
    return Reflect.apply(from, Buffer, args);
  };
  syncBuiltinESMExports();
  try { return {value: await operation(counts), counts}; }
  finally {
    crypto.randomBytes = randomBytes; crypto.createCipheriv = createCipheriv;
    JSON.stringify = stringify; Buffer.from = from;
    syncBuiltinESMExports();
  }
}

async function combinedFixture(t: TestContext) {
  const directory = await mkdtemp(join(tmpdir(), 'actql-combined-envelope-'));
  const configuration = {directory, capacityBytes: 1024 * 1024,
    maxObjectBytes: 16384, maxObjects: 32, maxContractNodes: 4096, maxContractDepth: 64};
  const stores: Awaited<ReturnType<typeof openCombinedWorkspaceContent>>[] = [];
  t.after(async () => {
    for (const store of stores) assert.equal(await store.close(), true);
    await rm(directory, {recursive: true, force: true});
  });
  async function openStore() {
    const store = await openCombinedWorkspaceContent(configuration, {privateEvidence: true});
    stores.push(store);
    return store;
  }
  return {store: await openStore(), openStore, directory};
}

test('located Effect capture checks the original holding before one ciphertext read', async t => {
  const {store, directory} = await combinedFixture(t);
  const capture = await store.openEffectCapture();
  const holdingCid = cid('located Effect capture');
  const wire = '{"capture":"original"}';
  const object = await capture.preparePrivateEvidence('effect_capture', wire, semanticCid);
  const original = {
    version: 'actql-local-physical-holding/0.1', namespace: 'publication-private',
    holding_cid: holdingCid, manifest_cid: semanticCid,
    objects: [{cid: object.physicalCid, byte_count: object.bytes}],
  };
  await capture.commitPhysicalHolding(original, [object.prepared]);
  const root = join(directory, 'publication');
  const entry = join(root, 'physical-holdings', holdingCid.slice(7) + '.json');
  const ciphertext = join(root, 'objects', object.physicalCid.slice(7));
  let holdingReads = 0, objectReads = 0;
  const open = fs.open;
  const observed = t.mock.method(fs, 'open', async (...args: Parameters<typeof open>) => {
    if (args[0] === entry) holdingReads++;
    if (args[0] === ciphertext) objectReads++;
    return open(...args);
  });
  syncBuiltinESMExports();
  try {
    const refused = new Error('changed capture locator');
    await assert.rejects(capture.readLocatedEffectCapture(holdingCid, record => {
      assert.deepEqual(record, original);
      throw refused;
    }, () => assert.fail('no unauthenticated bytes escape'), () => assert.fail('no ciphertext is reserved')),
    error => error === refused);
    assert.equal(holdingReads, 1);
    assert.equal(objectReads, 0);

    assert.equal(await capture.readLocatedEffectCapture(holdingCid, record => {
      assert.deepEqual(record, original);
      assert.equal(holdingReads, 2);
      assert.equal(objectReads, 0);
    }, (_bytes, read) => {
      assert.deepEqual(read.observedHolding(), original);
      assert.equal(objectReads, 1);
      return read.releaseBytes();
    }, bytes => {
      assert.equal(bytes, object.bytes);
      assert.equal(objectReads, 0);
      return undefined;
    }), wire);
    assert.equal(holdingReads, 2);
    assert.equal(objectReads, 1);
  } finally {
    observed.mock.restore();
    syncBuiltinESMExports();
  }
});

test('private envelope: exact original bytes are encrypted before the physical writer waits', async t => {
  const {store, directory} = await combinedFixture(t);
  const evidence = Uint8Array.from([0, 255, 13]);
  const binding = {semanticCid, holdingCid: cid('raw holding'),
    contentCid: cid(evidence), byteCount: evidence.byteLength, wire: ''};
  const original = await store.withEvidenceKey(({key}) => expectedEnvelope(evidence, key, 'model_raw_content'));
  const staging = join(directory, 'publication', 'staging') + sep;
  const open = fs.open;
  const input = Uint8Array.from(evidence);
  await observeEncoding(async counts => {
    let writerOpened = false;
    const mock = t.mock.method(fs, 'open', async (...args: Parameters<typeof open>) => {
      if (!writerOpened && typeof args[0] === 'string' && args[0].startsWith(staging)) {
        writerOpened = true;
        assert.equal(counts.crypto, 1, 'hash and encryption finish before the first physical writer open');
        input.fill(88);
      }
      return open(...args);
    });
    syncBuiltinESMExports();
    try {
      const changed = Uint8Array.from(evidence);
      const refused = store.prepareModelRawEvidence(binding, changed);
      changed.fill(88);
      await assert.rejects(refused, {code: 'PublicationModelRawContentMismatch'});
      assert.equal(counts.crypto, 0);
      assert.equal(writerOpened, false);
      assert.equal(store.status().objectCount, 0);
      const objects = await store.prepareModelRawEvidence(binding, input);
      try {
        assert.equal(writerOpened, true);
        assert.equal(counts.crypto, 2, 'one encryption each for the raw response and its descriptor');
        assert.equal(objects[1].physicalCid, cid(original));
        assert.equal(objects[1].bytes, original.byteLength);
      } finally {
        for (const object of objects) assert.equal(await object.prepared.release(), true);
      }
    } finally {
      mock.mock.restore();
      syncBuiltinESMExports();
    }
  });
});

test('private envelope: fixed old bytes and CID without full JSON String backing', async t => {
  const {store} = await combinedFixture(t);
  const rawBacking = Buffer.alloc(64, 88);
  rawBacking.set([0, 255, 13], 20);
  const inputs = ['', 'a', 'ab', 'abc', '{"p":null,"text":"é/e\u0301"}\r\n',
    rawBacking.subarray(20, 23), 'x'.repeat(12192)];
  for (const input of inputs) {
    const original = await oldEnvelope(input);
    const isWire = typeof input === 'string';
    const {value: current, counts} = await observeEncoding(() =>
      (encodePrivateEvidenceEnvelope as (input: Input, wire: boolean, key: Buffer, context: Buffer, bytes: number) => Buffer)(
        input, isWire, Buffer.alloc(32, 7), aad(name, semanticCid), 16384));
    assert.deepEqual(current, original);
    assert.equal(cid(current), cid(original));
    const n = isWire ? Buffer.byteLength(input) : input.byteLength;
    assert.equal(current.byteLength, 128 + 4 * Math.ceil(n / 3));
    assert.deepEqual(counts, {jsonEnvelope: 0, stringEnvelopeCopy: 0, crypto: 1});
  }
  const {counts} = await observeEncoding(() =>
    assert.rejects(store.preparePrivateEvidence(name, 'x'.repeat(12193), semanticCid),
      {code: 'PublicationObjectLimit'}));
  assert.equal(counts.crypto, 0);
});

test('private envelope: nonempty crypto final preserves exact original serialization', async () => {
  const original = await oldEnvelope('abc', {splitFinal: true});
  const {value: current} = await observeEncoding(() =>
    encodePrivateEvidenceEnvelope('abc', true, Buffer.alloc(32, 7), aad(name, semanticCid), 16384),
  {splitFinal: true});
  assert.deepEqual(current, original);
  assert.equal(cid(current), cid(original));
  assert.equal(current.byteLength, 132);
});

test('private envelope: actual encrypted Store restart keeps old bytes/CID and no envelope copy', async t => {
  const {store, openStore} = await combinedFixture(t);
  const wire = '{"p":null,"text":"é/e\u0301"}\r\n';
  const original = await store.withEvidenceKey(({key}) => expectedEnvelope(wire, key));
  const {value: prepared, counts} = await observeEncoding(() =>
    store.preparePrivateEvidence(name, wire, semanticCid));
  const holdingCid = cid('envelope original holding');
  await store.commitPhysicalHolding({version: 'actql-local-physical-holding/0.1',
    namespace: 'publication-private', holding_cid: holdingCid, manifest_cid: semanticCid,
    objects: [{cid: prepared.physicalCid, byte_count: prepared.bytes}]}, [prepared.prepared]);
  assert.equal(await store.close(), true);
  const reopened = await openStore();
  assert.deepEqual(await reopened.readPrivateEvidence(name, semanticCid, holdingCid),
    Buffer.from(wire, 'utf8'));
  assert.equal(prepared.physicalCid, cid(original));
  assert.equal(prepared.bytes, original.byteLength);
  assert.equal(counts.jsonEnvelope, 0);
  assert.equal(counts.stringEnvelopeCopy, 0);
});
