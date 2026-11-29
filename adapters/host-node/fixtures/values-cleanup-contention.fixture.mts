// The only test port observes a real registered Local material and opens an
// additional real scoped read. No cleanup result, lock, or release is mocked.
import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {tmpdir} from 'node:os';
import {promisify} from 'node:util';
import {mock} from 'node:test';
import {fileURLToPath} from 'node:url';
import {createOwnedScratch} from '../../../scripts/owned-scratch.mjs';
import type {CleanupHandle} from '../../store-local/managed-memory-representations.mjs';

const exec = promisify(execFile);
const entry = new URL('../../../packages/node/index.mjs', import.meta.url).href;
const fixture = fileURLToPath(import.meta.url);
type NodeModule = typeof import('../../../packages/node/index.mjs');
type MemoryModule = typeof import('../../store-local/managed-memory-representations.mjs');
const memoryModule = new URL('../../../packages/local-node/adapters/store-local/managed-memory-representations.mjs', import.meta.url);
const openPublicNode = async (): Promise<NodeModule> => await import(entry);

export const rowsFor = (n: number) => Array.from({length: n}, (_, i) => ({
  customer_id: i % 100, amount: (i * 17) % 100 + 1, quantity: i % 5 + 1,
  region: ['central', 'east', 'north', 'south', 'west'][i % 5],
}));

async function expectBusy() {
  const {open} = await openPublicNode();
  let reopened: Awaited<ReturnType<typeof open>> | undefined;
  try {
    await assert.rejects(async () => {
      reopened = await open({stateDir: process.env.CLEANUP_STATE, installation: {valuesMaxRows: 2000}});
    }, error => typeof error === 'object' && error !== null && 'code' in error && error.code === 'PublicationStoreBusy');
    console.log('PublicationStoreBusy');
  } finally {await reopened?.close();}
}

async function readSaved(expected: readonly object[], success: string) {
  const {open} = await openPublicNode();
  const client = await open({stateDir: process.env.CLEANUP_STATE, installation: {valuesMaxRows: 2000}});
  try {
    const reference = process.env.CLEANUP_REF;
    assert.ok(reference);
    const ref = JSON.parse(reference);
    const run = await client.attach(ref);
    assert.deepEqual(run.ref, ref);
    assert.deepEqual(await run.result('answer').all(), expected);
    console.log(success);
  } finally {await client.close();}
}

async function exerciseContention() {
  const memory: MemoryModule = await import(memoryModule.href);
  const scratch = await createOwnedScratch({parent: tmpdir(), prefix: 'actql-values-contention-',
    label: 'original Values pending cleanup contention'});
  const {promise: blocked, resolve: releaseRead} = Promise.withResolvers<void>();
  const {promise: entered, resolve: readEntered} = Promise.withResolvers<void>();
  let heldRead: Promise<unknown> | undefined;
  let owner: ReturnType<typeof memory.registerManagedMemoryInput> | undefined;
  let registrationCount = 0, readRows = 0;
  const registration = mock.module(memoryModule, {
    namedExports: {...memory, registerManagedMemoryInput(...args: Parameters<typeof memory.registerManagedMemoryInput>) {
      const original = memory.registerManagedMemoryInput(...args);
      registrationCount++;
      assert.equal(owner, undefined, 'only the original finite output is registered');
      owner = original;
      heldRead = memory.withManagedOutputRows(args[0], async () => {
        readRows++;
        if (readRows === 1) {readEntered(); await blocked;}
      }, undefined, () => undefined);
      heldRead.catch(() => {});
      return original;
    }},
  });
  let client: Awaited<ReturnType<NodeModule['open']>> | undefined;
  let closing: ReturnType<NonNullable<typeof client>['close']> | undefined;
  let closed = false;
  try {
    const {open} = await openPublicNode();
    client = await open({stateDir: scratch.path, installation: {valuesMaxRows: 2000}});
    const rows = Array.from({length: 500}, (_, id) => ({id}));
    const run = await client.start({version: 'actql/0.1', id: 'pending-output-contention',
      stages: [{id: 'main', inputs: {}, steps: [{values: {
        schema: {id: {type: 'number', nullable: false}}, rows}, as: 'v'}],
        results: {rows: {from: 'v', fields: ['id']}}}],
      results: {answer: {from: {stage: 'main', result: 'rows'}}}});
    await entered;
    assert.equal((await run.wait({signal: AbortSignal.timeout(10000)})).status, 'succeeded');
    assert.deepEqual(await run.result('answer').all(), rows);
    assert.ok(owner);
    assert.equal(owner.status().readers, 1, 'the original physical read is still pinned');
    closing = client.close();
    closing.then(() => {closed = true;}, () => {});
    assert.equal(client.close(), closing, 'concurrent close shares the original owner');
    // The independent process loads no test port. Busy must come from actual
    // publication-store exclusion while this original read has not retired.
    const busy = await exec(process.execPath, [fixture, 'busy'], {
      env: {...process.env, CLEANUP_STATE: scratch.path}, timeout: 15000,
    });
    assert.equal(busy.stdout.trim(), 'PublicationStoreBusy');
    assert.equal(closed, false, 'terminal success is not physical release');
    assert.equal(owner.status().readers, 1);
    assert.equal(owner.status().released, false);
    assert.equal(owner.status().releaseRequested, true, 'the original close is awaiting its real reader');
    assert.equal(owner.status().releaseAttempted, false, 'active use prevents physical retirement');
    releaseRead();
    // The last real reader may complete retirement, or expose the same original
    // finite-scratch cleanup child. No failure is injected here: require actual
    // release on success, and authenticate any failure against this exact owner.
    // The Host owns retry; this observer never acknowledges or replaces it.
    assert.ok(heldRead);
    const readFailure: unknown = await heldRead.then(() => undefined, (error: unknown) => error);
    let originalCleanup: CleanupHandle | undefined;
    if (readFailure !== undefined) {
      assert.ok(typeof readFailure === 'object' && readFailure !== null && 'code' in readFailure);
      assert.equal(readFailure.code, 'ManagedInputReleaseFailed');
      assert.equal(memory.managedMemoryReleaseFailureMatches(owner, readFailure), true);
      assert.ok('cleanupHandle' in readFailure);
      const cleanup = readFailure.cleanupHandle;
      assert.ok(typeof cleanup === 'object' && cleanup !== null && 'retry' in cleanup &&
        typeof cleanup.retry === 'function' && 'status' in cleanup && typeof cleanup.status === 'function');
      originalCleanup = cleanup as CleanupHandle;
    } else {
      assert.equal(owner.status().releaseAttempted, true);
      assert.equal(owner.status().released, true);
    }
    await closing;
    if (originalCleanup !== undefined) {
      const state = originalCleanup.status();
      assert.ok(typeof state === 'object' && state !== null && 'pending' in state);
      assert.equal(state.pending, false);
    }
    await client.close();
    assert.equal(owner.status().readers, 0);
    assert.equal(owner.status().released, true);
    assert.equal(readRows, rows.length);
    assert.equal(registrationCount, 1, 'cleanup does not repeat Compute');
    const reopened = await exec(process.execPath, [fixture, 'saved-contention'], {
      env: {...process.env, CLEANUP_STATE: scratch.path, CLEANUP_REF: JSON.stringify(run.ref)}, timeout: 15000,
    });
    assert.equal(reopened.stdout.trim(), 'same-original-run:500');
    console.log(JSON.stringify({pendingRead: true, busy: true, originalReleased: true,
      reopenedOriginalRows: 500, registrations: registrationCount}));
    scratch.passed();
  } finally {
    releaseRead();
    await heldRead?.catch(() => {});
    await closing?.catch(() => {});
    await client?.close().catch(() => {});
    registration.restore();
  }
}

if (process.argv[1] === fixture) {
  switch (process.argv[2]) {
    case 'contention': await exerciseContention(); break;
    case 'busy': await expectBusy(); break;
    case 'saved-contention':
      await readSaved(Array.from({length: 500}, (_, id) => ({id})), 'same-original-run:500');
      break;
    case 'saved-values': {
      const count = Number(process.env.CLEANUP_ROWS);
      assert.ok(Number.isSafeInteger(count) && count > 0);
      await readSaved(rowsFor(count), String(count));
      break;
    }
    default: throw new Error('InvalidValuesCleanupMode');
  }
}
