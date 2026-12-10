import assert from 'node:assert/strict';
import {fork} from 'node:child_process';
import {once} from 'node:events';
import {mkdtemp, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import test from 'node:test';
import {fileURLToPath} from 'node:url';

type Receipt = Readonly<{identity: string; token: string}>;
type Lease = {current(): Receipt; close(): boolean};
type Outcome = {acquired: true; receipt: Receipt} | {acquired: false; code: string};

const runtime = new URL('../../_build/js/release/build/platform_node/sqlite_scope/sqlite_scope.js', import.meta.url);
const {clientOpenNodeStoreOwnerLease: openLease} = await import(runtime.href) as {
  clientOpenNodeStoreOwnerLease(path: string): Lease;
};

const workerPath = process.argv[2] === '--hold-store-owner' ? process.argv[3] : undefined;
if (workerPath !== undefined) {
  try {
    const lease = openLease(workerPath);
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
    const lock = join(scratch, 'owner.sqlite3');
    const first = openLease(lock);
    try {
      assert.throws(() => openLease(lock), {code: 'PublicationStoreBusy'});
      assert.notEqual(first.current().identity, first.current().token);
    } finally {
      assert.equal(first.close(), true);
    }
    assert.throws(() => first.current(), {code: 'PublicationStoreLeaseChanged'});
    assert.equal(first.close(), true);
    const successor = openLease(lock);
    assert.equal(successor.close(), true);
  });

  test('another process is refused while the Store owner holds SQLite and can take over after SIGKILL',
    {timeout: 30_000}, async t => {
      const scratch = await mkdtemp(join(tmpdir(), 'actql-store-owner-'));
      const lock = join(scratch, 'owner.sqlite3');
      const workers: {child: ReturnType<typeof fork>; exit: Promise<unknown[]>}[] = [];
      t.after(async () => {
        for (const {child, exit} of workers) {
          if (child.exitCode === null && child.signalCode === null) child.kill('SIGKILL');
          await exit;
        }
        await rm(scratch, {recursive: true, force: true});
      });
      const start = () => {
        const child = fork(fileURLToPath(import.meta.url), ['--hold-store-owner', lock], {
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
    const lock = join(scratch, 'owner.sqlite3');
    const original = new DatabaseSync(lock);
    try {
      original.exec('CREATE TABLE other (value TEXT); INSERT INTO other VALUES (\'unchanged\')');
      assert.throws(() => openLease(lock), {code: 'PublicationStoreLeaseUnavailable'});
      assert.equal(original.prepare('SELECT value FROM other').get()?.value, 'unchanged');
      assert.deepEqual(original.prepare('SELECT name FROM sqlite_schema').all().map(row => row.name), ['other']);
    } finally {
      original.close();
    }
  });
}
