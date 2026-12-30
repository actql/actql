import {publicClientErrorReply} from './client-error-reply.mjs';
import {ClientError} from '../../packages/sdk/index.mjs';
import './deferred-ingress-original-snapshot.test.mjs';
import assert from 'node:assert/strict';
import test from 'node:test';
import {generateKeyPairSync, sign} from 'node:crypto';
import {existsSync} from 'node:fs';
import {mkdtemp, open, rmdir, unlink, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {inspect} from 'node:util';
import {setImmediate} from 'node:timers/promises';
import {connectInProcess} from '../../packages/sdk/host-port.mjs';
import {authorizedLocalResultFrames} from './in-process-result.mjs';

const cid = digit => `sha256:${digit.repeat(64)}`;
const ref = {namespaceId: 'namespace-a', authorityScopeCid: cid('a'),
  runDefinitionCid: cid('b')};
const profile = {version: 'actql-client-host/0.1', mode: 'local',
  owner: 'local', durability: 'volatile', scopeRef: 'local-principal',
  capabilities: [], limits: {maxReadWireBytes: 4096,
    maxRowWireBytes: 1024, maxRowRetainedValueBytes: 1024,
    maxRetainedValueBytes: 4096, maxRows: 10, maxBatchRows: 10,
    maxBatchRetainedValueBytes: 2048}};

async function local(t, perform) {
  const client = await connectInProcess({mode: 'local', owner: 'local'}, {
    async perform(operation, body, signal) {
      if (operation === 'connect') return profile;
      return perform(operation, body, signal);
    },
  });
  t.after(() => client.close());
  return client;
}

test('Local public ingress excludes private handler causes and stacks', async t => {
  const privateFailure = Object.assign(new Error('private-handler-secret'), {
    code: 'PrivateStorageFailure', cause: new Error('private-handler-secret'),
    stack: 'private-handler-secret', sourceLocator: 'connector://private-handler-secret',
  });
  const client = await local(t, () => {
    const reply = publicClientErrorReply(privateFailure);
    assert.deepEqual(reply, {code: 'ClientHostFailure', status: 500});
    const {code, status} = reply;
    throw new ClientError(code, {status});
  });
  let failure;
  try { await client.attach(ref); }
  catch (error) { failure = error; }
  assert.equal(failure?.code, 'ClientHostFailure');
  assert.equal(failure.cause, undefined, '[check-mutation:local-disclosure]');
  assert.doesNotMatch(failure.stack ?? '', /private-handler-secret/u);
  assert.doesNotMatch(inspect(failure, {showHidden: true, depth: 8}), /private-handler-secret/u);
});

test('the SDK rejects a denied attach and a reply for a different Run', async t => {
  const client = await local(t, (operation, body) => {
    assert.equal(operation, 'attach');
    if (body.ref.namespaceId !== ref.namespaceId) throw new ClientError('ClientConnectionDenied', {status: 403});
    return {ref: {...ref, runDefinitionCid: cid('c')}, durability: 'volatile', revision: 1};
  });
  await assert.rejects(client.attach({...ref, namespaceId: 'namespace-b'}), {code: 'ClientConnectionDenied'});
  await assert.rejects(client.attach(ref), {code: 'ForeignHostAdmission'});
});

test('Checkpoint listing does not grant review access', async t => {
  const calls = [];
  const client = await local(t, operation => {
    calls.push(operation);
    if (operation === 'checkpoints') return {items: []};
    throw new ClientError('CheckpointReviewDenied', {status: 403});
  });
  assert.deepEqual(await client.checkpoints(), {items: []});
  await assert.rejects(client.reviewCheckpoint(cid('c')), {code: 'CheckpointReviewDenied'});
  assert.deepEqual(calls, ['checkpoints', 'checkpoint-review']);
});

async function localDelivery(t, {signal, maxRowBytes = 1024,
  readFailure, terminalFailure} = {}) {
  const parentDirectory = await mkdtemp(join(tmpdir(), 'actql-local-read-'));
  const path = join(parentDirectory, 'original-result.jsonl');
  const rows = [7, 8, 9, 10].map(value => JSON.stringify({value}));
  const payload = Buffer.from(rows.join('\n'));
  await writeFile(path, payload, {flag: 'wx', mode: 0o600});
  let iterator;
  let activeReaders = 0;
  const physical = {status: () => ({
    activeReaders, reservedReadBufferBytes: activeReaders * payload.byteLength,
  })};
  const body = {
    available: () => existsSync(path),
    async consume(accept) {
      const descriptor = await open(path, 'r');
      activeReaders++;
      try { await accept(await descriptor.readFile()); }
      finally {
        await descriptor.close();
        activeReaders--;
      }
    },
  };
  t.after(async () => {
    await iterator?.return();
    assert.equal(activeReaders, 0);
    await unlink(path);
    await rmdir(parentDirectory);
  });
  let reached;
  const backpressured = new Promise(resolve => { reached = resolve; });
  let terminal;
  const settled = new Promise(resolve => { terminal = resolve; });
  let starts = 0;
  const frames = signal => authorizedLocalResultFrames(async (_, sink, current) => {
    current.throwIfAborted();
    starts++;
    try {
      await body.consume(async bytes => {
        let count = 0;
        for (const row of new TextDecoder().decode(bytes).split('\n')) {
          if (++count === 3) reached();
          await sink.write(Buffer.from(row + '\n'));
          if (readFailure) throw readFailure;
        }
      });
      await sink.finish();
      if (terminalFailure) throw terminalFailure;
    } finally { terminal(); }
  }, {}, signal, {maxRowBytes});
  iterator = frames(signal).frames[Symbol.asyncIterator]();
  const port = {async perform(operation, request, signal) {
    if (operation === 'connect') return profile;
    if (operation === 'attach') return {ref: request.ref, durability: 'volatile', revision: 1};
    assert.equal(operation, 'read');
    return frames(signal);
  }};
  return {port, starts: () => starts, body, physical, iterator, backpressured, settled};
}

async function within(promise) {
  let timer;
  try {
    return await Promise.race([promise, new Promise((_, reject) => {
      timer = setTimeout(() => reject(new Error('LocalDeliveryDidNotSettle')),
        5000);
    })]);
  } finally { clearTimeout(timer); }
}

test('aborting a paused Local read releases backpressured physical capacity',
  async t => {
    const controller = new AbortController();
    const f = await localDelivery(t, {signal: controller.signal});
    assert.deepEqual((await f.iterator.next()).value.value, {value: 7});
    await f.backpressured;
    await setImmediate();
    assert.equal(f.physical.status().activeReaders, 1);
    assert.ok(f.physical.status().reservedReadBufferBytes > 0);
    const reason = new Error('ReadCancelled');
    controller.abort(reason);
    controller.abort(new Error('DuplicateAbort'));
    // No next/return call is allowed to drive the producer's cleanup here.
    await within(f.settled);
    await setImmediate();
    assert.equal(f.physical.status().activeReaders, 0);
    assert.equal(f.physical.status().reservedReadBufferBytes, 0);
    assert.equal(f.body.available(), true);
    await f.body.consume(async () => {});
    await assert.rejects(f.iterator.next(), error => error === reason);
  });

test('public SDK abort releases a paused Local physical reader without another next call', async t => {
  const f = await localDelivery(t);
  const boundRef = {namespaceId: 'namespace', authorityScopeCid: cid('a'),
    runDefinitionCid: cid('9')};
  const client = await connectInProcess({mode: 'local', owner: 'local'},
    f.port);
  t.after(() => client.close());
  const controller = new AbortController();
  const reader = (await client.attach(boundRef)).result('answer')
    .rows({signal: controller.signal});
  const iterator = reader[Symbol.asyncIterator]();
  assert.deepEqual((await iterator.next()).value, {value: 7});
  await f.backpressured;
  assert.equal(f.physical.status().activeReaders, 1);
  controller.abort();
  await within(f.settled);
  await setImmediate();
  assert.equal(f.physical.status().activeReaders, 0);
  assert.equal(f.physical.status().reservedReadBufferBytes, 0);
  assert.equal(reader.rowsYielded(), 1);
  assert.equal(reader.state(), 'prefix');
  assert.equal(f.starts(), 1);
  await assert.rejects(iterator.next(), error => error.attemptId === reader.attemptId &&
    error.rowsYielded === 1);
  assert.equal(f.body.available(), true);
});

test('pre-aborted Local read never admits a delivery or physical reader',
  async t => {
    const reason = new Error('ReadAlreadyCancelled');
    const f = await localDelivery(t, {signal: AbortSignal.abort(reason)});
    await assert.rejects(f.iterator.next(), error => error === reason);
    assert.equal(f.starts(), 0);
    assert.equal(f.physical.status().activeReaders, 0);
  });

for (const kind of ['rows', 'batches']) {
  test(`public Client close releases paused ${kind} and leaves a sibling usable`, async t => {
    const f = await localDelivery(t);
    const boundRef = {namespaceId: 'namespace', authorityScopeCid: cid('a'), runDefinitionCid: cid('9')};
    const port = f.port;
    const first = await connectInProcess({mode: 'local', owner: 'local'}, port);
    const second = await connectInProcess({mode: 'local', owner: 'local'}, port);
    t.after(async () => {await first.close(); await second.close();});
    const reader = (await first.attach(boundRef)).result('answer')[kind]({maxBatchRows: 1});
    const iterator = reader[Symbol.asyncIterator]();
    assert.deepEqual((await iterator.next()).value, kind === 'rows' ? {value: 7} : [{value: 7}]);
    await within(first.close());
    assert.equal(f.physical.status().activeReaders, 0);
    assert.equal(f.physical.status().reservedReadBufferBytes, 0);
    assert.equal(reader.rowsYielded(), 1);
    assert.deepEqual(await iterator.next(), {done: true, value: undefined});
    assert.equal(f.body.available(), true);
    // This fixture owns one delivery attempt. Packed Local acceptance
    // checks the second client's independent delivery admission.
    assert.deepEqual((await second.attach(boundRef)).ref, boundRef);
    await f.body.consume(async () => {});
  });
}

test('Local consumer return settles a paused read without revoking its body',
  async t => {
    const f = await localDelivery(t);
    await f.iterator.next();
    await f.backpressured;
    await f.iterator.return();
    assert.equal(f.physical.status().activeReaders, 0);
    assert.equal(f.body.available(), true);
  });

test('Local normal exhaustion releases its reader after the final frame',
  async t => {
    const f = await localDelivery(t);
    const values = [];
    for await (const frame of f.iterator) values.push(frame.value.value);
    assert.deepEqual(values, [7, 8, 9, 10]);
    assert.equal(f.physical.status().activeReaders, 0);
    assert.equal(f.body.available(), true);
  });

test('Local terminal record failure survives a normal wire terminator', async t => {
  const unavailable = new Error('terminal record unavailable');
  const f = await localDelivery(t, {terminalFailure: unavailable});
  const seen = [];
  await assert.rejects(async () => {
    for await (const frame of f.iterator) seen.push(frame.value.value);
  }, error => error === unavailable);
  assert.deepEqual(seen, [7, 8, 9, 10]);
  assert.equal(f.physical.status().activeReaders, 0);
  assert.equal(f.physical.status().reservedReadBufferBytes, 0);
  assert.equal(f.body.available(), true);
});

test('Local delivery keeps the upstream failure after channel cleanup',
  async t => {
    const reason = new Error('PhysicalReadFailed');
    const f = await localDelivery(t, {readFailure: reason});
    assert.deepEqual((await f.iterator.next()).value.value, {value: 7});
    await assert.rejects(f.iterator.next(), error => error === reason);
    assert.equal(f.physical.status().activeReaders, 0);
  });

test('Local frame refusal keeps its original error while releasing the reader',
  async t => {
    const f = await localDelivery(t, {maxRowBytes: 1});
    await assert.rejects(f.iterator.next(), {message: 'InvalidLocalResultFrame'});
    assert.equal(f.physical.status().activeReaders, 0);
  });


// Recovery exercises a valid answer; expiry refusal belongs to the candidate tests.
const checkpointCreatedAt = Date.now();
const checkpoint = {
  checkpointId: 'prepare-a-preparation', checkpointCid: cid('c'),
  kind: 'run_scope', phase: 'preflight',
  subject: {kind: 'prepare_attempt', prepareAttemptId: 'prepare-a',
    requestId: 'saved-a'},
  requiredArtifact: {type: 'prepared_invocation', cid: cid('d')},
  reviewProjectionCid: cid('e'), requirements: ['invocation_scope_approved'],
  createdAt: new Date(checkpointCreatedAt).toISOString(),
  expiresAt: new Date(checkpointCreatedAt + 24 * 60 * 60 * 1000).toISOString(),
  humanSummary: 'Run on site-a',
};

const transport = 'Local SDK';
for (const failure of ['internal-error', 'malformed-reply']) {
  for (const operation of ['cancel-request', 'resolve']) {
    test(`${transport} ${operation} retains recovery after ${failure}`,
      async t => {
        const received = [];
        let recovering = false, signatures = 0;
        const keys = generateKeyPairSync('ed25519');
        const signer = {keyId: 'test-key', reviewerId: 'reviewer',
          sign(bytes) { signatures++; return sign(null, bytes, keys.privateKey); }};
        const handler = request => {
          received.push(structuredClone(request));
          if (!recovering) {
            if (failure === 'internal-error') {
              throw new Error('reply failed after the mutation was recorded');
            }
            return {};
          }
          if (operation === 'cancel-request') {
            return {requestId: request.requestId, kind: 'already_requested'};
          }
          return {results: request.items.map(item => ({
            checkpointCid: item.checkpointCid, status: 'duplicate',
            decision: 'rejected',
            resolutionCid: JSON.parse(item.resolutionWire).resolution_cid,
          }))};
        };
        const client = await local(t, (actual, body) => {
          assert.equal(actual, operation);
          return handler(body);
        });
        let uncertain;
        await assert.rejects(operation === 'cancel-request'
          ? client.cancelRequest('saved-a')
          : client.resolveCheckpoints([{checkpoint, decision: 'rejected'}],
            {signer}), error => {
          uncertain = error;
          return error.code === (operation === 'cancel-request'
            ? 'CancellationUnknown' : 'ResolutionUnknown');
        });
        assert.equal(received.length, 1);
        assert.equal(uncertain.cause.code, failure === 'internal-error' ? 'ClientTransportUnknown'
          : operation === 'cancel-request' ? 'InvalidHostRequestCancellation' : 'InvalidHostResolveReply');
        recovering = true;
        if (operation === 'cancel-request') {
          assert.equal(uncertain.requestId, 'saved-a');
          await client.cancelRequest(uncertain.requestId);
          assert.equal(received[1].requestId, received[0].requestId);
          assert.equal(signatures, 0);
        } else {
          assert.deepEqual(uncertain.signed, received[0].items);
          const recovered = await client.resolveCheckpoints(uncertain.signed);
          assert.equal(recovered.results[0].status, 'duplicate');
          assert.deepEqual(received[1].items, received[0].items);
          assert.equal(signatures, 1);
        }
        assert.equal(received.length, 2);
      });
  }
}

for (const code of ['ClientAuthenticationDenied', 'ClientConnectionDenied', 'ClientRequestCancellationDenied']) {
  test(`Local SDK preserves explicit refusal ${code} without suggesting replay`, async t => {
    const client = await local(t, operation => {
      throw new ClientError(operation === 'resolve' && code === 'ClientRequestCancellationDenied'
        ? 'CheckpointAnswerDenied' : code, {status: 403});
    });
    await assert.rejects(client.cancelRequest('saved-a'), error =>
      error.code === code && error.requestId === undefined);
    const keys = generateKeyPairSync('ed25519');
    await assert.rejects(client.resolveCheckpoints([{checkpoint, decision: 'rejected'}],
      {signer: {keyId: 'test-key', reviewerId: 'reviewer',
        sign: bytes => sign(null, bytes, keys.privateKey)}}), error =>
      error.code === (code === 'ClientRequestCancellationDenied' ? 'CheckpointAnswerDenied' : code)
      && error.signed === undefined);
  });
}
