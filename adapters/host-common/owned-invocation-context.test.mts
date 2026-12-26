import assert from 'node:assert/strict';
import test from 'node:test';
import {invocationBindingsMatch, invokeDeclaredRowUpdate, invokeScopedCredentialOperation,
  ownInvocationAuthorization, ownInvocationContext, withDeclaredUpdateTargetReads} from
  './owned-invocation-context.mjs';

test('an unregistered credential request stops before reading scope or invoking transport', () => {
  const unexpected = () => assert.fail('unregistered control cannot inspect scope or send');
  assert.throws(() => invokeScopedCredentialOperation({
    authorization: {get scope() { return unexpected(); }},
    credential: {control: Object.freeze({})},
    callResource: unexpected, operation: 'read', method: 'GET', path: '/items',
  }), {code: 'CredentialHttpAdmissionUnavailable'});
});

type TargetPlan = Parameters<typeof withDeclaredUpdateTargetReads>[0];

test('declared UPDATE target reads refuse non-read methods before selecting a grant', async () => {
  const denied = {code: 'InvalidOwnedInvocationContext'};
  const never = () => assert.fail('Rejected target request created a grant, child or response');
  const plan: TargetPlan = {
    rowCount: 1, operation: 'original-read', slot: {slot: 'target', maxRequestBytes: 2, maxResponseBytes: 12},
    authorizationForRow: never, readChild: never,
  };
  const requests = ['HEAD', 'DELETE', 'PUT', 'PATCH'].map(method => ({method, path: '/record'}));
  requests.push({get method() {return never();}, path: '/record'});
  for (const request of requests) {
    await assert.rejects(withDeclaredUpdateTargetReads(plan,
      read => read(0, request, never, never)), denied);
  }
});

test('owned invocation context snapshots scalar bindings and limits', () => {
  const grant = {};
  const journal = {};
  const resolveSecret = () => {};
  const authorize = () => {};
  const scope = {namespaceId: 'first', principal: 'reader',
    siteGeneration: 4, operation: 'read',
    expiresUnixMilliseconds: 2000n};
  const limits = {maxBytes: 100};
  const credential = {journal, resolveSecret};
  const context = ownInvocationContext({
    authorization: {grant, useId: 'use-1', scope},
    credential, limits, callbacks: {authorize},
  });
  scope.namespaceId = 'second';
  scope.siteGeneration = 5;
  limits.maxBytes = 0;
  credential.resolveSecret = () => {};
  assert.equal((context.scope as typeof scope).namespaceId, 'first');
  assert.equal((context.scope as typeof scope).siteGeneration, 4);
  assert.equal((context.scope as typeof scope).expiresUnixMilliseconds, 2000n);
  assert.equal(context.limits.maxBytes, 100);
  assert.equal(context.authorization.grant, grant);
  assert.equal(context.credential.journal, journal);
  assert.equal(context.credential.resolveSecret, resolveSecret);
  assert.equal(context.callbacks.authorize, authorize);
  assert.equal(invocationBindingsMatch(context.scope, scope), false);
  assert.equal(invocationBindingsMatch(context.scope,
    {...scope, namespaceId: 'first', siteGeneration: 4}), true);
  assert(Object.isFrozen(context.scope));
  assert(Object.isFrozen(context.limits));
});

test('scope ownership rejects nested caller data instead of retaining it',
  () => {
    assert.throws(() => ownInvocationAuthorization({
      grant: {}, useId: 'use-1', scope: {namespaceId: {value: 'foreign'}},
    }), {code: 'InvalidOwnedInvocationContext'});
  });

test('invalid async UPDATE encoding settles inside its original invocation without a physical send', async () => {
  const refusal = new Error('original provider encoder rejected');
  const invocation = {
    authorization: {scope: {operation: 'update-record'}},
    callResource() {assert.fail('Invalid async encoder reached physical send');},
  };
  const slot = {phase: 'write', maxRequestBytes: 2, maxResponseBytes: 32, maxTargetBytes: 8};
  let reject!: (cause: unknown) => void;
  const encoded = new Promise((_resolve, refuse) => {reject = refuse;});
  const result = invokeDeclaredRowUpdate({prepareUpdateWrite: () => encoded},
    invocation, 'update-record', slot);
  let rejected = false;
  const observed = assert.rejects(result, cause => {rejected = true; return cause === refusal;});
  await Promise.resolve();
  assert.equal(rejected, false);
  reject(refusal);
  await observed;
  await assert.rejects(invokeDeclaredRowUpdate({
    prepareUpdateWrite: () => Promise.resolve({method: 'PUT', path: '/records', body: '{}'}),
  }, invocation, 'update-record', slot), {code: 'InvalidOwnedInvocationContext'});
});
