// Shared bounded projection of original Model Entry and settlement data.
import test from 'node:test';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {loadCheckpointRuntime} from './checkpoint-runtime.mjs';
import {originalModelRunWire} from './installed-model-originals.mjs';

const runtime = await loadCheckpointRuntime();
const fixture = JSON.parse(readFileSync(new URL('./fixtures/model-resolution-crypto.json', import.meta.url), 'utf8'));
// Independent data oracle: sorted keys, verbatim string data, no product hash.
const canonical = value => Array.isArray(value) ? `[${value.map(canonical).join(',')}]`
  : value !== null && typeof value === 'object'
    ? `{${Object.keys(value).sort().map(key => `${JSON.stringify(key)}:${canonical(value[key])}`).join(',')}}`
    : JSON.stringify(value);
const hash = value => `sha256:${createHash('sha256').update(canonical(value)).digest('hex')}`;
const checked = wire => {const value = JSON.parse(wire); assert.equal(value.ok, true, wire); return value;};
const request = {...Object.fromEntries(Object.entries(fixture.request)
  .filter(([key]) => key !== 'checkpointWire' && key !== 'reviewWire')),
fixedInputReceiptWire: JSON.stringify({testOnly: true, cid: hash({fixedOriginalInput: true})})};
const inventory = checked(runtime.modelImmediateCallSetAdmit(JSON.stringify(request)));
const identityKeys = ['runId', 'runDefinitionCid', 'preparedInvocationCid', 'scopeCid',
  'providerBindingCid', 'inputArtifactCid', 'taskIndex', 'strategyRevision'];
const identity = Object.fromEntries(identityKeys.map(key => [key, inventory[key]]));
const attempt = JSON.parse(fixture.attemptWire);
const authority = JSON.parse(fixture.authorityWire);
const instant = '2026-09-25T12:00:00.000Z';
const entry = {...identity, provenance: 'immediate', ordinal: 0,
  slotCid: attempt.slot_cid, attemptIndex: 1, attemptCid: attempt.self_cid,
  authorityCid: authority.self_cid, admittedAt: instant, modelGrantExpiresAt: inventory.runValidUntil,
  admission: {kind: 'model_invocation', provenance: 'immediate', runId: inventory.runId,
    requiredArtifactCid: inventory.scopeCid, authorityCid: authority.self_cid,
    admittedAt: instant, runValidUntil: inventory.runValidUntil,
    dispatchValidUntil: inventory.runValidUntil, modelGrantExpiresAt: inventory.runValidUntil}};
const unknownRow = () => ({scope_cid: inventory.scopeCid, ordinal: 0, attempt_index: 1,
  attempt_cid: attempt.self_cid, entry_json: JSON.stringify(entry),
  attempt_wire: fixture.attemptWire, authority_wire: fixture.authorityWire,
  state: 'EnteredUnknown', settlement_json: '', entered_at: instant, settled_at: ''});
const entryBody = () => ({version: 'actql-model-journal-entry/0.1',
  run_id: inventory.runId, run_definition_cid: inventory.runDefinitionCid,
  prepared_invocation_cid: inventory.preparedInvocationCid, scope_cid: inventory.scopeCid,
  provider_binding_cid: inventory.providerBindingCid, input_artifact_cid: inventory.inputArtifactCid,
  task_index: inventory.taskIndex, strategy_revision: inventory.strategyRevision,
  ordinal: 0, slot_cid: attempt.slot_cid, attempt_index: 1, attempt_cid: attempt.self_cid,
  dispatch_authority_cid: authority.self_cid, admitted_at: instant,
  model_grant_expires_at: inventory.runValidUntil, provenance: 'immediate',
  immediate: {run_valid_until: inventory.runValidUntil,
    dispatch_valid_until: inventory.runValidUntil, parent_resume_fence: null}, deferred: null});
const project = row => checked(runtime.modelOriginalJournalIdentity(JSON.stringify(request), JSON.stringify(row)));
const rejected = row => assert.equal(JSON.parse(runtime.modelOriginalJournalIdentity(
  JSON.stringify(request), JSON.stringify(row))).ok, false);
const settlementEntry = original => Object.fromEntries([...identityKeys, 'provenance',
  'ordinal', 'slotCid', 'attemptIndex', 'attemptCid', 'authorityCid'].map(key => [key, original[key]]));
const reference = cid => ({cid, holdingCid: hash({independentHolding: cid})});
const evidence = () => ({model_call_attempt: reference(attempt.self_cid),
  model_dispatch_authority: reference(authority.self_cid),
  model_attempt_accounting: reference(hash({originalAccounting: true})),
  model_attempt_outcome: reference(hash({originalOutcome: true}))});

test('original journal Common projection preserves actual Entry identity and Unknown absence', () => {
  const result = project(unknownRow()); const body = entryBody();
  assert.equal(result.entryCid, hash(body));
  assert.equal(result.entryWire, canonical({...body, self_cid: hash(body)}));
  assert.equal(result.settlementCid, null); assert.equal(result.settlementWire, null);
  assert.equal(Object.hasOwn(result, 'current'), false);
  assert.equal(Object.hasOwn(result, 'send'), false);
});

test('original journal Common projection rejects every original binding change and extra field', () => {
  for (const key of [...identityKeys, 'ordinal', 'slotCid', 'attemptIndex', 'attemptCid', 'authorityCid']) {
    const row = unknownRow(); const changed = JSON.parse(row.entry_json);
    changed[key] = typeof changed[key] === 'number' ? changed[key] + 1 : hash({foreign: key});
    row.entry_json = JSON.stringify(changed); rejected(row);
  }
  for (const key of ['scope_cid', 'ordinal', 'attempt_index', 'attempt_cid', 'entered_at']) {
    const row = unknownRow(); row[key] = typeof row[key] === 'number' ? row[key] + 1 : 'foreign'; rejected(row);
  }
  const extra = unknownRow(); extra.grant = true; rejected(extra);
  const empty = unknownRow(); empty.state = 'Unsent'; rejected(empty);
});

test('original journal Common projection preserves original parent Unicode and refuses missing provenance', () => {
  const row = unknownRow(); const original = JSON.parse(row.entry_json);
  original.admission.parentResumeFence = {checkpointCid: hash({parent: true}),
    intentId: 'e\u0301\r\n', claimant: 'original-e\u0301', generation: 2};
  row.entry_json = JSON.stringify(original);
  const body = entryBody(); body.immediate.parent_resume_fence = {
    checkpoint_cid: original.admission.parentResumeFence.checkpointCid,
    intent_id: 'e\u0301\r\n', claimant: 'original-e\u0301', generation: 2};
  assert.equal(project(row).entryWire, canonical({...body, self_cid: hash(body)}));
  original.admission.parentResumeFence.resolutionCid = hash({fabricated: true});
  row.entry_json = JSON.stringify(original); rejected(row);
  delete original.provenance; row.entry_json = JSON.stringify(original); rejected(row);
});

test('original journal Common projection keeps partial saved failure and absent versus observed false', () => {
  const row = unknownRow(); const refs = {...evidence(), model_slot_capture: reference(hash({partial: true})), terminalFailure: false};
  const saved = {entry: settlementEntry(entry), state: 'SavedFailure', durable: true, retryAllowed: false, evidence: refs};
  row.state = saved.state; row.settlement_json = JSON.stringify(saved); row.settled_at = instant;
  const mapped = Object.fromEntries(Object.entries(refs).filter(([key]) => key !== 'terminalFailure')
    .map(([key, value]) => [key, {cid: value.cid, holding_cid: value.holdingCid}]));
  const body = {version: 'actql-model-journal-settlement/0.1', entry_identity_cid: hash(entryBody()),
    state: 'SavedFailure', durable: true, retry_allowed: false, settled_at: instant,
    evidence: {...mapped, model_capture_bundle: null, terminal_failure: false}};
  assert.equal(project(row).settlementWire, canonical({...body, self_cid: hash(body)}));
  delete saved.evidence.terminalFailure; row.settlement_json = JSON.stringify(saved);
  assert.equal(JSON.parse(project(row).settlementWire).evidence.terminal_failure, null);
  saved.evidence.model_call_attempt.cid = hash({foreign: true});
  row.settlement_json = JSON.stringify(saved); rejected(row);
});

for (const [name, text] of [['composed', 'é'], ['decomposed', 'e\u0301'],
  ['CR', 'a\rb'], ['LF', 'a\nb'], ['CRLF', 'a\r\nb']]) {
  test(`Model original ${name} values survive original wire encoding exactly`, () => {
    const original = JSON.parse(fixture.request.originalRunWire);
    const authored = {text, nested: {values: [text]}};
    const template = JSON.stringify(authored);
    const wire = originalModelRunWire({template: {wire: template},
      preparedEvidence: {wire: original.preparedInvocationWire},
      authorization: {wire: original.runAuthorizationWire},
      compiledPlan: {wire: original.compiledPlanWire}},
    {wire: original.runDefinitionWire});
    assert.equal(wire, JSON.stringify({...original, boundInvocationTemplateWire: template}));
    assert.deepEqual(JSON.parse(JSON.parse(wire).boundInvocationTemplateWire), authored);
  });
}
