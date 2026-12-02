import {isDeepStrictEqual} from 'node:util';
import pythonCases from './fixtures/python-ordinary-operation-cases.json' with {type: 'json'};
import {integer, requireValue} from './operation-performance-sample-summary.mjs';

type Phase = 'issuance' | 'publication' | 'delivery';
type Group = Record<string, number>;
type PhaseWork = {commits: number; observedWrites: number; groups: readonly Group[]};

const durable = pythonCases.sqliteDurableWork;
const writeCount = (group: Readonly<Record<string, unknown>>) => Object.entries(group).reduce((total, [role, count]) => {
  requireValue(/^[a-z0-9_-]+$/u.test(role) && integer(count) && count > 0, 'Invalid fresh Run SQLite transaction groups');
  return total + count;
}, 0);
export const pythonSqliteDeliveryWriteCounts = Object.freeze(durable.delivery.map(writeCount));

function assessFreshWork(input: Readonly<Record<Phase, unknown>>,
  expectedIssuance: readonly unknown[], expectedDelivery: readonly unknown[]) {
  const phases = {} as Record<Phase, PhaseWork>;
  const durableWritesByGroup: number[] = [];
  for (const phase of ['issuance', 'publication', 'delivery'] as const) {
    const groups = input[phase];
    requireValue(Array.isArray(groups) && groups.length > 0 && groups.every(group =>
      group && typeof group === 'object' && !Array.isArray(group) && Object.keys(group).length > 0),
    'Invalid fresh Run SQLite transaction groups');
    const counts = (groups as Group[]).map(writeCount);
    const observedWrites = counts.reduce((total, count) => total + count, 0);
    requireValue(integer(observedWrites), 'Fresh Run SQLite transaction write count overflow');
    phases[phase] = {commits: counts.length, observedWrites, groups};
    durableWritesByGroup.push(...counts);
  }
  const issuance = phases.issuance.groups.filter(group =>
    Object.hasOwn(group, 'client_submitted_intent_custody') || Object.hasOwn(group, 'client_run_reference_index'));
  requireValue(isDeepStrictEqual(issuance, expectedIssuance), 'Fresh SQLite issuance differs from the original Run');
  const publication = phases.publication.groups.filter(group =>
    Object.hasOwn(group, 'publication_contract') || Object.hasOwn(group, 'client_submitted_intents'));
  const [index, terminal] = publication;
  requireValue(publication.length === 2 && index && Object.keys(index).every(name => durable.publication.indexRoles.includes(name)) &&
    (index.publication_contract ?? 0) > 0 && index.public_index === 1 && (index.result_schema ?? 0) <= 1 &&
    isDeepStrictEqual(terminal, durable.publication.terminal), 'Fresh SQLite publication differs from the original Result');
  requireValue(isDeepStrictEqual(phases.delivery.groups, expectedDelivery),
    'Fresh SQLite delivery differs from the original delivery roles');
  return {phases, durableWritesByGroup};
}

export function assessPythonFreshDurableWork(input: Readonly<Record<Phase, unknown>>) {
  return assessFreshWork(input, durable.issuance, durable.delivery);
}

export function assessPythonFreshOwnerPosition(ordered: unknown) {
  requireValue(Array.isArray(ordered) && ordered.every(group => group && typeof group === 'object' &&
    !Array.isArray(group) && Object.keys(group).length > 0), 'Invalid physical SQLite owner transaction sequence');
  // The physical owner binds issuance usage to the original custody write.
  // It also commits the egress clock with the original grant/attempt group.
  const issuance = [{...durable.issuance[0], client_submitted_intent_usage: 1}, durable.issuance[1]];
  const delivery = [{...durable.delivery[0], ...durable.delivery[1]}, durable.delivery[2]];
  const groups = ordered as readonly Group[];
  const publicationStart = groups.findIndex(group => Object.hasOwn(group, 'payload_record'));
  const deliveryStart = groups.length - delivery.length;
  requireValue(publicationStart > 0 && publicationStart < deliveryStart,
    'Physical SQLite owner did not retain ordered issuance, publication and delivery');
  return assessFreshWork({issuance: groups.slice(0, publicationStart),
    publication: groups.slice(publicationStart, deliveryStart), delivery: groups.slice(deliveryStart)}, issuance, delivery);
}

export function deliveryPopulation(count: number) {
  return {clockRecords: count, attemptLocators: count, terminalHeads: count};
}
