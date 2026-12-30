// Preparation/closure controls only. These do not start a Host or a provider.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {dirname, posix} from 'node:path';
import test from 'node:test';
import {parse} from 'acorn';
import type {ExportNamedDeclaration, ImportDeclaration, ExportAllDeclaration} from 'acorn';
type SourceDeclaration = ImportDeclaration | ExportNamedDeclaration | ExportAllDeclaration;
import {sheetsPackedSelection, sheetsPackedFixturePaths, sheetsPackedGroups, sheetsPackedTestFile}
  from './sheets-packed-cases.mjs';

const registrations = ['Sheets clear (Local)', 'Sheets clear (HTTPS)', 'Sheets range Command [read]',
  'Sheets range Command [apply]', 'Sheets append across restart'];

function selectNames(args: readonly string[]) {
  const [pattern, file] = args;
  assert.equal(file, sheetsPackedTestFile);
  const selected = new RegExp(pattern.slice('--test-name-pattern='.length), 'u');
  return registrations.filter(name => selected.test(name));
}

test('Sheets release keeps the complete public acceptance suite by default', () => {
  const selection = sheetsPackedSelection([]);
  assert.equal(selection.directory, undefined);
  assert.equal(selection.rangeOnly, false);
  const groups = sheetsPackedGroups(registrations, selection.rangeOnly);
  assert.equal(groups.length, 2);
  assert.deepEqual(groups.map(group => selectNames(group.args)), groups.map(group => group.names));
  assert.deepEqual(groups.flatMap(group => group.names), registrations);
});

test('Sheets release narrows only the two existing range Commands with a supplied normal cohort', () => {
  const selection = sheetsPackedSelection(['--range-command-only', '--release-dir', '/fixture/release']);
  assert.equal(selection.directory, '/fixture/release');
  const [group] = sheetsPackedGroups(registrations, selection.rangeOnly);
  assert.deepEqual(selectNames(group.args), [registrations[2], registrations[3]]);
});

test('Sheets release refuses missing or duplicate test registrations', () => {
  assert.throws(() => sheetsPackedGroups([], false), /Empty Sheets/u);
  assert.throws(() => sheetsPackedGroups(['only one case'], false), /Empty Sheets/u);
  assert.throws(() => sheetsPackedGroups(['no range commands'], true), /Empty Sheets/u);
  assert.throws(() => sheetsPackedGroups(['duplicate', 'duplicate'], false), /Duplicate Sheets/u);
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
