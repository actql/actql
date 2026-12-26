import assert from 'node:assert/strict';
import {appendFile, mkdtemp, open, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import {readBoundedConfigurationUtf8} from './source-profile-json.mjs';

interface ErrorCarrier {
  cause?: unknown; errors?: readonly unknown[]; cleanupPending?: unknown;
  cleanupHandle: {status(): {pending: boolean}; retry(): Promise<unknown>};
}
interface SourceOptions {step?: number; readFailure?: unknown; closeFailure?: unknown; virtualBytes?: number}
interface ObservedSource {
  opens: number; closes: number; bytes: number; reads: number; buffers: Set<Buffer>;
  openFile(path: string, flags: string): Promise<{
    read(buffer: Buffer, offset: number, length: number, at: null): Promise<{bytesRead: number}>;
    close(): Promise<void>;
  }>;
}


function source(bytes: Buffer, {step = Infinity, readFailure, closeFailure,
  virtualBytes = bytes.length}: SourceOptions = {}) {
  let position = 0;
  const observed = {opens: 0, closes: 0, bytes: 0, reads: 0, buffers: new Set()} as ObservedSource;
  observed.openFile = async (path, flags) => {
    assert.equal(path, '/profile.json');
    assert.equal(flags, 'r');
    observed.opens++;
    return {
      async read(buffer, offset, length, at) {
        assert.equal(at, null);
        observed.reads++;
        observed.buffers.add(buffer);
        if (readFailure && position >= 2) throw readFailure;
        const count = Math.min(length, step, virtualBytes - position);
        buffer.fill(0x20, offset, offset + count);
        if (position < bytes.length) {
          bytes.copy(buffer, offset, position, Math.min(bytes.length, position + count));
        }
        position += count;
        observed.bytes += count;
        return {bytesRead: count};
      },
      async close() {
        observed.closes++;
        if (closeFailure) throw closeFailure;
      },
    };
  };
  return observed;
}

for (const [name, length] of [['below', 15], ['exactly', 16]] as const) {
  test(`Configuration reader preserves UTF-8 ${name} its byte limit`, async () => {
    const wire = '{"x":"é"}'.padEnd(length - 1);
    const observed = source(Buffer.from(wire), {step: 1});
    assert.equal(observed.bytes, 0);
    assert.deepEqual(await readBoundedConfigurationUtf8('/profile.json',
      {maxBytes: 16, openFile: observed.openFile}), wire);
    assert.equal(observed.bytes, length);
    assert.equal(observed.opens, 1);
    assert.equal(observed.closes, 1);
    assert.equal(observed.buffers.size, 1, 'short reads fill the same bounded chunk');
  });
}

for (const [name, virtualBytes] of [['one byte over', 17], ['huge', 2 ** 40]] as const) {
  test(`Configuration reader rejects ${name} without returning a truncated prefix`, async () => {
    const observed = source(Buffer.from('{}'), {step: 3, virtualBytes});
    await assert.rejects(readBoundedConfigurationUtf8('/profile.json',
      {maxBytes: 16, openFile: observed.openFile}),
    {name: 'TypeError', message: 'InvalidInstalledSourceProfile'});
    assert.equal(observed.bytes, 17);
    assert.equal(observed.opens, 1);
    assert.equal(observed.closes, 1);
    assert.equal(observed.buffers.size, 1);
  });
}

test('Configuration reader joins UTF-8 across bounded chunks', async () => {
  const value = ' '.repeat(65529) + '😀é';
  const bytes = Buffer.from(JSON.stringify({x: value}));
  const observed = source(bytes, {step: 11});
  assert.deepEqual(await readBoundedConfigurationUtf8('/profile.json',
    {maxBytes: bytes.length, openFile: observed.openFile}), bytes.toString('utf8'));
  assert.equal(observed.bytes, bytes.length);
  assert.equal(observed.buffers.size, 2);
  assert.equal(observed.closes, 1);
});

test('Configuration reader preserves a BOM and unparsed original text', async () => {
  const wire = '\uFEFF{"x":"é😀\\u0041"}';
  const bytes = Buffer.from(wire), observed = source(bytes, {step: 1});
  assert.equal(await readBoundedConfigurationUtf8('/profile.json',
    {maxBytes: bytes.length, openFile: observed.openFile}), wire);
  assert.equal(observed.bytes, bytes.length);
  assert.equal(observed.opens, 1);
  assert.equal(observed.closes, 1);
});

test('Configuration reader retains decoding failure and retries only the same close', async () => {
  const closeFailure = new Error('OriginalClosePending');
  const observed = source(Buffer.from([0xc3, 0x28]));
  const openFile = async (path: string, flags: string) => {
    const original = await observed.openFile(path, flags);
    return {...original, async close() {
      await original.close();
      if (observed.closes === 1) throw closeFailure;
    }};
  };
  let failure: unknown;
  try {
    await readBoundedConfigurationUtf8('/profile.json', {maxBytes: 16, openFile});
  } catch (error) {
    failure = error;
  }
  assert(failure instanceof AggregateError);
  assert.equal((failure.cause as {code?: string}).code, 'ERR_ENCODING_INVALID_ENCODED_DATA');
  assert.equal(failure.errors[1], closeFailure);
  assert('cleanupHandle' in failure);
  const handle = (failure as ErrorCarrier).cleanupHandle;
  assert.equal(handle.status().pending, true);
  await handle.retry();
  assert.equal(handle.status().pending, false);
  assert.equal(observed.opens, 1);
  assert.equal(observed.closes, 2);
});

test('Configuration reader rejects malformed UTF-8 and returns the same file', async () => {
  const observed = source(Buffer.from([0xc3, 0x28]), {step: 1});
  await assert.rejects(readBoundedConfigurationUtf8('/profile.json',
    {maxBytes: 16, openFile: observed.openFile}), {code: 'ERR_ENCODING_INVALID_ENCODED_DATA'});
  assert.equal(observed.opens, 1);
  assert.equal(observed.closes, 1);
});

test('Configuration reader preserves a partial read error and can retry', async () => {
  const error = Object.assign(new Error('fixture read failed'), {code: 'EIO'});
  const observed = source(Buffer.from('{"x":1}'), {step: 2, readFailure: error});
  await assert.rejects(readBoundedConfigurationUtf8('/profile.json',
    {maxBytes: 16, openFile: observed.openFile}), value => value === error);
  assert.equal(observed.bytes, 2);
  assert.equal(observed.closes, 1);
  const retry = source(Buffer.from('{"x":1}'));
  assert.deepEqual(await readBoundedConfigurationUtf8('/profile.json',
    {maxBytes: 16, openFile: retry.openFile}), '{"x":1}');
  assert.equal(retry.closes, 1);
});

test('Configuration reader retains both read and close failures', async () => {
  const readFailure = new Error('fixture read failed');
  const closeFailure = new Error('fixture close failed');
  const observed = source(Buffer.from('{"x":1}'),
    {step: 2, readFailure, closeFailure});
  await assert.rejects(readBoundedConfigurationUtf8('/profile.json',
    {maxBytes: 16, openFile: observed.openFile}), error => {
    assert.equal((error as ErrorCarrier).cause, readFailure);
    assert.deepEqual((error as ErrorCarrier).errors, [readFailure, closeFailure]);
    return true;
  });
  assert.equal(observed.closes, 1);
  const successfulRead = source(Buffer.from('{}'), {closeFailure});
  await assert.rejects(readBoundedConfigurationUtf8('/profile.json',
    {maxBytes: 16, openFile: successfulRead.openFile}), error => error === closeFailure);
  assert.equal(successfulRead.closes, 1);
});

test('Configuration reader preserves open failures without an acquired handle', async () => {
  const cause = Object.assign(new Error('fixture missing'), {code: 'ENOENT'});
  await assert.rejects(readBoundedConfigurationUtf8('/profile.json',
    {maxBytes: 16, openFile: async () => { throw cause; }}), error => error === cause);
});

test('Configuration reader bounds growth on the same real handle and releases it', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-profile-growth-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const path = join(directory, 'profile.json');
  await writeFile(path, '{}');
  let handle: Awaited<ReturnType<typeof open>> | undefined, opens = 0, closes = 0, bytes = 0;
  const openFile = async (name: Parameters<typeof open>[0], flags: Parameters<typeof open>[1]) => {
    handle = await open(name, flags);
    opens++;
    assert.equal((await handle!.stat()).size, 2);
    return {
      async read(buffer: Buffer, offset: number, length: number, position: null) {
        const result = await handle!.read(buffer, offset, Math.min(length, 2), position);
        bytes += result.bytesRead;
        if (bytes === 2) await appendFile(path, ' '.repeat(100));
        return result;
      },
      async close() { closes++; await handle!.close(); },
    };
  };
  await assert.rejects(readBoundedConfigurationUtf8(path, {maxBytes: 16, openFile}),
    {message: 'InvalidInstalledSourceProfile'});
  assert.equal(bytes, 17);
  assert.equal(opens, 1);
  assert.equal(closes, 1);
  await assert.rejects(handle!.stat(), {code: 'EBADF'});
  await writeFile(path, '{"retry":true}');
  assert.deepEqual(await readBoundedConfigurationUtf8(path, {maxBytes: 16}), '{"retry":true}');
});
