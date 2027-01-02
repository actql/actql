import assert from 'node:assert/strict';
import {spawn} from 'node:child_process';
import {channel} from 'node:diagnostics_channel';
import type {EventEmitter} from 'node:events';
import type {Socket} from 'node:net';
import {mock} from 'node:test';
import {createHash} from 'node:crypto';
import {realpathSync} from 'node:fs';
import type {IncomingMessage} from 'node:http';
import {setImmediate as nextIoTurn, setTimeout as delay} from 'node:timers/promises';
import {DatabaseSync} from 'node:sqlite';
import type {RunState} from '@actql/sdk';

export async function holdModelCancellation(request: IncomingMessage,
  queuedCancel: {received: PromiseWithResolvers<void>; release: PromiseWithResolvers<void>} | undefined) {
  if (queuedCancel === undefined || request.method !== 'POST' || request.url !== '/actql/client/0.1/cancel') return;
  // Queue the ordinary HTTPS cancel with its complete body before releasing the provider.
  const length = Number(request.headers['content-length']);
  assert(Number.isSafeInteger(length) && length > 0 && length < request.readableHighWaterMark);
  while (!request.complete) {
    assert.equal(request.destroyed, false);
    await nextIoTurn();
  }
  assert.equal(request.readableLength, length);
  queuedCancel.received.resolve();
  await queuedCancel.release.promise;
}

export function readRunSourceCustody(database: DatabaseSync, runDefinitionCid: string) {
  const row = database.prepare(`SELECT
      json_extract(CAST(body AS TEXT), '$.publication_binding') AS binding,
      json_extract(CAST(body AS TEXT), '$.source_progress') AS progress
    FROM actql_records WHERE namespace = 'client_runs'
      AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?`)
    .get(runDefinitionCid);
  assert(typeof row?.binding === 'string' && typeof row.progress === 'string');
  const [, authority] = JSON.parse(row.binding);
  assert.match(authority, /^sha256:[0-9a-f]{64}$/u);
  const positions: unknown[] = JSON.parse(row.progress);
  assert(Array.isArray(positions));
  const body = database.prepare(`SELECT length(body) AS bytes, revision FROM actql_records
    WHERE namespace = 'model_evidence_custody' AND record_key = ?`);
  const reservation = database.prepare(`SELECT reserved_bytes AS bytes, reserved_objects AS objects FROM actql_capacity
    WHERE namespace = 'publication_payload' AND reservation_key = ?`);
  return positions.map((_, slot) => {
    const preimage = JSON.stringify({role: 'source_evidence', run_definition_cid: runDefinitionCid, slot,
      store_authority_cid: authority, version: 'actql-model-private-holding/0.1'});
    const key = 'sha256:' + createHash('sha256').update(preimage).digest('hex');
    const reservationKey = 'model-source:' + key;
    return {slot, key, reservationKey, holding: body.get(key), capacity: reservation.get(reservationKey)};
  });
}

export function readCommittedModelRunState(path: string, runDefinitionCid: string): RunState {
  const database = new DatabaseSync(path, {readOnly: true});
  try {
    const saved = database.prepare(`
      SELECT json_extract(json_extract(CAST(body AS TEXT), '$.run_state_original'), '$.state') AS state
      FROM actql_records
      WHERE namespace = 'client_submitted_intents'
        AND json_extract(json_extract(CAST(body AS TEXT), '$.run_state_original'), '$.run_definition_cid') = ?
    `).get(runDefinitionCid);
    assert(typeof saved?.state === 'string', 'The original Model terminal state must be committed');
    return JSON.parse(saved.state) as RunState;
  } finally {database.close();}
}

export function stopAfterCommittedModelSettlement({
  execute = DatabaseSync.prototype.exec,
  accepts = () => true,
  slot,
  count,
  stop,
}: Readonly<{
  execute?: DatabaseSync['exec'];
  accepts?(): boolean;
  slot?: number;
  count?: number;
  stop(boundary: string, detail: {attemptCid: string; slot: number; runDefinitionCid: string}, runId: string): void;
}>) {
  const seenAttempts = new Set<unknown>();
  DatabaseSync.prototype.exec = function(sql) {
    const settlements = sql === 'COMMIT' &&
      this.prepare("SELECT 1 FROM sqlite_schema WHERE name = 'actql_records'").get() !== undefined
      ? this.prepare("SELECT record_key, body FROM actql_records WHERE namespace = 'client_model_call_settlements'").all()
      : [];
    const settlement = settlements.find(row => !seenAttempts.has(row.record_key) &&
      (slot === undefined || JSON.parse(Buffer.from(row.body as Uint8Array).toString('utf8')).slot === slot));
    const outcome = execute.call(this, sql);
    for (const row of settlements) seenAttempts.add(row.record_key);
    if (settlement && (count === undefined || settlements.length === count) && accepts()) {
      const evidence = JSON.parse(Buffer.from(settlement.body as Uint8Array).toString('utf8'));
      const storedRun = this.prepare("SELECT body FROM actql_records WHERE namespace = 'client_runs' AND record_key = ?")
        .get(evidence.request_scope_cid);
      assert.ok(storedRun);
      const definition = JSON.parse(JSON.parse(Buffer.from(storedRun.body as Uint8Array).toString('utf8')).run_definition);
      assert.equal(definition.run_definition_cid, evidence.run_definition_cid);
      assert.equal(typeof definition.run_id, 'string');
      const attemptCid = settlement.record_key;
      assert.ok(typeof attemptCid === 'string');
      stop('infer_model_settlement_committed', {attemptCid, slot: evidence.slot,
        runDefinitionCid: evidence.run_definition_cid}, definition.run_id);
    }
    return outcome;
  };
}

// Use the same synchronous COMMIT boundary as the installed Model settlement
// fixture. Remember the entry only after its COMMIT, never from a failed write.
export function stopAfterCommittedSourceReceipt({
  journal,
  scope,
  runDefinitionCid,
  address,
  stop,
  execute = DatabaseSync.prototype.exec,
}: Readonly<{
  journal: string;
  scope: string;
  runDefinitionCid: string;
  address: readonly [number, number, number | null];
  stop(detail: {
    runId: string;
    runDefinitionCid: string;
    address: readonly [number, number, number | null];
    started: string;
    received: string;
    bodyCid: string;
  }): void;
  execute?: DatabaseSync['exec'];
}>) {
  const original = DatabaseSync.prototype.exec;
  const originalJournal = realpathSync(journal);
  let started: string | undefined;
  let stopped = false;
  DatabaseSync.prototype.exec = function (statement) {
    if (statement !== 'COMMIT' || stopped || this.location('main') !== originalJournal ||
      !this.prepare("SELECT 1 FROM sqlite_schema WHERE name = 'actql_records'").get()) {
      return execute.call(this, statement);
    }
    const record = this.prepare(
      "SELECT CAST(revision AS TEXT) AS revision, CAST(body AS TEXT) AS body FROM actql_records WHERE namespace = 'client_runs' AND record_key = ?",
    ).get(scope);
    if (!record) return execute.call(this, statement);
    assert(typeof record.body === 'string' && typeof record.revision === 'string');
    const run = JSON.parse(record.body);
    const definition = JSON.parse(run.run_definition);
    if (definition.run_definition_cid !== runDefinitionCid || typeof run.source_progress !== 'string') {
      return execute.call(this, statement);
    }
    const matching = JSON.parse(run.source_progress).filter((position: unknown[]) =>
      address.every((value, index) => position[index] === value));
    assert.equal(matching.length, 1, 'The original Run has one selected Source occurrence');
    const [position] = matching;
    let result;
    try {
      result = execute.call(this, statement);
    } catch (issue) {
      // A return failure after SQLite has already left the transaction cannot
      // become this producer's receipt acknowledgement on a later COMMIT.
      if (!this.isTransaction) stopped = true;
      throw issue;
    }
    const [, , , state] = position;
    if (state === 'started_unconfirmed' && position[4] === record.revision) {
      started = record.revision;
    }
    if (started !== undefined && state === 'received' && position.at(-1) === record.revision) {
      assert.equal(position.length, 6, 'The resumed Model Work must retain the replay body');
      assert(typeof position[4] === 'string');
      assert.match(position[4], /^sha256:[0-9a-f]{64}$/u);
      assert(BigInt(record.revision) > BigInt(started));
      stopped = true;
      stop({runId: definition.run_id, runDefinitionCid, address, started, received: record.revision, bodyCid: position[4]});
    }
    return result;
  };
  return () => { DatabaseSync.prototype.exec = original; };
}

export function readModelResponseCommits(path: string, selectedDefinition?: string) {
  const database = new DatabaseSync(path, {readOnly: true});
  try {
    database.exec('BEGIN');
    const runs = database.prepare(`SELECT record_key, revision, CAST(body AS TEXT) AS body,
      json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_id') AS runId,
      json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') AS definition
      FROM actql_records
      WHERE namespace = 'client_runs' AND
        (? IS NULL OR json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?)`)
      .all(selectedDefinition ?? null, selectedDefinition ?? null);
    assert.equal(runs.length, 1);
    const run = runs[0]!;
    const runDefinitionCid = run.definition;
    assert(typeof runDefinitionCid === 'string' && typeof run.runId === 'string' &&
      typeof run.record_key === 'string');
    const rows = database.prepare(`SELECT original.record_key, original.body, settlement.body AS settlement
      FROM actql_records AS original LEFT JOIN actql_records AS settlement
        ON settlement.namespace = 'client_model_call_settlements' AND settlement.record_key = original.record_key
      WHERE original.namespace = 'client_model_call_originals'
        AND json_extract(CAST(original.body AS TEXT), '$.run_definition_cid') = ?
      ORDER BY original.record_key`).all(runDefinitionCid);
    const calls = rows.map(row => {
      assert(typeof row.record_key === 'string' && row.body instanceof Uint8Array);
      assert.match(row.record_key, /^sha256:[0-9a-f]{64}$/u);
      const original = JSON.parse(Buffer.from(row.body).toString('utf8'));
      assert.equal(original.request_scope_cid, run.record_key);
      const digest = (body: Uint8Array) => 'sha256:' + createHash('sha256').update(body).digest('hex');
      const entry = digest(row.body);
      assert(Number.isSafeInteger(original.slot) && original.slot >= 0);
      if (row.settlement === null) return {attempt: row.record_key, entry, slot: original.slot as number, saved: null};
      assert(row.settlement instanceof Uint8Array);
      const saved = JSON.parse(Buffer.from(row.settlement).toString('utf8'));
      assert.equal(saved.run_definition_cid, runDefinitionCid);
      assert.equal(saved.request_scope_cid, run.record_key);
      assert.equal(saved.attempt_cid, row.record_key);
      assert.equal(saved.entry_digest, entry);
      assert.equal(saved.slot, original.slot);
      assert.match(saved.scope_cid, /^sha256:[0-9a-f]{64}$/u);
      assert(Number.isSafeInteger(saved.slot) && saved.slot >= 0);
      assert(saved.evidence.some(({role}: {role: string}) => role === 'model_slot_capture'));
      return {attempt: row.record_key, entry, slot: original.slot as number, saved: {
        scope: saved.scope_cid as string, slot: saved.slot as number, digest: digest(row.settlement),
      }};
    });
    assert(typeof run.body === 'string');
    const durable = JSON.parse(run.body);
    const current = typeof durable.checkpoint === 'string' ? JSON.parse(durable.checkpoint) : undefined;
    const checkpointId = typeof current?.checkpoint === 'string'
      ? JSON.parse(current.checkpoint).checkpoint_id as string : undefined;
    const lease = typeof current?.resume_intent === 'string' ? JSON.parse(current.resume_intent) : undefined;
    const expires = lease?.state === 'claimed' ? Number(lease.lease_expires_ms) : undefined;
    if (expires !== undefined) assert(Number.isSafeInteger(expires));

    // The fixture owns a fresh Journal and publishes exactly its selected Run.
    const cardinality = database.prepare('SELECT count(*) AS total FROM actql_records WHERE namespace = ?');
    const count = (namespace: string) => {
      const total = cardinality.get(namespace)?.total;
      assert(typeof total === 'number' && Number.isSafeInteger(total) && total >= 0);
      return total;
    };
    return {runId: run.runId, runDefinitionCid, revision: Number(run.revision), checkpointId,
      resolutionCid: current?.resolution_cid as string | undefined, expires, calls, publicIndex: count('public_index'),
      committedResults: count('committed_result')};
  } finally {database.close();}
}

export async function stopAfterObservedModelCommit({executable, args, cwd, env, timeout, observe} : {
  executable: string; args: string[]; cwd: string; env: NodeJS.ProcessEnv; timeout: number;
  observe(): ReturnType<typeof readModelResponseCommits> | undefined;
}) {
  // Both clients use the same external SQLite observer and the exact execution owner.
  const child = spawn(executable, args, {cwd, env, stdio: 'ignore'});
  let exited = false;
  const completed = new Promise<{code?: number | null; signal?: NodeJS.Signals | null; error?: Error}>(resolve => {
    child.once('error', error => {exited = true; resolve({error});});
    child.once('close', (code, signal) => {exited = true; resolve({code, signal});});
  });
  const deadline = Date.now() + timeout;
  let committed: ReturnType<typeof observe>;
  try {
    while (!exited && Date.now() < deadline) {
      try {
        const checked = observe();
        if (checked && child.kill('SIGKILL')) {
          committed = checked;
          break;
        }
      } catch (error) {
        const sqlite = error as {code?: string; errcode?: number};
        if (sqlite.code !== 'ERR_SQLITE_ERROR' || ![5, 6].includes((sqlite.errcode ?? 0) & 255)) throw error;
      }
      await delay(1);
    }
  } finally {
    if (!exited && !committed) child.kill('SIGKILL');
    await completed;
  }
  const {error, code, signal} = await completed;
  assert.ifError(error);
  assert(committed, `The original owner missed the settlement COMMIT cut (exit ${code}, signal ${signal})`);
  assert.equal(signal, 'SIGKILL');
  assert(child.pid);
  assert.deepEqual(observe(), committed, 'The saved snapshot must survive the original owner');
  return {pid: child.pid, observerPid: process.pid, committed};
}

// The two Lookup keys share one plan, with one original page for each batch.
export function assertTwoKeySettlementLookup(rows: readonly Record<string, unknown>[]) {
  const activationRows = rows.filter(row => row.namespace === 'client_lookup_activation_originals');
  const pageRows = rows.filter(row => row.namespace === 'client_lookup_page_originals');
  const pages = new Map(pageRows.map(row => [row.record_key, row.body]));
  const originals = activationRows.map(row => {
    const pageBody = pages.get(row.record_key);
    assert(row.body instanceof Uint8Array && pageBody instanceof Uint8Array);
    return {rowKey: row.record_key, activation: JSON.parse(Buffer.from(row.body).toString('utf8')),
      page: JSON.parse(Buffer.from(pageBody).toString('utf8'))};
  }).sort((a, b) => a.activation.batch_index - b.activation.batch_index);
  assert(originals[0], 'The first retained activation owns the batch plan');
  const first = originals[0].activation;
  const plan = JSON.parse(first.batch_plan);
  const keySet = JSON.parse(first.key_set);
  assert.equal(keySet.tuples.length, 2);
  assert.equal(new Set(keySet.tuples.map((tuple: unknown) => JSON.stringify(tuple))).size, 2);
  assert.equal(plan.request_key_set_cid, keySet.self_cid);
  assert.deepEqual(plan.batches, [{batch_index: 0, key_indices: [0]}, {batch_index: 1, key_indices: [1]}]);
  const plannedCount = plan.batches.length;
  assert.deepEqual([rows.length, activationRows.length, pageRows.length, pages.size],
    [plannedCount * 2, plannedCount, plannedCount, plannedCount]);
  const semanticRequests = new Set<string>();
  for (const [index, {rowKey, activation, page}] of originals.entries()) {
    const batch = plan.batches[index];
    const slot = JSON.parse(activation.call_slot);
    const request = JSON.parse(activation.request);
    const start = JSON.parse(activation.activation);
    const event = JSON.parse(page.event);
    assert.equal(activation.batch_plan, first.batch_plan);
    assert.equal(activation.key_set, first.key_set);
    assert.equal(activation.request_scope_cid, first.request_scope_cid);
    assert.equal(activation.run_definition_cid, first.run_definition_cid);
    assert.equal(page.request_scope_cid, activation.request_scope_cid);
    assert.equal(page.run_definition_cid, activation.run_definition_cid);
    assert.equal(rowKey, `${activation.run_definition_cid}:${slot.self_cid}`);
    assert.deepEqual([activation.batch_count, activation.batch_index, slot.batch_index, slot.page_index],
      [plannedCount, batch.batch_index, batch.batch_index, 0]);
    const {resource, version} = request.request_values;
    assert.deepEqual([resource.identity_cid, version], keySet.tuples[batch.key_indices[0]]);
    assert.equal(request.self_cid, slot.semantic_request_cid);
    assert.deepEqual([slot.batch_plan_cid, start.batch_plan_cid, event.batch_plan_cid],
      [plan.self_cid, plan.self_cid, plan.self_cid]);
    assert.deepEqual([start.barrier_cid, event.barrier_cid], [plan.barrier_cid, plan.barrier_cid]);
    assert.deepEqual([start.call_slot_cid, event.call_slot_cid], [slot.self_cid, slot.self_cid]);
    assert.deepEqual([start.network_attempt, start.previous_activation_cid, start.previous_attempt_event_cid,
      event.network_attempt, event.previous_event_cid, event.outcome], [1, null, null, 1, null, 'captured']);
    assert.match(slot.semantic_request_cid, /^sha256:[0-9a-f]{64}$/u);
    semanticRequests.add(slot.semantic_request_cid);
  }
  assert.equal(semanticRequests.size, plannedCount);
}

export function readOriginalModelCalls(path: string, runDefinitionCid: string, count: number,
  withoutCapturedInput = false) {
  const database = new DatabaseSync(path, {readOnly: true});
  const cid = 'sha256:[0-9a-f]{64}';
  try {
    database.exec('BEGIN');
    const run = database.prepare(`SELECT record_key, json_extract(json_extract(CAST(body AS TEXT),
      '$.run_definition'), '$.run_id') AS runId FROM actql_records
      WHERE namespace = 'client_runs'
        AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?`)
      .get(runDefinitionCid);
    assert(typeof run?.runId === 'string' && typeof run.record_key === 'string');
    const read = database.prepare('SELECT body, revision FROM actql_records WHERE namespace = ? AND record_key = ?');
    const scope = read.get('client_model_call_scopes', runDefinitionCid);
    const entryScope = read.get('client_model_call_ordinals', runDefinitionCid);
    let scopeCid: string;
    if (withoutCapturedInput) {
      assert.equal(scope, undefined);
      assert(entryScope?.revision === 0 && entryScope.body instanceof Uint8Array);
      scopeCid = Buffer.from(entryScope.body).toString('utf8');
      assert.match(scopeCid, new RegExp(`^${cid}$`, 'u'));
    } else {
      assert(scope?.revision === 0 && scope.body instanceof Uint8Array);
      const location = new RegExp(`^(${cid})${cid}$`, 'u').exec(Buffer.from(scope.body).toString('utf8'));
      assert(location, 'the Run retains one original Model scope and input locator');
      scopeCid = location[1]!;
    }
    let bytes = 0;
    if (entryScope !== undefined) {
      assert(entryScope.revision === 0 && entryScope.body instanceof Uint8Array);
      assert.equal(Buffer.from(entryScope.body).toString('utf8'), scopeCid);
      bytes += entryScope.body.length;
    }
    let rows = 0;
    const calls = Array.from({length: count}, (_, slot) => {
      const ordinal = read.get('client_model_call_ordinals', `${scopeCid}:${slot}`);
      if (ordinal === undefined) return {kind: 'unsent'} as const;
      assert(ordinal.revision === 0 && ordinal.body instanceof Uint8Array);
      const attemptCid = Buffer.from(ordinal.body).toString('utf8');
      assert.match(attemptCid, new RegExp(`^${cid}$`, 'u'));
      const entry = read.get('client_model_call_originals', attemptCid);
      assert(entry?.revision === 0 && entry.body instanceof Uint8Array);
      const binding = {slot, request_scope_cid: run.record_key, run_definition_cid: runDefinitionCid};
      const original = JSON.parse(Buffer.from(entry.body).toString('utf8'));
      assert.deepEqual({slot: original.slot, request_scope_cid: original.request_scope_cid,
        run_definition_cid: original.run_definition_cid}, binding);
      bytes += ordinal.body.length + entry.body.length;
      rows++;
      const settlement = read.get('client_model_call_settlements', attemptCid);
      const entryDigest = 'sha256:' + createHash('sha256').update(entry.body).digest('hex');
      if (settlement === undefined) return {kind: 'unknown', attemptCid, entryDigest, scopeCid} as const;
      assert(settlement.revision === 0 && settlement.body instanceof Uint8Array);
      const saved = JSON.parse(Buffer.from(settlement.body).toString('utf8'));
      assert.deepEqual({slot: saved.slot, request_scope_cid: saved.request_scope_cid,
        run_definition_cid: saved.run_definition_cid}, binding);
      assert.equal(saved.scope_cid, scopeCid);
      assert.equal(saved.attempt_cid, attemptCid);
      assert.equal(saved.entry_digest, entryDigest);
      assert(saved.evidence.some(({role}: {role: string}) => role === 'model_slot_capture'));
      bytes += settlement.body.length;
      rows++;
      return {kind: 'saved', attemptCid, settlementDigest: 'sha256:' + createHash('sha256')
        .update(settlement.body).digest('hex')} as const;
    });
    const firstUnsent = calls.findIndex(call => call.kind === 'unsent');
    assert(firstUnsent === -1 || calls.slice(firstUnsent).every(call => call.kind === 'unsent'));
    const capacity = database.prepare(`SELECT reserved_bytes, reserved_objects FROM actql_capacity
      WHERE namespace = 'client_model_call_originals' AND reservation_key = ?`).get(scopeCid);
    assert.equal(capacity?.reserved_bytes ?? 0, bytes, 'the original capacity accounts for the entire call prefix');
    assert.equal(capacity?.reserved_objects ?? 0, rows, 'no unobserved Entry or settlement consumes the original capacity');
    return {runId: run.runId, calls};
  } finally {database.close();}
}

export function readFirstModelEntryBeforeSettlement(path: string) {
  const database = new DatabaseSync(path, {readOnly: true});
  let runDefinitionCid: string;
  try {
    const found = database.prepare(`SELECT record_key FROM actql_records
      WHERE namespace = 'client_model_call_ordinals' AND length(record_key) = 71`).all();
    assert.equal(found.length, 1);
    assert(typeof found[0]?.record_key === 'string');
    runDefinitionCid = found[0].record_key;
  } finally {database.close();}
  const original = readOriginalModelCalls(path, runDefinitionCid, 3, true);
  assert.deepEqual(original.calls.map(call => call.kind), ['unknown', 'unsent', 'unsent']);
  const first = original.calls[0]!;
  assert(first.kind === 'unknown');
  return {attemptCid: first.attemptCid, slot: 0, runDefinitionCid, runId: original.runId};
}

export function readModelStartWithoutEntry(path: string) {
  const database = new DatabaseSync(path, {readOnly: true});
  try {
    const runs = database.prepare("SELECT record_key, body FROM actql_records WHERE namespace = 'client_runs'").all();
    assert.equal(runs.length, 1);
    const run = runs[0]!;
    const original = JSON.parse(Buffer.from(run.body as Uint8Array).toString('utf8'));
    assert.equal(original.physical_start_claimed, true);
    assert.equal(original.dispatch_reserved, true);
    assert.equal(database.prepare(`
      SELECT 1 FROM actql_records
      WHERE namespace IN ('client_model_call_ordinals', 'client_model_call_originals',
        'client_model_call_scopes', 'client_model_call_settlements')
      LIMIT 1`).get(), undefined);
    return {scope: run.record_key, runId: JSON.parse(original.run_definition).run_id};
  } finally {
    database.close();
  }
}

export function observeModelProvider(port: number) {
  const modelConnections = channel('undici:client:connected');
  let providerSocket: Socket | undefined;
  function observeProviderSocket(message: unknown) {
    const {socket} = message as {socket: Socket};
    if (socket.remotePort === port) providerSocket = socket;
  }

  // Holding the peer's reply does not retain the caller's socket. A real abort
  // can close it before the next status request arrives. Delay only the original
  // socket's close notification until that request observes the pending stop.
  function holdProviderClose() {
    assert(providerSocket && !providerSocket.destroyed);
    const socket: EventEmitter = providerSocket;
    const emit = socket.emit.bind(socket);
    let deliver: (() => void) | undefined;
    const held = mock.method(socket, 'emit', (event: string | symbol, ...args: unknown[]) => {
      if (event !== 'close') return emit(event, ...args);
      assert.equal(deliver, undefined);
      deliver = () => emit(event, ...args);
      return true;
    });
    return () => {
      held.mock.restore();
      deliver?.();
    };
  }

  modelConnections.subscribe(observeProviderSocket);
  return {
    holdProviderClose,
    get closed() { return providerSocket?.closed; },
    dispose() { modelConnections.unsubscribe(observeProviderSocket); },
  };
}

export function assertProjectCsvSourcesHaveNoBodies(database: DatabaseSync, runDefinitionCid: string) {
  const source = database.prepare(`SELECT json_extract(CAST(body AS TEXT), '$.source_progress') AS progress
    FROM actql_records WHERE namespace = 'client_runs'
    AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?`)
    .get(runDefinitionCid);
  assert(typeof source?.progress === 'string');
  const positions: unknown[][] = JSON.parse(source.progress);
  assert(positions.length > 0);
  for (const position of positions) {
    if (position[3] === 'received') {
      assert.equal(position.length, 5, 'The receipt records only the acknowledged revision');
      assert.match(String(position[4]), /^[1-9][0-9]*$/u);
    }
  }
  const custody = readRunSourceCustody(database, runDefinitionCid);
  assert.equal(custody.length, positions.length);
  for (const {holding, capacity} of custody) {
    assert.equal(holding, undefined, 'Source body must not be stored');
    assert.equal(capacity, undefined, 'Source bytes and object reservation must be returned');
  }
  return positions;
}
