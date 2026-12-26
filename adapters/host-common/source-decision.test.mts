import assert from 'node:assert/strict';
import test from 'node:test';
import {bindHostDecision} from '../host-node/installed-site-initialization.mjs';

const subject = {
  account_id: 'source-account', configuration_cid: 'sha256:' + '1'.repeat(64),
  entry_id: 'selected-read', principal: 'operator', connection: 'remote',
  resource: 'connector://crm/main/r#v', operation: 'read', boundary: 'acquisition' as const,
  subject_cid: 'sha256:' + '2'.repeat(64), context_cid: 'sha256:' + '3'.repeat(64),
};
const view = Object.freeze({
  boundary: subject.boundary,
  tuple: Object.freeze({principal: subject.principal, connection: subject.connection,
    resource: subject.resource, operation: subject.operation}),
  subject: Object.freeze(subject), answeringAuthorities: Object.freeze(['host-policy']),
  requiredClaims: Object.freeze([]), subjectArtifactCid: subject.subject_cid,
  decisionSubjectCid: 'sha256:' + '4'.repeat(64),
});

test('the adopted Source lends the exact callback view, signal and answer to the Host', async () => {
  const controller = new AbortController();
  const original = Object.freeze({decision: 'permit', subject, authority: 'host-policy'});
  const loan = bindHostDecision(async (received, {signal}) => {
    assert.equal(received, view);
    assert.equal(signal, controller.signal);
    return original;
  }, controller.signal);
  assert.equal(loan.cancelled(), false);
  assert.equal(await loan.invoke(view), original);
  controller.abort();
  assert.equal(loan.cancelled(), true);
});

test('the adopted Source callback preserves the original technical failure for the Host', async () => {
  const cause = Object.assign(new Error('decision failed'), {code: 'DecisionUnavailable'});
  const loan = bindHostDecision(async () => {throw cause;}, new AbortController().signal);
  await assert.rejects(async () => loan.invoke(view), issue => issue === cause);
});
