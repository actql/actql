import {isDeepStrictEqual} from 'node:util';
import {validRunRefShape} from '../packages/client-wire/client-host.generated.js';
import {digest, evidenceHash, integer, outcome, priorityTransitionTarget, requireValue}
  from './operation-performance-sample-summary.mjs';
import {assessBoundarySet, boundaryExpectations} from './operation-performance-boundaries.mjs';
import {assessLatencyTarget} from './operation-performance-latency.mjs';
import {assessFunctionOperations, assessHistory, assessStructure} from './operation-performance-work.mjs';
import type {FunctionalRow} from './operation-performance-work.mjs';

type SourceBinding = {cohortSha256: string; environmentSha256: string; historyProtocolSha256: string};
type TimingSeries = Parameters<typeof assessLatencyTarget>[0];
type TimingSample = TimingSeries['samples'][number];
type OperationIdentity = {
  publicOperationId?: string;
  runRefSha256?: string;
  resultRefSha256?: string;
  querySha256?: string;
  expectedSha256?: string;
  actualSha256?: string;
};
type WarmSample = TimingSample & OperationIdentity;
type FirstQuery = Partial<TimingSample> & OperationIdentity;
type QueryFixture = {querySha256: string; expectedSha256: string};
type OriginalResult = {runRefSha256: string; resultRefSha256: string; expectedSha256: string};
type RetainedResult = {runRef?: unknown; resultRef?: {run?: unknown; resultName?: unknown}; expected?: unknown};
type HostTiming = {openStartNs?: number; openedNs?: number; closeStartNs?: number; closedNs?: number};
type TemporaryHoldings = {
  beforeBytes?: number; afterBytes?: number; peakBytes?: number; capacityBytes?: number;
  beforeObservedNs?: number; afterObservedNs?: number; scope?: string;
  pid?: number; hostId?: string; stateId?: string;
};
type PayloadRead = Pick<OperationIdentity, 'publicOperationId' | 'runRefSha256' | 'resultRefSha256'> & {
  unrelatedRunRows?: number; unrelatedEffectRows?: number;
};
type Population = {
  complete?: boolean; overflow?: boolean; readCoverage?: string;
  operations?: readonly PayloadRead[]; temporaryRetained?: TemporaryHoldings;
};
type PrioritySeries = Omit<TimingSeries, 'samples'> & SourceBinding & {
  samples: readonly WarmSample[];
  firstQuery?: FirstQuery;
  publicWorkload?: {kind: string; fixtures?: readonly QueryFixture[]; originals?: readonly OriginalResult[]};
  population?: Population;
};
type FunctionObservation = FunctionalRow & {fixtureSha256?: string};
type StructureOperation = NonNullable<Parameters<typeof assessStructure>[0]['operations']>[number];
type HistoryObservation = Parameters<typeof assessHistory>[0][number];
type BoundaryObservation = Parameters<typeof assessBoundarySet>[0][number];
type EvidenceRow = FunctionObservation | StructureOperation | HistoryObservation | BoundaryObservation;
type Section<Row> = SourceBinding & {rows?: readonly Row[]};
type CollectedOperation = {
  publicOperationId?: string; completed?: boolean; runRefSha256?: string;
  traceId?: string; spanId?: string; runDefinitionCid?: string;
  observationSequence?: number; rowObservationSequences?: readonly number[];
};
type ObservedRecord = {
  sequence: number; traceId?: string; spanId?: string; runDefinitionCid?: string;
  owner?: unknown; kind?: string; coverage?: string; selection?: unknown;
  returned?: number; unrelated?: number;
};
type Observation = SourceBinding & {
  scope?: string; status?: string;
  operations?: readonly CollectedOperation[]; records?: readonly ObservedRecord[];
};
type PhysicalRow = {key: string; generation: string; sha256: string};
type AttemptIdentity = {attemptCid: string; manifestCid: string; artifactCid: string; custodySha256: string};
type DurableOriginal = Required<Pick<OperationIdentity, 'runRefSha256' | 'resultRefSha256' | 'expectedSha256'>> & {
  publicOperationIds: readonly string[];
  lineage: Record<'run' | 'locator' | 'submission', PhysicalRow>;
  attempts: readonly AttemptIdentity[];
  carrier: {manifestCid: string; artifactCid: string; materialCid: string; physicalSha256: string; physicalBytes: number};
};
type DurableOriginals = SourceBinding & {sourceSha: string; childSha256: string; pid: number; hostId: string; stateId: string} & (
  {status: 'observed'; store: {device: string; inode: string}; originals: readonly DurableOriginal[]} |
  {status: 'invalid' | 'missing'; reason: string}
);
type PriorityReport = SourceBinding & {
  sourceSha: string;
  executionPath?: string;
  installedPayloadsUnchanged?: boolean;
  packageFailure?: unknown;
  firstFailure?: unknown;
  firstQuery?: FirstQuery;
  cleanup?: {failure?: unknown; closed?: boolean};
  durableOriginals?: DurableOriginals;
  historyProtocol?: {rowObservations?: {scope?: string}; resourceObservations?: {scope?: string}};
  managedRunObservations?: Observation;
  selectedRowObservations?: Observation;
  priorityTiming?: HostTiming;
  savedOriginals?: readonly RetainedResult[];
  priorityConditions?: {startedHost?: boolean; noCompetingLargeBuild?: boolean; guaranteesUnchanged?: boolean; boundedTemporaryGrowth?: boolean};
  latency?: readonly PrioritySeries[];
  functional?: Section<FunctionObservation>;
  structure?: SourceBinding & {operations?: readonly StructureOperation[]};
  history?: Section<HistoryObservation>;
  boundaries?: Section<BoundaryObservation>;
  prioritySafety?: Section<BoundaryObservation>;
};
type Platform = 'node' | 'python';
type SelectedSeries = {value: PrioritySeries; report: PriorityReport};
type CollectorResult = 'success' | 'failure' | 'cancelled' | 'skipped';
type CollectorAttempt = {runId: string; runAttempt: string; eventHeadSha: string; jobs: Record<Platform, CollectorResult>};
type PriorityInput = {sourceSha: string; collectorAttempt?: CollectorAttempt;
  platforms?: Partial<Record<Platform, readonly PriorityReport[]>>};
type EvidenceCheck = {status: string; failures: readonly string[]; missing: readonly string[]};
type PlatformGate = EvidenceCheck & {cohortSha256: string; checks: Record<string, EvidenceCheck>};

const priorityOperations: readonly string[] = Object.freeze(['warm-select', 'warm-result']);
const priorityBoundaries = Object.freeze({
  ...Object.fromEntries((['deny-before-operation', 'target-before-dispatch', 'commit-unknown',
    'send-reply-lost', 'reopen-cache-miss', 'cancel-or-budget'] as const).map(name => [name, boundaryExpectations[name]])),
  'no-preapproval-write': Object.freeze({writesBeforeApproval: 0, explicitSignedApproval: true,
    previewTargetMatched: true}),
});

function assessPriorityTiming(report: PriorityReport) {
  // Verify chronology in this process only. This cannot attest runner load.
  const window = report.priorityTiming;
  const series = priorityOperations.flatMap(name => (report.latency ?? []).filter(value => value.operation === name));
  const first = report.firstQuery;
  const rows = [first, ...series.flatMap(value => value.samples ?? [])] as (FirstQuery | WarmSample)[];
  if (!window || !first || rows.some(row => !row?.publicTiming) ||
      !(['openStartNs', 'openedNs', 'closeStartNs', 'closedNs'] as const).every(key => window[key] !== undefined)) {
    return outcome([], ['monotonic priority Host and operation timing']);
  }
  const {openStartNs, openedNs, closeStartNs, closedNs} = window as Required<HostTiming>;
  if (![openStartNs, openedNs, closeStartNs, closedNs].every(integer) || openStartNs > openedNs ||
      openedNs > closeStartNs || closeStartNs > closedNs ||
      series.some(value => value.firstQuery && !isDeepStrictEqual(value.firstQuery.publicTiming, first.publicTiming))) {
    return outcome(['priority Host and first-query timing are inconsistent'], []);
  }
  let previous = openedNs;
  for (const row of rows) {
    const {kind, startNs, observedNs, endNs} = row.publicTiming!;
    if (kind !== 'public-result' || ![startNs, observedNs, endNs].every(integer) ||
        observedNs! < startNs! || observedNs! > endNs! || startNs! < previous || endNs! < startNs! || endNs! > closeStartNs ||
        endNs! - startNs! !== row.wallNs || !(['pid', 'hostId', 'stateId'] as const).every(key => row[key] === first[key])) {
      return outcome(['priority operations overlap, leave their original Host, or disagree with wall time'], []);
    }
    previous = endNs!;
  }
  return outcome([], []);
}

function assessPriorityWorkload(series: PrioritySeries) {
  const failures = [], missing = [], workload = series.publicWorkload;
  if (!workload) return outcome([], ['actual varied public workload and original Run/Result metadata']);
  if (series.fixtureSha256 !== evidenceHash(workload)) failures.push('public workload differs from fixed fixture identity');
  const fresh = series.operation === 'warm-select';
  if (workload.kind !== (fresh ? 'new-durable-run-result-rows' : 'saved-original-result-rows')) {
    failures.push('public completion is not the selected durable operation');
  }
  const fixtures = new Map<string, string>(), originals = new Map<string, OriginalResult>();
  for (const fixture of workload.fixtures ?? []) {
    requireValue(digest(fixture.querySha256) && digest(fixture.expectedSha256) &&
      !fixtures.has(fixture.querySha256), 'Unique independent query fixture identities required');
    fixtures.set(fixture.querySha256, fixture.expectedSha256);
  }
  for (const original of workload.originals ?? []) {
    requireValue(digest(original.runRefSha256) && digest(original.resultRefSha256) &&
      digest(original.expectedSha256) && !originals.has(original.resultRefSha256), 'Unique original Result identities required');
    originals.set(original.resultRefSha256, original);
  }
  const operations = new Set<string>(), runs = new Set<string>(), results = new Set<string>(), queries = new Set<string>(), outputs = new Set<string>();
  for (const row of series.samples) {
    if (!(['pid', 'hostId', 'stateId'] as const).every(key => row[key] === series.samples[0]![key])) {
      failures.push('warm public samples changed Host/process/state');
    }
    if (typeof row.publicOperationId !== 'string' || !row.publicOperationId) missing.push('actual public operation identity');
    else {
      if (operations.has(row.publicOperationId)) failures.push('public operation sample repeated');
      operations.add(row.publicOperationId);
    }
    if (![row.runRefSha256, row.resultRefSha256, row.expectedSha256, row.actualSha256].every(digest)) {
      missing.push('actual original Run/Result and materialized-row oracle identities'); continue;
    }
    if (row.actualSha256 !== row.expectedSha256) failures.push('materialized rows differ from independent oracle');
    if (fresh) {
      if (!digest(row.querySha256)) missing.push('actual new-query fixture identity');
      else {
        if (fixtures.get(row.querySha256!) !== row.expectedSha256) failures.push('new query differs from fixed independent fixtures');
        queries.add(row.querySha256!);
      }
      if (runs.has(row.runRefSha256!) || results.has(row.resultRefSha256!)) failures.push('new query reused a prior Run or Result');
    } else {
      const original = originals.get(row.resultRefSha256!);
      if (!original || original.runRefSha256 !== row.runRefSha256 || original.expectedSha256 !== row.expectedSha256) {
        failures.push('saved read differs from original Run/Result');
      }
    }
    runs.add(row.runRefSha256!); results.add(row.resultRefSha256!); outputs.add(row.expectedSha256!);
  }
  if ((fresh ? queries : results).size < 2 || outputs.size < 2) missing.push('varied small query/results, not one repeated fixed value');
  const first = series.firstQuery;
  if (!first) missing.push('separate actual first-query observation');
  else {
    requireValue(integer(first.wallNs) && integer(first.cpuUserUs) && integer(first.cpuSystemUs), 'Invalid first-query timing');
    if (typeof first.cpuScope !== 'string' || !first.cpuScope) missing.push('actual first-query CPU scope');
    if (first.completed !== true || first.verified !== true) failures.push('first public query failed');
    if (typeof first.publicOperationId !== 'string' || !first.publicOperationId ||
        ![first.runRefSha256, first.resultRefSha256, first.expectedSha256, first.actualSha256].every(digest)) {
      missing.push('first-query operation, original Run/Result and oracle identity');
    } else {
      if (operations.has(first.publicOperationId)) failures.push('first query blended into warm distribution');
      if (first.expectedSha256 !== first.actualSha256) failures.push('first-query materialized rows differ');
      if (fresh && (runs.has(first.runRefSha256!) || results.has(first.resultRefSha256!))) {
        failures.push('new warm query reused first-query Run or Result');
      }
    }
    const sample = series.samples[0];
    if (!sample || !(['pid', 'hostId', 'stateId'] as const).every(key => first[key] === sample[key])) {
      failures.push('first query belongs to another Host/process/state');
    }
  }
  return outcome(failures, missing, {firstQueryMs: first ? first.wallNs! / 1e6 : null,
    distinctQueries: queries.size, distinctResults: results.size, publicOperations: operations.size});
}

function assessPriorityPopulation(series: PrioritySeries, report: PriorityReport) {
  const failures = [], missing = [], population = series.population;
  if (!population) return outcome([], ['actual measured population scan and temporary-usage observations']);
  if (population.complete !== true || population.overflow !== false) missing.push('complete non-overflow population observations');
  const samples = series.samples, operations = population.operations;
  if (population.readCoverage !== 'all-run-effect-payload-reads') missing.push('complete Run and Effect payload read coverage');
  if (!Array.isArray(operations)) missing.push('observed public operation population');
  else {
    if (operations.length < samples.length) missing.push('read observations for each timed public operation');
    if (operations.some((row: PayloadRead, index) => {
      const sample = samples[index];
      return !row || !sample || row.publicOperationId !== sample.publicOperationId ||
        row.runRefSha256 !== sample.runRefSha256 || row.resultRefSha256 !== sample.resultRefSha256;
    })) failures.push('work observations differ from the timed public population');
    for (const key of ['unrelatedRunRows', 'unrelatedEffectRows'] as const) {
      if (operations.some((row: PayloadRead) => !integer(row?.[key]))) missing.push(key);
      if (operations.some((row: PayloadRead) => integer(row?.[key]) && row[key]! > 0)) failures.push(`${key} is not zero`);
    }
  }
  // Observe quiescent temporary holdings after initial/shared preparation.
  // Genuine Host/shared holdings and durable history are outside this count;
  // neither a configured cap nor RSS can excuse retained temporary growth.
  const temporary = population.temporaryRetained;
  const first = samples[0], last = samples.at(-1);
  const previous = series.operation === 'warm-result' ?
    report.latency!.find(value => value.operation === 'warm-select')?.samples?.at(-1) : undefined;
  const following = series.operation === 'warm-select' ?
    report.latency!.find(value => value.operation === 'warm-result')?.samples?.[0] : undefined;
  const previousEnd = (previous ?? report.firstQuery)?.publicTiming?.endNs;
  const followingStart = following?.publicTiming?.startNs ?? report.priorityTiming?.closeStartNs;
  if (temporary?.scope !== 'host-temporary-holdings' || !integer(temporary.beforeObservedNs) ||
      !integer(temporary.afterObservedNs) || !integer(previousEnd) || !integer(followingStart) ||
      !first?.publicTiming || !last?.publicTiming) {
    missing.push('same-Host temporary observation window enclosing the timed population');
  } else if (temporary.pid !== first.pid || temporary.hostId !== first.hostId || temporary.stateId !== first.stateId ||
      temporary.beforeObservedNs < previousEnd || temporary.beforeObservedNs > first.publicTiming.startNs! ||
      temporary.afterObservedNs < last.publicTiming.endNs! || temporary.afterObservedNs > followingStart) {
    failures.push('temporary observation window differs from the timed public population');
  }
  if (!temporary || !(['beforeBytes', 'afterBytes', 'peakBytes', 'capacityBytes'] as const).every(key => integer(temporary[key]))) {
    missing.push('actual temporary holdings and existing configured capacity');
  }
  else if (temporary.peakBytes! < Math.max(temporary.beforeBytes!, temporary.afterBytes!) ||
      temporary.peakBytes! > temporary.capacityBytes!) failures.push('temporary holdings exceed their observed fixed bound');
  if (integer(temporary?.beforeBytes) && integer(temporary?.afterBytes) && temporary.afterBytes > temporary.beforeBytes) {
    failures.push('temporary holdings grew after quiescent population completion');
  }
  return outcome(failures, missing);
}

function priorityResultIdentity({runRefSha256, resultRefSha256, expectedSha256}: OperationIdentity) {
  return {runRefSha256, resultRefSha256, expectedSha256};
}

function assessPriorityOriginalResults(platform: Platform, fresh: SelectedSeries, saved: SelectedSeries) {
  if (fresh.report !== saved.report) return outcome(['fresh and Saved operations require one retained Host report'], []);
  const {savedOriginals} = fresh.report;
  const freshRows = fresh.value.samples.filter(row => row.completed === true && row.verified === true).slice(0, 3);
  const declared = saved.value.publicWorkload?.originals;
  if (!Array.isArray(savedOriginals) || !Array.isArray(declared) || freshRows.length !== 3) {
    return outcome([], ['original retained Run and Result references for the first three successful fresh operations']);
  }
  const expected = freshRows.map(priorityResultIdentity);
  if (expected.some(row => !Object.values(row).every(digest))) {
    return outcome([], ['original fresh Run/Result and row identities']);
  }
  const resultName = platform === 'node' ? 'main' : 'answer';
  if (savedOriginals.some((original: RetainedResult) => !validRunRefShape(original?.runRef) ||
      original.resultRef?.resultName !== resultName || !isDeepStrictEqual(original.runRef, original.resultRef.run) ||
      !Array.isArray(original.expected))) {
    return outcome(['invalid original retained Run, named Result or row oracle'], []);
  }
  const originals = savedOriginals.map(({runRef, resultRef, expected}: RetainedResult) => ({
    runRefSha256: evidenceHash(runRef), resultRefSha256: evidenceHash(resultRef), expectedSha256: evidenceHash(expected),
  }));
  if (!isDeepStrictEqual(originals, expected) || !isDeepStrictEqual(declared, expected)) {
    return outcome(['Saved originals differ from the first three successful fresh Results'], []);
  }
  const failures: string[] = [];
  const freshIds = new Set(fresh.value.samples.map(row => row.publicOperationId));
  if (saved.value.samples.some(row => row.publicOperationId && freshIds.has(row.publicOperationId))) {
    failures.push('fresh and Saved timing reused one public operation identity');
  }
  if (saved.value.samples.some((row, index) => row.completed === true && row.verified === true &&
      !isDeepStrictEqual(priorityResultIdentity(row), expected[index % expected.length]))) {
    failures.push('selected Saved Results are out of order');
  }
  return outcome(failures, []);
}

const durableCid = (value: unknown) => typeof value === 'string' && /^sha256:[a-f0-9]{64}$/u.test(value);
const decimal = (value: unknown) => typeof value === 'string' && /^(?:0|[1-9][0-9]*)$/u.test(value);
const lineageKeys = {
  run: /^namespace:11:client_runs:sha256:[a-f0-9]{64}$/u,
  locator: /^namespace:26:client_run_reference_index:[a-f0-9]{64}$/u,
  submission: /^namespace:24:client_submitted_intents:sha256:[a-f0-9]{64}$/u,
};

function assessPriorityPythonDurability(report: PriorityReport) {
  const evidence = report.durableOriginals;
  const missing = ['closed original Python priority Run, submission and delivery custody'];
  const invalid = ['closed Python priority custody differs from the original timed operations'];
  if (!evidence) return outcome([], missing);
  const first = report.firstQuery;
  if (!first || report.cleanup?.closed !== true || !digest(evidence.childSha256) ||
      evidence.pid !== first.pid || evidence.hostId !== first.hostId || evidence.stateId !== first.stateId ||
      !(['sourceSha', 'cohortSha256', 'environmentSha256', 'historyProtocolSha256'] as const)
        .every(field => evidence[field] === report[field])) return outcome(invalid, []);
  if (evidence.status === 'missing') return outcome([], missing);
  if (evidence.status !== 'observed' || !decimal(evidence.store?.device) || !decimal(evidence.store?.inode) ||
      !Array.isArray(evidence.originals)) return outcome(invalid, []);

  const fresh = [first, ...(report.latency?.find(series => series.operation === 'warm-select')?.samples ?? [])];
  const saved = report.latency?.find(series => series.operation === 'warm-result')?.samples ?? [];
  const expected = new Map<string, {sample: OperationIdentity; ids: string[]}>();
  const publicIds = new Set<string>();
  const identities = ['runRefSha256', 'resultRefSha256', 'expectedSha256'] as const;
  for (const sample of fresh) {
    const {publicOperationId, resultRefSha256} = sample;
    if (typeof publicOperationId !== 'string' || publicIds.has(publicOperationId) ||
        typeof resultRefSha256 !== 'string' || !digest(resultRefSha256) ||
        expected.has(resultRefSha256) || !identities.every(key => digest(sample[key]))) return outcome(invalid, []);
    publicIds.add(publicOperationId);
    expected.set(resultRefSha256, {sample, ids: [publicOperationId]});
  }
  for (const sample of saved) {
    const {publicOperationId, resultRefSha256} = sample;
    const entry = resultRefSha256 && expected.get(resultRefSha256);
    if (!entry || typeof publicOperationId !== 'string' || publicIds.has(publicOperationId) ||
        !identities.every(key => entry.sample[key] === sample[key])) return outcome(invalid, []);
    publicIds.add(publicOperationId);
    entry.ids.push(publicOperationId);
  }
  if (evidence.originals.length !== expected.size || expected.size > 101 || saved.length > 100) return outcome(invalid, []);
  const seenRows = new Set(), seenAttempts = new Set(), seenCarriers = new Set();
  const records: readonly DurableOriginal[] = evidence.originals;
  for (const [index, {sample, ids}] of [...expected.values()].entries()) {
    const row = records[index], carrier = row?.carrier;
    if (!row || !carrier || !identities.every(key => row[key] === sample[key]) ||
        !isDeepStrictEqual(row.publicOperationIds, ids) || !Array.isArray(row.attempts) || row.attempts.length !== ids.length ||
        !durableCid(carrier?.materialCid) || !durableCid(carrier?.manifestCid) || !durableCid(carrier?.artifactCid) ||
        seenCarriers.has(carrier.materialCid) || !digest(carrier.physicalSha256) ||
        !integer(carrier.physicalBytes) || carrier.physicalBytes < 1) return outcome(invalid, []);
    seenCarriers.add(carrier.materialCid);
    for (const [role, shape] of Object.entries(lineageKeys) as [keyof typeof lineageKeys, RegExp][]) {
      const physical = row.lineage?.[role];
      if (!physical || typeof physical.key !== 'string' || !shape.test(physical.key) || seenRows.has(physical.key) ||
          !decimal(physical.generation) || (role === 'locator' && physical.generation !== '0') ||
          !digest(physical.sha256)) return outcome(invalid, []);
      seenRows.add(physical.key);
    }
    for (const attempt of row.attempts) {
      if (!durableCid(attempt?.attemptCid) || seenAttempts.has(attempt.attemptCid) || !digest(attempt.custodySha256) ||
          attempt.manifestCid !== carrier.manifestCid || attempt.artifactCid !== carrier.artifactCid) return outcome(invalid, []);
      seenAttempts.add(attempt.attemptCid);
    }
  }
  return outcome([], []);
}

// The explicit input combines untouched raw reports from both ordinary SDK
// artifacts. Missing collector fields remain incomplete: CI must not synthesize
// variation, safety or environmental observations to satisfy this selection.
// This decision only changes work prioritization, never release acceptance.
export function assessPriorityTransition(input: PriorityInput, ordinaryOriginalsVerified?: boolean) {
  requireValue(/^[a-f0-9]{40}$/u.test(input.sourceSha ?? ''), 'Fixed priority-transition source required');
  const gates: Partial<Record<Platform, PlatformGate>> = {}, failures = [], missing = [];
  const {collectorAttempt} = input;
  if (ordinaryOriginalsVerified === false) missing.push('retained ordinary producer, package and sample originals');
  if (collectorAttempt !== undefined) {
    requireValue([collectorAttempt?.runId, collectorAttempt?.runAttempt].every(
      value => typeof value === 'string' && /^[1-9][0-9]*$/u.test(value)),
    'Exact priority collector run and attempt required');
    requireValue(typeof collectorAttempt.eventHeadSha === 'string' && /^[a-f0-9]{40}$/u.test(collectorAttempt.eventHeadSha),
      'Exact priority collector event head required');
  }
  for (const platform of ['node', 'python'] as const) {
    if (collectorAttempt !== undefined) {
      const status = collectorAttempt.jobs?.[platform];
      requireValue(['success', 'failure', 'cancelled', 'skipped'].includes(status),
        'Exact ordinary priority collector job results required');
      if (status === 'skipped') missing.push(`${platform}: ordinary priority collector job was skipped`);
      else if (status !== 'success') failures.push(`${platform}: ordinary priority collector job was ${status}`);
    }
    const reports = input.platforms?.[platform];
    if (!Array.isArray(reports) || !reports.length) {missing.push(`${platform}: ordinary raw reports`); continue;}
    const series = new Map<string, SelectedSeries>(), functions: FunctionObservation[] = [],
      operations: StructureOperation[] = [], histories: HistoryObservation[] = [], boundaries: BoundaryObservation[] = [];
    let binding: PriorityReport | undefined;
    const localFailures = [], localMissing = [];
    for (const report of reports as readonly PriorityReport[]) {
      requireValue(report.sourceSha === input.sourceSha && digest(report.cohortSha256) &&
        digest(report.environmentSha256) && digest(report.historyProtocolSha256), 'Fixed ordinary platform report identity required');
      binding ??= report;
      requireValue(report.cohortSha256 === binding.cohortSha256 && report.environmentSha256 === binding.environmentSha256,
        'Mixed platform artifact cohort or environment');
      if (report.historyProtocolSha256 !== binding.historyProtocolSha256) localMissing.push('one shared controlled history protocol');
      if (report.executionPath !== `${platform}-sdk`) localMissing.push('actual ordinary public SDK execution path');
      if (report.installedPayloadsUnchanged !== true) localMissing.push('successful installed-package correspondence');
      if (report.packageFailure || report.firstFailure || report.cleanup?.failure) localFailures.push('reported public/package/cleanup failure');
      if (report.historyProtocol?.resourceObservations !== undefined || report.managedRunObservations !== undefined) {
        const observed = report.managedRunObservations;
        if (observed === undefined) localMissing.push('requested managed Run observations');
        else {
          requireValue(platform === 'node' && report.historyProtocol?.resourceObservations?.scope === 'managed-run-ledger' &&
            observed.scope === 'managed-run-ledger' &&
            (['cohortSha256', 'environmentSha256', 'historyProtocolSha256'] as const).every(key => observed[key] === report[key]),
          'Managed Run observation differs from original report binding');
          if (observed.status === 'failed') localFailures.push('requested managed Run observation failure');
          else if (observed.status !== 'passed') localMissing.push('complete requested managed Run observations');
          else {
            const samples = [report.firstQuery, ...(report.latency ?? []).flatMap(row => row.samples ?? [])].filter(Boolean) as (FirstQuery | WarmSample)[];
            const captured = observed.operations as CollectedOperation[], records = observed.records as ObservedRecord[];
            if (!Array.isArray(captured) || !Array.isArray(records) || captured.length !== samples.length ||
                records.length !== samples.length) {
              localFailures.push('managed Run observations differ from timed public operations');
            } else {
              const byOperation = new Map(captured.map(row => [row.publicOperationId, row]));
              const bySequence = new Map(records.map(row => [row.sequence, row]));
              const used = new Set();
              const matches = samples.every(sample => {
                const row = byOperation.get(sample.publicOperationId);
                if (row?.completed !== true || row.runRefSha256 !== sample.runRefSha256 ||
                    !integer(row.observationSequence) || used.has(row.observationSequence)) return false;
                const record = bySequence.get(row.observationSequence);
                if (!record || record.traceId !== row.traceId || record.spanId !== row.spanId ||
                    record.runDefinitionCid !== row.runDefinitionCid) return false;
                used.add(row.observationSequence);
                return true;
              });
              if (!matches || byOperation.size !== samples.length || bySequence.size !== samples.length ||
                  used.size !== samples.length) {
                localFailures.push('managed Run observations differ from timed public operations');
              }
            }
          }
        }
      }
      if (report.historyProtocol?.rowObservations !== undefined || report.selectedRowObservations !== undefined) {
        const observed = report.selectedRowObservations;
        if (observed === undefined) localMissing.push('requested selected row observations');
        else {
          requireValue(report.historyProtocol?.rowObservations?.scope === 'selected-returned' &&
            observed.scope === 'selected-returned' &&
            (['cohortSha256', 'environmentSha256', 'historyProtocolSha256'] as const).every(key => observed[key] === report[key]),
          'Selected row observation differs from original report binding');
          if (observed.status === 'failed') localFailures.push('requested selected row observation failure');
          else if (observed.status !== 'passed') localMissing.push('complete requested selected row observations');
          else {
            const samples = [report.firstQuery, ...(report.latency ?? []).flatMap(row => row.samples ?? [])].filter(Boolean) as (FirstQuery | WarmSample)[];
            const captured = observed.operations as CollectedOperation[], records = observed.records as ObservedRecord[];
            if (!Array.isArray(captured) || !Array.isArray(records) || captured.length !== samples.length ||
                new Set(captured.map(row => row.publicOperationId)).size !== samples.length ||
                new Set(records.map(row => row.sequence)).size !== records.length ||
                records.some(row => row.owner !== 'request-journal' || row.kind !== 'run' ||
                  row.coverage !== 'selected-returned' || !['run-definition', 'request', 'mixed-selected'].includes(row.selection as string) ||
                  !integer(row.returned) || row.unrelated !== undefined && (!integer(row.unrelated) || row.unrelated > row.returned)) ||
                samples.some(sample => !captured.some(row => row.publicOperationId === sample.publicOperationId &&
                  row.completed === true && row.runRefSha256 === sample.runRefSha256 &&
                  Array.isArray(row.rowObservationSequences) && row.rowObservationSequences.length > 0 &&
                  new Set(row.rowObservationSequences).size === row.rowObservationSequences.length &&
                  row.rowObservationSequences.every(sequence => integer(sequence) && records.filter(record =>
                    record.sequence === sequence && record.traceId === row.traceId && record.spanId === row.spanId &&
                    record.runDefinitionCid === row.runDefinitionCid).length === 1))) ||
                records.some(record => captured.filter(row => row.rowObservationSequences?.includes(record.sequence) &&
                  row.traceId === record.traceId && row.spanId === record.spanId).length !== 1)) {
              localFailures.push('selected row observations differ from timed public operations');
            }
            if (Array.isArray(records) && records.some(row => row.unrelated! > 0)) localFailures.push('observed unrelated selected Run rows');
          }
        }
      }
      if (report.cleanup?.closed !== true) localMissing.push('explicit successful original Host close');
      if (platform === 'python' && report.latency?.some(value => priorityOperations.includes(value.operation))) {
        const retained = assessPriorityPythonDurability(report);
        localFailures.push(...retained.failures);
        localMissing.push(...retained.missing);
      }
      if ((report.latency ?? []).some(value => priorityOperations.includes(value.operation))) {
        const timing = assessPriorityTiming(report);
        localFailures.push(...timing.failures);
        localMissing.push(...timing.missing);
      }
      for (const key of ['startedHost', 'noCompetingLargeBuild', 'guaranteesUnchanged'] as const) {
        if (report.priorityConditions?.[key] === false && key !== 'noCompetingLargeBuild') localFailures.push(`${key} requirement violated`);
        else if (report.priorityConditions?.[key] !== true) localMissing.push(`actual ${key} observation`);
      }
      if (report.priorityConditions?.boundedTemporaryGrowth === false) localFailures.push('reported unbounded temporary growth');
      for (const value of report.latency ?? []) {
        if (!priorityOperations.includes(value.operation)) continue;
        requireValue(!series.has(value.operation), 'Duplicate priority operation series');
        for (const key of ['cohortSha256', 'environmentSha256', 'historyProtocolSha256'] as const) {
          requireValue(value[key] === report[key], 'Priority latency differs from original report binding');
        }
        series.set(value.operation, {value, report});
      }
      for (const [key, target] of [['functional', functions], ['structure', operations], ['history', histories],
        ['boundaries', boundaries], ['prioritySafety', boundaries]] as const) {
        const section = report[key]; if (!section) continue;
        for (const identity of ['cohortSha256', 'environmentSha256', 'historyProtocolSha256'] as const) {
          requireValue(section[identity] === report[identity], 'Priority safety/work section differs from original report binding');
        }
        (target as EvidenceRow[]).push(...(key === 'structure'
          ? (section as {operations?: readonly StructureOperation[]}).operations ?? []
          : (section as {rows?: readonly EvidenceRow[]}).rows ?? []));
      }
    }
    const selected = Object.fromEntries([...series].map(([name, {value, report}]) => [name, {
      latency: assessLatencyTarget(value, priorityTransitionTarget), workload: assessPriorityWorkload(value),
      population: assessPriorityPopulation(value, report),
    }]));
    for (const [name, {value}] of series) {
      const row = functions.find(item => item.operation === name);
      if (!row || !digest(row.fixtureSha256)) localMissing.push(`${name}: functional population binding`);
      else if (row.fixtureSha256 !== value.fixtureSha256 ||
          row.expectedSha256 !== evidenceHash(value.samples.map(sample => sample.expectedSha256)) ||
          row.actualSha256 !== evidenceHash(value.samples.map(sample => sample.actualSha256))) {
        localFailures.push(`${name}: functional oracle differs from timed public population`);
      }
    }
    for (const name of priorityOperations) if (!series.has(name)) localMissing.push(`${name}: actual raw distribution`);
    // Detailed regressions remain useful if supplied, but missing full-release
    // attribution or history-grid coverage is not a transition prerequisite.
    if (operations.length) localFailures.push(...assessStructure({operations}).failures.map(reason => `reported structure: ${reason}`));
    if (histories.length) localFailures.push(...assessHistory(histories).failures.map(reason => `reported history: ${reason}`));
    const checks: Record<string, EvidenceCheck> = {functional: assessFunctionOperations(functions.filter(row => priorityOperations.includes(row.operation)), priorityOperations),
      boundaries: assessBoundarySet(boundaries.filter(row => Object.hasOwn(priorityBoundaries, row.case)), priorityBoundaries)};
    const fresh = series.get('warm-select'), saved = series.get('warm-result');
    if (fresh && saved) checks['original Saved Results'] = assessPriorityOriginalResults(platform, fresh, saved);
    for (const [name, value] of Object.entries(selected)) {
      checks[`${name} latency`] = value.latency; checks[`${name} workload`] = value.workload;
      checks[`${name} population`] = value.population;
    }
    for (const [name, check] of Object.entries(checks)) {
      localFailures.push(...check.failures.map(reason => `${name}: ${reason}`));
      localMissing.push(...check.missing.map(reason => `${name}: ${reason}`));
    }
    gates[platform] = outcome(localFailures, localMissing, {cohortSha256: binding!.cohortSha256, checks});
    failures.push(...localFailures.map(reason => `${platform}: ${reason}`));
    missing.push(...localMissing.map(reason => `${platform}: ${reason}`));
  }
  return outcome(failures, missing, {purpose: 'priority-transition-only', sourceSha: input.sourceSha,
    ...(collectorAttempt === undefined ? {} : {collectorAttempt}),
    ...(ordinaryOriginalsVerified === undefined ? {} : {ordinaryOriginalsVerified}),
    target: priorityTransitionTarget, gates, releaseAccepted: false, fullPerformanceAccepted: false,
    qualification: 'Assesses supplied ordinary evidence for the priority transition. The closed inventory establishes retained original custody.'});
}
