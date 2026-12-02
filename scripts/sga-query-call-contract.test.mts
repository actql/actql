import assert from 'node:assert/strict';
import {createHash, type BinaryLike} from 'node:crypto';
import {readFileSync} from 'node:fs';
import test from 'node:test';

type GrammarManifest = ReturnType<typeof normativeGrammarBody> & {grammar_manifest_cid: string};
type ExecutableProtocol = {
  artifact_schemas: {executable_plan: {
    properties: {execution_material: {properties: {program: unknown}}};
  }};
};
const read = <Value,>(path: string): Value => JSON.parse(readFileSync(path, 'utf8'));
const digest = (bytes: BinaryLike) => createHash('sha256').update(bytes).digest('hex');

// Independent sorted JSON for these normative JSON bodies. This test does
// not import a product canonicalizer, manifest writer or compiler output.
function canonical(value: unknown): string {
  if (Array.isArray(value)) return `[${value.map(canonical).join(',')}]`;
  if (value !== null && typeof value === 'object') {
    return `{${Object.keys(value).sort().map(key =>
      `${JSON.stringify(key)}:${canonical((value as Record<string, unknown>)[key])}`).join(',')}}`;
  }
  return JSON.stringify(value);
}

const cid = (body: unknown) => `sha256:${digest(Buffer.from(canonical(body), 'utf8'))}`;

// Reconstruct from normative bytes, independently of the manifest writer.
function normativeGrammarBody(readBytes: (path: string) => Buffer) {
  const language = readBytes('docs/spec/language.md').toString('utf8');
  const inventory = language.split('<a id="operation-inventory"></a>')[1]
    .split('<a id="relation-operations"></a>')[0];
  const operations = inventory.split('\n').filter(line => line.startsWith('|'))
    .flatMap(line => [...line.split('|')[2].matchAll(/\[`([a-z_]+)`\]\(#[a-z-]+\)/g)]
      .map(match => match[1])).sort();
  assert.equal(new Set(operations).size, operations.length);
  // The canonical constructor replaces the retired spelling rather than
  // adding a second Graph representation to the current inventory.
  assert.equal(operations.length, 72);
  assert.ok(operations.includes('graph'));
  const protocol = JSON.parse(readBytes('spec/contracts/actql-protocol-schemas.json').toString('utf8')) as ExecutableProtocol;
  const program = protocol.artifact_schemas.executable_plan.properties
    .execution_material.properties.program;
  const expression = JSON.parse(readBytes('spec/contracts/actql-expressions.json').toString('utf8')) as {grammar: string};
  const expressionRules = '<a id="expression-text"></a>' + language
    .split('<a id="expression-text"></a>')[1]
    .split('<a id="predicates"></a>')[0];
  return {
    version: 'actql-grammar-manifest/0.1',
    source_grammar_cid: cid(program),
    operations,
    expression_contract_cid: cid(expression),
    expression_text_grammar_sha256: digest(readBytes(expression.grammar)),
    expression_text_rules_sha256: digest(Buffer.from(expressionRules, 'utf8')),
    structural_text_grammar_sha256: digest(readBytes('spec/grammar/actql-text-0.1.ebnf')),
    structural_text_rules_sha256: digest(readBytes('docs/spec/structural-text.md')),
    query_text_grammar_sha256: digest(readBytes('spec/grammar/actql-query-0.1.ebnf')),
    query_text_rules_sha256: digest(readBytes('docs/spec/query-text.md')),
  };
}

test('SGA query grammar pin matches an independent normative preimage', () => {
  const currentBody = normativeGrammarBody(path => readFileSync(path));
  const manifest = read<GrammarManifest>('spec/manifests/actql-grammar-0.1.json');
  const {grammar_manifest_cid: currentCid, ...currentPreimage} = manifest;
  assert.deepEqual(currentPreimage, currentBody);
  assert.equal(currentCid, cid(currentBody));
  for (const field of ['query_text_grammar_sha256', 'query_text_rules_sha256']) {
    assert.notEqual(cid({...currentBody, [field]: '0'.repeat(64)}), currentCid);
  }
});
