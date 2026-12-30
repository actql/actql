import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
import test from 'node:test';
import {buildControlRegistry, logicalOperators} from './interactive-run-control-contract.mjs';
import {canonicalText, verifyIdentity} from './check-canonical-json.mjs';
import * as wire from '../packages/client-wire/interactive-control.generated.js';
import {identityVectors, shapeVectors, negativeVectors, legacyState, profile,
  command, confirmWrite, cid, bindingVectors, running, breakpointResume} from './fixtures/interactive-run-control-vectors.mjs';
import {explanationBody, explanationCid, explanationFacts, explanationLeakageVectors,
  runExplanation, unprojectedRunExplanation, originalRunExplanationSchemaCid,
  originalRunPlanSchemaCid, preSerializeProjectionSchemaCids, runExecutionSchemaNames} from
  './fixtures/explanation-facts-vectors.mjs';
import {relationPrefix, sampleIdentityVectors} from './fixtures/relation-sample-identity-vectors.mjs';
import {effectfulStaticExplanationFixture} from './fixtures/effectful-static-plan-vectors.mjs';

const schemaName = (name: string) => 'validWire' + name.split('_')
  .map(part => part[0].toUpperCase() + part.slice(1)).join('') + 'Shape';
const hash = (body: unknown) => `sha256:${createHash('sha256').update(canonicalText(body)).digest('hex')}`;
const originalStaticExplanationSchemaCid = 'sha256:8e4b03ac25f7e1457d676d66caf56ece97fdbad1a3dd78d09552f3bc0e4a73a2';
const originalExecutionAttemptSchemaCid = 'sha256:5b4d78340033c8ee0542bb1d67b846a766fc126ae010be18de0f38e2bc95e946';
function validateShape(name: string, value: unknown) {
  const validate = (wire as Record<string, unknown>)[schemaName(name)];
  assert.ok(typeof validate === 'function', name);
  return validate(value);
}

function withPredicateNodes(nodes: readonly object[]) {
  const [step] = explanationFacts.steps;
  return {...explanationFacts, steps: [{...step, meaning: {...step.meaning,
    predicate: {...step.meaning.predicate, nodes}}}]};
}

test('ExplanationFacts uses the existing complete-body identity domain and independent preimage', () => {
  verifyIdentity(explanationBody, explanationCid);
  assert.equal(wire.validWireExplanationFactsShape(explanationFacts), true);
  assert.deepEqual(buildControlRegistry().identity_domains.explanation_facts, {
    version: 'actql-explanation-facts/0.1', identity_field: 'self_cid',
    preimage: 'complete_body_except_self_cid', algorithm: 'sha256',
  });
  for (const field of ['compiled_plan_cid', 'logical_map_cid', 'program_definition_cid', 'parameter_values_cid']) {
    assert.notEqual(hash({...explanationBody, [field]: cid('9')}), explanationCid, field);
  }
  // A valid shape/self-CID is still not an original compiler or an access grant.
  assert.equal(wire.validWireExplanationFactsShape({...explanationFacts, self_cid: cid('9')}), true);
  assert.throws(() => verifyIdentity(explanationBody, cid('9')));
});

test('ExplanationFacts structural profile rejects literal metadata and permission fabrication', () => {
  for (const {field, value} of explanationLeakageVectors) {
    assert.equal(wire.validWireExplanationFactsShape(value), false, field);
  }
  const original = explanationFacts.steps[0].meaning.predicate.nodes[2];
  assert.deepEqual(original, {form: 'literal_redacted',
    type: {projection: 'shape_and_nullability', kind: 'number', nullable: false}});
});

test('ExplanationFacts preserves parameter names/types without bound values or length evidence', () => {
  const projected = explanationFacts.steps[0].meaning.predicate.nodes.slice(0, 2);
  const threshold = {form: 'parameter', name: 'threshold',
    type: {projection: 'shape_and_nullability', kind: 'number', nullable: false}};
  assert.equal(wire.validWireExplanationFactsShape(withPredicateNodes([...projected, threshold])), true);
  assert.equal(wire.validWireExplanationFactsShape(withPredicateNodes([...projected, {...threshold, bound_value: 42}])), false);
});

test('ExplanationFacts records a checked property without the selected value', () => {
  const type = {projection: 'shape_and_nullability', kind: 'boolean', nullable: false};
  const property = {form: 'property', receiver: 1, name: 'changed', type};
  const field = {form: 'field', scope: 'fields', name: 'review', type: {...type, kind: 'object'}};
  assert.equal(wire.validWireExplanationFactsShape(withPredicateNodes([property, field])), true);
  assert.equal(wire.validWireExplanationFactsShape(withPredicateNodes([{...property, value: true}, field])), false);
});

test('ExplanationFacts missing retained original is explicit and cannot carry repaired facts', () => {
  assert.equal(wire.validWireRunExplanationViewShape(runExplanation), true);
  assert.equal(wire.validWireRunExplanationViewShape(unprojectedRunExplanation), true);
  for (const additional of [{facts: explanationFacts}, {compiled: true}, {rows: []}]) {
    assert.equal(wire.validWireRunExplanationViewShape({...unprojectedRunExplanation,
      explanation: {...unprojectedRunExplanation.explanation, ...additional}}), false);
  }
  assert.equal(wire.validWireRunExplanationViewShape({...unprojectedRunExplanation,
    explanation: {state: 'not_projected', reason: 'success'}}), false);
});

test('Run Explanation binds bounded byte estimates and logical steps to a Local physical attempt', () => {
  const registry = buildControlRegistry();
  const oldView = structuredClone(registry.schemas.run_explanation_view) as {properties: Record<string, unknown>};
  assert.deepEqual(oldView.properties.execution_attempts, {type: 'array', minItems: 0,
    items: {$ref: '#/schemas/run_execution_attempt'}});
  delete oldView.properties.execution_attempts;
  assert.deepEqual(oldView.properties.plan_view, {$ref: '#/schemas/plan_view'});
  delete oldView.properties.plan_view;
  const projection = oldView.properties.explanation as {oneOf: unknown[]};
  assert.equal(projection.oneOf.length, 3);
  projection.oneOf.pop();
  assert.equal(hash(oldView), originalRunExplanationSchemaCid);
  const oldPlan = structuredClone(registry.schemas.run_plan_view) as {properties: Record<string, unknown>};
  assert.ok(oldPlan.properties.execution_attempts);
  delete oldPlan.properties.execution_attempts;
  assert.equal(hash(oldPlan), originalRunPlanSchemaCid);
  for (const name of runExecutionSchemaNames) {
    assert.equal(hash(registry.schemas[name]), registry.schema_cids[name]);
    assert.equal(Object.hasOwn(registry.identity_domains, name), false);
  }
  const known = {name: 'memory_peak', kind: 'estimate', unit: 'bytes', state: 'known',
    value: '9007199254740993', basis: 'observed_input'} as const;
  const unknown = {name: 'temporary_disk_peak', kind: 'estimate', unit: 'bytes',
    state: 'unknown', reason: 'insufficient_statistics'} as const;
  const attempt = {task: 0, attempt: 1, strategy_revision: 0, site: 'local',
    logical_step_ids: explanationFacts.steps.map(step => step.step_id), candidates: [
      {registration: 'local-compute', state: 'selected'},
      {registration: 'duckdb-compute', state: 'excluded', reason: 'not_installed'},
    ], quantities: [known, unknown]} as const;
  const explain = (execution_attempts: readonly object[]) => ({...runExplanation, execution_attempts});
  assert.ok(wire.validWireRunExplanationViewShape(explain([attempt])));
  for (const invalid of [
    {...attempt, attempt: 0},
    {...attempt, site: 'remote'},
    {...attempt, quantities: [{...known, value: '9223372036854775808'}]},
    {...attempt, quantities: [{...unknown, value: '0'}]},
    {...attempt, candidates: [{registration: 'duckdb-compute', state: 'excluded'}]},
  ]) assert.equal(wire.validWireRunExplanationViewShape(explain([invalid])), false);
  assert.ok(wire.validWireRunExplanationViewShape({...unprojectedRunExplanation, execution_attempts: [attempt]}));
  for (const code of ['RunExplanationEncodingRejected', 'RunExplanationReadLimit']) {
    const explanation = {state: 'refused', code};
    assert.ok(wire.validWireRunExplanationViewShape({...runExplanation, explanation, execution_attempts: [attempt]}));
    assert.equal(wire.validWireRunExplanationViewShape({...runExplanation,
      explanation: {...explanation, facts: explanationFacts}}), false);
  }
  assert.equal(wire.validWireRunExplanationViewShape({...runExplanation,
    explanation: {state: 'refused', code: 'RunObservationAccessDenied'}}), false);
});

test('pushdown is optional in both explanations and does not enter structural Facts', () => {
  const registry = buildControlRegistry();
  for (const [name, previous] of [
    ['static_explanation_view', originalStaticExplanationSchemaCid],
    ['run_execution_attempt', originalExecutionAttemptSchemaCid],
  ] as const) {
    const original = structuredClone(registry.schemas[name]) as {properties: Record<string, unknown>};
    assert.deepEqual(original.properties.source_pushdown, {
      type: 'array', minItems: 0, items: {$ref: '#/schemas/source_pushdown_step'},
    });
    delete original.properties.source_pushdown;
    assert.equal(hash(original), previous);
  }
  const step = {step_id: explanationFacts.steps[0].step_id, operation: 'filter'} as const;
  const exact = {...step, decision: 'exact'};
  const prefilter = {...step, decision: 'prefilter', reason: 'host_rechecks'};
  const residual = {...step, decision: 'residual', reason: 'semantic_mismatch'};
  for (const item of [exact, prefilter, residual]) assert.ok(validateShape('source_pushdown_step', item));
  for (const item of [
    {...exact, reason: 'host_rechecks'}, {...step, decision: 'residual'}, {...prefilter, reason: 'semantic_mismatch'},
    {...residual, predicate: 'salary > 10'}, {...residual, sql: 'WHERE salary > 10'},
  ]) assert.equal(validateShape('source_pushdown_step', item), false);
  verifyIdentity(explanationBody, explanationCid);
  assert.equal(wire.validWireExplanationFactsShape({...explanationFacts, source_pushdown: [exact]}), false);
});

test('interactive registry preserves identity domains and logical operators', () => {
  const registry = buildControlRegistry();
  assert.ok(registry.errors.includes('ControlRevisionExhausted'));
  for (const domain of Object.values(registry.identity_domains)) {
    assert.equal(domain.identity_field, 'self_cid');
    assert.equal(domain.preimage, 'complete_body_except_self_cid');
    assert.match(domain.version, /^actql-[a-z-]+\/0\.1$/u);
  }
  // The common checker's Steps phase delegates to this original operation owner.
  const checker = readFileSync('src/pipeline_typing/core_operation_read.mbt', 'utf8');
  for (const operator of logicalOperators)
    assert.ok(checker.includes(`"${operator}"`), operator);
  assert.equal(logicalOperators.includes('effect'), false);
});

test('static explanation accepts the checked serializer tag without enabling a selector', () => {
  const registry = buildControlRegistry();
  const explanation = effectfulStaticExplanationFixture();
  const [, logical] = explanation.plan.computation.plan_view.logical_map.steps;
  const [, fact] = explanation.facts.steps;
  for (const [schema, step] of [['logical_step', logical], ['explanation_step', fact]] as const) {
    assert.equal(validateShape(schema, {...step, operator: 'serialize'}), true);
    assert.equal(validateShape(schema, {...step, operator: 'serialization'}), false);
    const preceding = structuredClone(registry.schemas[schema]);
    const operation = preceding.properties?.operator.oneOf?.[1];
    assert.ok(operation?.enum);
    assert.equal(operation.enum.filter(tag => tag === 'serialize').length, 1);
    operation.enum = operation.enum.filter(tag => tag !== 'serialize');
    assert.equal(hash(preceding), preSerializeProjectionSchemaCids[schema]);
  }
  assert.equal(wire.validWireControlProfileShape({...profile,
    execution: {...profile.execution, breakpoints: [{
      kind: 'logical_step', select: {by: 'operator', operator: 'serialize'}, position: 'before',
    }]},
  }), false);
});

test('independent canonical preimages distinguish input-only output and operation', () => {
  for (const vector of [...identityVectors, ...bindingVectors]) {
    verifyIdentity(vector.body, vector.cid);
    assert.ok(validateShape(vector.name, {...vector.body, self_cid: vector.cid}));
    assert.notEqual(hash({...vector.body, version: '<registered-version>'}), vector.cid);
  }
  assert.notEqual(identityVectors[2].cid, identityVectors[3].cid);
  assert.notEqual(hash({...command, operation_id: 'different'}), identityVectors[1].cid);
  assert.notEqual(hash({...profile, retain: {samples: {max_items: 1}}}), identityVectors[0].cid);
});

test('the sealed breakpoint Resume commits to its original map, Step selection and revision', () => {
  const {breakpoint_selection} = breakpointResume.interval;
  const sealed = {...breakpointResume, self_cid: hash(breakpointResume)};
  assert.ok(wire.validWireControlCommandShape(sealed));
  const original = {
    run_ref: sealed.run_ref,
    operation_id: sealed.operation_id,
    command_cid: sealed.self_cid,
    accepted_from_revision: sealed.expected_control_revision,
  };
  assert.ok(wire.validWireControlOperationRefShape(original));
  for (const candidate of [
    {...breakpointResume, interval: {...breakpointResume.interval,
      breakpoint_selection: {...breakpoint_selection, logical_map_cid: cid('2')}}},
    {...breakpointResume, interval: {...breakpointResume.interval,
      breakpoint_selection: {...breakpoint_selection, before_step_ids: [cid('3')]}}},
    {...breakpointResume, expected_control_revision: 19},
    {...breakpointResume, run_ref: {...breakpointResume.run_ref, namespaceId: 'foreign'}},
  ]) {
    assert.ok(wire.validWireControlCommandShape({...candidate, self_cid: hash(candidate)}));
    assert.notEqual(hash(candidate), original.command_cid);
  }
  const {breakpoint_selection: _, ...unsealedSelection} = breakpointResume.interval;
  assert.equal(wire.validWireControlCommandShape({...sealed, interval: unsealedSelection}), false);
  assert.equal(wire.validWireControlCommandShape({...sealed, operation: 'pause'}), false);
});

test('write confirmation binds one original set/member and has no resume interval or approval', () => {
  const admit = (body: object) => wire.validWireControlCommandShape({...body, self_cid: hash(body)});
  const {effect_write, ...missing} = confirmWrite;
  assert.equal(admit(confirmWrite), true);
  for (const candidate of [missing,
    {...confirmWrite, interval: command.interval},
    {...confirmWrite, expected_control_revision: 1},
    {...confirmWrite, expected_control_revision: 2147483647},
    {...confirmWrite, effect_write: {...effect_write, unit_id: 'bad unit'}},
    {...confirmWrite, effect_write: {...effect_write, member_preview_cid: 'absent'}},
    {...confirmWrite, effect_write: {...effect_write, approved: true}},
    {...command, effect_write},
  ]) assert.equal(admit(candidate), false);
  for (const different of [{unit_id: 'different'}, {effect_preview_cid: cid('e')}, {member_preview_cid: cid('f')}]) {
    const candidate = {...confirmWrite, effect_write: {...effect_write, ...different}};
    assert.equal(admit(candidate), true);
    assert.notEqual(hash(candidate), hash(confirmWrite));
  }
});

test('before-write observation requires the exact typed Effect selection', () => {
  const observed = shapeVectors.find(vector => vector.name === 'controlled_run_state' && 'boundary' in vector.value);
  assert.ok(observed);
  const original = {kind: 'effect_write', step_id: null, position: 'before', consumed_boundary_cid: cid('a'),
    effect_write: {unit_id: 'write-opportunities', effect_preview_cid: cid('b'), member_preview_cid: cid('c')}};
  const state = {...observed.value, stop_reason: 'effect_write', boundary: original};
  assert.equal(wire.validWireControlledRunStateShape(state), true);
  const {effect_write: _selection, ...withoutSelection} = original;
  for (const boundary of [withoutSelection, {...original, kind: 'logical_step'},
    {...original, position: 'after'}, {...original, step_id: cid('d')},
    {...original, effect_write: {...original.effect_write, unit_id: ''}},
    {...original, effect_write: {...original.effect_write, current_value: 'secret'}}]) {
    assert.equal(wire.validWireControlledRunStateShape({...state, boundary}), false);
  }
  assert.equal(wire.validWireControlledRunStateShape({...state, stop_reason: 'step'}), false);
});

test('private Relation Sample seals preserve the current public schema and identity domains', () => {
  const registry = buildControlRegistry();
  const remainingSchemas = {...registry.schema_cids};
  const remainingDomains = {...registry.identity_domains};
  for (const name of runExecutionSchemaNames) delete remainingSchemas[name];
  delete remainingSchemas.source_pushdown_step;
  for (const {name, body, cid: expected} of sampleIdentityVectors) {
    verifyIdentity(body, expected);
    assert.ok(registry.schema_cids[name]);
    assert.ok(!Object.hasOwn(wire, schemaName(name)));
    assert.deepEqual(registry.identity_domains[name], {
      version: body.version, identity_field: 'self_cid',
      preimage: 'complete_body_except_self_cid', algorithm: 'sha256',
    });
    delete remainingSchemas[name];
    delete remainingDomains[name];
  }
  assert.equal(Object.keys(remainingSchemas).length, 47);
  assert.equal(remainingSchemas.control_interval, 'sha256:1f36e9ba1e0d3de12adc8564ab8b3e401d1eaac2554453665324505254fcdc45');
  assert.equal(remainingSchemas.control_command, 'sha256:284fa01119e327af0a57cc4a45a288214264573dd5a11c92eda39683fa32208f');
  assert.equal(remainingSchemas.controlled_run_state, 'sha256:eae860a6f564f069bd1f3cebb06867d14cdb1f3b68488213585485ac66381361');
  assert.equal(remainingSchemas.run_view, 'sha256:daf99c1333c71d5369c71b9581aaefb894e3d71806def43f6da2db4c76094c15');
  assert.equal(remainingSchemas.plan_view, 'sha256:96c085e289c370c4156cd5668fc8755512324923e45482b29db84f5a2626bd8a');
  assert.equal(hash({...remainingSchemas,
    ...preSerializeProjectionSchemaCids,
    effectful_static_plan_view: 'sha256:290df7e7a6ceeab8d5198bc7fd39ba4a65d213fa80f83e5a6381b94c6dbde645',
    explanation_context: 'sha256:146f86ffe25bc0026368ee0a9d5a3ae03b7f3652de281c5534a95496c615b2fb',
    static_explanation_view: originalStaticExplanationSchemaCid,
    run_explanation_view: originalRunExplanationSchemaCid,
    run_plan_view: originalRunPlanSchemaCid,
    plan_view: 'sha256:51856c457b3eae9724d9626319ad865f38baee748f341f179d3575b2558c5bf4',
    control_interval: 'sha256:96c7f78a4f3b7fa1c28767a62af8bb2b30d9b0e6d149221637161fa661caaa27',
    control_command: 'sha256:3652d5b0ccd085bcb7077cae918e6c802fa6d8e7d2ef57fdf533b591bcb23365',
    controlled_run_state: 'sha256:95db721d1dd426ae5323fa89b11a045e1c8e445ed720e7f55f6dac54bedb0d2c',
    run_view: 'sha256:080a02459f184f92fb956141c2105b3ea36d0ac7f2efd02f06dcc9ac4b08a293'}),
    'sha256:5e1c4b0eb8f19212501a3f2bc30694087948ad335e572275a40f04d2044e2764');
  assert.equal(Object.keys(remainingDomains).length, 10);
  assert.equal(hash(remainingDomains),
    'sha256:ce704655344fa81848b6c89770abffdd99513a3c640b4dff51dd1ff574d50a50');
  assert.equal(wire.validWireSampleRelationShape(relationPrefix), true);
  const emission = sampleIdentityVectors.find(({name}) => name === 'sample_emission_provenance');
  assert.ok(emission && 'relation_prefix_cid' in emission.body);
  verifyIdentity(relationPrefix, emission.body.relation_prefix_cid);
});

test('independent state, four Carrier and honest availability positives', () => {
  for (const {name, value} of shapeVectors)
    assert.ok(validateShape(name, value), name);
});

test('closed negative vectors reject revision drift, leakage and invented evidence', () => {
  for (const {name, value} of negativeVectors)
    assert.equal(validateShape(name, value), false, name);
});

test('pending flags preserve unknown absence independently of unsupported capability', () => {
  const states = shapeVectors.filter(vector => vector.name === 'controlled_run_state');
  for (const field of ['pause_pending', 'expiry_pending', 'cleanup_pending']) {
    const vector = states.find(({value}) => !Object.hasOwn(value, field));
    assert.ok(vector, field);
    const absent = vector.value;
    const before = structuredClone(absent);
    assert.equal(wire.validWireControlledRunStateShape(absent), true);
    assert.equal(Object.hasOwn(absent, field), false);
    assert.deepEqual(absent, before, 'validation must not synthesize false');
    for (const value of [false, true]) {
      assert.equal(wire.validWireControlledRunStateShape({...absent, [field]: value}), true);
    }
  }
  const schema = buildControlRegistry().schemas.controlled_run_state;
  assert.ok(schema.required && schema.properties);
  for (const field of ['pause_pending', 'expiry_pending', 'cleanup_pending']) {
    assert.equal(schema.required.includes(field), false);
    assert.equal(schema.properties[field].type, 'boolean');
  }
});

test('legacy RunState identity and consumer remain unchanged as registries expand', () => {
  const registry = JSON.parse(readFileSync('spec/contracts/actql-protocol-schemas.json', 'utf8'));
  assert.equal(registry.artifact_schema_cids.run_state,
    'sha256:3fbfc2cc5a79449fd05fce58e0fad25f6eef0ecde8314a222417a2e233db28c2');
  assert.equal(hash(registry.artifact_schemas.run_state), registry.artifact_schema_cids.run_state);
  // Aggregate identities cover every current member. New Model/Plan contracts
  // may change them while the independent original RunState pin stays exact.
  assert.equal(registry.registry_cid, hash(registry.schemas));
  assert.equal(registry.artifact_registry_cid, hash(registry.artifact_schemas));
  assert.ok(wire.validWireControlledRunStateShape({...running, legacy_state: legacyState}));
  assert.equal(wire.validWireControlledRunStateShape({...running,
    legacy_state: {...legacyState, status: 'paused'}}), false);
  assert.equal(wire.validWireControlledRunStateShape({...running,
    legacy_state: {...legacyState, previous_stop_reason: 'entry'}}), false);
  assert.equal(wire.validWireControlCommandShape({...command, self_cid: cid('1'),
    operation: 'pause'}), false);
});

test('state observation revision is independently required and preserves legal zero', () => {
  assert.equal(legacyState.revision, 0);
  assert.equal(legacyState.control.revision, 17);
  assert.equal(running.control_revision, 17);
  assert.equal(wire.validWireControlledRunStateShape(running), true);
  assert.equal(wire.validWireControlledRunStateShape({...running,
    legacy_state: {...legacyState, revision: 1}}), true);
  const missing = Object.fromEntries(Object.entries(legacyState)
    .filter(([key]) => key !== 'revision'));
  assert.equal(wire.validWireControlledRunStateShape({...running, legacy_state: missing}), false);
  for (const revision of [null, -1, 0.5, 9007199254740992]) {
    assert.equal(wire.validWireControlledRunStateShape({...running,
      legacy_state: {...legacyState, revision}}), false);
  }
  assert.equal(legacyState.revision, 0, 'validation cannot fill from control revision');
});
