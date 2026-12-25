import assert from 'node:assert/strict';
import test from 'node:test';
import {runtimeCore} from './runtime-core.mjs';
import type {remoteCredentialControl} from './remote-credential-control.mjs';

const moon: unknown = await import(new URL(
  '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', import.meta.url,
).href);

const cid = (digit: string) => `sha256:${digit.repeat(64)}`;
const control = (runtimeCore(moon) as {remoteCredentialControl: ReturnType<typeof remoteCredentialControl>})
  .remoteCredentialControl;

const grantRequest = () => Object.freeze({
  issuerAuthority: 'credential-authority-a',
  principal: 'principal-a',
  namespaceId: 'namespace-a',
  environment: 'production',
  siteKey: 'site-a',
  siteGeneration: 4,
  runtimeBundleCid: cid('a'),
  connectorRegistration: 'http-source',
  connectorRevision: 'http-source/1',
  resourceOrigin: 'https://resource.example',
  operation: 'records:read',
  runInvocationCid: cid('b'),
  taskAttempt: 2,
  dispatchRequestCid: cid('c'),
  expiresUnixMilliseconds: 2_000_000_000_000n,
  maxUses: 2,
});

test('Remote Credential identity is canonical and contains no secret', () => {
  const grant = control.prepare(grantRequest());
  const body = control.json(grant);
  assert.equal(
    control.identity(grant),
    'sha256:06e4af5fa870fbe558c30211879440b84757b52e5d761cdb80f65c4b0eeb6d1c',
  );
  assert.equal(body.includes('secret'), false);
  const admitted = control.admitJson(body, control.identity(grant));
  assert.equal(control.json(admitted), body);
  assert.throws(() => control.admitJson(`${body} `, control.identity(grant)));
});

test('Remote Credential use admits only the exact active scope', () => {
  const scope = grantRequest();
  const grant = control.prepare(scope);
  const first = control.prepareUse(grant, Object.freeze({
    useId: 'credential-use-a',
    trustedNowMilliseconds: 1_999_999_999_999n,
    usedCount: 0,
    revoked: false,
    scope,
  }));
  assert.deepEqual(control.useProjection(first).slice(2), [
    'credential-use-a',
    '1',
  ]);
  assert.equal(JSON.parse(control.useJson(first)).grant_cid,
    control.identity(grant));
  assert.doesNotThrow(() => control.authorizeUse(first, Object.freeze({
    trustedNowMilliseconds: 1_999_999_999_999n,
    revoked: false,
    scope,
  })));
  assert.throws(() => control.authorizeUse(first, Object.freeze({
    trustedNowMilliseconds: 2_000_000_000_000n,
    revoked: false,
    scope,
  })));
  assert.throws(() => control.prepareUse(grant, Object.freeze({
    useId: 'credential-use-b',
    trustedNowMilliseconds: 2_000_000_000_000n,
    usedCount: 1,
    revoked: false,
    scope,
  })));
  assert.throws(() => control.prepareUse(grant, Object.freeze({
    useId: 'credential-use-b',
    trustedNowMilliseconds: 1_999_999_999_999n,
    usedCount: 1,
    revoked: false,
    scope: Object.freeze({...scope, resourceOrigin: 'https://other.example'}),
  })));
});

// The subject projection is generated from the Owner; operation remains a
// separate use scope, and issuer trust comes from the signed grant admission.
for (const field of ['principal', 'namespaceId', 'environment', 'siteKey',
  'siteGeneration', 'runtimeBundleCid', 'connectorRegistration', 'connectorRevision',
  'resourceOrigin', 'operation', 'runInvocationCid', 'taskAttempt', 'dispatchRequestCid'] as const) {
  test(`actual credential Owner refuses missing ${field} both before use and at final authorization`, () => {
    const original = grantRequest();
    const grant = control.prepare(original);
    const use = control.prepareUse(grant, {useId: `missing-${field}`,
      trustedNowMilliseconds: 1_999_999_999_999n, usedCount: 0, revoked: false, scope: original});
    // Remove only the selected slot to exercise Common's original refusal.
    const missing = {...original}; delete (missing as Partial<typeof missing>)[field];
    assert.throws(() => control.prepareUse(grant, {useId: `foreign-${field}`,
      trustedNowMilliseconds: 1_999_999_999_999n, usedCount: 0, revoked: false, scope: missing}));
    assert.throws(() => control.authorizeUse(use, {
      trustedNowMilliseconds: 1_999_999_999_999n, revoked: false, scope: missing}));
  });
}
