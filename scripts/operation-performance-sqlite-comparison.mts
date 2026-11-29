import {createHash} from 'node:crypto';
import {digest, evidenceHash, integer, latencySummary, nonempty, requireValue, sqliteComparisonPolicy}
  from './operation-performance-sample-summary.mjs';

type SettingsObservation = {
  journal_mode?: unknown;
  synchronous?: unknown;
  sqliteVersion?: unknown;
  fullfsync?: unknown;
  checkpoint_fullfsync?: unknown;
};
type SqliteSettings = {
  journal_mode: 'wal';
  synchronous: 2;
  sqliteVersion: string;
  fullfsync: 0 | 1;
  checkpoint_fullfsync: 0 | 1;
};
type SettingsComparison = {matched: boolean; equivalentDifferences: readonly {
  setting: 'checkpoint_fullfsync'; observed: number; comparator: number; reason: string;
}[]};
type Environment = {node?: string; [setting: string]: unknown};
type OriginalControl = {
  cleanup?: {closed?: boolean};
  profiled: boolean;
  load: string;
  executableSha256: string;
  collectorSha256: string;
  protocolSha256: string;
  environment: Environment;
  settings: SqliteSettings;
};
type Protocol = {binding: string; concurrency: number; fullfsyncRequested?: boolean};
type SqliteSample = {
  index: number; pid: number; verified: boolean; outputSha256: string;
  wallNs: number; userUs: number; systemUs: number;
};
type BaselineFixture = {sql: string; expected: unknown; parameters: unknown};
export type SqliteBaseline = OriginalControl & {
  kind: string;
  schemaVersion: number;
  protocol?: Protocol;
  savedFixture?: {rows: number; payload: string; plan?: readonly {detail: string}[]};
  warm: readonly {operation: string; mode: string; fixture?: BaselineFixture; samples: readonly SqliteSample[]}[];
};
type ResultBody = 'grant' | 'attempt' | 'streaming' | 'receipt' | 'terminalSucceeded';
type ResultGroup = 'clock' | 'start' | 'end';
type ResultSample = SqliteSample & {
  attemptCid: string;
  events: unknown;
  counts: unknown;
  materialization?: unknown;
  phases: {fixtureConstructionNs: number; payloadAndMaterializeNs: number}
    & Record<ResultGroup, {totalNs: number; commitNs: number}>;
};
export type SqliteResultStorageControl = OriginalControl & {
  kind: string;
  schemaVersion: number;
  productAcceptance: boolean;
  failure?: unknown;
  ownerMapping: {source?: string; sha256: string; groups?: readonly {id: string}[]};
  protocol: Protocol & {
    keyWidths: unknown;
    groups?: readonly unknown[];
    bodyBytes: Record<ResultBody, number> & {clock: number; totalCanonicalBusinessBytes: number; outputJsonlBytes: number};
    payload: string;
    expected: unknown;
    preparation: string;
    coverage: string;
    materialization?: unknown;
  };
  warmSamples: number;
  samples: readonly ResultSample[];
};
type QueryFixture = {
  text: string; sqlite: string; expected: readonly Record<string, string | number>[];
  sqliteParameters?: readonly (string | number)[];
  parameters?: Readonly<Record<string, string | number>>;
  options?: {parameterDeclarations: Readonly<Record<string, {type: string}>>};
};

// Diagnostic calibration consumes independently measured SQLite data, never
// candidate durations. Public acceptance additionally needs a matched control
// for the existing semantic Owner's independently required durable transitions.
const explicitSqliteSettings = (value?: SettingsObservation): value is SqliteSettings => value?.journal_mode === 'wal' && value.synchronous === 2 &&
  typeof value.sqliteVersion === 'string' && [0, 1].includes(value.fullfsync as number) &&
  [0, 1].includes(value.checkpoint_fullfsync as number);
export function sqliteSettingsComparison(observed?: SettingsObservation, comparator?: SettingsObservation): SettingsComparison {
  const result = {matched: false, equivalentDifferences: []};
  if (!explicitSqliteSettings(observed) || !explicitSqliteSettings(comparator)) return result;
  if (evidenceHash(observed) === evidenceHash(comparator)) return {...result, matched: true};
  // https://www.sqlite.org/pragma.html#pragma_checkpoint_fullfsync:
  // fullfsync selects the full method for all syncs, including checkpoints.
  // Retain both observed flags; do not normalize the original reports/profile.
  if (observed.fullfsync === 1 && comparator.fullfsync === 1 &&
      observed.checkpoint_fullfsync !== comparator.checkpoint_fullfsync &&
      evidenceHash({...observed, checkpoint_fullfsync: comparator.checkpoint_fullfsync}) === evidenceHash(comparator)) {
    return {matched: true, equivalentDifferences: [{setting: 'checkpoint_fullfsync',
      observed: observed.checkpoint_fullfsync, comparator: comparator.checkpoint_fullfsync,
      reason: 'fullfsync=1 selects full synchronization for all sync operations'}]};
  }
  return result;
}
// The original collector hashes bytes, not a JSON string, for the seed fixture.
const seedFixture = createHash('sha256').update('SELECT 1 AS id\n[{"id":1}]\n').digest('hex');
const comparisonQueries: Readonly<Record<string, QueryFixture | undefined>> = Object.freeze({
  'warm-join': {text: "WITH lhs AS (SELECT 1 AS id), rhs AS (SELECT 1 AS id, 'joined' AS label) "
    + 'SELECT lhs.id AS id, rhs.label AS label FROM lhs JOIN rhs ON lhs.id = rhs.id MAX_OUTPUT_ROWS 1',
    sqlite: "WITH lhs AS (SELECT 1 AS id), rhs AS (SELECT 1 AS id, 'joined' AS label) "
      + 'SELECT lhs.id AS id, rhs.label AS label FROM lhs JOIN rhs ON lhs.id = rhs.id LIMIT 1',
    expected: [{id: 1, label: 'joined'}]},
  'warm-union': {text: 'WITH items AS (SELECT 2 AS id UNION ALL SELECT 1 AS id) '
    + 'SELECT id FROM items |> ASSERT UNIQUE BY (id) |> ORDER BY id',
    sqlite: 'WITH items AS (SELECT 2 AS id UNION ALL SELECT 1 AS id) SELECT id FROM items ORDER BY id',
    expected: [{id: 1}, {id: 2}]},
  'warm-parameters': {text: 'SELECT @id AS id', sqlite: 'SELECT ? AS id', sqliteParameters: [7],
    parameters: {id: 7}, options: {parameterDeclarations: {id: {type: 'number'}}}, expected: [{id: 7}]},
  'warm-unicode': {text: "SELECT 'é😀' AS label", sqlite: "SELECT 'é😀' AS label", expected: [{label: 'é😀'}]},
});
function resultStorageComparison(control: SqliteResultStorageControl, baseline: SqliteBaseline) {
  requireValue(control.kind === 'local-sqlite-result-control' && [1, 2].includes(control.schemaVersion) &&
    control.productAcceptance === false, 'Bounded Result storage control required');
  requireValue(control.cleanup?.closed === true && control.failure == null && control.profiled === false,
    'Completed successful unprofiled Result control required');
  const synchronizationComparison = sqliteSettingsComparison(control.settings, baseline.settings);
  requireValue(control.executableSha256 === baseline.executableSha256 && digest(control.collectorSha256) &&
    evidenceHash(control.environment) === evidenceHash(baseline.environment) && control.load === baseline.load &&
    synchronizationComparison.matched, 'Result control runtime/environment/durability differs');
  const protocol = control.protocol, groups = ['clock', 'start', 'end'] as const;
  requireValue(protocol?.binding === 'node:sqlite DatabaseSync' && protocol.concurrency === 1 &&
    control.protocolSha256 === evidenceHash(protocol), 'Fixed Result control protocol required');
  if (Object.hasOwn(protocol, 'fullfsyncRequested')) requireValue(typeof protocol.fullfsyncRequested === 'boolean' &&
    control.settings.fullfsync === Number(protocol.fullfsyncRequested), 'Result control requested/readback synchronization differs');
  requireValue(/^[a-f0-9]{40}$/u.test(control.ownerMapping?.source ?? '') && digest(control.ownerMapping.sha256) &&
    JSON.stringify(control.ownerMapping.groups?.map(row => row.id)) === JSON.stringify(groups),
  'Existing Result Owner clock/start/end mapping required');
  const keyWidths = {namespaceId: 5, authorityScopeCid: 71, runDefinitionCid: 71,
    principalId: 4, purpose: 8, resultName: 4, attemptId: 36};
  requireValue(evidenceHash(protocol.keyWidths) === evidenceHash(keyWidths) &&
    protocol.groups?.length === 3 && nonempty(protocol.preparation) && nonempty(protocol.coverage),
  'Exact seven-key bounded Result workload required');
  const sizes = protocol.bodyBytes;
  const bodies = ['grant', 'attempt', 'streaming', 'receipt', 'terminalSucceeded'] as const;
  requireValue(bodies.every(key => integer(sizes?.[key]) && sizes[key] >= 128 && sizes[key] <= 65536) &&
    integer(sizes?.clock) && sizes.clock >= 128 && sizes.clock <= 65536 &&
    sizes.totalCanonicalBusinessBytes === bodies.reduce((sum, key) => sum + sizes[key], 0) &&
    sizes.outputJsonlBytes === 9 && protocol.payload === '{"id":1}\n' &&
    evidenceHash(protocol.expected) === evidenceHash([{id: 1}]), 'Matched Result bodies and JSONL oracle required');
  const materialized = control.schemaVersion === 2;
  const shaText = (text: string) => createHash('sha256').update(text).digest('hex');
  const sameFields = (actual: unknown, expected: object) => actual !== null && typeof actual === 'object' &&
    !Array.isArray(actual) && Object.keys(actual).length === Object.keys(expected).length &&
    Object.entries(expected).every(([key, value]) => Object.hasOwn(actual, key) && (actual as Record<string, unknown>)[key] === value);
  const materialization = {storedFormat: 'json-array-utf8', storedBytes: 10,
    storedSha256: shaText('[{"id":1}]'), schemaFormat: 'actql-schema-json-utf8', schemaBytes: 41,
    schemaSha256: shaText('{"id":{"nullable":false,"type":"number"}}'), outputFormat: 'jsonl-utf8',
    outputBytes: 9, outputSha256: shaText(protocol.payload),
    conversion: 'stored-array-and-schema -> JSONL -> ordinary-JS-records'};
  if (materialized) requireValue(sameFields(protocol.materialization, materialization),
    'Explicit stored array/schema/output conversion correspondence required');
  else requireValue(!Object.hasOwn(protocol, 'materialization') || typeof protocol.materialization === 'string',
    'Structured materialization requires Result control v2');
  requireValue(Array.isArray(control.samples) && control.samples.length >= sqliteComparisonPolicy.minimumSamples &&
    control.warmSamples === control.samples.length, 'Sufficient complete raw Result control samples required');
  const indexes = new Set(), attempts = new Set(), pids = new Set();
  const expectedEvents = ['clock-committed', 'start-committed',
    ...(materialized ? ['stored-array-decoded', 'jsonl-serialized'] : []), 'payload-materialized', 'end-committed'];
  const expectedCounts = {begins: 3, commits: 3, rollbacks: 0, reads: 3, writes: 8};
  for (const sample of control.samples) {
    requireValue(integer(sample.index) && !indexes.has(sample.index) && integer(sample.pid) && sample.pid > 0 &&
      sample.verified === true && sample.outputSha256 === evidenceHash(protocol.expected) &&
      /^sha256:[a-f0-9]{64}$/u.test(sample.attemptCid ?? '') && !attempts.has(sample.attemptCid),
    'Distinct verified Result control observation required');
    indexes.add(sample.index); attempts.add(sample.attemptCid); pids.add(sample.pid);
    requireValue(evidenceHash(sample.events) === evidenceHash(expectedEvents) &&
      evidenceHash(sample.counts) === evidenceHash(expectedCounts), 'Result durable ordering/counts differ');
    if (materialized) requireValue(sameFields(sample.materialization, {storedBytes: 10, schemaBytes: 41,
      jsonlBytes: 9, decodedRows: 1, outputSha256: materialization.outputSha256}),
    'Complete Result conversion observation required');
    else requireValue(!Object.hasOwn(sample, 'materialization'), 'Materialization observation requires Result control v2');
    const phases = sample.phases;
    requireValue(integer(phases?.fixtureConstructionNs) && integer(phases?.payloadAndMaterializeNs) &&
      groups.every(key => integer(phases[key]?.totalNs) && integer(phases[key]?.commitNs) &&
        phases[key].commitNs <= phases[key].totalNs), 'Complete Result phase observations required');
    requireValue(phases.fixtureConstructionNs + phases.payloadAndMaterializeNs +
      groups.reduce((sum, key) => sum + phases[key].totalNs, 0) <= sample.wallNs,
    'Result phases exceed public-control total');
  }
  requireValue(pids.size === 1, 'Warm Result control must retain the same process');
  const summary = latencySummary(control.samples.map(sample => ({wallNs: sample.wallNs,
    cpuUserUs: sample.userUs, cpuSystemUs: sample.systemUs})), sqliteComparisonPolicy.minimumSamples);
  const noiseMs = Math.max(0, summary.p95Ms! - summary.medianMs!);
  return {controlBodySha256: evidenceHash(control), protocolSha256: control.protocolSha256,
    ownerMapping: control.ownerMapping, conditions: {keyWidths, bodyBytes: sizes,
      payload: protocol.payload, preparation: protocol.preparation, groups, settings: control.settings,
      ...(materialized ? {materialization: protocol.materialization} : {})},
    summary, coverage: protocol.coverage, noiseMs,
    ...(synchronizationComparison.equivalentDifferences.length ? {synchronizationComparison} : {}),
    diagnosticLimits: {medianMs: 3 * summary.medianMs! + noiseMs, p95Ms: 3 * summary.p95Ms! + noiseMs,
      ratio: 3, basis: 'whole minimal Result control including indexed materialization'},
    qualification: 'Measured minimal Result storage only. Required Account, typed/cryptographic work and actual public context correspondence remain separate; this is not an unconditional SDK SLA.'};
}
export function calibrateSqliteComparisonProfile(baseline: SqliteBaseline, resultControl?: SqliteResultStorageControl) {
  requireValue(baseline?.kind === 'local-sqlite-comparator' && baseline.schemaVersion === 1,
    'Actual local SQLite comparator required');
  requireValue(baseline.cleanup?.closed === true && baseline.profiled === false,
    'Completed unprofiled comparator required');
  requireValue(baseline.protocol?.binding === 'node:sqlite DatabaseSync' && baseline.protocol.concurrency === 1 &&
    ['isolated', 'concurrent'].includes(baseline.load), 'Explicit local binding/concurrency/load required');
  requireValue(digest(baseline.executableSha256) && digest(baseline.collectorSha256) &&
    baseline.protocolSha256 === evidenceHash(baseline.protocol), 'Comparator source/tool/protocol identity required');
  requireValue(baseline.environment && nonempty(baseline.environment.node), 'Explicit comparator runtime required');
  requireValue(explicitSqliteSettings(baseline.settings),
  'Explicit WAL/FULL/fullfsync/checkpoint synchronization settings required');
  if (Object.hasOwn(baseline.protocol, 'fullfsyncRequested')) requireValue(typeof baseline.protocol.fullfsyncRequested === 'boolean' &&
    baseline.settings.fullfsync === Number(baseline.protocol.fullfsyncRequested), 'Comparator requested/readback synchronization differs');
  const observed = (operation: string, mode: string) => {
    const entries = baseline.warm.filter(row => row.operation === operation && row.mode === mode);
    requireValue(entries.length <= 1, 'Duplicate comparator workload');
    const [row] = entries;
    if (!row) return null;
    const indexes = new Set(), outputs = new Set<string>();
    requireValue(row.samples.length >= sqliteComparisonPolicy.minimumSamples, 'Insufficient comparator samples');
    for (const sample of row.samples) {
      requireValue(integer(sample.index) && !indexes.has(sample.index) && sample.verified === true &&
        integer(sample.pid) && sample.pid > 0 && digest(sample.outputSha256), 'Invalid comparator observation');
      indexes.add(sample.index); outputs.add(sample.outputSha256);
    }
    requireValue(outputs.size === 1, 'Comparator oracle changed');
    const summary = latencySummary(row.samples.map(sample => ({wallNs: sample.wallNs,
      cpuUserUs: sample.userUs, cpuSystemUs: sample.systemUs})), sqliteComparisonPolicy.minimumSamples);
    return {row, summary, outputSha256: [...outputs][0]!};
  };
  const durable = observed('durable-transaction-read', 'prepared');
  if (durable) requireValue(durable.outputSha256 === evidenceHash([{id: 1}]), 'Durable comparator oracle differs');
  const entries = [];
  for (const operation of ['warm-select', 'warm-result', 'warm-status', 'warm-join', 'warm-union', 'warm-parameters', 'warm-unicode']) {
    const mode = ['warm-result', 'warm-status'].includes(operation) ? 'prepared' : 'one-shot';
    const value = observed(operation, mode); if (!value) continue;
    const query = comparisonQueries[operation];
    let fixtureSha256 = seedFixture;
    if (query) {
      requireValue(value.row.fixture?.sql === query.sqlite &&
        evidenceHash(value.row.fixture.expected) === evidenceHash(query.expected) &&
        evidenceHash(value.row.fixture.parameters) === evidenceHash(query.sqliteParameters ?? []), 'Unmatched SQLite query fixture');
      fixtureSha256 = evidenceHash({operation, text: query.text,
        ...(query.parameters ? {parameters: query.parameters} : {}),
        ...(query.options ? {options: query.options} : {}), expected: query.expected});
    } else if (operation === 'warm-select') {
      requireValue(value.row.fixture?.sql === 'SELECT 1 AS id' &&
        JSON.stringify(value.row.fixture.parameters) === '[]' &&
        value.outputSha256 === evidenceHash([{id: 1}]), 'Unmatched SELECT fixture');
    } else requireValue(baseline.savedFixture?.rows === 1 && baseline.savedFixture.payload === '[{"id":1}]' &&
      baseline.savedFixture.plan?.some(row => row.detail.includes('USING INTEGER PRIMARY KEY')),
    'Matched indexed saved-row fixture required');
    const newRun = !['warm-result', 'warm-status'].includes(operation);
    if (newRun && !durable) continue;
    const oracle = query?.expected ?? (operation === 'warm-status' ? {status: 'succeeded', revision: 0} : [{id: 1}]);
    requireValue(value.outputSha256 === evidenceHash(oracle), 'Comparator output differs from fixed literal oracle');
    const noiseMs = Math.max(0, value.summary.p95Ms! - value.summary.medianMs!);
    const essential = newRun ? durable!.summary : {medianMs: 0, p95Ms: 0};
    entries.push({operation, mode, fixtureSha256, expectedSha256: value.outputSha256,
      matchQualification: newRun ? 'matched literal-query input/output' : 'minimum indexed control only; actual saved Run key/row not yet matched',
      conditions: {concurrency: 1, preparation: mode, temperature: 'warm',
        materialization: 'ordinary JS records', parameters: query?.sqliteParameters ?? [],
        data: query || operation === 'warm-select' ? {input: 'literal CTE', indexes: []}
          : {logicalRows: [{id: 1}], indexes: ['single bound primary key']},
        durability: newRun ? 'diagnostic minimum WAL/FULL transaction; public Run/Result duties unmatched' : 'pure indexed-read diagnostic; no invented write'},
      engine: value.summary, noiseMs,
      essentialOverhead: {medianMs: essential.medianMs, p95Ms: essential.p95Ms,
        qualification: newRun ? 'One diagnostic WAL/FULL transaction/read; not a sufficient public Run/Result allowance.' : 'Pure indexed-read diagnostic only; public Result attempt/grant/terminal duties remain unmatched.'},
      medianMs: sqliteComparisonPolicy.ratio * value.summary.medianMs! + noiseMs + essential.medianMs!,
      p95Ms: sqliteComparisonPolicy.ratio * value.summary.p95Ms! + noiseMs + essential.p95Ms!});
  }
  return {kind: 'local-sqlite-comparison-profile', policy: sqliteComparisonPolicy,
    baselineBodySha256: evidenceHash(baseline), environmentSha256: evidenceHash(baseline.environment),
    runtime: baseline.environment.node, load: baseline.load, settings: baseline.settings, entries,
    ...(resultControl ? {resultStorage: resultStorageComparison(resultControl, baseline)} : {}),
    qualification: 'Frozen baseline-only diagnostic calibration, not an unconditional SDK SLA. Public essential-work mapping remains unmatched; total public latency remains primary.'};
}
