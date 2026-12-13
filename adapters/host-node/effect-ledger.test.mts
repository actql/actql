import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {mkdtemp, readdir, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {checked as checkedRuntime} from '../host-common/runtime-result.mjs';
import {runtimeField} from '../host-common/compiler-binding.generated.mjs';
import {canonicalJson as canonicalValueJson} from
  '../../packages/sdk/host-port.mjs';
import {issuedEffectSetReceiptWires, retainIssuedEffectSetReceipt} from
  '../host-common/effect-receipt-custody.mjs';
import {canonicalJson} from
  '../host-common/publication-contract-control.fixture.mjs';
import {openEffectLedger} from './effect-ledger.mjs';
import {captureClaimedEffectCollectionResponse,
  captureClaimedEffectResponse} from './effect-physical-dispatch.mjs';
import {checkAuthorizedEffectMemberReceiptRowPartition,
  issueAuthorizedEffectMemberReceipt,
  issueAuthorizedEffectSetReceipt,
  readAuthorizedEffectTerminalOutcome} from
  './effect-response-recovery.mjs';

import type {TestContext} from 'node:test';
import type {effectApplicationControl} from '../host-common/effect-application-control.mjs';

type Control = ReturnType<typeof effectApplicationControl>;
type Options = Parameters<typeof openEffectLedger>[0];
type Ledger = ReturnType<typeof openEffectLedger>;
type Construction = NonNullable<Options['controlConstruction']>;
type Moon = Options['moon'] & Required<Pick<Options['moon'],
  'clientProgramInstalledEffectMemberReceiptConstruction' | 'strategyIssueEffectMemberReceiptFromRowPartitionFunded'>> &
  Readonly<{clientProgramInstalledLocalFileStoreControlWireBound(): number}>;
type EntryOptions = Readonly<{
  state?: string; fence?: number; attempt?: number; prior?: string | null; outcome?: string | null; fingerprint?: string;
}>;
type HistoryPage = Extract<ReturnType<Ledger['historyPage']>, {kind: 'page'}>;
type SingleClaim = ReturnType<Ledger['claimDispatch']>;
type BatchClaim = ReturnType<Ledger['claimDispatchBatch']>;
type DispatchOwnership = Pick<Extract<SingleClaim, {claimed: true}>, 'claimed' | 'dispatching'>;
type RefusedBatch = Extract<BatchClaim, {claimed: false}>;
type MemberReceipt = ReturnType<Ledger['issueMemberReceiptFromRowPartition']>;
type RowReceipt = ReturnType<Ledger['readAdmittedTerminalOutcome']>;
type StoredResponse = NonNullable<ReturnType<Ledger['response']>>;
type ReceiptRows = Readonly<{status: string; rows: readonly {row_preview_cid: string; state: string}[]}>;

const moon: Moon = await import(new URL(
  '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', import.meta.url,
).href);

const cid = (digit: string) => `sha256:${digit.repeat(64)}`;
const authorityScopeCid = cid('a');
const scopeCid =
  'sha256:caf2d10a1c26dfe7d79caf9a0d51645d5b29ad6c73fb2c6e036a3c2b04bf02c3';
const canonical = (value: Record<string, unknown>) => JSON.stringify(Object.fromEntries(
  Object.entries(value).sort(([left], [right]) => left.localeCompare(right)),
));
const hash = (value: string) => `sha256:${createHash('sha256').update(value).digest('hex')}`;
const entry = ({state = 'prepared', fence = 1, attempt = 0,
  prior = null, outcome = null, fingerprint = cid('4')}: EntryOptions = {}) => {
  const body = {
    attempt_sequence: attempt,
    canonical_request_cid: cid('1'),
    capability: 'unavailable',
    dispatch_key: cid('2'),
    effect_preview_cid: cid('3'),
    fence,
    intent_fingerprint_cid: fingerprint,
    logical_item_locator_cid: cid('5'),
    logical_request_scope_cid: scopeCid,
    original_membership_cid: cid('7'),
    outcome_receipt_cid: outcome,
    prior_entry_cid: prior,
    recovery_contract_cid: cid('8'),
    reservation_evidence_cid: cid('9'),
    retention_contract_cid: cid('a'),
    state,
    unit_definition_cid: cid('b'),
    version: 'actql-logical-item-ledger-entry/0.1',
  };
  const entryCid = hash(canonical(body));
  return Object.freeze({cid: entryCid, wire: canonical({...body,
    self_cid: entryCid})});
};

async function fixture(t: TestContext) {
  const root = await mkdtemp(join(tmpdir(), 'actql-effect-ledger-control-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  return root;
}

const open = (root: string) => openEffectLedger({moon, root, authorityScopeCid,
  callerRequestId: 'request-1', maxEntryBytes: 4096});
const effect = (runtimeCore(moon) as {effectApplicationControl: Control}).effectApplicationControl;

test('Effect receipt custody refuses unissued evidence without a ledger or preview', () => {
  const unissued = {set: {wire: 'unissued'}, members: [{wire: 17}]};
  assert.throws(() => issuedEffectSetReceiptWires(unissued, undefined, undefined),
    {code: 'EffectSetReceiptEvidenceNotOwned'});
});

test('Effect receipt custody retains only the string wires it actually checked', () => {
  const ledger = {}, preview = {};
  const reads = {set: 0, member: 0};
  const set = {get wire() { return reads.set++ === 0 ? 'original set' : 17; }};
  const member = {get wire() { return reads.member++ === 0 ? 'original member' : 23; }};
  const retained = retainIssuedEffectSetReceipt({set, members: [member], ledger, preview});
  assert.deepEqual(issuedEffectSetReceiptWires(retained, ledger, preview),
    {setWire: 'original set', memberWires: ['original member']});
  assert.deepEqual(reads, {set: 1, member: 1});
  assert.throws(() => retainIssuedEffectSetReceipt({
    set: {wire: 'set'}, members: [{wire: 23}], ledger, preview,
  }), {code: 'EffectSetReceiptEvidenceNotOwned'});
});

test('bounded formal history replay reuses admitted original transitions after restart', async t => {
  const root = await fixture(t);
  const first = open(root);
  const prepared = entry();
  const dispatching = entry({state:'dispatching', fence:2, attempt:1, prior:prepared.cid});
  first.append(prepared.wire); first.append(dispatching.wire);
  const page = first.historyPage(cid('5'), {after:null, maxEntries:1, maxWireBytes:4096}) as HistoryPage;
  assert.equal(page.generation, prepared.cid);
  assert.deepEqual(page.entries.map(row => row.entryJson), [prepared.wire]);
  first.close();
  const reopened = open(root);
  t.after(() => reopened.close());
  const after = {generation:prepared.cid, revision:1, entryCid:prepared.cid};
  const restored = reopened.historyPage(cid('5'), {after, maxEntries:1, maxWireBytes:4096}) as HistoryPage;
  assert.deepEqual(restored.entries.map(row => row.entryJson), [dispatching.wire]);
  assert.equal(restored.previous!.entryJson, prepared.wire);
  assert.equal(reopened.current(cid('5'))!.revision, 2);
});

test('a formal history cursor does not authorize another logical request scope', async t => {
  const root = await fixture(t);
  const first = open(root);
  t.after(() => first.close());
  const prepared = entry(); first.append(prepared.wire);
  const foreign = openEffectLedger({moon, root, authorityScopeCid,
    callerRequestId:'request-2', maxEntryBytes:4096});
  t.after(() => foreign.close());
  for (const after of [null, {generation:cid('f'), revision:1, entryCid:cid('f')}]) {
    assert.throws(() => foreign.historyPage(cid('5'), {after, maxEntries:1, maxWireBytes:4096}),
      {code:'EffectLedgerScopeMismatch'});
  }
});

test('logical request admission precedes durable Effect ledger creation',
  async t => {
    const root = await fixture(t);
    for (const callerRequestId of ['e\u0301', 'request\n1', 'x'.repeat(257)]) {
      assert.throws(() => openEffectLedger({moon, root, authorityScopeCid,
        callerRequestId}));
      assert.deepEqual(await readdir(root), []);
    }
    const ledger = openEffectLedger({moon, root, authorityScopeCid,
      callerRequestId: 'x'.repeat(256)});
    assert.equal(typeof ledger.scopeCid, 'string');
    ledger.close();
  });

test('a logical item locator keeps the exact text of its target identity',
  () => {
    const scope = effect.logicalRequestScope(authorityScopeCid,
      'request-1', 32);
    const locate = (target: unknown) => effect.logicalItemLocatorCid(
      effect.logicalItemLocator(scope, 'program-1', 'node-1', 'WriteOne',
        canonicalValueJson(target), 64, 128, 8, 3));
    // Decomposed and composed targets, and CR/LF text, are distinct rows.
    assert.notEqual(locate('e\u0301'), locate('\u00e9'));
    assert.notEqual(locate({key: 'a\r\nb'}), locate({key: 'a\nb'}));
    assert.equal(locate('e\u0301'), locate('e\u0301'));
  });

function batchClaims() {
  const scope = effect.logicalRequestScope(authorityScopeCid,
    'request-1', 32);
  return ['row-1', 'row-2'].map(row => {
    const key = effect.dispatchKey(scope, cid('b'),
      JSON.stringify(row), 32, 8, 3);
    const locator = effect.logicalItemLocator(scope, 'program-1',
      'node-1', 'WriteOne', JSON.stringify({row}), 64, 128, 8, 3);
    const canonicalRequestCid = cid('f');
    const basis = effect.ledgerBasis(scope, locator, key,
      cid('c'), cid('d'), cid('e'), canonicalRequestCid, cid('0'),
      'unavailable', cid('1'), cid('2'));
    return {scope, locator, key, basis,
      intentFingerprintCid: cid('e'), canonicalRequestCid};
  });
}

function admittedProgressFixture(firstPolicy = 'continue', firstRows = 2) {
  const scope = effect.logicalRequestScope(authorityScopeCid,
    'request-1', 32);
  const authoring =
    'sha256:633e8876a362716def8f98ac40a7cc85b5583602690954e890c43372517b4e0a';
  const rowSpecs = [
    {id: 'WriteOne', rows: Array.from({length:firstRows}, (_, index) => `row-${index + 1}`),
      rowCids: Array.from({length:firstRows}, (_, index) => cid((index + 3).toString(16))),
      policy: firstPolicy, target: cid('1')},
    {id: 'WriteTwo', rows: [`row-${firstRows + 1}`], rowCids: [cid('5')],
      policy: 'halt', target: cid('2')},
  ];
  const effects = rowSpecs.map(({id, rows, rowCids, policy, target}) => ({
    effect_id: id, effect_kind: 'update', target: 'Object',
    mapping: 'mapping:fixture', resolved_mapping_contract_cid: cid('a'),
    effect_identity_cid: cid(id === 'WriteOne' ? 'a' : 'b'),
    preview_strength: 'full_diff',
    source_binding_cid: cid('a'), capability_evidence_cid: cid('a'),
    authority_scope_cid: cid('a'),
    write_footprint: {kind: 'exact_targets',
      resource_identity_scheme_cid: cid('a'), provider_namespace: 'provider',
      provider_boundary_cid: cid('a'), resource_kind: 'Object',
      provider_object_identity_cids: [target]},
    count: rows.length, max_items: rows.length, required_permissions: ['write'],
    approval: 'none', on_item_failure: policy,
    changes: rows.map((row, index) => ({
      target_row_identity: row,
      target_guard: {state: 'version', version_cid: cid('a')},
      intended_changes: {state: 'present', value: {}},
      before: {state: 'present', value: {}},
      after: {state: 'present', value: {}},
      row_preview_cid: rowCids[index],
      row_idempotency_key: cid((index + (id === 'WriteOne' ? 6 : 8)).toString(16)),
    })),
    row_order: rowCids as readonly string[], effect_member_preview_cid: cid('a'), executed: false,
  }));
  const preview = {
    version: 'actql-effect-preview/0.1', sensitivity: 'private',
    retention_class: 'authority-evidence', encryption_required: true,
    program_semantics_cid: cid('a'), program_definition_cid: cid('a'),
    invocation_cid: cid('a'), run_identity_cid: cid('a'),
    compiled_plan_cid: cid('a'), check_environment_cid: cid('a'),
    authoring_context: {version: 'actql-authoring-context/0.1',
      program_definition_cid: cid('a'), annotations: [],
      authoring_context_cid: authoring},
    barrier_provenance_cids: [], model_derived: false,
    model_task_contract_cids: [], model_invocation_evidence_cids: [],
    model_response_artifact_cids: [], effects, executed: false,
    effect_preview_cid: cid('a'),
  };
  const rowIdentities = effect.derivePreviewRowIdentities(
    canonicalJson(preview), 16384, 512, 12);
  for (let index = 0; index < effects.length; index++) {
    effects[index].row_order = rowIdentities[index];
    effects[index].changes.forEach((change, row) => {
      change.row_preview_cid = rowIdentities[index][row];
    });
  }
  const identities = effect.derivePreviewIdentities(
    canonicalJson(preview), 16384, 512, 12);
  for (let index = 0; index < effects.length; index++) {
    effects[index].effect_member_preview_cid = identities[index + 1];
  }
  preview.effect_preview_cid = effect.derivePreviewIdentities(
    canonicalJson(preview), 16384, 512, 12)[0];
  const claims = rowSpecs.map(({id, rows}) => rows.map(row => {
    const correlation = JSON.stringify(row);
    const key = effect.dispatchKey(scope, preview.effect_preview_cid,
      correlation, 32, 8, 3);
    const locator = effect.logicalItemLocator(scope, 'program-1',
      'node-1', id, correlation, 64, 128, 8, 3);
    const canonicalRequestCid = cid('f');
    const basis = effect.ledgerBasis(scope, locator, key,
      cid('c'), cid('d'), cid('e'), canonicalRequestCid, cid('0'),
      'unavailable', cid('1'), cid('2'));
    return {scope, locator, key, basis,
      intentFingerprintCid: cid('e'), canonicalRequestCid};
  }));
  for (let member = 0; member < claims.length; member++) {
    for (let row = 0; row < claims[member].length; row++) {
      effects[member].changes[row].row_idempotency_key =
        effect.dispatchKeyCid(claims[member][row].key);
    }
  }
  const admitted = effect.admitPreviewIdentity(
    canonicalJson(preview), cid('a'), authoring, scope,
    claims.map(rows => rows.map(claim => claim.key)), 16384, 512, 12);
  return {admitted, members: claims.map(rows => ({claims: rows})), claims};
}

function countedFrontierRuntime() {
  const calls = {facts: 0, prepared: 0, next: 0, admit: 0};
  const names: Readonly<Record<PropertyKey, keyof typeof calls | undefined>> = {
    strategyEffectLedgerClaimFactsStatus: 'facts',
    strategyEffectIssuePreparedLedgerEntry: 'prepared',
    strategyEffectIssueNextLedgerEntry: 'next',
    strategyEffectAdmitLedgerEntry: 'admit',
  };
  // Every selected call still enters the actual imported Core. These counts
  // observe constructor selection; they provide no claim or send authority.
  const countedMoon = new Proxy(moon, {get(target, name) {
    const value = Reflect.get(target, name);
    const counter = names[name];
    return counter === undefined ? value : (...args: unknown[]) => {
      calls[counter]++;
      return value(...args);
    };
  }});
  return {moon: countedMoon, calls,
    reset() { for (const name of Object.keys(calls)) calls[name as keyof typeof calls] = 0; }};
}

const frontierReady = (value: unknown) => Array.from(
  {length: effect.setFrontierReadyCount(value)},
  (_, index) => [effect.setFrontierReadyMember(value, index),
    effect.setFrontierReadyRow(value, index)]);

test('frontier checks immutable claim facts without draft issuers and keeps durable heads and flights fresh',
  async t => {
    const root = await fixture(t);
    const counted = countedFrontierRuntime();
    const reader = openEffectLedger({moon: counted.moon, root,
      authorityScopeCid, callerRequestId: 'request-1', maxEntryBytes: 4096});
    const writer = open(root);
    t.after(() => reader.close());
    t.after(() => writer.close());
    const {admitted, members, claims} = admittedProgressFixture();
    const ready = () => frontierReady(
      reader.frontierFromDurableHeads(admitted, members, 48));
    counted.reset();
    assert.deepEqual(ready(), [[0, 0], [1, 0]]);
    assert.deepEqual(counted.calls, {facts: 3, prepared: 0, next: 0, admit: 0});

    const ownership = writer.claimDispatch(claims[0][0]);
    assert.equal(ownership.claimed, true);
    const finish = writer.beginPhysicalFlight(
      ownership.dispatching, claims[0][0]);
    t.after(finish);
    counted.reset();
    assert.deepEqual(ready(), [[1, 0]]);
    assert.deepEqual(counted.calls, {facts: 3, prepared: 0, next: 0, admit: 1});
    const unknown = effect.issueNextLedgerEntry(
      ownership.dispatching, 'unknown', '', 4096, 64, 4);
    writer.append(effect.ledgerEntryWire(unknown));
    counted.reset();
    // A new durable head does not pretend the original physical call ended.
    assert.deepEqual(ready(), [[1, 0]]);
    assert.deepEqual(counted.calls, {facts: 3, prepared: 0, next: 0, admit: 1});
    finish(); finish();
    counted.reset();
    assert.deepEqual(ready(), [[0, 1], [1, 0]]);
    assert.deepEqual(counted.calls, {facts: 3, prepared: 0, next: 0, admit: 1});
    reader.close();
    const reopened = openEffectLedger({moon: counted.moon, root,
      authorityScopeCid, callerRequestId: 'request-1', maxEntryBytes: 4096});
    t.after(() => reopened.close());
    counted.reset();
    assert.deepEqual(frontierReady(reopened.frontierFromDurableHeads(
      admitted, members, 48)), [[0, 1], [1, 0]]);
    assert.deepEqual(counted.calls, {facts: 3, prepared: 0, next: 0, admit: 1});
    assert.equal(reopened.claimDispatch(claims[0][0]).claimed, false);
  });

test('frontier preserves the original tight byte node and depth codec refusals',
  async t => {
    const {admitted, members, claims} = admittedProgressFixture();
    for (const limits of [
      {maxEntryBytes: 512}, {maxNodes: 1}, {maxDepth: 0},
    ]) {
      const root = await fixture(t);
      const counted = countedFrontierRuntime();
      const ledger = openEffectLedger({moon: counted.moon, root,
        authorityScopeCid, callerRequestId: 'request-1',
        maxEntryBytes: 4096, ...limits});
      t.after(() => ledger.close());
      counted.reset();
      assert.throws(() => ledger.frontierFromDurableHeads(
        admitted, members, 48), {code: 'MoonBitHostFailure'});
      assert.deepEqual(counted.calls,
        {facts: 1, prepared: 1, next: 0, admit: 0});
      assert.equal(ledger.current(effect.logicalItemLocatorCid(
        claims[0][0].locator)), undefined);
    }
  });

test('frontier rejects foreign duplicated claim facts without issuing draft entries',
  async t => {
    const root = await fixture(t);
    const counted = countedFrontierRuntime();
    const ledger = openEffectLedger({moon: counted.moon, root,
      authorityScopeCid, callerRequestId: 'request-1', maxEntryBytes: 4096});
    t.after(() => ledger.close());
    const {admitted, members, claims} = admittedProgressFixture();
    const original = claims[0][0];
    const foreignScope = effect.logicalRequestScope(
      authorityScopeCid, 'foreign-request', 32);
    for (const changed of [
      {scope: foreignScope}, {locator: claims[0][1].locator},
      {key: claims[0][1].key}, {intentFingerprintCid: cid('9')},
      {canonicalRequestCid: cid('9')},
    ]) {
      const selected = [{claims: [{...original, ...changed}, claims[0][1]]},
        members[1]];
      counted.reset();
      assert.throws(() => ledger.frontierFromDurableHeads(
        admitted, selected, 48), {code: 'EffectProgressBindingMismatch'});
      assert.deepEqual(counted.calls,
        {facts: 1, prepared: 0, next: 0, admit: 0});
    }
    assert.equal(ledger.current(effect.logicalItemLocatorCid(
      original.locator)), undefined);
  });

test('whole-set intents are durable and atomic before any dispatch',
  async t => {
    const root = await fixture(t);
    const {admitted, members, claims} = admittedProgressFixture();
    const limited = openEffectLedger({moon, root, authorityScopeCid,
      callerRequestId: 'request-1', maxEntryBytes: 4096,
      maxStoredBytes: 1500});
    assert.throws(() => limited.prepareSetIntents(admitted, members, 100),
      {code: 'EffectLedgerCapacityExceeded'});
    for (const claim of claims.flat()) {
      assert.equal(limited.current(effect.logicalItemLocatorCid(
        claim.locator)), undefined);
    }
    limited.close();
    const ledger = open(root);
    assert.equal(ledger.prepareSetIntents(admitted, members, 100), 3);
    for (const claim of claims.flat()) {
      const head = ledger.currentAdmitted(effect.logicalItemLocatorCid(
        claim.locator));
      assert.equal(effect.ledgerEntryStateCode(head), 0);
    }
    ledger.close();
    const restarted = open(root);
    t.after(() => restarted.close());
    assert.equal(restarted.prepareSetIntents(admitted, members, 100), 0);
    assert.throws(() => restarted.recoverRecordedClaims({
      preview: admitted, scope: claims[0][0].scope,
      programId: 'program-1', nodeId: 'node-1',
      maxRows: 3, maxWork: 100,
    }), {code: 'EffectRecoveryHasSendableRows'});
    const recovered = restarted.recoverClaimFacts({
      preview: admitted, scope: claims[0][0].scope,
      programId: 'program-1', nodeId: 'node-1',
      maxRows: 3, maxWork: 100,
    });
    assert.deepEqual(recovered.members.map(member => member.claims.map(
      claim => claim.canonicalRequestCid)),
    claims.map(rows => rows.map(claim => claim.canonicalRequestCid)));
    assert.equal(effect.setFrontierReadyCount(recovered.frontier), 2);
    const originalKeys = claims.map(rows => rows.map(claim => claim.key));
    const borrowed = restarted.recoverClaimFacts({
      preview: admitted, scope: claims[0][0].scope,
      programId: 'program-1', nodeId: 'node-1', maxRows: 3, maxWork: 100,
    }, originalKeys);
    for (const [member, rows] of borrowed.members.entries()) {
      for (const [row, claim] of rows.claims.entries()) {
        assert.strictEqual(claim.key, originalKeys[member][row]);
        assert.equal(claim.canonicalRequestCid, claims[member][row].canonicalRequestCid);
      }
    }
    assert.throws(() => restarted.recoverClaimFacts({
      preview: admitted, scope: claims[0][0].scope,
      programId: 'another-program', nodeId: 'node-1',
      maxRows: 3, maxWork: 100,
    }), {code: 'MoonBitHostFailure'});
    const foreign = members.map((member, index) => index === 1
      ? {claims: [{...member.claims[0], canonicalRequestCid: cid('e')}]}
      : member);
    assert.throws(() => restarted.prepareSetIntents(admitted, foreign, 100),
      {code: 'EffectProgressBindingMismatch'});
    for (const claim of claims.flat()) {
      assert.equal(effect.ledgerEntryStateCode(restarted.currentAdmitted(
        effect.logicalItemLocatorCid(claim.locator))), 0);
    }
  });

test('recovered possible dispatch never becomes a second send', async t => {
  const root = await fixture(t);
  const {admitted, members, claims} = admittedProgressFixture();
  const first = open(root);
  assert.equal(first.prepareSetIntents(admitted, members, 100), 3);
  const dispatched = first.claimDispatch(claims[0][0]);
  assert.equal(dispatched.claimed, true);
  first.close();
  const restarted = open(root);
  t.after(() => restarted.close());
  const recovered = restarted.recoverClaimFacts({
    preview: admitted, scope: claims[0][0].scope,
    programId: 'program-1', nodeId: 'node-1',
    maxRows: 3, maxWork: 100,
  });
  const ready = Array.from({
    length: effect.setFrontierReadyCount(recovered.frontier),
  }, (_, index) => [
    effect.setFrontierReadyMember(recovered.frontier, index),
    effect.setFrontierReadyRow(recovered.frontier, index),
  ]);
  assert.deepEqual(ready, [[0, 1], [1, 0]]);
  assert.equal(restarted.claimDispatch(recovered.members[0].claims[0])
    .claimed, false);
  assert.equal(restarted.claimDispatch(recovered.members[0].claims[1])
    .claimed, true);
});

for (const refused of [false, true]) {
  test(`installed Ledger selects real row and Receipt constructors before their work: refused=${refused}`, async t => {
    const root = await fixture(t), events: string[] = [], refusal = new Error('Response reservation refused');
    const construction: Construction = (receiver, method, args) => Reflect.apply(method, receiver, args);
    construction.ledgerRow = (receiver, method, args, kind, bytes, nodes, depth, responseBytes) => {
      assert.deepEqual([bytes, nodes, depth, responseBytes], [4096, 64, 4, 4096]);
      events.push(kind);
      if (refused && kind === 'response') throw refusal;
      return Reflect.apply(method, receiver, args);
    };
    construction.ledgerCodec = (receiver, method, args) => Reflect.apply(method, receiver, args);
    construction.receiptCodec = (receiver, method, args, wire, nodes, depth, receiptWire) => {
      assert.equal(typeof wire, 'string');
      assert.equal(nodes, 512); assert.equal(depth, 16);
      events.push(receiptWire ? 'admit-receipt' : 'issue-receipt');
      return Reflect.apply(method, receiver, args);
    };
    construction.ledgerHistory = (count, wireUnits) => {
      assert(Number.isSafeInteger(count) && count > 0);
      assert(Number.isSafeInteger(wireUnits) && wireUnits > 0);
      events.push('history');
    };
    const ledger = openEffectLedger({moon, root, authorityScopeCid,
      callerRequestId: 'request-1', maxEntryBytes: 4096, maxResponseBytes: 4096,
      controlConstruction: construction});
    t.after(() => ledger.close());
    const {admitted, claims} = admittedProgressFixture('continue', 1), claim = claims[0][0];
    let physicalCalls = 0;
    const capture = () => captureClaimedEffectResponse({ledger, claim,
      requestCid: claim.canonicalRequestCid, execute: async () => {
        physicalCalls++; return {observation: {useCid: cid('4'), statusCode: 201,
          body: Buffer.from('{"success":true}')}};
      }});
    if (refused) {
      await assert.rejects(capture(), cause => cause === refusal);
      assert.equal(ledger.readClaimedResponse(claim), undefined);
      assert.equal((await capture()).claimed, false);
      assert.equal(physicalCalls, 1, 'an unrecorded response never permits another send');
      assert.equal(events.includes('issue-receipt'), false);
      return;
    }
    assert.equal((await capture()).claimed, true);
    const recorded = ledger.recordAdmittedRowOutcome({claim, preview: admitted,
      memberIndex: 0, previewRowIndex: 0,
      outcomeWire: '{"result":{"id":"a001"},"state":"applied"}'});
    assert.equal(recorded.custody.created, true);
    ledger.commitAdmittedRowOutcome({claim, preview: admitted, memberIndex: 0, previewRowIndex: 0});
    const receipt = ledger.issueMemberReceiptFromRowPartition({preview: admitted,
      memberIndex: 0, rowOwners: [{claim}]});
    const body = JSON.parse(receipt.wire);
    assert.equal(body.rows.length, 1); assert.equal(body.rows[0].state, 'applied');
    for (const kind of ['entry', 'response', 'receipt', 'quantity', 'issue-receipt', 'admit-receipt', 'history']) {
      assert(events.includes(kind), `The actual installed path must use its ${kind} boundary`);
    }
    assert.equal(physicalCalls, 1);
  });
}

test('saved response issues one exact terminal row Receipt before Ledger head',
  async t => {
    const root = await fixture(t);
    const ledger = open(root);
    const {admitted, claims} = admittedProgressFixture();
    const claim = claims[0][0];
    const sent = await captureClaimedEffectResponse({
      ledger, claim, requestCid: claim.canonicalRequestCid,
      execute: async () => ({observation: {
        useCid: cid('4'), statusCode: 201,
        body: Buffer.from('{"success":true}'),
      }}),
    });
    assert.equal(ledger.readClaimedOutcome(claim), undefined);
    assert.throws(() => ledger.recordAdmittedRowOutcome({
      claim, preview: admitted, memberIndex: 0, previewRowIndex: 1,
      outcomeWire: '{"result":{"id":"a001"},"state":"applied"}',
    }), {code: 'MoonBitHostFailure'});
    const recorded = ledger.recordAdmittedRowOutcome({
      claim, preview: admitted, memberIndex: 0, previewRowIndex: 0,
      outcomeWire: '{"result":{"id":"a001"},"state":"applied"}',
    });
    assert.equal(recorded.custody.created, true);
    assert.equal(JSON.parse(recorded.receipt.wire).dispatch_entry_cid,
      effect.ledgerEntryCid((sent.ownership as DispatchOwnership).dispatching));
    assert.equal(ledger.recordAdmittedRowOutcome({
      claim, preview: admitted, memberIndex: 0, previewRowIndex: 0,
      outcomeWire: '{"result":{"id":"a001"},"state":"applied"}',
    }).custody.created, false);
    const terminalRead = {ledger, claims: claim, commonMoon: moon,
      expectedRequestCid: claim.canonicalRequestCid,
      preview: admitted, memberIndex: 0, previewRowIndex: 0};
    await assert.rejects(readAuthorizedEffectTerminalOutcome<StoredResponse, RowReceipt>({
      ...terminalRead, authorizeEvidenceRead: async () => true,
    }), {code: 'EffectRowOutcomeNotTerminal'});
    const firstUnknown = effect.issueNextLedgerEntry(
      (sent.ownership as DispatchOwnership).dispatching, 'unknown', '', 4096, 64, 4);
    ledger.append(effect.ledgerEntryWire(firstUnknown));
    const secondUnknown = effect.issueNextLedgerEntry(
      firstUnknown, 'unknown', '', 4096, 64, 4);
    ledger.append(effect.ledgerEntryWire(secondUnknown));
    assert.equal(ledger.commitAdmittedRowOutcome({
      claim, preview: admitted, memberIndex: 0, previewRowIndex: 0,
    }).transition.created, true);
    assert.equal(ledger.commitAdmittedRowOutcome({
      claim, preview: admitted, memberIndex: 0, previewRowIndex: 0,
    }).transition.created, false);
    const locatorCid = effect.logicalItemLocatorCid(claim.locator);
    const terminal = ledger.currentAdmitted(locatorCid);
    const saved = ledger.readClaimedResponse(claim)!;
    const receiptArgs = [admitted, 0, 0, claim.scope, claim.locator,
      claim.key, claim.canonicalRequestCid, terminal] as const;
    assert.throws(() => effect.issueRowReceiptTerminalEntry(
      ...receiptArgs, [terminal], saved.dispatchEntryCid,
      saved.credentialUseCid, saved.responseBytes, saved.statusCode,
      recorded.receipt.wire, 1_000_000, 4096, 512, 16,
    ), {code: 'MoonBitHostFailure'});
    const history = ledger.history(locatorCid, 20).map(row =>
      effect.admitLedgerEntry(row.entryJson, 4096, 64, 4));
    assert.equal(effect.ledgerEntryCid(effect.issueRowReceiptTerminalEntry(
      ...receiptArgs, history, saved.dispatchEntryCid,
      saved.credentialUseCid, saved.responseBytes, saved.statusCode,
      recorded.receipt.wire, 1_000_000, 4096, 512, 16,
    )), effect.ledgerEntryCid(terminal));
    ledger.close();
    const restarted = open(root);
    t.after(() => restarted.close());
    assert.equal(restarted.readClaimedOutcome(claim)!.outcomeCid,
      recorded.receipt.identity);
    assert.equal(restarted.readClaimedOutcome(claim)!.outcomeJson,
      recorded.receipt.wire);
    await assert.rejects(readAuthorizedEffectTerminalOutcome<StoredResponse, RowReceipt>({
      ...terminalRead, ledger: restarted,
      authorizeEvidenceRead: async () => false,
    }), {code: 'EffectEvidenceAccessDenied'});
    const observedTerminal = await readAuthorizedEffectTerminalOutcome<StoredResponse, RowReceipt>({
      ...terminalRead, ledger: restarted,
      authorizeEvidenceRead: async () => true,
    });
    assert.equal(observedTerminal.receipt!.identity, recorded.receipt.identity);
    const other = claims[0][1];
    const memberReceipt = runtimeCore(moon).publicationControl.seal(
      'effect_apply_receipt', JSON.stringify({
        version: 'actql-effect-apply-receipt/0.1',
        run_identity_cid: cid('a'),
        effect_preview_cid: JSON.parse(recorded.receipt.wire)
          .effect_preview_cid,
        effect_member_preview_cid: JSON.parse(recorded.receipt.wire)
          .effect_member_preview_cid,
        rows: [{row_index: 0,
          row_preview_cid: effect.previewOrderedRowCid(admitted, 0, 0),
          state: 'applied',
          dispatch_entry_cid: saved.dispatchEntryCid,
          attempt_sequence: 1,
          outcome_receipt_cid: recorded.receipt.identity},
        {row_index: 1,
          row_preview_cid: effect.previewOrderedRowCid(admitted, 0, 1),
          state: 'unattempted'}],
        status: 'partial_failure',
      }), {maxWireBytes: 4096, maxNodes: 512, maxDepth: 16});
    const checkMember = (heads: readonly unknown[], rowReceipts: readonly (string | undefined)[], activeOwners = [false, false]) =>
      effect.checkMemberReceiptRowPartitionEvidence(
        admitted, 0, [claim.scope, other.scope],
        [claim.locator, other.locator], [claim.key, other.key],
        [claim.basis, other.basis], heads, activeOwners, rowReceipts,
        memberReceipt.wire, 2, 4096, 512, 16);
    assert.equal(checkMember([terminal, undefined],
      [observedTerminal.receipt!.wire, undefined]), true);
    assert.equal(restarted.checkMemberReceiptRowPartitionEvidence({
      preview: admitted, memberIndex: 0,
      rowOwners: [{claim}, {claim: other}],
      memberReceiptWire: memberReceipt.wire,
    }), true);
    const memberRead = {ledger: restarted, preview: admitted,
      memberIndex: 0, rowOwners: [{claim}, {claim: other}],
      memberReceiptWire: memberReceipt.wire, commonMoon: moon};
    await assert.rejects(checkAuthorizedEffectMemberReceiptRowPartition({
      ...memberRead, authorizeEvidenceRead: async () => false,
    }), {code: 'EffectEvidenceAccessDenied'});
    const inspected = [];
    assert.equal(await checkAuthorizedEffectMemberReceiptRowPartition({
      ...memberRead, authorizeEvidenceRead: async binding => {
        inspected.push(binding.logicalItemLocatorCid);
        return true;
      },
    }), true);
    assert.equal(inspected.length, 2);
    await assert.rejects(issueAuthorizedEffectMemberReceipt({
      ...memberRead, authorizeEvidenceRead: async () => false,
    }), {code: 'EffectEvidenceAccessDenied'});
    const issuedMember = await issueAuthorizedEffectMemberReceipt({
      ...memberRead, authorizeEvidenceRead: async () => true,
    });
    assert.equal((issuedMember as MemberReceipt).identity, memberReceipt.identity);
    assert.equal(issuedMember.wire, memberReceipt.wire);
    const setReceipt = {
      ledger: restarted, preview: admitted, commonMoon: moon,
      members: claims.map(rows => ({
        rowOwners: rows.map(item => ({claim: item})), replayed: false,
      })),
      limits: {maxWireBytes: 4096, maxNodes: 512, maxDepth: 16},
    };
    const unavailable = new Error('Injected receipt evidence I/O');
    let attempts = 0;
    for (const expectedAttempts of [1, 2]) {
      await assert.rejects(issueAuthorizedEffectSetReceipt({
        ...setReceipt,
        async authorizeEvidenceRead(binding) {
          attempts++;
          assert.equal(binding.logicalItemLocatorCid, locatorCid);
          throw unavailable;
        },
      }), error => error === unavailable);
      assert.equal(attempts, expectedAttempts);
      assert.equal(effect.ledgerEntryCid(restarted.currentAdmitted(locatorCid)),
        effect.ledgerEntryCid(terminal));
      const response = restarted.readClaimedResponse(claim);
      const outcome = restarted.readClaimedOutcome(claim);
      assert.ok(response && outcome);
      assert.deepEqual(response.responseBytes, saved.responseBytes);
      assert.equal(outcome.outcomeJson, recorded.receipt.wire);
    }
    const issuedSet = await issueAuthorizedEffectSetReceipt({
      ...setReceipt, authorizeEvidenceRead: async () => true,
    });
    assert.equal(issuedSet.members[0].identity, memberReceipt.identity);
    assert.equal(issuedSet.members.length, 2);
    assert.equal(issuedEffectSetReceiptWires(
      issuedSet, restarted, admitted,
    ).setWire, issuedSet.set.wire);
    assert.throws(() => issuedEffectSetReceiptWires(
      {...issuedSet}, restarted, admitted,
    ), {code: 'EffectSetReceiptEvidenceNotOwned'});
    assert.throws(() => issuedEffectSetReceiptWires(
      issuedSet, ledger, admitted,
    ), {code: 'EffectSetReceiptEvidenceNotOwned'});
    assert.equal(JSON.parse(issuedSet.set.wire).status, 'partial_failure');
    assert.deepEqual(JSON.parse(issuedSet.set.wire).effects
      .map((member: {state: string}) => member.state), ['failed', 'unattempted']);
    const mutableClaim = {...claim};
    const mutableOwners = [{claim: mutableClaim}, {claim: other}];
    assert.equal(await checkAuthorizedEffectMemberReceiptRowPartition({
      ...memberRead, rowOwners: mutableOwners,
      authorizeEvidenceRead: async () => {
        mutableClaim.canonicalRequestCid = cid('f');
        mutableOwners.reverse();
        return true;
      },
    }), true);
    assert.throws(() => restarted.checkMemberReceiptRowPartitionEvidence({
      preview: admitted, memberIndex: 0,
      rowOwners: [{claim: other}, {claim}],
      memberReceiptWire: memberReceipt.wire,
    }), {code: 'MoonBitHostFailure'});
    assert.throws(() => checkMember([terminal, undefined],
      [undefined, undefined]), {code: 'MoonBitHostFailure'});
    assert.throws(() => checkMember([terminal, undefined],
      [observedTerminal.receipt!.wire, undefined], [true, false]),
    {code: 'MoonBitHostFailure'});
    await assert.rejects(readAuthorizedEffectTerminalOutcome<StoredResponse, RowReceipt>({
      ...terminalRead, ledger: restarted, previewRowIndex: 1,
      authorizeEvidenceRead: async () => true,
    }), {code: 'MoonBitHostFailure'});
  });

test('durable row heads determine multi-member progress after restart',
  async t => {
    const root = await fixture(t);
    const first = open(root);
    t.after(() => first.close());
    const {admitted, members, claims} = admittedProgressFixture();
    const firstMember = claims[0];
    const ready = (ledger: Ledger) => {
      const frontier = ledger.frontierFromDurableHeads(admitted, members, 48);
      return Array.from({length: effect.setFrontierReadyCount(frontier)},
        (_, index) => [effect.setFrontierReadyMember(frontier, index),
          effect.setFrontierReadyRow(frontier, index)]);
    };
    assert.deepEqual(ready(first), [[0, 0], [1, 0]]);
    const ownership = first.claimDispatch(firstMember[0]);
    assert.equal(ownership.claimed, true);
    // A durable claim alone is possible dispatch, not an active call.
    assert.deepEqual(ready(first), [[0, 1], [1, 0]]);
    const unknown = effect.issueNextLedgerEntry((ownership as DispatchOwnership).dispatching,
      'unknown', '', 4096, 64, 4);
    first.append(effect.ledgerEntryWire(unknown));
    assert.deepEqual(ready(first), [[0, 1], [1, 0]]);
    first.close();
    const restarted = open(root);
    t.after(() => restarted.close());
    assert.deepEqual(ready(restarted), [[0, 1], [1, 0]]);
    const continued = restarted.frontierFromDurableHeads(
      admitted, members, 48);
    assert.deepEqual(Array.from({length: effect.setFrontierReadyCount(continued)},
      (_, index) => [effect.setFrontierReadyMember(continued, index),
        effect.setFrontierReadyRow(continued, index)]),
    [[0, 1], [1, 0]]);
    assert.equal(effect.setFrontierOutcome(continued), 0);
    const scope = firstMember[0].scope;
    const canonicalRequestCid = firstMember[0].canonicalRequestCid;
    const foreign = {...firstMember[0],
      basis: effect.ledgerBasis(scope, firstMember[0].locator,
        firstMember[0].key, cid('9'), cid('d'), cid('e'),
        canonicalRequestCid, cid('0'), 'unavailable', cid('1'), cid('2'))};
    assert.throws(() => restarted.frontierFromDurableHeads(admitted, [
      {claims: [foreign, firstMember[1]]}, members[1],
    ], 48), {code: 'MoonBitHostFailure'});
    assert.throws(() => restarted.frontierFromDurableHeads(admitted, [
      {claims: [firstMember[0], firstMember[0]]}, members[1],
    ], 48), {code: 'EffectProgressDuplicateLocator'});
    assert.throws(() => restarted.frontierFromDurableHeads(admitted, [
      members[1], members[0],
    ], 48), {code: 'MoonBitHostFailure'});
    assert.throws(() => restarted.frontierFromDurableHeads(admitted, [
      members[0],
    ], 48), {code: 'MoonBitHostFailure'});
  });

test('recorded claims recover from exact Preview and durable heads',
  async t => {
    const root = await fixture(t);
    const first = open(root);
    const {admitted, claims} = admittedProgressFixture();
    const scope = claims[0][0].scope;
    assert.throws(() => first.recoverRecordedClaims({preview: admitted,
      scope, programId: 'program-1', nodeId: 'node-1', maxRows: 3,
      maxWork: 100}), {code: 'MoonBitHostFailure'});
    for (const row of claims.flat()) {
      const ownership = first.claimDispatch(row);
      assert.equal(ownership.claimed, true);
      first.append(effect.ledgerEntryWire(effect.issueNextLedgerEntry(
        ownership.dispatching, 'unknown', '', 4096, 64, 4)));
    }
    first.close();
    const reopened = open(root);
    t.after(() => reopened.close());
    const recovered = reopened.recoverRecordedClaims({preview: admitted,
      scope, programId: 'program-1', nodeId: 'node-1', maxRows: 3,
      maxWork: 100});
    assert.equal(effect.setFrontierReadyCount(recovered.frontier), 0);
    assert.equal(effect.setFrontierOutcome(recovered.frontier), 3);
    assert.deepEqual(recovered.members.map(member => member.claims.map(
      claim => effect.logicalItemLocatorCid(claim.locator))),
    claims.map(rows => rows.map(claim =>
      effect.logicalItemLocatorCid(claim.locator))));
    assert.deepEqual(recovered.members.map(member => member.claims.map(
      claim => claim.canonicalRequestCid)),
    claims.map(rows => rows.map(claim => claim.canonicalRequestCid)));
    const bindings = effect.recoveryBindings(admitted, scope, 'program-1',
      'node-1', 3, 100);
    const heads = claims.map(rows => rows.map(claim =>
      reopened.currentAdmitted(effect.logicalItemLocatorCid(
        claim.locator))));
    assert.throws(() => effect.recoverClaimsFromHeads(bindings,
      [[heads[0][1], heads[0][0]], heads[1]], 3),
    {code: 'MoonBitHostFailure'});
    assert.throws(() => effect.recoverClaimsFromHeads(bindings,
      [[undefined, heads[0][1]], heads[1]], 3),
    {code: 'MoonBitHostFailure'});
    assert.throws(() => reopened.recoverRecordedClaims({preview: admitted,
      scope, programId: 'foreign', nodeId: 'node-1', maxRows: 3,
      maxWork: 100}), {code: 'MoonBitHostFailure'});
    assert.throws(() => reopened.recoverRecordedClaims({preview: admitted,
      scope, programId: 'program-1', nodeId: 'node-1', maxRows: 2,
      maxWork: 100}), {code: 'MoonBitHostFailure'});
    const issued = await issueAuthorizedEffectSetReceipt({
      ledger: reopened, preview: admitted, commonMoon: moon,
      authorizeEvidenceRead: async () => true,
      members: recovered.members.map(member => ({
        rowOwners: member.claims.map(claim => ({claim})), replayed: true,
      })),
      limits: {maxWireBytes: 4096, maxNodes: 512, maxDepth: 16},
    });
    assert.equal(JSON.parse(issued.set.wire).status,
      'unknown_outcome');
  });

test('one Collections claim remains possible dispatch after restart',
  async t => {
    const root = await fixture(t);
    const first = open(root);
    t.after(() => first.close());
    const {admitted, members, claims} = admittedProgressFixture();
    const ownership = first.claimDispatchBatch(claims[0]);
    assert.equal(ownership.claimed, true);
    assert.equal(ownership.dispatching.length, 2);
    const progress = (ledger: Ledger) => {
      const frontier = ledger.frontierFromDurableHeads(admitted, members, 48);
      return {outcome: effect.setFrontierOutcome(frontier),
        ready: Array.from({length: effect.setFrontierReadyCount(frontier)},
          (_, index) => [effect.setFrontierReadyMember(frontier, index),
            effect.setFrontierReadyRow(frontier, index)])};
    };
    assert.deepEqual(progress(first), {outcome: 0, ready: [[1, 0]]});
    first.close();
    const restarted = open(root);
    t.after(() => restarted.close());
    assert.deepEqual(progress(restarted), {outcome: 0, ready: [[1, 0]]});
    const retry = restarted.claimDispatchBatch(claims[0]);
    assert.equal(retry.claimed, false);
    assert.deepEqual(retry.actions, [3, 3]);
    assert.deepEqual(progress(restarted), {outcome: 0, ready: [[1, 0]]});
    const applied = effect.issueNextLedgerEntry(ownership.dispatching[0],
      'applied', cid('7'), 4096, 64, 4);
    restarted.append(effect.ledgerEntryWire(applied));
    assert.deepEqual(progress(restarted), {outcome: 0, ready: [[1, 0]]});
    const unknown = effect.issueNextLedgerEntry(ownership.dispatching[1],
      'unknown', '', 4096, 64, 4);
    restarted.append(effect.ledgerEntryWire(unknown));
    assert.deepEqual(progress(restarted), {outcome: 0, ready: [[1, 0]]});
    const independent = restarted.claimDispatch(claims[1][0]);
    assert.equal(independent.claimed, true);
    const completed = effect.issueNextLedgerEntry(independent.dispatching,
      'applied', cid('8'), 4096, 64, 4);
    restarted.append(effect.ledgerEntryWire(completed));
    assert.deepEqual(progress(restarted), {outcome: 3, ready: []});
  });

test('one owned batch response fact issues distinct row Receipts', async t => {
  const root = await fixture(t);
  const calls = {response: 0, fromResponse: 0, admitFromResponse: 0,
    terminalFromResponse: 0, direct: 0};
  const countedMoon = new Proxy(moon, {get(target, name) {
    const value = Reflect.get(target, name);
    const counter = ({
      strategyAdmitEffectSavedResponseEvidence: 'response',
      strategyIssueEffectRowOutcomeReceiptFromResponse: 'fromResponse',
      strategyAdmitEffectRowOutcomeReceiptFromResponse:
        'admitFromResponse',
      strategyIssueEffectRowReceiptTerminalEntryFromResponse:
        'terminalFromResponse',
      strategyIssueEffectRowOutcomeReceipt: 'direct',
    } as Readonly<Record<PropertyKey, keyof typeof calls | undefined>>)[name];
    return counter === undefined ? value : (...args: unknown[]) => {
      calls[counter]++;
      return value(...args);
    };
  }});
  const ledger = openEffectLedger({moon: countedMoon, root,
    authorityScopeCid, callerRequestId: 'request-1', maxEntryBytes: 4096});
  t.after(() => ledger.close());
  const {admitted, claims} = admittedProgressFixture();
  const batch = claims[0];
  const sent = await captureClaimedEffectCollectionResponse({
    ledger, claims: batch, requestCid: batch[0].canonicalRequestCid,
    execute: async () => ({observation: {
      useCid: cid('4'), statusCode: 200,
      body: Buffer.from('{"results":[{"ok":true},{"ok":false}]}'),
    }}),
  });
  assert.equal(sent.claimed, true);
  const evidence = ledger.prepareOwnedBatchResponseEvidence(batch);
  const wires = [
    '{"result":{"id":"a001"},"state":"applied"}',
    '{"error":{"code":"INVALID","message":"Rejected"},"state":"failed"}',
  ];
  const receipts = [];
  for (let index = 0; index < batch.length; index++) {
    const stored = ledger.readClaimedBatchResponse(batch)!;
    const expected = effect.issueRowOutcomeReceipt(
      admitted, 0, index, stored.batchMembers[index].dispatchEntryCid,
      stored.credentialUseCid, stored.responseBytes, stored.statusCode,
      wires[index], 1_000_000, 4096, 512, 16);
    const recorded = ledger.recordAdmittedRowOutcome({
      claims: batch, batchRowIndex: index, preview: admitted,
      memberIndex: 0, previewRowIndex: index,
      outcomeWire: wires[index], responseEvidence: evidence,
    });
    assert.equal(recorded.receipt.identity, expected.identity);
    assert.equal(recorded.receipt.wire, expected.wire);
    receipts.push(recorded.receipt);
    assert.equal(ledger.commitAdmittedRowOutcome({
      claims: batch, batchRowIndex: index, preview: admitted,
      memberIndex: 0, previewRowIndex: index, responseEvidence: evidence,
    }).transition.created, true);
    assert.throws(() => ledger.recordAdmittedRowOutcome({
      claims: [...batch], batchRowIndex: index, preview: admitted,
      memberIndex: 0, previewRowIndex: index,
      outcomeWire: wires[index], responseEvidence: evidence,
    }), {code: 'EffectPhysicalResponseNotOwned'});
  }
  assert.deepEqual(calls, {response: 1, fromResponse: 2,
    admitFromResponse: 2, terminalFromResponse: 2, direct: 0});
  const first = JSON.parse(receipts[0].wire);
  const memberReceipt = runtimeCore(moon).publicationControl.seal(
    'effect_apply_receipt', JSON.stringify({
      version: 'actql-effect-apply-receipt/0.1',
      run_identity_cid: cid('a'),
      effect_preview_cid: first.effect_preview_cid,
      effect_member_preview_cid: first.effect_member_preview_cid,
      rows: receipts.map((receipt, index) => ({
        row_index: index,
        row_preview_cid: effect.previewOrderedRowCid(admitted, 0, index),
        state: index === 0 ? 'applied' : 'failed',
        dispatch_entry_cid: JSON.parse(receipt.wire).dispatch_entry_cid,
        attempt_sequence: 1,
        outcome_receipt_cid: receipt.identity,
      })),
      status: 'partial_failure',
    }), {maxWireBytes: 4096, maxNodes: 512, maxDepth: 16});
  const rowOwners = batch.map((_, index) => ({claims: batch,
    batchRowIndex: index}));
  assert.equal(ledger.checkMemberReceiptRowPartitionEvidence({
    preview: admitted, memberIndex: 0, rowOwners,
    memberReceiptWire: memberReceipt.wire,
  }), true);
  ledger.close();
  const reopened = open(root);
  t.after(() => reopened.close());
  assert.equal(reopened.checkMemberReceiptRowPartitionEvidence({
    preview: admitted, memberIndex: 0, rowOwners,
    memberReceiptWire: memberReceipt.wire,
  }), true);
});

test('physical flight is distinct from durable possible-dispatch', async t => {
  const root = await fixture(t);
  const first = open(root);
  const other = open(root);
  t.after(() => first.close());
  t.after(() => other.close());
  const {admitted, members, claims} = admittedProgressFixture();
  const ready = (ledger: Ledger) => {
    const frontier = ledger.frontierFromDurableHeads(admitted, members, 48);
    return Array.from({length: effect.setFrontierReadyCount(frontier)},
      (_, index) => [effect.setFrontierReadyMember(frontier, index),
        effect.setFrontierReadyRow(frontier, index)]);
  };
  let entered!: () => void;
  let release!: () => void;
  const started = new Promise<void>(resolve => { entered = resolve; });
  const gate = new Promise<void>(resolve => { release = resolve; });
  const call = captureClaimedEffectResponse({
    ledger: first,
    claim: claims[0][0],
    requestCid: claims[0][0].canonicalRequestCid,
    execute: async () => {
      entered();
      await gate;
      throw new Error('response lost');
    },
  });
  await started;
  assert.deepEqual(ready(first), [[1, 0]]);
  assert.deepEqual(ready(other), [[1, 0]]);
  const locatorCid = effect.logicalItemLocatorCid(claims[0][0].locator);
  const dispatching = other.currentAdmitted(locatorCid);
  const uncertain = effect.issueNextLedgerEntry(
    dispatching, 'unknown', '', 4096, 64, 4);
  other.append(effect.ledgerEntryWire(uncertain));
  assert.deepEqual(ready(first), [[1, 0]]);
  release();
  await assert.rejects(call, /response lost/);
  assert.deepEqual(ready(first), [[0, 1], [1, 0]]);
  first.close();
  const restarted = open(root);
  t.after(() => restarted.close());
  assert.deepEqual(ready(restarted), [[0, 1], [1, 0]]);
  const retry = restarted.claimDispatch(claims[0][0]);
  assert.equal(retry.claimed, false);
  assert.equal(retry.action, 4);
});

test('lost Collections reply preserves independent member progress', async t => {
  const root = await fixture(t);
  const ledger = open(root);
  t.after(() => ledger.close());
  const {admitted, members, claims} = admittedProgressFixture();
  const frontier = (current: Ledger) =>
    current.frontierFromDurableHeads(admitted, members, 48);
  const ready = (value: unknown) => Array.from({
    length: effect.setFrontierReadyCount(value),
  }, (_, index) => [effect.setFrontierReadyMember(value, index),
    effect.setFrontierReadyRow(value, index)]);
  let entered!: () => void;
  let release!: () => void;
  const started = new Promise<void>(resolve => { entered = resolve; });
  const gate = new Promise<void>(resolve => { release = resolve; });
  let sends = 0;
  const execute = async () => {
    sends += 1;
    entered();
    await gate;
    throw new Error('collection reply lost');
  };
  const call = captureClaimedEffectCollectionResponse({
    ledger, claims: claims[0],
    requestCid: claims[0][0].canonicalRequestCid,
    execute,
  });
  await started;
  assert.deepEqual(ready(frontier(ledger)), [[1, 0]]);
  assert.equal(sends, 1);
  release();
  await assert.rejects(call, /collection reply lost/);
  assert.deepEqual(ready(frontier(ledger)), [[1, 0]]);
  const independent = ledger.claimDispatch(claims[1][0]);
  assert.equal(independent.claimed, true);
  const applied = effect.issueNextLedgerEntry(independent.dispatching,
    'applied', cid('8'), 4096, 64, 4);
  ledger.append(effect.ledgerEntryWire(applied));
  assert.equal(effect.setFrontierOutcome(frontier(ledger)), 3);
  ledger.close();
  const restarted = open(root);
  t.after(() => restarted.close());
  assert.equal(effect.setFrontierOutcome(frontier(restarted)), 3);
  const retry = await captureClaimedEffectCollectionResponse({
    ledger: restarted, claims: claims[0],
    requestCid: claims[0][0].canonicalRequestCid,
    execute,
  });
  assert.equal(retry.claimed, false);
  assert.deepEqual((retry.ownership as RefusedBatch).actions, [3, 3]);
  assert.equal(sends, 1);
});

test('admitted Preview fixes halt policy and rejects foreign row bindings',
  async t => {
    const root = await fixture(t);
    const ledger = open(root);
    t.after(() => ledger.close());
    const {admitted, members, claims} = admittedProgressFixture('halt');
    const ready = () => {
      const frontier = ledger.frontierFromDurableHeads(admitted, members, 48);
      return Array.from({length: effect.setFrontierReadyCount(frontier)},
        (_, index) => [effect.setFrontierReadyMember(frontier, index),
          effect.setFrontierReadyRow(frontier, index)]);
    };
    assert.deepEqual(ready(), [[0, 0], [1, 0]]);
    const ownership = ledger.claimDispatch(claims[0][0]);
    const unknown = effect.issueNextLedgerEntry((ownership as DispatchOwnership).dispatching,
      'unknown', '', 4096, 64, 4);
    ledger.append(effect.ledgerEntryWire(unknown));
    assert.deepEqual(ready(), [[1, 0]]);
    const issued = await issueAuthorizedEffectMemberReceipt({
      ledger, preview: admitted, memberIndex: 0,
      rowOwners: claims[0].map(claim => ({claim})), commonMoon: moon,
      authorizeEvidenceRead: async () => true,
    });
    const rows: readonly {state: string; ledger_head_cid?: string; dispatch_entry_cid?: string}[] = JSON.parse(issued.wire).rows;
    assert.deepEqual(rows.map(row => row.state), ['unknown', 'unattempted']);
    assert.equal(rows[0].ledger_head_cid, effect.ledgerEntryCid(unknown));
    assert.equal(rows[0].dispatch_entry_cid,
      effect.ledgerEntryCid((ownership as DispatchOwnership).dispatching));
    assert.equal(ledger.checkMemberReceiptRowPartitionEvidence({
      preview: admitted, memberIndex: 0,
      rowOwners: claims[0].map(claim => ({claim})),
      memberReceiptWire: issued.wire,
    }), true);
    const foreign = admittedProgressFixture('continue');
    assert.throws(() => ledger.frontierFromDurableHeads(
      foreign.admitted, members, 48), {code: 'MoonBitHostFailure'});
    assert.throws(() => ledger.frontierFromDurableHeads(
      admitted, [{claims: [claims[0][1], claims[0][0]]}, members[1]], 48),
    {code: 'MoonBitHostFailure'});
  });

test('one collection request claims every row before physical I/O',
  async t => {
    const root = await fixture(t);
    const first = open(root);
    const concurrent = open(root);
    t.after(() => first.close());
    t.after(() => concurrent.close());
    const claims = batchClaims();
    const ownership = first.claimDispatchBatch(claims);
    assert.equal(ownership.claimed, true);
    assert.deepEqual(ownership.actions, [0, 0]);
    for (let index = 0; index < claims.length; index++) {
      const claim = claims[index];
      const locatorCid = effect.logicalItemLocatorCid(claim.locator);
      assert.equal(first.current(locatorCid)!.revision, 2);
      assert.equal(effect.ledgerEntryAdmitsDispatch(
        ownership.dispatching[index], claim.scope, claim.locator,
        claim.key, claim.canonicalRequestCid), true);
    }
    const responseBytes = Buffer.from('[{"success":true},{"success":false}]');
    const observation = {claims, ownership, credentialUseCid: cid('4'),
      statusCode: 200, responseBytes};
    assert.equal(first.recordBatchResponse(observation).created, true);
    assert.equal(concurrent.recordBatchResponse(observation).created, false);
    assert.throws(() => first.recordBatchResponse({
      ...observation, responseBytes: Buffer.from('[]'),
    }), {code: 'EffectPhysicalResponseCollision'});
    const retry = concurrent.claimDispatchBatch(claims);
    assert.equal(retry.claimed, false);
    assert.deepEqual(retry.actions, [3, 3]);
    first.close();
    concurrent.close();
    const restarted = open(root);
    t.after(() => restarted.close());
    assert.deepEqual(restarted.claimDispatchBatch(claims).actions, [3, 3]);
    assert.deepEqual(claims.map(claim => restarted.history(
      effect.logicalItemLocatorCid(claim.locator), 2).length), [2, 2]);
    for (const dispatching of ownership.dispatching) {
      const saved = restarted.response(effect.ledgerEntryCid(dispatching))!;
      assert.deepEqual(saved.responseBytes, responseBytes);
      assert.equal(saved.credentialUseCid, cid('4'));
    }
  });

test('collection claim never leaves a partial send when one row conflicts',
  async t => {
    const root = await fixture(t);
    const ledger = open(root);
    t.after(() => ledger.close());
    const claims = batchClaims();
    const foreignBasis = effect.ledgerBasis(
      claims[1].scope, claims[1].locator, claims[1].key,
      cid('9'), cid('d'), cid('e'), cid('f'), cid('0'),
      'unavailable', cid('1'), cid('2'));
    const foreign = effect.issuePreparedLedgerEntry(
      foreignBasis, 4096, 64, 4);
    ledger.append(effect.ledgerEntryWire(foreign));
    assert.throws(() => ledger.claimDispatchBatch(claims),
      {code: 'EffectLedgerIntentConflict'});
    assert.equal(ledger.current(
      effect.logicalItemLocatorCid(claims[0].locator)), undefined);
    assert.equal(ledger.current(
      effect.logicalItemLocatorCid(claims[1].locator))!.revision, 1);
    assert.throws(() => ledger.claimDispatchBatch([
      claims[0], claims[0],
    ]), {code: 'EffectLedgerBatchBindingMismatch'});
    assert.throws(() => ledger.claimDispatchBatch([
      claims[0], {...claims[1], key: claims[0].key},
    ]), {code: 'EffectLedgerBatchBindingMismatch'});
    assert.equal(ledger.current(
      effect.logicalItemLocatorCid(claims[0].locator)), undefined);
  });

test('collection cannot combine rows from different Effect members',
  async t => {
    const root = await fixture(t);
    const ledger = open(root);
    t.after(() => ledger.close());
    const claims = batchClaims();
    const second = claims[1];
    const foreignLocator = effect.logicalItemLocator(
      second.scope, 'program-1', 'node-1', 'WriteTwo',
      JSON.stringify({row: 'row-2'}), 64, 128, 8, 3);
    const foreignBasis = effect.ledgerBasis(
      second.scope, foreignLocator, second.key,
      cid('c'), cid('d'), cid('e'), second.canonicalRequestCid,
      cid('0'), 'unavailable', cid('1'), cid('2'));
    assert.throws(() => ledger.claimDispatchBatch([
      claims[0], {...second, locator: foreignLocator, basis: foreignBasis},
    ]), {code: 'EffectLedgerBatchBindingMismatch'});
    const foreignKey = effect.dispatchKey(
      second.scope, cid('8'), JSON.stringify('row-2'), 32, 8, 3);
    const foreignPreviewBasis = effect.ledgerBasis(
      second.scope, second.locator, foreignKey,
      cid('c'), cid('d'), cid('e'), second.canonicalRequestCid,
      cid('0'), 'unavailable', cid('1'), cid('2'));
    assert.throws(() => ledger.claimDispatchBatch([
      claims[0], {...second, key: foreignKey, basis: foreignPreviewBasis},
    ]), {code: 'EffectLedgerBatchBindingMismatch'});
    for (const claim of claims) {
      assert.equal(ledger.current(
        effect.logicalItemLocatorCid(claim.locator)), undefined);
    }
  });

test('a previously dispatched row prevents a partial collection retry',
  async t => {
    const root = await fixture(t);
    const ledger = open(root);
    t.after(() => ledger.close());
    const claims = batchClaims();
    assert.equal(ledger.claimDispatch(claims[0]).claimed, true);
    assert.deepEqual(ledger.claimDispatchBatch(claims), {
      claimed: false, actions: [3, 0],
    });
    assert.equal(ledger.current(
      effect.logicalItemLocatorCid(claims[1].locator)), undefined);
  });

test('collection claim reserves aggregate entry capacity before any row',
  async t => {
    const root = await fixture(t);
    const ledger = openEffectLedger({moon, root, authorityScopeCid,
      callerRequestId: 'request-1', maxEntryBytes: 4096, maxEntries: 3});
    t.after(() => ledger.close());
    const claims = batchClaims();
    assert.throws(() => ledger.claimDispatchBatch(claims),
      {code: 'EffectLedgerCapacityExceeded'});
    for (const claim of claims) {
      assert.equal(ledger.current(
        effect.logicalItemLocatorCid(claim.locator)), undefined);
    }
    assert.equal(ledger.claimDispatchBatch([claims[0]]).claimed, true);
  });

test('MoonBit-issued prepared and dispatching entries are durable before use',
  async t => {
    const root = await fixture(t);
    const ledger = open(root);
    t.after(() => ledger.close());
    const scope = effect.logicalRequestScope(authorityScopeCid,
      'request-1', 32);
    const key = effect.dispatchKey(scope, cid('b'), '"row-1"', 32, 8, 3);
    const locator = effect.logicalItemLocator(scope, 'program-1', 'node-1',
      'WriteOne', '{"row":"record-1"}', 64, 128, 8, 3);
    const basis = effect.ledgerBasis(scope, locator, key,
      cid('c'), cid('d'), cid('e'), cid('f'), cid('0'), 'unavailable',
      cid('1'), cid('2'));
    assert.equal(effect.recoveryActionFromEntry(
      locator, cid('e'), key, cid('f'),
      ledger.currentAdmitted(effect.logicalItemLocatorCid(locator)), false), 0);
    const prepared = effect.issuePreparedLedgerEntry(basis, 4096, 64, 3);
    assert.equal(ledger.append(effect.ledgerEntryWire(prepared)).created, true);
    assert.equal(effect.ledgerEntryAdmitsDispatch(prepared, scope, locator,
      key, cid('f')), false);
    const dispatching = effect.issueNextLedgerEntry(prepared, 'dispatching',
      '', 4096, 64, 3);
    assert.equal(ledger.append(effect.ledgerEntryWire(dispatching)).created,
      true);
    assert.equal(effect.ledgerEntryAdmitsDispatch(dispatching, scope, locator,
      key, cid('f')), true);
    assert.equal(effect.ledgerEntryAdmitsDispatch(dispatching, scope, locator,
      key, cid('9')), false);
    const response = {
      dispatching, scope, locator, key,
      canonicalRequestCid: cid('f'),
      credentialUseCid: cid('a'),
      statusCode: 201,
      responseBytes: Buffer.from('{"success":true}'),
    };
    assert.equal(ledger.recordResponse(response).created, true);
    assert.equal(ledger.recordResponse(response).created, false);
    assert.throws(() => ledger.recordResponse({
      ...response, canonicalRequestCid: cid('9'),
    }), {code: 'EffectDispatchBindingMismatch'});
    ledger.close();
    const restarted = open(root);
    t.after(() => restarted.close());
    assert.equal(restarted.current(effect.logicalItemLocatorCid(locator))!.entryCid,
      effect.ledgerEntryCid(dispatching));
    assert.equal(effect.recoveryActionFromEntry(
      locator, cid('e'), key, cid('f'),
      restarted.currentAdmitted(effect.logicalItemLocatorCid(locator)), false),
    3);
    assert.deepEqual(restarted.response(effect.ledgerEntryCid(dispatching))!
      .responseBytes, response.responseBytes);
  });

test('exact Effect dispatch claim sends once and restart requires reconciliation',
  async t => {
    const root = await fixture(t);
    const first = open(root);
    const second = open(root);
    t.after(() => first.close());
    t.after(() => second.close());
    const scope = effect.logicalRequestScope(authorityScopeCid,
      'request-1', 32);
    const key = effect.dispatchKey(scope, cid('b'), '"row-1"', 32, 8, 3);
    const locator = effect.logicalItemLocator(scope, 'program-1', 'node-1',
      'WriteOne', '{"row":"record-1"}', 64, 128, 8, 3);
    const basis = effect.ledgerBasis(scope, locator, key,
      cid('c'), cid('d'), cid('e'), cid('f'), cid('0'), 'unavailable',
      cid('1'), cid('2'));
    const claim = {
      scope, locator, key, basis,
      intentFingerprintCid: cid('e'),
      canonicalRequestCid: cid('f'),
    };
    const initial = first.claimDispatch(claim);
    assert.equal(initial.claimed, true);
    assert.equal(initial.action, 1);
    assert.equal(second.claimDispatch(claim).claimed, false);
    assert.equal(second.claimDispatch(claim).action, 3);
    assert.equal(first.current(effect.logicalItemLocatorCid(locator))!.revision,
      2);
    const unknown = effect.issueNextLedgerEntry(initial.dispatching,
      'unknown', '', 4096, 64, 3);
    assert.equal(first.append(effect.ledgerEntryWire(unknown)).created, true);
    first.recordResponse({
      dispatching: initial.dispatching,
      scope, locator, key, canonicalRequestCid: cid('f'),
      credentialUseCid: cid('a'), statusCode: 201,
      responseBytes: Buffer.from('{"success":true}'),
    });
    first.close();
    const restarted = open(root);
    t.after(() => restarted.close());
    const afterRestart = restarted.claimDispatch(claim);
    assert.equal(afterRestart.claimed, false);
    assert.equal(afterRestart.action, 4);
    assert.deepEqual(restarted.response(
      effect.ledgerEntryCid(initial.dispatching))!.responseBytes,
      Buffer.from('{"success":true}'));
    const changedBasis = effect.ledgerBasis(scope, locator, key,
      cid('9'), cid('d'), cid('e'), cid('f'), cid('0'), 'unavailable',
      cid('1'), cid('2'));
    assert.throws(() => restarted.claimDispatch({
      ...claim, basis: changedBasis,
    }), {code: 'EffectLedgerIntentConflict'});
  });

test('MoonBit-admitted Effect facts survive restart without duplicate send',
  async t => {
    const root = await fixture(t);
    const ledger = open(root);
    t.after(() => ledger.close());
    assert.equal(ledger.scopeCid, scopeCid);
    const prepared = entry();
    const dispatching = entry({state: 'dispatching', fence: 2, attempt: 1,
      prior: prepared.cid});
    const applied = entry({state: 'applied', fence: 3, attempt: 1,
      prior: dispatching.cid, outcome: cid('c')});
    assert.equal(ledger.append(prepared.wire).created, true);
    assert.equal(ledger.append(prepared.wire).created, false);
    assert.equal(ledger.append(dispatching.wire).created, true);
    assert.equal(ledger.append(applied.wire).created, true);
    ledger.close();
    const reopened = open(root);
    t.after(() => reopened.close());
    assert.equal(reopened.current(cid('5'))!.entryCid, applied.cid);
    assert.deepEqual(reopened.history(cid('5'), 3).map(row => row.entryCid),
      [prepared.cid, dispatching.cid, applied.cid]);
    assert.equal(reopened.append(applied.wire).created, false);
    assert.throws(() => reopened.append(dispatching.wire), {
      code: 'EffectLedgerInvalidTransition',
    });
  });

test('Effect ledger rejects altered intent before CAS and preserves head',
  async t => {
    const root = await fixture(t);
    const ledger = open(root);
    t.after(() => ledger.close());
    const prepared = entry();
    ledger.append(prepared.wire);
    const changed = entry({state: 'dispatching', fence: 2, attempt: 1,
      prior: prepared.cid, fingerprint: cid('f')});
    assert.throws(() => ledger.append(changed.wire), {
      code: 'EffectLedgerInvalidTransition',
    });
    assert.equal(ledger.current(cid('5'))!.entryCid, prepared.cid);
    const malformed = prepared.wire.replace(cid('4'), cid('f'));
    assert.throws(() => ledger.append(malformed));
    assert.equal(ledger.current(cid('5'))!.entryCid, prepared.cid);
  });

test('one authority Store does not expose another logical request',
  async t => {
    const root = await fixture(t);
    const original = open(root);
    const other = openEffectLedger({moon, root, authorityScopeCid,
      callerRequestId: 'request-2', maxEntryBytes: 4096});
    t.after(() => original.close());
    t.after(() => other.close());
    const prepared = entry();
    original.append(prepared.wire);
    assert.throws(() => other.current(cid('5')), {
      code: 'EffectLedgerScopeMismatch',
    });
    assert.throws(() => other.append(prepared.wire), {
      code: 'EffectLedgerScopeMismatch',
    });
  });


test('Local closed producer codec admits all six Ledger states and refuses oversized foreign input', () => {
  const maxEntryBytes=moon.clientProgramInstalledLocalFileStoreControlWireBound();
  assert.equal(maxEntryBytes,1510);
  for (const state of ['prepared','dispatching','applied','accepted','failed','unknown']) {
    const original=entry({state,fence:Number.MAX_SAFE_INTEGER,attempt:Number.MAX_SAFE_INTEGER,
      prior:cid('c'),outcome:cid('d')});
    assert.ok(Buffer.byteLength(original.wire)<=maxEntryBytes);
    const admitted=effect.admitLedgerEntry(original.wire,maxEntryBytes,64,4);
    assert.equal(effect.ledgerEntryWire(admitted),original.wire);
  }
  // Existing Source parser rejects this bound before constructing its tree.
  assert.throws(()=>effect.admitLedgerEntry(' '.repeat(maxEntryBytes+1)+'{}',
    maxEntryBytes,64,4),{code:'MoonBitHostFailure'});
});


test('member receipts cover every durable row beyond a single-entry codec without enlarging stored entries', async t => {
  const root = await fixture(t);
  const ledger = openEffectLedger({moon, root, authorityScopeCid,
    callerRequestId:'request-1', maxEntryBytes:1510});
  t.after(() => ledger.close());
  const {admitted, claims} = admittedProgressFixture('continue', 8);
  for (const claim of claims[0]) assert.equal(ledger.claimDispatch(claim).claimed, true);
  const rowOwners = claims[0].map(claim => ({claim}));
  const issued = await issueAuthorizedEffectMemberReceipt({ledger, preview:admitted,
    memberIndex:0, rowOwners, commonMoon:moon, authorizeEvidenceRead:async () => true});
  assert(Buffer.byteLength(issued.wire) > 1510);
  const body: ReceiptRows = JSON.parse(issued.wire);
  assert.equal(body.status, 'unknown_outcome');
  assert.deepEqual(body.rows.map(row => row.row_preview_cid), claims[0].map((_, index) =>
    effect.previewOrderedRowCid(admitted, 0, index)));
  assert(body.rows.every(row => row.state === 'unknown'));
  assert.equal(ledger.checkMemberReceiptRowPartitionEvidence({preview:admitted,
    memberIndex:0, rowOwners, memberReceiptWire:issued.wire}), true);
  assert.throws(() => ledger.checkMemberReceiptRowPartitionEvidence({preview:admitted,
    memberIndex:0, rowOwners:[...rowOwners].reverse(), memberReceiptWire:issued.wire}));
});


for (const outcome of ['funded', 'refused', 'changed', 'proxy', 'replaced']) {
  test(`member receipt grows the SAME constructor before its body: ${outcome}`, async t => {
    const root = await fixture(t);
    const original = Object.freeze(new Error('OriginalReceiptConstructionRefused'));
    let quote: unknown, rowOwners: {claim: ReturnType<typeof batchClaims>[number]}[], bodyCalls = 0, grows = 0;
    const runtime = {...moon,
      clientProgramInstalledEffectMemberReceiptConstruction(...args: Parameters<Moon['clientProgramInstalledEffectMemberReceiptConstruction']>) {
        const result = moon.clientProgramInstalledEffectMemberReceiptConstruction(...args);
        quote = checkedRuntime(result); return result;
      },
      strategyIssueEffectMemberReceiptFromRowPartitionFunded(...args: Parameters<Moon['strategyIssueEffectMemberReceiptFromRowPartitionFunded']>) {
        bodyCalls++;
        return moon.strategyIssueEffectMemberReceiptFromRowPartitionFunded(...args);
      }};
    const construction: Construction = (receiver, method, args, capacity, memberReceipt = false) => {
      if (capacity !== undefined) {
        grows++;
        assert.strictEqual(capacity, runtimeField(quote, 0));
        assert.equal(memberReceipt, true);
        if (outcome === 'refused') throw original;
        if (outcome === 'changed') rowOwners.push(rowOwners[0]);
        if (outcome === 'proxy') rowOwners = new Proxy(rowOwners, {});
        if (outcome === 'replaced') rowOwners = [...rowOwners];
      }
      const value = Reflect.apply(method, receiver, args);
      return value;
    };
    const ledger = openEffectLedger({moon:runtime, root, authorityScopeCid,
      callerRequestId:'request-1', maxEntryBytes:1510, controlConstruction:construction});
    t.after(() => ledger.close());
    const {admitted, claims} = admittedProgressFixture('continue', 8);
    for (const claim of claims[0]) assert.equal(ledger.claimDispatch(claim).claimed, true);
    rowOwners = claims[0].map(claim => ({claim}));
    const options = {preview:admitted, memberIndex:0, get rowOwners() {return rowOwners;}};
    const call = () => ledger.issueMemberReceiptFromRowPartition(options, Object.freeze([]), -1);
    if (outcome === 'refused') assert.throws(call, error => error === original);
    else if (['changed','proxy','replaced'].includes(outcome)) assert.throws(call, {code:'InvalidEffectMemberReceiptEvidence'});
    else {
      const receipt = call();
      assert.equal(JSON.parse(receipt.wire).rows.length, 8);
      assert(Buffer.byteLength(receipt.wire) > 1510);
    }
    assert.equal(grows, 1);
    assert.equal(bodyCalls, outcome === 'funded' ? 1 : 0);
  });
}
