import {spawnSync} from 'node:child_process';
import {mkdirSync, writeFileSync} from 'node:fs';
import {deferredFunctionRuntime} from '../deferred-function-runtime.mjs';
import {runFocusedTests} from '../test-execution.mjs';

const [phase, ...args] = process.argv.slice(2);
switch (phase) {
  case 'build': {
    const result = spawnSync('moon', ['build', ...args], {stdio: 'inherit', timeout: 150000, killSignal: 'SIGTERM'});
    process.exitCode = result.status ?? 1;
    break;
  }
  case 'transform':
    for (const [name, target, minify] of [
      ['run-host-core', 'client_values_host_abi', true],
      ['coordinator-core', 'remote_coordinator_abi', false],
    ] as const) {
      mkdirSync(`packages/${name}/dist`, {recursive: true});
      writeFileSync(`packages/${name}/dist/${target}.js`,
        deferredFunctionRuntime(`_build/js/release/build/${target}/${target}.js`, {minify}));
    }
    break;
  case 'test':
    process.exitCode = runFocusedTests('node', args,
      {cwd: process.cwd(), timeout: 30000, killSignal: 'SIGTERM'});
    break;
  default:
    throw new Error('Expected compiler binding verification phase');
}
