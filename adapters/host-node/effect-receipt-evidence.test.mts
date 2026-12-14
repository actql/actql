import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import test from 'node:test';
import {canonicalJson} from '../../packages/sdk/host-port.mjs';
import {runtimeCore} from '../host-common/runtime-core.mjs';
import {issuedEffectSetReceiptWires, retainIssuedEffectSetReceipt} from
  '../host-common/effect-receipt-custody.mjs';

const moon = await import(new URL(
  '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', import.meta.url,
).href);
const effect = runtimeCore(moon).effectApplicationControl;

type EntryOptions = Readonly<{
  state?: string; fence?: number; attempt?: number; prior?: string | null; outcome?: string | null; fingerprint?: string;
}>;

const cid = (digit: string) => `sha256:${digit.repeat(64)}`;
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

test('a logical item locator keeps the exact text of its target identity', () => {
  const scope = effect.logicalRequestScope(cid('a'), 'request-1', 32);
  const locate = (target: unknown) => effect.logicalItemLocatorCid(
    effect.logicalItemLocator(scope, 'program-1', 'node-1', 'WriteOne',
      canonicalJson(target), 64, 128, 8, 3));
  assert.notEqual(locate('e\u0301'), locate('\u00e9'));
  assert.notEqual(locate({key: 'a\r\nb'}), locate({key: 'a\nb'}));
  assert.equal(locate('e\u0301'), locate('e\u0301'));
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
