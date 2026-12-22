// Check independent connector admission and the bounded Source/Command plan.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {readFileSync, readdirSync} from 'node:fs';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {runFocusedTests} from './test-execution.mjs';

const root = fileURLToPath(new URL('../', import.meta.url));
const selection = process.argv[2] ?? '--scope=admission';
assert.equal(selection, '--scope=admission');
const git = (args: readonly string[]) => execFileSync('git', args, {cwd: root, encoding: 'utf8'}).trim();
assert.equal(git(['status', '--porcelain']), '', 'addition acceptance requires fixed clean source');
const source = git(['rev-parse', 'HEAD']);
const digests = () => {
  const result: [path: string, sha256: string][] = [];
  const visit = (path: string) => {
    for (const entry of readdirSync(join(root, path), {withFileTypes: true})) {
      const file = `${path}/${entry.name}`;
      if (entry.isDirectory()) visit(file);
      else if (entry.isFile()) result.push([file,
        createHash('sha256').update(readFileSync(join(root, file))).digest('hex')]);
    }
  };
  visit('src');
  // These are the original shared execution/authorization/recovery owners;
  // the independent connector is supplied through their existing table port.
  for (const path of ['adapters/host-node/installed-row-source.mjs', 'adapters/host-node/installed-row-effect.mjs',
    'adapters/host-node/installed-connectors.mjs', 'adapters/host-node/client-checkpoints.mjs',
    'packages/local-node/shared-local-host.mjs']) {
    result.push([path, createHash('sha256').update(readFileSync(join(root, path))).digest('hex')]);
  }
  return result.sort(([left], [right]) => left.localeCompare(right));
};
const before = digests();
const probes: ReadonlyArray<readonly [string, readonly string[]]> = [
  ['Explicit independent Source/Command and source capture',
    ['scripts/independent-source-command-addition.test.mjs']],
  ['Original Command selector, MIME, unknown and incomplete-driver refusals',
    ['adapters/host-node/installed-content-command-plan.test.mjs']],
];
for (const [name, args] of probes) {
  console.log(JSON.stringify({source, name, qualification: 'actual Common owners; independent explicit fixture connector; source consumer, not packed distribution'}));
  const status = runFocusedTests('node', args, {cwd: root, timeout: 60000});
  assert.equal(status, 0, name);
}
assert.equal(git(['rev-parse', 'HEAD']), source);
assert.equal(git(['status', '--porcelain']), '');
assert.deepEqual(digests(), before, 'the addition changes no Common implementation or execution authority');
console.log(JSON.stringify({source, unchangedCommonInputs: before.length,
  independentSourceCommand: selection, thirdCompute: 'separate check-connector-addition.mjs evidence required',
  installedDistribution: 'not established by this source-only acceptance'}));
