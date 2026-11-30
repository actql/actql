// Both opted-in Native records borrow closed evidence. The receipt is tied
// to the same physical response and encrypted holdings in the fixture.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';

type Usage = {input_tokens: number | null; output_tokens: number | null};
type EvidenceHead = {self_cid: string; attempt_cid: string; slot_cid: string};
type AccountingEvidence = EvidenceHead & Usage & {
  version: unknown; cost_units: number | null; cumulative_work: number; duration_ms: number | null;
  uncertain_wire_bytes: number; reservation?: {cost_units: number; duration_ms: number; tokens: number};
};
type RawEvidence = EvidenceHead & {
  version: unknown; attempt: number; phase: unknown; byte_count: number; http_status: number; transport_eof: boolean;
  observed_at: string; scope_cid: string; run_definition_cid: string; store_authority_cid: string;
  effective_data_policy_cid: string; raw_capture_policy_cid: string; response_profile_cid: string; content_cid: string;
};
type EvidenceStreamEntry = {pid: unknown; evidence: AccountingEvidence | RawEvidence};
type Attempt = {identity: string; attempt: string; slot: string};
type Accounting = Attempt & Usage;
type RawResponse = {profile: string; content: string; bytes: number; status: number; eof: boolean};
type Raw = Attempt & RawResponse & {
  scope: string; definition: string; authority: string; effectivePolicy: string; capturePolicy: string;
};
type SelectedAttempt = {task: string; attempt: string; slot: string; evidence: readonly {role: string; evidenceCid: string}[]};
type AccountingCustody = {observed: readonly SelectedAttempt[]};
type RawCustody = {
  definition: string; authority: string; policy: {policyCid: string}; terminalRun?: unknown;
  observed: readonly (SelectedAttempt & {scope: string; rawHolding: string})[];
};
type ModelConfirmations = {timing: string; accounting: Accounting[]; raw: Raw[]};

const accountingMarker = 'ACTQL_NATIVE_MODEL_ACCOUNTING ';
const rawMarker = 'ACTQL_NATIVE_MODEL_RAW_RECEIPT ';
const cidPattern = /^sha256:[0-9a-f]{64}$/u;
const amount = (value: number) => Number.isSafeInteger(value) && value >= 0;
const optionalAmount = (value: number | null) => value === null || amount(value);
const accountingFields = ['attempt_cid', 'cost_units', 'cumulative_work', 'duration_ms',
  'input_tokens', 'output_tokens', 'reservation', 'self_cid', 'slot_cid', 'uncertain_wire_bytes', 'version'];
const rawFields = ['attempt', 'attempt_cid', 'byte_count', 'content_cid', 'effective_data_policy_cid',
  'http_status', 'observed_at', 'phase', 'raw_capture_policy_cid', 'response_profile_cid', 'run_definition_cid',
  'scope_cid', 'self_cid', 'slot_cid', 'store_authority_cid', 'transport_eof', 'version'];

function parseAccounting(original: AccountingEvidence): Accounting {
  const fields = Object.hasOwn(original, 'reservation') ? accountingFields : accountingFields.filter(key => key !== 'reservation');
  assert.deepEqual(Object.keys(original), fields);
  assert.equal(original.version, 'actql-model-attempt-accounting/0.1');
  assert(amount(original.cumulative_work) && amount(original.uncertain_wire_bytes));
  assert([original.cost_units, original.duration_ms, original.input_tokens, original.output_tokens].every(optionalAmount));
  if (Object.hasOwn(original, 'reservation')) {
    assert.deepEqual(Object.keys(original.reservation!), ['cost_units', 'duration_ms', 'tokens']);
    assert(Object.values(original.reservation!).every(amount));
  }
  return {identity: original.self_cid, attempt: original.attempt_cid, slot: original.slot_cid,
    input_tokens: original.input_tokens, output_tokens: original.output_tokens};
}

function parseRaw(original: RawEvidence): Raw {
  assert.deepEqual(Object.keys(original), rawFields);
  assert.equal(original.version, 'actql-model-raw-response/0.1');
  assert.equal(original.attempt, 1);
  assert.equal(original.phase, 'entered');
  assert(amount(original.byte_count) && original.byte_count <= 65536);
  assert(amount(original.http_status) && original.http_status >= 100 && original.http_status <= 599);
  assert(typeof original.transport_eof === 'boolean');
  assert.match(original.observed_at, /^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{3}Z$/u);
  return {
    identity: original.self_cid, attempt: original.attempt_cid, slot: original.slot_cid,
    scope: original.scope_cid, definition: original.run_definition_cid, authority: original.store_authority_cid,
    effectivePolicy: original.effective_data_policy_cid, capturePolicy: original.raw_capture_policy_cid,
    profile: original.response_profile_cid, content: original.content_cid, bytes: original.byte_count,
    status: original.http_status, eof: original.transport_eof,
  };
}

export function splitNativeModelConfirmations(stderr: string, pid: number): ModelConfirmations {
  assert(stderr.endsWith('\n'), 'Truncated Native observation stream');
  const accounting: Accounting[] = [];
  const raw: Raw[] = [];
  const timingLines: string[] = [];
  for (const line of stderr.split('\n')) {
    const marker = line.startsWith(accountingMarker) ? accountingMarker : line.startsWith(rawMarker) ? rawMarker : null;
    if (marker === null) {
      timingLines.push(line);
      continue;
    }
    const recorded: (Accounting | Raw)[] = marker === accountingMarker ? accounting : raw;
    assert(recorded.length < 2 && line.length < 1200, 'Native Model confirmation limit');
    const body = line.slice(marker.length);
    const record = JSON.parse(body) as EvidenceStreamEntry;
    assert.deepEqual(Object.keys(record), ['pid', 'evidence']);
    assert.equal(record.pid, pid, 'Foreign Native confirmation process');
    assert.equal(JSON.stringify(record), body, 'Noncanonical or duplicate Native confirmation fields');
    const row = marker === accountingMarker ? parseAccounting(record.evidence as AccountingEvidence) : parseRaw(record.evidence as RawEvidence);
    const {self_cid: identity, ...preimage} = record.evidence;
    for (const [key, value] of Object.entries(record.evidence))
      if (key.endsWith('_cid')) assert.match(value as string, cidPattern);
    assert.equal(identity, 'sha256:' + createHash('sha256').update(JSON.stringify(preimage)).digest('hex'),
      'Changed Native Model evidence');
    recorded.push(row);
  }
  return {timing: timingLines.join('\n'), accounting, raw};
}

export function requireNativeModelAccounting(
  observed: readonly Accounting[], custody: AccountingCustody, expectedByTask: ReadonlyMap<string, Usage>,
): (Usage & {task: string; attempt: string; evidenceCid: string})[] {
  assert.equal(observed.length, custody.observed.length);
  const byAttempt = new Map(observed.map(row => [row.attempt, row]));
  assert.equal(byAttempt.size, observed.length, 'Repeated Native Model accounting observation');
  return custody.observed.map(({attempt, task, slot, evidence}) => {
    const {evidenceCid} = evidence.find(({role}) => role === 'model_attempt_accounting')!;
    const row = byAttempt.get(attempt);
    assert(row, 'Missing Native Model accounting for the original attempt');
    assert.equal(row.slot, slot);
    assert.equal(row.identity, evidenceCid);
    const usage = {input_tokens: row.input_tokens, output_tokens: row.output_tokens};
    assert.deepEqual(usage, expectedByTask.get(task));
    return {task, attempt, evidenceCid, ...usage};
  });
}

export function requireNativeRawReceipts(
  observed: readonly Raw[], custody: RawCustody, selectedByTask: ReadonlyMap<string, RawResponse>,
): (RawResponse & {attempt: string; task: string; evidenceCid: string; holding: string})[] {
  assert.equal(observed.length, custody.observed.length);
  const byAttempt = new Map(observed.map(row => [row.attempt, row]));
  assert.equal(byAttempt.size, observed.length, 'Repeated Native Raw receipt');
  assert.equal(new Set(observed.map(row => row.capturePolicy)).size, observed.length, 'Repeated Native Raw capture policy');
  return custody.observed.map(({attempt, task, slot, scope, rawHolding, evidence}) => {
    const row = byAttempt.get(attempt);
    assert(row, 'Missing Native Raw receipt for the original attempt');
    assert.equal(row.slot, slot);
    assert.equal(row.scope, scope);
    assert.equal(row.definition, custody.definition);
    assert.equal(row.authority, custody.authority);
    assert.equal(row.effectivePolicy, custody.policy.policyCid);
    const descriptor = evidence.find(({role}) => role === 'model_raw_response');
    if (custody.terminalRun) assert(descriptor, 'Missing committed terminal Raw descriptor');
    if (descriptor) assert.equal(row.identity, descriptor.evidenceCid);
    const response = {profile: row.profile, content: row.content, bytes: row.bytes, status: row.status, eof: row.eof};
    assert.deepEqual(response, selectedByTask.get(task));
    return {attempt, task, evidenceCid: row.identity, holding: rawHolding, ...response};
  });
}
