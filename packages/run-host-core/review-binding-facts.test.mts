import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';

const abiUrl = new URL('./review-binding-facts.fixture.mjs', import.meta.url).href;
const source = new URL('./index.mjs', import.meta.url);
const hook = registerHooks({resolve(specifier, context, next) {
  if (specifier === './dist/client_values_host_abi.js' && context.parentURL &&
      new URL(context.parentURL).pathname === source.pathname) {
    return {url: abiUrl, shortCircuit: true};
  }
  return next(specifier, context);
}});
const owner = await import(source.href) as typeof import('./index.mjs');
const foreign = await import(source.href + '?foreign-review-facts') as typeof owner;
const {calls} = await import(abiUrl) as typeof import('./review-binding-facts.fixture.mjs');
hook.deregister();
const limits = {maxWireBytes: 65536, maxNodes: 4096, maxDepth: 32};

test('Review facts consume the original evidence without parsing caller-visible wire or readmission', async () => {
  const review = owner.admitRunEvidenceValue('review_projection', 'opaque synthetic fixture', limits);
  const admitted = calls.at(-1);
  assert.equal(admitted?.name, 'admit');
  const original = admitted.value;
  calls.length = 0;
  const first = owner.effectReviewProjectionBindingFacts(review);
  await Promise.resolve();
  const second = owner.effectReviewProjectionBindingFacts({...review, wire: 'foreign visible DATA', cid: 'foreign'});
  assert.deepEqual(first, {previewCid: 'original Preview', authoringContextCid: 'original Authoring Context',
    authorityScopeCid: 'original scope', approvalClaims: ['effect_scope_approved']});
  assert.deepEqual(second, first);
  assert(Object.isFrozen(first)); assert(Object.isFrozen(first.approvalClaims));
  assert.throws(() => Reflect.apply(Array.prototype.push, first.approvalClaims, ['partial_application_accepted']), TypeError);
  assert(calls.every(call => call.name === 'facts'), 'Pure observation must not invoke evidence admission');
  assert(calls.every(call => call.value === original), 'Any projection consumes the same original');
});

test('Review facts refuse copied tokens foreign namespaces and a different admitted family', () => {
  const review = owner.admitRunEvidenceValue('review_projection', 'fixture', limits);
  const other = foreign.admitRunEvidenceValue('review_projection', 'fixture', limits);
  calls.length = 0;
  for (const value of [{...review, token: {...review.token}}, other, 'raw wire', undefined]) {
    assert.throws(() => owner.effectReviewProjectionBindingFacts(value as Parameters<typeof owner.effectReviewProjectionBindingFacts>[0]), /ForeignRunHostHandle/u);
  }
  assert.equal(calls.length, 0, 'Foreign originals must refuse before the ABI');
  const authoring = owner.admitRunEvidenceValue('authoring_context', 'fixture', limits);
  assert.throws(() => owner.effectReviewProjectionBindingFacts(authoring), /InvalidRunHostReviewProjection/u);
});
