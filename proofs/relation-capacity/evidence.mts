import { createHash, type BinaryLike } from 'node:crypto';
import { readFileSync, readdirSync } from 'node:fs';
import { join, relative } from 'node:path';
import * as chain from '../relation-chain/evidence.mjs';
type CapacityScope = Pick<ReturnType<typeof chain.bindings>[number],'operation' | 'variant' | 'profile' | 'length'>;
type CapacityBinding = CapacityScope & {premises: readonly string[]; unresolved: readonly string[]; guarantee: string};
type ObservedScope = CapacityScope & {provider: string; children: string[]; observation: string};
type ObservedBinding = ObservedScope & {premises: string[]; unresolved: string[]; guarantee: string};
type ModelExecution = Readonly<{target: string; count: number; command: readonly string[]; summary: string}>;
type Source = ReturnType<typeof chain.snapshot>;
type Run = {passed: boolean; exit: number | null; sourceDigest: string; command: readonly string[]; count: number;
  target: string; artifacts?: Record<string,string>};
type Report = {target: string; source: Source; coverage: unknown; runs: Record<string,Run>};
type Inventory = {included: {id: string; status: string; source: string; symbols: string[]; additionalSources?: string[]}[]};

export const targets: typeof chain.targets = chain.targets;
export const artifacts: typeof chain.artifacts = chain.artifacts;
export const modelExecution: ModelExecution = Object.freeze({target: 'model', count: 14,
  command: Object.freeze([process.execPath, 'proofs/relation-capacity/check.mjs']),
  summary: 'Checked 14 capacity theorems, expected types and axiom dependencies; child/parent bounds are premises'});
export const modelObservationUnits = (output: string, exit: number | null): number => chain.modelObservationUnits(output, exit, modelExecution);
export const fixture = 'src/query_integration/relation_chain_capacity_wbtest.mbt';
export const identityFixture = 'src/execution_relation/relation_capacity_identity_wbtest.mbt';
const inventoryPath = 'proofs/relation-capacity/allocations.json';
export const inventoryDigest = '4cae7f2fbe916af6602c90f9b5bd13530e8f8a5e4a06511fc1b4fa623c7c5be6';
const clone = <T,>(x: T): T => JSON.parse(JSON.stringify(x));
const same = (a: unknown, b: unknown) => JSON.stringify(a) === JSON.stringify(b);
const reviewed = Object.freeze(chain.bindings().map(b => Object.freeze({
  operation: b.operation, variant: b.variant, profile: b.profile, length: b.length,
  provider: b.provider, entrypoint: 'bounded_relation_chain_capacity',
  children: clone(b.children),
  inventory: inventoryPath, observation: 'inventoried live allocation bytes with explicit bounds',
})));
export const premises: readonly string[] = Object.freeze([
  'complete unique physical allocation registry with stable nonnegative byte sizes',
  'all live allocations are covered by the frozen base/child/parent inventory',
  'base retained allocation bytes fit base.retained_bytes',
  'each child live allocation bytes fit child.retained_bytes + child.execution_bytes',
  'parent-control and uncovered edge allocation bytes fit count * 256 (UNPROVED)',
]);
export const unresolved: readonly string[] = Object.freeze([
  'individual child/base allocation upper bounds are assumed, not proved by composition',
  '256-byte parent allowance has no enumerated target-specific sizing derivation',
  'no production allocation census establishes exhaustive byte/identity correspondence',
  'retained descendants after Compute cleanup require the existing Host ownership/independent-copy contract',
  'GC/allocator overhead and process heap/RSS are outside this capacity unit',
]);
export const guarantee = 'conditional live-allocation upper bound under every declared premise';
export const coverage = (): {fixture: string; identityFixture: string; scopes: readonly ObservedScope[]} => ({ fixture, identityFixture, scopes: clone(reviewed) });
export const bindings = (): ObservedBinding[] => reviewed.map(scope => ({ ...clone(scope), premises: [...premises], unresolved: [...unresolved], guarantee }));
export function checkBindings(root: string, requested: readonly CapacityBinding[], {read = path => readFileSync(join(root, path))}: {read?: (path: string) => Buffer | string} = {}): void {
  if (!requested.length) throw new Error('Missing capacity bindings');
  for (const b of requested) {
    if (!reviewed.some(scope => (Object.keys(scope) as (keyof CapacityScope)[]).every(k => same(b[k], scope[k]))) ||
        !same(b.premises, premises) || !same(b.unresolved, unresolved) || b.guarantee !== guarantee) throw new Error('Unverified or overstated capacity scope');
  }
  const raw = read(inventoryPath);
  if (hash(raw) !== inventoryDigest) throw new Error('Frozen allocation inventory changed; explicit review required');
  const inventory: Inventory = JSON.parse(raw as unknown as string);
  if (!inventory.included.some(x => x.id === 'parent-control' && x.status.startsWith('UNPROVED'))) throw new Error('Missing parent allowance obligation');
  for (const entry of inventory.included) {
    const source = read(entry.source).toString('utf8');
    // The frozen inventory records the original direct-field spelling. Its
    // generic output dimensions are checked in the selected constructor below,
    // including the defaults that keep bounded literal recipes out of this scope.
    const scopedOutput = entry.id === 'base-retained' ? new Set([
      'count: rows.output_values.max_nodes.to_int64()',
      'count: rows.output_values.max_text_bytes.to_int64()',
    ]) : new Set();
    for (const symbol of entry.symbols) if (!scopedOutput.has(symbol) && !source.includes(symbol)) throw new Error(`Missing inventory connection ${symbol}`);
    for (const path of entry.additionalSources ?? []) read(path);
  }
  // Bind the current retained quote inside its actual selected constructor.
  // These are logical input dimensions, not a measured physical byte census.
  const capacitySource = chain.executableMoonSource(
    read('src/execution_relation/execution_capacity.mbt').toString('utf8'));
  const generic = chain.checkedInputFunction(capacitySource, 'generated_sequence_capacity');
  // The generic route still supplies BOTH original retained dimensions and
  // its separate metadata workspace. It cannot borrow bounded-child roots or
  // the bounded-only leaf recipe used by other constructors.
  const delegation = '{generated_sequence_capacity_with_roots(' +
    'generated,limits,measurement,' +
    'limits.rows.retained_entries.to_int64()+limits.rows.metadata_entries.to_int64(),' +
    'limits.rows.metadata_entries.to_int64(),false,)}';
  const capacity = chain.checkedInputFunction(capacitySource, 'generated_sequence_capacity_with_roots');
  const start = capacitySource.search(/\bfn\s+generated_sequence_capacity_with_roots\s*\(/u);
  const header = capacitySource.slice(start, capacitySource.indexOf('{', start)).replace(/\s+/gu, '');
  const retainedQuote = 'guardexecution_capacity_inventory_bytes([' +
    '{unit:CursorRootSlots,count:retained_roots,copies:1,},' +
    '{unit:ValueNodeSlots,count:ifliteral_output_nodes<0L{rows.output_values.max_nodes.to_int64()}' +
    'else{Int64::min(rows.output_values.max_nodes.to_int64(),literal_output_nodes,)},copies:1,},' +
    '{unit:DecodedTextBytes,count:ifliteral_output_text<0L{rows.output_values.max_text_bytes.to_int64()}' +
    'else{Int64::min(rows.output_values.max_text_bytes.to_int64(),literal_output_text,)},copies:1,},' +
    '])isSome(retained)&&';
  if (generic !== delegation || !capacity.includes(retainedQuote) ||
      !header.includes('literal_output_nodes?:Int64=-1L,literal_output_text?:Int64=-1L,') ||
      !capacity.includes('{unit:CursorRootSlots,count:metadata_scratch,copies:1,},') ||
      !capacity.includes('letleaf=ifbounded_single{bounded_leaf_fragment_capacity(generated,context,limits)}else{None}') ||
      !capacity.includes('Some({retained_bytes:retained,execution_bytes:execution,})')) {
    throw new Error('Missing current retained capacity quote connection');
  }
  // The reviewed scopes all start with TimeSeries, so the existing sum-of-child
  // model must not be silently applied to the built-in-only max-scratch branch.
  chain.checkBindings(root, chain.bindings(), {read: path => read(path).toString('utf8')});
  const source = read('src/connectors/local/selected_relation_provider.mbt').toString('utf8').replace(/\s+/gu, '');
  const module = chain.executableMoonSource(read('src/connectors/local/module.mbt').toString('utf8')).replace(/\s+/gu, '');
  // Extra selected-provider controls do not discharge the frozen parent
  // premise. Require the original floor plus a nonnegative shared tariff,
  // rather than freezing unrelated future fixed record counts.
  if (!/letlocal_provider_selection_recipe_field_bytes:Int64=@execution\.preparation_representation_cost\(\{record_headers:\d+L,reference_slots:\d+L,scalar_words:\d+L,owned_utf16_units:\d+L,owned_wire_bytes:\d+L,\},\)\.unwrap\(\)/u.test(module)) {
    throw new Error('Missing current capacity/cleanup custody connection');
  }
  for (const route of [
    'scratch+=child.execution_bytes',
    'letpreparation=ifcount>1{512L+local_provider_selection_recipe_field_bytes}else{0L}',
    'whilecleanup_index.val>=0{matchcleanup_managed_provider(state.children[cleanup_index.val]){Ok(true)=>cleanup_index.val-=1Ok(false)=>returnOk(false)Err(issue)=>returnErr(issue)}}state.current=Noneifstate.input_preparationisSome(cursor){cancel_relation_chain_inputs(cursor)}state.input_preparation=Nonestate.completed=[]state.children=[]reclaimed.val=true',
  ]) if (!source.includes(route)) throw new Error('Missing current capacity/cleanup custody connection');
}
const hash = (b: BinaryLike) => createHash('sha256').update(b).digest('hex');
const files = (path: string): string[] => readdirSync(path, { withFileTypes: true }).flatMap(e => e.isDirectory() ? files(join(path, e.name)) : e.isFile() ? [join(path, e.name)] : []);
export function snapshot(root: string): Source {
  const sources = { ...chain.snapshot(root).sources, ...Object.fromEntries(files(join(root, 'proofs/relation-capacity')).sort().map(path => [relative(root, path), hash(readFileSync(path))])) };
  return { digest: hash(JSON.stringify(sources)), sources };
}
export function validate(requested: readonly CapacityBinding[], report: Report, current: Source, target: string): (CapacityBinding & {kind: string; target: string})[] {
  if (!targets.includes(target) || report.target !== target || report.source.digest !== current.digest) throw new Error('Stale source or target');
  if (!requested.length || report.source.digest !== hash(JSON.stringify(report.source.sources)) ||
      report.source.sources[inventoryPath] !== inventoryDigest || current.sources[inventoryPath] !== inventoryDigest) throw new Error('Invalid source or frozen inventory receipt');
  // The reviewed execution scope is independent of caller bindings and report.
  for (const b of requested) if (!bindings().some(x => same(x, b))) throw new Error('Unverified or unconditional capacity claim');
  if (!same(report.coverage, coverage())) throw new Error('Unverified executed coverage');
  const expected = {
    lean: modelExecution.command,
    [`capacity-${target}`]: ['moon', 'test', fixture, '--target', target, '--deny-warn'],
    [`identity-${target}`]: ['moon', 'test', identityFixture, '--target', target, '--deny-warn'],
    [`ledger-${target}`]: ['moon', 'test', 'src/physical_resources/ledger_wbtest.mbt', '--target', target, '--deny-warn'],
  };
  for (const [id, command] of Object.entries(expected)) {
    const run = report.runs[id];
    if (!run?.passed || run.exit !== 0 || run.sourceDigest !== current.digest || !same(run.command, command)) throw new Error('Missing or unrelated execution');
    if (id === 'lean' && (run.target !== modelExecution.target || run.count !== modelExecution.count))
      throw new Error('Invalid model target or theorem count');
    if (id !== 'lean') {
      if (run.target !== target || run.count < (id.startsWith('capacity') ? 3 : 1) || !Object.keys(run.artifacts ?? {}).length) throw new Error('Unexecuted correspondence fixture');
      for (const [path, digest] of Object.entries(run.artifacts!)) if (current.builtArtifacts?.[path] !== digest) throw new Error('Stale artifact');
    }
  }
  return requested.map(b => ({ kind: 'derived', target, ...clone(b) }));
}
