// Actual installed driver/route/recovery source with real GitHub provider
// codecs. Authorization, physical child and Journal ports are explicit protocol
// fixtures; none is Core issuance, a durable claim or physical backing proof.
import assert from 'node:assert/strict';
import test from 'node:test';
import {userInfo} from 'node:os';
import {createLocalAuthorizationGate} from './local-account-config.mjs';
import {readFile} from 'node:fs/promises';
import {createInstalledRowEffectDriverControls} from './installed-row-effect-driver.mjs';
import {createInstalledRowEffectReadDecision} from './installed-row-effect-authorization.mjs';
import {parse} from 'acorn';
import * as providerMoon from '../../_build/js/release/build/connectors/github/host_node/host_node.js';
import {clientCredentialHttpObserveResponseHeaders, clientStartEffectResponseConfirmation,
  clientNodeEffectProjectionIsTerminal, clientReadEffectTargetMembers}
  from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {commentWrite} from '../connectors/github/host/github-effect-ports.mjs';
import {captureInstalledStandardCreateLimits, prepareInstalledEffectControlConstruction} from './installed-effect-plan.mjs';
import {createInstalledRowEffect} from './installed-row-effect.mjs';
import {deriveInstalledRowWrite} from './installed-row-effect-standard-write.mjs';
import {fixtureHttpCredential, fixtureHttpRuntime, fixtureHttpValidation} from '../host-common/fixtures/credential-http.fixture.mjs';
import {bindDirectJournalEffectRowDispatch, bindRunJournalRecordedEffect, bindRunJournalEffectRecovery, createInstalledRowEffectPhysicalRoute} from './installed-row-effect-physical-route.mjs';
import {createInstalledRowEffectRecovery} from './installed-row-effect-recovery.mjs';

function parsed(source) {
  const nodes = [];
  function walk(node) {
    if (!node || typeof node !== 'object') return;
    if (typeof node.type === 'string') nodes.push(node);
    for (const value of Object.values(node)) {
      if (Array.isArray(value)) value.forEach(walk);
      else if (value && typeof value === 'object') walk(value);
    }
  }
  walk(parse(source, {ecmaVersion: 'latest', sourceType: 'module'}));
  const evaluate = (node, ports) => Function(...Object.keys(ports),
    `return (${source.slice(node.start, node.end)});`)(...Object.values(ports));
  return {nodes, evaluate,
    fn(name, ports = {}) {return evaluate(nodes.find(n => n.type === 'FunctionDeclaration' && n.id.name === name), ports);},
    variable(name, ports = {}) {return evaluate(nodes.find(n => n.type === 'VariableDeclarator' && n.id.name === name).init, ports);}};
}
const sourceText = await readFile(new URL('./installed-row-effect.mjs', import.meta.url), 'utf8');
const source = parsed(sourceText);
const fail = source.variable('fail');
const text = value => typeof value === 'string' && value.length > 0;
const tag = 'sha256:' + 'a'.repeat(64);
const limits = captureInstalledStandardCreateLimits(providerMoon);
const repository = {nodeId: 'R_original', databaseId: 13, nameWithOwner: 'o/r'};
const value = {subject_id: 'I_original', body: ' e\u0301\r\n東京 '};
const member = {memberIndex: 0, kind: 'create', resource: 'issue_comments', mapping: Object.freeze({})};
const evidence = Object.freeze({kind: 'CreatedComment', comment_id: '7', node_id: 'IC_original'});
const pending = Object.freeze({kind: 'provider-response', providerEvidence: evidence});
function originalWrite() {
  return commentWrite(providerMoon, 'https://api.github.test', repository, limits, tag);
}
function recipe() {
  const op = 'github:graphql:read';
  return {requestConstruction: {operationIndex: 0}, requestFinalization: {operationIndex: 1},
    rowOperations: [{operation: 'logical'}, {operation: 'finalization'},
      {operation: 'github:issues:comment:create'}, {operation: op}, {operation: op}],
    credentialOperations: [{phase: 'write', operationIndex: 2, ...limits},
      {phase: 'apply-confirm', operationIndex: 3, ...limits},
      {phase: 'resume-confirm', operationIndex: 4, ...limits}]};
}
const captureOnly = () => assert.fail('The hook fixture does not admit another driver');
const {captureResponseConfirmation: capture} = createInstalledRowEffectDriverControls({
  fail, text, optionalFunction: captureOnly, kinds: [], guarded: captureOnly,
});
function fixture(options = {}) {
  const events = [], readCalls = [];
  let current = true, grantCount = 0, decision = {action: options.action ?? 'dispatch'};
  const readOperation = 'github:graphql:read';
  const writeOperation = 'github:issues:comment:create';
  const grant = Object.freeze({useId: 'read authorization', grant: Object.freeze({}),
    scope: Object.freeze({operation: readOperation, resourceOrigin: 'https://api.github.test'})});
  const writeAuthorization = Object.freeze({useId: 'write authorization', grant: Object.freeze({}),
    scope: Object.freeze({operation: writeOperation, resourceOrigin: 'https://api.github.test'})});
  const credentialOriginal = Object.freeze({});
  const credential = Object.freeze({...fixtureHttpCredential, credentialOriginal});
  const write = originalWrite();
  if (options.body) write.confirmation.body = options.body(write.confirmation.body);
  if (options.project) write.confirmation.project = options.project;
  async function callResource(facts) {
    assert.strictEqual(facts.credentialOriginal, credentialOriginal);
    const operation = facts.scope.operation;
    const request = facts.operations.get(operation);
    assert.equal(facts.operations.size, 1);
    assert.equal(facts.returnRejectedResponse, true);
    if (operation === writeOperation && options.mutation) {
      assert.strictEqual(facts.grant, writeAuthorization.grant);
      assert.equal(facts.useId, writeAuthorization.useId);
      assert.equal(request.body, originalRequest.body); events.push('write');
      return options.mutation(facts);
    }
    assert.strictEqual(facts.grant, grant.grant);
    assert.equal(facts.useId, grant.useId);
    assert.equal(operation, readOperation);
    assert.equal(request.method, 'POST'); assert.equal(request.path, '/graphql');
    const body = JSON.parse(request.body);
    assert.match(body.query, /^query ActqlConfirmComment/u); assert.deepEqual(body.variables, {id: 'IC_original'});
    assert.match(body.query, /\bfullDatabaseId\b/u);
    readCalls.push(facts); events.push('read');
    if (options.read) return options.read(facts, originalRequest);
    return {accepted: true, useCid: tag, statusCode: 200, body: readReply(originalRequest), headers: []};
  }
  const {driver, construction} = deriveInstalledRowWrite(write, 'github', 'sha256:' + 'd'.repeat(64), fixtureHttpValidation);
  const logical = driver.prepareRequest({member, value});
  const originalRequest = driver.finalizeRequest({request: logical.request, requestTag: tag}).request;
  const plan = recipe(), responseConfirmation = capture(driver, plan);
  function projectOwnedResponse(selectedMember, facts, construct) {
    assert.strictEqual(selectedMember, member);
    assert.strictEqual(facts.member, member);
    assert.strictEqual(facts.request, originalRequest);
    assert.equal(plan.projectConstruction, undefined);
    return construct(driver, driver.project, [facts]);
  }
  const site = {issueReadGrant(facts) {
    assert.strictEqual(this, site); assert.strictEqual(facts.decision, decision);
    assert.equal(facts.operation, 'github:graphql:read'); assert.equal(facts.resource, 'issue_comments');
    assert.equal(facts.runInvocationCid, 'original invocation'); assert.equal(facts.dispatchRequestCid, 'original dispatch');
    assert.equal(facts.maxUses, 1); grantCount++; events.push('grant'); options.onGrant?.(() => {current = false;}); return grant;
  }, issueEffectGrant() {assert.fail('Confirmation never obtains a mutation grant');}};
  const owner = {owned: driver, responseConfirmation, managedPlanRecipe: plan, site,
    installed: [member.mapping], installedCommands: [],
    connection: 'original connection', authorization: {async authorize(kind, target, context) {
      assert.equal(kind, 'acquisition'); assert.deepEqual(target, {connection: 'original connection', resource: 'issue_comments', operation: 'read'});
      assert.equal(context.subjectCid, 'original subject'); events.push('decision');
      if (options.authorize) await options.authorize(() => {current = false;});
      return decision;
    }}};
  const ownerOf = original => {assert.strictEqual(original, member); return owner;};
  const readDecision = createInstalledRowEffectReadDecision({ownerOf});
  const routeControls = {moon: {clientStartEffectResponseConfirmation, clientReadEffectTargetMembers}, ownerOf, fail, readDecision};
  const routeInput = {
    members: [member], entries: [[{request: originalRequest, requestCid: originalRequest.requestCid, value}]],
    previewRows: [[{}]], runInvocationCid: 'original invocation', dispatches: ['original dispatch'],
    subjectCid: 'original subject', dispatchIndexes: [[0]], operationPhase: options.phase ?? 'apply',
    assertCurrent() {if (!current) throw new Error('original current lost'); events.push('current');},
    controlConstruction(receiver, method, args) {
      events.push('control');
      return options.control === undefined ? Reflect.apply(method, receiver, args)
        : options.control(receiver, method, args);
    },
    async physicalOperations(facts) {
      assert.strictEqual(facts.member, member); assert.equal(facts.rowIndex, 0);
      assert.equal(facts.phase, `${options.phase ?? 'apply'}-confirm`); assert.equal(facts.purpose, 'read');
      assert.strictEqual(facts.site, site); assert.strictEqual(facts.originalAuthorization, grant);
      assert.equal(facts.runInvocationCid, 'original invocation'); assert.equal(facts.dispatchRequestCid, 'original dispatch');
      events.push('child'); facts.assertCurrent();
      return facts.invoke({authorization: grant, credential, callResource});
    },
  };
  const route = createInstalledRowEffectPhysicalRoute(routeControls)(routeInput);
  return {route, routeControls, routeInput, driver, write, construction, owner, events, readCalls, originalRequest, credential, callResource,
    projectOwnedResponse, writeAuthorization,
    grantCount: () => grantCount, revoke: () => {current = false;},
    confirm: async projected => {
      const confirmation = route.startResponseConfirmation({memberIndex: 0, rowIndex: 0, projected,
        current: {}, signal: undefined});
      return confirmation === undefined ? projected : confirmation;
    }};
}
function readReply(request) {
  return Buffer.from(JSON.stringify({data: {node: {__typename: 'IssueComment', id: 'IC_original', fullDatabaseId: '7',
    body: JSON.parse(request.body).variables.body, issue: {__typename: 'Issue', id: value.subject_id},
    repository: {__typename: 'Repository', id: repository.nodeId, databaseId: repository.databaseId, nameWithOwner: repository.nameWithOwner}}}}));
}
function applied(result) {
  assert.deepEqual(result, {kind: 'typed-success-response', outcome: {state: 'applied', action: 'created',
    result: {id: '7', node_id: 'IC_original'}}});
}

test('confirmation captures only distinct bounded initial/cold read occurrences and original method', () => {
  const h = fixture();
  const original = capture(h.driver, recipe());
  assert.strictEqual(original.receiver, h.driver); assert.strictEqual(original.request, h.driver.confirmResponse);
  assert.deepEqual(h.construction.confirmation, {resource: 'issue_comments', operation: 'github:graphql:read',
    maxRequestBytes: limits.maxRequestBytes, maxResponseBytes: limits.maxResponseBytes});
  for (const change of [
    plan => plan.credentialOperations.pop(),
    plan => {plan.credentialOperations[1].operationIndex = 2;},
    plan => {plan.credentialOperations[2].operationIndex = 3;},
    plan => {plan.credentialOperations[1].maxRequestBytes--;},
    plan => {plan.credentialOperations[2].maxResponseBytes = undefined;},
  ]) {
    const plan = recipe(); change(plan);
    assert.throws(() => capture(h.driver, plan), {code: 'InstalledEffectConfirmationPlanUnavailable'});
  }
  let getters = 0;
  const changed = {...h.driver};
  Object.defineProperty(changed, 'confirmResponse', {get() {getters++; return h.driver.confirmResponse;}});
  assert.throws(() => capture(changed, recipe()), {code: 'InvalidInstalledEffectConfirmation'});
  assert.equal(getters, 0);
});

test('actual initial confirmation independently authorizes the original read and matches complete provider tuple', async () => {
  const h = fixture(); applied(await h.confirm(pending));
  assert.equal(h.grantCount(), 1); assert.equal(h.readCalls.length, 1);
  assert(h.events.indexOf('decision') < h.events.indexOf('grant'));
  assert(h.events.indexOf('grant') < h.events.indexOf('child'));
  assert(h.events.indexOf('child') < h.events.indexOf('read'));
  assert.equal(h.originalRequest.logicalBody, value.body); assert.equal(h.originalRequest.requestTag, tag);
});

test('actual pending responses without Created evidence or with failed read never become terminal or trigger another send', async () => {
  const h = fixture();
  for (const response of [{kind: 'provider-response'}, {kind: 'unclassified-response'},
    {kind: 'typed-failure-response', outcome: {state: 'failed'}}]) {
    assert.strictEqual(await h.confirm(response), response);
  }
  assert.equal(h.grantCount(), 0); assert.equal(h.readCalls.length, 0);
  for (const read of [() => ({accepted: false, statusCode: 403, body: Buffer.from('{}')}),
    () => ({accepted: true, statusCode: 503, body: Buffer.from('{}')}),
    () => ({accepted: true, statusCode: 200, body: Buffer.from('{"data":{"node":null}}')})]) {
    const failed = fixture({read}); assert.strictEqual(await failed.confirm(pending), pending);
    assert.equal(failed.readCalls.length, 1);
  }
});

test('actual Deny or lost current prevents a confirmation grant/use while retaining pending provider evidence', async () => {
  const denied = fixture({action: 'deny'});
  await assert.rejects(denied.confirm(pending), {code: 'InstalledRowEffectCheckNotAuthorized'});
  assert.equal(denied.grantCount(), 0); assert.equal(denied.readCalls.length, 0);
  for (const options of [{authorize: revoke => revoke()}, {onGrant: revoke => revoke()}]) {
    const h = fixture(options);
    await assert.rejects(h.confirm(pending), {code: 'InstalledRowEffectSelectionChangedAfterClaim'});
    assert.equal(h.readCalls.length, 0);
  }
});

test('actual initial and cold confirmation keep different physical phases and fresh original read authorizations', async () => {
  for (const phase of ['apply', 'resume']) {
    const h = fixture({phase}); applied(await h.confirm(pending));
    assert.equal(h.readCalls.length, 1); assert.equal(h.grantCount(), 1);
  }
  const preview = fixture({phase: 'preview'});
  await assert.rejects(preview.confirm(pending), {code: 'InstalledEffectConfirmationPlanUnavailable'});
  assert.equal(preview.grantCount(), 0);
  assert.equal(preview.readCalls.length, 0);
});

test('actual route retains its original entries while the confirmation read is unsettled', async () => {
  let release, started;
  const entered = new Promise(resolve => {started = resolve;});
  const result = new Promise(resolve => {release = resolve;});
  const h = fixture({async read(_facts, request) {started(); await result;
    return {accepted: true, statusCode: 200, body: readReply(request)};}});
  const running = h.confirm(pending); await entered;
  assert.equal(h.route.retire(), false);
  release(); applied(await running);
  assert.equal(h.route.retire(), true);
  await assert.rejects(h.confirm(pending), {code: 'InstalledRowEffectRouteRetired'});
});

test('actual invalid asynchronous pure projector remains joined and cannot produce a typed outcome', async () => {
  let finish, started;
  const entered = new Promise(resolve => {started = resolve;});
  const projection = new Promise(resolve => {finish = resolve;});
  const h = fixture({project() {started(); return projection;}});
  const running = h.confirm(pending); await entered;
  assert.equal(h.route.retire(), false);
  finish({kind: 'typed-success-response', outcome: {state: 'applied'}});
  await assert.rejects(running, {code: 'InvalidInstalledRowWrite'});
  assert.equal(h.route.retire(), true);
});

function cold(t, h, {outcomeRecorded = false, commitError, callSignal} = {}) {
  const principal = userInfo().username;
  const connection = 'original connection';
  const gate = createLocalAuthorizationGate({
    principal,
    accountConfiguration: JSON.stringify({version: 'actql-execution-account-config/0.1',
      account_id: 'row-effect-fixture', entries: [{
        entry_id: 'fixture-read', outcome: 'allow', principal: {any_of: [principal]},
        connection: {any_of: [connection]}, resource: {any_of: ['issue_comments']},
        operation: {any_of: ['read']}, exclusions: [],
      }]}),
  });
  t.after(async () => {(await gate).close();});
  const claim = {locator: {}, key: {}}, preview = {}, events = [], dispatch = Object.freeze({});
  const journal = {}, resume = {}, dispatchAccess = {}, recordAccess = {};
  const opened = Object.freeze({input: resume});
  const response = Buffer.from(JSON.stringify({data: {addComment: {
    commentEdge: {node: {id: 'IC_original', fullDatabaseId: '7'}}, subject: {__typename: 'Issue', id: value.subject_id}}}}));
  const stored = {credential_use_cid: tag, status_code: 200, body: response};
  const entry = {request: h.originalRequest, requestCid: h.originalRequest.requestCid};
  const scope = {}, keys = [[{}]], admitted = {}, members = [member];
  const ok = value => ({$tag: 1, _0: value});
  const moon = {clientStartEffectResponseConfirmation, clientNodeEffectProjectionIsTerminal,
    clientRecoverNodeEffectProgress(original, originalPreview, program, stage, originalKeys) {
      assert.strictEqual(original, opened); assert.strictEqual(originalPreview, admitted);
      assert.deepEqual([program, stage], ['program', 'stage']); assert.strictEqual(originalKeys, keys);
      return ok({members: [{claims: [claim]}], has_saved_dispatches: true,
        recorded(entries) {assert.deepEqual(entries, [dispatch]); events.push('recorded');}});
    },
    clientSelectNodeUnsettledEffectResponseReads(original, input, claims, access, includeUnanswered) {
      assert.strictEqual(original, journal); assert.strictEqual(input, resume);
      assert.strictEqual(claims[0][0], claim); assert.strictEqual(access, dispatchAccess);
      assert.equal(includeUnanswered, false);
      return ok(outcomeRecorded ? [] : [{member_index: 0, canonical_request_cid: tag}]);
    },
    clientReadNodeUnsettledEffectResponses(original, input, claims, access, includeUnanswered, authorized) {
      assert.equal(authorized.length, outcomeRecorded ? 0 : 1);
      assert.strictEqual(original, journal); assert.strictEqual(input, resume);
      assert.strictEqual(claims[0][0], claim); assert.strictEqual(access, dispatchAccess);
      assert.equal(includeUnanswered, false); events.push('read unsettled');
      return ok(outcomeRecorded ? [] : [{member_index: 0, row_index: 0, dispatch, response: stored}]);
    },
    clientRecordNodeEffectDispatchBatchOutcomes(original, input, main, rows, use, status, bytes, access) {
      assert.strictEqual(original, journal); assert.strictEqual(input, resume); assert.strictEqual(main, preview);
      assert.strictEqual(access, recordAccess);
      const {outcome_wire: wire, ...row} = rows[0];
      assert.deepEqual(row, {dispatch, locator: claim.locator, key: claim.key, member_index: 0, row_index: 0});
      assert.deepEqual([use, status], [tag, 200]); assert.strictEqual(bytes, response);
      applied({kind: 'typed-success-response', outcome: JSON.parse(wire)}); events.push('settle');
      if (commitError) throw commitError;
      return ok([dispatch]);
    }};
  const body = {invocation_cid: 'original invocation', run_identity_cid: 'original run',
    authoring_context: {authoring_context_cid: 'original authoring'},
    effects: [{changes: [{}], capability_evidence_cid: 'original capability'}]};
  const previewWire = JSON.stringify(body);
  const prepare = createInstalledRowEffectRecovery({
    moon, fail, text, localContractLimits: {}, ROUTING_VERSION: 'original version',
    owners: [h.owner], ownerOf: () => h.owner, recoveredMembers: () => members,
    bindRunResources() {}, selectionFence: () => h.route.assertClaimedCurrent,
    memberDispatch: () => 'original dispatch', scopes: () => [],
    runLimits: () => ({maxMembers: 1, maxRows: 1, maxRowsPerMember: 1, maxWork: 1,
      maxFrontierWork: 1, key: {}, preview: {}}),
    effect: {recoveredPreviewKeys: () => keys, admitPreviewIdentity: () => preview, dispatchKeyCid: () => tag},
    prepareRecoveredEntries: () => ({entries: [[entry]], currents: [{}]}),
    admitCapability: () => ({identity: 'original capability'}), orderedSourceIndexes: () => [0],
    physicalRoute: () => h.route,
    async readDecision(selected, resource, subjectCid, signal) {
      assert.strictEqual(selected, member);
      assert.equal(subjectCid, tag);
      return (await gate).authorize('acquisition',
        {connection, resource, operation: 'read'}, {subjectCid, signal});
    },
    projectOwnedResponse(selected, facts) {
      return h.projectOwnedResponse(selected, facts, (receiver, method, args) => Reflect.apply(method, receiver, args));
    },
  });
  const journalRecovery = bindRunJournalEffectRecovery(moon, journal, opened, dispatchAccess,
    recordAccess, () => 0n, false, () => assert.fail('No Sources in this fixture'));
  const stage = prepare({moon, journalRecovery, control: {
    effectComputationPreviewWire(actual) {assert.strictEqual(actual, preview); return previewWire;},
    effectComputationPreviewLedgerIdentity: () => admitted,
    effectComputationPreviewSemanticCid: () => 'original preview',
  }, recovered: {requestIdentity: {}, requestScope: scope, computation: {preview}},
  continuation: {version: 'original version', program_id: 'program', stage_id: 'stage',
    members: [{dispatch_request_cid: 'original dispatch'}]}});
  return {events, run: stage.apply.reconcileStoredResponses({members: [{claims: [claim]}], preview, signal: callSignal})};
}

test('actual cold caller confirms the stored original response before typed settlement without another mutation', async t => {
  const h = fixture({phase: 'resume'}), c = cold(t, h); await c.run;
  assert.deepEqual(c.events, ['read unsettled', 'settle', 'recorded']);
  assert.equal(h.grantCount(), 1); assert.equal(h.readCalls.length, 1);
});

test('actual cold caller skips recorded responses and preserves the original Journal settlement failure', async t => {
  const h = fixture({phase: 'resume'}), c = cold(t, h, {outcomeRecorded: true}); await c.run;
  assert.deepEqual(c.events, ['read unsettled']);
  assert.equal(h.grantCount(), 0); assert.equal(h.readCalls.length, 0);
  const original = new Error('original ambiguous COMMIT observation');
  const failed = fixture({phase: 'resume'}), ambiguous = cold(t, failed, {commitError: original});
  await assert.rejects(ambiguous.run, error => error === original);
  assert.deepEqual(ambiguous.events, ['read unsettled', 'settle']);
  assert.equal(failed.grantCount(), 1); assert.equal(failed.readCalls.length, 1);
});

test('actual cold confirmation uses the current apply caller AbortSignal instead of its older captured signal', async t => {
  const controller = new AbortController(), reason = new Error('original caller cancellation');
  controller.abort(reason);
  const h = fixture({phase: 'resume'}), c = cold(t, h, {callSignal: controller.signal});
  await assert.rejects(c.run, error => error === reason);
  assert.equal(h.grantCount(), 0); assert.equal(h.readCalls.length, 0);
  assert.deepEqual(c.events, []);
});

test('actual fresh dispatch stores the original mutation response before independently confirming and settling the same claim', async () => {
  const originalResponse = Buffer.from(JSON.stringify({data: {addComment: {
    commentEdge: {node: {id: 'IC_original', fullDatabaseId: '7'}}, subject: {__typename: 'Issue', id: value.subject_id}}}}));
  const h = fixture({mutation: () => ({accepted: true, useCid: tag, statusCode: 200, body: originalResponse, headers: []})});
  const claim = Object.freeze({scope: {}, locator: {}, key: {}, basis: {},
    intentFingerprintCid: tag, canonicalRequestCid: h.originalRequest.requestCid});
  const preview = {}, decision = {}, current = {};
  const entry = {request: h.originalRequest, requestCid: claim.canonicalRequestCid, value};
  const prepared = {}, owner = {}, writeAccess = {}, receiptAccess = {};
  const ok = value => ({$tag: 1, _0: value});
  const journalDispatch = bindDirectJournalEffectRowDispatch({
    clientNodeEffectProjectionIsTerminal,
    async clientDriveNodeDirectEffectBatch(original, claims, dispatchAccess, recordAccess, mockSource,
        cancelled, observeUncertainCancellation, send) {
      assert.equal(cancelled(), false);
      assert.equal(typeof observeUncertainCancellation, 'function');
      assert.strictEqual(original, prepared);
      assert.strictEqual(claims[0], claim);
      assert.strictEqual(dispatchAccess, writeAccess);
      assert.strictEqual(recordAccess, receiptAccess);
      assert.equal(mockSource, false);
      h.events.push('claim');
      const physical = await send();
      assert.strictEqual(physical.observation.body, originalResponse);
      h.events.push('stored original response');
      return ok(physical);
    },
    clientUseNodeEffectBatchResponse(physical, recorded) {return recorded([owner], physical);},
    clientRecordNodeDirectEffectOutcomes(original, main, rows, use, status, bytes, access) {
      assert.strictEqual(original, prepared);
      assert.strictEqual(main, preview);
      assert.strictEqual(access, receiptAccess);
      assert.deepEqual([use, status], [tag, 200]);
      assert.strictEqual(bytes, originalResponse);
      const {outcome_wire, ...row} = rows[0];
      assert.deepEqual(row, {dispatch: owner, locator: claim.locator, key: claim.key, member_index: 0, row_index: 0});
      applied({kind: 'typed-success-response', outcome: JSON.parse(outcome_wire)});
      h.events.push('settle');
      return ok([owner]);
    },
  }, prepared, writeAccess, receiptAccess, false, () => false, () => assert.fail('No cancellation'), entries => {
    assert.deepEqual(entries, [owner]);
    h.events.push('recorded');
  });
  h.owner.site.issueEffectGrant = function(facts) {
    assert.strictEqual(this, h.owner.site); assert.strictEqual(facts.decision, decision); return h.writeAuthorization;
  };
  const route = createInstalledRowEffectPhysicalRoute({
    ...h.routeControls, guarded: () => false, resourceFields: () => ({}),
    describeMember: () => current, checkRows: () => undefined,
    admitCapability: () => ({identity: 'original capability'}), routeOf: () => 'single_serial',
    commitDecisions: () => new Map([['original', decision]]), scopeKey: () => 'original',
    admitCommittedRow(_member, original, admitOriginal) {
      assert.strictEqual(original, decision);
      return admitOriginal();
    },
    admitRow(facts) {assert.strictEqual(facts.claim, claim); assert.strictEqual(facts.entry, entry); return claim;},
    recipeOf(original) {
      assert.strictEqual(original, member);
      assert.equal(h.owner.managedTargetPlanRecipes, undefined);
      assert.equal(h.owner.managedPlanRecipes, undefined);
      return h.owner.managedPlanRecipe;
    },
    installedEffectWriteOperation(driver, original, updateWriteSlot) {
      assert.strictEqual(driver, h.driver);
      assert.strictEqual(original, member);
      assert.equal(updateWriteSlot, undefined);
      return driver.writeOperation(original);
    },
    projectOwnedResponse: h.projectOwnedResponse,
  })({
    ...h.routeInput, entries: [[entry]], applyPreview: preview,
    async physicalOperations(facts) {
      if (facts.phase !== 'write') return h.routeInput.physicalOperations(facts);
      assert.equal(facts.purpose, 'effect');
      assert.strictEqual(facts.originalAuthorization, h.writeAuthorization);
      return facts.invoke({authorization: h.writeAuthorization, credential: h.credential, callResource: h.callResource});
    },
  });
  const currentPreflight = await route.current({preflight: {observedRows: []}});
  const dispatch = route.bindDispatchThrough(journalDispatch)({members: [{claims: [claim]}], subjectCid: 'original subject', decisions: []});
  const result = await dispatch({memberIndex: 0, rowIndex: 0, claim, currentPreflight});
  assert.deepEqual(result, {claimed: true});
  const dispatchEvents = ['claim', 'write', 'stored original response', 'read', 'settle', 'recorded'];
  assert.deepEqual(h.events.filter(event => dispatchEvents.includes(event)), dispatchEvents);
});

test('actual installer rejects an unpriced confirmation even without marker finalization before any provider work', async () => {
  const write = originalWrite(); delete write.finalization;
  write.request = () => assert.fail('No provider constructor before missing read-phase backing refusal');
  const unused = () => assert.fail('No grant/authorization before missing read-phase backing refusal');
  await assert.rejects(createInstalledRowEffect({
    moon: {...fixtureHttpRuntime, clientCredentialHttpObserveResponseHeaders}, write,
    connectorId: 'github-fixture', connectorRegistration: 'github', connectorRevision: 'github/0.1',
    connection: 'original connection', environmentWire: '{}', runtimeBundleCid: tag, bindingCid: tag,
    ledgerRoot: 'must-not-open-ledger', site: {issueEffectGrant: unused, issueReadGrant: unused},
    authorization: {authorize: unused},
    mappings: [{resource: 'issue_comments', mappingRef: 'mapping:github-fixture/create.v1', mappingCid: tag,
      body: JSON.stringify({mapping_contract_cid: tag, target_ref: 'connector://github-fixture/issue_comments',
        minimum_approval: 'required', permission_rules: [{effect_kind: 'create', permissions: ['write']}],
        primary_identity: ['id']})}],
  }), {code: 'InstalledEffectConfirmationPlanUnavailable'});
});

// The actual shared control helper, with explicit Core current/workspace ports.
// These calls do not create a Resource, physical ACK or ordinary Host result.
function confirmationControlFrame() {
  const parent = {}, prepared = {}, request = {}, plan = {}, events = [];
  let active = false;
  const runtime = {
    clientProgramInstalledEffectManagedOperationPlan: () => ({$tag: 1, _0: plan}),
    clientProgramInstalledEffectOperationControlConstructionBegin(...originals) {
      assert.deepEqual(originals, [parent, prepared, request, plan]);
      assert.equal(active, false);
      active = true; events.push('begin'); return {$tag: 1, _0: undefined};
    },
    clientProgramInstalledEffectOperationControlConstructionComplete(...originals) {
      assert.deepEqual(originals, [parent, prepared, request, plan]);
      assert.equal(active, true);
      active = false; events.push('complete'); return {$tag: 1, _0: undefined};
    },
  };
  const run = {runtime, value: parent, prepared, request, operationPlan: plan,
    readPlan: runtime.clientProgramInstalledEffectManagedOperationPlan,
    closed: false, selecting: false};
  const work = prepareInstalledEffectControlConstruction(run);
  run.controlConstruction = work; run.retireControlConstruction = work.retire;
  return {work, events, active: () => active};
}

test('original confirmation request constructor returns only its control workspace before the physical read', async () => {
  const frame = confirmationControlFrame();
  let bodyCalls = 0;
  const h = fixture({control: frame.work,
    body: original => function (...args) {
      assert.equal(frame.active(), true);
      bodyCalls++;
      return Reflect.apply(original, this, args);
    },
    read(_facts, originalRequest) {
      assert.equal(frame.active(), false);
      return {accepted: true, useCid: tag, statusCode: 200,
        body: readReply(originalRequest), headers: []};
    }});
  applied(await h.confirm(pending));
  assert.equal(bodyCalls, 1);
  assert.equal(h.readCalls.length, 1);
  assert.equal(h.grantCount(), 1);
  assert.deepEqual(frame.events, ['begin', 'complete', 'begin', 'complete', 'begin', 'complete']);
  assert.equal(frame.active(), false);
});

test('failed original confirmation request retains its same control workspace and never enters the physical read', async () => {
  const frame = confirmationControlFrame();
  let bodyCalls = 0;
  const h = fixture({control: frame.work,
    body: () => function () {
      assert.equal(frame.active(), true);
      bodyCalls++; throw undefined;
    }});
  await assert.rejects(h.confirm(pending), cause => cause === undefined);
  assert.deepEqual(frame.events, ['begin', 'complete', 'begin']);
  assert.equal(frame.active(), true);
  assert.equal(h.readCalls.length, 0);
  assert.equal(bodyCalls, 1);
  await assert.rejects(h.confirm(pending), cause => cause === undefined);
  assert.equal(bodyCalls, 1, 'same failed control cannot repeat the constructor');
  assert.equal(h.readCalls.length, 0);
});

for (const kind of ['resume', 'recorded']) {
  test(`combined ${kind} authorizes the original shared response once before reading it`, async () => {
    const events = [];
    const requestCid = 'sha256:' + 'a'.repeat(64);
    const selection = Object.freeze([{member_index: 0, canonical_request_cid: requestCid}]);
    const rows = [0, 1].map(member_index => ({member_index, row_index: 0, dispatch: {},
      response: {credential_use_cid: tag, status_code: 200, body: Buffer.from('{}')}}));
    const ok = value => ({$tag: 1, _0: value});
    const select = () => {
      events.push('select');
      return ok(selection);
    };
    const read = authorized => {
      assert.strictEqual(authorized, selection);
      events.push('read');
      return ok(rows);
    };
    const moon = {
      clientNodeEffectProjectionIsTerminal,
      clientSelectNodeUnsettledEffectResponseReads: select,
      clientSelectNodeRecordedEffectResponseReads: select,
      clientReadNodeUnsettledEffectResponses: (...args) => read(args.at(-1)),
      clientReadNodeRecordedEffectResponses: (...args) => read(args.at(-1)),
    };
    const access = {};
    const recovered = kind === 'resume'
      ? bindRunJournalEffectRecovery(moon, {}, {input: {}}, access, access, () => 0n, false, () => {})
      : bindRunJournalRecordedEffect(moon, {}, {}, access);
    const members = [{claims: [{}]}, {claims: [{}]}];
    const recover = allowed => recovered.recover({members, preview: {}},
      async binding => {
        assert.deepEqual(binding, {memberIndex: 0, canonicalRequestCid: requestCid});
        events.push('authorize');
        return allowed ? () => {events.push('current');} : false;
      }, () => {}, async index => {events.push(`project ${index}`);});
    await assert.rejects(recover(false), {code: 'EffectEvidenceAccessDenied'});
    assert.deepEqual(events.splice(0), ['select', 'authorize']);
    await recover(true);
    assert.deepEqual(events, ['select', 'authorize', 'current', 'read', 'project 0', 'project 1']);
  });
}
