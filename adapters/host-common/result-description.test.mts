import assert from 'node:assert/strict';
import test from 'node:test';
import {describeAuthorizedResult, installResultAccessAuthority, installResultDescription,
  installResultAccessService} from './result-access.mjs';
import * as packaged from '../../packages/run-host-core/result-access.mjs';
import {openResultDeliveryControl} from '../../packages/run-host-core/index.mjs';

type Authority = Parameters<typeof installResultAccessAuthority>[0];
type Service = Parameters<typeof installResultAccessService>[0];
type Description = Parameters<typeof installResultDescription>[0];
type Clock = (identity: string, sample: () => string) => unknown;
type Observation = (identity: string, at: string) => unknown;
type Fixture = {authorize?: Authority['authorizeResultDescription']; admit?: Authority['admitResultDescription'];
  retained?: (at: string) => boolean; committed?: () => boolean;
  grantValid?: (grant: unknown, at: string) => boolean;
  sampleClock?: Clock | null; observeClock?: Observation; now?: () => string;
  selectedPublication?: true | null | (() => unknown);
  api?: {installResultAccessAuthority: typeof installResultAccessAuthority;
    installResultAccessService: typeof installResultAccessService;
    describeAuthorizedResult?: typeof describeAuthorizedResult}};
type Facts = Parameters<NonNullable<Authority['authorizeResultDescription']>>[0];
type Request = Parameters<typeof describeAuthorizedResult>[1];
type MockStore = {
  confirmCommittedIndex(ref: Request['indexKey']): Promise<unknown>;
  readPublicationContract(): Promise<unknown>;
  beginDeliveryAttempt(): never;
  appendDeliveryCompletion(): never;
  observeTrustedClock(...args: Parameters<Observation>): Promise<unknown>;
  readCommittedResultRetentionExtension(): Promise<void>;
  readCommittedResultDescriptionEvidence(key: Request['indexKey'], definition: string, original: unknown): Promise<unknown>;
  consumeManifestReadGrant(): Promise<void>;
  readCommittedPublication?: (() => Promise<unknown>) | null;
  sampleTrustedClock?: Clock | null;
};
const cid = (digit: string) => `sha256:${digit.repeat(64)}`;
const key = {namespaceId: 'description', authorityScopeCid: cid('a'),
  runDefinitionCid: cid('b')};
const request = () => ({indexKey: {...key}, principalId: 'principal',
  purpose: 'inspect' as const, resultName: 'answer', format: 'jsonl' as const, attemptId: 'metadata',
  maxWireBytes: 1048576, maxNodes: 10000, maxDepth: 64});
const projected = {programDefinitionCid: cid('c'), resultDefinitionCid: cid('d'),
  resultArtifactCid: cid('e'), resultSchemaCid: cid('f'), resultName: 'answer',
  columns: [{name: 'a', contract: {type: 'number', nullable: false}}],
  serialization: {format: 'jsonl', version: 'actql-jsonl/0.1', contractCid: cid('1')}};

// These test doubles verify adapter sequencing, not publication semantics.
// Packed acceptance separately exercises the real MoonBit and Store owners.
function fixture({authorize = async () => true, admit,
  retained = () => true, committed = () => true,
  grantValid = () => true, sampleClock, observeClock,
  now = () => '2026-09-30T00:00:00.000Z',
  selectedPublication,
  api = {installResultAccessAuthority, installResultAccessService}}: Fixture = {}) {
  const calls: unknown[][] = [];
  const index = {public_index_entry_cid: cid('2'), result_manifest_cid: cid('3')};
  const write = () => assert.fail('Description must not write delivery state');
  const store: MockStore = {
    async confirmCommittedIndex(ref) {
      calls.push(['index', ref]); return committed() ? index : undefined;
    },
    async readPublicationContract() { calls.push(['contract']); return {}; },
    beginDeliveryAttempt: write, appendDeliveryCompletion: write,
    async observeTrustedClock(...args) {
      calls.push(['clock']); return observeClock?.(...args);
    },
    async readCommittedResultRetentionExtension() {},
    async readCommittedResultDescriptionEvidence(_key, _definition, original) {
      calls.push(['metadata', original]); return {bindings: [], definition: {}, schemaWire: '{}'};
    },
    async consumeManifestReadGrant() { calls.push(['consume']); },
  };
  if (selectedPublication !== undefined) {
    store.readCommittedPublication = selectedPublication === null ? null : async function (this: MockStore) {
      assert.strictEqual(this, store);
      const observed: unknown[] = ['selected', index];
      calls.push(observed);
      const selected = typeof selectedPublication === 'function' ? selectedPublication() :
        Object.freeze({entry: Object.freeze({...index}), index: Object.freeze({})});
      observed.push(selected);
      return selected;
    };
  }
  if (sampleClock !== undefined) store.sampleTrustedClock = sampleClock;
  const methods = ['issueResultReadGrant', 'resultReadAvailability',
    'resultReadExtendedAvailability', 'resultReadGrantValidAt',
    'beginResultAccessProgress', 'resultAccessProgressAction',
    'recordResultAccessRequestAuthorization', 'recordResultAccessResolution',
    'recordResultAccessInitialAvailability', 'recordResultAccessReadAdmission',
    'recordResultAccessGrant'];
  const control = {...Object.fromEntries(methods.map(name => [name, () => {}])),
    trustedClockNotBefore() {assert.fail('Describe must use its common clock directly');},
    resultReadDefinitionCid: () => cid('d'),
    resultReadRetentionPolicyCid: () => cid('4'),
    resultRetentionClockContractCid: () => cid('5'),
    resultMetadataRetentionState: (_retention: unknown, at: string) =>
      retained(at) ? 'retained' : 'delete_due',
    issueManifestReadGrant: () => ({wire: 'manifest grant'}),
    manifestReadGrantAllowsBytes: () => true,
    manifestReadGrantValidAt: grantValid,
    describeCommittedResult: () => projected,
  };
  const admission = {authorizationContextCid: cid('6'), dataCeilingCid: cid('7'),
    egressAdmissionCid: cid('8'), expiresAt: '2026-10-01T00:00:00.000Z',
    maxBytes: 1048576, maxUses: 1};
  const authority = api.installResultAccessAuthority({
    authorizeResultReadRequest() {}, admitResultRead() {}, authorizeResultRead() {},
    authorizeResultDescription: authorize,
    admitResultDescription: admit ?? (async () => admission),
  } as unknown as Authority);
  return {calls, store, control: control as typeof control & Description['control'], authority, now, service: api.installResultAccessService({store, control, authority,
    now, createDigest() {},
    limits: {maxWireBytes: 1048576, maxNodes: 10000, maxDepth: 64},
    frameLimits: {maxRowBytes: 1024, maxDepth: 64, maxFrameBytes: 4096}} as unknown as Service)};
}

test('description uses the same selected evidence for grant consumption and response confirmation', async () => {
  const order: string[] = [];
  const {control, authority, now} = fixture({authorize(facts) {
    order.push(facts.stage);
    return true;
  }});
  const original = Object.freeze({index: {}, manifest: {}, retention: {},
    evidence: {bindings: [], definition: {}, schemaWire: '{}'}}) as unknown as
      NonNullable<Awaited<ReturnType<Description['store']['read']>>>;
  let readRequest: Parameters<Description['store']['read']>[0], current = true, consumeFailure: unknown;
  const describe = installResultDescription({authority, control, now,
    limits: {maxWireBytes: 1048576, maxNodes: 10000, maxDepth: 64},
    sampleClock(clock) {assert.equal(clock, cid('5')); order.push('clock'); return now();},
    store: {
      read(request) {readRequest = request; order.push('select'); return original;},
      consume(selected, grant, request) {
        assert.strictEqual(selected, original);
        assert.strictEqual(request, readRequest);
        assert.equal((grant as {wire: string}).wire, 'manifest grant');
        order.push('consume');
        if (consumeFailure !== undefined) throw consumeFailure;
      },
      current(selected, request) {
        assert.strictEqual(selected, original);
        assert.strictEqual(request, readRequest);
        order.push('confirm');
        return current;
      },
    },
  });
  assert.deepEqual(await describe(request()), {ref: key, ...projected});
  assert.deepEqual(order.splice(0), ['request', 'select', 'clock', 'read', 'consume', 'response', 'confirm']);
  current = false;
  await assert.rejects(describe(request()), {code: 'ResultDescriptionUnavailable'});
  assert.deepEqual(order.splice(0), ['request', 'select', 'clock', 'read', 'consume', 'response', 'confirm']);
  consumeFailure = new Error('UnconfirmedConsumption');
  await assert.rejects(describe(request()), failure => failure === consumeFailure);
  assert.deepEqual(order, ['request', 'select', 'clock', 'read', 'consume']);
});

test('description resolution consumes its selected publication without an Index reread', async () => {
  const {service, calls, store} = fixture({selectedPublication: true});
  store.readCommittedPublication = () => assert.fail('Use the captured original');
  assert.deepEqual(await describeAuthorizedResult(service, request()), {ref: key, ...projected});
  assert.equal(calls.filter(([kind]) => kind === 'selected').length, 1);
  assert.equal(calls.filter(([kind]) => kind === 'contract').length, 2);
  assert.equal(calls.filter(([kind]) => kind === 'index').length, 1,
    'Final response head confirmation remains');
  assert.strictEqual(calls.find(([kind]) => kind === 'metadata')![1],
    calls.find(([kind]) => kind === 'selected')![2], 'Metadata consumes the identical Store original');
  assert.deepEqual(await describeAuthorizedResult(service, request()), {ref: key, ...projected});
  assert.equal(calls.filter(([kind]) => kind === 'selected').length, 2);
  const selections = calls.filter(([kind]) => kind === 'selected').map(item => item[2]);
  const metadata = calls.filter(([kind]) => kind === 'metadata').map(item => item[1]);
  assert.notStrictEqual(selections[0], selections[1]);
  assert.strictEqual(metadata[1], selections[1]);
});

test('selected description preserves denial, invalid input, physical failure and final confirmation', async () => {
  const denied = fixture({selectedPublication: true, authorize: () => false});
  await assert.rejects(describeAuthorizedResult(denied.service, request()), {code: 'ResultAccessDenied'});
  assert.deepEqual(denied.calls, []);
  for (const [read, code] of [
    [() => undefined, 'ResultAccessDenied'],
    [() => null, 'InvalidCommittedPublicationState'],
    [() => ({entry: null, index: {}}), 'InvalidCommittedPublicationState'],
    [() => { throw Object.assign(new Error('read failed'), {code: 'EIO'}); }, 'EIO'],
  ] as const) {
    const input = fixture({selectedPublication: read});
    await assert.rejects(describeAuthorizedResult(input.service, request()), {code});
    assert.deepEqual(input.calls.map(([kind]) => kind), ['selected']);
  }
  const changed = fixture({selectedPublication: true, committed: () => false});
  await assert.rejects(describeAuthorizedResult(changed.service, request()), {code: 'ResultDescriptionUnavailable'});
  assert.equal(changed.calls.filter(([kind]) => kind === 'consume').length, 1);
  assert.throws(() => fixture({selectedPublication: null}), {code: 'InvalidResultAccessService'});
});

test('description denial occurs before Store I/O and hides publication', async () => {
  for (const authorize of [async () => false,
    async () => { throw new Error('offline authority'); }]) {
    const {service, calls} = fixture({authorize});
    await assert.rejects(describeAuthorizedResult(service, request()),
      {code: 'ResultAccessDenied'});
    assert.deepEqual(calls, []);
  }
  const {service} = fixture({committed: () => false});
  await assert.rejects(describeAuthorizedResult(service, request()),
    {code: 'ResultAccessDenied'});
});

test('description owns the authorized Run and request snapshot across await', async () => {
  let enter!: () => void, resume!: () => void, facts!: Facts;
  const entered = new Promise<void>(resolve => { enter = resolve; });
  const gate = new Promise<void>(resolve => { resume = resolve; });
  const {service, calls} = fixture({authorize: async value => {
    if (value.stage === 'request') { facts = value; enter(); await gate; }
    return true;
  }});
  const input = request();
  const pending = describeAuthorizedResult(service, input);
  await entered;
  input.indexKey.namespaceId = 'foreign'; input.resultName = 'other';
  input.maxWireBytes = 1;
  resume();
  assert.deepEqual(await pending, {ref: key, ...projected});
  assert.equal(Object.isFrozen(facts.indexKey), true);
  assert.ok(calls.filter(([kind]) => kind === 'index')
    .every(([, ref]) => (ref as Request['indexKey']).namespaceId === key.namespaceId));
});

test('current authorization is rechecked after admission and before response', async () => {
  for (const deniedStage of ['read', 'response']) {
    const stages: string[] = [];
    const {service} = fixture({authorize: async value => {
      stages.push(value.stage); return value.stage !== deniedStage;
    }});
    await assert.rejects(describeAuthorizedResult(service, request()),
      {code: 'ResultAccessDenied'});
    assert.equal(stages.at(-1), deniedStage);
  }
});

test('expiry after async authorization never returns retained metadata', async () => {
  let retained = true;
  const {service} = fixture({retained: () => retained,
    authorize: async value => {
      if (value.stage === 'response') retained = false;
      return true;
    }});
  await assert.rejects(describeAuthorizedResult(service, request()),
    {code: 'ResultDescriptionUnavailable'});
});

test('grant expiry after response authorization remains access denial', async () => {
  let valid = true;
  const {service} = fixture({grantValid: () => valid,
    authorize: async value => {
      if (value.stage === 'response') valid = false;
      return true;
    }});
  await assert.rejects(describeAuthorizedResult(service, request()),
    {code: 'ResultAccessDenied'});
});

test('uncertain commit confirmation exposes no description and is not absence', async () => {
  const failure = Object.assign(new Error('confirmation unavailable'),
    {code: 'PublicationCommitUnknown'});
  const {service, calls} = fixture({committed: () => { throw failure; }});
  await assert.rejects(describeAuthorizedResult(service, request()),
    error => error === failure);
  assert.deepEqual(calls.map(([name]) => name), ['index']);
});

test('oversized descriptions fail before consuming the Manifest grant', async () => {
  const {service, calls} = fixture();
  await assert.rejects(describeAuthorizedResult(service,
    {...request(), maxNodes: 1}), {code: 'ResultDescriptionTooLarge'});
  assert.equal(calls.some(([kind]) => kind === 'consume'), false);
});

test('an aborted metadata request opens neither payload nor Run cancellation', async () => {
  const abort = new AbortController();
  const {service, calls} = fixture({authorize: async () => {
    abort.abort(); return true;
  }});
  await assert.rejects(describeAuthorizedResult(service, request(), abort.signal),
    {name: 'AbortError'});
  assert.deepEqual(calls, []);
});

const instant = (value: number) => `2026-09-30T00:00:00.${String(value).padStart(3, '0')}Z`;
for (const [name, api] of [['source', {describeAuthorizedResult,
  installResultAccessAuthority, installResultAccessService}], ['packaged', packaged]] as const) {
  test(`${name}: metadata sampling tolerates advancing concurrent observations`, async () => {
    const clock = openResultDeliveryControl();
    let wall = instant(0), bound = instant(0), admittedAt: string | undefined;
    const input = fixture({api, now: () => wall,
      admit(facts) { admittedAt = facts.observedAt; return {
        authorizationContextCid: cid('6'), dataCeilingCid: cid('7'),
        egressAdmissionCid: cid('8'), expiresAt: instant(100),
        maxBytes: 1048576, maxUses: 1,
      }; },
      observeClock(_cid, at) {
        wall = instant(1); bound = instant(1);
        if (!clock.trustedClockNotBefore(bound, at)) throw new Error('ClockRegressed');
      },
      sampleClock(_cid, now) {
        // Another observer has already advanced while this request waited
        // for its physical read. Sampling after that read is still valid.
        wall = instant(1); bound = instant(1);
        const at = now();
        assert.equal(clock.trustedClockNotBefore(bound, at), true);
        return at;
      }});
    assert.deepEqual(await api.describeAuthorizedResult(input.service, request()),
      {ref: key, ...projected});
    assert.equal(admittedAt, instant(1));
    assert.equal(input.calls.filter(([kind]) => kind === 'consume').length, 1);
    assert.equal(input.calls.some(([kind]) => kind === 'clock'), false);
  });

  test(`${name}: metadata checks use the accepted time and post-I/O deadline`, async () => {
    for (const phase of ['sample', 'persistence']) {
      let wall = instant(0);
      const input = fixture({api, now: () => wall,
        retained: at => at < instant(1),
        sampleClock(_cid, now) {
          if (phase === 'sample') wall = instant(1);
          const at = now();
          if (phase === 'persistence') wall = instant(1);
          return at;
        }});
      await assert.rejects(api.describeAuthorizedResult(input.service, request()),
        {code: 'ResultDescriptionUnavailable'});
      assert.equal(input.calls.some(([kind]) => kind === 'consume'), false);
    }
  });

  test(`${name}: grant expiry during metadata consumption denies response without resampling`, async () => {
    for (const boundary of ['read', 'response']) {
      let wall = instant(0), samples = 0;
      const input = fixture({api, now: () => wall,
        grantValid: (_grant, at) => at <= instant(0),
        authorize(facts) {
          if (facts.stage === boundary) wall = instant(1);
          return true;
        },
        sampleClock(_cid, now) {
          samples++;
          return now();
        }});
      await assert.rejects(api.describeAuthorizedResult(input.service, request()),
        {code: 'ResultAccessDenied'});
      assert.equal(input.calls.filter(([kind]) => kind === 'consume').length,
        boundary === 'read' ? 0 : 1);
      assert.equal(samples, 1);
    }
  });

  test(`${name}: metadata grant equality remains valid but deletion equality does not`, async () => {
    const common = {api, now: () => instant(1), sampleClock: (_cid: string, now: () => string) => now(),
      grantValid: (_grant: unknown, at: string) => at <= instant(1)};
    const valid = fixture({...common, retained: at => at < instant(2)});
    assert.deepEqual(await api.describeAuthorizedResult(valid.service, request()),
      {ref: key, ...projected});
    const deleted = fixture({...common, retained: at => at < instant(1)});
    await assert.rejects(api.describeAuthorizedResult(deleted.service, request()),
      {code: 'ResultDescriptionUnavailable'});
  });

  test(`${name}: metadata refuses malformed observations and post-persistence rollback`, async () => {
    for (const returned of ['malformed', instant(2)]) {
      const input = fixture({api, now: () => instant(1),
        sampleClock: () => returned});
      await assert.rejects(api.describeAuthorizedResult(input.service, request()),
        {code: 'InvalidResultAccessClock'});
      assert.equal(input.calls.some(([kind]) => kind === 'consume'), false);
    }
  });
}
