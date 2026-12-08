import {invokeDeclaredRowUpdate, withDeclaredUpdateTargetReads} from '../../../host-common/owned-invocation-context.mjs';
// Actual same-source native request, Form, target and response validators.
// Explicit Account/Site/read/send ports are component inputs, not ordinary
// Host approval, durable claims, physical cleanup or provider acceptance.
import assert from 'node:assert/strict';
import test from 'node:test';
import {createHash} from 'node:crypto';
import {recordCheckpointApproval} from '../../../host-common/checkpoint-approval.mjs';
import {fixtureHttpCredential, fixtureHttpValidation} from '../../../host-common/fixtures/credential-http.fixture.mjs';
import {checked} from '../../../host-common/runtime-result.mjs';
import {kintoneDeleteDriver, kintoneUpdateDriver, KINTONE_UPDATE_TARGET_VERSION} from '../host/kintone-update-driver.mjs';
import {cid, encode, bytes, identity, revision, form, value, policy, observation, fixture as requestFixture} from './kintone-update.fixture.mjs';

import type * as Common from '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
type Driver = ReturnType<typeof kintoneUpdateDriver>;
type Describe = Parameters<Driver['describe']>[0];
type Observe = Parameters<Driver['observeTargets']>[0];
type RecoveryEntry = ReturnType<Driver['recoveryEntry']>;
type Member = Extract<Describe['member'], {mapping: object}>;
type ReadChild = Describe['readChild'];
type ReadResponse = {statusCode: number; body: Buffer; accepted?: boolean};
type FormGrant = {operation: string; resource: string; maxUses: number};
type Operation = {method: string; path: string; headers: readonly (readonly [string, string])[]; body: string};
type ResourceCall = {operations: ReadonlyMap<string, Operation>};
type Response = ReturnType<typeof response>;
type State = {decisions: unknown[]; grants: FormGrant[]; originals: WeakSet<object>; reads: {
  authorization: Parameters<ReadChild>[0]; input: Parameters<ReadChild>[1]; row: number; slot: Parameters<ReadChild>[3];
}[]; writes: ResourceCall[]; admitted: {decision: unknown; binding: unknown; operation: string}[];
  denied: boolean; response: Response; readHook?: (slot: string, body: ReadResponse) => void; writeError?: unknown};
type Recovery = {maxRows: number; durable: {connectorRecovery: [{memberIndex: number} & RecoveryEntry, ...({memberIndex: number} & RecoveryEntry)[]]};
  recorded: {members: [{claims: [{canonicalRequestCid: string}]}]}; members: Member[];
  body: {effects: [{changes: [{after: {state?: string; value?: Partial<typeof value>}; target_row_identity: string}]}]};
  requestTags: [[string]]; memberIndexes?: number[]};
type InvocationChanges = {authorization?: {scope: unknown; grant?: unknown; useId?: string}; signal?: AbortSignal;
  callResource?: (value: ResourceCall) => Promise<Response>};
type FixtureChanges = {maxRows?: number; maxRecoveryBytes?: number};
type Projection = {request: object; observation: {statusCode?: number; body?: unknown}};
type Projected = ReturnType<ReturnType<typeof requestFixture>['adapter']['projectResponse']>;

const response = () => ({useCid: cid('1'), statusCode: 200,
  body: bytes({records: [{id: identity, revision: '9007199254740995'}]})});
function fixture(changes: FixtureChanges = {}, kind: 'update' | 'delete' = 'update') {
  const updating = kind === 'update', operation = 'kintone:records:' + kind;
  const native = requestFixture();
  const state: State = {decisions: [], grants: [], originals: new WeakSet(),
    reads: [], writes: [], admitted: [], denied: false,
    response: updating ? response() : {useCid: cid('1'), statusCode: 200, body: bytes({})}};
  const site = {
    issueReadGrant(facts: FormGrant) {
      assert.strictEqual(this, site); state.grants.push(facts);
      const original = Object.freeze({grant: Object.freeze({ordinal: state.grants.length})});
      state.originals.add(original); return original;
    },
    admitCheckpointEffectTargetRead(decision: unknown, binding: unknown, operation: string) {
      assert.strictEqual(this, site); state.admitted.push({decision, binding, operation}); return decision;
    },
  };
  const authorization = {async authorize(boundary: string, tuple: unknown, options: {subjectCid: string}) {
    assert.strictEqual(this, authorization); assert.equal(boundary, 'acquisition');
    assert.match(options.subjectCid, /^sha256:/u); state.decisions.push(tuple);
    return Object.freeze({action: state.denied ? 'deny' : 'dispatch'});
  }};
  const config = {...native.options, moon: native.moon as typeof Common & Readonly<{
    clientProgramKintoneDeleteMappingBody(mapping: unknown): string;
  }>, limits: native.options.limits as Omit<typeof policy, 'maxInputBytes'> & {maxInputBytes?: number}, site, authorization, connection: 'kintone:kintone',
    formResource: 'inquiries-form', fields: ['Computed', 'Subject', 'Tags'],
    maxRows: 2, maxMembers: 4, maxRecoveryBytes: 200000, ...changes};
  let mappingRef = native.adapter.mappingRef, mappingCid = native.adapter.mappingCid;
  if (!updating) {
    const {moon, declaration} = config;
    config.mapping = checked(moon.clientProgramKintonePrepareDeleteMapping(declaration, 'inquiries', 'required',
      moon.clientProgramKintoneDeclarationLimits(65536, 8000, 32, 4, 16)));
    const {maxInputBytes: _updateOnly, ...bounds} = config.limits; config.limits = bounds;
    const body = JSON.parse(moon.clientProgramKintoneDeleteMappingBody(config.mapping));
    mappingRef = body.mapping_ref; mappingCid = body.mapping_contract_cid;
  }
  const driver = updating ? kintoneUpdateDriver(config) : kintoneDeleteDriver(config);
  const member = Object.freeze({kind, resource: 'inquiries', memberIndex: 0, effectId: `${kind}-inquiry`,
    mapping: Object.freeze({mappingRef, mappingCid})}) as Member;
  const describeOptions: Describe = {member, maxRows: config.maxRows, runInvocationCid: cid('d'), dispatchRequestCid: cid('e'),
    controlConstruction(receiver, method, args) {return Reflect.apply(method, receiver, args);},
    async readChild(authorization, input, row, slot, project, prepareOperations) {
      assert.strictEqual(input.grant, authorization.grant);
      if (slot !== 'target') {
        assert(state.originals.has(authorization), 'same Site issuer original reaches the child');
        assert.equal(Object.hasOwn(authorization, 'useId'), false);
      }
      await input.currentBeforeSend(); state.reads.push({authorization, input, row, slot});
      if (!updating && slot === 'target') {
        assert.equal(input.operations, undefined);
        assert.equal(typeof prepareOperations, 'function');
      }
      const operations = prepareOperations?.() ?? input.operations;
      assert.ok(operations);
      const operation = operations.values().next().value as Operation | undefined;
      assert.ok(operation);
      assert.equal(operation.method, 'POST');
      assert(operation.headers.some(([name, value]) => name === 'x-http-method-override' && value === 'GET'));
      const id = slot === 'target'
        ? (JSON.parse(operation.body) as {query: string}).query.match(/\(([0-9]+)\)/u)?.[1]
        : undefined;
      if (slot === 'target') assert.ok(id);
      const target: ReadResponse = slot === 'target'
        ? observation({id}) : {statusCode: 200, body: bytes(form)};
      target.accepted = true; state.readHook?.(slot, target);
      return project(target as Parameters<typeof project>[0]);
    }};
  const describe = () => driver.describe(describeOptions);
  const prepare = (current: object, selector = identity) => {
    const input = {member, current, selector, ...(updating ? {value} : {})};
    return driver.prepareRequest(input as Parameters<Driver['prepareRequest']>[0]);
  };
  const target = Object.freeze({grant: Object.freeze({target: true}), useId: 'original-target'});
  const observe = (current: object, entries: Observe['entries'], options: Partial<Observe> = {}) => driver.observeTargets({...describeOptions, current, entries,
    authorizationForRow: () => target, ...options});
  const finalize = (logical: ReturnType<typeof prepare>) => driver.finalizeRequest({request: logical.request, requestTag: cid('c')});
  const send = (current: object, request: object, changes: InvocationChanges = {}) => {
    const invocation = {member, current, request,
      credential: {...fixtureHttpCredential, binding: {}}, authorization: {grant: {}, useId: 'one-write',
        scope: {resourceOrigin: config.origin, connectorRegistration: 'kintone', operation}},
      async callResource(input: ResourceCall) {state.writes.push(input); if (state.writeError) throw state.writeError; return state.response;},
      ...changes};
    if (updating) {
      assert.ok(driver.prepareUpdateWrite);
      return invokeDeclaredRowUpdate(driver as Parameters<typeof invokeDeclaredRowUpdate>[0], invocation, operation, {phase: 'write',
        maxRequestBytes: config.limits.maxRequestBytes, maxResponseBytes: config.limits.maxResponseBytes,
        maxTargetBytes: '/k/v1/records.json'.length});
    }
    assert.ok(driver.send);
    return driver.send(invocation);
  };
  const recover = (entry: RecoveryEntry, requestCid: string): Recovery => ({maxRows: config.maxRows, durable: {connectorRecovery: [{memberIndex: 0, ...entry}]},
    recorded: {members: [{claims: [{canonicalRequestCid: requestCid}]}]}, members: [member],
    body: {effects: [{changes: [{after: updating ? {value: structuredClone(value)} : {state: 'absent'},
      target_row_identity: identity}]}]}, requestTags: [[cid('c')]]});
  const project = (input: Projection) => {
    const original = driver.project as (input: Projection) => Projected;
    return Reflect.apply(original, driver, [input]);
  };
  return {native, state, config, driver, member, target, describeOptions, describe, prepare, observe, finalize, send, recover, project};
}

test('kintone DELETE driver keeps the original reads and issues one conditional write under its exact grant', async () => {
  const f = fixture({}, 'delete'), current = await f.describe();
  const request = f.prepare(current);
  assert.equal(f.driver.writeOperation?.(f.member), 'kintone:records:delete');
  const [observed] = await f.observe(current, [request]);
  assert.equal((observed?.before as {$id: string} | undefined)?.$id, identity);
  assert.deepEqual(f.state.reads.map(read => read.slot), ['schema', 'schema-before', 'target', 'schema-after']);
  assert.deepEqual(f.state.grants.map(grant => grant.maxUses), [1, 2]);
  assert.equal(f.state.writes.length, 0);
  const physical = f.finalize(request);
  f.driver.recheckRequests({member: f.member, entries: [physical], current});
  await assert.rejects(f.send(current, physical.request, {authorization: {grant: {}, useId: 'foreign',
    scope: {resourceOrigin: 'https://foreign.example.test', connectorRegistration: 'kintone', operation: 'kintone:records:delete'}}}),
  {code: 'ForeignKintoneDeleteOrigin'});
  assert.equal(f.state.writes.length, 0);
  const lost = new Error('lost conditional response');
  f.state.writeError = lost;
  await assert.rejects(f.send(current, physical.request), error => error === lost);
  assert.equal(f.state.writes.length, 1);
  const operation = f.state.writes[0]?.operations.get('kintone:records:delete');
  assert.ok(operation);
  assert.equal(operation.method, 'POST');
  assert.equal(operation.path, '/k/v1/records.json');
  assert(operation.headers.some(([key, value]) => key === 'x-http-method-override' && value === 'DELETE'));
  assert.deepEqual(JSON.parse(operation.body), {app: '12', ids: [identity], revisions: [revision]});
  const recovery = f.driver.recoveryEntry({member: f.member, current, entries: [physical]});
  const cold = kintoneDeleteDriver(f.config), context = f.recover(recovery, physical.requestCid);
  const restored = cold.recoverRequests(context).requests[0]?.[0];
  assert.ok(restored);
  assert.equal(cold.requestCid(restored), physical.requestCid);
  context.body.effects[0].changes[0].after = {state: 'present', value: {Subject: 'foreign'}};
  assert.throws(() => cold.recoverRequests(context), {code: 'ForeignKintoneDeleteRecovery'});
  assert.equal(f.state.writes.length, 1);
});

test('kintone driver preserves same-issued metadata and distinct serial original target reads before final PUT', async () => {
  const f = fixture(), current = await f.describe();
  const logical = [identity, '9007199254740996'].map(id => f.prepare(current, id));
  assert.throws(() => f.finalize(logical[0]!), {code: 'KintoneUpdateFinalizationUnavailable'});
  const grants = logical.map((_, row) => Object.freeze({grant: {row}, useId: 'target-' + row})), uses: number[] = [];
  const rows = await withDeclaredUpdateTargetReads({
    validation: fixtureHttpValidation,
    readChild: f.describeOptions.readChild, rowCount: logical.length,
    operation: 'kintone:records:target-read', slot: {slot: 'target',
      maxRequestBytes: f.config.limits.maxRequestBytes, maxResponseBytes: f.config.limits.maxResponseBytes},
    authorizationForRow(row) {uses.push(row); return grants[row];},
  }, readTarget => f.driver.observeTargets({...f.describeOptions, current, entries: logical, readTarget} as unknown as Observe));
  assert.deepEqual(rows.map(row => row.identity), [identity, '9007199254740996']);
  assert.deepEqual(rows.map(row => (row.before as {$id: string} | undefined)?.$id), [identity, '9007199254740996']);
  assert.deepEqual(uses, [0,1]);
  assert.deepEqual(f.state.reads.map(read => read.slot), ['schema',
    'schema-before', 'target', 'schema-after', 'schema-before', 'target', 'schema-after']);
  assert.deepEqual(f.state.reads.filter(read => read.slot === 'target').map(read => read.authorization), grants);
  assert(f.state.grants.every(grant => grant.resource === 'inquiries-form' &&
    grant.operation === 'kintone:form:read'));
  assert.deepEqual(f.state.grants.map(grant => grant.maxUses), [1, 4]);
  const formReads = f.state.reads.filter(read => read.slot === 'schema-before' || read.slot === 'schema-after');
  assert(formReads.every(read => read.authorization === formReads[0]!.authorization));
  assert.equal(new Set(formReads.map(read => read.input.useId)).size, 4);
  for (const prepared of logical) {
    const final = f.finalize(prepared); f.driver.assertRequestFinalized(final.request, cid('c'));
    assert.equal(f.driver.capabilityRequestCid(final.request), prepared.requestCid);
  }
  const count = f.state.reads.length;
  await assert.rejects(f.observe(current, [...logical, logical[0]!]), {code: 'InvalidKintoneUpdateRequests'});
  assert.equal(f.state.reads.length, count); assert.equal(f.state.writes.length, 0);
});

test('kintone leases the first Form grant within the issuer bound for a larger member', async () => {
  const f = fixture({maxRows: 5001}), current = await f.describe(), entry = f.prepare(current);
  const stop = Error('stop at the first Form child');
  await assert.rejects(f.observe(current, Array(5001).fill(entry), {
    readChild() {throw stop;},
  }), error => (error as Error).cause === stop);
  assert.deepEqual(f.state.grants.map(grant => grant.maxUses), [1, 10_000]);
  assert.equal(f.state.writes.length, 0);
});

test('kintone driver keeps fresh Form denial, complete schema drift, target revision and current identity fences', async () => {
  const denied = fixture(); denied.state.denied = true;
  await assert.rejects(denied.describe(), {code: 'KintoneFormReadDenied'});
  assert.equal(denied.state.reads.length, 0);
  for (const changed of ['schema-after', 'target']) {
    const f = fixture(), current = await f.describe(), logical = f.prepare(current);
    await f.observe(current, [logical]); const final = f.finalize(logical);
    f.state.readHook = (slot, target) => {
      if (slot !== changed) return;
      if (slot === 'schema-after') {const changedForm = structuredClone(form);
        changedForm.properties.Computed.expression = 'changed'; target.body = bytes(changedForm);}
      else target.body = observation({rev: '9007199254740999'}).body;
    };
    await assert.rejects(f.observe(current, [final]), error => (error as {observations: object[]}).observations.length >= 2);
    assert.equal(f.state.writes.length, 0);
  }
  const f = fixture(), current = await f.describe();
  assert.throws(() => f.prepare({...current}), {code: 'ForeignKintoneUpdateCurrent'});
  const logical = f.prepare(current), abort = new AbortController(); abort.abort();
  await assert.rejects(f.observe(current, [logical], {signal: abort.signal}), error => (error as Error).cause === abort.signal.reason);
  assert.deepEqual(f.state.reads.map(read => read.slot), ['schema']);
});

test('kintone driver captures original ports before reentry and retains rejected physical read observations', async () => {
  const f = fixture();
  f.config.site.issueReadGrant = () => assert.fail('replacement issuer');
  f.config.authorization.authorize = () => assert.fail('replacement authorization');
  const current = await f.describe(), logical = f.prepare(current);
  f.state.readHook = (slot, target) => {if (slot === 'target') target.accepted = false;};
  await assert.rejects(f.observe(current, [logical]), value => {
    const error = value as {code: string; observations: ReadResponse[]};
    return error.code === 'KintoneUpdateReadRejected' &&
      error.observations.length === 2 && error.observations[1]?.accepted === false;
  });
  assert.equal(f.state.writes.length, 0);
});

test('kintone driver sends one exact guarded PUT and projects only actual native correlated success', async () => {
  const f = fixture(), current = await f.describe(), logical = f.prepare(current);
  await f.observe(current, [logical]); const final = f.finalize(logical);
  f.driver.recheckRequests({member: f.member, entries: [final], current});
  const sent = await f.send(current, final.request), projected = f.project({request: final.request, observation: sent.observation as Projection['observation']});
  assert.equal(projected.kind, 'typed-success-response');
  assert.ok('outcome' in projected);
  assert.deepEqual(projected.outcome, {state: 'applied', result: {record_id: identity, revision: '9007199254740995'}});
  assert.equal(f.state.writes.length, 1);
  const operation = f.state.writes[0]?.operations.get('kintone:records:update');
  assert.ok(operation);
  assert.equal(operation.method, 'PUT'); assert.equal(operation.path, '/k/v1/records.json');
  assert.deepEqual(JSON.parse(operation.body), {app: '12', records: [{id: identity, revision,
    record: {Subject: {value: 'next 東京'}, Tags: {value: ['red', 'red']}}}], upsert: false});
  for (const bad of [{statusCode: 503, body: bytes({})}, {statusCode: 200, body: bytes({records: []})},
    {statusCode: 200, body: bytes({records: [{id: '9007199254740992', revision: '8'}]})}]) {
    assert.equal(f.project({request: final.request, observation: bad}).kind, 'unclassified-response');
  }
  await assert.rejects(f.send(current, final.request, {authorization: {scope: {
    resourceOrigin: 'https://other.invalid', operation: 'kintone:records:update', connectorRegistration: 'kintone'}}}),
    {code: 'ForeignKintoneUpdateOrigin'});
  assert.equal(f.state.writes.length, 1);
});

test('kintone driver does not discard an observed write on late abort or retry a lost response', async () => {
  const f = fixture(), current = await f.describe(), logical = f.prepare(current);
  await f.observe(current, [logical]); const final = f.finalize(logical), abort = new AbortController();
  const result = await f.send(current, final.request, {signal: abort.signal,
    async callResource() {abort.abort(); return response();}});
  assert.equal(result.observation.statusCode, 200);
  const lost = Object.assign(new Error('original response lost'), {code: 'ComponentReplyLost'});
  f.state.writeError = lost;
  await assert.rejects(f.send(current, final.request), error => error === lost);
  assert.equal(f.state.writes.length, 1, 'one explicit send call; no automatic retry');
});

test('kintone driver cold restoration binds original claims, values, member indexes and complete request without I/O', async () => {
  const warm = fixture(), current = await warm.describe(), logical = warm.prepare(current);
  await warm.observe(current, [logical]); const final = warm.finalize(logical);
  const entry = warm.driver.recoveryEntry({member: warm.member, current, entries: [final]});
  const cold = fixture(), input = cold.recover(entry, final.requestCid), restored = cold.driver.recoverRequests(input);
  const request = restored.requests[0]?.[0];
  assert.ok(request);
  assert.equal(cold.driver.requestCid(request), final.requestCid);
  cold.driver.assertRequestFinalized(request, cid('c'));
  assert.deepEqual(cold.driver.requestFacts(request), {value, target: identity});
  for (const mutate of [x => {x.recorded.members[0].claims[0].canonicalRequestCid = cid('8');},
    x => {x.requestTags[0][0] = cid('9');}, x => {x.memberIndexes = [0,0];},
    x => {x.body.effects[0].changes[0].after.value!.Subject = 'different';},
    x => {x.durable.connectorRecovery.push({...x.durable.connectorRecovery[0]});},
    x => {const saved = JSON.parse(x.durable.connectorRecovery[0].wire); saved.binding.appId = '13';
      const wire = encode(saved);
      const foreign = {...entry, wire, observationCid: 'sha256:' + createHash('sha256').update(wire).digest('hex')};
      x.durable.connectorRecovery[0] = foreign as typeof x.durable.connectorRecovery[0];},
  ] satisfies ((input: Recovery) => void)[]) {const changed = cold.recover(entry, final.requestCid); mutate(changed);
    assert.throws(() => cold.driver.recoverRequests(changed));}
  assert.equal(cold.state.decisions.length, 0); assert.equal(cold.state.reads.length, 0); assert.equal(cold.state.writes.length, 0);
});

test('kintone driver delegates only the actual matching original Checkpoint physical binding', () => {
  const f = fixture(), physical = {version: KINTONE_UPDATE_TARGET_VERSION, site_binding_cid: cid('a'),
    generation_cid: cid('b'), effect_id: f.member.effectId, member_index: 0,
    mapping_ref: f.member.mapping.mappingRef, mapping_cid: f.member.mapping.mappingCid, resource: 'inquiries',
    effect_kind: 'update', key: '$id', fields: ['Computed', 'Subject', 'Tags']};
  const decision = recordCheckpointApproval(Object.freeze({componentDecision: true}), {physicalBindings: [physical]});
  assert.strictEqual(f.driver.admitTargetReadApproval({member: f.member, decision}), decision);
  const [admission] = f.state.admitted;
  assert.ok(admission);
  assert.strictEqual(admission.binding, physical);
  assert.equal(admission.operation, 'kintone:records:target-read');
  assert.throws(() => f.driver.admitTargetReadApproval({member: f.member, decision: {...decision}}),
    {code: 'KintoneTargetReadApprovalNotAdmitted'});
  const changed = recordCheckpointApproval(Object.freeze({}), {physicalBindings: [{...physical, key: 'record_number'}]});
  assert.throws(() => f.driver.admitTargetReadApproval({member: f.member, decision: changed}),
    {code: 'KintoneTargetReadApprovalNotAdmitted'});
  assert.equal(f.state.admitted.length, 1); assert.equal(f.state.grants.length, 0);
});

test('kintone cold member refuses nested foreign binding before canonical recursion or I/O', async () => {
  const warm = fixture(), current = await warm.describe(), logical = warm.prepare(current);
  await warm.observe(current, [logical]); const final = warm.finalize(logical);
  const entry = warm.driver.recoveryEntry({member: warm.member, current, entries: [final]});
  const changed = JSON.parse(entry.wire); let nested: string | {nested: unknown} = 'foreign';
  for (let index = 0; index < 200; index++) nested = {nested};
  changed.binding.appId = nested;
  const wire = JSON.stringify(changed), cold = fixture(), input = cold.recover({...entry, wire,
    observationCid: 'sha256:' + createHash('sha256').update(wire).digest('hex')}, final.requestCid);
  assert.throws(() => cold.driver.recoverRequests(input), {code: 'InvalidKintoneUpdateRecovery'});
  assert.equal(cold.state.decisions.length, 0); assert.equal(cold.state.reads.length, 0); assert.equal(cold.state.writes.length, 0);
});


test('kintone total targets follow the admitted caller bound while each native PUT remains one record', async () => {
  // Explicit per-call row DATA below is not itself admission or authority.
  // The shared owner test separately observes the same adopted Plan bound.
  const f = fixture({maxRows: 101, maxRecoveryBytes: 1000000}), current = await f.describe();
  const ids = Array.from({length: 101}, (_, index) => String(BigInt(identity) + BigInt(index)));
  const logical = ids.map(id => f.prepare(current, id));
  const rows = await f.observe(current, logical);
  assert.deepEqual(rows.map(row => row.identity), ids);
  const finals = logical.map(entry => f.finalize(entry));
  f.driver.recheckRequests({member: f.member, entries: finals, current});
  for (const [index, entry] of finals.entries()) {
    f.state.response = {useCid: cid('1'), statusCode: 200, body: bytes({records: [{id: ids[index], revision: '9007199254740995'}]})};
    const sent = await f.send(current, entry.request);
    const result = f.project({request: entry.request, observation: sent.observation as Projection['observation']});
    assert.ok('outcome' in result);
    assert.deepEqual(result.outcome, {state: 'applied', result: {record_id: ids[index], revision: '9007199254740995'}});
    const request = f.state.writes[index]?.operations.get('kintone:records:update');
    assert.ok(request);
    const body = JSON.parse(request.body);
    assert.equal(body.records.length, 1);
    assert.equal(body.records[0].id, ids[index]);
    assert.equal(body.records[0].revision, revision);
    assert.equal(body.upsert, false);
  }
  assert.equal(f.state.writes.length, 101);
  assert.deepEqual(f.state.grants.map(grant => grant.maxUses), [1, 202]);
  const saved = f.driver.recoveryEntry({member: f.member, current, entries: finals});
  const cold = fixture({maxRows: 101, maxRecoveryBytes: 1000000});
  const input = {maxRows: 101, durable: {connectorRecovery: [{memberIndex: 0, ...saved}]},
    members: [cold.member], requestTags: [finals.map(() => cid('c'))],
    recorded: {members: [{claims: finals.map(entry => ({canonicalRequestCid: entry.requestCid}))}]},
    body: {effects: [{changes: ids.map(id => ({after: {value}, target_row_identity: id}))}]}};
  const recovered = cold.driver.recoverRequests(input);
  assert.deepEqual(recovered.requests[0]?.map(request => cold.driver.requestFacts(request).target), ids);
  assert.equal(cold.state.reads.length + cold.state.writes.length, 0);
  assert.throws(() => cold.driver.recoverRequests({...input, maxRows: 100}), {code: 'InvalidKintoneUpdateRecovery'});
  assert.throws(() => f.driver.recheckRequests({member: f.member, entries: [...logical, logical[0]!], current}),
    {code: 'InvalidKintoneUpdateRequests'});
  const missing = fixture(); delete (missing.describeOptions as {maxRows?: number}).maxRows;
  await assert.rejects(missing.describe(), {code: 'InvalidKintoneUpdateRequests'});
  assert.equal(missing.state.reads.length, 0);
});
