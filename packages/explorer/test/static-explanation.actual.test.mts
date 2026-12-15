import assert from 'node:assert/strict';
import test from 'node:test';
import {canonicalJson, connectInProcess} from '../../sdk/host-port.mjs';
import {staticExplanationReadModel} from '../../explorer-ui/read-model.mjs';
import type {createExplorerGateway} from '../gateway.mjs';
import {createExplorerBrowserSource} from '../browser-source.mjs';
import {harness, origin, ref} from '../gateway-test.fixture.mjs';
import {effectfulStaticExplanationFixture} from '../../../scripts/fixtures/effectful-static-plan-vectors.mjs';
import {runExplanation} from '../../../scripts/fixtures/explanation-facts-vectors.mjs';

function browserForGateway(gateway: ReturnType<typeof createExplorerGateway>) {
  let cookie: string | undefined;
  return createExplorerBrowserSource({origin, fetch: async (url, init) => {
    const response = await gateway.fetch(new Request(url, {...init,
      headers: {...init!.headers, Host: '127.0.0.1:43210', Origin: origin, ...(cookie ? {Cookie: cookie} : {})}}));
    const setCookie = response.headers.get('set-cookie');
    if (setCookie !== null) cookie = setCookie.split(';')[0];
    return response;
  }});
}

// Present canonical authored DATA through the actual compiled Common renderer.
// The Gateway fixture uses the public SDK shape without a business Host.
test('Static Context renders deterministic EN and JA from one unchanged Plan', async () => {
  const {renderStaticExplanationNarrative} = await import('../../run-host-core/explanation-narrative.mjs');
  const {renderStaticExplanationNarrative: renderInstalled} =
    await import('@actql/local-node/_internal/explanation-narrative');
  const original = effectfulStaticExplanationFixture();
  const wire = canonicalJson(original, {dataKeys: true});
  for (const locale of ['en', 'ja'] as const) {
    assert.deepEqual(renderInstalled(wire, locale), renderStaticExplanationNarrative(wire, locale));
  }
  type Locale = Parameters<typeof renderStaticExplanationNarrative>[1];
  assert.throws(() => renderInstalled(wire, 'fr' as Locale), {code: 'InvalidStaticExplanationNarrative'});
  assert.throws(() => renderInstalled(' '.repeat(65537), 'en'), {code: 'StaticExplanationNarrativeLimit'});
  assert.throws(() => renderInstalled('{}', 'en'), {code: 'InvalidStaticExplanationNarrative'});
  const render: NonNullable<Parameters<typeof staticExplanationReadModel>[1]['render']> = (view, locale) => {
    assert.equal(view, original);
    return renderStaticExplanationNarrative(wire, locale);
  };
  const en = staticExplanationReadModel(original, {render});
  const ja = staticExplanationReadModel(original, {render, locale: 'ja'});
  assert.equal(JSON.stringify(staticExplanationReadModel(original, {render})), JSON.stringify(en));
  assert.deepEqual(en.story.occurrences.map(occurrence => occurrence.explanation.text),
    renderStaticExplanationNarrative(wire, 'en').steps);
  assert.deepEqual(ja.context.map(item => item.text), renderStaticExplanationNarrative(wire, 'ja').context);
  assert.deepEqual(ja.plan, en.plan);
  assert.deepEqual(en.context.map(item => item.origin), original.context.items);
  assert.deepEqual(ja.context.map(item => item.origin), original.context.items);
  assert.equal(en.context[0].text, 'Read "crm"."accounts" through view "accounts"');
  assert.equal(en.context[1].text, 'Apply model task "model-task:review" to each input row');
  assert.equal(ja.context[1].text, 'モデルタスク "model-task:review" を各入力行に適用');
  assert.equal(en.context[2].text, 'Declare Result "updates"');
  assert.equal(en.context[3].text, 'Declared write update "connector://crm/account" on fields "tag" · Contract minimum approval: required · Current decision unknown');
  assert.match(ja.context[3].text, /更新.*対象フィールド "tag".*現在の判断は不明/u);
  assert.equal(en.plan.effectful!.observations.approval.state, 'unknown');
  assert.deepEqual(en.story.capabilities.sample_capture, []);
  assert(Object.isFrozen(en.context[0].origin));
  assert.throws(() => renderStaticExplanationNarrative(wire, 'fr' as Locale), {code: 'InvalidStaticExplanationNarrative'});
  assert.throws(() => renderStaticExplanationNarrative(' '.repeat(65537), 'en'),
    {code: 'StaticExplanationNarrativeLimit'});
  assert.throws(() => renderStaticExplanationNarrative('{}', 'en'), {code: 'InvalidStaticExplanationNarrative'});
});

test('Explorer static explanation uses one SDK read through the original authenticated Gateway', async () => {
  const original = effectfulStaticExplanationFixture(), calls: unknown[] = [];
  const h = harness({client: {explain(input, options) {
    calls.push({input, options}); return structuredClone(original);
  }, plan() {assert.fail('no separate Plan compilation');}, attach() {assert.fail('no Run');}}});
  const input = {stages: []}, options = {maxNodes: 2000};
  assert.equal((await h.send('/api/read/static-explanation', {input, options})).status, 401);
  const browser = browserForGateway(h.gateway);
  const capabilities = await browser.connect(h.gateway.issueBootstrap().bootstrap);
  assert.equal(capabilities.sample, false); assert.equal(capabilities.control, false);
  const model = await browser.staticExplanation(input, options, 'ja');
  assert.equal(model.plan.logicalMapCid, original.context.binding.logical_map_cid);
  assert.equal(model.story.locale, 'ja');
  assert.equal(model.context[1].text, 'モデルタスク "model-task:review" を各入力行に適用');
  assert.deepEqual(calls, [{input, options: {maxWireBytes: 65536, maxNodes: 2000, maxDepth: 64}}]);
  const session = await h.connect();
  for (const body of [{input, locale: 'fr'}, {input, options: {start: true}}, {input, ref}]) {
    assert.equal((await h.read('static-explanation', body, session)).status, 400);
  }
  assert.equal(calls.length, 1);
  await h.gateway.close();
});

test('SDK and Explorer read current Source pushdown without changing original explanation identities', async t => {
  const staticOriginal = effectfulStaticExplanationFixture();
  const savedOriginal = {...runExplanation, run_ref: ref};
  const staticPushdown = [{step_id: staticOriginal.facts.steps[0].step_id,
    operation: 'filter', decision: 'residual', reason: 'semantic_mismatch'}] as const;
  const savedPushdown = [{step_id: runExplanation.explanation.facts.steps[0].step_id,
    operation: 'filter', decision: 'prefilter', reason: 'host_rechecks'}] as const;
  const staticExtended = {...staticOriginal, source_pushdown: staticPushdown};
  const savedExtended = {...savedOriginal, execution_attempts: [{task: 0, attempt: 1,
    strategy_revision: 0, site: 'local', logical_step_ids: [savedPushdown[0].step_id],
    candidates: [{registration: 'local-compute', state: 'selected'}], quantities: [],
    source_pushdown: savedPushdown}]};
  let staticReply: unknown = staticOriginal;
  let savedReply: unknown = savedOriginal;
  const client = await connectInProcess({mode: 'local', owner: 'local'}, {async perform(operation) {
    switch (operation) {
      case 'connect': return {version: 'actql-client-host/0.1', mode: 'local', owner: 'local',
        durability: 'volatile', scopeRef: 'source-pushdown-explanation', capabilities: [], limits: {
          maxReadWireBytes: 65536, maxRowWireBytes: 1024, maxRowRetainedValueBytes: 1024,
          maxRetainedValueBytes: 4096, maxRows: 10, maxBatchRows: 10, maxBatchRetainedValueBytes: 2048}};
      case 'attach': return {ref, durability: 'volatile', revision: 0};
      case 'static-explanation': return structuredClone(staticReply);
      case 'run-explanation': return structuredClone(savedReply);
      default: return assert.fail(`unexpected operation ${operation}`);
    }
  }});
  t.after(() => client.close());
  const {gateway} = harness({client: {attach: reference => client.attach(reference),
    explain: (input, options) => client.explain(input, options)}});
  t.after(() => gateway.close());
  const browser = browserForGateway(gateway);
  await browser.connect(gateway.issueBootstrap().bootstrap);
  const input = 'SELECT 1', options = {format: 'sql'} as const;
  const execution = await client.attach(ref);
  assert.deepEqual(await client.explain(input, options), staticOriginal);
  assert.deepEqual(await execution.explain(), savedOriginal);
  const originalDisplay = await browser.staticExplanation(input, options);
  assert.deepEqual(await browser.explain(ref), savedOriginal);

  staticReply = staticExtended;
  savedReply = savedExtended;
  assert.deepEqual(await client.explain(input, options), staticExtended);
  assert.deepEqual(await execution.explain(), savedExtended);
  assert.deepEqual(await browser.staticExplanation(input, options), originalDisplay);
  assert.deepEqual(await browser.explain(ref), savedExtended);
});

test('Explorer static explanation discards a late read after the original Gateway session changes', async () => {
  const entered = Promise.withResolvers<void>(), pending = Promise.withResolvers<ReturnType<typeof effectfulStaticExplanationFixture>>();
  const h = harness({client: {explain() {entered.resolve(); return pending.promise;},
    attach() {assert.fail('no replacement Run');}}});
  const original = await h.connect();
  const read = Promise.resolve(h.read('static-explanation', {input: 'SELECT 1'}, original));
  await Promise.race([entered.promise, read.then(() => assert.fail('read did not start'))]);
  await h.connect();
  pending.resolve(effectfulStaticExplanationFixture());
  const response = await read;
  assert.notEqual(response.status, 200);
  assert.doesNotMatch(await response.text(), /model-task:review/);
  await h.gateway.close();
});


function originalSavedContext() {
  const original = effectfulStaticExplanationFixture();
  return {version: 'actql-run-explanation-context-view/0.1', run_ref: structuredClone(ref),
    explanation: {state: 'projected', view: {...original, plan: original.plan.computation.plan_view}}};
}

test('Explorer renders retained Saved Context from one attached Execution read', async t => {
  const original = originalSavedContext(), calls: unknown[] = [];
  const h = harness({client: {attach(reference) {
    calls.push(['attach', reference]);
    return {explainContext(options) {
      calls.push(['context', options]);
      return structuredClone(original);
    }, explain() {assert.fail('no second Facts read');},
    plan() {assert.fail('no second Plan read');}};
  }, explain() {assert.fail('no static explanation of current input');}}});
  t.after(() => h.gateway.close());
  assert.equal((await h.send('/api/read/run-explanation-context', {ref})).status, 401);
  assert.deepEqual(calls, []);
  const browser = browserForGateway(h.gateway);
  await browser.connect(h.gateway.issueBootstrap().bootstrap);
  const value = await browser.runContext(ref, 'ja');
  assert.deepEqual(calls, [['attach', ref], ['context', {maxWireBytes: 65536, maxNodes: 10000, maxDepth: 64}]]);
  assert.deepEqual(value.runRef, ref);
  assert.equal(value.explanation.state, 'projected');
  assert.equal(value.plan!.logicalMapCid, original.explanation.view.context.binding.logical_map_cid);
  assert.equal(value.explanation.story.scope, 'computation_component');
  assert.deepEqual(value.explanation.context.map(item => item.origin), original.explanation.view.context.items);
  assert.equal(value.explanation.context[1].text, 'モデルタスク "model-task:review" を各入力行に適用');
  assert.match(value.explanation.context.at(-1)!.text, /現在の判断は不明/u);
});

test('Explorer preserves authorized Saved absence and refuses a foreign original', async t => {
  let reply: ReturnType<typeof originalSavedContext> | {version: string; run_ref: typeof ref;
    explanation: {state: 'not_projected'; reason: 'not_retained'}} = {version: 'actql-run-explanation-context-view/0.1', run_ref: structuredClone(ref),
    explanation: {state: 'not_projected', reason: 'not_retained'}};
  const h = harness({client: {attach() {return {explainContext: () => structuredClone(reply),
    plan() {assert.fail('missing Context cannot trigger another read');}};}}});
  t.after(() => h.gateway.close());
  const browser = browserForGateway(h.gateway);
  await browser.connect(h.gateway.issueBootstrap().bootstrap);
  assert.deepEqual(await browser.runContext(ref), {runRef: ref, plan: null, explanation: reply.explanation});
  const selected = await h.connect();
  assert.equal((await h.read('run-explanation-context', {ref, locale: 'fr'}, selected)).status, 400);
  reply = originalSavedContext();
  reply.run_ref.namespaceId = 'different';
  const response = await h.read('run-explanation-context', {ref}, selected);
  assert.notEqual(response.status, 200);
  assert.doesNotMatch(await response.text(), /model-task:review/u);
});

test('Explorer discards retained Saved Context when the selected session changes in flight', async t => {
  const entered = Promise.withResolvers<void>(), pending = Promise.withResolvers<ReturnType<typeof originalSavedContext>>();
  const h = harness({client: {attach(reference) {
    assert.deepEqual(reference, ref); return {explainContext() {entered.resolve(); return pending.promise;}};
  }}});
  t.after(async () => {pending.resolve(originalSavedContext()); await h.gateway.close();});
  const selected = await h.connect();
  const lookup = Promise.resolve(h.read('run-explanation-context', {ref}, selected));
  await Promise.race([entered.promise, lookup.then(() => assert.fail('original read did not start'))]);
  await h.connect();
  pending.resolve(originalSavedContext());
  const response = await lookup;
  assert.notEqual(response.status, 200);
  assert.doesNotMatch(await response.text(), /model-task:review/u);
});
