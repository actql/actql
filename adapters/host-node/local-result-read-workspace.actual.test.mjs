import {bindNodeResultDelivery} from './fixtures/portable-result-access.fixture.mjs';
import assert from 'node:assert/strict';
import test from 'node:test';
import {mkdtemp, writeFile, rm} from 'node:fs/promises';
import fs from 'node:fs';
import {syncBuiltinESMExports} from 'node:module';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {createHash} from 'node:crypto';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {runtimeField} from '../host-common/compiler-binding.generated.mjs';
import {runtimeIsOk} from '../host-common/compiler-binding.generated.mjs';
import {CapturedRunExecutionError} from './entry.mjs';
import {createLocalResultReadWorkspace} from './local-result-read-workspace.mjs';
import {createLocalResultAuthorization} from './local-result-authorization.mjs';
import {sourceReadAccountConfiguration} from './local-account-config.mjs';
import * as access from '../host-common/result-access.mjs';
import {createResultDeliveryFixture} from '../../scripts/fixtures/result-delivery-acceptance.mjs';

// One actual freshly linked Common namespace. No mock semantics, shim,
// installed package overlay or new normal producer is selected by this case.
const raw = await import(process.env.ACTQL_RESULT_READ_COMMON_MODULE ??
  new URL('../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', import.meta.url).href);

const control = runtimeCore(raw).publicationControl;

test('Journal read funding preserves byte ceilings and exact decode amounts', () => {
  const calls = [];
  const cause = new Error('reservation failed');
  const funding = raw.clientBindNodeJournalReadFunding(
    (...args) => {calls.push(args); return args[0];},
    bytes => calls.push(['construction', bytes]),
    (...args) => {calls.push(['nested', ...args]); return false;},
    bytes => {
      calls.push(['body', bytes]);
      if (bytes === 1) throw cause;
    },
  );
  assert.equal(funding.submission('wire', 2, 3, 1, 4, 5), true);
  assert.equal(funding.run('wire', 2, 0xffff_ffff, 0x7fff_ffff, 4, 5), false);
  for (const [low, high] of [[0, 0x8000_0000], [1.5, 0], [0, 0x1_0000_0000]]) {
    assert.throws(() => funding.run('wire', 2, low, high, 4, 5),
      {name: 'TypeError', message: 'InvalidJournalWord64'});
  }
  assert.equal(funding.construction(2147483647n), true);
  assert.equal(funding.construction(2147483648n), false);
  assert.equal(funding.nested(2, 3, 4), false);
  assert.equal(funding.body(2147483647n), true);
  assert.equal(funding.body(2147483648n), false);
  assert.throws(() => funding.body(1n), error => error === cause);
  assert.deepEqual(calls, [
    [true, 'wire', 2, 4294967299n, 4, 5],
    [false, 'wire', 2, 9223372036854775807n, 4, 5],
    ['construction', 2147483647],
    ['nested', 2, 3, 4],
    ['body', 2147483647],
    ['body', 1],
  ]);
});

const memory = Object.freeze({retainedBytes: 4 * 1024 * 1024, executionBytes: 4 * 1024 * 1024});

function owner(requestMemory = memory) {
  const parents = [], calls = {begin: 0, prepare: 0, grow: 0, close: 0};
  const runtime = Object.freeze({...raw,
    clientProgramBeginRequestPreparation(...args) {
      calls.begin++;
      const result = Reflect.apply(raw.clientProgramBeginRequestPreparation, raw, args);
      if (runtimeIsOk(result)) parents.push(runtimeField(result, 0));
      return result;
    },
    clientProgramReserveRequestResultRead(...args) {
      calls.prepare++;
      return Reflect.apply(raw.clientProgramReserveRequestResultRead, raw, args);
    },
    clientProgramGrowRequestResultReadFrame(...args) {
      calls.grow++;
      return Reflect.apply(raw.clientProgramGrowRequestResultReadFrame, raw, args);
    },
    clientProgramAbortRequestPreparation(...args) {
      calls.close++;
      return Reflect.apply(raw.clientProgramAbortRequestPreparation, raw, args);
    },
  });
  const workspace = createLocalResultReadWorkspace({runtime, requestMemory, assertCurrent() {}});
  const reserved = parent => {
    const actual = raw.clientProgramRequestPreparationAccounting(parent);
    return [runtimeField(actual, 0), runtimeField(actual, 1)];
  };
  return {workspace, parents, calls, reserved};
}

const hash = text => createHash('sha256').update(text).digest('hex');

const rows = Array(1000).fill('{"value":7}');

const expected = '[' + Array(1000).fill('{"value":7}').join(',') + ']';

for (const [format, wire] of [
  ['json', expected], ['jsonl', '{"value":7}\n'.repeat(1000)], ['csv', '"value"\n' + '7\n'.repeat(1000)],
]) test(`actual READ parent batches ${format} with independent bytes/hash and stable outgoing aliases`, async () => {
  const o = owner(), f = createResultDeliveryFixture(access, control, {rows, maxBytes: 16384, format, readWorkspace: o.workspace});
  const retained = [], originals = [];
  const result = await f.deliver({async write(bytes) {
    retained.push(bytes); originals.push(Buffer.from(bytes));
    return {confirmedBytes: bytes.byteLength};
  }, async finish() {return {confirmed: true};}});
  assert.equal(Buffer.concat(retained).toString(), wire);
  assert.equal(result.sha256, hash(wire));
  assert.equal(result.byteCount, Buffer.byteLength(wire));
  retained.forEach((bytes, n) => assert.deepEqual(Buffer.from(bytes), originals[n]));
  // Independent authored geometry: JSON is header + three <=4096 row batches + tail;
  // JSONL is three row batches; CSV header + one row batch.
  assert.equal(retained.length, format === 'json' ? 5 : format === 'jsonl' ? 3 : 2);
  assert.equal(o.calls.begin, 1); assert.equal(o.calls.prepare, 1);
  assert.equal(o.calls.grow, 1, 'one physical-frame high-water; raw-row preflight is separate');
  assert.deepEqual(o.reserved(o.parents[0]), [0n, 0n]);
  assert.deepEqual(await o.workspace.closeAll(), {pending: false});
});

test('actual bounded writes carry start-only authorization through completion', async t => {
  const dir = await mkdtemp(join(tmpdir(), 'actql-read-batches-'));t.after(() => rm(dir, {recursive: true, force: true}));
  const accountConfig = join(dir, 'account.json');
  const configuration = outcome => sourceReadAccountConfiguration({connection: 'local-mock', resource: 'result/answer', outcome});
  await writeFile(accountConfig, configuration('allow'));
  const authorize = createLocalResultAuthorization({moon: raw, authorization: {accountConfig, siteKey: 'local-mock'},
    principalId: 'principal', namespaceId: 'namespace', authorityScopeCid: `sha256:${'a'.repeat(64)}`});
  const original = fs.openSync;let opens = 0;
  fs.openSync = function(path, ...args) {if (path === accountConfig) opens++;return Reflect.apply(original, this, [path, ...args]);};
  syncBuiltinESMExports();
  try {
    const o = owner(), f = createResultDeliveryFixture(access, control, {rows, maxBytes: 16384, authorize, readWorkspace: o.workspace});
    await f.deliver();
    assert.equal(f.state.chunks.length, 5);
    assert.equal(opens, 1);
    assert.deepEqual(o.reserved(o.parents[0]), [0n, 0n]);
    const revoked = owner();
    let callbacks = 0;
    const d = createResultDeliveryFixture(access, control, {rows, maxBytes: 16384, authorize, readWorkspace: revoked.workspace,
      async afterWrite() {if (++callbacks === 2) await writeFile(accountConfig, configuration('deny'));}});
    const delivered = await d.deliver();
    assert.equal(callbacks, 5);
    assert.equal(d.state.chunks.join(''), expected);
    assert.equal(d.state.finishes, 1);
    assert.equal(delivered.sha256, hash(expected));
    assert.equal(JSON.parse(d.state.record.wire).state, 'succeeded');
    assert.equal(opens, 2);
    await assert.rejects(d.deliver(), {code: 'ResultAccessDenied'});
    assert.equal(opens, 3);
    assert.equal(d.state.admissions, 1);
    assert.equal(callbacks, 5);
    for (const parent of revoked.parents) assert.deepEqual(revoked.reserved(parent), [0n, 0n]);
  } finally {fs.openSync = original;syncBuiltinESMExports();}
});

test('equal Result DATA has distinct concurrent READ parents and failed physical cleanup retains its original', async () => {
  const o = owner(), first = Object.freeze({result: 'same', attempt: 'one'}), second = Object.freeze({result: 'same', attempt: 'two'});
  const metadata = Object.freeze({rowCount: 1, payloadBytes: 1000, resultSchemaWire: '{"value":{"type":"integer","nullable":false}}', resultFields: ['value']});
  const limits = {maxWireBytes: 65536, maxNodes: 4096, maxDepth: 64}, frames = {maxRowBytes: 4096, maxFrameBytes: 4096, maxDepth: 32};
  o.workspace.begin(first);o.workspace.begin(second);
  o.workspace.prepare(first, metadata, limits, frames);o.workspace.prepare(second, metadata, limits, frames);
  assert.notEqual(o.parents[0], o.parents[1]);
  const a = o.reserved(o.parents[0]), b = o.reserved(o.parents[1]);
  assert(a[0] > 0n && b[0] > 0n && a[0] + b[0] > a[0]);
  o.workspace.close(first);
  assert.deepEqual(o.reserved(o.parents[0]), [0n, 0n]);assert.deepEqual(o.reserved(o.parents[1]), b);
  let pending = true, retries = 0;
  const failure = Object.assign(new Error('original failed FD'), {cleanupPending: true,
    cleanupHandle: Object.freeze({status: () => ({pending}), async retry() {retries++;return {pending};}})});
  o.workspace.close(second, failure);
  assert.deepEqual(o.reserved(o.parents[1]), b);
  assert.deepEqual(await o.workspace.closeAll(), {pending: true});assert.equal(retries, 1);
  pending = false;
  assert.deepEqual(await o.workspace.closeAll(), {pending: false});
  assert.deepEqual(o.reserved(o.parents[1]), [0n, 0n]);
  assert.equal(retries, 1, 'already acknowledged original cleanup is not repeated');
});

test('an execution refusal with no pending child returns the actual control Read', async () => {
  const o = owner(), request = Object.freeze({operation: 'resume-run'});
  o.workspace.begin(request);
  o.workspace.metadata(request, 4096);
  const primary = Object.assign(new Error('Original restore Work limit'), {code: 'MoonBitHostFailure'});
  const refusal = new CapturedRunExecutionError({failure: primary});
  assert.equal(refusal.primaryFailure, primary);
  assert.equal(refusal.cleanupPending, false);
  assert.equal(Object.getOwnPropertyDescriptor(refusal, 'cleanupHandle')?.value, undefined);
  o.workspace.close(request, refusal);
  assert.deepEqual(await o.workspace.closeAll(), {pending: false});
  assert.deepEqual(o.reserved(o.parents[0]), [0n, 0n]);
});

test('an execution refusal with missing required cleanup retains the actual control Read', async () => {
  const o = owner(), request = Object.freeze({operation: 'resume-run'});
  o.workspace.begin(request);
  o.workspace.metadata(request, 4096);
  const refusal = new CapturedRunExecutionError({failure: {cleanupPending: true}});
  o.workspace.close(request, refusal);
  assert.deepEqual(await o.workspace.closeAll(), {pending: true});
  assert(o.reserved(o.parents[0]).every(bytes => bytes > 0n));
});

test('actual READ capacity refusal precedes output without an unfunded fallback', async () => {
  const o = owner(Object.freeze({retainedBytes: 50000, executionBytes: 1024}));
  const f = createResultDeliveryFixture(access, control, {rows, maxBytes: 16384, readWorkspace: o.workspace});
  await assert.rejects(f.deliver());
  assert.deepEqual(f.state.chunks, []);assert.equal(f.state.finishes, 0);
  assert.equal(o.calls.prepare, 0, 'metadata construction refuses before row/serializer preparation');
  assert.deepEqual(o.reserved(o.parents[0]), [0n, 0n]);
});

for (const kind of ['partial', 'cancel']) test(`funded batch ${kind} keeps actual prefix and never issues success`, async () => {
  const o = owner(), f = createResultDeliveryFixture(access, control, {rows, maxBytes: 16384, readWorkspace: o.workspace});
  let writes = 0;const controller = new AbortController();
  await assert.rejects(f.deliver({async write(bytes) {
    writes++;
    if (writes === 2) {
      assert.equal(bytes.byteLength, 4091);
      if (kind === 'partial') throw Object.assign(new Error('original short sink write'), {
        deliveryProgress: {confirmedBytes: 3, exposure: 'unknown_additional', possibleUnconfirmedMaxBytes: 4088}});
      if (kind === 'cancel') controller.abort(new Error('original cancellation'));
    }
    return {confirmedBytes: bytes.byteLength};
  }, async finish() {assert.fail('failed/cancelled batch cannot finish');}}, controller.signal));
  assert.equal(writes, 2);
  const terminal = JSON.parse(f.state.record.wire);
  assert.equal(terminal.state, kind === 'cancel' ? 'cancelled' : 'failed');
  assert.equal(Object.hasOwn(terminal, 'result_delivery_receipt_cid'), false);
  if (kind === 'partial') {
    assert.equal(terminal.confirmed_byte_count, 4);
    assert.equal(terminal.exposure, 'unknown_additional');
    assert.equal(terminal.possible_unconfirmed_max_bytes, 4088);
  }
  assert.deepEqual(o.reserved(o.parents[0]), [0n, 0n]);
});

test('a funded read completes when its grant expires during a write', async () => {
  const o = owner();
  const f = createResultDeliveryFixture(access, control, {rows, maxBytes: 16384, readWorkspace: o.workspace,
    afterWrite(state) {
      if (state.chunks.length === 2) state.now = '2026-10-03T00:00:00.000Z';
    },
  });
  const delivered = await f.deliver();
  assert.equal(f.state.chunks.join(''), expected);
  assert.equal(f.state.finishes, 1);
  assert.equal(delivered.sha256, hash(expected));
  assert.equal(JSON.parse(f.state.record.wire).state, 'succeeded');
  assert.deepEqual(o.reserved(o.parents[0]), [0n, 0n]);
});

test('funded empty and oversized single-row output preserve original canonical bytes', async () => {
  for (const selected of [[], ['{"value":9007199254740991}', '{"value":7}']]) {
    const o = owner(), f = createResultDeliveryFixture(access, control, {rows: selected, readWorkspace: o.workspace,
      frameLimits: {maxRowBytes: 4096, maxDepth: 32, maxFrameBytes: 16}});
    const result = await f.deliver();
    const wire = '[' + selected.join(',') + ']';
    assert.equal(f.state.chunks.join(''), wire);assert.equal(result.sha256, hash(wire));
    assert.deepEqual(o.reserved(o.parents[0]), [0n, 0n]);
  }
});

test('record durability and original physical read cleanup both retain the SAME actual READ capacity', async () => {
  const {ResultDeliveryError} = await import('../host-common/result-delivery.mjs');
  const o = owner(), request = Object.freeze({result: 'same', attempt: 'original'});
  o.workspace.begin(request);
  o.workspace.prepare(request, {rowCount: 1, payloadBytes: 1000, resultSchemaWire: '{"value":{"type":"integer","nullable":false}}', resultFields: ['value']},
    {maxWireBytes: 65536, maxNodes: 4096, maxDepth: 64}, {maxRowBytes: 4096, maxFrameBytes: 4096, maxDepth: 32});
  const before = o.reserved(o.parents[0]);
  let recordPending = true, readerPending = true, records = 0, readers = 0;
  const physical = Object.assign(new Error('original FD close'), {cleanupPending: true,
    cleanupHandle: Object.freeze({status: () => ({pending: readerPending}), async retry() {readers++;return {pending: readerPending};}})});
  const failure = Object.assign(new ResultDeliveryError('ResultDeliveryFailed', physical), {cleanupPending: true,
    cleanupHandle: Object.freeze({status: () => ({pending: recordPending}), async retry() {records++;recordPending = false;return {pending: false};}})});
  o.workspace.close(request, failure);
  assert.deepEqual(await o.workspace.closeAll(), {pending: true});
  assert.equal(records, 1);assert.equal(readers, 1);
  assert.deepEqual(o.reserved(o.parents[0]), before, 'record ACK is not the original FD close ACK');
  assert.equal(failure.primaryFailure, physical);
  readerPending = false;
  assert.deepEqual(await o.workspace.closeAll(), {pending: false});
  assert.deepEqual(o.reserved(o.parents[0]), [0n, 0n]);
  assert.equal(records, 1);assert.equal(readers, 1);
});

test('failed original cleanup status observation never returns READ backing early', async () => {
  const o = owner(), request = Object.freeze({result: 'same', attempt: 'status-failure'});
  o.workspace.begin(request);
  let failed = true;
  const cause = Object.assign(new Error('original physical cleanup'), {cleanupPending: true,
    cleanupHandle: Object.freeze({status() {if (failed) throw new Error('original getter');return {pending: false};},
      async retry() {return {pending: true};}})});
  o.workspace.close(request, cause);
  const before = o.reserved(o.parents[0]);assert(before[0] > 0n);
  assert.deepEqual(await o.workspace.closeAll(), {pending: true});
  assert.deepEqual(o.reserved(o.parents[0]), before);
  failed = false;
  assert.deepEqual(await o.workspace.closeAll(), {pending: false});
  assert.deepEqual(o.reserved(o.parents[0]), [0n, 0n]);
});

test('actual READ serializer accepts a row beyond legacy one MiB under the same selected parent', async () => {
  const row = '{"value":"' + 'x'.repeat(1048600) + '"}';
  const o = owner(Object.freeze({retainedBytes: 536870912, executionBytes: 536870912}));
  const f = createResultDeliveryFixture(access, control, {rows: [row],
    resultSchemaWire: '{"value":{"nullable":false,"type":"string"}}',
    deliveryLimits: {maxWireBytes: 8 * 1024 * 1024, maxNodes: 4096, maxDepth: 64},
    frameLimits: {maxRowBytes: row.length, maxDepth: 64, maxFrameBytes: 65536},
    maxBytes: 8 * 1024 * 1024, readWorkspace: o.workspace});
  const result = await f.deliver();
  assert.equal(f.state.chunks.join(''), '[' + row + ']');
  assert.equal(result.sha256, hash('[' + row + ']'));
  assert.deepEqual(o.reserved(o.parents[0]), [0n, 0n]);
  assert.deepEqual(await o.workspace.closeAll(), {pending: false});
});

test('actual in-process Result decoder uses the SAME selected row policy beyond legacy one MiB', async () => {
  const {authorizedLocalResultFrames} = await import('./in-process-result.mjs');
  const {localResourceResultReadLimits} = await import('./installed-host-policy.mjs');
  const selected = Object.freeze({retainedBytes: 536870912, executionBytes: 536870912});
  const policy = localResourceResultReadLimits(raw, selected);
  const text = 'x'.repeat(1048600), row = JSON.stringify({value: text});
  const o = owner(selected), f = createResultDeliveryFixture(access, control, {rows: [row],
    resultSchemaWire: '{"value":{"nullable":false,"type":"string"}}',
    deliveryLimits: {maxWireBytes: Math.min(2147483647, policy.maxReadWireBytes),
      maxNodes: policy.maxRowWireBytes, maxDepth: 64},
    frameLimits: {maxRowBytes: policy.maxRowWireBytes, maxDepth: 64, maxFrameBytes: 65536},
    maxBytes: policy.maxReadWireBytes, readWorkspace: o.workspace});
  const received = [];
  for await (const frame of authorizedLocalResultFrames(bindNodeResultDelivery(f.service), {
    indexKey: {namespaceId: 'namespace', authorityScopeCid: `sha256:${'a'.repeat(64)}`,
      runDefinitionCid: `sha256:${'9'.repeat(64)}`}, principalId: 'principal',
    purpose: 'download', resultName: 'answer', attemptId: 'same-logical-attempt',
  }, undefined, {maxRowBytes: policy.maxRowWireBytes}).frames) received.push(frame);
  assert.deepEqual(received.map(frame => frame.value), [{value: text}]);
  assert.equal(received[0].byteLength, Buffer.byteLength(row));
  assert.deepEqual(o.reserved(o.parents[0]), [0n, 0n]);
  assert.deepEqual(await o.workspace.closeAll(), {pending: false});
});
