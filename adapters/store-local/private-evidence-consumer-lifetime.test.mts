// Actual Store/crypto/holding retirement. The existing portable contract
// control is explicit; this does not qualify Request resource admission.
import assert from 'node:assert/strict';
import test, {type TestContext} from 'node:test';
import crypto, {createHash} from 'node:crypto';
import {syncBuiltinESMExports} from 'node:module';
import {mkdtemp} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {openLocalPublicationStore} from './publication-store.mjs';
import {createPublicationContractControlFixture} from
  '../host-common/publication-contract-control.fixture.mjs';
import {recoverCompletedEffectfulComputation} from
  '../host-common/completed-run-publication.mjs';
import {prepareEffectCaptureResources} from '../host-node/effect-capture-resources.mjs';

type Options = Parameters<typeof recoverCompletedEffectfulComputation>[0];
type ResourceOptions = Parameters<typeof prepareEffectCaptureResources>[0];
type RecoveryResources = NonNullable<Parameters<typeof recoverCompletedEffectfulComputation>[1]>;
type BeforeConstructResources = Omit<RecoveryResources, 'constructCaptured'>;
type Fixture = Awaited<ReturnType<typeof fixture>>;
type Reader = Fixture['store']['readPrivateEvidence'];
type ReadLease = Parameters<Parameters<Reader>[3]>[1];
type ErrorFacts = Error & {code?: string; cause?: ErrorFacts; cleanupPending?: boolean;
  cleanupHandle: {status(): {pending: boolean}}};
type Mutable<Value> = {-readonly [Key in keyof Value]: Value[Key]};
type MutableRecoveryOptions = {-readonly [Key in keyof Options]: Mutable<Options[Key]>};

const cid = (text: string) => `sha256:${createHash('sha256').update(text).digest('hex')}`;
async function fixture(t: TestContext, originalWire?: string) {
  const directory = await mkdtemp(join(tmpdir(), 'actql-c-private-consumer-'));
  const store = await openLocalPublicationStore({directory,
    storeAuthorityCid: cid('consumer authority'), privateEvidenceKey: Buffer.alloc(32, 7),
    capacityBytes: 1048576, maxObjectBytes: 16384, maxObjects: 32,
    maxContractNodes: 4096, maxContractDepth: 64}, createPublicationContractControlFixture());
  t.after(async () => {
    assert.equal(await store.close(), true);
    t.diagnostic(`Original fixture retained: ${directory}`);
  });
  const name = 'effect_capture', semantic = cid('original capture'), holding = cid('original holding');
  const wire = originalWire ?? '{"value":"e\u0301\\r\\n","items":[1,null]}';
  const object = await store.preparePrivateEvidence(name, wire, semantic);
  await store.commitPhysicalHolding({version: 'actql-local-physical-holding/0.1',
    namespace: 'publication-private', holding_cid: holding, manifest_cid: semantic,
    objects: [{cid: object.physicalCid, byte_count: object.bytes}]}, [object.prepared]);
  return {store, name, semantic, holding, wire};
}

test('same private holding stays retained through the actual asynchronous decode consumer', async t => {
  const f = await fixture(t);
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
});

test('failed private decode preserves the original cause and retires only its temporary plaintext', async t => {
  const f = await fixture(t), cause = new Error('original typed admission');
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
});

function captureOptions(f: Fixture, cause: Error,
  onNested?: (name: string, wire: string, limits: Options['contractLimits']) => unknown) {
  const run = {name: 'run_definition', wire: 'original run', identity: cid('original run')};
  let plaintext!: Buffer, consumers = 0;
  const store = {...f.store,
    readPrivateEvidence<Value>(name: string, semantic: string, holding: string,
      consume?: (bytes: Buffer, read: ReadLease) => Value, beforeRead?: Parameters<Reader>[4]) {
      if (consume === undefined) return f.store.readPrivateEvidence(name, semantic, holding);
      return f.store.readPrivateEvidence(name, semantic, holding, (bytes, read) => {
        plaintext = bytes; consumers++;
        return consume(bytes, read);
      }, beforeRead);
    }};
  const control: Record<string, unknown> = {
    admit(name: string, wire: string, limits: Options['contractLimits']) {
      if (name === run.name && wire === run.wire) return run;
      onNested?.(name, wire, limits);
      throw cause;
    },
    effectComputationCaptureHoldingCid: () => cid('capture holding'),
    effectComputationRecordHoldingCid: () => f.holding,
  };
  // Explicit original Core ports; the selected failure stops before these
  // semantic issuers. No fake successful chain or Resource grant is supplied.
  for (const name of ['admitRunEvidence', 'admitEffectComputationPreview',
    'admitCapturedEffectSourceFromCapture', 'capturedEffectSourceHoldingCid',
    'capturedEffectSourceArtifactCid', 'effectfulComputationEvidenceChainValid',
    'capturedEffectSourceInventoryFromCaptureValid', 'capturedEffectDependencySchemas']) {
    control[name] = () => {throw new Error(`unexpected ${name}`);};
  }
  return {options: {store, control, runDefinition: run,
    contractLimits: {maxWireBytes: 16384, maxNodes: 4096, maxDepth: 64}} as unknown as MutableRecoveryOptions,
  assertReleased() {
    assert.equal(consumers, 1, 'actual recovery must use the same scoped Store consumer');
    assert.deepEqual(plaintext, Buffer.alloc(plaintext.length));
  }};
}

test('actual recovery reservation refusal precedes ciphertext allocation and preserves original cause', async t => {
  const f = await fixture(t), c = captureOptions(f, new Error('unexpected typed admission'));
  const original = new Error('same Request capacity refusal');
  const events: string[] = []; let decrypts = 0;
  const createDecipheriv = crypto.createDecipheriv;
  crypto.createDecipheriv = ((...args: Parameters<typeof crypto.createDecipheriv>) => {decrypts++; return Reflect.apply(createDecipheriv, crypto, args);}) as typeof crypto.createDecipheriv;
  syncBuiltinESMExports();
  try {
    await assert.rejects(recoverCompletedEffectfulComputation(c.options, {
      begin() {events.push('begin');},
      reserve(bytes) {assert.ok(Number.isSafeInteger(bytes) && bytes > 0); events.push('reserve'); throw original;},
      finish(failed, cause) {
        assert.equal(failed, true); assert.equal((cause as ErrorFacts).cause, original); events.push('finish');
      },
      retainCleanup() {assert.fail('No typed/schema owner before reservation');},
    } satisfies BeforeConstructResources as BeforeConstructResources as RecoveryResources), error => (error as ErrorFacts).code === 'InvalidCompletedEffectfulCaptureRecord' && (error as ErrorFacts).cause === original);
    assert.deepEqual(events, ['begin','reserve','finish']); assert.equal(decrypts, 0);
    assert.notEqual(await f.store.inspectPhysicalHolding(f.holding), undefined);
  } finally {
    crypto.createDecipheriv = createDecipheriv; syncBuiltinESMExports();
  }
});

test('funded private inverse preserves the Store refusal of nonvoid reservation callbacks', async t => {
  const f = await fixture(t), c = captureOptions(f, new Error('unexpected typed admission'), assert.fail);
  for (const result of [1, Promise.resolve()]) {
    let reserves = 0, finished = false, primary: unknown;
    await assert.rejects(recoverCompletedEffectfulComputation(c.options, {
      begin() {},
      reserve(bytes) {
        assert.ok(Number.isSafeInteger(bytes) && bytes > 0);
        reserves++;
        return result as unknown as undefined;
      },
      reserveEnvelope() {assert.fail('No ciphertext read before synchronous reservation acceptance');},
      finish(failed, cause) {assert(failed); finished = true; primary = cause;},
      retainCleanup() {assert.fail('No typed owner before reservation acceptance');},
    } satisfies BeforeConstructResources as BeforeConstructResources as RecoveryResources), error => error === primary && (error as ErrorFacts).code === 'InvalidCompletedEffectfulCaptureRecord' &&
      (error as ErrorFacts).cause?.code === 'InvalidPublicationPrivateEvidence');
    assert.equal(reserves, 1);
    assert(finished);
    assert.notEqual(await f.store.inspectPhysicalHolding(f.holding), undefined);
  }
});

for (const preparedProjection of [false,true]) {
test('actual decoded capture retains SAME schema cleanup and reservation through failed release'+
  (preparedProjection?' using prepared Source projection':''), async t => {
  const capturedCid = cid('original capture'), captureCid = cid('zero payload capture');
  const run = {name:'run_definition', identity:cid('original run'), wire:'original run'};
  const body = {version:'actql-completed-effectful-capture/0.1',
    store_authority_cid:cid('consumer authority'), run_definition:run.wire,
    invocation:'invocation', definitions:[], artifacts:[], derivations:[], orderings:[], retentions:[],
    durable_bindings:[], result_schemas:[], manifest:'manifest', computation_receipt:'receipt',
    captured_run:'captured', preview:'preview', authoring_context:'authoring',
    effect_source_artifacts:preparedProjection?[{member_index:0,artifact:'source artifact'}]:[],
    connector_recovery:[], effect_dependency_payloads:[]};
  const f = await fixture(t, JSON.stringify(body));
  await f.store.commitPhysicalHolding({version:'actql-local-physical-holding/0.1',
    namespace:'effect-capture', holding_cid:captureCid, manifest_cid:capturedCid, objects:[]}, []);
  const sourceCid=cid('original source holding'),sourceArtifactCid=cid('source artifact'),source={};
  if(preparedProjection)await f.store.commitPhysicalHolding({version:'actql-local-physical-holding/0.1',
    namespace:'effect-source',holding_cid:sourceCid,manifest_cid:sourceArtifactCid,objects:[]},[]);
  let pending = true, releases = 0, retries = 0, retired = 0, resource!: ReturnType<typeof prepareEffectCaptureResources>, reserves = 0, completed = 0;
  let begins = 0, admissions = 0, projections=0,chainChecked=false;
  const recoveryEvents: string[] = [];
  const original = new Error('original schema release');
  const schema = {prepared:{status:() => ({pending}),
    async release() {releases++; throw original;},
    async retry() {retries++; pending = false; return {pending};}}};
  const store = {...f.store,
    async putPreparedResultSchema(wire: string, identity: string, definition: string) {
      assert.equal(wire, 'original schema'); assert.equal(identity, cid('schema'));
      assert.equal(definition, run.identity); return schema;
    }};
  const control = {
    admit(name: string, wire: string) {
      assert.equal(begins, 1, 'same original begin must precede every admission');
      admissions++; recoveryEvents.push('admit:' + name);
      return name === 'run_definition' ? run
        : {name, wire, identity:name === 'captured_run' ? capturedCid : name==='effect_source_artifact'?sourceArtifactCid:cid(name)};
    },
    admitRunEvidence:() => ({}), admitEffectComputationPreview:() => ({}),
    effectComputationCaptureHoldingCid:() => captureCid,
    effectComputationRecordHoldingCid:() => f.holding,
    effectfulComputationEvidenceChainValid:() => {assert.equal(preparedProjection,false);chainChecked=true;return true;},
    ...(preparedProjection?{hasPreparedCapturedEffectRun:()=>true,
    prepareCapturedEffectSourceInventory(chain: {capturedRun: {identity: string}; invocation: {wire: string};
      runDefinition: {identity: string}},_preview: unknown,sources: readonly {memberIndex: number}[],authority: string){
      assert.equal(begins,1);assert.equal(reserves,1);assert.equal(completed,0);
      assert.equal(chain.capturedRun.identity,capturedCid);assert.equal(chain.invocation.wire,'invocation');
      assert.equal(chain.runDefinition.identity,run.identity);chainChecked=true;
      assert.equal(authority,store.storeAuthorityCid);assert.deepEqual(sources.map(value=>value.memberIndex),[0]);
      projections++;return [source];
    }}:{}),
    capturedEffectSourceInventoryFromCaptureValid:() => {assert.equal(preparedProjection,false);return true;},
    admitCapturedEffectSourceFromCapture:assert.fail,
    capturedEffectSourceHoldingCid:(actual: unknown)=>{assert.strictEqual(actual,source);return sourceCid;},
    capturedEffectSourceArtifactCid:(actual: unknown)=>{assert.strictEqual(actual,source);return sourceArtifactCid;},
    capturedEffectDependencyPayloadBindings:() => [],
    capturedEffectDependencySchemas:() => [{wire:'original schema', cid:cid('schema')}],
    publicationPreparedReleaseAction(index: number, _count: number, inspected: boolean, isPending: boolean, attempted: boolean) {
      return index < 0 ? 'finished' : !inspected ? 'inspect' : isPending && !attempted ? 'release' : 'advance';
    },
    publicationCleanupOwnerAction(index: number, count: number, inspected: boolean, isPending: boolean, available: boolean, attempted: boolean) {
      return index >= count ? 'finished' : !inspected ? 'inspect'
        : isPending && available && !attempted ? 'retry' : 'advance';
    },
    reserveEffectCaptureRecovery:assert.fail,
  };
  const originalDefinition = {}, recovery = {}, moon = {clientProgramPrepareInstalledEffectCaptureRecovery(
    _run: unknown, _prepared: unknown, _request: unknown, definition: unknown) {
    assert.equal(definition, originalDefinition); return {$tag:1, _0:recovery};
  }, clientProgramBeginInstalledEffectCaptureRecovery(value: unknown) {
    assert.equal(this, moon); assert.equal(value, recovery);
    assert.equal(admissions, 0); assert.equal(reserves, 0);
    assert.equal(completed, 0); assert.equal(retired, 0);
    begins++; recoveryEvents.push('begin'); return {$tag:1, _0:undefined};
  }, clientProgramReserveInstalledEffectCaptureRecovery(_value: unknown, bytes: number) {
    assert.equal(begins, 1);
    assert.equal(_value,recovery);assert.ok(bytes > 0); reserves++; return {$tag:1, _0:undefined};
  }, clientProgramReserveInstalledEffectCaptureDecoded(value: unknown, wire: string) {
    assert.equal(value,recovery);assert.equal(wire, JSON.stringify(body)); return {$tag:1, _0:undefined};
  }, clientProgramCompleteInstalledEffectCaptureRecovery(value: unknown) {
    assert.equal(value,recovery);assert.equal(reserves,1);assert.equal(retired,0);
    completed++;return {$tag:1, _0:undefined};
  }, clientProgramRetireInstalledEffectCaptureRecovery(value: unknown) {
    assert.equal(value,recovery);
    assert.equal(pending, false); retired++; return {$tag:1, _0:undefined};
  }};
  const limits = {maxWireBytes:16384, maxNodes:4096, maxDepth:64};
  const resources = prepareEffectCaptureResources({moon: moon as unknown as ResourceOptions['moon'],
    control: control as unknown as ResourceOptions['control'], request:{}, runDefinition:run,
    contractLimits:limits, managed:{value:{},prepared:{},request:{}, definitionOriginal:{definition:originalDefinition}}, assertCurrent() {},
    retain(originalView) {resource = originalView;}});
  assert.equal(resources, resource as unknown);
  const recovered = await recoverCompletedEffectfulComputation({store: store as unknown as Options['store'],
    control: control as unknown as Options['control'], runDefinition:run, contractLimits:limits}, resources);
  assert.equal(recovered.storedResults.results.length, 0); assert.equal(reserves, 1); assert.equal(retired, 0);
  assert.equal(begins, 1); assert.ok(admissions > 0);
  assert.deepEqual(recoveryEvents.slice(0, 2), ['begin', 'admit:run_definition']);
  assert.equal(completed,1);
  await assert.rejects(resources.close(), error => (error as ErrorFacts).cleanupPending === true && (error as ErrorFacts).cleanupHandle.status().pending);
  assert.equal(releases, 1); assert.equal(retired, 0);
  assert.equal(await resources.close(), true); assert.equal(retries, 1); assert.equal(retired, 1);
  assert.equal(await resources.close(), true); assert.equal(releases, 1); assert.equal(retries, 1);
  assert.equal(completed,1);
  assert.equal(begins,1, 'cleanup must not re-enter admission or reserve another peak');
  assert.equal(projections,preparedProjection?1:0);
  assert(chainChecked);
  assert.notEqual(await f.store.inspectPhysicalHolding(f.holding), undefined);
  assert.notEqual(await f.store.inspectPhysicalHolding(captureCid), undefined);
});
}

test('later same private confirmation retires its original temporary plaintext after directory ACK', async t => {
  const f = await fixture(t); let plaintext!: Buffer;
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
});

test('capture recovery keeps the typed-admission failure on its original consumer', async t => {
  const runWire = 'original run';
  const f = await fixture(t, JSON.stringify({
    version: 'actql-completed-effectful-capture/0.1',
    store_authority_cid: cid('consumer authority'), run_definition: runWire,
    invocation: 'invocation', definitions: ['definition'], artifacts: [],
    derivations: [], orderings: [], retentions: [], durable_bindings: [], result_schemas: [],
    manifest: 'manifest', computation_receipt: 'receipt', captured_run: 'captured',
    preview: 'preview', authoring_context: 'authoring', effect_source_artifacts: [],
    connector_recovery: [], effect_dependency_payloads: [],
  }));
  const cause = new Error('original typed definition failure'), c = captureOptions(f, cause);
  await assert.rejects(recoverCompletedEffectfulComputation(c.options), error => error === cause);
  c.assertReleased();
  assert.notEqual(await f.store.inspectPhysicalHolding(f.holding), undefined);
});

test('capture recovery keeps malformed JSON refusal inside the same temporary plaintext lifetime', async t => {
  const f = await fixture(t, '{'), c = captureOptions(f, new Error('unexpected admission'));
  await assert.rejects(recoverCompletedEffectfulComputation(c.options), error =>
    (error as ErrorFacts).code === 'InvalidCompletedEffectfulCaptureRecord' && (error as ErrorFacts).cause instanceof SyntaxError);
  c.assertReleased();
  assert.equal((await f.store.retirePhysicalHolding(f.holding)).cleanup.status().pending, false);
});

test('decoded capture capacity refuses before JSON.parse and preserves the same plaintext cleanup and primary', async t => {
  const f = await fixture(t, '{'), c = captureOptions(f, new Error('unexpected typed admission'));
  const primary = new Error('original decoded capacity refusal'), events: string[] = [];
  await assert.rejects(recoverCompletedEffectfulComputation(c.options, {
    begin() {events.push('begin');},
    reserve(bytes) {assert.ok(bytes > 0); events.push('buffers');},
    reserveDecoded(wire) {assert.equal(wire, '{'); events.push('trees'); throw primary;},
    finish(failed, cause) {assert.equal(failed, true); assert.equal(cause, primary); events.push('finish');},
    retainCleanup() {assert.fail('No typed child exists before its reservation');},
  } satisfies BeforeConstructResources as BeforeConstructResources as RecoveryResources), error => error === primary);
  assert.deepEqual(events, ['begin', 'buffers', 'trees', 'finish']);
  c.assertReleased();
  assert.notEqual(await f.store.inspectPhysicalHolding(f.holding), undefined);
});


test('authentication failure clears the same unauthenticated plaintext before rejection', async t => {
  const f = await fixture(t), original = crypto.createDecipheriv;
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
    }), error => (error as ErrorFacts).code === 'PublicationPrivateEvidenceCorrupt' && (error as ErrorFacts).cause === cause);
    assert.equal(consumed, false);
    assert.notEqual(plaintext, undefined);
    assert.deepEqual(plaintext, Buffer.alloc(plaintext.length));
    assert.notEqual(await f.store.inspectPhysicalHolding(f.holding), undefined);
  } finally {crypto.createDecipheriv = original; syncBuiltinESMExports();}
});


test('capture recovery captures original service and Core ports before the private read awaits', async t => {
  const f = await fixture(t, JSON.stringify({
    version: 'actql-completed-effectful-capture/0.1',
    store_authority_cid: cid('consumer authority'), run_definition: 'original run',
    invocation: 'invocation', definitions: ['definition'], artifacts: [], derivations: [],
    orderings: [], retentions: [], durable_bindings: [], result_schemas: [],
    manifest: 'manifest', computation_receipt: 'receipt', captured_run: 'captured',
    preview: 'preview', authoring_context: 'authoring', effect_source_artifacts: [],
    connector_recovery: [], effect_dependency_payloads: [],
  }));
  const cause = new Error('same original typed cause'), c = captureOptions(f, cause);
  const read = c.options.store.readPrivateEvidence;
  c.options.store.readPrivateEvidence = ((...args: Parameters<Options['store']['readPrivateEvidence']>) => {
    c.options.store = {} as Options['store'];
    c.options.control = {admit() {throw new Error('foreign replacement');}} as unknown as Options['control'];
    c.options.contractLimits = {} as Options['contractLimits'];
    return read(...args);
  }) as Options['store']['readPrivateEvidence'];
  await assert.rejects(recoverCompletedEffectfulComputation(c.options), error => error === cause);
  c.assertReleased();
});

test('capture recovery refuses an old reader that ignores the original decode consumer', async t => {
  const f = await fixture(t, '{}'), c = captureOptions(f, new Error('must not admit'));
  c.options.store.readPrivateEvidence = ((name: string, semantic: string, holding: string) =>
    f.store.readPrivateEvidence(name, semantic, holding)) as unknown as Options['store']['readPrivateEvidence'];
  await assert.rejects(recoverCompletedEffectfulComputation(c.options),
    {code: 'InvalidCompletedEffectfulCaptureRecord'});
  assert.notEqual(await f.store.inspectPhysicalHolding(f.holding), undefined);
});


test('same authenticated private read confirms without a second decrypt or wire construction', async t => {
  const f = await fixture(t), original = crypto.createDecipheriv;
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
});

test('original private-read admission refuses before ciphertext allocation and decrypt', async t => {
  const f = await fixture(t), original = crypto.createDecipheriv;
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
});

test('same private Read funds encrypted envelope before generic JSON parse or AEAD and preserves refusal', async t => {
  const f=await fixture(t), originalParse=JSON.parse, originalDecrypt=crypto.createDecipheriv;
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
});

test('same envelope census precedes decryption and plaintext consumer on successful original Read', async t=>{
  const f=await fixture(t),events: string[]=[];
  const beforeRead=(bytes: number): undefined=>{assert.ok(bytes>0);events.push('extent');};
  Object.defineProperty(beforeRead,'reserveEnvelope',{value:(wire: string)=>{assert.equal(typeof wire,'string');events.push('envelope');}});
  const value=await f.store.readPrivateEvidence(f.name,f.semantic,f.holding,(_bytes,read)=>{
    events.push('plaintext');return JSON.parse(read.releaseBytes()) as {items: unknown[]};
  },beforeRead);
  assert.deepEqual(events,['extent','envelope','plaintext']);assert.equal(value.items.length,2);
});


for (const selectedMax of [16384, 128]) {
  test(`actual funded private inverse bounds nested metadata by SAME authenticated UTF8 plaintext and preserves smaller ${selectedMax} policy`, async t => {
    const runWire = 'original run';
    const body = {version:'actql-completed-effectful-capture/0.1',
      store_authority_cid:cid('consumer authority'), run_definition:runWire,
      invocation:'original invocation', definitions:['original definition é\u{1F600}'], artifacts:['artifact'],
      derivations:['derivation'], orderings:['ordering'], retentions:['retention'],
      durable_bindings:['binding'], result_schemas:[], manifest:'manifest',
      computation_receipt:'receipt', captured_run:'captured', preview:'preview', authoring_context:'authoring',
      effect_source_artifacts:[], connector_recovery:[], effect_dependency_payloads:[]};
    const f = await fixture(t, JSON.stringify(body));
    const original = new Error('actual nested admission refusal');
    let acquired!: number, nested = 0, finished = false;
    const c = captureOptions(f, original, (_name, _wire, limits) => {
      nested++;
      assert.equal(limits.maxWireBytes, Math.min(selectedMax, Buffer.byteLength(JSON.stringify(body), 'utf8')));
      assert.equal(limits.maxNodes, 4096); assert.equal(limits.maxDepth, 64);
      assert(Object.isFrozen(limits));
    });
    c.options.contractLimits.maxWireBytes = selectedMax;
    const holding = await f.store.inspectPhysicalHolding(f.holding);
    await assert.rejects(recoverCompletedEffectfulComputation(c.options, {
      begin() {},
      reserve(bytes) {
        acquired = bytes; assert.equal(bytes, holding!.objects[0].byte_count);
      },
      finish(failed, cause) {assert(failed); assert.equal(cause, original); finished = true;},
      retainCleanup: assert.fail as unknown as RecoveryResources['retainCleanup'],
    } satisfies BeforeConstructResources as BeforeConstructResources as RecoveryResources), error => error === original);
    assert.equal(nested, 1); assert(finished);
    assert(acquired > Buffer.byteLength(JSON.stringify(body), 'utf8'));
    assert.equal(c.options.contractLimits.maxWireBytes, selectedMax);
    c.assertReleased();
    assert.notEqual(await f.store.inspectPhysicalHolding(f.holding), undefined);
  });
}

test('funded private inverse rejects a different inspected extent before nested admission and releases actual plaintext', async t => {
  const f = await fixture(t), c = captureOptions(f, new Error('unexpected nested admission'), assert.fail);
  const inspect = c.options.store.inspectPhysicalHolding;
  c.options.store.inspectPhysicalHolding = async (holding: string) => {
    const original = await Reflect.apply(inspect, f.store, [holding]);
    return holding !== f.holding ? original : {...original!,
      objects: original!.objects.map(object => ({...object, byte_count: object.byte_count + 1}))};
  };
  let acquired!: number, finished = false;
  await assert.rejects(recoverCompletedEffectfulComputation(c.options, {
    begin() {}, reserve(bytes) {acquired = bytes;},
    finish(failed, cause) {assert(failed); assert.equal((cause as ErrorFacts).code, 'InvalidCompletedEffectfulCaptureRecord'); finished = true;},
    retainCleanup: assert.fail as unknown as RecoveryResources['retainCleanup'],
  } satisfies BeforeConstructResources as BeforeConstructResources as RecoveryResources), {code: 'InvalidCompletedEffectfulCaptureRecord'});
  assert.equal(acquired, (await f.store.inspectPhysicalHolding(f.holding))!.objects[0].byte_count);
  assert(finished); c.assertReleased();
});
