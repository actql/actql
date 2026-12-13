import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';

// Lower ceilings with the corresponding removal. Keep zero entries to
// prevent reintroducing a retired selector, submission handler, or journal.
const selectors = [
  ['selectInstalledCheckpointRoute', 0],
  ['installedCheckpointServices', 0],
  ['legacyCheckpointFields', 0],
  ['checkpointRoute', 0],
  ['useCanonicalResult', 0],
  ['eligibleForCanonicalResult', 0],
  ['canonicalAccount', 0],
  ['requiresLegacyModelPreparation', 0],
  ['hasRetainedLegacyCheckpointJournal', 0],
] as const;

const submitSymbols = [
  ['performClientSubmit', 8],
  ['checkLegacySubmitProfile', 4],
  ['checkLegacySubmitPreparation', 4],
  ['acceptLegacySubmitReply', 4],
] as const;

// The combined Journal shares the format, SQL and facility modules.
const files = [
  ['client-request-journal.mts', 1],
  ['client-request-journal-attempts.mts', 1],
  ['client-request-journal-records.mts', 1],
  ['client-request-journal-submission-originals.mts', 1],
  ['sqlite-checkpoint-journal.mts', 1],
  ['sqlite-checkpoint-journal-storage.mts', 1],
  ['sqlite-checkpoint-journal-close.mts', 1],
  ['sqlite-checkpoint-journal-wire.mts', 1],
  ['client-submit.mts', 1],
] as const;
const source = ['adapters', 'packages', 'src'];

const root = fileURLToPath(new URL('..', import.meta.url));
function gitLines(args: string[], noMatchesIsSuccess = false): string[] {
  const {status, error, stderr, stdout} = spawnSync('git', args, {cwd: root, encoding: 'utf8'});
  if (error) throw error;
  if (status === 1 && noMatchesIsSuccess) return [];
  if (status !== 0) throw new Error(`git ${args[0]} failed (${status}): ${stderr.trim()}`);
  return stdout === '' ? [] : stdout.trimEnd().split('\n');
}

function occurrences(names: string[], paths: string[]): string[] {
  return gitLines(['grep', '--no-color', '-I', '-n', '-o', '-F', '-w',
    ...names.flatMap(name => ['-e', name]), '--', ...paths], true);
}

function check(label: string, ceiling: number, matches: string[]) {
  const actual = matches.length;
  if (actual > ceiling) {
    console.error(`${label}: found ${actual}, ceiling ${ceiling}; remove the added occurrences.`);
    for (const match of matches) console.error(`  ${match}`);
    process.exitCode = 1;
  } else if (actual < ceiling) {
    console.error(`${label}: found ${actual}, ceiling ${ceiling}; lower the ceiling to ${actual}.`);
    process.exitCode = 1;
  }
}

for (const [name, ceiling] of selectors) {
  check(`selector ${name}`, ceiling, occurrences([name], source));
}
check('selector clientNodeAccountRequiresOriginalPreparation', 0, occurrences([
  'clientNodeAccountRequiresOriginalPreparation', 'client_node_account_requires_original_preparation',
], source));
for (const [file, ceiling] of files) {
  const path = `adapters/host-node/${file}`;
  check(`file ${path}`, ceiling, gitLines(['ls-files', '--', `:(top,literal)${path}`]));
}
for (const [name, ceiling] of submitSymbols) {
  check(`submit symbol ${name}`, ceiling, occurrences([name], source));
}
if (!process.exitCode) {
  console.log('Retired Host route ceilings match.');
}
