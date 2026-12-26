// Check independent connector admission and the bounded Source/Command plan.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {connectorManifestSelection} from './connector-manifest-selection.mjs';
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
assert.equal(connectorManifestSelection(root).some(entry => entry.name === 'fixture'), false);
const name = 'Explicit Source capture, original Command selection, acquired inputs and malformed Commands';
console.log(JSON.stringify({source, name, qualification: 'shared Source and Command owners in the source checkout'}));
assert.equal(runFocusedTests('moon', [
  '--target', 'js', '-j', '2',
  'src/query_integration/source_relation_keys_wbtest.mbt',
  'src/query_program/command_selected_source_preparation_test.mbt',
  'src/query_program/command_target_binding_test.mbt',
  'src/query_program/command_effect_test.mbt',
], {cwd: root, timeout: 120_000}), 0, name);
assert.equal(git(['rev-parse', 'HEAD']), source);
assert.equal(git(['status', '--porcelain']), '');
assert.deepEqual(digests(), before, 'the addition changes no Common implementation or execution authority');
console.log(JSON.stringify({source, unchangedCommonInputs: before.length,
  independentSourceCommand: selection, thirdCompute: 'separate check-connector-addition.mjs evidence required',
  installedDistribution: 'not established by this source-only acceptance'}));
