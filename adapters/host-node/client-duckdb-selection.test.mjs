import {ledgerUsageSnapshot} from '../host-common/runtime-core.mjs';
import assert from 'node:assert/strict';
import {readFile, mkdir, mkdtemp, rm} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {execFileSync} from 'node:child_process';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {join} from 'node:path';
import test from 'node:test';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {checked} from '../host-common/runtime-result.mjs';
import {canonicalJson, contentCid} from './local-account-config.mjs';
import {createNodeAuthorizationGate} from './authorization.mjs';
import {capturedDuckDBNativeConfiguration, openCapturedDuckDBSource,
  prepareCapturedDuckDBSource} from './captured-duckdb-source.mjs';
import * as capturedModule from './captured-duckdb-source.mjs';

const text = path => readFile(new URL(path, import.meta.url), 'utf8');
const contracts = await Promise.all(['actql-query-acquisition.json',
  'actql-query-process-evidence.json', 'actql-query-two-receipt.json']
  .map(name => text(`../../spec/contracts/${name}`)));
const nativeCapability = contentCid(JSON.parse(contracts[2]));
const broadCapability = contentCid(JSON.parse(contracts[1]));
const aoa = JSON.parse(await text('../../spec/contracts/actql-aoa.json'));
const registry = await text('../../spec/dependencies/aoa-pipeline-registry.json');
const values = JSON.stringify(aoa.execution_contracts['REL.values']);
const fragment = JSON.stringify(aoa.execution_contracts['ACTQL.expression_fragment/0.1']);
const ordered = JSON.stringify(aoa.execution_contracts['REL.derive.ordered']);
const installedContracts = checked(moon.clientPrepareInstalledSequenceContracts(
  registry, values, fragment, ordered));
const program = await text('../connectors/duckdb/node/examples/program.json');
const parameters = await text('../connectors/duckdb/node/examples/parameters.json');
const preparedOwners = new WeakMap();

async function requirement(capabilities = [nativeCapability, broadCapability], document = program) {
  const environmentBody = JSON.parse(await text('./fixtures/query-amount-environment.json'));
  environmentBody.connector_capabilities[0].capability_contract_cids = [...capabilities].sort();
  delete environmentBody.evidence_bundle_cid;
  environmentBody.evidence_bundle_cid = contentCid(environmentBody);
  const environment = moon.clientProgramCheckEnvironment(canonicalJson(environmentBody),
    environmentBody.evidence_bundle_cid, false, false, true, false, false, false, false);
  assert.ok(environment);
  const outcome = moon.clientProgramPrepareEffectFreeWithParameters(
    document, 'json', environment, parameters);
  const prepared = moon.clientProgramPreparationReady(outcome);
  assert.ok(prepared, String(moon.clientProgramPreparationIssueCode(outcome)));
  const required = checked(moon.clientProgramPrepareLocalQueryRequirement(prepared, 0, 0,
    installedContracts, values, fragment, ordered));
  preparedOwners.set(required, prepared);
  return required;
}

function estimate(slots, duration, quantities = [137n, 103n, undefined]) {
  return {estimates: [{workSlots: Array.from({length: slots}, (_, index) => index),
    milliseconds: duration === undefined ? null : Number(duration)}],
  quantities: Object.fromEntries(['transferBytes', 'retainedBytes', 'moneyUnits']
    .map((key, index) => [key, quantities[index] === undefined ? null : Number(quantities[index])]))};
}

function choose(required, native, broad) {
  const source = {database: '/fixture/source.duckdb', schema: 'main', table: 'records',
    sourceRef: 'connector://crm/main/r#v'};
  const withSource = estimate => ({...estimate, basis: 'Test fixture', unit: 'milliseconds',
    inputConditions: {requirementCid: moon.clientProgramQueryRequirementCid(required), source}});
  const policy = moon.clientProgramCheckInstalledDuckDBPlanning({policy: 'estimatedLatency',
    candidates: {nativeQuery: withSource(native), broadQuery: withSource(broad)}});
  assert.notEqual(policy, undefined, 'the estimate must first be admitted');
  const result = checked(moon.clientProgramSelectInstalledDuckDBAcquisition(required,
    source.database, source.schema, source.table, source.sourceRef, ...contracts, policy));
  const dispatch = moon.clientProgramInstalledDuckDBDispatch(result);
  return {report: JSON.parse(moon.clientProgramInstalledDuckDBSelectionDocument(result)),
    native: dispatch.broad === false ? dispatch.acquisition : undefined,
    broad: dispatch.broad === true ? dispatch.acquisition : undefined};
}

test('one real requirement compares Native and Broad and keeps the exact selected payload', async () => {
  const required = await requirement();
  const broad = estimate(8, 20n, [421n, 303n, undefined]);
  const nativeWins = choose(required, estimate(11, 10n), broad);
  assert.equal(nativeWins.report.reason, 'EstimatedFastest');
  assert.equal(nativeWins.report.selectedCandidate, 'nativeQuery');
  assert.equal(nativeWins.report.selectedIndex, 0);
  assert.ok(nativeWins.native);
  assert.equal(nativeWins.broad, undefined);
  assert.equal(nativeWins.report.candidates.length, 2);
  assert.deepEqual(nativeWins.report.candidates.map(({registration}) => registration), ['duckdb', 'duckdb']);
  assert.deepEqual(nativeWins.report.candidates.map(({candidate, milliseconds,
    transferBytes, retainedBytes, moneyUnits}) => ({candidate, milliseconds,
    transferBytes, retainedBytes, moneyUnits})), [
    {candidate: 'nativeQuery', milliseconds: '10', transferBytes: '137',
      retainedBytes: '103', moneyUnits: null},
    {candidate: 'broadQuery', milliseconds: '20', transferBytes: '421',
      retainedBytes: '303', moneyUnits: null},
  ]);
  // Only one complete duration changes; the requirement and Broad estimate stay identical.
  const broadWins = choose(required, estimate(11, 30n), broad);
  assert.equal(broadWins.report.selectedCandidate, 'broadQuery');
  assert.equal(broadWins.report.selectedIndex, 1);
  assert.equal(broadWins.native, undefined);
  assert.ok(broadWins.broad);
  assert.equal(broadWins.report.requirementCid, nativeWins.report.requirementCid);
  assert.deepEqual(broadWins.report.candidates[1], nativeWins.report.candidates[1]);
  const tied = choose(required, estimate(11, 20n), broad);
  assert.equal(tied.report.selectedCandidate, 'nativeQuery');
  assert.equal(tied.report.reason, 'EstimatedFastest');
});

test('unknown complete duration or missing physical work defers without an executable payload', async () => {
  const required = await requirement();
  for (const native of [estimate(11, undefined), estimate(10, 1n)]) {
    const deferred = choose(required, native, estimate(8, 20n));
    assert.equal(deferred.report.status, 'deferred');
    assert.equal(deferred.report.reason, 'Deferred');
    assert.equal(deferred.report.selectedCandidate, null);
    assert.equal(deferred.report.candidates[0].milliseconds, null);
    assert.equal(deferred.native, undefined);
    assert.equal(deferred.broad, undefined);
  }
});

test('capability evidence filters a cheaper candidate before the common cost comparison', async () => {
  const required = await requirement([broadCapability]);
  const choice = choose(required, estimate(11, 1n), estimate(8, 20n));
  assert.equal(choice.report.nativeSupported, false);
  assert.equal(choice.report.broadSupported, true);
  assert.equal(choice.report.candidates.length, 1);
  assert.equal(choice.report.selectedCandidate, 'broadQuery');
  assert.equal(choice.report.selectedIndex, 0);
  assert.equal(choice.native, undefined);
  assert.ok(choice.broad);
  assert.equal(choice.report.estimates.nativeQuery.estimates[0].milliseconds, '1');
});

test('an empty eligible inventory has no executable payload or cheapest-candidate claim', async () => {
  const choice = choose(await requirement([]), estimate(11, 0n), estimate(8, 0n));
  assert.equal(choice.report.status, 'no_candidates');
  assert.equal(choice.report.reason, 'NoCandidates');
  assert.deepEqual(choice.report.candidates, []);
  assert.equal(choice.report.selectedCandidate, null);
  assert.equal(choice.native, undefined);
  assert.equal(choice.broad, undefined);
});

test('unsupported native compilation cannot win a cheap estimate with both capabilities advertised', async () => {
  const document = JSON.parse(program);
  document.stages[0].steps[0].filter = 'id + 1 > $minimum';
  const required = await requirement(undefined, JSON.stringify(document));
  const choice = choose(required, estimate(11, 1n), estimate(8, 20n));
  assert.equal(choice.report.nativeSupported, false);
  assert.equal(choice.report.selectedCandidate, 'broadQuery');
  assert.equal(choice.report.candidates.length, 1);
  assert.equal(choice.native, undefined);
  assert.ok(choice.broad);
  assert.throws(() => choose(required, estimate(11, -1n), estimate(8, 20n)));
});

test('malformed estimates do not silently remove a valid physical capability', async () => {
  const required = await requirement();
  const duplicate = estimate(11, 10n);
  duplicate.estimates.push({workSlots: [0], milliseconds: 1});
  for (const invalid of [duplicate, estimate(11, -1n),
    estimate(11, 1n, [-1n, undefined, undefined])]) {
    assert.throws(() => choose(required, invalid, estimate(8, 20n)));
  }
  assert.throws(() => choose(required, estimate(11, 10n), estimate(8, -1n)));
  const broadOnly = await requirement([broadCapability]);
  assert.throws(() => choose(broadOnly, duplicate, estimate(8, 20n)));
  const missingDuration = estimate(11, 10n);
  delete missingDuration.estimates[0].milliseconds;
  assert.throws(() => choose(required, missingDuration, estimate(8, 20n)));
});

const sourceLimits = {maxRows: 100, maxCells: 1000, maxTransportBytes: 100000,
  maxSqlBytes: 10000, maxParameters: 10, maxColumns: 10,
  memoryBytes: 128 * 1024 * 1024, threads: 1};

async function sourceOptions(required, observedMoon, outcome) {
  const authorization = await createNodeAuthorizationGate({
    configuration: canonicalJson({version: 'actql-execution-account-config/0.1',
      account_id: 'planner-ordering', entries: [{entry_id: 'read', outcome,
        principal: {all: true}, connection: {all: true}, resource: {all: true},
        operation: {any_of: ['read']}, exclusions: []}]}),
    context: {principal: 'planner-ordering', contextCid: 'sha256:' + 'c'.repeat(64)},
  });
  return {moon: observedMoon, preparedProgram: preparedOwners.get(required), registry: installedContracts,
    values, fragment, ordered,
    database: '/unopened-fixture.duckdb', schema: 'main', table: 'records',
    sourceAccess: {authorization, sourceRef: 'connector://crm/main/r#v'},
    transportLimits: sourceLimits,
    acquisitionPlanning: {policy: 'priority', priority: ['nativeQuery', 'broadQuery']}};
}

test('mandatory resource information and current authorization precede any priority or cost comparison', async () => {
  let comparisons = 0;
  const observedMoon = {...moon, clientProgramSelectInstalledDuckDBAcquisition(...args) {
    comparisons++;
    return moon.clientProgramSelectInstalledDuckDBAcquisition(...args);
  }};
  for (const capabilities of [[nativeCapability, broadCapability], [broadCapability]]) {
    const required = await requirement(capabilities);
    const options = await sourceOptions(required, observedMoon, 'allow');
    const incomplete = {...sourceLimits}; delete incomplete.memoryBytes;
    await assert.rejects(prepareCapturedDuckDBSource({...options, transportLimits: incomplete}),
      {code: 'InvalidLimits'});
    await assert.rejects(prepareCapturedDuckDBSource({...options, transportLimits: undefined}),
      {code: 'InvalidLimits'});
    assert.equal(comparisons, 0);
    const denied = await sourceOptions(required, observedMoon, 'deny');
    await assert.rejects(prepareCapturedDuckDBSource(denied),
      {runtimeCode: 'ACTQL_E_ACCOUNT_DENIED'});
    assert.equal(comparisons, 0);
  }
});

test('selection postponed by authorization can defer without starting source acquisition', async () => {
  const options = await sourceOptions(await requirement(), moon, 'allow');
  const current = options.sourceAccess.authorization;
  let permitted = false;
  options.sourceAccess = {...options.sourceAccess, authorization: {
    authorize: (...args) => permitted ? current.authorize(...args)
      : Promise.resolve({action: 'unsupported', reason: 'read_approval_required'}),
  }};
  options.acquisitionPlanning = {policy: 'estimatedLatency', candidates: {}};
  const preparedSource = await prepareCapturedDuckDBSource(options);
  assert.equal(preparedSource.selection, undefined);
  assert.throws(() => capturedDuckDBNativeConfiguration(preparedSource),
    {message: 'InstalledMultiSourceNativeAcquisitionRequired'});
  // Revising the original mutable object cannot change the prepared policy.
  options.acquisitionPlanning.policy = 'priority';
  delete options.acquisitionPlanning.candidates;
  options.acquisitionPlanning.priority = ['nativeQuery', 'broadQuery'];
  permitted = true;
  let ended;
  // The fixture database does not exist. Selection must defer before even the
  // technical file-grant lookup, and retain a definitive not_started outcome.
  await assert.rejects(openCapturedDuckDBSource({...options, preparedSource,
    reportAcquisitionFailure: failure => { ended = failure; }}),
  {code: 'InstalledSourceSelectionDeferred'});
  assert.equal(ended.outcome, 'not_started');
});

test('a prepared source binds its immutable mandatory transport policy', async () => {
  const options = await sourceOptions(await requirement(), moon, 'allow');
  options.transportLimits = {...sourceLimits};
  const preparedSource = await prepareCapturedDuckDBSource(options);
  assert.equal(preparedSource.selection.reason, 'HostPreferred');
  assert(preparedSource.selection.candidates.every(candidate => candidate.milliseconds === null &&
    candidate.transferBytes === null && candidate.retainedBytes === null && candidate.moneyUnits === null));
  options.transportLimits.memoryBytes *= 2;
  let ended;
  await assert.rejects(openCapturedDuckDBSource({...options, preparedSource,
    reportAcquisitionFailure: failure => { ended = failure; }}),
  {message: 'InstalledSourceResourcePolicyMismatch'});
  assert.equal(ended.outcome, 'not_started');
});

test('selected Broad acquisition contributes its original capacity without being relabeled Native', async () => {
  const options = await sourceOptions(await requirement([broadCapability]), moon, 'allow');
  const prepared = await prepareCapturedDuckDBSource(options);
  assert.equal(prepared.selection.selectedCandidate, 'broadQuery');
  assert.throws(() => capturedDuckDBNativeConfiguration(prepared),
    {message: 'InstalledMultiSourceNativeAcquisitionRequired'});
  assert.equal(typeof capturedModule.capturedDuckDBConfiguration, 'function');
  const configuration = capturedModule.capturedDuckDBConfiguration(prepared);
  const capacity = checked(moon.clientProgramCapturedAcquisitionCapacity(configuration));
  assert.equal(capacity.length, 2);
  assert.ok(capacity[0] > 0n);
  assert.ok(capacity[1] > 0n);
  assert.throws(() => capturedModule.capturedDuckDBConfiguration({}),
    {message: 'InstalledSourcePreparationMismatch'});
  assert.equal(prepared.selection.selectedCandidate, 'broadQuery');
});

test('one accounted Broad capture holds the original residual until confirmed cleanup', async () => {
  const root = fileURLToPath(new URL('../../', import.meta.url));
  execFileSync('moon', ['build', '--target', 'js', '--release',
    'src/physical_strategy_example'], {cwd: root, stdio: 'pipe'});
  const app = await import(pathToFileURL(join(root,
    '_build/js/release/build/physical_strategy_example/physical_strategy_example.js')));
  const requireDuckDB = createRequire(new URL('../connectors/duckdb/node/package.json', import.meta.url));
  const {DuckDBInstance} = requireDuckDB('@duckdb/node-api');
  const base = join(root, '_build/duckdb-fixtures');
  await mkdir(base, {recursive: true});
  const directory = await mkdtemp(join(base, 'broad-ledger-'));
  let captured, replacement;
  let cleanupAllowed = false;
  try {
    const database = join(directory, 'source.duckdb');
    const db = await DuckDBInstance.create(database);
    const connection = await db.connect();
    try {
      await connection.run('CREATE TABLE records(id DOUBLE, amount DOUBLE)');
      await connection.run('INSERT INTO records VALUES (3,30),(1,NULL),(2,20)');
    } finally { connection.closeSync(); db.closeSync(); }
    const observedMoon = {...moon, clientBroadResidualCleanup(owner) {
      return cleanupAllowed ? moon.clientBroadResidualCleanup(owner) :
        { $tag: 1, _0: false };
    }};
    const options = await sourceOptions(await requirement([broadCapability]), observedMoon, 'allow');
    options.database = database;
    const preparedSource = await prepareCapturedDuckDBSource(options);
    assert.equal(preparedSource.selection.selectedCandidate, 'broadQuery');
    const ledger = checked(app.applicationBoundedLedger({planning_work: 100000,
      attempts: 2, holdings: 1, transfer_bytes: 2n * BigInt(sourceLimits.maxTransportBytes),
      retained_bytes: 1000000000n, execution_bytes: 2000000000n}));
    captured = await openCapturedDuckDBSource({...options, preparedSource, ledger});
    const observation = JSON.parse(captured.capture.document());
    assert.equal(observation.output.rows_cid, contentCid([{id: 3}, {id: 2}]));
    assert.equal(observation.output.row_count, 2);
    assert.throws(() => captured.capture.bindInput(undefined, 0),
      {code: 'MoonBitHostFailure'});
    assert.equal(captured.acquisition.selection.selectedCandidate, 'broadQuery');
    const usage = () => ledgerUsageSnapshot(moon.clientProgramMultiCapturedLedgerUsage(ledger));
    const live = usage();
    assert.equal(live.attempts, 1n);
    assert.equal(live.holdings, 1n);
    assert.ok(live.transferredBytes > 0n);
    assert.ok(live.heldBytes > 0n);
    assert.equal(live.reservedRetentionBytes, 0n);
    assert.equal(live.reservedExecutionBytes, 0n);
    assert.equal(live.uncertainTransferBytes, 0n);
    assert.throws(() => captured.close(), {code: 'ResidualCleanupPending'});
    assert.deepEqual(usage(), live, 'unconfirmed cleanup keeps the original holding and charges');
    cleanupAllowed = true;
    await captured.close();
    // Confirmed cleanup releases the live holding and its bytes.
    const released = usage();
    assert.equal(released.holdings, 0n);
    assert.equal(released.heldBytes, 0n);
    assert.equal(released.reservedRetentionBytes, 0n);
    assert.equal(released.reservedExecutionBytes, 0n);
    assert.equal(released.attempts, live.attempts);
    assert.equal(released.transferredBytes, live.transferredBytes);
    assert.throws(() => captured.capture.source(), {code: 'ClosedSourceCapture'});

    const nextSource = await prepareCapturedDuckDBSource(options);
    replacement = await openCapturedDuckDBSource({...options, preparedSource: nextSource, ledger});
    assert.equal(JSON.parse(replacement.capture.document()).output.rows_cid, observation.output.rows_cid);
    const reused = usage();
    assert.equal(reused.holdings, 1n);
    assert.ok(reused.heldBytes > 0n);
    assert.equal(reused.attempts, 2n);
    assert.ok(reused.transferredBytes > released.transferredBytes);
    await captured.close();
    assert.deepEqual(usage(), reused, 'closing the retired capture leaves the replacement holding intact');
    await replacement.close();
    const retired = usage();
    assert.equal(retired.holdings, 0n);
    assert.equal(retired.heldBytes, 0n);
    assert.equal(retired.attempts, reused.attempts);
    assert.equal(retired.transferredBytes, reused.transferredBytes);
  } finally {
    cleanupAllowed = true;
    try { await replacement?.close(); }
    finally {
      try { await captured?.close(); }
      finally { await rm(directory, {recursive: true, force: true}); }
    }
  }
});
