// New source is authored as TypeScript; the build emits its JavaScript. This
// check refuses tracked JavaScript outside the files that are kept as
// JavaScript on purpose: generated modules, consumer fixtures and the legacy
// Node Local host.
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {fileURLToPath, pathToFileURL} from 'node:url';

const allowedDirectory = 'adapters/host-node/';
const allowedPaths = new Set([
  'adapters/connectors-builtin-rela/strategy.generated.mjs',
  'adapters/connectors-builtin/installations.generated.mjs',
  'adapters/connectors-builtin/physical-engines.generated.mjs',
  'adapters/connectors-builtin/strategy.generated.mjs',
  'adapters/connectors-workers-async/strategy.generated.mjs',
  'adapters/connectors-workers/strategy.generated.mjs',
  // Existing component fixture relocated from the legacy Node host.
  'adapters/connectors/hubspot/test/hubspot-effect-material-capacity.actual.test.mjs',
  'adapters/host-common/compiler-binding.generated.mjs',
  'adapters/host-common/credential-scope-fields.generated.mjs',
  'adapters/host-common/installation-preparation-fields.generated.mjs',
  'adapters/host-common/ledger-contract.generated.mjs',
  'adapters/host-common/publication-action.mjs',
  'adapters/host-common/strategy-actions.mjs',
  'adapters/host-node/update-target-data.generated.mjs',
  'packages/client-wire/client-host.generated.js',
  'packages/client-wire/interactive-control.generated.js',
  'packages/client-wire/policy.generated.js',
  'packages/client-wire/publication.generated.js',
  'packages/coordinator-core/compiler-binding.generated.mjs',
  'packages/native-cli/lib/startup-platform.generated.mjs',
  'packages/provider-ai-sdk/_internal/bounded-response.mjs',
  'packages/provider-ai-sdk/_internal/compiler-binding.generated.mjs',
  'packages/provider-http/_internal/bounded-response.mjs',
  'packages/provider-http/_internal/compiler-binding.generated.mjs',
  'packages/provider-http/_internal/original-materials.mjs',
  'packages/run-host-core/compiler-binding.generated.mjs',
  'packages/run-host-core/managed-failure.mjs',
  'packages/run-host-core/publication-action.mjs',
  'packages/run-host-core/result-access.mjs',
  'packages/run-host-core/result-delivery-store.mjs',
  'packages/run-host-core/result-delivery.mjs',
  'packages/sdk/check-reason-catalog.generated.js',
  'packages/sdk/internal/checkpoint-answer-construction.generated.mjs',
  'packages/sdk/internal/checkpoint-answer-contract.generated.mjs',
  'packages/sdk/json-value-wire.generated.mjs',
  'packages/transfer-core/compiler-binding.generated.mjs',
  'scripts/fixtures/external-compute/consumer.mjs',
  'scripts/fixtures/external-installed/consumer.mjs',
  'scripts/fixtures/external-rest/fixture-source/adapters/host-node/fixtures/installed-family-process.fixture.mjs',
  'scripts/fixtures/external-rest/fixture-source/adapters/host-node/fixtures/installed-family-read.fixture.mjs',
]);
const javascriptExtension = /\.(?:js|cjs|mjs|jsx)$/iu;
const typedExtension = /\.(?:ts|cts|mts|tsx)$/iu;
const javascriptShebang = /^#![ \t]*(?:\S*\/)?(?:env[ \t]+(?:(?:-S|--split-string)[ \t]+)?)?(?:node|nodejs|bun|deno)(?:[ \t]|\r?$)/u;

function git(root: string, args: string[], permittedStatus = 0) {
  const result = spawnSync('git', args, {cwd: root, timeout: 20_000, maxBuffer: 16 * 1024 * 1024});
  if (result.error) throw result.error;
  assert(result.signal === null && (result.status === 0 || result.status === permittedStatus),
    `Cannot read Git ${args[0]} output: ${result.stderr.toString('utf8')}`);
  return result.stdout;
}

const records = (bytes: Buffer) => bytes.toString('utf8').split('\0').filter(Boolean);

/** Tracked JavaScript files, by extension or interpreter line, that are not allowed. */
export function unexpectedJavaScriptSources(root: string) {
  const candidates = new Map<string, boolean>();
  for (const row of records(git(root, ['ls-files', '--stage', '-z']))) {
    const separator = row.indexOf('\t'), path = row.slice(separator + 1);
    // Only regular files can be allowed; a link named like JavaScript is refused.
    if (javascriptExtension.test(path)) candidates.set(path, /^100(?:644|755) /u.test(row));
  }
  const interpreterLines = git(root, ['grep', '--cached', '--no-textconv', '-I', '-l', '-z', '-E', '-e',
    '^#!.*(node|nodejs|bun|deno)([[:space:]]|$)'], 1);
  for (const path of records(interpreterLines)) {
    if (candidates.has(path) || typedExtension.test(path)) continue;
    const initial = git(root, ['show', `:${path}`]).toString('utf8').split('\n', 1)[0];
    if (javascriptShebang.test(initial)) candidates.set(path, true);
  }
  return [...candidates].filter(([path, regular]) =>
    !regular || !(path.startsWith(allowedDirectory) || allowedPaths.has(path))).map(([path]) => path).sort();
}

if (process.argv[1] && pathToFileURL(process.argv[1]).href === import.meta.url) {
  const unexpected = unexpectedJavaScriptSources(fileURLToPath(new URL('../', import.meta.url)));
  for (const path of unexpected) console.error(`Unexpected tracked JavaScript source: ${path}`);
  if (unexpected.length) {
    console.error('Author the module as TypeScript, or add a deliberate JavaScript file to the list in this script.');
    process.exitCode = 1;
  } else console.log('Tracked JavaScript sources are limited to the allowed files.');
}
