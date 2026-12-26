import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {admitEnvironment, admitProfileSelection, prepare, compileValues,
  prepareEffect, compileEffect, issueAllowedEffectRun,
  issueEffectRunDefinition, issueEffectRunMaterials, admitEffectRunMaterials,
  privateEffectCompilationWires, privateRunDefinition, type ProfileSelection} from './index.mjs';

const read = (path: string) => readFileSync(new URL(`../../${path}`, import.meta.url), 'utf8');
const environmentWire = read('packages/sdk/fixtures/values.environment.json').trimEnd();
const environmentCid = JSON.parse(environmentWire).evidence_bundle_cid;
// Independent installed profile identity, not a value observed from execution.
const numericProfileCid = 'sha256:d771391b2e4f3e52a3cf48810571a09c6c272df64fbb77c245dfabcf456be5df';
const selectedProfiles = {rela: true, numericProfileCid};
const document = (operation = 'sum') => JSON.stringify({version: 'actql/0.1',
  id: 'numeric-profile', stages: [{id: 'main', inputs: {}, steps: [
    {as: 'input', values: {schema: {x: {type: 'number', nullable: false}}, rows: [{x: 1}, {x: 2}]}},
    {as: 'grouped', from: 'input', group: {by: [], aggregates: {
      total: operation === 'count' ? {fn: 'count'} : {fn: operation, field: 'x'},
    }}},
  ], results: {rows: {from: 'grouped', fields: ['total']}}}],
  results: {answer: {from: {stage: 'main', result: 'rows'}}}});

test('numeric profile selection is explicit, closed and detached', () => {
  assert.equal(Object.hasOwn(admitProfileSelection({rela: true}), 'numericProfileCid'), false);
  const input = {...selectedProfiles}, selected = admitProfileSelection(input);
  input.numericProfileCid = 'sha256:' + 'a'.repeat(64);
  assert.equal(selected.numericProfileCid, numericProfileCid);
  assert.ok(Object.isFrozen(selected));
  assert.deepEqual(admitProfileSelection(selected), selected);
  let reads = 0;
  const accessor = {get numericProfileCid() { reads++; return reads === 1 ? numericProfileCid : 'changed'; }};
  assert.equal(admitProfileSelection(accessor).numericProfileCid, numericProfileCid);
  assert.equal(reads, 1, 'the admitted profile snapshots one original observation');
  assert.equal(Object.hasOwn(admitProfileSelection(Object.create({numericProfileCid})), 'numericProfileCid'), false);
  for (const profile of [undefined, null, true, '', 'sha256:123', 'sha256:' + 'A'.repeat(64)]) {
    assert.throws(() => admitProfileSelection({numericProfileCid: profile}), /InvalidRunHostProfileSelection/);
    assert.throws(() => admitEnvironment(environmentWire, environmentCid,
      {rela: true, numericProfileCid: profile} as ProfileSelection), /InvalidRunHostEnvironment/);
  }
});

test('SUM prepares and compiles only with the existing admitted numeric profile; COUNT needs none', () => {
  const plain = admitEnvironment(environmentWire, environmentCid, {rela: true});
  assert.throws(() => prepare(document(), 'json', plain), {code: 'RunHostPreparationRejected'});
  assert.ok(compileValues(prepare(document('count'), 'json', plain)));
  const selected = admitEnvironment(environmentWire, environmentCid, selectedProfiles);
  assert.ok(compileValues(prepare(document(), 'json', selected)));
  assert.throws(() => admitEnvironment(environmentWire, environmentCid,
    {rela: true, numericProfileCid: 'sha256:' + 'a'.repeat(64)}), {code: 'RunHostEnvironmentRejected'});
});

test('Effect materials retain the same explicit numeric selection without issuing new authority', () => {
  const program = JSON.parse(read('packages/run-host-core/fixtures/source-compute-effect.program.json'));
  program.stages[1].steps.splice(1, 0, {as: 'summed', group: {by: ['id'],
    aggregates: {total: {fn: 'sum', field: 'id'}}}});
  const text = JSON.stringify(program);
  const wireEnvironment = read('packages/run-host-core/fixtures/source-compute-effect.environment.json').trimEnd();
  const cid = JSON.parse(wireEnvironment).evidence_bundle_cid;
  const plain = admitEnvironment(wireEnvironment, cid, {rela: true});
  assert.throws(() => prepareEffect(text, 'json', plain), {code: 'RunHostEffectPreparationRejected'});
  const environment = admitEnvironment(wireEnvironment, cid, selectedProfiles);
  const prepared = prepareEffect(text, 'json', environment), compilation = compileEffect(prepared);
  const allowed = issueAllowedEffectRun(prepared, compilation, {
    executionContextCid: 'sha256:' + 'a'.repeat(64), hostPolicyCid: 'sha256:' + 'b'.repeat(64),
    expiresAt: '2099-01-01T00:00:00.000Z'});
  const definition = issueEffectRunDefinition(allowed, 'numeric-effect-scope', 'original-effect-run',
    '2026-10-23T00:00:00.000Z', '2098-01-01T00:00:00.000Z');
  const retained = {format: 'json' as const, document: text, environment, environmentWire: wireEnvironment};
  const materials = issueEffectRunMaterials(allowed, definition, retained);
  const original = privateRunDefinition(definition);
  const restored = admitEffectRunMaterials(materials, original.cid, admitProfileSelection(selectedProfiles));
  assert.deepEqual(privateRunDefinition(restored.definition), original);
  assert.deepEqual(privateEffectCompilationWires(restored.compilation), privateEffectCompilationWires(compilation));
  assert.equal(issueEffectRunMaterials(restored.allowed, restored.definition, retained), materials);
  for (const profiles of [{rela: true}, {rela: true, numericProfileCid: 'sha256:' + 'a'.repeat(64)}]) {
    assert.throws(() => admitEffectRunMaterials(materials, original.cid, profiles), {code: 'RunHostEffectRestorationRejected'});
  }
});
