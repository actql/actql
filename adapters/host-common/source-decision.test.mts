import assert from 'node:assert/strict';
import test from 'node:test';
import {bindHostSourceDecision} from './authorization-gate.mjs';

const subject = {
  account_id: 'source-account', configuration_cid: 'sha256:' + '1'.repeat(64),
  entry_id: 'selected-read', principal: 'operator', connection: 'remote',
  resource: 'connector://crm/main/r#v', operation: 'read', boundary: 'acquisition',
  subject_cid: 'sha256:' + '2'.repeat(64), context_cid: 'sha256:' + '3'.repeat(64),
};
const request = JSON.stringify({
  ok: true, subject, answering_authorities: ['host-policy'], required_claims: [],
});

test('the adopted Source transport presents the existing Decide view and forwards only an answer', async () => {
  const {signal} = new AbortController();
  const decide = bindHostSourceDecision((view, options) => {
    assert.equal(options.signal, signal);
    assert.deepEqual(view.subject, subject);
    assert.deepEqual(view.tuple, {principal: subject.principal, connection: subject.connection,
      resource: subject.resource, operation: subject.operation});
    assert.deepEqual(view.answeringAuthorities, ['host-policy']);
    assert.equal(view.subjectArtifactCid, subject.subject_cid);
    return {decision: 'permit', subject: view.subject, authority: 'host-policy',
      decisionSubjectCid: view.decisionSubjectCid};
  }, signal);
  const answers: unknown[] = [];
  assert.equal(await decide(request, (...args) => { answers.push(args); }), true);
  assert.deepEqual(answers, [['permit', Object.values(subject), 'host-policy', [], '']]);
});

test('the adopted Source transport refuses a foreign artifact or a late answer', async () => {
  const abort = new AbortController();
  const deliver: unknown[] = [];
  const foreign = bindHostSourceDecision(view => ({
    decision: 'permit', subject: view.subject, authority: 'host-policy',
    subjectArtifactCid: 'sha256:' + '4'.repeat(64),
  }), abort.signal);
  assert.equal(await foreign(request, (...args) => { deliver.push(args); }), true);
  assert.deepEqual(deliver, [['failure', [], '', [], 'malformed_answer']]);
  const late = bindHostSourceDecision(view => {
    abort.abort();
    return {decision: 'permit', subject: view.subject, authority: 'host-policy'};
  }, abort.signal);
  assert.equal(await late(request, () => assert.fail('Aborted reply reached the runtime')), false);
});

test('the adopted Source transport forwards existing technical callback failure details', async () => {
  const decide = bindHostSourceDecision(() => {
    throw Object.assign(new Error('decision failed'), {code: 'DecisionUnavailable'});
  }, new AbortController().signal);
  const answers: unknown[] = [];
  assert.equal(await decide(request, (...args) => { answers.push(args); }), true);
  assert.deepEqual(answers, [['failure', [], '', [], 'DecisionUnavailable']]);
});
