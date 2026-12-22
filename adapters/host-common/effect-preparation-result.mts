import {runtimeIsError} from './compiler-binding.generated.mjs';
import {checked} from './runtime-result.mjs';

const refusals = new WeakSet<object>();
type WriteValueRefusal = Readonly<{field: string; kind: string; expected_type: string}>;
const writeValueRefusals = new WeakMap<object, WriteValueRefusal>();

export function retainEffectWriteValueRefusal(error: Error, refusal: WriteValueRefusal) {
  const {field, kind, expected_type} = refusal;
  writeValueRefusals.set(error, Object.freeze({field, kind, expected_type}));
}

export function effectWriteValueRefusal(error: unknown) {
  return error !== null && typeof error === 'object' ? writeValueRefusals.get(error) : undefined;
}

export const isEffectPreparationRefusal = (error: unknown) =>
  error !== null && typeof error === 'object' && refusals.has(error);

// Only use for a semantic check whose inputs have actually been observed.
// A checked JS bridge error alone says nothing about transport certainty. This
// marker neither grants dispatch nor proves physical stop or cleanup.
export function checkedEffectPreparation(result: unknown) {
  try {
    return checked(result);
  } catch (error) {
    if (runtimeIsError(result)) refusals.add(error as object);
    throw error;
  }
}

// Mark `error` as a definitive preparation refusal: a provider's refusal of a
// row that it decided from an observed reply before any send (for example a
// pre-send check that found the target is not what the Mapping writes).
// Transport failures, rate limits and other unobserved outcomes must not be
// marked. Like `checkedEffectPreparation`, this grants nothing.
export function refusedEffectPreparation<T>(error: T) {
  if (error === null || typeof error !== 'object') {
    throw new TypeError('InvalidEffectPreparationRefusal');
  }
  refusals.add(error as object);
  return error;
}
