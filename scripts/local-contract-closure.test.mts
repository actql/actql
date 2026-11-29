import assert from 'node:assert/strict';
import test from 'node:test';
import {gunzipSync} from 'node:zlib';
import {readFileSync} from 'node:fs';
import {machineCid} from './actql-spec-family.mjs';
import {canonicalText, verifyIdentity} from './check-canonical-json.mjs';

type Digests = Record<string, string>;
type ContractSet = {version: string; contracts: string[]};
type Graph = {
  id: string;
  roots: string[];
  edges: Record<string, string[]>;
  kinds?: Record<string, string>;
  required_kinds?: Record<string, string>;
  identities?: Record<string, [string, string]>;
  cycles?: string;
  error?: string;
  expected?: string;
};
type Corpus = {
  version: string;
  cases: {id: string; envelope: ContractSet; expected_cid: string}[];
  rejections: {id: string; value: unknown}[];
  graphs: Graph[];
  handles: Digests;
};
type Barrier = {
  $defs: {value_contract: {oneOf: {properties: {type: {const: string}}}[]}};
};
type TextTime = {
  bound_derivation: Record<'nfkc' | 'case_fold', {unicode_data_cid: string}>;
  data_contract_cids: {regex_grammar_cid: string; timestamp_pattern_grammar_cid: string; unicode_data_cid: string};
  source_schema: unknown;
  source_schema_cid: string;
  evaluation_envelope_schema: unknown;
  evaluation_envelope_schema_cid: string;
  barrier_schema: Barrier;
  barrier_schema_cid: string;
  semantics: {regex_flags: string[]};
};
type TextTimeDependencies = {
  unicode_semantics: {data_cid: string; expansion: unknown};
  regex_grammar: {ast_schema_cid: string; replacement_ast_schema_cid: string};
  timestamp_pattern_grammar: {ast_schema_cid: string};
  regex_ast_schema: object;
  regex_replacement_ast_schema: object;
  timestamp_pattern_ast_schema: object;
};
function read<Value>(path: string): Value {
  return JSON.parse(readFileSync(new URL('../' + path, import.meta.url), 'utf8'));
}
const corpus = read<Corpus>('portability/corpus/local-contract-closure.json');
const registry = read<{
  schemas: {local_contracts: unknown};
  schema_cids: {local_contracts: string};
  reference_roles: {local_contracts: unknown; local_dependencies: Digests; local_computation: Digests};
  reference_graph: {source: string; slot: string; target: string}[];
}>('spec/contracts/actql-stage-contracts.json');
const textTimeBase = read<TextTime>('spec/dependencies/actql-text-time-base.json');
const textTimeDependencies = read<TextTimeDependencies>('spec/dependencies/actql-text-time-base-dependencies.json');

test('inherited Unicode data resolves the semantic and bound-law dependencies', () => {
  const data = read<{expansion: unknown; source_sha256: Digests; ccc: [number, number][]}>('spec/dependencies/actql-text-time-unicode-data.json');
  const expected = 'sha256:4a84a6d133b6282a5d50ba743ef8cab3fc87d4ccc91612663c5fc0d02f705dd4';
  assert.equal(machineCid(data), expected);
  assert.equal(textTimeDependencies.unicode_semantics.data_cid, expected);
  for (const name of ['nfkc', 'case_fold'] as const) {
    assert.equal(textTimeBase.bound_derivation[name].unicode_data_cid, expected);
  }
  assert.deepEqual(data.expansion, textTimeDependencies.unicode_semantics.expansion);
  const manifest = read<{sha256: Digests}>('vendor/unicode/16.0.0/manifest.json');
  for (const name of ['UnicodeData.txt', 'CaseFolding.txt', 'NormalizationTest.txt', 'LICENSE.txt']) {
    assert.equal(data.source_sha256[name], manifest.sha256[name]);
  }
  // Provenance metadata is part of the pinned body. This does not claim the
  // non-vendored DerivedNormalizationProps input was independently regenerated.
  assert.equal(data.source_sha256['DerivedNormalizationProps.txt'],
    '4d4c03892dea9146d674b686e495df2d55a28d071ac474041d73518f887abddc');
  const changed = structuredClone(data);
  changed.ccc[0][1]++;
  assert.notEqual(machineCid(changed), expected);
});

test('inherited text/time dependency edges resolve through explicit roles', () => {
  const bodies = textTimeDependencies;
  const edges: [string, object][] = [
    [textTimeBase.data_contract_cids.regex_grammar_cid, bodies.regex_grammar],
    [textTimeBase.data_contract_cids.timestamp_pattern_grammar_cid, bodies.timestamp_pattern_grammar],
    [textTimeBase.data_contract_cids.unicode_data_cid, bodies.unicode_semantics],
    [bodies.regex_grammar.ast_schema_cid, bodies.regex_ast_schema],
    [bodies.regex_grammar.replacement_ast_schema_cid, bodies.regex_replacement_ast_schema],
    [bodies.timestamp_pattern_grammar.ast_schema_cid, bodies.timestamp_pattern_ast_schema],
  ];
  for (const [expected, body] of edges) {
    assert.equal(machineCid(body), expected);
    assert.notEqual(machineCid({...body, unexpected: true}), expected);
  }
  assert.equal(Object.keys(bodies).length, edges.length);
  // This edge identifies Unicode semantics, not the underlying data table.
  assert.notEqual(bodies.unicode_semantics.data_cid, textTimeBase.data_contract_cids.unicode_data_cid);
  assert.equal(bodies.unicode_semantics.data_cid, textTimeBase.bound_derivation.nfkc.unicode_data_cid);
  assert.equal(bodies.unicode_semantics.data_cid, textTimeBase.bound_derivation.case_fold.unicode_data_cid);
});

test('the inherited text/time dependency preserves original ContentRef bytes beside its signed64 declaration extension', () => {
  const expected = 'sha256:ebae25fecbef6a2c79bdaa971f977d4bdcfb4c4c677b25bc9de6ec67354872e9';
  const vectors = read<{inheritedBarrier: {priorCid: string; currentCid: string; canonicalPreimage: string}}>(
    'portability/corpus/signed64-identities.json').inheritedBarrier;
  assert.equal(vectors.priorCid, expected);
  const retained = structuredClone(textTimeBase);
  assert.deepEqual(retained.barrier_schema.$defs.value_contract.oneOf.pop(),
    {type:'object', required:['type','nullable'], additionalProperties:false,
      properties:{type:{const:'bytes'},nullable:{type:'boolean'}}});
  retained.barrier_schema_cid = machineCid(retained.barrier_schema);
  verifyIdentity(retained, vectors.currentCid, vectors.canonicalPreimage);
  assert.equal(read<{inherited_text_time_profile_cid: string}>('spec/contracts/actql-expressions.json').inherited_text_time_profile_cid,
    machineCid(textTimeBase));
  assert.equal(Object.hasOwn(textTimeBase, 'contract_cid'), false);
  for (const key of ['source_schema', 'evaluation_envelope_schema', 'barrier_schema'] as const) {
    assert.equal(machineCid(textTimeBase[key]), textTimeBase[`${key}_cid`]);
  }
  // A profile envelope including its own CID is not the inherited preimage.
  assert.notEqual(machineCid({...textTimeBase, contract_cid: vectors.currentCid}), vectors.currentCid);
  const changed = structuredClone(textTimeBase);
  changed.semantics.regex_flags.push('i');
  assert.notEqual(machineCid(changed), vectors.currentCid);
});
const schema = {
  type: 'object', properties: {
    version: {const: 'actql-local-contracts/0.1'},
    contracts: {type: 'array', items: {type: 'string', pattern: '^sha256:[0-9a-f]{64}$'}, uniqueItems: true},
  }, required: ['version', 'contracts'], additionalProperties: false,
};

// Exact checks for this closed schema plus canonical set order, not a general
// JSON Schema interpreter and not proof of complete compiler root selection.
function admittedSet(value: unknown) {
  if (!value || Array.isArray(value) || typeof value !== 'object'
      || Object.keys(value).sort().join(',') !== 'contracts,version') return false;
  const {version, contracts} = value as {version: unknown; contracts: unknown};
  return version === schema.properties.version.const
    && Array.isArray(contracts)
    && (contracts as unknown[]).every((cid, i, xs) => typeof cid === 'string'
      && /^sha256:[0-9a-f]{64}$/.test(cid) && (i === 0 || (xs[i - 1] as string) < cid));
}

test('local contract set schema and reference roles identify one registered preimage', () => {
  assert.deepEqual(registry.schemas.local_contracts, schema);
  assert.equal(registry.schema_cids.local_contracts, machineCid(schema));
  assert.deepEqual(registry.reference_roles.local_contracts, {'contracts/*': 'external:interpreted-contract'});
  assert.equal(registry.reference_roles.local_dependencies.local_contract_closure_cid, 'local_contracts');
  assert.equal(registry.reference_roles.local_computation.local_contracts_cid, 'local_contracts');
  for (const [source, slot] of [['local_dependencies', 'local_contract_closure_cid'], ['local_computation', 'local_contracts_cid']]) {
    assert.deepEqual(registry.reference_graph.filter(edge => edge.source === source && edge.slot === slot).map(edge => edge.target), ['local_contracts']);
  }
});

test('fixed contract set identities preserve version and canonical order without a self-CID', () => {
  assert.equal(corpus.version, 'actql-local-contract-closure-vectors/0.1');
  for (const c of corpus.cases) {
    assert.ok(admittedSet(c.envelope), c.id);
    verifyIdentity(c.envelope, c.expected_cid);
    verifyIdentity({contracts: c.envelope.contracts, version: c.envelope.version}, c.expected_cid);
  }
  for (const c of corpus.rejections) assert.ok(!admittedSet(c.value), c.id);
});

// Abstract oracle over already interpreted reference positions. It intentionally
// does not discover dependencies by recursively scanning arbitrary JSON data.
function closure(graph: Graph) {
  const reached = new Set<string>();
  const active = new Set<string>();
  const pins = new Map<string, string>();
  const visit = (name: string): void => {
    if (!Object.hasOwn(graph.edges, name) || !Object.hasOwn(corpus.handles, name)) throw new Error('missing');
    if (graph.required_kinds?.[name] && graph.required_kinds[name] !== graph.kinds?.[name]) throw new Error('kind');
    const identity = JSON.stringify(graph.identities?.[name] ?? [name, '0.1']);
    if (pins.has(identity) && pins.get(identity) !== corpus.handles[name]) throw new Error('conflict');
    pins.set(identity, corpus.handles[name]);
    if (active.has(name)) {
      if (graph.cycles !== 'allow') throw new Error('cycle');
      return;
    }
    if (reached.has(name)) return;
    active.add(name);
    for (const dependency of graph.edges[name]) visit(dependency);
    active.delete(name);
    reached.add(name);
  };
  for (const root of graph.roots) visit(root);
  return {version: 'actql-local-contracts/0.1', contracts: [...new Set([...reached].map(name => corpus.handles[name]))].sort()};
}

test('contract selection retains transitive dependencies and omits unrelated Catalog members', () => {
  for (const graph of corpus.graphs) {
    if (graph.error) assert.throws(() => closure(graph), new RegExp(graph.error), graph.id);
    else {
      const expected = corpus.cases.find(c => c.id === graph.expected);
      assert(expected, graph.id);
      const actual = closure(graph);
      assert.equal(canonicalText(actual), canonicalText(expected.envelope), graph.id);
      verifyIdentity(actual, expected.expected_cid);
    }
  }
  assert.notEqual(corpus.cases[1].expected_cid, corpus.cases[2].expected_cid);
});

// Reconstruct the exact two-field migration from the retained introduction
// preimage. No historical file is rewritten and no current old-wire fallback
// is admitted.
test('the pre-ContentRef text/time body retains its distinct historical identity', () => {
  const predecessor: {records: Record<string, TextTime>} = JSON.parse(
    gunzipSync(readFileSync(new URL('./fixtures/pre-signed64-type-closure.json.gz', import.meta.url))).toString('utf8'));
  const historical = structuredClone(predecessor.records['spec/dependencies/actql-text-time-base.json']);
  assert.equal(historical.barrier_schema.$defs.value_contract.oneOf[7]
    .properties.type.const, 'content_ref');
  historical.barrier_schema.$defs.value_contract.oneOf[7]
    .properties.type.const = 'artifact_ref';
  historical.barrier_schema_cid =
    'sha256:e1f3e142a17b9ef081e76d7d038da645ce17a5a7fe37624fcc0ab4f60563de28';
  assert.equal(machineCid(historical.barrier_schema), historical.barrier_schema_cid);
  const historicalCID =
    'sha256:2d41f38bd3bf8217d9bc394b1ca2ed9dfe6695b0088cd6a489328dabdee61dcc';
  assert.equal(machineCid(historical), historicalCID);
  assert.notEqual(machineCid(textTimeBase), historicalCID);
});
