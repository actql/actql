import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {constants} from 'node:fs';
import {lstat, mkdtemp, open, readFile, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import type {TestContext} from 'node:test';
import type {FileHandle} from 'node:fs/promises';
import type {FixtureCleanupFailure, FixtureFailureFields, FixtureRead} from './fixtures/store-file-ports.d.mts';
import {runInNewContext} from 'node:vm';
import {readBounded as readBoundedLocalMetadata} from './publication-store-io.mjs';

const body = Function.prototype.toString.call(readBoundedLocalMetadata);
const prior = JSON.parse(await readFile(new URL('./bounded-close-original.fixture.json', import.meta.url), 'utf8')) as Readonly<{body: string; sha256: string}>;
assert.equal(createHash('sha256').update(prior.body).digest('hex'), prior.sha256);
assert.equal(prior.sha256, '161e1f00daed2495caada9977ef5aae6ebca956ed187f307dfd5040e055c0a7b');
const fail = (code: string) => { throw Object.assign(new Error(code), {code}); };

async function fixture(t: TestContext, {source = body, readFailure, closeFailures = 2, openFailure}: {source?: string; readFailure?: unknown; closeFailures?: number; openFailure?: unknown} = {}) {
  const directory = await mkdtemp(join(tmpdir(), 'actql-bounded-close-'));
  const path = join(directory, 'original');
  await writeFile(path, 'abcd');
  const original = await open(path, constants.O_RDONLY | constants.O_NOFOLLOW);
  let attempts = 0, opens = 0, reads = 0, released = 0, published = 0;
  let failure: FixtureCleanupFailure | undefined;
  const closeFailure = Object.assign(new Error('OriginalMetadataFdClosePending'), {code: 'EIO'}) as Error & FixtureFailureFields;
  const read = runInNewContext(`(${source})`, {
    constants, lstat, Buffer, fail, AbortSignal, originalApply: Reflect.apply,
    quantity: (value: number) => Number.isSafeInteger(value) && value >= 0,
    async open(selected: unknown) {
      opens++;
      assert.equal(selected, path);
      if (openFailure) throw openFailure;
      return {
        stat: (...args: Parameters<FileHandle['stat']>) => original.stat(...args),
        async read(...args: Parameters<FixtureRead>) { reads++; if (readFailure) throw readFailure; return (original.read as FixtureRead)(...args); },
        async close() { attempts++; if (attempts <= closeFailures) throw closeFailure; await original!.close(); },
      };
    },
  }) as (path: string, maximum: number, release: () => void) => Promise<Buffer>;
  t.after(async () => {
    attempts = closeFailures;
    if (failure?.cleanupHandle?.status().pending) await failure!.cleanupHandle.retry();
    if (original.fd >= 0) await original!.close();
    await rm(directory, {recursive: true});
  });
  return {path, original, closeFailure,
    counts: () => ({attempts, opens, reads, released, published}),
    async consume() {
      try {
        const bytes = await read(path, 4, () => { released++; });
        published++;
        return bytes;
      } catch (error) { failure = error as FixtureCleanupFailure; throw error; }
    },
  };
}

test('fixed old bounded reader loses failed FD cleanup custody', async t => {
  const f = await fixture(t, {source: prior.body});
  await assert.rejects(f.consume(), error => error === f.closeFailure);
  assert.equal(f.closeFailure.cleanupHandle, undefined);
  assert(f.original.fd >= 0);
  assert.deepEqual(f.counts(), {attempts: 1, opens: 1, reads: 2, released: 0, published: 0});
});

test('bounded read keeps exact failed FD and single-flight retry without a replacement read', async t => {
  const f = await fixture(t);
  await assert.rejects(f.consume(), error => error === f.closeFailure);
  const cleanup = f.closeFailure.cleanupHandle!;
  assert.equal(cleanup.status().pending, true);
  assert(f.original.fd >= 0);
  const first = cleanup.retry();
  assert.strictEqual(cleanup.retry(), first);
  await assert.rejects(first, error => error === f.closeFailure);
  assert.equal(cleanup.status().pending, true);
  assert.equal(f.counts().released, 0);
  // Replacing the pathname cannot turn retry into another open/read.
  await rm(f.path);
  await writeFile(f.path, 'replacement');
  const retry = cleanup.retry();
  assert.strictEqual(cleanup.retry(), retry);
  assert.equal((await retry).pending, false);
  assert.equal(f.original.fd, -1);
  const before = f.counts();
  assert.deepEqual(before, {attempts: 3, opens: 1, reads: 2, released: 1, published: 0});
  await cleanup.retry();
  assert.deepEqual(f.counts(), before);
});

for (const frozen of [false, true]) {
  test(`bounded read retains its primary ${frozen ? 'frozen ' : ''}failure with the same FD cleanup`, async t => {
    const primary = new Error('OriginalMetadataReadFailed');
    if (frozen) Object.freeze(primary);
    const f = await fixture(t, {readFailure: primary, closeFailures: 1});
    let failure: FixtureCleanupFailure | undefined;
    await assert.rejects(f.consume(), error => {
      failure = error as FixtureCleanupFailure;
      return frozen ? (error as FixtureFailureFields).cause === primary : error === primary;
    });
    assert.equal(failure!.cleanupError, f.closeFailure);
    assert.equal(failure!.cleanupHandle.status().pending, true);
    assert.equal(f.counts().released, 0);
    await failure!.cleanupHandle.retry();
    assert.equal(f.original.fd, -1);
    assert.equal(f.counts().released, 1);
    assert.equal(f.counts().published, 0);
  });
}

test('bounded read confirms original close once; open refusal has no pending FD', async t => {
  const f = await fixture(t, {closeFailures: 0});
  assert.equal((await f.consume()).toString(), 'abcd');
  assert.deepEqual(f.counts(), {attempts: 1, opens: 1, reads: 2, released: 1, published: 1});
  const primary = new Error('OriginalMetadataOpenFailed');
  const rejected = await fixture(t, {openFailure: primary});
  await assert.rejects(rejected.consume(), error => error === primary);
  assert.deepEqual(rejected.counts(), {attempts: 0, opens: 1, reads: 0, released: 1, published: 0});
  assert.equal((primary as FixtureFailureFields).cleanupHandle, undefined);
});
