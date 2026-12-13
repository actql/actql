// Typed JSON values through the real installed row Effect, checked Program,
// Preview, the combined Journal and restart. Only the provider transport and its
// credential Site are test doubles; neither performs network I/O. A neutral
// Mapping is intentional: Salesforce fields and the row-source declaration
// generator do not currently support JSON write fields.
// Source identities bind raw Effect literal keys before target typing.
// Checked Object fields still normalize identifiers; checked JSON payloads
// retain exact data keys. The fixture uses the existing inline literal form.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {mkdtemp, readFile, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import test from 'node:test';
import {inspect} from 'node:util';
import {withFixtureConnector} from
  '../host-common/connector-manifest.fixture.mjs';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {combinedRowFixtureKeys, fixtureRowWriteRecipe, openCombinedRowEffectFixture}
  from './fixtures/combined-row-effect.fixture.mjs';
import {createInstalledRowEffect} from './installed-row-effect.mjs';
import {createLocalAuthorizationGate} from './local-account-config.mjs';
import {currentEffectLiteralKeyVectors} from '../../scripts/effect-literal-key-vectors.mjs';

const target = 'connector://fixture/records';
const connection = 'fixture:records';
const mappingRef = 'mapping:fixture.records.json.v1';
const recordId = 'record-1';
const transportLimit = 16_384;

// Independent expected-byte encoder: fixtures already contain valid finite
// JSON values. In particular this does not call the SDK encoder under test.
const dataJson = value => {
  if (Array.isArray(value)) return `[${value.map(dataJson).join(',')}]`;
  if (value !== null && typeof value === 'object') {
    return `{${Object.keys(value).sort().map(key =>
      `${JSON.stringify(key)}:${dataJson(value[key])}`).join(',')}}`;
  }
  const wire = JSON.stringify(value);
  assert.notEqual(wire, undefined, 'fixture values must be JSON');
  return wire;
};
const cid = value => `sha256:${createHash('sha256')
  .update(dataJson(value), 'utf8').digest('hex')}`;
const withoutSelf = (value, key) => {
  const body = {...value};
  delete body[key];
  return cid(body);
};
const diagnostic = error => inspect(error, {depth: 8});

function programFor(payload) {
  return {version: 'actql/0.1', id: 'installed-json-update', stages: [{
    id: 'source', inputs: {}, steps: [
      {values: {schema: {id: {type: 'string', nullable: false}},
        rows: [{id: recordId}]}, as: 'selected'},
    ], results: {rows: {from: 'selected', fields: ['id']}},
    effects: {save: {update: {target, mapping: mappingRef,
      from: {result: 'rows'}, id: 'id', set: {payload: {literal: payload}}}}},
  }], results: {answer: {from: {stage: 'source', result: 'rows'}}}};
}

async function mappingEnvironment(payloadContract = {nullable: false, type: 'json'}, kind = 'update') {
  const environment = JSON.parse(await readFile(new URL(
    '../../spec/local-check-environment.json', import.meta.url), 'utf8'));
  const schema = {additional_properties: false, fields: {
    Id: {nullable: false, type: 'string'},
    payload: payloadContract,
  }, nullable: false, type: 'object'};
  const mapping = {
    connector_manifest_cid: withFixtureConnector(environment, target),
    conversions: [], mapping_contract_cid: '', mapping_ref: mappingRef,
    minimum_approval: 'none',
    permission_rules: [{effect_kind: kind, permissions: [`scope:${kind}`],
      selector_class: kind === 'create' ? 'none' : 'id', write_fields: ['payload']}],
    primary_identity: 'Id', required_fields: [],
    required_permissions: [],
    resource_identity_cid: cid({resource: target}),
    row_mapping: kind === 'create' ? {payload: {field: 'payload', null_behavior: 'reject'}} : {},
    schema: 'actql.mapping_contract/0.1', target_ref: target,
    target_schema: schema, target_schema_identity: cid(schema),
    version: 'fixture', writable_fields: ['payload'],
  };
  mapping.mapping_contract_cid = withoutSelf(mapping, 'mapping_contract_cid');
  environment.mapping_contracts = [mapping];
  environment.evidence_bundle_cid = withoutSelf(environment,
    'evidence_bundle_cid');
  const environmentWire = dataJson(environment);
  assert.ok(moon.clientProgramCheckEnvironment(environmentWire,
    environment.evidence_bundle_cid,
    false, false, true, false, false, false, false),
  'the neutral JSON Mapping must pass the actual Check Environment');
  return {environmentWire, mapping};
}

async function installationFor(t, {changeRequestValue, payloadContract, beforePayload,
  stopBeforeProjection = false, responsePayload = {ok: true},
  requestChildMode, targetReadOutcome = 'allow', kind = 'update', loseReply = false, beforeProject} = {}) {
  const {environmentWire, mapping} = await mappingEnvironment(payloadContract, kind);
  const root = await mkdtemp(join(tmpdir(), 'actql-installed-row-json-'));
  const closers = [];
  const effects = [];
  const preparedValues = [];
  const sends = [];
  const projections = [];
  const requestChildren = [];
  const preparedBefore = new WeakMap();
  let writeGrants = 0;
  let readGrants = 0;
  let recoveryCalls = 0;
  let before = {payload: beforePayload ?? {$json: {previous: true}}};
  let stopPending = stopBeforeProjection;
  const description = {version: 'fixture-json-update/0.1', resource: 'records',
    writable_fields: ['payload']};
  const observationCid = cid(description);
  const requestCid = request => cid({operation: kind, target,
    ...(kind === 'create' ? {} : {selector: request.target}), value: request.value,
    ...(request.beforeVersionCid === undefined ? {} : {before_version_cid: request.beforeVersionCid})});
  const requestFor = (value, selector, beforeVersionCid) => {
    assert.equal(selector, kind === 'create' ? undefined : recordId);
    preparedValues.push(structuredClone(value));
    const requestValue = changeRequestValue === undefined
      ? structuredClone(value) : changeRequestValue(value);
    const wire = dataJson(requestValue);
    assert.ok(Buffer.byteLength(wire, 'utf8') <= transportLimit,
      'fixture request exceeds the explicit provider byte limit');
    return Object.freeze({value: requestValue, target: selector, wire,
      ...(beforeVersionCid === undefined ? {} : {beforeVersionCid})});
  };
  t.after(async () => {
    try {
      for (const close of closers.reverse()) await close();
    } finally {
      for (const effect of effects) effect.close();
      if (process.env.ACTQL_TEST_PRESERVE_SCRATCH !== '1') await rm(root, {recursive: true, force: true});
      else t.diagnostic(`Retained original row Effect fixture: ${root}`);
    }
  });
  const accountConfiguration = dataJson({
    version: 'actql-execution-account-config/0.1',
    account_id: 'installed-json-fixture', entries: [{
      entry_id: 'update-json', outcome: 'allow', exclusions: [],
      principal: {all: true}, connection: {any_of: [connection]},
      resource: {any_of: ['records']}, operation: {any_of:
        targetReadOutcome === 'allow' ? ['effect', 'read'] : ['effect']},
    }, ...(targetReadOutcome === 'allow' ? [] : [{
      entry_id: 'z-read-refusal', outcome: targetReadOutcome, exclusions: [],
      principal: {all: true}, connection: {any_of: [connection]},
      resource: {any_of: ['records']}, operation: {any_of: ['read']},
    }])],
  });
  const load = async () => {
    const authorization = await createLocalAuthorizationGate({
      accountConfiguration, principal: 'principal-a'});
    // This Site grants only the authorized fixture send. The provider double
    // below needs no secret and has no callResource/network capability.
    const site = {
      issueReadGrant({operation, decision, resource}) {
        assert.equal(operation, 'fixture:read');
        assert.equal(resource, 'records');
        assert.equal(decision.action, 'dispatch');
        assert.equal(decision.boundary, 'acquisition');
        assert.equal(decision.tuple.connection, connection);
        readGrants++;
        return Object.freeze({});
      },
      issueEffectGrant({operation, decision, resource, subjectCid}) {
        assert.equal(operation, `fixture:${kind}`);
        assert.equal(resource, 'records');
        assert.equal(decision.action, 'dispatch');
        assert.equal(decision.boundary, 'effect_commit');
        assert.equal(decision.subjectCid, subjectCid);
        assert.equal(decision.tuple.connection, connection);
        writeGrants++;
        return Object.freeze({});
      },
      close: () => authorization.close(),
    };
    try {
      const effect = await createInstalledRowEffect({moon,
        managedPlanRecipe: fixtureRowWriteRecipe(moon, `fixture:${kind}`),
        mappings: [{resource: 'records', mappingRef,
          mappingCid: mapping.mapping_contract_cid, body: dataJson(mapping)}],
        environmentWire, connectorId: 'fixture',
        connectorRegistration: 'fixture', connectorRevision: 'fixture',
        connection, site, authorization,
        runtimeBundleCid: cid({runtime: 'installed-json-fixture'}),
        bindingCid: cid({binding: 'installed-json-fixture'}),
        ledgerRoot: join(root, 'effect-ledger'),
        driver: {
          kinds: [kind], writeOperation: () => `fixture:${kind}`,
          targetRead: {operation: 'fixture:read'},
          describe: async () => description,
          prepareRequest({value, selector}) {
            const request = requestFor(value, selector);
            return {request, requestCid: requestCid(request)};
          },
          ...(requestChildMode === undefined ? {} : {prepareRequestChild(context) {
            const original = {context, pending: true, prepares: 0, releases: 0,
              allowRetire: requestChildMode !== 'pending-failure'};
            requestChildren.push(original);
            const retire = () => {
              original.releases++;
              if (!original.allowRetire) return false;
              original.pending = false;
            };
            return Object.freeze({
              async prepare() {
                original.prepares++;
                if (kind === 'create') {
                  assert.equal(context.rowIndex, undefined);
                  assert.equal(context.authorizationForRow, undefined);
                } else {
                assert.equal(context.rowIndex, 0);
                context.assertCurrent?.();
                // A substituted argument cannot choose another row's grant.
                const authorization = await context.authorizationForRow(999);
                context.assertCurrent?.();
                assert.match(authorization.useId, /-0-\d+$/u,
                  'the child cannot substitute another row index into its read use');
                }
                const observed = structuredClone(before);
                if (requestChildMode === 'failure' || requestChildMode === 'pending-failure') {
                  throw Object.assign(new Error('FixtureGuardedPrepareFailed'),
                    {code: 'FixtureGuardedPrepareFailed'});
                }
                const request = requestFor(context.value, context.selector, kind === 'create' ? undefined : cid(observed));
                preparedBefore.set(request, observed);
                return {request, requestCid: requestCid(request)};
              },
              release: retire, retry: retire,
              status: () => ({pending: original.pending}),
            });
          }}),
          requestFacts: request => ({value: request.value, target: request.target}),
          async observeTargets({entries, authorizationForRow}) {
            assert.equal(entries.length, 1, 'fixture target reads are bounded');
            const original = preparedBefore.get(entries[0].request);
            if (original !== undefined) {
              preparedBefore.delete(entries[0].request);
              return [{identity: recordId, versionCid: cid(original), before: original}];
            }
            await authorizationForRow(0);
            assert.equal(entries[0].target, recordId);
            return [{identity: recordId, versionCid: cid(before),
              before: structuredClone(before)}];
          },
          recoveryEntry: () => ({kind: 'fixture-json-update', observationCid,
            wire: dataJson(description)}),
          recoverRequests({durable, body, members}) {
            assert(Object.isFrozen(members));
            assert.equal(members.length, 1);
            assert.equal(members[0].kind, kind);
            assert.equal(members[0].memberIndex, 0);
            assert.deepEqual(durable.connectorRecovery, [{memberIndex: 0,
              kind: 'fixture-json-update', observationCid,
              wire: dataJson(description)}]);
            assert.equal(body.effects.length, 1);
            assert.equal(body.effects[0].changes.length, 1);
            recoveryCalls++;
            return {currents: [description], requests: [
              body.effects[0].changes.map(change => requestFor(
                change.after.value, change.target_row_identity))]};
          },
          requestCid,
          async send({request, physicalOperation}) {
            assert.ok(Buffer.byteLength(request.wire, 'utf8') <= transportLimit);
            assert.equal(request.target, kind === 'create' ? undefined : recordId);
            let pending = true;
            physicalOperation?.retainPhysicalChild({status: () => ({pending})});
            try {
              physicalOperation?.chargeBytes(BigInt(Buffer.byteLength(request.wire, 'utf8')));
              sends.push(request.wire);
              before = structuredClone(request.value);
              if (loseReply) throw new Error('FixtureProviderReplyLost');
              const body = Buffer.from(dataJson({record_id: recordId,
                echoed: request.value.payload, opaque: responsePayload}), 'utf8');
              assert.ok(body.byteLength <= transportLimit,
                'fixture response exceeds the explicit provider byte limit');
              physicalOperation?.chargeBytes(BigInt(body.byteLength));
              return {observation: {useCid: cid({credential_use: sends.length}),
                statusCode: 201, body}, headers: undefined};
            } finally {
              pending = false;
            }
          },
          project({observation}) {
            assert.equal(observation.statusCode, 201);
            assert.ok(observation.body.byteLength <= transportLimit);
            projections.push(Buffer.from(observation.body).toString('utf8'));
            // The common owner records the physical response before this
            // hook, so a stop here must recover without another send.
            if (stopPending) {
              stopPending = false;
              throw new Error('FixtureStoppedBeforeJsonProjection');
            }
            const injected = beforeProject?.();
            if (injected !== undefined) return injected;
            return {kind: 'typed-success-response', outcome: {
              state: 'applied', result: JSON.parse(projections.at(-1))}};
          },
          footprint: () => ({providerNamespace: 'fixture',
            resourceKind: 'record', boundaryCid: cid({boundary: target})}),
        }});
      effects.push(effect);
      return effect;
    } catch (error) {
      site.close();
      throw error;
    }
  };
  return {root, load, preparedValues, sends, projections,
    requestChildren,
    writeGrants: () => writeGrants, readGrants: () => readGrants,
    recoveryCalls: () => recoveryCalls,
    onClose: close => closers.push(close)};
}

test('guarded request child binds the authorized before read before request Preview and apply', async t => {
  const installation = await installationFor(t, {requestChildMode: 'normal'});
  const {host, diagnostics} = await openCombinedJsonFixture(installation, {
    inspectCapture() {
      const [child] = installation.requestChildren;
      assert.equal(installation.requestChildren.length, 1);
      assert.equal(child.prepares, 1);
      assert.equal(child.pending, true);
      assert.deepEqual(installation.sends, []);
    },
  });
  const run = await host.run(programFor({next: true}), 'guarded-child');
  assert.equal(run.status, 'succeeded', JSON.stringify(diagnostics));
  assert.equal(installation.sends.length, 1);
  assert.equal(installation.writeGrants(), 1);
  assert.equal(host.previews.length, 1);
  const [change] = host.previews[0].body.effects[0].changes;
  assert.equal(change.target_guard.version_cid, cid({payload: {$json: {previous: true}}}));
  assert.deepEqual(change.before.value, {payload: {$json: {previous: true}}});
  await host.close();
  const [child] = installation.requestChildren;
  assert.equal(installation.requestChildren.length, 1);
  assert.equal(child.prepares, 1);
  assert.equal(child.pending, false);
  assert.equal(child.releases, 1);
});

test('guarded request child preparation failure retains its original cleanup and sends nothing', async t => {
  const installation = await installationFor(t, {requestChildMode: 'failure'});
  const {host} = await openCombinedJsonFixture(installation);
  const failed = await host.run(programFor({next: true}), 'guarded-child-failure');
  assert.equal(failed.status, 'needs_reconciliation');
  assert.equal(failed.control.physical_stop, 'confirmed');
  assert.deepEqual(host.refusals, ['FixtureGuardedPrepareFailed']);
  assert.equal(host.previews.length, 0);
  assert.equal(installation.requestChildren.length, 1);
  assert.equal(installation.requestChildren[0].prepares, 1);
  assert.equal(installation.requestChildren[0].pending, false);
  assert.equal(installation.requestChildren[0].releases, 1);
  assert.deepEqual(installation.sends, []);
  assert.equal(installation.writeGrants(), 0);
});

test('guarded request child is not created when the original target read is denied', async t => {
  const installation = await installationFor(t, {requestChildMode: 'normal', targetReadOutcome: 'deny'});
  const {host} = await openCombinedJsonFixture(installation);
  const failed = await host.run(programFor({next: true}), 'guarded-child-denied');
  assert.equal(failed.status, 'needs_reconciliation');
  assert.equal(failed.control.physical_stop, 'confirmed');
  assert.deepEqual(host.refusals, ['InstalledRowEffectCheckNotAuthorized']);
  assert.equal(host.previews.length, 0);
  assert.deepEqual(installation.requestChildren, []);
  assert.equal(installation.readGrants(), 0);
  assert.equal(installation.writeGrants(), 0);
  assert.deepEqual(installation.sends, []);
});

function responseRecords(root) {
  const database = new DatabaseSync(join(root, 'host', 'state', 'client.sqlite3'), {readOnly: true});
  try {
    const records = database.prepare('SELECT body FROM actql_records WHERE namespace = ?');
    return {
      responses: records.all('client_effect_response_bytes').map(({body}) => Buffer.from(body).toString('utf8')),
      outcomes: records.all('client_effect_row_receipt').map(({body}) =>
        JSON.parse(Buffer.from(body).toString('utf8')).typed_outcome),
    };
  } finally {
    database.close();
  }
}

async function approvedJsonUpdate(t, {payload, entrance = 'json', responsePayload = {ok: true}, loseReply = false}) {
  const installation = await installationFor(t, {stopBeforeProjection: !loseReply, responsePayload, loseReply});
  const keys = combinedRowFixtureKeys();
  const recoveredPreviews = [];
  const recoveredParents = [];
  const open = async () => openCombinedRowEffectFixture({directory: join(installation.root, 'host'),
    effect: await installation.load(), resource: 'records', resultNames: ['answer'], keys,
    countReads: installation.readGrants, onClose: installation.onClose,
    observeRecovery(wire, _requestCids, parent) {
      recoveredPreviews.push(JSON.parse(wire));
      recoveredParents.push(parent);
    },
  });
  const host = await open();
  const waiting = await host.run(programFor(payload), `json-restart-${entrance}`, entrance);
  assert.equal(waiting.status, 'waiting_checkpoint');
  const [checkpoint] = (await host.reviewer.checkpoints()).items;
  const ref = host.ref;
  const preview = host.previews[0].body;
  const [change] = preview.effects[0].changes;
  const value = {payload: {$json: payload}};
  assert.deepEqual(change.before,
    {state: 'present', value: {payload: {$json: {previous: true}}}});
  assert.deepEqual(change.after, {state: 'present', value});
  assert.deepEqual(change.intended_changes, {state: 'present', value});
  assert.equal(change.target_row_identity, recordId);
  assert.deepEqual(installation.sends, []);
  const approved = await host.reviewer.resolveCheckpoints([{checkpoint, decision: 'approved'}],
    {signer: {...host.signer, authorityScopeCid: ref.authorityScopeCid}});
  assert.equal(approved.results[0].status, 'committed');
  const execution = await host.submitter.attach(ref);
  assert.equal((await execution.wait({signal: AbortSignal.timeout(10_000)})).status, 'needs_reconciliation');
  assert.deepEqual(installation.sends, [dataJson(value)]);
  assert.equal(installation.writeGrants(), 1);
  assert.ok(installation.readGrants() >= 2, 'Preview and preflight both read the guarded target');
  assert.deepEqual(installation.preparedValues, [value, value]);
  assert.deepEqual(recoveredPreviews, [preview]);
  await host.close();
  return {installation, open, ref, value, preview, recoveredPreviews, recoveredParents};
}

async function assertRecoveredJsonReply(t, {payload, entrance, responsePayload = {ok: true}}) {
  const {installation, open, ref, value, preview, recoveredPreviews, recoveredParents} =
    await approvedJsonUpdate(t, {payload, entrance, responsePayload});
  const expectedResult = {record_id: recordId, echoed: {$json: payload}, opaque: responsePayload};
  const reply = dataJson(expectedResult);
  assert.deepEqual(responseRecords(installation.root), {responses: [reply], outcomes: []});
  assert.deepEqual(installation.projections, [reply]);
  assert.equal(installation.recoveryCalls(), 1);
  const reads = installation.readGrants();

  const host = await open();
  await assert.rejects(host.reviewer.attach(ref), {code: 'ClientConnectionDenied'});
  assert.deepEqual(responseRecords(installation.root), {responses: [reply], outcomes: []});
  assert.deepEqual(installation.projections, [reply]);
  assert.equal(installation.recoveryCalls(), 1);
  assert.equal(installation.readGrants(), reads);
  assert.deepEqual(installation.sends, [dataJson(value)]);

  const execution = await host.submitter.attach(ref);
  assert.deepEqual(execution.ref, ref);
  assert.equal((await execution.status()).status, 'needs_reconciliation');
  const terminal = await execution.reconcile({signal: AbortSignal.timeout(10_000)});
  assert.equal(terminal.status, 'succeeded');
  const restoredParent = recoveredParents[1];
  assert.ok(restoredParent);
  assert.equal(restoredParent.closed, true);
  assert.equal(restoredParent.value, undefined);
  const rows = [];
  for await (const row of execution.result('answer').rows()) rows.push(row);
  assert.deepEqual(rows, [{id: recordId}]);
  assert.deepEqual(installation.preparedValues, [value, value, value]);
  assert.deepEqual(recoveredPreviews, [preview, preview]);
  assert.deepEqual(responseRecords(installation.root),
    {responses: [reply], outcomes: [{state: 'applied', result: expectedResult}]});
  assert.deepEqual(installation.projections, [reply, reply]);
  assert.equal(installation.recoveryCalls(), 2);
  assert.equal(installation.readGrants(), reads);

  await host.close();
  const recheck = await open();
  const retained = await recheck.submitter.attach(ref);
  assert.equal((await retained.reconcile()).status, 'succeeded');
  assert.deepEqual(installation.sends, [dataJson(value)]);
  assert.equal(installation.writeGrants(), 1);
  assert.equal(installation.recoveryCalls(), 2);
  assert.deepEqual(installation.projections, [reply, reply]);
}

test('direct JSON Effect settles a saved response after reopen without redispatch', async t => {
  let projection = 0;
  const installation = await installationFor(t, {
    stopBeforeProjection: true,
    beforeProject() {
      projection++;
      if (projection === 1) throw new Error('FixtureProjectionInterruptedAgain');
      if (projection === 2) return {kind: 'provider-response'};
    },
  });
  const keys = combinedRowFixtureKeys();
  const parents = [];
  const open = async () => openCombinedRowEffectFixture({
    directory: join(installation.root, 'host'), effect: await installation.load(),
    resource: 'records', resultNames: ['answer'], keys, effectOutcome: 'allow',
    countReads: installation.readGrants, onClose: installation.onClose,
    observeRecovery(_preview, _requests, parent) {parents.push(parent);},
  });
  const payload = {kind: 'direct-recovery'};
  const first = await open();
  assert.equal((await first.run(programFor(payload), 'json-direct-restart')).status, 'needs_reconciliation');
  const ref = first.ref;
  assert.equal((await first.reviewer.checkpoints()).items.length, 0);
  const {responses, outcomes} = responseRecords(installation.root);
  assert.equal(responses.length, 1);
  assert.deepEqual(outcomes, []);
  assert.equal(installation.sends.length, 1);
  const writeGrants = installation.writeGrants();
  const readGrants = installation.readGrants();
  await first.close();

  const host = await open();
  const execution = await host.submitter.attach(ref);
  assert.deepEqual(execution.ref, ref);
  await assert.rejects(execution.reconcile(), {code: 'ClientHostFailure'});
  assert.equal(parents.length, 1);
  assert.equal(parents[0].closed, true);
  assert.deepEqual(responseRecords(installation.root), {responses, outcomes});
  assert.equal((await execution.reconcile()).status, 'needs_reconciliation');
  assert.equal(parents.length, 2);
  assert.equal(parents[1].closed, true);
  assert.deepEqual(responseRecords(installation.root), {responses, outcomes});
  assert.equal((await execution.reconcile()).status, 'succeeded');
  assert.equal(new Set(parents).size, 3);
  assert.equal(parents.filter(parent => !parent.closed || parent.value !== undefined).length, 0);
  const rows = [];
  for await (const row of execution.result('answer').rows()) rows.push(row);
  assert.deepEqual(rows, [{id: recordId}]);
  assert.equal(installation.sends.length, 1);
  assert.equal(installation.writeGrants(), writeGrants);
  assert.equal(installation.readGrants(), readGrants);
  await host.close();
});

test('direct JSON Effect records terminal failure from the saved observation after reopen', async t => {
  const installation = await installationFor(t, {
    stopBeforeProjection: true,
    beforeProject: () => ({kind: 'typed-failure-response',
      outcome: {state: 'failed', error: {code: 'fixture_refused', message: 'Provider rejected the write'}}}),
  });
  const keys = combinedRowFixtureKeys();
  const open = async () => openCombinedRowEffectFixture({
    directory: join(installation.root, 'host'), effect: await installation.load(),
    resource: 'records', resultNames: ['answer'], keys, effectOutcome: 'allow',
    countReads: installation.readGrants, onClose: installation.onClose, observeRecovery() {},
  });
  const first = await open();
  assert.equal((await first.run(programFor({state: 'refused'}), 'json-direct-rejected')).status, 'needs_reconciliation');
  const ref = first.ref;
  await first.close();

  const host = await open();
  const execution = await host.submitter.attach(ref);
  const state = await execution.reconcile();
  assert.equal(state.status, 'failed');
  assert.equal(state.result_available, false);
  assert.equal((await execution.status()).status, 'failed');
  assert.equal(installation.sends.length, 1);
  assert.equal(installation.writeGrants(), 1);
  await host.close();
});

test('direct JSON Effect enforces saved response authorization after reopen', async t => {
  const installation = await installationFor(t, {stopBeforeProjection: true});
  const keys = combinedRowFixtureKeys();
  const originalRequests = [];
  const authorizations = [];
  const open = async authorizeEvidenceRead => openCombinedRowEffectFixture({
    directory: join(installation.root, 'host'), effect: await installation.load(),
    resource: 'records', resultNames: ['answer'], keys, effectOutcome: 'allow',
    countReads: installation.readGrants, onClose: installation.onClose, authorizeEvidenceRead,
    observeRecovery(_preview, requests) {originalRequests.push(...requests);},
  });
  const first = await open();
  const waiting = await first.run(programFor({state: 'deny-saved-evidence'}), 'json-direct-evidence-denied');
  assert.equal(waiting.status, 'needs_reconciliation');
  const ref = first.ref;
  assert.deepEqual((await first.reviewer.checkpoints()).items, []);
  await first.close();

  const saved = responseRecords(installation.root);
  assert.equal(saved.responses.length, 1);
  assert.deepEqual(saved.outcomes, []);
  const projections = [...installation.projections];
  const readGrants = installation.readGrants();
  const writeGrants = installation.writeGrants();
  assert.equal(installation.sends.length, 1);

  const reopened = await open(({canonicalRequestCid}) => {
    authorizations.push(canonicalRequestCid);
    return false;
  });
  const execution = await reopened.submitter.attach(ref);
  assert.deepEqual(execution.ref, ref);
  await assert.rejects(execution.reconcile(), {code: 'EffectEvidenceAccessDenied'});
  assert.equal((await execution.status()).status, 'needs_reconciliation');
  assert.equal(originalRequests.length, 1);
  assert.deepEqual(authorizations, originalRequests);
  assert.deepEqual(responseRecords(installation.root), saved);
  assert.deepEqual(installation.projections, projections);
  assert.equal(installation.readGrants(), readGrants);
  assert.equal(installation.writeGrants(), writeGrants);
  assert.equal(installation.sends.length, 1);
  await reopened.close();
});

test('direct JSON Effect stays in reconciliation when the provider reply is lost', async t => {
  const installation = await installationFor(t, {loseReply: true});
  const keys = combinedRowFixtureKeys();
  const open = async () => openCombinedRowEffectFixture({
    directory: join(installation.root, 'host'), effect: await installation.load(),
    resource: 'records', resultNames: ['answer'], keys, effectOutcome: 'allow',
    countReads: installation.readGrants, onClose: installation.onClose,
    observeRecovery() {assert.fail('An unanswered dispatch must not restore a projection');},
  });
  const first = await open();
  assert.equal((await first.run(programFor({reply: 'lost'}), 'json-direct-no-reply')).status, 'needs_reconciliation');
  const ref = first.ref;
  await first.close();

  const host = await open();
  const execution = await host.submitter.attach(ref);
  assert.equal((await execution.reconcile()).status, 'needs_reconciliation');
  assert.deepEqual(responseRecords(installation.root), {responses: [], outcomes: []});
  assert.deepEqual(installation.projections, []);
  assert.equal(installation.sends.length, 1);
  await host.close();
});

test('installed JSON update preserves approved value and exact recovered outcome keys after reopening', async t => {
  const payload = {é: 1, nested: [{line: 'unchanged'}]};
  // The opaque response retains distinct keys, including own __proto__.
  const responsePayload = JSON.parse('{"é":1,"e\\u0301":2,' +
    '"line\\r\\nkey":3,"line\\nkey":4,"lone\\rkey":5,' +
    '"":null,"__proto__":{"constructor":"data"},' +
    '"nested":[{"$json":{"é":"composed","e\\u0301":"decomposed"}},' +
    '{"text":"e\\u0301\\r\\nunchanged"}]}');
  await assertRecoveredJsonReply(t, {payload, responsePayload});
});

for (const [field, namespace, replace] of [
  ['status', 'client_effect_response_meta', original => {
    const [credential, status, digest] = original.split('\n');
    assert.equal(status, '201');
    return `${credential}\n200\n${digest}`;
  }],
  ['body', 'client_effect_response_bytes', original => {
    const changed = original.replace('"ok":true', '"ok":null');
    assert.notEqual(changed, original);
    return changed;
  }],
]) {
  test(`installed JSON update refuses a changed saved response ${field}`, async t => {
    const {installation, open, ref, value} = await approvedJsonUpdate(t, {payload: {next: true}});
    const database = new DatabaseSync(join(installation.root, 'host', 'state', 'client.sqlite3'));
    try {
      const [stored, ...others] = database.prepare('SELECT body FROM actql_records WHERE namespace = ?').all(namespace);
      assert.ok(stored);
      assert.equal(others.length, 0);
      const original = Buffer.from(stored.body).toString('utf8');
      const changed = Buffer.from(replace(original));
      assert.equal(changed.length, stored.body.length);
      assert.equal(database.prepare('UPDATE actql_records SET body = ? WHERE namespace = ?')
        .run(changed, namespace).changes, 1);
    } finally {
      database.close();
    }
    const projected = [...installation.projections];
    const reads = installation.readGrants();

    const host = await open();
    const execution = await host.submitter.attach(ref);
    await assert.rejects(execution.reconcile({signal: AbortSignal.timeout(10_000)}),
      {code: 'ClientHostFailure'});
    assert.equal((await execution.status()).status, 'needs_reconciliation');
    assert.deepEqual(responseRecords(installation.root).outcomes, []);
    assert.deepEqual(installation.projections, projected);
    assert.equal(installation.readGrants(), reads);
    assert.deepEqual(installation.sends, [dataJson(value)]);
    assert.equal(installation.writeGrants(), 1);
  });
}

test('installed JSON update with no saved reply remains uncertain without another send', async t => {
  const {installation, open, ref, value} = await approvedJsonUpdate(t, {payload: {next: true}, loseReply: true});
  const host = await open();
  const execution = await host.submitter.attach(ref);
  assert.deepEqual(execution.ref, ref);
  assert.equal((await execution.reconcile({signal: AbortSignal.timeout(10_000)})).status, 'needs_reconciliation');
  assert.deepEqual(responseRecords(installation.root), {responses: [], outcomes: []});
  assert.deepEqual(installation.projections, []);
  assert.deepEqual(installation.sends, [dataJson(value)]);
  assert.equal(installation.writeGrants(), 1);
});


for (const [label, authoredKey, changedKey] of [
  ['NFC', 'é', 'e\u0301'],
  ['CRLF', 'line\nkey', 'line\r\nkey'],
  ['CR', 'line\nkey', 'line\rkey'],
]) {
  test(`installed JSON update refuses a ${label}-changed request before send`,
    async t => {
      const payload = {nested: [{[authoredKey]: 'same value'}]};
      const installation = await installationFor(t, {
        changeRequestValue(value) {
          const changed = structuredClone(value);
          const object = changed.payload.$json.nested[0];
          object[changedKey] = object[authoredKey];
          delete object[authoredKey];
          return changed;
        },
      });
      const {host} = await openCombinedJsonFixture(installation);
      const refused = await host.run(programFor(payload), `json-mismatch-${label}`);
      assert.equal(refused.status, 'needs_reconciliation');
      assert.equal(refused.control.physical_stop, 'confirmed');
      assert.deepEqual(host.refusals, ['ForeignInstalledRowEffectRequest']);
      assert.equal(host.previews.length, 0);
      assert.deepEqual((await host.reviewer.checkpoints()).items, []);
      assert.deepEqual(installation.preparedValues, [{payload: {$json: payload}}]);
      assert.deepEqual(installation.sends, []);
      assert.equal(installation.writeGrants(), 0);
      assert.deepEqual(installation.projections, []);
    });
}

for (const entrance of ['program', 'json', 'yaml']) {
  test(`raw Effect JSON keys survive ${entrance} Preview, Journal and restart`, async t => {
    const payload = {'é': 1, 'e\u0301': 2, '\r': 3, '\n': 4, '\r\n': 5,
      nested: [{$json: {'e\u0301': 'e\u0301\r\nvalue'}}]};
    await assertRecoveredJsonReply(t, {payload, entrance});
  });
}


const literalKeyVectors = {cases: currentEffectLiteralKeyVectors()};

async function literalPreparation(payloadContract) {
  const {environmentWire} = await mappingEnvironment(payloadContract);
  const environment = moon.clientProgramCheckEnvironment(environmentWire,
    JSON.parse(environmentWire).evidence_bundle_cid,
    false, false, true, false, false, false, false);
  assert.ok(environment);
  // Only the authored JSON checker vectors below use this raw input port.
  // This returns no Request/Run owner or provider permission.
  return request => {
    const document = request.kind === 'program'
      ? JSON.stringify(request.input) : request.input.text;
    const outcome = moon.clientProgramPrepareEffectComputationWithParameters(
      document, 'json', environment, undefined, []);
    const original = moon.clientProgramEffectPreparationReady(outcome);
    assert.ok(original, moon.clientProgramEffectPreparationIssueCode(outcome));
    return original;
  };
}

test('raw Effect literal source identities match independent Stage and Program vectors', async () => {
  const prepare = await literalPreparation({type: 'json', nullable: true});
  for (const vector of literalKeyVectors.cases) {
    for (const kind of ['program', 'aql']) {
      const program = programFor(vector.payload);
      const prepared = prepare({kind, parameters: null,
        input: kind === 'program' ? program : {format: 'json', text: JSON.stringify(program)}});
      assert.equal(moon.clientProgramEffectDefinitionCid(prepared),
        vector.expected_definition_cid, `${vector.name}: ${kind} definition`);
      assert.equal(moon.clientProgramEffectSemanticsCid(prepared),
        vector.expected_program_cid, `${vector.name}: ${kind} semantics`);
    }
  }
});

async function openCombinedJsonFixture(installation, options = {}) {
  const diagnostics = [];
  const host = await openCombinedRowEffectFixture({directory: join(installation.root, 'host'),
    effect: await installation.load(), resource: 'records', effectOutcome: 'allow',
    countReads: installation.readGrants, onClose: installation.onClose, ...options,
    observe(event, detail) {
      if (event === 'dispatch_failed' || event === 'effect_preflight_failed') diagnostics.push({event, detail});
      options.observe?.(event, detail);
    }});
  return {host, diagnostics};
}

test('Object field normalization does not make Program identity depend on the Mapping', async t => {
  const payloadContract = {type: 'object', nullable: false, additional_properties: false,
    fields: {é: {type: 'number', nullable: false}}};
  const prepareObject = await literalPreparation(payloadContract);
  const prepareJson = await literalPreparation({type: 'json', nullable: false});
  const identities = [];
  for (const name of ['nfc-key', 'nfd-key']) {
    const vector = literalKeyVectors.cases.find(item => item.name === name);
    const request = {kind: 'program', input: programFor(vector.payload), parameters: null};
    const objectIdentity = moon.clientProgramEffectDefinitionCid(prepareObject(request));
    assert.equal(objectIdentity, vector.expected_definition_cid);
    assert.equal(moon.clientProgramEffectDefinitionCid(prepareJson(request)), objectIdentity);
    identities.push(objectIdentity);
  }
  assert.notEqual(...identities);
  const installation = await installationFor(t, {payloadContract, beforePayload: {é: 0}});
  const {host, diagnostics} = await openCombinedJsonFixture(installation);
  const run = await host.run(programFor({'e\u0301': 1}), 'typed-object-normalization');
  assert.equal(run.status, 'succeeded', JSON.stringify(diagnostics));
  assert.deepEqual(installation.preparedValues, [{payload: {é: 1}}]);
  assert.equal(installation.sends[0], '{"payload":{"é":1}}');
});

for (const [label, payload, nullable, expected] of [
  ['SQL NULL', null, true, null],
  ['ordinary $json object', {$json: null}, false, {$json: {$json: null}}],
]) {
  test(`Effect literal preserves ${label} through Preview and outcome`, async t => {
    const installation = await installationFor(t,
      {payloadContract: {type: 'json', nullable}});
    const {host, diagnostics} = await openCombinedJsonFixture(installation);
    const run = await host.run(programFor(payload), `literal-${nullable ? 'null' : 'envelope'}`);
    assert.equal(run.status, 'succeeded', JSON.stringify(diagnostics));
    assert.deepEqual(installation.preparedValues, [{payload: expected}]);
    assert.equal(host.previews.length, 1);
    assert.deepEqual(host.previews[0].body.effects[0].changes[0].after.value, {payload: expected});
    const {outcomes} = responseRecords(installation.root);
    assert.equal(outcomes.length, 1);
    assert.deepEqual(outcomes[0].result.echoed, expected);
  });
}


function createChildProgram() {
  return {version: 'actql/0.1', id: 'installed-create-original-child', stages: [{
    id: 'source', inputs: {}, steps: [{values: {schema: {
      payload: {type: 'string', nullable: false}}, rows: [{payload: 'original create'}]}, as: 'selected'}],
    results: {rows: {from: 'selected', fields: ['payload']}},
    effects: {save: {create: {target, mapping: mappingRef, from: {result: 'rows'}}}},
  }], results: {answer: {from: {stage: 'source', result: 'rows'}}}};
}

test('CREATE uses its original request child and retains it through capture release', async t => {
  const installation = await installationFor(t, {kind: 'create',
    payloadContract: {type: 'string', nullable: false}, requestChildMode: 'normal'});
  const {host, diagnostics} = await openCombinedJsonFixture(installation, {
    inspectCapture() {
      const [child] = installation.requestChildren;
      assert.equal(installation.requestChildren.length, 1,
        'CREATE must consume the installed original child rather than use the pure fallback');
      assert.equal(child.prepares, 1);
      assert.equal(child.pending, true);
      assert.deepEqual(installation.sends, []);
    },
  });
  const run = await host.run(createChildProgram(), 'create-original-child');
  assert.equal(run.status, 'succeeded', JSON.stringify(diagnostics));
  assert.equal(installation.sends.length, 1);
  assert.equal(installation.writeGrants(), 1);
  await host.close();
  const [child] = installation.requestChildren;
  assert.equal(installation.requestChildren.length, 1);
  assert.equal(child.prepares, 1);
  assert.equal(child.pending, false);
  assert.equal(child.releases, 1);
});

test('CREATE child preparation failure retires that original child without a write', async t => {
  const installation = await installationFor(t, {kind: 'create',
    payloadContract: {type: 'string', nullable: false}, requestChildMode: 'failure'});
  const {host} = await openCombinedJsonFixture(installation);
  const failure = await host.run(createChildProgram(), 'create-child-failure');
  assert.equal(failure.status, 'needs_reconciliation');
  assert.equal(failure.control.physical_stop, 'confirmed');
  assert.deepEqual(host.refusals, ['FixtureGuardedPrepareFailed']);
  assert.equal(host.previews.length, 0);
  assert.equal(installation.requestChildren.length, 1);
  assert.equal(installation.requestChildren[0].prepares, 1);
  assert.equal(installation.requestChildren[0].pending, false);
  assert.equal(installation.requestChildren[0].releases, 1);
  assert.equal(installation.writeGrants(), 0);
  assert.deepEqual(installation.sends, []);
});

for (const kind of ['update', 'create']) {
  test(`${kind} child pending cleanup retains the original failure and child until ACK`, async t => {
    const creating = kind === 'create';
    const installation = await installationFor(t, {kind, requestChildMode: 'pending-failure',
      ...(creating ? {payloadContract: {type: 'string', nullable: false}} : {})});
    let refusal;
    const {host} = await openCombinedJsonFixture(installation, {
      observe(event, detail) {
        if (event === 'capture_refused') refusal = detail;
      },
    });
    const program = creating ? createChildProgram() : programFor({next: true});
    try {
      const failed = await host.run(program, `${kind}-child-pending`);
      assert.equal(failed.status, 'needs_reconciliation');
      assert.equal(refusal?.cleanupPending, true, diagnostic(refusal));
      assert.equal(refusal.primaryFailure?.code, 'FixtureGuardedPrepareFailed');
      assert.equal(installation.requestChildren.length, 1);
      const [child] = installation.requestChildren;
      const handle = refusal.cleanupHandle;
      assert.ok(handle);
      assert.equal(child.pending, true);
      assert.equal((await handle.retry()).pending, true);
      assert.equal(refusal.cleanupHandle, handle);
      assert.equal(child.pending, true);
      assert.equal(child.prepares, 1);
      assert.equal(installation.readGrants(), creating ? 0 : 1);
      assert.equal(installation.writeGrants(), 0);
      assert.deepEqual(installation.sends, []);
    } finally {
      for (const child of installation.requestChildren) child.allowRetire = true;
      if (refusal?.cleanupHandle) {
        assert.equal((await refusal.cleanupHandle.retry()).pending, false);
        const [child] = installation.requestChildren;
        assert.equal(child.pending, false);
        assert.equal(child.prepares, 1);
      }
    }
  });
}
