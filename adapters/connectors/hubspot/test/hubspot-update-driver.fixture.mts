import {fixtureHttpCredential, fixtureHttpValidation} from '../../../host-common/fixtures/credential-http.fixture.mjs';
import {invokeDeclaredRowUpdate, ownInvocationAuthorization,
  withDeclaredUpdateTargetReads} from '../../../host-common/owned-invocation-context.mjs';
// Real provider constructors/decoders with explicit Account/Site/physical
// ports. The common Host owns actual approval, Ledger claims and cleanup;
// these tests do not manufacture their acceptance or send to a real service.
import assert from 'node:assert/strict';
import test from 'node:test';
import {createHash} from 'node:crypto';
import * as common from '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {runtimeField} from '../../../host-common/compiler-binding.generated.mjs';
import {checked} from '../../../host-common/runtime-result.mjs';
import {runtimeCore} from '../../../host-common/runtime-core.mjs';
import {recordCheckpointApproval} from '../../../host-common/checkpoint-approval.mjs';
import {credentialInvocationBindingKeys} from '../../../host-common/credential-scope-fields.generated.mjs';
import {hubspotUpdateDriver, HUBSPOT_UPDATE_TARGET_VERSION} from '../host/hubspot-update-driver.mjs';
import {hubspotUpdateRequestFixture} from './hubspot-update-request.fixture.mjs';
import type {HubSpotReadSlot} from '../host/hubspot-update-observations.mjs';
import type {HubSpotResponse} from '../site/hubspot-account-read.mjs';

type Runtime = Parameters<typeof hubspotUpdateRequestFixture>[0] & Pick<
  typeof import('../../../../_build/js/release/build/connectors/hubspot/host_node/host_node.js'), 'hubspotProjectRecordRead'>;
type Driver = ReturnType<typeof hubspotUpdateDriver>;
type Describe = Parameters<Driver['describe']>[0];
type Observe = Parameters<Driver['observeTargets']>[0];
type Entry = Observe['entries'][number];
type Current = Observe['current'];
type ReadChild = Describe['readChild'];
type ReadInput = Parameters<ReadChild>[1];
type Operations = ReadonlyMap<string, Readonly<{method: string; path: string; body?: string}>>;
type WriteInput = Readonly<{operations: Operations}>;
type ReadResponse = Pick<{ -readonly [Field in keyof HubSpotResponse]: HubSpotResponse[Field] },
  'accepted' | 'statusCode' | 'body'>;
type GrantFacts = Readonly<{resource: string; operation: string; maxUses: number}>;
type SavedEntry = ReturnType<Driver['recoveryEntry']> & Readonly<{expectedRequestCid: string}>;
type FixtureState = {
  gateCalls: Readonly<{resource: string}>[];
  grants: GrantFacts[];
  issued: WeakSet<object>;
  physical: {authorization: unknown; input: ReadInput; row: number; slot: HubSpotReadSlot}[];
  writes: WriteInput[];
  denied: string | undefined;
  admit: {decision: unknown; binding: unknown; operation: string}[];
  targetUses: number[];
  response: ReturnType<typeof response>;
  writeError: Error | undefined;
  readResponseHook?: (slot: HubSpotReadSlot, response: ReadResponse) => void;
};

const cid = (unit: string) => 'sha256:' + unit.repeat(64);
const origin = 'https://hubspot.invalid', id = '9007199254740993', tag = cid('c');
const value: Readonly<{amount: string; tags: string[]}> = Object.freeze({amount: '9007199254740993.0100000000', tags: ['a', 'b']});
const properties = {results: [
  {name: 'amount', type: 'number', fieldType: 'number', calculated: false, modificationMetadata: {readOnlyValue: false}},
  {name: 'tags', type: 'enumeration', fieldType: 'checkbox', calculated: false,
    modificationMetadata: {readOnlyValue: false}, options: [{value: 'a'}, {value: 'b'}]},
  {name: 'actql_request_id', type: 'string', fieldType: 'text', calculated: false, modificationMetadata: {readOnlyValue: false}},
]};
const response = () => ({useCid: cid('1'), statusCode: 200, accepted: true,
  body: Buffer.from(JSON.stringify({status: 'COMPLETE', results: [{id, archived: false, properties: {}}]}))});
const canonical = (data: unknown): string => data !== null && typeof data === 'object'
  ? Array.isArray(data) ? '[' + data.map(canonical).join(',') + ']'
    : '{' + Object.keys(data).sort().map(key => JSON.stringify(key) + ':' + canonical((data as Record<string, unknown>)[key])).join(',') + '}'
  : JSON.stringify(data);
const rehash = (entry: {wire: string}) => ({...entry, observationCid: 'sha256:' + createHash('sha256').update(entry.wire).digest('hex')});
const updateAuthorization = (resourceOrigin: string) => ownInvocationAuthorization({grant: {}, useId: 'original-write',
  scope: {...Object.fromEntries(credentialInvocationBindingKeys.map(key => [key, 'same'])),
    resourceOrigin, operation: 'hubspot:objects:batch-update'}});
function fixture(moon: Runtime, {maxRows = 10, responseRows = 10} = {}) {
  const native = hubspotUpdateRequestFixture(moon), selected = Object.freeze({...native.installed,
    fields: Object.freeze(['amount', 'tags'])});
  const member = Object.freeze({...native.member, effectId: 'update-companies', memberIndex: 0}) as Describe['member'];
  const state: FixtureState = {gateCalls: [], grants: [], issued: new WeakSet(), physical: [], writes: [], denied: undefined, admit: [], targetUses: [],
    response: response(), writeError: undefined};
  const site = {
    issueReadGrant(facts: GrantFacts) {
      assert.strictEqual(this, site); state.grants.push(facts);
      const original = Object.freeze({grant: Object.freeze({original: state.grants.length}),
        scope: Object.freeze({operation: facts.operation, resourceOrigin: origin})});
      state.issued.add(original);return original;
    },
    admitCheckpointEffectTargetRead(decision: unknown, binding: unknown, operation: string) {
      assert.strictEqual(this, site); state.admit.push({decision, binding, operation}); return decision;
    },
  };
  const authorization = {async authorize(boundary: string, tuple: Readonly<{resource: string}>, options: Readonly<{subjectCid: string}>) {
    assert.strictEqual(this, authorization); assert.equal(boundary, 'acquisition');
    assert.match(options.subjectCid, /^sha256:/u);
    state.gateCalls.push(tuple); return Object.freeze({action: tuple.resource === state.denied ? 'deny' : 'dispatch', tuple});
  }};
  const readLimits = {maxResponseBytes: 30000, maxRequestBytes: 10000, maxNodes: 3000, maxDepth: 24,
    maxProperties: 100, maxNameUnits: 256, maxRows: responseRows, maxColumns: 10, maxCursorUnits: 256,
    maxValueNodes: 3000, maxValueTextBytes: 8192, maxOutputBytes: 10000, maxOutputNodes: 3000,
    maxOutputDepth: 24, maxRequestNodes: 3000, maxRequestDepth: 24};
  const writeLimits = {maxResponseBytes: 30000, maxNodes: 3000, maxDepth: 24, maxRows: 1, maxRequestBytes: 20000};
  const config = {moon, site, authorization, connection: 'hubspot:hubspot', origin, portalId: '7', connectorId: 'hubspot',
    secretPath: 'HUBSPOT_TEST_TOKEN',
    siteBindingCid: cid('a'), generationCid: cid('b'), installedFor: () => selected,
    metadataResources: {account: 'account', properties: 'properties'}, requestLimits: native.limits, requestValidation: fixtureHttpValidation,
    readLimits, writeLimits, maxRows, maxMembers: 5, maxRecoveryBytes: 200000};
  const driver = hubspotUpdateDriver(config as unknown as Parameters<typeof hubspotUpdateDriver>[0]);
  const describeOptions: Describe = {member, runInvocationCid: cid('d'), dispatchRequestCid: cid('e'),
    controlConstruction(receiver, method, args) {return Reflect.apply(method, receiver, args);},
    async readChild(authorization, input, row, slot, project) {
      assert.strictEqual(input.grant, (authorization as {grant: unknown}).grant);
      state.physical.push({authorization, input, row, slot});
      await input.currentBeforeSend!();
      const targetId = slot === 'target' ? JSON.parse([...(input.operations as Operations).values()][0].body!).inputs[0].id : id;
      const response = {accepted: true, statusCode: 200, body: Buffer.from(JSON.stringify(
        slot === 'account' ? {portalId: 7} : slot === 'target'
          ? {status: 'COMPLETE', results: [{id: targetId, archived: false, updatedAt: '2026-11-07T00:00:00.000Z',
            properties: {amount: '1', tags: 'a'}}]} : properties))};
      state.readResponseHook?.(slot, response);
      return project(response as HubSpotResponse);
    }};
  const describe = () => driver.describe(describeOptions);
  const prepare = (current: Current, selector = id) => {
    const logical = driver.prepareRequest({member, current, value, selector});
    return {logical, finalized: driver.finalizeRequest({member, request: logical.request, requestTag: tag} as
      Parameters<Driver['finalizeRequest']>[0])};
  };
  const send = (current: Current, request: unknown, authorization: unknown = updateAuthorization(origin)) => invokeDeclaredRowUpdate(driver, {
    member, current, request, credential: {...fixtureHttpCredential, binding: {}}, authorization,
    async callResource(input: WriteInput) {
      state.writes.push(input);
      if (state.writeError) throw state.writeError;
      return state.response;
    }}, 'hubspot:objects:batch-update', {phase: 'write',
    maxRequestBytes: writeLimits.maxRequestBytes, maxResponseBytes: writeLimits.maxResponseBytes,
    maxTargetBytes: '/crm/v3/objects/companies/batch/update'.length});
  const recover = (entry: SavedEntry) => ({durable: {connectorRecovery: [{memberIndex: 0, ...entry}]},
    members: [member], body: {effects: [{changes: [{after: {value}, target_row_identity: id}]}]},
    recorded: {members: [{claims: [{canonicalRequestCid: entry.expectedRequestCid}]}]}, requestTags: [[tag]]});
  return {driver, member, state, config, describeOptions, selected, prepare, send, describe, recover};
}

export function registerHubSpotUpdateDriverTests(moon: Runtime) {
  test('HubSpot registered recovery projects the saved row lent in approved dispatch order', async () => {
    const f = fixture(moon);
    const current = await f.describe();
    const {logical} = f.prepare(current);
    const intended = f.driver.requestFacts(logical.request).value;
    assert.deepEqual(intended, value);
    const targetAuthorization = Object.freeze({grant: {}, useId: 'registered-target'});
    const [target] = await f.driver.observeTargets({member: f.member, entries: [logical], current,
      readChild: f.describeOptions.readChild, authorizationForRow: () => targetAuthorization});
    const footprint = f.driver.footprint({member: f.member});
    const effect = runtimeCore(common).effectApplicationControl;
    const invocationCid = f.describeOptions.runInvocationCid;
    const contextCid = 'sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a';
    const scope = effect.logicalRequestScope(cid('5'), 'hubspot-registered-recovery', 128);
    const draft = {
      version: 'actql-effect-preview/0.1', sensitivity: 'private', retention_class: 'authority-evidence',
      encryption_required: true, program_semantics_cid: cid('a'), program_definition_cid: cid('a'),
      invocation_cid: invocationCid, run_identity_cid: cid('a'), compiled_plan_cid: cid('a'), check_environment_cid: cid('a'),
      authoring_context: {version: 'actql-authoring-context/0.1', program_definition_cid: cid('a'),
        annotations: [], authoring_context_cid: contextCid},
      barrier_provenance_cids: [], model_derived: false, model_task_contract_cids: [], model_invocation_evidence_cids: [],
      model_response_artifact_cids: [], executed: false, effect_preview_cid: cid('a'),
      effects: [{effect_id: f.member.effectId, effect_kind: 'update', target: 'connector://hubspot/companies',
        mapping: f.member.mapping.mappingRef, resolved_mapping_contract_cid: f.member.mapping.mappingCid,
        effect_identity_cid: cid('a'), preview_strength: 'full_diff', source_binding_cid: f.config.siteBindingCid,
        capability_evidence_cid: cid('a'), authority_scope_cid: cid('5'),
        write_footprint: {kind: 'opaque', provider_namespace: footprint.providerNamespace,
          provider_boundary_cid: footprint.boundaryCid, resource_kind: footprint.resourceKind,
          resource_identity_scheme_cid: cid('6'), provider_object_identity_cids: []},
        count: 1, max_items: 1, required_permissions: ['write'], approval: 'required',
        on_item_failure: 'halt', executed: false, row_order: [], effect_member_preview_cid: cid('a'),
        changes: [{target_row_identity: target.identity, target_guard: {state: 'version', version_cid: target.versionCid},
          intended_changes: {state: 'present', value: intended}, before: {state: 'present', value: target.before},
          after: {state: 'present', value: intended}, row_preview_cid: cid('a'), row_idempotency_key: cid('a')}]}],
    };
    assert.ok('clientProgramAuthorEffectPreview' in common && typeof common.clientProgramAuthorEffectPreview === 'function');
    const authored = checked(common.clientProgramAuthorEffectPreview(canonical(draft), cid('a'), contextCid,
      scope, 100_000, 1000, 24, 1, 1, 128, 8, 3));
    const wire = runtimeField(authored, 0), keys = runtimeField(authored, 1);
    assert.ok(typeof wire === 'string' && Array.isArray(keys) && Array.isArray(keys[0]) && keys[0].length === 1);
    const dispatchKeyCid = effect.dispatchKeyCid(keys[0][0]);
    assert(effect.admitPreviewIdentity(wire, cid('a'), contextCid, scope, keys, 100_000, 1000, 24));
    const entry = f.driver.finalizeRequest({request: logical.request, requestTag: dispatchKeyCid});
    const recovery = {...f.driver.recoveryEntry({member: f.member, entries: [entry],
      registeredRequestTags: [dispatchKeyCid]}), memberIndex: 0};
    const cold = fixture(moon);
    // Native's saved-row loan is exercised by the MoonBit admission tests.
    // This fixture lends the captured row facts to the physical projector.
    const saved: unknown = JSON.parse(recovery.wire).requests[0];
    assert(typeof saved === 'string');
    const captured = JSON.parse(saved);
    const approved = {logical_cid: captured.logicalCid, request_cid: captured.requestCid,
      dispatch_key_cid: captured.requestTag, body: captured.body,
      value_wire: captured.logical.valueWire, selector_wire: captured.logical.selectorWire};
    const requested: number[] = [];
    const input = {member: cold.member, rows: [{sourceIndex: 0, dispatchKeyCid}],
      savedRequest(ordinal: number) {requested.push(ordinal); return ordinal === 0 ? approved : undefined;}};
    const recovered = cold.driver.recoverRegisteredCatalog(input);
    const [restored] = recovered.requestRows;
    assert.equal(cold.driver.requestCid(restored), entry.requestCid);
    assert.deepEqual(cold.driver.requestFacts(restored), f.driver.requestFacts(entry.request));
    cold.driver.assertRequestFinalized(restored, dispatchKeyCid);
    assert.deepEqual(requested, [0]);
    assert.throws(() => cold.driver.recoverRegisteredCatalog({...input, savedRequest: () => undefined}),
      {code: 'ForeignHubSpotUpdateRecovery'});
    assert.throws(() => cold.driver.recoverRegisteredCatalog({...input, rows: [{sourceIndex: 0, dispatchKeyCid: cid('9')}]}),
      {code: 'HubSpotUpdateRecoveryMismatch'});
    assert.throws(() => cold.driver.recoverRegisteredCatalog({...input,
      savedRequest: () => ({...approved, body: '{}'})}), {code: 'HubSpotUpdateRecoveryMismatch'});
    assert.throws(() => cold.driver.recoverRegisteredCatalog({...input,
      savedRequest: () => ({...approved, request_cid: cid('9')})}), {code: 'HubSpotUpdateRecoveryMismatch'});
    const http = cold.driver.registeredCatalogHttp;
    const account = {slot: 'account', operation: 'hubspot:account:details', resource: 'account', checksTarget: false};
    const schema = {slot: 'schema', operation: 'hubspot:properties:read', resource: 'properties', checksTarget: false};
    const subject = {slot: 'target', operation: 'hubspot:objects:batch-read', resource: 'companies', checksTarget: true};
    const describe = (scope: typeof account) => http.describe!('companies', recovered.observation, [restored], scope);
    const observe = (scope: typeof account) => http.target(restored, scope, recovered.observation);
    const accept = (read: ReturnType<typeof observe>, body: unknown) => {
      const bytes = Buffer.from(JSON.stringify(body));
      const prepare = read.responsePreparation;
      try {
        if (prepare) {
          const geometry = prepare.prepare(bytes);
          assert.equal(geometry.length, 12);
        }
        return read.project({useCid: cid('1'), statusCode: 200, body: bytes}, []);
      } finally {
        prepare?.retire();
      }
    };
    assert.equal(http.secretPath, 'HUBSPOT_TEST_TOKEN');
    assert.throws(() => describe({...schema, resource: 'companies'}), {code: 'ForeignHubSpotUpdateRecovery'});
    assert.throws(() => observe(subject), {code: 'ForeignHubSpotUpdateRecovery'});
    assert.deepEqual(accept(describe(account), {portalId: 7}), {targetCurrent: true});
    const readSchema = describe(schema);
    assert.equal(readSchema.path, '/crm/v3/properties/companies');
    assert.deepEqual(accept(readSchema, properties), {targetCurrent: true});
    assert.throws(() => accept(readSchema, properties), {code: 'HubSpotPropertyResponseAlreadyPrepared'});
    assert.deepEqual(accept(observe(account), {portalId: 7}), {targetCurrent: true});
    assert.deepEqual(accept(observe({...schema, slot: 'schema-before'}), properties), {targetCurrent: true});
    const readTarget = observe(subject);
    assert.equal(readTarget.path, '/crm/v3/objects/companies/batch/read');
    assert.deepEqual(accept(readTarget, {status: 'COMPLETE', results: [{id, archived: false,
      updatedAt: '2026-11-07T00:00:00.000Z', properties: {amount: '1', tags: 'a'}}]}), {versionCid: target.versionCid});
    assert.deepEqual(accept(observe({...schema, slot: 'schema-after'}), properties), {targetCurrent: true});
    let checkedCurrent = 0;
    const write = http.write(restored, () => {checkedCurrent++;});
    assert.equal(checkedCurrent, 1);
    assert.equal(write.path, '/crm/v3/objects/companies/batch/update');
    assert.equal(JSON.parse(write.body).inputs[0].properties.actql_request_id, dispatchKeyCid);
    assert.deepEqual(cold.state.grants, []);
    assert.deepEqual(cold.state.physical, []);
    assert.deepEqual(cold.state.writes, []);
  });

  test('HubSpot metadata uses the shared Grant frame without borrowing Receipt construction or bypassing denial', async () => {
    for (const denied of [false, true]) {
      const f = fixture(moon), selected: GrantFacts[] = [];
      if (denied) f.state.denied = 'account';
      const construction = Object.assign(() => assert.fail('metadata Grant must not enter full Receipt frame'), {
        grant<Args extends readonly unknown[], Result>(receiver: unknown, method: (...args: Args) => Result, args: Args) {
          selected.push(args[0] as GrantFacts);
          assert.equal(receiver, undefined);
          assert.equal(args.length, 1);
          return Reflect.apply(method, receiver, args);
        },
      });
      const flight = f.driver.describe({...f.describeOptions, controlConstruction: construction});
      if (denied) await assert.rejects(flight, {code: 'HubSpotMetadataReadDenied'});
      else {
        assert(await flight);
        assert.deepEqual(selected.map(facts => facts.resource), ['account', 'properties']);
        assert.deepEqual(f.state.physical.map(entry => entry.slot), ['account', 'schema']);
        assert(f.state.physical.every(entry => f.state.issued.has(entry.authorization as object)));
      }
      assert.equal(selected.length, denied ? 0 : 2);
      assert.equal(f.state.grants.length, denied ? 0 : 2);
      assert.equal(f.state.writes.length, 0);
    }
  });

  test('HubSpot managed metadata preserves the exact Site issuer original before adding useId', async () => {
    const f = fixture(moon), seen: {authorization: unknown; useId: unknown; slot: HubSpotReadSlot}[] = [];
    const readChild: ReadChild = async (authorization, input, row, slot, project) => {
      if (!f.state.issued.has(authorization as object)) throw Object.assign(new Error('RowSourceAuthorizationPurposeUnavailable'),
        {code:'RowSourceAuthorizationPurposeUnavailable'});
      assert.equal(Object.hasOwn(authorization as object,'useId'),false);
      assert.equal(typeof input.useId,'string');assert.strictEqual(input.grant,(authorization as {grant: unknown}).grant);
      seen.push({authorization,useId:input.useId,slot});
      return await f.describeOptions.readChild(authorization,input,row,slot,project);
    };
    const current = await f.driver.describe({...f.describeOptions,readChild});
    assert(current);assert.deepEqual(seen.map(x=>x.slot),['account','schema']);
    assert.notStrictEqual(seen[0].authorization,seen[1].authorization);
    assert.notEqual(seen[0].useId,seen[1].useId);assert.equal(f.state.writes.length,0);
  });

  test('HubSpot installed one-response decoder preserves two serial targets under the original member row bound', async () => {
    const decoderBounds: number[] = [];
    const counted = {...moon, hubspotProjectRecordRead(...args: Parameters<Runtime['hubspotProjectRecordRead']>) {
      decoderBounds.push(args[5]); return moon.hubspotProjectRecordRead(...args);
    }};
    const f = fixture(counted, {maxRows: 2, responseRows: 1}), current = await f.describe();
    const ids = [id, '9007199254740994'];
    const entries = ids.map(selected => f.prepare(current, selected).finalized);
    const grants = ids.map((_, row) => Object.freeze({grant: Object.freeze({row}), useId: 'target-' + row}));
    const observe = (selectedEntries: readonly Entry[]) => withDeclaredUpdateTargetReads({
      readChild: f.describeOptions.readChild as Parameters<typeof withDeclaredUpdateTargetReads>[0]['readChild'],
      rowCount: selectedEntries.length, validation: fixtureHttpValidation,
      operation: 'hubspot:objects:batch-read', slot: {slot: 'target',
        maxRequestBytes: f.config.readLimits.maxRequestBytes, maxResponseBytes: f.config.readLimits.maxResponseBytes},
      authorizationForRow(row) {f.state.targetUses.push(row); return grants[row];},
    }, readTarget => f.driver.observeTargets({member: f.member, entries: selectedEntries, current,
      readChild: f.describeOptions.readChild, readTarget} as Observe));
    const rows = await observe(entries);
    assert.deepEqual(rows.map(row => row.identity), ids);
    assert.deepEqual(decoderBounds, [1, 1]);
    assert.deepEqual(f.state.targetUses, [0, 1]);
    assert.deepEqual(f.state.physical.filter(p => p.slot === 'target').map(p => p.authorization), grants);
    assert.deepEqual(f.state.physical.map(p => p.slot), ['account', 'schema',
      'account', 'schema-before', 'target', 'schema-after', 'account', 'schema-before', 'target', 'schema-after']);
    assert.equal(f.state.grants.length, 4);
    const account = f.state.physical.filter(p => p.slot === 'account').slice(1);
    const properties = f.state.physical.filter(p => p.slot === 'schema-before' || p.slot === 'schema-after');
    assert(account.every(p => p.authorization === account[0]!.authorization));
    assert(properties.every(p => p.authorization === properties[0]!.authorization));
    assert.notEqual(account[0]!.authorization, properties[0]!.authorization);
    assert.equal(new Set(f.state.physical.map(p => p.input.useId)).size, 10);
    const before = f.state.physical.length;
    await assert.rejects(observe([...entries, entries[0]]),
      {code: 'ForeignHubSpotUpdateCurrent'});
    assert.equal(f.state.physical.length, before);
    const bad = fixture(counted, {maxRows: 2, responseRows: 1}), badCurrent = await bad.describe();
    const entry = bad.prepare(badCurrent).finalized;
    bad.state.readResponseHook = (slot, response) => {
      if (slot !== 'target') return;
      const body = JSON.parse(response.body as unknown as string); body.results.push(body.results[0]);
      response.body = Buffer.from(JSON.stringify(body));
    };
    await assert.rejects(bad.driver.observeTargets({member: bad.member, entries: [entry], current: badCurrent,
      readChild: bad.describeOptions.readChild, authorizationForRow: () => grants[0]}));
    assert.equal(bad.state.physical.at(-1)!.slot, 'target');
    assert.equal(f.state.writes.length, 0); assert.equal(bad.state.writes.length, 0);
  });

  test('HubSpot metadata grant reuse preserves a later physical read denial', async () => {
    const f = fixture(moon), current = await f.describe();
    const entries = [id, '9007199254740994'].map(selected => f.prepare(current, selected).finalized);
    const original = Object.freeze({grant: {}, useId: 'first-target'});
    f.state.readResponseHook = slot => {
      if (slot === 'schema-before' && f.state.physical.some(read => read.slot === 'target')) {
        f.state.denied = 'properties';
      }
    };
    await assert.rejects(f.driver.observeTargets({member: f.member, entries, current,
      readChild: f.describeOptions.readChild, authorizationForRow(row) {
        assert.equal(row, 0, 'the denied row has no physical target read');
        return original;
      }}), {code: 'HubSpotMetadataReadDenied'});
    assert.equal(f.state.physical.filter(read => read.slot === 'target').length, 1);
    assert.equal(f.state.grants.length, 4);
    assert.equal(f.state.writes.length, 0);
  });

  test('HubSpot driver keeps the original Site and Account methods captured before later reentry', async () => {
    const f = fixture(moon);
    f.config.site.issueReadGrant = () => {throw new Error('Substituted Site issuer');};
    f.config.authorization.authorize = () => {throw new Error('Substituted Account gate');};
    const current = await f.describe();
    const {finalized} = f.prepare(current);
    const originalTarget = Object.freeze({grant: {}, useId: 'original-target'});
    const rows = await f.driver.observeTargets({member: f.member, entries: [finalized], current,
      readChild: f.describeOptions.readChild, authorizationForRow: () => originalTarget});
    assert.equal(rows[0].identity, id); assert.equal(f.state.grants.length, 4);
    assert.equal(f.state.writes.length, 0);
  });

  test('HubSpot row driver preserves separate metadata grants and original same-row target authorization', async () => {
    const f = fixture(moon), current = await f.describe(), {finalized} = f.prepare(current);
    const originalTarget = Object.freeze({grant: {}, useId: 'same-target'});
    const rows = await f.driver.observeTargets({member: f.member, entries: [finalized], current,
      readChild: f.describeOptions.readChild,
      authorizationForRow(row) {f.state.targetUses.push(row); return originalTarget;}});
    assert.deepEqual(f.state.targetUses, [0]); assert.equal(rows[0].identity, id);
    assert.deepEqual(rows[0].before, {amount: '1.0000000000', tags: ['a']});
    assert.deepEqual(f.state.grants.map(g => [g.resource, g.operation, g.maxUses]), [
      ['account', 'hubspot:account:details', 33], ['properties', 'hubspot:properties:read', 63],
      ['account', 'hubspot:account:details', 33], ['properties', 'hubspot:properties:read', 63],
    ]);
    assert.strictEqual(f.state.physical.find(p => p.slot === 'target')!.authorization, originalTarget);
    assert(f.state.gateCalls.every(tuple => ['account', 'properties'].includes(tuple.resource)));
    assert.equal(new Set(f.state.physical.map(p => p.input.useId)).size, 6);
    assert.equal(f.state.writes.length, 0);
  });

  test('HubSpot row driver denied metadata cannot borrow the target approval or send any request', async () => {
    for (const denied of ['account', 'properties']) {
      const f = fixture(moon); f.state.denied = denied;
      await assert.rejects(f.describe(), {code: 'HubSpotMetadataReadDenied'});
      assert.equal(f.state.physical.length, denied === 'account' ? 0 : 1);
      assert.equal(f.state.grants.length, denied === 'account' ? 0 : 1);
      assert.equal(f.state.writes.length, 0); assert.equal(f.state.admit.length, 0);
    }
  });

  test('HubSpot row driver sends one exact finalized batch only and projects a complete correlated Native success', async () => {
    const f = fixture(moon), current = await f.describe(), {logical, finalized} = f.prepare(current);
    f.driver.assertRequestFinalized(finalized.request, tag);
    f.driver.recheckRequests({member: f.member, entries: [finalized], current});
    const sent = await f.send(current, finalized.request);
    assert.equal(f.state.writes.length, 1);
    const [[operation, http]] = [...f.state.writes[0].operations];
    assert.equal(operation, 'hubspot:objects:batch-update'); assert.equal(http.method, 'POST');
    assert.equal(http.path, '/crm/v3/objects/companies/batch/update');
    assert.deepEqual(JSON.parse(http.body!), {inputs: [{id, objectWriteTraceId: logical.requestCid,
      properties: {actql_request_id: tag, amount: value.amount, tags: 'a;b'}}]});
    assert.equal(f.driver.capabilityRequestCid(finalized.request), logical.requestCid);
    assert.deepEqual(f.driver.project({request: finalized.request,
      observation: sent.observation as Parameters<Driver['project']>[0]['observation']}), {
      kind: 'typed-success-response', outcome: {state: 'applied', action: 'updated', result: {id}}});
    assert.throws(() => f.driver.prepareRequest({member: f.member, current: {...current}, value, selector: id}),
      {code: 'ForeignHubSpotUpdateCurrent'});
  });

  test('HubSpot row driver keeps transport errors and incomplete replies unclassified without retry', async () => {
    const f = fixture(moon), current = await f.describe(), {finalized} = f.prepare(current);
    const cause = new Error('Original reply lost'); f.state.writeError = cause;
    await assert.rejects(f.send(current, finalized.request), error => error === cause);
    assert.equal(f.state.writes.length, 1); f.state.writeError = undefined;
    for (const [statusCode, body] of [[503, '{}'], [200, '{'], [200, '{"status":"PENDING","results":[]}'],
      [200, '{"status":"COMPLETE","results":[{"id":"other","archived":false,"properties":{}}]}']] as const) {
      assert.deepEqual(f.driver.project({request: finalized.request, observation: {
        statusCode, body: Buffer.from(body)}}), {kind: 'unclassified-response'});
    }
    assert.equal(f.state.writes.length, 1);
  });

  test('HubSpot UPDATE refuses malformed authorization and an owned foreign origin before dispatch', async () => {
    const f = fixture(moon), current = await f.describe(), {finalized} = f.prepare(current);
    const resourceOrigin = 'https://foreign.invalid';
    await assert.rejects(f.send(current, finalized.request, {scope: {resourceOrigin}}),
      {code: 'InvalidOwnedInvocationContext'});
    assert.equal(f.state.writes.length, 0);
    await assert.rejects(f.send(current, finalized.request, updateAuthorization(resourceOrigin)),
      {code: 'ForeignHubSpotUpdateOrigin'});
    assert.equal(f.state.writes.length, 0);
  });

  test('HubSpot cold row driver reconstructs exact claimed requests from fresh Native originals without IO', async () => {
    const first = fixture(moon), current = await first.describe(), {finalized} = first.prepare(current);
    const entry = first.driver.recoveryEntry({member: first.member, entries: [finalized]});
    const second = fixture(moon), input = second.recover({...entry, expectedRequestCid: finalized.requestCid});
    const restored = second.driver.recoverRequests(input);
    assert.equal(restored.requests.length, 1); assert.equal(restored.requests[0]!.length, 1);
    assert.equal(second.driver.requestCid(restored.requests[0]![0]), finalized.requestCid);
    assert.deepEqual(second.driver.requestFacts(restored.requests[0]![0]), {value, target: id});
    assert.equal(second.driver.recoveryEntry({member: second.member,
      entries: [{request: restored.requests[0]![0], requestCid: finalized.requestCid}]}).wire, entry.wire);
    assert.equal(second.state.gateCalls.length, 0); assert.equal(second.state.physical.length, 0);
    assert.equal(second.state.writes.length, 0);
    assert.throws(() => second.driver.requestCid(finalized.request), {code: 'ForeignHubSpotUpdateRequest'});
    const selected = second.driver.recoverMemberRequests({...input, memberIndexes: [0]});
    assert.equal(second.driver.requestCid(selected.requests[0]![0]), finalized.requestCid);
  });

  test('HubSpot cold row driver refuses changed approved value target dispatch binding and claim rather than sending', async () => {
    const first = fixture(moon), current = await first.describe(), {finalized} = first.prepare(current);
    const entry = first.driver.recoveryEntry({member: first.member, entries: [finalized]});
    for (const mutate of [
      input => {input.body.effects[0].changes[0].after.value = {...value, amount: '2.0000000000'};},
      input => {input.body.effects[0].changes[0].target_row_identity = 'different';},
      input => {input.requestTags[0][0] = cid('f');},
      input => {input.recorded.members[0].claims[0].canonicalRequestCid = cid('f');},
      input => {const e = input.durable.connectorRecovery[0], b = JSON.parse(e.wire);
        b.binding.portalId = '8'; e.wire = canonical(b); Object.assign(e, rehash(e));},
      input => {input.durable.connectorRecovery.push(input.durable.connectorRecovery[0]);},
      input => {(input as typeof input & {memberIndexes?: number[]}).memberIndexes = [0, 0];},
    ] satisfies readonly ((input: ReturnType<typeof first.recover>) => void)[]) {
      const f = fixture(moon), input = f.recover({...entry, expectedRequestCid: finalized.requestCid}); mutate(input);
      assert.throws(() => f.driver.recoverRequests(input));
      assert.equal(f.state.gateCalls.length, 0); assert.equal(f.state.physical.length, 0); assert.equal(f.state.writes.length, 0);
    }
  });

  test('HubSpot driver delegates only the original Checkpoint binding for this exact installed member', () => {
    const f = fixture(moon), physical = {version: HUBSPOT_UPDATE_TARGET_VERSION,
      site_binding_cid: cid('a'), generation_cid: cid('b'), effect_id: f.member.effectId,
      member_index: 0, mapping_ref: f.selected.mappingRef, mapping_cid: f.selected.mappingCid,
      resource: 'companies', effect_kind: 'update', key: 'id', fields: ['amount', 'tags']};
    const decision = recordCheckpointApproval(Object.freeze({componentDecision: true}), {physicalBindings: [physical]});
    assert.strictEqual(f.driver.admitTargetReadApproval({member: f.member, decision}), decision);
    assert.strictEqual(f.state.admit[0].binding, physical);
    assert.equal(f.state.admit[0].operation, 'hubspot:objects:batch-read');
    assert.throws(() => f.driver.admitTargetReadApproval({member: f.member, decision: {...decision}}),
      {code: 'HubSpotTargetReadApprovalNotAdmitted'});
    const changed = recordCheckpointApproval(Object.freeze({}), {physicalBindings: [{...physical, fields: ['tags']}]});
    assert.throws(() => f.driver.admitTargetReadApproval({member: f.member, decision: changed}),
      {code: 'HubSpotTargetReadApprovalNotAdmitted'});
    assert.equal(f.state.admit.length, 1); assert.equal(f.state.grants.length, 0); assert.equal(f.state.writes.length, 0);
  });
}
