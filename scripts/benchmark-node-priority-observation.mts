import assert from 'node:assert/strict';
import type {HostObservationConnection, ObservationRecord} from '../packages/local-node/observation.js';

type ObservationStatus = ReturnType<HostObservationConnection['status']>;
type PublicOperation = {
  publicOperationId: string;
  traceId: string;
  spanId: string;
  completed?: boolean;
  runDefinitionCid?: string;
  runRefSha256?: string;
  observationSequence?: number;
};
type ObservationInput = {
  binding: {cohortSha256: string; environmentSha256: string; historyProtocolSha256: string};
  scope: string;
  observedOperations: PublicOperation[];
  resourceFailures: readonly {message: string}[];
  beforeClose?: ObservationStatus;
  afterClose?: ObservationStatus;
  packageFailure?: unknown;
  installedPayloadsUnchanged?: boolean;
};

const managedRunScalarFields = Object.freeze([
  ...['planning_work', 'attempts', 'holdings', 'transfer_bytes', 'retained_bytes', 'execution_bytes']
    .map(key => `actql.resource.limit.${key}`),
  ...['planning', 'attempts', 'holdings', 'transferred', 'uncertain', 'reserved_transfer',
    'held_bytes', 'reserved_retention', 'reserved_execution', 'peak_retention']
    .map(key => `actql.resource.usage.${key}`),
]);
export function nodeManagedRunObservation(record: ObservationRecord) {
  assert.equal(record.version, 'actql-observation/0.1');
  assert.equal(record.operation, 'compute');
  assert.equal(record.event, 'resources_observed');
  assert.equal(record.attributes?.['actql.resource.scope'], 'managed-run-ledger');
  assert(Number.isSafeInteger(record.sequence) && record.sequence >= 0);
  assert.match(record.parent?.traceId ?? '', /^[a-f0-9]{32}$/u);
  assert.match(record.parent?.spanId ?? '', /^[a-f0-9]{16}$/u);
  const runDefinitionCid = record.attributes['actql.run.definition_cid'] as string | undefined;
  assert.match(runDefinitionCid ?? '', /^sha256:[a-f0-9]{64}$/u);
  const scalars = Object.fromEntries(Object.entries(record.attributes)
    .filter(([key]) => /^actql\.resource\.(?:limit|usage)\./u.test(key)));
  assert.deepEqual(Object.keys(scalars).sort(), [...managedRunScalarFields].sort());
  for (const value of Object.values(scalars)) {
    assert.equal(typeof value, 'string'); assert.match(value as string, /^(?:0|[1-9][0-9]*)$/u);
    assert(BigInt(value as string) <= 9223372036854775807n);
  }
  return {version: record.version, operation: record.operation, event: record.event,
    sequence: record.sequence, traceId: record.parent!.traceId,
    spanId: record.parent!.spanId, runDefinitionCid: runDefinitionCid!, scalars};
}
export function nodeSelectedRowObservation(record: ObservationRecord) {
  assert.equal(record.version, 'actql-observation/0.1');
  assert.equal(record.operation, 'run');
  assert.equal(record.event, 'selected_rows_observed');
  assert(Number.isSafeInteger(record.sequence) && record.sequence >= 0);
  assert.match(record.parent?.traceId ?? '', /^[a-f0-9]{32}$/u);
  assert.match(record.parent?.spanId ?? '', /^[a-f0-9]{16}$/u);
  const a = record.attributes;
  assert.equal(a?.['actql.rows.owner'], 'request-journal');
  assert(['run-definition', 'request', 'mixed-selected'].includes(a['actql.rows.selection'] as string));
  assert.equal(a['actql.rows.kind'], 'run');
  assert.equal(a['actql.rows.coverage'], 'selected-returned');
  const returned = a['actql.rows.returned'] as number, unrelated = a['actql.rows.unrelated'] as number | undefined;
  assert(Number.isSafeInteger(returned) && returned >= 0);
  if (unrelated !== undefined) assert(Number.isSafeInteger(unrelated) && unrelated >= 0 && unrelated <= returned);
  const runDefinitionCid = a['actql.run.definition_cid'] as string | undefined;
  if (runDefinitionCid !== undefined) assert.match(runDefinitionCid, /^sha256:[a-f0-9]{64}$/u);
  return {version: record.version, operation: record.operation, event: record.event,
    sequence: record.sequence, traceId: record.parent!.traceId, spanId: record.parent!.spanId,
    owner: a['actql.rows.owner'], selection: a['actql.rows.selection'], kind: 'run',
    coverage: 'selected-returned', returned,
    ...(unrelated === undefined ? {} : {unrelated}),
    ...(runDefinitionCid === undefined ? {} : {runDefinitionCid})};
}

export function collectManagedRunObservations({binding, scope, rowObservations, observedOperations,
  resourceRecords, resourceFailures, beforeClose, afterClose, packageFailure, installedPayloadsUnchanged}:
  ObservationInput & {rowObservations?: string; resourceRecords: readonly ReturnType<typeof nodeManagedRunObservation>[]}) {
  const missing = [], failures = [...resourceFailures];
  if (packageFailure || installedPayloadsUnchanged !== true) {
    failures.push({message: 'Installed-package correspondence failed'});
  }
  for (const op of observedOperations) {
    const rows = resourceRecords.filter(row => row.traceId === op.traceId && row.spanId === op.spanId);
    if (!op.completed || rows.length === 0) missing.push(`${op.publicOperationId}: completed same-Run observation`);
    else if (rows.length !== 1 || rows[0].runDefinitionCid !== op.runDefinitionCid) {
      failures.push({message: `${op.publicOperationId}: duplicate or foreign Run observation`});
    } else op.observationSequence = rows[0].sequence;
  }
  if (resourceRecords.some(row => !observedOperations.some(op =>
    op.traceId === row.traceId && op.spanId === row.spanId))) failures.push({message: 'Unmatched resource context'});
  for (const [label, status] of [['beforeClose', beforeClose], ['afterClose', afterClose]] as const) {
    if (!status) {missing.push(`${label}: actual observer status`); continue;}
    for (const key of ['dropped', 'deliveryFailed', 'budgetUnavailable', 'queueOverflow', 'limited',
      ...(!rowObservations ? ['repeated'] as const : []), 'queued', 'queuedBytes', 'active', 'activeSegments'] as const) {
      if (status[key] !== 0) missing.push(`${label}: ${key} must be observed zero`);
    }
    if (!status.loss || Object.keys(status.loss).length) missing.push(`${label}: complete loss observation`);
  }
  if (afterClose?.closed !== true || afterClose?.cleanupPending !== false) missing.push('observer close completion');
  return {...binding, scope,
    status: failures.length ? 'failed' as const : missing.length ? 'incomplete' as const : 'passed' as const,
    operations: observedOperations, records: resourceRecords, beforeClose, afterClose, failures, missing,
    qualification: 'Same managed Run Ledger after successful row-consumption cleanup only. '
      + 'No earlier/global peak, whole-Host temporary holdings, physical ACK or unrelated-row inference.'};
}

export function collectSelectedRowObservations({binding, scope, observedOperations, rowRecords, resourceFailures,
  beforeClose, afterClose, packageFailure, installedPayloadsUnchanged}:
  ObservationInput & {rowRecords: readonly ReturnType<typeof nodeSelectedRowObservation>[]}) {
  const missing = [], failures = [...resourceFailures];
  if (packageFailure || installedPayloadsUnchanged !== true) failures.push({message: 'Installed-package correspondence failed'});
  const operations = observedOperations.map(op => {
    const rows = rowRecords.filter(row => row.traceId === op.traceId && row.spanId === op.spanId);
    if (!op.completed || rows.length === 0) missing.push(`${op.publicOperationId}: selected row observations`);
    for (const row of rows) {
      if (row.runDefinitionCid === undefined) missing.push(`${op.publicOperationId}: original Run correspondence`);
      else if (row.runDefinitionCid !== op.runDefinitionCid) failures.push({message: `${op.publicOperationId}: foreign row Run`});
    }
    return {...op, rowObservationSequences: rows.map(row => row.sequence)};
  });
  if (new Set(rowRecords.map(row => row.sequence)).size !== rowRecords.length) failures.push({message: 'Duplicate row observation sequence'});
  if (rowRecords.some(row => !operations.some(op => op.traceId === row.traceId && op.spanId === row.spanId))) {
    failures.push({message: 'Unmatched row observation context'});
  }
  for (const [label, status] of [['beforeClose', beforeClose], ['afterClose', afterClose]] as const) {
    if (!status) {missing.push(`${label}: actual observer status`); continue;}
    for (const key of ['dropped', 'deliveryFailed', 'budgetUnavailable', 'queueOverflow', 'limited',
      'queued', 'queuedBytes', 'active', 'activeSegments'] as const) {
      if (status[key] !== 0) missing.push(`${label}: ${key} must be observed zero`);
    }
    if (!Number.isSafeInteger(status.repeated) || status.repeated < 0) missing.push(`${label}: actual deduplicated event count`);
    if (!status.loss || Object.keys(status.loss).length) missing.push(`${label}: complete selected loss observation`);
  }
  if (afterClose?.closed !== true || afterClose?.cleanupPending !== false) missing.push('observer close completion');
  return {...binding, scope,
    status: failures.length ? 'failed' as const : missing.length ? 'incomplete' as const : 'passed' as const,
    operations, records: rowRecords, beforeClose, afterClose, failures, missing,
    qualification: 'Partial logical selected returned Run rows only. Missing Run or unrelated-row classification '
      + 'stays absent. No all-reads/history, physical DB reads, temporary population, cleanup ACK or zero-work inference.'};
}
