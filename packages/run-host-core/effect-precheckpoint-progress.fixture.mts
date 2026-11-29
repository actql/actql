import {mock} from 'node:test';
import * as actual from './dist/client_values_host_abi.js';

let calls = 0;
Reflect.set(globalThis, Symbol.for('actql.test.effect-progress-work'), {
  reset() {calls = 0;},
  count() {return calls;},
});
mock.module(new URL('./dist/client_values_host_abi.js', import.meta.url).href, {
  namedExports: {...actual,
    clientValuesHostInspectEffectTaskProgress(...args: Parameters<typeof actual.clientValuesHostInspectEffectTaskProgress>) {
      calls++;
      return actual.clientValuesHostInspectEffectTaskProgress(...args);
    }},
});
