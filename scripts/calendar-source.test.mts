import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
type CalendarTable = {
  tzdb_version: string;
  zones: object;
  coverage_start_ms: number;
  coverage_end_ms: number;
};
type CalendarEnvironment = {
  evidence_bundle_cid: string;
  host_policy_profile: {calendar: {table_bytes_cid: string}};
};
type CalendarRows = { rows: {start: string; end: string}[]; columns: object[] };
type CalendarProfile = {
  features: {
    feature_id: string;
    surface_forms: string[];
    preconditions: string[];
    execution_evidence_ids: string[];
  }[];
};
const read = <Fixture,>(path: string): Fixture => JSON.parse(readFileSync(path, 'utf8')) as Fixture;
const prefix = 'scripts/fixtures/calendar-source/';
const canonical = (value: unknown): unknown => Array.isArray(value) ? value.map(canonical)
  : value && typeof value === 'object' ? Object.fromEntries(Object.keys(value).sort().map(k => [k, canonical((value as Record<string, unknown>)[k])])) : value;
const cid = (value: unknown) => 'sha256:' + createHash('sha256').update(JSON.stringify(canonical(value))).digest('hex');

test('Calendar source controls retain independently hashed exact selected UTC artifact and envelope', () => {
  const table = read<CalendarTable>(prefix + 'utc-table.json');
  const {evidence_bundle_cid: pin, ...body} = read<CalendarEnvironment>(prefix + 'control-environment.json');
  assert.equal(cid(body), pin);
  assert.equal(cid(table), body.host_policy_profile.calendar.table_bytes_cid);
  assert.equal(table.tzdb_version, 'test-fixture');
  assert.deepEqual(table.zones, {UTC: {initial_offset_seconds: 0, transitions: []}});
  assert.equal(table.coverage_start_ms, -62135596800000);
  assert.equal(table.coverage_end_ms, 253402300800000);
  const expected = read<CalendarRows & {bucketed: CalendarRows}>(prefix + 'expected.json');
  assert.deepEqual(expected.rows, [
    {start: '2000-01-01T00:00:00.000Z', end: '2000-01-02T00:00:00.000Z'},
    {start: '2000-01-02T00:00:00.000Z', end: '2000-01-03T00:00:00.000Z'},
  ]);
  assert.deepEqual(expected.columns, ['start', 'end'].map(name =>
    ({name, contract: {type: 'timestamp', nullable: false}})));
  assert.deepEqual(expected.bucketed.rows, expected.rows.map(row => ({...row,
    month: {start: '2000-01-01T00:00:00.000Z', end: '2000-02-01T00:00:00.000Z'}})));
  assert.deepEqual(expected.bucketed.columns, [...expected.columns,
    {name: 'month', contract: {type: 'object', nullable: false, additional_properties: false,
      fields: {start: {type: 'timestamp', nullable: false}, end: {type: 'timestamp', nullable: false}}}}]);
});

test('Calendar current text documents existing optional profile and role-specific source admission', () => {
  const grammar = readFileSync('spec/grammar/actql-query-0.1.ebnf', 'utf8');
  assert.match(grammar, /relation_generator = \( "time_series" \| "calendar_series" \)/u);
  assert.ok(grammar.includes('"calendar_bucket"'));
  const profile = read<CalendarProfile>('spec/frontend/frontend-profile-r1.json').features.find(f => f.feature_id === 'query.cte')!;
  assert.ok(profile.surface_forms.some(f => f.startsWith('|> calendar_bucket(')));
  assert.ok(profile.surface_forms.some(f => f.includes('calendar_series(')));
  assert.ok(profile.preconditions.some(f => f.startsWith('Calendar remains optional')));
  assert.deepEqual(profile.execution_evidence_ids, []);
});
