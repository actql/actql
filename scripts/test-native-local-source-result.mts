// Prepared public CLI acceptance. This command never builds an executable or
// falls back to the Node Host. Run only with an allocated verification window.
import assert from 'node:assert/strict';
import {spawnSync, type SpawnSyncReturns} from 'node:child_process';
import {createHash} from 'node:crypto';
import {copyFile, mkdir, readFile, rename, stat, unlink, writeFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {isAbsolute, join, resolve} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {fileURLToPath} from 'node:url';
import {admitNativeArtifact} from './native-cli-release.mjs';
import {createOwnedScratch} from './owned-scratch.mjs';
import {checkoutState} from './packed-client-packages.mjs';
import {platformKey} from '../packages/native-cli/bin/actql.mjs';
import {admitInstalledLocalRuntime, readLocalRuntimeMember} from '../packages/native-cli/lib/local-runtime.mjs';
import {canonicalText, verifyIdentity} from './check-canonical-json.mjs';
import {inspectNativeLocalJournal, assertNativeLocalJournalUnchanged} from './native-local-journal-observation.mjs';
import {stopNativePublicationAtCommit} from './native-save-cancellation-scenario.mjs';
import {nativeFiniteRunPolicyFixture, nativeFixtureContractCid, numericPublicationCapacity, numericResultStore} from './fixtures/native-finite-run-policy.mjs';
import localSqliteFormat from './local-sqlite-format.json' with {type: 'json'};

import type {DuckDBInstance as DuckDbConstructor} from '@duckdb/node-api';
import type {WireDeliveryAttempt, WireDeliveryRecord, WireHostReleaseReceipt} from '../packages/client-wire/publication.generated.js';
import type {JsonValue} from './historical-json.mjs';

type JsonObject = Record<string, JsonValue>;
type PublishedContract = {kind: string; cid: string; body: JsonObject};
type Environment = JsonObject & {evidence_bundle_cid: string; contract_registry: PublishedContract[];
  connector_catalogs: (JsonObject & {connector_id: string; contracts: PublishedContract[]})[];
  connector_capabilities: (JsonObject & {source_ref: string; capability_contract_cids: string[]})[];
  source_views: (JsonObject & {connector_id: string; contract_cid: string})[];
  schema_snapshots: {source_data_policy_cid: string}[]};
type Expected = {rows: JsonObject[]; columns: string[]; schema: JsonObject; resultName: string;
  fixtureRows: {id: number; amount: number | null}[]};
type SourceBinding = {source_ref: string; source_contract_cid: string; database_file: string;
  memory_bytes: number; schema: string; table: string};
type SourceRate = {fixed_ms: number; per_row_ms: number};
type SourceFixture = {native: {source: SourceBinding & {engine: {registration: string; library: string};
  contracts: {query: string; evidence: string};
  dispatch: JsonObject; imports: JsonObject; transfer_bytes: number; execution_bytes: number;
  estimates: {local_rates: SourceRate[]; native_rates: SourceRate[]; native_capacity: {execution_bytes: number}}[];
  search: {max_offers?: number | null; max_strategies?: number | null;
    max_work?: number | null; max_revisions?: number | null};
  ledger: {attempts: number; retained_bytes: number; execution_bytes: number}; additional_sources?: SourceBinding[]}}};
type FixtureComputeSettings = Pick<SourceFixture['native']['source'],
  'engine' | 'dispatch' | 'estimates' | 'search' | 'imports' | 'transfer_bytes' | 'execution_bytes'>;
type DistinctSources = 'forward' | 'reverse' | 'deny-right' | 'broad-right';
export type FixtureRequestMemory = Readonly<{retainedBytes: number; executionBytes: number}>;
type RunFixture = {native: {run: {retention_policy_wire: string; result_payload_bytes: number;
  store_name: string; store_authority_cid: string; store_capacity_bytes?: number; store_objects?: number;
  request_memory?: {retained_bytes: number; execution_bytes: number};
  compute_engine?: FixtureComputeSettings;
  source_free?: {registry: string; values: string; fragment: string; ordered?: string;
    result_policy_cid: string; result_policy_wire: string; values_max_rows?: number; max_work?: number}}}};
type ReadFixture = {native: {result_read: {data_policy_cids: string[]; result_names: string[];
  formats: string[]; sink: string; max_bytes: number; max_uses: number; expires_at?: string;
  run_policy_profile_cid?: string; run_file?: string; retention_file?: string; store_file?: string}}};
type ArtifactInputs = {artifactDirectory: string; sourceSha: string; duckdbPackage: string;
  sqliteLibrary: string; cryptoLibrary: string; duckdbLibrary: string; multipleResults?: boolean;
  distinctSources?: DistinctSources};
type ExpectedResult = Pick<Expected, 'rows' | 'columns' | 'schema' | 'resultName'> & {unordered?: boolean};
type Journal = ReturnType<typeof inspectNativeLocalJournal>;
type Snapshot = Journal;
type Result = SpawnSyncReturns<string>;
type Invocation = {command: string[]; pid: number | null; status: number | null; signal: NodeJS.Signals | null;
  error: string | null; stdout: string; stderr: string; exitObservedAbsent: boolean};
type History = {history: string};
type Run = History & {ref: JsonObject; submissionRef: JsonObject; controlRevision: number; runDefinitionCid: string};
type Delivery = History & {ref: JsonObject; attempt: WireDeliveryAttempt; record: WireDeliveryRecord;
  hostReleaseReceipt: WireHostReleaseReceipt | null};
type Cancellation = {kind: string; history: string; ref: JsonObject; cancelRef: JsonObject; action: string;
  recordedControlRevision: number};
type SourcePlanSummary = {compiled_plan_cid: string; provider_io: number};
type ReadGrantUsage = {use_count: number; max_uses: number; delivery_attempt_cids: string[]};
type RetainedBinding = {version: string; result_fields: string[]; row_count: number; result_schema_cid: string;
  run_definition_cid: string; result_definition_cid: string; material_generation_cid: string};
type RetainedManifest = {result_manifest_cid: string; results: Record<string, {
  result_artifact_cid: string; result_definition_cid: string; logical_result_cid: string;
}>};
type AcceptanceRecord = {sourceSha: string; artifact: Awaited<ReturnType<typeof admitNativeArtifact>>;
  artifactManifestSha256: string; inputs: Awaited<ReturnType<typeof inspectNativeLocalSourceFixture>>['inputs'];
  commands: Invocation[]; checks: string[]; acceptance: boolean; scope: string;
  setup?: Omit<ArtifactInputs, 'artifactDirectory' | 'sourceSha' | 'multipleResults' | 'distinctSources'> & {databaseSha256: string};
  terminalCancellation?: Cancellation; afterCancellation?: Snapshot; beforeReads?: Snapshot;
  afterReads?: Snapshot; delivered?: Delivery[]; interrupted?: Delivery};

const repository = fileURLToPath(new URL('../', import.meta.url));
const fixtures = fileURLToPath(new URL('./fixtures/native-local-cli/', import.meta.url));
const hash = (bytes: string | Uint8Array) => createHash('sha256').update(bytes).digest('hex');
// Independent expectation identity: values are retained, with sorted keys only.
const canonical = (value: JsonValue): string => Array.isArray(value) ? `[${value.map(canonical).join(',')}]`
  : value !== null && typeof value === 'object'
    ? `{${Object.keys(value).sort().map(key => `${JSON.stringify(key)}:${canonical(value[key])}`).join(',')}}`
    : JSON.stringify(value);

// Check the authored original before any Native process. Do not silently repair
// its bytes: the shared Check Environment Owner requires canonical input.
export function verifyNativeLocalCheckEnvironmentOriginal(bytes: Buffer) {
  const environment: Environment = JSON.parse(bytes.toString('utf8'));
  const {evidence_bundle_cid, ...preimage} = environment;
  verifyIdentity(preimage, evidence_bundle_cid);
  assert(Buffer.from(canonicalText(environment), 'utf8').equals(Buffer.from(bytes)),
    'The original Check Environment must contain exact canonical bytes');
  return environment;
}

export function selectFixtureCompute(source: SourceFixture['native']['source'], library: string): FixtureComputeSettings {
  const {dispatch, estimates, search, imports, transfer_bytes, execution_bytes} = source;
  return {engine: {...source.engine, library}, dispatch, estimates, search, imports, transfer_bytes, execution_bytes};
}

export async function inspectNativeLocalSourceFixture(multipleResults = false) {
  const programName = multipleResults ? 'source-join-program.json' : 'source-program.json';
  const names = [programName, 'source-expected.json', 'source-environment.json',
    'source-installation.json', 'run-installation.json', 'read-installation.json'];
  const bytes = await Promise.all(names.map(name => readFile(join(fixtures, name))));
  const [program, expected, environment, sourceOriginal, runOriginal, readOriginal] =
    bytes.map(value => JSON.parse(value.toString('utf8'))) as [
      {results: JsonObject}, Expected, Environment, SourceFixture, RunFixture, ReadFixture
    ];
  verifyNativeLocalCheckEnvironmentOriginal(bytes[2]);
  const source = sourceOriginal.native.source, run = runOriginal.native.run;
  const read = readOriginal.native.result_read;
  const policy = environment.contract_registry.find(value => value.kind === 'data_policy');
  assert(policy, 'The actual Source Policy original is required');
  assert.equal(policy.body.classification, 'unknown', 'Do not declassify the Source');
  assert.equal(policy.body.source_ref, source.source_ref);
  assert.deepEqual(read.data_policy_cids, [policy.cid]);
  assert.equal(JSON.parse(run.retention_policy_wire).effective_data_policy_cid, policy.cid);
  const catalog = environment.connector_catalogs.find(value => value.connector_id === 'crm/main');
  assert(catalog);
  assert(catalog.contracts.some(value => value.cid === policy.cid && canonical(value) === canonical(policy)),
    'The checked Source catalog retains the same Policy original');
  assert.equal(environment.schema_snapshots[0].source_data_policy_cid, policy.cid);
  assert.deepEqual(expected.rows, [{id: 3}]);
  assert.deepEqual(expected.columns, ['id']);
  assert.deepEqual(expected.schema, {id: {type: 'number', nullable: false}});
  const expectedResults: ExpectedResult[] = multipleResults
    ? [{...expected}, {...expected, resultName: 'earlier', rows: [{id: 1}, {id: 2}, {id: 3}], unordered: true},
      {...expected, resultName: 'earlier_alias', rows: [{id: 1}, {id: 2}, {id: 3}], unordered: true}]
    : [expected];
  assert.deepEqual(Object.keys(program.results).sort(), expectedResults.map(result => result.resultName).sort());
  assert.equal(expected.resultName, 'answer');
  assert.deepEqual(read.result_names, [expected.resultName]);
  assert.deepEqual(read.formats, ['jsonl']);
  assert.equal(read.sink, 'stdout');
  assert.equal(read.max_bytes, run.result_payload_bytes);
  assert.equal(read.max_uses, 1);
  assert.equal(source.ledger.retained_bytes, 536870912);
  assert.equal(source.ledger.execution_bytes, 536870912);
  let readPolicyCid = policy.cid;
  if (multipleResults) {
    const policyName = 'source-join-policy.json';
    const policyBytes = await readFile(join(fixtures, policyName));
    const effective = JSON.parse(policyBytes.toString('utf8'));
    const view = environment.source_views.find(view => view.connector_id === catalog.connector_id);
    assert(view);
    const response = nativeFixtureContractCid({classification: 'unknown', minimum_classification: null,
      source_data_policy_cid: policy.cid, source_ref: source.source_ref, source_view_contract_cid: view.contract_cid,
      version: 'actql-source-response-policy/0.1'});
    // The two captures have the same response policy. The checked JOIN
    // publishes its derived policy with unknown provenance.
    assert.deepEqual(effective, {classification: 'unknown', source_data_policy_cids: [policy.cid],
      source_response_policy_cids: [response], unknown_provenance: true, version: 'actql-effective-data-policy/0.1'});
    readPolicyCid = nativeFixtureContractCid(effective);
    names.push(policyName);
    bytes.push(policyBytes);
  }
  return {expected, expectedResults, programName, environment, sourceOriginal, runOriginal, readOriginal,
    readPolicyCid,
    inputs: names.map((name, index) => ({name, bytes: bytes[index].length, sha256: hash(bytes[index])}))};
}

export async function installedDistinctSourceFixture(
  selected: Awaited<ReturnType<typeof inspectNativeLocalSourceFixture>>,
  order: DistinctSources,
) {
  const configured = structuredClone(selected.environment);
  const original = configured.connector_catalogs.find(item => item.connector_id === 'crm/main');
  assert(original);
  const view = configured.source_views[0];
  const source = selected.sourceOriginal.native.source;
  const oldPolicy = configured.contract_registry.find(item => item.kind === 'data_policy');
  assert(oldPolicy);
  const secondRef = 'connector://crm/other/r#v';
  const {cid: _, ...policyOriginal} = oldPolicy as PublishedContract & {id: string; version: string};
  const policyBody = {...policyOriginal, id: 'fixture-other-data-policy',
    body: {...oldPolicy.body, source_ref: secondRef}};
  const policy = {...policyBody, cid: nativeFixtureContractCid(policyBody)};
  const {contract_cid: _viewCid, ...viewOriginal} = view;
  const output = viewOriginal.output as JsonObject;
  const secondView = {...viewOriginal, connector_id: 'crm/other', output: {...output,
    data_policy: {id: policy.id, version: policy.version, cid: policy.cid}}};
  const viewCid = nativeFixtureContractCid(secondView);
  const secondViewOriginal = {...secondView, contract_cid: viewCid};
  const {catalog_cid: _catalogCid, ...catalogOriginal} = original as typeof original & {catalog_cid: string};
  const secondCatalog = {...catalogOriginal, connector_id: 'crm/other', source_views: [secondViewOriginal],
    contracts: original.contracts.map(value => value.cid === oldPolicy.cid ? policy : value)
      .toSorted((left, right) => left.cid.localeCompare(right.cid))};
  const sealedCatalog = {...secondCatalog, catalog_cid: nativeFixtureContractCid(secondCatalog)};
  const secondSnapshot = {...configured.schema_snapshots[0], source_ref: secondRef, source_contract_cid: viewCid,
    source_view_contract_cid: viewCid, source_data_policy_cid: policy.cid};
  const secondCapability = {...configured.connector_capabilities[0], source_ref: secondRef,
    source_contract_cid: viewCid, source_view_contract_cid: viewCid};
  configured.schema_snapshots.push(secondSnapshot);
  configured.connector_capabilities.push(secondCapability);
  configured.source_views.push(secondViewOriginal);
  configured.connector_catalogs.push(sealedCatalog);
  configured.contract_registry.push(policy);
  const sourceOriginal = structuredClone(selected.sourceOriginal);
  sourceOriginal.native.source.additional_sources = [{
    source_ref: secondRef, source_contract_cid: viewCid, database_file: 'other-records.duckdb',
    memory_bytes: source.memory_bytes, schema: source.schema, table: source.table,
  }];
  const responsePolicy = (ref: string, cid: string, contract: string) =>
    nativeFixtureContractCid({classification: 'unknown', minimum_classification: null,
      source_data_policy_cid: cid, source_ref: ref, source_view_contract_cid: contract,
      version: 'actql-source-response-policy/0.1'});
  const readPolicyCid = nativeFixtureContractCid({classification: 'unknown',
    source_data_policy_cids: [oldPolicy.cid, policy.cid].sort(),
    source_response_policy_cids: [
      responsePolicy(source.source_ref, oldPolicy.cid, view.contract_cid),
      responsePolicy(secondRef, policy.cid, viewCid),
    ].sort(), unknown_provenance: true, version: 'actql-effective-data-policy/0.1'});
  const databaseRows = {
    'records.duckdb': [{id: 1, amount: 11}, {id: 2, amount: 22}, {id: 3, amount: 31}],
    'other-records.duckdb': [{id: 1, amount: 91}, {id: 2, amount: 92}, {id: 3, amount: 93}],
  };
  const reversed = order === 'reverse';
  type Program = {
    stages: {id: string; inputs: {remote?: {connector: string}} & JsonObject; steps: JsonObject[];
      results: {rows: {from: string; fields: string[]}}}[];
    results: Record<string, {from: {stage: string; result: string}}>;
  };
  const program = JSON.parse(await readFile(join(fixtures, selected.programName), 'utf8')) as Program;
  program.stages[reversed ? 0 : 1].inputs.remote!.connector = 'crm/other';
  for (const stage of program.stages.slice(0, 2)) {
    stage.steps[1].select = ['id', 'amount'];
    stage.results.rows.fields = ['id', 'amount'];
  }
  const joinStep = program.stages[2].steps[0].join as JsonObject;
  joinStep.select = {id: 'left.id', left_amount: 'left.amount', right_amount: 'right.amount'};
  program.stages[2].results.rows.fields = ['id', 'left_amount', 'right_amount'];
  const amount = {type: 'number', nullable: true};
  const expectedResults = selected.expectedResults.map(expected => expected.resultName === 'answer'
    ? {...expected, rows: [{id: 3, left_amount: reversed ? 93 : 31, right_amount: reversed ? 31 : 93}],
      columns: ['id', 'left_amount', 'right_amount'], schema: {...expected.schema, left_amount: amount, right_amount: amount}}
    : {...expected, rows: databaseRows[reversed ? 'other-records.duckdb' : 'records.duckdb'],
      columns: ['id', 'amount'], schema: {...expected.schema, amount}});
  return {...selected, sourceOriginal, environment: configured, readPolicyCid, expectedResults, databaseRows, program};
}

export const residentSourceFixturePermission = (entry_id: string, resource: string, operation: string | readonly string[]) => ({entry_id, outcome: 'allow',
  principal: {any_of: ['operator']}, connection: {any_of: ['cli']},
  resource: {any_of: [resource]}, operation: {any_of: typeof operation === 'string' ? [operation] : operation}, exclusions: []});

export async function writeFiniteSourcePolicyFixture({artifactDirectory, artifact, root, run, read, source, configured,
  managed = root, sourceDirectory = root, environmentName = 'source-environment.json', capacity, numericRows, configuredHttps}: {
  artifactDirectory: string; artifact: Pick<Awaited<ReturnType<typeof admitNativeArtifact>>, 'localRuntime' | 'sourceSha' | 'platform'>;
  root: string; run: RunFixture; read: ReadFixture; source?: SourceFixture; configured?: Environment;
  managed?: string; sourceDirectory?: string; environmentName?: string; capacity?: JsonObject; numericRows?: number; configuredHttps?: boolean;
}) {
  const metadata = artifact.localRuntime;
  assert(metadata, 'Ordinary Native Local run requires the selected runtime originals');
  const {sourceSha, platform} = artifact;
  const runtime = admitInstalledLocalRuntime({root: artifactDirectory,
    expected: {sourceSha, platform, localRuntimeSha256: metadata.sha256}, metadata});
  const asset = (role: string) => {
    const selected = runtime.assets.find(member => member.role === role);
    assert(selected, role);
    return readLocalRuntimeMember(artifactDirectory, selected, 65536).toString('utf8');
  };
  const library = (role: string) => {
    const selected = runtime.libraries.find(member => member.role === role);
    assert(selected, role);
    return join(artifactDirectory, selected.path);
  };
  const installed = verifyNativeLocalCheckEnvironmentOriginal(Buffer.from(asset('environment')));
  const {evidence_bundle_cid: _, ...originalEnvironment} = installed;
  const query = asset('query'), evidence = asset('query-evidence');
  if (source) {
    source.native.source.contracts = {query, evidence};
  }
  const evidenceCid = nativeFixtureContractCid(JSON.parse(evidence));
  const canonicalOrder = <Value,>(values: readonly Value[]) => values.toSorted((left, right) =>
    nativeFixtureContractCid(left).localeCompare(nativeFixtureContractCid(right)));
  const catalogs = configured?.connector_catalogs.filter(value =>
    configured.source_views.some(view => view.connector_id === value.connector_id));
  const capabilities = configured?.connector_capabilities.map(capability =>
    ({...capability, capability_contract_cids: [evidenceCid]}));
  if (configured) assert(catalogs?.length, 'Use the checked catalogs for the installed Sources');
  const environment: JsonObject = configured ? {...originalEnvironment,
    connector_catalogs: canonicalOrder([...installed.connector_catalogs, ...catalogs!]),
    connector_capabilities: canonicalOrder([...installed.connector_capabilities, ...capabilities!]),
    contract_registry: canonicalOrder([...installed.contract_registry, ...configured.contract_registry]),
    schema_snapshots: canonicalOrder([...installed.schema_snapshots, ...configured.schema_snapshots]),
    source_views: canonicalOrder(configured.source_views)} : originalEnvironment;
  if (capacity !== undefined) {
    const profile = environment.host_policy_profile;
    assert(profile && typeof profile === 'object' && !Array.isArray(profile));
    environment.host_policy_profile = {...profile, capacity};
  }
  if (numericRows !== undefined) {
    const profile = environment.host_policy_profile;
    assert(profile && typeof profile === 'object' && !Array.isArray(profile));
    const limits = profile.capacity;
    assert(limits && typeof limits === 'object' && !Array.isArray(limits));
    const publication = numericPublicationCapacity(numericRows);
    Object.assign(limits, publication);
    Object.assign(run.native.run, numericResultStore, {result_payload_bytes: publication.max_artifact_bytes});
    read.native.result_read.max_bytes = publication.max_artifact_bytes;
  }
  const environmentCid = nativeFixtureContractCid(environment);
  await writeFile(join(sourceDirectory, environmentName), canonicalText({...environment, evidence_bundle_cid: environmentCid}));
  const definition = run.native.run;
  const resultPolicy = asset('result-policy');
  const policyCid = nativeFixtureContractCid(JSON.parse(resultPolicy));
  const {dependencies, profile, retainedPolicy} = nativeFiniteRunPolicyFixture(policyCid, configuredHttps);
  const store = JSON.stringify({version: 'actql-local-store-owner/0.1',
    root: join(managed, definition.store_name), principalId: 'operator'});
  definition.store_authority_cid = `sha256:${hash(store)}`;
  definition.retention_policy_wire = canonicalText(retainedPolicy);
  definition.source_free = {registry: asset('registry'), values: asset('values'), fragment: asset('fragment'),
    ordered: asset('ordered'), result_policy_cid: policyCid, result_policy_wire: resultPolicy};
  const selection = read.native.result_read;
  delete selection.expires_at;
  Object.assign(selection, {run_policy_profile_cid: nativeFixtureContractCid(profile), run_file: 'run-installation.json',
    retention_file: 'retention.json', store_file: 'store.json'});
  const files = {'profile.json': canonicalText(profile), 'retention.json': canonicalText(dependencies), 'store.json': store};
  for (const [name, wire] of Object.entries(files)) await writeFile(join(sourceDirectory, name), wire);
  await copyFile(join(artifactDirectory, metadata.path), join(sourceDirectory, 'runtime.json'));
  return {files: [...Object.keys(files), 'runtime.json'], environmentCid, sqlite: library('sqlite'), crypto: library('crypto'),
    runtime: JSON.stringify({root: artifactDirectory, sourceSha, platform, manifestSha256: metadata.sha256})};
}

type FixtureRunRead = 'run-read' | 'result-main-read';

export function finiteValuesOperatorAccount(omitRead?: FixtureRunRead, cancellation = false, resultName = 'main') {
  const permission = residentSourceFixturePermission;
  const entries = [
    ...(cancellation ? [permission('cancel', 'run', 'cancel')] : []),
    permission('compute-write', 'source-free-values', 'write'),
    permission('publish', 'run', ['publish', 'submit']),
    permission('result-main-read', `result/${resultName}`, 'read'), permission('run-read', 'run', 'read'),
  ].filter(entry => entry.entry_id !== omitRead);
  return {version: 'actql-execution-account-config/0.1', account_id: 'operator', entries};
}

// Install the existing finite Values originals for a public adopted HTTPS fixture.
export async function writeFiniteValuesOperatorFixture({artifactDirectory, artifact, directory,
  omitRead, cancellation = false, resultName = 'main', resultNames = [resultName],
  computeOutcome = 'allow', configuredHttps, resultFormats, resultBytes, capacity, numericRows, storeObjects,
  storeCapacityRuns, valuesMaxRows, journalRecordLimit = 32,
  requestMemory, sourceFreeMaxWork, readAnsweringAuthorities, delegateResult = false}: {
  artifactDirectory: string; artifact: Parameters<typeof writeFiniteSourcePolicyFixture>[0]['artifact'];
  directory: string; omitRead?: FixtureRunRead; cancellation?: boolean; resultName?: string;
  resultNames?: string[]; computeOutcome?: 'allow' | 'delegate'; configuredHttps?: boolean;
  resultFormats?: ReadFixture['native']['result_read']['formats']; resultBytes?: number; capacity?: JsonObject; numericRows?: number;
  requestMemory?: FixtureRequestMemory; sourceFreeMaxWork?: number;
  storeObjects?: number; storeCapacityRuns?: number; valuesMaxRows?: number; journalRecordLimit?: number;
  readAnsweringAuthorities?: string[]; delegateResult?: boolean;
}) {
  const sourceDirectory = join(directory, 'source');
  await mkdir(directory, {mode: 0o700});
  await mkdir(sourceDirectory, {mode: 0o700});
  const {runOriginal, readOriginal} = await inspectNativeLocalSourceFixture();
  const policy = await writeFiniteSourcePolicyFixture({artifactDirectory, artifact, root: directory, sourceDirectory,
    run: runOriginal, read: readOriginal, environmentName: 'environment.json', configuredHttps, capacity, numericRows});
  const runPolicy = runOriginal.native.run;
  assert(runPolicy.source_free);
  if (requestMemory) runPolicy.request_memory = {retained_bytes: requestMemory.retainedBytes,
    execution_bytes: requestMemory.executionBytes};
  if (sourceFreeMaxWork !== undefined) runPolicy.source_free.max_work = sourceFreeMaxWork;
  if (valuesMaxRows !== undefined) runPolicy.source_free.values_max_rows = valuesMaxRows;
  if (storeObjects !== undefined) runPolicy.store_objects = storeObjects;
  if (storeCapacityRuns !== undefined) {
    assert(Number.isSafeInteger(storeCapacityRuns) && storeCapacityRuns > 0);
    const capacityPerRun = runPolicy.store_capacity_bytes;
    assert(capacityPerRun !== undefined && capacityPerRun > 0);
    const retainedCapacity = capacityPerRun * storeCapacityRuns;
    assert(Number.isSafeInteger(retainedCapacity));
    runPolicy.store_capacity_bytes = retainedCapacity;
  }
  readOriginal.native.result_read.result_names = resultNames;
  if (resultFormats !== undefined) readOriginal.native.result_read.formats = resultFormats;
  if (resultBytes !== undefined) {
    runPolicy.result_payload_bytes = resultBytes;
    readOriginal.native.result_read.max_bytes = resultBytes;
  }
  readOriginal.native.result_read.data_policy_cids = [runPolicy.source_free.result_policy_cid];
  await mkdir(join(directory, runPolicy.store_name), {mode: 0o700});
  const account = finiteValuesOperatorAccount(omitRead, cancellation, resultName);
  const entries = account.entries.map(entry => {
    if (entry.entry_id === 'compute-write') return {...entry, outcome: computeOutcome};
    if (entry.entry_id !== 'result-main-read') return entry;
    return {...entry, ...(delegateResult ? {outcome: 'delegate'} : {}),
      resource: {any_of: resultNames.map(name => `result/${name}`)}};
  });
  const documents = {
    'account.json': {...account, entries},
    'config.json': {version: 'actql-config/0.1', account_config: 'account.json', native: {
      check_environment: {file: 'environment.json', evidence_bundle_cid: policy.environmentCid},
      local: {account_id: 'operator', principal: 'operator', connection: 'cli', state_parent: directory, state_name: 'state',
        managed_root: directory, sqlite_library: policy.sqlite, signature_library: policy.crypto,
        submission_ttl_ms: 60000, journal_record_limit: journalRecordLimit, journal_snapshot_bytes: 8388608,
        ...(readAnsweringAuthorities === undefined ? {} : {read_answering_authorities: readAnsweringAuthorities}),
        installation_files: [...policy.files, 'read-installation.json', 'run-installation.json'].sort(),
        run_policy_profile_file: 'profile.json', read_file: 'read-installation.json', run_file: 'run-installation.json'},
    }},
    'read-installation.json': readOriginal,
    'run-installation.json': runOriginal,
  };
  await Promise.all(Object.entries(documents).map(([name, document]) =>
    writeFile(join(sourceDirectory, name), canonicalText(document), {flag: 'wx'})));
  return sourceDirectory;
}

// Read-only diagnostics of the existing journal, after each Native process has
// exited. These records do not replace public lookup or grant/Store admission.
function inspectResultMetadata(path: string) {
  const database = new DatabaseSync(path, {readOnly: true});
  try {
    return {
      usage: database.prepare("SELECT body FROM actql_records WHERE namespace = 'result_read_grant_usage' ORDER BY record_key")
        .all().map(row => JSON.parse(Buffer.from(row.body as Uint8Array).toString('utf8')) as ReadGrantUsage),
      contracts: database.prepare("SELECT body FROM actql_records WHERE namespace = 'publication_contract' ORDER BY record_key")
        .all().map(row => JSON.parse(Buffer.from(row.body as Uint8Array).toString('utf8')) as RetainedBinding),
    };
  } finally { database.close(); }
}

export function inspectNamedResultManifest(path: string, runDefinitionCid: string): RetainedManifest {
  const database = new DatabaseSync(path, {readOnly: true});
  try {
    const manifests = database.prepare(`SELECT record_key, body FROM actql_records
      WHERE namespace = 'publication_contract'
      AND json_extract(CAST(body AS TEXT), '$.version') = 'actql-result-manifest/0.1'
      AND json_extract(CAST(body AS TEXT), '$.run_definition_cid') = ?`).all(runDefinitionCid);
    assert.equal(manifests.length, 1, 'All Named Results share one committed Manifest');
    const [stored] = manifests;
    const manifest: RetainedManifest = JSON.parse(Buffer.from(stored.body as Uint8Array).toString('utf8'));
    assert.equal(manifest.result_manifest_cid, stored.record_key);
    return manifest;
  } finally { database.close(); }
}

export function inspectCommittedSourceRun(path: string) {
  const database = new DatabaseSync(path, {readOnly: true});
  try {
    const heads = database.prepare("SELECT count(*) AS count FROM actql_records WHERE namespace = 'public_index'").get();
    assert.equal(heads?.count, 1, 'All results belong to the same committed publication');
    const intents = database.prepare("SELECT body FROM actql_records WHERE namespace = 'client_submitted_intents'").all();
    assert.equal(intents.length, 1);
    const original = JSON.parse(Buffer.from(intents[0]!.body as Uint8Array).toString('utf8')).run_state_original;
    assert.equal(typeof original, 'string');
    const terminal = JSON.parse(original);
    assert.equal(JSON.parse(terminal.state).status, 'succeeded');
    return original as string;
  } finally { database.close(); }
}

function assertColdResultStagingRetired(before: Snapshot, after: Snapshot,
  bindings: readonly RetainedBinding[], runDefinitionCid: string, resultCount: number) {
  const bindingsForRun = bindings.filter(binding => binding.version === 'actql-durable-result-binding/0.1' &&
    binding.run_definition_cid === runDefinitionCid);
  assert.equal(bindingsForRun.length, resultCount);
  const staged = before.records.filter(row => row.namespace === 'publication_result_staging');
  const committed = bindingsForRun.map(binding => binding.material_generation_cid).sort();
  assert.deepEqual(staged.map(row => row.record_key).sort(), committed);
  assert(staged.every(row => row.revision === 1), 'Only the committed Result generations await acknowledgement');
  assertNativeLocalJournalUnchanged({...before,
    records: before.records.filter(row => row.namespace !== 'publication_result_staging'),
  }, after, 'Cold startup retires only the committed staging rows and preserves payloads and reservations');
}

export async function runNativeLocalSourceResult({artifactDirectory, sourceSha,
  duckdbPackage, sqliteLibrary, cryptoLibrary, duckdbLibrary, multipleResults = false, distinctSources}: ArtifactInputs) {
  assert.equal(process.env.ACTQL_TEST_PRESERVE_SCRATCH, '1',
    'Keep the original Host/Store custody and process receipts for review');
  for (const path of [artifactDirectory, duckdbPackage, sqliteLibrary, cryptoLibrary, duckdbLibrary]) {
    assert.equal(typeof path, 'string');
    assert(isAbsolute(path), 'Select actual dependencies explicitly; no discovery or download');
  }
  // System dylibs may live in the OS shared cache rather than as stat-able
  // files. The Native library Owners validate their explicit identifiers.
  for (const path of [artifactDirectory, duckdbPackage, duckdbLibrary]) await stat(path);
  const source = checkoutState(repository);
  assert(source.clean && source.revision === sourceSha, 'Use the fixed clean acceptance source');
  const artifact = await admitNativeArtifact(artifactDirectory, sourceSha);
  const glibc = process.platform === 'linux'
    ? (process.report.getReport() as {header: {glibcVersionRuntime?: string}}).header.glibcVersionRuntime
    : undefined;
  assert.equal(artifact.platform, platformKey({platform: process.platform, arch: process.arch, glibc}));
  assert.equal(artifact.toolchainPinSha256, hash(await readFile(join(repository, 'toolchain.json'))));
  const executable = join(artifactDirectory, 'actql-native-client');
  const originalFixture = await inspectNativeLocalSourceFixture(multipleResults);
  const distinct = distinctSources === undefined ? undefined
    : await installedDistinctSourceFixture(originalFixture, distinctSources);
  const selected = distinct ?? originalFixture;
  const scratch = await createOwnedScratch({parent: '/private/tmp', prefix: 'actql-native-local-source-result-',
    label: 'Native CLI original Source/Result processes', digests: () => ['acceptance.json']});
  const root = scratch.path;
  const managed = multipleResults ? root : join(root, 'managed');
  const commands: Invocation[] = [], checks: string[] = [];
  const record: AcceptanceRecord = {sourceSha, artifact, artifactManifestSha256: hash(await readFile(join(artifactDirectory, 'artifact.json'))),
    inputs: selected.inputs, commands, checks, acceptance: false,
    scope: 'Native CLI artifact and original terminal cancellation lookup; no npm install, Effect, in-flight stop or full-holder release claim'};
  const stateName = multipleResults ? localSqliteFormat.storeLocation.stateDirectory : 'host';
  const hostJournal = join(root, stateName, localSqliteFormat.storeLocation.journalDatabaseFile);
  const snapshot = () => inspectNativeLocalJournal(hostJournal);
  const resultDirectory = join(managed, 'results');
  const resultNames = selected.expectedResults.map(expected => expected.resultName);
  const localArgs = (args: readonly string[]) =>
    ['--mode', 'local', '--config-root', root, '--config-file', 'actql.config.json', ...args];
  const environment: NodeJS.ProcessEnv = {...process.env, PATH: ''};
  const invoke = (args: readonly string[]): Result => {
    const command = [executable, ...localArgs(args)];
    const result = spawnSync(command[0], command.slice(1), {cwd: root,
      env: environment, encoding: 'utf8', timeout: 15000, maxBuffer: 1048576});
    const observation = {command, pid: result.pid ?? null, status: result.status, signal: result.signal,
      error: result.error?.message ?? null, stdout: result.stdout, stderr: result.stderr, exitObservedAbsent: false};
    commands.push(observation);
    assert.ifError(result.error);
    assert.equal(result.signal, null, 'The Native process must actually exit');
    assert(result.pid > 0);
    assert.throws(() => process.kill(result.pid, 0), {code: 'ESRCH'}, 'Confirm original CLI process termination');
    observation.exitObservedAbsent = true;
    return result;
  };
  const success = <Value,>(result: Result): Value => { assert.equal(result.status, 0, result.stderr); return JSON.parse(result.stdout); };
  const refused = (result: Result, reason: RegExp) => {
    assert.equal(result.status, 1, result.stderr); assert.equal(result.stdout, ''); assert.match(result.stderr, reason);
  };
  const refs = ['--submission-ref-file', 'original-submission.json', '--ref-file', 'original-run.json'];
  const readArgs = (attempt: string, maxBytes = '65536', name = 'answer') => ['read', ...refs, '--result-name', name,
    '--purpose', 'inspection', '--format', 'jsonl', '--attempt-id', attempt, '--max-output-bytes', maxBytes];
  const lookupArgs = (attempt: string, name = 'answer') => ['delivery-attempt', ...refs, '--result-name', name,
    '--purpose', 'inspection', '--attempt-id', attempt];
  const lookup = () => success<Run>(invoke(['lookup-submission', '--submission-ref-file', 'original-submission.json']));
  try {
    await mkdir(multipleResults ? resultDirectory : managed, {mode: 0o700});
    for (const name of [selected.programName, 'source-environment.json']) {
      await copyFile(join(fixtures, name), join(root, name));
    }
    if (distinct) await writeFile(join(root, selected.programName), JSON.stringify(distinct.program));
    const runInstallation = structuredClone(selected.runOriginal);
    const readInstallation = structuredClone(selected.readOriginal);
    const installation = structuredClone(selected.sourceOriginal);
    runInstallation.native.run.compute_engine = selectFixtureCompute(installation.native.source, duckdbLibrary);
    readInstallation.native.result_read.result_names = resultNames;
    readInstallation.native.result_read.data_policy_cids = [selected.readPolicyCid];
    const finite = multipleResults
      ? await writeFiniteSourcePolicyFixture({artifactDirectory, artifact, root, managed, run: runInstallation,
        read: readInstallation, source: installation, configured: selected.environment})
      : undefined;
    if (finite) {
      environment.ACTQL_NATIVE_LOCAL_RUNTIME = finite.runtime;
    }
    await writeFile(join(root, 'run-installation.json'), canonicalText(runInstallation));
    await writeFile(join(root, 'read-installation.json'), JSON.stringify(readInstallation));
    installation.native.source.engine.library = duckdbLibrary;
    await writeFile(join(root, 'source-installation.json'), JSON.stringify(installation) + '\r\n');
    const accountEntries = [residentSourceFixturePermission('submit', 'run', finite ? ['publish', 'submit'] : 'submit'),
      residentSourceFixturePermission('run-read', 'run', 'read'), residentSourceFixturePermission('cancel', 'run', 'cancel'),
      ...resultNames.map((name, index) => residentSourceFixturePermission(`result-read-${index}`, `result/${name}`, 'read')),
      residentSourceFixturePermission('source-read', installation.native.source.source_ref, 'read'),
      ...(distinctSources === 'deny-right' ? [] : (installation.native.source.additional_sources ?? [])
        .map((member, index) => residentSourceFixturePermission(`additional-source-read-${index}`, member.source_ref, 'read')))];
    await writeFile(join(root, 'account.json'), JSON.stringify({version: 'actql-execution-account-config/0.1',
      account_id: 'operator', entries: finite ? accountEntries.toSorted((left, right) => left.entry_id.localeCompare(right.entry_id)) : accountEntries}));
    const files = ['source-installation.json', 'run-installation.json', 'read-installation.json'];
    const libraries = {sqliteLibrary: finite?.sqlite ?? sqliteLibrary, cryptoLibrary: finite?.crypto ?? cryptoLibrary};
    await writeFile(join(root, 'actql.config.json'), JSON.stringify({version: 'actql-config/0.1', account_config: 'account.json',
      native: {check_environment: {file: 'source-environment.json',
        evidence_bundle_cid: finite?.environmentCid ?? selected.environment.evidence_bundle_cid},
        local: {account_id: 'operator', principal: 'operator', connection: 'cli', state_parent: root, state_name: stateName,
          managed_root: managed, sqlite_library: libraries.sqliteLibrary, signature_library: libraries.cryptoLibrary,
          submission_ttl_ms: 60000, journal_record_limit: 8, journal_snapshot_bytes: 8388608,
          installation_files: finite ? [...files, ...finite.files].sort() : files,
          ...(finite ? {run_policy_profile_file: 'profile.json'} : {}),
          source_file: 'source-installation.json', run_file: 'run-installation.json', read_file: 'read-installation.json'}}}));
    // Node creates only synthetic fixture data. All Program operations below
    // execute in the selected Native artifact with no command available in PATH.
    const {DuckDBInstance}: {DuckDBInstance: typeof DuckDbConstructor} = createRequire(import.meta.url)(duckdbPackage);
    const databaseRows = distinct?.databaseRows ?? {'records.duckdb': selected.expected.fixtureRows};
    const databaseNames = Object.keys(databaseRows);
    for (const [name, rows] of Object.entries(databaseRows)) {
      const database = await DuckDBInstance.create(join(managed, name),
        multipleResults ? {storage_compatibility_version: 'v1.0.0'} : undefined);
      try {
        const connection = await database.connect();
        try {
          await connection.run('CREATE TABLE records(id DOUBLE NOT NULL, amount DOUBLE)');
          for (const row of rows) {
            assert(Number.isFinite(row.id) && (row.amount === null || Number.isFinite(row.amount)));
            await connection.run(`INSERT INTO records VALUES (${row.id},${row.amount === null ? 'NULL' : row.amount})`);
          }
        } finally { connection.closeSync(); }
      } finally { database.closeSync(); }
    }
    record.setup = {duckdbPackage, ...libraries, duckdbLibrary,
      databaseSha256: hash(await readFile(join(managed, 'records.duckdb')))};
    const adoption = success<{adoptionCid: string}>(invoke(['adopt', '--json']));
    const connected = success<{adoptionCid: string}>(invoke(['connect', '--json']));
    assert.equal(connected.adoptionCid, adoption.adoptionCid);

    let planBefore: SourcePlanSummary | undefined;
    if (multipleResults) {
      // The configured Source is deliberately absent during the static read.
      // A compiled plan needs its declaration, never a database connection.
      const withheld = databaseNames.map(name => [join(managed, name), join(managed, name + '.withheld')] as const);
      const before = snapshot().records;
      for (const [name, backup] of withheld) await rename(name, backup);
      try {
        const explanation = success<{plan: SourcePlanSummary}>(invoke([
          'explain', '--format', 'aql-json', '--program-file', selected.programName, '--explanation-json',
        ]));
        assert(explanation.plan);
        planBefore = explanation.plan;
        assert.match(planBefore.compiled_plan_cid, /^sha256:[0-9a-f]{64}$/u);
        assert.equal(planBefore.provider_io, 0);
      } finally { for (const [name, backup] of withheld) await rename(backup, name); }
      const executionRecords = (rows: Snapshot['records']) => rows.filter(row =>
        ['client_runs', 'client_submitted_intents', 'client_run_execution_decisions', 'public_index'].includes(row.namespace));
      assert.deepEqual(executionRecords(snapshot().records), executionRecords(before));
      checks.push('Static explanation does not open the Source database or create execution records');
    }
    const submission = success<JsonObject>(invoke(['new-submission', '--request-id', 'original-source-result']));
    await writeFile(join(root, 'original-submission.json'), JSON.stringify(submission));
    const command = ['run', '--format', multipleResults ? 'aql-json' : 'json', '--json'];
    const executionArgs = [...command, '--program-file', selected.programName, '--submission-ref-file',
      'original-submission.json', '--operation-attempt-id', 'first-start'];
    if (distinctSources === 'deny-right') {
      const denied = invoke(executionArgs);
      refused(denied, /\bACTQL_E_ACCOUNT_DENIED\b/u);
      const records = snapshot().records;
      const forbidden = new Set(['client_runs', 'client_run_execution_decisions', 'publication_contract']);
      assert.deepEqual(records.filter(row => forbidden.has(row.namespace)), []);
      checks.push('The denied Source creates no Run, execution attempt or joined Result');
      record.acceptance = true;
      console.log(JSON.stringify({sourceSha, checks, commands: commands.length, acceptance: true,
        receipt: join(root, 'acceptance.json')}));
      scratch.passed();
      return;
    }
    let committedTerminal: string | undefined;
    let published: {run_id: string; status: string; control?: {physical_stop: string}} | undefined;
    if (multipleResults) {
      const stopped = await stopNativePublicationAtCommit(executable, localArgs(executionArgs), root, environment,
        15000, () => { committedTerminal = inspectCommittedSourceRun(hostJournal); });
      assert(stopped.pid !== undefined && stopped.pid > 0);
      assert.throws(() => process.kill(stopped.pid!, 0), {code: 'ESRCH'});
      commands.push({command: [executable, ...localArgs(executionArgs)], pid: stopped.pid,
        status: null, signal: 'SIGKILL', stdout: stopped.stdout, stderr: stopped.stderr,
        error: null, exitObservedAbsent: true});
      checks.push('The producer stops after the shared Write reports success and before acknowledgement');
    } else {
      const first = invoke(executionArgs);
      assert.equal(first.status, 0, first.stderr);
      published = JSON.parse(first.stdout) as NonNullable<typeof published>;
      assert.equal(published.status, 'succeeded');
      assert.equal(published.control?.physical_stop, 'confirmed');
      committedTerminal = inspectCommittedSourceRun(hostJournal);
      assert.equal(JSON.parse(JSON.parse(committedTerminal).state).run_id, published.run_id);
    }
    // Look up the actual Run with its original Submission reference alone.
    for (const name of databaseNames) await rename(join(managed, name), join(managed, name + '.retained'));
    await unlink(join(root, selected.programName));
    const original = lookup();
    if (published) {
      const retained = success<typeof published>(invoke(['status', '--run-id', published.run_id, '--json']));
      assert.equal(retained.run_id, published.run_id);
      assert.equal(retained.status, published.status);
      assert.equal(retained.control?.physical_stop, published.control?.physical_stop);
      const publishedManifest = inspectNamedResultManifest(hostJournal, original.runDefinitionCid);
      assert.deepEqual(Object.keys(publishedManifest.results).sort(), [...resultNames].sort());
    }
    if (committedTerminal !== undefined) assert.equal(inspectCommittedSourceRun(hostJournal), committedTerminal);
    assert.deepEqual(original.submissionRef, submission);
    assert.equal(original.history, 'retained');
    await writeFile(join(root, 'original-run.json'), JSON.stringify(original.ref));
    if (planBefore) {
      const terminal = JSON.parse(JSON.parse(inspectCommittedSourceRun(hostJournal)).state) as {run_id: string};
      const saved = success<{plan_view: {compiled_plan_cid: string; logical_map: {steps: {step_id: string}[]}};
        execution_attempts: {task: number; attempt: number; logical_step_ids: string[];
          candidates: {registration: string; state: string}[]}[]}>(invoke(['explain', '--run', terminal.run_id, '--json']));
      assert.equal(saved.plan_view.compiled_plan_cid, planBefore.compiled_plan_cid);
      assert(saved.execution_attempts.length > 0);
      const logicalSteps = new Set(saved.plan_view.logical_map.steps.map(step => step.step_id));
      const attempts = new Set();
      for (const attempt of saved.execution_attempts) {
        const key = `${attempt.task}/${attempt.attempt}`;
        assert(!attempts.has(key));
        attempts.add(key);
        assert.equal(attempt.attempt, 1);
        assert.equal(attempt.candidates.filter(candidate => candidate.state === 'selected').length, 1);
        assert(attempt.logical_step_ids.length > 0);
        assert(attempt.logical_step_ids.every(step => logicalSteps.has(step)));
      }
      checks.push('Cold saved explanation preserves the static plan CID and names each selected task attempt');
    }
    checks.push('Original Submission recovers the published Run after exited producer and discarded reply');
    let beforeReads = snapshot();
    const firstLookup = lookupArgs('first-read');
    const neverOpened = success<History>(invoke(firstLookup));
    assert.equal(neverOpened.history, 'unresolved');
    if (multipleResults) {
      const afterRecovery = snapshot();
      assertColdResultStagingRetired(beforeReads, afterRecovery,
        inspectResultMetadata(hostJournal).contracts, original.runDefinitionCid, resultNames.length);
      beforeReads = afterRecovery;
      assert.deepEqual(success<History>(invoke(firstLookup)), neverOpened);
      checks.push('Cold startup retires only the committed staging rows; a subsequent lookup leaves the Journal unchanged');
    }
    assertNativeLocalJournalUnchanged(beforeReads, snapshot(), 'Metadata lookup must not issue grants or reserve/open payloads');
    const manifest = multipleResults ? inspectNamedResultManifest(hostJournal, original.runDefinitionCid) : undefined;
    if (manifest) {
      assert.deepEqual(Object.keys(manifest.results).sort(), [...resultNames].sort());
      assert.equal(new Set(Object.values(manifest.results).map(result => result.result_artifact_cid)).size,
        resultNames.length);
      assert.notEqual(manifest.results.answer.logical_result_cid, manifest.results.earlier.logical_result_cid);
      assert.equal(manifest.results.earlier.logical_result_cid, manifest.results.earlier_alias.logical_result_cid);
    }
    const delivered: Delivery[] = [];
    const readCases = [
      ...selected.expectedResults.toReversed().map(expected => ({
        expected,
        attempt: expected.resultName === 'answer' ? 'first-read' : `first-read-${expected.resultName}`,
      })),
      {expected: selected.expectedResults[0], attempt: 'explicit-new-read'},
    ];
    const comparableRows = (rows: JsonObject[], unordered?: boolean) =>
      unordered ? rows.map(canonical).sort() : rows;
    for (const {expected, attempt} of readCases) {
      const name = expected.resultName;
      const read = readArgs(attempt, '65536', name);
      const find = lookupArgs(attempt, name);
      const payload = invoke(read);
      assert.equal(payload.status, 0, payload.stderr);
      assert.equal(payload.stdout.endsWith('\n'), true);
      const rows: JsonObject[] = payload.stdout.trimEnd().split('\n').map(line => JSON.parse(line));
      assert.deepEqual(comparableRows(rows, expected.unordered), comparableRows(expected.rows, expected.unordered));
      for (const row of rows) assert.deepEqual(Object.keys(row), expected.columns);
      const observed = success<Delivery>(invoke(find));
      assert.equal(observed.history, 'retained');
      assert.deepEqual(observed.ref, original.ref);
      assert.equal(observed.attempt.attempt_id, attempt);
      assert.equal(observed.attempt.run_definition_cid, original.runDefinitionCid);
      assert.equal(observed.attempt.result_name, name);
      assert.equal(observed.record.state, 'succeeded');
      assert.equal(observed.record.confirmed_byte_count, Buffer.byteLength(payload.stdout));
      assert.equal(observed.record.delivered_sha256, hash(payload.stdout));
      const receipt = observed.hostReleaseReceipt;
      assert(receipt);
      assert.equal(receipt.result_delivery_receipt_cid, observed.record.result_delivery_receipt_cid);
      assert.equal(receipt.result_name, name);
      assert.equal(receipt.result_artifact_cid, observed.attempt.result_artifact_cid);
      if (manifest) {
        assert.equal(observed.attempt.result_manifest_cid, manifest.result_manifest_cid);
        assert.equal(receipt.result_manifest_cid, manifest.result_manifest_cid);
        assert.equal(receipt.result_artifact_cid, manifest.results[name].result_artifact_cid);
      }
      const stable = snapshot();
      assert.deepEqual(success(invoke(find)), observed);
      refused(invoke(read), /LocalReadAttemptAlreadyStarted/u);
      assertNativeLocalJournalUnchanged(stable, snapshot(), 'Same attempt neither reopens nor consumes another grant/reservation');
      assert.equal(lookup().controlRevision, original.controlRevision, 'Read does not mutate Run control');
      delivered.push(observed);
    }
    assert.equal(new Set(delivered.map(read => read.attempt.result_read_grant_cid)).size, readCases.length);
    const completedReads = snapshot();
    if (committedTerminal !== undefined) assert.equal(inspectCommittedSourceRun(hostJournal), committedTerminal);
    const evidence = completedReads.records.filter(row => row.namespace === 'client_local_read_evidence');
    assert.equal(evidence.length, readCases.length, 'Only explicitly requested attempts have originals');
    const {usage, contracts} = inspectResultMetadata(hostJournal);
    assert.equal(usage.length, readCases.length);
    for (const [index, item] of usage.entries()) {
      assert.equal(item.use_count, 1); assert.equal(item.max_uses, 1);
      assert.equal(item.delivery_attempt_cids.length, 1);
      assert(delivered.some(value => value.attempt.delivery_attempt_cid === item.delivery_attempt_cids[0]), `usage ${index}`);
    }
    const bindings = contracts.filter(value => value.version === 'actql-durable-result-binding/0.1');
    for (const expected of selected.expectedResults) {
      const originalResult = manifest?.results[expected.resultName];
      assert(bindings.some(binding => (!originalResult || binding.result_definition_cid === originalResult.result_definition_cid) &&
        binding.row_count === expected.rows.length &&
        canonical(binding.result_fields) === canonical(expected.columns) &&
        binding.result_schema_cid === `sha256:${hash(canonical(expected.schema))}`), expected.resultName);
    }
    await assert.rejects(stat(join(resultDirectory, '.actql-publication.sqlite3')), {code: 'ENOENT'});
    checks.push('All Named Results and their delivery grants remain in the original Host journal');
    checks.push('Independent rows, column order and schema; explicit new read with one use per grant');
    checks.push('No original Program/Source available during lookup/read; original Run control unchanged');
    const short = invoke(readArgs('bounded-interruption', '1'));
    assert.equal(short.status, 1, short.stderr);
    // Ordinary run uses the saved Result reader. Its preparation rejects a
    // frame that cannot fit, before the first byte reaches stdout.
    const shortOutput = multipleResults ? '' : '{';
    assert.match(short.stderr, multipleResults ? /LocalReadPreparationRefused cause=Delivery/u : /LocalReadInterrupted/u);
    assert.equal(short.stdout, shortOutput);
    const interrupted = success<Delivery>(invoke(lookupArgs('bounded-interruption')));
    assert.equal(interrupted.history, 'retained');
    assert.equal(interrupted.record.state, 'failed');
    assert.equal(interrupted.record.confirmed_byte_count, Buffer.byteLength(shortOutput));
    assert.equal(interrupted.hostReleaseReceipt, null, 'An interrupted read is not a completed delivery');
    const afterReads = snapshot();
    refused(invoke(readArgs('bounded-interruption', '1')), /LocalReadAttemptAlreadyStarted/u);
    assertNativeLocalJournalUnchanged(afterReads, snapshot(), 'Interruption cannot reopen the original attempt');
    assert.equal(lookup().controlRevision, original.controlRevision);
    checks.push('The one-byte sink cap records failed delivery without a completion receipt or replacement attempt');
    await writeFile(join(root, 'foreign-run.json'), JSON.stringify({...original.ref, namespaceId: 'another-run'}));
    const foreign = [...readArgs('foreign')]; foreign[foreign.indexOf('original-run.json')] = 'foreign-run.json';
    refused(invoke(foreign), /LocalOriginalRunReferenceMismatch/u);
    assertNativeLocalJournalUnchanged(afterReads, snapshot(), 'Foreign reference must fail without new originals or grant');
    checks.push('Foreign Run reference refused without modifying retained custody');
    // A late cancellation is an immutable original operation, not physical
    // stop or resource-release evidence. The actual Store commit supplies the
    // terminal observation; no fixture inserts a fabricated terminal record.
    const cancelRevision = Number(original.controlRevision);
    assert(Number.isSafeInteger(cancelRevision) && cancelRevision >= 0 && cancelRevision <= 2147483647);
    const cancelLookupArgs = ['lookup-cancellation', ...refs, '--cancel-id', 'original-terminal-cancel',
      '--expected-revision', String(cancelRevision)];
    const cancelExpected = {kind: 'local_cancellation_lookup', history: 'retained', ref: original.ref,
      cancelRef: {...original.ref, cancelId: 'original-terminal-cancel', expectedRevision: cancelRevision},
      action: 'already_terminal', recordedControlRevision: original.controlRevision};
    const beforeCancel = snapshot();
    assert.equal(success<History>(invoke(cancelLookupArgs)).history, 'unresolved');
    assertNativeLocalJournalUnchanged(beforeCancel, snapshot(), 'Missing cancellation lookup does not issue an operation');
    const lostCancel = invoke(['cancel', ...cancelLookupArgs.slice(1), '--operation-attempt-id', 'terminal-cancel-invocation']);
    assert.equal(lostCancel.status, 0, lostCancel.stderr);
    // Discard the operation reply. The next process uses only the submitted
    // immutable reference and the original durable operation's lookup API.
    const afterCancel = snapshot();
    assert.deepEqual(success(invoke(cancelLookupArgs)), cancelExpected);
    assert.deepEqual(success(invoke(cancelLookupArgs)), cancelExpected);
    assertNativeLocalJournalUnchanged(afterCancel, snapshot(), 'Original cancellation lookup changes neither operation nor release');
    assert.equal(lookup().controlRevision, original.controlRevision, 'Already-terminal cancellation leaves Run control unchanged');
    const heldResults = `${resultDirectory}.held-original`;
    await rename(resultDirectory, heldResults);
    try {
      if (multipleResults) {
        refused(invoke(cancelLookupArgs), /adoption-open:adoption-capture:AdoptionOriginal:CustodyLost/u);
      } else {
        assert.deepEqual(success(invoke(cancelLookupArgs)), cancelExpected);
      }
      await assert.rejects(stat(resultDirectory), {code: 'ENOENT'}, 'Cancellation lookup cannot create a replacement Store');
    } finally {
      await rename(heldResults, resultDirectory);
    }
    if (multipleResults) assert.deepEqual(success(invoke(cancelLookupArgs)), cancelExpected);
    assertNativeLocalJournalUnchanged(afterCancel, snapshot(), 'Metadata-only cancellation lookup cannot replace original Store custody');
    record.terminalCancellation = cancelExpected;
    record.afterCancellation = afterCancel;
    checks.push('Discarded late cancellation reply is recovered from the same operation without replacing Store custody or fabricating terminal evidence');
    // Changing the originally adopted file is not a current Policy update.
    const changed = structuredClone(readInstallation);
    changed.native.result_read.max_bytes = 32768;
    await writeFile(join(root, 'read-installation.json'), JSON.stringify(changed));
    refused(invoke(readArgs('replacement-read')), multipleResults
      ? /adoption-open:adoption-capture:AdoptionOriginal:SourceChanged/u : /LocalConfigurationChanged/u);
    assertNativeLocalJournalUnchanged(afterCancel, snapshot(), 'Replacing the selected original cannot refresh adoption or grant');
    checks.push('Changed adopted read original refused without refreshing custody');
    record.beforeReads = beforeReads; record.afterReads = afterReads; record.delivered = delivered;
    record.interrupted = interrupted;
    assert.deepEqual(checkoutState(repository), source);
    record.acceptance = true;
    await writeFile(join(root, 'acceptance.json'), JSON.stringify(record, null, 2) + '\n');
    console.log(JSON.stringify({sourceSha, binarySha256: artifact.binarySha256, checks,
      commands: commands.length, acceptance: true, receipt: join(root, 'acceptance.json')}));
    scratch.passed();
  } finally {
    await writeFile(join(root, 'acceptance.json'), JSON.stringify(record, null, 2) + '\n');
  }
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const args = process.argv.slice(2);
  const distinct = /^--distinct-sources=(forward|reverse|deny-right)$/u.exec(args[0] ?? '');
  const distinctSources = distinct?.[1] as DistinctSources | undefined;
  const multipleResults = args[0] === '--multiple-results' || distinctSources !== undefined;
  if (multipleResults) args.shift();
  if (args.length === 1 && args[0] === '--preflight') {
    const original = await inspectNativeLocalSourceFixture(multipleResults);
    const prepared = distinctSources === undefined ? undefined : await installedDistinctSourceFixture(original, distinctSources);
    console.log(JSON.stringify({inputs: original.inputs, fixturePreflight: true,
      ...(prepared ? {distinctSources, expectedResults: prepared.expectedResults} : {}),
      nativeCliExecuted: false, publicAcceptance: false}));
  } else {
    assert.equal(args.length, 6, 'usage: test-native-local-source-result.mjs [--multiple-results|--distinct-sources=forward|reverse|deny-right] <artifact-dir> <source-sha> <duckdb-node-api-package> <sqlite-library> <crypto-library> <duckdb-library> | --preflight');
    const [artifactDirectory, sourceSha, duckdbPackage, sqliteLibrary, cryptoLibrary, duckdbLibrary] = args;
    await runNativeLocalSourceResult({artifactDirectory, sourceSha, duckdbPackage, sqliteLibrary, cryptoLibrary, duckdbLibrary,
      multipleResults, distinctSources});
  }
}
