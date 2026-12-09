// Real Common capture, SQLite request/publication journals and the existing
// generic Row Effect. The finite observation driver below is not a Provider,
// installed kintone, token send or a new approval/cleanup Owner.
import assert from 'node:assert/strict';
import {createHash, generateKeyPairSync} from 'node:crypto';
import {mkdir, mkdtemp, readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import test from 'node:test';
import {inspect} from 'node:util';
import {checked} from '../host-common/runtime-result.mjs';
import {ExecutionAuthorizationError} from '../host-common/authorization-gate.mjs';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {canonicalJson} from './local-account-config.mjs';
import {createInstalledRowEffect} from './installed-row-effect.mjs';
import {installRowSourceAuthorization, openRowSourceCredentialSite} from './installed-row-source.mjs';
import {effectHost} from './fixtures/installed-row-effect.fixture.mjs';

const repo = new URL('../../', import.meta.url);
const cid = value => 'sha256:' + createHash('sha256').update(
  typeof value === 'string' || Buffer.isBuffer(value) ? value : canonicalJson(value)).digest('hex');
const originalRows = [{id: 'original-id', value: 'original before'}];
const program = (mapping, {kind = 'upsert', rows = originalRows} = {}) => ({
  version: 'actql/0.1', id: 'original-generic-upsert', stages: [{
    id: 'source', inputs: {}, steps: [{values: {schema: {
      id: {type: 'string', nullable: false}, value: {type: 'string', nullable: false}}, rows}, as: 'selected'}],
    results: {rows: {from: 'selected', fields: ['id', 'value']}},
    effects: {save: {[kind]: {target: mapping.target_ref, mapping: mapping.mapping_ref,
      from: {result: 'rows'}, ...(kind === 'create' ? {} : {
        [kind === 'upsert' ? 'key' : 'id']: 'id',
        ...(kind === 'delete' ? {} : {set: {id: {field: 'id'}, value: {field: 'value'}}}),
      })}}},
  }], results: {answer: {from: {stage: 'source', result: 'rows'}}}});

async function fixture(t, {kind = 'upsert', observation = 'absent', targetSubstitution = false} = {}) {
  const parent = new URL('../../_build/generic-row-upsert-fixtures/', import.meta.url);
  await mkdir(parent, {recursive: true});
  const root = await mkdtemp(join(parent.pathname, 'capture-'));
  const closes = [], state = {observation, grants: [], readDecisions: [], observations: 0,
    sends: 0, version: cid('original version')};
  const creating = kind === 'create';
  const checkedRows = [];
  let site;
  t.after(async () => {
    const errors = [];
    for (const close of closes.reverse()) try {await close();} catch (cause) {errors.push(cause);}
    try {site?.close();} catch (cause) {errors.push(cause);}
    t.diagnostic(`Retained owned generic UPSERT capture: ${root}`);
    if (errors.length) throw new AggregateError(errors, 'OriginalDeleteCaptureCleanupUnconfirmed');
  });
  // Explicit trusted test installation DATA, admitted by the real Common
  // checker below. No vendor uniqueness, remote observation or grant is
  // inferred from these independently authored schema/Mapping declarations.
  const manifest = {version: 'actql-connectors/0.1', connectors: [
    {connector: 'fixture', connector_id: 'archive', connector_version: 'fixture-1'}]};
  const catalog = {schema: 'actql.connector_catalog/0.1', connector_id: 'archive',
    connector_version: 'fixture-1', commands: [], contracts: [], source_views: []};
  const schema = {type: 'object', nullable: false, additional_properties: false,
    fields: {id: {type: 'string', nullable: false}, value: {type: 'string', nullable: false}}};
  const preimage = {schema: 'actql.mapping_contract/0.1', version: 'fixture-1',
    mapping_ref: 'mapping:fixture.upsert.v1', target_ref: 'connector://archive/records',
    connector_manifest_cid: cid(manifest.connectors[0]), target_schema: schema,
    target_schema_identity: cid(schema), resource_identity_cid: cid('fixture record identities'),
    primary_identity: 'id', required_fields: ['id', 'value'], writable_fields: ['id', 'value'],
    required_permissions: [], minimum_approval: 'required', conversions: [],
    row_mapping: {id: {field: 'id', null_behavior: 'reject'}, value: {field: 'value', null_behavior: 'reject'}},
    permission_rules: [{effect_kind: kind, permissions: ['fixture:upsert'],
      selector_class: creating ? 'none' : kind === 'upsert' ? 'key' : 'id', write_fields: kind === 'delete' ? [] : ['id', 'value']}]};
  const mapping = {...preimage, mapping_contract_cid: cid(preimage)};
  const {evidence_bundle_cid: _, ...base} = JSON.parse(await readFile(new URL('spec/local-check-environment.json', repo)));
  const environment = {...base, connector_manifest: manifest,
    connector_catalogs: [{...catalog, catalog_cid: cid(catalog)}], mapping_contracts: [mapping]};
  const environmentWire = canonicalJson({...environment, evidence_bundle_cid: cid(environment)});
  const accountConfiguration = canonicalJson({version: 'actql-execution-account-config/0.1',
    account_id: 'original-upsert-fixture', entries: [{entry_id: 'reads', outcome: 'allow',
      principal: {all: true}, connection: {any_of: ['fixture:archive']},
      resource: {any_of: ['records']}, operation: {any_of: ['read']}, exclusions: []}]});
  const authorization = await installRowSourceAuthorization({root, principalId: 'principal-a',
    connectorRegistration: 'fixture', accountConfiguration});
  const authority = generateKeyPairSync('ed25519');
  const key = join(root, 'credential.key');
  await writeFile(key, authority.privateKey.export({format: 'pem', type: 'pkcs8'}), {mode: 0o600});
  const runtimeBundleCid = cid(await readFile(new URL('_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', repo)));
  site = await openRowSourceCredentialSite({profile: {credentialPrivateKeyPath: key,
    credentialAuthorityId: 'fixture-authority', credentialKeyId: 'fixture-key',
    journalRoot: join(root, 'credential-journal'), resourceOrigin: 'https://fixture.invalid',
    namespaceId: 'namespace-a', environment: 'test', siteKey: 'original-site', siteGeneration: 1},
    principalId: 'principal-a', authorization, connection: 'fixture:archive',
    connectorRegistration: 'fixture', connectorRevision: 'fixture-1', runtimeBundleCid,
    commonMoon: moon, admitsApprovalTarget: () => false,
    resolveSecret: async () => assert.fail('This capture test performs no Provider I/O')});
  const requestCid = request => cid(request);
  const countedSite = Object.freeze({...site, issueReadGrant(facts) {
    state.grants.push({maxUses: facts.maxUses, decision: facts.decision});
    return site.issueReadGrant(facts);
  }});
  const countedAuthorization = Object.freeze({...authorization, async authorize(phase, scope, options) {
    const decision = await authorization.authorize(phase, scope, options);
    if (phase === 'acquisition' && scope.operation === 'read') state.readDecisions.push(decision);
    return decision;
  }});
  const effect = await createInstalledRowEffect({moon, environmentWire,
    mappings: [{resource: 'records', mappingRef: mapping.mapping_ref,
      mappingCid: mapping.mapping_contract_cid, body: canonicalJson(mapping)}],
    connectorId: 'archive', connectorRegistration: 'fixture', connectorRevision: 'fixture-1',
    connection: 'fixture:archive', site: countedSite, authorization: countedAuthorization, runtimeBundleCid,
    bindingCid: cid('original fixture installation'), ledgerRoot: join(root, 'effect-ledger'),
    driver: {
      kinds: Object.freeze([kind]),
      ...(creating ? {
        check: Object.freeze({resource: 'records', operation: 'fixture:records:check'}),
        checkRequest({request, authorization: original, callResource}) {
          assert.equal(original.scope.operation, 'fixture:records:check');
          assert.throws(() => callResource({...original, useId: original.useId + '-other-row'}),
            {code: 'ForeignInstalledEffectReadChild'});
          checkedRows.push({request, grant: original.grant, useId: original.useId});
        },
      } : {targetRead: Object.freeze({operation: 'fixture:records:observe'})}),
      writeOperation: () => creating ? 'fixture:records:create' : 'fixture:records:upsert',
      prepareRequest({value, selector}) {
        const request = Object.freeze({...(creating ? {} : {target: selector}),
          ...(kind === 'delete' ? {} : {value: structuredClone(value)})});
        return {request, requestCid: requestCid(request)};
      },
      requestFacts: request => ({...(creating ? {} : {target: request.target}),
        ...(kind === 'delete' ? {} : {value: request.value})}),
      recheckRequests() {},
      async observeTargets({entries, authorizationForRow}) {
        const observations = [];
        for (const [index, entry] of entries.entries()) {
          const grant = await authorizationForRow(index);
          assert.equal(grant.scope.operation, 'fixture:records:observe');
          state.observations++;
          const original = typeof state.observation === 'function' ? state.observation(entry, index)
            : {identity: entry.target, ...(state.observation === 'absent' ? {state: 'absent'} :
              {versionCid: state.version, before: {id: 'original-id', value: 'original before'}})};
          observations.push(targetSubstitution ? {...original, identity: 'foreign-id'} : original);
        }
        return observations;
      },
      footprint: () => ({kind: 'opaque', provider_namespace: 'fixture', resource_kind: 'records',
        provider_boundary_cid: cid('fixture boundary'),
        resource_identity_scheme_cid: cid('fixture original-id scheme'),
        provider_object_identity_cids: []}),
      requestCid,
      recoveryEntry: ({entries}) => ({kind: 'fixture-upsert-originals',
        observationCid: state.version, wire: canonicalJson({requests: entries.map(entry => entry.request)})}),
      recoverRequests({durable}) {
        assert.equal(durable.connectorRecovery.length, 1);
        const original = durable.connectorRecovery[0];
        assert.equal(original.memberIndex, 0);
        assert.equal(original.kind, 'fixture-upsert-originals');
        assert.equal(original.observationCid, state.version);
        state.recoveries = (state.recoveries ?? 0) + 1;
        return {requests: [JSON.parse(original.wire).requests]};
      },
      send() {state.sends++; assert.fail('A captured required-approval Set cannot send');},
      project() {assert.fail('No Provider response exists in this capture test');},
    }});
  const host = await effectHost(t, {onClose: close => closes.push(close)}, join(root, 'host'),
    {effect, stopBeforeApply: true});
  return {root, effect, host, state, mapping, checkedRows,
    reopen: () => effectHost(t, {onClose: close => closes.push(close)}, join(root, 'host'),
      {effect, stopBeforeApply: true})};
}

test('installed Node Host captures two CREATE rows under one grant for the declared preflight read', async t => {
  const f = await fixture(t, {kind: 'create'});
  const rows = [{id: 'first', value: 'one'}, {id: 'second', value: 'two'}];
  const result = await f.host.run(program(f.mapping, {kind: 'create', rows}), 'create-check-two-rows');
  assert.equal(result.started.kind, 'started');
  assert.equal(result.started.value.status, 'captured');
  assert.deepEqual(f.state.grants.map(grant => grant.maxUses), [2]);
  assert.equal(f.checkedRows.length, 2);
  assert.strictEqual(f.checkedRows[0].grant, f.checkedRows[1].grant);
  assert.notEqual(f.checkedRows[0].useId, f.checkedRows[1].useId);
  assert.equal(f.state.sends, 0);
});

test('Node target observation makes one decision per member with one-use grants for capture and refresh', async t => {
  for (const count of [2, 7]) {
    const f = await fixture(t);
    const rows = Array.from({length: count}, (_, index) => ({id: `record-${index}`, value: `value-${index}`}));
    await f.host.run(program(f.mapping, {rows}), `target-grants-${count}`);
    const stage = f.host.outcomes[0].stage;
    assert.equal(f.state.readDecisions.length, 1);
    assert.equal(f.state.grants.length, count);
    await stage.apply.refreshPreflight({preflight: stage.apply.preflight});
    const grants = f.state.grants.map(grant => grant.maxUses);
    t.diagnostic(JSON.stringify({rows: count, decisions: f.state.readDecisions.length,
      grants, observations: f.state.observations}));
    assert.equal(f.state.readDecisions.length, 2);
    assert.notEqual(f.state.readDecisions[0], f.state.readDecisions[1]);
    assert.deepEqual(grants, Array(2 * count).fill(1));
    for (const [index, grant] of f.state.grants.entries()) {
      assert.equal(grant.decision, f.state.readDecisions[index < count ? 0 : 1]);
    }
    assert.equal(f.state.observations, 2 * count);
    assert.equal(f.state.sends, 0);
  }
});

test('actual Common captures original explicit UPSERT absence without a synthetic before value or version', async t => {
  const f = await fixture(t);
  const result = await f.host.run(program(f.mapping), 'original-upsert-absent').catch(async cause => {
    await writeFile(join(f.root, 'original-capture-failure.txt'), inspect(cause, {depth: 20}) + '\n', {mode: 0o600});
    t.diagnostic(inspect(cause.cause, {depth: 8}));
    throw cause;
  });
  assert.equal(result.started.value.status, 'captured');
  const stage = f.host.outcomes[0].stage;
  const preview = JSON.parse(f.host.control.effectComputationPreviewWire(stage.preview));
  const member = preview.effects[0], row = member.changes[0];
  assert.equal(member.effect_kind, 'upsert'); assert.equal(member.preview_strength, 'full_diff');
  assert.equal(member.approval, 'required');
  assert.equal(row.target_row_identity, 'original-id');
  assert.deepEqual(row.before, {state: 'absent'});
  assert.deepEqual(row.target_guard, {state: 'not_applicable'});
  assert.deepEqual(row.after, {state: 'present', value: {id: 'original-id', value: 'original before'}});
  assert.deepEqual(row.intended_changes, row.after);
  assert.deepEqual(stage.apply.preflight.observedRows, []);
  const current = await stage.apply.refreshPreflight({preflight: stage.apply.preflight});
  assert.deepEqual(current.guardVersions, []);
  assert.equal(f.state.observations, 2); assert.equal(f.state.sends, 0);
});


test('actual present-side UPSERT retains its original version; same presence with a new version is stale', async t => {
  const f = await fixture(t, {observation: 'present'});
  await f.host.run(program(f.mapping), 'original-upsert-present');
  const stage = f.host.outcomes[0].stage;
  const row = JSON.parse(f.host.control.effectComputationPreviewWire(stage.preview)).effects[0].changes[0];
  assert.deepEqual(row.before, {state: 'present', value: {id: 'original-id', value: 'original before'}});
  assert.deepEqual(row.target_guard, {state: 'version', version_cid: f.state.version});
  const current = await stage.apply.refreshPreflight({preflight: stage.apply.preflight});
  assert.deepEqual(current.observedRows, [row.row_preview_cid]);
  assert.deepEqual(current.guardVersions, [f.state.version]);
  checked(moon.clientProgramCheckEffectPreviewTargetGuards(stage.apply.capturedInputs,
    current.observedRows, current.guardVersions, 100, 10000));
  f.state.version = cid('changed original version');
  const changed = await stage.apply.refreshPreflight({preflight: stage.apply.preflight});
  assert.throws(() => checked(moon.clientProgramCheckEffectPreviewTargetGuards(stage.apply.capturedInputs,
    changed.observedRows, changed.guardVersions, 100, 10000)), {code: 'MoonBitHostFailure'});
  assert.equal(f.state.sends, 0);
});

test('apply refresh refuses switching the sealed absent/present branch before any send', async t => {
  for (const original of ['absent', 'present']) {
    const f = await fixture(t, {observation: original});
    await f.host.run(program(f.mapping), 'original-upsert-presence');
    const stage = f.host.outcomes[0].stage;
    f.state.observation = original === 'absent' ? 'present' : 'absent';
    await assert.rejects(stage.apply.refreshPreflight({preflight: stage.apply.preflight}),
      {code: 'InstalledRowEffectTargetPresenceChanged'});
    assert.equal(f.state.sends, 0);
  }
});

test('UPDATE and DELETE still require original present before-data and a version', async t => {
  for (const kind of ['update', 'delete']) {
    const f = await fixture(t, {kind});
    await assert.rejects(f.host.run(program(f.mapping, {kind}), 'original-guarded-absence'),
      {code: 'ForeignInstalledRowEffectObservation'});
    assert.equal(f.state.observations, 1); assert.equal(f.state.sends, 0);
  }
});

test('missing/unknown presence, placeholder values and contradictory version data cannot author absence', async t => {
  const invalid = [
    entry => ({identity: entry.target, before: {}}),
    entry => ({identity: entry.target, state: 'unknown'}),
    entry => ({identity: entry.target, state: 'absent', before: {}}),
    entry => ({identity: entry.target, state: 'absent', before: null}),
    entry => ({identity: entry.target, state: 'absent', versionCid: cid('invented absent version')}),
    entry => ({identity: entry.target, state: 'present', versionCid: cid('version')}),
    () => ({identity: 'foreign-target', state: 'absent'}),
  ];
  for (const observation of invalid) {
    const f = await fixture(t, {observation});
    await assert.rejects(f.host.run(program(f.mapping), 'original-upsert-invalid'),
      {code: 'ForeignInstalledRowEffectObservation'});
    assert.equal(f.state.sends, 0); assert.equal(f.host.outcomes.length, 0);
  }
});

test('mixed original presence binds only actual version rows in sealed canonical row order', async t => {
  const rows = [{id: 'c-key', value: 'c'}, {id: 'b-key', value: 'b'}, {id: 'a-key', value: 'a'}];
  const f = await fixture(t, {observation: entry => ({identity: entry.target,
    ...(entry.target === 'b-key' ? {state: 'absent'} :
      {state: 'present', versionCid: cid(entry.target + ' version'),
        before: {id: entry.target, value: 'original ' + entry.target}})})});
  await f.host.run(program(f.mapping, {rows}), 'original-upsert-mixed');
  const stage = f.host.outcomes[0].stage;
  const member = JSON.parse(f.host.control.effectComputationPreviewWire(stage.preview)).effects[0];
  assert.equal(member.changes.length, 3);
  assert.deepEqual(member.changes.map(row => row.target_row_identity), ['c-key', 'b-key', 'a-key']);
  const byCid = new Map(member.changes.map(row => [row.row_preview_cid, row]));
  assert.deepEqual(member.row_order.map(row => byCid.get(row).target_row_identity), ['a-key', 'b-key', 'c-key']);
  assert.deepEqual(stage.apply.members[0].claims.map(row => row.canonicalRequestCid),
    [...rows].reverse().map(value => cid({target: value.id, value})));
  assert.deepEqual(member.changes.find(row => row.target_row_identity === 'b-key').before, {state: 'absent'});
  const present = ['a-key', 'c-key'].map(key => member.changes.find(row => row.target_row_identity === key));
  const current = await stage.apply.refreshPreflight({preflight: stage.apply.preflight});
  assert.deepEqual(current.observedRows, present.map(row => row.row_preview_cid));
  assert.deepEqual(current.guardVersions, [cid('a-key version'), cid('c-key version')]);
  checked(moon.clientProgramCheckEffectPreviewTargetGuards(stage.apply.capturedInputs,
    current.observedRows, current.guardVersions, 100, 10000));
  assert.equal(f.state.sends, 0);
});

for (const kind of ['update', 'delete']) {
  test(`actual ${kind} keeps source Plan order separate from canonical original claim order`, async t => {
    const rows = [{id: 'c-key', value: 'c'}, {id: 'a-key', value: 'a'}];
    const f = await fixture(t, {kind, observation: entry => ({identity: entry.target,
      versionCid: cid(entry.target + ' version'),
      before: {id: entry.target, value: 'original ' + entry.target}})});
    await f.host.run(program(f.mapping, {kind, rows}), 'original-guarded-order');
    const stage = f.host.outcomes[0].stage;
    const member = JSON.parse(f.host.control.effectComputationPreviewWire(stage.preview)).effects[0];
    assert.deepEqual(member.changes.map(row => row.target_row_identity), ['c-key', 'a-key']);
    const byCid = new Map(member.changes.map(row => [row.row_preview_cid, row]));
    assert.deepEqual(member.row_order.map(row => byCid.get(row).target_row_identity), ['a-key', 'c-key']);
    assert.deepEqual(stage.apply.members[0].claims.map(row => row.canonicalRequestCid),
      [...rows].reverse().map(value => cid({target: value.id, ...(kind === 'delete' ? {} : {value})})));
    const current = await stage.apply.refreshPreflight({preflight: stage.apply.preflight});
    assert.deepEqual(current.observedRows, member.row_order);
    assert.deepEqual(current.guardVersions, [cid('a-key version'), cid('c-key version')]);
    checked(moon.clientProgramCheckEffectPreviewTargetGuards(stage.apply.capturedInputs,
      current.observedRows, current.guardVersions, 100, 10000));
    assert.equal(f.state.sends, 0);
  });
}

test('same saved mixed UPSERT restores original source requests and canonical claims without authority or send', async t => {
  const rows = [{id: 'c-key', value: 'c'}, {id: 'b-key', value: 'b'}, {id: 'a-key', value: 'a'}];
  const f = await fixture(t, {observation: entry => ({identity: entry.target,
    ...(entry.target === 'b-key' ? {state: 'absent'} :
      {versionCid: cid(entry.target + ' version'), before: {id: entry.target, value: 'original ' + entry.target}})})});
  const first = await f.host.run(program(f.mapping, {rows}), 'original-upsert-reopen');
  const original = f.host.outcomes[0].stage;
  const originalWire = f.host.control.effectComputationPreviewWire(original.preview);
  const expected = [...rows].reverse().map(value => cid({target: value.id, value}));
  assert.deepEqual(original.apply.members[0].claims.map(row => row.canonicalRequestCid), expected);
  const continuation = JSON.parse(original.continuationWire);
  await f.host.close();
  const reopened = await f.reopen();
  // Recovery retains the exact original Run/Preview and requests. Missing
  // original commit authority still refuses; reopening cannot mint approval.
  await assert.rejects(reopened.resume('original-upsert-reopen', first.accepted.ref.runDefinitionCid,
    continuation), error => error instanceof ExecutionAuthorizationError && error.authorization.action === 'deny');
  assert.equal(f.state.recoveries, 1);
  const recovered = reopened.outcomes[0].stage;
  assert.equal(reopened.control.effectComputationPreviewWire(recovered.publication.preview), originalWire);
  assert.deepEqual(recovered.receipt.members[0].rowOwners.map(row => row.claim.canonicalRequestCid), expected);
  assert.equal(f.state.sends, 0);
});
