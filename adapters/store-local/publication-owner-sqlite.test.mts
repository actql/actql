import assert from 'node:assert/strict';
import {fork} from 'node:child_process';
import {once} from 'node:events';
import {mkdtemp, readFile, rename, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import {prepareCanonicalLocalPublicationOwnership, closePreparedLocalPublicationStoreOwnership,
  captureOriginalLocalExecutionOwner} from './prepared-publication-store-ownership.mjs';
import {assertStoreOwnerAvailable, assertStoreOwnerHeld} from './fixtures/publication-owner-lock.fixture.mjs';
import {openStoreOwnerLease as openLease} from './publication-store-ownership.mjs';

type Receipt = Readonly<{identity: string; token: string}>;
type Outcome = {acquired: true; receipt: Receipt} | {acquired: false; code: string};

const workerPath = process.argv[2] === '--hold-store-owner' ? process.argv[3] : undefined;
if (workerPath !== undefined) {
  try {
    const lease = openLease(workerPath);
    assert.throws(() => openLease(workerPath).close(), {code: 'PublicationStoreBusy'});
    process.once('disconnect', () => {lease.close();});
    process.send!({acquired: true, receipt: lease.current()} satisfies Outcome);
  } catch (error) {
    process.send!({acquired: false, code: (error as {code: string}).code} satisfies Outcome,
      undefined, undefined, () => {process.disconnect();});
  }
} else {
  test('an exclusive SQLite Store owner rejects a second connection in the same process', async t => {
    const scratch = await mkdtemp(join(tmpdir(), 'actql-store-owner-'));
    t.after(() => rm(scratch, {recursive: true, force: true}));
    const root = scratch;
    const first = openLease(root);
    try {
      assert.throws(() => openLease(root), {code: 'PublicationStoreBusy'});
      assert.notEqual(first.current().identity, first.current().token);
    } finally {
      assert.equal(first.close(), true);
    }
    assert.throws(() => first.current(), {code: 'PublicationStoreLeaseChanged'});
    assert.equal(first.close(), true);
    const successor = openLease(root);
    assert.equal(successor.close(), true);
  });

  test('another process is refused while the Store owner holds SQLite and can take over after SIGKILL',
    {timeout: 30_000}, async t => {
      const scratch = await mkdtemp(join(tmpdir(), 'actql-store-owner-'));
      const root = scratch;
      const workers: {child: ReturnType<typeof fork>; exit: Promise<unknown[]>}[] = [];
      t.after(async () => {
        for (const {child, exit} of workers) {
          if (child.exitCode === null && child.signalCode === null) child.kill('SIGKILL');
          await exit;
        }
        await rm(scratch, {recursive: true, force: true});
      });
      const start = () => {
        const child = fork(fileURLToPath(import.meta.url), ['--hold-store-owner', root], {
          execArgv: ['--experimental-strip-types'], stdio: ['ignore', 'ignore', 'inherit', 'ipc'],
        });
        const exit = once(child, 'exit');
        workers.push({child, exit});
        const outcome = Promise.race([
          once(child, 'message', {signal: t.signal}).then(([message]) => message as Outcome),
          exit.then(([code, signal]) => {throw new Error(`Store owner exited before replying: ${code}/${signal}`);}),
        ]);
        return {child, exit, outcome};
      };
      const first = start();
      const original = await first.outcome;
      assert(original.acquired);
      const rival = start();
      assert.deepEqual(await rival.outcome, {acquired: false, code: 'PublicationStoreBusy'});
      assert.deepEqual(await rival.exit, [0, null]);
      first.child.kill('SIGKILL');
      assert.deepEqual(await first.exit, [null, 'SIGKILL']);
      const successor = start();
      const next = await successor.outcome;
      assert(next.acquired);
      assert.equal(next.receipt.identity, original.receipt.identity);
      assert.notEqual(next.receipt.token, original.receipt.token);
      successor.child.disconnect();
      assert.deepEqual(await successor.exit, [0, null]);
    });

  test('the Store owner leaves a different SQLite database unchanged', async t => {
    const scratch = await mkdtemp(join(tmpdir(), 'actql-store-owner-'));
    t.after(() => rm(scratch, {recursive: true, force: true}));
    const lock = join(scratch, ['.actql-publication-owner', 'sqlite3'].join('.'));
    const original = new DatabaseSync(lock);
    try {
      original.exec('CREATE TABLE other (value TEXT); INSERT INTO other VALUES (\'unchanged\')');
      assert.throws(() => openLease(scratch), {code: 'PublicationStoreLeaseUnavailable'});
      assert.equal(original.prepare('SELECT value FROM other').get()?.value, 'unchanged');
      assert.deepEqual(original.prepare('SELECT name FROM sqlite_schema').all().map(row => row.name), ['other']);
    } finally {
      original.close();
    }
  });

  test('a different owner anchor cannot certify an original execution stopped', async t => {
    const root = await mkdtemp(join(tmpdir(), 'actql-store-owner-anchor-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const original = openLease(root);
    const receipt = original.current();
    assert.equal(original.priorStopped(receipt.identity, receipt.token), false);
    assert.equal(original.close(), true);
    const sameAnchor = openLease(root);
    try {
      assert.equal(sameAnchor.priorStopped(receipt.identity, receipt.token), true);
      assert.equal(sameAnchor.priorStopped('00000000-0000-0000-0000-000000000000', receipt.token), false);
    } finally {sameAnchor.close();}
    const file = '.actql-publication-owner.sqlite3';
    await rename(join(root, file), join(root, 'original-owner.sqlite3'));
    const replacement = openLease(root);
    try {
      assert.notEqual(replacement.current().identity, receipt.identity);
      assert.equal(replacement.priorStopped(receipt.identity, receipt.token), false);
    } finally {replacement.close();}
  });

  test('a malformed SQLite owner anchor is refused without rewriting its bytes', async t => {
    const root = await mkdtemp(join(tmpdir(), 'actql-store-owner-malformed-'));
    t.after(() => rm(root, {recursive: true, force: true}));
    const path = join(root, '.actql-publication-owner.sqlite3');
    const data = Buffer.from('malformed original owner database');
    await writeFile(path, data, {mode: 0o600});
    assert.throws(() => openLease(root), {code: 'PublicationStoreLeaseUnavailable'});
    assert.deepEqual(await readFile(path), data);
  });

  test('the installed Store owns only the dedicated SQLite lock path', async t => {
    const scratch = await mkdtemp(join(tmpdir(), 'actql-store-owner-'));
    t.after(() => rm(scratch, {recursive: true, force: true}));
    const prepared = await prepareCanonicalLocalPublicationOwnership(scratch, undefined, undefined);
    try {
      assert.match(captureOriginalLocalExecutionOwner(prepared).identity, /^[0-9a-f-]{36}$/u);
      assertStoreOwnerHeld(scratch);
    } finally {
      assert.equal((await closePreparedLocalPublicationStoreOwnership(prepared)).pending, false);
    }
    assertStoreOwnerAvailable(scratch);
  });
}
