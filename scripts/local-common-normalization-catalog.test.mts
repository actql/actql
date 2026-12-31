import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
import {verifyCommonLocalNormalizationCatalog, verifySourceLocalNormalizationCatalog} from './local-common-normalization-catalog.mjs';

type Catalog = {rules: unknown[]; version: string; profile: string; applicability: {
  audit_work_limit: number; parameter_origins: string[]; normalization_journal_limits: unknown;
}};
type Fixture = {catalog_preimage: string; catalog_cid: string; journal_cid: string};
type SortFixture = {preimage: string; journal_cid: string; wire: string};
type Journal = {rule_catalog_cid: string; entries: {rule: string; path: string}[]};
const read = <Value,>(name: string): Value => JSON.parse(readFileSync(name, 'utf8'));
const stem = 'spec/contracts/actql-effect-free-local-common-normalization-';
const canonical = (value: unknown): string => value === null || typeof value !== 'object' ? JSON.stringify(value)!
  : Array.isArray(value) ? '[' + value.map(canonical).join(',') + ']'
  : '{' + Object.keys(value).sort().map(key => JSON.stringify(key) + ':' + canonical((value as Record<string, unknown>)[key])).join(',') + '}';
const sha = (bytes: string | Buffer) => createHash('sha256').update(bytes).digest('hex');

test('Source successor retains old rules and independently pinned nonempty original journals', () => {
  const prior = read<Fixture>(stem + 'fixture.json');
  const result = verifySourceLocalNormalizationCatalog();
  assert.notEqual(result.catalogCid, prior.catalog_cid);
  assert.notEqual(result.journalCid, prior.journal_cid);
});

test('the fresh catalogue has one closed original-occurrence scope and only actual existing rules', () => {
  const body = read<Catalog>(stem + 'catalog.json');
  const prior = read<Catalog>('spec/contracts/actql-effect-free-local-bounded-relation-completion-free-catalog.json');
  assert.deepEqual(body.rules, prior.rules);
  assert.equal(body.version, prior.version);
  assert.equal(body.profile, prior.profile);
  assert.equal(body.applicability.audit_work_limit, 10000);
  assert.deepEqual(body.applicability.parameter_origins, ['supplied', 'default']);
  assert.deepEqual(body.applicability.normalization_journal_limits, prior.applicability.normalization_journal_limits);
  assert(!Object.keys(body.applicability).some(name => ['checked_operations', 'expression_nodes', 'aggregate_functions'].includes(name)));
  const fixed = read<Fixture>(stem + 'fixture.json');
  assert.equal(canonical(body), fixed.catalog_preimage);
  assert.equal('sha256:' + sha(fixed.catalog_preimage), fixed.catalog_cid);
  assert.equal(verifyCommonLocalNormalizationCatalog().catalogCid, fixed.catalog_cid);
});

test('independent actual Sort entry keeps its rule path and nonempty journal identity', () => {
  const fixed = read<SortFixture>('scripts/fixtures/local-common-normalization/sort-identity.json');
  const value: Journal = JSON.parse(fixed.preimage);
  assert.equal(value.entries.length, 1);
  assert.equal(value.entries[0].rule, 'sort.candidate_key_completion');
  assert.equal(value.entries[0].path, '$.stages[0].steps[2].sort');
  assert.equal(canonical(value), fixed.preimage);
  assert.equal('sha256:' + sha(fixed.preimage), fixed.journal_cid);
  assert.equal(canonical({...value, journal_cid: fixed.journal_cid}), fixed.wire);
  const empty = read<Fixture>(stem + 'fixture.json');
  assert.equal(value.rule_catalog_cid, empty.catalog_cid);
  assert.notEqual(fixed.journal_cid, empty.journal_cid);
  assert.notEqual('sha256:' + sha(canonical({...value, entries: []})), fixed.journal_cid);
});

test('CASE omission keeps the prior rules and adds one bounded, typed normalization rule', () => {
  const prior = read<Catalog>('spec/contracts/actql-effect-free-local-source-normalization-catalog.json');
  const catalog = read<Catalog>('spec/contracts/actql-local-common-case-else-normalization-catalog.json');
  const [entry, ...existing] = catalog.rules;
  assert.deepEqual(existing, prior.rules);
  assert.equal(catalog.version, prior.version);
  assert.equal(catalog.applicability.audit_work_limit, prior.applicability.audit_work_limit);
  assert.deepEqual(catalog.applicability.normalization_journal_limits, {
    geometry: 'same canonical entries and catalogue measured as body and complete journal before emission, readback and comparison',
    ceiling: 'original checked compiler artifact byte, node and depth limits',
  });
  const rule = entry as {id: string; path: string; authored: string};
  assert.equal(rule.id, 'expression.case_implicit_else');
  assert.match(rule.path, /RFC 9535-compatible JSONPath.*original authored/);
  assert.match(rule.authored, /"range":\[start,end\]/);
  const pin = 'sha256:' + sha(canonical(catalog));
  const host = readFileSync('src/run_publication_host/client_local_source_normalization_catalog.mbt', 'utf8');
  assert(host.includes(JSON.stringify(pin)));
  assert(readFileSync('docs/spec/language.md', 'utf8').includes(
    'actql-local-common-case-else-normalization-catalog.json# ' + pin));
});
