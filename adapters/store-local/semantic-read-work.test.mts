import assert from 'node:assert/strict';
import test from 'node:test';
import crypto from 'node:crypto';
import {syncBuiltinESMExports} from 'node:module';
import {mkdtemp, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {openCombinedWorkspaceContent} from '../host-node/fixtures/workspace-combined-content-store.fixture.mjs';

test('semantic Store reads hash the acquired original once, with no cross-read cache', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'actql-semantic-work-'));
  const digest = (value: string) => 'sha256:' + crypto.createHash('sha256').update(value).digest('hex');
  const store = await openCombinedWorkspaceContent({directory, capacityBytes: 65536,
    maxObjectBytes: 4096, maxObjects: 16, maxContractNodes: 4096, maxContractDepth: 64});
  t.after(async () => {
    assert.equal(await store.close(), true);
    await rm(directory, {recursive: true});
  });
  const originals = ['retention_contract', 'metadata_retention_policy', 'clock_contract', 'data_policy']
    .map(kind => {
      const wire = JSON.stringify({original: kind});
      return {kind, cid: digest(wire), wire};
    });
  for (const original of originals) await store.putSemantic(original.wire, original.cid);
  const expected = Buffer.from(originals[0].wire);
  const replacement = 'x'.repeat(expected.byteLength);
  await store.putSemantic(replacement, digest(replacement));
  const confirmOriginals = () => store.confirmModelRawCaptureOriginals(originals, store.storeAuthorityCid);
  const original = crypto.createHash;
  let fullBodyHashes = 0;
  crypto.createHash = function(...args) {
    const hash = Reflect.apply(original, this, args);
    const update = hash.update, finish = hash.digest;
    const chunks: Buffer[] = [];
    hash.update = function(this: typeof hash, value: string | NodeJS.ArrayBufferView, encoding?: BufferEncoding) {
      chunks.push(Buffer.from(value as string, encoding));
      return Reflect.apply(update, this, [value, encoding]);
    };
    hash.digest = function(this: typeof hash, ...values: [] | [crypto.BinaryToTextEncoding]) {
      if (Buffer.concat(chunks).equals(expected)) fullBodyHashes++;
      return Reflect.apply(finish, this, values);
    };
    return hash;
  };
  syncBuiltinESMExports();
  try {
    assert.equal(await confirmOriginals(), true);
    assert.equal(fullBodyHashes, 1, 'the semantic FD already hashes the same hard-linked allocation');
    assert.equal(await confirmOriginals(), true);
    assert.equal(fullBodyHashes, 2, 'a new read validates its acquired original independently');
    // The changed hard link must be refused even though its bytes match a
    // different, separately owned object in the same Store.
    await writeFile(join(directory, 'publication', 'objects', originals[0].cid.slice(7)), replacement);
    await assert.rejects(confirmOriginals(), {code: 'PublicationContractCorrupt'});
  } finally {crypto.createHash = original; syncBuiltinESMExports();}
});
