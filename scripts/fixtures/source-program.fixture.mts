import assert from 'node:assert/strict';
import {checked} from '../../adapters/host-common/runtime-result.mjs';
import type {CheckEnvironment} from '../../packages/run-host-core/dist/client_values_host_abi.js';
import type {declaredSourceFixtureEnvironment} from './declared-source-environment.mjs';

export const host: typeof import('../../packages/run-host-core/dist/client_values_host_abi.js') =
  await import(new URL('../../_build/js/release/build/client_values_host_abi/client_values_host_abi.js',
    import.meta.url).href);

export function admitFixtureEnvironment({wire, evidenceCid}: ReturnType<typeof declaredSourceFixtureEnvironment>) {
  const environment = host.clientValuesHostEnvironment(
    wire, evidenceCid, false, false, true, false, false, false, false, undefined);
  assert.ok(environment, 'Common must admit the complete Source environment');
  return environment;
}

export function assertPublishedSourceProgram(text: string, format: string, environment: CheckEnvironment,
  publication: string) {
  const wire = JSON.stringify({kind: 'aql', input: {text, format}, parameters: null});
  const intent = host.clientValuesHostSubmittedIntent(wire, 65536, 8192, 64);
  assert.ok(intent, format);
  assert.ok(checked(host.clientValuesHostPrepareSourceProgram(intent, environment, publication, undefined)), format);
}
