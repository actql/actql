import {createHash} from 'node:crypto';
import {isDeepStrictEqual} from 'node:util';
import {digest, integer, nonempty, requireValue} from './operation-performance-sample-summary.mjs';

export type RunReference = {namespaceId: string; authorityScopeCid: string; runDefinitionCid: string};
type OriginalProcess = {pid?: unknown; source?: unknown; module?: unknown; image?: unknown};
type OriginalSection<T> = {protocol?: unknown; historyProtocolSha256?: unknown; processPid?: unknown;
  sourceSha?: unknown; observed?: OriginalProcess & T};
type PublicationObservation = {
  boundary?: {protocol?: unknown}; originalPublicationWrites?: unknown; atomicPrecommitObservations?: unknown;
  publication?: unknown; reissued?: unknown;
  originalRun?: unknown; savedRun?: unknown; terminal?: unknown; savedTerminal?: unknown;
  liveResult?: unknown; savedResult?: unknown; firstClose?: unknown; savedClose?: unknown;
};
type Stop = Partial<Record<'attemptId' | 'transferOffset' | 'cancellingBefore' | 'cancellingAfter' |
  'sameAdvance' | 'advanceDone' | 'termination' | 'rowsYielded' | 'delivery' |
  'scopeRetired' | 'carrierReleased' | 'originalStatus', unknown>>;
type Delivery = {
  kind?: unknown; attempt?: {delivery_attempt_cid?: unknown; attempt_id?: unknown; run_definition_cid?: unknown;
    result_name?: unknown; result_artifact_cid?: unknown};
  record?: {state?: unknown; delivery_attempt_cid?: unknown; sequence?: unknown; confirmed_byte_count?: unknown;
    exposure?: unknown; cleanup_owner_cids?: unknown};
  hostReleaseReceipt?: {result_artifact_cid?: unknown; run_definition_cid?: unknown;
    delivered_byte_count?: unknown; delivered_sha256?: unknown} | null;
};
type FileIdentity = {name?: string; device?: unknown; inode?: unknown; bytes?: unknown; sha256?: unknown};
type Inventory = Record<string, FileIdentity & {mode?: unknown}>;
type SavedBoundary = {
  protocol: {resultName: string}; originalRun: RunReference; attachedRun?: unknown;
  stops?: {hash?: Stop};
  truncation?: {refusal?: {code?: unknown; rows?: unknown; attemptId?: unknown};
    offer?: {sourceBytes?: unknown; sourceEof?: unknown; prefixBytes?: unknown; output?: unknown};
    closed?: Record<string, unknown>; delivery?: Delivery; deliveryAfterReadback?: unknown};
  configuration?: {
    path?: unknown; code?: unknown; originalChain?: unknown; failedReopenClose?: unknown;
    before?: unknown; missing?: unknown; refused?: unknown; restored?: unknown;
    calls?: Record<string, unknown>; savedRun?: unknown; rows?: unknown; savedClose?: unknown;
  };
  changedPayload?: {selected?: FileIdentity; damaged?: unknown; observed?: unknown; restored?: unknown;
    offset?: unknown; code?: unknown; digestErrors?: unknown; rowsYielded?: unknown; delivery?: unknown;
    attemptId?: unknown; originalStatus?: unknown; payloadClosed?: unknown; firstClose?: unknown;
    savedRun?: unknown; rows?: unknown; savedClose?: unknown};
};
type SavedObservation = {boundary?: SavedBoundary; successful_reads?: readonly SavedRead[]; rows?: unknown;
  bytes?: unknown; sha256?: unknown; physical_bytes?: unknown; physical_sha256?: unknown; first_close?: unknown};
type SavedRead = {attemptId?: unknown; core_turns?: unknown; delivery?: Delivery};
type StoredRecord = {key: string; generation: string; sha256: string};
type ReopenBoundary = {seedPid?: unknown; reopenedPid?: unknown; seedClosed?: unknown; reopenedClosed?: unknown;
  originalRun?: unknown; reopenedRun?: unknown; beforeStore?: unknown; afterStore?: unknown;
  before?: unknown; after?: unknown; newRuns?: unknown; sameRun?: unknown};

export function pythonRunReference(input: unknown): input is RunReference {
  const value = input as Partial<RunReference> | null | undefined;
  return value !== undefined && value !== null && nonempty(value.namespaceId) && typeof value.authorityScopeCid === 'string' &&
    /^sha256:[a-f0-9]{64}$/u.test(value.authorityScopeCid) &&
    typeof value.runDefinitionCid === 'string' && /^sha256:[a-f0-9]{64}$/u.test(value.runDefinitionCid);
}

export function verifyPythonPublicationReplyLoss(input: unknown) {
  const section = input as OriginalSection<PublicationObservation>;
  const protocol = {kind: 'installed-python-publication-reply-loss/1', facade: 'AsyncClient', resultName: 'answer',
    fixture: 'WITH seed AS (SELECT 41 AS n) FROM seed |> SELECT n |> RESULT answer'};
  requireValue(isDeepStrictEqual(section.protocol, protocol) && !Object.hasOwn(section, 'rows') &&
    section.historyProtocolSha256 === createHash('sha256').update(JSON.stringify(section.protocol)).digest('hex'),
  'Foreign Python publication reply-loss protocol');
  const {processPid, observed} = section;
  requireValue(integer(processPid) && processPid > 0 && processPid === observed?.pid &&
    observed.source === section.sourceSha && digest(observed.module) && digest(observed.image) &&
    isDeepStrictEqual(observed.boundary?.protocol, protocol),
  'Missing original Python publication process evidence');
  requireValue(observed.originalPublicationWrites === 1 && integer(observed.atomicPrecommitObservations) &&
    observed.atomicPrecommitObservations > 0 && isDeepStrictEqual(observed.publication, [{
      sqliteTransactionOpen: false, retainedOriginal: true, sameUnknown: true, outcome: 'LocalStorageCommitUnknown',
    }]) && Array.isArray(observed.reissued) && observed.reissued.length === 0,
  'Python publication reply-loss evidence contradicts the original write or uncertainty');
  const expected = [{n: 41}];
  requireValue(pythonRunReference(observed.originalRun) && isDeepStrictEqual(observed.originalRun, observed.savedRun) &&
    observed.terminal === 'succeeded' && observed.savedTerminal === 'succeeded' &&
    isDeepStrictEqual(observed.liveResult, expected) && isDeepStrictEqual(observed.savedResult, expected) &&
    observed.firstClose === true && observed.savedClose === true,
  'Missing original Python publication readback or first close');
  return {case: 'commit-unknown', outcome: 'unknown', blindResends: observed.reissued.length};
}

export function verifyPythonSavedContinuation(input: unknown, operation: string) {
  const section = input as OriginalSection<SavedObservation>;
  const protocol = {kind: 'installed-python-saved-continuation/5', facade: 'AsyncClient', resultName: 'answer',
    valueBytes: 16512, stopPhases: ['hash', 'response-before-confirm', 'missing-configuration', 'changed-payload']};
  requireValue(operation === 'warm-result' && isDeepStrictEqual(section.protocol, protocol) &&
    section.historyProtocolSha256 === createHash('sha256').update(JSON.stringify(section.protocol)).digest('hex') &&
    !Object.hasOwn(section, 'rows'),
  'Foreign Python Saved continuation protocol');
  const {processPid, observed} = section;
  const {boundary, successful_reads: successful} = observed ?? {};
  const {hash} = boundary?.stops ?? {};
  const expected = 'x'.repeat(protocol.valueBytes);
  const delivered = JSON.stringify({s: expected}) + '\n';
  const physical = JSON.stringify([{s: expected}]);
  const matches = (value: string, bytes: unknown, sha: unknown) =>
    bytes === value.length && sha === createHash('sha256').update(value).digest('hex');
  requireValue(integer(processPid) && processPid > 0 && processPid === observed?.pid && observed.source === section.sourceSha &&
    digest(observed.module) && digest(observed.image) && boundary && isDeepStrictEqual(boundary.protocol, protocol) &&
    pythonRunReference(boundary.originalRun) && isDeepStrictEqual(boundary.originalRun, boundary.attachedRun) &&
    observed.rows === 1 && matches(delivered, observed.bytes, observed.sha256) &&
    matches(physical, observed.physical_bytes, observed.physical_sha256) &&
    observed.first_close === true && Array.isArray(successful) && successful.length === 2 &&
    successful.every(read => read.core_turns === 0) && hash?.transferOffset === 16384,
  'Missing original Python Saved continuation evidence');
  const attempts = [hash, boundary.truncation?.refusal, ...successful].map(value => value?.attemptId);
  requireValue(attempts.every(nonempty) && new Set(attempts).size === attempts.length &&
    hash.cancellingBefore === 0 && hash.cancellingAfter === 1 &&
    hash.sameAdvance === true && hash.advanceDone === true && hash.termination === 'StopAsyncIteration' &&
    hash.rowsYielded === 0 && hash.delivery === 'not_found' && hash.scopeRetired === true &&
    hash.carrierReleased === true && hash.originalStatus === 'succeeded',
  'Python Saved cancellation contradicts original stop, delivery or cleanup evidence');
  verifyPythonSavedTruncation(boundary, successful, observed);
  const configuration = verifyPythonMissingConfiguration(boundary, [{s: expected}]);
  verifyPythonChangedPayload(boundary, [{s: expected}], physical, observed.physical_sha256, attempts);
  return [
    {case: 'cancel-or-budget', additionalWorkStopped: true, cleanupPossible: true, overwrittenAsSuccess: false},
    {case: 'chunk-interrupted', incompleteRejected: true, resourcesAccounted: true},
    configuration,
    {case: 'used-row-tamper', outcome: 'rejected'},
  ];
}

function verifyPythonChangedPayload(boundary: SavedBoundary, expected: unknown, physical: string,
  originalSha256: unknown, attempts: readonly unknown[]) {
  const change = boundary.changedPayload;
  const {selected, damaged, observed, restored} = change ?? {};
  const offset = physical.indexOf('x');
  const changed = physical.slice(0, offset) + 'y' + physical.slice(offset + 1);
  const damagedSha256 = createHash('sha256').update(changed).digest('hex');
  requireValue(change && typeof selected?.name === 'string' && /^payload-[a-f0-9]{64}$/u.test(selected.name) &&
    [selected.device, selected.inode].every(id => typeof id === 'string' && /^(?:0|[1-9][0-9]{0,19})$/u.test(id)) &&
    selected.bytes === physical.length && selected.sha256 === originalSha256 && change.offset === offset &&
    isDeepStrictEqual(damaged, {...selected, sha256: damagedSha256}) && isDeepStrictEqual(observed, damaged) &&
    isDeepStrictEqual(restored, selected), 'Python Saved changed payload differs from the selected original or restoration');
  requireValue(change.code === 'ClientTransportUnknown' &&
    isDeepStrictEqual(change.digestErrors, ['Saved Local payload content differs from its recorded digest']) &&
    change.rowsYielded === 0 && isDeepStrictEqual(change.delivery, {kind: 'not_found'}) &&
    nonempty(change.attemptId) && !attempts.includes(change.attemptId) && change.originalStatus === 'succeeded' &&
    change.payloadClosed === true && change.firstClose === true,
  'Missing original Python Saved changed-payload refusal, delivery or physical close');
  requireValue(isDeepStrictEqual(change.savedRun, boundary.originalRun) && isDeepStrictEqual(change.rows, expected) &&
    change.savedClose === true, 'Missing original Python Saved read after payload restoration');
}

function verifyPythonSavedTruncation(boundary: SavedBoundary, successful: readonly SavedRead[], observed: SavedObservation) {
  const {refusal, offer, closed, delivery, deliveryAfterReadback} = boundary.truncation ?? {};
  const stopped = delivery?.attempt;
  const record = delivery?.record;
  const run = boundary.originalRun.runDefinitionCid;
  const children = ['response', 'file', 'chunk', 'input', 'output', 'operation', 'stream', 'saved'];
  requireValue(refusal?.code === 'IncompleteResultStream' && refusal.rows === 0 &&
    offer?.sourceBytes === 16384 && offer.sourceEof === false &&
    integer(offer.prefixBytes) && offer.prefixBytes <= offer.sourceBytes && integer(offer.output) && offer.output > 0 &&
    children.every(child => closed?.[child] === true),
  'Missing original Python Saved incomplete-stream refusal or physical close');
  requireValue(delivery?.kind === 'found' && stopped && nonempty(stopped.delivery_attempt_cid) &&
    stopped.attempt_id === refusal.attemptId && stopped.run_definition_cid === run &&
    stopped.result_name === boundary.protocol.resultName && record && record.delivery_attempt_cid === stopped.delivery_attempt_cid &&
    record.state === 'streaming' && record.sequence === 0 && record.confirmed_byte_count === 0 && record.exposure === 'exact' &&
    Array.isArray(record.cleanup_owner_cids) && record.cleanup_owner_cids.length === 0 &&
    delivery.hostReleaseReceipt === null && isDeepStrictEqual(delivery, deliveryAfterReadback),
  'Python Saved incomplete-stream evidence contradicts the original unconfirmed attempt');
  requireValue(successful.every(({attemptId, delivery: readback}) => {
    const attempt = readback?.attempt;
    const receipt = readback?.hostReleaseReceipt;
    return readback?.kind === 'found' && readback.record?.state === 'succeeded' && attempt && attempt.attempt_id === attemptId &&
      attempt.delivery_attempt_cid !== stopped.delivery_attempt_cid && nonempty(stopped.result_artifact_cid) &&
      attempt.result_artifact_cid === stopped.result_artifact_cid && receipt && receipt.result_artifact_cid === stopped.result_artifact_cid &&
      attempt.run_definition_cid === run && receipt.run_definition_cid === run &&
      receipt.delivered_byte_count === observed.bytes && receipt.delivered_sha256 === observed.sha256;
  }), 'Python Saved incomplete-stream readback must use distinct attempts on the same original');
}

function verifyPythonMissingConfiguration(boundary: SavedBoundary, expected: unknown) {
  const {configuration} = boundary;
  const original = 'source/account.json';
  const {before, missing, refused, restored, calls} = configuration ?? {};
  const chain = [['LocalProductCleanupPending', null], ['LocalInstallationCleanupPending', null],
    ['LocalOriginalAcquisitionError', null], ['FileNotFoundError', 2]];
  const ports = ['bootstrapReservation', 'bootstrapProduction', 'hostBinding', 'submissionAuthority',
    'issueEpoch', 'readGrantPreparation', 'keyGeneration'];
  requireValue(configuration?.path === original && configuration.code === 'LocalClientInitializationCleanupPending' &&
    isDeepStrictEqual(configuration.originalChain, chain) && configuration.failedReopenClose === true &&
    isDeepStrictEqual(calls, Object.fromEntries(ports.map(name => [name, 0]))),
  'Missing original Python configuration refusal, no new authority or physical close');
  const inventory = (value: unknown): value is Inventory => Boolean(value && typeof value === 'object' && !Array.isArray(value) &&
    Object.entries(value as Inventory).every(([name, entry]) => {
      if (name.split('/').some(component => !component || component === '.' || component === '..') || name.includes('\\')) return false;
      return [entry?.device, entry?.inode].every(id => typeof id === 'string' && /^(?:0|[1-9][0-9]{0,19})$/u.test(id)) &&
        integer(entry.mode) && entry.mode <= 0o777 && (Object.keys(entry).length === 3 ||
          Object.keys(entry).length === 5 && integer(entry.bytes) && digest(entry.sha256));
    }));
  requireValue(inventory(before) && [original, 'state/account.json', 'state/client.sqlite3'].every(name =>
    digest(before[name]?.sha256)) && isDeepStrictEqual(missing,
    Object.fromEntries(Object.entries(before).filter(([name]) => name !== original))) &&
    isDeepStrictEqual(refused, missing) && isDeepStrictEqual(restored, before),
  'Python configuration refusal changed the original installation');
  requireValue(isDeepStrictEqual(configuration.savedRun, boundary.originalRun) &&
    isDeepStrictEqual(configuration.rows, expected) && configuration.savedClose === true,
  'Missing original Python Saved read after configuration restoration');
  return {case: 'configuration-missing', outcome: 'rejected', regrants: calls?.readGrantPreparation, rekeys: calls?.keyGeneration};
}

export function verifyPythonReopenBoundary(input: unknown, operation: string) {
  const row = input as ReopenBoundary;
  const roles = ['client_runs', 'client_submitted_intents', 'client_run_reference_index'] as const;
  const snapshot = (value: unknown): value is Record<typeof roles[number], StoredRecord[]> =>
    Boolean(value) && Object.keys(value as object).length === roles.length && roles.every(role => {
      const rows = (value as Record<string, unknown>)[role] as readonly StoredRecord[] | undefined;
      return Array.isArray(rows) && rows.length <= 2 && new Set(rows.map(record => record?.key)).size === rows.length &&
        rows.every(record => record && typeof record.key === 'string' && record.key.startsWith(`namespace:${role.length}:${role}:`) &&
          typeof record.generation === 'string' && /^(?:0|[1-9][0-9]{0,18})$/u.test(record.generation) && digest(record.sha256));
    });
  const store = (input: unknown) => {
    const value = input as FileIdentity | undefined;
    return value && [value.device, value.inode].every(id =>
      typeof id === 'string' && /^(?:0|[1-9][0-9]{0,19})$/u.test(id));
  };
  const {before, after} = row;
  requireValue(operation === 'cold-existing' && integer(row.seedPid) && row.seedPid > 0 &&
    integer(row.reopenedPid) && row.reopenedPid > 0 && row.seedPid !== row.reopenedPid &&
    row.seedClosed === true && row.reopenedClosed === true && pythonRunReference(row.originalRun) && pythonRunReference(row.reopenedRun) &&
    store(row.beforeStore) && store(row.afterStore) && snapshot(before) && snapshot(after) &&
    roles.every(role => before[role].length === 1),
  'Missing original closed-process SQLite evidence for Saved');
  const beforeRun = before.client_runs[0]!.key;
  const locator = [row.originalRun.namespaceId, row.originalRun.authorityScopeCid, row.originalRun.runDefinitionCid].join('\0');
  requireValue(before.client_run_reference_index[0]!.key.endsWith(':' + createHash('sha256').update(locator).digest('hex')) &&
    row.newRuns === after.client_runs.filter(record => record.key !== beforeRun).length &&
    row.sameRun === (isDeepStrictEqual(row.originalRun, row.reopenedRun) && isDeepStrictEqual(row.before, row.after) &&
      isDeepStrictEqual(row.beforeStore, row.afterStore)),
  'Saved boundary contradicts its original Run and durable record observations');
}
