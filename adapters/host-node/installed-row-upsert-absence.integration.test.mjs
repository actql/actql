// Real Common capture and recovery for a bounded row observation fixture.
import assert from 'node:assert/strict';
import {createHash, generateKeyPairSync} from 'node:crypto';
import {mkdir, mkdtemp, readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import test from 'node:test';
import {checked} from '../host-common/runtime-result.mjs';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {canonicalJson} from './local-account-config.mjs';
import {createInstalledRowEffect} from './installed-row-effect.mjs';
import {installRowSourceAuthorization, openRowSourceCredentialSite} from './installed-row-source.mjs';
import {combinedRowFixtureKeys, fixtureRowWriteRecipe, openCombinedRowEffectFixture} from './fixtures/combined-row-effect.fixture.mjs';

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

async function fixture(t, {kind = 'upsert', observation = 'absent', inspectCapture, observeRecovery, resumeAfterAnswer} = {}) {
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
    if (errors.length) throw new AggregateError(errors, 'OriginalRowCaptureCleanupUnconfirmed');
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
  const writeOperation = creating ? 'fixture:records:create' : 'fixture:records:upsert';
  const managedPlanRecipe = fixtureRowWriteRecipe(moon, writeOperation);
  const effect = await createInstalledRowEffect({moon, environmentWire, managedPlanRecipe,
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
      writeOperation: () => writeOperation,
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
          observations.push(original);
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
  const keys = combinedRowFixtureKeys();
  const open = () => openCombinedRowEffectFixture({directory: join(root, 'host'), effect, resource: 'records',
    countReads: () => ({decisions: state.readDecisions.length, grants: state.grants.length,
      observations: state.observations, checks: checkedRows.length}),
    inspectCapture: stage => inspectCapture?.(stage, state),
    observeRecovery, keys, resumeAfterAnswer, onClose: close => closes.push(close)});
  return {host: await open(), reopen: open, state, mapping, checkedRows};
}

test('installed Node Host captures two CREATE rows under one grant for the declared preflight read', async t => {
  const f = await fixture(t, {kind: 'create'});
  const rows = [{id: 'first', value: 'one'}, {id: 'second', value: 'two'}];
  const capture = await waitingCapture(f, program(f.mapping, {kind: 'create', rows}), 'create-check-two-rows');
  assert.equal(capture.reads.grants, 1);
  assert.equal(capture.reads.checks, 2);
  assert.deepEqual(f.state.grants.map(grant => grant.maxUses), [2, 2]);
  assert.equal(f.checkedRows.length, 4);
  const [first, second, refreshedFirst, refreshedSecond] = f.checkedRows;
  assert.strictEqual(first.grant, second.grant);
  assert.notEqual(first.useId, second.useId);
  assert.strictEqual(refreshedFirst.grant, refreshedSecond.grant);
  assert.notEqual(refreshedFirst.grant, first.grant);
  assert.notEqual(refreshedFirst.useId, refreshedSecond.useId);
  assert.equal(f.state.sends, 0);
});

async function waitingCapture(f, input, nonce) {
  const state = await f.host.run(input, nonce);
  assert.equal(state.status, 'waiting_checkpoint', JSON.stringify(f.host.refusals));
  assert.equal(f.host.previews.length, 1);
  const [capture] = f.host.previews;
  return capture;
}

test('Node target observation makes one decision per member with one-use grants for capture and refresh', async t => {
  for (const count of [2, 7]) {
    await t.test(`${count} rows`, async t => {
      const f = await fixture(t);
      const rows = Array.from({length: count}, (_, index) => ({id: `record-${index}`, value: `value-${index}`}));
      const capture = await waitingCapture(f, program(f.mapping, {rows}), `target-grants-${count}`);
      assert.deepEqual(capture.reads, {decisions: 1, grants: count, observations: count, checks: 0});
      const grants = f.state.grants.map(grant => grant.maxUses);
      assert.equal(f.state.readDecisions.length, 2);
      assert.notEqual(f.state.readDecisions[0], f.state.readDecisions[1]);
      assert.deepEqual(grants, Array(2 * count).fill(1));
      for (const [index, grant] of f.state.grants.entries()) {
        assert.equal(grant.decision, f.state.readDecisions[index < count ? 0 : 1]);
      }
      assert.equal(f.state.observations, 2 * count);
      assert.equal(f.state.sends, 0);
    });
  }
});

test('actual Common captures original explicit UPSERT absence without a synthetic before value or version', async t => {
  const f = await fixture(t, {async inspectCapture({apply}) {
    assert.deepEqual(apply.preflight.observedRows, []);
    const current = await apply.refreshPreflight({preflight: apply.preflight});
    assert.deepEqual(current.guardVersions, []);
  }});
  const {body} = await waitingCapture(f, program(f.mapping), 'original-upsert-absent');
  const [member] = body.effects;
  const [row] = member.changes;
  assert.equal(member.effect_kind, 'upsert'); assert.equal(member.preview_strength, 'full_diff');
  assert.equal(member.approval, 'required');
  assert.equal(row.target_row_identity, 'original-id');
  assert.deepEqual(row.before, {state: 'absent'});
  assert.deepEqual(row.target_guard, {state: 'not_applicable'});
  assert.deepEqual(row.after, {state: 'present', value: {id: 'original-id', value: 'original before'}});
  assert.deepEqual(row.intended_changes, row.after);
  assert.equal(f.state.observations, 3);
  assert.equal(f.state.sends, 0);
});

test('actual present-side UPSERT retains its original version; same presence with a new version is stale', async t => {
  let observed;
  const f = await fixture(t, {observation: 'present', async inspectCapture({apply}, evidence) {
    observed = await apply.refreshPreflight({preflight: apply.preflight});
    checked(moon.clientProgramCheckEffectPreviewTargetGuards(apply.capturedInputs,
      observed.observedRows, observed.guardVersions, 100, 10000));
    const version = evidence.version;
    try {
      evidence.version = cid('changed original version');
      const changed = await apply.refreshPreflight({preflight: apply.preflight});
      assert.throws(() => checked(moon.clientProgramCheckEffectPreviewTargetGuards(apply.capturedInputs,
        changed.observedRows, changed.guardVersions, 100, 10000)), {code: 'MoonBitHostFailure'});
    } finally {
      evidence.version = version;
    }
  }});
  const {body} = await waitingCapture(f, program(f.mapping), 'original-upsert-present');
  const row = body.effects[0].changes[0];
  assert.deepEqual(row.before, {state: 'present', value: {id: 'original-id', value: 'original before'}});
  assert.deepEqual(row.target_guard, {state: 'version', version_cid: f.state.version});
  assert.deepEqual(observed.observedRows, [row.row_preview_cid]);
  assert.deepEqual(observed.guardVersions, [f.state.version]);
  assert.equal(f.state.sends, 0);
});

test('apply refresh refuses switching the sealed absent/present branch before any send', async t => {
  for (const original of ['absent', 'present']) {
    await t.test(original, async t => {
      const f = await fixture(t, {observation: original, async inspectCapture({apply}, state) {
        state.observation = original === 'absent' ? 'present' : 'absent';
        try {
          await assert.rejects(apply.refreshPreflight({preflight: apply.preflight}),
            {code: 'InstalledRowEffectTargetPresenceChanged'});
        } finally {
          state.observation = original;
        }
      }});
      await waitingCapture(f, program(f.mapping), 'original-upsert-presence');
      assert.equal(f.state.sends, 0);
    });
  }
});

async function assertCaptureRefused(f, input, nonce) {
  const state = await f.host.run(input, nonce);
  assert.equal(state.status, 'needs_reconciliation');
  assert.equal(state.control.physical_stop, 'confirmed');
  assert.deepEqual(f.host.refusals, ['ForeignInstalledRowEffectObservation']);
  assert.deepEqual((await f.host.reviewer.checkpoints()).items, []);
  assert.equal(f.state.observations, 1);
  assert.equal(f.state.sends, 0);
  assert.equal(f.host.previews.length, 0);
}

test('UPDATE and DELETE still require original present before-data and a version', async t => {
  for (const kind of ['update', 'delete']) {
    await t.test(kind, async t => {
      const f = await fixture(t, {kind});
      await assertCaptureRefused(f, program(f.mapping, {kind}), 'original-guarded-absence');
    });
  }
});

test('missing/unknown presence, placeholder values and contradictory version data cannot author absence', async t => {
  const invalid = [
    ['missing state and version', entry => ({identity: entry.target, before: {}})],
    ['unknown state', entry => ({identity: entry.target, state: 'unknown'})],
    ['absent with a value', entry => ({identity: entry.target, state: 'absent', before: {}})],
    ['absent with null', entry => ({identity: entry.target, state: 'absent', before: null})],
    ['absent with a version', entry => ({identity: entry.target, state: 'absent',
      versionCid: cid('invented absent version')})],
    ['present without a value', entry => ({identity: entry.target, state: 'present', versionCid: cid('version')})],
    ['foreign target', () => ({identity: 'foreign-target', state: 'absent'})],
  ];
  for (const [name, observation] of invalid) {
    await t.test(name, async t => {
      const f = await fixture(t, {observation});
      await assertCaptureRefused(f, program(f.mapping), 'original-upsert-invalid');
    });
  }
});

async function readClaimsAndGuards({apply}) {
  const current = await apply.refreshPreflight({preflight: apply.preflight});
  checked(moon.clientProgramCheckEffectPreviewTargetGuards(apply.capturedInputs,
    current.observedRows, current.guardVersions, 100, 10000));
  return {claims: apply.members[0].claims.map(row => row.canonicalRequestCid), current};
}

test('mixed original presence binds only actual version rows in sealed canonical row order', async t => {
  const rows = [{id: 'c-key', value: 'c'}, {id: 'b-key', value: 'b'}, {id: 'a-key', value: 'a'}];
  let proof;
  const f = await fixture(t, {observation: entry => ({identity: entry.target,
    ...(entry.target === 'b-key' ? {state: 'absent'} :
      {state: 'present', versionCid: cid(entry.target + ' version'),
        before: {id: entry.target, value: 'original ' + entry.target}})}),
    async inspectCapture(stage) {proof = await readClaimsAndGuards(stage);}});
  const {body} = await waitingCapture(f, program(f.mapping, {rows}), 'original-upsert-mixed');
  const [member] = body.effects;
  assert.equal(member.changes.length, 3);
  assert.deepEqual(member.changes.map(row => row.target_row_identity), ['c-key', 'b-key', 'a-key']);
  const byCid = new Map(member.changes.map(row => [row.row_preview_cid, row]));
  assert.deepEqual(member.row_order.map(row => byCid.get(row).target_row_identity), ['a-key', 'b-key', 'c-key']);
  assert.deepEqual(proof.claims, [...rows].reverse().map(value => cid({target: value.id, value})));
  assert.deepEqual(member.changes.find(row => row.target_row_identity === 'b-key').before, {state: 'absent'});
  const present = ['a-key', 'c-key'].map(key => member.changes.find(row => row.target_row_identity === key));
  assert.deepEqual(proof.current.observedRows, present.map(row => row.row_preview_cid));
  assert.deepEqual(proof.current.guardVersions, [cid('a-key version'), cid('c-key version')]);
  assert.equal(f.state.sends, 0);
});

for (const kind of ['update', 'delete']) {
  test(`actual ${kind} keeps source Plan order separate from canonical original claim order`, async t => {
    const rows = [{id: 'c-key', value: 'c'}, {id: 'a-key', value: 'a'}];
    let proof;
    const f = await fixture(t, {kind, observation: entry => ({identity: entry.target,
      versionCid: cid(entry.target + ' version'),
      before: {id: entry.target, value: 'original ' + entry.target}}),
      async inspectCapture(stage) {proof = await readClaimsAndGuards(stage);}});
    const {body} = await waitingCapture(f, program(f.mapping, {kind, rows}), 'original-guarded-order');
    const [member] = body.effects;
    assert.deepEqual(member.changes.map(row => row.target_row_identity), ['c-key', 'a-key']);
    const byCid = new Map(member.changes.map(row => [row.row_preview_cid, row]));
    assert.deepEqual(member.row_order.map(row => byCid.get(row).target_row_identity), ['a-key', 'c-key']);
    assert.deepEqual(proof.claims,
      [...rows].reverse().map(value => cid({target: value.id, ...(kind === 'delete' ? {} : {value})})));
    assert.deepEqual(proof.current.observedRows, member.row_order);
    assert.deepEqual(proof.current.guardVersions, [cid('a-key version'), cid('c-key version')]);
    assert.equal(f.state.sends, 0);
  });
}

test('same saved mixed UPSERT recovers original requests only after approval and refuses a stale target', async t => {
  const rows = [{id: 'c-key', value: 'c'}, {id: 'b-key', value: 'b'}, {id: 'a-key', value: 'a'}];
  let targetChanged = false;
  let recovered;
  let canonicalClaims;
  const f = await fixture(t, {
    observation: entry => ({identity: entry.target,
      ...(entry.target === 'b-key' ? {state: 'absent'} :
        {versionCid: cid(entry.target + (targetChanged ? ' changed' : ' version')),
          before: {id: entry.target, value: 'original ' + entry.target}})}),
    inspectCapture({apply}) {canonicalClaims = apply.members[0].claims.map(row => row.canonicalRequestCid);},
    observeRecovery(previewWire, requestCids) {recovered = {body: JSON.parse(previewWire), requestCids};},
    resumeAfterAnswer: false,
  });
  const original = await waitingCapture(f, program(f.mapping, {rows}), 'original-upsert-reopen');
  const expected = [...rows].reverse().map(value => cid({target: value.id, value}));
  assert.deepEqual(canonicalClaims, expected);
  const ref = f.host.ref;
  const [checkpoint] = (await f.host.reviewer.checkpoints()).items;
  assert.equal(checkpoint.subject.runId, (await (await f.host.submitter.attach(ref)).status()).run_id);
  const review = await f.host.reviewer.reviewCheckpoint(checkpoint.checkpointCid);
  await f.host.close();

  const waiting = await f.reopen();
  const run = await waiting.submitter.attach(ref);
  assert.deepEqual(run.ref, ref);
  assert.equal((await run.status()).status, 'waiting_checkpoint');
  assert.deepEqual(await waiting.reviewer.reviewCheckpoint(checkpoint.checkpointCid), review);
  await assert.rejects(waiting.reviewer.approve(checkpoint.checkpointId), {code: 'CheckpointSignerUnavailable'});
  assert.equal((await run.status()).status, 'waiting_checkpoint');
  assert.equal(f.state.recoveries ?? 0, 0);
  assert.equal(f.state.sends, 0);

  const result = await waiting.reviewer.resolveCheckpoints([{checkpoint, decision: 'approved'}],
    {signer: {...waiting.signer, authorityScopeCid: ref.authorityScopeCid}});
  assert.equal(result.results[0].status, 'committed');
  assert.equal(f.state.recoveries ?? 0, 0);
  await waiting.close();
  const readsBeforeResuming = f.state.observations;
  targetChanged = true;
  const resumed = await f.reopen();
  const recoveredRun = await resumed.submitter.attach(ref);
  assert.deepEqual(recoveredRun.ref, ref);
  const terminal = await recoveredRun.wait({signal: AbortSignal.timeout(10_000)});
  assert.equal(terminal.status, 'failed');
  assert.equal(f.state.recoveries, 1);
  assert.deepEqual(recovered, {body: original.body, requestCids: expected});
  assert.equal(f.state.observations, readsBeforeResuming + rows.length);
  assert.equal(f.state.sends, 0);
});
