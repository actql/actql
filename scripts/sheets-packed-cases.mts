// Select existing authored acceptance cases, never product behavior or limits.
import assert from 'node:assert/strict';
import {compositionReleaseDirectory} from './composition-release-input.mjs';

export const sheetsPackedTestFile = 'adapters/connectors/sheets/test/sheets-packed.fixture.mjs';
const rangeCommandPattern = /^Sheets range Command/u;

export const sheetsPackedFixturePaths = Object.freeze([
  'adapters/site-node/https-exchange-fixture.mjs',
  'adapters/site-node/combined-journal-close.fixture.mjs',
  'scripts/fixtures/configuration-wire.mjs',
  'scripts/fixtures/declared-source-environment.mjs',
  ...['sheets-api.fixture.mjs', 'sheets-public-acceptance.fixture.mjs', 'sheets-adopted-source.fixture.mjs',
    'sheets-range-program.fixture.mjs', 'sheets-clear-program.fixture.mjs', 'sheets-replay.fixture.mjs',
    'sheets-replay-packed.fixture.mjs', 'sheets-packed.fixture.mjs']
    .map(name => `adapters/connectors/sheets/test/${name}`),
]);

export function sheetsPackedSelection(argv: readonly string[]) {
  let rangeOnly = false;
  for (let index = 0; index < argv.length; index++) {
    if (argv[index] === '--range-command-only') {
      assert(!rangeOnly, 'Select the range Command cases once');
      rangeOnly = true;
    } else if (argv[index] === '--release-dir') {
      index++;
    } else {
      assert.fail('Use only --release-dir <absolute directory> and --range-command-only');
    }
  }
  const directory = compositionReleaseDirectory(argv);
  assert(!rangeOnly || directory !== undefined,
    'Range-only acceptance reuses an existing normal release; it never starts a producer');
  return Object.freeze({directory, rangeOnly});
}

export function sheetsPackedGroups(registered: readonly string[], rangeOnly: boolean) {
  assert.equal(new Set(registered).size, registered.length, 'Duplicate Sheets test registration');
  const midpoint = Math.ceil(registered.length / 2);
  const groups = rangeOnly ? [registered.filter(name => rangeCommandPattern.test(name))]
    : [registered.slice(0, midpoint), registered.slice(midpoint)];
  return groups.map(names => {
    assert(names.length > 0, 'Empty Sheets test selection');
    const exactNames = names.map(name => name.replace(/[.*+?^${}()|[\]\\]/gu, '\\$&'));
    return {names, args: [`--test-name-pattern=^(?:${exactNames.join('|')})$`, sheetsPackedTestFile]};
  });
}
