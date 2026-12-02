import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {updateTranslateInstrContracts, type translateInstrLaws, type TranslateInstrSchema} from './translate-instr-expression-contract.mjs';
type Contract = Parameters<typeof updateTranslateInstrContracts>;
type Input = [Contract[0] & {laws: Partial<Record<keyof typeof translateInstrLaws, typeof translateInstrLaws.translate & Record<string, string>>>}, Contract[1]];
type Embedding = [owner: 0 | 1, path: string, reference: string];
type SchemaScope = TranslateInstrSchema & {oneOf: TranslateInstrSchema[]};
type Kind = 'source' | 'node';
const names = ['translate', 'instr'] as const;
const grammar = 'function_name = "len" | "translate" | "instr" ;\n';
const bodies = (): Input => ['actql-expressions', 'actql-protocol-schemas']
  .map(name => JSON.parse(readFileSync(`spec/contracts/${name}.json`, 'utf8'))) as Input;
// Independent exhaustive list of existing owner embeddings and local refs.
const sources: [Embedding, ...Embedding[]] = [
  [0, 'schemas/expression/$defs/expression', 'expression'],
  [0, 'schemas/fragment/$defs/source_expression', 'source_expression'],
  [0, 'schemas/predicate_consumer/$defs/source_expression', 'source_expression'],
  [1, 'artifact_schemas/executable_plan/properties/execution_material/properties/program/$defs/predicate', 'value_expression'],
  [1, 'artifact_schemas/executable_plan/properties/execution_material/properties/program/$defs/value_expression', 'value_expression'],
  [1, 'artifact_schemas/plan_document/properties/plan/properties/execution_material/properties/program/$defs/predicate', 'value_expression'],
  [1, 'artifact_schemas/plan_document/properties/plan/properties/execution_material/properties/program/$defs/value_expression', 'value_expression'],
];
const nodes: Embedding[] = [
  [0, 'schemas/expression_node/$defs/expression', 'expression'],
  [0, 'schemas/fragment/$defs/machine_expression', 'machine_expression'],
  [0, 'schemas/predicate_consumer/$defs/machine_expression', 'machine_expression'],
];
const at = (input: Input, [owner, path]: Embedding): SchemaScope =>
  path.split('/').reduce<unknown>((v, key) => (v as Record<string, unknown>)[key], input[owner]) as SchemaScope;
const find = (scope: SchemaScope, kind: Kind, name: string) => scope.oneOf.find(v =>
  kind === 'source' ? v.required?.includes(name) : v.properties?.op?.const === name)!;
const ready = () => {
  const input = bodies();
  assert.deepEqual(updateTranslateInstrContracts(...input, grammar, true), {source: 14, node: 6});
  return input;
};

test('TRANSLATE/INSTR own exact exact authored-arity array shapes across all ten embeddings', () => {
  const input = ready();
  for (const [kind, paths] of [['source', sources], ['node', nodes]] as const) {
    for (const path of paths) for (const name of names) {
      const child = {$ref: `#/$defs/${path[2]}`};
      const body = {type: 'array', minItems: name === 'translate' ? 3 : 2, maxItems: name === 'translate' ? 3 : 4, items: child};
      const expected = kind === 'source'
        ? {type: 'object', additionalProperties: false, required: [name], properties: {[name]: body}}
        : {type: 'object', additionalProperties: false, required: ['op', 'body'], properties: {op: {const: name}, body}};
      assert.deepEqual(find(at(input, path), kind, name), expected);
    }
  }
  assert.equal(input[0].grammar_sha256, createHash('sha256').update(grammar).digest('hex'));
  const before = structuredClone(input);
  updateTranslateInstrContracts(...input, grammar);
  assert.deepEqual(input, before);
  updateTranslateInstrContracts(...input, grammar, true);
  assert.deepEqual(input, before);
});

test('TRANSLATE/INSTR laws independently preserve exact scalars domains and authored omission', () => {
  const laws = ready()[0].laws;
  for (const law of [laws.translate!, laws.instr!]) {
    assert.match(law.signature, /No implicit conversion/u);
    assert.match(law.typing, /without evaluating it/u);
    assert.match(law.evaluation, /exactly once/u);
    assert.match(law.evaluation, /before strict NULL propagation/u);
    assert.match(law.evaluation, /lazy demand/u);
    assert.match(law.evaluation, /cooperative cancellation/u);
    assert.match(law.identity, /earlier pinned contract bodies retain their identities/i);
  }
  assert.match(laws.translate!.value, /simultaneous, not cascading/u);
  assert.match(laws.translate!.value, /Reject every duplicate source scalar even when unused or when the value is empty/u);
  assert.match(laws.translate!.value, /ignore surplus target scalars/u);
  assert.match(laws.translate!.typing, /Preserve only the value input max_codepoints/u);
  assert.match(laws.translate!.typing, /drop min_length/u);
  assert.match(laws.translate!.typing, /max_utf8_bytes/u);
  assert.match(laws.instr!.value, /without a safe-integer or INT64 cap/u);
  assert.match(laws.instr!.value, /overlapping matches/u);
  assert.match(laws.instr!.value, /scalar length plus position plus two/u);
  assert.match(laws.instr!.value, /Empty value and empty subvalue return one/u);
  assert.match(laws.instr!.evaluation, /before shortcuts or bounded integer conversion/u);
  assert.match(laws.instr!.identity, /Preserve authored omission and explicit defaults as distinct identities/u);
  assert.match(laws.instr!.identity, /do not insert synthetic default children/u);
});

test('TRANSLATE/INSTR freshness refuses every open, wrong arity, body or child-reference mutation', () => {
  for (const [kind, paths] of [['source', sources], ['node', nodes]] as const) {
    for (const path of paths) for (const name of names) {
      const key = kind === 'source' ? name : 'body';
      const mutations: Array<(shape: TranslateInstrSchema) => void> = [
        s => {s.additionalProperties = true;},
        s => {s.properties![key] = {$ref: `#/$defs/${path[2]}`};},
        s => {s.properties![key]!.minItems = 1;},
        s => {s.properties![key]!.maxItems = 5;},
        s => {delete s.properties![key]!.maxItems;},
        s => {s.properties![key]!.items!.$ref = '#/$defs/wrong';},
      ];
      for (const mutate of mutations) {
        const input = ready(); mutate(find(at(input, path), kind, name));
        const before = structuredClone(input);
        assert.throws(() => updateTranslateInstrContracts(...input, grammar), /stale/u);
        assert.deepEqual(input, before);
      }
    }
  }
});

test('TRANSLATE/INSTR preflight refuses missing duplicate and comment-only tokens atomically', () => {
  for (const name of names) for (const invalid of [
    grammar.replace(` | "${name}"`, ''),
    grammar.replace(`"${name}"`, `(* "${name}" *)`),
    grammar.replace(`"${name}"`, `"${name}" | "${name}"`),
  ]) {
    const input = bodies(), before = structuredClone(input);
    assert.throws(() => updateTranslateInstrContracts(...input, invalid, true));
    assert.deepEqual(input, before);
  }
});

test('TRANSLATE/INSTR preflight refuses missing scopes duplicate nodes and wrong unary templates', () => {
  for (const [kind, paths] of [['source', sources], ['node', nodes]] as const) for (const path of paths) for (const mutate of [
    (scope: SchemaScope) => {delete (scope as TranslateInstrSchema).oneOf;},
    (scope: SchemaScope) => {scope.oneOf.push(structuredClone(find(scope, kind, 'instr')));},
    (scope: SchemaScope) => {find(scope, kind, 'len').additionalProperties = true;},
    (scope: SchemaScope) => {find(scope, kind, 'len').properties![kind === 'source' ? 'len' : 'body']!.$ref = '#/$defs/wrong';},
  ]) {
    const input = ready(); mutate(at(input, path));
    const before = structuredClone(input);
    assert.throws(() => updateTranslateInstrContracts(...input, grammar, true));
    assert.deepEqual(input, before);
  }
  const input = ready(); input[0].schemas.unregistered = structuredClone(at(input, sources[0]));
  const before = structuredClone(input);
  assert.throws(() => updateTranslateInstrContracts(...input, grammar, true), /unregistered/u);
  assert.deepEqual(input, before);
});

test('TRANSLATE/INSTR freshness refuses semantic law grammar and identity mutations', () => {
  for (const mutate of [
    ...names.flatMap(name => Object.keys(ready()[0].laws[name]!).map(key => (b: Input) => {b[0].laws[name]![key] = 'invalid';})),
    (b: Input) => {b[0].grammar_sha256 = '0'.repeat(64);},
    (b: Input) => {b[1].artifact_schema_cids.executable_plan = 'sha256:' + '0'.repeat(64);},
    (b: Input) => {b[1].artifact_registry_cid = 'sha256:' + '0'.repeat(64);},
  ]) {
    const input = ready(); mutate(input); const before = structuredClone(input);
    assert.throws(() => updateTranslateInstrContracts(...input, grammar));
    assert.deepEqual(input, before);
  }
});

test('TRANSLATE/INSTR registration preserves all other laws schemas and profiles', () => {
  const input = bodies(), before = structuredClone(input);
  updateTranslateInstrContracts(...input, grammar, true);
  for (const [kind, paths] of [['source', sources], ['node', nodes]] as const) for (const path of paths) {
    for (const b of [input, before]) at(b, path).oneOf = at(b, path).oneOf.filter(s => !names.some(name => s === find(at(b, path), kind, name)));
  }
  for (const name of names) {delete input[0].laws[name]; delete before[0].laws[name];}
  input[0].grammar_sha256 = before[0].grammar_sha256;
  input[1].artifact_schema_cids = before[1].artifact_schema_cids;
  input[1].artifact_registry_cid = before[1].artifact_registry_cid;
  assert.deepEqual(input, before);
});

test('TRANSLATE/INSTR updater accepts the real common EBNF registration', () => {
  const input = bodies(), actual = readFileSync('spec/grammar/actql-expression-0.1.ebnf', 'utf8');
  updateTranslateInstrContracts(...input, actual, true);
  assert.deepEqual(updateTranslateInstrContracts(...input, actual), {source: 14, node: 6});
});
