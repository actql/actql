import assert from 'node:assert/strict';
import {mutationIds, mutationContracts} from './mutation-inventory.mjs';
import {encode} from '../bounded-session/action-inputs.mjs';
import {createHash} from 'node:crypto';

// Compare the scientific experiment result, not merely the total test count
// and not incidental timing/stack text or a rewritten source/revision label.
// Source, original owner, raw assertion logs and restoration are checked at
// their independent receipt/image boundaries before this digest is accepted.
type MutationId = keyof typeof mutationContracts;

function registeredExperiment(value: unknown): value is MutationId {
  return typeof value === 'string' && Object.hasOwn(mutationContracts, value);
}

function checkExperiment(value: unknown): asserts value is Record<string, unknown> & {id: MutationId} {
  assert(value !== null && typeof value === 'object' && 'id' in value && registeredExperiment(value.id),
    'Changed/duplicate mutation experiment');
}

export function mutationObservation(result: unknown) {
  assert(result !== null && typeof result === 'object' && 'results' in result &&
    Array.isArray(result.results) && result.results.length === mutationIds.length, 'Incomplete mutation result');
  const entries: readonly unknown[] = result.results;
  const registered = entries.map(entry => { checkExperiment(entry); return entry; });
  assert.deepEqual(registered.map(entry => entry.id).sort(), [...mutationIds].sort(), 'Changed/duplicate mutation experiment');
  const observations = registered.map(entry => {
    const contract = mutationContracts[entry.id];
    for (const field of ['path', 'suite', 'filter'] as const) assert.equal(entry[field], contract[field], 'Wrong mutation experiment location/selection');
    assert(entry.target === 'js'); assert(entry.killed === true);
    assert(typeof entry.failureCount === 'number' && Number.isSafeInteger(entry.failureCount) && entry.failureCount > 0, 'No running-assertion detection');
    return {id: entry.id, ...contract, target: entry.target, killed: entry.killed, failureCount: entry.failureCount};
  }).sort((a, b) => a.id.localeCompare(b.id));
  return {observations, digest: createHash('sha256').update(`actql-mutation-scientific-observation/0.1\0${encode(observations)}`).digest('hex')};
}
