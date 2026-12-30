// Independent, hand-assembled preimages for the fixed MoonBit Values fixture.
// No product compiler/issuer/output is imported. Every body is hashed here
// from the current normative contracts.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {valuesDependencyOracle, valuesProgramOracle, valuesPublicationOracle} from './client-values-dependency-oracle.mjs';
import {valuesUnitIdentity, valuesPublicationRowsBinding, valuesResultPlan} from
  './fixtures/string-contract-identities.mjs';

type ValuesDependencies = Pick<ReturnType<typeof valuesDependencyOracle>, 'unit' | 'proof' | 'resultPlan'>;
type ValuesIdentity = Pick<ReturnType<typeof valuesProgramOracle>, 'programCid' | 'semanticsCid'>;
type Measure = 'rows' | 'bytes';
type ValuesStage = {id: string; inputs: object; steps: {as: string; values: {schema: typeof schema; rows: typeof rows}}[];
  results: Record<string, {fields: string[]; from: string}>};

const canonical = (value: unknown) => JSON.stringify(normalize(value));
function normalize(value: unknown): unknown {
  if (Array.isArray(value)) return value.map(normalize);
  if (value && typeof value === 'object') return Object.fromEntries(
    Object.keys(value).sort().map(key => [key, normalize((value as Record<string, unknown>)[key])]));
  return value;
}
const cid = (value: unknown) => 'sha256:' + createHash('sha256').update(canonical(value)).digest('hex');
const pin = (hex: string) => 'sha256:' + hex;
const seal = <Body extends object, Field extends string>(body: Body, field: Field) =>
  ({...body, [field]: cid(body)}) as Body & Record<Field, string>;
const policy = pin('38a92017de0e3e13901d328ab622696708aab0563dd980b04bfc9a2b6c451853');
const environment = pin('aa727ea3fb169143aa8b774d7ee16679166cdae133c990a128921eaad0c3d904');
const parameterValues = pin('c183484727a250f184812053fce437f9b9c90ca889a7a7505a9f9791d84a7b52');
const bindings = pin('5400e202cc7c63c3b757399f3a694b413f7b717ce58aa887cc156c6a39aab67f');
const logical = pin('5e502ceb8e7f0833fd2491ac223453d9204e99a3c29642cad6d782cee9ff7723');
const schema = {id: {nullable: false, type: 'number'}};
const rows = [{id: 1}, {id: 2}];
const program: {version: string; id: string; stages: ValuesStage[]; results: {answer: {from: {stage: string; result: string}}}} = {version: 'actql/0.1', id: 'client-values',
  stages: [{id: 'source', inputs: {}, steps: [{as: 'selected', values: {schema, rows}}],
    results: {rows: {fields: ['id'], from: 'selected'}}}],
  results: {answer: {from: {stage: 'source', result: 'rows'}}}};

test('Values bridge identities follow the current contracts', () => {
  const current = valuesPublicationOracle();
  const currentUnit = valuesUnitIdentity(program);
  assert.equal(currentUnit, current.unit);
  assert.equal(valuesResultPlan(currentUnit).result_plan_logical_cid,
    current.resultPlan);
  assert.deepEqual(['rows', 'bytes'].map(measure =>
    valuesPublicationRowsBinding(currentUnit, 'rows', measure)), current.bindings);
});

const ceiling = (measure: Measure) => seal({version: 'actql-bound-witness/0.1',
  dependencies: [policy], derivation: {op: 'source'},
  law_id: `actql.host.artifact-${measure}`, role: 'host_ceiling',
  source: {field: `max_artifact_${measure}`, kind: 'host_policy', policy_cid: policy},
  unit: measure, value: 1000}, 'witness_cid');
const rowCeiling = ceiling('rows');
const byteCeiling = ceiling('bytes');
const limit = (measure: Measure, candidates: {witness_cid: string; role: string}[], maximum: number, unit: string) => seal({version: 'actql-resolved-limit/0.1',
  author_guard_binding: 'absent', breach: 'fail', candidates, effective_max: maximum,
  enforcement: 'engine_atomic', subject_ref: `unit:${unit}#/results/rows/${measure}`,
  unit: measure}, 'resolved_limit_cid');
function vector(grammar: string, aoa: string, dependencies: ValuesDependencies, barrierCid: string,
  identity: ValuesIdentity, nodeId: 'task_0' | 'values_0') {
  const {programCid, semanticsCid} = identity;
  const {unit,proof,resultPlan} = dependencies;
  const upper = seal({version: 'actql-bound-witness/0.1', dependencies: [proof],
    derivation: {op: 'source'}, law_id: 'actql.bound.values', role: 'proven_upper_bound',
    source: {kind: 'program', proof_cid: proof, semantic_ref: `unit:${unit}#/steps/0`},
    unit: 'rows', value: 2}, 'witness_cid');
  // Limits sort the identified witnesses before hashing the containing body.
  const rowCandidates = [rowCeiling, upper].sort((a, b) =>
    a.witness_cid < b.witness_cid ? -1 : a.witness_cid > b.witness_cid ? 1 : 0);
  const limits = [limit('rows', rowCandidates, 2, unit),
    limit('bytes', [byteCeiling], 1000, unit)];
  const limitBindings = limits.map(value => seal({version: 'actql-execution-limit-binding/0.1',
    effective_max: value.effective_max, resolved_limit_cid: value.resolved_limit_cid,
    subject_ref: value.subject_ref, target: {kind: 'result_publication', measure: value.unit,
      result_name: 'rows', unit_definition_cid: unit}, unit: value.unit}, 'binding_cid'));
  const facts = limits.map(value => ({kind: 'resolved_limit', value}));
  const factManifest = cid({plan_facts: facts, version: 'actql-plan-fact-manifest/0.1'});
  const template = seal({version: 'actql-bound-invocation-template/0.1',
    barrier_contract_manifest_cid: barrierCid, check_environment_cid: environment,
    grammar_manifest_cid: grammar, invocation_bindings_cid: bindings,
    parameter_values_cid: parameterValues, program_definition_cid: programCid,
    required_profile_contracts: [], source_evidence: 'unbound'}, 'bound_invocation_template_cid');
  const pipeline = {output: 'values_0', sources: {}, steps: [{id: 'values_0', in: [],
    op: 'REL.values', params: {rows, schema}}], version: 'aoa-pipeline/0.1'};
  const executable = seal({version: 'actql-executable-plan/0.1',
    bound_witnesses: [upper, rowCeiling, byteCeiling], data_edges: [],
    execution_material: {aoa_contract_cid: aoa, barrier_contract_manifest_cid: barrierCid,
      check_environment_cid: environment, effect_plan_logical_cids: {},
      grammar_manifest_cid: grammar, invocation_binding_names: [],
      invocation_bindings_cid: bindings, invocation_template_cid: template.bound_invocation_template_cid,
      parameter_names: [], parameter_values_cid: parameterValues, program,
      program_definition_cid: programCid, result_plan_logical_cids: {
        answer: resultPlan}},
    limit_bindings: limitBindings, nodes: [{input_contracts: {}, kind: 'aoa_fragment',
      logical_cid: cid(pipeline), node_id: nodeId, output_contracts: {
        values_0: pin('999395be222d44c0d3dafb4eb4e306cc6f0329a2096af1aeb380341d4cfa588c')},
      pipeline}],
    plan_fact_manifest_cid: factManifest, plan_facts: facts, required_profiles: [],
    resolved_limits: limits, root_refs: [{name: 'answer',
      ref: {node_id: nodeId, port: 'values_0'}, role: 'requested_result'}],
    source_state_requirements: []}, 'executable_plan_cid');
  const {data_edges, nodes, root_refs} = executable;
  const compiled = seal({version: 'actql-compiled-plan/0.1', aoa_contract_cid: aoa,
    aoa_ir_version: 'aoa-pipeline:0.1', aoa_logical_cid: nodeId === 'values_0' ? cid(pipeline) : cid({data_edges, nodes, root_refs}),
    compiler_version: 'actql-moonbit-0.0.1', executable_plan_cid: executable.executable_plan_cid,
    program_definition_cid: programCid, program_semantics_cid: semanticsCid}, 'compiled_plan_cid');
  const run = seal({version: 'actql-run-definition/0.1',
    authorization_context_cid: pin('a'.repeat(64)), compiled_plan_cid: compiled.compiled_plan_cid,
    created_at: '2026-09-30T00:00:00.000Z', input_artifact_set_cid:
      cid({version: 'actql-initial-input-artifact-set/0.1', captured_artifact_cids: []}),
    invocation_template_cid: template.bound_invocation_template_cid, run_id: 'cloud-run-1',
    scope_id: 'cloud-scope', valid_until: '2099-01-01T00:00:00.000Z'}, 'run_definition_cid');
  return {template, executable, compiled, run};
}

function contractInputs() {
  const grammar = JSON.parse(readFileSync('spec/manifests/actql-grammar-0.1.json', 'utf8'));
  const aoa = JSON.parse(readFileSync('spec/contracts/actql-aoa.json', 'utf8'));
  const barrier = JSON.parse(readFileSync('spec/manifests/actql-barrier-contracts-0.1.json', 'utf8'));
  return {grammar, aoa, barrier};
}

test('current contract inputs independently determine the Values Run and consuming fixtures', () => {
  const {grammar, aoa, barrier} = contractInputs();
  const dependencies = valuesDependencyOracle();
  const identity = valuesProgramOracle();
  assert.equal(dependencies.unit, "sha256:cb5edb648542f9592745aa0ad1d9dfb3df478bda09c112653dfc217697d24a7f");
  assert.equal(dependencies.proof, "sha256:ff836a1af376481e6c2710904cd90f55fd48fc9539f7ce27194f5d5138e37e1d");
  assert.equal(dependencies.resultPlan, "sha256:2af6898c9046b5bd258886a9998ed1265fadb76d09f3d5e865319346227b3a59");
  assert.equal(identity.programCid, "sha256:df7cd69afb575ed9b04e2fdeae1488114efb9cd1a39a77545c47415c5b247103");
  assert.equal(identity.semanticsCid, "sha256:b3e541a4c4c011de7c10b1d3a89cb526d5ee7f656e9704fa287a8754e8755661");
  const requestIntent = {version: 'actql-logical-request-intent/0.1',
    caller_input_intent_cid: pin('b'.repeat(64)), parameter_values_cid: parameterValues,
    program_definition_cid: identity.programCid};
  assert.equal(cid(requestIntent), "sha256:483a33621a89dde02c6622c6dd941672cc4acd60de393abb30baa76cf34ead2d");
  const current = vector(grammar.grammar_manifest_cid, cid(aoa), dependencies,
    barrier.barrier_contract_manifest_cid, identity, 'task_0');
  // Canonical witness order follows the new CIDs, not role-based order.
  const candidates = current.executable.resolved_limits[0].candidates;
  assert.deepEqual(candidates.map(candidate => candidate.role),
    ["host_ceiling", "proven_upper_bound"]);
  assert.deepEqual(candidates.map(candidate => candidate.witness_cid), ["sha256:0be26207531164e3664cb1fa31b605f564607a01ac043f29acaa3c86e67a5568", "sha256:a91c45a0c20fd9f370d22dcf6e9a97e594fb8587409a14c2b2843e59da4ccf1b"]);
  assert.deepEqual(current.executable.resolved_limits, valuesPublicationOracle().limits);
  assert.deepEqual(current.executable.limit_bindings, valuesPublicationOracle().bindings);
  assert.equal(current.template.bound_invocation_template_cid,
    "sha256:d3e68e5ad2727704dc1f922ca8378a6d9b429fbfa76d5340e54f96723eef8681");
  assert.equal(current.executable.nodes[0].logical_cid, logical);
  assert.equal(current.executable.executable_plan_cid,
    'sha256:82bc007548a7f78ed5c18a2f0a2513e20b407c595cf020569c6ba93d89b02d48');
  assert.equal(current.compiled.aoa_logical_cid,
    'sha256:7c9e46e10dc709027b21e29440a8972e09572a19f894fcb3f52c787ee95459e9');
  assert.equal(current.compiled.compiled_plan_cid,
    'sha256:6505997c4c6a5ca0a0e39dd7a84b42ae6ec5e397630daa766879ad3a078aeec3');
  assert.equal(current.run.run_definition_cid,
    'sha256:6f91bfb95394bef401eccaa273902758c9af1e3b1d3b41e9baf5afc7fed9613d');
  const fixture = JSON.parse(readFileSync('scripts/fixtures/current-sequence-values-identities.json', 'utf8'));
  assert.deepEqual(fixture.run_preimages, current);
  const runSource = readFileSync('src/run_publication_host/client_values_run_materials_wbtest.mbt', 'utf8');
  const issued = runSource.match(/assert_eq\(\s*issued_cid,\s*"(sha256:[a-f0-9]{64})",\s*\)/u);
  assert.equal(issued?.[1], current.run.run_definition_cid, 'missing or stale Task Run identity');
  const consumingProgram = runSource.match(
    /prepared_client_identity\(issuer_prepared\)\.program_definition_cid,\s*"(sha256:[a-f0-9]{64})",/u);
  assert.ok(consumingProgram, 'missing fixed Values Program identity expectation');
  assert.equal(consumingProgram[1], identity.programCid, 'stale consuming Values Program identity');
  const resultSource = readFileSync('src/run_publication_host/client_program_test.mbt', 'utf8');
  assert.ok(resultSource.includes(dependencies.unit));
  assert.ok(resultSource.includes(dependencies.resultPlan));
  const resultProgram = resultSource.match(
    /identity\.program_definition_cid,\s*"(sha256:[a-f0-9]{64})",/u);
  assert.ok(resultProgram, 'missing fixed result Program identity expectation');
  assert.equal(resultProgram[1], identity.programCid, 'stale result Program identity');
  assert.deepEqual(JSON.parse(resultSource.match(/let document =\s*#\|([^\r\n]+)/u)![1]), program);
  assert.ok(resultSource.includes('let input_cid = "sha256:" + "b".repeat(64)'));
  assert.equal(parameterValues, cid({version: 'actql-parameter-values/0.1', values: {}}));
  const consumingIntent = resultSource.match(
    /client_request_intent_cid\(request\),\s*"(sha256:[a-f0-9]{64})",/u);
  assert.ok(consumingIntent, 'missing fixed Values request-intent expectation');
  assert.equal(consumingIntent[1], cid(requestIntent), 'stale consuming Values request-intent expectation');
});

test('the retired fragment-only Run is rejected for the same Values materials', () => {
  const {grammar, aoa, barrier} = contractInputs();
  const old = vector(grammar.grammar_manifest_cid, cid(aoa), valuesDependencyOracle(),
    barrier.barrier_contract_manifest_cid, valuesProgramOracle(), 'values_0');
  assert.equal(old.executable.executable_plan_cid,
    'sha256:976b5ca5f449bf581442f574301c2665e5f3267185676d7f657d2e1f97d96715');
  assert.equal(old.compiled.compiled_plan_cid,
    'sha256:35b68a325005acea758930ff5bbd95c057588deed2f1b157631038a1a33305b1');
  assert.equal(old.run.run_definition_cid,
    'sha256:23bdc92bbce72e2b52062a6159ca28c2854e66afff6b496a795a466bb585afda');
  const runSource = readFileSync('src/run_publication_host/client_values_run_materials_wbtest.mbt', 'utf8');
  const rejected = runSource.match(
    /assert_true\(\s*admit\(\s*run_materials_json\(fields\),\s*"(sha256:[a-f0-9]{64})",\s*\)\s*is Err\(RunMismatch\),\s*\)/u);
  assert.equal(rejected?.[1], old.run.run_definition_cid, 'missing fragment-only Run rejection');
});
