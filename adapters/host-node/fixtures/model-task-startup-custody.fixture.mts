import {createRequire, registerHooks} from 'node:module';
import {initialControlImageReader} from '../../../scripts/client-bridge-mirrors.mjs';
import {linkedStartupModule} from './linked-startup-policy.fixture.mjs';

function requirePackageCustody(): typeof import('../initial-control-package-custody.cjs') {
  const require = createRequire(import.meta.url);
  const imageReader = new URL('../../../' + initialControlImageReader, import.meta.url).href;
  const hooks = registerHooks({load(url, context, nextLoad) {
    return url === imageReader
      ? {format: 'commonjs', source: linkedStartupModule(initialControlImageReader), shortCircuit: true}
      : nextLoad(url, context);
  }});
  try {
    return require('../initial-control-package-custody.cjs');
  } finally {
    hooks.deregister();
  }
}

export default requirePackageCustody();
