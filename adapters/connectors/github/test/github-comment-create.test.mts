// Independent HTTPS fixture tests for GitHub Issue comment requests and replies.
// Expectations come from the GitHub GraphQL documentation and the GraphQL
// specification. The combined Host tests cover durable dispatch and recovery.
import assert from 'node:assert/strict';
import {generateKeyPairSync} from 'node:crypto';
import {mkdtemp, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import * as commonMoon from
  '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import * as moon from
  '../../../../_build/js/release/build/connectors/github/host_node/host_node.js';
import {runtimeCore} from '../../../host-common/runtime-core.mjs';
import {openHttpsExchangeFixture} from
  '../../../site-node/https-exchange-fixture.mjs';
import {openSqliteCredentialJournal} from
  '../../../site-node/sqlite-credential-journal.mjs';
import {signRemoteCredentialGrant} from
  '../../../site-node/remote-credential-signature.mjs';
import {prepareGitHubCommentRequest, prepareGitHubCommentSubjectRequest,
  projectGitHubCommentEffectObservation, projectGitHubCommentSubjectResponse}
  from '../site/github-comment-create.mjs';
import {invokeScopedCredentialOperation} from '../../../host-common/owned-invocation-context.mjs';
import {callHttpsCredentialResource} from '../../../site-node/https-credential-resource.mjs';
import {commentSends, graphqlRoute} from './github-graphql.fixture.mjs';

import type {TestContext} from 'node:test';
type World = ReturnType<Parameters<typeof graphqlRoute>[0]>;
type Faults = NonNullable<Parameters<typeof openHttpsExchangeFixture>[1]>['faults'];
type Reply = Awaited<ReturnType<typeof callHttpsCredentialResource>>;
type Project = Parameters<typeof projectGitHubCommentEffectObservation>[0];
type Exchange = Readonly<{operation: string; http: Pick<Parameters<typeof invokeScopedCredentialOperation>[0],
  'method' | 'path' | 'headers' | 'responseHeaders' | 'maxRequestBytes' | 'maxResponseBytes'>}>;
type WireReply = Awaited<ReturnType<NonNullable<World['commentReply']>>>;
const cid = (digit: string) => `sha256:${digit.repeat(64)}`;
const runtime = runtimeCore(commonMoon);
const control = runtime.remoteCredentialControl;
const limits = {maxRequestBytes: 300_000, maxResponseBytes: 100_000,
  maxNodes: 10_000, maxDepth: 32};
const published = {nodeId: 'R_A', databaseId: 1296269,
  nameWithOwner: 'octo/hello'};

// Repository A (published) and B, with an Issue and a pull request in A and
// an Issue in B.
const newWorld = (): World & {comments: NonNullable<World['comments']>} => ({
  repositories: new Map([
    ['R_A', {databaseId: 1296269, nameWithOwner: 'octo/hello', issues: []}],
    ['R_B', {databaseId: 424242, nameWithOwner: 'octo/other', issues: []}]]),
  names: new Map([['octo/hello', 'R_A'], ['octo/other', 'R_B']]),
  subjects: new Map([
    ['I_A7', {type: 'Issue', repository: 'R_A', number: 7}],
    ['PR_A8', {type: 'PullRequest', repository: 'R_A', number: 8}],
    ['I_B1', {type: 'Issue', repository: 'R_B', number: 1}]]),
  comments: []});

async function setup(t: TestContext, {world = newWorld(), faults}: {world?: World; faults?: Faults} = {}) {
  const fixture = await openHttpsExchangeFixture(t, {faults,
    routes: [graphqlRoute(() => world)]});
  const root = await mkdtemp(join(tmpdir(), 'actql-github-comment-'));
  const authority = generateKeyPairSync('ed25519');
  const journal = openSqliteCredentialJournal(join(root, 'journal'), {
    credentialAuthorities: new Map([['authority-a',
      new Map([['key-a', authority.publicKey]])]]),
  });
  t.after(async () => {
    journal.close();
    if (process.env.ACTQL_TEST_PRESERVE_SCRATCH === '1') {
      t.diagnostic(`Retained GitHub comment credential fixture: ${root}`);
    } else await rm(root, {recursive: true, force: true});
  });
  let grants = 0;
  // One single-use grant for one operation.
  const authorize = (operation: string) => {
    const scope = Object.freeze({
      issuerAuthority: 'authority-a', principal: 'principal-a',
      namespaceId: 'namespace-a', environment: 'production',
      siteKey: 'site-a', siteGeneration: 1, runtimeBundleCid: cid('a'),
      connectorRegistration: 'github', connectorRevision: 'github/0.1',
      resourceOrigin: fixture.origin, operation,
      runInvocationCid: cid('b'), taskAttempt: 1,
      dispatchRequestCid: `sha256:${String(grants++).padStart(64, '0')}`,
      expiresUnixMilliseconds: 2_000_000_000_000n, maxUses: 1,
    });
    const grant = control.prepare(scope);
    journal.acceptGrant(signRemoteCredentialGrant(grant, control,
      {keyId: 'key-a', privateKey: authority.privateKey}), control);
    return {grant, scope, useId: `use-${grants}`};
  };
  const credential = {control, journal, resolveSecret: async () => 'token-a',
    ca: fixture.ca, now: () => 1_999_999_999_999};
  const request = prepareGitHubCommentRequest({moon, origin: fixture.origin, subjectId: 'I_A7', body: 'hello'});
  const exchange = async (body: string, create: boolean) => {
    const {operation, http} = JSON.parse(moon.githubCommentExchangeJson(fixture.origin, create)) as Exchange;
    return await invokeScopedCredentialOperation({...http, authorization: authorize(operation),
      credential, callResource: callHttpsCredentialResource, operation, body}) as Reply;
  };
  const check = async (subject = 'I_A7') => {
    const input = {moon, subjectId: subject, repository: published, limits};
    const body = prepareGitHubCommentSubjectRequest(input);
    return projectGitHubCommentSubjectResponse({...input, response: await exchange(body, false)});
  };
  const observe = async () => {
    const {useCid, statusCode, body, headers} = await exchange(request.body, true);
    assert.ok(typeof statusCode === 'number', 'the provider returned an HTTP response');
    return {observation: {useCid, statusCode, body}, headers};
  };
  const project = (observation: Project['observation'], headers: Project['headers'], subject = 'I_A7') =>
    projectGitHubCommentEffectObservation({moon, observation, headers, limits, subjectId: subject});
  return {fixture, world, journal, check, observe, project};
}

const base = {moon, origin: 'https://api.github.com', subjectId: 'I_A7'};

test('the request is the fixed mutation and its identity is the exact bytes',
  () => {
    const first = prepareGitHubCommentRequest({...base, body: 'hello'});
    assert.equal(first.path, '/graphql');
    const sent = JSON.parse(first.body);
    assert.match(sent.query, /^mutation ActqlAddComment\(/u);
    assert.deepEqual(sent.variables, {subjectId: 'I_A7', body: 'hello'});
    assert.equal(prepareGitHubCommentRequest({...base, body: 'hello'})
      .requestCid, first.requestCid);
    assert.notEqual(prepareGitHubCommentRequest({...base, body: 'hello!'})
      .requestCid, first.requestCid);
    assert.notEqual(prepareGitHubCommentRequest({...base, subjectId: 'I_A8',
      body: 'hello'}).requestCid, first.requestCid);
    for (const [left, right] of [['café', 'café'],
      ['line\r\nnext', 'line\nnext'], ['a b', 'a b']]) {
      const a = prepareGitHubCommentRequest({...base, body: left});
      const b = prepareGitHubCommentRequest({...base, body: right});
      assert.notEqual(a.body, b.body);
      assert.notEqual(a.requestCid, b.requestCid, JSON.stringify([left, right]));
      assert.equal(JSON.parse(a.body).variables.body, left);
    }
    for (const invalid of [{body: ''}, {subjectId: ''},
      {origin: 'http://api.github.com'}, {body: 'x'.repeat(65_537)}]) {
      assert.throws(() => prepareGitHubCommentRequest({...base,
        body: 'hello', ...invalid}));
    }
  });

test('only an Issue of the published repository passes the subject check',
  async t => {
    const context = await setup(t);
    assert.deepEqual(await context.check('I_A7'), {nodeId: 'I_A7', number: 7});
    for (const [subject, code] of [
      ['PR_A8', 'GitHubCommentSubjectNotIssue'],
      ['I_B1', 'GitHubCommentForeignRepository'],
      ['I_GONE', 'GitHubCommentSubjectUnavailable'],
    ]) {
      await assert.rejects(context.check(subject), {code}, subject);
    }
    assert.equal(commentSends(context.fixture).length, 0);
  });

test('a created comment retains its exact Issue and request headers', async t => {
  const context = await setup(t);
  await context.check();
  const {observation, headers} = await context.observe();
  const projected = context.project(observation, headers);
  assert.equal(projected.kind, 'provider-response');
  assert.deepEqual(projected.providerEvidence,
    {kind: 'CreatedComment', comment_id: '1000', node_id: 'IC_1000'});
  assert.equal(Object.hasOwn(projected, 'outcome'), false);
  assert.deepEqual(context.world.comments, [{subjectId: 'I_A7',
    body: 'hello', fullDatabaseId: '1000'}]);
  const seen = context.fixture.seen().filter(entry => entry.pathname === '/graphql' &&
    JSON.parse(entry.body).query.startsWith('mutation'));
  assert.equal(seen.length, 1);
  assert.equal(seen[0].headers['x-github-api-version'], '2026-03-10');
  assert.equal(seen[0].headers['user-agent'], 'actql-github-connector/0.1');
});

test('a lost comment reply remains unknown in the credential journal', async t => {
  const context = await setup(t, {faults: [{kind: 'lose-reply', method: 'POST', pathname: '/graphql'}]});
  await assert.rejects(context.observe());
  assert.equal(context.journal.recover().at(-1)!.outcome, 'unknown');
  assert.equal(commentSends(context.fixture).length, 1);
});

test('only documented outcomes settle a comment; the rest stay unknown',
  async t => {
    for (const [reply, kind, extra] of [
      [{body: {errors: [{type: 'NOT_FOUND', message: 'x'}]}},
        'typed-failure-response', {http_status: 200, type: 'NOT_FOUND'}],
      [{body: {data: {addComment: null},
        errors: [{type: 'FORBIDDEN', message: 'x'}]}},
      'unclassified-response'],
      [{body: {errors: [{type: 'RATE_LIMITED', message: 'x'}]}},
        'unclassified-response'],
      // Malformed request errors are not evidence that nothing ran.
      [{body: {errors: [{}]}}, 'unclassified-response'],
      [{body: {errors: [{message: 42}]}}, 'unclassified-response'],
      [{body: {errors: []}}, 'unclassified-response'],
      [{body: {data: null, errors: [{type: 'NOT_FOUND', message: 'x'}]}},
        'unclassified-response'],
      [{body: {data: {addComment: {commentEdge: {node: {id: 'IC_9',
        fullDatabaseId: '9'}}, subject: {__typename: 'PullRequest',
        id: 'I_A7'}}}}}, 'unclassified-response'],
      [{body: {data: {addComment: {commentEdge: {node: {id: 'IC_9',
        fullDatabaseId: '9'}}, subject: {__typename: 'Issue', id: 'I_B1'}}}}},
      'unclassified-response'],
      [{status: 403, body: {message: 'Resource not accessible'}},
        'typed-failure-response', {http_status: 403}],
      [{status: 403, headers: {'retry-after': '60'}, body: {}},
        'provider-response'],
      [{status: 429, body: {}}, 'provider-response'],
      [{status: 502, body: ''}, 'provider-response'],
    ]) {
      const world = {...newWorld(), commentReply: () => reply as WireReply};
      const context = await setup(t, {world});
      const {observation, headers} = await context.observe();
      const projected = context.project(observation, headers);
      assert.equal(projected.kind, kind, JSON.stringify(reply));
      if (extra !== undefined) {
        assert.deepEqual(projected.outcome?.error.details, extra, JSON.stringify(reply));
      } else {
        assert.equal(Object.hasOwn(projected, 'outcome'), false);
      }
      assert.equal(commentSends(context.fixture).length, 1);
    }
  });

test('a recovered 403 without its headers stays unknown', async t => {
  const world = {...newWorld(), commentReply: () => ({status: 403,
    body: {message: 'Resource not accessible'}})};
  const context = await setup(t, {world});
  const {observation} = await context.observe();
  assert.equal(context.project(observation, undefined).kind,
    'provider-response');
  const created = {data: {addComment: {commentEdge: {node: {id: 'IC_5',
    fullDatabaseId: '5'}}, subject: {__typename: 'Issue', id: 'I_A7'}}}};
  const confirmed = context.project({...observation,
    statusCode: 200, body: Buffer.from(JSON.stringify(created))}, undefined);
  assert.equal(confirmed.kind, 'provider-response');
  assert.deepEqual(confirmed.providerEvidence,
    {kind: 'CreatedComment', comment_id: '5', node_id: 'IC_5'});
  // The same reply is not a success for another row's subject.
  assert.equal(context.project({...observation,
    statusCode: 200, body: Buffer.from(JSON.stringify(created))}, undefined,
  'I_B1').kind, 'unclassified-response');
});

test('a recovered reply keeps its classification without headers', async t => {
  for (const [body, kind] of [
    [{errors: [{type: 'NOT_FOUND', message: 'x'}]}, 'typed-failure-response'],
    [{errors: [{}]}, 'unclassified-response'],
    [{errors: [{message: 42}]}, 'unclassified-response'],
  ]) {
    const world = {...newWorld(), commentReply: () => ({body})};
    const context = await setup(t, {world});
    const {observation} = await context.observe();
    assert.equal(context.project(observation, undefined).kind, kind, JSON.stringify(body));
  }
});
