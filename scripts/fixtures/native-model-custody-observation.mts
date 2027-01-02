// Read the retained Model rows of one controlled installed run. The Store
// payloads stay encrypted and the observation never reads the epoch key.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {lstatSync, readFileSync} from 'node:fs';
import {dirname, join} from 'node:path';
import {canonicalText} from '../check-canonical-json.mjs';
import type {DatabaseSync, SQLOutputValue} from 'node:sqlite';

type Scope = {definition: string; authority: string; scope: string; slot: string; attempt: string};
type RetainedRow = {revision?: SQLOutputValue | undefined; body: Uint8Array};
type PublicationContract = {identity: string; wire: string};
type DependentModel = {
  beforeReply?: boolean; loss: boolean; receiverRateLimited?: boolean;
  submissionId?: string; submissionReferenceWire?: string;
};
type TerminalModel = {submissionId: string; diagnostic?: unknown};
type Dependency = {
  ports: readonly unknown[]; producers: unknown; scope_cid: string;
};
type DeclaredModelResultPort = {
  evidence: {artifact_cid: string; kind: 'declared_result'; manifest_cid: string};
  input: number; producer_scope_cid: string; stage: number; step: number;
};
type Receiver = {
  attempt: string; task: string; provider: string; scope: string; entryBodyCid: string;
  dependency: Dependency | undefined;
};
type ObservedAttempt = {
  attempt: string; task: string; provider?: string; slot: string; scope: string;
  entryBodyCid: string; settlementBodyCid: string; rawHolding: string; rawRecordCid: string | null;
  evidence: {role: string; evidenceCid: string; holding: string; holdingBodyCid: string}[];
};
type Submission = {
  version: unknown; run_state_original?: unknown; run_state_revision?: unknown;
  run_state_key?: unknown; reference?: unknown; phase?: unknown; run_admission: string;
};
type Run = {run_definition: string; publication_binding: string; publication_policy_originals: unknown;
  source_progress?: string};
type Definition = {run_id: string; run_definition_cid: string};
type TerminalState = Record<string, unknown> & {revision: number; updated_at: string; result_availability: unknown};
type CustodyOptions = {
  journalPath: string; storePath: string; runId?: string; attempts?: readonly string[]; tasks: readonly string[];
  authority: string; namespace: string; provider: string; expectedPolicyWire: string;
  expectedResponseViews: ReadonlyMap<string, string>; publicationContracts: readonly PublicationContract[];
  terminal?: TerminalModel | null; dependent?: DependentModel | null; enteredRawAbsent?: boolean;
  capturedSources?: readonly (readonly [stage: number, input: number])[];
  providerByTask?: ReadonlyMap<string, string> | null; singleEffect?: boolean;
};
type EntryOwner = {run_definition_cid: string};
type Entry = EntryOwner & {
  version: unknown; slot: number; attempt: string; call: string; authority: string;
  request_scope_cid: string; dependency?: Dependency;
};
type Attempt = EntryOwner & {
  attempt: number; self_cid: string; model_task_cid: string; provider_id: string; slot_cid: string;
  fixed_request_cid: string; authority_evidence_cid: string;
};
type Call = {model_call_slot_cid: string; fixed_request_cid: string; model_task_cid: string};
type Authority = EntryOwner & {
  connection: string; operation: string; model_invocation_scope_cid: string;
  fixed_request_cid: string; self_cid: string; model_task_cid: string;
};
type Settlement = EntryOwner & {
  version: unknown; entry_digest: string; attempt_cid: string; scope_cid: string; request_scope_cid: string;
  store_binding: string; slot: number; evidence: {role: string; cid: string; holding_cid: string}[];
};

const cid = (bytes: string | Uint8Array) => 'sha256:' + createHash('sha256').update(bytes).digest('hex');
const requireCid: (value: unknown) => asserts value is string =
  value => assert.match(value as string, /^sha256:[0-9a-f]{64}$/u);
const journalRecordBytes = 8_388_608;
const evidenceRecordBytes = 1_398_272;
const successRoles = [
  'model_attempt_accounting', 'model_attempt_outcome', 'model_call_attempt', 'model_capture_bundle',
  'model_dispatch_authority', 'model_invocation_evidence', 'model_slot_capture',
];

export function requireDeclaredModelResultPort(dependency: Pick<Dependency, 'ports' | 'scope_cid'>,
  producerScope: unknown, receiverScope: unknown) {
  requireCid(producerScope);
  requireCid(receiverScope);
  assert.notEqual(producerScope, receiverScope);
  assert.equal(dependency.scope_cid, receiverScope);
  assert.equal(dependency.ports.length, 1);
  const port = dependency.ports[0] as DeclaredModelResultPort;
  assert.equal(port?.producer_scope_cid, producerScope);
  assert.equal(port.evidence?.kind, 'declared_result');
  const {artifact_cid, manifest_cid} = port.evidence;
  requireCid(artifact_cid);
  requireCid(manifest_cid);
  assert.deepEqual(port, {evidence: {artifact_cid, kind: 'declared_result', manifest_cid}, input: port.input,
    producer_scope_cid: producerScope, stage: port.stage, step: port.step});
  return port;
}

function holdingCid({definition, authority, scope, slot, attempt}: Scope, phase: 'entered' | 'settled', role: string) {
  // The contract preimage uses canonical key order. Values here are CIDs and
  // fixed phase/role names from the Model private-holding contract.
  return cid(JSON.stringify({
    attempt: 1, attempt_cid: attempt, phase, role, run_definition_cid: definition,
    scope_cid: scope, slot_cid: slot, store_authority_cid: authority,
    version: 'actql-model-scoped-private-holding/0.1',
  }));
}

function readRecords(database: DatabaseSync, namespace: string, expectedCount: number, maximumBytes: number,
  capturedInputKey?: string) {
  const rows = database.prepare(`
    SELECT record_key, revision,
      CASE WHEN typeof(body) = 'blob' AND length(body) BETWEEN 1 AND ? THEN body END AS body
    FROM actql_records WHERE namespace = ? ORDER BY record_key LIMIT ?
  `).all(maximumBytes, namespace, expectedCount + 1);
  assert.equal(rows.length, expectedCount, `Unexpected record count in ${namespace}`);
  for (const {record_key: key, body} of rows) {
    if (capturedInputKey === undefined || key !== capturedInputKey) requireCid(key);
    assert(body instanceof Uint8Array, `Invalid record extent in ${namespace}`);
  }
  return new Map(rows.map(row => [row.record_key as string, row as RetainedRow]));
}

function readCapturedModelInputScope(journal: DatabaseSync, definition: string) {
  requireCid(definition);
  const index = journal.prepare(`
    SELECT revision, CASE WHEN typeof(body) = 'blob' AND length(body) = 142 THEN body END AS body
    FROM actql_records WHERE namespace = 'client_model_call_scopes' AND record_key = ?
  `).get(definition);
  assert(index?.body instanceof Uint8Array);
  assert.equal(index.revision, 0);
  const bytes = Buffer.from(index.body);
  const scope = bytes.toString('utf8', 0, 71), input = bytes.toString('utf8', 71);
  requireCid(scope);
  requireCid(input);
  return {scope, input, key: 'captured-input:' + definition + ':' + input, indexCid: cid(bytes)};
}

function inspectCapturedModelInput(reference: RetainedRow, journalPath: string, definition: string,
  scope: ReturnType<typeof readCapturedModelInputScope>) {
  assert.equal(reference.revision, 0);
  assert.equal(reference.body.byteLength, 68);
  const wire = Buffer.from(reference.body);
  const bytes = wire.readUInt32LE();
  const ciphertext = 'sha256:' + wire.toString('utf8', 4);
  requireCid(ciphertext);
  const path = join(dirname(dirname(journalPath)), 'results', '.model-evidence',
    'input-' + definition.slice(7) + '-' + scope.input.slice(7));
  const entry = lstatSync(path);
  assert(entry.isFile());
  assert(bytes > 0);
  assert.equal(entry.size, bytes);
  assert.equal(cid(readFileSync(path)), ciphertext);
  return {...scope, bytes, ciphertext, referenceCid: cid(wire)};
}

function rowJson<Value>(row: RetainedRow): Value {
  return JSON.parse(Buffer.from(row.body).toString('utf8')) as Value;
}

function inspectRetainedResultContracts(database: DatabaseSync, contracts: readonly PublicationContract[]) {
  const original = database.prepare(`
    SELECT revision, CASE WHEN typeof(body) = 'blob' AND length(body) = ? THEN body END AS body
    FROM actql_records WHERE namespace = 'publication_contract' AND record_key = ?
  `);
  return contracts.map(({identity, wire}) => {
    requireCid(identity);
    const record = original.get(Buffer.byteLength(wire), identity);
    assert(record?.body instanceof Uint8Array, 'Missing original Result publication contract');
    assert.equal(record.revision, 0);
    assert(Buffer.from(record.body).equals(Buffer.from(wire, 'utf8')), 'Changed original Result publication bytes');
    return {identity, bodyCid: cid(record.body)};
  });
}

function fileGeneration(path: string) {
  const info = lstatSync(path, {bigint: true});
  assert(info.isFile(), 'Native custody path must be the original file');
  return {device: String(info.dev), inode: String(info.ino), size: info.size, mtime: info.mtimeNs, ctime: info.ctimeNs};
}

function inspectRetainedPolicy(wire: unknown, expectedWire: string, expectedResponseViews: ReadonlyMap<string, string>) {
  assert(typeof wire === 'string' && Buffer.byteLength(wire) <= 65_536,
    'Missing or out-of-bounds original Run policy packet');
  const packet = JSON.parse(wire) as {
    root_policy_cid: string; bodies: readonly {cid: string; kind: string; body: string}[];
  };
  assert.deepEqual(Object.keys(packet), ['bodies', 'root_policy_cid']);
  assert(Array.isArray(packet.bodies) && packet.bodies.length <= 64);
  const policyCid = cid(expectedWire);
  assert.equal(packet.root_policy_cid, policyCid);
  assert.deepEqual(packet.bodies[0], {body: expectedWire, cid: policyCid, kind: 'data_policy'});
  const expected = JSON.parse(expectedWire) as {
    source_response_policy_cids: readonly string[]; source_data_policy_cids: readonly string[];
  };
  assert.deepEqual([...expectedResponseViews.keys()].sort(), expected.source_response_policy_cids);
  for (const [responseCid, viewCid] of expectedResponseViews) {
    const responses: {cid: string; kind: string; body: string}[] = packet.bodies.filter((row: {cid: string}) => row.cid === responseCid);
    assert.equal(responses.length, 1);
    const [response] = responses;
    assert.equal(response.kind, 'data_policy');
    assert.equal(cid(response.body), responseCid);
    const source = JSON.parse(response.body) as {
      version: string; source_view_contract_cid: string; source_data_policy_cid: string;
    };
    assert.equal(source.version, 'actql-source-response-policy/0.1');
    assert.equal(source.source_view_contract_cid, viewCid);
    assert(expected.source_data_policy_cids.includes(source.source_data_policy_cid));
  }
  return {policyCid, packetCid: cid(wire)};
}

function inspectTerminalRun(journal: DatabaseSync, store: DatabaseSync,
  {submissionId, diagnostic, unknown}: TerminalModel & {unknown?: Receiver | null},
  {runId, definition, record, observed}: {
    runId: string; definition: string; record: RetainedRow; observed: ObservedAttempt | undefined;
  }) {
  const submissions = readRecords(journal, 'client_submitted_intents', 1, journalRecordBytes);
  const row = submissions.get(submissionId);
  assert(row, 'Missing the original terminal Submission');
  const submission = rowJson<Submission>(row);
  assert.equal(submission.version, 'actql-native-client-submitted-intent-row/0.1');
  const wire = submission.run_state_original;
  assert(typeof wire === 'string' && Buffer.byteLength(wire) <= 131_072, 'Missing bounded original RunState');
  const saved = JSON.parse(wire) as {
    manifest: unknown; model_unknown_attempt_cid?: unknown; model_unknown_entry_digest?: unknown;
    model_failure_attempt_cid?: unknown; model_failure_raw_cid?: unknown; run_definition_cid: string; state: string;
  };
  if (unknown) {
    assert.deepEqual(Object.keys(saved), ['manifest', 'model_unknown_attempt_cid', 'model_unknown_entry_digest',
      'run_definition_cid', 'state']);
    assert.equal(saved.model_unknown_attempt_cid, unknown.attempt);
    assert.equal(saved.model_unknown_entry_digest, unknown.entryBodyCid);
  } else {
    assert.deepEqual(Object.keys(saved), ['manifest', 'model_failure_attempt_cid', 'model_failure_raw_cid',
      'run_definition_cid', 'state']);
    assert.equal(saved.model_failure_attempt_cid, observed!.attempt);
    assert.equal(saved.model_failure_raw_cid, observed!.evidence.find(({role}) => role === 'model_raw_response')!.evidenceCid);
  }
  assert.equal(saved.manifest, null);
  assert.equal(saved.run_definition_cid, definition);
  const state = JSON.parse(saved.state) as TerminalState;
  assert.equal(state.version, 'actql-run-state/0.1');
  assert.equal(state.run_id, runId);
  assert.equal(state.status, unknown ? 'needs_reconciliation' : 'failed');
  assert.equal(state.revision, 0);
  assert.equal(state.revision, submission.run_state_revision);
  assert.equal(state.result_available, false);
  assert.deepEqual(state.result_availability, {answer: {
    state: 'unavailable', observed_at: state.updated_at, reason: 'not_published',
  }});
  assert.deepEqual(state.next_action, unknown ?
    {kind: 'reconcile_run', reason: 'execution_unknown'} : {kind: 'none'});
  assert.deepEqual(state.terminal_error, diagnostic);
  const {revision, updated_at, ...originalFacts} = state;
  originalFacts.result_availability = {answer: {state: 'unavailable', reason: 'not_published'}};
  assert.equal(submission.run_state_key, canonicalText(originalFacts));
  readRecords(store, 'publication_payload', 0, 0);
  const contracts = store.prepare(`
    SELECT record_key, CASE WHEN typeof(body) = 'blob' AND length(body) BETWEEN 1 AND 65536 THEN body END AS body
    FROM actql_records WHERE namespace = 'publication_contract' ORDER BY record_key LIMIT 33
  `).all();
  assert(contracts.length <= 32, 'Unexpected publication inventory in terminal fixture');
  for (const contract of contracts) {
    assert(contract.body instanceof Uint8Array, 'Invalid retained publication extent');
    const {version} = rowJson<{version: string}>(contract as RetainedRow);
    assert.equal(typeof version, 'string');
    assert(!/^actql-(?:result-manifest|result-artifact|run-receipt)\//u.test(version),
      'Terminal failure published a Result or receipt');
  }
  return {state, controlRevision: String(record.revision), observationKey: submission.run_state_key,
    submissionBodyCid: cid(row.body), submissionRevision: row.revision, runBodyCid: cid(record.body)};
}

export async function inspectNativeModelCustody({
  journalPath, storePath, runId, attempts, tasks, authority, namespace, provider, expectedPolicyWire, expectedResponseViews,
  publicationContracts, terminal = null, dependent = null, enteredRawAbsent = false, providerByTask = null, singleEffect = false,
  capturedSources = [],
}: CustodyOptions) {
  assert(!(terminal && dependent));
  assert(!singleEffect || (!terminal && !dependent));
  if (dependent) {
    assert.equal(providerByTask?.size, 2);
    assert.equal(new Set(providerByTask!.values()).size, 2);
    assert(tasks.every(task => providerByTask!.has(task)), 'Missing exact Provider selection for Task');
  }
  const beforeReply = dependent?.beforeReply === true;
  const receiverRateLimited = dependent?.receiverRateLimited === true;
  assert(!receiverRateLimited || !dependent!.loss);
  const unpublished = terminal ?? (dependent?.loss ? {submissionId: dependent.submissionId} : null);
  if (beforeReply) {
    assert(dependent!.loss && unpublished && publicationContracts.length === 0);
    assert(!enteredRawAbsent && attempts === undefined && runId === undefined);
    assert.equal(typeof dependent.submissionReferenceWire, 'string');
  } else if (unpublished === null) {
    requireCid(runId);
  } else {
    requireCid(unpublished.submissionId);
  }
  assert(!enteredRawAbsent || dependent?.loss);
  requireCid(authority);
  const count = terminal === null && !singleEffect ? 2 : 1;
  const settledCount = count - (dependent?.loss ? 1 : 0);
  const failureRoles = successRoles.map(role => role === 'model_invocation_evidence' ? 'model_raw_response' : role);
  const settledRoles = terminal === null ? successRoles : failureRoles;
  assert(tasks.length > 0 && tasks.length <= count);
  for (const task of tasks) requireCid(task);
  if (!beforeReply) {
    assert.equal(attempts!.length, count);
    assert.equal(new Set(attempts).size, count);
    for (const attempt of attempts!) requireCid(attempt);
  }
  const originalJournal = fileGeneration(journalPath);
  const originalStore = fileGeneration(storePath);
  const binding = [namespace, authority, originalStore.device, originalStore.inode];
  const {DatabaseSync} = await import('node:sqlite');
  const journal = new DatabaseSync(journalPath, {readOnly: true});
  try {
    const [record] = readRecords(journal, 'client_runs', 1, journalRecordBytes).values();
    const run = rowJson<Run>(record!);
    const definition = JSON.parse(run.run_definition) as Definition;
    if (unpublished !== null && runId === undefined) runId = definition.run_id;
    requireCid(runId);
    assert.equal(definition.run_id, runId);
    requireCid(definition.run_definition_cid);
    assert.deepEqual(JSON.parse(run.publication_binding), binding);
    const policy = inspectRetainedPolicy(run.publication_policy_originals, expectedPolicyWire, expectedResponseViews);
    const entries = readRecords(journal, 'client_model_call_originals', count, journalRecordBytes);
    const settlements = readRecords(journal, 'client_model_call_settlements', settledCount, journalRecordBytes);
    // At the peer's reply boundary the Native process still owns its exit
    // diagnostics. This fresh fixture has exactly two original Entry records.
    const selectedAttempts = (beforeReply ? [...entries.keys()] : attempts)!;
    const store = new DatabaseSync(storePath, {readOnly: true});
    try {
      const originalResultContracts = inspectRetainedResultContracts(store, publicationContracts);
      const modelInputScope = singleEffect ? readCapturedModelInputScope(journal, definition.run_definition_cid) : undefined;
      const cells = readRecords(store, 'model_evidence_custody',
        capturedSources.length + settledCount * (settledRoles.length + 1) +
        (dependent ? 1 : 0) - Number(enteredRawAbsent) + Number(modelInputScope !== undefined),
        evidenceRecordBytes, modelInputScope?.key);
      const capturedModelInput = modelInputScope === undefined ? undefined : (() => {
        const reference = cells.get(modelInputScope.key);
        assert(reference, 'Missing the original Model input reference');
        cells.delete(modelInputScope.key);
        return inspectCapturedModelInput(reference, journalPath, definition.run_definition_cid, modelInputScope);
      })();
      const claimedTasks = new Set();
      const scopes = new Set();
      const slots = new Set();
      const takeCell = (key: string) => {
        const row = cells.get(key);
        assert(row, 'Missing or repeated original Model Store holding');
        assert.equal(row.revision, 0);
        cells.delete(key);
        return cid(row.body);
      };
      const progress: unknown = capturedSources.length === 0 ? [] : JSON.parse(run.source_progress ?? 'null');
      assert(Array.isArray(progress));
      assert.equal(progress.length, capturedSources.length);
      const sourceEvidence = capturedSources.map(([stage, input], slot) => {
        const receipt: unknown = progress[slot];
        assert(Array.isArray(receipt));
        assert.equal(receipt.length, 6);
        const [savedStage, savedInput, lookup, phase, captureCid, revision] = receipt;
        assert.deepEqual([savedStage, savedInput, lookup, phase], [stage, input, null, 'received']);
        requireCid(captureCid);
        assert(typeof revision === 'string');
        assert.match(revision, /^[1-9][0-9]*$/u);
        const holding = cid(canonicalText({role: 'source_evidence',
          run_definition_cid: definition.run_definition_cid, slot,
          store_authority_cid: authority, version: 'actql-model-private-holding/0.1'}));
        return {stage, input, captureCid, revision, holding, holdingBodyCid: takeCell(holding)};
      });
      const observed: ObservedAttempt[] = [];
      let receiver: Receiver | null = null;
      for (const attempt of [...selectedAttempts].sort()) {
        const original = entries.get(attempt);
        assert(original, 'Missing original Model entry or settlement');
        assert.equal(original.revision, 0);
        const entry = rowJson<Entry>(original);
        const declared = JSON.parse(entry.attempt) as Attempt;
        const call = JSON.parse(entry.call) as Call;
        const authorized = JSON.parse(entry.authority) as Authority;
        const task = declared.model_task_cid;
        const receives = dependent !== null && task === tasks[1];
        assert.equal(entry.version, receives ?
          'actql-native-dependent-model-call-original/0.1' : 'actql-native-model-call-original/0.1');
        if (receives) {
          assert.equal(receiver, null);
          receiver = {attempt, task, provider: declared.provider_id,
            scope: authorized.model_invocation_scope_cid, entryBodyCid: cid(original.body),
            dependency: entry.dependency};
        }
        if (dependent) assert.equal(canonicalText(entry), Buffer.from(original.body).toString('utf8'));
        assert.equal(declared.self_cid, attempt);
        assert.equal(declared.attempt, 1);
        const originalProvider = providerByTask?.get(task) ?? provider;
        assert.equal(declared.provider_id, originalProvider);
        assert.equal(authorized.connection, originalProvider);
        assert.equal(authorized.operation, 'infer');
        for (const owner of [entry, declared, authorized]) {
          assert.equal(owner.run_definition_cid, definition.run_definition_cid);
        }
        assert.equal(entry.slot, 0);
        assert.equal(call.model_call_slot_cid, declared.slot_cid);
        assert.equal(authorized.fixed_request_cid, declared.fixed_request_cid);
        assert.equal(call.fixed_request_cid, declared.fixed_request_cid);
        assert.equal(authorized.self_cid, declared.authority_evidence_cid);
        assert.equal(call.model_task_cid, task);
        assert.equal(authorized.model_task_cid, task);
        const scope = {definition: definition.run_definition_cid, authority, scope: authorized.model_invocation_scope_cid,
          slot: declared.slot_cid, attempt};
        requireCid(scope.scope);
        requireCid(scope.slot);
        scopes.add(scope.scope);
        slots.add(scope.slot);
        claimedTasks.add(task);
        const settled = settlements.get(attempt);
        if (receives && dependent.loss) {
          assert.equal(settled, undefined, 'Lost receiver unexpectedly settled');
          assert(!cells.has(holdingCid(scope, 'entered', 'model_raw_response')), 'Lost receiver unexpectedly committed Raw');
          continue;
        }
        assert(settled, 'Missing original Model settlement');
        assert.equal(settled.revision, 0);
        const terminal = rowJson<Settlement>(settled);
        assert.equal(terminal.version, 'actql-native-model-call-settlement-original/0.1');
        assert.equal(terminal.entry_digest, cid(original.body));
        assert.equal(terminal.attempt_cid, attempt);
        assert.equal(terminal.run_definition_cid, definition.run_definition_cid);
        assert.equal(terminal.scope_cid, scope.scope);
        assert.equal(entry.request_scope_cid, terminal.request_scope_cid);
        assert.equal(terminal.store_binding, run.publication_binding);
        assert.equal(terminal.slot, 0);
        const producer = dependent !== null && task === tasks[0];
        const roles = producer ? [...settledRoles, 'model_raw_response'].sort() :
          receives && receiverRateLimited ? failureRoles : settledRoles;
        assert.deepEqual(terminal.evidence.map(({role}) => role).sort(), roles);
        const evidence = terminal.evidence.map(leaf => {
          requireCid(leaf.cid);
          if (leaf.role === 'model_call_attempt') assert.equal(leaf.cid, attempt);
          if (leaf.role === 'model_dispatch_authority') assert.equal(leaf.cid, authorized.self_cid);
          const holding = holdingCid(scope, 'settled', leaf.role);
          assert.equal(leaf.holding_cid, holding);
          return {role: leaf.role, evidenceCid: leaf.cid, holding, holdingBodyCid: takeCell(holding)};
        });
        const rawHolding = holdingCid(scope, 'entered', 'model_raw_response');
        const rawRecordCid = producer && enteredRawAbsent ? null : takeCell(rawHolding);
        observed.push({attempt, task, ...(dependent ? {provider: originalProvider} : {}),
          slot: scope.slot, scope: scope.scope, entryBodyCid: cid(original.body),
          settlementBodyCid: cid(settled.body), rawHolding, rawRecordCid, evidence});
      }
      assert.deepEqual([...claimedTasks].sort(), [...tasks].sort());
      assert.equal(scopes.size, count);
      if (capturedModelInput !== undefined) assert(scopes.has(capturedModelInput.scope));
      assert.equal(slots.size, count);
      assert.equal(cells.size, 0, 'Unexpected Model holdings in the fresh project');
      if (dependent) {
        assert(receiver);
        const producer = observed.find(({task}) => task === tasks[0]);
        assert(producer);
        const evidenceCid = (role: string) => producer.evidence.find(value => value.role === role)!.evidenceCid;
        const dependency = receiver.dependency!;
        assert.deepEqual(Object.keys(dependency), ['ports', 'producers', 'scope_cid']);
        const port = requireDeclaredModelResultPort(dependency, producer.scope, receiver.scope);
        assert.deepEqual([port.input, port.stage, port.step], [0, 1, 1]);
        assert.deepEqual(dependency.producers, [{scope_cid: producer.scope, slots: [{
          attempt_cid: producer.attempt, bundle_cid: evidenceCid('model_capture_bundle'),
          raw_cid: evidenceCid('model_raw_response'), slot: 0,
        }]}]);
      }
      let submissionBeforeReply: {id: string; revision: RetainedRow['revision']; bodyCid: string} | undefined;
      if (beforeReply) {
        const [[id, row]] = readRecords(journal, 'client_submitted_intents', 1, journalRecordBytes);
        const submission = rowJson<Submission>(row);
        assert.equal(submission.version, 'actql-native-client-submitted-intent-row/0.1');
        assert.equal(submission.reference, dependent!.submissionReferenceWire);
        assert.equal(submission.phase, 'ready');
        assert.equal(JSON.parse(submission.run_admission).run_definition_cid, definition.run_definition_cid);
        assert.equal(submission.run_state_original, undefined, 'RunState was already published before the B reply');
        submissionBeforeReply = {id, revision: row.revision, bodyCid: cid(row.body)};
      }
      const terminalRun = beforeReply || unpublished === null ? null : inspectTerminalRun(journal, store, {
        ...unpublished as TerminalModel, ...(dependent?.loss ? {unknown: receiver} : {}),
      }, {runId, definition: definition.run_definition_cid, record, observed: observed[0]});
      assert.deepEqual(fileGeneration(journalPath), originalJournal);
      assert.deepEqual(fileGeneration(storePath), originalStore);
      return {runId, definition: definition.run_definition_cid, authority, policy, observed, originalResultContracts,
        ...(sourceEvidence.length === 0 ? {} : {sourceEvidence}),
        ...(capturedModelInput === undefined ? {} : {capturedModelInput}),
        ...(receiver === null ? {} : {receiver}), ...(terminalRun === null ? {} : {terminalRun}),
        ...(beforeReply ? {submissionBeforeReply} : {})};
    } finally { store.close(); }
  } finally { journal.close(); }
}

// Control an isolated qualification fixture after the verified first close.
// The selected original is restored byte for byte even if the probe fails.
export async function withMissingNativeModelFixtureCell<Value>(
  storePath: string, holding: string, inspect: () => Value | Promise<Value>) {
  requireCid(holding);
  const {DatabaseSync} = await import('node:sqlite');
  const owner = fileGeneration(storePath);
  const namespace = 'model_evidence_custody';
  const omit = new DatabaseSync(storePath);
  let original;
  try {
    original = omit.prepare(`SELECT revision, body FROM actql_records
      WHERE namespace = ? AND record_key = ? AND typeof(body) = 'blob' AND length(body) BETWEEN 1 AND ?`)
      .get(namespace, holding, evidenceRecordBytes);
    assert(original, 'Missing originally selected fixture cell');
    assert.equal(original.revision, 0);
    assert.equal(omit.prepare('DELETE FROM actql_records WHERE namespace = ? AND record_key = ? AND revision = 0 AND body = ?')
      .run(namespace, holding, original.body).changes, 1);
  } finally { omit.close(); }
  try {
    return await inspect();
  } finally {
    const current = fileGeneration(storePath);
    assert.deepEqual([current.device, current.inode], [owner.device, owner.inode]);
    const restore = new DatabaseSync(storePath);
    try {
      assert.equal(restore.prepare('INSERT INTO actql_records (namespace, record_key, revision, body) VALUES (?, ?, 0, ?)')
        .run(namespace, holding, original.body).changes, 1);
    } finally { restore.close(); }
  }
}
