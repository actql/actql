import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';

// Stage 6, inventory sections A and C. Baseline: main 89aab937d3.
// Lower a ceiling in the same change that removes occurrences. Keep zeroes
// in the table so the check still catches a reintroduced selector or file.
const selectors = [
  ['selectInstalledCheckpointRoute', 3],
  ['installedCheckpointServices', 3],
  ['legacyCheckpointFields', 2],
  ['combinedSourceCheckpointFields', 2],
  ['checkpointRoute', 19],
  ['useCanonicalResult', 7],
  ['eligibleForCanonicalResult', 4],
  ['canonicalAccount', 2],
  ['requiresLegacyModelPreparation', 2],
  ['retainedEffectRoot', 6],
  ['configuredSourceOnly', 18],
  ['hasRetainedLegacyCheckpointJournal', 3],
  ['rejectLegacyHostControlRoot', 3],
  ['rejectCanonicalHostState', 5],
] as const;

const files = [
  ['client-checkpoint-held-deferral.mts', 1],
  ['client-checkpoint-held-recovery.mts', 1],
  ['client-checkpoint-computation-source.mts', 1],
  ['client-checkpoint-model-custody.mts', 1],
  ['effect-target-read-inventory.mts', 1],
  ['client-request-journal.mts', 1],
  ['client-request-journal-attempts.mts', 1],
  ['client-request-journal-submission-originals.mts', 1],
  ['client-relation-sample-adoption.mts', 1],
  ['client-observation-journal.mts', 1],
  ['sqlite-checkpoint-journal.mts', 1],
  ['sqlite-checkpoint-journal-storage.mts', 1],
  ['sqlite-checkpoint-journal-close.mts', 1],
  ['model-resume-state.mts', 1],
  ['model-resume-sqlite.mts', 1],
  ['client-submit.mts', 1],
] as const;

const nodeSettings = [
  ['answeringAuthorities', 27],
  ['effectRequiredClaims', 8],
  ['sweepPage', 12],
] as const;
const source = ['adapters', 'packages', 'src'];
const nodeOptionSources = ['adapters/host-node', 'packages/local-node', 'packages/node',
  ':!*.test.*', ':!**/fixtures/**', ':!*fixture.*'];
// The common gate and Workers have their own decision callback. Count the
// Node option's occurrences at its declaration and the checkpoint consumers.
const nodeDecideSources = [
  'adapters/host-node/embedded-local.mts',
  'adapters/host-node/client-checkpoints.mts',
  'adapters/host-node/client-checkpoint-computation-source.mts',
  'adapters/host-node/client-checkpoint-model-authorization.mts',
];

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
check('selector clientNodeAccountRequiresOriginalPreparation', 4, occurrences([
  'clientNodeAccountRequiresOriginalPreparation', 'client_node_account_requires_original_preparation',
], source));
for (const [file, ceiling] of files) {
  const path = `adapters/host-node/${file}`;
  check(`file ${path}`, ceiling, gitLines(['ls-files', '--', `:(top,literal)${path}`]));
}
for (const [name, ceiling] of nodeSettings) {
  check(`Node setting ${name}`, ceiling, occurrences([name], nodeOptionSources));
}
check('Node setting decide', 20, occurrences(['decide'], nodeDecideSources));
if (!process.exitCode) {
  console.log(`Legacy route ceilings match for ${selectors.length + 1} selectors, ${files.length} files, and ${nodeSettings.length + 1} Node settings.`);
}
