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
