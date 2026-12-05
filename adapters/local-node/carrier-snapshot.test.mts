import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {mkdir, mkdtemp, readdir, writeFile} from 'node:fs/promises';
import {fileURLToPath} from 'node:url';
import test from 'node:test';
import {createLocalRetainedStore} from '../store-local/files.mjs';
import {prepareLocalCarrierSnapshot, prepareLocalRelationSnapshot} from './carrier-snapshot.mjs';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import type {LeasedOutputBody} from './retained-store.mjs';
import type {SynchronousResultCheck, SynchronousRuntimeData} from '../host-common/runtime-result.mjs';

type Store = Awaited<ReturnType<typeof createLocalRetainedStore>>;
type Writer = ReturnType<Store['reserve']>;
type SealIdentity = Parameters<Writer['seal']>[0];
type Released = Parameters<Parameters<typeof prepareLocalCarrierSnapshot>[0]['prepare_carrier_snapshot']>[0];
type Consume = Parameters<LeasedOutputBody['consume']>[0];

// Transport-only fixture: the real common family/driver is tested separately.
// These bytes are authored here, never obtained from a product snapshot.
const text = '{"key":[1,"雪"],"labels":["Node"]}\n';
const content = {bytes: Buffer.byteLength(text),
  cid: `sha256:${createHash('sha256').update(text).digest('hex')}`};
const checked: SynchronousResultCheck = value => value as SynchronousRuntimeData;
function operationFixture() {
  const events: string[] = [];
  let released!: Released;
  const operation = {
    key: 'task-3', maximum_bytes: 256, maximum_frame_bytes: 256,
    advance_save: () => {events.push('save'); return {complete:true,work:1n,progress:1n};},
    take_output: () => text,
    content: () => content,
    release_source: (cid: string) => {assert.equal(cid, content.cid); events.push('revoke-source');},
    begin_reload: (actual: string, available: () => boolean) => {
      assert.equal(actual, text); assert.equal(available(), true);
      assert(events.includes('revoke-source')); events.push('reload');
    },
    advance_reload: () => {events.push('restore'); return {complete:true,work:1n,progress:1n};},
    finish: () => {assert.equal(released(), true); events.push('finish');},
  };
  return {events, operations: {prepare_carrier_snapshot: (check: Released) => {
    released = check; events.push('prepare'); return operation;
  }}};
}
async function fileFixture({capacityBytes = 256} = {}) {
  const parent = new URL('../../_build/carrier-snapshot-transport/', import.meta.url);
  await mkdir(parent, {recursive:true});
  const directory = await mkdtemp(fileURLToPath(new URL('case-', parent)));
  const store = await createLocalRetainedStore({parentDirectory:directory,
    capacityBytes,maxFrameBytes:256,maxEntries:1});
  return {directory,store};
}

for (const mode of ['synchronous throw', 'promise rejection']) {
  test(`snapshot factory ${mode} before acquisition leaves no cleanup responsibility`, async () => {
    const f = operationFixture();
    const failure = new Error('FactoryRejectedBeforeAllocation');
    let factories = 0;
    const factory = () => {
      factories++;
      if (mode === 'synchronous throw') throw failure;
      return Promise.reject(failure);
    };
    const owner = prepareLocalCarrierSnapshot(f.operations, factory, checked);
    await assert.rejects(owner.roundtrip(), error => error === failure);
    assert.deepEqual(f.events, ['prepare']);
    assert.equal(owner.cleanupHandle.status().pending, false);
    for (let retry = 0; retry < 2; retry++) {
      assert.deepEqual(await owner.cleanupHandle.retry(), {pending:false});
      owner.close();
    }
    assert.equal(factories, 1);
    assert.deepEqual(f.events, ['prepare']);
    await assert.rejects(owner.roundtrip(), /LocalSnapshotAlreadyStarted/);
    assert.equal(factories, 1);
  });
}

for (const boundary of ['reserve', 'start', 'save']) {
  test(`snapshot ${boundary} failure after acquisition retains the same cleanup owner`, async () => {
    const {directory,store} = await fileFixture();
    const f = operationFixture();
    const failure = new Error(`SnapshotFailureAfterAcquisition:${boundary}`);
    const cleanupFailure = new Error('SnapshotCleanupRetryRequired');
    let factories = 0, cleanups = 0;
    const lease = {...store, reserve(bytes: number) {
      if (boundary === 'reserve') throw failure;
      const writer = store.reserve(bytes);
      return {...writer, async start() {
        await writer.start();
        if (boundary === 'start') throw failure;
      }};
    }, async cleanup() {
      if (++cleanups === 1) throw cleanupFailure;
      return store.cleanup();
    }};
    const operations = {prepare_carrier_snapshot(released: Released) {
      const operation = f.operations.prepare_carrier_snapshot(released);
      return {...operation, advance_save() {
        f.events.push('save');
        throw failure;
      }};
    }};
    const owner = prepareLocalCarrierSnapshot(operations, () => {
      factories++; return lease;
    }, checked);
    await assert.rejects(owner.roundtrip(), error => error === failure);
    assert.equal(owner.cleanupHandle.status().pending, true);
    assert.deepEqual(f.events, boundary === 'save' ? ['prepare','save'] : ['prepare']);
    await assert.rejects(owner.cleanupHandle.retry(), error => error === cleanupFailure);
    assert.equal(owner.cleanupHandle.status().pending, true);
    if (boundary !== 'reserve') assert.equal(store.status().reservedBytes, 256);
    assert.deepEqual(await owner.cleanupHandle.retry(), {pending:false});
    assert.deepEqual(await owner.cleanupHandle.retry(), {pending:false});
    owner.close(); owner.close();
    assert.equal(factories, 1);
    assert.equal(cleanups, 2);
    assert.equal(store.status().reservedBytes, 0);
    assert.equal(store.status().cleanupPending, false);
    assert.deepEqual(await readdir(directory), []);
    assert.deepEqual(f.events, boundary === 'save' ? ['prepare','save'] : ['prepare']);
  });
}

test('snapshot verifies actual sealed bytes before reload and releases physical capacity before finish', async () => {
  const {directory,store} = await fileFixture();
  const f = operationFixture();
  let leases = 0;
  const owner = prepareLocalCarrierSnapshot(f.operations, () => {leases++; return store;}, checked);
  const diagnostic = await owner.roundtrip();
  assert.deepEqual(diagnostic, {...content,verifiedReadBytes:content.bytes,
    sourceReleased:true,restored:true,temporaryBodyReclaimed:true});
  assert.deepEqual(f.events, ['prepare','save','revoke-source','reload','restore','finish']);
  assert.equal(store.status().reservedBytes, 0);
  assert.equal(store.status().cleanupPending, false);
  assert.deepEqual(await readdir(directory), []);
  assert.equal(owner.cleanupHandle.status().pending, false);
  await owner.cleanupHandle.retry(); owner.close();
  assert.equal(leases, 1);
  await assert.rejects(owner.roundtrip(), /LocalSnapshotAlreadyStarted/);
});

test('cleanup failure retains the same physical owner without repeating save or reload', async () => {
  const {directory,store} = await fileFixture();
  const f = operationFixture();
  let fail = true, leases = 0;
  const lease = {...store, async cleanup() {
    if (fail) {fail = false; throw new Error('InjectedSnapshotCleanup');}
    return store.cleanup();
  }};
  const owner = prepareLocalCarrierSnapshot(f.operations, () => {leases++; return lease;}, checked);
  await assert.rejects(owner.roundtrip(), /InjectedSnapshotCleanup/);
  assert.equal(owner.cleanupHandle.status().pending, true);
  assert.equal(store.status().reservedBytes, content.bytes);
  assert.equal(f.events.includes('finish'), false);
  await owner.cleanupHandle.retry(); await owner.cleanupHandle.retry();
  assert.equal(owner.cleanupHandle.status().pending, false);
  assert.equal(store.status().reservedBytes, 0);
  assert.deepEqual(await readdir(directory), []);
  assert.deepEqual(f.events, ['prepare','save','revoke-source','reload','restore']);
  assert.equal(leases, 1);
});

test('provisional read of changed physical bytes never reaches family reload', async () => {
  const {directory,store} = await fileFixture();
  const f = operationFixture();
  const lease = {...store, reserve(bytes: number) {
    const writer = store.reserve(bytes);
    return {...writer, async seal(identity: SealIdentity) {
      const body = await writer.seal(identity);
      const borrow = body.delegateRead('transport-tamper-fixture');
      const path = borrow!.descriptor.path;
      // No external reader started: release the test's descriptor borrow.
      borrow!.confirmStopped();
      await writeFile(path, text.replace('Node', 'Gone'));
      return body;
    }};
  }};
  const owner = prepareLocalCarrierSnapshot(f.operations, () => lease, checked);
  await assert.rejects(owner.roundtrip(), {code:'RetainedBodyChanged'});
  assert.deepEqual(f.events, ['prepare','save','revoke-source']);
  assert.equal(owner.cleanupHandle.status().pending, true);
  await owner.cleanupHandle.retry();
  assert.equal(store.status().reservedBytes, 0);
  assert.deepEqual(await readdir(directory), []);
});

test('local process close and zero local usage cannot substitute for parent typed release', async () => {
  const f = operationFixture();
  let closed = false, reclaimed = false, releases = 0;
  const body = { ...content, available:() => !closed, close:() => {closed = true;},
    consume: async (accept: Consume) => {await accept(new TextEncoder().encode(text));} };
  const lease = {reserve:() => ({start:async () => {},append:async () => {},seal:async () => body}),
    close:() => {closed = true;}, cleanup:async () => {},
    status:() => ({reservedBytes:0,cleanupPending:false}),
    release:async () => {releases++; return {pending:!reclaimed};}};
  const owner = prepareLocalCarrierSnapshot(f.operations, () => lease, checked);
  await assert.rejects(owner.roundtrip(), /LocalSnapshotCleanupPending/);
  assert.equal(closed, true);
  assert.equal(owner.cleanupHandle.status().pending, true);
  assert.equal(f.events.includes('finish'), false);
  reclaimed = true;
  await owner.cleanupHandle.retry(); await owner.cleanupHandle.retry();
  assert.equal(releases, 2);
  assert.equal(owner.cleanupHandle.status().pending, false);
  assert.deepEqual(f.events, ['prepare','save','revoke-source','reload','restore']);
});

test('cancellation after seal preserves custody and publishes no restored material', async () => {
  const {directory,store} = await fileFixture();
  const f = operationFixture(), controller = new AbortController();
  const lease = {...store, reserve(bytes: number) {
    const writer = store.reserve(bytes);
    return {...writer, async seal(identity: SealIdentity) {
      const body = await writer.seal(identity);
      controller.abort(new Error('SnapshotCancelled')); return body;
    }};
  }};
  const owner = prepareLocalCarrierSnapshot(f.operations, () => lease, checked, controller.signal);
  await assert.rejects(owner.roundtrip(), /SnapshotCancelled/);
  assert.deepEqual(f.events, ['prepare','save']);
  assert.equal(owner.cleanupHandle.status().pending, true);
  await owner.cleanupHandle.retry();
  assert.equal(store.status().reservedBytes, 0);
  assert.deepEqual(await readdir(directory), []);
});

// The transport exercises the real common row framer. The public Host test
// separately exercises the real completion export/import and Graph bridge.
function relationFixture({parts}: {parts?: readonly string[]} = {}) {
  const rows = [{id:1,p:7},{id:2,p:null},{id:3}];
  const serialized = JSON.stringify(rows);
  const identity = {bytes:Buffer.byteLength(serialized),
    cid:`sha256:${createHash('sha256').update(serialized).digest('hex')}`};
  const events: string[] = [], restored: unknown[] = [];
  const chunks = parts ?? [serialized];
  let cursor = 0, available = true, released!: Released;
  const operation = {
    key:'relation-rows', frames:{maxBytes:256,maxFrameBytes:256,
      maxRows:3,maxRowBytes:128,maxDepth:8},
    advance_save(quantum: number) {
      assert.equal(quantum,32); events.push('save'); cursor++;
      return {complete:cursor > chunks.length,work:1n,progress:BigInt(cursor)};
    },
    take_output() {return chunks[cursor - 1] ?? '';},
    next() {throw new Error('LegacyUnboundedRelationSnapshotSelected');},
    content:() => identity,
    release_source(actual: string, physical: () => boolean) {
      assert.equal(actual, identity.cid); assert.equal(physical(),true);
      events.push('revoke-source'); available = false;
    },
    source_available:() => available,
    begin_reload() {assert.equal(available,false); events.push('reload');},
    append_reload(row: string) {restored.push(JSON.parse(row)); events.push('row');},
    finish_reload() {assert.deepEqual(restored,rows); events.push('restore');},
    cleanup_references(steps: number) {
      assert.equal(steps, 32); assert.equal(released(), true);
      events.push('retire-references'); return true;
    },
    finish() {assert.equal(released(),true); events.push('finish');},
  };
  const operations = {
    prepare_relation_snapshot(check: Released) {released = check; events.push('prepare'); return operation;},
    output_rows:() => rows.length,
    output_row(index: number) {if (!available) throw new Error('OriginalOutputUnavailable'); return rows[index];},
  };
  return {operation,operations,events,rows,restored,identity};
}

test('Relation Store roundtrip preserves ordered missing/NULL/value rows after source revocation', async () => {
  const {directory,store} = await fileFixture();
  const f = relationFixture();
  const owner = prepareLocalRelationSnapshot(f.operations,() => store,checked,undefined,moon);
  assert.deepEqual(await owner.roundtrip(),{...f.identity,
    verifiedReadBytes:f.identity.bytes,rows:3,sourceReleased:true,
    sourceReadRejected:true,restored:true,temporaryBodyReclaimed:true});
  assert.deepEqual(f.restored,f.rows);
  assert.equal(Object.hasOwn(f.restored[2],'p'),false);
  assert.equal(f.restored[1].p,null);
  assert.deepEqual(f.events,['prepare','save','save','revoke-source','reload',
    'row','row','row','restore','retire-references','finish']);
  assert.throws(() => f.operations.output_row(0),/OriginalOutputUnavailable/);
  assert.equal(store.status().reservedBytes,0);
  assert.deepEqual(await readdir(directory),[]);
});

test('Relation reload framer uses exact sealed byte geometry only after the original reload grant', async () => {
  const {directory,store} = await fileFixture({capacityBytes: 180000000});
  const f = relationFixture();
  f.operation.frames.maxBytes = f.operation.frames.maxRowBytes = 180000000;
  let constructions = 0;
  const observed = {...moon, strategyPrepareDurableResultRowFrames(...limits: Parameters<typeof moon.strategyPrepareDurableResultRowFrames>) {
    constructions++;
    assert.equal(f.events.includes('reload'), true);
    assert.equal(f.operation.source_available(), false);
    assert.deepEqual(limits, [BigInt(f.identity.bytes), 3n, f.identity.bytes, 8, 256]);
    return moon.strategyPrepareDurableResultRowFrames(...limits);
  }};
  const owner = prepareLocalRelationSnapshot(f.operations, () => store, checked, undefined, observed);
  await owner.roundtrip();
  assert.equal(constructions, 1);
  assert.deepEqual(f.restored, f.rows);
  assert.equal(store.status().reservedBytes, 0);
  assert.deepEqual(await readdir(directory), []);
});

for (const rowLimit of [18, 2]) {
  test(`Relation sealed geometry preserves explicit smaller row policy ${rowLimit}`, async () => {
    const {directory,store} = await fileFixture();
    const f = relationFixture();
    f.operation.frames.maxRowBytes = rowLimit;
    let constructions = 0;
    const observed = {...moon, strategyPrepareDurableResultRowFrames(...limits: Parameters<typeof moon.strategyPrepareDurableResultRowFrames>) {
      constructions++;
      assert.deepEqual(limits, [BigInt(f.identity.bytes), 3n, rowLimit, 8, 256]);
      return moon.strategyPrepareDurableResultRowFrames(...limits);
    }};
    const owner = prepareLocalRelationSnapshot(f.operations, () => store, checked, undefined, observed);
    if (rowLimit === 18) await owner.roundtrip();
    else {
      await assert.rejects(owner.roundtrip(), {code: 'MoonBitHostFailure'});
      assert.equal(f.events.includes('restore'), false);
      await owner.cleanupHandle.retry();
    }
    assert.equal(constructions, 1);
    assert.equal(store.status().reservedBytes, 0);
    assert.deepEqual(await readdir(directory), []);
  });
}

test('Relation refused original reload grant constructs no row framer and retains the primary cause', async () => {
  const {directory,store} = await fileFixture();
  const f = relationFixture(), failure = new Error('OriginalReloadGrantRefused');
  f.operation.begin_reload = () => {throw failure;};
  const observed = {...moon, strategyPrepareDurableResultRowFrames() {
    assert.fail('refused original cannot construct a receiving framer');
  }};
  const owner = prepareLocalRelationSnapshot(f.operations, () => store, checked, undefined, observed);
  await assert.rejects(owner.roundtrip(), error => error === failure);
  assert.equal(owner.cleanupHandle.status().pending, true);
  await owner.cleanupHandle.retry();
  assert.equal(store.status().reservedBytes, 0);
  assert.deepEqual(await readdir(directory), []);
});

test('Relation snapshot retires reference roots after file release and before finish', async () => {
  const {directory,store} = await fileFixture();
  const f = relationFixture();
  let advances = 0;
  const original = f.operation.cleanup_references;
  f.operation.cleanup_references = steps => {
    assert.equal(store.status().reservedBytes, 0);
    assert.equal(store.status().cleanupPending, false);
    assert.equal(f.events.includes('finish'), false);
    original(steps);
    return ++advances === 3;
  };
  const owner = prepareLocalRelationSnapshot(f.operations, () => store, checked, undefined, moon);
  await owner.roundtrip();
  assert.equal(advances, 3);
  assert.deepEqual(f.events.slice(-4), ['retire-references','retire-references',
    'retire-references','finish']);
  assert.deepEqual(await readdir(directory), []);
});

for (const mode of ['synchronous throw','promise rejection']) {
  test(`Relation factory ${mode} leaves no fictitious cleanup pending`, async () => {
    const f = relationFixture(), failure = new Error('RelationFactoryRejected');
    const owner = prepareLocalRelationSnapshot(f.operations,() => {
      if (mode === 'synchronous throw') throw failure;
      return Promise.reject(failure);
    },checked,undefined,moon);
    await assert.rejects(owner.roundtrip(),error => error === failure);
    assert.deepEqual(f.events,['prepare']);
    assert.deepEqual(await owner.cleanupHandle.retry(),{pending:false});
    assert.deepEqual(await owner.cleanupHandle.retry(),{pending:false});
  });
}

test('Relation cleanup retry releases the same holding without save/reload or Compute replay', async () => {
  const {directory,store} = await fileFixture();
  const f = relationFixture();
  let factories = 0, cleanups = 0;
  const owner = prepareLocalRelationSnapshot(f.operations,() => {
    factories++;
    return {...store,async cleanup() {
      if (++cleanups === 1) throw new Error('RelationCleanupRetry');
      await store.cleanup();
    }};
  },checked,undefined,moon);
  await assert.rejects(owner.roundtrip(),/RelationCleanupRetry/);
  assert.equal(owner.cleanupHandle.status().pending,true);
  assert.equal(f.events.includes('finish'),false);
  assert.equal(store.status().reservedBytes,f.identity.bytes);
  const before = [...f.events];
  await owner.cleanupHandle.retry(); await owner.cleanupHandle.retry();
  owner.close(); owner.close();
  assert.deepEqual(f.events,before);
  assert.equal(factories,1); assert.equal(cleanups,2);
  assert.equal(store.status().reservedBytes,0);
  assert.deepEqual(await readdir(directory),[]);
});

test('Relation cancellation after original output revocation retains cleanup and publishes nothing', async () => {
  const {directory,store} = await fileFixture();
  const f = relationFixture(), controller = new AbortController();
  const begin = f.operation.begin_reload;
  f.operation.begin_reload = () => {
    begin(); controller.abort(new Error('RelationReloadCancelled'));
  };
  const observed = {...moon, strategyPrepareDurableResultRowFrames() {
    assert.fail('cancelled original cannot construct a receiving framer');
  }};
  const owner = prepareLocalRelationSnapshot(f.operations,() => store,checked,controller.signal,observed);
  await assert.rejects(owner.roundtrip(),/RelationReloadCancelled/);
  assert.throws(() => f.operations.output_row(0),/OriginalOutputUnavailable/);
  assert.equal(f.events.includes('restore'),false);
  assert.equal(f.events.includes('finish'),false);
  assert.equal(owner.cleanupHandle.status().pending,true);
  await owner.cleanupHandle.retry();
  assert.equal(store.status().reservedBytes,0);
  assert.deepEqual(await readdir(directory),[]);
});

test('Relation Store byte-limit failure does not revoke the original output or begin reload', async () => {
  const {directory,store} = await fileFixture();
  const f = relationFixture();
  f.operation.frames.maxBytes = 8; f.operation.frames.maxFrameBytes = 8;
  const owner = prepareLocalRelationSnapshot(f.operations,() => store,checked,undefined,moon);
  await assert.rejects(owner.roundtrip(),/LocalSnapshotByteLimit/);
  assert.deepEqual(f.events,['prepare','save']);
  assert.deepEqual(f.operations.output_row(0),f.rows[0]);
  await owner.cleanupHandle.retry();
  assert.equal(store.status().reservedBytes,0);
  assert.deepEqual(await readdir(directory),[]);
});

for (const mode of ['bounded batched append', 'zero-work buffered drain']) {
  test(`Relation ${mode} writes the exact original body with real Store append acknowledgements`, async () => {
    const {directory,store} = await fileFixture();
    const f = relationFixture();
    const originalAdvance = f.operation.advance_save;
    let appended = 0, acknowledged = 0, bytes = 0;
    if (mode === 'zero-work buffered drain') f.operation.advance_save = q => {
      const value = originalAdvance(q);
      return {...value,work:0n};
    };
    const lease = {...store,reserve(amount: number) {
      const writer = store.reserve(amount);
      return {...writer,async append(part: Parameters<Writer['append']>[0]) {
        appended++; bytes += Buffer.byteLength(part as string);
        await writer.append(part); acknowledged++;
      }};
    }};
    const owner = prepareLocalRelationSnapshot(f.operations,() => lease,checked,undefined,moon);
    const result = await owner.roundtrip();
    assert.equal(appended,1); assert.equal(acknowledged,1);
    assert.equal(bytes,f.identity.bytes); assert.equal(result!.cid,f.identity.cid);
    assert.deepEqual(f.restored,f.rows);
    assert.equal(owner.cleanupHandle.status().pending,false);
    assert.deepEqual(await readdir(directory),[]);
  });
}

test('Relation empty zero-work save poll is rejected without physical append or restored material', async () => {
  const {directory,store} = await fileFixture(); const f = relationFixture();
  f.operation.advance_save = () => ({complete:false,work:0n,progress:0n});
  f.operation.take_output = () => '';
  const owner = prepareLocalRelationSnapshot(f.operations,() => store,checked,undefined,moon);
  await assert.rejects(owner.roundtrip(),/InvalidLocalSnapshotAdvance/);
  assert.equal(f.events.includes('reload'),false);
  assert.equal(owner.cleanupHandle.status().pending,true);
  await owner.cleanupHandle.retry(); assert.deepEqual(await readdir(directory),[]);
});

for (const boundary of ['partial write', 'abort after append']) {
  test(`Relation ${boundary} keeps original pending custody and never claims restored output`, async () => {
    const {directory,store} = await fileFixture(); const f = relationFixture();
    const controller = new AbortController(), failure = new Error('OriginalRelationAppendFailure');
    let appended = 0;
    const lease = {...store,reserve(amount: number) {
      const writer = store.reserve(amount);
      return {...writer,async append(part: Parameters<Writer['append']>[0]) {
        appended++;
        if (boundary === 'partial write') {await writer.append((part as string).slice(0,3)); throw failure;}
        await writer.append(part);controller.abort(failure);
      }};
    }};
    const owner = prepareLocalRelationSnapshot(f.operations,() => lease,checked,controller.signal,moon);
    await assert.rejects(owner.roundtrip(),error => error === failure);
    assert.equal(appended,1); assert.equal(f.events.includes('reload'),false);
    assert.equal(f.events.includes('finish'),false);
    assert.equal(owner.cleanupHandle.status().pending,true);
    await owner.cleanupHandle.retry(); assert.equal(store.status().reservedBytes,0);
    assert.deepEqual(await readdir(directory),[]);
  });
}

test('Relation bounded grouping reduces real physical Store append calls for identical ordered bytes', async () => {
  const rows = [{id:1,p:7},{id:2,p:null},{id:3}];
  const rowParts = rows.map((row,index) => (index === 0 ? '[' : ',') + JSON.stringify(row));
  const observations = [];
  for (const parts of [[...rowParts,']'],[rowParts.join(''),']']]) {
    const {directory,store} = await fileFixture(); const f = relationFixture({parts});
    const physical = {appendCalls:0,acknowledgedCalls:0,bytes:0};
    const lease = {...store,reserve(amount: number) {
      const writer = store.reserve(amount);
      return {...writer,async append(part: Parameters<Writer['append']>[0]) {
        physical.appendCalls++; physical.bytes += Buffer.byteLength(part as string);
        await writer.append(part); physical.acknowledgedCalls++;
      }};
    }};
    const owner = prepareLocalRelationSnapshot(f.operations,() => lease,checked,undefined,moon);
    const result = await owner.roundtrip();
    assert.equal(physical.appendCalls,physical.acknowledgedCalls);
    assert.equal(physical.bytes,f.identity.bytes);
    assert.deepEqual(f.restored,rows); assert.equal(result!.cid,f.identity.cid);
    assert.equal(owner.cleanupHandle.status().pending,false);
    assert.deepEqual(await readdir(directory),[]);
    observations.push(physical);
  }
  assert.deepEqual(observations.map(value => value.appendCalls),[4,2]);
  assert.equal(observations[0].bytes,observations[1].bytes);
});

test('carrier malformed save progress is refused before taking any output', async () => {
  const {directory,store} = await fileFixture(); const f = operationFixture();
  let reads = 0;
  const original = f.operations.prepare_carrier_snapshot;
  f.operations.prepare_carrier_snapshot = released => ({...original(released),
    advance_save:() => ({complete:false,work:0n,progress:0n}),
    take_output() {reads++;return text;}});
  const owner = prepareLocalCarrierSnapshot(f.operations,() => store,checked);
  await assert.rejects(owner.roundtrip(),/InvalidLocalSnapshotAdvance/);
  assert.equal(reads,0);
  await owner.cleanupHandle.retry(); assert.deepEqual(await readdir(directory),[]);
});

test('Relation cancellation inside bounded save cannot borrow staged output or append', async () => {
  const {directory,store} = await fileFixture(); const f = relationFixture();
  const controller = new AbortController(), failure = new Error('OriginalBoundedSaveCancelled');
  const advance = f.operation.advance_save; let reads = 0;
  f.operation.advance_save = quantum => {const result=advance(quantum);controller.abort(failure);return result;};
  f.operation.take_output = () => {reads++;return JSON.stringify(f.rows);};
  const owner = prepareLocalRelationSnapshot(f.operations,() => store,checked,controller.signal,moon);
  await assert.rejects(owner.roundtrip(),error => error === failure);
  assert.equal(reads,0);assert.equal(f.events.includes('reload'),false);
  assert.equal(owner.cleanupHandle.status().pending,true);
  await owner.cleanupHandle.retry();assert.deepEqual(await readdir(directory),[]);
});

for (const boundary of ['acknowledged seal', 'failed seal', 'abort after seal']) {
  test(`Relation ${boundary} retains export custody until the actual seal promise settles`, async () => {
    const {directory,store}=await fileFixture();const f=relationFixture();
    const controller=new AbortController(), failure=new Error('OriginalSealBoundary');
    let enter!: () => void, resume!: () => void;const entered=new Promise<void>(resolve=>{enter=resolve;});
    const gate=new Promise<void>(resolve=>{resume=resolve;});let acknowledged=false;
    const release=f.operation.release_source;
    f.operation.release_source=(...args)=>{
      assert.equal(acknowledged,true,'no Core release/reuse before physical seal ACK');
      return release(...args);
    };
    const lease={...store,reserve(amount: number){
      const writer=store.reserve(amount);
      return {...writer,async seal(identity: SealIdentity){
        enter();await gate;
        if(boundary==='failed seal')throw failure;
        const body=await writer.seal(identity);acknowledged=true;
        if(boundary==='abort after seal')controller.abort(failure);
        return body;
      }};
    }};
    const owner=prepareLocalRelationSnapshot(f.operations,()=>lease,checked,controller.signal,moon);
    const flight=owner.roundtrip();const rejected=boundary==='acknowledged seal'?undefined:
      assert.rejects(flight,error=>error===failure);
    await entered;
    assert.equal(f.events.includes('revoke-source'),false);
    assert.equal(f.events.includes('reload'),false);
    assert.equal(owner.cleanupHandle.status().pending,true);
    assert(store.status().reservedBytes>0,'unacknowledged Store bytes remain owned');
    resume();
    if(rejected){await rejected;assert.equal(f.events.includes('reload'),false);
      assert.equal(f.events.includes('revoke-source'),false);await owner.cleanupHandle.retry();}
    else await flight;
    assert.equal(store.status().reservedBytes,0);assert.deepEqual(await readdir(directory),[]);
  });
}


for (const boundary of ['append', 'seal'] as const) {
  test(`Relation lost ${boundary} acknowledgement preserves the source and exact Store cleanup owner`, async () => {
    const {directory, store} = await fileFixture();
    const f = relationFixture();
    const primary = new Error('RelationWriteAcknowledgementLost');
    const cleanupFailure = new Error('RelationPhysicalCleanupPending');
    let factories = 0, writes = 0, cleanups = 0;
    const lease = {...store, reserve(bytes: number) {
      const writer = store.reserve(bytes);
      return {...writer,
        async [boundary](...args: Parameters<Writer[typeof boundary]>) {
          writes++;
          await (writer[boundary] as (...input: typeof args) => Promise<unknown>)(...args);
          throw primary;
        },
      };
    }, async cleanup() {
      if (++cleanups === 1) throw cleanupFailure;
      return store.cleanup();
    }};
    const owner = prepareLocalRelationSnapshot(f.operations, () => {
      factories++;
      return lease;
    }, checked, undefined, moon);
    await assert.rejects(owner.roundtrip(), error => error === primary);
    assert.equal(f.operation.source_available(), true);
    assert.deepEqual(f.operations.output_row(0), f.rows[0]);
    assert.equal(f.events.includes('reload'), false);
    assert.equal(f.events.includes('finish'), false);
    assert.equal(owner.cleanupHandle.status().pending, true);
    await assert.rejects(owner.cleanupHandle.retry(), error => error === cleanupFailure);
    assert.equal(owner.cleanupHandle.status().pending, true);
    assert.ok(store.status().reservedBytes > 0);
    assert.deepEqual(await owner.cleanupHandle.retry(), {pending: false});
    assert.deepEqual(await owner.cleanupHandle.retry(), {pending: false});
    assert.equal(factories, 1);
    assert.equal(writes, 1);
    assert.equal(cleanups, 2);
    assert.equal(store.status().reservedBytes, 0);
    assert.equal(store.status().cleanupPending, false);
    assert.deepEqual(await readdir(directory), []);
  });
}
