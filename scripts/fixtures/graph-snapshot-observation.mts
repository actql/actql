import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import fs from 'node:fs';
import {syncBuiltinESMExports} from 'node:module';
import {basename, dirname, relative} from 'node:path';
import type {TestContext} from 'node:test';

// Observe the ordinary fixed Store's file operations. Each wrapper returns the
// real operation result and only records completed I/O for this fixture's Store.
export function observeGraphSnapshotFiles(t: TestContext, store: string) {
  const files = new Map<string, {bytes: number; reads: Map<number, Buffer>;
    reclaimed: boolean}>();
  const descriptors = new Map<number, string>();
  const {openSync, closeSync, readSync, linkSync, unlinkSync} = fs;
  t.mock.method(fs, 'linkSync', (from: fs.PathLike, to: fs.PathLike) => {
    linkSync(from, to);
    if (typeof to === 'string' &&
        /^alloc-[0-9a-f]{64}-1[/\\]output-graph$/u.test(relative(store, to))) {
      assert.equal(basename(String(from)), 'stage-graph');
      files.set(to, {bytes: fs.statSync(to).size, reads: new Map(), reclaimed: false});
    }
  });
  t.mock.method(fs, 'openSync', (...args: Parameters<typeof openSync>) => {
    const fd = openSync(...args);
    const [path] = args;
    if (typeof path === 'string' && files.has(path)) descriptors.set(fd, path);
    return fd;
  });
  t.mock.method(fs, 'closeSync', (fd: number) => {
    closeSync(fd);
    descriptors.delete(fd);
  });
  t.mock.method(fs, 'readSync', (...args: unknown[]) => {
    const count = Reflect.apply(readSync, fs, args) as number;
    const [fd, buffer, offset, , position] = args;
    const path = descriptors.get(fd as number);
    if (count > 0 && path !== undefined) {
      assert.ok(buffer instanceof Uint8Array && typeof offset === 'number' &&
        typeof position === 'number', 'the Node file port uses positioned reads');
      files.get(path)!.reads.set(position, Buffer.from(buffer.subarray(offset, offset + count)));
    }
    return count;
  });
  t.mock.method(fs, 'unlinkSync', (path: fs.PathLike) => {
    unlinkSync(path);
    const file = typeof path === 'string' ? files.get(path) : undefined;
    if (file !== undefined) file.reclaimed = true;
  });
  syncBuiltinESMExports();
  t.after(() => {
    t.mock.restoreAll();
    syncBuiltinESMExports();
  });
  return () => [...files].map(([path, file]) => {
    const chunks: Buffer[] = [];
    let offset = 0;
    for (const [position, bytes] of [...file.reads].sort(([left], [right]) => left - right)) {
      assert.equal(position, offset, 'reads cover the sealed file without gaps');
      chunks.push(bytes);
      offset += bytes.length;
    }
    return {path, cid: 'sha256:' + createHash('sha256').update(Buffer.concat(chunks)).digest('hex'),
      bytes: file.bytes, verifiedReadBytes: offset,
      reclaimed: file.reclaimed && !fs.existsSync(dirname(path))};
  });
}
