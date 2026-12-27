import {execFileSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';
import {prepareRuntimeModules} from './moon-runtime.mjs';

const cwd = fileURLToPath(new URL('../../', import.meta.url));
function run(command: string, args: readonly string[]) { execFileSync(command,args,{cwd,stdio:'inherit'}); }
run('node',['scripts/workers-composition.mjs']);
run('node',['scripts/workers-fixtures.mjs']);
run('node',['scripts/portable-stdlib.mjs']);
run('node',['--test','scripts/portable-stdlib.test.mjs']);
run('moon',['build','--target','js','--release','-j','2','src/client_values_host_abi']);
run('moon',['build','--target','js','--release','-j','2','src/connectors_workers_async_bridge']);
run('moon',['build','--target','js','--release','-j','2','src/workers_conformance']);
prepareRuntimeModules();
run('node',['scripts/build-sdk-package.mjs','--prepare']);
run('node',['adapters/workers/build.mjs']);
run('node',['--test', '--test-concurrency=1',
  'scripts/workers-composition.test.mjs',
  'adapters/workers/runtime.test.mjs',
  'adapters/workers/adopted-project-http.test.mjs',
  'adapters/workers/adopted-operator-effect.test.mjs',
  'adapters/workers/host-effect-http.test.mjs',
  'adapters/workers/model-http-transport.test.mjs',
  'adapters/workers/source-keyed-deadline.test.mjs',
  'adapters/workers/moon-runtime.test.mjs',
  'adapters/workers/artifact.test.mjs',
  'adapters/workers/phase-audit.test.mjs',
  'adapters/workers/conformance.test.mjs',
  'adapters/workers/core-conformance.test.mjs',
]);
