import {explicitAggregateArrayCapacity} from './aggregate-array-capacity.mjs';
import {explicitAnalyticCapacity} from './order-window-source-input.mjs';
import {analyticOffsetCapacity} from './analytic-offset-source-input.mjs';
import {calendarSourceSuccesses, calendarSourceRefusals} from './calendar-source-input.mjs';
import {inUnnestLiteralArraySuccesses, inUnnestLiteralArrayRefusals} from './in-unnest-literal-array-source-input.mjs';
import {publicAqlFormatCases} from './public-aql-format-input.mjs';
import {sequenceSourceSuccesses, sequenceSourceRefusals} from './sequence-source-input.mjs';
import {temporalJoinSourceSuccesses, temporalJoinSourceRefusals} from './temporal-join-source-input.mjs';
import {timeSeriesPrimarySuccesses, timeSeriesPrimaryRefusals} from './time-series-primary-source-input.mjs';
import {vectorScalarSourceSuccesses, vectorScalarSourceRefusals} from './vector-scalar-source-input.mjs';
import {compositeVectorSuccesses, compositeVectorRefusals} from './composite-vector-source-input.mjs';
import {sourceRankingPublicSuccesses, sourceRankingPublicRefusals} from './source-ranking-public-input.mjs';
import {nearestCarrierPublicFixtures} from './nearest-carrier-public-input.mjs';
import {nearestCarrierFixtureDirectory} from './nearest-carrier-source-data.mjs';
import {nearestRequiredSuccesses, nearestRequiredRefusals} from './nearest-required-public-input.mjs';
import {nearestShorthandPublicFixtures} from './nearest-shorthand-public-input.mjs';
import {carrierPeerSuccesses, carrierPeerRefusals} from './carrier-peer-scope-public-input.mjs';
import type {PublicQuerySuccess} from './public-query-input.mjs';

export const adoptedVectorSuccesses = vectorScalarSourceSuccesses.map(item => ({
  ...item, hostProfile: 'file-vector',
  // Text without an explicit RESULT uses the shared Host's default main.
  results: item.format === 'json' ? item.results : {main: item.results.answer},
}));
export const adoptedVectorRefusals = vectorScalarSourceRefusals.map(item => ({
  ...item, hostProfile: 'file-vector',
}));

type AnswerCase = PublicQuerySuccess & {
  results: {answer: NonNullable<PublicQuerySuccess['results']>[string]};
};

function adoptTwoSourceCases(successes: readonly AnswerCase[], hostProfile: string, connector: string) {
  return successes.map(item => ({
    ...item, hostProfile,
    // Bind the same independent Programs to the declared File connection.
    text: item.format === 'json'
      ? item.text.replaceAll(`"connector":"${connector}"`, `"connector":"files/${connector}"`)
      : item.text,
    results: item.format === 'json' ? item.results : {main: item.results.answer},
  }));
}

export const adoptedCompositeSuccesses = adoptTwoSourceCases(
  compositeVectorSuccesses, 'file-composite-vector', 'composite_fixture');
export const adoptedCompositeRefusals = compositeVectorRefusals.map(item =>
  ({...item, hostProfile: 'file-composite-vector'}));
export const adoptedRankingSuccesses = adoptTwoSourceCases(
  sourceRankingPublicSuccesses, 'file-source-ranking', 'score_fixture');
export const adoptedRankingRefusals = sourceRankingPublicRefusals.map(item =>
  ({...item, hostProfile: 'file-source-ranking'}));

const nearestCarrier = await nearestCarrierPublicFixtures(nearestCarrierFixtureDirectory);
const nearestShorthand = nearestShorthandPublicFixtures();
function adoptNearestCases(cases: readonly AnswerCase[], profile: string) {
  return cases.map(item => ({
    ...item, hostProfile: item.format === 'json' ? 'source-free-nearest' : profile,
    results: item.format === 'json' ? item.results : {main: item.results.answer},
  }));
}

// Keep the three original fixture owners on independent Stores with the same
// policy. The required cases also hold their different physical File inputs.
export const adoptedNearestSuccesses = [
  ...adoptNearestCases([...nearestCarrier.successes.map(item => ({
    ...item, sourceReadCount: 2, sourceReadSessionCount: 2,
  })), ...nearestShorthand.successes], 'file-nearest'),
  ...([
    ['ties', 'file-nearest-ties'],
    ['empty', 'file-nearest-empty'],
    ['shared-producer', 'file-nearest-required'],
    ['relation-roles-omitted', 'file-nearest-required'],
  ] as const).flatMap(([name, profile]) => adoptNearestCases(
    nearestRequiredSuccesses.filter(item => item.name.startsWith(`nearest-required-${name}-`)), profile)),
  ...adoptNearestCases(carrierPeerSuccesses, 'file-carrier-peer-scope'),
];
export const adoptedNearestRefusals = [
  ...[...nearestCarrier.refusals, ...nearestShorthand.refusals].map(item => ({...item, hostProfile: 'file-nearest'})),
  ...nearestRequiredRefusals.map(item => ({...item, hostProfile: 'file-nearest-required'})),
  ...carrierPeerRefusals.map(item => ({...item, hostProfile: 'file-carrier-peer-scope'})),
];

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
const profiles = new Map<string, Readonly<Record<string, number>>>([
  ['standard', analyticPropertyCapacity],
  ['analytic-property', analyticPropertyCapacity],
  ['analytic-order', analyticOrderCapacity],
  ['analytic-offset', Object.freeze({...analyticOffsetCapacity})],
  ['calendar', {}],
  ['source-free-temporal', {}],
  ['source-free-syntax', {}],
  ['source-free-analytic-small', explicitAnalyticCapacity],
  ['source-free-array-small', explicitAggregateArrayCapacity],
  ['file-vector', {}],
  ['file-composite-vector', {}],
  ['file-source-ranking', {}],
  ['file-nearest', {}],
  ['file-nearest-required', {}],
  ['file-nearest-ties', {}],
  ['file-nearest-empty', {}],
  ['file-carrier-peer-scope', {}],
  ['source-free-nearest', {}],
]);
const adoptedSourceFreeProfiles = new Map([
  ...[...calendarSourceSuccesses, ...calendarSourceRefusals].map(({name}) => [name, 'calendar'] as const),
  ...[...sequenceSourceSuccesses, ...sequenceSourceRefusals, ...temporalJoinSourceSuccesses,
    ...temporalJoinSourceRefusals, ...timeSeriesPrimarySuccesses, ...timeSeriesPrimaryRefusals]
    .map(({name}) => [name, 'source-free-temporal'] as const),
  ...[...publicAqlFormatCases.successes, ...publicAqlFormatCases.refusals,
    ...inUnnestLiteralArraySuccesses.filter(item => item.name.startsWith('in-unnest-literal-array-') &&
      item.sourceReadCount === 0 && item.sourceReadSessionCount === 0),
    ...inUnnestLiteralArrayRefusals.filter(item => item.name.startsWith('in-unnest-literal-array-'))]
    .map(({name}) => [name, 'source-free-syntax'] as const),
]);

// A Host cannot change its installation profile between requests. Partition
// fixtures before creating Hosts so a wider corpus never replaces a narrower
// corpus's limits. Each case, including refusals and failures, runs once.
type QueryKind = 'successes' | 'refusals' | 'executionFailures';
type ProfiledFixture = {name?: string; hostProfile?: string};
type FixturesByKind = Record<QueryKind, ProfiledFixture>;
type Profile = {name: string; capacity: NonNullable<ReturnType<typeof profiles.get>>};

export function publicQueryProfiles<Fixture extends ProfiledFixture>(
  inputs: Partial<Record<QueryKind, readonly Fixture[]>>, sourceFreeProfiles?: boolean,
): (Profile & {inputs: Record<QueryKind, Fixture[]>})[];
export function publicQueryProfiles<Fixtures extends FixturesByKind>(
  inputs: {readonly [Kind in QueryKind]?: readonly Fixtures[Kind][]}, sourceFreeProfiles?: boolean,
): (Profile & {inputs: {[Kind in QueryKind]: Fixtures[Kind][]}})[];
export function publicQueryProfiles<Fixture extends ProfiledFixture>(
  inputs: Partial<Record<QueryKind, readonly Fixture[]>>, sourceFreeProfiles = false,
) {
  const groups = new Map<string, {
    name: string;
    capacity: NonNullable<ReturnType<typeof profiles.get>>;
    inputs: Record<QueryKind, Fixture[]>;
  }>();
  for (const kind of ['successes', 'refusals', 'executionFailures'] as const) {
    for (const item of inputs[kind] ?? []) {
      const adoptedProfile = sourceFreeProfiles && item.name !== undefined
        ? adoptedSourceFreeProfiles.get(item.name) : undefined;
      const name = adoptedProfile ?? item.hostProfile ?? 'standard';
      const capacity = profiles.get(name);
      if (capacity === undefined) throw new Error(`Unknown public query profile: ${name}`);
      if (!groups.has(name)) groups.set(name, {name, capacity,
        inputs: {successes: [], refusals: [], executionFailures: []}});
      groups.get(name)!.inputs[kind].push(item);
    }
  }
  return [...groups.values()];
}
