import assert from 'node:assert/strict';
import test from 'node:test';
import {createHash} from 'node:crypto';
import {canonicalText} from '../../scripts/check-canonical-json.mjs';
import {validClientBody} from '../../packages/client-wire/index.mjs';
import {runExplanation, unprojectedRunExplanation} from '../../scripts/fixtures/explanation-facts-vectors.mjs';
import {attachSavedRun, projectedContext, projectedFacts, sample, selector} from './fixtures/retained-sdk-reads.fixture.mjs';

const ref = runExplanation.run_ref;

test('saved Explanation requests admit only a bounded original Run read', () => {
  const connection = {mode: 'local', owner: 'local', consentRefs: [], runners: []};
  const body = {connection, ref, maxWireBytes: 65536, maxNodes: 10000, maxDepth: 64};
  for (const operation of ['run-explanation', 'run-explanation-context'] as const) {
    assert.equal(validClientBody(operation, body), true);
    for (const delta of [{maxWireBytes: 0}, {maxNodes: 0}, {maxDepth: 65}, {sampleItems: 1},
      {rawLiterals: true}, {expectedRevision: 0}, {ref: {...ref, extra: true}}, {reconstruct: true}]) {
      assert.equal(validClientBody(operation, {...body, ...delta}), false);
    }
  }
});

test('SDK reads only the attached Run and keeps cancellation and invalid replies local to each read', async t => {
  const {run, read, signal, stopped} = await attachSavedRun(t);
  const explain = (value: unknown, options?: Parameters<typeof run.explain>[0]) =>
    read('run-explanation', value, () => run.explain(options));
  const context = (value: unknown) => read('run-explanation-context', value, () => run.explainContext());
  const sampleInput = (value: unknown) => read('run-sample', value, () => run.sample(selector));

  const view = await explain(projectedFacts);
  assert.deepEqual(view, projectedFacts);
  assert.equal(view.explanation.state, 'projected');
  assert.ok(Object.isFrozen(view.explanation.facts.steps[0].meaning));
  assert.deepEqual(await explain(unprojectedRunExplanation), unprojectedRunExplanation);

  const original = projectedContext;
  const answer = await context(original);
  assert.deepEqual(answer, original);
  assert.equal(answer.explanation.state, 'projected');
  assert.deepEqual(answer.explanation.view.facts, view.explanation.facts);
  assert.ok(Object.isFrozen(answer.explanation.view.context.binding));
  const unavailable = {...original, explanation: {state: 'not_projected', reason: 'not_retained'}};
  assert.deepEqual(await context(unavailable), unavailable);

  const invalid = {code: 'InvalidClientHostRunExplanationView'};
  const other = {...ref, runDefinitionCid: 'sha256:' + '2'.repeat(64)};
  for (const foreign of [other, {...ref, namespaceId: 'foreign'}, {...ref, authorityScopeCid: other.runDefinitionCid}]) {
    await assert.rejects(explain({...projectedFacts, run_ref: foreign}), invalid);
    await assert.rejects(context({...original, run_ref: foreign}), invalid);
  }
  const damaged = structuredClone(original);
  damaged.explanation.view.context.binding.logical_map_cid = 'sha256:' + '0'.repeat(64);
  await assert.rejects(context(damaged), invalid);
  const facts = runExplanation.explanation.facts;
  const corrupt = (replacement: typeof facts) =>
    explain({...runExplanation, explanation: {state: 'projected', facts: replacement}});
  const zero = 'sha256:' + '0'.repeat(64);
  await assert.rejects(corrupt({...facts, self_cid: zero}), invalid);
  // Seal only the outer Facts using the independent fixture oracle. A stale
  // outer digest would hide failures of key validation or literal redaction.
  const reseal = ({self_cid: _previous, ...body}: typeof facts) =>
    ({...body, self_cid: 'sha256:' + createHash('sha256').update(canonicalText(body)).digest('hex')});
  const wrongKey = structuredClone(facts);
  wrongKey.steps[0].key.compiled_plan_cid = zero;
  await assert.rejects(corrupt(reseal(wrongKey)), invalid);
  const disclosed = structuredClone(facts);
  Object.assign(disclosed.steps[0].meaning.predicate.nodes[2], {value: 'private'});
  await assert.rejects(corrupt(reseal(disclosed)), invalid);
  for (const options of [{maxNodes: 2}, {maxDepth: 2}, {maxWireBytes: 1024}]) {
    await assert.rejects(explain(projectedFacts, options), invalid);
  }

  const retained = await sampleInput(sample);
  assert.deepEqual(retained, sample);
  assert.equal(retained.state, 'available');
  assert.equal(retained.data.kind, 'relation');
  assert.ok(Object.isFrozen(retained.data.rows[0]));
  for (const change of [{run_ref: other}, {step_id: zero}, {port_id: zero}, {role: 'output'}]) {
    await assert.rejects(sampleInput({...sample, source: {...sample.source, ...change}}),
      {code: 'InvalidClientHostRunSample'});
  }
  for (const outcome of [{state: 'forbidden'}, {state: 'expired'}, {state: 'unknown', reason: 'sample_read_unknown'}]) {
    assert.deepEqual(await sampleInput(outcome), outcome);
  }

  await assert.rejects(explain(projectedFacts, {signal}), error => error === stopped);
  assert.deepEqual(await explain(projectedFacts), projectedFacts);
});

test('HTTP read views keep the selected Run and the original control receipt', async () => {
  const {prepareHttpReadView, validWireControlCommandShape} = await import('../../packages/client-wire/index.mjs');
  const {computationPlan, effectfulStaticExplanationFixture} =
    await import('../../scripts/fixtures/effectful-static-plan-vectors.mjs');
  const {running, command, resumeOperationRef, acceptedResumeLookup} =
    await import('../../scripts/fixtures/interactive-run-control-vectors.mjs');
  const limits = {maxNodes: 10000, maxDepth: 64, maxWireBytes: 65536};
  const reject = (code: string): never => {throw Object.assign(new Error(code), {code});};
  const plan = {version: 'actql-run-plan-view/0.1', run_ref: ref, plan_view: computationPlan};
  const inspect = {version: 'actql-run-view/0.1', run_ref: ref, run_state: running,
    compiled_plan_cid: null, logical_map_cid: null, consistency: 'non_atomic', observation_scope: 'owner_local',
    components: [], quantities: [], sample: {state: 'forbidden'}, available_operations: [],
    capabilities: computationPlan.capabilities};
  for (const [operation, view, code, overflow] of [
    ['run-plan', plan, 'InvalidClientHostRunPlanView', undefined],
    ['inspect-run', inspect, 'InvalidClientHostRunView', 'InvalidClientHostRunView'],
    ['run-explanation', projectedFacts, 'InvalidClientHostRunExplanationView', 'RunExplanationReadLimit'],
    ['run-explanation-context', projectedContext, 'InvalidClientHostRunExplanationView', 'RunExplanationReadLimit'],
    ['run-sample', sample, 'InvalidClientHostRunSample', 'RunSampleReadLimit'],
  ] as const) {
    const wire = JSON.stringify(view);
    const maxWireBytes = Buffer.byteLength(wire);
    assert.equal(prepareHttpReadView(operation, {...limits, maxWireBytes}, ref, view, Buffer.byteLength, reject)(), wire);
    if (overflow) assert.throws(() => prepareHttpReadView(operation,
      {...limits, maxWireBytes: maxWireBytes - 1}, ref, view, Buffer.byteLength, reject), {code: overflow});
    for (const expected of [undefined, {...ref, namespaceId: 'foreign'},
      {...ref, authorityScopeCid: ref.runDefinitionCid}, {...ref, runDefinitionCid: ref.authorityScopeCid}]) {
      assert.throws(() => prepareHttpReadView(operation, limits, expected, view,
        () => assert.fail('foreign Run was encoded'), reject), {code});
    }
    assert.throws(() => prepareHttpReadView(operation, limits, ref, {}, Buffer.byteLength, reject), {code});
  }
  const unavailable = {state: 'unavailable', reason: 'not_retained'};
  assert.equal(prepareHttpReadView('run-sample', limits, ref, unavailable, Buffer.byteLength, reject)(),
    JSON.stringify(unavailable));
  const explanation = effectfulStaticExplanationFixture();
  assert.throws(() => prepareHttpReadView('static-explanation',
    {...limits, maxWireBytes: Buffer.byteLength(JSON.stringify(explanation)) - 1},
    undefined, explanation, Buffer.byteLength, reject), {code: 'StaticExplanationReadLimit'});
  const original = {...command, self_cid: resumeOperationRef.command_cid};
  assert(validWireControlCommandShape(original));
  const lookup = acceptedResumeLookup();
  for (const operation of ['resume-run', 'lookup-control-operation'] as const) {
    const body: Parameters<typeof prepareHttpReadView>[1] = operation === 'resume-run'
      ? {...limits, command: original} : {...limits, operationRef: resumeOperationRef};
    const check = (view: unknown): string => prepareHttpReadView(operation, body, original.run_ref, view, Buffer.byteLength, reject)();
    const wire = JSON.stringify(lookup);
    assert.equal(check(lookup), wire);
    const invalid = {code: 'InvalidClientHostControlOperationLookup'};
    assert.throws(() => prepareHttpReadView(operation, body, ref, lookup, Buffer.byteLength, reject), invalid);
    assert.throws(() => prepareHttpReadView(operation, {...body, maxWireBytes: Buffer.byteLength(wire) - 1},
      original.run_ref, lookup, Buffer.byteLength, reject), invalid);
    assert.throws(() => check(acceptedResumeLookup(ref.authorityScopeCid)), invalid);
    for (const field of ['receipt', 'observation'] as const) {
      const changed = structuredClone(lookup);
      changed[field].operation_ref.run_ref.namespaceId = 'foreign';
      assert.throws(() => check(changed), {code: 'InvalidClientHostControlOperationLookup'});
    }
  }
});
