import assert from 'node:assert/strict';
import test from 'node:test';
import {
  ExecutionAuthorizationError,
  createAuthorizationGate,
  createAuthorizationDecisionBudget,
  decisionSubjectCid,
  missingAuthorizationGate,
  requireAuthorizedDispatch,
} from '../host-common/authorization-gate.mjs';
import {loadExecutionAuthorizationRuntime} from './authorization.mjs';
import {
  FIXTURE_CONTEXT,
  accountConfiguration,
  accountEntry,
  captureCheckpointWrites,
  fixtureAuthorization,
} from './authorization-fixture.mjs';

const scope = Object.freeze({
  connection: 'warehouse',
  resource: 'orders',
  operation: 'read',
});
const subjectCid = `sha256:${'5'.repeat(64)}`;
const delegateEntries = [accountEntry('review-warehouse', 'delegate', {
  connection: 'warehouse',
})];
const permitWith = (overrides = {}) => view => ({
  decision: 'permit',
  subject: view.subject,
  authority: 'reviewer',
  claims: [...view.requiredClaims],
  ...overrides,
});
const trackedAbortController = () => {
  const controller = new AbortController();
  const signal = controller.signal;
  const add = signal.addEventListener.bind(signal);
  const remove = signal.removeEventListener.bind(signal);
  let listeners = 0;
  signal.addEventListener = (type, listener, options) => {
    if (type === 'abort') listeners++;
    return add(type, listener, options);
  };
  signal.removeEventListener = (type, listener, options) => {
    if (type === 'abort') listeners--;
    return remove(type, listener, options);
  };
  return {controller, listeners: () => listeners};
};

test('deadline aborts only the child and retains uncooperative decisions',
  async () => {
    const parent = new AbortController();
    const pending = [];
    const gate = await fixtureAuthorization(delegateEntries, {
      answeringAuthorities: ['reviewer'], decisionTimeoutMs: 10,
      maxInFlightDecisions: 1,
      decide: (view, {signal}) => new Promise(resolve => {
        pending.push({signal, finish: () => resolve(permitWith()(view))});
      }),
    });
    assert.equal((await gate.authorize('acquisition', scope,
      {subjectCid, signal: parent.signal})).reason, 'timeout');
    assert.equal(pending[0].signal.aborted, true);
    assert.equal(parent.signal.aborted, false);
    assert.equal(gate.resourceUsage().inFlightDecisions, 1);
    const saturated = await gate.authorize('acquisition', scope, {subjectCid});
    assert.equal(saturated.action, 'failure');
    assert.equal(saturated.detail, 'AuthorizationDecisionCapacity');
    assert.equal(pending.length, 1);
    pending[0].finish();
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(gate.resourceUsage().inFlightDecisions, 0);
    // The late permit is never installed in the decision scope.
    assert.equal(gate.resourceUsage().retainedDecisions, 0);
    gate.close();
  });

test('decision scopes retain exact judgments until explicit bounded release',
  async () => {
    let calls = 0;
    const gate = await fixtureAuthorization(delegateEntries, {
      answeringAuthorities: ['reviewer'], maxRetainedDecisions: 2,
      decide: view => { calls++; return permitWith()(view); },
    });
    for (let iteration = 0; iteration < 30; iteration++) {
      const scoped = gate.withContext({principal: 'local-user',
        contextCid: `sha256:${iteration.toString(16).padStart(64, '0')}`});
      await scoped.authorize('acquisition', scope, {subjectCid});
      await scoped.authorize('acquisition', scope, {subjectCid});
      assert.equal(scoped.resourceUsage().retainedDecisions, 1);
      scoped.close();
      assert.equal(gate.resourceUsage().retainedDecisions, 0);
      await assert.rejects(scoped.authorize('acquisition', scope, {subjectCid}),
        {code: 'AuthorizationDecisionScopeClosed'});
    }
    assert.equal(calls, 30);
    await gate.authorize('acquisition', scope, {subjectCid});
    await gate.authorize('transfer', scope, {subjectCid});
    const full = await gate.authorize('activation', scope, {subjectCid});
    assert.equal(full.action, 'failure');
    assert.equal(full.detail, 'AuthorizationDecisionCapacity');
    assert.equal(calls, 32);
    assert.equal((await gate.authorize('acquisition', scope,
      {subjectCid})).action, 'dispatch');
    assert.equal(calls, 32);
    gate.close();
    assert.equal(gate.resourceUsage().retainedDecisions, 0);
  });

test('parent abort and scope close preserve physical decision custody',
  async () => {
    for (const finish of ['parent', 'scope']) {
      let entered;
      const ready = new Promise(resolve => { entered = resolve; });
      let settle;
      let child;
      const parent = new AbortController();
      const gate = await fixtureAuthorization(delegateEntries, {
        answeringAuthorities: ['reviewer'],
        decide: (view, {signal}) => {
          child = signal;
          entered();
          return new Promise(resolve => {
            settle = () => resolve(permitWith()(view));
          });
        },
      });
      const response = gate.authorize('acquisition', scope,
        {subjectCid, signal: parent.signal});
      await ready;
      if (finish === 'parent') parent.abort();
      else assert.equal(gate.close(), false);
      if (finish === 'parent') assert.equal((await response).action, 'failure');
      else await assert.rejects(response,
        {code: 'AuthorizationDecisionScopeClosed'});
      assert.equal(child.aborted, true);
      assert.equal(parent.signal.aborted, finish === 'parent');
      assert.equal(gate.cleanupPending(), true);
      assert.equal(gate.cleanup(), false);
      settle();
      await new Promise(resolve => setImmediate(resolve));
      assert.equal(gate.cleanup(), true);
      assert.equal(gate.cleanupPending(), false);
    }
  });

test('joined authorization wait aborts without stopping its owner',
  async () => {
    let entered;
    const ready = new Promise(resolve => { entered = resolve; });
    let finish;
    let child;
    let calls = 0;
    const gate = await fixtureAuthorization(delegateEntries, {
      answeringAuthorities: ['reviewer'],
      decide: (view, {signal}) => {
        calls++;
        child = signal;
        entered();
        return new Promise(resolve => {
          finish = () => resolve(permitWith()(view));
        });
      },
    });
    const first = gate.authorize('acquisition', scope, {subjectCid});
    await ready;
    const tracked = trackedAbortController();
    const later = tracked.controller;
    const second = gate.authorize('acquisition', scope,
      {subjectCid, signal: later.signal});
    later.abort();
    await assert.rejects(second, {name: 'AbortError'});
    assert.equal(tracked.listeners(), 0);
    assert.equal(child.aborted, false);
    assert.equal(gate.resourceUsage().inFlightDecisions, 1);
    assert.equal(calls, 1);
    finish();
    assert.equal((await first).action, 'dispatch');
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(gate.resourceUsage().inFlightDecisions, 0);
    assert.equal(gate.resourceUsage().retainedDecisions, 1);
    assert.equal(gate.close(), true);
    assert.equal(gate.resourceUsage().retainedDecisions, 0);
  });

test('owner abort stops a joined decision but retains physical custody',
  async () => {
    let entered;
    const ready = new Promise(resolve => { entered = resolve; });
    let finish;
    let child;
    const owner = new AbortController();
    const tracked = trackedAbortController();
    const later = tracked.controller;
    const gate = await fixtureAuthorization(delegateEntries, {
      answeringAuthorities: ['reviewer'],
      decide: (view, {signal}) => {
        child = signal;
        entered();
        return new Promise(resolve => {
          finish = () => resolve(permitWith()(view));
        });
      },
    });
    const first = gate.authorize('acquisition', scope,
      {subjectCid, signal: owner.signal});
    await ready;
    const second = gate.authorize('acquisition', scope,
      {subjectCid, signal: later.signal});
    owner.abort();
    assert.equal((await first).action, 'failure');
    assert.equal((await second).action, 'failure');
    assert.equal(later.signal.aborted, false);
    assert.equal(tracked.listeners(), 0);
    assert.equal(child.aborted, true);
    assert.equal(gate.resourceUsage().inFlightDecisions, 1);
    assert.equal(gate.resourceUsage().retainedDecisions, 0);
    finish();
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(gate.resourceUsage().inFlightDecisions, 0);
    assert.equal(gate.close(), true);
  });

test('closing a scope ends joined waits before an uncooperative callback',
  async () => {
    let entered;
    const ready = new Promise(resolve => { entered = resolve; });
    let finish;
    let child;
    const tracked = trackedAbortController();
    const later = tracked.controller;
    const gate = await fixtureAuthorization(delegateEntries, {
      answeringAuthorities: ['reviewer'],
      decide: (view, {signal}) => {
        child = signal;
        entered();
        return new Promise(resolve => {
          finish = () => resolve(permitWith()(view));
        });
      },
    });
    const first = gate.authorize('acquisition', scope, {subjectCid});
    await ready;
    const second = gate.authorize('acquisition', scope,
      {subjectCid, signal: later.signal});
    assert.equal(gate.close(), false);
    await assert.rejects(first, {code: 'AuthorizationDecisionScopeClosed'});
    await assert.rejects(second, {code: 'AuthorizationDecisionScopeClosed'});
    assert.equal(child.aborted, true);
    assert.equal(later.signal.aborted, false);
    assert.equal(tracked.listeners(), 0);
    assert.equal(gate.resourceUsage().inFlightDecisions, 1);
    finish();
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(gate.resourceUsage().inFlightDecisions, 0);
    assert.equal(gate.resourceUsage().retainedDecisions, 0);
    assert.equal(gate.cleanupPending(), false);
  });

test('cooperative decisions settle after timeout without occupying capacity',
  async () => {
    let stopped = 0;
    const gate = await fixtureAuthorization(delegateEntries, {
      answeringAuthorities: ['reviewer'], decisionTimeoutMs: 10,
      maxInFlightDecisions: 1,
      decide: (_view, {signal}) => new Promise((_, reject) => {
        signal.addEventListener('abort', () => {
          stopped++;
          reject(new Error('Stopped'));
        }, {once: true});
      }),
    });
    for (let attempt = 0; attempt < 3; attempt++) {
      assert.equal((await gate.authorize('acquisition', scope,
        {subjectCid})).reason, 'timeout');
      await new Promise(resolve => setImmediate(resolve));
      assert.equal(gate.resourceUsage().inFlightDecisions, 0);
    }
    assert.equal(stopped, 3);
    assert.equal(gate.close(), true);
  });

test('one installation bounds callbacks across independently built gates',
  async () => {
    const budget = createAuthorizationDecisionBudget({
      maxInFlightDecisions: 1, maxRetainedDecisions: 2});
    const pending = [];
    const options = {decisionBudget: budget, decisionTimeoutMs: 10,
      answeringAuthorities: ['reviewer'],
      decide: (view, {signal}) => new Promise(resolve => {
        pending.push({signal, finish: () => resolve(permitWith()(view))});
      })};
    const first = await fixtureAuthorization(delegateEntries, options);
    const second = await fixtureAuthorization(delegateEntries, options);
    assert.equal((await first.authorize('acquisition', scope,
      {subjectCid})).reason, 'timeout');
    first.close();
    const refused = await second.authorize('acquisition', scope,
      {subjectCid});
    assert.equal(refused.detail, 'AuthorizationDecisionCapacity');
    assert.equal(pending.length, 1);
    assert.equal(budget.usage().inFlightDecisions, 1);
    pending[0].finish();
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(budget.usage().inFlightDecisions, 0);
    assert.equal((await second.authorize('acquisition', scope,
      {subjectCid})).reason, 'timeout');
    assert.equal(pending.length, 2);
    assert.equal(budget.close(), false);
    assert.equal(pending[1].signal.aborted, true);
    pending[1].finish();
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(budget.cleanupPending(), false);
    assert.equal(budget.usage().scopes, 0);
  });

test('allow dispatches with zero Host calls and zero Checkpoints', async () => {
  let calls = 0;
  const gate = await fixtureAuthorization(
    [accountEntry('local-read', 'allow', {operation: 'read'})],
    {decide: () => { calls++; }, answeringAuthorities: ['reviewer']},
  );
  const decision = await gate.authorize('acquisition', scope, {subjectCid});
  assert.equal(decision.action, 'dispatch');
  assert.equal(decision.basis, 'account_allow');
  assert.equal(decision.entryId, 'local-read');
  assert.deepEqual(decision.tuple, {principal: 'local-user', ...scope});
  assert.equal(calls, 0);
  assert.deepEqual(gate.counters(), {
    evaluations: 1, hostDecisionCalls: 0, checkpointsPersisted: 0,
    protectedDispatches: 1, deniedBeforeDispatch: 0, decisionFailures: 0,
    unsupportedDefers: 0, hostRejections: 0, reusedDecisions: 0,
    coveredOperations: 0, resumedDecisions: 0,
  });
});

test('explicit deny, no-match deny and missing configuration never ask the Host',
  async () => {
    let calls = 0;
    const decide = () => { calls++; return {decision: 'permit'}; };
    const gate = await fixtureAuthorization([
      accountEntry('delegate-warehouse', 'delegate', {
        connection: 'warehouse',
        exclusions: [{resource: 'payroll'}],
      }),
      accountEntry('deny-payroll', 'deny', {
        connection: 'warehouse', resource: 'payroll',
      }),
    ], {decide, answeringAuthorities: ['reviewer']});
    const explicit = await gate.authorize('acquisition',
      {...scope, resource: 'payroll'}, {subjectCid});
    assert.equal(explicit.action, 'deny');
    assert.equal(explicit.reason, 'explicit');
    const unmatched = await gate.authorize('acquisition',
      {...scope, connection: 'crm'}, {subjectCid});
    assert.equal(unmatched.action, 'deny');
    assert.equal(unmatched.reason, 'no_match');
    const missing = missingAuthorizationGate();
    const absent = await missing.authorize('acquisition', scope, {subjectCid});
    assert.equal(absent.action, 'deny');
    assert.equal(absent.reason, 'configuration_missing');
    const runtime = await loadExecutionAuthorizationRuntime();
    const installedMissing = createAuthorizationGate({
      runtime, context: FIXTURE_CONTEXT, decide,
      answeringAuthorities: ['reviewer'],
    });
    assert.equal((await installedMissing.authorize('acquisition', scope))
      .reason, 'configuration_missing');
    await assert.rejects(
      requireAuthorizedDispatch(gate, 'acquisition',
        {...scope, resource: 'payroll'}, {subjectCid}),
      error => error instanceof ExecutionAuthorizationError &&
        error.code === 'ExecutionAuthorizationDenied',
    );
    assert.equal(calls, 0);
    assert.equal(gate.counters().deniedBeforeDispatch, 3);
    assert.equal(gate.counters().hostDecisionCalls, 0);
  });

test('a rejected configuration fails installation instead of granting',
  async () => {
    const runtime = await loadExecutionAuthorizationRuntime();
    assert.throws(() => createAuthorizationGate({
      runtime,
      configuration: accountConfiguration([
        accountEntry('allow-all', 'allow'),
        accountEntry('deny-orders', 'deny', {resource: 'orders'}),
      ]),
      configurationCid: `sha256:${'c'.repeat(64)}`,
      context: FIXTURE_CONTEXT,
    }), {code: 'ExecutionAuthorizationConfigurationRejected'});
  });

test('the gate binds the admitted configuration CID, never a stale one',
  async () => {
    const runtime = await loadExecutionAuthorizationRuntime();
    const configuration = accountConfiguration([
      accountEntry('allow-all', 'allow')]);
    const admitted = createAuthorizationGate({runtime, configuration,
      context: FIXTURE_CONTEXT});
    assert.match(admitted.configurationCid, /^sha256:[0-9a-f]{64}$/);
    // A Host-supplied CID is a cross-check only: another configuration's
    // CID (for example one read before the file changed) fails installation.
    assert.equal(createAuthorizationGate({runtime, configuration,
      configurationCid: admitted.configurationCid,
      context: FIXTURE_CONTEXT}).configurationCid, admitted.configurationCid);
    assert.throws(() => createAuthorizationGate({runtime, configuration,
      configurationCid: `sha256:${'c'.repeat(64)}`,
      context: FIXTURE_CONTEXT}), {code: 'AuthorizationConfigurationCidMismatch'});
    const other = createAuthorizationGate({runtime, context: FIXTURE_CONTEXT,
      configuration: accountConfiguration([accountEntry('deny-all', 'deny')])});
    assert.notEqual(other.configurationCid, admitted.configurationCid);
  });

test('delegate permit dispatches; reject is a recorded Host rejection',
  async () => {
    const seen = [];
    const permitting = await fixtureAuthorization(delegateEntries, {
      decide: view => { seen.push(view); return permitWith()(view); },
      answeringAuthorities: ['reviewer'],
    });
    const permitted = await permitting.authorize('acquisition', scope,
      {subjectCid});
    assert.equal(permitted.action, 'dispatch');
    assert.equal(permitted.basis, 'host_permit');
    assert.equal(permitted.authority, 'reviewer');
    assert.equal(seen.length, 1);
    assert.equal(seen[0].subject.boundary, 'acquisition');
    assert.equal(seen[0].subject.subject_cid, subjectCid);
    assert.equal(seen[0].subject.context_cid, FIXTURE_CONTEXT.contextCid);
    assert.equal(seen[0].subject.configuration_cid,
      permitting.configurationCid);
    assert.equal(permitting.counters().checkpointsPersisted, 0);

    const rejecting = await fixtureAuthorization(delegateEntries, {
      decide: view => ({decision: 'reject', subject: view.subject,
        authority: 'reviewer'}),
      answeringAuthorities: ['reviewer'],
    });
    const rejected = await rejecting.authorize('acquisition', scope,
      {subjectCid});
    assert.equal(rejected.action, 'deny');
    assert.equal(rejected.basis, 'rejected_by_host');
    assert.equal(rejecting.counters().hostRejections, 1);
    assert.equal(rejecting.counters().decisionFailures, 0);
  });

test('decision failures are not rejections and dispatch nothing', async () => {
  const cases = [
    ['throws', () => { throw new Error('ServiceDown'); }, 'adapter_error'],
    ['times out', () => new Promise(() => {}), 'timeout'],
    ['returns malformed', () => ({decision: 'maybe'}), 'malformed_answer'],
    ['echoes another subject', view => permitWith({
      subject: {...view.subject, resource: 'payroll'},
    })(view), 'malformed_answer'],
    ['names an unauthorized authority', permitWith({authority: 'mallory'}),
      'malformed_answer'],
    ['omits a required claim', permitWith({claims: []}), 'malformed_answer'],
    ['is unavailable', () => ({decision: 'unavailable'}), 'unavailable'],
  ];
  for (const [label, decide, reason] of cases) {
    const gate = await fixtureAuthorization(delegateEntries, {
      decide, answeringAuthorities: ['reviewer'],
      requiredClaims: ['partial_application_accepted'],
      decisionTimeoutMs: 20,
    });
    const decision = await gate.authorize('acquisition', scope, {subjectCid});
    assert.equal(decision.action, 'failure', label);
    assert.equal(decision.reason, reason, label);
    const counts = gate.counters();
    assert.equal(counts.decisionFailures, 1, label);
    assert.equal(counts.hostRejections, 0, label);
    assert.equal(counts.protectedDispatches, 0, label);
    // A failure is never reused as a decision.
    await gate.authorize('acquisition', scope, {subjectCid});
    assert.equal(gate.counters().hostDecisionCalls, 2, label);
  }
  // Local delegate default: no decision function and no durable answer path
  // stops before the operation as not configured, never a reject.
  const unanswerable = await fixtureAuthorization(delegateEntries);
  const decision = await unanswerable.authorize('acquisition', scope,
    {subjectCid});
  assert.equal(decision.action, 'unsupported');
  assert.equal(decision.reason, 'decision_function_not_configured');
  assert.equal(unanswerable.counters().hostRejections, 0);
  assert.equal(unanswerable.counters().protectedDispatches, 0);
  await assert.rejects(
    requireAuthorizedDispatch(unanswerable, 'acquisition', scope, {subjectCid}),
    {code: 'ExecutionAuthorizationDeferralUnsupported',
      runtimeCode: 'ACTQL_E_DELEGATION_UNAVAILABLE'},
  );
});

test('without a decision function the gate writes and waits in a Checkpoint',
  async () => {
    const {deferral, writes} = captureCheckpointWrites();
    const gate = await fixtureAuthorization(delegateEntries, {deferral});
    const decision = await gate.authorize('acquisition', scope, {subjectCid});
    assert.equal(decision.action, 'waiting');
    assert.equal(gate.counters().hostDecisionCalls, 0);
    assert.equal(gate.counters().checkpointsPersisted, 1);
    assert.equal(gate.counters().protectedDispatches, 0);
    assert.equal(writes.length, 1);
    assert.equal(writes[0].decisionSubjectCid, decision.checkpoint.decisionSubjectCid);
  });

test('defer waits for the durable Checkpoint receipt before reporting waiting', async () => {
  const entered = Promise.withResolvers();
  const commit = Promise.withResolvers();
  const {deferral, writes} = captureCheckpointWrites(() => {
    entered.resolve();
    return commit.promise;
  });
  const gate = await fixtureAuthorization(delegateEntries, {
    decide: view => ({decision: 'defer', subject: view.subject}),
    answeringAuthorities: ['reviewer'],
    deferral,
  });
  let returned = false;
  const outcome = gate.authorize('acquisition', scope, {subjectCid}).then(decision => {
    returned = true;
    return decision;
  });
  await entered.promise;
  assert.equal(returned, false);
  assert.equal(gate.counters().checkpointsPersisted, 0);
  commit.resolve();
  const decision = await outcome;
  assert.equal(decision.action, 'waiting');
  assert.equal(writes.length, 1);
  const [pending] = writes;
  assert.equal(pending.body.kind, 'read_access');
  // The reviewed artifact is the sealed subject artifact itself; the exact
  // decision subject is a separate binding stored next to the Checkpoint.
  assert.equal(pending.body.required_artifact.artifact_cid, subjectCid);
  assert.equal(decision.checkpoint.requiredArtifactCid, subjectCid);
  assert.equal(pending.decisionSubjectCid,
    decision.checkpoint.decisionSubjectCid);
  assert.match(pending.decisionSubjectCid, /^sha256:[0-9a-f]{64}$/);
  assert.notEqual(pending.decisionSubjectCid, subjectCid);
  assert.equal(gate.counters().checkpointsPersisted, 1);
  assert.equal(gate.counters().protectedDispatches, 0);
});

test('defer requires the sealed subject artifact and no substitute',
  async () => {
    const {deferral, writes} = captureCheckpointWrites();
    const defer = view => ({decision: 'defer', subject: view.subject});
    const gate = await fixtureAuthorization(delegateEntries, {
      decide: defer, answeringAuthorities: ['reviewer'], deferral,
    });
    // No or malformed subject artifact: nothing to seal, nothing persisted.
    for (const options of [{}, {subjectCid: 'sha256:short'}]) {
      const failed = await gate.authorize('acquisition', scope, options);
      assert.equal(failed.action, 'failure');
      assert.match(failed.detail, /^Invalid(SubjectCid|SubjectArtifact)$/);
    }
    // A Host `describe` naming another artifact is a decision failure.
    const substituting = await fixtureAuthorization(delegateEntries, {
      decide: defer, answeringAuthorities: ['reviewer'],
      deferral: {...deferral, describe(view) {
        const described = deferral.describe(view);
        return {...described, body: {...described.body, required_artifact: {
          artifact_cid: `sha256:${'6'.repeat(64)}`}}};
      }},
    });
    const substituted = await substituting.authorize('acquisition', scope,
      {subjectCid});
    assert.equal(substituted.action, 'failure');
    assert.equal(substituted.detail, 'SubjectArtifactMismatch');
    assert.equal(writes.length, 0);
    // Naming the same artifact is accepted.
    const same = await fixtureAuthorization(delegateEntries, {
      decide: defer, answeringAuthorities: ['reviewer'],
      deferral: {...deferral, describe(view) {
        const described = deferral.describe(view);
        return {...described, body: {...described.body, required_artifact: {
          artifact_cid: subjectCid}}};
      }},
    });
    assert.equal((await same.authorize('acquisition', scope, {subjectCid}))
      .action, 'waiting');
  });

// Two-phase preparation: the request subject is decided first; only a
// deferred Host answer captures inputs and seals the prepared invocation.
const requestCid = subjectCid;
const preparedCid = `sha256:${'8'.repeat(64)}`;
const preparationDeferral = deferral => {
  let sequence = 0;
  return {...deferral, describe(view) {
    sequence += 1;
    const created = Date.now();
    return {
      priorStatus: undefined,
      declaredResults: ['result'],
      body: {
        checkpoint_id: `prepare-${sequence}-preparation`,
        continuation_state_cid: `sha256:${'2'.repeat(64)}`,
        subject: {kind: 'prepare_attempt', prepare_attempt_id: `prepare-${sequence}`,
          continuation: 'start_run'},
        review_projection_cid: `sha256:${'4'.repeat(64)}`,
        human_summary: `${view.boundary} ${view.tuple.connection}`,
        created_at: new Date(created).toISOString(),
        expires_at: new Date(created + 86_400_000).toISOString(),
      },
    };
  }};
};

test('preparation decides the request before sealing; only defer captures',
  async () => {
    const {deferral: port, writes} = captureCheckpointWrites();
    const deferral = preparationDeferral(port);
    const captures = [];
    const seal = async view => {
      captures.push(view);
      return preparedCid;
    };
    // Deny, no-match, allow, immediate permit, immediate reject, failure and
    // an unsupported defer never call the sealer: nothing is read or captured.
    const cases = [
      [[accountEntry('deny-warehouse', 'deny', {connection: 'warehouse'})], {},
        'deny'],
      [[accountEntry('other', 'allow', {connection: 'crm'})], {}, 'deny'],
      [[accountEntry('allow-warehouse', 'allow', {connection: 'warehouse'})], {},
        'dispatch'],
      [delegateEntries, {decide: permitWith(), answeringAuthorities: ['reviewer']},
        'dispatch'],
      [delegateEntries, {decide: view => ({decision: 'reject', subject: view.subject,
        authority: 'reviewer'}), answeringAuthorities: ['reviewer']}, 'deny'],
      [delegateEntries, {decide: () => ({decision: 'unavailable'}),
        answeringAuthorities: ['reviewer']}, 'failure'],
      [delegateEntries, {decide: view => ({decision: 'defer', subject: view.subject}),
        answeringAuthorities: ['reviewer']}, 'unsupported'],
    ];
    for (const [entries, options, action] of cases) {
      const gate = await fixtureAuthorization(entries, options);
      const decision = await gate.authorize('preparation', scope,
        {subjectCid: requestCid, sealDeferredSubject: seal});
      assert.equal(decision.action, action);
    }
    assert.equal(captures.length, 0);
    assert.equal(writes.length, 0);

    // Defer: the inputs are captured, then the run-scope Checkpoint requires
    // the prepared invocation while the decision subject binds the request.
    const gate = await fixtureAuthorization(delegateEntries, {deferral});
    const waiting = await gate.authorize('preparation', scope,
      {subjectCid: requestCid, sealDeferredSubject: seal});
    assert.equal(waiting.action, 'waiting');
    assert.equal(captures.length, 1);
    assert.equal(captures[0].subject.subject_cid, requestCid);
    assert.equal(waiting.subjectCid, requestCid);
    assert.equal(waiting.checkpoint.requiredArtifactCid, preparedCid);
    assert.equal(writes.length, 1);
    const [checkpoint] = writes;
    assert.equal(checkpoint.body.kind, 'run_scope');
    assert.deepEqual(checkpoint.body.required_artifact,
      {artifact_type: 'prepared_invocation', artifact_cid: preparedCid});
    assert.equal(checkpoint.decisionSubjectCid,
      await decisionSubjectCid(captures[0].subject));
    assert.equal(checkpoint.decisionSubjectCid,
      waiting.checkpoint.decisionSubjectCid);

  });

test('a sealer or describe naming another artifact fails and persists nothing',
  async () => {
    const {deferral: port, writes} = captureCheckpointWrites();
    const deferral = preparationDeferral(port);
    const gate = await fixtureAuthorization(delegateEntries, {deferral});
    for (const [seal, detail] of [
      [() => { throw new Error('InputUnreadable'); }, 'SubjectArtifactNotSealed'],
      [async () => 'sha256:short', 'InvalidSubjectArtifact'],
      [async () => undefined, 'InvalidSubjectArtifact'],
    ]) {
      const failed = await gate.authorize('preparation', scope,
        {subjectCid: requestCid, sealDeferredSubject: seal});
      assert.equal(failed.action, 'failure');
      assert.equal(failed.reason, 'adapter_error');
      assert.equal(failed.detail, detail);
    }
    // `describe` must name the sealed prepared invocation or nothing.
    for (const other of [requestCid, `sha256:${'6'.repeat(64)}`]) {
      const substituting = await fixtureAuthorization(delegateEntries, {
        deferral: {...deferral, describe(view) {
          assert.equal(view.requiredArtifactCid, preparedCid);
          const described = deferral.describe(view);
          return {...described, body: {...described.body,
            required_artifact: {artifact_cid: other}}};
        }},
      });
      const failed = await substituting.authorize('preparation', scope,
        {subjectCid: requestCid, sealDeferredSubject: async () => preparedCid});
      assert.equal(failed.action, 'failure');
      assert.equal(failed.detail, 'SubjectArtifactMismatch');
    }
    assert.equal(writes.length, 0);
    assert.equal(gate.counters().checkpointsPersisted, 0);
    await assert.rejects(gate.authorize('preparation', scope,
      {subjectCid: requestCid, sealDeferredSubject: preparedCid}),
    {code: 'InvalidAuthorizationSealer'});
  });

test('an immediate answer naming another artifact or subject is malformed',
  async () => {
    let seen;
    const answer = extra => async view => {
      seen = view;
      return {decision: 'permit', subject: view.subject,
        authority: 'reviewer', ...extra(view)};
    };
    const gateFor = extra => fixtureAuthorization(delegateEntries, {
      decide: answer(extra), answeringAuthorities: ['reviewer'],
    });
    const exact = await (await gateFor(view => ({
      subjectArtifactCid: view.subjectArtifactCid,
      decisionSubjectCid: view.decisionSubjectCid,
    }))).authorize('acquisition', scope, {subjectCid});
    assert.equal(exact.action, 'dispatch');
    assert.equal(seen.subjectArtifactCid, subjectCid);
    assert.match(seen.decisionSubjectCid, /^sha256:[0-9a-f]{64}$/);
    for (const extra of [
      () => ({subjectArtifactCid: `sha256:${'6'.repeat(64)}`}),
      () => ({decisionSubjectCid: subjectCid}),
    ]) {
      const other = await (await gateFor(extra)).authorize('acquisition',
        scope, {subjectCid});
      assert.equal(other.action, 'failure');
      assert.equal(other.reason, 'malformed_answer');
    }
  });

test('defer without a durable journal and answer path is unsupported',
  async () => {
    const {deferral: durable, writes} = captureCheckpointWrites();
    for (const deferral of [undefined, {describe: durable.describe},
      {...durable, authorities: []}]) {
      const gate = await fixtureAuthorization(delegateEntries, {
        decide: view => ({decision: 'defer', subject: view.subject}),
        answeringAuthorities: ['reviewer'], deferral,
      });
      const decision = await gate.authorize('acquisition', scope, {subjectCid});
      assert.equal(decision.action, 'unsupported');
      assert.equal(gate.counters().unsupportedDefers, 1);
      assert.equal(gate.counters().checkpointsPersisted, 0);
      await assert.rejects(requireAuthorizedDispatch(gate, 'acquisition', scope, {subjectCid}),
        {code: 'ExecutionAuthorizationDeferralUnsupported'});
    }
    assert.deepEqual(writes, []);
  });

test('decisions are reused only for the exact scope and never widened',
  async () => {
    let calls = 0;
    const gate = await fixtureAuthorization(delegateEntries, {
      decide: view => { calls++; return permitWith()(view); },
      answeringAuthorities: ['reviewer'],
    });
    await gate.authorize('acquisition', scope, {subjectCid});
    await gate.authorize('acquisition', scope, {subjectCid});
    assert.equal(calls, 1);
    assert.equal(gate.counters().reusedDecisions, 1);
    // Changed resource, boundary, subject or context each re-evaluate.
    await gate.authorize('acquisition', {...scope, resource: 'items'},
      {subjectCid});
    await gate.authorize('transfer', scope, {subjectCid});
    await gate.authorize('acquisition', scope,
      {subjectCid: `sha256:${'6'.repeat(64)}`});
    const retried = gate.withContext({
      principal: 'local-user', contextCid: `sha256:${'7'.repeat(64)}`,
    });
    await retried.authorize('acquisition', scope, {subjectCid});
    assert.equal(calls, 5);
    // A new principal is evaluated against the account configuration again;
    // a permit for one principal cannot authorize another.
    const other = gate.withContext({
      principal: 'other-user', contextCid: FIXTURE_CONTEXT.contextCid,
    });
    const otherDecision = await other.authorize('acquisition', scope,
      {subjectCid});
    assert.equal(calls, 6);
    assert.equal(otherDecision.tuple.principal, 'other-user');
  });

test('covered operations cost no evaluation and no Host call', async () => {
  let calls = 0;
  const gate = await fixtureAuthorization(delegateEntries, {
    decide: () => { calls++; },
    answeringAuthorities: ['reviewer'],
  });
  for (let index = 0; index < 1000; index++) {
    gate.cover('activation', {connection: 'in-process', resource: 'compute',
      operation: 'write'});
  }
  assert.equal(calls, 0);
  assert.equal(gate.counters().evaluations, 0);
  assert.equal(gate.counters().coveredOperations, 1000);
});

// Resumed-dispatch admission (review D-R1..D-R3). Every case runs the real
// gate, the compiled MoonBit runtimes and the real SQLite journal under a
const otherSubjectCid = `sha256:${'6'.repeat(64)}`;
const effectScope = Object.freeze({connection: 'tickets', resource: 'queue', operation: 'effect'});
const effectEntries = [accountEntry('review-tickets', 'delegate', {connection: 'tickets'})];

async function resumeFixture({boundary = 'acquisition', target = scope,
  entries = delegateEntries, requiredClaims = [], evidenceClaims = [],
  kind = 'read_access', sealed = subjectCid} = {}) {
  const {deferral: captured, writes} = captureCheckpointWrites();
  const claim = Object.freeze({intentId: 'original-intent', claimant: 'original-owner', generation: 1});
  const resolutionCid = `sha256:${'7'.repeat(64)}`;
  const checkpointCid = `sha256:${'9'.repeat(64)}`;
  const resumed = {claim: {claim, checkpointCid}};
  let pointReads = 0, entered = 0, onRead = () => {}, onEnter = () => {};
  let overrides = {};
  const deferral = {...captured, journal: {...captured.journal,
    admitResume(supplied, options) {
      pointReads++;
      assert.deepEqual(supplied, claim);
      assert.deepEqual(options, {checkpointCid});
      onRead();
      const [{configurationCid, decisionSubjectCid}] = writes;
      return {...claim, kind, checkpointCid, resolutionCid, configurationCid, decisionSubjectCid,
        requiredArtifactCid: sealed, authority: 'reviewer', requestedClaims: requiredClaims,
        observedClaims: evidenceClaims, ...overrides};
    },
    enterResumedDispatch(supplied, options) {
      entered++;
      assert.deepEqual(supplied, claim);
      assert.deepEqual(options, {checkpointCid, resolutionCid, dispatchIdentity: 'same-send'});
      onEnter();
      return {...supplied, mode: 'start', dispatchIdentity: options.dispatchIdentity};
    },
  }};
  const gate = await fixtureAuthorization(entries, {deferral, requiredClaims});
  const waiting = await gate.authorize(boundary, target,
    {subjectCid, ...(sealed === subjectCid ? {} : {sealDeferredSubject: () => sealed})});
  assert.equal(waiting.action, 'waiting');
  assert.equal(writes.length, 1);
  return {gate, deferral, writes, resumed, claim, checkpointCid, resolutionCid,
    counts: () => ({pointReads, entered}), override: facts => {overrides = facts;},
    onRead: action => {onRead = action;}, onEnter: action => {onEnter = action;},
    resume: (options = {}, against = target) =>
      gate.resume(boundary, against, {subjectCid, resumption: resumed, ...options})};
}

test('resume dispatches only from a committed approval for the exact subject', async () => {
  const f = await resumeFixture();
  const unclaimed = await f.resume({resumption: {}});
  assert.equal(unclaimed.action, 'failure');
  assert.equal(unclaimed.detail, 'ResumeNotClaimed');
  assert.deepEqual(f.counts(), {pointReads: 0, entered: 0});
  for (const options of [{subjectCid: otherSubjectCid}, {sealedSubjectCid: otherSubjectCid}]) {
    const refusal = await f.resume(options);
    assert.equal(refusal.action, 'failure');
    assert.equal(refusal.detail, 'ResolutionSubjectMismatch');
  }
  assert.equal((await f.resume({}, {...scope, resource: 'other'})).detail, 'ResolutionSubjectMismatch');
  const result = await f.resume();
  assert.equal(result.action, 'dispatch');
  assert.equal(result.basis, 'resumed');
  assert.equal(result.authority, 'reviewer');
  assert.equal(result.checkpointCid, f.checkpointCid);
  assert.equal(result.resolutionCid, f.resolutionCid);
  assert.equal(result.admission.claimant, f.claim.claimant);
  assert.equal(result.admission.generation, f.claim.generation);
  assert.equal(f.counts().entered, 0);
  assert.equal(result.admission.enter('same-send').dispatchIdentity, 'same-send');
  assert.throws(() => result.admission.enter('same-send'), {code: 'ResumeAdmissionConsumed'});
  assert.deepEqual(f.counts(), {pointReads: 4, entered: 1});
});

test('resume of a sealed two-phase subject requires that sealed artifact', async () => {
  const f = await resumeFixture({sealed: preparedCid});
  const missing = await f.resume();
  assert.equal(missing.action, 'failure');
  assert.equal(missing.detail, 'ResolutionSubjectMismatch');
  const exact = await f.resume({sealedSubjectCid: preparedCid});
  assert.equal(exact.action, 'dispatch');
  assert.equal(exact.basis, 'resumed');
  assert.equal(exact.subjectCid, subjectCid);
  assert.equal(f.counts().entered, 0);
});

test('a rejected Checkpoint has no resume and a later deny still denies', async () => {
  const f = await resumeFixture();
  f.onRead(() => {throw Object.assign(new Error('NoApprovedResume'), {code: 'ResumeNotClaimed'});});
  const rejected = await f.resume();
  assert.equal(rejected.action, 'failure');
  assert.equal(rejected.detail, 'ResumeNotClaimed');
  const denying = await fixtureAuthorization([accountEntry('review-warehouse', 'deny', {connection: 'warehouse'})],
    {deferral: f.deferral});
  const denied = await denying.resume('acquisition', scope, {subjectCid, resumption: f.resumed});
  assert.equal(denied.action, 'deny');
  assert.equal(denied.basis, 'account');
  assert.deepEqual(f.counts(), {pointReads: 1, entered: 0});
});

test('resume refuses stale and expired Journal claims before starting a dispatch', async () => {
  const f = await resumeFixture();
  for (const code of ['ResumeClaimStale', 'ApprovalExpired']) {
    f.onRead(() => {throw Object.assign(new Error('OriginalJournalRefusal'), {code});});
    const decision = await f.resume();
    assert.equal(decision.action, 'failure');
    assert.equal(decision.detail, code);
    assert.equal(f.gate.counters().resumedDecisions, 0);
    assert.equal(f.gate.counters().protectedDispatches, 0);
  }
  assert.deepEqual(f.counts(), {pointReads: 2, entered: 0});
});

test('an unrepresentable required claim is refused at defer and at resume', async () => {
  for (const [boundary, target, entries, claims] of [
    ['acquisition', scope, delegateEntries, ['host-required-risk']],
    ['acquisition', scope, delegateEntries, ['effect_scope_approved']],
    ['effect_commit', effectScope, effectEntries, ['invocation_scope_approved']],
  ]) {
    const {deferral, writes} = captureCheckpointWrites();
    const gate = await fixtureAuthorization(entries, {deferral, requiredClaims: claims});
    const refused = await gate.authorize(boundary, target, {subjectCid});
    assert.equal(refused.action, 'failure');
    assert.equal(refused.detail, 'RequiredClaimUnrepresentable');
    assert.equal(gate.counters().checkpointsPersisted, 0);
    assert.deepEqual(writes, []);
  }
  const f = await resumeFixture();
  f.override({requestedClaims: ['host-required-risk'], observedClaims: ['host-required-risk']});
  const gate = await fixtureAuthorization(delegateEntries,
    {deferral: f.deferral, requiredClaims: ['host-required-risk']});
  const refused = await gate.resume('acquisition', scope, {subjectCid, resumption: f.resumed});
  assert.equal(refused.action, 'failure');
  assert.equal(refused.detail, 'RequiredClaimUnrepresentable');
  assert.equal(f.counts().entered, 0);
});

test('a handoff between admission and send admits no start', async () => {
  const f = await resumeFixture();
  const decision = await f.resume();
  assert.equal(decision.action, 'dispatch');
  f.onEnter(() => {throw Object.assign(new Error('CurrentJournalRefused'), {code: 'ResumeClaimStale'});});
  assert.throws(() => decision.admission.enter('same-send'), {code: 'ResumeClaimStale'});
  assert.deepEqual(f.counts(), {pointReads: 1, entered: 1});
});

test('resumed claims are only those the committed evidence established', async () => {
  const f = await resumeFixture({requiredClaims: ['invocation_scope_approved']});
  assert.equal((await f.resume()).detail, 'RequiredClaimNotEstablished');
  f.override({observedClaims: ['invocation_scope_approved', 'other-claim']});
  assert.deepEqual((await f.resume()).claims, ['invocation_scope_approved']);
  f.override({requestedClaims: []});
  assert.equal((await f.resume()).detail, 'RequiredClaimsChanged');
  f.override({configurationCid: otherSubjectCid});
  assert.equal((await f.resume()).detail, 'ResumeConfigurationChanged');
  assert.equal(f.counts().entered, 0);
});

test('Effect resume claims: missing, different, exact and optional partial', async () => {
  const requiredClaims = ['partial_application_accepted'];
  const f = await resumeFixture({boundary: 'effect_commit', target: effectScope,
    entries: effectEntries, kind: 'effect_set', requiredClaims});
  assert.deepEqual(f.writes[0].body.requirements, ['effect_scope_approved', 'partial_application_accepted']);
  for (const observedClaims of [[], ['effect_scope_approved']]) {
    f.override({observedClaims});
    assert.equal((await f.resume()).detail, 'RequiredClaimNotEstablished');
  }
  f.override({observedClaims: ['effect_scope_approved', ...requiredClaims]});
  assert.deepEqual((await f.resume()).claims, requiredClaims);
  const plain = await resumeFixture({boundary: 'effect_commit', target: effectScope,
    entries: effectEntries, kind: 'effect_set', evidenceClaims: ['effect_scope_approved']});
  assert.deepEqual(plain.writes[0].body.requirements, ['effect_scope_approved']);
  assert.deepEqual((await plain.resume()).claims, []);
});

test('one Effect Set approval admits current member tuples only', async () => {
  const f = await resumeFixture({boundary: 'effect_commit', target: effectScope,
    entries: effectEntries, kind: 'effect_set'});
  const second = {...effectScope, resource: 'second-member'};
  const first = await f.resume();
  assert.equal(first.action, 'dispatch');
  assert.equal((await f.resume({setApproval: first}, second)).action, 'dispatch');
  for (const approval of [undefined, {...first}, {...first, admission: {...first.admission, generation: 99}}]) {
    assert.equal((await f.resume({setApproval: approval}, second)).detail, 'ResolutionSubjectMismatch');
  }
  assert.equal((await f.resume({subjectCid: otherSubjectCid, setApproval: first}, second)).detail, 'ResolutionSubjectMismatch');
  const other = f.gate.withContext({...FIXTURE_CONTEXT});
  assert.equal((await other.resume('effect_commit', second,
    {subjectCid, resumption: f.resumed, setApproval: first})).detail, 'ResolutionSubjectMismatch');
  other.close();
});

test('immediate answers must supply exactly the Host-required claims',
  async () => {
    for (const [claims, action] of [
      [[], 'failure'],
      [['other-claim'], 'failure'],
      [['host-required-risk', 'other-claim'], 'failure'],
      [['host-required-risk'], 'dispatch'],
    ]) {
      const gate = await fixtureAuthorization(delegateEntries, {
        decide: permitWith({claims}),
        answeringAuthorities: ['reviewer'],
        requiredClaims: ['host-required-risk'],
      });
      const decision = await gate.authorize('acquisition', scope,
        {subjectCid});
      assert.equal(decision.action, action, JSON.stringify(claims));
      if (action === 'dispatch') {
        assert.deepEqual(decision.claims, ['host-required-risk']);
      } else {
        assert.equal(decision.reason, 'malformed_answer');
      }
    }
    const effect = await fixtureAuthorization(effectEntries, {
      decide: permitWith({claims: ['partial_application_accepted']}),
      answeringAuthorities: ['reviewer'],
      requiredClaims: ['partial_application_accepted'],
    });
    const committed = await effect.authorize('effect_commit', effectScope,
      {subjectCid});
    assert.equal(committed.action, 'dispatch');
    assert.deepEqual(committed.claims, ['partial_application_accepted']);
  });

test('an expired permission authorizes no new resumed work', async () => {
  const f = await resumeFixture();
  const admitted = await f.resume();
  assert.equal(admitted.action, 'dispatch');
  f.onEnter(() => {throw Object.assign(new Error('OriginalApprovalExpired'), {code: 'ApprovalExpired'});});
  assert.throws(() => admitted.admission.enter('same-send'), {code: 'ApprovalExpired'});
  assert.deepEqual(f.counts(), {pointReads: 1, entered: 1});
});
