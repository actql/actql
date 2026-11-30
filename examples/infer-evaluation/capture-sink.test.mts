import assert from 'node:assert/strict';
import fsPromises, {mkdtemp, rm, unlink} from 'node:fs/promises';
import {syncBuiltinESMExports} from 'node:module';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test, {type TestContext} from 'node:test';
import {createCaptureSink, type CapturePermission} from './capture-sink.mjs';
import {contentCid, referenceCid} from './evidence-reference.mjs';
import {runEvaluatorProcess} from './evaluator-process.mjs';

const policyWire = '{"classification":"unknown","source_data_policy_cids":[],"source_response_policy_cids":[],"unknown_provenance":true,"version":"actql-effective-data-policy/0.1"}';
const subject = {runDefinitionCid: referenceCid('original-run'), authorityScopeCid: referenceCid('current-scope')};
const attemptCid = referenceCid('original-model-attempt');
const task = referenceCid('task'), slot = referenceCid('slot'), request = referenceCid('request');
const value = {reason: null, risk: 'high'};
const outputCid = contentCid(JSON.stringify(value));
const evidence = {version: 'actql-model-invocation-evidence/0.1', model_task_contract_cid: task,
  model_call_slot_cid: slot, semantic_request_cid: request, validated_structured_output_cid: outputCid};
const body = {barrier_receipts: [], captures: [{evidence, model_call_slot_cid: slot,
  semantic_request_cid: request, structured_response: value}], version: 'actql-model-capture-bundle/0.1'};
const bundleCid = referenceCid(body);
const original = {captureBundleCid: bundleCid, modelCallSlotCid: slot,
  semanticRequestCid: request, modelTaskCid: task};
const wires = {typedInput: JSON.stringify({model_task_contract_cid: task,
    model_call_slot_cid: slot, semantic_request_cid: request,
    input_contract: {type: 'object'}, output_contract: {type: 'object'}, key: ['a'], inputs: {text: 'URGENT'}}),
  typedOutput: JSON.stringify({outcome: 'ok', value, validatedOutputCid: outputCid}),
  renderedInput: JSON.stringify({instructions: 'Keep é/é and \r\n unchanged', text: 'URGENT'}),
  contextManifest: JSON.stringify({selectedFields: ['text'], retrievalPolicy: 'none', providerHiddenContext: 'unknown'}),
  validation: JSON.stringify({outcome: 'accepted', evidence, captureBundleWire: JSON.stringify({...body, bundle_cid: bundleCid})})};

async function fixture(t: TestContext) {
  const directory = await mkdtemp(join(tmpdir(), 'actql-o3-capture-test-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  let allowed = true, external = true, at = Date.now();
  const calls: CapturePermission[] = [];
  const sink = await createCaptureSink({directory, destination: 'local:independent-evaluator',
    maxBytes: 4096, maxPendingBytes: 1048576, retentionMs: 10000, now: () => at,
    authorize(facts) {calls.push(facts); return allowed && (facts.purpose !== 'external_evaluation' || external);}});
  const capture = await sink.capture({subject, attemptCid, original,
    policy: {kind: 'data_policy', cid: contentCid(policyWire), wire: policyWire}, wires});
  assert(capture.status === 'complete');
  const request = {subject, attemptCid, references: capture.references};
  return {directory, sink, capture, request, calls,
    denyRead() {allowed = false;}, denySend() {external = false;}, expire() {at += 10000;}};
}

test('unknown provenance remains capture metadata and an independent evaluator process scores complete copies', async t => {
  const f = await fixture(t);
  assert.equal(f.capture.references.typedOutput.kind, 'model_capture');
  assert.equal(JSON.parse(f.capture.references.typedOutput.policy.wire).unknown_provenance, true);
  let pid: number | undefined;
  const result = await f.sink.withEvaluatorEvidence(f.request, async resolvedEvidence => {
    assert.equal(Buffer.from(resolvedEvidence.renderedInput.base64, 'base64').toString(), wires.renderedInput);
    assert(f.sink.pendingBytes() > 0);
    const job = {caseId: 'held-out', expected: 'high', role: 'final_test',
      subject, evidence: {...f.capture, attemptCid}};
    return runEvaluatorProcess({job, resolvedEvidence, deadline: Date.now() + 10000,
      onProcess(value) {pid = value;}});
  });
  assert.notEqual(pid, process.pid);
  assert(Number.isInteger(pid));
  assert(result && typeof result === 'object' && 'score' in result);
  assert.equal(result.score, 1);
  assert.equal(f.sink.pendingBytes(), 0);
});

for (const [name, change, code] of [
  ['current read authority revoked', f => f.denyRead(), 'EvidenceReadDenied'],
  ['expired original', f => f.expire(), 'EvidenceExpired'],
  ['other Run reference reuse', f => {f.request = {...f.request, subject: {...subject, runDefinitionCid: referenceCid('other-run')}};}, 'EvidenceSubjectMismatch'],
  ['other attempt reference reuse', f => {f.request = {...f.request, attemptCid: referenceCid('other-attempt')};}, 'EvidenceSubjectMismatch'],
  ['external destination not permitted by read grant', f => f.denySend(), 'EvidenceExternalSendDenied'],
  ['original removed from sink', async f => unlink(join(f.directory, f.capture.references.typedInput.evidenceRefCid.slice(7))), 'EvidenceOriginalMissing'],
] satisfies readonly (readonly [string, (value: Awaited<ReturnType<typeof fixture>>) => void | Promise<void>, string])[]) {
  test(name, async t => {
    const f = await fixture(t);
    await change(f);
    await assert.rejects(f.sink.withEvaluatorEvidence(f.request, () => assert.fail('denied evidence cannot be sent')), {code});
    assert.equal(f.sink.pendingBytes(), 0);
    // No execution/provider port exists in this resolver. Public acceptance
    // additionally observes the original Run and physical call counts.
  });
}

test('incomplete evidence is rejected before spawning the evaluator and cannot become zero', async t => {
  const f = await fixture(t);
  let started = 0;
  await f.sink.withEvaluatorEvidence(f.request, async copies => {
    delete (copies as Partial<typeof copies>).validation;
    await assert.rejects(runEvaluatorProcess({job: {subject, evidence: {...f.capture, attemptCid}},
      resolvedEvidence: copies, deadline: Date.now() + 10000, onProcess() {started++;}}), {code: 'RequiredEvidenceUnavailable'});
  });
  assert.equal(started, 0);
});

test('retained sink quota survives reopen and immutable captures are not overwritten', async t => {
  const f = await fixture(t);
  const bytes = f.sink.retainedBytes();
  assert(bytes > 0);
  const reopened = await createCaptureSink({directory: f.directory, destination: 'local:independent-evaluator',
    maxBytes: 4096, maxPendingBytes: 1048576, maxRetainedBytes: bytes + 100,
    retentionMs: 10000, authorize: () => true});
  assert.equal(reopened.retainedBytes(), bytes);
  const denied = await reopened.capture({subject, attemptCid: referenceCid('new-attempt'), original,
    policy: {kind: 'data_policy', cid: contentCid(policyWire), wire: policyWire}, wires});
  assert(denied.status === 'incomplete');
  assert.equal(denied.reason, 'EvaluationBudgetExceeded');
  assert.equal(reopened.retainedBytes(), bytes);
  assert.equal(reopened.pendingBytes(), 0);
  assert.equal(reopened.cleanupPending(), false);
  // The previous permitted original still has its exact read identity.
  await f.sink.withEvaluatorEvidence(f.request, copies => {
    assert.equal(Buffer.from(copies.typedOutput.base64, 'base64').toString(), wires.typedOutput);
  });
});

test('two logical INFER manifests in one Run remain distinct after reopening the sink', async t => {
  const f = await fixture(t);
  await f.sink.record({subject, target: 'first', manifest: {status: 'complete', marker: 'first-original'}});
  await f.sink.record({subject, target: 'second', manifest: {status: 'incomplete', reason: 'SecondOriginalMissing'}});
  const reopened = await createCaptureSink({directory: f.directory, destination: 'local:independent-evaluator',
    maxBytes: 4096, maxPendingBytes: 1048576, retentionMs: 10000, authorize: () => true});
  assert.deepEqual(await reopened.lookup(subject, 'first'), {
    subject, target: 'first', manifest: {status: 'complete', marker: 'first-original'},
  });
  assert.deepEqual(await reopened.lookup(subject, 'second'), {
    subject, target: 'second', manifest: {status: 'incomplete', reason: 'SecondOriginalMissing'},
  });
  await assert.rejects(reopened.lookup(subject, 'missing'), {code: 'EvidenceOriginalMissing'});
  await assert.rejects(reopened.lookup(subject), {code: 'InvalidEvidenceManifest'});
  assert.equal(reopened.pendingBytes(), 0);
});

test('an independent evaluator resolves one original slot from a multi-call bundle', async t => {
  const f = await fixture(t);
  const otherSlot = referenceCid('other-slot');
  const other = {...body.captures[0], model_call_slot_cid: otherSlot,
    evidence: {...evidence, model_call_slot_cid: otherSlot}};
  const multi = {...body, captures: [other, body.captures[0]]};
  const multiCid = referenceCid(multi);
  const captured = await f.sink.capture({subject, attemptCid,
    original: {...original, captureBundleCid: multiCid},
    policy: {kind: 'data_policy', cid: contentCid(policyWire), wire: policyWire},
    wires: {...wires, validation: JSON.stringify({outcome: 'accepted', evidence,
      captureBundleWire: JSON.stringify({...multi, bundle_cid: multiCid})})}});
  assert(captured.status === 'complete');
  const job = {caseId: 'original-slot', expected: 'high', role: 'final_test',
    subject, evidence: {...captured, attemptCid}};
  const result = await f.sink.withEvaluatorEvidence({subject, attemptCid, references: captured.references},
    resolvedEvidence => runEvaluatorProcess({job, resolvedEvidence, deadline: Date.now() + 10000}));
  assert(result && typeof result === 'object' && 'score' in result);
  assert.equal(result.score, 1);
  assert.equal(f.sink.pendingBytes(), 0);
});

test('manifest identities preserve decomposed/composed names and require the original scope', async t => {
  const f = await fixture(t);
  await f.sink.record({subject, target: 'e\u0301', manifest: {status: 'complete', marker: 'decomposed'}});
  await f.sink.record({subject, target: 'é', manifest: {status: 'complete', marker: 'composed'}});
  assert.equal((await f.sink.lookup(subject, 'e\u0301')).manifest.marker, 'decomposed');
  assert.equal((await f.sink.lookup(subject, 'é')).manifest.marker, 'composed');
  await assert.rejects(f.sink.lookup({...subject, authorityScopeCid: referenceCid('other-scope')}, 'é'),
    {code: 'EvidenceOriginalMissing'});
});

test('altered captured output cannot be scored as the original common response', async t => {
  const f = await fixture(t);
  await f.sink.withEvaluatorEvidence(f.request, async copies => {
    const changed = JSON.stringify({outcome: 'ok', value: {reason: null, risk: 'low'}, validatedOutputCid: outputCid});
    // A permitted user-owned copy has its own hash, but must still agree with
    // the common validation original before this rubric may score it.
    const {evidenceRefCid, ...body} = f.capture.references.typedOutput;
    const nextBody = {...body, content: {...body.content, cid: contentCid(changed), sizeBytes: Buffer.byteLength(changed)}};
    const changedRef = {...nextBody, evidenceRefCid: referenceCid(nextBody)};
    const references = {...f.capture.references, typedOutput: changedRef};
    const resolved = {...copies, typedOutput: {refCid: changedRef.evidenceRefCid, base64: Buffer.from(changed).toString('base64')}};
    const job = {caseId: 'altered-output', expected: 'high', role: 'selection',
      subject, evidence: {...f.capture, references, attemptCid}};
    await assert.rejects(runEvaluatorProcess({job, resolvedEvidence: resolved,
      deadline: Date.now() + 10000}), {code: 'RequiredEvidenceUnavailable'});
  });
});

for (const kind of ['original', 'manifest']) {
  test(`failed ${kind} read close retains its actual handle until cleanup succeeds once`, async t => {
    const f = await fixture(t);
    await f.sink.record({subject, target: 'named', manifest: {status: 'complete'}});
    const originalOpen = fsPromises.open;
    const name = f.capture.references.typedInput.evidenceRefCid.slice(7);
    // Match the manifest by its prefix; the product's canonical member order
    // is irrelevant to this physical close failure.
    let handle: Awaited<ReturnType<typeof originalOpen>> | undefined;
    let actualClose: (() => Promise<void>) | undefined;
    let closeCalls = 0, handedOff = 0;
    fsPromises.open = async (...args) => {
      const opened = await originalOpen(...args);
      if (kind === 'original' ? String(args[0]).endsWith(name) :
          String(args[0]).includes('/manifest-')) {
        handle = opened;
        actualClose = opened.close.bind(opened);
        opened.close = async () => {
          closeCalls++;
          if (closeCalls <= 2) throw Object.assign(new Error('read close failed'), {code: 'EIO'});
          return actualClose!();
        };
      }
      return opened;
    };
    syncBuiltinESMExports();
    try {
      await assert.rejects(kind === 'original' ?
        f.sink.withEvaluatorEvidence(f.request, () => {handedOff++;}) :
        f.sink.lookup(subject, 'named'), {code: 'EIO'});
      assert(handle);
      assert.equal(handedOff, 0);
      assert.equal(f.sink.pendingBytes(), 0);
      assert.equal(f.sink.cleanupPending(), true);
      await assert.rejects(f.sink.cleanup(), {code: 'EIO'});
      assert.equal(f.sink.cleanupPending(), true);
      assert.equal(await f.sink.cleanup(), true);
      assert.equal(f.sink.cleanupPending(), false);
      assert.equal(await f.sink.cleanup(), true);
      assert.equal(closeCalls, 3);
    } finally {
      fsPromises.open = originalOpen;
      syncBuiltinESMExports();
      if (actualClose && closeCalls < 3) await actualClose().catch(() => {});
    }
  });
}
