import test from 'node:test';
import './workspace-binding.test.mjs';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {setTimeout as delay} from 'node:timers/promises';
import {admitAttachedRun, effectHttpOriginal, effectHttpReadLimits, snapshotClientRequest, snapshotCheckRequest, prepareClientHostRequest,
  checkpointLimits, checkpointCandidateLimits, originalHttpDeadline, resultDescriptionLimits, clientHostOperations, clientSourceFormats, isClientSubmitRejection,
  validCheckpointPage, validCheckOutcome,
  validCheckpointReview, validClientAdmission, validClientBody,
  validClientConnection, validClientProfile, validDeliveryAttemptLookup,
  validHeldRequest, validRequestCancellation, validRequestLookup, validResolveResults, validRunRef,
  resourceLimits, validResourceInspection, validResourceListing,
  validResourcePeek,
  validSubmitPreparationError,
  validSubmitReply, validWireRunExplanationViewShape,
  waitAfterHttpReadFollowUp, waitAfterHttpReadResponse} from './index.mjs';
import type {
  ClientHostOperation, WireConnection, WireDeliveryAttempt, WireDeliveryRecord, WireHostReleaseReceipt,
} from './index.js';
import {runExplanation, unprojectedRunExplanation, explanationLeakageVectors}
  from '../../scripts/fixtures/explanation-facts-vectors.mjs';

const connection = Object.freeze({mode: 'remote', owner: 'remote',
  consentRefs: [], runners: []});
const ref = Object.freeze({namespaceId: 'namespace-a',
  authorityScopeCid: `sha256:${'a'.repeat(64)}`,
  runDefinitionCid: `sha256:${'b'.repeat(64)}`});

test('the installed Effect ports borrow immutable response read limits', () => {
  const limits = effectHttpReadLimits();
  assert.deepEqual({...limits}, {response_read_quantum: 16_384, max_reads: 256});
  assert.equal(Reflect.set(limits, 'response_read_quantum', 1), false);
  assert.equal(Reflect.set(limits, 'max_reads', 1), false);
  assert.deepEqual({...effectHttpReadLimits()}, {response_read_quantum: 16_384, max_reads: 256});
});

test('the original Effect preparation returns only the live milliseconds', () => {
  const origin = 'https://owned-effect-fixture.invalid';
  const binding = effectHttpOriginal(origin, origin, '/effect', 'POST', 'EFFECT_TOKEN', 'fixture-site', '{}', 16, []);
  assert.ok(binding);
  const prepare = (expires: number, observed: number) => binding.prepareRequest(origin + '/effect',
    binding.credentialReference, 'POST', ['accept', 'content-type'], ['application/json', 'application/json'],
    '{}', expires, () => observed, () => undefined, code => {throw new Error(code);});
  assert.equal(prepare(100, 99).remaining, 1);
  assert.equal(prepare(Number.MAX_SAFE_INTEGER, 0).remaining, Number.MAX_SAFE_INTEGER);
  const expired = {message: 'InstalledEffectCredentialExpired'};
  assert.throws(() => prepare(100, 100), expired);
  assert.throws(() => prepare(100, 101), expired);
  assert.throws(() => prepare(Number.MAX_SAFE_INTEGER, -1), expired);
  assert.throws(() => prepare(Number.MAX_SAFE_INTEGER, Number.MIN_SAFE_INTEGER), expired);
  for (const invalid of [NaN, Infinity, 99.5, Number.MAX_SAFE_INTEGER + 1]) {
    assert.throws(() => prepare(100, invalid), expired);
    assert.throws(() => prepare(invalid, 99), expired);
  }
});

test('the original Effect exchange matches before observing and rechecks before using the secret', async () => {
  const origin = 'https://owned-effect-fixture.invalid';
  const binding = effectHttpOriginal(origin, origin, '/effect', 'POST', 'EFFECT_TOKEN', 'fixture-site', '{}', 16, []);
  assert.ok(binding);
  const observed: string[] = [];
  let now = 99;
  const prepare = (url: string) => binding.prepareRequest(url, 'EFFECT_TOKEN', 'POST',
    ['accept', 'content-type'], ['application/json', 'application/json'], '{}', 100,
    () => {observed.push('clock'); return now;},
    () => {observed.push('physical');}, code => {throw new Error(code);});
  assert.throws(() => prepare(origin + '/foreign'), {message: 'ForeignInstalledEffectTransport'});
  assert.equal(observed.length, 0);

  const original = prepare(origin + '/effect');
  assert.equal(original.remaining, 1);
  const maximum = () => {observed.push('header'); return 20;};
  const current = () => {observed.push('current');};
  const borrow = (reference: string, expiresAt: number) => {
    observed.push('secret');
    assert.equal(reference, 'EFFECT_TOKEN');
    assert.equal(expiresAt, 100);
    return Promise.resolve('fixture-token');
  };
  assert.deepEqual(await original.authorize(maximum, borrow, current), ['authorization', 'Bearer fixture-token']);
  assert.deepEqual(observed, ['physical', 'clock', 'secret', 'current', 'clock', 'header']);

  observed.length = 0;
  await assert.rejects(original.authorize(maximum, (reference, expiresAt) => {
    now = 100;
    return borrow(reference, expiresAt);
  }, current), {message: 'InstalledEffectCredentialExpired'});
  assert.deepEqual(observed, ['secret', 'current', 'clock']);
});

test('a SQL API read only starts abortable timers at its admitted wait boundaries', async () => {
  const controller = new AbortController();
  const scheduled: number[] = [];
  const wait = (duration: number) => {
    scheduled.push(duration);
    return delay(duration, undefined, {signal: controller.signal});
  };
  assert.equal(waitAfterHttpReadFollowUp(0, wait), null);
  assert.equal(waitAfterHttpReadResponse(202, 0, wait), null);
  assert.equal(waitAfterHttpReadResponse(200, 60_000, wait), null);
  assert.equal(waitAfterHttpReadResponse(429, 60_000, wait), null);
  assert.deepEqual(scheduled, []);

  const followUp = waitAfterHttpReadFollowUp(60_000, wait);
  const pending = waitAfterHttpReadResponse(202, 45_000, wait);
  controller.abort();
  assert.ok(followUp && pending);
  await Promise.all([assert.rejects(followUp, {name: 'AbortError'}),
    assert.rejects(pending, {name: 'AbortError'})]);
  assert.deepEqual(scheduled, [60_000, 45_000]);
});

test('wait wire ingress preserves the shared condition and revision bounds', () => {
  for (const selected of [connection, {...connection, mode: 'local', owner: 'local'}]) {
    const request = {connection: selected, ref, until: null, since: null};
    for (const until of [null, 'terminal', 'x'.repeat(128), '😀'.repeat(64)]) {
      for (const since of [null, 0, Number.MAX_SAFE_INTEGER]) {
        assert.ok(prepareClientHostRequest('wait', {...request, until, since}));
      }
    }
    for (const until of [undefined, {}, '', 'x'.repeat(129), '😀'.repeat(65), 'a\u001fb', 'a\u007fb']) {
      assert.equal(prepareClientHostRequest('wait', {...request, until}), undefined);
    }
    for (const since of [undefined, '1', -1, 0.5, NaN, Infinity, Number.MAX_SAFE_INTEGER + 1]) {
      assert.equal(prepareClientHostRequest('wait', {...request, since}), undefined);
    }
  }
});

test('attach wire admission distinguishes malformed and foreign replies', () => {
  const admission = {ref, revision: 1, durability: 'volatile'};
  assert.deepEqual(admitAttachedRun(admission, connection as WireConnection, ref),
    {kind: 'admitted', admission});
  assert.deepEqual(admitAttachedRun({...admission, revision: -1}, connection as WireConnection, ref),
    {kind: 'invalid'});
  for (const field of ['namespaceId', 'authorityScopeCid', 'runDefinitionCid'] as const) {
    const replacement = field === 'namespaceId' ? 'foreign' : `sha256:${'f'.repeat(64)}`;
    assert.deepEqual(admitAttachedRun({...admission, ref: {...ref, [field]: replacement}},
      connection as WireConnection, ref), {kind: 'foreign'});
  }
});

type NativeJSON = typeof JSON & {
  rawJSON(value: string): {readonly rawJSON: string};
  isRawJSON(value: unknown): boolean;
};

type Mutable<T> = {-readonly [K in keyof T]: T[K]};
type Mutation<T> = (value: T) => void;
type Reason = {code: string; [field: string]: unknown};
type CheckReasonFixture = Reason & {
  facts: Record<string, unknown>;
  location: {document_id: string; revision: string; [field: string]: unknown};
};
type CheckFixture = {
  reason_schema_cid: string;
  outcome_schema_cid: string;
  report: {
    scope: {kind: string};
    omissions?: {requirements: boolean};
    verdict: string;
    reasons: CheckReasonFixture[];
    requirements: CheckReasonFixture[];
    coverage: {limits: unknown[]; unresolved: unknown[]};
    inputs: {revision: string}[];
  };
};
type DeliveryFixture = {
  attempt: Mutable<WireDeliveryAttempt>;
  record: Mutable<WireDeliveryRecord>;
  hostReleaseReceipt: Mutable<WireHostReleaseReceipt>;
};

test('original execution profile stays closed across all existing submission wire variants', () => {
  const old = {epoch: {version: 'actql-submission-epoch/0.1', authorityScopeCid: ref.authorityScopeCid,
    epochNonce: 'c'.repeat(64), notBefore: 1800000000000, expiresAt: 1800000001000,
    authenticator: 'd'.repeat(64)}, nonce: 'original-profile'};
  const fresh = {...old, epoch: {...old.epoch, epochNonce: 'e'.repeat(64),
    notBefore: 1800000001000, expiresAt: 1800000002000}, nonce: 'fresh-profile'};
  const original = {connection, kind: 'program', input: {}, parameters: null};
  const intent = {...original, submissionRef: old, intentCid: `sha256:${'f'.repeat(64)}`,
    attemptRef: {operation: 'submit', attemptId: 'profile-attempt'}};
  for (const [operation, body] of [
    ['submit', {...original, requestId: 'original-profile'}],
    ['submit-intent', intent], ['submit-named-intent', {...intent, requestName: 'original-name'}],
    ['restart-intent', {...intent, submissionRef: fresh,
      unresolvedHistory: {submissionRef: old, acknowledgement: 'possible_prior_execution_and_effects'}}],
  ] as const) {
    assert.equal(validClientBody(operation, body), true);
    assert.equal(Object.hasOwn(prepareClientHostRequest(operation, body)!.body as object, 'executionProfile'), false);
    const selected = {...body, executionProfile: 'debug'};
    assert.equal(validClientBody(operation, selected), true);
    assert.equal((prepareClientHostRequest(operation, selected)!.body as {executionProfile: string}).executionProfile, 'debug');
    for (const value of [undefined, null, false, true, 1, '', 'normal', {}, []]) {
      assert.equal(validClientBody(operation, {...body, executionProfile: value}), false);
    }
  }
  assert.equal(validClientBody('plan', {...original, executionProfile: 'debug',
    maxWireBytes: 4096, maxNodes: 128, maxDepth: 16}), false);
});

test('registered Explanation read captures the original ref and rejects malformed bounds', () => {
  const request = {connection, ref, maxWireBytes: 65536, maxNodes: 10000, maxDepth: 64};
  assert.equal(clientHostOperations.includes('run-explanation'), true);
  assert.equal(validClientBody('run-explanation', request), true);
  const prepared = prepareClientHostRequest('run-explanation', request) as
    {body: {ref: typeof ref}; connection: WireConnection};
  assert.ok(prepared);
  assert.deepEqual(prepared.body.ref, ref);
  assert.notStrictEqual(prepared.body.ref, ref);
  assert.equal(Object.isFrozen(prepared.body.ref), true);
  for (const key of ['maxWireBytes', 'maxNodes', 'maxDepth']) {
    assert.equal(validClientBody('run-explanation', {...request, [key]: 0}), false);
    assert.equal(prepareClientHostRequest('run-explanation', {...request, [key]: 1.5}), undefined);
  }
  assert.equal(validClientBody('run-explanation', {...request, ref: {runDefinitionCid: ref.runDefinitionCid}}), false);
  assert.equal(validClientBody('run-explanation', {...request, capabilities: {explain: true}}), false);
  // Existing admitted Plan requests retain their independent surface.
  assert.ok(prepareClientHostRequest('run-plan', request));
});

test('standalone Explanation DTO stays closed without advertising an operation or disclosure authority', () => {
  assert.equal(validWireRunExplanationViewShape(runExplanation), true);
  assert.equal(validWireRunExplanationViewShape(unprojectedRunExplanation), true);
  assert.equal(validWireRunExplanationViewShape({...runExplanation, capabilities: {explain: true}}), false);
  assert.equal(validWireRunExplanationViewShape({...unprojectedRunExplanation,
    explanation: {state: 'not_projected', reason: 'budget_refused'}}), false);
  for (const {value} of explanationLeakageVectors) {
    assert.equal(validWireRunExplanationViewShape({...runExplanation,
      explanation: {state: 'projected', facts: value}}), false);
  }
});

test('Host request preparation observes the original check serializer once and owns its target', () => {
  const selected = {...connection, workspaceId:'workspace-A',
    consentRefs:['consent-A'], runners:[] as string[]};
  const input = {version:'actql/0.1', stages:[] as {caller: string}[]};
  const parameters = {value:{nested:[1]}};
  const body = {connection:selected, kind:'program', scope:'bound_input', input, parameters};
  let serializations = 0;
  Object.defineProperty(body, 'toJSON', {value() {
    serializations++;
    delete (selected as Partial<typeof selected>).workspaceId;
    return {...body, connection:{...selected, workspaceId:'workspace-B'}};
  }});
  const prepared = prepareClientHostRequest('check', body) as
    {body: typeof body; connection: WireConnection};
  assert.ok(prepared);
  assert.equal(serializations, 1);
  assert.equal(prepared.connection.workspaceId, 'workspace-A');
  assert.equal(prepared.body.connection, prepared.connection);
  input.stages.push({caller:'changed'});
  parameters.value.nested.push(2);
  selected.consentRefs.push('changed');
  selected.runners.push('changed');
  assert.deepEqual(prepared.body.input, {version:'actql/0.1', stages:[]});
  assert.deepEqual(prepared.body.parameters, {value:{nested:[1]}});
  assert.deepEqual(prepared.connection.consentRefs, ['consent-A']);
  assert.deepEqual(prepared.connection.runners, []);
  for (const value of [prepared.connection, prepared.connection.consentRefs,
    prepared.connection.runners]) assert.equal(Object.isFrozen(value), true);
});

test('Host request preparation validates check shape before and after serialization', () => {
  for (const extraBefore of [false, true]) {
    let serializations = 0;
    const body = {connection, kind:'text', scope:'bound_input',
      input:{text:'SELECT 1', format:'sql'}, parameters:null,
      ...(extraBefore ? {extra:true} : {})};
    Object.defineProperty(body, 'toJSON', {value() {
      serializations++;
      const {extra: _extra, ...wire} = body;
      return {...wire, ...(!extraBefore ? {extra:true} : {})};
    }});
    assert.equal(prepareClientHostRequest('check', body), undefined);
    assert.equal(serializations, extraBefore ? 0 : 1);
  }
  assert.equal(prepareClientHostRequest('check', {connection, kind:'program',
    scope:'template_only', input:{}, parameters:undefined}), undefined);
  assert.equal(prepareClientHostRequest('unknown-operation' as ClientHostOperation, {connection}), undefined);
});

test('Host request preparation refuses lossy check numbers at the shared boundary', () => {
  for (const value of [NaN, Infinity, -Infinity, -0]) {
    assert.equal(prepareClientHostRequest('check', {connection,
      kind:'program', scope:'bound_input', input:{}, parameters:{value}}), undefined);
  }
});

test('Host request preparation owns each submission request with its existing snapshot policy', () => {
  const epoch = {version:'actql-submission-epoch/0.1',
    authorityScopeCid:ref.authorityScopeCid, epochNonce:'c'.repeat(64),
    notBefore:1800000000000, expiresAt:1800000001000, authenticator:'d'.repeat(64)};
  for (const operation of ['submit-intent', 'submit-named-intent', 'restart-intent', 'lookup-submission'] as const) {
    const selected = {...connection, workspaceId:'workspace-A'};
    const submissionRef = {epoch:{...epoch}, nonce:'current-submission'};
    const attemptRef = {operation:'submit', attemptId:'original-submission-attempt'};
    const body = {connection:selected, submissionRef,
      ...(operation === 'submit-named-intent' ? {requestName: 'original-public-name'} : {}),
      ...(operation === 'lookup-submission' ? {} : {
        intentCid:`sha256:${'f'.repeat(64)}`, kind:'program', input:{}, parameters:{n:1}, attemptRef}),
      ...(operation === 'restart-intent' ? {unresolvedHistory:{
        acknowledgement:'possible_prior_execution_and_effects',
        submissionRef:{epoch:{...epoch, epochNonce:'e'.repeat(64),
          notBefore:1799999999000, expiresAt:1800000000000}, nonce:'prior-submission'}}} : {})};
    const expected = structuredClone(body);
    const prepared = prepareClientHostRequest(operation, body);
    assert.ok(prepared, operation);
    selected.workspaceId = 'workspace-B';
    submissionRef.nonce = 'changed';
    submissionRef.epoch.authenticator = '0'.repeat(64);
    attemptRef.attemptId = 'changed-attempt';
    attemptRef.operation = 'cancel';
    if (body.parameters) body.parameters.n = 2;
    if (body.unresolvedHistory) body.unresolvedHistory.submissionRef.nonce = 'changed-prior';
    assert.deepEqual(prepared.body, expected, operation);
    assert.deepEqual(prepared.connection, expected.connection, operation);
    if (operation !== 'lookup-submission') {
      for (const value of [NaN, Infinity, -Infinity, -0]) {
        assert.equal(prepareClientHostRequest(operation,
          {...expected, parameters:{value}}), undefined, operation);
      }
    }
  }
});

test('retained Host request facts reuse only the same immutable packet and operation', () => {
  const original = {connection, ref:{...ref} as Mutable<{namespaceId: string} & Omit<typeof ref, 'namespaceId'>>};
  const prepared = prepareClientHostRequest('attach', original, true) as
    {body: typeof original; connection: WireConnection};
  assert.ok(prepared);
  assert.notStrictEqual(prepared.body.ref, original.ref);
  assert.ok(Object.isFrozen(prepared.body));
  assert.ok(Object.isFrozen(prepared.body.ref));
  original.ref.namespaceId = 'changed-after-capture';
  assert.equal(prepared.body.ref.namespaceId, ref.namespaceId);
  // A new explicit wire admission is not a persistent/global validation cache.
  // Only the existing deferred ingress retains the original operation facts.
  assert.notStrictEqual(prepareClientHostRequest('attach', prepared.body), prepared);
  const copied = prepareClientHostRequest('attach', {...prepared.body}, true);
  assert.ok(copied);
  assert.notStrictEqual(copied, prepared);
  assert.notStrictEqual(copied.body, prepared.body);
  const otherOperation = prepareClientHostRequest('status', prepared.body, true);
  assert.ok(otherOperation);
  assert.notStrictEqual(otherOperation, prepared);
  assert.equal(prepareClientHostRequest('submit-intent', prepared.body, true), undefined);
});

test('check requests select an explicit input kind and scope without execution', () => {
  const input = {text: 'SELECT id FROM records WHERE amount >= @p',
    format: 'sql', parameterDeclarations: {p: {type: 'number'}}};
  const bound = {connection, kind: 'text', scope: 'bound_input', input, parameters: null};
  assert.equal(validClientBody('check', {...bound,
    parameters: {p: 1}}), true);
  assert.equal(validClientBody('check', {...bound,
    input: {text: 'SELECT id FROM records', format: 'aql-text'},
    parameters: null}), true);
  for (const invalid of [
    {input: {...input, format: 'json'}},
    {input: {...input, text: ''}},
    {input: {...input, parameterDeclarations: null}},
    {input: {...input, extra: true}},
    {parameters: []},
    {requestId: 'not-a-run'},
  ]) {
    assert.equal(validClientBody('check', {...bound, ...invalid}), false, JSON.stringify(invalid));
  }
  assert.equal(validClientBody('check', {connection, input}), false);
  for (const key of ['scope', 'kind', 'parameters']) {
    const missing = {...bound}; delete (missing as Partial<typeof missing>)[key as keyof typeof missing];
    assert.equal(validClientBody('check', missing), false, key);
  }
  for (const kind of ['text', 'program']) {
    const authored = kind === 'text' ? input : {version: 'actql/0.1', params: {'é/~': {type: 'number'}}, stages: []};
    const template = {connection, kind, scope: 'template_only', input: authored};
    assert.equal(validClientBody('check', template), true, kind);
    assert.equal(validClientBody('check', {...template, scope: 'bound_input', parameters: null}), true, kind);
    for (const parameters of [undefined, null, {}, {x: 1}]) {
      assert.equal(validClientBody('check', {...template, parameters}), false, 'template bindings presence');
    }
    for (const invalid of [{scope: 'auto'}, {kind: 'aql'}, {requestId: 'execution'}, {ref}]) {
      assert.equal(validClientBody('check', {...template, ...invalid}), false);
    }
  }
  for (const input of [null, [], 'program']) {
    assert.equal(validClientBody('check', {connection, kind: 'program', scope: 'template_only', input}), false);
  }
});

test('source format selection is explicit and bounded', () => {
  for (const format of clientSourceFormats) {
    assert.equal(validClientBody('submit', {connection,
      requestId: 'saved-format', kind: 'aql',
      input: {text: 'SELECT id FROM records', format},
      parameters: null}), true, format);
  }
  for (const format of ['auto', 'pipe', 'sql-v2', '']) {
    assert.equal(validClientBody('submit', {connection,
      requestId: 'saved-format', kind: 'aql',
      input: {text: 'SELECT id FROM records', format},
      parameters: null}), false, format);
  }
  const declared = {p: {type: 'number'}};
  for (const format of ['aql-text', 'sql']) {
    assert.equal(validClientBody('submit', {connection,
      requestId: 'saved-declarations', kind: 'aql',
      input: {text: 'SELECT @p FROM records', format,
        parameterDeclarations: declared}, parameters: {p: 1}}), true);
  }
  for (const format of ['json', 'yaml', 'aql-json', 'aql-yaml']) {
    assert.equal(validClientBody('submit', {connection,
      requestId: 'saved-declarations', kind: 'aql',
      input: {text: '{}', format, parameterDeclarations: declared},
      parameters: null}), false);
  }
  for (const parameterDeclarations of [null, [], 'p']) {
    assert.equal(validClientBody('submit', {connection,
      requestId: 'saved-declarations', kind: 'aql',
      input: {text: 'SELECT @p', format: 'sql', parameterDeclarations},
      parameters: null}), false);
  }
});

test('independent template scope admits only execution-value Requirements with complete coverage', () => {
  const fixture = JSON.parse(readFileSync(new URL('./fixtures/check-template.verified.json', import.meta.url), 'utf8'));
  assert.equal(validCheckOutcome(fixture), true);
  for (const change of [
    value => {value.report.scope.kind = 'bound_input';},
    value => {delete (value.report as Partial<typeof value.report>).scope;},
    value => {value.report.omissions = {requirements: true};},
    value => {value.report.coverage.limits = [{code: 'analysis_budget_exhausted'}];},
    value => {value.report.coverage.limits = [{code: 'implementation_limit'}];},
    value => {value.report.coverage.unresolved = [{boundary: 'source_resolution', reason: 'unresolved_protected'}];},
    value => {value.report.requirements[0].code = 'host_capacity_policy_required';},
    value => {value.outcome_schema_cid = 'sha256:c7e11c497b3d0ab58adc69c1ec04e4a44e6420aed7f0981e8e9741d2c3af8b5f';},
  ] satisfies Mutation<CheckFixture>[]) {
    const changed = structuredClone(fixture); change(changed);
    assert.equal(validCheckOutcome(changed), false, '[check-mutation:template-wire-scope]');
  }
});

test('submit preparation errors follow the public Host contract', () => {
  for (const code of ['ClientProgramInvalidInput',
    'ClientParametersInvalid', 'ClientParametersTooLarge',
    'ClientProgramUnsupported', 'ClientProgramAnalysisLimit', 'ClientProgramImplementationLimit', 'ClientProgramNeedsInputs',
    'ClientProgramRejected']) {
    assert.equal(validSubmitPreparationError({code}), true);
  }
  assert.equal(validSubmitPreparationError({code: 'ClientHostFailure'}),
    false);
  assert.equal(validSubmitPreparationError({code: 'ClientProgramRejected',
    diagnostics: []}), false);
});

test('technical delegation failure before Run creation is known non-admission',
  () => {
    assert.equal(isClientSubmitRejection('ACTQL_E_DELEGATION_UNAVAILABLE'),
      true);
    assert.equal(isClientSubmitRejection('ClientAdmissionJournalUnavailable'),
      false);
    assert.equal(isClientSubmitRejection('ClientHostFailure'), false);
  });

test('public wire rejects extra fields and unscoped or implicit movement', () => {
  assert.equal(validClientBody('connect', {connection, token: 'secret'}), false);
  assert.equal(validClientBody('connect', {connection: {...connection,
    movementPolicyRef: 'policy-a'}}), false);
  assert.equal(validClientBody('connect', {connection: {mode: 'hybrid',
    owner: 'cloud', consentRefs: [], runners: ['runner-a']}}), false);
  assert.equal(validClientBody('attach', {connection,
    ref: {...ref, authorityScopeCid: 'bad'}}), false);
  assert.equal(validClientBody('lookup-request', {connection,
    requestId: 'saved-a', intent: {changed: true}}), false);
  assert.equal(validClientBody('unknown' as ClientHostOperation, {connection}), false);
  for (const operation of ['constructor', 'toString', '__proto__']) {
    assert.equal(validClientBody(operation as ClientHostOperation, {connection}), false);
  }
  assert.equal(validRunRef({...ref, namespaceId: '😀'.repeat(130)}), false);
  assert.equal(validRunRef({tenantId: ref.namespaceId,
    authorityScopeCid: ref.authorityScopeCid,
    runDefinitionCid: ref.runDefinitionCid}), false);
  assert.equal(validRunRef({...ref, tenantId: ref.namespaceId}), false);
  assert.equal(validClientConnection({...connection, consentRefs: ['grant-a',
    'grant-a']}), false);
  assert.equal(validClientConnection({...connection, durability: undefined}),
    false);
});

test('Hybrid wire binds Cloud assistance to its selected Run owner', () => {
  const localOwned = {mode: 'hybrid', owner: 'local',
    consentRefs: ['grant-a'], runners: [],
    movementPolicyRef: 'movement-a',
    cloudConnectionRef: 'registered-cloud-a'};
  assert.equal(validClientBody('connect', {connection: localOwned}), true);
  assert.equal(validClientBody('connect', {connection: {...localOwned,
    cloudConnectionRef: undefined}}), false);
  assert.equal(validClientBody('connect', {connection: {...localOwned,
    cloudConnectionRef: 'new-cloud-b', consentRefs: []}}), true);
  const cloudOwned = {mode: 'hybrid', owner: 'cloud',
    consentRefs: ['runner-grant-a'], runners: ['runner-a'],
    movementPolicyRef: 'movement-a'};
  assert.equal(validClientBody('connect', {connection: cloudOwned}), true);
  assert.equal(validClientBody('connect', {connection: {...cloudOwned,
    cloudConnectionRef: 'registered-cloud-a'}}), false);
  assert.equal(validClientBody('connect', {connection: {...cloudOwned,
    runners: []}}), false);
  assert.equal(validClientBody('connect', {connection: {...connection,
    cloudConnectionRef: 'registered-cloud-a'}}), false);
});

test('Host profile and admission replies bind the selected connection', () => {
  const selected = {...connection, durability: 'durable'} satisfies WireConnection;
  const profile = {version: 'actql-client-host/0.1', mode: 'remote',
    owner: 'remote', durability: 'durable', scopeRef: 'scope-a',
    capabilities: ['aql-document'],
    limits: {maxReadWireBytes: 4096, maxRowWireBytes: 1024,
      maxRowRetainedValueBytes: 1024, maxRetainedValueBytes: 4096,
      maxRows: 10, maxBatchRows: 3,
      maxBatchRetainedValueBytes: 1024}};
  const admission = {ref, durability: 'durable', revision: 4};
  assert.equal(validClientProfile(profile, selected), true);
  assert.equal(validClientAdmission(admission, selected), true);
  assert.equal(validClientProfile({...profile, durability: 'volatile'},
    selected), false);
  assert.equal(validClientAdmission({...admission, durability: 'volatile'},
    selected), false);
  assert.equal(validClientProfile({...profile, owner: 'cloud'},
    selected), false);
  assert.equal(validClientProfile({...profile,
    limits: {...profile.limits, maxRows: 1.5}}, selected), false);
  assert.equal(validClientAdmission({...admission,
    ref: {...ref, namespaceId: ''}}, selected), false);
  assert.equal(validClientAdmission({...admission, revision: -1},
    selected), false);
});

test('request lookup retains found, absent and observation-unknown replies',
  () => {
    assert.equal(validRequestLookup({kind: 'found', requestId: 'request-a', ref,
      durability: 'volatile',
      lookupExpiresAt: '2026-09-24T00:00:00.000Z'}, 'request-a'), true);
    assert.equal(validRequestLookup({kind: 'not_found'}, 'request-a'), true);
    assert.equal(validRequestLookup({kind: 'unknown',
      reason: 'query_failed'}, 'request-a'), true);
    assert.equal(validRequestLookup({kind: 'found', requestId: 'request-b',
      ref, durability: 'volatile',
      lookupExpiresAt: '2026-09-24T00:00:00.000Z'}, 'request-a'), false);
    assert.equal(validRequestLookup({kind: 'found', ref,
      durability: 'volatile',
      lookupExpiresAt: '2026-09-24T00:00:00.000Z'}, 'request-a'), false);
    assert.equal(validRequestLookup({kind: 'found', requestId: 'request-a',
      ref: {...ref,
      runDefinitionCid: 'foreign'}, durability: 'durable',
    lookupExpiresAt: 'tomorrow'}, 'request-a'), false);
    assert.equal(validRequestLookup({kind: 'not_found', ref},
      'request-a'), false);
    assert.equal(validRequestLookup({kind: 'unknown', reason: ''},
      'request-a'), false);
  });

const delivery = JSON.parse(readFileSync(new URL(
  './fixtures/delivery-attempt.found.json', import.meta.url), 'utf8')) as DeliveryFixture;
const expectedDelivery = {attemptId: 'read-a',
  runDefinitionCid: ref.runDefinitionCid, resultName: 'answer'};

test('delivery lookup follows the published attempt, record and receipt shapes',
  () => {
    const protocol = JSON.parse(readFileSync(new URL(
      '../../spec/contracts/actql-protocol-schemas.json', import.meta.url),
    'utf8')).artifact_schemas;
    const publication = JSON.parse(readFileSync(new URL(
      '../../spec/contracts/actql-run-publication.json', import.meta.url),
    'utf8')).schemas;
    for (const [key, schema] of [
      ['attempt', publication.delivery_attempt],
      ['record', publication.delivery_record],
      ['hostReleaseReceipt', protocol.result_delivery_receipt],
    ] as [keyof DeliveryFixture, {required: string[]; properties: object}][]) {
      assert(schema.required.every(field =>
        Object.hasOwn(delivery[key], field)));
      assert(Object.keys(delivery[key]).every(field =>
        Object.hasOwn(schema.properties, field)));
    }
    assert.equal(validDeliveryAttemptLookup(delivery, expectedDelivery), true);
    assert.equal(validDeliveryAttemptLookup({kind: 'not_found'},
      expectedDelivery), true);
    assert.equal(validDeliveryAttemptLookup({kind: 'found',
      attempt: delivery.attempt, record: null, hostReleaseReceipt: null},
    expectedDelivery), true);
  });

test('delivery lookup rejects foreign identity and contradictory receipts', () => {
  const changed = (update: Mutation<DeliveryFixture>) => {
    const answer = structuredClone(delivery);
    update(answer);
    return validDeliveryAttemptLookup(answer, expectedDelivery);
  };
  for (const update of [
    answer => { answer.attempt.attempt_id = 'OTHER'; },
    answer => { answer.attempt.run_definition_cid = `sha256:${'9'.repeat(64)}`; },
    answer => { answer.attempt.result_name = 'foreign'; },
    answer => { answer.record.delivery_attempt_cid = `sha256:${'9'.repeat(64)}`; },
    answer => { answer.hostReleaseReceipt.result_name = 'foreign'; },
    answer => { answer.hostReleaseReceipt.serialization_contract_cid =
      `sha256:${'9'.repeat(64)}`; },
    answer => { answer.hostReleaseReceipt.result_artifact_cid =
      `sha256:${'9'.repeat(64)}`; },
    answer => { (answer as {hostReleaseReceipt: unknown}).hostReleaseReceipt = {}; },
    answer => { (answer as {record: unknown}).record = {}; },
    answer => { (answer as {hostReleaseReceipt: unknown}).hostReleaseReceipt = null; },
    answer => { (answer as {record: unknown}).record = null; },
    answer => { (answer.record as {state: unknown}).state = 'failed'; },
    answer => { answer.record.confirmed_byte_count++; },
    answer => { (answer.record as {exposure: unknown}).exposure = 'unknown_additional'; },
    answer => { answer.record.sequence = 1; },
  ] satisfies Mutation<DeliveryFixture>[]) assert.equal(changed(update), false);
});

const checkpointCid = `sha256:${'c'.repeat(64)}`;
const held = Object.freeze({kind: 'held', requestId: 'saved-a',
  prepareAttemptId: 'prepare-a', state: 'waiting_checkpoint',
  durability: 'durable', lookupExpiresAt: '2026-10-03T00:00:00.000Z',
  checkpoint: {checkpointId: 'prepare-a-preparation', checkpointCid,
    kind: 'run_scope', expiresAt: '2026-09-27T00:00:00.000Z'}});
const summary = Object.freeze({checkpointId: 'prepare-a-preparation',
  checkpointCid, kind: 'run_scope', phase: 'preflight',
  subject: {kind: 'prepare_attempt', prepareAttemptId: 'prepare-a',
    requestId: 'saved-a'},
  requiredArtifact: {type: 'prepared_invocation',
    cid: `sha256:${'d'.repeat(64)}`},
  reviewProjectionCid: `sha256:${'e'.repeat(64)}`,
  requirements: ['invocation_scope_approved'],
  createdAt: '2026-09-26T00:00:00.000Z',
  expiresAt: '2026-09-27T00:00:00.000Z', humanSummary: 'Run on site-a'});

test('exact pending checkpoint lookup keeps the original ID and closed single-result response', async () => {
  const {validCheckpointLookup} = await import('./index.mjs');
  const body = {connection, after: '', limit: 1, checkpointId: summary.checkpointId};
  assert.equal(validClientBody('checkpoints', body), true);
  for (const checkpointId of [null, false, 1, '', 'x'.repeat(257), 'bad\n', '\ud800']) {
    assert.equal(validClientBody('checkpoints', {...body, checkpointId}), false);
  }
  assert.equal(validCheckpointLookup({items: [summary]}, summary.checkpointId), true);
  assert.equal(validCheckpointLookup({items: []}, summary.checkpointId), true);
  assert.equal(validCheckpointLookup({items: [summary]}, 'foreign'), false);
  assert.equal(validCheckpointLookup({items: [summary], next: 'cursor'}, summary.checkpointId), false);
  assert.equal(validCheckpointLookup({items: [summary, summary]}, summary.checkpointId), false);
  assert.equal(validCheckpointLookup({items: [], unknown: true}, summary.checkpointId), false);
  assert.equal(validCheckpointLookup({items: []}, null as unknown as string), false);
});

test('a held request is a typed reply, distinct from a Run admission', () => {
  assert.equal(validHeldRequest(held, 'saved-a'), true);
  assert.equal(validHeldRequest(held, 'saved-b'), false);
  assert.equal(validSubmitReply(held, connection, 'saved-a'), true);
  assert.equal(validRequestLookup(held, 'saved-a'), true);
  // Waiting always names its Checkpoint; an ended request says why and
  // names no fictitious Run.
  const {checkpoint, ...unnamed} = held;
  assert.equal(validHeldRequest(unnamed, 'saved-a'), false);
  assert.equal(validHeldRequest({...unnamed, state: 'resuming'}, 'saved-a'),
    true);
  assert.equal(validHeldRequest({...unnamed, state: 'ended'}, 'saved-a'),
    false);
  assert.equal(validHeldRequest({...unnamed, state: 'ended',
    endReason: 'rejected'}, 'saved-a'), true);
  assert.equal(validHeldRequest({...held, ref}, 'saved-a'), false);
  assert.equal(validHeldRequest({...held, durability: 'volatile'},
    'saved-a'), false);
});

test('generated HTTP deadlines and SDK limits retain their original boundaries', () => {
  assert.deepEqual({...originalHttpDeadline(100, 109, 10, true)}, {remaining: 9, keyed: true});
  assert.deepEqual({...originalHttpDeadline(100, 110, 10, true)}, {remaining: 10, keyed: false});
  assert.deepEqual({...originalHttpDeadline(100, 111, 10, true)}, {remaining: 10, keyed: false});
  assert.deepEqual(checkpointCandidateLimits, {maxWireBytes: 16384, maxNodes: 16384, maxDepth: 64});
  for (const field of Object.keys(resultDescriptionLimits) as (keyof typeof resultDescriptionLimits)[]) {
    const body = {connection, ref, resultName: 'answer', attemptId: 'observed', format: 'json', ...resultDescriptionLimits};
    assert.equal(validClientBody('result-describe', body), true);
    assert.equal(validClientBody('result-describe', {...body, [field]: body[field] + 1}), false);
  }
});

test('Checkpoint operations carry bounded, exact request shapes', () => {
  const page = {connection, after: 'x'.repeat(512), limit: 100};
  assert.equal(validClientBody('checkpoints', page), true);
  assert.equal(validClientBody('checkpoints', {...page, after: page.after + 'x'}), false);
  assert.equal(validClientBody('checkpoint-review', {connection, checkpointCid, maxBytes: 1048576}), true);
  assert.equal(validCheckpointPage({items: [], next: page.after}, 100), true);
  assert.equal(validCheckpointPage({items: [], next: page.after + 'x'}, 100), false);
  assert.equal(validClientBody('checkpoints', {connection, after: '',
    limit: 10}), true);
  assert.equal(validClientBody('checkpoints', {connection, after: 'x|y',
    limit: checkpointLimits.maxPageItems + 1}), false);
  assert.equal(validClientBody('checkpoints', {connection, limit: 10}),
    false);
  assert.equal(validClientBody('checkpoint-review', {connection,
    checkpointCid, maxBytes: 4096}), true);
  assert.equal(validClientBody('checkpoint-review', {connection,
    checkpointCid: 'cp-1', maxBytes: 4096}), false);
  assert.equal(validClientBody('checkpoint-review', {connection,
    checkpointCid, maxBytes: checkpointLimits.maxReviewBytes + 1}), false);
  const item = {checkpointCid, resolutionWire: '{}',
    approvalEvidenceWire: ''};
  assert.equal(validClientBody('resolve', {connection, items: [item]}),
    true);
  assert.equal(validClientBody('resolve', {connection, items: Array.from(
    {length: 16}, (_, index) => ({...item,
      checkpointCid: `sha256:${index.toString(16).padStart(64, '0')}`}))}), true);
  assert.equal(validClientBody('resolve', {connection, items: []}), false);
  assert.equal(validClientBody('resolve', {connection,
    items: [item, item]}), false);
  // A signing key or credential has no place in an answer item.
  assert.equal(validClientBody('resolve', {connection,
    items: [{...item, privateKey: 'x'}]}), false);
  assert.equal(validClientBody('resolve', {connection, items: Array.from(
    {length: checkpointLimits.maxResolveItems + 1}, (_, index) => ({...item,
      checkpointCid: `sha256:${index.toString(16).padStart(64, '0')}`}))}),
  false);
});

test('Checkpoint replies bind page bounds, exact review bytes and each item',
  () => {
    assert.equal(validCheckpointPage({items: [summary]}, 1), true);
    assert.equal(validCheckpointPage({items: [summary], next: 'a|b'}, 1),
      true);
    assert.equal(validCheckpointPage({items: [summary, summary]}, 2), false);
    assert.equal(validCheckpointPage({items: [summary]}, 0), false);
    assert.equal(validCheckpointPage({items: [{...summary,
      review: 'private'}]}, 1), false);
    const review = {kind: 'review', checkpointCid,
      artifactCid: `sha256:${'e'.repeat(64)}`, byteLength: 5,
      contentBase64: Buffer.from('hello').toString('base64')};
    assert.equal(validCheckpointReview(review, {checkpointCid,
      maxBytes: 5}), true);
    assert.equal(validCheckpointReview(review, {checkpointCid,
      maxBytes: 4}), false);
    assert.equal(validCheckpointReview({...review, byteLength: 6},
      {checkpointCid, maxBytes: 8}), false);
    assert.equal(validCheckpointReview(review, {checkpointCid:
      `sha256:${'f'.repeat(64)}`, maxBytes: 8}), false);
    const items = [{checkpointCid}, {checkpointCid:
      `sha256:${'f'.repeat(64)}`}];
    assert.equal(validResolveResults({results: [
      {checkpointCid, status: 'committed', decision: 'approved',
        resolutionCid: `sha256:${'1'.repeat(64)}`},
      {checkpointCid: items[1].checkpointCid, status: 'conflicting',
        reason: 'CheckpointResolutionConflict'},
    ]}, items), true);
    assert.equal(validResolveResults({results: [
      {checkpointCid, status: 'committed', decision: 'approved'},
      {checkpointCid: items[1].checkpointCid, status: 'invalid',
        reason: 'x'}]}, items), false);
    assert.equal(validResolveResults({results: [
      {checkpointCid: items[1].checkpointCid, status: 'invalid', reason: 'x'},
      {checkpointCid, status: 'invalid', reason: 'x'}]}, items), false);
    assert.equal(validResolveResults({results: []}, items), false);
  });

test('a request cancellation names its request and, with a Run, that Run', () => {
  assert.equal(validClientBody('cancel-request', {connection,
    requestId: 'saved-a'}), true);
  assert.equal(validClientBody('cancel-request', {connection,
    requestId: 'saved-a', ref}), false);
  assert.equal(validRequestCancellation({requestId: 'saved-a',
    kind: 'accepted'}, 'saved-a'), true);
  assert.equal(validRequestCancellation({requestId: 'saved-a',
    kind: 'accepted', ref, revision: 2}, 'saved-a'), true);
  assert.equal(validRequestCancellation({requestId: 'saved-b',
    kind: 'accepted'}, 'saved-a'), false);
  // A Run reference comes with its revision, and only known kinds.
  assert.equal(validRequestCancellation({requestId: 'saved-a',
    kind: 'accepted', ref}, 'saved-a'), false);
  assert.equal(validRequestCancellation({requestId: 'saved-a',
    kind: 'not_found'}, 'saved-a'), false);
});

test('Resource discovery requests and replies stay within their bounds', () => {
  const at = {resourceConnection: 'salesforce:00D000000000001EAA'};
  assert.equal(validClientBody('resources', {connection, ...at, query: '',
    limit: 10}), true);
  assert.equal(validClientBody('resources', {connection, ...at, query: 'a',
    limit: resourceLimits.maxListItems + 1}), false);
  assert.equal(validClientBody('resources', {connection, ...at,
    query: 'a\u0000', limit: 1}), false);
  assert.equal(validClientBody('resource-inspect', {connection, ...at,
    resource: 'Account', maxBytes: 1024}), true);
  const peek = {connection, ...at, resource: 'Account', fields: ['Id', 'Name'],
    maxRows: 2, maxBytes: 4096};
  assert.equal(validClientBody('resource-peek', peek), true);
  for (const change of [{fields: []}, {fields: ['Id', 'Id']},
    {maxRows: resourceLimits.maxPeekRows + 1}, {maxBytes: 0}]) {
    assert.equal(validClientBody('resource-peek', {...peek, ...change}), false);
  }
  const cid = `sha256:${'c'.repeat(64)}`;
  const listing = {...at, observationCid: cid,
    resources: [{name: 'Account', outcome: 'described'}],
    snapshotComplete: true, snapshotTruncated: false, resultTruncated: false};
  assert.equal(validResourceListing(listing, {...at, limit: 1}), true);
  assert.equal(validResourceListing({...listing, resources: [
    listing.resources[0], listing.resources[0]]}, {...at, limit: 5}), false);
  assert.equal(validResourceListing(listing, {resourceConnection: 'other',
    limit: 1}), false);
  const expected = {...at, resource: 'Account', maxBytes: 64};
  assert.equal(validResourceInspection({...at, resource: 'Account',
    observationCid: cid, status: 'ready', summaryJson: '{"fields":[]}'},
  expected), true);
  assert.equal(validResourceInspection({...at, resource: 'Account',
    observationCid: cid, status: 'catalog_required', reason: 'not_visible'},
  expected), true);
  assert.equal(validResourceInspection({...at, resource: 'Account',
    observationCid: cid, status: 'ready', reason: 'not_visible',
    summaryJson: '{}'}, expected), false);
  assert.equal(validResourceInspection({...at, resource: 'Account',
    observationCid: cid, status: 'ready',
    summaryJson: JSON.stringify({x: 'y'.repeat(64)})}, expected), false);
  const peekExpected = {...at, resource: 'Account', fields: ['Id', 'Name'],
    maxRows: 2, maxBytes: 4096};
  const reply = {...at, resource: 'Account', observationCid: cid,
    fields: ['Id', 'Name'], limited: true,
    rowsJson: JSON.stringify([{Id: '1', Name: 'a'}, {Id: '2', Name: null}])};
  assert.equal(validResourcePeek(reply, peekExpected), true);
  for (const change of [
    {limited: false},
    {rowsJson: JSON.stringify([{Id: '1'}])},
    {rowsJson: JSON.stringify([{Id: '1', Name: {nested: true}}])},
    {rowsJson: JSON.stringify([{Id: '1', Name: 'a'}, {Id: '2', Name: 'b'},
      {Id: '3', Name: 'c'}])},
    {fields: ['Name', 'Id']},
  ]) {
    assert.equal(validResourcePeek({...reply, ...change}, peekExpected),
      false, JSON.stringify(change));
  }
});

test('independent default mismatch fixture binds closed facts to the declaration revision', () => {
  const original = JSON.parse(readFileSync(new URL(
    './fixtures/check-default-type.invalid.json', import.meta.url), 'utf8'));
  assert.equal(validCheckOutcome(original), true);
  for (const update of [
    answer => { answer.report.reasons[0].location.document_id = 'parameters'; },
    answer => { answer.report.reasons[0].location.revision = `rev:${'6'.repeat(64)}`; },
    answer => { delete answer.report.reasons[0].facts.actual_type; },
    answer => { answer.report.reasons[0].facts.value = 'private-default'; },
    answer => { answer.report.verdict = 'verified'; },
    answer => { answer.reason_schema_cid = 'sha256:6c1c1eb6f5d8ac67e831f7c49ef8b2defe598c951ef542b12360e1356037ce76'; },
  ] satisfies Mutation<CheckFixture>[]) {
    const changed = structuredClone(original); update(changed);
    assert.equal(validCheckOutcome(changed), false);
  }
});


test('independent unused Parameter fixture requires closed facts and original declaration custody', () => {
  const original = JSON.parse(readFileSync(new URL(
    './fixtures/check-unused-parameter.invalid.json', import.meta.url), 'utf8'));
  assert.equal(validCheckOutcome(original), true);
  const unlocated = structuredClone(original); delete unlocated.report.reasons[0].location;
  assert.equal(validCheckOutcome(unlocated), true);
  for (const update of [
    answer => { delete (answer.report.reasons[0] as Partial<CheckReasonFixture>).facts; },
    answer => { answer.report.reasons[0].facts.value = 'private-default'; },
    answer => { answer.report.reasons[0].facts.expected_type = 'number'; },
    answer => { answer.report.reasons[0].facts.constraint = 'numeric'; },
    answer => { answer.report.reasons[0].location.document_id = 'parameters'; },
    answer => { answer.report.reasons[0].location = {kind: 'text', document_id: 'source',
      revision: `rev:${'5'.repeat(64)}`, start_byte: 0, end_byte: 1, precision: 'exact'}; },
    answer => { answer.report.reasons[0].location.revision = `rev:${'5'.repeat(64)}`; },
    answer => { answer.report.verdict = 'verified'; },
    answer => { answer.reason_schema_cid = 'sha256:ceb2a05aa8eee7b8c62fc9e734d5488e1c3b9ddd4fc57bbbd1b419cb2bb88261'; },
  ] satisfies Mutation<CheckFixture>[]) {
    const changed = structuredClone(original); update(changed);
    assert.equal(validCheckOutcome(changed), false);
  }
});

test('independent known reasons retain their original input domains', () => {
  // Authored independently: SELECT; {minimum: {type: 'number'}};
  // {minimum: 'wrong'}. Revisions are literal opaque fixture identities.
  const fixture = JSON.parse(readFileSync(new URL(
    './fixtures/check-location-domains.json', import.meta.url), 'utf8'));
  for (const {reason, allowedDocuments} of fixture.cases) {
    const requirement = reason.code === 'parameter_value_required';
    const report = {context_ref: 'ctx:independent-location-domain',
      scope: {kind: 'bound_input'}, inputs: fixture.inputs,
      verdict: requirement ? 'undetermined' : 'invalid',
      runnable: {verdict: 'no', reasons: requirement
        ? [{code: 'bound_values_missing'}, {code: 'parameter_value_required'}] : [{code: reason.code}]},
      reasons: requirement ? [] : [reason], requirements: requirement ? [reason] : [],
      coverage: {limits: requirement ? [{code: 'bound_values_missing'}] : [], unresolved: []}};
    const outcome = (report: unknown) => ({version: 'actql-check-outcome/0.1',
      reason_schema_cid: fixture.reason_schema_cid, outcome_schema_cid: fixture.outcome_schema_cid, outcome: 'completed', report});
    assert.equal(validCheckOutcome(outcome(report)), true, 'Unavailable positions remain optional.');
    for (const document of fixture.inputs) {
      const location = {kind: document.kind, document_id: document.document_id,
        revision: document.revision, ...(document.kind === 'text'
          ? {start_byte: 6, end_byte: 6, precision: 'exact'} : {pointer: '/minimum'})};
      const located = {...reason, location};
      const locatedReport = {...report, reasons: requirement ? [] : [located],
        requirements: requirement ? [located] : []};
      const expected = allowedDocuments.includes(document.document_id);
      const complete = outcome(locatedReport);
      const partial = {version: complete.version, reason_schema_cid: complete.reason_schema_cid, outcome_schema_cid: complete.outcome_schema_cid,
        outcome: 'failed', correlation_ref: 'corr:fixture', problem: {code: 'check_internal'}, partial_report: locatedReport};
      assert.equal(validCheckOutcome(complete), expected,
        `${reason.code}: ${document.document_id} completed`);
      assert.equal(validCheckOutcome(partial), expected,
        `${reason.code}: ${document.document_id} partial`);
    }
  }
});

test('independent frame reasons reject malformed facts and foreign locations', () => {
  const reason = JSON.parse(readFileSync(new URL('./fixtures/check-frame-reason.json', import.meta.url), 'utf8'));
  const original = JSON.parse(readFileSync(new URL('./fixtures/check-outcome-pins.verified.json', import.meta.url), 'utf8'));
  const outcome = (value: Reason) => ({...original, report: {...original.report, verdict: 'invalid',
    runnable: {verdict: 'no', reasons: [{code: value.code}]}, reasons: [value]}});
  assert.equal(validCheckOutcome(outcome(reason)), true);
  for (const invalid of [
    {code: reason.code}, {...reason, facts: {}},
    {...reason, facts: {issue: 'reversed_preceding'}},
    {...reason, facts: {issue: 'invalid_bounds', requirement_index: 0}},
    {...reason, facts: {issue: 'expected_boolean'}},
    {...reason, location: {kind: 'structured', document_id: 'parameters',
      revision: original.report.inputs[0].revision, pointer: ''}},
    {code: 'future_frame_reason', facts: reason.facts},
  ]) assert.equal(validCheckOutcome(outcome(invalid)), false);
  assert.equal(validCheckOutcome(outcome({code: 'future_frame_reason'})), true);
});

test('independent check envelopes require outcome identity and safe Problem correlation', () => {
  for (const name of ['check-reporting-failure.json', 'check-outcome-pins.verified.json']) {
    const original = JSON.parse(readFileSync(new URL(`./fixtures/${name}`, import.meta.url), 'utf8'));
    assert.equal(validCheckOutcome(original), true);
    for (const change of [
      value => { delete (value as Partial<typeof value>).outcome_schema_cid; },
      value => { value.outcome_schema_cid = 'sha256:' + '0'.repeat(64); },
      value => { value.outcome_schema_cid = value.reason_schema_cid; },
      value => { value.outcome_schema_cid = 'sha256:3022a1bfadaab076c2fb116ccdca5de59451dd349fb6df6cc3adcd7905675cb0'; },
    ] satisfies Mutation<Pick<CheckFixture, 'reason_schema_cid' | 'outcome_schema_cid'>>[]) {
      const changed = structuredClone(original); change(changed);
      assert.equal(validCheckOutcome(changed), false);
    }
    if (original.outcome === 'failed') {
      for (const correlation of [undefined, '', 'a'.repeat(129), 'private value\n']) {
        const changed = {...original, correlation_ref: correlation};
        if (correlation === undefined) delete changed.correlation_ref;
        assert.equal(validCheckOutcome(changed), false);
      }
      assert.equal(validCheckOutcome({...original, report: {verdict: 'verified'}}), false);
    } else {
      assert.equal(validCheckOutcome({...original, correlation_ref: 'corr:unrelated'}), false);
    }
  }
});

test('independent operation parameter reasons retain closed domains and input locations', () => {
  const reasons = JSON.parse(readFileSync(new URL('./fixtures/check-operation-parameter-reasons.json', import.meta.url), 'utf8'));
  const original = JSON.parse(readFileSync(new URL('./fixtures/check-outcome-pins.verified.json', import.meta.url), 'utf8'));
  const outcome = (reason: Reason) => ({...original, report: {...original.report, verdict: 'invalid',
    runnable: {verdict: 'no', reasons: [{code: reason.code}]}, reasons: [reason]}});
  for (const reason of reasons) {
    assert.equal(validCheckOutcome(outcome(reason)), true);
    for (const invalid of [{code: reason.code}, {...reason, facts: {}},
      {...reason, facts: {...reason.facts, domain: 'private_provider_domain'}},
      {...reason, facts: {...reason.facts, value: 0}},
      {...reason, facts: {...reason.facts, requirement_index: 0}},
      {code: 'parameter_undeclared', facts: reason.facts},
      {code: 'future_operation_parameter', facts: reason.facts},
      {...reason, location: {kind: 'text', document_id: 'source',
        revision: original.report.inputs[0].revision, start_byte: 0, end_byte: 1, precision: 'exact'}}]) {
      assert.equal(validCheckOutcome(outcome(invalid)), false);
    }
  }
  assert.equal(validCheckOutcome(outcome({code: 'future_operation_parameter'})), true);
  for (const prior of [
    {reason_schema_cid: 'sha256:15d4d9b93f6e22c50256271ba09d09ba5da6a2a7105e118af2ad224a0591feac'},
    {outcome_schema_cid: 'sha256:506730273187b8d1bb3b7a5bd1a446eaffe3007da615c637bd461743e4e0a1b6'},
  ]) assert.equal(validCheckOutcome({...outcome(reasons[0]), ...prior}), false);
});

test('independent expression type reasons reject values and foreign fact families', () => {
  const reasons = JSON.parse(readFileSync(new URL('./fixtures/check-expression-types.json', import.meta.url), 'utf8'));
  const original = JSON.parse(readFileSync(new URL('./fixtures/check-outcome-pins.verified.json', import.meta.url), 'utf8'));
  const outcome = (reason: Reason) => ({...original, report: {...original.report, verdict: 'invalid',
    runnable: {verdict: 'no', reasons: [{code: reason.code}]}, reasons: [reason]}});
  for (const reason of reasons) {
    assert.equal(validCheckOutcome(outcome(reason)), true);
    for (const facts of [undefined, {}, {expected_type: 'private_field'},
      {expected_type: 'array'}, {...reason.facts, parameter: 'private_parameter'},
      {...reason.facts, actual_value: 'private-value'}, {...reason.facts, actual_type: 'string'}]) {
      assert.equal(validCheckOutcome(outcome({...reason, facts})), false);
    }
    assert.equal(validCheckOutcome(outcome({code: 'parameter_value_required', facts: reason.facts})), false);
    assert.equal(validCheckOutcome(outcome({code: 'future_expression_type', facts: reason.facts})), false);
    assert.equal(validCheckOutcome(outcome({...reason, location: {kind: 'structured', document_id: 'source',
      revision: original.report.inputs[0].revision, pointer: '/stages/0/steps/0'}})), false);
    assert.equal(validCheckOutcome(outcome({...reason, location: {kind: 'text', document_id: 'parameters',
      revision: original.report.inputs[0].revision, start_byte: 0, end_byte: 1, precision: 'exact'}})), false);
  }
  assert.equal(validCheckOutcome(outcome({code: 'future_expression_type'})), true);
  for (const prior of [
    {reason_schema_cid: 'sha256:3204b8f2edb377120d3139f380fc3c49541ff34b7117430de4ed52e0f826025f'},
    {outcome_schema_cid: 'sha256:e82160288635a2047646ae956dbba116224b1c64b03231b6c4245d43a6cecc5c'},
  ]) assert.equal(validCheckOutcome({...outcome(reasons[0]), ...prior}), false);
});

for (const snapshot of [snapshotClientRequest, snapshotCheckRequest]) {
  test(`${snapshot.name} refuses lossy numbers and detaches without normalization`, () => {
    for (const value of [NaN, Infinity, -Infinity, -0, new Number(NaN),
      new Number(-0), {toJSON: () => Infinity}, {toJSON: () => -0},
      Object.assign(new Number(1), {valueOf: () => NaN}),
      Object.assign(new Number(1), {[Symbol.toPrimitive]: () => -0})]) {
      assert.throws(() => snapshot({parameters: {x: {nested: [value]}}}),
        {name: 'TypeError', message: snapshot === snapshotClientRequest
          ? 'UnrepresentableClientNumber' : 'UnrepresentableCheckNumber'});
    }
    let coerced = 0;
    const number = Object.assign(new Number(1), {valueOf: () => {coerced++; return 3.5;}});
    assert.deepEqual(snapshot({parameters: {x: number}}), {parameters: {x: 3.5}});
    assert.equal(coerced, 1);
    const input = {input: {text: '/*😀*/\r\nSELECT @x AS n', format: 'sql'},
      parameters: {'e\u0301/~': [0, null, 1.25, -2, Number.MAX_VALUE, Number.MIN_VALUE]}};
    const copy = snapshot(input);
    assert.deepEqual(copy, input);
    input.parameters['e\u0301/~'][0] = 9;
    assert.equal(copy.parameters['e\u0301/~'][0], 0);
    type Nested = string | Nested[];
    let nested: Nested = 'leaf';
    for (let i = 0; i < 70; i++) nested = [nested];
    assert.deepEqual(snapshot({parameters: {x: nested}}), {parameters: {x: nested}});
  });
}

test('independent binding JSON reasons require owned documents and closed parser facts', () => {
  const fixture = JSON.parse(readFileSync(new URL('./fixtures/check-binding-json-reasons.json', import.meta.url), 'utf8'));
  const source = {document_id: 'source', kind: 'text', revision: 'rev:' + '1'.repeat(64), byte_length: 8};
  const revision = 'rev:' + '2'.repeat(64);
  const outcome = (document: string, reason: Reason) => ({version: 'actql-check-outcome/0.1',
    reason_schema_cid: fixture.reason_schema_cid, outcome_schema_cid: fixture.outcome_schema_cid,
    outcome: 'completed', report: {context_ref: 'ctx:independent-json-reasons',
      scope: {kind: 'bound_input'}, verdict: 'invalid',
      runnable: {verdict: 'no', reasons: [{code: reason.code}]},
      inputs: [source, ...fixture.documents.map((document_id: string) =>
        ({document_id, kind: 'structured', revision, byte_length: 2}))],
      reasons: [reason], requirements: [], coverage: {limits: [], unresolved: []}}});
  for (const document of fixture.documents) {
    for (const issue of fixture.issues) {
      const reason = {code: 'binding_json_invalid', facts: {document, issue},
        location: {kind: 'structured', document_id: document, revision, pointer: ''}};
      assert.equal(validCheckOutcome(outcome(document, reason)), true);
      for (const invalid of [
        {code: reason.code}, {...reason, facts: {issue}}, {...reason, facts: {document}},
        {...reason, facts: {document: 'source', issue}},
        {...reason, facts: {document, issue: 'depth_limit'}},
        {...reason, facts: {document, issue, key: 'private-key'}},
        {...reason, facts: {document, issue: 'future_json_issue'}},
        {...reason, location: {...reason.location, document_id: document === 'parameters' ? 'parameter_declarations' : 'parameters'}},
        {code: 'future_json_reason', facts: reason.facts},
      ]) assert.equal(validCheckOutcome(outcome(document, invalid)), false,
        '[check-mutation:json-facts-schema]');
      assert.equal(validCheckOutcome(outcome(document, {code: 'future_json_reason'})), true);
    }
  }
});


test('Requirement omissions are closed, non-verifying and reject preceding outcome pins', () => {
  const fixture = JSON.parse(readFileSync(new URL('./fixtures/check-requirement-omissions.invalid.json', import.meta.url), 'utf8'));
  assert.equal(validCheckOutcome(fixture), true);
  for (const omissions of [{requirements: false}, {requirements: true, count: 512}, {requirements: true, reasons: true}]) {
    assert.equal(validCheckOutcome({...fixture, report: {...fixture.report, omissions}}), false);
  }
  assert.equal(validCheckOutcome({...fixture, report: {...fixture.report, verdict: 'verified', reasons: [],
    coverage: {limits: [], unresolved: []}}}), false);
  assert.equal(validCheckOutcome({...fixture, outcome_schema_cid:
    'sha256:218426e9d9a86ff7993dc0fac4c5bf92640b913e375588b4cbc2908441afdb4c'}), false,
  '[check-mutation:omissions-old-pin]');
});

test('known Requirement admission conditions reject malformed numeric and disclosure fields', () => {
  const record = JSON.parse(readFileSync(new URL('../../spec/contracts/actql-protocol-schemas.json', import.meta.url), 'utf8'));
  const parameterContractSchemaCid = record.artifact_schemas.check_reason.properties.facts.oneOf
    .find((facts: {properties: {admission?: unknown}}) => facts.properties.admission).properties.admission.properties.contract_schema_cid.const;
  const fixture = JSON.parse(readFileSync(new URL('./fixtures/check-outcome-pins.verified.json', import.meta.url), 'utf8'));
  fixture.report.verdict = 'undetermined';
  fixture.report.runnable = {verdict: 'no',
    reasons: [{code: 'bound_values_missing'}, {code: 'parameter_value_required'}]};
  fixture.report.coverage.limits = [{code: 'bound_values_missing'}];
  const admission = {kind: 'parameter_declaration', contract_schema_cid: parameterContractSchemaCid,
    contract: {type: 'number', nullable: false}, constraints: [
      {kind: 'numeric', path: [], integer: true, minimum: -2.5, maximum: 4.5}], supplier: 'caller'};
  const reason = {code: 'parameter_value_required', facts: {parameter: 'x', expected_type: 'number', admission}};
  fixture.report.requirements = [reason];
  assert.equal(validCheckOutcome(fixture), true);
  for (const invalid of [NaN, Infinity, -Infinity, -0, '2.5']) {
    const corrupt = structuredClone(fixture);
    corrupt.report.requirements[0].facts.admission.constraints[0].minimum = invalid;
    assert.equal(validCheckOutcome(corrupt), false, '[check-mutation:admission-malformed-number]');
  }
  for (const mutation of [
    value => {value.supplier = 'approver';},
    value => {value.kind = 'program_verified';},
    value => {value.contract_schema_cid = `sha256:${'0'.repeat(64)}`;},
    value => {value.meta = {private: 'private-annotation'};},
    value => {value.default = 'private-default';},
  ] satisfies Mutation<Record<string, unknown>>[]) {
    const corrupt = structuredClone(fixture);
    mutation(corrupt.report.requirements[0].facts.admission);
    assert.equal(validCheckOutcome(corrupt), false);
  }
});

test('located implementation limits bind source revisions and reject malformed material', () => {
  const outcome = JSON.parse(readFileSync(new URL('./fixtures/check-outcome-pins.verified.json', import.meta.url), 'utf8'));
  const source = outcome.report.inputs[0];
  outcome.report.verdict = 'undetermined';
  outcome.report.runnable = {verdict: 'no', reasons: [{code: 'implementation_limit'}]};
  outcome.report.coverage.limits = [{code: 'implementation_limit',
    facts: {issue: 'function_lowering_unresolved'}, location: {kind: 'text', document_id: 'source',
      revision: source.revision, precision: 'exact', start_byte: 0, end_byte: source.byte_length}}];
  assert.equal(validCheckOutcome(outcome), true);
  for (const mutate of [
    value => {value.facts.issue = 'unknown_reference';},
    value => {value.facts.issue = 42;},
    value => {value.facts.private_name = 'private-function-name';},
    value => {value.location.revision = 'rev:' + '0'.repeat(64);},
    value => {value.location.end_byte = source.byte_length + 1;},
  ] satisfies Mutation<{facts: Record<string, unknown>; location: {revision: string; end_byte: number}}>[]) {
    const corrupt = structuredClone(outcome); mutate(corrupt.report.coverage.limits[0]);
    assert.equal(validCheckOutcome(corrupt), false);
  }
});

// Independent literals exercise the closed requirement shape, not emitter output.
test('capacity context conditions are requirements without caller blame or positions', () => {
  const outcome = JSON.parse(readFileSync(new URL('./fixtures/check-capacity-required.json', import.meta.url), 'utf8'));
  assert.equal(validCheckOutcome(outcome), true);
  for (const change of [
    value => {value.report.requirements[0].facts.supplier = 'caller';},
    value => {value.report.requirements[0].facts.schema_cid = `sha256:${'0'.repeat(64)}`;},
    value => {value.report.requirements[0].facts.extra = 'private';},
    value => {value.report.requirements[0].location = {kind: 'json', document_id: 'source', revision: `rev:${'1'.repeat(64)}`, precision: 'exact', pointer: '/schema'};},
    value => {value.report.verdict = 'invalid'; value.report.reasons = value.report.requirements; value.report.requirements = [];},
    value => {value.report.verdict = 'verified';},
    value => {value.reason_schema_cid = 'sha256:d9639a46b9b524e0655a11a04fde8043241487b1375286f7383bee700c654e9c';},
  ] satisfies Mutation<CheckFixture>[]) {
    const changed = structuredClone(outcome); change(changed);
    assert.equal(validCheckOutcome(changed), false);
  }
});

// This envelope is independently authored; producer output is not an expectation.
test('numeric profile conditions reject values, caller blame and generated positions', () => {
  const outcome = JSON.parse(readFileSync(new URL('./fixtures/check-numeric-profile-required.json', import.meta.url), 'utf8'));
  assert.equal(validCheckOutcome(outcome), true);
  for (const change of [
    value => {value.report.requirements[0].facts.profile_cid = `sha256:${'0'.repeat(64)}`;},
    value => {value.report.requirements[0].facts.supplier = 'caller';},
    value => {value.report.requirements[0].facts.contributors = [1, 2];},
    value => {value.report.requirements[0].facts.schema_pointer = '/schema';},
    value => {value.report.requirements[0].location = {kind: 'text', document_id: 'source', revision: value.report.inputs[0].revision, precision: 'exact', start_byte: 0, end_byte: 1};},
    value => {value.report.verdict = 'invalid'; value.report.reasons = value.report.requirements; value.report.requirements = [];},
    value => {value.report.verdict = 'verified';},
  ] satisfies Mutation<CheckFixture>[]) {
    const changed = structuredClone(outcome);change(changed);
    assert.equal(validCheckOutcome(changed), false);
  }
});


test('funded snapshot observes the existing native traversal without repeating caller effects', () => {
  let gets = 0, keys = 0, json = 0, coerced = 0;
  const number = Object.assign(new Number(1), {valueOf() {coerced++; return 3.5;}});
  const parameters = new Proxy({get n() {gets++; return number;}, text: '😀\ud800'}, {
    ownKeys(target) {keys++; return Reflect.ownKeys(target);},
  });
  const original = {input: {toJSON() {json++; return {text: 'SELECT @n AS n', format: 'sql'};}}, parameters};
  const growth: {units: number; values: number}[] = [];
  let document: string | undefined;
  const captured = snapshotClientRequest(original, (units, wire, values) => {
    growth.push({units, values});if (wire !== undefined) document = wire;
  });
  assert.equal(gets, 1);assert.equal(keys, 1);assert.equal(json, 1);assert.equal(coerced, 1);
  assert.deepEqual(captured, {input: {text: 'SELECT @n AS n', format: 'sql'},
    parameters: {n: 3.5, text: '😀\ud800'}});
  assert.deepEqual(JSON.parse(document!), captured);
  assert.ok(growth.length > 1);
  for (let index = 1; index < growth.length - 1; index++) {
    const next = growth[index], previous = growth[index - 1];
    assert.ok(next.units >= previous.units && next.values >= previous.values);
    assert.ok(next.units >= previous.units * 2 || next.values >= previous.values * 2);
  }
  assert.deepEqual(growth.at(-1), growth.at(-2));
  const originalFailure = {};
  assert.throws(() => snapshotClientRequest(original, () => {throw originalFailure;}), cause => cause === originalFailure);
});


test('funded snapshot accounts boxed String native coercion before its wire and detached copy', () => {
  const text = 'x'.repeat(8192);let coerced = 0;
  const original = Object.assign(new String('original'), {
    [Symbol.toPrimitive](hint: string) {assert.equal(hint, 'string');coerced++;return text;},
  });
  const growth: number[] = [];
  const captured = snapshotClientRequest({input: original}, units => {growth.push(units);});
  assert.deepEqual(captured, {input: text});assert.equal(coerced, 1);
  assert.ok(Math.max(...growth) >= text.length, 'native boxed text must reach the same snapshot envelope');
});


test('funded snapshot accounts original native raw JSON bytes without a user property read', () => {
  assert.equal(typeof (JSON as NativeJSON).rawJSON, 'function');assert.equal(typeof (JSON as NativeJSON).isRawJSON, 'function');
  const text = 'r'.repeat(8192);
  const raw = (JSON as NativeJSON).rawJSON(JSON.stringify(text));
  const growth: number[] = [];
  const captured = snapshotClientRequest({input: raw}, units => {growth.push(units);});
  assert.deepEqual(captured, {input: text});
  assert.ok(Math.max(...growth) >= raw.rawJSON.length, 'native raw text must reach the same snapshot envelope');
});


test('funded snapshot native brands preserve ordinary object getters and boxed failure semantics', () => {
  let gets = 0, coercions = 0;
  const original = {get rawJSON() {gets++;return 'owned';},
    toString() {coercions++;return 'must-not-coerce';}};
  assert.deepEqual(snapshotClientRequest({input: original}, () => {}), {input: {rawJSON: 'owned'}});
  assert.equal(gets, 1);assert.equal(coercions, 0);
  const invalid = () => Object.assign(new String('original'), {
    [Symbol.toPrimitive]() {return Symbol('not-json-text');},
  });
  assert.throws(() => snapshotClientRequest({input: invalid()}), {name: 'TypeError'});
  assert.throws(() => snapshotClientRequest({input: invalid()}, () => {}), {name: 'TypeError'});
  assert.deepEqual(snapshotClientRequest({input: (JSON as NativeJSON).rawJSON('1.50')}, () => {}), {input: 1.5});
});


test('funded snapshot retains a separate observed value envelope without another caller traversal', () => {
  let gets = 0, jsonCalls = 0, numberCalls = 0;
  const boxed = new Number(3);
  boxed.valueOf = () => {numberCalls++;return 3;};
  const input = {text: 'x'.repeat(8192), rows: [{n: 1}, {n: 2}],
    get tagged() {gets++;return {toJSON() {jsonCalls++;return 'é';}};}, boxed};
  const observed: {units: number; wire: string | undefined; values: number}[] = [];
  const actual = snapshotClientRequest(input, (units, wire, values) => {
    observed.push({units, wire, values});
  });
  assert.deepEqual(actual, {text: 'x'.repeat(8192), rows: [{n: 1}, {n: 2}], tagged: 'é', boxed: 3});
  assert.equal(gets, 1);assert.equal(jsonCalls, 1);assert.equal(numberCalls, 1);
  const final = observed.at(-1)!;
  // Nine native visits; a geometric bound is below twice that value. Text
  // belongs to its separate byte envelope, not thousands of invented nodes.
  assert.ok(final.values >= 9 && final.values < 18, 'separate native value envelope');
  assert.ok(final.units > 8192 && final.values < final.units / 100);
  assert.equal(typeof final.wire, 'string');
  for (let i = 1; i < observed.length; i++) {
    assert.ok(observed[i].units >= observed[i - 1].units);
    assert.ok(observed[i].values >= observed[i - 1].values);
  }
});
