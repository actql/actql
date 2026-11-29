import {execFileSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';
import {runLocalCheck} from './local-checks-guard.mjs';

const root = fileURLToPath(new URL('../', import.meta.url));
const child = (name: string, args: string[]) => ({name, command: process.execPath,
  args: ['scripts/fixtures/check-js-compiler-bindings-child.mjs', ...args]});

console.log('Binding verification source: ' + execFileSync('git', ['rev-parse', 'HEAD'], {cwd: root, encoding: 'utf8'}).trim());
process.exitCode = await runLocalCheck({root, heavy: false, timeoutSeconds: 180, graceSeconds: 5, steps: [
  {name: 'private compiler binding freshness', command: process.execPath,
    args: ['scripts/generate-js-compiler-bindings.mjs', '--check']},
  {name: 'Owner action binding freshness', command: process.execPath,
    args: ['scripts/generate-js-action-bindings.mjs', '--check']},
  child('actual JS compiler and Owner probes', [
    'build', '--target', 'js', '--release', '-j', '1',
    'src/interface_binding_probe', 'src/interface_action_probe',
    'src/client_values_host_abi', 'src/remote_coordinator_abi',
  ]),
  child('normal runtime transform for the affected two product targets', ['transform']),
  child('actual compiled conversion and action counterexamples', [
    'test', 'scripts/js-compiler-binding-generation.test.mjs', 'scripts/js-compiler-binding-runtime.test.mjs',
    'scripts/js-action-binding-runtime.test.mjs', 'packages/run-host-core/reference-options.test.mjs',
    'adapters/host-common/publication-action.test.mjs', 'adapters/host-common/strategy-actions.test.mjs',
  ]),
]});
