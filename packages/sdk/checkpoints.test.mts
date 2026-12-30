import {submissionEpoch, originalSubmission, heldSubmissionAttempt} from './submission-fixture.mjs';
import test, {mock, type TestContext} from 'node:test';
import assert from 'node:assert/strict';
import {createHash, createPrivateKey, generateKeyPairSync, sign, verify} from
  'node:crypto';
import {readFileSync} from 'node:fs';
import {connect, ClientError, RequestHeld, getSubmissionInput, explainSubmission, signCheckpointAnswer,
  type CheckpointSummary, type SignedCheckpointAnswer} from './index.mjs';
import type {ClientHostOperation, WireClientBodyByOperation} from '@actql/client-wire';
import {canonicalJson, contentCid, signedAnswer} from './checkpoints.mjs';

const vectors: {cases: {kind: string; id: string; artifact: {
  resolution_cid: string; proof: {signature: string}}}[]} = JSON.parse(readFileSync(new URL(
  '../../portability/corpus/checkpoint-resolution-signatures.json',
  import.meta.url), 'utf8'));
const cid = (digit: string) => `sha256:${digit.repeat(64)}`;
const profile = Object.freeze({version: 'actql-client-host/0.1',
  mode: 'remote', owner: 'remote', durability: 'durable',
  scopeRef: 'scope-a', capabilities: ['result-jsonl'], submissionEpoch,
  limits: {maxReadWireBytes: 4096, maxRowWireBytes: 1024,
    maxRowRetainedValueBytes: 1024, maxRetainedValueBytes: 4096,
    maxRows: 10, maxBatchRows: 3, maxBatchRetainedValueBytes: 1024}});
const options = {mode: 'remote', endpoint: 'https://host.example/',
  token: 'scoped-token'} as const;
const summary = Object.freeze({checkpointId: 'prepare-a-preparation',
  checkpointCid: cid('c'), kind: 'run_scope', phase: 'preflight',
  subject: {kind: 'prepare_attempt', prepareAttemptId: 'prepare-a',
    requestId: 'saved-a'},
  requiredArtifact: {type: 'prepared_invocation', cid: cid('d')},
  reviewProjectionCid: cid('e'),
  requirements: ['invocation_scope_approved'],
  createdAt: '2026-09-26T00:00:00.000Z',
  expiresAt: '2026-09-27T00:00:00.000Z', humanSummary: 'Run on site-a'} as const) satisfies CheckpointSummary;
const keys = generateKeyPairSync('ed25519');
const signer = Object.freeze({keyId: 'alice-key', reviewerId: 'alice',
  sign: (bytes: Uint8Array) => sign(null, bytes, keys.privateKey)});
const without = (value: Record<string, unknown>, ...names: string[]) => Object.fromEntries(
  Object.entries(value).filter(([key]) => !names.includes(key)));

function invalidAnswer(cause: unknown, code: string, field?: string): boolean {
  if (!(cause instanceof Error) || cause.message !== 'InvalidCheckpointAnswer') return false;
  const detail = cause.cause;
  return detail !== null && typeof detail === 'object' && 'code' in detail && detail.code === code &&
    (field === undefined || ('field' in detail && detail.field === field));
}

type Replies = Partial<{[Operation in ClientHostOperation]:
  (body: WireClientBodyByOperation[Operation]) => Response}>;
type CapturedRequest = {operation: string; authorization: string;
  body: {after?: string; maxBytes?: number; requestId?: string; items?: SignedCheckpointAnswer[]}};
function host(t: TestContext, replies: Replies) {
  const requests: CapturedRequest[] = [];
  mock.method(globalThis, 'fetch', async (url: URL, init: {body: string; headers: {authorization: string}}) => {
    const operation = url.pathname.split('/').at(-1);
    assert.ok(operation);
    const body = JSON.parse(init.body);
    requests.push({operation, body, authorization:
      init.headers.authorization});
    if (operation === 'connect') return Response.json(profile);
    const reply = replies[operation as ClientHostOperation];
    assert.ok(reply);
    return reply(body);
  });
  t.after(() => mock.restoreAll());
  return requests;
}

test('Client canonical CIDs and signatures follow the pinned vectors',
  async () => {
    const seed = Buffer.from(Array.from({length: 32}, (_, index) => index));
    const reviewer = createPrivateKey({key: Buffer.concat([
      Buffer.from('302e020100300506032b657004220420', 'hex'), seed]),
    format: 'der', type: 'pkcs8'});
    const resolutions = vectors.cases.filter(vector =>
      vector.kind === 'checkpoint_resolution');
    assert.ok(resolutions.length > 0);
    for (const vector of resolutions) {
      const {artifact} = vector;
      const selfField = 'resolution_cid';
      const unsigned = without(artifact, 'proof', selfField);
      const text = await contentCid(unsigned);
      assert.equal(sign(null, Buffer.from(text, 'utf8'), reviewer)
        .toString('base64'), artifact.proof.signature, vector.id);
      assert.equal(await contentCid(without(artifact, selfField)),
        artifact[selfField], vector.id);
    }
    assert.equal(canonicalJson({b: 'é', a: [1, true, null]}),
      '{"a":[1,true,null],"b":"é"}');
  });

test('Public sign-only Checkpoint answer never contacts the Host', async t => {
  t.mock.timers.enable({apis: ['Date'], now: new Date('2026-09-26T12:00:00.000Z')});
  const fetch = t.mock.method(globalThis, 'fetch', () => {
    assert.fail('Signing must not initiate any Host operation');
  });
  let signatures = 0;
  const answer = await signCheckpointAnswer(summary, 'rejected', {...signer,
    sign(bytes: Uint8Array) {signatures++; return signer.sign(bytes);}});
  const resolution = JSON.parse(answer.resolutionWire);
  assert.equal(answer.checkpointCid, summary.checkpointCid);
  assert.equal(resolution.decision, 'rejected');
  assert.equal(resolution.checkpoint_id, summary.checkpointId);
  assert.equal(signatures, 1);
  assert(Object.isFrozen(answer));
  await assert.rejects(signCheckpointAnswer(summary, 'submit' as 'approved', signer),
    /InvalidCheckpointDecision/);
  await assert.rejects(signCheckpointAnswer(summary, 'approved', {...signer, sign: () => 'AA=='}),
    /InvalidCheckpointSignature/);
  assert.equal(fetch.mock.callCount(), 0);
});

test('Checkpoint signer output uses canonical Base64 of exactly 64 Ed25519 bytes',
  async () => {
    const invalid = [
      '', 'AA==', 'A'.repeat(84), 'A'.repeat(86) + 'A=',
      'A'.repeat(85) + 'B==', 'A'.repeat(86) + '= ',
      'A'.repeat(86) + '===', 'A'.repeat(86) + '-=',
      new Uint8Array(63), new Uint8Array(65),
    ];
    for (const decision of ['approved', 'rejected'] as const) {
      for (const value of invalid) {
        let calls = 0;
        await assert.rejects(signedAnswer(summary, decision, {
          ...signer, sign() { calls++; return value; },
        }, '2026-09-26T01:00:00.000Z'),
        {message: 'InvalidCheckpointSignature'});
        assert.equal(calls, 1, 'Invalid proof stops before any later signing');
      }
      const answer = await signedAnswer(summary, decision, {
        ...signer, sign: (bytes: Uint8Array) => signer.sign(bytes).toString('base64'),
      }, '2026-09-26T01:00:00.000Z');
      const resolution = JSON.parse(answer.resolutionWire);
      const preimage = await contentCid(without(resolution, 'proof', 'resolution_cid'));
      assert.equal(verify(null, Buffer.from(preimage, 'utf8'), keys.publicKey,
        Buffer.from(resolution.proof.signature, 'base64')), true);
      if (decision === 'approved') {
        const approval = JSON.parse(answer.approvalEvidenceWire).compatibility_approval;
        const unsigned = await contentCid(without(approval, 'proof', 'run_scope_approval_cid'));
        assert.equal(verify(null, Buffer.from(unsigned, 'utf8'), keys.publicKey,
          Buffer.from(approval.proof.signature, 'base64')), true);
      }
    }
  });

test('a signed answer binds this Checkpoint and verifies with the reviewer key',
  async () => {
    const approved = await signedAnswer(summary, 'approved', signer,
      '2026-09-26T01:00:00.000Z');
    const body = JSON.parse(approved.resolutionWire);
    const evidence = JSON.parse(approved.approvalEvidenceWire);
    assert.equal(approved.checkpointCid, summary.checkpointCid);
    assert.equal(body.checkpoint_cid, summary.checkpointCid);
    assert.equal(body.prepare_attempt_id, 'prepare-a');
    assert.equal(body.actor, 'alice');
    assert.equal(body.approval_evidence_cid, await contentCid(evidence));
    assert.equal(evidence.checkpoint_cid, summary.checkpointCid);
    assert.equal(evidence.compatibility_approval.prepared_invocation_cid,
      summary.requiredArtifact.cid);
    const unsigned = await contentCid(without(body, 'proof',
      'resolution_cid'));
    assert.equal(verify(null, Buffer.from(unsigned, 'utf8'), keys.publicKey,
      Buffer.from(body.proof.signature, 'base64')), true);
    const approval = evidence.compatibility_approval;
    assert.equal(verify(null, Buffer.from(await contentCid(without(approval,
      'proof', 'run_scope_approval_cid')), 'utf8'), keys.publicKey,
    Buffer.from(approval.proof.signature, 'base64')), true);
    // No key, credential or signer material is in the answer.
    assert.equal(/PRIVATE|scoped-token/u.test(approved.resolutionWire +
      approved.approvalEvidenceWire), false);
    const rejected = await signedAnswer(summary, 'rejected', signer,
      '2026-09-26T01:00:00.000Z');
    assert.equal(rejected.approvalEvidenceWire, '');
    await assert.rejects(signedAnswer({...summary, kind: 'effect_set'},
      'approved', signer, 'x'), {message: 'UnsupportedCheckpointAnswer'});
    // A held source read of a request before its Run is answered the same way.
    const read = await signedAnswer({...summary, kind: 'read_access',
      requiredArtifact: {type: 'read_scope', cid: cid('7')}}, 'approved',
    signer, '2026-09-26T01:00:00.000Z');
    assert.equal(JSON.parse(read.approvalEvidenceWire).kind, 'read_access');
    assert.equal(JSON.parse(read.resolutionWire).required_artifact_cid,
      cid('7'));
    await assert.rejects(signedAnswer(summary, 'maybe', signer, 'x'),
      {message: 'InvalidCheckpointDecision'});
  });

test('a held submit is a control result, not a failure or unknown submission',
  async t => {
    const held = {kind: 'held', requestId: 'saved-a',
      prepareAttemptId: 'prepare-a', state: 'waiting_checkpoint',
      durability: 'durable', lookupExpiresAt: '2026-10-03T00:00:00.000Z',
      checkpoint: {checkpointId: summary.checkpointId,
        checkpointCid: summary.checkpointCid, kind: 'run_scope',
        expiresAt: summary.expiresAt}} as const;
    const requests = host(t, {
      'submit-intent': body => Response.json(heldSubmissionAttempt(body, held)),
      'lookup-request': () => Response.json(held),
    });
    const client = await connect(options);
    let error;
    try { await client.startSource('version: actql/0.1\n', {format: 'yaml',
      submissionRef: originalSubmission('saved-a')}); }
    catch (cause) { error = cause; }
    assert.ok(error instanceof RequestHeld);
    assert.equal(error instanceof ClientError, true);
    assert.equal(error.code, 'RequestHeld');
    assert.equal(error.requestId, 'saved-a');
    assert.equal(error.held.checkpoint?.checkpointCid, summary.checkpointCid);
    assert.equal('ref' in error.held, false);
    const capturedInput = getSubmissionInput(error);
    assert.ok(capturedInput?.lookupContext);
    assert.deepEqual(capturedInput.input, {text: 'version: actql/0.1\n', format: 'yaml'});
    assert.equal(capturedInput.requestId, 'saved-a');
    assert.equal(capturedInput.lookupContext.scopeRef, 'scope-a');
    assert.equal(getSubmissionInput(error), capturedInput);
    assert.equal(Object.isFrozen(capturedInput), true);
    const explanation = explainSubmission(error);
    assert.deepEqual(explainSubmission(error, {locale: 'ja'}), {...explanation,
      summary: 'Hostは要求を耐久保持し、準備はCheckpointを待っています。Run参照は返されていません。',
      hint: '元の要求参照を保持し、認可された照会を使ってください。この観測は再送信・実行・Checkpointへの回答・資源解放を許可しません。'},
    '[check-mutation:operation-held-locale]');
    assert.deepEqual(explanation, {observation: 'request_held',
      preparationState: 'waiting_checkpoint', prepareAttemptId: 'prepare-a', durability: 'durable',
      summary: 'The Host durably holds this request while preparation waits for a Checkpoint. No Run reference was returned.',
      hint: 'Keep the original request reference and use an authorized lookup. This observation grants no permission to resubmit, execute, answer a Checkpoint or release resources.',
      next: {operation: 'lookupSubmission', submissionRef: originalSubmission('saved-a'),
        lookupContext: {endpoint: 'https://host.example/', scopeRef: 'scope-a'}}});
    Object.assign(error, {code: 'SubmissionUnknown',
      held: {kind: 'found', ref: {runDefinitionCid: cid('9')}}});
    assert.equal(explainSubmission(error), explanation);
    assert.equal(explainSubmission(new RequestHeld(held, undefined)), undefined);
    assert.deepEqual(await client.lookupRequest('saved-a'), held);
    // A held reply for another request is not accepted as held.
    mock.restoreAll();
    host(t, {'submit-intent': body => Response.json(heldSubmissionAttempt(body, {...held, requestId: 'saved-b'}))});
    const other = await connect(options);
    await assert.rejects(other.startSource('version: actql/0.1\n', {format: 'yaml',
      submissionRef: originalSubmission('saved-a')}), {code: 'SubmissionUnknown'});
    assert.equal(requests.filter(item => item.operation === 'submit-intent').length,
      1);
  });

const effectSummary = () => ({...summary, kind: 'effect_set', phase: 'commit',
  subject: {kind: 'run_unit', runId: 'run-a', runDefinitionCid: cid('1')},
  requiredArtifact: {type: 'effect_set_preview', cid: cid('2')},
  requirements: ['effect_scope_approved']});

test('Effect answers bind the Run, full Preview and exact authority scope',
  async () => {
    for (const requirements of [['effect_scope_approved'],
      ['effect_scope_approved', 'partial_application_accepted']]) {
      const checkpoint = {...effectSummary(), requirements};
      const answer = await signedAnswer(checkpoint, 'approved',
        {...signer, authorityScopeCid: cid('3')}, summary.createdAt);
      const resolution = JSON.parse(answer.resolutionWire);
      const evidence = JSON.parse(answer.approvalEvidenceWire);
      const approval = evidence.compatibility_approval;
      assert.equal(resolution.run_id, 'run-a');
      assert.equal(resolution.run_definition_cid, cid('1'));
      assert.equal('prepare_attempt_id' in resolution, false);
      assert.equal(approval.version, 'actql-approval-attestation/0.1');
      assert.equal(approval.effect_preview_cid, cid('2'));
      assert.equal(approval.authority_scope_cid, cid('3'));
      assert.deepEqual(approval.claims, requirements);
      assert.equal(approval.attestation_cid,
        await contentCid(without(approval, 'attestation_cid')));
      assert.equal(verify(null, Buffer.from(await contentCid(without(approval,
        'proof', 'attestation_cid'))), keys.publicKey,
      Buffer.from(approval.proof.signature, 'base64')), true);
      assert.equal(resolution.approval_evidence_cid, await contentCid(evidence));
    }
    await assert.rejects(signedAnswer(effectSummary(), 'approved', signer,
      summary.createdAt), {message: 'EffectApprovalAuthorityScopeRequired'});
    await assert.rejects(signedAnswer({...effectSummary(),
      requirements: ['invocation_scope_approved']}, 'approved',
    {...signer, authorityScopeCid: cid('3')}, summary.createdAt),
    cause => invalidAnswer(cause, 'InvalidRequirements'));
    const rejected = await signedAnswer(effectSummary(), 'rejected', signer,
      summary.createdAt);
    assert.equal(rejected.approvalEvidenceWire, '');
    assert.equal(JSON.parse(rejected.resolutionWire).run_id, 'run-a');
  });

test('a pending signer cannot change the reviewed Effect binding', async () => {
  const checkpoint = effectSummary();
  const mutableSigner: {keyId: string; reviewerId: string; authorityScopeCid: string; sign: typeof signer.sign} =
    {...signer, authorityScopeCid: cid('3')};
  mutableSigner.sign = (bytes: Uint8Array) => {
    checkpoint.subject.runId = 'foreign-run';
    checkpoint.requiredArtifact.cid = cid('9');
    checkpoint.requirements.push('partial_application_accepted');
    mutableSigner.reviewerId = 'foreign-reviewer';
    mutableSigner.authorityScopeCid = cid('8');
    return signer.sign(bytes);
  };
  const answer = await signedAnswer(checkpoint, 'approved', mutableSigner,
    summary.createdAt);
  const resolution = JSON.parse(answer.resolutionWire);
  const approval = JSON.parse(answer.approvalEvidenceWire)
    .compatibility_approval;
  assert.equal(resolution.run_id, 'run-a');
  assert.equal(resolution.required_artifact_cid, cid('2'));
  assert.equal(resolution.actor, 'alice');
  assert.equal(approval.authority_scope_cid, cid('3'));
  assert.deepEqual(approval.claims, ['effect_scope_approved']);
});

test('listing and review are bounded and the review bytes are verified',
  async t => {
    const content = Buffer.from(canonicalJson({displayed_scope: {site:
      'site-a'}}), 'utf8');
    const artifactCid = await contentCid({displayed_scope: {site: 'site-a'}});
    let reply = (_body?: WireClientBodyByOperation['checkpoint-review']) => Response.json({kind: 'review',
      checkpointCid: summary.checkpointCid, artifactCid,
      byteLength: content.byteLength,
      contentBase64: content.toString('base64')});
    const requests = host(t, {
      checkpoints: () => Response.json({items: [summary], next: 'x|y'}),
      'checkpoint-review': body => reply(body),
    });
    const client = await connect(options);
    const page = await client.checkpoints({limit: 5});
    assert.deepEqual(page.items, [summary]);
    assert.equal(page.next, 'x|y');
    assert.deepEqual(requests.at(-1)!.body.after, '');
    await assert.rejects(client.checkpoints({limit: 101}),
      {code: 'InvalidCheckpointPage'});
    const review = await client.reviewCheckpoint(
      {...summary, reviewProjectionCid: artifactCid}, {maxBytes: content.byteLength});
    assert.equal(Buffer.from(review.bytes).equals(content), true);
    assert.equal(requests.at(-1)!.body.maxBytes, content.byteLength);
    // Bytes that do not match the named artifact are refused.
    reply = () => Response.json({kind: 'review',
      checkpointCid: summary.checkpointCid, artifactCid: cid('9'),
      byteLength: content.byteLength,
      contentBase64: content.toString('base64')});
    await assert.rejects(client.reviewCheckpoint(summary.checkpointCid,
      {maxBytes: 1024}), {code: 'ReviewIntegrityFailed'});
    // A review larger than asked is refused, never truncated.
    reply = () => Response.json({kind: 'review',
      checkpointCid: summary.checkpointCid, artifactCid,
      byteLength: content.byteLength,
      contentBase64: content.toString('base64')});
    await assert.rejects(client.reviewCheckpoint(summary.checkpointCid,
      {maxBytes: 4}), {code: 'InvalidHostCheckpointReview'});
    for (const foreign of [{checkpointCid: cid('f')}, {byteLength: content.byteLength + 1}]) {
      reply = () => Response.json({kind: 'review',
        checkpointCid: summary.checkpointCid, artifactCid,
        byteLength: content.byteLength,
        contentBase64: content.toString('base64'), ...foreign});
      await assert.rejects(client.reviewCheckpoint(summary.checkpointCid,
        {maxBytes: 1024}), {code: 'InvalidHostCheckpointReview'});
    }
    reply = () => new Response(JSON.stringify(
      {code: 'CheckpointReviewDenied'}), {status: 403});
    await assert.rejects(client.reviewCheckpoint(summary.checkpointCid),
      {code: 'CheckpointReviewDenied'});
  });

test('review content requires canonical Base64 at the existing byte limit', async t => {
  let response: {kind: 'review'; checkpointCid: string; artifactCid: string; byteLength: number;
    contentBase64: string} | undefined;
  const requests = host(t, {'checkpoint-review': () => Response.json(response)});
  const client = await connect(options);
  try {
    for (const [text, canonical, alias] of [
      ['x', 'eA==', 'eB=='], ['xy', 'eHk=', 'eHl='], ['xyz', 'eHl6', undefined],
    ] as const) {
      const content = Buffer.from(text);
      const artifactCid = 'sha256:' + createHash('sha256').update(content).digest('hex');
      response = {kind: 'review', checkpointCid: summary.checkpointCid, artifactCid,
        byteLength: content.length, contentBase64: canonical};
      const original = {...summary, reviewProjectionCid: artifactCid};
      const accepted = await client.reviewCheckpoint(original, {maxBytes: content.length});
      assert.deepEqual(Buffer.from(accepted.bytes), content);
      assert.equal(accepted.artifactCid, artifactCid);
      if (alias !== undefined) {
        assert.deepEqual(Buffer.from(alias, 'base64'), content);
        response = {...response, contentBase64: alias};
        await assert.rejects(client.reviewCheckpoint(original, {maxBytes: content.length}),
          {code: 'ReviewIntegrityFailed'});
      }
    }
    assert.deepEqual(requests.map(request => request.operation),
      ['connect', ...Array(5).fill('checkpoint-review')]);
  } finally {
    await client.close();
  }
});

test('answers are per item and a lost reply returns the exact signed items',
  async t => {
    // The generated Common-owned constructor now checks the original window;
    // keep this reply-loss fixture at its own original decision time.
    t.mock.timers.enable({apis: ['Date'], now: Date.parse('2026-09-26T01:00:00.000Z')});
    const second = {...summary, checkpointId: 'prepare-b-preparation',
      checkpointCid: cid('f'), subject: {...summary.subject,
        prepareAttemptId: 'prepare-b', requestId: 'saved-b'}};
    let reply = (body: WireClientBodyByOperation['resolve']) => Response.json({results: [
      {checkpointCid: body.items[0].checkpointCid, status: 'committed',
        decision: 'approved', resolutionCid: cid('1')},
      {checkpointCid: body.items[1].checkpointCid, status: 'conflicting',
        reason: 'CheckpointResolutionConflict'}]});
    const requests = host(t, {resolve: body => reply(body)});
    const client = await connect(options);
    const answered = await client.resolveCheckpoints([
      {checkpoint: summary, decision: 'approved'},
      {checkpoint: second, decision: 'rejected'}], {signer});
    assert.deepEqual(answered.results.map(item => item.status),
      ['committed', 'conflicting']);
    assert.equal(answered.signed.length, 2);
    // Transport loss: the error carries the same signed answers, and a
    // resend presents them unchanged (no new decision time or signature).
    reply = () => { throw new TypeError('connection reset'); };
    mock.restoreAll();
    const resent = host(t, {resolve: body => reply(body)});
    const retrying = await connect(options);
    let lost;
    try { await retrying.resolveCheckpoints([{checkpoint: summary,
      decision: 'approved'}], {signer}); }
    catch (cause) { lost = cause; }
    assert.ok(lost instanceof ClientError);
    assert.equal(lost.code, 'ResolutionUnknown');
    assert.ok(lost.signed);
    assert.equal(lost.signed.length, 1);
    reply = body => Response.json({results: [{checkpointCid:
      body.items[0].checkpointCid, status: 'duplicate', decision: 'approved',
    resolutionCid: cid('1')}]});
    const again = await retrying.resolveCheckpoints(lost.signed);
    assert.equal(again.results[0].status, 'duplicate');
    const sent = resent.filter(item => item.operation === 'resolve');
    assert.deepEqual(sent.at(-1)!.body.items, [...lost.signed]);
    // A Host 5xx is also unknown; a Host refusal is not.
    reply = () => new Response(JSON.stringify({code: 'ClientHostFailure'}),
      {status: 500});
    await assert.rejects(retrying.resolveCheckpoints(lost.signed),
      {code: 'ResolutionUnknown'});
    reply = () => new Response(JSON.stringify(
      {code: 'CheckpointAnswerDenied'}), {status: 403});
    await assert.rejects(retrying.resolveCheckpoints(lost.signed),
      {code: 'CheckpointAnswerDenied'});
    await assert.rejects(retrying.resolveCheckpoints([{checkpoint: summary,
      decision: 'approved'}]), {code: 'InvalidCheckpointSigner'});
    assert.equal(requests.some(item =>
      JSON.stringify(item.body).includes('PRIVATE')), false);
  });

test('a request cancellation is typed and an unknown result is resent',
  async t => {
    let reply = (body: WireClientBodyByOperation['cancel-request']) => Response.json({requestId: body.requestId,
      kind: 'accepted'});
    const requests = host(t, {'cancel-request': body => reply(body)});
    const client = await connect(options);
    assert.deepEqual(await client.cancelRequest('saved-a'),
      {requestId: 'saved-a', kind: 'accepted'});
    // Transport loss or a Host failure is unknown; the same ID is resent.
    reply = () => { throw new TypeError('connection reset'); };
    await assert.rejects(client.cancelRequest('saved-a'), error =>
      error instanceof ClientError && error.code === 'CancellationUnknown' && error.requestId === 'saved-a');
    reply = () => new Response(JSON.stringify({code: 'ClientHostFailure'}),
      {status: 500});
    await assert.rejects(client.cancelRequest('saved-a'),
      {code: 'CancellationUnknown'});
    // A refusal or a missing request stays a typed error, never a success.
    for (const [code, status] of [['ClientRequestNotFound', 404],
      ['ClientRequestCancellationDenied', 403]] as const) {
      reply = () => new Response(JSON.stringify({code}), {status});
      await assert.rejects(client.cancelRequest('saved-a'), {code});
    }
    // A reply for another request is not accepted.
    reply = () => Response.json({requestId: 'saved-b', kind: 'accepted'});
    await assert.rejects(client.cancelRequest('saved-a'),
      {code: 'CancellationUnknown'});
    assert.ok(requests.filter(item => item.operation === 'cancel-request')
      .every(item => item.body.requestId === 'saved-a'));
  });


test('Checkpoint canonical bytes retain data values and reject identifier collisions', async () => {
  const values = ['\r', '\n', '\r\n', 'é', 'e\u0301', '\\n'];
  const expected = ['"\\r"', '"\\n"', '"\\r\\n"', '"é"', '"e\u0301"', '"\\\\n"'];
  const identities = new Set();
  for (let index = 0; index < values.length; index++) {
    assert.equal(canonicalJson(values[index]), expected[index]);
    identities.add(await contentCid(values[index]));
  }
  assert.equal(identities.size, 6);
  assert.throws(() => canonicalJson({'é': 1, 'e\u0301': 2}), /CanonicalKeyCollision/);
  assert.equal(canonicalJson({'e\u0301\r': 1}), '{"é\\n":1}');
});

test('opaque data encoding keeps exact JSON keys with the shared value encoder', () => {
  const dataKeys = {dataKeys: true};
  const payload = {'é': 'composed', 'e\u0301': 'decomposed',
    '\r\n': 'CRLF', '\n': 'LF', '\r': 'CR'};
  const expected = '{"\\n":"LF","\\r":"CR","\\r\\n":"CRLF",' +
    '"e\u0301":"decomposed","é":"composed"}';
  assert.equal(canonicalJson(payload, dataKeys), expected);
  assert.equal(canonicalJson({nested: [{$json: payload}]}, dataKeys),
    `{"nested":[{"$json":${expected}}]}`);
  assert.equal(canonicalJson({'e\u0301\r\n': 'e\u0301\r\n'}, dataKeys),
    '{"e\u0301\\r\\n":"e\u0301\\r\\n"}');
  assert.equal(canonicalJson(Object.fromEntries(Object.entries(payload).reverse()),
    dataKeys), expected);
  assert.notEqual(canonicalJson({'é': 1}, dataKeys),
    canonicalJson({'e\u0301': 1}, dataKeys));
  assert.throws(() => canonicalJson({'\ud800': 1}, dataKeys),
    /InvalidCanonicalText/);
  // The default artifact/identifier domain is unchanged.
  assert.throws(() => canonicalJson(payload), /CanonicalKeyCollision/);
  assert.equal(canonicalJson({'e\u0301\r\n': 'e\u0301\r\n'}),
    '{"é\\n":"e\u0301\\r\\n"}');
});

test('non-control IDs refuse before signing, credential use or resolution exchange', async t => {
  const requests = host(t, {});
  let credentials = 0, signatures = 0;
  const client = await connect({...options, token: () => { credentials++; return 'scoped-token'; }});
  const observedSigner = {...signer, sign(bytes: Uint8Array) { signatures++; return signer.sign(bytes); }};
  for (const point of [...Array.from({length:32}, (_, i) => i), 127]) {
    for (const decision of ['approved', 'rejected'] as const) {
      await assert.rejects(client.resolveCheckpoints([
        {checkpoint: {...summary, checkpointId: 'id'+String.fromCodePoint(point)}, decision},
      ], {signer: observedSigner}), {code: 'InvalidCheckpointAnswer'});
    }
  }
  await client.close();
  assert.deepEqual(requests.map(value => value.operation), ['connect']);
  assert.equal(credentials, 1);
  assert.equal(signatures, 0);
});

test('signed non-control identifiers preserve canonical spaces and Unicode while refusing a different original', async () => {
  for (const checkpointId of [' ', ' id ', 'é', '\u2028', '\u2029', 'id\u2028', 'id\u2029', '\\n']) {
    const answer = await signedAnswer({...summary, checkpointId}, 'rejected', signer,
      '2026-09-26T01:00:00.000Z');
    assert.equal(JSON.parse(answer.resolutionWire).checkpoint_id, checkpointId);
  }
  let signatures = 0;
  await assert.rejects(signedAnswer({...summary, checkpointId: 'e\u0301'},
    'rejected', {...signer, sign() { signatures++; return new Uint8Array(64); }},
    '2026-09-26T01:00:00.000Z'), cause => invalidAnswer(cause, 'InvalidField', 'checkpointId'));
  assert.equal(signatures, 0);
});
