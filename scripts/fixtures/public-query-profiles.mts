import {analyticOffsetCapacity} from './analytic-offset-source-input.mjs';

// These are installed acceptance ceilings, not observed input sizes or Host
// defaults. Preserve each corpus's declared envelope and the execution budget.
export const analyticPropertyCapacity = Object.freeze({
  max_analytic_frame_memberships: 10000,
  max_analytic_input_wire_bytes: 10000,
  max_analytic_output_wire_bytes: 10000,
  max_analytic_partition_wire_bytes: 10000,
});
export const analyticOrderCapacity = Object.freeze({
  max_analytic_frame_memberships: 10000,
  max_analytic_input_wire_bytes: 1048576,
  max_analytic_output_wire_bytes: 1048576,
  max_analytic_partition_wire_bytes: 1048576,
});
const profiles = new Map([
  ['standard', analyticPropertyCapacity],
  ['analytic-property', analyticPropertyCapacity],
  ['analytic-order', analyticOrderCapacity],
  ['analytic-offset', Object.freeze({...analyticOffsetCapacity})],
]);

// A Host cannot change its installation profile between requests. Partition
// fixtures before creating Hosts so a wider corpus never replaces a narrower
// corpus's limits. Each case, including refusals and failures, runs once.
type QueryKind = 'successes' | 'refusals' | 'executionFailures';
type ProfiledFixture = {name?: string; hostProfile?: string};
type FixturesByKind = Record<QueryKind, ProfiledFixture>;
type Profile = {name: string; capacity: NonNullable<ReturnType<typeof profiles.get>>};

export function publicQueryProfiles<Fixture extends ProfiledFixture>(
  inputs: Partial<Record<QueryKind, readonly Fixture[]>>,
): (Profile & {inputs: Record<QueryKind, Fixture[]>})[];
export function publicQueryProfiles<Fixtures extends FixturesByKind>(
  inputs: {readonly [Kind in QueryKind]?: readonly Fixtures[Kind][]},
): (Profile & {inputs: {[Kind in QueryKind]: Fixtures[Kind][]}})[];
export function publicQueryProfiles<Fixture extends ProfiledFixture>(
  inputs: Partial<Record<QueryKind, readonly Fixture[]>>,
) {
  const groups = new Map<string, {
    name: string;
    capacity: NonNullable<ReturnType<typeof profiles.get>>;
    inputs: Record<QueryKind, Fixture[]>;
  }>();
  for (const kind of ['successes', 'refusals', 'executionFailures'] as const) {
    for (const item of inputs[kind] ?? []) {
      const name = item.hostProfile ?? 'standard';
      const capacity = profiles.get(name);
      if (capacity === undefined) throw new Error(`Unknown public query profile: ${name}`);
      if (!groups.has(name)) groups.set(name, {name, capacity,
        inputs: {successes: [], refusals: [], executionFailures: []}});
      groups.get(name)!.inputs[kind].push(item);
    }
  }
  return [...groups.values()];
}
