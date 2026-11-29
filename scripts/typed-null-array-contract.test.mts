import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import test from 'node:test';
import {canonicalPreimage as canonical, preimageSha256 as sha, readPreimageFixture as read,
  type GrammarPreimage} from './fixtures/independent-source-contract-preimages.mjs';

type GrammarIdentity = {before: GrammarPreimage; after: GrammarPreimage};
const vector = read<GrammarIdentity>('scripts/fixtures/typed-null-array/grammar-identity.json');

// Retain the DATE_TRUNC endpoint of the original transition chain.
const retainedSource='881f3cc9692915618b15be5a75ee02483aa4b85d';
const original = (path: string) => execFileSync('git', ['show', `${retainedSource}:${path}`]);

test('NULL ARRAY grammar preserves the complete previous manifest preimage', () => {
  const {grammar_manifest_cid: cid, ...body} = vector.before;
  assert.equal(cid, 'sha256:c685e77afee0b8b999999d57368cd8cb5656434f5b1e3baa368826e642813de9');
  assert.equal(`sha256:${sha(canonical(body))}`, cid);
});

test('NULL ARRAY grammar remains the complete predecessor of the CONTAINS connection', () => {
  const contains = read<GrammarIdentity>('scripts/fixtures/contains-source/identities.json');
  assert.deepEqual(contains.before, vector.after);
  const {grammar_manifest_cid: priorCid, ...priorBody} = vector.after;
  assert.equal(`sha256:${sha(canonical(priorBody))}`, priorCid);
  const number = read<GrammarIdentity>('scripts/fixtures/number-conversion-source/identities.json');
  assert.deepEqual(number.before, contains.after);
  const scalar = read<GrammarIdentity>('scripts/fixtures/scalar-conversion-source/identities.json');
  assert.deepEqual(scalar.before, number.after);
  const trunc = read<GrammarIdentity>('scripts/fixtures/date-trunc-source/identities.json');
  assert.deepEqual(trunc.before, scalar.after);
  assert.deepEqual(read<{grammar: unknown}>('scripts/fixtures/date-add-source/predecessor.json').grammar, trunc.after);
  assert.deepEqual(JSON.parse(original('spec/manifests/actql-grammar-0.1.json').toString('utf8')), trunc.after);
  const {grammar_manifest_cid: cid, ...body} = trunc.after;
  assert.equal(`sha256:${sha(canonical(body))}`, cid);
  assert.notEqual(cid, vector.before.grammar_manifest_cid);
  const language = original('docs/spec/language.md').toString('utf8');
  const start = language.indexOf('<a id="expression-text"></a>');
  const end = language.indexOf('<a id="predicates"></a>', start);
  assert.ok(start >= 0 && end > start);
  assert.equal(body.expression_text_rules_sha256, sha(language.slice(start, end)));
  assert.equal(body.query_text_grammar_sha256, sha(original('spec/grammar/actql-query-0.1.ebnf')));
  assert.equal(body.query_text_rules_sha256, sha(original('docs/spec/query-text.md')));
  const changed = new Set(['grammar_manifest_cid', 'expression_text_rules_sha256',
    'query_text_grammar_sha256', 'query_text_rules_sha256']);
  for (const key of Object.keys(vector.before)) {
    if (!changed.has(key)) assert.deepEqual(vector.after[key], vector.before[key], key);
  }
});
