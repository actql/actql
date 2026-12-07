// Actual pure provider helpers with an explicit physical encoder port. Tags
// below are fixture DATA, not Core DispatchKey/approval/claim or send evidence.
import assert from 'node:assert/strict';
import test from 'node:test';
import {GITHUB_COMMENT_STAMP_RECIPE, type LogicalRequestFields,
  finalizeGitHubCommentRequest, prepareGitHubCommentRequest, restoreGitHubCommentRequest} from '../site/github-comment-create.mjs';

type Finalizer = Parameters<typeof finalizeGitHubCommentRequest>[0]['moon'];
type Encoder = Parameters<typeof prepareGitHubCommentRequest>[0]['moon'];
type Restorer = Parameters<typeof restoreGitHubCommentRequest>[0]['moon'];
const live = await import(new URL(
  '../../../../_build/js/release/build/connectors/github/host_node/host_node.js', import.meta.url).href) as Finalizer & Encoder & Restorer & {
    githubLogicalCommentRequest(origin: string, resource: string, row: unknown): LogicalRequestFields;
  };

function prepareGitHubCommentLogicalRequest({origin, subjectId, body}: {origin: string; subjectId: string; body: string}) {
  return live.githubLogicalCommentRequest(origin, 'issue_comments', {subject_id: subjectId, body});
}

const origin = 'https://api.github.test', subjectId = 'I_original';
const tag = 'sha256:' + 'a'.repeat(64);
function providerPort(encode: Finalizer['githubFinalizeCommentRequestJson'] = live.githubFinalizeCommentRequestJson) {
  const calls: {subject: string; body: string; tag?: string}[] = [];
  const moon = {
    githubCommentRequestCid: live.githubCommentRequestCid,
    githubAddCommentRequestJson(subject: string, body: string) {
      calls.push({subject, body});
      return live.githubAddCommentRequestJson(subject, body);
    },
    githubFinalizeCommentRequestJson(origin: string, subject: string, body: string, tag: string) {
      assert.equal(this, moon);
      calls.push({subject, body, tag});
      return encode(origin, subject, body, tag);
    },
  };
  return {moon, calls};
}

test('Comment logical preparation stays separate and finalizes exact body and original tag DATA', () => {
  const f = providerPort();
  for (const [body, expectedCid] of [
    ['cafe\u0301\r\n東京', 'sha256:be33ff3419befeaa34d29b10ca98162a1c6242e26a3aaf4d9b0d7f4a11c9c358'],
    ['', 'sha256:b3a5661ffe8934567c377e0485ff45eb3372d0178fdd291b4429d34d564e4a27'],
  ]) {
    const before = f.calls.length;
    const logical = prepareGitHubCommentLogicalRequest({origin, subjectId, body});
    assert(Object.isFrozen(logical));
    assert.equal(f.calls.length, before);
    assert.equal(Object.hasOwn(logical, 'body'), false);
    assert.equal(Object.hasOwn(logical, 'requestCid'), false);
    const final = finalizeGitHubCommentRequest({moon: f.moon, request: logical, requestTag: tag});
    assert.equal(f.calls.length, before + 1);
    assert.deepEqual(f.calls.at(-1), {subject: subjectId, body, tag});
    assert.equal(final.logicalBody, body); assert.equal(final.requestTag, tag);
    assert.equal(final.requestCid, expectedCid); assert(Object.isFrozen(final));
    for (const key of Object.keys(logical) as (keyof typeof logical)[]) assert.equal(final[key], logical[key]);
    assert.equal(JSON.parse(final.body).variables.body, body + '\n\n<!-- actql:effect:' + tag + ' -->');
    assert.equal(JSON.parse(final.body).variables.subjectId, subjectId);
  }
  assert.deepEqual(GITHUB_COMMENT_STAMP_RECIPE,
    {separator: '\n\n', prefix: '<!-- actql:effect:', suffix: ' -->'});
  assert(Object.isFrozen(GITHUB_COMMENT_STAMP_RECIPE));
});

test('Comment final transport uses the existing provider CID domain for changed bytes', () => {
  const f = providerPort();
  const old = prepareGitHubCommentRequest({moon: f.moon, origin, subjectId, body: 'original'});
  const logical = prepareGitHubCommentLogicalRequest({origin, subjectId, body: 'original'});
  const a = finalizeGitHubCommentRequest({moon: f.moon, request: logical, requestTag: tag});
  const b = finalizeGitHubCommentRequest({moon: f.moon, request: logical,
    requestTag: 'sha256:' + 'b'.repeat(64)});
  assert.notEqual(a.body, old.body); assert.notEqual(a.requestCid, old.requestCid);
  assert.notEqual(a.requestCid, b.requestCid);
  assert.equal(a.logicalBody, b.logicalBody); assert.equal(a.logicalBody, 'original');
  assert.equal(logical.logicalBody, 'original');
  assert.equal(f.calls.length, 3); // One historical physical call, two distinct final bodies.
});

test('Comment marker refuses malformed or missing DATA without invoking an encoder or accessor', () => {
  const f = providerPort();
  const logical = prepareGitHubCommentLogicalRequest({origin, subjectId, body: 'original'});
  for (const requestTag of [undefined, '', 'original', {scope: tag}, 'SHA256:' + 'a'.repeat(64)]) {
    assert.throws(() => finalizeGitHubCommentRequest({moon: f.moon, request: logical, requestTag: requestTag as string}),
      {code: 'InvalidGitHubCommentRequest'});
  }
  for (const body of [undefined, null, '\ud800']) {
    assert.throws(() => prepareGitHubCommentLogicalRequest({origin, subjectId, body: body as string}),
      {code: typeof body === 'string' ? 'InvalidGitHubCommentRequest' : 'GitHubCommentValueRefused'});
  }
  for (const changed of [{...logical, method: 'PUT'}, {...logical, path: '/other'},
    {...logical, requestCid: tag}, {...logical, version: 'foreign'}]) {
    assert.throws(() => finalizeGitHubCommentRequest({moon: f.moon, request: changed, requestTag: tag}),
      {code: 'InvalidGitHubCommentRequest'});
  }
  let getters = 0;
  const changed = {...logical};
  Object.defineProperty(changed, 'logicalBody', {enumerable: true, get() {getters++; return 'foreign';}});
  assert.throws(() => finalizeGitHubCommentRequest({moon: f.moon, request: changed, requestTag: tag}),
    {code: 'InvalidGitHubCommentRequest'});
  assert.equal(getters, 0); assert.equal(f.calls.length, 0);
});

test('Comment physical admission failure remains failure and final data cannot be treated as logical input', () => {
  const logical = prepareGitHubCommentLogicalRequest({origin, subjectId, body: 'original'});
  const cause = new Error('same original physical encoder failure');
  const throwing = providerPort(() => {throw cause;});
  assert.throws(() => finalizeGitHubCommentRequest({moon: throwing.moon, request: logical, requestTag: tag}),
    error => error === cause);
  const refusing = providerPort(() => JSON.stringify({refused: 'InvalidBody'}));
  assert.throws(() => finalizeGitHubCommentRequest({moon: refusing.moon, request: logical, requestTag: tag}),
    error => (error as {code?: string}).code === 'InvalidGitHubCommentRequest' &&
      (error as {refusal?: string}).refusal === 'InvalidBody');
  const f = providerPort(), final = finalizeGitHubCommentRequest({moon: f.moon, request: logical, requestTag: tag});
  assert.throws(() => finalizeGitHubCommentRequest({moon: f.moon, request: final, requestTag: tag}),
    {code: 'InvalidGitHubCommentRequest'});
  assert.equal(f.calls.length, 1);
  assert.equal(Object.hasOwn(final, 'outcome'), false);
});


test('Comment restore admits only the retained binding and original physical bytes', () => {
  const logical = prepareGitHubCommentLogicalRequest({origin, subjectId, body: 'original'});
  const request = finalizeGitHubCommentRequest({moon: live, request: logical, requestTag: tag});
  const limits = {maxRequestBytes: Buffer.byteLength(request.body),
    maxResponseBytes: 100_000, maxNodes: 10_000, maxDepth: 32};
  const input = {moon: live, request, logical, requestTag: tag, limits};
  assert.strictEqual(restoreGitHubCommentRequest(input), request);
  for (const name of Object.keys(logical)) {
    assert.throws(() => restoreGitHubCommentRequest({...input, request: {...request, [name]: 'changed'}}),
      {code: 'InvalidGitHubOriginalCommentRequest'}, name);
  }
  assert.throws(() => restoreGitHubCommentRequest({...input, requestTag: 'sha256:' + 'b'.repeat(64)}),
    {code: 'InvalidGitHubOriginalCommentRequest'});
  assert.throws(() => restoreGitHubCommentRequest({...input,
    request: {...request, body: request.body.replace('original', 'altered!')}}),
    {code: 'InvalidGitHubOriginalCommentRequest'});
  let read = false;
  const accessor = {...request};
  Object.defineProperty(accessor, 'logicalBody', {enumerable: true, get() {read = true; return logical.logicalBody;}});
  for (const carrier of [accessor, new Proxy(request, {ownKeys() {read = true; return Reflect.ownKeys(request);}})]) {
    assert.throws(() => restoreGitHubCommentRequest({...input, request: carrier}),
      {code: 'InvalidGitHubOriginalCommentRequest'});
  }
  assert.equal(read, false);
});
