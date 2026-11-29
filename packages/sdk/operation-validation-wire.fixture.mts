import * as wire from '../client-wire/index.mjs';
export * from '../client-wire/index.mjs';

// Count completed calls to the real validators without caching or replacing results.
export const admissions = new Map<string, number>();
function count(name: string): void {
  admissions.set(name, (admissions.get(name) ?? 0) + 1);
}

function observe<Arguments extends unknown[], Result>(name: string,
  validate: (...args: Arguments) => Result): (...args: Arguments) => Result {
  return (...args) => {
    const result = validate(...args);
    count(name);
    return result;
  };
}

export const validClientAdmission = observe('validClientAdmission', wire.validClientAdmission);
export const validSubmissionAttempt = observe('validSubmissionAttempt', wire.validSubmissionAttempt);
export const validSubmissionLookup = observe('validSubmissionLookup', wire.validSubmissionLookup);
export const validRequestLookup = observe('validRequestLookup', wire.validRequestLookup);
export const validRequestCancellation = observe('validRequestCancellation', wire.validRequestCancellation);
export const validCancellationAttempt = observe('validCancellationAttempt', wire.validCancellationAttempt);
export const validCancellationLookup = observe('validCancellationLookup', wire.validCancellationLookup);
export const validDeliveryAttemptLookup = observe('validDeliveryAttemptLookup', wire.validDeliveryAttemptLookup);
export const validCheckOutcome = observe('validCheckOutcome', wire.validCheckOutcome);
export const validCheckpointPage = observe('validCheckpointPage', wire.validCheckpointPage);
export const validResultDescription = observe('validResultDescription', wire.validResultDescription);
export const validResolveItem = observe('validResolveItem', wire.validResolveItem);
export const validResolveResults = observe('validResolveResults', wire.validResolveResults);

// A separate empty selector probe is not response admission.
export function validCheckpointLookup(value: unknown, checkpointId: string) {
  const result = wire.validCheckpointLookup(value, checkpointId);
  const items = (value as {items?: {length?: number}} | null | undefined)?.items;
  count(items?.length === 0 ? 'checkpointSelectorProbe' : 'validCheckpointLookup');
  return result;
}
