import assert from 'node:assert/strict';
import {copyFile, mkdir, readFile, realpath, writeFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {basename, dirname, join, relative, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import type {HostCapacityPolicy} from '@actql/node';
import {duckDbQueryJournalRecords} from './public-query-cases.mjs';
import {canonicalText} from '../check-canonical-json.mjs';
import {inspectNativeLocalSourceFixture, residentSourceFixturePermission as permission,
  selectFixtureCompute, writeFiniteSourcePolicyFixture} from '../test-native-local-source-result.mjs';
import {adoptNativeLocalForTest, nativeSourceResultStore} from './native-local-adoption.mjs';

type OpenInput = {
  directory: string;
  database: string;
  schema: string;
  table: string;
  alias?: string;
  capacity?: HostCapacityPolicy;
  checkedEnvironment?: CheckedEnvironment;
  sourceRead?: 'allow' | 'deny';
  reverseSourceFields: boolean;
  resultNames?: string[];
  cancellation?: boolean;
  store?: {capacityBytes: number; maxObjects: number; maxResultBytes: number};
  standardResultStore?: boolean;
  requestMemory?: import('../test-native-local-source-result.mjs').FixtureRequestMemory;
};

type DuckDbSource = Pick<OpenInput, 'database' | 'schema' | 'table'> & {
  alias?: string; sourceRef?: string;
  acquisitionPlanning?:
    | {policy: 'priority'; priority: ('nativeQuery' | 'broadQuery')[]}
    | {policy: 'estimatedLatency'; candidates: object};
};
type CheckedEnvironment = Awaited<ReturnType<typeof inspectNativeLocalSourceFixture>>['environment'];
export type AdoptedDuckDbSources = Omit<OpenInput, keyof DuckDbSource | 'reverseSourceFields'> & {
  sources: readonly [DuckDbSource, ...DuckDbSource[]];
  reverseSourceFields?: boolean;
  configuredHttps?: boolean;
  selectDuckDbCompute?: boolean;
  delegatedSource?: Readonly<{sourceRefs: readonly string[]; answeringAuthority: string; outcome?: 'delegate' | 'deny'}>;
  searchLimits?: Partial<{
    max_offers: number | null; max_strategies: number | null; max_work: number | null; max_revisions: number | null;
  }>;
  environment?: NodeJS.ProcessEnv;
};

export function adoptNativeDuckDbQueryFixture({database, schema, table, alias, ...options}: OpenInput, packageDirectory: string) {
  return adoptNativeDuckDbSources({...options, sources: [{database, schema, table, alias}]}, packageDirectory);
}

export function adoptedDuckDbSourceAccount(sourceRefs: readonly string[], resultNames: readonly string[],
  {cancellation = false, sourceRead = 'allow', delegatedRefs = [], delegatedOutcome = 'delegate'}: {
    cancellation?: boolean; sourceRead?: 'allow' | 'deny'; delegatedRefs?: readonly string[];
    delegatedOutcome?: 'delegate' | 'deny';
  } = {}) {
  const directReadRefs = sourceRefs.filter(ref => !delegatedRefs.includes(ref)).sort();
  return {version: 'actql-execution-account-config/0.1', account_id: 'operator', entries: [
    ...(cancellation ? [permission('cancel', 'run', 'cancel')] : []),
    permission('publish', 'run', ['publish', 'submit']),
    {...permission('read-result', 'result/main', 'read'),
      resource: {any_of: resultNames.map(name => 'result/' + name)}},
    permission('read-run', 'run', 'read'),
    ...(directReadRefs.length === 0 ? [] : [{...permission('read-source', directReadRefs[0], 'read'),
      outcome: sourceRead, resource: {any_of: directReadRefs}}]),
    ...(delegatedRefs.length === 0 ? [] : [{...permission('read-source-delegated', delegatedRefs[0]!, 'read'),
      resource: {any_of: [...delegatedRefs].sort()}, outcome: delegatedOutcome}]),
    permission('write-source', 'duckdb-acquired', 'write'),
  ]};
}

export async function adoptNativeDuckDbSources(options: AdoptedDuckDbSources,
packageDirectory: string, duckdbPackage?: string) {
  const {runtime, configurationDirectory} = await writeNativeDuckDbSources(options, packageDirectory, duckdbPackage);
  await adoptNativeLocalForTest({runtime, directory: options.directory, configurationDirectory,
    environment: options.environment});
  return join(configurationDirectory, 'account.json');
}

export async function writeNativeDuckDbSources({directory, sources, checkedEnvironment, capacity, reverseSourceFields,
  resultNames = ['main'], cancellation = false, sourceRead = 'allow', store, standardResultStore, requestMemory,
  configuredHttps, searchLimits, delegatedSource, selectDuckDbCompute = false}: AdoptedDuckDbSources,
packageDirectory: string, duckdbPackage = join(packageDirectory, 'package.json'),
artifactDirectory = join(packageDirectory, '_build/local-runtime')) {
  const runtime = await realpath(artifactDirectory);
  const artifact = JSON.parse(await readFile(join(runtime, 'artifact.json'), 'utf8'));
  const duckdbApi = createRequire(createRequire(duckdbPackage).resolve('@duckdb/node-api'));
  const nativeBinding = createRequire(duckdbApi.resolve('@duckdb/node-bindings'));
  const {platform, arch} = process;
  const component = nativeBinding.resolve(`@duckdb/node-bindings-${platform}-${arch}/package.json`);
  const library = join(dirname(component), platform === 'darwin' ? 'libduckdb.dylib' : 'libduckdb.so');
  const configurationDirectory = join(directory, 'source');
  await mkdir(configurationDirectory, {recursive: true, mode: 0o700});
  const {runOriginal: run, readOriginal: read, sourceOriginal: source, environment: defaultEnvironment} =
    await inspectNativeLocalSourceFixture();
  const environment = checkedEnvironment ?? defaultEnvironment;
  if (store !== undefined) {
    run.native.run.store_capacity_bytes = store.capacityBytes;
    run.native.run.store_objects = store.maxObjects;
    run.native.run.result_payload_bytes = store.maxResultBytes;
  } else if (standardResultStore) {
    // Packed cohorts retain multiple Runs in the same Store with the original Node limits.
    run.native.run.store_capacity_bytes = nativeSourceResultStore.capacityBytes;
    run.native.run.store_objects = nativeSourceResultStore.maxObjects;
  }
  const resident = source.native.source;
  if (searchLimits !== undefined) resident.search = {...resident.search, ...searchLimits};
  const bindings = sources.map(({database, schema, table, sourceRef = resident.source_ref, acquisitionPlanning}) => {
    const contract = environment.connector_capabilities.find(entry => entry.source_ref === sourceRef)?.source_contract_cid;
    assert(typeof contract === 'string', sourceRef);
    return {source_ref: sourceRef, source_contract_cid: contract,
      database_file: basename(database), memory_bytes: resident.memory_bytes, schema, table,
      ...(acquisitionPlanning === undefined ? {} : {acquisition_planning: acquisitionPlanning})};
  });
  const [primary, ...additional] = bindings;
  Object.assign(resident, primary);
  resident.engine.library = library;
  if (additional.length) resident.additional_sources = additional;
  const queryAliases = sources.flatMap(({alias}, index) => {
    if (alias === undefined) return [];
    const binding = bindings[index];
    const view = environment.source_views.find(entry => entry.contract_cid === binding.source_contract_cid);
    assert(view, binding.source_ref);
    return [{name: alias, source_ref: binding.source_ref,
      schema_contract_cid: (view.output as {schema: {cid: string}}).schema.cid}];
  });
  if (queryAliases.length) Object.assign(resident, {query_aliases: queryAliases});
  if (requestMemory) run.native.run.request_memory = {retained_bytes: requestMemory.retainedBytes,
    execution_bytes: requestMemory.executionBytes};
  if (selectDuckDbCompute) run.native.run.compute_engine = selectFixtureCompute(resident, library);
  const written = await writeFiniteSourcePolicyFixture({artifactDirectory: runtime, artifact, root: directory,
    sourceDirectory: configurationDirectory, run, read, source, configured: environment,
    environmentName: 'environment.json', capacity, configuredHttps});
  const {data_policy_cids: _, ...resultRead} = read.native.result_read;
  const retained = {...resultRead, accepted_run_policy: true, result_names: [...resultNames].sort()};
  const delegatedRefs = delegatedSource?.sourceRefs ?? [];
  assert(delegatedRefs.every(ref => bindings.some(binding => binding.source_ref === ref)));
  const account = adoptedDuckDbSourceAccount(bindings.map(binding => binding.source_ref),
    retained.result_names, {cancellation, sourceRead, delegatedRefs, delegatedOutcome: delegatedSource?.outcome});
  const boundSource = reverseSourceFields ? Object.fromEntries(Object.entries(resident).reverse()) : resident;
  const documents = {
    'account.json': canonicalText(account),
    'config.json': canonicalText({version: 'actql-config/0.1', account_config: 'account.json', native: {
      check_environment: {file: 'environment.json', evidence_bundle_cid: written.environmentCid},
      local: {account_id: 'operator', principal: 'operator', connection: 'cli',
        state_parent: directory, state_name: 'state', managed_root: directory,
        sqlite_library: written.sqlite, signature_library: written.crypto,
        submission_ttl_ms: 86400000, journal_record_limit: duckDbQueryJournalRecords, journal_snapshot_bytes: 8388608,
        installation_files: [...written.files, 'read-installation.json', 'run-installation.json', 'source-installation.json'].sort(),
        run_policy_profile_file: 'profile.json', source_file: 'source-installation.json',
        run_file: 'run-installation.json', read_file: 'read-installation.json',
        ...(delegatedSource === undefined ? {} : {source_acquisition_answering_authorities:
          delegatedRefs.toSorted().map(source_ref => ({
            source_ref, answering_authorities: [delegatedSource.answeringAuthority],
          }))})},
    }}),
    'read-installation.json': canonicalText({...read, native: {...read.native, result_read: retained}}),
    'run-installation.json': canonicalText(run),
    // The schema/table are physical identifiers. Preserve their exact spelling.
    'source-installation.json': JSON.stringify({...source, native: {...source.native, source: boundSource}}),
  };
  await mkdir(join(directory, run.native.run.store_name), {mode: 0o700});
  for (const database of new Set(sources.map(source => source.database))) {
    await copyFile(database, join(directory, basename(database)));
  }
  await Promise.all(Object.entries(documents).map(([name, bytes]) =>
    writeFile(join(configurationDirectory, name), bytes, {flag: 'wx'})));
  return {runtime, configurationDirectory};
}

// The parent harness invokes only setup from the checkout. Submissions and
// result reads run against the external installation.
if (process.argv[1] !== undefined && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const [argument, duckdbPackage] = process.argv.slice(2);
  assert(argument);
  const installation = process.cwd();
  const request: OpenInput | AdoptedDuckDbSources = JSON.parse(argument);
  const databases = 'sources' in request ? request.sources.map(source => source.database) : [request.database];
  for (const path of [request.directory, ...databases]) {
    const child = relative(installation, path);
    assert(child && !child.startsWith('..') && !child.startsWith('/'));
  }
  const packageDirectory = join(installation, 'node_modules/@actql/local-node');
  if ('sources' in request) await adoptNativeDuckDbSources(request, packageDirectory, duckdbPackage);
  else await adoptNativeDuckDbQueryFixture(request, packageDirectory);
}
