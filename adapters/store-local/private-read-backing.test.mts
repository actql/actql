// Exact backing extent through the combined encrypted Store and Node crypto.
import assert from 'node:assert/strict';
import test from 'node:test';
import crypto from 'node:crypto';
import type {DecipherGCM} from 'node:crypto';
import {mkdtemp, rm} from 'node:fs/promises';
import {syncBuiltinESMExports} from 'node:module';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {openCombinedWorkspaceContent} from '../host-node/fixtures/workspace-combined-content-store.fixture.mjs';

const cid = (value: string | Uint8Array) => `sha256:${crypto.createHash('sha256').update(value).digest('hex')}`;
const name = 'model_invocation_evidence';

async function fixture(t: test.TestContext,
  selected: {capacityBytes?: number; maxObjectBytes?: number} = {}) {
  const directory = await mkdtemp(join(tmpdir(), 'actql-c-private-read-backing-'));
  const store = await openCombinedWorkspaceContent({directory,
    capacityBytes: 1048576, maxObjectBytes: 16384, maxObjects: 32,
    maxContractNodes: 4096, maxContractDepth: 64, ...selected}, {privateEvidence: true});
  let passed = false;
  t.after(async () => {
    assert.equal(await store.close(), true);
    if (passed) await rm(directory, {recursive: true, force: true});
    else t.diagnostic(`Preserved original read-backing failure: ${directory}`);
  });
  return {store, pass() { passed = true; }};
}

type Store = Awaited<ReturnType<typeof openCombinedWorkspaceContent>>;
type Sealed = Awaited<ReturnType<ReturnType<Store['createPreparedObjectWriter']>['seal']>>;
type PrivateSealed = Awaited<ReturnType<Store['preparePrivateEvidence']>>;
async function commit(store: Store, object: Sealed | PrivateSealed, semanticCid: string, holdingCid: string) {
  await store.commitPhysicalHolding({version: 'actql-local-physical-holding/0.1',
    namespace: 'publication-private', holding_cid: holdingCid, manifest_cid: semanticCid,
    objects: [{cid: (object as Sealed & PrivateSealed).physicalCid ?? (object as Sealed & PrivateSealed).cid, byte_count: object.bytes}]},
  [object.prepared]);
}

type KeyMaterial = {key: Buffer; nonce: Buffer; tag?: Buffer; ciphertext?: Buffer};
function observeDecipher(t: test.TestContext) {
  const original = crypto.createDecipheriv;
  const inputs: KeyMaterial[] = [];
  crypto.createDecipheriv = ((...args: Parameters<typeof original>) => {
    const entry = {key: args[1], nonce: args[2]} as KeyMaterial;
    inputs.push(entry);
    const decipher = Reflect.apply(original, crypto, args) as DecipherGCM;
    const update = decipher.update, setTag = decipher.setAuthTag;
    decipher.setAuthTag = function(tag, ...rest: unknown[]) {
      entry.tag = tag as Buffer;
      return Reflect.apply(setTag, this, [tag, ...rest]);
    };
    decipher.update = (function(this: DecipherGCM, bytes: Buffer, ...rest: unknown[]) {
      entry.ciphertext = bytes;
      return Reflect.apply(update, this, [bytes, ...rest]);
    }) as typeof update;
    return decipher;
  }) as typeof original;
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
      const original = probe.inputs.at(-1)!;
      for (const [field, length] of [['key', 32], ['nonce', 12], ['tag', 16],
        ['ciphertext', Buffer.byteLength(wire, 'utf8')]] as const) {
        assert.equal(original[field]!.byteLength, length);
        assert.equal(original[field]!.byteOffset, 0, `${field} must not borrow a pool slice`);
        assert.equal(original[field]!.buffer.byteLength, length,
          `${field} backing must match the independent extent`);
      }
      assert.deepEqual(original.key, Buffer.alloc(32), 'same temporary key is zeroed after read');
      assert.notEqual(original.key.buffer, original.nonce.buffer);
      assert.notEqual(original.nonce.buffer, original.tag!.buffer);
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

type ReadLease = Parameters<Parameters<Store['readPrivateEvidence']>[3]>[1];
type PrivateReadFailure = Error & Readonly<{code?: string; cause?: unknown}>;

async function consumerFixture(t: test.TestContext) {
  const f = await fixture(t);
  const name = 'effect_capture';
  const semantic = cid('original capture'), holding = cid('original holding');
  const wire = JSON.stringify({value: 'e\u0301\r\n', items: [1, null]});
  const object = await f.store.preparePrivateEvidence(name, wire, semantic);
  await commit(f.store, object, semantic, holding);
  return {...f, name, semantic, holding, wire};
}

test('same private holding stays retained through the actual asynchronous decode consumer', async t => {
  const f = await consumerFixture(t);
  let enter!: () => void, resume!: () => void, plaintext!: Buffer;
  const entered = new Promise<void>(resolve => {enter = resolve;});
  const gate = new Promise<void>(resolve => {resume = resolve;});
  const operation = f.store.readPrivateEvidence(f.name, f.semantic, f.holding, async bytes => {
    plaintext = bytes;
    assert.equal(bytes.toString('utf8'), f.wire);
    enter();
    await gate;
    return JSON.parse(bytes.toString('utf8'));
  });
  // Old read returns bytes and never invokes the actual consumer.
  const observed = await Promise.race([entered.then(() => 'entered'), operation.then(() => 'returned')]);
  assert.equal(observed, 'entered');
  try {
    const retiring = await f.store.retirePhysicalHolding(f.holding);
    assert.equal(retiring.cleanup.status().pending, true);
    assert.equal(plaintext.toString('utf8'), f.wire);
    resume();
    assert.deepEqual(await operation, {value: 'e\u0301\r\n', items: [1, null]});
    assert.deepEqual(plaintext, Buffer.alloc(plaintext.length));
    assert.equal((await retiring.cleanup.retry()).pending, false);
  } finally {resume(); await operation.catch(() => {});}
  f.pass();
});

test('failed private decode preserves the original cause and retires only its temporary plaintext', async t => {
  const f = await consumerFixture(t), cause = new Error('original typed admission');
  let plaintext!: Buffer, calls = 0;
  await assert.rejects(f.store.readPrivateEvidence(f.name, f.semantic, f.holding, async bytes => {
    calls++; plaintext = bytes;
    await Promise.resolve();
    throw cause;
  }), error => error === cause);
  assert.equal(calls, 1);
  assert.deepEqual(plaintext, Buffer.alloc(plaintext.length));
  assert.notEqual(await f.store.inspectPhysicalHolding(f.holding), undefined);
  assert.equal((await f.store.retirePhysicalHolding(f.holding)).cleanup.status().pending, false);
  f.pass();
});

test('later same private confirmation retires its original temporary plaintext after directory ACK', async t => {
  const f = await consumerFixture(t); let plaintext!: Buffer;
  const createDecipheriv = crypto.createDecipheriv;
  crypto.createDecipheriv = ((...args: Parameters<typeof crypto.createDecipheriv>) => {
    const decipher = Reflect.apply(createDecipheriv, crypto, args), update = decipher.update;
    decipher.update = (function(this: typeof decipher, ...input: unknown[]) {
      plaintext = Reflect.apply(update as (...input: unknown[]) => Buffer, this, input); return plaintext;
    }) as typeof decipher.update;
    return decipher;
  }) as typeof crypto.createDecipheriv;
  syncBuiltinESMExports();
  try {
    const record = await f.store.confirmPrivateEvidence({name:f.name,
      semanticCid:f.semantic, holdingCid:f.holding, wire:f.wire});
    assert.equal(record!.holding_cid, f.holding); assert.ok(plaintext.length > 0);
    assert.deepEqual(plaintext, Buffer.alloc(plaintext.length));
  } finally {
    crypto.createDecipheriv = createDecipheriv; syncBuiltinESMExports();
  }
  f.pass();
});

test('authentication failure clears the same unauthenticated plaintext before rejection', async t => {
  const f = await consumerFixture(t), original = crypto.createDecipheriv;
  let plaintext!: Buffer;
  const cause = new Error('original authentication failure');
  crypto.createDecipheriv = ((...args: Parameters<typeof crypto.createDecipheriv>) => {
    const decipher = Reflect.apply(original, crypto, args), update = decipher.update;
    decipher.update = (function(this: typeof decipher, ...input: unknown[]) {
      plaintext = Reflect.apply(update as (...input: unknown[]) => Buffer, this, input);
      return plaintext;
    }) as typeof decipher.update;
    decipher.final = () => {throw cause;};
    return decipher;
  }) as typeof crypto.createDecipheriv;
  syncBuiltinESMExports();
  try {
    let consumed = false;
    await assert.rejects(f.store.readPrivateEvidence(f.name, f.semantic, f.holding, () => {
      consumed = true;
    }), error => (error as PrivateReadFailure).code === 'PublicationPrivateEvidenceCorrupt' && (error as PrivateReadFailure).cause === cause);
    assert.equal(consumed, false);
    assert.notEqual(plaintext, undefined);
    assert.deepEqual(plaintext, Buffer.alloc(plaintext.length));
    assert.notEqual(await f.store.inspectPhysicalHolding(f.holding), undefined);
  } finally {crypto.createDecipheriv = original; syncBuiltinESMExports();}
  f.pass();
});

test('same authenticated private read confirms without a second decrypt or wire construction', async t => {
  const f = await consumerFixture(t), original = crypto.createDecipheriv;
  let decrypts = 0, escaped!: ReadLease, plaintext!: Buffer;
  crypto.createDecipheriv = ((...args: Parameters<typeof crypto.createDecipheriv>) => {decrypts++; return Reflect.apply(original, crypto, args);}) as typeof crypto.createDecipheriv;
  syncBuiltinESMExports();
  try {
    const result = await f.store.readPrivateEvidence(f.name, f.semantic, f.holding, async (bytes, read) => {
      plaintext = bytes; escaped = read;
      const wire = read.releaseBytes();
      assert.equal(wire, f.wire);
      assert.equal(read.releaseBytes(), wire, 'the same String is reused');
      assert.deepEqual(plaintext, Buffer.alloc(plaintext.length));
      const binding = {name: f.name, semanticCid: f.semantic, holdingCid: f.holding, wire};
      assert.equal((await read.confirm(binding)).holding_cid, f.holding);
      await assert.rejects(async () => read.confirm({...binding, wire: wire + ' '}),
        {code: 'PublicationPrivateEvidenceConflict'});
      return JSON.parse(wire);
    });
    assert.deepEqual(result, {value: 'e\u0301\r\n', items: [1, null]});
    assert.equal(decrypts, 1);
    assert.throws(() => escaped.releaseBytes(), {code: 'PublicationPrivateEvidenceUnavailable'});
    assert.throws(() => escaped.confirm({}), {code: 'PublicationPrivateEvidenceUnavailable'});
  } finally {crypto.createDecipheriv = original; syncBuiltinESMExports();}
  f.pass();
});

test('original private-read admission refuses before ciphertext allocation and decrypt', async t => {
  const f = await consumerFixture(t), original = crypto.createDecipheriv;
  let decrypts = 0, consumers = 0, admissions = 0;
  const cause = new Error('same original reservation refusal');
  crypto.createDecipheriv = ((...args: Parameters<typeof crypto.createDecipheriv>) => {decrypts++; return Reflect.apply(original, crypto, args);}) as typeof crypto.createDecipheriv;
  syncBuiltinESMExports();
  try {
    await assert.rejects(f.store.readPrivateEvidence(f.name, f.semantic, f.holding,
      () => {consumers++;}, bytes => {
        admissions++;
        assert(Number.isSafeInteger(bytes) && bytes > 0);
        throw cause;
      }), error => error === cause);
    assert.equal(admissions, 1);
    assert.equal(decrypts, 0);
    assert.equal(consumers, 0);
    assert.notEqual(await f.store.inspectPhysicalHolding(f.holding), undefined);
  } finally {crypto.createDecipheriv = original; syncBuiltinESMExports();}
  f.pass();
});

test('same private Read funds encrypted envelope before generic JSON parse or AEAD and preserves refusal', async t => {
  const f=await consumerFixture(t), originalParse=JSON.parse, originalDecrypt=crypto.createDecipheriv;
  const primary=new Error('same envelope Resource refused');
  let envelopeParses=0,decrypts=0,consumers=0,selected!: number;
  JSON.parse=function(wire,...args){
    if(typeof wire==='string'&&wire.includes('actql-private-publication-evidence/0.1'))envelopeParses++;
    return Reflect.apply(originalParse,JSON,[wire,...args]);
  };
  crypto.createDecipheriv = ((...args: Parameters<typeof crypto.createDecipheriv>) => {decrypts++;return Reflect.apply(originalDecrypt,crypto,args);}) as typeof crypto.createDecipheriv;
  syncBuiltinESMExports();
  const beforeRead=(bytes: number): undefined=>{selected=bytes;};
  Object.defineProperty(beforeRead,'reserveEnvelope',{value:(wire: string)=>{
    assert.equal(typeof wire,'string');assert.ok(Buffer.byteLength(wire)<=selected);
    assert.equal(envelopeParses,0);assert.equal(decrypts,0);throw primary;
  }});
  try{
    await assert.rejects(f.store.readPrivateEvidence(f.name,f.semantic,f.holding,()=>{consumers++;},beforeRead),e=>e===primary);
    assert.equal(envelopeParses,0);assert.equal(decrypts,0);assert.equal(consumers,0);
    assert.notEqual(await f.store.inspectPhysicalHolding(f.holding),undefined);
  }finally{JSON.parse=originalParse;crypto.createDecipheriv=originalDecrypt;syncBuiltinESMExports();}
  f.pass();
});

test('same envelope census precedes decryption and plaintext consumer on successful original Read', async t=>{
  const f=await consumerFixture(t),events: string[]=[];
  const beforeRead=(bytes: number): undefined=>{assert.ok(bytes>0);events.push('extent');};
  Object.defineProperty(beforeRead,'reserveEnvelope',{value:(wire: string)=>{assert.equal(typeof wire,'string');events.push('envelope');}});
  const value=await f.store.readPrivateEvidence(f.name,f.semantic,f.holding,(_bytes,read)=>{
    events.push('plaintext');return JSON.parse(read.releaseBytes()) as {items: unknown[]};
  },beforeRead);
  assert.deepEqual(events,['extent','envelope','plaintext']);assert.equal(value.items.length,2);
  f.pass();
});
