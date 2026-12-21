// Shared executable registrations. Keep the existing scientific names; separate
// independent contracts without raising per-case or per-process time budgets.
const profiles = {
  graph: 'keyed constructor and TRAIL reach public Named Results through',
  'combined-graph-snapshots': 'Combined Journal Graph and Relation snapshots survive public',
  'combined-graph-cancellation': 'Combined Journal Graph cancellation waits for physical stop through public',
  'graph-projections': 'Graph row projections preserve presence through Store and public',
  'graph-definitions': 'Graph definition selection preserves typed rows through Store and public',
  'graph-labels': 'Graph label selection preserves typed rows through Store and public',
  'graph-traversal-modes': 'Graph traversal node modes preserve identity and depth through Store and public',
  'graph-traversal-selectors': 'Graph traversal node selectors preserve eligibility through Store and public',
  'presence-filter': 'presence filter survives Relation Store and public Named Results through',
  'presence-selection': 'presence selection sort and take survives Relation Store and public Named Results through',
  'selector-derive': 'selector property derive survives Relation Store and public Named Results through',
  'relation-subgraph': 'external Relation-selected subgraph survives Store reload and public Named Results through',
  'presence-keyed-distinct': 'presence keyed distinct survives Relation Store and public Named Results through',
  'presence-whole-distinct': 'presence whole-row distinct survives Relation Store and public Named Results through',
  'presence-group': 'presence group survives Relation Store and public Named Results through',
  'delta-application': 'complete Delta application survives Graph and Relation Store reload through',
  'delta-relation-composition': 'Delta Relation DISTINCT and GROUP survive Store reload through',
  'delta-diff': 'Graph diff Delta survives Relation Store reload and reapplication through',
  'graph-union': 'Graph union preserves occurrences and sparse rows through Store reload and public',
  'graph-graft': 'Graph graft preserves complete records through Store reload and public',
  'graph-reach': 'Graph Reach preserves typed selectors and depth through Store reload and public',
  'graph-shortest': 'Graph Shortest preserves selected paths through Store reload and public',
  'graph-mean': 'Graph Mean preserves explicit samples through Store reload and public',
  'graph-subtraction': 'Graph subtraction preserves typed records through Store reload and public',
};

export const graphPublicHostCases = Object.freeze(['local','remote'].flatMap(mode =>
  Object.entries(profiles).flatMap(([profile,title]) => profile === 'graph-mean'
    ? ['basic', 'asymmetric'].map(partition => Object.freeze({mode,profile,partition,
      name:`${title} ${mode}${partition === 'basic' ? '' : ' (asymmetric)'}`}))
    : [Object.freeze({mode,profile,name:`${title} ${mode}`})])));

export const graphPublicHostPattern = (name: string) => '^' +
  name.replace(/[.*+?^${}()|[\]\\]/gu, '\\$&') + '$';

// Traversal programs have no dependency on another Run. Give each program
// the same finite original without retaining previous fixtures' Results.
export function graphTraversalStateName(mode: string, index: number) {
  return `graph-traversal-${mode}-${index}`;
}

export function graphKeyedStateName(mode: string) {
  return `graph-keyed-${mode}`;
}

export function graphCombinedSnapshotStateName(mode: string) {
  return `combined-graph-snapshots-${mode}`;
}

export function graphCombinedCancellationStateName(mode: string) {
  return `combined-graph-cancellation-${mode}`;
}

export function graphProjectionStateName(mode: string) {
  return `graph-projections-${mode}`;
}

export function graphSelectorDeriveStateName(mode: string) {
  return `selector-derive-${mode}`;
}

export function graphPresenceStateName(profile: string, mode: string, empty: boolean) {
  return `${profile}-${mode}-${empty ? 'empty' : 'values'}`;
}

export const graphRelationSubgraphCases = [
  [false,false,false], [true,false,false], [false,true,false],
  [false,false,true], [true,false,true], [false,true,true],
] as const;

export function graphRelationSubgraphStateName(mode: string, index: number) {
  return `graph-relation-subgraph-${mode}-${index}`;
}

export const graphPresenceAggregationProfiles = [
  'presence-group', 'presence-keyed-distinct', 'presence-whole-distinct',
] as const;

export type GraphPresenceAggregationProfile = typeof graphPresenceAggregationProfiles[number];

export function isGraphPresenceAggregationProfile(value: string): value is GraphPresenceAggregationProfile {
  return graphPresenceAggregationProfiles.some(profile => profile === value);
}

export const graphRowSelectionProfiles = ['graph-definitions', 'graph-labels'] as const;

export type GraphRowSelectionProfile = typeof graphRowSelectionProfiles[number];

export function isGraphRowSelectionProfile(value: string): value is GraphRowSelectionProfile {
  return graphRowSelectionProfiles.some(profile => profile === value);
}

export function graphRowSelectionStateName(profile: GraphRowSelectionProfile, mode: string) {
  return `${profile}-${mode}`;
}

export const graphRemainingProfiles = [
  'delta-application', 'delta-relation-composition', 'delta-diff', 'graph-union', 'graph-graft',
  'graph-reach', 'graph-shortest', 'graph-mean', 'graph-subtraction',
] as const;
export type GraphRemainingProfile = typeof graphRemainingProfiles[number];

export function isGraphRemainingProfile(profile: string): profile is GraphRemainingProfile {
  return graphRemainingProfiles.some(candidate => candidate === profile);
}

export function graphRemainingStateName(profile: GraphRemainingProfile, mode: string, partition?: string) {
  return [profile, mode, partition].filter(part => part !== undefined).join('-');
}
