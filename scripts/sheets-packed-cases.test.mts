// Preparation/closure controls only. These do not start a Host or a provider.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {dirname, posix} from 'node:path';
import test from 'node:test';
import {parse} from 'acorn';
import type {ExportNamedDeclaration, ImportDeclaration, ExportAllDeclaration} from 'acorn';
type SourceDeclaration = ImportDeclaration | ExportNamedDeclaration | ExportAllDeclaration;
import {sheetsPackedSelection, sheetsPackedFixturePaths} from './sheets-packed-cases.mjs';

test('Sheets release keeps the complete public acceptance suite by default', () => {
  const selection = sheetsPackedSelection([]);
  assert.equal(selection.directory, undefined);
  assert.equal(selection.rangeOnly, false);
  assert.deepEqual(selection.testArguments,
    ['adapters/connectors/sheets/test/sheets-packed.fixture.mjs']);
  assert(Object.isFrozen(selection)); assert(Object.isFrozen(selection.testArguments));
});

test('Sheets release narrows only the two existing range Commands with a supplied normal cohort', () => {
  const selection = sheetsPackedSelection(['--range-command-only', '--release-dir', '/fixture/release']);
  assert.equal(selection.directory, '/fixture/release');
  assert.deepEqual(selection.testArguments, ['--test-name-pattern=^Sheets range Command',
    'adapters/connectors/sheets/test/sheets-packed.fixture.mjs']);
});

test('Sheets release refuses ambiguous selectors instead of starting another producer or widening cases', () => {
  for (const args of [['--range-command-only'], ['--release-dir'],
    ['--release-dir', 'relative'], ['--release-dir', '/one', '--release-dir', '/two'],
    ['--range-command-only', '--range-command-only', '--release-dir', '/one'],
    ['--skip-source'], ['--release-dir=/fixture/release'],
    ['--range-command-only', '--release-dir', '/one', '--all']]) {
    assert.throws(() => sheetsPackedSelection(args));
  }
});

test('Sheets release fixture copies cover relative imports and use owned package entries', () => {
  const repository = new URL('../', import.meta.url);
  const copied = new Set(sheetsPackedFixturePaths);
  assert.equal(copied.size, sheetsPackedFixturePaths.length, 'Fixture copies must be unique');
  assert(copied.has('adapters/connectors/sheets/test/sheets-adopted-source.fixture.mjs'));
  assert(!copied.has('scripts/fixtures/native-https-site-adoption.mjs'));
  const owned = new Set(['@actql/node', '@actql/sdk', '@actql/sdk/host-port',
    '@actql/local-node', '@actql/local-node/http-host']);
  for (const path of copied) {
    const file = parse(readFileSync(new URL(path, repository), 'utf8'),
      {ecmaVersion: 'latest', sourceType: 'module'});
    for (const node of file.body) if (['ImportDeclaration', 'ExportNamedDeclaration',
      'ExportAllDeclaration'].includes(node.type) && (node as SourceDeclaration).source) {
      const specifier = (node as SourceDeclaration).source!.value as string;
      if (specifier.startsWith('.')) {
        assert(copied.has(posix.normalize(posix.join(dirname(path), specifier))),
          `Unshipped relative fixture: ${path} -> ${specifier}`);
      } else assert(specifier.startsWith('node:') || owned.has(specifier),
        `Unexpected product/ambient import: ${specifier}`);
    }
  }
});
