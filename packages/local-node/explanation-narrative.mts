import {randomBytes} from 'node:crypto';
import {runtimeField, runtimeIsError, runtimeIsOk} from './adapters/host-common/compiler-binding.generated.mjs';
import {instantiate} from './_build/js/release/build/client_values_host_abi/client_values_host_abi.js';

import type {StaticExplanationNarrative} from './explanation-narrative.d.ts';

const fail = (code: string): never => {throw Object.assign(new Error(code), {code});};
let render: ReturnType<typeof instantiate>['clientValuesHostRenderStaticExplanation'] | undefined;

/** Present already disclosed canonical data through the installed Local runtime. */
export function renderStaticExplanationNarrative(wire: string, locale: 'en' | 'ja') {
  if (typeof wire !== 'string' || (locale !== 'en' && locale !== 'ja')) {
    fail('InvalidStaticExplanationNarrative');
  }
  render ??= instantiate({hashSeed: randomBytes(4).readInt32LE()}).clientValuesHostRenderStaticExplanation;
  const result = render(wire, locale);
  if (runtimeIsError(result) && runtimeField(result, 0) === 1) {
    fail('StaticExplanationNarrativeLimit');
  }
  if (!runtimeIsOk(result)) fail('InvalidStaticExplanationNarrative');
  return JSON.parse(runtimeField(result, 0) as string) as StaticExplanationNarrative;
}
