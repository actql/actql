import assert from 'node:assert/strict';
import './installed-host-fenced-close.test.mjs';
import test from 'node:test';
import fsPromises, {mkdir, mkdtemp, rm} from 'node:fs/promises';
import {syncBuiltinESMExports} from 'node:module';
import {createServer} from 'node:http';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {createHash} from 'node:crypto';
import {loadInstalledNodeHostAbi} from '../../packages/local-node/shared-local-host.mjs';
import {retainInstalledHostInitializationFailure} from './installed-host-cleanup.mjs';
import {openPhysicalPublication} from '../store-local/fixtures/physical-store.fixture.mjs';
import {interceptContentDirectorySync} from '../store-local/fixtures/publication-sync.fixture.mjs';

test('initialization does not discard an unresolved primary cleanup owner',
  async () => {
    let closed = 0;
    const primary = Object.assign(new Error('PendingInitialization'),
      {cleanupPending: true});
    const failure = await retainInstalledHostInitializationFailure(primary,
      {journal: {close() { closed++; }}});
    assert.equal(failure.cleanupPending, true);
    assert.equal(closed, 0);
    await failure.cleanupHandle.retry();
    assert.equal(closed, 0);
    assert.equal(failure.cleanupPending, true);
  });

test('initialization keeps its primary error and retries independent closes',
  async () => {
    const primary = new Error('InitializationFailure');
    const journalFailure = new Error('JournalCloseFailure');
    const storeFailure = new Error('StoreCloseFailure');
    let retry = false;
    const calls = [];
    const failure = await retainInstalledHostInitializationFailure(primary, {
      journal: {close() {
        calls.push('journal');
        if (!retry) throw journalFailure;
      }},
      store: {async close() {
        calls.push('store');
        if (!retry) throw storeFailure;
      }},
    });
    assert.equal(failure.cause, primary);
    assert.equal(failure.primaryFailure, primary);
    assert.deepEqual(calls, ['journal', 'store']);
    assert.deepEqual(failure.cleanupErrors.map(item => item.error),
      [journalFailure, storeFailure]);
    assert.equal(failure.cleanupPending, true);
    retry = true;
    assert.equal((await failure.cleanupHandle.retry()).pending, false);
    assert.equal(failure.cleanupPending, false);
    await failure.cleanupHandle.retry();
    assert.deepEqual(calls, ['journal', 'store', 'journal', 'store']);
  });

test('initialization retains journals and Store until active owners settle',
  async () => {
    const calls = [];
    let stopped = false;
    let drained = false;
    const failure = await retainInstalledHostInitializationFailure(
      new Error('CheckpointStartFailure'), {
        checkpoints: {
          async stop() {
            calls.push('stop');
            if (!stopped) throw new Error('StopPending');
          },
          async close() { calls.push('checkpoints'); },
        },
        dispatchOwner: {async drain() {
          calls.push('drain');
          if (!drained) throw new Error('DispatchCleanupPending');
        }},
        journal: {close() { calls.push('journal'); }},
        store: {async close() { calls.push('store'); }},
      });
    assert.deepEqual(calls, ['stop']);
    stopped = true;
    await failure.cleanupHandle.retry();
    assert.deepEqual(calls, ['stop', 'stop', 'drain']);
    assert.equal(failure.cleanupPending, true);
    drained = true;
    const first = failure.cleanupHandle.retry();
    const second = failure.cleanupHandle.retry();
    assert.equal(first, second);
    await Promise.all([first, second]);
    assert.deepEqual(calls,
      ['stop', 'stop', 'drain', 'drain', 'checkpoints', 'journal', 'store']);
    assert.equal(failure.cleanupPending, false);
  });

test('Source and Effect initialization cleanup retain independent owners',
  async () => {
    const primary = new Error('EffectInstallationFailed');
    let retry = false;
    const calls = [];
    const failure = await retainInstalledHostInitializationFailure(primary, {
      sourceProfile: {close() {
        calls.push('source');
        if (!retry) throw new Error('SourceCloseFailed');
      }},
      installedEffect: {close() {
        calls.push('effect');
        if (!retry) throw new Error('EffectCloseFailed');
      }},
    });
    assert.equal(failure.primaryFailure, primary);
    assert.deepEqual(calls, ['source', 'effect']);
    assert.deepEqual(failure.cleanupHandle.status().owners,
      ['source-profile', 'effect-profile']);
    retry = true;
    assert.equal((await failure.cleanupHandle.retry()).pending, false);
    assert.deepEqual(calls, ['source', 'effect', 'source', 'effect']);
  });

test('first Remote Host close joins the original post-EOF Request and Store FD',
  {timeout: 10000}, async t => {
    const latch = () => {
      let resolve;
      const promise = new Promise(done => { resolve = done; });
      return {promise, resolve};
    };
    const readEntered = latch(), allowRead = latch();
    const originalOpen = fsPromises.open;
    let store, server, reader, readFlight, handled, closing, lifetime;
    let storeCloses = 0, finishes = 0, fdAtStoreClose;
    const root = fileURLToPath(new URL('../../_build/host-init/', import.meta.url));
    await mkdir(root, {recursive: true});
    const directory = await mkdtemp(join(root, 'http-eof-close-'));
    t.after(async () => {
      allowRead.resolve();
      await Promise.allSettled([readFlight, handled, closing]);
      fsPromises.open = originalOpen;
      syncBuiltinESMExports();
      if (store !== undefined) await store.close();
      if (server !== undefined) {
        server.closeAllConnections();
        await new Promise(resolve => server.close(resolve));
      }
      await rm(directory, {recursive: true, force: true});
    });
    const configuration = {directory, namespace: 'content', capacityBytes: 1024 * 1024,
      maxObjectBytes: 65536, maxObjects: 100};
    store = await openPhysicalPublication(configuration);
    const wire = '{"answer":{"nullable":false,"type":"string"}}';
    const identity = 'sha256:' + createHash('sha256').update(wire).digest('hex');
    const holding = `sha256:${'c'.repeat(64)}`;
    const bytes = Buffer.from(wire);
    const writer = store.content.createPreparedObjectWriter(bytes.byteLength);
    await writer.append(bytes);
    const prepared = await writer.seal(identity);
    await store.content.commitPhysicalHolding({version: 'actql-local-physical-holding/0.1',
      namespace: 'content', holding_cid: holding, manifest_cid: identity,
      objects: [{cid: prepared.cid, byte_count: prepared.bytes}]}, [prepared.prepared]);
    const selected = join(directory, 'publication', 'objects', prepared.cid.slice(7));
    fsPromises.open = async function(path, ...args) {
      const handle = await Reflect.apply(originalOpen, this, [path, ...args]);
      if (path === selected && reader === undefined) {
        reader = handle;
        const stat = handle.stat;
        handle.stat = async function(...args) {
          readEntered.resolve();
          await allowRead.promise;
          return Reflect.apply(stat, this, args);
        };
      }
      return handle;
    };
    syncBuiltinESMExports();

    const {bindRemoteHttpTransport, createClientHttpHandler} = await import('./client-http.mjs');
    const {host: runtime} = await loadInstalledNodeHostAbi();
    const handler = createClientHttpHandler({
      authenticate: () => 'owner', loopbackHttp: true,
      authorizeConnection: () => true,
      async deliverResult(_request, sink) {
        await sink.write(Buffer.from('{"value":1}\n'));
        await sink.finish();
      },
      prepareRequest(operation, original) {
        assert.equal(operation, 'read');
        lifetime = Object.freeze({body: original,
          bindRequest(request) { assert.deepEqual(request.indexKey, original.ref); },
          beforeReply() {},
          async finish(terminal) {
            assert.equal(this, lifetime);
            assert.equal(terminal, 'returned');
            finishes++;
            const chunks = [];
            readFlight = store.content.consumePhysicalHolding(holding, 0, chunk => chunks.push(Buffer.from(chunk)));
            await readFlight;
            assert.equal(Buffer.concat(chunks).toString(), wire);
          },
        });
        return lifetime;
      },
    });
    const host = bindRemoteHttpTransport(runtime, handler, () => {
      storeCloses++;
      fdAtStoreClose = reader.fd;
      return store.close();
    });
    server = createServer((request, response) => {
      const handling = host.handler(request, response);
      handled ??= handling;
      handling.catch(() => {});
    });
    await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
    const ref = {namespaceId: 'namespace', authorityScopeCid: `sha256:${'a'.repeat(64)}`,
      runDefinitionCid: `sha256:${'b'.repeat(64)}`};
    const response = await fetch(`http://127.0.0.1:${server.address().port}/actql/client/0.1/read`, {
      method: 'POST', headers: {'content-type': 'application/json'},
      body: JSON.stringify({connection: {mode: 'remote', owner: 'remote', runners: [], consentRefs: []},
        ref, resultName: 'answer', format: 'jsonl', attemptId: 'post-eof-original'}),
      signal: AbortSignal.timeout(3000),
    });
    assert.equal(response.status, 200);
    assert.equal(await response.text(), '{"value":1}\n\x1e');
    await readEntered.promise;
    assert(reader.fd >= 0, 'the original Request still holds its real Store FD after HTTP EOF');
    closing = host.close();
    assert.strictEqual(host.close(), closing);
    const late = await fetch(`http://127.0.0.1:${server.address().port}/actql/client/0.1/read`,
      {signal: AbortSignal.timeout(3000)});
    assert.equal(late.status, 503);
    assert.deepEqual(await late.json(), {code: 'ClientHostClosing'});
    assert.equal(storeCloses, 0);
    assert.equal(finishes, 1);
    assert(reader.fd >= 0);
    allowRead.resolve();
    await handled;
    assert.equal(await closing, true);
    assert.equal(finishes, 1);
    assert.equal(storeCloses, 1, 'the first Host close succeeds without cleanup retry');
    assert.equal(fdAtStoreClose, -1, 'the original FD closes before Store retirement');
    await assert.rejects(store.raw.capturedContent(), {code: 'PublicationStoreClosed'});
    store = undefined;
    const reopened = await openPhysicalPublication(configuration, 'existing');
    try {
      const reread = [];
      await reopened.content.consumePhysicalHolding(holding, 0, chunk => reread.push(Buffer.from(chunk)));
      assert.deepEqual(Buffer.concat(reread), bytes);
    } finally {
      await reopened.close();
    }
  });

test('real Store deletion owner completes before Host close retry',
  async t => {
    const root = fileURLToPath(new URL('../../_build/host-init/',
      import.meta.url));
    await mkdir(root, {recursive: true});
    const directory = await mkdtemp(join(root, 'store-deletion-'));
    const schemaWire = '{"answer":{"nullable":false,"type":"string"}}';
    const schemaCid = `sha256:${createHash('sha256')
      .update(schemaWire).digest('hex')}`;
    const configuration = {
      directory,
      capacityBytes: 1024 * 1024,
      maxObjectBytes: 64 * 1024,
      maxObjects: 100
    };
    let failDeletionSync = false;
    const store = await openPhysicalPublication(configuration);
    interceptContentDirectorySync(t, directory, 'objects', async sync => {
      if (failDeletionSync) {
        failDeletionSync = false;
        throw Object.assign(new Error('injected deletion sync failure'), {code: 'EIO'});
      }
      await sync();
    });
    let schema;
    let reopened;
    t.after(async () => {
      await reopened?.close().catch(() => {});
      await schema?.prepared.retry().catch(() => {});
      await store.close().catch(() => {});
      await rm(directory, {recursive: true, force: true});
    });
    const bytes = Buffer.from(schemaWire);
    const writer = store.content.createPreparedObjectWriter(bytes.byteLength);
    await writer.append(bytes);
    schema = await writer.seal(schemaCid);
    failDeletionSync = true;
    await assert.rejects(schema.prepared.release(), {code: 'EIO'});
    assert.equal(schema.prepared.status().pending, true);
    assert.equal(store.raw.usage().objects, 1n);

    const {host: runtime} = await loadInstalledNodeHostAbi();
    const owner = runtime.clientValuesHostOpenRequests();
    const close = () => runtime.clientValuesHostCloseRequests(owner, store.close);
    for (let attempt = 0; attempt < 2; attempt++) {
      const pending = close();
      assert.strictEqual(close(), pending);
      await assert.rejects(pending, {code: 'PublicationStoreCleanupPending'});
      assert.equal(schema.prepared.status().pending, true);
      assert.equal(store.raw.usage().objects, 1n);
    }
    await assert.rejects(store.raw.close(), {code: 'PublicationStoreCleanupPending'});
    assert.equal((await schema.prepared.retry()).pending, false);
    assert.equal(store.raw.usage().objects, 0n);
    assert.equal(await close(), true);
    await assert.rejects(store.raw.capturedContent(), {code: 'PublicationStoreClosed'});
    reopened = await openPhysicalPublication(configuration, 'existing');
    assert.deepEqual(reopened.raw.usage(), {objects: 0n, bytes: 0n});
  });
