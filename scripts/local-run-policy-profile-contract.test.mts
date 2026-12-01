import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {isDeepStrictEqual} from 'node:util';

type Schema = {
  type?: 'object' | 'boolean' | 'integer' | 'array' | 'string';
  required?: string[];
  properties?: Record<string, Schema>;
  not?: Schema;
  anyOf?: Schema[];
  allOf?: Schema[];
  oneOf?: Schema[];
  const?: unknown;
  enum?: unknown[];
  items?: Schema;
  uniqueItems?: boolean;
  minItems?: number;
  maxItems?: number;
  minimum?: number;
  maximum?: number;
  pattern?: string;
  maxLength?: number;
  minLength?: number;
};
type Json = null | boolean | number | string | Json[] | {[key: string]: Json};
type ReadFixture = {native: {result_read: Record<string, unknown>}};

function readFixture<Value>(path: string): Value {
  return JSON.parse(readFileSync(new URL(path, import.meta.url), 'utf8'));
}
const schema = readFixture<Schema>('../spec/contracts/actql-local-run-policy-profile.schema.json');
const vector = readFixture<{cid: string; canonical: string}>(
  '../reviews/2026-10-12-d-native-local-expiry-1701/profile-vector.json');
const readSchemaPath = '../spec/contracts/actql-native-local-result-read.schema.json';
const readVectorPath = '../reviews/2026-10-12-d-native-local-expiry-1701/finite-read-selection-vector.json';
// Test-only interpreter for this flat closed schema, following the existing
// source-state schema tests. New unsupported keywords must fail explicitly.
function valid(shape: Schema, value: unknown): boolean {
  for (const keyword of Object.keys(shape)) assert.ok([
    '$schema', '$id', 'type', 'additionalProperties', 'required', 'properties', 'const', 'pattern', 'maxLength',
    'minLength', 'not', 'anyOf', 'allOf', 'enum', 'items', 'uniqueItems', 'minItems', 'maxItems', 'minimum', 'maximum', 'oneOf',
  ].includes(keyword), keyword);
  if (shape.required && (value === null || typeof value !== 'object'
      || shape.required.some(key => !Object.hasOwn(value, key)))) return false;
  if (shape.not && valid(shape.not, value)) return false;
  if (shape.anyOf && !shape.anyOf.some(alternative => valid(alternative, value))) return false;
  if (shape.allOf && !shape.allOf.every(alternative => valid(alternative, value))) return false;
  if (shape.oneOf && shape.oneOf.filter(alternative => valid(alternative, value)).length !== 1) return false;
  if (shape.type === 'object') {
    if (value === null || typeof value !== 'object' || Array.isArray(value)) return false;
    return Object.entries(value).every(([key, item]) =>
      Object.hasOwn(shape.properties!, key) && valid(shape.properties![key], item));
  }
  if (Object.hasOwn(shape, 'const')) return isDeepStrictEqual(value, shape.const);
  if (shape.enum) return shape.enum.some(item => isDeepStrictEqual(item, value));
  if (shape.type === 'boolean') return typeof value === 'boolean';
  if (shape.type === 'integer') return typeof value === 'number' && Number.isSafeInteger(value) && value >= shape.minimum! && value <= shape.maximum!;
  if (shape.type === 'array') return Array.isArray(value)
    && value.length >= shape.minItems! && value.length <= shape.maxItems!
    && (!shape.uniqueItems || new Set(value.map(item => JSON.stringify(item))).size === value.length)
    && value.every(item => valid(shape.items!, item));
  if (!shape.type) return true;
  return shape.type === 'string' && typeof value === 'string'
    && (!Object.hasOwn(shape, 'pattern') || new RegExp(shape.pattern!).test(value))
    && (!Object.hasOwn(shape, 'maxLength') || [...value].length <= shape.maxLength!)
    && (!Object.hasOwn(shape, 'minLength') || [...value].length >= shape.minLength!);
}
const validate = (value: unknown) => valid(schema, value);

test('independent finite profile vector has its fixed identity and closed shape', () => {
  assert.equal(vector.cid, 'sha256:1f4fe66d15e3cb0b6e2515d6f3734202d404fabf980c4939e0b41faef5be2243');
  assert.equal('sha256:' + createHash('sha256').update(vector.canonical).digest('hex'), vector.cid);
  assert.equal(validate(JSON.parse(vector.canonical)), true);
});

test('finite read mode is explicit and exclusive of the legacy absolute endpoint', () => {
  const shape = readFixture<Schema>(readSchemaPath);
  const vector = readFixture<{cid: string; body: string}>(readVectorPath);
  const body: ReadFixture = JSON.parse(vector.body);
  assert.equal(vector.cid, 'sha256:a9f3763dd497b71ef891cb741842cc5e608cfe522474b841b083550d962d385a');
  assert.equal('sha256:' + createHash('sha256').update(vector.body).digest('hex'), vector.cid);
  assert.equal(valid(shape, body), true);
  const read = body.native.result_read;
  const check = (value: unknown) => valid(shape, {...body, native: {result_read: value}});
  const {run_policy_profile_cid: profile, run_file: run, retention_file: retention, store_file: store, ...withoutExpiry} = read;
  assert.deepEqual([run, retention, store], ['run.json', 'retention.json', 'store.json']);
  assert.equal(profile, 'sha256:1f4fe66d15e3cb0b6e2515d6f3734202d404fabf980c4939e0b41faef5be2243');
  assert.equal(check(withoutExpiry), false);
  assert.equal(check({...read, expires_at: '2026-10-13T00:00:00.000Z'}), false);
  assert.equal(check({...withoutExpiry, expires_at: '2026-10-13T00:00:00.000Z'}), true);
  assert.equal(check({...read, max_bytes: 536870913}), false);
  assert.equal(check({...read, max_uses: 0}), false);
  assert.equal(check({...read, run_policy_profile_cid: null}), false);
  for (const sink of ['stdout', 'material', 'file']) assert.equal(check({...read, sink}), true);
  assert.equal(check({...read, sink: 'network'}), false);
  assert.equal(check({...read, extra: true}), false);
  for (const role of ['run_file', 'retention_file', 'store_file']) {
    const missing = {...read}; delete missing[role];
    assert.equal(check(missing), false);
    assert.equal(check({...withoutExpiry, expires_at: '2026-10-13T00:00:00.000Z', [role]: read[role]}), false);
    for (const value of ['', '.', '..', 'a/b', 'a\\b', '\u0000', null, 'a'.repeat(129)])
      assert.equal(check({...read, [role]: value}), false);
  }
  assert.equal(check({...read, run_file: 'custom-run.json', retention_file: 'custom-retention.json', store_file: 'custom-store.json'}), true);

});

test('profile schema refuses extended lifetimes missing bindings and extra fields', () => {
  const durationFields = ['available_for_ms', 'delete_after_ms', 'metadata_after_ms', 'read_for_ms'] as const;
  const original: Record<string, unknown> & Record<typeof durationFields[number], number> = JSON.parse(vector.canonical);
  for (const field of durationFields) {
    assert.equal(validate({...original, [field]: original[field] + 1}), false);
    assert.equal(validate({...original, [field]: String(original[field])}), false);
  }
  for (const field of schema.required!) {
    const missing = {...original};
    delete missing[field];
    assert.equal(validate(missing), false);
  }
  assert.equal(validate({...original, adoption_time: '2026-10-12T00:00:00.000Z'}), false);
  assert.equal(validate({...original, effective_data_policy_cid: 'public'}), false);
});

test('independent original packet identity and closed shape retain original bindings', () => {
  const packetSchema = readFixture<Schema>('../spec/contracts/actql-local-run-policy-original.schema.json');
  const packet = readFixture<{cid: string; body: string}>(
    '../reviews/2026-10-12-d-native-local-expiry-1701/original-packet-vector.json');
  assert.equal(packet.cid, 'sha256:24d9f490b5dbb2a3db3cf499badfb521fa7d4f0ce6806ef84e97b21e38639014');
  assert.equal('sha256:' + createHash('sha256').update(packet.body).digest('hex'), packet.cid);
  const body: Record<string, unknown> = JSON.parse(packet.body);
  assert.equal(valid(packetSchema, body), true);
  for (const field of packetSchema.required!) {
    const missing = {...body};
    delete missing[field];
    assert.equal(valid(packetSchema, missing), false);
    if (field !== 'version') assert.equal(valid(packetSchema, {...body, [field]: null}), false);
  }
  assert.equal(valid(packetSchema, {...body, profile_wire: 'x'.repeat(4097)}), false);
  assert.equal(valid(packetSchema, {...body, host_adoption_cid: 'copied'}), false);
  assert.equal(valid(packetSchema, {...body, extra: true}), false);
});

test('requested original Result purpose is closed and exclusive of historical finite lists', () => {
  const shape = readFixture<Schema>(readSchemaPath);
  const original = readFixture<{cid: string; body: string}>(readVectorPath).body;
  const old: ReadFixture = JSON.parse(original), purpose = structuredClone(old);
  delete purpose.native.result_read.result_names;
  purpose.native.result_read.result_selection = {kind: 'requested_original_result'};
  assert.equal(valid(shape, old), true);
  assert.equal(valid(shape, purpose), true);
  const accepted = structuredClone(purpose); delete accepted.native.result_read.data_policy_cids;
  accepted.native.result_read.accepted_run_policy = true;
  assert.equal(valid(shape, accepted), true);
  assert.equal(valid(shape, {...accepted, native: {result_read: {...accepted.native.result_read, data_policy_cids: ['sha256:'+'a'.repeat(64)]}}}), false);
  const check = (value: unknown) => valid(shape, {...purpose, native: {result_read: value}});
  const read = purpose.native.result_read;
  assert.equal(check({...read, result_names: ['answer']}), false);
  assert.equal(check({...read, result_selection: {kind: 'all'}}), false);
  assert.equal(check({...read, result_selection: {kind: 'requested_original_result', names: ['file']}}), false);
  assert.equal(check({...read, expires_at: '2026-10-12T00:00:00.000Z'}), false);
  for (const field of ['run_policy_profile_cid', 'run_file', 'retention_file', 'store_file']) {
    const missing = {...read}; delete missing[field]; assert.equal(check(missing), false);
  }
  assert.equal(read.max_bytes, old.native.result_read.max_bytes);
  assert.equal(read.max_uses, old.native.result_read.max_uses);
});

test('requested original purpose has a complete independent canonical preimage', () => {
  const vector = readFixture<{cid: string; body: string}>(readVectorPath);
  const previous: {native: {result_read: Record<string, Json>}} = JSON.parse(vector.body);
  const current = structuredClone(previous);
  delete current.native.result_read.result_names;
  current.native.result_read.result_selection = {kind: 'requested_original_result'};
  const canonical = (value: Json): string => value && typeof value === 'object'
    ? Array.isArray(value) ? '['+value.map(canonical).join(',')+']'
      : '{'+Object.keys(value).sort().map(key=>JSON.stringify(key)+':'+canonical(value[key])).join(',')+'}'
    : JSON.stringify(value);
  assert.equal(vector.cid, 'sha256:a9f3763dd497b71ef891cb741842cc5e608cfe522474b841b083550d962d385a');
  assert.equal('sha256:'+createHash('sha256').update(vector.body).digest('hex'), vector.cid);
  assert.equal('sha256:'+createHash('sha256').update(canonical(current)).digest('hex'),
    'sha256:4eda3772ec30b941c674a137584057cb17d49d7c2a40e1e4c931a668d0b717e4');
});
