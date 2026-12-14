import {publicationOriginalFixture} from './fixtures/local-publication-original.mjs';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import test from 'node:test';
import {valuesUnitIdentity, acquiredUnitIdentities} from
  '../../scripts/fixtures/string-contract-identities.mjs';
import {canonicalText} from '../../scripts/check-canonical-json.mjs';
import {valuesProgramOracle, valuesPublicationOracle} from
  '../../scripts/client-values-dependency-oracle.mjs';
import {tasksDependencyOracle} from '../../scripts/client-tasks-dependency-oracle.mjs';
import * as runtime from
  '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {checked} from '../host-common/runtime-result.mjs';
import {fundedClientPreparation} from './funded-client-preparation.fixture.mjs';
import {sourceFreeValuesPlan, sourceFreeTaskPlan, sourceFreePlanExecutionOwner,
  acquiredTaskRunAdmission} from
  './local-values-plan.mjs';
import {admitEnvironment as admitStandaloneEnvironment,
  prepare as prepareStandalone, compileValues as compileStandaloneValues,
  compileTasks as compileStandaloneTasks, compiledPlanCid, taskResultSchema,
  privateTaskCompilationWires} from '../../packages/run-host-core/index.mjs';

function assertOriginalExecutionOwner(plan, program, control) {
  const packet = sourceFreePlanExecutionOwner(plan);
  assert.ok(Object.isFrozen(packet));
  assert.equal(packet.program, program);
  assert.equal(sourceFreePlanExecutionOwner(plan), packet);
  control.checkClientCompiledRunOwner(packet.compiled, program);
  control.checkClientCompiledRunDefinition(packet.compiled, plan.runDefinition);
  assert.equal(sourceFreePlanExecutionOwner({...plan}), undefined);
  assert.equal(sourceFreePlanExecutionOwner(Object.create(plan)), undefined);
  assert.equal(sourceFreePlanExecutionOwner({}), undefined);
  assert.equal(Object.hasOwn(plan, 'executionOwner'), false);
}

const cid = digit => `sha256:${digit.repeat(64)}`;
test('installed Local execution context preserves the version-first SHA-256 preimage', () => {
  const control = runtimeCore(runtime).publicationControl;
  for (const scope of [cid('a'), cid('b'), 'scope"\n日本語']) {
    const original = JSON.stringify({version: 'actql-installed-local-context/0.1', authority_scope_cid: scope});
    assert.equal(control.installedLocalExecutionContextCid(scope), 'sha256:' +
      createHash('sha256').update(original, 'utf8').digest('hex'));
  }
});

const hash = body => `sha256:${createHash('sha256')
  .update(canonicalText(body)).digest('hex')}`;
// Retained pre-change preimages, verified against the existing compatibility
// CIDs. Rebind grammar, barrier and AoA roots and independently derive Program,
// Unit, proof, publication bounds and Result Plan dependencies. Expectations never
// come from compiler output; historical fixtures stay unchanged.
const baselinePlanCids = {
  values: 'sha256:fc6cc72f2fe207114444c9663f5ba41ca4b3298e0e91984aa6d4252fbced6cde',
  tasks: 'sha256:ac6d5874836c84421dff22cf3b67d5f06f03dab92ffc445c868ca8bfb1c2ab7f',
};
const read = path => readFile(new URL(path, import.meta.url), 'utf8');
const grammar = JSON.parse(await read('../../spec/manifests/actql-grammar-0.1.json'));
const aoa = hash(JSON.parse(await read('../../spec/contracts/actql-aoa.json')));
const seal = (body, field) => ({...body, [field]: hash(body)});
const barriers = JSON.parse(await read(
  '../../spec/manifests/actql-barrier-contracts-0.1.json'));
const expectedPlans = {};
const rebound = (value, substitutions) => {
  if (typeof value === 'string') {
    for (const [old, next] of substitutions) value = value.replaceAll(old, next);
    return value;
  }
  if (Array.isArray(value)) return value.map(v => rebound(v, substitutions));
  if (!value || typeof value !== 'object') return value;
  const result = Object.fromEntries(Object.entries(value).map(([k,v]) =>
    [k, rebound(v, substitutions)]));
  const self = { 'actql-bound-witness/0.1': 'witness_cid',
    'actql-resolved-limit/0.1': 'resolved_limit_cid',
    'actql-execution-limit-binding/0.1': 'binding_cid' }[value.version];
  if (self) {
    const {[self]: ignored, ...body} = result;
    result[self] = hash(body);
    substitutions.set(value[self], result[self]);
  }
  return result;
};
for (const kind of ['values', 'tasks']) {
  const baseline = JSON.parse(await read(`./fixtures/${kind}-compiled-plan-baseline.json`));
  const verify = (body, field) => {
    const {[field]: identity, ...preimage} = body;
    assert.equal(hash(preimage), identity);
    return preimage;
  };
  const template = verify(baseline.boundTemplate, 'bound_invocation_template_cid');
  const executable = verify(baseline.executablePlan, 'executable_plan_cid');
  const compiled = verify(baseline.compiledPlan, 'compiled_plan_cid');
  assert.equal(baseline.compiledPlan.compiled_plan_cid, baselinePlanCids[kind]);
  assert.equal(compiled.executable_plan_cid, baseline.executablePlan.executable_plan_cid);
  assert.equal(executable.execution_material.invocation_template_cid,
    baseline.boundTemplate.bound_invocation_template_cid);
  let priorIdentity, currentIdentity;
  if (kind === 'values') {
    const prior = valuesPublicationOracle({legacy: true});
    const current = valuesPublicationOracle();
    priorIdentity = valuesProgramOracle({legacy: true});
    currentIdentity = valuesProgramOracle();
    assert.deepEqual(executable.resolved_limits, prior.limits);
    assert.deepEqual(executable.limit_bindings, prior.bindings);
    assert.equal(executable.execution_material.result_plan_logical_cids.answer,
      prior.resultPlan);
    executable.resolved_limits = current.limits;
    executable.limit_bindings = current.bindings;
    // Bound witnesses retain their semantic roles; sorted limit candidates
    // need not place the Host ceiling before the Program proof.
    executable.bound_witnesses = [
      current.limits[0].candidates.find(candidate => candidate.role === 'proven_upper_bound'),
      current.limits[0].candidates.find(candidate => candidate.role === 'host_ceiling'),
      current.limits[1].candidates[0]];
    executable.execution_material.result_plan_logical_cids = {answer: current.resultPlan};
  } else {
    const prior = tasksDependencyOracle({legacy: true});
    const current = tasksDependencyOracle();
    priorIdentity = prior;
    currentIdentity = current;
    assert.deepEqual(executable.execution_material.result_plan_logical_cids, prior.resultPlans);
    const unitMap = new Map(prior.units.map((unit, index) => [unit, current.units[index]]));
    // Two limits per declared Result, in stage order. Verify the independently
    // derived historical Unit preimages before substituting the current pins.
    executable.resolved_limits = executable.resolved_limits.map((limit, index) => {
      const {resolved_limit_cid: oldCid, ...body} = limit;
      assert.equal(oldCid, hash(body));
      assert.equal(body.subject_ref, `unit:${prior.units[Math.floor(index / 2)]}#/results/r/${body.unit}`);
      body.subject_ref = `unit:${unitMap.get(prior.units[Math.floor(index / 2)])}#/results/r/${body.unit}`;
      return seal(body, 'resolved_limit_cid');
    });
    executable.limit_bindings = executable.resolved_limits.map((limit, index) =>
      seal({version: 'actql-execution-limit-binding/0.1', effective_max: limit.effective_max,
        resolved_limit_cid: limit.resolved_limit_cid, subject_ref: limit.subject_ref,
        target: {kind: 'result_publication', measure: limit.unit, result_name: 'r',
          unit_definition_cid: current.units[Math.floor(index / 2)]}, unit: limit.unit}, 'binding_cid'));
    executable.execution_material.result_plan_logical_cids = current.resultPlans;
  }
  // Preserve the historical Program preimages, then bind the independently
  // derived current roots at every owner before resealing their dependency chain.
  assert.equal(compiled.program_definition_cid, priorIdentity.programCid);
  assert.equal(compiled.program_semantics_cid, priorIdentity.semanticsCid);
  assert.equal(template.program_definition_cid, priorIdentity.programCid);
  assert.equal(executable.execution_material.program_definition_cid, priorIdentity.programCid);
  compiled.program_definition_cid = currentIdentity.programCid;
  compiled.program_semantics_cid = currentIdentity.semanticsCid;
  template.program_definition_cid = currentIdentity.programCid;
  executable.execution_material.program_definition_cid = currentIdentity.programCid;
  executable.plan_facts = executable.resolved_limits.map(value => ({kind: 'resolved_limit', value}));
  executable.plan_fact_manifest_cid = hash({version: 'actql-plan-fact-manifest/0.1',
    plan_facts: executable.plan_facts});
  const currentEnvironment = JSON.parse(await read(kind === 'tasks'
    ? './fixtures/query-amount-environment.json'
    : '../../packages/sdk/fixtures/values.environment.json'));
  const {evidence_bundle_cid: environmentCid, ...environmentBody} = currentEnvironment;
  assert.equal(environmentCid, hash(environmentBody));
  template.check_environment_cid = environmentCid;
  executable.execution_material.check_environment_cid = environmentCid;
  template.grammar_manifest_cid = grammar.grammar_manifest_cid;
  template.barrier_contract_manifest_cid = barriers.barrier_contract_manifest_cid;
  executable.execution_material.barrier_contract_manifest_cid = barriers.barrier_contract_manifest_cid;
  executable.execution_material.aoa_contract_cid = aoa;
  executable.execution_material.grammar_manifest_cid = grammar.grammar_manifest_cid;
  executable.execution_material.invocation_template_cid = hash(template);
  compiled.executable_plan_cid = hash(executable);
  compiled.aoa_contract_cid = aoa;
  expectedPlans[kind] = {...compiled, compiled_plan_cid: hash(compiled)};
}
const planCids = Object.fromEntries(Object.entries(expectedPlans)
  .map(([kind, body]) => [kind, body.compiled_plan_cid]));
const policy = Object.freeze({executionContextCid: cid('a'),
  hostPolicyCid: cid('b'), expiresAt: '2027-01-01T00:00:00.000Z'});

test('source-free task profile issues through the compiled Run owner',
  async t => {
    const document = await read('../../packages/sdk/fixtures/values.json');
    const environmentWire = await read(
      '../../packages/sdk/fixtures/values.environment.json');
    const environmentBody = JSON.parse(environmentWire);
    const environment = runtime.clientProgramCheckEnvironment(
      canonicalText(environmentBody), environmentBody.evidence_bundle_cid,
      false, false, true, false, false, false, false);
    assert.ok(environment);
    const prepare = await fundedClientPreparation(t, {moon: runtime, environment});
    const preparedProgram = await prepare({kind: 'aql', input: {
      text: document, format: 'json'}, parameters: null});
    const control = runtimeCore(runtime).publicationControl;
    const plan = sourceFreeTaskPlan({moon: runtime, control, publicationOriginal: publicationOriginalFixture(runtime, preparedProgram),
      preparedProgram, authorityScopeCid: cid('a'), namespaceId: 'local',
      storeAuthorityCid: cid('c'),
      now: () => '2026-09-27T00:00:00.000Z'});
    assertOriginalExecutionOwner(plan, preparedProgram, control);
    assert.match(plan.runDefinition.identity, /^sha256:[0-9a-f]{64}$/u);
    assert.match(plan.invocation.identity, /^sha256:[0-9a-f]{64}$/u);
    assert.match(plan.observation.identity, /^sha256:[0-9a-f]{64}$/u);
    assert.equal(plan.results.length, 1);
    assert.deepEqual(plan.receiptEvidence.sourceEvidence, []);
    const taskCompiled = control.prepareCheckedClientCompiledRun(
      preparedProgram, 'tasks', policy);
    const otherCompiled = control.prepareCheckedClientCompiledRun(
      preparedProgram, 'values', policy);
    const otherDefinition = control.defineCheckedClientCompiledRun(otherCompiled,
      {namespaceId: 'local', runId: 'other-run',
        createdAt: '2026-09-27T00:00:00.000Z',
        validUntil: policy.expiresAt});
    assert.throws(() => control.issueCheckedClientCompiledInvocation(
      taskCompiled, otherDefinition, {dataPolicyCid: cid('d')},
      {maxWireBytes: 100000, maxNodes: 10000, maxDepth: 64}),
    /Foreign Client compiled Run|RunHostInvocationRejected/);
  });

for (const kind of ['values', 'tasks']) {
  test(`Local ${kind} prepares and compiles once with exact owner custody`,
    async t => {
      const acquired = kind === 'tasks';
      const environmentWire = await read(acquired
        ? './fixtures/query-amount-environment.json'
        : '../../packages/sdk/fixtures/values.environment.json');
      const document = await read(acquired
        ? '../connectors/duckdb/node/examples/program.json'
        : '../../packages/sdk/fixtures/values.json');
      const parameters = acquired ? JSON.parse(await read(
        '../connectors/duckdb/node/examples/parameters.json')) : null;
      const calls = {prepare: 0, values: 0, tasks: 0};
      const moon = {...runtime,
        clientProgramPrepareRequestSourceComputation(...args) {
          calls.prepare++;
          return runtime.clientProgramPrepareRequestSourceComputation(...args);
        },
        clientProgramCompileLocalValues(...args) {
          calls.values++;
          return runtime.clientProgramCompileLocalValues(...args);
        },
        clientProgramCompileLocalTasks(...args) {
          calls.tasks++;
          return runtime.clientProgramCompileLocalTasks(...args);
        },
      };
      const environment = moon.clientProgramCheckEnvironment(
        canonicalText(JSON.parse(environmentWire)),
        JSON.parse(environmentWire).evidence_bundle_cid,
        false, false, true, false, false, false, false);
      assert.ok(environment);
      const prepare = await fundedClientPreparation(t, {moon, environment});
      const request = {kind: 'aql', input: {text: document, format: 'json'},
        parameters};
      const preparedProgram = await prepare(request);
      prepare.assertOwned(preparedProgram);
      const control = runtimeCore(moon).publicationControl;
      const plan = (acquired ? acquiredTaskRunAdmission : sourceFreeValuesPlan)({
        publicationOriginal: acquired ? undefined : publicationOriginalFixture(moon, preparedProgram),
        moon, control, preparedProgram, authorityScopeCid: cid('a'),
        namespaceId: 'local', storeAuthorityCid: cid('c'),
        now: () => '2026-09-27T00:00:00.000Z',
      });
      assertOriginalExecutionOwner(plan, preparedProgram, control);
      assert.match(plan.runDefinition.identity, /^sha256:[0-9a-f]{64}$/u);
      assert.deepEqual(calls,
        {prepare: 1, values: acquired ? 0 : 1, tasks: acquired ? 1 : 0});

      const otherInstallation = await fundedClientPreparation(t, {moon, environment});
      const foreign = await otherInstallation(request);
      assert.throws(() => prepare.assertOwned(foreign),
        /Foreign Client preparation/);
      assert.throws(() => prepare.assertOwned({...preparedProgram}),
        /Foreign Client preparation/);

      const compiled = control.prepareCheckedClientCompiledRun(
        preparedProgram, kind, policy);
      // The separate runtime is test-only. Both compilers use this checkout's
      // Frontend pins, so this comparison isolates the owner consolidation.
      const standaloneEnvironment = admitStandaloneEnvironment(
        canonicalText(JSON.parse(environmentWire)),
        JSON.parse(environmentWire).evidence_bundle_cid, {rela: true});
      const standalonePrepared = prepareStandalone(document, 'json',
        standaloneEnvironment, parameters === null
          ? undefined : canonicalText(parameters));
      const standaloneCompilation = acquired
        ? compileStandaloneTasks(standalonePrepared)
        : compileStandaloneValues(standalonePrepared);
      const standalonePlanCid = acquired
        ? JSON.parse(privateTaskCompilationWires(standaloneCompilation)
          .compiledPlan).compiled_plan_cid
        : compiledPlanCid(standaloneCompilation);
      assert.equal(compiled.compiledPlan.identity, standalonePlanCid);
      const grammar = JSON.parse(await read(
        '../../spec/manifests/actql-grammar-0.1.json'));
      const barriers = JSON.parse(await read(
        '../../spec/manifests/actql-barrier-contracts-0.1.json'));
      // Assemble the expected envelope from fixture inputs and pinned
      // manifests, not by removing the self CID from the issued envelope.
      const templateBody = {
        version: 'actql-bound-invocation-template/0.1',
        program_definition_cid: moon.clientProgramDefinitionCid(preparedProgram),
        parameter_values_cid: hash({version: 'actql-parameter-values/0.1',
          values: parameters ?? {}}),
        invocation_bindings_cid: hash({
          version: 'actql-invocation-bindings/0.1', bindings: {}}),
        check_environment_cid: JSON.parse(environmentWire).evidence_bundle_cid,
        grammar_manifest_cid: grammar.grammar_manifest_cid,
        barrier_contract_manifest_cid: barriers.barrier_contract_manifest_cid,
        required_profile_contracts: [], source_evidence: 'unbound',
      };
      assert.deepEqual(JSON.parse(compiled.template.wire), {...templateBody,
        bound_invocation_template_cid: hash(templateBody)});
      const {compiled_plan_cid: compiledCid, ...compiledBody} =
        JSON.parse(compiled.compiledPlan.wire);
      assert.deepEqual(Object.keys(compiledBody).sort(), [
        'aoa_contract_cid', 'aoa_ir_version', 'aoa_logical_cid',
        'compiler_version', 'executable_plan_cid',
        'program_definition_cid', 'program_semantics_cid', 'version',
      ]);
      assert.equal(compiledBody.version, 'actql-compiled-plan/0.1');
      const aoaContract = JSON.parse(await read(
        '../../spec/contracts/actql-aoa.json'));
      assert.equal(compiledBody.aoa_contract_cid, hash(aoaContract));
      assert.equal(compiledBody.aoa_ir_version,
        aoaContract.pipeline_ir_version.replace('/', ':'));
      assert.equal(hash(compiledBody), compiledCid);
      assert.equal(compiledCid, compiled.compiledPlan.identity);
      assert.equal(compiled.compiledPlan.identity, planCids[kind]);
      assert.deepEqual(JSON.parse(compiled.compiledPlan.wire), expectedPlans[kind]);
      const definitionBody = {
        version: 'actql-run-definition/0.1',
        authorization_context_cid: policy.executionContextCid,
        compiled_plan_cid: planCids[kind],
        invocation_template_cid: hash(templateBody),
        input_artifact_set_cid: hash({
          version: 'actql-initial-input-artifact-set/0.1',
          captured_artifact_cids: []}),
        scope_id: 'local', run_id: `fixed-${kind}-run`,
        created_at: '2026-09-27T00:00:00.000Z',
        valid_until: policy.expiresAt,
      };
      const definition = control.defineCheckedClientCompiledRun(compiled, {
        namespaceId: definitionBody.scope_id, runId: definitionBody.run_id,
        createdAt: definitionBody.created_at,
        validUntil: definitionBody.valid_until,
      });
      if (acquired) {
        assert.throws(() => control.issueCheckedClientCompiledInvocation(
          compiled, definition, {dataPolicyCid: cid('d')},
          {maxWireBytes: 100000, maxNodes: 10000, maxDepth: 64}),
        /RunHostInvocationRejected/);
      }
      assert.deepEqual(JSON.parse(definition.wire), {...definitionBody,
        run_definition_cid: hash(definitionBody)});
      const restore = wire => control.defineCheckedClientCompiledRun(compiled,
        {retainedDefinitionWire: wire});
      assert.equal(restore(definition.wire).identity, definition.identity);
      const substituted = {...definitionBody, compiled_plan_cid: cid('0')};
      assert.throws(() => restore(canonicalText({...substituted,
        run_definition_cid: hash(substituted)})));
      control.checkClientCompiledRunOwner(compiled, preparedProgram);
      assert.throws(() => control.checkClientCompiledRunOwner(compiled,
        foreign), /Foreign Client compiled Run/);
      assert.throws(() => control.checkClientCompiledRunOwner({...compiled},
        preparedProgram), /Foreign Client compiled Run/);
      const otherControl = runtimeCore({...moon}).publicationControl;
      assert.throws(() => otherControl.checkClientCompiledRunOwner(compiled,
        preparedProgram), /Foreign Client compiled Run/);

      // Exercise the common MoonBit owner directly, not just a JS map guard.
      const compilation = checked(acquired
        ? moon.clientProgramCompileLocalTasks(preparedProgram)
        : moon.clientProgramCompileLocalValues(preparedProgram));
      const issue = acquired ? moon.clientProgramIssueTaskCompiledRun
        : moon.clientProgramIssueValuesCompiledRun;
      assert.throws(() => checked(issue(foreign, compilation,
        policy.executionContextCid, policy.hostPolicyCid, policy.expiresAt)));
      assert.doesNotThrow(() => checked(issue(preparedProgram, compilation,
        policy.executionContextCid, policy.hostPolicyCid, policy.expiresAt)));
    });
}

test('compiled task Plan binds an internal filtered JOIN edge', async () => {
  const document = await read('./fixtures/segmented-join-program.json');
  const environmentWire = await read(
    '../../packages/sdk/fixtures/values.environment.json');
  const environmentBody = JSON.parse(environmentWire);
  const environment = admitStandaloneEnvironment(
    canonicalText(environmentBody), environmentBody.evidence_bundle_cid,
    {rela: true});
  const owner = prepareStandalone(document, 'json', environment);
  const compiled = compileStandaloneTasks(owner);
  const plan = JSON.parse(privateTaskCompilationWires(compiled).executablePlan);
  const filtered = plan.nodes.find(node => node.pipeline.steps.some(step =>
    step.op === 'REL.where'));
  const joined = plan.nodes.find(node => node.pipeline.steps.some(step =>
    step.op === 'REL.join'));
  assert.ok(filtered);
  assert.ok(joined);
  assert.deepEqual(filtered.pipeline.steps.map(step => step.op),
    ['REL.where']);
  assert.deepEqual(Object.keys(filtered.input_contracts), ['input_0']);
  assert.deepEqual(joined.pipeline.steps.map(step => step.op),
    ['REL.join', 'REL.select']);
  assert.deepEqual(Object.keys(joined.input_contracts),
    ['input_0', 'input_1']);
  assert.deepEqual(joined.pipeline.steps[0].in,
    ['input_0', 'input_1']);
  assert.ok(plan.data_edges.some(edge =>
    edge.from.node_id === filtered.node_id &&
    edge.from.port === filtered.pipeline.output &&
    edge.to.node_id === joined.node_id && edge.to.port === 'input_0'));
  assert.deepEqual(plan.root_refs, [{name: 'answer',
    ref: {node_id: joined.node_id, port: joined.pipeline.output},
    role: 'requested_result'}]);
});

test('each segmented Result root uses its own physical task schema',
  async () => {
    const document = await read('./fixtures/segmented-results-program.json');
    const environmentBody = JSON.parse(await read(
      '../../packages/sdk/fixtures/values.environment.json'));
    const environment = admitStandaloneEnvironment(
      canonicalText(environmentBody), environmentBody.evidence_bundle_cid,
      {rela: true});
    const owner = prepareStandalone(document, 'json', environment);
    const compiled = compileStandaloneTasks(owner);
    assert.deepEqual(taskResultSchema(owner, compiled, 'answer').fields,
      ['a', 'd']);
    assert.deepEqual(taskResultSchema(owner, compiled, 'last').fields,
      ['a']);
    const plan = JSON.parse(privateTaskCompilationWires(compiled)
      .executablePlan);
    const roots = Object.fromEntries(plan.root_refs.map(root =>
      [root.name, root.ref]));
    assert.deepEqual(Object.keys(roots), ['answer', 'last']);
    assert.notDeepEqual(roots.answer, roots.last);
    for (const name of ['answer', 'last']) {
      const node = plan.nodes.find(node => node.node_id === roots[name].node_id);
      assert.ok(node);
      assert.equal(roots[name].port, node.pipeline.output);
    }
  });
