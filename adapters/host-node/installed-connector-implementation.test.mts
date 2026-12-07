import test from 'node:test';
import type {TestContext} from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {mkdtemp, mkdir, writeFile, rm, symlink, rename} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {pathToFileURL} from 'node:url';
import {captureInstalledConnectorImplementation} from './installed-connector-implementation.mjs';

const hash = (value: string) => `sha256:${createHash('sha256').update(value).digest('hex')}`;
async function fixture(t: TestContext) {
  const root = await mkdtemp(join(tmpdir(), 'actql-implementation-binding-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const path = 'adapters/connectors/local/fixture/worker.py';
  const file = join(root, path);
  await mkdir(join(root, 'adapters/connectors/local/fixture'), {recursive: true});
  await writeFile(file, 'original worker\n');
  const entry = {name: 'local', registration: 'local', revision: 'local/0.1',
    implementationFiles: [{path, href: pathToFileURL(file).href}]};
  return {root, path, file, entry};
}

test('implementation binding has an independent content preimage and survives identical reconstruction', async t => {
  const f = await fixture(t);
  const expected = hash(JSON.stringify({files: [{cid: hash('original worker\n'), path: f.path}],
    registration: 'local', revision: 'local/0.1', version: 'actql-installed-connector-implementation/0.1'}));
  const first = captureInstalledConnectorImplementation(f.entry);
  assert.equal(first.identity, expected);
  assert.equal(captureInstalledConnectorImplementation(f.entry).identity, expected);
  first.assertCurrent();
  // Mutating caller metadata cannot replace the captured inventory.
  f.entry.implementationFiles[0].href = pathToFileURL(join(f.root, 'foreign.py')).href;
  first.assertCurrent();
  await writeFile(f.file, 'changed worker\n');
  assert.throws(() => first.assertCurrent(), {code: 'InstalledConnectorImplementationChanged'});
});

test('implementation identity binds revision and contract bytes, not only a path', async t => {
  const f = await fixture(t);
  const original = captureInstalledConnectorImplementation(f.entry).identity;
  assert.notEqual(captureInstalledConnectorImplementation({...f.entry, revision: 'local/0.2'}).identity, original);
  const path = 'spec/contracts/fixture-implementation.json';
  await mkdir(join(f.root, 'spec/contracts'), {recursive: true});
  const file = join(f.root, path);
  await writeFile(file, '{"contract":"first"}');
  const selected = {...f.entry, implementationFiles: [...f.entry.implementationFiles,
    {path, href: pathToFileURL(file).href}]};
  const first = captureInstalledConnectorImplementation(selected);
  await writeFile(file, '{"contract":"second"}');
  assert.throws(() => first.assertCurrent(), {code: 'InstalledConnectorImplementationChanged'});
  assert.notEqual(captureInstalledConnectorImplementation(selected).identity, first.identity);
  assert.equal(captureInstalledConnectorImplementation({...selected,
    implementationFiles: [...selected.implementationFiles].reverse()}).identity,
  captureInstalledConnectorImplementation(selected).identity);
});

test('implementation inventory refuses duplicate, foreign, linked and oversized files', async t => {
  const f = await fixture(t), declared = f.entry.implementationFiles[0];
  for (const files of [[], [declared, declared], [{...declared, path: '../worker.py'}],
    [{...declared, path: 'adapters/connectors/other/worker.py'}],
    [{...declared, href: 'https://example.invalid/worker.py'}]]) {
    assert.throws(() => captureInstalledConnectorImplementation({...f.entry,
      implementationFiles: files}), {code: 'InvalidConnectorImplementationInventory'});
  }
  await rm(f.file);
  const outside = join(f.root, 'outside.py');
  await writeFile(outside, 'do not read');
  await symlink(outside, f.file);
  assert.throws(() => captureInstalledConnectorImplementation(f.entry));
  await rm(f.file);
  await mkdir(f.file);
  assert.throws(() => captureInstalledConnectorImplementation(f.entry),
    {code: 'InvalidConnectorImplementationFile'});
  await rm(f.file, {recursive: true});
  await writeFile(f.file, Buffer.alloc(16 * 1024 * 1024 + 1));
  assert.throws(() => captureInstalledConnectorImplementation(f.entry), {code: 'ConnectorImplementationByteLimit'});
});

test('implementation observation refuses a linked parent even within the same package', async t => {
  const f = await fixture(t);
  const original = join(f.root, 'adapters/connectors/local/fixture');
  const relocated = join(f.root, 'adapters/connectors/local/relocated');
  await rename(original, relocated);
  await symlink(relocated, original, 'dir');
  assert.throws(() => captureInstalledConnectorImplementation(f.entry),
    {code: 'InvalidConnectorImplementationFile'});
});
