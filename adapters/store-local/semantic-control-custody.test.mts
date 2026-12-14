import assert from 'node:assert/strict';
import {createHash, type BinaryLike} from 'node:crypto';
import {EventEmitter} from 'node:events';
import fs, {mkdtemp, readFile, rm, type FileHandle} from 'node:fs/promises';
import {syncBuiltinESMExports} from 'node:module';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {Readable} from 'node:stream';
import {inspect} from 'node:util';
import test, {type TestContext} from 'node:test';
import type {IncomingMessage, ServerResponse} from 'node:http';
import {installResultAccessAuthority, installResultDescription} from '../host-common/result-access.mjs';
import {createNodeInProcessClientHost} from '../host-node/in-process-client.mjs';
import {createClientHttpHandler} from '../host-node/client-http.mjs';
import {createInstalledHostShutdown} from '../host-node/installed-host-cleanup.mjs';
import {fundedClientPreparation} from '../host-node/funded-client-preparation.fixture.mjs';
import {connectInProcess} from '../../packages/sdk/host-port.mjs';
import {openCombinedWorkspaceContent} from '../host-node/fixtures/workspace-combined-content-store.fixture.mjs';

type DescriptionOptions = Parameters<typeof installResultDescription>[0];
type HostOptions = Parameters<typeof createNodeInProcessClientHost>[0];
type HttpOptions = Parameters<typeof createClientHttpHandler>[0];
type RetainedFd = {handle: FileHandle; close: FileHandle['close']; attempts: number; stats: number; streams: number};
type CloseError = Error & {code?: string; cause?: unknown; cleanupHandle?: {retry?: unknown}};
const cid = (digit: string) => `sha256:${digit.repeat(64)}`;
const ref = {namespaceId: 'namespace-a', authorityScopeCid: cid('a'), runDefinitionCid: cid('b')};
const profile = {version: 'actql-client-host/0.1', mode: 'local', owner: 'local',
  durability: 'volatile', scopeRef: 'local-principal', capabilities: [], limits: {
    maxReadWireBytes: 4096, maxRowWireBytes: 1024, maxRowRetainedValueBytes: 1024,
    maxRetainedValueBytes: 4096, maxRows: 10, maxBatchRows: 10, maxBatchRetainedValueBytes: 2048}} as const;
const request = {connection: {mode: 'local', owner: 'local', consentRefs: [], runners: []}, ref, resultName: 'answer',
  format: 'jsonl', attemptId: 'metadata', maxWireBytes: 4096, maxNodes: 1000, maxDepth: 32};

// Actual Store and OS FileHandles, existing public SDK/ingress and shutdown.
// Contract/Result controls and the committed-index lookup are independent
// doubles: the first real semantic read fails before any projected Result.
async function fixture(t: TestContext, {failures = 1, primary, holdClose = false}:
  {failures?: number; primary?: Error; holdClose?: boolean} = {}) {
  const directory = await mkdtemp(join(tmpdir(), 'actql-semantic-control-custody-'));
  const digest = (value: BinaryLike) => `sha256:${createHash('sha256').update(value).digest('hex')}`;
  const store = await openCombinedWorkspaceContent({directory,
    capacityBytes: 1024 * 1024, maxObjectBytes: 4096, maxObjects: 16,
    maxContractNodes: 4096, maxContractDepth: 64});
  const originals = ['retention_contract', 'metadata_retention_policy', 'clock_contract', 'data_policy']
    .map(kind => {
      const wire = JSON.stringify({original: kind});
      return {kind, cid: digest(wire), wire};
    });
  for (const original of originals) await store.putSemantic(original.wire, original.cid);
  const read = () => store.confirmModelRawCaptureOriginals(originals, store.storeAuthorityCid);
  const path = join(directory, 'publication', 'contracts', originals[0].cid.slice(7) + '.json');
  const originalBytes = await readFile(path);
  const originalOpen = fs.open;
  const records: RetainedFd[] = [];
  const closeEntered = Promise.withResolvers<void>(), proceed = Promise.withResolvers<void>();
  if (!holdClose) proceed.resolve();
  let passed = false, allowClose = false, reads = 0, failureFacts: {wrapped: boolean; originalCause: boolean; hasCleanup: boolean} | undefined;
  const secret = 'private-semantic-close-secret';
  const closeFailure = Object.assign(new Error(secret), {code: 'EIO'});
  fs.open = async (...args) => {
    const handle = await originalOpen(...args);
    if (args[0] !== path) return handle;
    const record = {handle, close: handle.close, attempts: 0, stats: 0, streams: 0};
    records.push(record);
    // The stream keeps its real FileHandle. Only the Store's close is faulted.
    return Object.create(handle, {
      stat: {value: (...statArgs: unknown[]) => {
        record.stats++;
        if (primary !== undefined) return Promise.reject(primary);
        return Reflect.apply(handle.stat, handle, statArgs);
      }},
      createReadStream: {value: (options: Parameters<FileHandle['createReadStream']>[0]) => {
        record.streams++;
        return handle.createReadStream(options);
      }},
      close: {value: () => {
        record.attempts++;
        if (!allowClose && record.attempts <= failures) return Promise.reject(closeFailure);
        closeEntered.resolve();
        return proceed.promise.then(() => Reflect.apply(record.close, handle, []));
      }},
    }) as FileHandle;
  };
  syncBuiltinESMExports();
  t.after(() => {fs.open = originalOpen; syncBuiltinESMExports();});
  // The first real metadata read fails. No later Result or clock grant can be issued.
  function unreachable(): never { return assert.fail('Result observation reached after failed metadata read'); }
  const control = Object.fromEntries(['describeCommittedResult', 'resultMetadataRetentionState',
    'issueManifestReadGrant', 'manifestReadGrantAllowsBytes', 'manifestReadGrantValidAt']
    .map(name => [name, unreachable]));
  const authority = installResultAccessAuthority({authorizeResultReadRequest() {}, admitResultRead() {},
    authorizeResultRead() {}, authorizeResultDescription: () => true, admitResultDescription() {}} as unknown as Parameters<typeof installResultAccessAuthority>[0]);
  const describeResult = installResultDescription({
    store: {
      async read(request) {
        assert.deepEqual(request.indexKey, ref);
        reads++;
        try { await read(); }
        catch (error) {
          // Observe booleans only; never retain an Error to rescue the caller.
          failureFacts = {wrapped: error !== primary, originalCause: (error as CloseError).cause === primary,
            hasCleanup: typeof (error as CloseError).cleanupHandle?.retry === 'function'};
          throw error;
        }
        return unreachable();
      },
      consume: unreachable,
      current: unreachable,
    },
    control: control as unknown as DescriptionOptions['control'],
    authority, now: () => '2026-10-15T00:00:00.000Z', sampleClock: unreachable,
    limits: {maxWireBytes: 4096, maxNodes: 1000, maxDepth: 32},
  });
  const operations = {authenticate: () => 'local-principal', authorizeConnection: () => true,
    negotiate: () => profile, attach: () => ({ref, durability: 'volatile', revision: 1}),
    describeResult, maxRowBytes: 1024};
  const ingress = createNodeInProcessClientHost(operations as HostOptions);
  const shutdown = createInstalledHostShutdown({stop() {}, drain() {}, retire() {}, checkpoint(): undefined {},
    journal() {}, source() {}, effect() {}, store: () => store.close()});
  const client = await connectInProcess({mode: 'local', owner: 'local'},
    {perform: ingress.perform, close: (() => shutdown.close()) as unknown as NonNullable<Parameters<typeof connectInProcess>[1]>['close']});
  t.after(async () => {
    proceed.resolve(); allowClose = true;
    // Failure fixtures preserve bytes; physical safety teardown uses the same
    // Store. No test-only read Error is retained to rescue the public caller.
    try { await client.close(); } catch {}
    for (const record of records) if (record.handle.fd >= 0) await Reflect.apply(record!.close, record.handle, []);
    if (passed) await rm(directory, {recursive: true});
    else t.diagnostic(`Preserved control-read custody failure: ${directory}`);
  });
  return {store, client, ingress, operations, records, shutdown, closeEntered, proceed, path, originalBytes, read,
    reads: () => reads, failureFacts: () => failureFacts, secret, pass() { passed = true; }};
}

async function refused(f: Awaited<ReturnType<typeof fixture>>) {
  const run = await f.client.attach(ref);
  await assert.rejects(run.result('answer').describe(), error => {
    assert.equal((error as CloseError).code, 'ClientHostFailure');
    assert.equal((error as CloseError).cause, undefined); assert.equal((error as CloseError).cleanupHandle, undefined);
    assert.doesNotMatch(inspect(error, {showHidden: true, depth: 8}), /private-semantic-/u);
    return true;
  });
}

test('redacted control-read failure remains on the same Store and Client.close drains only its original FD', async t => {
  const f = await fixture(t, {holdClose: true});
  await refused(f);
  const before = f.records.map(r => ({stats: r.stats, streams: r.streams}));
  const one = f.client.close(), two = f.client.close();
  assert.strictEqual(one, two);
  await f.closeEntered.promise;
  assert.equal(f.store.status().closed, false);
  await assert.rejects(f.read(), {code: 'PublicationStoreOwnershipLost'});
  f.proceed.resolve();
  await one;
  assert.equal(f.records.length, 1); assert.equal(f.records[0].handle.fd, -1);
  assert.equal(f.records[0].attempts, 2);
  assert.deepEqual(f.records.map(r => ({stats: r.stats, streams: r.streams})), before);
  assert.equal(f.reads(), 1); assert.equal(f.store.status().closed, true);
  await f.client.close(); assert.equal(f.records[0].attempts, 2);
  assert.deepEqual(await readFile(f.path), f.originalBytes);
  f.pass();
});

test('failed shutdown retains the private semantic FD for single-flight close-only retry', async t => {
  const f = await fixture(t, {failures: 2});
  await refused(f);
  await assert.rejects(f.client.close(), {code: 'ClientCleanupPending'});
  assert.equal(f.store.status().closed, false); assert(f.records[0].handle.fd >= 0);
  const first = f.client.close(); assert.strictEqual(first, f.client.close());
  await first; assert.equal(f.records[0].attempts, 3);
  assert.equal(f.records[0].handle.fd, -1); assert.equal(f.reads(), 1);
  f.pass();
});

test('frozen control-read primary stays private through Host cleanup', async t => {
  const f = await fixture(t, {primary: Object.freeze(new Error('private-semantic-primary-secret'))});
  await refused(f);
  assert.equal(f.records[0].streams, 0);
  await f.client.close(); assert.equal(f.records[0].handle.fd, -1);
  assert.equal(f.records[0].attempts, 2); assert.equal(f.reads(), 1);
  f.pass();
});

test('two redacted control reads retain their own original FDs in the same Store lifetime', async t => {
  const f = await fixture(t);
  await refused(f); await refused(f);
  assert.equal(f.records.length, 2);
  await f.client.close();
  assert.deepEqual(f.records.map(r => [r.handle.fd, r.attempts]), [[-1, 2], [-1, 2]]);
  assert.equal(f.reads(), 2);
  f.pass();
});

test('HTTP code redaction leaves the original semantic close duty on the same Store shutdown', async t => {
  const f = await fixture(t);
  let status!: number, body!: string;
  const requestStream = Readable.from([Buffer.from(JSON.stringify(request))]);
  Object.assign(requestStream, {method: 'POST', url: '/actql/client/0.1/result-describe',
    headers: {'content-type': 'application/json'}});
  const response = Object.assign(new EventEmitter(), {headersSent: false,
    writeHead(code: number) {status = code;}, end(value: string) {body = value;}});
  const moon = await import('../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js');
  const wire = await readFile(new URL('../../spec/local-check-environment.json', import.meta.url), 'utf8');
  const environment = moon.clientProgramCheckEnvironment(wire.trimEnd(),
    JSON.parse(wire).evidence_bundle_cid, false, false, true, true, false, false, false);
  assert.ok(environment);
  const {prepareRequest} = await fundedClientPreparation(t, {moon: moon as unknown as Parameters<typeof fundedClientPreparation>[1]['moon'], environment, http: true});
  await createClientHttpHandler({...f.operations, prepareRequest} as HttpOptions)(
    requestStream as unknown as IncomingMessage, response as unknown as ServerResponse);
  assert.equal(status, 500); assert.deepEqual(JSON.parse(body), {code: 'ClientHostFailure'});
  assert.doesNotMatch(body, new RegExp(f.secret));
  await f.shutdown.close();
  assert.equal(f.records[0].handle.fd, -1); assert.equal(f.records[0].attempts, 2);
  assert.equal(f.reads(), 1); f.pass();
});

// No Proxy/plugin defense: an ordinary extensible Error has one pre-existing
// readonly field. Its private duty must be owned before outward decoration.
test('readonly primary cleanup property cannot orphan the original control-read FD', async t => {
  const primary = new Error('private-semantic-primary-secret');
  const original = new Error('private-semantic-original-cleanup-secret');
  Object.defineProperty(primary, 'cleanupError', {value: original, writable: false});
  const keys = Reflect.ownKeys(primary);
  const f = await fixture(t, {primary});
  await refused(f);
  assert.equal((primary as Error & {cleanupError?: unknown}).cleanupError, original);
  assert.deepEqual(Reflect.ownKeys(primary), keys);
  assert.deepEqual(f.failureFacts(), {wrapped: true, originalCause: true, hasCleanup: true});
  await f.client.close();
  assert.equal(f.records[0].handle.fd, -1); assert.equal(f.records[0].attempts, 2);
  assert.equal(f.reads(), 1); assert.equal(f.store.status().closed, true);
  f.pass();
});
