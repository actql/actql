import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
import {join} from 'node:path';
import {pathToFileURL} from 'node:url';
import type {TestContext} from 'node:test';
import type {RunState} from '../../../../packages/sdk/index.mjs';
import {openHttpsExchangeFixture} from '../../../site-node/https-exchange-fixture.mjs';
import {commentSends, graphqlRoute} from './github-graphql.fixture.mjs';

type World = ReturnType<Parameters<typeof graphqlRoute>[0]>;
type Subject = NonNullable<World['subjects']> extends ReadonlyMap<string, infer Value> ? Value : never;
type CommentState = World & {comments: NonNullable<World['comments']>; subjects: Map<string, Subject>};
type Faults = NonNullable<Parameters<typeof openHttpsExchangeFixture>[1]>['faults'];
type CommentRun = Pick<RunState, 'run_id' | 'status' | 'next_action'>;
export type GithubCommentRow = Readonly<{node_id: string; comment: string}>;

export const githubCommentApprovalRow = {node_id: 'I_7', comment: 'approved by the Native CLI'} as const;
// SHA-256 of the canonical Relation preimage for the original approval row.
export const githubCommentApprovalLogicalResultCid = 'sha256:8b5ea3a00ce5f6cd4e8e3c2113c3193ea9500b322a54b2388da82b8072e616ad';

export function resolveGithubClientPackage(name: string): string {
  const consumer = process.env.ACTQL_TEST_GITHUB_CONSUMER;
  if (consumer === undefined) return import.meta.resolve(name);
  return pathToFileURL(createRequire(join(consumer, 'package.json')).resolve(name)).href;
}

export const loseCommentReply = {
  kind: 'apply-then-lose-reply', method: 'POST', pathname: '/graphql',
  bodyIncludes: 'mutation ActqlAddComment(',
} as const;

export function githubCommentProgram(mapping: Readonly<{target: string; mappingRef: string}>,
  rows: readonly GithubCommentRow[], {publishResult = true, commentField = 'comment'} = {}) {
  const values = commentField === 'comment' ? rows :
    rows.map(({node_id, comment}) => ({node_id, [commentField]: comment}));
  return JSON.stringify({version: 'actql/0.1', id: 'github-comment', stages: [{id: 'source', inputs: {},
    steps: [{values: {schema: {
      node_id: {type: 'string', nullable: false},
      [commentField]: {type: 'string', nullable: false}}, rows: values}, as: 'selected'}],
    results: {rows: {from: 'selected', fields: ['node_id', commentField]}},
    effects: {comment: {create: {target: mapping.target,
      mapping: mapping.mappingRef, from: {result: 'rows'}}}}}],
  results: publishResult ? {answer: {from: {stage: 'source', result: 'rows'}}} : {}});
}

export function requireGithubCommentPreview(state: CommentRun & {checkpoint?: Pick<
  NonNullable<RunState['checkpoint']>, 'kind' | 'checkpoint_id' | 'checkpoint_cid'>}) {
  assert.equal(state.status, 'waiting_checkpoint', JSON.stringify(state));
  assert.ok(state.run_id.length > 0);
  assert.ok(state.checkpoint);
  assert.equal(state.checkpoint.kind, 'effect_set');
  const {checkpoint_id, checkpoint_cid} = state.checkpoint;
  assert.ok(checkpoint_id.length > 0);
  assert.match(checkpoint_cid, /^sha256:[0-9a-f]{64}$/u);
  assert.deepEqual(state.next_action, {kind: 'resolve_checkpoint', checkpoint_id});
  return {runId: state.run_id, checkpointId: checkpoint_id, checkpointCid: checkpoint_cid};
}

export function requireUnresolvedGithubComment(state: CommentRun, runId: string) {
  assert.equal(state.run_id, runId);
  assert.equal(state.status, 'needs_reconciliation', JSON.stringify(state));
  assert.deepEqual(state.next_action, {kind: 'reconcile', effects: ['comment']});
}

export function githubCommentWorld(): CommentState {
  return {
    repositories: new Map([
      ['R_hello', {databaseId: 1296269, nameWithOwner: 'octocat/hello', issues: []}],
      ['R_other', {databaseId: 424242, nameWithOwner: 'octocat/other', issues: []}]]),
    names: new Map([['octocat/hello', 'R_hello'], ['octocat/other', 'R_other']]),
    subjects: new Map([
      ['I_7', {type: 'Issue', repository: 'R_hello', number: 7}],
      ['PR_8', {type: 'PullRequest', repository: 'R_hello', number: 8}],
      ['I_B1', {type: 'Issue', repository: 'R_other', number: 1}]]),
    comments: [],
  };
}

export async function openGithubCommentExchange(t: Pick<TestContext, 'after'> | undefined,
  faults: Faults = []) {
  const state = githubCommentWorld();
  const api = await openHttpsExchangeFixture(t, {faults, routes: [graphqlRoute(() => state)]});
  return {api, state};
}

// The authored logical text precedes exactly one original DispatchKey marker.
export function logicalCommentBody(body: string) {
  const marker = /\n\n<!-- actql:effect:(sha256:[0-9a-f]{64}) -->$/u.exec(body);
  assert.ok(marker, 'the physical body carries its original Common request marker');
  return body.slice(0, marker.index);
}

export function assertOneCommentAfterLostReply({api, state}: Awaited<ReturnType<typeof openGithubCommentExchange>>,
  {subjectId, body}: {subjectId: string; body: string}) {
  for (const request of api.seen()) {
    assert.equal(request.method, 'POST');
    assert.equal(request.path, '/graphql');
    assert.equal(request.authorized, true);
    const {query} = JSON.parse(request.body) as {query: string};
    assert.match(query, /^(?:query Actql(?:Repository|CommentSubject|ConfirmComment)|mutation ActqlAddComment)\(/u,
      'every request after setup is part of the comment exchange');
  }
  assert.equal(api.remainingFaults(), 0, 'the server applied the reply-loss fault');
  const sends = commentSends(api);
  assert.equal(sends.length, 1, 'the mutation was sent once');
  assert.equal(sends[0].variables.subjectId, subjectId);
  assert.equal(logicalCommentBody(sends[0].variables.body), body);
  assert.deepEqual(state.comments, [{subjectId, fullDatabaseId: '1000', body: sends[0].variables.body}]);
}
