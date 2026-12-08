import assert from 'node:assert/strict';
import test from 'node:test';
import {captureInstalledStandardCreateLimits} from '../../../host-node/installed-effect-plan.mjs';
import {projectGitHubCommentEffectObservation} from '../site/github-comment-create.mjs';

type Input = Parameters<typeof projectGitHubCommentEffectObservation>[0];
type Codec = Input['moon'] & Parameters<typeof captureInstalledStandardCreateLimits>[0];
const moon = await import(new URL('../../../../_build/js/release/build/connectors/github/host_node/host_node.js',
  import.meta.url).href) as Codec;
const limits = captureInstalledStandardCreateLimits(moon);
const subjectId = 'I_original';
const project = (observation: Input['observation'], headers: Input['headers'] = []) =>
  projectGitHubCommentEffectObservation({moon, observation, headers, limits, subjectId});

test('installed comment Created remains provider evidence pending actual confirmation', () => {
  const fullDatabaseId = '9007199254740993';
  const body = Buffer.from(JSON.stringify({data: {addComment: {
    commentEdge: {node: {id: 'IC_original', fullDatabaseId}},
    subject: {id: subjectId, __typename: 'Issue'},
  }}}));
  const observation = Object.freeze({statusCode: 200, body});
  const result = project(observation);
  assert.deepEqual(result, {kind: 'provider-response', observation,
    providerEvidence: {kind: 'CreatedComment', comment_id: fullDatabaseId, node_id: 'IC_original'}});
  assert.equal('observation' in result && result.observation, observation);
  assert.ok(Object.isFrozen(result));
  assert.ok(Object.isFrozen(result.providerEvidence));
  for (const field of ['outcome', 'operation_ref', 'operationRef']) {
    assert.equal(Object.hasOwn(result, field), false, field);
  }
});

test('installed comment preserves known provider refusals', () => {
  for (const [statusCode, body, code, details] of [
    [403, '{}', 'GitHubCommentRefused', {http_status: 403}],
    [200, '{"errors":[{"type":"NOT_FOUND","message":"missing"}]}',
      'GitHubCommentRejected', {http_status: 200, type: 'NOT_FOUND'}],
  ] as const) {
    assert.deepEqual(project({statusCode, body: Buffer.from(body)}), {kind: 'typed-failure-response',
      outcome: {state: 'failed', error: {code, message: 'GitHub did not create the comment', details}}});
  }
});

test('installed comment preserves Unknown and the original projection error', () => {
  for (const [statusCode, headers, kind] of [
    [200, [], 'unclassified-response'],
    [429, [], 'provider-response'],
    [403, undefined, 'provider-response'],
  ] as const) {
    const observation = {statusCode, body: Buffer.from('{}')};
    const result = projectGitHubCommentEffectObservation({moon, observation, headers, limits, subjectId});
    assert.deepEqual(result, {kind});
  }

  const cause = new Error('OriginalProjectionFailure');
  const throwing = {...moon, githubCommentEffectOutcomeJson() { throw cause; }};
  assert.throws(() => projectGitHubCommentEffectObservation({moon: throwing, limits, subjectId,
    observation: {statusCode: 200, body: Buffer.from('{}')}}), error => error === cause);
});
