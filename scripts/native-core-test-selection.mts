// Discover cases through the pinned compiler's own test-driver metadata.
// --outline builds every executable first; package selection avoids only wholly
// testless packages. Moon still owns every driver, case, ordering and execution.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import type {ExecFileSyncOptionsWithStringEncoding} from 'node:child_process';
import {mkdirSync, mkdtempSync, readFileSync, realpathSync, rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {basename, dirname, join, relative, resolve, sep} from 'node:path';
import {parseCommands} from './verification-actions.mjs';
import {nativeCorePhysicalProfiles, nativeCoreScopedCiProfiles, nativeCoreCompilerWeights} from './ci-core-partitions.mjs';

type CompilerExecution = (executable: string, args: readonly string[],
  options: ExecFileSyncOptionsWithStringEncoding) => string;

// Metadata belongs to the compiler. Keep each case's opaque fields intact;
// only the original index and skip observation are projected by this reader.
type CompilerTest = {index: number; attrs?: readonly string[]} & Record<string, unknown>;
type CompilerCase = readonly [driver: string, file: string, test: CompilerTest];
type CompilerRecord = {entry: CompilerCase; source: string; directory: string; benchmark: boolean};
type Profile = {args: string[] | null; cases: number};
type OrdinaryPartition = {args: string[]; cases: number; drivers?: string[]};
type ScopedCase = {source: string; index: number; name?: string};
type NativeProfiles = {
  ordinary: Profile & {partitions?: OrdinaryPartition[]};
  http: Profile;
  source: Profile;
  scoped: Profile & {tests: ScopedCase[]};
  physicalCases: number;
  repeatedGeometryCases: number;
  uniqueCases: number;
  benchmarkDeclarations?: number;
};
type CompilerOptions = {
  env?: NodeJS.ProcessEnv;
  execute?: CompilerExecution;
  partitionProfiles?: boolean;
  ordinaryPartitions?: boolean | number;
  timeoutMs?: number;
  now?: () => number;
  executionPackages?: readonly string[];
  allowNestedFileInputs?: boolean;
  measuredCompilerWeights?: boolean;
  includeRecords?: boolean;
};
type SelectionOptions = Pick<CompilerOptions, 'env' | 'executionPackages'> & {
  platformScope?: string;
  partition?: string;
  platformPackages?: object;
};
type ExecutionScope = {
  packages: string[];
  originalCases: number;
  selectedCases?: number;
  mode: 'subset' | 'full-fallback';
  reason: string;
};
type NativeSelection = {
  args: string[];
  cases: number;
  packages: number;
  prunedDrivers: number;
  executionScope?: ExecutionScope;
  benchmarkDeclarations?: number;
  profiles?: NativeProfiles;
};
type Driver = {command: string[]; metadata: string; output: string; cases?: CompilerCase[]};
type CountResult = {runnableCases: number; records?: CompilerRecord[]};
type CompilerGroup = {directory: string; drivers: Set<string>; cases: number; records: CompilerRecord[]};
type ProfiledSelection = NativeSelection & {profiles: NativeProfiles};

// The full Native entry keeps the original physical profiles while an ordinary
// PR may supply its authenticated compiler closure. Share this actual option
// selection with its caller tests; no compiler, fixture or source is copied.
export function nativeCoreTestSelectionOptions({env, platformScope, partition,
  platformPackages, executionPackages}: SelectionOptions) {
  const linuxCommonImporters = platformScope === 'linux-common-importers';
  const physical = (['http', 'source', 'scoped', 'scoped-runtime', 'scoped-review'] as readonly (string | undefined)[])
    .includes(partition);
  return {env, partitionProfiles: true as const,
    measuredCompilerWeights: platformScope === 'darwin-differences',
    ordinaryPartitions: linuxCommonImporters ? 8 : partition?.endsWith('/4') ? 4 : Boolean(partition) && !physical,
    timeoutMs: 5 * 60_000,
    allowNestedFileInputs: platformPackages !== undefined,
    executionPackages: platformPackages ? executionPackages : physical ? undefined : executionPackages};
}

// The original CLI and its tests share the actual discovery/partition boundary.
// A discovery port permits deterministic compiler inventories without copying
// private caller source or invoking a second compiler during orchestration tests.
export function selectNativeCoreTestProfiles(repository: string, args: readonly string[], options: SelectionOptions,
  {discover = nativeCoreTestSelection}: {discover?: (root: string, values: readonly string[],
    options: ReturnType<typeof nativeCoreTestSelectionOptions>) => ProfiledSelection} = {}) {
  const {platformScope, partition, platformPackages} = options;
  const selection = discover(repository, args, nativeCoreTestSelectionOptions(options));
  if (platformPackages && selection.executionScope?.mode !== 'subset') {
    throw new Error('Native platform scope must retain its exact compiler-owned package/file scope');
  }
  if (platformScope === 'linux-common-importers' &&
      selection.profiles.http.cases + selection.profiles.source.cases + selection.profiles.scoped.cases !== 0) {
    throw new Error('Linux common/importers cannot adopt an unrelated physical fixture');
  }
  let partitionInfo;
  if (partition) {
    const originalCases = selection.profiles.ordinary.cases;
    selection.profiles = nativeCorePartitionProfiles(selection.profiles, partition,
      {hostedDarwin: platformScope === 'darwin-differences'});
    partitionInfo = {partition, originalCases, selectedCases: selection.profiles.ordinary.cases};
  }
  return {selection, partitionInfo};
}

export const nativeRelationWorkTestFile =
  'src/platform_native/relation_file_work_tests/relation_file_original_physical_scoped_test.mbt';

export const nativeNonModelEntryTestFile =
  'src/platform_native/installed_arena_control/nonmodel_entry_original_physical_scoped_wbtest.mbt';

const nativeProjectMockRequestTestFile =
  'src/cmd/native_client/local_project_mock_request_physical_scoped_wbtest.mbt';
export const nativeProjectMockContentTestFile =
  'src/cmd/native_client/local_project_mock_content_physical_scoped_wbtest.mbt';

export const nativeRelationTargetIOTestFile =
  'src/platform_native/row_source/target_io_physical_scoped_wbtest.mbt';

export const nativeRelationTargetIOLineageTestFile =
  'src/platform_native/row_source/target_io_lineage_physical_scoped_wbtest.mbt';

export const nativeClientFileResponseTestFile =
  'src/platform_native/client_host/run_effect_file_response_wbtest.mbt';

// Both consume the same original file/Backing namespace constructor.
export const nativeRelationCaptureTestFiles = Object.freeze([
  'src/platform_native/row_source/capture_physical_scoped_wbtest.mbt',
  'src/platform_native/row_source/listing_capture_physical_scoped_wbtest.mbt',
]);

const nativeRequestEffectHandoffTestFile =
  'src/platform_native/client_host/native_test/request_effect_test.mbt';

const nativeCanonicalSavedPolicyTestFile =
  'src/platform_native/client_host/local_saved_policy_canonical_wbtest.mbt';

const nativeCanonicalSavedPolicyReopenTests = new Set([
  'Native canonical Saved restores the exact accepted SDK policy across close and reopen',
  'Native canonical Saved preserves authorised Effect compiler evidence and finite policy',
  'Native canonical Journal reopens preparing intent and refuses a changed commit stop',
  'Native canonical Journal commits response and counted witness in one Write',
]);

const nativeFiniteEffectPolicyTestFile =
  'src/platform_native/client_host/local_effect_run_policy_wbtest.mbt';

const nativeRunPolicyOperationTestFile =
  'src/platform_native/client_host/local_run_policy_operation_wbtest.mbt';

const nativeJournalMetadataOriginalReadTestFile =
  'src/platform_native/client_host/journal_metadata_original_read_physical_scoped_wbtest.mbt';

const nativeJournalStampedPointTestName =
  'Native scoped Journal reuses the whole manifest point and retires it after a direct write';

const nativeJournalConfigurationBatchTestName =
  'selected Native configuration batches the exact retained manifest and files';

const nativeJournalScopeReuseTestName =
  'Native scope CID reuse requires the same adoption row in the live Read';

const nativeAccountConstructionOriginalReadTestFile =
  'src/platform_native/client_host/local_account_construction_original_read_wbtest.mbt';

const nativeMockPhysicalTestFile =
  'src/cmd/native_client/local_project_mock_physical_scoped_wbtest.mbt';
const nativeMockAccountReadTestName =
  'Native Mock Account opens its original consuming Journal Read before Model dispatch';

// These two independent fixtures use the same existing 8192-page backing.
// All other selected Arena cases retain their original 256-page declarations.
export function nativeCoreScopedBackingPages(source: string) {
  return source === nativeNonModelEntryTestFile || source ===
    'src/platform_native/installed_arena_control/local_host_crypto_physical_scoped_wbtest.mbt'
    ? 8192 : 256;
}

// Keep the established profile prefixes. Explicit original-Read cases join
// them without replacing their package siblings' ordinary allocation profile.
export function nativeCoreScopedAllocationProfile(source: string) {
  return source === nativeRequestEffectHandoffTestFile || source === nativeRelationWorkTestFile ||
    source === nativeJournalMetadataOriginalReadTestFile ||
    source === nativeAccountConstructionOriginalReadTestFile ||
    source === nativeClientFileResponseTestFile ||
    source === 'src/cmd/native_client/local_command_business_window_scoped_wbtest.mbt' ||
    source === 'src/platform_native/host_bootstrap/request_preparation_physical_scoped_wbtest.mbt' ||
    source === 'src/platform_native/host_bootstrap/root_control_physical_scoped_wbtest.mbt' ||
    source.startsWith('src/platform_native/installed_arena_control/') ||
    source.startsWith('src/platform_native/row_source/')
    ? 'scoped-review-values' : 'runtime-values';
}

const nativeSavedResultTimingTestNames = new Set([
  'Native saved Result chunks reuse Current regardless of the chunk count',
  'Native saved Result START refuses a replaced current source before writing',
  'Native saved Result failed chunk returns its flag before the next Store read',
]);

function nativeCoreScopedNamedTimingCase(source: string, name: string | undefined) {
  return source === nativeMockPhysicalTestFile && name === nativeMockAccountReadTestName ||
    source === nativeJournalMetadataOriginalReadTestFile &&
      (name === nativeJournalStampedPointTestName || name === nativeJournalConfigurationBatchTestName ||
        name === nativeJournalScopeReuseTestName || name !== undefined && nativeSavedResultTimingTestNames.has(name));
}

// The same installed SQLite component is admitted once per process. The
// retained half uses the first half's closed installation and one test witness.
export function nativeCoreScopedSavedPolicyPhases({source, index, name}: ScopedCase) {
  const both = (source === nativeCanonicalSavedPolicyTestFile && name !== undefined &&
    nativeCanonicalSavedPolicyReopenTests.has(name)) ||
    (source === nativeFiniteEffectPolicyTestFile && (index === 0 || index === 4));
  return both ? ['admit', 'retained'] as const : [undefined] as const;
}

export function nativeCoreScopedNeedsFiniteProductRuntime({source, index}: Pick<ScopedCase, 'source' | 'index'>) {
  return source === nativeFiniteEffectPolicyTestFile || source === nativeRunPolicyOperationTestFile ||
    (source === nativeCanonicalSavedPolicyTestFile && index === 1);
}

// Observe counters only in these existing case-owned processes. Ordinary Core
// still exercises disabled observation and keeps its original allocation profile.
export function nativeCoreScopedTestEnvironment({source, name}: Pick<ScopedCase, 'source' | 'name'>) {
  return source === 'src/platform_native/client_host/local_initial_configuration_cid_wbtest.mbt' ||
    source === 'src/platform_native/client_host/local_initial_host_signing_original_wbtest.mbt' ||
    nativeCoreScopedNamedTimingCase(source, name)
    ? {ACTQL_NATIVE_TIMINGS: '1'} : {};
}

export function nativeCoreFixtureBaseEnvironment(environment: NodeJS.ProcessEnv, full: boolean): NodeJS.ProcessEnv {
  return {
    ...environment,
    ACTQL_TEST_NATIVE_CORE_PARTITION: undefined,
    ACTQL_TEST_NATIVE_CORE_PLATFORM_SCOPE: undefined,
    ACTQL_TEST_NATIVE_START_CLAIM_PHASE: undefined,
    ACTQL_TEST_NATIVE_IMPORT_QUOTE: undefined,
    ACTQL_TEST_NATIVE_FILE_RECEIPT_ROOT: undefined,
    ...Object.fromEntries(['APPROVE', 'REJECT', 'CONFLICT'].flatMap(mode =>
      ['RESOLUTION', 'VERIFIED'].map(kind => [`ACTQL_TEST_CLIENT_FILE_RECEIPT_${mode}_${kind}_WIRE`, undefined]))),
    // The full selection provisions its own physical Relation case.
    ...(full ? Object.fromEntries(['ORIGINAL_ROOT', 'RUNTIME_ROOT', 'RUNTIME_SOURCE',
      'RUNTIME_PLATFORM', 'RUNTIME_DIGEST', 'ORIGINAL_MODE']
      .map(key => [`ACTQL_TEST_RELATION_${key}`, undefined])) : {}),
  };
}

type ScopedChildEnvironment = {
  fixtureEnvironment: NodeJS.ProcessEnv;
  profileEnvironment: NodeJS.ProcessEnv;
  physical: NodeJS.ProcessEnv;
  content: NodeJS.ProcessEnv;
  finiteEnvironment?: NodeJS.ProcessEnv;
  savedPolicyPhase?: 'admit' | 'retained';
  fileReceiptCheckpoint: NodeJS.ProcessEnv;
};

export function nativeCoreScopedChildEnvironment(test: ScopedCase, {
  fixtureEnvironment, profileEnvironment, physical, content, finiteEnvironment, savedPolicyPhase,
  fileReceiptCheckpoint,
}: ScopedChildEnvironment): NodeJS.ProcessEnv {
  return {
    ...fixtureEnvironment, ...profileEnvironment, ACTQL_TEST_NATIVE_TARGET_IO_ROOT: undefined,
    ...physical, ...content, ...finiteEnvironment,
    ACTQL_TEST_NATIVE_SAVED_POLICY_PHASE: savedPolicyPhase,
    ...(test.source === nativeClientFileResponseTestFile ? fileReceiptCheckpoint : {}),
    ...nativeCoreScopedTestEnvironment(test),
    ACTQL_TEST_NATIVE_IMPORT_QUOTE: test.source === nativeProjectMockRequestTestFile &&
      test.index === 10 ? '1' : undefined,
  };
}

// These existing physical cases require the selected read provider. Ordinary
// Core deliberately also tests the absence of that provider, so its allocator
// must not be replaced globally. Both profiles remain required.
export const nativeScopedTestFiles = Object.freeze([
  nativeRequestEffectHandoffTestFile,
  nativeJournalMetadataOriginalReadTestFile,
  nativeAccountConstructionOriginalReadTestFile,
  nativeCanonicalSavedPolicyTestFile,
  nativeFiniteEffectPolicyTestFile,
  nativeRunPolicyOperationTestFile,
  nativeMockPhysicalTestFile,
  nativeProjectMockRequestTestFile,
  // Its first-member control uses that same real Request/Arena facility.
  'src/cmd/native_client/local_effect_capture_wbtest.mbt',
  'src/platform_native/client_host/local_effect_file_capacity_wbtest.mbt',
  nativeProjectMockContentTestFile,
  'src/cmd/native_client/local_command_business_cleanup_wbtest.mbt',
  'src/cmd/native_client/local_command_business_window_scoped_wbtest.mbt',
  'src/platform_native/client_host/submitted_request_preparation_native_wbtest.mbt',
  'src/platform_native/client_host/submitted_request_source_native_wbtest.mbt',
  'src/platform_native/client_host/local_initial_configuration_cid_wbtest.mbt',
  'src/platform_native/client_host/local_initial_host_signing_original_wbtest.mbt',
  'src/platform_native/host_bootstrap/request_preparation_physical_scoped_wbtest.mbt',
  'src/platform_native/host_bootstrap/root_control_physical_scoped_wbtest.mbt',
  'src/platform_native/installed_arena_control/initial_preparation_physical_scoped_wbtest.mbt',
  'src/platform_native/installed_arena_control/local_host_crypto_physical_scoped_wbtest.mbt',
  'src/platform_native/installed_arena_control/original_read_consumer_phases_scoped_wbtest.mbt',
  'src/platform_native/installed_arena_control/original_read_consumer_scoped_wbtest.mbt',
  'src/platform_native/installed_arena_control/original_read_root_binding_scoped_wbtest.mbt',
  'src/platform_native/installed_arena_control/original_read_working_window_scoped_wbtest.mbt',
  'src/platform_native/installed_arena_control/request_preparation_physical_scoped_wbtest.mbt',
  'src/platform_native/installed_arena_control/request_source_frame_physical_scoped_wbtest.mbt',
  'src/platform_native/installed_arena_control/model_read_frame_physical_scoped_wbtest.mbt',
  'src/platform_native/installed_arena_control/owned_body_extent_physical_scoped_wbtest.mbt',
  'src/platform_native/installed_arena_control/retained_execution_physical_scoped_wbtest.mbt',
  'src/platform_native/installed_arena_control/store_operation_reentry_physical_scoped_wbtest.mbt',
  'src/platform_native/installed_arena_control/store_result_return_physical_scoped_wbtest.mbt',
  'src/platform_native/installed_arena_control/store_wal_original_physical_scoped_wbtest.mbt',
  'src/platform_native/installed_arena_control/publication_read_construction_physical_scoped_wbtest.mbt',
  ...nativeRelationCaptureTestFiles,
  nativeRelationTargetIOTestFile,
  nativeRelationTargetIOLineageTestFile,
  nativeClientFileResponseTestFile,
  nativeRelationWorkTestFile,
  nativeNonModelEntryTestFile,
]);
// These existing credential cases acquire the same real HTTP Client/peer
// fixture; the rest of credential_resource retains the ordinary write oracle.
export const nativeCoreHttpTestFiles = Object.freeze([
  'src/platform_native/credential_resource/remote_use_retention_native_wbtest.mbt',
  'src/platform_native/credential_resource/remote_initial_use_native_wbtest.mbt',
]);

export function nativeCoreHttpArguments(args: readonly string[]) {
  assert(Array.isArray(args) && args.every(value => typeof value === 'string'));
  const selected = args.filter(value => value.startsWith('src/'));
  assert(selected.length > 0 && new Set(selected).size === selected.length &&
    selected.every(value => value === 'src/platform_native/http_client' || nativeCoreHttpTestFiles.includes(value)),
  'Core HTTP selection must retain only its existing peer-owned cases');
  assert(!args.includes('--target'), 'Core retains its original Native target');
  return args;
}

const residentSourceDirectory = 'src/platform_native/remote_resident_source_compute_tests';
// Packages owning a case that needs the HTTP peer, resident Source or scoped
// allocation fixture. Only the Darwin partitions prepare those fixtures.
export const nativeCorePhysicalDirectories = Object.freeze([...new Set([
  'src/platform_native/http_client', residentSourceDirectory,
  ...[...nativeScopedTestFiles, ...nativeCoreHttpTestFiles].map(file => file.slice(0, file.lastIndexOf('/'))),
])].sort());
const selectedGeometryFiles = new Set([
  'src/cmd/native_client/local_command_business_wbtest.mbt',
  'src/cmd/native_client/local_command_installed_profile_wbtest.mbt',
]);

// Keep each package's original test drivers together: splitting individual
// cases would compile the same large generated C executable on both runners.
// Separate the measured large packages, then balance other compiler units and
// case counts. This is not a time estimate.
export function nativeCoreOrdinaryPartitions(args: readonly string[], paths: readonly string[], records: readonly CompilerRecord[],
  count = 2, {measuredCompilerWeights = false} = {}): OrdinaryPartition[] {
  assert.equal(typeof measuredCompilerWeights, 'boolean', 'Invalid Native compiler scheduling selection');
  assert(Number.isSafeInteger(count) && count >= 2 && count <= 16,
    'Invalid Native ordinary partition count');
  assert(Array.isArray(args) && args.every(value => typeof value === 'string'));
  assert(Array.isArray(paths) && new Set(paths).size === paths.length);
  const groups = new Map<string, CompilerGroup>(), identities = new Set<string>(), owners = new Map<string, string>();
  for (const record of records) {
    const identity = JSON.stringify(record.entry);
    assert(!identities.has(identity), 'Duplicate original Native partition case');
    identities.add(identity);
    assert(typeof record.directory === 'string' && typeof record.source === 'string');
    assert(paths.includes(record.directory) || paths.includes(record.source),
      'Native partition case has no original selected input');
    const path = paths.includes(record.directory) ? record.directory : record.source;
    assert(!owners.has(path) || owners.get(path) === record.directory, 'Ambiguous Native input owner');
    owners.set(path, record.directory);
    if (!groups.has(record.directory)) groups.set(record.directory,
      {directory: record.directory, drivers: new Set(), cases: 0, records: []});
    const group = groups.get(record.directory)!;
    group.drivers.add(record.entry[0]);
    group.cases += record.benchmark ? 0 : 1;
    group.records.push(record);
  }
  assert([...groups.values()].filter(group => group.cases > 0).length >= count,
    'Enough nonempty Native ordinary package partitions required');
  // Seed the four-way plan with the measured large compiler units. Keeping
  // their whole packages separate avoids concentrating them by driver count;
  // all remaining packages retain the existing driver/case balance.
  const largeCompilerUnit = (group: CompilerGroup) => count === 4 &&
    (group.directory === 'src/canonical_value' || group.directory === 'src/query_integration' ||
      group.directory === 'src/cmd/native_client');
  const weighted = measuredCompilerWeights && count === 2;
  const weight = (group: CompilerGroup) => (nativeCoreCompilerWeights as Readonly<Record<string, number>>)[group.directory] ?? 20 * group.drivers.size;
  const partitions = Array.from({length: count}, () => ({weight: 0, drivers: 0, cases: 0, directories: new Set<string>()}));
  for (const group of [...groups.values()].sort((a, b) =>
    (weighted ? weight(b) - weight(a) : 0) ||
    Number(largeCompilerUnit(b)) - Number(largeCompilerUnit(a)) ||
    b.drivers.size - a.drivers.size || b.cases - a.cases ||
    (a.directory < b.directory ? -1 : a.directory > b.directory ? 1 : 0))) {
    const selected = partitions.reduce((a, b) => {
      if (weighted && a.weight !== b.weight) return a.weight < b.weight ? a : b;
      return a.drivers < b.drivers || a.drivers === b.drivers && a.cases <= b.cases ? a : b;
    });
    selected.weight += weight(group);
    selected.drivers += group.drivers.size;
    selected.cases += group.cases;
    selected.directories.add(group.directory);
  }
  const result = partitions.map(partition => ({
    args: [...args, ...paths.filter(path => partition.directories.has(owners.get(path)!))],
    cases: partition.cases,
  }));
  const selectedPaths = result.flatMap(partition => partition.args.slice(args.length));
  assert.equal(selectedPaths.length, paths.length, 'Native partition omitted an original input');
  assert.equal(new Set(selectedPaths).size, paths.length, 'Native partitions overlap');
  assert(result.every(partition => partition.cases > 0), 'Empty Native ordinary partition');
  assert.equal(result.reduce((sum, partition) => sum + partition.cases, 0),
    records.filter(record => !record.benchmark).length);
  return result;
}

export function nativeCorePartitionProfiles(profiles: NativeProfiles, value: string | undefined,
  {hostedDarwin = false} = {}): NativeProfiles {
  assert.equal(typeof hostedDarwin, 'boolean', 'Invalid hosted Darwin profile selection');
  if (value === undefined || value === '') return profiles;
  const match = /^([1-8])\/(2|4|8)$/u.exec(value);
  const physical = nativeCorePhysicalProfiles.includes(value);
  assert(physical || match && Number(match[1]) <= Number(match[2]), 'Invalid Native Core partition');
  const empty: NativeProfiles = {...profiles, ordinary: {args: null, cases: 0},
    http: {args: null, cases: 0}, source: {args: null, cases: 0},
    scoped: {args: null, cases: 0, tests: []}, physicalCases: 0, repeatedGeometryCases: 0};
  if (Object.hasOwn(nativeCoreScopedCiProfiles, value)) {
    const allocation = nativeCoreScopedCiProfiles[value as keyof typeof nativeCoreScopedCiProfiles];
    const tests = profiles.scoped.tests.filter(test => nativeCoreScopedAllocationProfile(test.source) === allocation);
    assert(tests.length > 0, 'Empty Native scoped allocation partition');
    const sources = new Set(tests.map(test => test.source));
    const args = profiles.scoped.args?.filter(arg => !arg.startsWith('src/') || sources.has(arg));
    assert(args && [...sources].every(source => args.includes(source)), 'Missing original scoped compiler input');
    const repeatedGeometryCases = tests.filter(test => selectedGeometryFiles.has(test.source)).length;
    return {...empty, scoped: {args, cases: tests.length, tests},
      physicalCases: tests.length - repeatedGeometryCases, repeatedGeometryCases};
  }
  if (physical) {
    assert(profiles[value as 'http' | 'source' | 'scoped'].cases > 0 && profiles[value as 'http' | 'source' | 'scoped'].args?.length! > 0,
      'Empty Native physical partition');
    return {...empty, [value]: profiles[value as 'http' | 'source' | 'scoped'],
      ...(value === 'scoped' ? {physicalCases: profiles.physicalCases,
        repeatedGeometryCases: profiles.repeatedGeometryCases} : {})};
  }
  assert.equal(profiles.ordinary.partitions?.length, Number(match![2]), 'Missing Native Core partitions');
  const ordinary = profiles.ordinary.partitions![Number(match![1]) - 1];
  assert(ordinary.cases > 0 && ordinary.args?.length > 0, 'Empty Native Core partition');
  if (value === '1/2' && hostedDarwin) {
    assert(profiles.http.cases > 0 && profiles.http.args?.length! > 0,
      'Hosted Darwin ordinary owner must retain the original HTTP profile');
    return {...empty, ordinary, http: profiles.http};
  }
  // Preserve the old two-runner local interface. Hosted Darwin keeps HTTP
  // with its first ordinary job and gives Source/scoped their original owners.
  return value === '1/2' ? {...profiles, ordinary} : {...empty, ordinary};
}

// These original reference producers compile the large Client Host test
// driver. Only its assigned ordinary job and its scoped consumers need them;
// HTTP/Source jobs use their existing independently owned peer environments.
export function nativeCoreCheckpointRequired(profiles: {
  ordinary: Pick<NativeProfiles['ordinary'], 'args'>;
  scoped: Pick<NativeProfiles['scoped'], 'tests'>;
}) {
  return profiles.ordinary.args?.some(value => value === 'src/platform_native/client_host' ||
    value.startsWith('src/platform_native/client_host/')) === true ||
    profiles.scoped.tests.some(test => test.source.startsWith('src/platform_native/client_host/'));
}

function partitionProfiles(args: readonly string[], records: readonly CompilerRecord[],
  ordinaryPartitions: boolean | number, compilerDirectories: ReadonlySet<string>, measuredCompilerWeights = false): NativeProfiles {
  const scopedFiles = new Set(nativeScopedTestFiles);
  const physical = records.filter(record => scopedFiles.has(record.source));
  // These existing transport cases require the real mTLS/bearer peers from
  // the HTTP harness. Do not inject its optional environment into other Core
  // packages, or count a missing environment as transport execution.
  const httpFiles = new Set(nativeCoreHttpTestFiles);
  const http = records.filter(record => record.directory === 'src/platform_native/http_client' ||
    httpFiles.has(record.source));
  const source = records.filter(record => record.directory === residentSourceDirectory);
  const ordinary = records.filter(record => !scopedFiles.has(record.source) &&
    record.directory !== residentSourceDirectory && record.directory !== 'src/platform_native/http_client' &&
    !httpFiles.has(record.source));
  const runnable = (records: readonly CompilerRecord[]) => records.filter(record => !record.benchmark).length;
  const geometry = ordinary.filter(record => !record.benchmark && selectedGeometryFiles.has(record.source));
  assert.equal(ordinary.length + physical.length + http.length + source.length, records.length);
  const affected = new Set([...physical, ...source, ...http].map(record => record.directory));
  {
    // Moon directory inputs include nested test packages. Use the parent's
    // original files when another package lives below it, rather than compile
    // or execute that child's cases again on the parent's runner.
    const directories = [...new Set([...compilerDirectories, ...records.map(record => record.directory)])];
    for (const directory of directories) if (directories.some(other =>
      other.startsWith(directory === '.' ? '' : directory + '/'))) affected.add(directory);
  }
  const ordinaryPaths = [...new Set(ordinary.map(record =>
    affected.has(record.directory) ? record.source : record.directory))];
  const selectedRecords = records.filter(record =>
    scopedFiles.has(record.source) || selectedGeometryFiles.has(record.source));
  const selectedPaths = [...new Set(selectedRecords.map(record => record.source))];
  const tests = selectedRecords.filter(record => !record.benchmark).map(record => {
    const {index, name} = record.entry[2];
    assert(Number.isSafeInteger(index) && index >= 0, 'Original compiler case index required');
    const usesCaseName = typeof name === 'string' && (record.source === nativeCanonicalSavedPolicyTestFile ||
      nativeCoreScopedNamedTimingCase(record.source, name));
    return {source: record.source, index, ...(usesCaseName ? {name} : {})};
  });
  assert.equal(new Set(tests.map(({source, index}) => JSON.stringify([source, index]))).size, tests.length,
    'Selected physical case must retain a unique original file/index');
  // Empty PATH would run the whole project, never an empty profile.
  return {
    ordinary: {args: ordinaryPaths.length ? [...args, ...ordinaryPaths] : null,
      cases: runnable(ordinary), ...(ordinaryPartitions ? {
        partitions: nativeCoreOrdinaryPartitions(args, ordinaryPaths, ordinary,
          ordinaryPartitions === true ? 2 : ordinaryPartitions, {measuredCompilerWeights}),
      } : {})},
    http: {args: http.length ? [...args, ...new Set(http.map(record =>
      record.directory === 'src/platform_native/http_client' ? record.directory : record.source))] : null,
      cases: runnable(http)},
    source: {args: source.length ? [...args, residentSourceDirectory] : null, cases: runnable(source)},
    scoped: {args: selectedPaths.length ? [...args, ...selectedPaths] : null,
      cases: runnable(physical) + geometry.length, tests},
    physicalCases: runnable(physical),
    repeatedGeometryCases: geometry.length,
    uniqueCases: records.length,
    ...(records.length !== runnable(records)
      ? {benchmarkDeclarations: records.length - runnable(records)} : {}),
  };
}

export function nativeCoreTestSelection(repository: string, args: readonly string[],
  options: CompilerOptions & {partitionProfiles: true}): ProfiledSelection;
export function nativeCoreTestSelection(repository: string, args: readonly string[], options?: CompilerOptions): NativeSelection;
export function nativeCoreTestSelection(repository: string, args: readonly string[], options: CompilerOptions = {}) {
  return compilerTestSelection(repository, args, options, 'native', false);
}

function runnableCompilerCase(record: CompilerRecord) {
  return !record.benchmark && !record.entry[2].attrs?.includes('skip');
}

// Portable selection uses the same bounded compiler metadata reader. A driver
// can contain only benchmarks or no cases; neither establishes test execution.
export function portableMoonTestCount(repository: string, args: readonly string[], target: string, options: CompilerOptions = {}) {
  assert(['js', 'wasm'].includes(target), 'Portable test metadata target required');
  return compilerTestSelection(repository, args, options, target, true).runnableCases;
}

export function portableMoonTestFiles(repository: string, args: readonly string[], target: string, options: CompilerOptions = {}) {
  assert(['js', 'wasm'].includes(target), 'Portable test metadata target required');
  const {records} = compilerTestSelection(repository, args, {...options, includeRecords: true}, target, true);
  assert(records, 'Missing original portable test inventory');
  return records.filter(runnableCompilerCase);
}

export function nativeCoreFocusedTestCount(repository: string, args: readonly string[], options: CompilerOptions = {}) {
  return compilerTestSelection(repository, args, options, 'native', true).runnableCases;
}

// Discovery DATA only. A file input can still produce a whole package driver;
// callers must select and verify the actual executed cases independently.
export function nativeCoreTestCaseInventory(repository: string, args: readonly string[], options: CompilerOptions = {}) {
  return compilerTestSelection(repository, args, {...options, includeRecords: true}, 'native', true) as Required<CountResult>;
}

function compilerTestSelection(repository: string, args: readonly string[],
  options: CompilerOptions, target: string, countOnly: false): NativeSelection;
function compilerTestSelection(repository: string, args: readonly string[],
  options: CompilerOptions, target: string, countOnly: true): CountResult;
function compilerTestSelection(repository: string, args: readonly string[], {
  env = process.env, execute = execFileSync, partitionProfiles: splitProfiles = false,
  ordinaryPartitions = false, timeoutMs = 60_000, now = Date.now, executionPackages,
  allowNestedFileInputs = false, measuredCompilerWeights = false, includeRecords = false,
}: CompilerOptions = {}, target: string, countOnly: boolean): NativeSelection | CountResult {
  assert.equal(typeof measuredCompilerWeights, 'boolean', 'Invalid Native compiler scheduling selection');
  assert(!countOnly || (!splitProfiles && !ordinaryPartitions && executionPackages === undefined));
  assert(!ordinaryPartitions || splitProfiles, 'Native partitions require original profile discovery');
  assert(executionPackages === undefined || splitProfiles, 'Dependency selection requires original Native profiles');
  assert(typeof allowNestedFileInputs === 'boolean' && (!allowNestedFileInputs ||
    splitProfiles && executionPackages !== undefined), 'Nested Native file inputs require an explicit package scope');
  assert(Number.isSafeInteger(timeoutMs) && timeoutMs > 0 && timeoutMs <= 2147483647,
    'Native metadata timeout must be a finite positive timer duration');
  assert.equal(typeof now, 'function');
  repository = realpathSync(repository);
  let observed = now();
  assert(Number.isSafeInteger(observed) && observed >= 0);
  const deadline = observed + timeoutMs;
  assert(Number.isSafeInteger(deadline));
  const remaining = () => {
    const current = now();
    assert(Number.isSafeInteger(current) && current >= observed,
      'Native metadata clock cannot move backwards');
    observed = current;
    const timeout = deadline - current;
    assert(timeout > 0, 'Native test metadata discovery deadline exhausted');
    return timeout;
  };
  const run = (values: string[]) => {
    const result = execute('moon', values, {cwd: repository, env, encoding: 'utf8',
      timeout: remaining(), maxBuffer: 64 * 1024 ** 2});
    remaining();
    return result;
  };
  const discover = (paths: readonly string[]) => {
    const plan = run(['test', '--target', target, ...args, ...paths, '--dry-run']);
    const drivers = new Map<string, Driver>();
    for (const line of plan.split('\n')) {
      if (!line.includes(' generate-test-driver ')) continue;
      const parsed = parseCommands(line);
      assert.equal(parsed.reason, null);
      assert.equal(parsed.commands.length, 1);
      const command = parsed.commands[0].argv;
      assert.equal(basename(command[0]), 'moon');
      assert.equal(command[1], 'generate-test-driver');
      const value = (option: string) => {
        assert.equal(command.filter(arg => arg === option).length, 1);
        const result = command[command.indexOf(option) + 1];
        assert(result); return result;
      };
      assert.equal(value('--target'), target);
      const key = JSON.stringify([value('--pkg-name'), value('--driver-kind')]);
      assert(!drivers.has(key), 'Duplicate Native test driver');
      drivers.set(key, {command, metadata: resolve(repository, value('--output-metadata')),
        output: value('--output-driver')});
    }
    assert(countOnly || drivers.size > 0, 'No compiler-owned Native test drivers');
    return drivers;
  };
  const full = discover([]), packages = new Set<string>(), cases: CompilerCase[] = [],
    records: CompilerRecord[] = [], compilerDirectories = new Set<string>();
  const scratch = realpathSync(mkdtempSync(join(tmpdir(), 'actql-native-test-metadata-')));
  let complete = false, ordinal = 0;
  try {
    for (const [key, driver] of full) {
      // Keep the original command for exact full/selected comparison. Only this
      // metadata invocation's two output destinations move to private scratch;
      // rewriting a byte-identical real test driver invalidates Moon's C cache.
      // Driver kind/package pairs are unique even when they have no cases.
      const privateDirectory = join(scratch, String(ordinal++));
      mkdirSync(privateDirectory, {mode: 0o700});
      const command = driver.command.slice(1);
      const metadataPath = join(privateDirectory, basename(driver.metadata));
      command[command.indexOf('--output-driver') + 1] = join(privateDirectory, basename(driver.output));
      command[command.indexOf('--output-metadata') + 1] = metadataPath;
      // Never execute the other dry-run commands: no package build, C or link.
      run(command);
      const metadata = JSON.parse(readFileSync(metadataPath, 'utf8')) as {
        tests: Record<string, CompilerTest[]>;
        with_bench_args_tests?: Record<string, unknown[]>;
      };
      assert(metadata.tests && typeof metadata.tests === 'object' && !Array.isArray(metadata.tests));
      driver.cases = [];
      const sources = driver.command.slice(2).filter(arg => arg.endsWith('.mbt') && arg !== driver.output);
      if (splitProfiles) for (const source of sources) {
        const directory = relative(repository, dirname(realpathSync(resolve(repository, source)))).split(sep).join('/') || '.';
        assert(directory !== '..' && !directory.startsWith('../'));
        compilerDirectories.add(directory);
      }
      for (const [file, tests] of Object.entries(metadata.tests)) {
        assert(Array.isArray(tests));
        if (tests.length === 0) continue;
        const originals = sources.filter(path => basename(path) === file);
        assert.equal(originals.length, 1, 'Native test file must have one compiler input');
        const directory = relative(repository, dirname(realpathSync(resolve(repository, originals[0]))));
        assert(directory !== '..' && !directory.startsWith('..' + sep));
        packages.add(directory || '.');
        const source = relative(repository, realpathSync(resolve(repository, originals[0]))).split(sep).join('/');
        // The compiler lists benchmark declarations in tests as well, but
        // moon test does not run them. Preserve every opaque identity and path;
        // only required execution counts use the compiler's separate class.
        const benchmarks = metadata.with_bench_args_tests?.[file] ?? [];
        assert(Array.isArray(benchmarks));
        const benchmarkIdentities = new Set(benchmarks.map(value => JSON.stringify(value)));
        assert.equal(benchmarkIdentities.size, benchmarks.length);
        assert(benchmarks.every(value => tests.some(test => JSON.stringify(test) === JSON.stringify(value))),
          'Benchmark declaration must be the same original compiler test entry');
        for (const test of tests) {
          const entry: CompilerCase = [key, file, test];
          driver.cases.push(entry);
          records.push({entry, source, directory: directory || '.',
            benchmark: benchmarkIdentities.has(JSON.stringify(test))});
        }
      }
      cases.push(...driver.cases);
    }
    if (countOnly) {
      // Keep case identities opaque. Only the compiler's existing benchmark
      // class and explicit skip attribute are excluded from runnable counts.
      const runnableCases = records.filter(runnableCompilerCase).length;
      remaining(); complete = true;
      return {runnableCases, ...(includeRecords ? {records} : {})};
    }
    let executionScope: ExecutionScope | undefined, scopedInputs: string[] | undefined;
    if (executionPackages !== undefined) {
      assert(Array.isArray(executionPackages) && executionPackages.length > 0 &&
        new Set(executionPackages).size === executionPackages.length, 'Invalid Native dependency package inventory');
      for (const path of executionPackages) {
        assert(typeof path === 'string' && path.length > 0 && !path.startsWith('/') &&
          !path.split('/').some(part => !part || part === '.' || part === '..'), 'Foreign Native dependency path');
        const original = realpathSync(resolve(repository, path));
        assert.equal(relative(repository, original).split(sep).join('/'), path, 'Aliased Native dependency package');
      }
      const requested = new Set(executionPackages);
      const subset = records.filter(record => requested.has(record.directory));
      const preview = partitionProfiles(args, subset, false, compilerDirectories);
      if (allowNestedFileInputs) {
        // Preserve all selected original profiles when a parent directory has
        // an unselected nested package. The Linux common caller separately
        // refuses physical profiles before execution; full Darwin keeps them.
        scopedInputs = [...new Set((['ordinary', 'http', 'source', 'scoped'] as const).flatMap(name =>
          preview[name].args?.slice(args.length) ?? []))];
      }
      const ordinaryPaths = preview.ordinary.args?.slice(args.length) ?? [];
      const ordinaryPackages = new Set(subset.filter(record => runnableCompilerCase(record) &&
        (ordinaryPaths.includes(record.directory) || ordinaryPaths.includes(record.source))).map(record => record.directory));
      // A directory input includes nested packages. Keep the complete original
      // plan if the closure cannot express that boundary without changing any
      // compiler driver inputs or admitting an unrelated nested driver.
      const nestedOutside = [...compilerDirectories].some(directory => !requested.has(directory) &&
        executionPackages.some(parent => directory.startsWith(parent + '/')));
      // Existing partition balancing counts original driver/case inventory.
      // A skipped-only driver can win a partition even when two other packages
      // have runnable cases; test the actual assigned inputs before narrowing.
      const partitionCount = ordinaryPartitions === true ? 2 : ordinaryPartitions;
      const nonemptyPartitions = !ordinaryPartitions || ordinaryPackages.size >= (partitionCount as number) &&
        partitionProfiles(args, subset, ordinaryPartitions, compilerDirectories, measuredCompilerWeights).ordinary.partitions!.every(partition =>
          subset.some(record => runnableCompilerCase(record) &&
            (partition.args.slice(args.length).includes(record.directory) ||
              partition.args.slice(args.length).includes(record.source))));
      const admitted = subset.some(runnableCompilerCase) &&
        (!nestedOutside || allowNestedFileInputs) && nonemptyPartitions;
      executionScope = {packages:[...executionPackages].sort(), originalCases:cases.length,
        mode:admitted ? 'subset' : 'full-fallback',
        reason:admitted ? 'compiler-owned reverse dependency closure' : nestedOutside
          ? 'retain original inputs for an unselected nested Native package'
          : 'retain nonempty original Native cases and both ordinary partitions'};
      if (admitted) {
        records.splice(0, records.length, ...subset);
        cases.splice(0, cases.length, ...subset.map(record => record.entry));
        packages.clear(); for (const record of subset) packages.add(record.directory);
      }
      executionScope.selectedCases = cases.length;
    }
    assert(cases.length > 0, 'No compiler-owned Native test cases');
    const paths = executionScope?.mode === 'subset' && allowNestedFileInputs ? scopedInputs : [...packages];
    assert(Array.isArray(paths) && paths.length > 0, 'Nonempty original Native inputs required');
    const selected = discover(paths), selectedCases: CompilerCase[] = [];
    for (const [key, driver] of selected) {
      const original = full.get(key);
      assert(original, 'Foreign selected Native driver');
      assert.deepEqual(driver.command, original.command,
        'Selected Native driver inputs must retain their complete original case inventory');
      selectedCases.push(...original.cases!);
    }
    assert.deepEqual(selectedCases, cases, 'Native selection changed case identity or order');
    const result: NativeSelection = {args: [...args, ...paths], cases: cases.length, packages: paths.length,
      prunedDrivers: full.size - selected.size};
    if (executionScope) result.executionScope = executionScope;
    const benchmarks = records.filter(record => record.benchmark).length;
    if (benchmarks) result.benchmarkDeclarations = benchmarks;
    if (splitProfiles) result.profiles = partitionProfiles(args, records, ordinaryPartitions, compilerDirectories, measuredCompilerWeights);
    if (ordinaryPartitions) {
      const ownedDrivers = new Set();
      for (const partition of result.profiles!.ordinary.partitions!) {
        const paths = partition.args.slice(args.length);
        const assigned = records.filter(record => paths.includes(record.directory) || paths.includes(record.source));
        const packages = new Set(assigned.map(record => JSON.parse(record.entry[0])[0]));
        const drivers = discover(paths);
        assert(drivers.size > 0, 'Empty compiler-owned Native partition');
        for (const [key, driver] of drivers) {
          const original = full.get(key);
          assert(original, 'Foreign compiler-owned Native partition driver');
          assert(!ownedDrivers.has(key), 'Native partition compiles an overlapping original driver');
          ownedDrivers.add(key);
          assert.deepEqual(driver.command, original.command,
            'Native partition changed original compiler driver inputs');
          // A blackbox-only package can also have an empty internal driver.
          // Its original package identity still belongs to this runner; no
          // source-directory guess may reject it or admit another package.
          assert(packages.has(JSON.parse(key)[0]),
          'Native partition selected a foreign or nested package driver: ' + key);
        }
        assert(assigned.every(record => drivers.has(record.entry[0])),
          'Native partition omitted an original compiler case driver');
        partition.drivers = [...drivers.keys()];
      }
    }
    remaining();
    complete = true;
    return result;
  } finally {
    // Every compiler child above is synchronous and reaped. Preserve failed
    // discovery for diagnosis; never adopt or remove the real build outputs.
    if (complete) rmSync(scratch, {recursive: true});
    else console.error('Native metadata discovery failed; scratch kept: ' + scratch);
  }
}
