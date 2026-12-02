import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {googleScalarLaws, updateGoogleScalarContracts, updateTrimScalarLaw,
  type GoogleScalarArtifacts, type GoogleScalarExpressions, type Schema, type TrimScalarLaw} from './google-scalar-expression-contract.mjs';

type Kind = 'source' | 'node';
type Branch = Schema & {required: string[]; properties: Record<string, Schema>};
type FixtureExpressions = GoogleScalarExpressions & {
  schemas: Record<Kind, {oneOf: Branch[]}>;
  laws: Record<string, Record<string, string>>;
};
function bodies(): [FixtureExpressions, GoogleScalarArtifacts] {
  const source = {oneOf: ['contains', 'abs'].map<Branch>(name => ({type: 'object',
    additionalProperties: false, required: [name], properties: {[name]: name === 'abs'
      ? {$ref: '#/$defs/source_expression'}
      : {type: 'array', minItems: 2, maxItems: 2, items: {$ref: '#/$defs/source_expression'}}}}))};
  const node = {oneOf: ['contains', 'abs'].map<Branch>(name => ({type: 'object',
    additionalProperties: false, required: ['op', 'body'], properties: {
      op: {const: name}, body: name === 'abs' ? {$ref: '#/$defs/machine_expression'}
        : {type: 'array', minItems: 2, maxItems: 2, items: {$ref: '#/$defs/machine_expression'}}}}))};
  return [{schemas: {source, node}, laws: {}, grammar_sha256: ''},
    {artifact_schemas: {program: structuredClone(source)}, artifact_schema_cids: {}}];
}
const grammar = 'function_name = "contains" | "starts_with" | "ends_with" | "strpos" | "pow" | "power" | "exp" | "ln" | "log" | "log10" | "abs" | "sign" | "round" | "trunc" | "trim" | "ltrim" | "rtrim" | "greatest" | "least" | "safe_add" | "safe_subtract" | "safe_multiply" | "safe_divide" | "safe_negate" ;\n';

test('GoogleSQL scalar schemas preserve exact arities, local references and original operators', () => {
  const [expression, protocol] = bodies();
  const original = structuredClone(expression.schemas);
  assert.deepEqual(updateGoogleScalarContracts(expression, protocol, grammar, true), {
    greatest: {source: 2, node: 1}, least: {source: 2, node: 1},
    pow: {source: 2, node: 1}, exp: {source: 2, node: 1}, ln: {source: 2, node: 1}, log: {source: 2, node: 1}, log10: {source: 2, node: 1},
    starts_with: {source: 2, node: 1}, ends_with: {source: 2, node: 1}, strpos: {source: 2, node: 1}, sign: {source: 2, node: 1}, round: {source: 2, node: 1}, trunc: {source: 2, node: 1}, trim: {source: 2, node: 1}, ltrim: {source: 2, node: 1}, rtrim: {source: 2, node: 1}, safe_add: {source: 2, node: 1}, safe_subtract: {source: 2, node: 1}, safe_multiply: {source: 2, node: 1}, safe_divide: {source: 2, node: 1}, safe_negate: {source: 2, node: 1},
  });
  for (const [kind, schema] of Object.entries(original) as [Kind, {oneOf: Branch[]}][]) {
    for (const shape of schema.oneOf) assert.ok(expression.schemas[kind].oneOf
      .some(candidate => JSON.stringify(candidate) === JSON.stringify(shape)));
  }
  for (const name of ['pow', 'log', 'starts_with', 'ends_with', 'strpos', 'safe_add', 'safe_subtract', 'safe_multiply', 'safe_divide']) {
    const source = expression.schemas.source.oneOf.find(shape => shape.required[0] === name)!;
    assert.deepEqual(source.properties[name], {type: 'array', minItems: 2, maxItems: 2,
      items: {$ref: '#/$defs/source_expression'}});
    const node = expression.schemas.node.oneOf.find(shape => shape.properties.op!.const === name)!;
    assert.deepEqual(node.properties.body!.items, {$ref: '#/$defs/machine_expression'});
  }
  for (const name of ['exp', 'ln', 'log10', 'sign', 'safe_negate']) {
    const source = expression.schemas.source.oneOf.find(shape => shape.required[0] === name)!;
    assert.deepEqual(source.properties[name], {$ref: '#/$defs/source_expression'});
    const node = expression.schemas.node.oneOf.find(shape => shape.properties.op!.const === name)!;
    assert.deepEqual(node.properties.body, {$ref: '#/$defs/machine_expression'});
  }
  for (const name of ['trim', 'ltrim', 'rtrim', 'round', 'trunc']) {
    for (const [kind, ref] of [['source', 'source_expression'], ['node', 'machine_expression']] as const) {
      const shape = expression.schemas[kind].oneOf.find(s => kind === 'source'
        ? s.required[0] === name : s.properties.op!.const === name)!;
      const body = shape.properties[kind === 'source' ? name : 'body'];
      assert.deepEqual(body, {oneOf: [{$ref: '#/$defs/' + ref},
        {type: 'array', minItems: 2, maxItems: 2, items: {$ref: '#/$defs/' + ref}}]});
    }
  }
  for (const name of ['greatest', 'least']) {
    for (const [kind, ref] of [['source', 'source_expression'], ['node', 'machine_expression']] as const) {
      const shape = expression.schemas[kind].oneOf.find(s => kind === 'source'
        ? s.required[0] === name : s.properties.op!.const === name)!;
      assert.deepEqual(shape.properties[kind === 'source' ? name : 'body'],
        {type: 'array', minItems: 1, items: {$ref: '#/$defs/' + ref}});
    }
  }
  assert.deepEqual(expression.laws, googleScalarLaws);
  const prepared = structuredClone([expression, protocol]);
  updateGoogleScalarContracts(expression, protocol, grammar, true);
  assert.deepEqual([expression, protocol], prepared);
  updateGoogleScalarContracts(expression, protocol, grammar);
});

test('GoogleSQL scalar verification rejects missing, duplicate, widened and stale contracts', () => {
  for (const mutate of [
    (expression: FixtureExpressions) => { expression.laws.greatest!.signature = 'all orderable types'; },
    (expression: FixtureExpressions) => { expression.laws.least!.value = 'ignore NULL'; },
    (expression: FixtureExpressions) => { expression.laws.greatest!.evaluation = 'stop at NULL'; },
    (expression: FixtureExpressions) => { expression.schemas.source.oneOf.find(s => s.required[0] === 'greatest')!.properties.greatest!.minItems = 0; },
    (expression: FixtureExpressions) => { expression.schemas.node.oneOf.find(s => s.properties.op!.const === 'least')!.properties.body!.maxItems = 2; },
    (expression: FixtureExpressions) => { expression.laws.starts_with!.value = 'case-insensitive'; },
    (expression: FixtureExpressions) => { expression.laws.ends_with!.signature = 'any value'; },
    (expression: FixtureExpressions) => { expression.laws.strpos!.value = 'UTF-16 offset'; },
    (expression: FixtureExpressions) => { expression.laws.strpos!.signature = 'INT64 and BYTES'; },
    (expression: FixtureExpressions) => { expression.schemas.source.oneOf.find(s => s.required[0] === 'strpos')!.properties.strpos!.minItems = 1; },
    (expression: FixtureExpressions) => { expression.laws.sign!.value = 'negative zero'; },
    (expression: FixtureExpressions) => { expression.laws.ltrim!.value = 'both ends'; },
    (expression: FixtureExpressions) => { expression.laws.rtrim!.value = 'leading end'; },
    (expression: FixtureExpressions) => { expression.laws.ltrim!.signature = 'unary only'; },
    (expression: FixtureExpressions) => { expression.schemas.source.oneOf.find(s => s.required[0] === 'ltrim')!.properties.ltrim!.oneOf![1]!.minItems = 1; },
    (expression: FixtureExpressions) => { expression.schemas.node.oneOf.find(s => s.properties.op!.const === 'rtrim')!.properties.body!.oneOf![1]!.maxItems = 3; },
    (expression: FixtureExpressions) => { expression.schemas.source.oneOf.find(s => s.required[0] === 'ltrim')!.properties.ltrim = {type: 'array'}; },
    (expression: FixtureExpressions) => { expression.schemas.node.oneOf.find(s => s.properties.op!.const === 'rtrim')!.properties.body = {type: 'array'}; },
    (expression: FixtureExpressions) => { expression.laws.trim!.value = 'ascii-whitespace'; },
    (expression: FixtureExpressions) => { expression.laws.trim!.signature = 'optional character set'; },
    (expression: FixtureExpressions) => { expression.schemas.source.oneOf.find(s => s.required[0] === 'trim')!.properties!.trim = {type: 'array'}; },
    (expression: FixtureExpressions) => { expression.schemas.node.oneOf.find(s => s.properties.op!.const === 'trim')!.properties!.body = {type: 'array'}; },
    (expression: FixtureExpressions) => { expression.laws.round!.value = 'ties to even'; },
    (expression: FixtureExpressions) => { expression.laws.trunc!.value = 'floor'; },
    (expression: FixtureExpressions) => { expression.laws.round!.signature = 'optional precision and rounding mode'; },
    (expression: FixtureExpressions) => { expression.schemas.source.oneOf.find(s => s.required[0] === 'round')!.properties.round = {type: 'array'}; },
    (expression: FixtureExpressions) => { expression.schemas.node.oneOf.find(s => s.properties.op!.const === 'trunc')!.properties.body = {type: 'array'}; },
    (expression: FixtureExpressions) => { expression.schemas.source.oneOf.find(s => s.required[0] === 'starts_with')!.properties.starts_with!.maxItems = 3; },
    (expression: FixtureExpressions) => { expression.schemas.node.oneOf.find(s => s.properties.op!.const === 'sign')!.properties.body = {type: 'array'}; },
    (expression: FixtureExpressions) => { expression.schemas.source.oneOf.push(structuredClone(expression.schemas.source.oneOf.find(s => s.required[0] === 'ends_with')!)); },
    (expression: FixtureExpressions) => { expression.grammar_sha256 = '0'.repeat(64); },
    (_: FixtureExpressions, protocol: GoogleScalarArtifacts) => { protocol.artifact_registry_cid = 'sha256:' + '0'.repeat(64); },
    (_: FixtureExpressions, protocol: GoogleScalarArtifacts) => { protocol.artifact_schema_cids.program = 'sha256:' + '0'.repeat(64); },
  ]) {
    const [expression, protocol] = bodies();
    updateGoogleScalarContracts(expression, protocol, grammar, true);
    mutate(expression, protocol);
    assert.throws(() => updateGoogleScalarContracts(expression, protocol, grammar));
  }
  for (const name of Object.keys(googleScalarLaws)) {
    assert.throws(() => updateGoogleScalarContracts(...bodies(), grammar.replace(`| "${name}" `, ''), true));
  }
});

test('decimal-position ROUND/TRUNC retain unary references and close ordered precision pairs', () => {
  const [expression, protocol] = bodies();
  updateGoogleScalarContracts(expression, protocol, grammar, true);
  const fixed = {
    source: {oneOf: [{$ref: '#/$defs/source_expression'}, {type: 'array',
      minItems: 2, maxItems: 2, items: {$ref: '#/$defs/source_expression'}}]},
    node: {oneOf: [{$ref: '#/$defs/machine_expression'}, {type: 'array',
      minItems: 2, maxItems: 2, items: {$ref: '#/$defs/machine_expression'}}]},
  };
  for (const name of ['round', 'trunc']) {
    for (const [kind, schema] of Object.entries(expression.schemas) as [Kind, {oneOf: Branch[]}][]) {
      const shape = schema.oneOf.find(item => kind === 'source'
        ? item.required[0] === name : item.properties.op!.const === name)!;
      assert.equal(shape.additionalProperties, false);
      assert.deepEqual(shape.required, kind === 'source' ? [name] : ['op', 'body']);
      assert.deepEqual(shape.properties[kind === 'source' ? name : 'body'], fixed[kind]);
    }
    const law = expression.laws[name]!;
    assert.match(law.signature!, /exactly two finite binary64 number operands/);
    assert.match(law.signature!, /nullable exactly when any operand is nullable/);
    assert.match(law.signature!, /not a distinct GoogleSQL INT64 type/);
    assert.match(law.value!, /fractional N fails with the existing arithmetic failure/);
    assert.match(law.value!, /N > 323.*N < -308.*before any narrowing/);
    assert.match(law.algorithm!, /81c15b796138185c046aefe852321011fdf96615/);
    assert.match(law.algorithm!, /portable non-FMA ComputeDekkerProduct\/Split/);
    assert.match(law.algorithm!, /2\^-105/);
    assert.match(law.algorithm!, /final product high component before the separate final binary power scaling/);
    assert.match(law.evaluation!, /including the second child after a NULL value/);
    assert.match(law.identity!, /Preserve existing unary canonical bytes/);
  }
  assert.match(expression.laws.round!.value, /non-finite ROUND result fails/);
  assert.match(expression.laws.trunc!.value, /TRUNC cannot overflow/);
  for (const mutate of [
    (e: FixtureExpressions) => { e.schemas.source.oneOf.find(s => s.required[0] === 'round')!.properties.round!.oneOf![1]!.minItems = 1; },
    (e: FixtureExpressions) => { e.schemas.node.oneOf.find(s => s.properties.op!.const === 'trunc')!.properties.body!.oneOf![1]!.maxItems = 3; },
    (e: FixtureExpressions) => { e.schemas.source.oneOf.find(s => s.required[0] === 'round')!.properties.round!.oneOf![0] = {type: 'array'}; },
    (e: FixtureExpressions) => { e.schemas.node.oneOf.find(s => s.properties.op!.const === 'trunc')!.properties.body!.oneOf![1]!.items = {$ref: '#/wrong'}; },
    (e: FixtureExpressions) => { e.laws.round!.algorithm = 'round(x * 10 ** N) / 10 ** N'; },
    (e: FixtureExpressions) => { e.laws.trunc!.algorithm = 'exact rational decimal rounding'; },
    (e: FixtureExpressions) => { e.laws.round!.evaluation = 'skip N when value is NULL'; },
    (e: FixtureExpressions) => { e.laws.trunc!.value = 'coerce N to an integer'; },
  ]) {
    const changed = structuredClone(expression);
    mutate(changed);
    assert.throws(() => updateGoogleScalarContracts(changed, protocol, grammar));
  }
});

test('TRIM scalar owner pins the independent Unicode 16.0 White_Space set', () => {
  const scalar: TrimScalarLaw & {unicode: {trim_white_space_code_points: string[]}} = JSON.parse(readFileSync('spec/dependencies/aoa-rela-scalar-laws.json', 'utf8'));
  assert.equal(scalar.unicode.trim, 'unicode-white-space');
  assert.equal(scalar.unicode.ltrim, 'unicode-white-space-leading');
  assert.equal(scalar.unicode.rtrim, 'unicode-white-space-trailing');
  assert.equal(scalar.unicode.trim_character_set, 'unicode-code-point-membership');
  assert.equal(scalar.unicode.trim_empty_character_set, 'preserve-value');
  const actual = scalar.unicode.trim_white_space_code_points.flatMap(range => {
    const [first, last = first] = range.split('..').map(point => parseInt(point, 16));
    return Array.from({length: last! - first! + 1}, (_, offset) => first! + offset);
  });
  assert.deepEqual(actual, [9, 10, 11, 12, 13, 32, 133, 160, 5760, 8192,
    8193, 8194, 8195, 8196, 8197, 8198, 8199, 8200, 8201, 8202, 8232,
    8233, 8239, 8287, 12288]);
  assert.ok(!actual.includes(0xfeff));
  assert.ok(!actual.includes(0x200b));
  updateTrimScalarLaw(scalar);
  for (const mutate of [
    (body: typeof scalar) => { body.unicode.trim = 'ascii-whitespace'; },
    (body: typeof scalar) => { body.unicode.trim_character_set = 'substring'; },
    (body: typeof scalar) => { body.unicode.trim_empty_character_set = 'default-whitespace'; },
    (body: typeof scalar) => { body.unicode.ltrim = 'unicode-white-space'; },
    (body: typeof scalar) => { body.unicode.rtrim = 'unicode-white-space-leading'; },
    (body: typeof scalar) => { body.unicode.trim_white_space_code_points.push('FEFF'); },
    (body: typeof scalar) => { body.unicode.trim_white_space_code_points.splice(2, 1); },
    (body: typeof scalar) => { body.unicode.data_version = '15.0'; },
  ]) {
    const invalid = structuredClone(scalar);
    mutate(invalid);
    assert.throws(() => updateTrimScalarLaw(invalid));
  }
});

test('POW schema and law mutations reject domain, arity and identity widening', () => {
  const [expression, protocol] = bodies();
  updateGoogleScalarContracts(expression, protocol, grammar, true);
  assert.match(expression.laws.pow!.value, /negative base requires an integral exponent/);
  assert.match(expression.laws.pow!.value, /Zero to zero is one/);
  assert.match(expression.laws.pow!.value, /canonical positive zero/);
  assert.match(expression.laws.pow!.identity, /GoogleSQL MOD has no FLOAT64 signature/);
  for (const mutate of [
    (e: FixtureExpressions) => { e.laws.pow!.signature = 'arbitrary number or string'; },
    (e: FixtureExpressions) => { e.laws.pow!.value = 'NaN for fractional powers of negative bases'; },
    (e: FixtureExpressions) => { e.laws.pow!.evaluation = 'skip second operand after NULL'; },
    (e: FixtureExpressions) => { e.schemas.source.oneOf.find(s => s.required[0] === 'pow')!.properties.pow!.minItems = 1; },
    (e: FixtureExpressions) => { e.schemas.node.oneOf.find(s => s.properties.op!.const === 'pow')!.properties.body!.maxItems = 3; },
    (e: FixtureExpressions) => { e.schemas.source.oneOf.find(s => s.required[0] === 'pow')!.properties.pow!.items = {$ref: '#/wrong'}; },
    (e: FixtureExpressions) => { e.schemas.node.oneOf.push(structuredClone(e.schemas.node.oneOf.find(s => s.properties.op!.const === 'pow')!)); },
  ]) {
    const changed = structuredClone(expression);
    mutate(changed);
    assert.throws(() => updateGoogleScalarContracts(changed, protocol, grammar));
  }
});

test('Exponential and logarithmic contracts retain unary aliases and binary LOG shape', () => {
  const [expression, protocol] = bodies();
  updateGoogleScalarContracts(expression, protocol, grammar, true);
  assert.match(expression.laws.exp!.value, /non-finite result.*arithmetic failure/);
  assert.match(expression.laws.ln!.identity, /LN\(x\) and LOG\(x\).*same unary operation/);
  assert.match(expression.laws.log!.identity, /Canonical JSON log is binary only/);
  assert.match(expression.laws.log!.value, /base to differ from one/);
  assert.match(expression.laws.log10!.value, /less than or equal to zero/);
  for (const name of ['exp', 'ln', 'log', 'log10']) {
    assert.match(expression.laws[name].algorithm, /same pinned portable MoonBit core Double algorithms/);
    assert.match(expression.laws[name].algorithm, /preserve exact logical Number bits across targets/);
    assert.match(expression.laws[name].algorithm, /no live-BigQuery last-bit equivalence is claimed/);
    const changed = structuredClone(expression);
    changed.laws[name].evaluation = 'skip child errors';
    assert.throws(() => updateGoogleScalarContracts(changed, protocol, grammar));
  }
  for (const mutate of [
    (e: FixtureExpressions) => { e.laws.log!.value = 'allow base one'; },
    (e: FixtureExpressions) => { e.schemas.source.oneOf.find(s => s.required[0] === 'ln')!.properties.ln = {type: 'array', minItems: 1, maxItems: 1}; },
    (e: FixtureExpressions) => { e.schemas.node.oneOf.find(s => s.properties.op!.const === 'exp')!.properties.body = {type: 'number'}; },
    (e: FixtureExpressions) => { e.schemas.source.oneOf.find(s => s.required[0] === 'log')!.properties.log!.minItems = 1; },
    (e: FixtureExpressions) => { e.schemas.node.oneOf.find(s => s.properties.op!.const === 'log')!.properties.body!.maxItems = 3; },
    (e: FixtureExpressions) => { e.schemas.node.oneOf.find(s => s.properties.op!.const === 'log10')!.properties.body = {$ref: '#/wrong'}; },
  ]) {
    const changed = structuredClone(expression);
    mutate(changed);
    assert.throws(() => updateGoogleScalarContracts(changed, protocol, grammar));
  }
});
