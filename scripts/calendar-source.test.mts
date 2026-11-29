import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
import {currentValuesPreimages} from './current-values-preimages-oracle.mjs';
type Json = null | boolean | number | string | Json[] | {[key: string]: Json};
const read = <T,>(path: string): T => JSON.parse(readFileSync(path, 'utf8'));
const prefix = 'reviews/2026-10-13-frontend-calendar-source/';
const digest = (path: string) => createHash('sha256').update(readFileSync(path)).digest('hex');
const canonical = (value: Json): Json => Array.isArray(value) ? value.map(canonical)
  : value && typeof value === 'object' ? Object.fromEntries(Object.keys(value).sort().map(k => [k, canonical(value[k])])) : value;
const cid = (value: Json) => 'sha256:' + createHash('sha256').update(JSON.stringify(canonical(value))).digest('hex');

test('Calendar source controls retain independently hashed exact selected UTC artifact and envelope', () => {
  const table = read<{tzdb_version: string; coverage_start_ms: number; coverage_end_ms: number; zones: Json}>(
    prefix + 'utc-table.json');
  const {evidence_bundle_cid: pin, ...body} = read<{evidence_bundle_cid: string;
    host_policy_profile: {calendar: {table_bytes_cid: string}}} & {[key: string]: Json}>(
    prefix + 'control-environment.json');
  assert.equal(cid(body), pin);
  assert.equal(cid(table), body.host_policy_profile.calendar.table_bytes_cid);
  assert.equal(table.tzdb_version, 'test-fixture');
  assert.deepEqual(table.zones, {UTC: {initial_offset_seconds: 0, transitions: []}});
  assert.equal(table.coverage_start_ms, -62135596800000);
  assert.equal(table.coverage_end_ms, 253402300800000);
  const expected = read<{rows: Array<{start: string; end: string}>; columns: Json[]; bucketed: Json}>(
    prefix + 'expected.json');
  const bucketed = expected.bucketed;
  assert(bucketed !== null && typeof bucketed === 'object' && !Array.isArray(bucketed));
  assert.deepEqual(expected.rows, [
    {start: '2000-01-01T00:00:00.000Z', end: '2000-01-02T00:00:00.000Z'},
    {start: '2000-01-02T00:00:00.000Z', end: '2000-01-03T00:00:00.000Z'},
  ]);
  assert.deepEqual(expected.columns, ['start', 'end'].map(name =>
    ({name, contract: {type: 'timestamp', nullable: false}})));
  assert.deepEqual(bucketed.rows, expected.rows.map(row => ({...row,
    month: {start: '2000-01-01T00:00:00.000Z', end: '2000-02-01T00:00:00.000Z'}})));
  assert.deepEqual(bucketed.columns, [...expected.columns,
    {name: 'month', contract: {type: 'object', nullable: false,
      fields: {start: {type: 'timestamp', nullable: false}, end: {type: 'timestamp', nullable: false}}}}]);
});

test('the original Calendar Values preimages preserve their historical identities', () => {
  type Preimage = {[key: string]: Json};
  type HistoricalValues = {
    grammar: Preimage; values_dependencies: Json; program_identity: Json;
    run_preimages: {template: Preimage; executable: Preimage; compiled: Preimage; run: Preimage};
  };
  const before = read<HistoricalValues>(prefix + 'preimages/pre-values.json');
  const after = read<HistoricalValues>(prefix + 'preimages/current-values.json');
  assert.deepEqual(before.grammar, read(prefix + 'preimages/parent-grammar-manifest.json'));
  assert.equal(before.grammar.query_text_grammar_sha256, digest(prefix + 'preimages/parent-query-grammar.ebnf'));
  assert.equal(before.grammar.query_text_rules_sha256, digest(prefix + 'preimages/parent-query-rules.md'));
  for (const vector of [before, after]) {
    const members: Array<[Preimage, string]> = [
      [vector.grammar, 'grammar_manifest_cid'],
      [vector.run_preimages.template, 'bound_invocation_template_cid'],
      [vector.run_preimages.executable, 'executable_plan_cid'],
      [vector.run_preimages.compiled, 'compiled_plan_cid'],
      [vector.run_preimages.run, 'run_definition_cid'],
    ];
    for (const [member, key] of members) {
      const {[key]: expected, ...body} = member;
      assert.equal(cid(body), expected);
    }
  }
  assert.equal(before.run_preimages.run.run_definition_cid,
    'sha256:bb1e2674cd4c88bf8e3d44f72194e0adf9e392a433f211be53d08ee8bd726b52');
  assert.equal(after.run_preimages.run.run_definition_cid,
    'sha256:e3a91ee408d2e0c90fe6ba2540e0f5c43ea33a37161125e3dc84aebe9d3377ce');
  assert.deepEqual(after.values_dependencies, before.values_dependencies);
  assert.deepEqual(after.program_identity, before.program_identity);
  assert.deepEqual(after.run_preimages.executable.nodes, before.run_preimages.executable.nodes);
  assert.deepEqual(after.run_preimages.executable.resolved_limits, before.run_preimages.executable.resolved_limits);
});

test('current Calendar query text changes Values Run identity while preserving its plan body and limits', () => {
  type Manifest = {[key: string]: Json} & {
    grammar_manifest_cid: string; query_text_grammar_sha256: string; query_text_rules_sha256: string;
  };
  const current = read<Manifest>('spec/manifests/actql-grammar-0.1.json');
  const {grammar_manifest_cid: expected, ...body} = current;
  assert.equal(body.query_text_grammar_sha256, digest('spec/grammar/actql-query-0.1.ebnf'));
  assert.equal(body.query_text_rules_sha256, digest('docs/spec/query-text.md'));
  assert.equal(cid(body), expected);
  // Isolate just the two query text changes under the same current laws.
  const predecessorBody = {...body,
    query_text_grammar_sha256: digest(prefix + 'preimages/parent-query-grammar.ebnf'),
    query_text_rules_sha256: digest(prefix + 'preimages/parent-query-rules.md')};
  const before = currentValuesPreimages(
    {...predecessorBody, grammar_manifest_cid: cid(predecessorBody)}, 'same-current-laws');
  const after = currentValuesPreimages(current, 'same-current-laws');
  assert.deepEqual(after.values_dependencies, before.values_dependencies);
  assert.deepEqual(after.program_identity, before.program_identity);
  assert.deepEqual(after.run_preimages.executable.nodes, before.run_preimages.executable.nodes);
  assert.deepEqual(after.run_preimages.executable.resolved_limits, before.run_preimages.executable.resolved_limits);
  assert.notEqual(after.run_preimages.run.run_definition_cid, before.run_preimages.run.run_definition_cid);
});

test('Calendar current text documents existing optional profile and role-specific source admission', () => {
  const grammar = readFileSync('spec/grammar/actql-query-0.1.ebnf', 'utf8');
  assert.match(grammar, /relation_generator = \( "time_series" \| "calendar_series" \)/u);
  assert.ok(grammar.includes('"calendar_bucket"'));
  const {features} = read<{features: Array<{feature_id: string; surface_forms: string[];
    preconditions: string[]; execution_evidence_ids: string[]}>}>('spec/frontend/frontend-profile-r1.json');
  const profile = features.find(f => f.feature_id === 'query.cte');
  assert(profile);
  assert.ok(profile.surface_forms.some(f => f.startsWith('|> calendar_bucket(')));
  assert.ok(profile.surface_forms.some(f => f.includes('calendar_series(')));
  assert.ok(profile.preconditions.some(f => f.startsWith('Calendar remains optional')));
  assert.deepEqual(profile.execution_evidence_ids, []);
});
