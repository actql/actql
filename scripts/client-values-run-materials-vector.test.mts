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
  identity: ValuesIdentity) {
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
      logical_cid: logical, node_id: 'values_0', output_contracts: {
        values_0: pin('999395be222d44c0d3dafb4eb4e306cc6f0329a2096af1aeb380341d4cfa588c')},
      pipeline: {output: 'values_0', sources: {}, steps: [{id: 'values_0', in: [],
        op: 'REL.values', params: {rows, schema}}], version: 'aoa-pipeline/0.1'}}],
    plan_fact_manifest_cid: factManifest, plan_facts: facts, required_profiles: [],
    resolved_limits: limits, root_refs: [{name: 'answer',
      ref: {node_id: 'values_0', port: 'values_0'}, role: 'requested_result'}],
    source_state_requirements: []}, 'executable_plan_cid');
  const compiled = seal({version: 'actql-compiled-plan/0.1', aoa_contract_cid: aoa,
    aoa_ir_version: 'aoa-pipeline:0.1', aoa_logical_cid: logical,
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

test('current contract inputs independently determine the Values Run and consuming fixtures', () => {
  const grammar = JSON.parse(readFileSync('spec/manifests/actql-grammar-0.1.json', 'utf8'));
  const aoa = JSON.parse(readFileSync('spec/contracts/actql-aoa.json', 'utf8'));
  const barrier = JSON.parse(readFileSync('spec/manifests/actql-barrier-contracts-0.1.json', 'utf8'));
  const dependencies = valuesDependencyOracle();
  const identity = valuesProgramOracle();
  assert.equal(dependencies.unit, "sha256:abae1acbe39434102e43ad414cef3b8868f36a7b3c29594d6a88e9042c2a3b27");
  assert.equal(dependencies.proof, "sha256:2b35011e7fda4afcfa6230888cb8a17a6080725460d2133fc7b3e2ced438c2e9");
  assert.equal(dependencies.resultPlan, "sha256:9e56bea64b491354bfa4d2d99626832f558b85a2235821adf342eb233cb3ccf9");
  assert.equal(identity.programCid, "sha256:df7cd69afb575ed9b04e2fdeae1488114efb9cd1a39a77545c47415c5b247103");
  assert.equal(identity.semanticsCid, "sha256:b3e541a4c4c011de7c10b1d3a89cb526d5ee7f656e9704fa287a8754e8755661");
  const submissionSource = readFileSync('adapters/host-node/client-submission-input.test.mjs', 'utf8');
  const submittedDefinition = submissionSource.match(
    /assert\.equal\(stored\[0\]\.program_definition_cid,\s*'(sha256:[a-f0-9]{64})'\)/u);
  assert.ok(submittedDefinition, 'missing fixed submission Program identity expectation');
  assert.equal(submittedDefinition[1], identity.programCid, 'stale submission Program identity');
  const requestIntent = {version: 'actql-logical-request-intent/0.1',
    caller_input_intent_cid: pin('b'.repeat(64)), parameter_values_cid: parameterValues,
    program_definition_cid: identity.programCid};
  assert.equal(cid(requestIntent), "sha256:483a33621a89dde02c6622c6dd941672cc4acd60de393abb30baa76cf34ead2d");
  const current = vector(grammar.grammar_manifest_cid, cid(aoa), dependencies,
    barrier.barrier_contract_manifest_cid, identity);
  // Canonical witness order follows the new CIDs, not role-based order.
  const candidates = current.executable.resolved_limits[0].candidates;
  assert.deepEqual(candidates.map(candidate => candidate.role),
    ["host_ceiling", "proven_upper_bound"]);
  assert.deepEqual(candidates.map(candidate => candidate.witness_cid), ["sha256:0be26207531164e3664cb1fa31b605f564607a01ac043f29acaa3c86e67a5568", "sha256:f263c58d88f7b9f7f263cfa7512f8cd104d2e963615b4979390d53d5f48923d6"]);
  assert.deepEqual(current.executable.resolved_limits, valuesPublicationOracle().limits);
  assert.deepEqual(current.executable.limit_bindings, valuesPublicationOracle().bindings);
  assert.equal(current.template.bound_invocation_template_cid,
    "sha256:d3e68e5ad2727704dc1f922ca8378a6d9b429fbfa76d5340e54f96723eef8681");
  assert.equal(current.executable.executable_plan_cid,
    "sha256:48b6f4d0c5c3af4daeb8dd092d1fe7373de6bcb4b12cb816de13e21b7327bb52");
  assert.equal(current.compiled.compiled_plan_cid,
    "sha256:a564d4d1724c859ad6bd04afe377d34f89fdc615804c237773baeb2f7cbe847b");
  assert.equal(current.run.run_definition_cid,
    "sha256:b9a133a19d4700f1f0b67aaf35478e59c46c6bcca317998408f0f2ca46a751d2");
  const runSource = readFileSync('src/run_publication_host/client_values_run_materials_wbtest.mbt', 'utf8');
  assert.ok(runSource.includes(current.run.run_definition_cid));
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
