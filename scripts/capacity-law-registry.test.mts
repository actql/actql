import assert from 'node:assert/strict';
import { test } from 'node:test';
import { readFileSync } from 'node:fs';
import { machineCid, type FamilyManifest } from './actql-spec-family.mjs';
import { validateRegistry, loadRegistry, renderRegistry, renderGuardLaws } from './capacity-law-registry.mjs';
import { valuesSchema } from './values-schema.mjs';

test('operation count checker law literals have semantic bodies, not only registry membership', () => {
  const bodies = [
    'actql-bound-values-law', 'actql-bound-relation-laws', 'actql-bound-join-laws',
    'actql-bound-window-laws', 'actql-bound-graph-laws', 'actql-bound-ranking-laws',
    'actql-bound-series-laws', 'actql-bound-graph-construction-laws',
  ];
  const covered = new Set();
  function visit(value: unknown): void {
    if (!value || typeof value !== 'object') return;
    if (typeof (value as {law_id?: string}).law_id === 'string') {
      assert.ok(!covered.has((value as {law_id?: string}).law_id), `duplicate body for ${(value as {law_id?: string}).law_id}`);
      covered.add((value as {law_id: string}).law_id);
    }
    for (const law of (value as {law_ids?: string[]}).law_ids ?? []) {
      assert.ok(!covered.has(law), `duplicate body for ${law}`);
      covered.add(law);
    }
    for (const child of Object.values(value)) visit(child);
  }
  for (const name of bodies.filter(name => name !== 'actql-bound-graph-laws')) {
    visit(JSON.parse(readFileSync(new URL(`../spec/contracts/${name}.json`, import.meta.url),'utf8')));
  }
  const graph: typeof import('../spec/contracts/actql-bound-graph-laws.json') = JSON.parse(readFileSync(new URL('../spec/contracts/actql-bound-graph-laws.json', import.meta.url),'utf8'));
  const classification = (JSON.parse(readFileSync(new URL(
    '../docs/reviews/2026-09-19-sga-veca-tea-local-coverage.json', import.meta.url),'utf8')) as typeof import('../docs/reviews/2026-09-19-sga-veca-tea-local-coverage.json')).current_graph_profile.classification;
  // The historical quantity body remains pinned and independently tested
  // below. Definition-selected MATCH and entity-to-row projection retain
  // applicable quantity rules. Projection uses the registered graph-* name.
  // Execution coverage does not establish a count-proof application. Traverse
  // (including Shortest) currently refuses count proofs; its separate limit
  // checker can validate conditional candidates without deriving their counts.
  // Construction has its separate keyed body.
  for (const [operation, law] of [
    ['match_nodes', 'actql.bound.match-nodes'],
    ['match_edges', 'actql.bound.match-edges'],
    ['node_rows', 'actql.bound.graph-node-rows'],
    ['edge_rows', 'actql.bound.graph-edge-rows'],
  ]) {
    assert.equal(classification[operation as keyof typeof classification], 'partial');
    assert.ok(graph.law_ids.includes(law));
    visit({law_id:law});
  }
  const source = readFileSync(new URL('../src/capacity_program_step/check.mbt',import.meta.url),'utf8');
  const emitted = new Set([...source.matchAll(/"(actql\.bound\.[a-z.-]+)"/g)].map(m => m[1]));
  assert.ok(emitted.size > 0);
  assert.deepEqual([...covered].sort(), [...emitted].sort(),
    'Current count laws must have semantic bodies; retired Graph rules must not be emitted');
});

type RankingSeriesVector = (
  | {rule: 'query'; queries: number; candidates: number | null; k: number}
  | {rule: 'merge'; inputs: number[]; k: number | null}
  | {rule: 'series'; duration: number; step: number}
  | {rule: 'calendar'; unit: 'day' | 'week' | 'month' | 'quarter' | 'year'}
) & {expected?: number; error?: string};

test('ranking and series semantic bodies and independent counts are pinned', () => {
  const family: FamilyManifest = JSON.parse(readFileSync(new URL('../spec/spec-family.json', import.meta.url), 'utf8'));
  const implementation = readFileSync(new URL('../src/pipeline_check_context/core_contracts.mbt', import.meta.url), 'utf8').replace(/\s+/g,' ');
  for (const [name, variant, cid] of [
    ['ranking','RankingCountRules','sha256:655fa88f2d24a15794a12abdbdc967f51517f5f92aa1316f74f6df1617fcf0c7'],
    ['series','SeriesCountRules','sha256:c85b84631add903652807808fc4faa9015e59cf9bfd0fb11bf170c85139dcf05'],
  ]) {
    const path = `spec/contracts/actql-bound-${name}-laws.json`;
    const body = JSON.parse(readFileSync(new URL(`../${path}`, import.meta.url),'utf8')) as {version: string; law_ids: string[]};
    assert.equal(machineCid(body),cid);
    for (const law of body.law_ids) assert.ok(loadRegistry().body.law_ids.includes(law));
    assert.ok(family.documents.flatMap(d => d.machine_contracts ?? []).some(r => r.path === path && r.pointer === '' && r.cid === cid && r.version === body.version));
    assert.ok(implementation.includes(`${variant} => "${cid}"`));
  }
  const corpus: {version: string; cases: RankingSeriesVector[]} = JSON.parse(readFileSync(new URL('../portability/corpus/bound-ranking-series.json', import.meta.url),'utf8'));
  assert.equal(corpus.version,'actql-bound-ranking-series-vectors/0.1');
  const min = (a: bigint,b: bigint) => a < b ? a : b;
  for (const v of corpus.cases) {
    let n;
    switch(v.rule) {
      case 'query': n = BigInt(v.queries)*(v.candidates === null ? BigInt(v.k) : min(BigInt(v.k),BigInt(v.candidates))); break;
      case 'merge': {
        const sum = v.inputs.reduce((n,x) => n+BigInt(x),0n);
        n = v.k === null ? sum : v.inputs.length ? min(BigInt(v.k),sum) : BigInt(v.k);
        break;
      }
      case 'series': n = (BigInt(v.duration)+BigInt(v.step)-1n)/BigInt(v.step); break;
      case 'calendar': {
        const days = 9999n*365n+9999n/4n-9999n/100n+9999n/400n;
        n = ({day:days,week:(days+6n)/7n,month:9999n*12n,quarter:9999n*4n,year:9999n})[v.unit]+2n;
        break;
      }
      default: assert.fail((v as {rule: string}).rule);
    }
    if(n > 9007199254740991n) assert.equal(v.error,'Overflow');
    else { assert.equal(v.error,undefined); assert.equal(n,BigInt(v.expected!)); }
  }
});

test('Graph count body fixes quantity transfers and independent selector arithmetic', () => {
  const path = 'spec/contracts/actql-bound-graph-laws.json';
  const body: typeof import('../spec/contracts/actql-bound-graph-laws.json') = JSON.parse(readFileSync(new URL(`../${path}`, import.meta.url), 'utf8'));
  const cid = 'sha256:2d71fa65e17dab552994446422b7e1d93a13e96b1376d060d21b1fc7a19ce50e';
  assert.equal(machineCid(body), cid);
  for (const law of body.law_ids) assert.ok(loadRegistry().body.law_ids.includes(law));
  const family: FamilyManifest = JSON.parse(readFileSync(new URL('../spec/spec-family.json', import.meta.url), 'utf8'));
  assert.ok(family.documents.flatMap(d => d.machine_contracts ?? []).some(r => r.path === path && r.pointer === '' && r.cid === cid && r.version === body.version));
  const implementation = readFileSync(new URL('../src/pipeline_check_context/core_contracts.mbt', import.meta.url), 'utf8');
  assert.ok(implementation.replace(/\s+/g, ' ').includes(`GraphCountRules => "${cid}"`));
  const corpus: typeof import('../portability/corpus/bound-graph.json') = JSON.parse(readFileSync(new URL('../portability/corpus/bound-graph.json', import.meta.url), 'utf8'));
  assert.equal(corpus.version, 'actql-bound-graph-vectors/0.1');
  for (const v of corpus.cases) {
    const [a,b] = v.inputs.map(BigInt);
    let n;
    switch (v.rule) {
      case 'preserve': case 'nearest_per_source': n = a; break;
      case 'sum': n = v.inputs.reduce((n,x) => n+BigInt(x),0n); break;
      case 'traverse': n = (a < b ? a : b)*b; break;
      case 'each_pair': n = a*b; break;
      case 'nearest_pair': n = 1n; break;
      default: assert.fail(v.rule);
    }
    if (n > 9007199254740991n) assert.equal(v.error,'Overflow');
    else { assert.equal(v.error,undefined); assert.equal(n,BigInt(v.expected!)); }
  }
});

test('Graph construction selects one definition-occurrence count body', () => {
  const path = 'spec/contracts/actql-bound-graph-construction-laws.json';
  const body: typeof import('../spec/contracts/actql-bound-graph-construction-laws.json') = JSON.parse(readFileSync(new URL(`../${path}`, import.meta.url), 'utf8'));
  const cid = 'sha256:4ce27912b3cf5638294b674614fcec2ee460e67846899a00585063e039167fb7';
  assert.equal(machineCid(body), cid);
  assert.equal(body.version, 'actql-bound-graph-construction-laws/0.1');
  assert.deepEqual(body.law_ids, ['actql.bound.graph-construction-nodes', 'actql.bound.graph-construction-edges']);
  for (const law of body.law_ids) assert.ok(loadRegistry().body.law_ids.includes(law));
  const family: FamilyManifest = JSON.parse(readFileSync(new URL('../spec/spec-family.json', import.meta.url), 'utf8'));
  assert.ok(family.documents.flatMap(d => d.machine_contracts ?? []).some(r =>
    r.path === path && r.pointer === '' && r.cid === cid && r.version === body.version));
  const generated = readFileSync(new URL('../src/pipeline_check_context/property_count.generated.mbt', import.meta.url), 'utf8');
  assert.ok(generated.includes(JSON.stringify(cid)));
  const quantities: typeof import('../spec/contracts/actql-bound-graph-laws.json') = JSON.parse(readFileSync(new URL('../spec/contracts/actql-bound-graph-laws.json', import.meta.url), 'utf8'));
  assert.ok(!/two endpoint nodes|legacy Graph constructor/.test(quantities.construction));
  assert.ok(!body.conditionality.includes('legacy Graph constructor'));
});

test('window count semantics and independent membership bounds are pinned', () => {
  const path = 'spec/contracts/actql-bound-window-laws.json';
  const body: typeof import('../spec/contracts/actql-bound-window-laws.json') = JSON.parse(readFileSync(new URL(`../${path}`, import.meta.url), 'utf8'));
  const cid = 'sha256:2ad08f2130caa35968ac9cdf660708693c5e14f021f7878d9965a5e1fff5ff78';
  assert.equal(machineCid(body), cid);
  for (const law of body.law_ids) assert.ok(loadRegistry().body.law_ids.includes(law));
  const family: FamilyManifest = JSON.parse(readFileSync(new URL('../spec/spec-family.json', import.meta.url), 'utf8'));
  assert.ok(family.documents.flatMap(d => d.machine_contracts ?? []).some(r => r.path === path && r.pointer === '' && r.cid === cid && r.version === body.version));
  const implementation = readFileSync(new URL('../src/pipeline_check_context/core_contracts.mbt', import.meta.url), 'utf8');
  assert.ok(implementation.replace(/\s+/g, ' ').includes(`WindowCountRules => "${cid}"`));
  const corpus: typeof import('../portability/corpus/bound-window.json') = JSON.parse(readFileSync(new URL('../portability/corpus/bound-window.json', import.meta.url), 'utf8'));
  assert.equal(corpus.version, 'actql-bound-window-vectors/0.1');
  for (const v of corpus.cases) {
    const valid = Number.isSafeInteger(v.size) && v.size > 0 && Number.isSafeInteger(v.offset)
      && (v.step === null ? v.kind === 'fixed' : Number.isSafeInteger(v.step) && v.step > 0);
    if (!valid) { assert.equal(v.error, 'InvalidOption'); continue; }
    const size = BigInt(v.size), step = BigInt(v.step ?? v.size);
    const factor = v.kind === 'fixed' ? 1n : (size + step - 1n) / step;
    const n = BigInt(v.input) * factor;
    if (n > 9007199254740991n) assert.equal(v.error, 'Overflow');
    else { assert.equal(v.error, undefined); assert.equal(n, BigInt(v.expected!)); }
  }
  // Independently enumerate closed-open memberships across negative and positive
  // grids; the maximum must attain, and never exceed, the proposed multiplier.
  for (let size = 1; size <= 12; size++) for (let step = 1; step <= 12; step++) {
    for (let offset = -3; offset <= 3; offset++) {
      let peak = 0;
      for (let t = -24; t <= 24; t++) {
        let count = 0;
        for (let n = -50; n <= 50; n++) {
          const start = offset + n * step;
          if (start <= t && t < start + size) count++;
        }
        peak = Math.max(peak, count);
      }
      assert.equal(peak, Math.ceil(size / step));
    }
  }
});

test('join count body is pinned and selected by the compiler', () => {
  const path = 'spec/contracts/actql-bound-join-laws.json';
  const body: typeof import('../spec/contracts/actql-bound-join-laws.json') = JSON.parse(readFileSync(new URL(`../${path}`, import.meta.url), 'utf8'));
  const cid = 'sha256:3812b044720bb6b0234a35547eb05a0fa3b720fe5b70fff0e75ef9760276a560';
  assert.equal(machineCid(body), cid);
  for (const law of body.law_ids) assert.ok(loadRegistry().body.law_ids.includes(law));
  const family: FamilyManifest = JSON.parse(readFileSync(new URL('../spec/spec-family.json', import.meta.url), 'utf8'));
  const owner = family.documents.find(d => d.spec_id === 'actql.protocol.contracts')!;
  assert.deepEqual(owner.machine_contracts!.filter(ref => ref.path === path), [{path,pointer:'',cid,version:body.version}]);
  const implementation = readFileSync(new URL('../src/pipeline_check_context/core_contracts.mbt', import.meta.url), 'utf8');
  assert.ok(implementation.replace(/\s+/g, ' ').includes(`JoinCountRules => "${cid}"`));
});

test('independent join bound vectors cover outer emptiness and conditional uniqueness', () => {
  const corpus: typeof import('../portability/corpus/bound-join.json') = JSON.parse(readFileSync(new URL('../portability/corpus/bound-join.json', import.meta.url), 'utf8'));
  assert.equal(corpus.version, 'actql-bound-join-vectors/0.1');
  for (const v of corpus.cases) {
    const l = BigInt(v.left), r = BigInt(v.right);
    const lu = v.unique === 'left' || v.unique === 'both';
    const ru = v.unique === 'right' || v.unique === 'both';
    let n;
    if ((lu || ru) && l > 0n && r > 0n && v.kind !== 'asof') {
      switch (v.kind) {
        case 'inner': n = lu && ru ? (l < r ? l : r) : ru ? l : r; break;
        case 'left': n = ru ? l : l + r - 1n; break;
        case 'full': n = l + r; break;
        case 'semi': case 'anti': n = l; break;
        default: assert.fail(v.kind);
      }
    } else {
      switch (v.kind) {
        case 'inner': n = l * r; break;
        case 'left': n = l * (r || 1n); break;
        case 'full': n = l === 0n ? r : r === 0n ? l : l === 1n || r === 1n ? l + r : l * r; break;
        case 'semi': n = r === 0n ? 0n : l; break;
        case 'anti': case 'asof': n = l; break;
        default: assert.fail(v.kind);
      }
    }
    if (n > 9007199254740991n) assert.equal(v.error, 'Overflow');
    else { assert.equal(v.error, undefined); assert.equal(n, BigInt(v.expected!)); }
  }
});

test('join bounds dominate every small matching relation including unmatched rows', () => {
  // Enumerate match incidence, not a product join implementation. Vertices are
  // row occurrences, so identical values do not erase multiplicity.
  for (let l = 0; l <= 3; l++) for (let r = 0; r <= 3; r++) {
    for (let mask = 0; mask < 2 ** (l * r); mask++) {
      const left = Array(l).fill(0), right = Array(r).fill(0);
      let matches = 0;
      for (let i = 0; i < l; i++) for (let j = 0; j < r; j++) {
        if (mask & (1 << (i * r + j))) { left[i]++; right[j]++; matches++; }
      }
      const missingLeft = left.filter(n => n === 0).length;
      const missingRight = right.filter(n => n === 0).length;
      const actual = {inner:matches, left:matches + missingLeft,
        full:matches + missingLeft + missingRight, semi:l - missingLeft, anti:missingLeft};
      const bounds = {inner:l*r, left:l*Math.max(1,r),
        full:l === 0 ? r : r === 0 ? l : l === 1 || r === 1 ? l+r : l*r,
        semi:r === 0 ? 0 : l, anti:l};
      for (const kind of Object.keys(actual) as (keyof typeof actual)[]) assert.ok(actual[kind] <= bounds[kind]);
      // Unique left keys mean at most one matching left occurrence per right.
      const lu = right.every(n => n <= 1), ru = left.every(n => n <= 1);
      if (l && r && (lu || ru)) {
        assert.ok(actual.inner <= (lu && ru ? Math.min(l,r) : ru ? l : r));
        assert.ok(actual.left <= (ru ? l : l+r-1));
        assert.ok(actual.full <= l+r);
      }
    }
  }
});

test('common Relation count semantics have a registered body distinct from classification', () => {
  const path = 'spec/contracts/actql-bound-relation-laws.json';
  const body: typeof import('../spec/contracts/actql-bound-relation-laws.json') = JSON.parse(readFileSync(new URL(`../${path}`, import.meta.url), 'utf8'));
  const cid = 'sha256:163a0d75d56310803ac755d5f4f02069f442651711209037d6e3f512954c97ab';
  assert.equal(machineCid(body), cid);
  assert.deepEqual(Object.keys(body).sort(), ['application','arithmetic','conditionality','rules','scope','unit','version']);
  assert.equal(body.unit, 'rows');
  assert.deepEqual(Object.keys(body.rules).sort(), ['append','global_group','preserve','take_top_k','unnest','unpivot']);
  for (const rule of Object.values(body.rules) as {law_ids?: string[]; law_id?: string}[]) {
    for (const law of rule.law_ids ?? (rule.law_id ? [rule.law_id] : [])) assert.ok(loadRegistry().body.law_ids.includes(law));
  }
  const family: FamilyManifest = JSON.parse(readFileSync(new URL('../spec/spec-family.json', import.meta.url), 'utf8'));
  const owner = family.documents.find(d => d.spec_id === 'actql.protocol.contracts')!;
  assert.deepEqual(owner.machine_contracts!.filter(ref => ref.path === path), [{path,pointer:'',cid,version:body.version}]);
  const implementation = readFileSync(new URL('../src/pipeline_check_context/core_contracts.mbt', import.meta.url), 'utf8');
  assert.ok(implementation.replace(/\s+/g, ' ').includes(`RelationCountRules => "${cid}"`));
});

test('independent common Relation count vectors preserve multiplicity and reject overflow', () => {
  const corpus: typeof import('../portability/corpus/bound-relation.json') = JSON.parse(readFileSync(new URL('../portability/corpus/bound-relation.json', import.meta.url), 'utf8'));
  assert.equal(corpus.version, 'actql-bound-relation-vectors/0.1');
  const safe = (value: number) => { assert.ok(Number.isSafeInteger(value) && value >= 0); return BigInt(value); };
  for (const v of corpus.cases) {
    const inputs = v.inputs.map(safe);
    if (v.rule === 'unnest' && v.max_items === null) { assert.equal(v.error,'Unresolved'); continue; }
    let n;
    switch(v.rule) {
      case 'preserve': n = inputs[0]; break;
      case 'global_group': n = 1n; break;
      case 'clamp': { const k = safe(v.factor!); n = inputs.length ? (inputs[0] < k ? inputs[0] : k) : k; break; }
      case 'append': n = inputs[0] + inputs[1]; break;
      case 'multiply': n = inputs[0] * safe(v.factor!); break;
      case 'unnest': n = inputs[0] * safe(v.outer ? Math.max(1,v.max_items!) : v.max_items!); break;
      default: assert.fail(`unknown rule ${v.rule}`);
    }
    if(n > 9007199254740991n) assert.equal(v.error,'Overflow',v.name);
    else { assert.equal(v.error,undefined,v.name); assert.equal(n,safe(v.expected!),v.name); }
  }
});

test('compiler selects the registered bound transfer classification body', () => {
  const path = 'spec/contracts/actql-bound-transfer-laws.json';
  const body: typeof import('../spec/contracts/actql-bound-transfer-laws.json') = JSON.parse(readFileSync(new URL(`../${path}`, import.meta.url), 'utf8'));
  const cid = 'sha256:014682262d00c8435f300731e823e5b267ec66b78f980c765c4fd3772c68c911';
  assert.equal(machineCid(body), cid);
  assert.equal(body.operations.graph, 'carrier_specific');
  assert.ok(!Object.hasOwn(body.operations, 'property_graph'));
  assert.deepEqual(Object.keys(body).sort(), ['operations', 'version']);
  const family: FamilyManifest = JSON.parse(readFileSync(new URL('../spec/spec-family.json', import.meta.url), 'utf8'));
  const references = family.documents.flatMap(document => document.machine_contracts ?? []).filter(ref => ref.path === path);
  assert.ok(references.length > 0);
  for (const ref of references) assert.deepEqual(ref, {path, pointer: '', cid, version: body.version});
  const implementation = readFileSync(new URL('../src/pipeline_check_context/core_contracts.mbt', import.meta.url), 'utf8');
  assert.ok(implementation.replace(/\s+/g, ' ').includes(`BoundTransferRules => "${cid}"`));
});

test('values count law has a separately pinned semantic body', () => {
  const path = 'spec/contracts/actql-bound-values-law.json';
  const body: typeof import('../spec/contracts/actql-bound-values-law.json') = JSON.parse(readFileSync(new URL(`../${path}`, import.meta.url), 'utf8'));
  const cid = 'sha256:0e0f9b4b6585ab7b17bafe484e82f44cd8f3acc9eec5ef9329cea200237a7971';
  assert.equal(machineCid(body), cid);
  assert.equal(body.law_id, 'actql.bound.values');
  assert.equal(body.unit, 'rows');
  assert.ok(loadRegistry().body.law_ids.includes(body.law_id));
  const family: FamilyManifest = JSON.parse(readFileSync(new URL('../spec/spec-family.json', import.meta.url), 'utf8'));
  const owner = family.documents.find(document => document.spec_id === 'actql.protocol.contracts')!;
  assert.deepEqual(owner.machine_contracts!.filter(ref => ref.path === path), [{
    path, pointer: '', cid, version: 'actql-bound-values-law/0.1',
  }]);
  assert.notEqual(machineCid(loadRegistry().body), cid);
  const implementation = readFileSync(new URL('../src/pipeline_check_context/core_contracts.mbt', import.meta.url), 'utf8');
  assert.ok(implementation.replace(/\s+/g, ' ').includes(`ValuesCountLaw => "${cid}"`), 'stale compiler law body pin');
});

test('values wire byte law is separately owned and has independent measurement vectors', () => {
  const path = 'spec/contracts/actql-bound-values-wire-law.json';
  const law: typeof import('../spec/contracts/actql-bound-values-wire-law.json') = JSON.parse(readFileSync(new URL(`../${path}`, import.meta.url), 'utf8'));
  const cid = 'sha256:4c9bfcee52cbb204e8a00ca21e2e39b833cb298d517d498cc6002025cbf9156f';
  assert.equal(machineCid(law), cid);
  assert.equal(law.unit, 'bytes');
  assert.equal(law.law_id, 'actql.bound.values-wire');
  assert.ok(loadRegistry().body.law_ids.includes(law.law_id));
  const family: FamilyManifest = JSON.parse(readFileSync(new URL('../spec/spec-family.json', import.meta.url), 'utf8'));
  assert.deepEqual(family.documents.find(d => d.spec_id === 'actql.protocol.contracts')!.machine_contracts!.filter(r => r.path === path), [
    {path, pointer:'', cid, version:law.version},
  ]);
  const corpus: typeof import('../portability/corpus/bound-values-wire.json') = JSON.parse(readFileSync(new URL('../portability/corpus/bound-values-wire.json', import.meta.url), 'utf8'));
  assert.equal(corpus.version, 'actql-bound-values-wire-vectors/0.1');
  function structure(value: unknown): {nodes: number; depth: number} {
    if (value === null || typeof value !== 'object') return {nodes:1, depth:0};
    const children = Object.values(value).map(structure);
    return {nodes:1 + children.reduce((n, c) => n + c.nodes, 0), depth:1 + Math.max(0, ...children.map(c => c.depth))};
  }
  for (const v of corpus.cases) {
    assert.equal(Buffer.byteLength(JSON.stringify(v.rows), 'utf8'), v.bytes, v.name);
    assert.deepEqual(structure(v.rows), {nodes:v.nodes, depth:v.depth}, v.name);
  }
  assert.equal(machineCid(corpus.proof), corpus.proof_cid);
  const witness = {dependencies:[corpus.proof_cid], derivation:{op:'source'},
    law_id:law.law_id, role:'proven_upper_bound', source:{kind:'program', proof_cid:corpus.proof_cid, semantic_ref:corpus.proof.semantic_ref},
    unit:'bytes', value:25, version:'actql-bound-witness/0.1'};
  assert.equal(machineCid(witness), corpus.witness_cid);
  const limit = {author_guard_binding:'absent', breach:'fail',
    candidates:[{...witness,witness_cid:corpus.witness_cid}], effective_max:25,
    enforcement:'engine_atomic', subject_ref:corpus.resolved_limit.subject_ref,
    unit:'bytes',version:'actql-resolved-limit/0.1'};
  assert.equal(machineCid(limit),corpus.resolved_limit.cid);
  const full = {...limit,resolved_limit_cid:corpus.resolved_limit.cid};
  assert.equal(Buffer.byteLength(JSON.stringify(full)),corpus.resolved_limit.bytes);
  assert.deepEqual(structure(full),{nodes:corpus.resolved_limit.nodes,depth:corpus.resolved_limit.depth});
  const implementation = readFileSync(new URL('../src/pipeline_check_context/values_wire_bound.mbt', import.meta.url), 'utf8');
  assert.ok(implementation.includes(cid), 'stale applied-law pin');
});

test('whole values wire selection is audited against the closed Host policy fields', () => {
  // New fields require an explicit applicability decision, not silent omission.
  const {policy} = loadRegistry();
  assert.deepEqual(Object.keys(policy.schema.properties).sort(), [
    'max_aggregate_array_items','max_aggregate_string_bytes','max_analytic_frame_memberships',
    'max_analytic_input_wire_bytes','max_analytic_output_wire_bytes','max_analytic_partition_wire_bytes',
    'max_artifact_bytes','max_artifact_rows','max_effect_items',
    'max_file_listing_items',
    'max_graph_construction_edges','max_graph_construction_input_rows','max_graph_construction_nodes',
    'max_graph_input_edges','max_graph_input_nodes','max_graph_output_rows','max_graph_paths',
    'max_infer_items','max_model_input_tokens_per_item','max_model_request_bytes_per_item',
    'max_model_total_duration_ms','max_nested_value_bytes','max_nested_value_depth',
    'max_relation_output_rows','max_temporal_matches_per_key','max_temporal_output_rows','version',
  ]);
  // Per-string aggregate output is not the whole REL.values rows wire scope.
  assert.equal(policy.host_witness_laws.max_aggregate_string_bytes.unit, 'bytes');
  // Listing bounds a complete external Resource selection, not authored
  // REL.values rows or their encoded bytes. Do not substitute a generic
  // Relation output ceiling just because both quantities have unit rows.
  assert.deepEqual(policy.host_witness_laws.max_file_listing_items, {
    law_id: 'actql.host.file-listing-items', unit: 'rows',
  });
  const valuesBound = readFileSync(new URL(
    '../src/pipeline_check_context/values_wire_bound.mbt', import.meta.url), 'utf8');
  assert.ok(!valuesBound.includes('max_file_listing_items'));
  assert.deepEqual(Object.keys(valuesSchema().properties).sort(), ['rows','schema']);
  assert.equal(valuesSchema().additionalProperties, false);
});

test('independent values count vectors count row occurrences, not cell contents', () => {
  const corpus: typeof import('../portability/corpus/bound-values.json') = JSON.parse(readFileSync(new URL('../portability/corpus/bound-values.json', import.meta.url), 'utf8'));
  assert.equal(corpus.version, 'actql-bound-values-vectors/0.1');
  // This is only the authored row shape/count oracle. It does not bind or
  // validate cells, and a known count does not authorize execution.
  function count(rows: unknown) {
    assert.ok(Array.isArray(rows));
    let result = 0;
    for (const row of rows) {
      assert.ok(row !== null && typeof row === 'object' && !Array.isArray(row));
      result += 1;
    }
    return result;
  }
  for (const vector of corpus.cases) {
    assert.equal(count(vector.rows), vector.expected_rows, vector.name);
  }
  for (const rows of corpus.rejections) assert.throws(() => count(rows));
});

test('registry fixes its identity, rejects missing Host entries and malformed names', () => {
  const { body, policy } = loadRegistry();
  // Independent Node SHA-256 of the frozen baseline registry plus exactly
  // the contract/Host file-listing laws; existing rules are unchanged.
  assert.equal(validateRegistry(body, policy), 'sha256:ba723766dcfa42dd14880755fb5b679863f8cca2cef84e27928790b6e205ac19');
  assert.ok(body.law_ids.includes('actql.bound.text-rank'));
  for (const name of ['values', 'time-series', 'calendar-series']) {
    assert.ok(body.law_ids.includes(`actql.bound.${name}`));
  }
  const family: FamilyManifest = JSON.parse(readFileSync(new URL('../spec/spec-family.json', import.meta.url), 'utf8'));
  const owner = family.documents.find(document => document.spec_id === 'actql.protocol.contracts')!;
  assert.deepEqual(owner.machine_contracts!.filter(ref => ref.path === 'spec/contracts/actql-bound-law-registry.json'), [{
    path: 'spec/contracts/actql-bound-law-registry.json', pointer: '',
    cid: validateRegistry(body, policy), version: body.version,
  }]);
  for (const mutate of [
    value => { value.version = 'actql-bound-law-registry/1.0'; },
    value => { value.law_ids = []; },
    value => { value.law_ids.push(value.law_ids[0]); },
    value => { value.law_ids.reverse(); },
    value => { value.law_ids = value.law_ids.filter(id => id !== 'actql.host.relation-output'); },
    value => { value.law_ids[0] = ' actql.bound.append'; },
    value => { (value as typeof value & {extra: boolean}).extra = true; },
    value => { delete value.author_guard_laws.nest; },
    value => { value.author_guard_laws.nest.unit = 'nodes'; },
    value => { value.author_guard_laws.nest.law_id = 'actql.bound.take'; },
    value => { value.author_guard_laws.nest.field = 'max_hops'; },
  ] satisfies ((variant: typeof body) => void)[]) {
    const variant = structuredClone(body);
    mutate(variant);
    assert.throws(() => validateRegistry(variant, policy));
  }
  const generated = renderRegistry(body);
  for (const id of body.law_ids) assert.ok(generated.includes(`${JSON.stringify(id)} => Some(RegisteredLaw(law))`));
});

test('author guard source mappings preserve scope units and registered laws', () => {
  const {body} = loadRegistry();
  const expected = {
    join:['max_output_rows','rows','actql.guard.join-output'],
    cross_join:['max_output_rows','rows','actql.guard.join-output'],
    interval_join:['max_output_rows','rows','actql.guard.join-output'],
    nest:['max_items','array_items','actql.guard.nested-array-items'],
    array_agg:['max_items','array_items','actql.guard.array-aggregate'],
    string_agg:['max_bytes','bytes','actql.guard.string-aggregate'],
    sequence_matches:['max_matches_per_key','matches_per_key','actql.guard.sequence-matches'],
    sequence_output:['max_output_rows','rows','actql.guard.sequence-output'],
    components:['max_output_rows','rows','actql.guard.components-output'],
    traverse:['max_output_rows','rows','actql.guard.traverse-output'],
    shortest_path:['max_output_rows','rows','actql.guard.shortest-output'],
  };
  assert.deepEqual(Object.fromEntries(Object.entries(body.author_guard_laws).map(([scope,rule]) =>
    [scope,[rule.field,rule.unit,rule.law_id]])),expected);
  assert.ok(!body.law_ids.includes('actql.expression-fragment.capacity'));
  assert.equal(readFileSync(new URL('../src/pipeline_typing/guard_laws.generated.mbt',import.meta.url),'utf8'),renderGuardLaws(body));
});

// Complete published body at 06d8d56f7b34d1b82a06b4e7c766b97a14c42562.
// The adopted 50e98f change added only the two right-join bound rules.
test('join count history retains the complete pre-right body and only adopted additions', () => {
  const original: typeof import('./fixtures/bound-join-law-before-right.json') = JSON.parse(readFileSync(new URL(
    './fixtures/bound-join-law-before-right.json', import.meta.url), 'utf8'));
  assert.equal(machineCid(original),
    'sha256:75f9c5ce5188d28a2e3b42213e0fb3a479475c06e280eb02ef7b001a355d1600');
  const current: typeof import('../spec/contracts/actql-bound-join-laws.json') = JSON.parse(readFileSync(new URL(
    '../spec/contracts/actql-bound-join-laws.json', import.meta.url), 'utf8'));
  assert.equal(current.unrefined.right, 'R * max(1, L)');
  assert.equal(current.unique_refinement.right,
    'R if the left is unique; otherwise L + R - 1 when only the right is unique; zero input bounds use the unrefined rules');
  const retained = structuredClone(current);
  delete (retained.unrefined as {right?: string}).right;
  delete (retained.unique_refinement as {right?: string}).right;
  assert.deepEqual(retained, original, 'all other original law bodies remain exact');
  assert.notEqual(machineCid(current), machineCid(original),
    'the expanded body cannot retain its historical identity');
});

test('right join count law bounds every small incidence relation and retains zero-input rules', () => {
  // Enumerate row-occurrence matches independently of a product evaluator.
  // Right-preserved occurrences contribute one row even without a match.
  for (let l = 0; l <= 3; l++) for (let r = 0; r <= 3; r++) {
    let largest = 0, largestLeftUnique = 0, largestRightUnique = 0;
    for (let mask = 0; mask < 2 ** (l * r); mask++) {
      const left = Array(l).fill(0), right = Array(r).fill(0);
      let matches = 0;
      for (let i = 0; i < l; i++) for (let j = 0; j < r; j++) {
        if (mask & (1 << (i * r + j))) { left[i]++; right[j]++; matches++; }
      }
      const actual = matches + right.filter(n => n === 0).length;
      largest = Math.max(largest, actual);
      assert.ok(actual <= r * Math.max(1, l));
      // Unique left keys allow at most one left match for each right row.
      if (right.every(n => n <= 1)) {
        largestLeftUnique = Math.max(largestLeftUnique, actual);
        assert.ok(actual <= r);
      }
      if (left.every(n => n <= 1)) {
        largestRightUnique = Math.max(largestRightUnique, actual);
        assert.ok(actual <= (l && r ? l + r - 1 : r * Math.max(1, l)));
      }
    }
    assert.equal(largest, r * Math.max(1, l));
    assert.equal(largestLeftUnique, r);
    assert.equal(largestRightUnique, l && r ? l + r - 1 : r * Math.max(1, l));
  }
});
