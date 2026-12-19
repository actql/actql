import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import fs from 'node:fs';
import {syncBuiltinESMExports} from 'node:module';
import {basename, dirname, relative} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import type {TestContext} from 'node:test';

// Observe the ordinary fixed Store's file operations. Each wrapper returns the
// real operation result and only records completed I/O for this fixture's Store.
export function observeGraphSnapshotFiles(t: TestContext, store: string, journal?: string) {
  const files = new Map<string, {bytes: number; reads: Map<number, Buffer>;
    reclaimed: boolean; original?: {run: string; task: number}}>();
  const descriptors = new Map<number, string>();
  const {openSync, closeSync, readSync, linkSync, unlinkSync} = fs;
  t.mock.method(fs, 'linkSync', (from: fs.PathLike, to: fs.PathLike) => {
    linkSync(from, to);
    if (typeof to !== 'string') return;
    const key = /^alloc-([0-9a-f]{64})-1[/\\]output-graph$/u.exec(relative(store, to))?.[1];
    if (key === undefined) return;
    assert.equal(basename(String(from)), 'stage-graph');
    let original;
    if (journal !== undefined) {
      const database = new DatabaseSync(journal, {readOnly: true});
      try {
        const record = database.prepare(`SELECT CAST(body AS TEXT) AS body FROM actql_records
          WHERE namespace = 'publication_result_staging' AND record_key = ?`).get('sha256:' + key);
        assert.equal(typeof record?.body, 'string');
        const [kind, run, task] = String(record!.body).split('|');
        assert.equal(kind, 'carrier');
        original = {run, task: Number(task)};
      } finally { database.close(); }
    }
    files.set(to, {bytes: fs.statSync(to).size, reads: new Map(), reclaimed: false, original});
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
  let observing = true;
  const close = () => {
    if (!observing) return;
    observing = false;
    t.mock.restoreAll();
    syncBuiltinESMExports();
  };
  t.after(close);
  const observations = () => [...files].map(([path, file]) => {
    const chunks: Buffer[] = [];
    let offset = 0;
    for (const [position, bytes] of [...file.reads].sort(([left], [right]) => left - right)) {
      assert.equal(position, offset, 'reads cover the sealed file without gaps');
      chunks.push(bytes);
      offset += bytes.length;
    }
    const body = Buffer.concat(chunks);
    const rowCount = file.original === undefined ? undefined : relationRowCount(body);
    return {path, cid: 'sha256:' + createHash('sha256').update(body).digest('hex'),
      bytes: file.bytes, verifiedReadBytes: offset,
      reclaimed: file.reclaimed && !fs.existsSync(dirname(path)), original: file.original, rowCount};
  });
  return Object.assign(observations, {close});
}

function relationRowCount(body: Buffer) {
  const rows: unknown = JSON.parse(body.toString('utf8'));
  assert(Array.isArray(rows));
  return rows[0] === 'actql-graph-snapshot/0.1' ? undefined : rows.length;
}
