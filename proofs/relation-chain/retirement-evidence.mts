import assert from 'node:assert/strict';

export const retirementModelExecution: Readonly<{
  target: 'model'; count: 55; command: readonly string[]; summary: string;
}> = Object.freeze({target: 'model', count: 55,
  command: Object.freeze([process.execPath, 'proofs/relation-chain/retirement-check.mjs']),
  summary: 'Checked 55 theorems, expected claim types and axiom dependencies'});
export const retirementFixture = 'src/connectors/local/relation_chain_lifetime_wbtest.mbt';
export const retirementPremises: readonly string[] = Object.freeze([
  'pending denotes an accepted completed and stopped intermediate child; not an arbitrary cancel request',
  'child cleanup true confirms execution reclamation; false or error keeps the same execution custody',
  'all chain steps satisfy the reviewed early-retirement eligibility predicate; no conservative family inheritance',
  'accepted output references and checked generations remain separate from execution scratch custody',
  'accepted child and metadata-control work preserves the original productive budget',
]);
export const retirementGuarantees: readonly string[] = Object.freeze([
  'every started child retains execution responsibility or a recorded retirement; repeated confirmed retirement is idempotent',
  'cleanup false or error blocks successor creation and preserves accepted intermediate output references',
  'successful intermediate retirement removes execution custody once without removing accepted output references',
  'admitted serial traces have at most one owed child execution; retained output allocations are not included in that count',
  'pending cancellation and terminal cleanup cannot start a successor or reenter Compute',
]);
export const retirementResidual: readonly string[] = Object.freeze([
  'finite existing built-in fixtures only; child semantics, identity binding and logical work remain local obligations',
  'one owed execution is not a physical live-allocation or RSS upper bound; retained output/cursor/closure sizing remains unproved',
  'active-child cancellation, delayed stop and arbitrary family callbacks require their own connection claims',
  'no GC completion, universal implementation refinement or all-provider liveness is derived',
]);
type RetirementScope = Readonly<{
  operation: string; variant: string; profile: string; length: readonly number[];
  stopContract: string; entrypoint: string; provider: string; children: readonly string[];
}>;
const reviewed: RetirementScope = Object.freeze({operation: 'builtin-chain/early-retirement', variant: 'accepted-intermediate-cleanup',
  profile: 'eight existing lifetime cases; numeric binding/groups/JOIN/Append and authored Values/UNNEST; completed generations retained',
  length: Object.freeze([2, 3, 4, 6]), stopContract: 'cancel-between-completed-children-preserves-cleanup-custody',
  entrypoint: 'bounded_relation_chain_execution_state',
  provider: 'src/connectors/local/selected_relation_provider.mbt', children: Object.freeze([retirementFixture])});
const clone = <T,>(value: T) => structuredClone(value);
export const retirementBindings = (): (RetirementScope & {premises: string[]; residual: string[]})[] => [{...clone(reviewed), premises: [...retirementPremises], residual: [...retirementResidual]}];
export const executedRetirementCoverage = (): {fixture: string; scopes: RetirementScope[]} => ({fixture: retirementFixture, scopes: [clone(reviewed)]});
type RetirementField = keyof typeof reviewed;
export const isRetirement = (binding: Partial<Record<RetirementField, unknown>> | null | undefined): boolean =>
  (Object.keys(reviewed) as RetirementField[]).every(key =>
    JSON.stringify(binding?.[key]) === JSON.stringify(reviewed[key]));
const names = Object.freeze([
  'built-in chains reclaim each intermediate execution and preserve exact outputs',
  'chain cancellation between reclaimed children does not start the next child',
  'intermediate cleanup false and error preserve child custody until parent retry',
  'cancelling pending intermediate cleanup preserves reclamation custody',
  'audited prefix releases scratch before conservative child custody',
  'Values and UNNEST chains reclaim scratch and preserve accepted output generations',
  'Values and UNNEST cleanup failures retain child custody and retry exactly once',
  'cancellation after reclaimed Values does not start UNNEST or publish unfinished output',
]);

// Connection review is scoped to these existing functions and fixture cases.
// Text guards plus executed finite tests are not a universal refinement proof.
export function checkRetirementConnection(read: (path: string) => string): void {
  const source = read(reviewed.provider);
  const begin = source.indexOf('fn reclaim_relation_chain_child(');
  const end = source.indexOf('fn bounded_relation_chain_execution_state(', begin);
  assert(begin >= 0 && end > begin, 'Missing reviewed retirement owner');
  const compact = (value: string) => value.replace(/\/\/[^\n]*/gu, '').replace(/\s+/gu, '')
    .replace(/,\)/gu, ')');
  const reclaim = compact(source.slice(begin, end));
  assert(reclaim.includes('guardstate.currentisSome(active)&&managed_provider_stopped(active)else'),
    'Missing completed-child physical-stop guard');
  assert(reclaim.includes('matchcleanup_managed_provider(active){Ok(true)=>{state.current=Nonestate.children=[]state.reclaiming=falseOk(true)}result=>result}'),
    'Missing success-only execution retirement and pending custody');
  assert(!reclaim.includes('state.completed='), 'Intermediate retirement clears accepted outputs');
  const route = compact(source.slice(end));
  assert(route.includes('ifcancelled.val&&state.pending{terminal.val=truereturnOk(managed_provider_stopped_poll(0L,0L))}'),
    'Missing scoped pending cancellation');
  // Review the pending-custody region rather than requiring the fallback match
  // to be its first statement. Owned finite cleanup can now make one funded
  // continuation and return; it must not admit a successor in that poll.
  const pendingStart = route.indexOf('ifstate.pending{');
  const inputStart = route.indexOf('letnext_inputs=', pendingStart);
  assert(pendingStart >= 0 && inputStart > pendingStart, 'Missing pending retirement boundary');
  const pending = route.slice(pendingStart, inputStart);
  assert(pending.includes('matchreclaim_relation_chain_child(state){Ok(true)=>()Ok(false)=>returnOk(managed_provider_waiting(0L,0L))Err(issue)=>{terminal.val=truereturnOk(managed_provider_failed(issue,0L,0L))}}'),
    'Missing pending reclamation custody before successor admission');
  assert(pending.includes('letfinite=ifstate.reclaiming{state.current.map(managed_provider_cleanup_continuation).unwrap_or(-1L)}else{-1L}') &&
    pending.includes('used.val+=1Lletchild=state.current.unwrap()matchreclaim_relation_chain_child(state)') &&
    pending.includes('ifmanaged_provider_cleanup_continuation(child)<=finite{') &&
    pending.includes('returnOk(managed_provider_continue(0L,1L))'),
  'Missing funded finite retirement continuation and successor boundary');
  assert(route.includes('letreclaimed_prefix=relation_chain_reclaimed_prefix(sequence,execution,measurement,family)'),
    'Missing reviewed retirement prefix selection');
  // Keep the all-eligible model scope. The adopted prefix selector is local to
  // the completed position; it does not admit conservative family suffixes.
  assert(route.includes('state.completed[state.position]=Some(output)state.position+=1state.pending=trueletreclaims_scratch=state.position<=reclaimed_prefixifreclaims_scratch{state.reclaiming=truematchreclaim_relation_chain_child(state){Ok(_)=>()Err(issue)=>{terminal.val=truereturnOk(managed_provider_failed(issue,progress,work))}}}else{state.current=None}'),
    'Missing accepted output before intermediate retirement');
  assert(route.includes('state.children.push(next)state.current=Some(next)state.pending=falsestate.input_preparation=None'),
    'Missing conservative successor execution custody');
  assert(route.includes('Ok(false)=>returnOk(false)Err(issue)=>returnErr(issue)'),
    'Missing parent cleanup retry custody');
  const fixture = read(retirementFixture);
  for (const name of names) assert(fixture.includes(`test "${name}"`), 'Missing independently reviewed retirement case');
  // This current mixed-chain counterexample does not satisfy the model's
  // all-eligible premise. Its adopted prefix optimization must still leave
  // the conservative suffix owned until the original parent cleanup ACK.
  const mixedStart = fixture.indexOf(`test "${names[4]}"`);
  const mixedEnd = fixture.indexOf('\ntest "', mixedStart + 1);
  const mixed = compact(fixture.slice(mixedStart, mixedEnd < 0 ? undefined : mixedEnd));
  assert(mixed.includes('assert_false(relation_chain_reclaims_completed_scratch(sequence))') &&
    mixed.includes('assert_eq(relation_chain_reclaimed_prefix(sequence,chain_lifetime_limits(),chain_lifetime_measurement(),[]),1)') &&
    mixed.includes('ifstate.pending{assert_eq(state.children.length(),0)assert_false(state.reclaiming)}') &&
    mixed.includes('assert_eq(state.children.length(),count-1)assert_true(cleanup_managed_provider(active).unwrap())assert_true(state.children.is_empty())assert_true(@execution.completed_output_available(source))'),
  'Missing conservative retirement scope and suffix custody counterexample');
}
