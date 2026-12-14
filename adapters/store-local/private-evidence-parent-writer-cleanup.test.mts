// The existing private holding owner and a real combined Store writer.
import assert from 'node:assert/strict';
import test from 'node:test';
import fs from 'node:fs/promises';
import {syncBuiltinESMExports} from 'node:module';
import {createHash} from 'node:crypto';
import {join} from 'node:path';
import {tmpdir} from 'node:os';
import {openCombinedWorkspaceContent} from '../host-node/fixtures/workspace-combined-content-store.fixture.mjs';
import {preparePrivatePublicationHolding} from
  '../host-common/private-publication-holding.mjs';

const cid = (value: string) => `sha256:${createHash('sha256').update(value).digest('hex')}`;
test('existing private holding retains the original construction writer until same cleanup succeeds', async t => {
  const directory = await fs.mkdtemp(join(tmpdir(), 'actql-c-parent-writer-'));
  const store = await openCombinedWorkspaceContent({directory,
    capacityBytes: 1048576, maxObjectBytes: 16384, maxObjects: 40,
    maxContractNodes: 1000, maxContractDepth: 30}, {privateEvidence: true});
  const publication = join(directory, 'publication');
  const originalOpen = fs.open;
  const primary = Object.freeze(Object.assign(new Error('OriginalParentWriteFailed'),
    {code: 'OriginalParentWriteFailed'}));
  let handle: Awaited<ReturnType<typeof originalOpen>> | undefined;
  let owner: ReturnType<typeof preparePrivatePublicationHolding> | undefined;
  let writes = 0, writers = 0, closes = 0, passed = false;
  fs.open = async (...args) => {
    const actual = await Reflect.apply(originalOpen, fs, args);
    if (!String(args[0]).startsWith(join(publication, 'staging', 'object-'))) return actual;
    handle = actual;
    writers++;
    return new Proxy(actual as Awaited<ReturnType<typeof originalOpen>>, {get(target, key) {
      if (key === 'write') return async () => { writes++; throw primary; };
      if (key === 'close') return async () => {
        if (++closes === 1) throw new Error('OriginalParentCloseFailed');
        await target.close();
      };
      const value = Reflect.get(target, key, target);
      return typeof value === 'function' ? value.bind(target) : value;
    }});
  };
  syncBuiltinESMExports();
  t.after(async () => {
    fs.open = originalOpen;
    syncBuiltinESMExports();
    try { await owner?.abort(); } catch { /* Keep same pending owner. */ }
    if (!passed && closes < 2) await handle?.close(); // Diagnostic FD only.
    try {
      assert.equal(await store.close(), true);
      if (passed) await fs.rm(directory, {recursive: true, force: true});
      else t.diagnostic(`Retained failed parent writer: ${directory}`);
    } catch { t.diagnostic(`Retained pending parent writer: ${directory}`); }
  });
  owner = preparePrivatePublicationHolding(store, {name: 'model_invocation_evidence',
    semanticCid: cid('original parent semantic'), holdingCid: cid('original parent holding'), wire: 'abc'});
  await assert.rejects(owner.commit(), error => {
    assert.equal((error as {cause?: unknown}).cause, primary);
    assert.equal((error as {cleanupHandle?: unknown}).cleanupHandle, owner);
    assert.equal((error as {cleanupPending?: unknown}).cleanupPending, true);
    return true;
  });
  assert.equal(owner.status().preparedPending, true);
  assert.equal(owner.status().committed, false);
  assert.deepEqual(await fs.readdir(join(publication, 'objects')), []);
  assert.deepEqual(store.status(), {closed: false, storedBytes: 132, objectCount: 1});
  await assert.rejects(store.closeContentStore(), {code: 'PublicationStoreCleanupPending'});
  const first = owner.abort(), second = owner.abort();
  assert.equal(first, second);
  assert.equal(owner.status().operationPending, true);
  assert.equal(await first, true);
  assert.equal(owner.status().preparedPending, false);
  assert.equal(owner.status().abandoned, true);
  assert.equal(owner.status().committed, false);
  assert.deepEqual({writers, writes, closes}, {writers: 1, writes: 1, closes: 2});
  assert.deepEqual(await fs.readdir(join(publication, 'objects')), []);
  assert.deepEqual(store.status(), {closed: false, storedBytes: 0, objectCount: 0});
  await owner.abort();
  assert.equal(closes, 2);
  passed = true;
});
