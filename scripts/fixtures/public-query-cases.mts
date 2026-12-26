import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {encodeRetainedFixture} from './retained-fixture-values.mjs';

type NamedCase = {readonly name: string};
type SuccessCase = NamedCase & {readonly results?: Readonly<Record<string, unknown>>};
type ExecutionFailure = NamedCase & {readonly resultNames: readonly string[]};
type CaseKind = 'successes' | 'executionFailures' | 'refusals';
type Cases = {successes: SuccessCase; executionFailures: ExecutionFailure; refusals: NamedCase};
type Cohort<Items extends Cases> = {[Kind in CaseKind]: Items[Kind][]};
type CaseInputs<Items extends Cases> = {readonly [Kind in CaseKind]?: readonly Items[Kind][]};
type Offsets = Partial<Record<CaseKind, number>>;

export const portablePublicQueryPartCount = 6;
export const duckDbQueryJournalRecords = 1024;

// Shared controls appear in more than one independently authored corpus.
// A case name is also its request identity: equivalent controls run once;
// conflicting source or expectations must never be silently overwritten.
export function uniquePublicQueryCases<Item extends NamedCase>(cases: Iterable<Item>) {
  const unique = new Map<string, Item>();
  for (const item of cases) {
    if (unique.has(item.name)) {
      assert.deepEqual(item, unique.get(item.name),
        `Conflicting public query fixture: ${item.name}`);
    } else unique.set(item.name, item);
  }
  return [...unique.values()];
}

export function publicQueryCohorts<Items extends Cases>(inputs: CaseInputs<Items>) {
  const cohorts: Cohort<Items>[] = [];
  let current: Cohort<Items> = {successes: [], executionFailures: [], refusals: []};
  // Count distinct references before any content-address deduplication. The
  // Store owner allows 8R + 11 for publication; each read retains a grant,
  // attempt, two records and receipt, and describe retains one manifest grant.
  // Also reserve one fresh-process read/describe per Result for every case
  // (only the first/last are exercised), plus the existing String restart.
  const maxObjects = 10000;
  const publicationObjects = (results: number) => 8 * results + 11;
  // Each fresh delivery performs two complete prior-attempt scans. Keeping
  // N(N-1) <= 4096 bounds those admission scans across a cohort; this is a
  // harness work bound, not a product limit or an allowance for parallel work.
  const maxDeliveryContractVisits = 4096;
  const maxDeliveryAttempts = Math.floor((1 + Math.sqrt(1 +
    4 * maxDeliveryContractVisits)) / 2);
  const deliveryObjects = 5;
  const descriptionObjects = 1;
  let retainedObjectAllowance = 0;
  let deliveryAttemptAllowance = 0;
  for (const kind of ['successes', 'executionFailures', 'refusals'] as const) {
    for (const item of inputs[kind] ?? []) {
      const results = kind === 'successes'
        ? Math.max(1, Object.keys((item as SuccessCase).results ?? {answer: null}).length)
        : kind === 'executionFailures' ? Math.max(1, (item as ExecutionFailure).resultNames.length) : 0;
      const allowance = kind === 'refusals' ? 0 : publicationObjects(results) +
        results * (3 * deliveryObjects + 2 * descriptionObjects) +
        (item.name === 'sql' ? deliveryObjects : 0) +
        (item.name === 'exact-string-values' ? deliveryObjects + descriptionObjects : 0);
      const deliveries = 3 * results +
        (item.name === 'sql' ? 1 : 0) + (item.name === 'exact-string-values' ? 1 : 0);
      assert.ok(allowance <= maxObjects && deliveries <= maxDeliveryAttempts,
        `Public query case ${item.name} exceeds an indivisible cohort budget: ` +
        `${allowance}/${maxObjects} objects, ${deliveries}/${maxDeliveryAttempts} deliveries`);
      // The same authored failure can recur later in the full corpus. A
      // changed success inventory must not put both uses of its nonce in one
      // project. Split at the original occurrence before advancing it.
      const reusesNonce = kind !== 'refusals' && current[kind].some(entry => entry.name === item.name);
      if (retainedObjectAllowance !== 0 &&
          (retainedObjectAllowance + allowance > maxObjects ||
            deliveryAttemptAllowance + deliveries > maxDeliveryAttempts || reusesNonce)) {
        cohorts.push(current);
        current = {successes: [], executionFailures: [], refusals: []};
        retainedObjectAllowance = 0;
        deliveryAttemptAllowance = 0;
      }
      // Never split an authored multi-Result case or lower its own limits.
      (current[kind] as NamedCase[]).push(item);
      retainedObjectAllowance += allowance;
      deliveryAttemptAllowance += deliveries;
    }
  }
  if (Object.values(current).some(items => items.length > 0) || cohorts.length === 0) cohorts.push(current);
  for (const kind of ['successes', 'executionFailures', 'refusals'] as const) {
    assert.deepEqual(cohorts.flatMap(cohort => cohort[kind] as Items[CaseKind][]), inputs[kind] ?? [],
      'cohorts preserve every authored case in original order');
  }
  for (const cohort of cohorts) for (const kind of ['successes', 'executionFailures'] as const) {
    assert.equal(new Set(cohort[kind].map(item => item.name)).size, cohort[kind].length,
      'independent accepted cases cannot reuse a submission nonce within one cohort');
  }
  return cohorts;
}

// Partition whole original cohorts, including their original first/last Saved
// samples. Stable least-case-load assignment changes only CI ownership.
export function partitionPublicQueryProfiles<Items extends Cases, Profile extends {
  name: string; cohorts: readonly Cohort<Items>[];
}>(
  profiles: readonly Profile[], part: number | undefined,
  inventoryKeys: (profile: string, cohort: Cohort<Items>, offsets: Offsets) => string[],
) {
  assert.ok(part === undefined || Number.isInteger(part) &&
    part >= 1 && part <= portablePublicQueryPartCount, 'UnknownPackedPortablePart');
  const loads = Array(portablePublicQueryPartCount).fill(0) as number[],
    entries: {profile: Profile; cohort: Cohort<Items>; index: number; inventory: string[]; owner?: number}[] = [];
  for (const profile of profiles) {
    const offsets: Offsets = {};
    profile.cohorts.forEach((cohort, index) => entries.push({profile, cohort, index,
      inventory: inventoryKeys(profile.name, cohort, offsets)}));
  }
  // The first original cohort owns String restart and the serial ancillary
  // controls in part1. Seed each lane with an original success cohort so its
  // retained Saved control remains nonempty. Place remaining whole cohorts largest-first so the last
  // refusal-heavy cohort cannot overload an otherwise balanced lane.
  for (const [index, entry] of entries.slice(0, portablePublicQueryPartCount).entries()) {
    entry.owner = index + 1;
    loads[index] = entry.inventory.length;
  }
  for (const entry of entries.slice(portablePublicQueryPartCount).toSorted((a, b) =>
    b.inventory.length - a.inventory.length)) {
    const owner = loads.indexOf(Math.min(...loads));
    entry.owner = owner + 1;
    loads[owner] += entry.inventory.length;
  }
  return profiles.map(profile => {
    const selected = entries.filter(entry => entry.profile === profile &&
      (part === undefined || entry.owner === part));
    return {...profile, cohorts: selected.map(entry => entry.cohort),
      cohortIndexes: selected.map(entry => entry.index),
      cohortInventories: selected.map(entry => entry.inventory),
      inputs: Object.fromEntries((['successes', 'executionFailures', 'refusals'] as const).map(kind =>
        [kind, selected.flatMap(entry => (entry.cohort[kind] ?? []) as Items[CaseKind][])])) as Record<string, Items[CaseKind][]> & Cohort<Items>};
  }).filter(profile => profile.cohorts.length > 0);
}

// Actual transport inventory for both acceptance and its partition controls.
export const publicQueryInventoryKeys = (profile: string, inputs: CaseInputs<Cases>, offsets: Offsets = {}) =>
  (['successes', 'executionFailures', 'refusals'] as const)
  .flatMap(kind => {
    const offset = offsets[kind] ?? 0, values = inputs[kind] ?? [];
    offsets[kind] = offset + values.length;
    return values.map((item, index) => JSON.stringify([profile, kind, offset + index, item.name,
      createHash('sha256').update(encodeRetainedFixture(item)).digest('hex')]));
  });

// Select the existing current evidence protocols before the fixture CID is built.
export function configurePublicQueryEvidenceContracts(
  environment: {connector_capabilities: {capability_contract_cids?: string[]}[]},
) {
  environment.connector_capabilities[0].capability_contract_cids = [
    'sha256:47112468a7a5ff4ab42cc78e92dc667230a320ba3d9961bca3f738ae9f50c6f3',
  ];
}
