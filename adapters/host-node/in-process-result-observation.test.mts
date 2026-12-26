import assert from 'node:assert/strict';
import test from 'node:test';
import {authorizedLocalResultFrames} from './in-process-result.mjs';

const original = Object.freeze({resultName: 'answer', attemptId: 'original-read'});
const limits = {maxRowBytes: 1024};

test('Local Result frames enter once and return only the admitted delivery', async () => {
  const events: string[] = [];
  const response = authorizedLocalResultFrames(async (request, sink) => {
    assert.deepEqual(request, {...original, format: 'jsonl'});
    events.push('started');
    try {
      for (const id of [1, 2]) await sink.write(Buffer.from(JSON.stringify({id}) + '\n'));
    } finally {
      events.push('returned');
    }
    await sink.finish();
  }, original, undefined, limits);
  assert.deepEqual(events, []);

  const values = [];
  for await (const frame of response.frames) values.push(frame);
  assert.deepEqual(values, [{value: {id: 1}, byteLength: 8}, {value: {id: 2}, byteLength: 8}]);
  assert.deepEqual(events, ['started', 'returned']);
});

test('closing a partial Local Result aborts the original delivery and preserves its cleanup refusal', async () => {
  const cleanup = Object.assign(new Error('OriginalCleanup'), {cleanupPending: true});
  let returns = 0;
  const response = authorizedLocalResultFrames(async (_request, sink, signal) => {
    try {
      await sink.write(Buffer.from('{"id":1}\n'));
      await sink.write(Buffer.from('{"id":2}\n'));
    } finally {
      assert.equal(signal?.aborted, true);
      returns++;
      throw cleanup;
    }
  }, original, undefined, limits);
  const iterator = response.frames[Symbol.asyncIterator]();
  assert.deepEqual((await iterator.next()).value, {value: {id: 1}, byteLength: 8});
  await assert.rejects(iterator.return(), error => error === cleanup);
  assert.equal(returns, 1);
});

test('Local Result framing keeps a terminal owner refusal after its wire terminator', async () => {
  const rejected = new Error('OriginalTerminalWriteRefused');
  const response = authorizedLocalResultFrames(async (_request, sink) => {
    await sink.write(Buffer.from('{"id":1}\n'));
    await sink.finish();
    throw rejected;
  }, original, undefined, limits);
  const values: Record<string, unknown>[] = [];
  await assert.rejects(async () => {
    for await (const frame of response.frames) values.push(frame.value);
  }, error => error === rejected);
  assert.deepEqual(values, [{id: 1}]);
});
