import {createHash} from 'node:crypto';
import {isDeepStrictEqual} from 'node:util';
import type {RunReference} from './operation-performance-python-boundaries.mjs';
import {deliveryPopulation} from './operation-performance-python-sqlite-work.mjs';
import {digest, evidenceHash, integer, outcome} from './operation-performance-sample-summary.mjs';

type Store = {device?: unknown; inode?: unknown};
type PhysicalRow = {key: string; generation?: unknown; sha256?: unknown};
type RunLineage = {reference: RunReference; run: PhysicalRow; locator: PhysicalRow; submission: PhysicalRow};
type RunInventory = {status?: unknown; reason?: unknown; store?: Store; lineage?: RunLineage[]};
type Custody = 'artifactCid' | 'manifestCid';
type Attempt = Partial<Record<Custody | 'attemptCid' | 'recordCid' | 'receiptCid' | 'grantCid' | 'egressAdmissionCid', string>> &
  {custodySha256?: unknown};
type Carrier = Partial<Record<Custody | 'indexCid' | 'runReceiptCid' | 'bindingCid' | 'materialCid', string>> &
  Store & {physicalBytes?: unknown; physicalSha256?: unknown; sealedRecordSha256?: unknown};
type DeliveryInventory = {status?: unknown; reason?: unknown; store?: Store; original?: unknown; attempts?: Attempt[];
  counts: ReturnType<typeof deliveryPopulation>; carrier?: Carrier};
export type ColdRunInventory = RunInventory & {
  acknowledgements?: (Pick<DeliveryInventory, 'attempts' | 'carrier'> & {reference: RunReference})[];
};
type Report = {observations: readonly {originalRun: RunReference}[];
  warmRunInventory?: RunInventory; warmDeliveryInventory?: DeliveryInventory};
type Provenance = {status: string};
type Series = {samples: readonly {originalRun: RunReference; iteration: number; completed?: boolean; verified?: boolean}[]};
type RunControl = {warmStart?: {originalRunsBefore?: unknown} | undefined};
type RunHistoryAssessment = ReturnType<typeof outcome<{
  reason?: unknown; closedRuns?: number; inventorySha256?: string; unmatched?: number[];
  positions?: {iteration: number; issuedBefore: number; sqliteControlPresentAtPosition: boolean}[];
}>>;
type DeliveryControl = {replayPopulation?: {after?: unknown} | undefined};

const decimal = (value: unknown) => typeof value === 'string' && /^(?:0|[1-9][0-9]{0,19})$/u.test(value);

export function assessPythonWarmRunHistory(report: Report, series: Series, sqlite: RunControl | undefined,
  provenance: readonly Provenance[]): RunHistoryAssessment {
  const inventory = report.warmRunInventory;
  if (inventory?.status === 'invalid') return outcome(['invalid closed SQLite Run inventory'], [], {reason: inventory.reason});
  if (inventory?.status !== 'observed') return outcome([], ['closed original SQLite Run and locator inventory']);
  if (provenance.some(receipt => receipt.status !== 'passed') ||
      !series.samples.length || series.samples.some(sample => sample.completed !== true || sample.verified !== true)) {
    return outcome([], ['verified public Run sequence for closed SQLite inventory']);
  }
  const seed = report.observations[0]?.originalRun;
  if (!seed) return outcome([], ['verified seed Run for closed SQLite inventory']);
  const observed = assessPythonClosedRunInventory(inventory, [seed, ...series.samples.map(sample => sample.originalRun)]);
  if (observed.status !== 'passed') return observed;
  const positions = series.samples.map(({iteration}, index) => ({
    iteration, issuedBefore: index + 1, sqliteControlPresentAtPosition: index === 0 && sqlite?.warmStart?.originalRunsBefore === 1,
  }));
  const unmatched = positions.filter(row => !row.sqliteControlPresentAtPosition).map(row => row.iteration);
  return outcome([], unmatched.length ? ['SQLite controls for remaining public Run-history positions'] : [], {
    closedRuns: observed.closedRuns, positions, unmatched, inventorySha256: observed.inventorySha256,
  });
}

export function assessPythonClosedRunInventory(inventory: RunInventory | undefined, refs: readonly RunReference[]):
  ReturnType<typeof outcome<{closedRuns?: number; inventorySha256?: string}>> {
  if (inventory?.status !== 'observed') return outcome([], ['closed original SQLite Run and locator inventory']);
  const {lineage, store} = inventory;
  if (lineage === undefined) return outcome([], ['closed original SQLite Run, locator and submitted intent association']);
  const originals = new Map(refs.map(ref => [ref.runDefinitionCid, ref]));
  const keys = new Set<string>();
  const validRow = (row: PhysicalRow | undefined, expected: RegExp) =>
    row && typeof row.key === 'string' && expected.test(row.key) && decimal(row.generation) && digest(row.sha256);
  const matchesLineage = (entry: RunLineage) => {
    const ref = originals.get(entry?.reference?.runDefinitionCid);
    if (!ref || !isDeepStrictEqual(entry.reference, ref) ||
        !validRow(entry.run, /^namespace:11:client_runs:sha256:[a-f0-9]{64}$/u) ||
        !validRow(entry.locator, /^namespace:26:client_run_reference_index:[a-f0-9]{64}$/u) ||
        !validRow(entry.submission, /^namespace:24:client_submitted_intents:sha256:[a-f0-9]{64}$/u) ||
        entry.locator.generation !== '0') return false;
    const locator = createHash('sha256').update(
      [ref.namespaceId, ref.authorityScopeCid, ref.runDefinitionCid].join('\0')).digest('hex');
    if (entry.locator.key !== 'namespace:26:client_run_reference_index:' + locator) return false;
    for (const row of [entry.run, entry.locator, entry.submission]) {
      if (keys.has(row.key)) return false;
      keys.add(row.key);
    }
    originals.delete(ref.runDefinitionCid);
    return true;
  };
  if (!decimal(store?.device) || !decimal(store?.inode) ||
      !Array.isArray(lineage) || lineage.length !== refs.length || originals.size !== refs.length ||
      !lineage.every(matchesLineage)) {
    return outcome(['closed SQLite inventory differs from the original public Run sequence'], []);
  }
  return outcome([], [], {closedRuns: refs.length, inventorySha256: evidenceHash(inventory)});
}

export function assessPythonRetainedDelivery(inventory: DeliveryInventory | undefined, count: number,
  expectedSealedRows?: readonly unknown[]) {
  if (!inventory) return outcome([], ['closed original SQLite delivery inventory']);
  if (!isDeepStrictEqual(inventory.counts, deliveryPopulation(count))) {
    return outcome(['closed SQLite delivery inventory differs from the original public Result sequence'], []);
  }
  const attempts = inventory.attempts;
  const roles = ['attemptCid', 'recordCid', 'receiptCid', 'grantCid', 'egressAdmissionCid', 'artifactCid', 'manifestCid'] as const;
  const cid = (value: string | undefined) => /^sha256:[a-f0-9]{64}$/u.test(value ?? '');
  if (!Array.isArray(attempts) || attempts.length !== inventory.counts.terminalHeads ||
      !attempts.every(attempt => roles.every(role => cid(attempt?.[role])) && digest(attempt.custodySha256)) ||
      roles.slice(0, 5).some(role => new Set(attempts.map(attempt => attempt[role])).size !== attempts.length) ||
      roles.slice(5).some(role => new Set(attempts.map(attempt => attempt[role])).size !== 1)) {
    return outcome(['closed SQLite delivery custody differs from one published Result and distinct original attempts'], []);
  }
  const carrier = inventory.carrier;
  if (carrier === undefined) return outcome([], ['sealed carrier of the original committed named Result']);
  if (!carrier || !(['indexCid', 'runReceiptCid', 'bindingCid', 'materialCid'] as const).every(role => cid(carrier[role])) ||
      !integer(carrier.physicalBytes) || carrier.physicalBytes <= 0 ||
      !digest(carrier.physicalSha256) || !digest(carrier.sealedRecordSha256) ||
      !decimal(carrier.device) || !decimal(carrier.inode) ||
      attempts.some(attempt => attempt.manifestCid !== carrier.manifestCid || attempt.artifactCid !== carrier.artifactCid)) {
    return outcome(['sealed carrier differs from the public original named Result'], []);
  }
  if (expectedSealedRows !== undefined &&
      (carrier.physicalBytes !== Buffer.byteLength(JSON.stringify(expectedSealedRows)) ||
        carrier.physicalSha256 !== evidenceHash(expectedSealedRows))) {
    return outcome(['sealed carrier bytes differ from the independent cold Result fixture'], []);
  }
  return outcome([], []);
}

export function assessPythonWarmDeliveryPopulation(report: Report, series: Series, sqlite: DeliveryControl | undefined,
  provenance: readonly Provenance[]) {
  const inventory = report.warmDeliveryInventory;
  if (inventory?.status === 'invalid') return outcome(['invalid closed SQLite original delivery custody'], [],
    {reason: inventory.reason});
  if (inventory?.status !== 'observed') return outcome([], ['closed original SQLite delivery inventory']);
  if (provenance.some(receipt => receipt.status !== 'passed') ||
      !series.samples.length || series.samples.some(sample => sample.completed !== true || sample.verified !== true)) {
    return outcome([], ['verified public Result sequence for closed SQLite delivery inventory']);
  }
  const seed = report.observations[0]?.originalRun;
  if (!decimal(inventory.store?.device) || !decimal(inventory.store?.inode) ||
      !seed || !isDeepStrictEqual(inventory.original, seed)) {
    return outcome(['closed SQLite delivery inventory differs from the original public Result sequence'], []);
  }
  const retained = assessPythonRetainedDelivery(inventory, series.samples.length + 1);
  if (retained.status !== 'passed') return retained;
  const matching = isDeepStrictEqual(inventory.counts, sqlite?.replayPopulation?.after);
  return outcome([], matching ? [] : ['SQLite control for the same warm Result delivery population'],
    {counts: inventory.counts, carrier: inventory.carrier, inventorySha256: evidenceHash(inventory)});
}
