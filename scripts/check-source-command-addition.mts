// Check independent connector admission and the bounded Source/Command plan.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {runFocusedTests} from './test-execution.mjs';

const root = fileURLToPath(new URL('../', import.meta.url));
const selection = process.argv[2] ?? '--scope=admission';
assert.equal(selection, '--scope=admission');
const git = (args: readonly string[]) => execFileSync('git', args, {cwd: root, encoding: 'utf8'}).trim();
assert.equal(git(['status', '--porcelain']), '', 'addition acceptance requires fixed clean source');
const source = git(['rev-parse', 'HEAD']);
const digests = () => git(['ls-files', '--', 'src', 'adapters/host-common', 'packages/local-node'])
  .split('\n')
  .map(path => [path, createHash('sha256').update(readFileSync(join(root, path))).digest('hex')]);
const before = digests();
const probes = [
  {name: 'Explicit independent Source and Command with exact Source capture', runner: 'node',
    args: ['scripts/independent-source-command-addition.test.mjs']},
  {name: 'Original Command selector, acquired input, and malformed Commands', runner: 'moon',
    args: ['--target', 'js', '-j', '2',
      'src/query_program/command_selected_source_preparation_test.mbt',
      'src/query_program/command_target_binding_test.mbt',
      'src/query_program/command_effect_test.mbt']},
];
for (const {name, runner, args} of probes) {
  console.log(JSON.stringify({source, name, qualification: 'shared Source and Command owners in the source checkout'}));
  assert.equal(runFocusedTests(runner, args, {cwd: root, timeout: 60_000}), 0, name);
}
assert.equal(git(['rev-parse', 'HEAD']), source);
assert.equal(git(['status', '--porcelain']), '');
assert.deepEqual(digests(), before, 'the addition changes no Common implementation or execution authority');
console.log(JSON.stringify({source, unchangedCommonInputs: before.length,
  independentSourceCommand: selection, thirdCompute: 'separate check-connector-addition.mjs evidence required',
  installedDistribution: 'not established by this source-only acceptance'}));
