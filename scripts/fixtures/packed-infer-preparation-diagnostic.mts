import type {DatabaseSync} from 'node:sqlite';
import {types as nodeTypes} from 'node:util';

type Diagnostic = Record<string, unknown>;
type ObserverOptions = {
  emit(data: Diagnostic): unknown;
  record?(data: Diagnostic): unknown;
  readCalls?: () => unknown;
};

function ownData(record: unknown, key: PropertyKey): unknown {
  if (record === null || typeof record !== 'object' || nodeTypes.isProxy(record)) return undefined;
  const field = Object.getOwnPropertyDescriptor(record, key);
  return field && Object.hasOwn(field, 'value') ? field.value : undefined;
}

// Preserve one existing Host admission event in the command's existing stderr
// evidence. These labels/tags are DATA, not an acceptance or failure verdict.
// Never serialize errors, opaque compiled values, getters or business inputs.
export function inferPreparationFailureData(detail: unknown) {
  const boundary = ownData(detail, 'boundary');
  if (!['original_model_compilation', 'model_execution', 'model_dependencies',
    'model_provider', 'model_dispatch', 'model_admission', 'task_compilation',
    'model_admission.original_startup', 'model_admission.compute_suffix',
    'model_admission.egress', 'model_admission.account', 'model_admission.plan_graph',
    'model_admission.provider_binding'].includes(boundary as string)) return undefined;
  const data: Diagnostic = {boundary};
  for (const key of ['code', 'typedCause']) {
    const value = ownData(detail, key);
    if (typeof value === 'string' && /^[A-Za-z][A-Za-z0-9_.:-]{0,127}$/u.test(value)) data[key] = value;
  }
  const tag = ownData(ownData(detail, 'cause'), '$tag');
  if (Number.isSafeInteger(tag) && (tag as number) >= 0 && (tag as number) <= 65535) data.issueTag = tag;
  return Object.freeze(data);
}

// Reviewed labels from runtime-result and the public
// unpublished terminal state. A new or caller-selected label is omitted.
const effectBoundaryCodes = new Set([
  'MoonBitHostFailure', 'InvalidHostRuntimeResult', 'ForeignInstalledSourceProducer',
]);
const effectTerminalCodes = new Set(['ACTQL_E_UNPUBLISHED_RUN']);

// The original Host callback already owns this failure. Preserve only finite
// labels and enum tags before FIRST close; never inspect messages or bodies.
export function effectBoundaryFailureData(event: unknown, detail: unknown) {
  if (!['effect_start_failed', 'effect_settlement_failed',
    'effect_resume_failed', 'source_resume_failed'].includes(event as string)) return undefined;
  const data: Diagnostic = {event};
  for (const key of ['code', 'primaryCode']) {
    const value = ownData(detail, key);
    if (typeof value === 'string' && effectBoundaryCodes.has(value)) data[key] = value;
  }
  for (const key of ['issueTag', 'nestedIssueTag']) {
    const value = ownData(detail, key);
    if (Number.isSafeInteger(value) && (value as number) >= 0 && (value as number) <= 65535) data[key] = value;
  }
  const tags: number[] = [];
  let cause = ownData(detail, 'cause');
  for (let depth = 0; depth < 8 && cause !== undefined; depth++) {
    const tag = ownData(cause, '$tag');
    if (Number.isSafeInteger(tag) && (tag as number) >= 0 && (tag as number) <= 65535) tags.push(tag as number);
    const next = ownData(cause, 'cause') ?? ownData(cause, '_0');
    if (next === cause) break;
    cause = next;
  }
  if (tags.length) data.causeTags = Object.freeze(tags);
  return Object.freeze(data);
}

// A terminal capture cannot become the delegated Checkpoint this same call
// expects. Keep its public status, without exporting the Run or private data.
export function effectCheckpointTerminalData(state: unknown) {
  const status = ownData(state, 'status');
  if (!['failed', 'cancelled', 'needs_reconciliation', 'succeeded'].includes(status as string)) return undefined;
  const data: Diagnostic = {status};
  const code = ownData(ownData(state, 'terminal_error'), 'code');
  if (typeof code === 'string' && effectTerminalCodes.has(code)) data.terminalCode = code;
  return Object.freeze(data);
}

// Reuse the existing dispatch observer without serializing its original Error,
// Run reference, input, message or stack. Diagnostics never change execution.
export function inferDispatchFailureData(detail: unknown) {
  const own = (record: unknown, key: PropertyKey): unknown => {
    if (record === null || typeof record !== 'object' || nodeTypes.isProxy(record)) return undefined;
    const field = Object.getOwnPropertyDescriptor(record, key);
    return field && Object.hasOwn(field, 'value') ? field.value : undefined;
  };
  const data: Diagnostic = {};
  for (const key of ['code', 'primaryCode']) {
    const value = own(detail, key);
    if (typeof value === 'string' && /^[A-Za-z][A-Za-z0-9_.:-]{0,127}$/u.test(value)) data[key] = value;
  }
  for (const key of ['issueTag', 'nestedIssueTag']) {
    const value = own(detail, key);
    if (Number.isSafeInteger(value) && (value as number) >= 0 && (value as number) <= 65535) data[key] = value;
  }
  // Reuse only the existing Host's bounded diagnostic DATA. The command's
  // observer retains its first event; no Error, argument or opaque owner moves.
  const primary = own(detail, 'primaryDiagnostic');
  const phase = own(primary, 'phase'), kind = own(primary, 'kind');
  if (phase === 'dispatch' && kind === 'code_site') {
    const message = own(primary, 'message');
    if (typeof message === 'string' && message.length > 0 && message.length <= 2048) {
      const sites = message.split('\n');
      if (sites.length <= 8 && sites.every(site =>
        /^(?:(?:adapters|packages)\/[A-Za-z0-9_./-]+\.[cm]?js|_build\/js\/release\/build\/[A-Za-z0-9_./-]+\.js):[1-9][0-9]{0,8}:[1-9][0-9]{0,8}$/u.test(site) &&
        !site.split('/').includes('..'))) {
        data.primaryDiagnostic = Object.freeze({phase, kind, message});
      }
    }
  } else if (phase === 'original_infer_component' && own(primary, 'code') === 'MoonBitHostFailure' &&
      typeof kind === 'string' && kind.length <= 96 && /^call_scope(?:\.[a-z_]+)+$/u.test(kind)) {
    const task = own(primary, 'task'), unit = own(primary, 'unit'), step = own(primary, 'step');
    if ([task, unit, step].every(value => Number.isSafeInteger(value) && (value as number) >= 0 && (value as number) <= 2147483647)) {
      data.primaryDiagnostic = Object.freeze({code: 'MoonBitHostFailure', phase, kind, task, unit, step});
    }
  }
  return Object.keys(data).length === 0 ? undefined : Object.freeze(data);
}

function failureLabels(value: unknown, limit: number, admitted: (label: string) => boolean) {
  if (!Array.isArray(value) || nodeTypes.isProxy(value) || value.length > limit) return undefined;
  const labels: string[] = [];
  for (let index = 0; index < value.length; index++) {
    const label = ownData(value, index);
    if (typeof label !== 'string' || !admitted(label)) return undefined;
    labels.push(label);
  }
  return labels;
}

// These fields come from the Host's finite failure projection, not its
// original exception or its other (potentially request-scoped) diagnostics.
export function packedLocalApprovalFailureData(event: string, detail: unknown) {
  if (event !== 'dispatch_failed' && event !== 'local_close_pending') return undefined;
  const codes = failureLabels(ownData(detail, 'causeCodes'), 8,
    code => /^[A-Za-z][A-Za-z0-9_]{0,95}$/u.test(code));
  if (codes === undefined) return undefined;
  if (event === 'dispatch_failed') {
    const stage = ownData(detail, 'failureStage');
    if (!['dispatch_barrier', 'dispatch_execution', 'dispatch_settlement', 'dispatch_resume']
      .includes(stage as string)) return undefined;
    const data: Diagnostic = {event, stage, causeCodes: codes};
    for (const name of ['issueTag', 'nestedIssueTag', 'leafIssueTag']) {
      const tag = ownData(detail, name);
      if (typeof tag === 'number' && Number.isInteger(tag) && tag >= 0 && tag <= 65535) data[name] = tag;
    }
    return data;
  }
  const owners = failureLabels(ownData(detail, 'pending'), 14, owner =>
    ['stop', 'drain', 'retire', 'checkpoint', 'journal', 'source', 'effect', 'store',
      'publicationOwnership', 'diagnostic', 'observation', 'ownerViews', 'initialControl', 'finalize'].includes(owner));
  const cleanup = failureLabels(ownData(detail, 'cleanupCodes'), 8,
    code => /^(primary|close|cleanup|finish|release|preparation):[A-Za-z][A-Za-z0-9_]{0,95}$/u.test(code));
  if (owners === undefined || cleanup === undefined) return undefined;
  return {event, pending: owners, causeCodes: codes, cleanupCodes: cleanup};
}

export function inferTerminalFailureData(terminal: unknown) {
  const own = (record: unknown, key: PropertyKey): unknown => {
    if (record === null || typeof record !== 'object' || nodeTypes.isProxy(record)) return undefined;
    const field = Object.getOwnPropertyDescriptor(record, key);
    return field && Object.hasOwn(field, 'value') ? field.value : undefined;
  };
  const data: Diagnostic = {};
  for (const [key, value] of [['status', own(terminal, 'status')],
    ['nextAction', own(own(terminal, 'next_action'), 'kind')],
    ['terminalCode', own(own(terminal, 'terminal_error'), 'code')]] as const) {
    if (typeof value === 'string' && /^[A-Za-z][A-Za-z0-9_.:-]{0,127}$/u.test(value)) data[key] = value;
  }
  return Object.freeze(data);
}

function runWaitUnavailableData(detail: unknown) {
  const stage = ownData(detail, 'stage');
  const reason = ownData(detail, 'reason');
  if ((stage === 'authorization' || stage === 'watch') &&
      typeof reason === 'string' && /^[A-Za-z][A-Za-z0-9_.:-]{0,127}$/u.test(reason)) {
    return Object.freeze({stage, reason});
  }
}

// Test-only command observation. No caller-supplied value becomes a Run,
// authority, currentness decision or acceptance receipt through this helper.
export function createInferFailureObserver({emit, record = () => {}, readCalls}: ObserverOptions) {
  let inferObserved = false, dispatchObserved = false, waitObserved = false;
  return (name: string, detail: unknown) => {
    if (name === 'run_wait_unavailable' && !waitObserved) {
      const data = runWaitUnavailableData(detail);
      if (data === undefined) return;
      waitObserved = true;
      const observed = Object.freeze({event:name,...data});
      record(observed);emit(observed);return;
    }
    if (name === 'dispatch_failed' && readCalls !== undefined && !dispatchObserved) {
      const data = inferDispatchFailureData(detail);
      if (data === undefined) return;
      dispatchObserved = true;
      const observed = Object.freeze({event:name,...data,calls:readCalls()});
      record(observed);emit(observed);return;
    }
    if (name !== 'infer_preparation_rejected' || inferObserved) return;
    const data = inferPreparationFailureData(detail);
    if (data === undefined) return;
    inferObserved = true;
    const observed = Object.freeze({event:name,...data});record(observed);emit(observed);
  };
}

export function withEffectFixturePreparationDiagnostic<Facts, Value>(
  prepare: (facts: Facts) => Value, diagnostic: (wire: string) => unknown,
) {
  return (facts: Facts): Value => {
    try {return prepare(facts);}
    catch (cause) {
      try {
        const own = (value: unknown, name: PropertyKey): unknown => {
          if (value === null || !['object','function'].includes(typeof value) || nodeTypes.isProxy(value)) return undefined;
          const field = Object.getOwnPropertyDescriptor(value as object, name);
          return field && Object.hasOwn(field,'value') ? field.value : undefined;
        };
        const issue = own(cause,'cause'), tag = Number.isSafeInteger(issue) ? issue : own(issue,'$tag');
        const code = own(cause,'code');
        diagnostic(JSON.stringify({phase:'effect_definition_preparation',
          code:typeof code === 'string' && /^[A-Za-z0-9_]{1,96}$/u.test(code) ? code : undefined,
          issueTag:Number.isSafeInteger(tag) && (tag as number) >= 0 && (tag as number) <= 65535 ? tag : undefined,
          limitsObserved:false}));
      } catch { /* Diagnostic failure cannot replace the original throw. */ }
      throw cause;
    }
  };
}

// Call counts are scoped to the Run. Store usage covers the whole installation.
export function graphFailureUsage(db: DatabaseSync, runDefinitionCid: string) {
  const row = db.prepare(`
    SELECT
      (SELECT count(*) FROM actql_records WHERE namespace = 'client_model_call_originals'
        AND json_extract(CAST(body AS TEXT), '$.run_definition_cid') = ?) AS calls,
      (SELECT count(*) FROM actql_records WHERE namespace = 'client_model_call_settlements'
        AND json_extract(CAST(body AS TEXT), '$.run_definition_cid') = ?) AS settlements,
      (SELECT count(*) FROM actql_records WHERE namespace = 'model_evidence_custody') AS holdings,
      reserved_bytes, reserved_objects
    FROM (SELECT 1) LEFT JOIN actql_capacity_usage ON namespace = 'client_model_resource_cut'
  `).get(runDefinitionCid, runDefinitionCid)!;
  return {
    run: {calls: row.calls, settlements: row.settlements},
    store: {holdings: row.holdings, bytes: row.reserved_bytes, objects: row.reserved_objects},
  };
}
