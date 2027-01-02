// Cross-process acceptance against an already prepared, same-version consumer.
import assert from 'node:assert/strict';
import {execFile, execFileSync, spawn, spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {once} from 'node:events';
import {existsSync} from 'node:fs';
import {chmod, mkdir, readdir, readFile, realpath, rename, stat, writeFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {createServer} from 'node:https';
import type {AddressInfo} from 'node:net';
import {tmpdir} from 'node:os';
import {text} from 'node:stream/consumers';
import {setTimeout as delay} from 'node:timers/promises';
import {basename, dirname, isAbsolute, join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {fileURLToPath} from 'node:url';
import {promisify} from 'node:util';
import {admitInstalledNativeArtifact} from './native-cli-artifact-reader.mjs';
import {runInstalledSaveCancellationReplay} from './native-save-cancellation-scenario.mjs';
import {canonicalText} from './check-canonical-json.mjs';
import {adoptNativeLocalForTest, nativeLocalAdoptionRuntimeForTest} from './fixtures/native-local-adoption.mjs';
import {nativeCapacityRunRecords} from './fixtures/native-capacity-failed-run.mjs';
import {generatedProjectCsvRows, projectCsvBindingInputs} from './fixtures/project-csv-binding-data.mjs';
import {assertProjectCsvSourcesHaveNoBodies} from './fixtures/committed-model-settlement.fixture.mjs';
import {assertUnobservedSourcePlan, publicationWiresForRun, readCommittedRunSourceEvidence} from './fixtures/two-source-public-query.mjs';
import {localSourcePredicateCases, predicateAccounts, predicateUsage} from './fixtures/local-source-predicate-cases.mjs';
import {writeDeclaredQuerySource} from './fixtures/native-file-query-adoption.mjs';
import {checkInstalledProjectFileStore, type InstalledProjectFileStoreCase} from './fixtures/installed-project-file-store.mjs';
import {projectFileStoreKeyedSource, projectFileStoreLargeCsv, projectFileStoreOrdinaryCases, projectFileStorePriorResult,
  projectFileStoreSharedResultCases, projectFileStoreThreeCsvCases,
  projectFileStoreWideEnvironmentCases} from './fixtures/project-file-store-inventory-cases.mjs';
import {checkRefusedInitialAdoption} from './fixtures/refused-initial-adoption.fixture.mjs';
import {checkPublicCliDiagnostics} from './fixtures/public-cli-check-diagnostics.fixture.mjs';
import {valuesDeriveDocument} from './fixtures/native-workerd-relations.mjs';
import {countSourceCredentialJournalEntries} from './fixtures/local-file-credential-journal.fixture.mjs';
import {committedEffectApprovalExit, observeEffectRetirement, readModelApprovalSourceReservations}
  from './fixtures/committed-effect-approval.fixture.mjs';
import {assertTwoKeySettlementLookup, readModelResponseCommits, readOriginalModelCalls, stopAfterObservedModelCommit}
  from './fixtures/committed-model-settlement.fixture.mjs';
import {adoptedDirectModelProfile, adoptedDirectModelProgram, checkAdoptedDirectModelRequest, expectedDirectModelResult}
  from './fixtures/direct-model-physical.fixture.mjs';
import {checkTerminalMockRows, terminalMockScenario}
  from '../adapters/host-node/fixtures/mock-project-terminal-public.mjs';
import {nativeJoinedFileInput} from './fixtures/native-joined-model-run.mjs';
import {projectInitialAdoptionArguments} from '../packages/native-cli/lib/project-scaffold.mjs';
import {after as effectAfter, before as effectBefore, definition as effectDefinition, files as effectFiles}
  from '../adapters/host-node/fixtures/mock-nullable-update.fixture.mjs';
import {fileCreateMockProject} from '../adapters/connectors/salesforce/test/mock-file-create.fixture.mjs';
import {overlappingResourceMockProject} from '../adapters/host-node/fixtures/mock-multiple-targets.fixture.mjs';
import {nativeFixtureContractCid} from './fixtures/native-finite-run-policy.mjs';
import {adoptInstalledModelClient, checkControlledFileModelEffect, checkDirectFileModelEffect, directFileEffectOperation, httpsRealization,
  installedModelInputs} from './fixtures/installed-file-model-effect.mjs';
import {checkProjectFileModelApproval, checkJoinedHttpsSecondLease, checkOrderedFileModelReplyLoss, invokeJoinedModelClient, readJoinedModelLease, retainedDependentModelPrefix,
  type JoinedModelPhase} from './fixtures/installed-dependent-model.fixture.mjs';
import {requireDeclaredModelResultPort} from './fixtures/native-model-custody-observation.mjs';
import {projectFileStoreReviewer} from './fixtures/project-file-store-reviewer.mjs';
import {assertSavedRunReread, assertSourceAvailability, savedRunState} from './fixtures/saved-run-state.fixture.mjs';
import {modelObservationPolicy} from './fixtures/native-file-model-effect-policy.mjs';
import {effectTargetSnapshot, observeInstalledModel} from './native-cli-model-scenario.mjs';
import {nativeOrderedMockModelDeleteFixture} from './native-project-configuration-fixture.mjs';
import {captureNativeMockCommand, nativeLauncherEnvelope,
  nativeProjectAcceptanceObservations} from './native-cli-mock-scenario.mjs';
import {observeSiblingResultReaders, observeTwoSourceProvider} from './fixtures/public-query-input.mjs';
import {checkoutState} from './packed-client-packages.mjs';
import {createOwnedScratch} from './owned-scratch.mjs';
import localSqliteFormat from './local-sqlite-format.json' with {type: 'json'};
import {inspectCommittedSourceRun, inspectNamedResultManifest, inspectNativeLocalSourceFixture, installedDistinctSourceFixture, selectFixtureCompute,
  residentSourceFixturePermission as permission, writeFiniteSourcePolicyFixture, writeFiniteValuesOperatorFixture}
  from './test-native-local-source-result.mjs';
import type {WireRunStateShape} from '../packages/client-wire/client-host.generated.js';
import type {WireExplanationContext} from '../packages/client-wire/interactive-control.generated.js';
import type {RunReference, RunState, SubmissionReference} from '../packages/sdk/index.mjs';
import {checkAdoptedDuckDbPhysicalIdentifiers} from '../adapters/connectors/duckdb/test/adopted-physical-identifiers.fixture.mjs';
import {checkAdoptedDuckDbOrder, checkAdoptedDuckDbQueryRowBound}
  from '../adapters/connectors/duckdb/test/adopted-query-row-bound.fixture.mjs';

const [consumer, platformPackage, sourceSha, duckdbLibrary, selection, ...extra] = process.argv.slice(2);
const reviewResourceRefusalEntry = selection === '--project-file-store' &&
  extra[0] === 'review-resource-refusal' && extra.length === 2 &&
  (extra[1] === 'cli' || extra[1] === 'sdk') ? extra[1] : undefined;
const storeCase = selection === '--project-file-store' && (extra.length === 1 || reviewResourceRefusalEntry !== undefined) &&
  (extra[0] === 'split-51-50' || extra[0] === 'keyed-1' || extra[0] === 'cli-82' || extra[0] === 'cli-101' ||
    extra[0] === 'sdk-101' || extra[0] === 'publication-capacity' || extra[0] === 'listing-publication-capacity' ||
    extra[0] === 'sdk-listing-publication-capacity' || extra[0] === 'wide-environment' ||
    extra[0] === 'keyed-1-cli' || extra[0] === 'split-51-50-cli' || extra[0] === 'split-51-50-sdk' ||
    extra[0] === 'claim-recovery' || extra[0] === 'receipt-recovery' || extra[0] === 'initial-refusal' ||
    extra[0] === 'review-boundary' || extra[0] === 'review-resource-refusal' ||
    extra[0] === 'three-csv-serialize' || extra[0] === 'shared-result-serialize')
  ? extra[0] : undefined;
const largeModelApprovalEntry = selection === '--project-model-approval-large-file' &&
  extra.length === 1 && (extra[0] === 'cli' || extra[0] === 'sdk') ? extra[0] : undefined;
const engineAcceptanceOutput = selection === '--engine-public-acceptance' &&
  extra.length === 1 && (extra[0] === 'result' || extra[0] === 'store') ? extra[0] : undefined;
const engineAcceptanceRows = [1, 200, 400, 1000] as const;
const internalResultRows = ([100, 128, 129, ...engineAcceptanceRows] as const).find(rows => String(rows) === extra[1]);
const internalResult = selection === '--engine-internal-result' &&
  (extra.length === 2 || (extra.length === 3 &&
    (extra[2] === 'same-unit' || (internalResultRows === 100 && extra[2] === 'later-source')))) &&
  (extra[0] === 'cli' || extra[0] === 'local' || extra[0] === 'https') &&
  internalResultRows !== undefined
  ? {transport: extra[0], rows: internalResultRows,
    ...(extra[2] === 'same-unit' ? {sameUnit: true as const} : {}),
    ...(extra[2] === 'later-source' ? {sourceAfterInfer: true as const} : {})} as const : undefined;
const laterSourceAcceptance = selection === '--engine-later-source';
const lookupBeforeSourceReviewCapacity = selection === '--lookup-before-source-review-capacity-sdk';
const laterRegisteredQueryAcceptance = selection === '--engine-later-registered-query';
const sourceExpiresWhileSending = selection === '--engine-source-expiry-during-model';
const selectedSibling = laterSourceAcceptance && extra.length === 3 && extra[0] === 'selected-result' &&
  (extra[1] === 'cli' || extra[1] === 'sdk') && (extra[2] === 'events' || extra[2] === 'labels')
  ? {entry: extra[1], resource: extra[2]} as const : undefined;
const engineStoreDefaultsFile = process.env.ACTQL_ENGINE_PRODUCT_STORE_DEFAULTS;
const deferredModelSourceFanIn = selection === '--project-model-source-fan-in-sdk' &&
  extra.length === 1 && extra[0] === 'one-source-two-predecessor-models';
const repeatedSourceResultEntry = selection === '--model-unit-imports' &&
  extra.length === 2 && extra[0] === 'repeated-source-result' &&
  (extra[1] === 'cli' || extra[1] === 'sdk') ? extra[1] : undefined;
const modelCancellationSdkOnly = selection === '--model-send-cancellation' &&
  extra.length === 1 && extra[0] === 'sdk';
const sharedLookupSdkOnly = (selection === '--project-shared-lookup-two-direct-inputs' ||
  selection === '--project-shared-lookup-joined-listing') && extra.length === 1 && extra[0] === 'sdk';
if (internalResult || laterSourceAcceptance || laterRegisteredQueryAcceptance || sourceExpiresWhileSending) {
  assert(engineStoreDefaultsFile && isAbsolute(engineStoreDefaultsFile));
}
assert(duckdbLibrary && (extra.length === 0 || storeCase !== undefined || largeModelApprovalEntry !== undefined ||
  engineAcceptanceOutput !== undefined || internalResult !== undefined || modelCancellationSdkOnly ||
  sharedLookupSdkOnly || deferredModelSourceFanIn || selectedSibling !== undefined ||
  repeatedSourceResultEntry !== undefined) &&
  (selection === undefined || selection === '--project-source-diagnostics' ||
    selection === '--ordered-file-model-effect' ||
    selection === '--ordered-file-model-effect-cli' || selection === '--file-effect-with-unused-model' ||
    selection === '--project-file-model-approval' ||
    selection === '--ordered-file-model-reply-loss' ||
    selection === '--ordered-mock-model-effect' || selection === '--ordered-mock-model-effect-three-stage' ||
    selection === '--pure-project-mock-infer' || selection === '--controlled-file-model-effect' ||
    selection === '--deal-review-result-refusal' ||
    selection === '--read-only-effect' ||
    selection === '--effect-mapping-refusal' ||
    selection === '--file-create-from-model' || selection === '--adopted-source-namespace' ||
    selection === '--static-source-explanation' || selection === '--duckdb-source-start-order' ||
    selection === '--terminal-serialization-capacity' || selection === '--signed64-csv' || selection === '--signed64-sum' || selection === '--initial-fragment-work-refusal' ||
    selection === '--cli-pre-plan-refusal' ||
    selection === '--confirmed-submission-refusal-parity' ||
    selection === '--project-file-listing-capacity' || selection === '--empty-result-consumers' ||
    selection === '--serialized-csv-model-refusal' ||
    selection === '--project-file-store' || selection === '--adopted-dependent-model-reply-loss' ||
    selection === '--adopted-dependent-model-recovery' ||
    selection === '--project-request-lookup' || selection === '--project-file-cancel-read-race' ||
    selection === '--project-csv-bindings' || selection === '--project-csv-sets' ||
    selection === '--project-bounded-sql-operators' || selection === '--project-window-group-startup' ||
    selection === '--project-check-environment' ||
    selection === '--project-model-approval' || selection === '--model-http-check-parity' ||
    selection === '--project-model-approval-csv' ||
    selection === '--project-model-source-retirement' ||
    selection === '--project-model-source-fan-in-sdk' ||
    selection === '--project-model-approval-csv-int64' || selection === '--project-shared-lookup-model-approval' ||
    selection === '--project-shared-lookup-model-imports' ||
    selection === '--project-shared-lookup-two-direct-inputs' ||
    selection === '--project-lookup-occurrence-authority' ||
    selection === '--project-shared-lookup-joined-listing' ||
    selection === '--project-shared-lookup-model-settlement-cuts' ||
    selection === '--project-independent-lookup-models' ||
    largeModelApprovalEntry !== undefined || selection === '--lookup-model-egress' || selection === '--values-model-store' ||
    selection === '--model-effect-writer-undeclared' ||
    selection === '--values-model-result' || selection === '--model-unit-imports' ||
    selection === '--cancelled-save-replay' || selection === '--engine-public-acceptance' ||
    selection === '--model-send-cancellation' || laterSourceAcceptance ||
    laterRegisteredQueryAcceptance || sourceExpiresWhileSending ||
    selection === '--lookup-before-source-review-sdk' || lookupBeforeSourceReviewCapacity || selection === '--lookup-two-source-reviews' ||
    selection === '--lookup-two-source-reviews-https' ||
    selection === '--engine-internal-result' && internalResult !== undefined ||
    selection === '--model-csv-publication-in-process' ||
    selection === '--interop-with-installed-run-shapes' ||
    selection === '--joined-https-model-lease' ||
    selection === '--saved-result-read-geometry' || selection === '--ordered-result-dependencies-sdk' ||
    selection === '--local-file-predicates' ||
    selection === '--project-listing-union-content' || selection === '--project-listing-source-receipts' ||
    selection === '--project-multiple-lookup-result-refusal' ||
    selection === '--pure-lookup-consumers' ||
    selection === '--pure-lookup-model-resume'),
  'Pass the installed consumer directory, Native platform package directory, commit SHA and DuckDB library, then optionally a case');
assert(isAbsolute(consumer) && isAbsolute(platformPackage) && isAbsolute(duckdbLibrary));
const checkout = checkoutState(fileURLToPath(new URL('../', import.meta.url)));
assert(checkout.clean && checkout.revision === sourceSha, 'Use the exact clean acceptance source');
const artifact = await admitInstalledNativeArtifact(platformPackage, sourceSha);
const localNode = join(consumer, 'node_modules/@actql/local-node');
const internalCliOnly = internalResult?.transport === 'cli';
if (!internalCliOnly) {
  const sdkArtifact = JSON.parse(await readFile(join(localNode, '_build/local-runtime/artifact.json'), 'utf8'));
  assert.equal(sdkArtifact.sourceSha, sourceSha);
  assert.equal(sdkArtifact.localRuntime.sha256, artifact.localRuntime?.sha256);
}
const {DuckDBInstance}: typeof import('@duckdb/node-api') =
  createRequire(join(internalCliOnly ? consumer : localNode, 'package.json'))('@duckdb/node-api');
const cli = join(consumer, 'node_modules/actql/bin/actql.mjs');
const execFileAsync = promisify(execFile);
const scratch = await createOwnedScratch({parent: await realpath(tmpdir()), prefix: 'actql-installed-source-interop-',
  label: 'Installed Local Source interoperability', digests: () => ['report.json']});
const report: object[] = [];
const modelContext = {artifact, platformPackage, consumer, sourceSha, scratch, report};
const delayedSourceClose = String.raw`
function delayFailedSourceClose(registerHooks, selectedPath) {
  registerHooks({load(url, context, nextLoad) {
    const loaded = nextLoad(url, context);
    if (!url.endsWith('/duckdb/node/cooperative-source.mjs')) return loaded;
    const source = Buffer.from(loaded.source).toString();
    const declaration = 'export function bindCooperativeDuckDBRead(';
    assert(source.includes(declaration));
    return {...loaded, source: source.replace(declaration, 'function originalDuckDBRead(') +
      '\nexport function bindCooperativeDuckDBRead(...args) {\n' +
      '  const original = originalDuckDBRead(...args);\n' +
      '  return async (path, ...request) => {\n' +
      '    const result = await original(path, ...request);\n' +
      '    if (path !== ' + JSON.stringify(selectedPath) + ') return result;\n' +
      '    if (result.outcome !== "failed") throw new Error("Withheld Source did not fail");\n' +
      '    let probes = 0;\n' +
      '    return {...result, closed() {\n' +
      '      const actual = result.closed();\n' +
      '      const confirmed = ++probes > 1 && actual;\n' +
      '      console.error("Source close " + probes + ": " + confirmed);\n' +
      '      return confirmed;\n' +
      '    }};\n' +
      '  };\n' +
      '}\n'};
  }});
}`;
function requireProtectedSource(result: {outcome: string; report?: {
  verdict: string; coverage: unknown; reasons: unknown; requirements: unknown; runnable: {verdict: string};
}}) {
  assert.equal(result.outcome, 'completed');
  const {report} = result;
  assert(report);
  assert.equal(report.verdict, 'undetermined');
  assert.deepEqual(report.coverage, {
    limits: [],
    unresolved: [{boundary: 'source_resolution', reason: 'unresolved_protected'}],
  });
  assert.deepEqual(report.reasons, []);
  assert.deepEqual(report.requirements, []);
  assert.equal(report.runnable.verdict, 'no');
  return report.runnable;
}

function protectedLookupCheck(result: Parameters<typeof requireProtectedSource>[0]) {
  requireProtectedSource(result);
  assert(result.report);
  const {verdict, coverage, reasons, requirements, runnable} = result.report;
  return {outcome: result.outcome, verdict, coverage, reasons, requirements, runnable};
}

const sourceRegistrationCheck = String.raw`
${requireProtectedSource.toString()}

function requireSourceAbsence(result, code, facts) {
  assert.equal(result.outcome, 'completed');
  assert.equal(result.report.verdict, 'invalid', JSON.stringify(result.report));
  assert.deepEqual(result.report.reasons.map(reason => ({code: reason.code, facts: reason.facts})),
    [{code, facts}]);
}

function checkSourceAlias(check, relation = 'fixture.absent') {
  return check('SELECT id FROM ' + relation, {kind: 'text', format: 'sql', scope: 'bound_input'});
}

function requireQueryAliasAbsence(result) {
  requireSourceAbsence(result, 'query_alias_absent', {namespace: 'fixture-aliases',
    reference: [{value: 'fixture', quoted: false}, {value: 'absent', quoted: false}]});
}

async function checkSourceRegistration(client, source, canRead, disclosable = false) {
  const firstStage = source.stages[0];
  const registered = {
    version: 'actql/0.1', id: 'check-source-registration', stages: [firstStage],
    results: {answer: {from: {stage: firstStage.id, result: 'rows'}}},
  };
  const check = original => client.check(original, {kind: 'program', scope: 'bound_input'});
  const present = await check(registered);
  if (canRead) {
    assert.equal(present.outcome, 'completed');
    assert.equal(present.report.verdict, 'verified', JSON.stringify(present.report));
  }
  const registeredName = firstStage.inputs.remote.connector;
  const absentName = 'unregistered-fixture-source';
  assert.equal(typeof registeredName, 'string');
  assert.notEqual(registeredName, absentName);
  const unregistered = structuredClone(registered);
  unregistered.stages[0].inputs.remote.connector = absentName;
  const absent = await check(unregistered);
  if (disclosable) {
    const {resource, view} = firstStage.inputs.remote;
    requireSourceAbsence(absent, 'source_selector_unregistered', {
      namespace: 'fixture-selectors', connector: absentName, resource,
      ...(view === undefined ? {} : {view}),
    });
    return;
  }
  const absentRunnable = requireProtectedSource(absent);
  if (!canRead) assert.deepEqual(requireProtectedSource(present), absentRunnable);
  for (const result of canRead ? [absent] : [present, absent]) {
    const diagnostics = JSON.stringify(result.report);
    assert(!diagnostics.includes(registeredName));
    assert(!diagnostics.includes(absentName));
  }
}
`;
const sourceCapacityProblem = {code: 'ACTQL_E_EXECUTION_LIMIT', classification: 'implementation_limit'};
const sdkOperation = `
import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {createRequire, registerHooks} from 'node:module';
const observeTwoSourceProvider = ${observeTwoSourceProvider.toString()};
const observeSiblingResultReaders = ${observeSiblingResultReaders.toString()};
${sourceRegistrationCheck}
const [root, action, input, reference, submission, names, sourceCloseProbe, refusalProblem] = process.argv.slice(1);
const delayedSource = sourceCloseProbe ? JSON.parse(sourceCloseProbe) : undefined;
const delayedClose = delayedSource?.withheld;
const expectedRefusal = refusalProblem === undefined
  ? ${JSON.stringify(sourceCapacityProblem)}
  : JSON.parse(refusalProblem);
if (delayedClose) {
  ${delayedSourceClose}
  delayFailedSourceClose(registerHooks, delayedClose);
}
const {connect} = await import('@actql/node');
const sourceProvider = delayedSource === undefined ? undefined : observeTwoSourceProvider(
  createRequire(new URL(import.meta.resolve('@actql/local-node')))('@duckdb/node-api'),
  delayedSource.files);
const physicalStarts = [];
let sourceSecretCalls = 0;
const open = () => connect({mode: 'local', durability: 'durable', installation: {directory: root,
  resolveSourceSecret() {
    sourceSecretCalls += 1;
    throw new Error('Local Source work requested an external credential');
  },
  authorization: {observe(name, detail) {
    if (name === 'physical_start_reserved') physicalStarts.push(detail.ref);
    throw new Error('A diagnostic observer cannot change a Run outcome');
  }}}});
if (action === 'refuse-populated-local') {
  await assert.rejects(open(), {code: 'LocalHostOpeningUnavailable'});
  assert.equal(sourceSecretCalls, 0);
  process.exit(0);
}
const client = await open();
async function observeFailedAcquisition(execution) {
  const state = await execution.status();
  assert.equal(state.status, 'failed');
  assert.equal(state.control?.physical_stop, 'confirmed');
  assert.equal(state.result_available, false);
  assert.equal(typeof state.terminal_error?.code, 'string');
  await assert.rejects(execution.result('answer').all(), {code: 'ResultUnavailable'});
  return {ref: execution.ref, runId: state.run_id, revision: state.revision,
    physicalStop: state.control.physical_stop, resultAvailable: state.result_available,
    terminalError: state.terminal_error};
}
let expectedPhysicalStarts = [];
try {
  if (action === 'plan-values') {
    console.log(JSON.stringify((await client.explain('SELECT 42 AS answer', {format: 'sql'})).plan));
  } else if (action === 'explain-source') {
    console.log(JSON.stringify(await client.explain(JSON.parse(await readFile(input, 'utf8')))));
  } else if (action === 'first-open-values' || action === 'read-default-values') {
    const existing = await client.lookupRequest('first-local');
    const result = await client.sql('SELECT 42 AS answer', undefined, {requestId: 'first-local'});
    if (action === 'first-open-values') {
      assert.deepEqual(existing, {kind: 'not_found'});
      expectedPhysicalStarts = [result.ref.run];
    } else {
      assert.equal(existing.kind, 'found');
      assert.deepEqual(existing.ref, result.ref.run);
    }
    const lookup = await client.lookupRequest('first-local');
    assert.equal(lookup.kind, 'found');
    assert.deepEqual(lookup.ref, result.ref.run);
    assert.deepEqual(await result.execution.result('main').all(), [{answer: 42}]);
    console.log(JSON.stringify(result.ref.run));
  } else if (action === 'explain-source-sql') {
    const sql = await readFile(input, 'utf8');
    const explained = await client.explain(sql, {format: 'sql'});
    assert.equal(explained.plan.provider_io, 0);
    console.log(JSON.stringify(explained));
  } else if (action === 'protected-alias') {
    const sql = await readFile(input, 'utf8');
    const checked = await client.check(sql, {kind: 'text', scope: 'bound_input', format: 'sql'});
    requireProtectedSource(checked);
    const code = await client.explain(sql, {format: 'sql'}).then(
      () => assert.fail('A protected alias must not yield a plan'), error => error.code);
    assert.equal(typeof code, 'string');
    assert(!['ClientHostFailure', 'RunObservationAccessDenied', 'ClientConnectionDenied'].includes(code), code);
    console.log(JSON.stringify({coverage: checked.report.coverage, code}));
  } else if (action === 'check-source-alias') {
    const sql = await readFile(input, 'utf8');
    console.log(JSON.stringify(await client.check(sql, {kind: 'text', scope: 'bound_input', format: 'sql'})));
  } else if (action === 'check-complete-source-namespace') {
    await checkSourceRegistration(client, JSON.parse(await readFile(input, 'utf8')), true, true);
    requireQueryAliasAbsence(await checkSourceAlias(client.check.bind(client)));
    assert.deepEqual(await client.checkpoints({limit: 1}), {items: []});
  } else if (action === 'check-visible-source-registration' || action === 'check-hidden-source-registration') {
    const canRead = action === 'check-visible-source-registration';
    await checkSourceRegistration(client, JSON.parse(await readFile(input, 'utf8')), canRead);
    if (canRead) {
      const sqlCheck = relation => client.check('SELECT id FROM ' + relation, {
        kind: 'text', format: 'sql', scope: 'bound_input',
      });
      assert.equal((await sqlCheck('fixture.records')).report?.verdict, 'verified');
      assert.equal((await client.explain('SELECT id FROM fixture.records', {format: 'sql'})).plan.provider_io, 0);
      const absent = await sqlCheck('fixture.absent');
      requireProtectedSource(absent);
      assert(!JSON.stringify(absent.report).includes('fixture.absent'));
    }
  } else if (action === 'submit' || action === 'refuse' || action === 'withhold-refusal' || action === 'fail-acquisition') {
    const submissionRef = client.newSubmission();
    await writeFile(submission, JSON.stringify(submissionRef));
    const source = await readFile(input, 'utf8');
    if (action === 'refuse') {
      await assert.rejects(client.run(source, {format: 'json', submissionRef}), error => {
        assert.equal(error.code, 'SubmissionPreparationFailed');
        assert.equal(error.outcome.kind, 'preparation_failed');
        assert.deepEqual(error.outcome.submissionRef, submissionRef);
        assert.deepEqual(error.outcome.problem, expectedRefusal);
        return true;
      });
    } else if (action === 'withhold-refusal') {
      await assert.rejects(client.run(source, {format: 'json', submissionRef}), error => {
        assert.equal(error.code, 'SubmissionUnknown');
        assert.equal(error.outcome, undefined);
        assert(!String(error.cause).includes(expectedRefusal.code));
        return true;
      });
    } else if (action === 'fail-acquisition') {
      const execution = await client.run(source, {format: 'json', submissionRef});
      if (delayedClose) console.error('Source Run returned');
      expectedPhysicalStarts = [execution.ref];
      console.log(JSON.stringify(await observeFailedAcquisition(execution)));
    } else {
      const execution = await client.run(source, {format: 'json', submissionRef});
      expectedPhysicalStarts = [execution.ref];
      await writeFile(reference, JSON.stringify(execution.ref));
      console.log(JSON.stringify({ref: execution.ref, pid: process.pid}));
    }
  } else if (action === 'submit-initial-refusal') {
    const submissionRef = client.newSubmission();
    await writeFile(submission, JSON.stringify(submissionRef));
    const source = await readFile(input, 'utf8');
    await assert.rejects(client.run(source, {format: 'json', submissionRef}), error => {
      assert.equal(error.code, 'SubmissionNotAccepted');
      assert.equal(error.outcome.kind, 'not_accepted');
      assert.deepEqual(error.outcome.submissionRef, submissionRef);
      assert.deepEqual(error.outcome.problem, expectedRefusal);
      console.log(JSON.stringify(error.outcome));
      return true;
    });
  } else if (action === 'lookup-refusal') {
    console.log(JSON.stringify(await client.lookupSubmission(JSON.parse(await readFile(submission, 'utf8')))));
  } else if (action === 'lookup-failed' || action === 'lookup-ready') {
    const submissionRef = JSON.parse(await readFile(submission, 'utf8'));
    const observed = await client.lookupSubmission(submissionRef);
    if (action === 'lookup-failed') {
      assert.equal(observed.kind, 'preparation_failed');
      assert.deepEqual(observed.submissionRef, submissionRef);
      assert.deepEqual(observed.problem, expectedRefusal);
      assert.equal(observed.admission, undefined);
      const source = await readFile(input, 'utf8');
      await assert.rejects(client.run(source, {format: 'json', submissionRef: observed.submissionRef}), error => {
        assert.equal(error.code, 'SubmissionPreparationFailed');
        assert.deepEqual(error.outcome, observed);
        return true;
      });
      console.log(JSON.stringify(observed));
    } else {
      assert.equal(observed.kind, 'ready');
      assert.deepEqual(observed.admission.ref, JSON.parse(await readFile(reference, 'utf8')));
    }
  } else if (action === 'failed-run-status' || action === 'resubmit-failed') {
    const submissionRef = JSON.parse(await readFile(submission, 'utf8'));
    const observed = await client.lookupSubmission(submissionRef);
    assert.equal(observed.kind, 'ready');
    const execution = action === 'resubmit-failed'
      ? await client.run(await readFile(input, 'utf8'), {format: 'json', submissionRef})
      : await client.attach(observed.admission.ref);
    assert.deepEqual(execution.ref, observed.admission.ref);
    console.log(JSON.stringify(await observeFailedAcquisition(execution)));
  } else {
    const ref = JSON.parse(await readFile(reference, 'utf8'));
    const execution = await client.attach(ref);
    assert.deepEqual(execution.ref, ref);
    if (action === 'read-plan') {
      console.log(JSON.stringify(await execution.explain()));
    } else {
      const sourceUnavailable = action === 'read-without-source-configuration';
      if (sourceUnavailable) {
        const {program, requestId, sourceRef} = JSON.parse(input);
        const source = await readFile(program, 'utf8');
        const submissionRef = JSON.parse(await readFile(submission, 'utf8'));
        assert.throws(() => client.newSubmission(), {code: 'SubmissionEpochUnavailable'});
        await assert.rejects(client.run(source, {format: 'json', submissionRef}),
          {code: 'SubmissionEpochUnavailable'});
        const unavailable = {code: 'LocalSourceOriginalUnavailable'};
        const refusedCancellation = error => {
          assert.equal(error.code, 'CancellationUnknown');
          assert.equal(error.cause?.code, unavailable.code);
          return true;
        };
        await assert.rejects(client.cancelRequest(requestId), refusedCancellation);
        await assert.rejects(execution.cancel(), refusedCancellation);
        await assert.rejects(execution.reconcile(), unavailable);
        await assert.rejects(client.resources(sourceRef), unavailable);
        assert.equal((await execution.status()).status, 'succeeded');
      } else {
        assert.equal(action, 'read-cli-and-check-cancellation');
        const cancelled = await client.cancelRequest(input);
        assert.equal(cancelled.kind, 'already_terminal');
        assert.equal(cancelled.requestId, input);
        assert.deepEqual(cancelled.ref, ref);
      }
      const rows = {};
      for (const name of JSON.parse(names)) rows[name] = await execution.result(name).all();
      const expectedEarlierRows = process.env.ACTQL_TEST_EARLIER_RESULT_ROWS;
      if ('earlier' in rows && expectedEarlierRows !== undefined) {
        assert.equal(rows.earlier.length, Number(expectedEarlierRows));
      }
      const siblingReaders = 'earlier' in rows &&
          (expectedEarlierRows === undefined || Number(expectedEarlierRows) > 1)
        ? await observeSiblingResultReaders(assert, execution.result('earlier'), rows.earlier)
        : undefined;
      console.log(JSON.stringify({ref, pid: process.pid, rows, siblingReaders}));
    }
  }
} finally {
  await client.close();
  assert.equal(sourceSecretCalls, 0);
  assert.deepEqual(physicalStarts, expectedPhysicalStarts);
  if (sourceProvider !== undefined) {
    const {sourceReads, sourceProviderOpens} = sourceProvider.snapshot();
    sourceProvider.restore();
    if (action !== 'fail-acquisition') {
      assert.equal(sourceReads, 0);
      assert.deepEqual(sourceProviderOpens, []);
    }
  }
}`;


function installedFileJoinProgram(files: ReturnType<typeof nativeJoinedFileInput>, inputResultNames: readonly string[]) {
  const joined = {from: {stage: files.source.id, result: 'rows'}};
  const base = {version: 'actql/0.1', id: 'installed-file-source-join'};
  if (inputResultNames.length === 0) {
    return {...base, stages: [files.source], results: {answer: joined}};
  }
  const capture = (id: string, remote: (typeof files.source.inputs)[keyof typeof files.source.inputs], fields: string[]) => ({
    id, inputs: {remote}, steps: [{from: 'remote', select: fields, as: 'captured'}],
    results: {rows: {from: 'captured', fields}},
  });
  const accounts = capture('accounts', files.source.inputs.account, ['id', 'notes']);
  const usage = capture('usage', files.source.inputs.usage, ['id', 'active_users', 'trend']);
  const left = {result: {stage: accounts.id, result: 'rows'}};
  const right = {result: {stage: usage.id, result: 'rows'}};
  return {...base, stages: [accounts, usage, {...files.source, inputs: {account: left, usage: right}}],
    results: {answer: joined, ...Object.fromEntries(inputResultNames.map(name => [name, {from: left.result}]))}};
}

async function fixture(name: string, {repeatedSourceAttempts, observedRows, fileSource, cancellation = false,
  https = false, residentQueryAlias = false, preferBroadForSecond = false, preferNativeCompute = false,
  submissionTtlMs = 60_000}: {
  repeatedSourceAttempts?: number; observedRows?: number;
  fileSource?: 'joined' | 'joined-with-input-results'; cancellation?: boolean;
  https?: boolean; residentQueryAlias?: boolean; preferBroadForSecond?: boolean; preferNativeCompute?: boolean;
  submissionTtlMs?: number;
} = {}) {
  const root = join(scratch.path, name);
  const sourceDirectory = join(root, 'source');
  await mkdir(root, {mode: 0o700});
  await Promise.all(['source', 'results', 'home'].map(path => mkdir(join(root, path), {mode: 0o700})));
  const selected = await installedDistinctSourceFixture(await inspectNativeLocalSourceFixture(true), 'forward');
  const files = fileSource ? nativeJoinedFileInput() : undefined;
  const filePayload = join(root, 'source-data.json');
  const earlierFileResults = files && fileSource === 'joined-with-input-results'
    ? ['earlier', 'earlier_alias'].map(resultName => ({resultName, unordered: false,
      rows: [{id: 'joined-1', notes: files.expectedInput.notes}]}))
    : [];
  const expected = files ? [{resultName: 'answer', unordered: false,
    rows: [{id: 'joined-1', ...files.expectedInput}]}, ...earlierFileResults] : selected.expectedResults;
  const names = expected.map(item => item.resultName).reverse();
  const source = selected.sourceOriginal;
  for (const estimate of source.native.source.estimates) {
    estimate.native_capacity.execution_bytes = 224 * 1024 * 1024;
    if (observedRows !== undefined) {
      for (const rate of estimate.local_rates) Object.assign(rate, {fixed_ms: 110, per_row_ms: 0});
      for (const rate of estimate.native_rates) Object.assign(rate, {fixed_ms: 10, per_row_ms: 20});
    }
  }
  if (observedRows !== undefined) {
    const left = selected.databaseRows['records.duckdb'];
    for (let id = left.length + 1; id <= observedRows; id++) left.push({id, amount: id * 10});
  }
  if (repeatedSourceAttempts !== undefined) {
    source.native.source.ledger.attempts = repeatedSourceAttempts;
    const [left, right] = selected.program.stages;
    assert(left?.inputs.remote && right?.inputs.remote);
    right.inputs = left.inputs;
    right.steps = structuredClone(left.steps);
  } else if (!files) {
    // A second consumer of the left capture can run independently of the
    // two-input JOIN and SORT. Retain both so neither task can be skipped.
    const branch: (typeof selected.program.stages)[number] = {
      id: 'filter_left',
      inputs: {input: {result: {stage: 'left', result: 'rows'}}},
      steps: [{filter: 'id > 0', as: 'kept'}, {select: ['id', 'amount'], as: 'projected'}],
      results: {rows: {from: 'projected', fields: ['id', 'amount']}},
    };
    selected.program.stages.push(branch);
    selected.program.results.earlier_alias = {from: {stage: branch.id, result: 'rows'}};
  }
  const run = selected.runOriginal;
  if (!files || preferNativeCompute) run.native.run.compute_engine = selectFixtureCompute(source.native.source, duckdbLibrary);
  const read = selected.readOriginal;
  read.native.result_read.result_names = [...names].sort();
  read.native.result_read.data_policy_cids = files ? [nativeFixtureContractCid({
    ...files.effectivePolicy(), classification: 'internal', unknown_provenance: false,
  })] : [selected.readPolicyCid];
  const runtime = await writeFiniteSourcePolicyFixture({artifactDirectory: platformPackage, artifact, root,
    sourceDirectory, environmentName: 'environment.json', run, read,
    ...(files ? {} : {source, configured: selected.environment})});
  if (files) await writeFile(filePayload, canonicalText(files.payload));
  source.native.source.engine.library = duckdbLibrary;
  if (preferBroadForSecond) {
    const [second] = source.native.source.additional_sources ?? [];
    assert(second);
    Object.assign(second, {acquisition_planning: {policy: 'priority', priority: ['broadQuery', 'nativeQuery']}});
  }
  if (residentQueryAlias) {
    const binding = source.native.source;
    const view = selected.environment.source_views.find(item => item.contract_cid === binding.source_contract_cid);
    assert(view);
    const schema = view.output as {schema: {cid: string}};
    Object.assign(binding, {query_aliases: [{name: 'fixture.records', source_ref: binding.source_ref,
      schema_contract_cid: schema.schema.cid}]});
  }
  const sourceInstallation = files ? {version: 'actql-config/0.1', native: {source: {
    kind: 'declared_file', connections: canonicalText(files.connections), catalog: canonicalText(files.catalog),
    data_file: filePayload,
  }}} : source;
  await writeFile(join(sourceDirectory, 'source-installation.json'), JSON.stringify(sourceInstallation));
  await writeFile(join(sourceDirectory, 'run-installation.json'), canonicalText(run));
  await writeFile(join(sourceDirectory, 'read-installation.json'), JSON.stringify(read));
  const sourceRefs = [source.native.source, ...source.native.source.additional_sources ?? []];
  const sourcePermissions = files ? files.resources.map((resource, index) => ({
    ...permission(`read-source-${index}`, resource, 'read'), connection: {any_of: [files.connection]},
  })) : sourceRefs.map((item, index) => permission(`read-source-${index}`, item.source_ref, 'read'));
  const entries = [permission('submit', 'run', ['publish', 'submit']), permission('run-read', 'run', 'read'),
    ...names.map((result, index) => permission(`read-result-${index}`, `result/${result}`, 'read')),
    ...sourcePermissions,
    ...(cancellation ? [permission('cancel', 'run', 'cancel')] : []),
    ...(https ? [permission('https-submit', httpsRealization, 'write')] : [])];
  await writeFile(join(sourceDirectory, 'account.json'), JSON.stringify({
    version: 'actql-execution-account-config/0.1', account_id: 'operator',
    entries: entries.toSorted((left, right) => left.entry_id.localeCompare(right.entry_id))}));
  const stateName = localSqliteFormat.storeLocation.stateDirectory;
  await writeFile(join(sourceDirectory, 'config.json'), JSON.stringify({version: 'actql-config/0.1',
    account_config: 'account.json', native: {
      check_environment: {file: 'environment.json', evidence_bundle_cid: runtime.environmentCid},
      local: {account_id: 'operator', principal: 'operator', connection: 'cli', state_parent: root,
        state_name: stateName, managed_root: root, sqlite_library: runtime.sqlite, signature_library: runtime.crypto,
        submission_ttl_ms: submissionTtlMs, journal_record_limit: 8, journal_snapshot_bytes: 8388608,
        installation_files: [...runtime.files, 'source-installation.json', 'run-installation.json',
          'read-installation.json'].sort(), run_policy_profile_file: 'profile.json',
        source_file: 'source-installation.json', run_file: 'run-installation.json', read_file: 'read-installation.json'},
    }}));
  const program = join(sourceDirectory, 'source-join-program.json');
  await writeFile(program, JSON.stringify(files ? installedFileJoinProgram(files, earlierFileResults.map(
    item => item.resultName,
  )) : selected.program));
  for (const [file, rows] of files ? [] : Object.entries(selected.databaseRows)) {
    const database = await DuckDBInstance.create(join(root, file), {storage_compatibility_version: 'v1.0.0'});
    try {
      const connection = await database.connect();
      try {
        await connection.run('CREATE TABLE records(id DOUBLE NOT NULL, amount DOUBLE)');
        for (const {id, amount} of rows) await connection.run(`INSERT INTO records VALUES (${id}, ${amount})`);
      } finally { connection.closeSync(); }
    } finally { database.closeSync(); }
  }
  const sourceFiles = files ? [filePayload] : Object.keys(selected.databaseRows).map(file => join(root, file));
  return {root, sourceDirectory, names, expected, sourceFiles, program, runtime,
    journal: join(root, stateName, localSqliteFormat.storeLocation.journalDatabaseFile),
    payloadDirectory: join(root, run.native.run.store_name)};
}

function child(args: string[], cwd: string, env: NodeJS.ProcessEnv, label: string,
  expected: number | 'SIGKILL' = 0) {
  const value = spawnSync(process.execPath, args, {cwd, env, encoding: 'utf8', timeout: 15000, maxBuffer: 1048576});
  report.push({label, pid: value.pid, status: value.status, signal: value.signal, stdout: value.stdout, stderr: value.stderr});
  assert.ifError(value.error);
  if (expected === 'SIGKILL') {
    assert.equal(value.signal, expected, value.stderr);
  } else {
    assert.equal(value.status, expected, value.stderr);
  }
  assert(value.pid > 0);
  assert.throws(() => process.kill(value.pid, 0), {code: 'ESRCH'});
  return value;
}

function inspectSourceReceipt(journal: string) {
  const database = new DatabaseSync(journal, {readOnly: true});
  try {
    const rows = database.prepare(`SELECT body FROM actql_records
      WHERE namespace = 'publication_contract'
      AND json_extract(CAST(body AS TEXT), '$.version') = 'actql-run-receipt/0.1'`).all();
    assert.equal(rows.length, 1, 'One committed Run receipt owns both Source acquisitions');
    const original = Buffer.from(rows[0].body as Uint8Array);
    const receipt: {source_evidence_cids: string[]} = JSON.parse(original.toString('utf8'));
    assert.equal(receipt.source_evidence_cids.length, 2);
    assert.equal(new Set(receipt.source_evidence_cids).size, 2, 'Each occurrence retains its own Source evidence');
    return original;
  } finally { database.close(); }
}

function assertRepeatedSourceDerivation(journal: string, originalReceipt: Buffer) {
  const receipt: {artifact_derivation_evidence_cids: string[]} = JSON.parse(originalReceipt.toString('utf8'));
  assert(receipt.artifact_derivation_evidence_cids.length > 0, 'The committed receipt names its result derivations');
  const database = new DatabaseSync(journal, {readOnly: true});
  try {
    const readDerivation = database.prepare(`SELECT body FROM actql_records
      WHERE namespace = 'publication_contract' AND record_key = ?`);
    const relationCids = new Set<string>();
    for (const cid of receipt.artifact_derivation_evidence_cids) {
      const stored = readDerivation.get(cid);
      assert(stored, 'The receipt references a retained derivation');
      const derivation = JSON.parse(Buffer.from(stored.body as Uint8Array).toString('utf8'));
      assert.equal(derivation.version, 'actql-acquisition-derivation-evidence/0.1');
      assert.equal(derivation.self_cid, cid);
      assert.equal(derivation.input_relation_cids.length, 1, 'Equal captures yield one derivation input');
      assert.match(derivation.input_relation_cids[0], /^sha256:[0-9a-f]{64}$/u);
      relationCids.add(derivation.input_relation_cids[0]);
    }
    assert.equal(relationCids.size, 1, 'Every Named Result binds the same captured relation');
  } finally { database.close(); }
}

function assertColdSourceRun(original: string, observed: string, names: readonly string[], verifyAvailability: boolean) {
  const {state: originalState, ...originalPublication} = JSON.parse(original) as {state: string};
  const {state: observedState, ...observedPublication} = JSON.parse(observed) as {state: string};
  assert.deepEqual(observedPublication, originalPublication, 'The original Manifest bytes and Run definition stay fixed');
  const before: RunState = JSON.parse(originalState);
  const after: RunState = JSON.parse(observedState);
  assertSourceAvailability(before, after, names, verifyAvailability);
}

async function cross(producer: 'sdk' | 'cli', {observedRows, fileSource = false, preferBroadForSecond = false}: {
  observedRows?: number; fileSource?: boolean; preferBroadForSecond?: boolean;
}) {
  const acquisition = preferBroadForSecond ? '-mixed-acquisition' : '';
  const fixtureName = fileSource ? `${producer}-file` : `${producer}-${observedRows}-rows${acquisition}`;
  const residentQueryAlias = producer === 'sdk' && observedRows === 3;
  const {root, sourceDirectory, names, expected, sourceFiles, program, runtime, journal} =
    await fixture(fixtureName, {observedRows, fileSource: fileSource ? 'joined-with-input-results' : undefined, residentQueryAlias,
      cancellation: producer === 'cli', preferBroadForSecond});
  const reference = join(sourceDirectory, 'run.json');
  const submission = join(sourceDirectory, 'submission.json');
  const env = {...process.env, HOME: join(root, 'home'), PATH: '', ACTQL_NATIVE_LOCAL_RUNTIME: runtime.runtime};
  const cliCall = (label: string, args: string[], expectedStatus?: number) => child([cli, '--mode', 'local',
    '--config-root', sourceDirectory, '--config-file', 'config.json', ...args], root, env, label, expectedStatus);
  const earlier = expected.find(result => result.resultName === 'earlier');
  const sdkEnv = earlier ? {...env, ACTQL_TEST_EARLIER_RESULT_ROWS: String(earlier.rows.length)} : env;
  const sdkCall = (action: string, input = program) => child(['--input-type=module', '-e', sdkOperation, root, action, input,
    reference, submission, JSON.stringify(names)], consumer, sdkEnv, `sdk-${action}`);
  cliCall('adopt', ['adopt', '--json']);
  if ((fileSource && producer === 'sdk') || residentQueryAlias) {
    const query = join(sourceDirectory, 'check-source-alias.sql');
    await writeFile(query, residentQueryAlias ? 'SELECT id FROM fixture.records' : 'SELECT id FROM accounts');
    const [source] = sourceFiles;
    const held = source + '.check-held';
    await rename(source, held);
    try {
      const native = cliCall('cli-check-source-alias', ['check', basename(query), '--format', 'sql', '--json']);
      const sdk = sdkCall('check-source-alias', query);
      assert.equal(JSON.parse(native.stdout).report.verdict, 'verified');
      assert.equal(JSON.parse(sdk.stdout).report.verdict, 'verified');
      const database = new DatabaseSync(journal, {readOnly: true});
      try {
        const run = database.prepare("SELECT 1 FROM actql_records WHERE namespace = 'client_runs' LIMIT 1").get();
        assert.equal(run, undefined, 'Static checks cannot admit a Run');
      } finally {database.close();}
    } finally {await rename(held, source);}
  }
  let submitPid: number;
  let requestId: string | undefined;
  if (producer === 'sdk') {
    submitPid = sdkCall('submit').pid;
  } else {
    const original = cliCall('new-submission', ['new-submission', '--request-id', 'cross-process-source']);
    await writeFile(submission, original.stdout);
    const run = cliCall('cli-run', ['run', '--format', 'aql-json', '--json', '--program-file', basename(program),
      '--submission-ref-file', basename(submission), '--operation-attempt-id', 'source-join']);
    submitPid = run.pid;
    assert.equal(JSON.parse(run.stdout).status, 'succeeded');
    const lookup = cliCall('lookup-submission', ['lookup-submission', '--submission-ref-file', basename(submission)]);
    const observed = JSON.parse(lookup.stdout);
    assert.equal(typeof observed.requestId, 'string');
    requestId = observed.requestId;
    await writeFile(reference, JSON.stringify(observed.ref));
  }
  const ref: RunReference = JSON.parse(await readFile(reference, 'utf8'));
  assert.match(ref.runDefinitionCid, /^sha256:[0-9a-f]{64}$/u);
  const committed = inspectCommittedSourceRun(journal);
  const manifest = inspectNamedResultManifest(journal, ref.runDefinitionCid);
  assert.deepEqual(Object.keys(manifest.results).sort(), names.toSorted());
  assert.equal(new Set(Object.values(manifest.results).map(result => result.result_artifact_cid)).size, names.length);
  const receipt = inspectSourceReceipt(journal);
  for (const path of [program, ...sourceFiles])
    await rename(path, path + '.withheld');
  const {run_id: runId} = JSON.parse(JSON.parse(committed).state);
  const explained = cliCall('cold-explain', ['explain', '--run', runId, '--json']);
  assert.notEqual(explained.pid, submitPid);
  const explanation = JSON.parse(explained.stdout) as {
    run_ref: RunReference;
    plan_view: {logical_map: {steps: {step_id: string; operator: string; key: {stage_ordinal: number}}[]}};
    execution_attempts: {task: number; attempt: number; logical_step_ids: string[];
      candidates: {registration: string; state: string}[]}[];
  };
  const sdkPlan = sdkCall('read-plan');
  assert.notEqual(sdkPlan.pid, submitPid);
  const savedPlan = JSON.parse(sdkPlan.stdout) as typeof explanation;
  assert.deepEqual(savedPlan.run_ref, ref);
  assert.deepEqual(savedPlan.run_ref, explanation.run_ref);
  assert.deepEqual(savedPlan.plan_view, explanation.plan_view);
  assert.deepEqual(savedPlan.execution_attempts, explanation.execution_attempts);
  const stages = new Map(explanation.plan_view.logical_map.steps.map(step => [step.step_id, step.key.stage_ordinal]));
  const progress = explanation.execution_attempts.map(({task, attempt, logical_step_ids, candidates}) => {
    assert.equal(attempt, 1, `Task ${task} runs once`);
    const selectedSites = candidates.filter(candidate => candidate.state === 'selected');
    assert.equal(selectedSites.length, 1, `Task ${task} has one selected execution site`);
    assert(logical_step_ids.length > 0 && logical_step_ids.every(step => stages.has(step)));
    return {task, stages: [...new Set(logical_step_ids.map(step => stages.get(step)))],
      site: selectedSites[0].registration};
  });
  if (!fileSource) {
    // Source routes may add execution attempts before the two checked consumers.
    const consumers = explanation.plan_view.logical_map.steps.filter(step => step.key.stage_ordinal >= 2);
    assert.deepEqual(consumers.map(step => step.operator), ['join', 'sort', 'filter', 'select']);
    const executed = explanation.execution_attempts.flatMap(attempt => attempt.logical_step_ids);
    for (const step of consumers) {
      assert.equal(executed.filter(id => id === step.step_id).length, 1,
        `The original ${step.operator} consumer executes once`);
    }
  }
  const sdkRead = requestId === undefined ? undefined : sdkCall('read-cli-and-check-cancellation', requestId);
  if (sdkRead) assert.notEqual(sdkRead.pid, submitPid);
  const rows = sdkRead ? JSON.parse(sdkRead.stdout).rows : Object.fromEntries(names.map(name => {
    const result = cliCall(`cli-read-${name}`, ['read', '--ref-file', basename(reference),
      '--submission-ref-file', basename(submission), '--result-name', name,
      '--purpose', 'inspection', '--format', 'jsonl', '--attempt-id', `cross-${name}`, '--max-output-bytes', '65536']);
    assert.notEqual(result.pid, submitPid);
    return [name, result.stdout.trim().split('\n').map(line => JSON.parse(line))];
  }));
  for (const result of expected) {
    const read = rows[result.resultName];
    assert.deepEqual(result.unordered ? read.toSorted((a: {id: number}, b: {id: number}) => a.id - b.id) : read,
      result.rows);
  }
  const verifyAvailability = producer === 'cli' && observedRows === 3 && !fileSource && !preferBroadForSecond;
  if (verifyAvailability) {
    const cancel = cliCall('cancel-saved-run-id', ['cancel', runId, '--json']);
    assert.notEqual(cancel.pid, submitPid);
    const cancellation = JSON.parse(cancel.stdout);
    assert.equal(cancellation.action, 'already_terminal');
    assert.deepEqual(cancellation.ref, ref);
    const reconciled = JSON.parse(cliCall('reconcile-saved-run-id', ['reconcile', runId, '--json']).stdout);
    assert.equal(reconciled.run_id, runId);
    assert.equal(reconciled.status, 'succeeded');

    const configuration = join(sourceDirectory, 'source-installation.json');
    const sourceRef = JSON.parse(await readFile(configuration, 'utf8')).native.source.source_ref;
    assert.equal(typeof sourceRef, 'string');
    const withheld = configuration + '.withheld';
    await rename(configuration, withheld);
    try {
      const saved = cliCall('explain-without-source-configuration', ['explain', '--run', runId, '--json']);
      assert.notEqual(saved.pid, submitPid);
      assert.deepEqual(JSON.parse(saved.stdout), explanation);
      const result = cliCall('read-without-source-configuration', ['read', '--ref-file', basename(reference),
        '--submission-ref-file', basename(submission), '--result-name', 'answer', '--purpose', 'inspection',
        '--format', 'jsonl', '--attempt-id', 'missing-source-settings', '--max-output-bytes', '65536']);
      assert.notEqual(result.pid, submitPid);
      assert.deepEqual(result.stdout.trim().split('\n').map(line => JSON.parse(line)), rows.answer);
      const sdkSaved = sdkCall('read-without-source-configuration',
        JSON.stringify({program: program + '.withheld', requestId, sourceRef}));
      assert.notEqual(sdkSaved.pid, submitPid);
      const resultFromSdk = JSON.parse(sdkSaved.stdout);
      assert.deepEqual(resultFromSdk.ref, ref);
      assert.deepEqual(resultFromSdk.rows, rows);
      assert.deepEqual(JSON.parse(sdkCall('read-plan').stdout), savedPlan);
      for (const args of [['new-submission', '--request-id', 'withheld-source'],
        ['cancel', runId], ['reconcile', runId]]) {
        const refused = cliCall(`refuse-${args[0]}-without-source-configuration`, args, 1);
        assert.equal(refused.stdout, '');
        assert.match(refused.stderr, /LocalSourceOriginalUnavailable/u);
      }
    } finally {
      await rename(withheld, configuration);
    }
  }
  const logical = Object.fromEntries(names.map(name => [name, manifest.results[name].logical_result_cid]));
  assert.notEqual(logical.answer, logical.earlier);
  assert.equal(logical.earlier, logical.earlier_alias);
  assertColdSourceRun(committed, inspectCommittedSourceRun(journal), names, verifyAvailability);
  assert.deepEqual(inspectNamedResultManifest(journal, ref.runDefinitionCid), manifest);
  assert.deepEqual(inspectSourceReceipt(journal), receipt);
  return {ref, logical, rows, progress, manifestCid: manifest.result_manifest_cid};
}

async function checkRepeatedAcquisitions(producer: 'sdk' | 'cli', attempts: 1 | 2) {
  const installed = await fixture(`${producer}-attempts-${attempts}`,
    {repeatedSourceAttempts: attempts, https: producer === 'cli' && attempts === 1});
  const {root, sourceDirectory, names, program, runtime, journal} = installed;
  const allowed = attempts === 2;
  const reference = join(sourceDirectory, 'run.json');
  const submission = join(sourceDirectory, 'submission.json');
  const env = {...process.env, HOME: join(root, 'home'), PATH: '', ACTQL_NATIVE_LOCAL_RUNTIME: runtime.runtime};
  const cliCall = (label: string, args: string[], expectedStatus?: number) => child([cli, '--mode', 'local', '--config-root',
    sourceDirectory, '--config-file', 'config.json', ...args], root, env, label, expectedStatus);
  const sdkCall = (action: 'submit' | 'refuse' | 'lookup-failed' | 'lookup-ready') => child(['--input-type=module', '-e', sdkOperation, root, action,
    program, reference, submission, JSON.stringify(names)], consumer, env, `sdk-${action}`);
  cliCall('adopt', ['adopt', '--json']);
  if (producer === 'sdk') {
    const submit = sdkCall(allowed ? 'submit' : 'refuse');
    assert.notEqual(sdkCall(allowed ? 'lookup-ready' : 'lookup-failed').pid, submit.pid);
  } else if (!allowed) {
    await checkCliSourceRefusal(installed, 'over-source-attempt-limit', sourceCapacityProblem);
  } else {
    const original = cliCall('new-submission', ['new-submission', '--request-id', 'over-source-attempt-limit']);
    await writeFile(submission, original.stdout);
    const run = cliCall('cli-run-attempt-limit', ['run', '--format', 'aql-json', '--json', '--program-file', basename(program),
      '--submission-ref-file', basename(submission), '--operation-attempt-id', 'source-attempt-limit']);
    assert.equal(JSON.parse(run.stdout).status, 'succeeded');
    const lookup = cliCall('lookup-submission', ['lookup-submission', '--submission-ref-file', basename(submission)]);
    assert.notEqual(lookup.pid, run.pid);
    const observed = JSON.parse(lookup.stdout);
    assert.equal(observed.phase, 'ready');
    assert.match(observed.ref.runDefinitionCid, /^sha256:[0-9a-f]{64}$/u);
  }
  if (allowed) {
    inspectCommittedSourceRun(journal);
    assertRepeatedSourceDerivation(journal, inspectSourceReceipt(journal));
    return;
  }
  const database = new DatabaseSync(journal, {readOnly: true});
  try {
    const records = database.prepare('SELECT CAST(body AS TEXT) AS wire FROM actql_records WHERE namespace = ?');
    assert.equal(records.all('public_index').length, 0);
    const intents = records.all('client_submitted_intents');
    assert.equal(intents.length, 1);
    const intent = JSON.parse(String(intents[0].wire));
    assert.equal(intent.phase, 'preparation_failed');
    assert.equal(intent.run_state_original, undefined);
  } finally { database.close(); }
}

async function checkCliSourceRefusal(installed: Awaited<ReturnType<typeof fixture>>, requestId: string,
  problem: {code: string; classification: string}) {
  const {root, sourceDirectory, program, runtime} = installed;
  const env = {...process.env, HOME: join(root, 'home'), ACTQL_NATIVE_LOCAL_RUNTIME: runtime.runtime};
  const local = (label: string, args: string[], status = 0) => child([cli, '--mode', 'local', '--config-root',
    sourceDirectory, '--config-file', 'config.json', ...args], root, {...env, PATH: ''}, label, status);
  const original = local('new-submission', ['new-submission', '--request-id', requestId]);
  const submission = join(sourceDirectory, 'cli-refusal.json');
  await writeFile(submission, original.stdout);
  const selector = ['--submission-ref-file', basename(submission)];
  const submit = (attempt: string) => local(attempt, ['run', '--format', 'aql-json', '--json',
    '--program-file', basename(program), ...selector, '--operation-attempt-id', attempt], 1);
  const first = submit('source-attempt-limit');
  const replay = submit('source-attempt-repeat');
  assert.notEqual(replay.pid, first.pid);
  const expectedDiagnostic = {
    code: problem.code,
    message: 'The original input could not be prepared with the installed implementation limits.',
  };
  for (const run of [first, replay]) {
    assert.equal(run.stdout, '');
    assert.deepEqual(JSON.parse(run.stderr), expectedDiagnostic);
  }
  const lookup = local('lookup-submission', ['lookup-submission', ...selector]);
  assert.notEqual(lookup.pid, first.pid);
  assert.notEqual(lookup.pid, replay.pid);
  const saved = JSON.parse(lookup.stdout);
  assert.equal(saved.phase, 'preparation_failed');
  assert.deepEqual(saved.submissionRef, JSON.parse(original.stdout));
  assert.deepEqual(saved.problem, problem);
  assert.equal(saved.ref, undefined);
  const sdk = child(['--input-type=module', '-e', sdkOperation, root, 'lookup-refusal', program, '', submission],
    consumer, env, 'sdk-lookup-refusal');
  const remote = httpsSourceCaller(installed, env)('lookup-refusal');
  for (const response of [sdk, remote]) {
    const observed = JSON.parse(response.stdout);
    assert.equal(observed.kind, saved.phase);
    assert.deepEqual(observed.submissionRef, saved.submissionRef);
    assert.equal(observed.intentCid, saved.intentCid);
    assert.deepEqual(observed.problem, saved.problem);
    assert.equal(observed.admission, undefined);
  }
}

async function checkSourceAcquisitionRefusals() {
  const cases = [
    ['denied', 'ACTQL_E_ACCOUNT_DENIED', 'operation_failed'],
    ['deferred', 'ClientProgramRejected', 'operation_failed'],
    ['deferred-without-run-read', 'ClientProgramRejected', 'operation_failed'],
    ['unsupported', 'ClientProgramUnsupported', 'implementation_limit'],
  ] as const;
  for (const [fault, code, classification] of cases) {
    const installed = await fixture(`source-acquisition-${fault}`, {https: fault === 'unsupported'});
    const {root, sourceDirectory, names, program, runtime} = installed;
    const withhold = fault === 'deferred-without-run-read';
    if (fault === 'denied' || withhold) {
      const accountPath = join(sourceDirectory, 'account.json');
      const account = JSON.parse(await readFile(accountPath, 'utf8'));
      const withdrawn = withhold ? 'run-read' : 'read-source-0';
      const entries = account.entries.filter((entry: {entry_id: string}) => entry.entry_id !== withdrawn);
      assert.equal(entries.length, account.entries.length - 1);
      await writeFile(accountPath, canonicalText({...account, entries}));
    }
    if (fault === 'deferred' || withhold) {
      const sourcePath = join(sourceDirectory, 'source-installation.json');
      const source = JSON.parse(await readFile(sourcePath, 'utf8'));
      source.native.source.acquisition_planning = {policy: 'estimatedLatency', candidates: {}};
      await writeFile(sourcePath, canonicalText(source));
    } else if (fault === 'unsupported') {
      const environmentPath = join(sourceDirectory, 'environment.json');
      const {evidence_bundle_cid: _, ...environment} = JSON.parse(await readFile(environmentPath, 'utf8'));
      const source = JSON.parse(await readFile(join(sourceDirectory, 'source-installation.json'), 'utf8'));
      const capabilities = environment.connector_capabilities as {source_ref: string; capability_contract_cids: string[]}[];
      const capability = capabilities.find(entry => entry.source_ref === source.native.source.source_ref);
      assert(capability);
      capability.capability_contract_cids = [];
      capabilities.sort((a, b) => nativeFixtureContractCid(a).localeCompare(nativeFixtureContractCid(b)));
      const cid = nativeFixtureContractCid(environment);
      const configPath = join(sourceDirectory, 'config.json');
      const config = JSON.parse(await readFile(configPath, 'utf8'));
      config.native.check_environment.evidence_bundle_cid = cid;
      await writeFile(environmentPath, canonicalText({...environment, evidence_bundle_cid: cid}));
      await writeFile(configPath, canonicalText(config));
    }
    const env = {...process.env, HOME: join(root, 'home'), PATH: '', ACTQL_NATIVE_LOCAL_RUNTIME: runtime.runtime};
    child([cli, '--mode', 'local', '--config-root', sourceDirectory, '--config-file', 'config.json',
      'adopt', '--json'], root, env, `source-acquisition-${fault}-adopt`);
    const reference = join(sourceDirectory, 'run.json');
    const submission = join(sourceDirectory, 'submission.json');
    const expected = JSON.stringify({code, classification});
    const call = (action: 'refuse' | 'lookup-failed' | 'withhold-refusal') => child(['--input-type=module', '-e', sdkOperation,
      root, action, program, reference, submission, JSON.stringify(names),
    JSON.stringify({files: installed.sourceFiles}), expected], consumer, env,
    `source-acquisition-${fault}-${action}`);
    if (withhold) {
      const local = (label: string, args: string[], status = 0) => child([cli, '--mode', 'local',
        '--config-root', sourceDirectory, '--config-file', 'config.json', ...args], root, env, label, status);
      const issued = local('withheld-cli-issue', ['new-submission', '--request-id', 'withheld-cli']);
      const cliRef = join(sourceDirectory, 'withheld-cli.json');
      await writeFile(cliRef, issued.stdout, {flag: 'wx'});
      const first = local('withheld-cli-submit', ['run', '--format', 'aql-json', '--json',
        '--program-file', basename(program), '--submission-ref-file', basename(cliRef),
        '--operation-attempt-id', 'withheld-cli'], 1);
      assert.equal(first.stdout, '');
      assert.match(first.stderr, /LocalSubmissionAuthorizationDenied/u);
      assert(!first.stderr.includes(code));
      const sdk = call('withhold-refusal');
      const cliSubmission = JSON.parse(issued.stdout);
      const sdkSubmission = JSON.parse(await readFile(submission, 'utf8'));
      assert.match(cliSubmission.epoch.authorityScopeCid, /^sha256:[0-9a-f]{64}$/u);
      assert.equal(sdkSubmission.epoch.authorityScopeCid, cliSubmission.epoch.authorityScopeCid,
        'The SDK uses the same adopted authority scope as the CLI');
      const submitted = [cliSubmission, sdkSubmission];
      const database = new DatabaseSync(installed.journal, {readOnly: true});
      try {
        const rows = database.prepare('SELECT revision, CAST(body AS TEXT) AS wire FROM actql_records WHERE namespace = ?');
        const saved = rows.all('client_submitted_intents');
        assert.equal(saved.length, submitted.length);
        for (const ref of submitted) {
          const row = saved.find(original => JSON.parse(JSON.parse(String(original.wire)).reference).nonce === ref.nonce);
          assert(row);
          assert.equal(row.revision, 1);
          const record = JSON.parse(String(row.wire));
          assert.deepEqual(JSON.parse(record.reference), ref);
          assert.equal(record.phase, 'preparation_failed');
          assert.equal(record.preparation_problem_code, code);
          assert.equal(record.preparation_problem_classification, classification);
          assert.equal(record.run_state_original, undefined);
        }
        for (const name of ['client_runs', 'public_index', 'committed_result', 'client_model_call_originals',
          'client_effect_row_receipt']) assert.equal(rows.all(name).length, 0, name);
      } finally { database.close(); }
      report.push({case: fault, cliPid: first.pid, sdkPid: sdk.pid, saved: submitted.length, runs: 0});
      continue;
    }
    const first = call('refuse');
    const cold = call('lookup-failed');
    assert.notEqual(cold.pid, first.pid);
    if (fault === 'unsupported') {
      // The SDK's refusal precedes admission. All readers must identify the
      // very same intent, without manufacturing a Run to report the failure.
      const saved = JSON.parse(cold.stdout);
      const lookup = child([cli, '--mode', 'local', '--config-root', sourceDirectory, '--config-file', 'config.json',
        'lookup-submission', '--submission-ref-file', basename(submission)], root, env, 'cli-lookup-sdk-refusal');
      const cliSaved = JSON.parse(lookup.stdout);
      assert.equal(cliSaved.phase, 'preparation_failed');
      assert.deepEqual(cliSaved.submissionRef, saved.submissionRef);
      assert.equal(cliSaved.intentCid, saved.intentCid);
      assert.deepEqual(cliSaved.problem, saved.problem);
      assert.equal(cliSaved.ref, undefined);
      const remote = httpsSourceCaller(installed, env)('lookup-sdk-refusal');
      assert.deepEqual(JSON.parse(remote.stdout), saved);
      const database = new DatabaseSync(installed.journal, {readOnly: true});
      try {
        const count = database.prepare('SELECT count(*) AS n FROM actql_records WHERE namespace = ?');
        assert.equal(count.get('client_submitted_intents')?.n, 1);
        for (const name of ['client_runs', 'public_index', 'committed_result', 'client_effect_row_receipt', 'client_model_call_originals',
          'client_model_call_settlements']) assert.equal(count.get(name)?.n, 0, name);
      } finally { database.close(); }
      await checkCliSourceRefusal(installed, 'unsupported-source', {code, classification});
    }
  }
}

function inspectFailedOriginal(journal: string) {
  const database = new DatabaseSync(journal, {readOnly: true});
  try {
    const records = database.prepare(`SELECT record_key, revision, CAST(body AS TEXT) AS wire
      FROM actql_records WHERE namespace = ?`);
    assert.equal(records.all('public_index').length, 0);
    assert.equal(records.all('committed_result').length, 0);
    const runs = records.all('client_runs');
    assert.equal(runs.length, 1);
    assert.equal(JSON.parse(String(runs[0].wire)).physical_start_claimed, true);
    const submissions = records.all('client_submitted_intents');
    assert.equal(submissions.length, 1);
    assert.equal(JSON.parse(String(submissions[0].wire)).phase, 'ready');
    return {run: runs[0], submission: submissions[0]};
  } finally { database.close(); }
}

function assertSourceReceived(row: unknown[], body: 'stored' | 'absent' = 'stored'): bigint {
  assert.equal(row.length, body === 'stored' ? 6 : 5);
  assert.equal(row[3], 'received');
  if (body === 'stored') {
    assert(typeof row[4] === 'string');
    assert.match(row[4], /^sha256:[0-9a-f]{64}$/u);
  }
  const revision = row.at(-1);
  assert(typeof revision === 'string');
  assert.match(revision, /^[1-9][0-9]*$/u);
  return BigInt(revision);
}

async function checkFailedAcquisition(producer: 'sdk' | 'cli', {
  source = 'duckdb', delayedClose = false,
}: {source?: 'file' | 'duckdb' | 'duckdb-broad'; delayedClose?: boolean} = {}) {
  const fileSource = source === 'file';
  const broadResidual = source === 'duckdb-broad';
  const name = `${producer}-${source}-failed-acquisition${delayedClose ? '-close' : ''}`;
  const {root, sourceDirectory, names, program, runtime, journal, sourceFiles} =
    await fixture(name, {fileSource: fileSource ? 'joined' : undefined});
  const unavailable = sourceFiles.at(-1);
  assert(unavailable);
  const submission = join(sourceDirectory, 'submission.json');
  const env = {...process.env, HOME: join(root, 'home'), PATH: '', ACTQL_NATIVE_LOCAL_RUNTIME: runtime.runtime};
  const cliCall = (label: string, args: string[], status?: number) =>
    child([cli, '--mode', 'local', '--config-root', sourceDirectory, '--config-file', 'config.json', ...args], root, env, label, status);
  const sdkCall = (action: string) => child(['--input-type=module', '-e', sdkOperation, root, action, program,
    '', submission, JSON.stringify(names), ...((delayedClose || broadResidual) ? [JSON.stringify({
      files: sourceFiles, withheld: delayedClose && action === 'fail-acquisition' ? unavailable : undefined,
    })] : [])],
    consumer, env, `sdk-${action}`);
  cliCall('adopt-before-acquisition-failure', ['adopt', '--json']);
  if (broadResidual) {
    const document = JSON.parse(await readFile(program, 'utf8'));
    // DuckDB can read both tables. The checked second acquisition must fail
    // when the Local residual evaluates the divisor of a received row.
    document.stages[1].steps[0].filter = 'id / (id - id) > 0';
    await writeFile(program, JSON.stringify(document));
  } else {
    await rename(unavailable, unavailable + '.withheld');
  }
  let submitPid: number;
  let failedReply: unknown;
  let cliState: RunState | undefined;
  if (producer === 'sdk') {
    const failed = sdkCall('fail-acquisition');
    submitPid = failed.pid;
    if (delayedClose) {
      assert.deepEqual(failed.stderr.match(/^Source (?:close .*|Run returned)$/gmu),
        ['Source close 1: false', 'Source close 2: true', 'Source Run returned']);
    }
    failedReply = JSON.parse(failed.stdout);
  } else {
    const original = cliCall('cli-new-failed-source-submission', ['new-submission', '--request-id', 'failed-acquisition']);
    await writeFile(submission, original.stdout);
    const result = cliCall('cli-fail-acquisition', ['run', '--format', 'json', '--json', '--program-file', basename(program),
      '--submission-ref-file', basename(submission), '--operation-attempt-id', 'failed-acquisition'], 1);
    const expectedError = {
      file: /LocalOriginalSourceWorkUnavailable:source-(filesystem|unavailable)/u,
      duckdb: /LocalSourceWorkUnavailable:acquisition/u,
      'duckdb-broad': /LocalSourceWorkUnavailable$/mu,
    }[source];
    assert.match(result.stderr, expectedError);
    cliState = JSON.parse(result.stdout) as RunState;
    assert.equal(cliState.status, 'failed');
    assert.equal(cliState.control?.physical_stop, 'confirmed');
    assert.equal(cliState.result_available, false);
    submitPid = result.pid;
  }
  const available = broadResidual ? sourceFiles : sourceFiles.slice(0, -1);
  for (const path of available) await rename(path, path + '.withheld');
  const observed = sdkCall('failed-run-status');
  assert.notEqual(observed.pid, submitPid);
  const originalStatus: {ref: RunReference; runId: string; revision: RunState['revision'];
    physicalStop: 'confirmed'; resultAvailable: false; terminalError: RunState['terminal_error']} = JSON.parse(observed.stdout);
  if (failedReply !== undefined) assert.deepEqual(failedReply, originalStatus);
  if (cliState) {
    assert.equal(cliState.run_id, originalStatus.runId);
    assert.equal(cliState.revision, originalStatus.revision);
    assert.deepEqual(cliState.terminal_error, originalStatus.terminalError);
  }
  assert.match(originalStatus.ref.runDefinitionCid, /^sha256:[0-9a-f]{64}$/u);
  assert.equal(typeof originalStatus.runId, 'string');
  const original = inspectFailedOriginal(journal);
  if (broadResidual) {
    const {source_progress: progress} = JSON.parse(String(original.run.wire));
    assert.equal(typeof progress, 'string');
    const rows: unknown[][] = JSON.parse(progress);
    assert.equal(rows.length, 2);
    const first = rows.find(row => row[0] === 0 && row[1] === 0 && row[2] === null);
    const stopped = rows.find(row => row[0] === 1 && row[1] === 0 && row[2] === null);
    assert(first && stopped);
    const observedRevision = BigInt(String(original.run.revision));
    assert(assertSourceReceived(first, 'absent') <= observedRevision);
    assert.equal(stopped[3], 'started_unconfirmed');
    assert.equal(stopped.length, 5);
    assert(typeof stopped[4] === 'string');
    assert.match(stopped[4], /^[1-9][0-9]*$/u);
    assert(BigInt(stopped[4]) <= observedRevision);
  }
  for (const path of sourceFiles) await rename(path + '.withheld', path);
  const replayed = sdkCall('resubmit-failed');
  assert.notEqual(replayed.pid, observed.pid);
  assert.deepEqual(JSON.parse(replayed.stdout), originalStatus);
  assert.deepEqual(inspectFailedOriginal(journal), original);
  const cliReplay = cliCall('cli-resubmit-failed', ['run', '--format', 'json', '--json',
    '--program-file', basename(program), '--submission-ref-file', basename(submission),
    '--operation-attempt-id', 'replay-failed-acquisition'], 1);
  assert.notEqual(cliReplay.pid, submitPid);
  assert.notEqual(cliReplay.pid, replayed.pid);
  const recovered = JSON.parse(cliReplay.stdout);
  assert.equal(recovered.run_id, originalStatus.runId);
  assert.equal(recovered.status, 'failed');
  assert.equal(recovered.revision, originalStatus.revision);
  assert.deepEqual(recovered.terminal_error, originalStatus.terminalError);
  assert.equal(recovered.control?.physical_stop, originalStatus.physicalStop);
  assert.equal(recovered.result_available, originalStatus.resultAvailable);
  if (cliState) {
    assert.equal(recovered.revision, cliState.revision);
    assert.deepEqual(recovered.terminal_error, cliState.terminal_error);
  }
  if (delayedClose || broadResidual) {
    assert.equal(recovered.control?.physical_stop, 'confirmed');
    assert.equal(recovered.result_available, false);
  }
  assert.deepEqual(inspectFailedOriginal(journal), original);
}

async function checkDuckDBSources() {
  const samples = [];
  for (const observedRows of [3, 9]) {
    const native = await cross('cli', {observedRows});
    const sdk = await cross('sdk', {observedRows});
    assert.deepEqual(sdk.logical, native.logical);
    assert.deepEqual(sdk.progress, native.progress);
    samples.push({native, sdk});
  }
  const [small, large] = samples;
  assert.equal(small.native.logical.answer, large.native.logical.answer);
  assert.notEqual(small.native.logical.earlier, large.native.logical.earlier);
  assert.notEqual(small.native.progress.find(task => task.task === 3)?.site,
    large.native.progress.find(task => task.task === 3)?.site,
    'The same installed rates select a different FILTER site after observing more Source rows');
  const mixed = {observedRows: 3, preferBroadForSecond: true};
  const mixedNative = await cross('cli', mixed);
  const mixedSdk = await cross('sdk', mixed);
  assert.deepEqual(mixedNative.logical, small.native.logical);
  assert.deepEqual(mixedSdk.logical, mixedNative.logical);
  assert.deepEqual(mixedSdk.progress, mixedNative.progress);
  for (const producer of ['cli', 'sdk'] as const) {
    await checkRepeatedAcquisitions(producer, 2);
    await checkRepeatedAcquisitions(producer, 1);
    await checkFailedAcquisition(producer);
  }
  await checkFailedAcquisition('sdk', {delayedClose: true});
  await checkFailedAcquisition('sdk', {source: 'duckdb-broad'});
  await checkFailedAcquisition('cli', {source: 'duckdb-broad'});
  return {duckdb: samples, duckdbMixedAcquisition: {native: mixedNative, sdk: mixedSdk},
    sourceAttemptLimit: {cli: true, sdk: true}};
}

async function checkFileSources() {
  const nativeFile = await cross('cli', {fileSource: true});
  const sdkFile = await cross('sdk', {fileSource: true});
  assert.deepEqual(sdkFile.logical, nativeFile.logical);
  assert.deepEqual(sdkFile.progress, nativeFile.progress);
  await checkFailedAcquisition('cli', {source: 'file'});
  await checkFailedAcquisition('sdk', {source: 'file'});
  return {nativeFile, sdkFile};
}

const remoteOperation = `
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {once} from 'node:events';
import {existsSync} from 'node:fs';
import {readFile, stat, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {createRequire} from 'node:module';
import {connect} from '@actql/node';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';

const observeSiblingResultReaders = ${observeSiblingResultReaders.toString()};
const observeTwoSourceProvider = ${observeTwoSourceProvider.toString()};
${sourceRegistrationCheck}
const [state, sourceDirectory, action, input, names, journal, databasePaths] = process.argv.slice(1);
const observeStartOrder = action === 'submit-source-start-order';
const operation = observeStartOrder ? 'submit' : action;
const databases = databasePaths === undefined ? undefined : JSON.parse(databasePaths);
const duckdb = databases === undefined ? undefined :
  createRequire(join(process.cwd(), 'node_modules/@actql/local-node/package.json'))('@duckdb/node-api');
const sourceOrder = [];
const observeOriginalStart = (event, path) => {
  const stage = Object.values(databases).indexOf(path);
  let database;
  try {
    database = new DatabaseSync(journal, {readOnly: true});
    const originals = database.prepare("SELECT revision, CAST(body AS TEXT) AS body FROM actql_records WHERE namespace = 'client_runs'").all();
    const row = originals.length === 1 ? originals[0] : undefined;
    const saved = row === undefined ? undefined : JSON.parse(row.body);
    const definition = saved === undefined ? undefined : JSON.parse(saved.run_definition);
    const progress = saved?.source_progress === undefined ? undefined :
      JSON.parse(saved.source_progress).find(([ordinal, input, lookup]) => ordinal === stage && input === 0 && lookup === null);
    sourceOrder.push({
      event, stage, runRows: originals.length, revision: row?.revision ?? null,
      runStarted: saved?.physical_start_claimed === true,
      runDefinitionCid: definition?.run_definition_cid ?? null,
      sourceStart: progress === undefined ? null : {
        phase: progress[3], revision: progress[4] ?? null,
      },
    });
  } catch {
    sourceOrder.push({event, stage, observation: 'journal_read_failed'});
  } finally {
    database?.close();
  }
};
const provider = duckdb === undefined ? undefined : observeTwoSourceProvider(
  duckdb, databases, observeStartOrder ? async ({database}) => observeOriginalStart('read', database) : undefined);
if (observeStartOrder) {
  const open = duckdb.DuckDBInstance.create;
  duckdb.DuckDBInstance.create = function (path, ...args) {
    if (Object.values(databases).includes(path)) observeOriginalStart('open', path);
    return Reflect.apply(open, this, [path, ...args]);
  };
}
const account = await readFile(join(sourceDirectory, 'account.json'));
let currentAccount = account;
let observeReadAccount;
const cert = await readFile(join(sourceDirectory, 'host.crt'));
const starts = [];
setDefaultCACertificates([...getCACertificates('default'), cert.toString('utf8')]);
const options = {
  directory: state,
  workspaceId: 'https-source-interop',
  authenticate: authorization => {
    if (authorization === 'Bearer phase2-source-fixture') return 'operator';
    if (authorization === 'Bearer phase2-other-principal') return 'another-operator';
  },
  authorization: {principal: 'operator', connection: 'cli', realization: '${httpsRealization}',
    currentAccount: principal => principal !== 'operator' ? undefined :
      observeReadAccount === undefined ? currentAccount : observeReadAccount(),
    observe(event, detail) {
      if (event === 'physical_start_reserved') starts.push(detail.ref);
      throw new Error('A diagnostic observer cannot change a Run outcome');
    }},
  maxRequestBytes: operation === 'wide-body' ? 131072 : 65536,
};
if (operation === 'narrow-body') {
  const authorization = {...options.authorization, currentAccount: () => assert.fail('Rejected settings opened the Account')};
  for (const unsupported of [
    {...options, authorization, sourceProfilePath: 'legacy-source.json'},
    {...options, authorization: {...authorization, accountConfiguration: '{}'}},
  ]) {
    await assert.rejects(openInstalledRemoteHttpHost(unsupported),
      {name: 'TypeError', message: 'InvalidInstalledRemoteHost'});
  }
  const original = await stat(journal, {bigint: true});
  for (const observe of [null, {}]) {
    await assert.rejects(
      openInstalledRemoteHttpHost({...options, authorization: {...options.authorization, observe}}),
      error => {
        assert.equal(error.code, 'InstalledHostInitializationFailed');
        assert.equal(error.primaryFailure?.message, 'InvalidDiagnosticObserver');
        return true;
      });
  }
  const retained = await stat(journal, {bigint: true});
  assert.deepEqual([retained.dev, retained.ino], [original.dev, original.ino]);
  assert.deepEqual(starts, []);
}
const host = await openInstalledRemoteHttpHost(options);
const server = createServer({cert, key: await readFile(join(sourceDirectory, 'host.key'))}, host.handler);
let client;
let failedObservation;
try {
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const endpoint = 'https://127.0.0.1:' + server.address().port + '/';
  const connection = {mode: 'remote', durability: 'durable', token: 'phase2-source-fixture', endpoint};
  const handoff = join(sourceDirectory, 'https-original.json');
  if (operation === 'wide-body' || operation === 'narrow-body') {
    const connection = {mode: 'remote', owner: 'remote', runners: [], consentRefs: []};
    const large = JSON.stringify({connection: {...connection,
      consentRefs: Array.from({length: 400}, (_, index) => index + ':' + 'x'.repeat(200))}});
    assert(Buffer.byteLength(large) > 65536 && Buffer.byteLength(large) < 131072);
    const post = body => fetch(endpoint + 'actql/client/0.1/connect', {method: 'POST', body,
      headers: {'content-type': 'application/json', authorization: 'Bearer phase2-source-fixture'}});
    const response = await post(large);
    if (operation === 'wide-body') {
      assert.equal(response.status, 200);
      const result = await response.json();
      assert.equal(result.version, 'actql-client-host/0.1');
      assert.equal(result.mode, 'remote');
      assert.equal(result.owner, 'remote');
    } else {
      assert.equal(response.status, 413);
      assert.deepEqual(await response.json(), {code: 'ClientRequestTooLarge'});
      const recovered = await post(JSON.stringify({connection}));
      assert.equal(recovered.status, 200);
      assert.equal((await recovered.json()).mode, 'remote');
      currentAccount = undefined;
      const discovery = await post(JSON.stringify({connection}));
      assert.equal(discovery.status, 200);
      assert.equal(Object.hasOwn(await discovery.json(), 'submissionEpoch'), false);
      const discovered = await connect({mode: 'remote', durability: 'durable',
        token: 'phase2-source-fixture', endpoint});
      try {
        assert.throws(() => discovered.newSubmission({nonce: 'without-account'}),
          {code: 'SubmissionEpochUnavailable'});
        assert(provider);
        const physicalBefore = provider.snapshot();
        const explain = () => discovered.explain('SELECT 42 AS answer', {format: 'sql'});
        await assert.rejects(explain, {code: 'RunObservationAccessDenied', status: 403});
        assert.deepEqual(provider.snapshot(), physicalBefore);
        currentAccount = account;
        const plan = (await explain()).plan;
        assert.equal(plan.version, 'actql-plan-view/0.1');
        assert.equal(plan.provider_io, 0);
        assert.match(plan.compiled_plan_cid, /^sha256:[0-9a-f]{64}$/u);
        assert.deepEqual(provider.snapshot(), physicalBefore);
        console.log(JSON.stringify(plan));
      } finally {
        await discovered.close();
      }
      assert.deepEqual(starts, []);
    }
  } else if (operation === 'lookup-refusal' || operation === 'lookup-sdk-refusal') {
    client = await connect(connection);
    const file = operation === 'lookup-sdk-refusal' ? 'submission.json' : 'cli-refusal.json';
    const submission = JSON.parse(await readFile(join(sourceDirectory, file), 'utf8'));
    console.log(JSON.stringify(await client.lookupSubmission(submission)));
    assert.deepEqual(starts, []);
  } else if (operation === 'check-source-namespace' || operation === 'check-incomplete-source-namespace') {
    client = await connect(connection);
    const document = JSON.parse(await readFile(input, 'utf8'));
    const complete = operation === 'check-source-namespace';
    const checkAlias = relation => checkSourceAlias(client.check.bind(client), relation);
    const setAccount = excluding => {
      const selected = JSON.parse(account);
      selected.entries = selected.entries.filter(entry => !excluding.includes(entry.entry_id));
      currentAccount = Buffer.from(JSON.stringify(selected));
    };
    assert.equal((await checkAlias('fixture.records')).report?.verdict, 'verified');
    await checkSourceRegistration(client, document, true, complete);
    if (complete) {
      requireQueryAliasAbsence(await checkAlias());
      setAccount(['inspect-aliases']);
      requireProtectedSource(await checkAlias());
      await checkSourceRegistration(client, document, true, true);
      setAccount(['inspect-selectors']);
      await checkSourceRegistration(client, document, true);
      requireQueryAliasAbsence(await checkAlias());
      setAccount(['read-source-0']);
      requireProtectedSource(await checkAlias('fixture.records'));
    } else {
      requireProtectedSource(await checkAlias());
    }
    assert.deepEqual(await client.checkpoints({limit: 1}), {items: []});
    assert.deepEqual(starts, []);
    assert.equal(provider.snapshot().sourceIo, 0);
    console.log(JSON.stringify({complete, physicalStarts: starts.length, provider: provider.snapshot()}));
  } else if (operation === 'initial-refusal-disclosure') {
    client = await connect(connection);
    const source = await readFile(input, 'utf8');
    const expected = {code: 'ACTQL_E_EXECUTION_LIMIT', classification: 'implementation_limit'};
    const allowedRef = client.newSubmission({nonce: 'allowed-source-refusal'});
    const withdrawnRef = client.newSubmission({nonce: 'withdrawn-source-refusal'});
    const retained = (database, reference) => database.prepare(
      "SELECT revision, CAST(body AS TEXT) AS body FROM actql_records WHERE namespace = 'client_submitted_intents'"
    ).all().find(row => {
      const record = JSON.parse(row.body);
      return record.phase === 'preparation_failed' && JSON.parse(record.reference).nonce === reference.nonce;
    });
    const withoutRead = JSON.parse(account);
    withoutRead.entries = withoutRead.entries.filter(entry => entry.entry_id !== 'run-read');
    const originalFetch = globalThis.fetch;
    const submissions = [];
    const lookups = [];
    globalThis.fetch = async (...args) => {
      const response = await originalFetch(...args);
      const path = new URL(response.url).pathname;
      if (path.endsWith('/submit-intent')) {
        submissions.push({status: response.status, body: await response.clone().json()});
      } else if (path.endsWith('/lookup-submission')) {
        lookups.push({status: response.status, body: await response.clone().json()});
      }
      return response;
    };
    const execute = DatabaseSync.prototype.exec;
    let saved;
    try {
      await assert.rejects(client.run(source, {format: 'json', submissionRef: allowedRef}), error => {
        assert.equal(error.code, 'SubmissionPreparationFailed');
        assert.deepEqual(error.outcome?.submissionRef, allowedRef);
        assert.deepEqual(error.outcome?.problem, expected);
        return true;
      });
      DatabaseSync.prototype.exec = function(sql) {
        const reply = execute.call(this, sql);
        if (sql === 'COMMIT' && this.location('main') === journal && saved === undefined) {
          const record = retained(this, withdrawnRef);
          if (record !== undefined) {
            saved = record;
            currentAccount = Buffer.from(JSON.stringify(withoutRead));
          }
        }
        return reply;
      };
      const denied = await client.run(source, {format: 'json', submissionRef: withdrawnRef}).then(
        () => assert.fail('Withheld preparation refusal returned a Run'), error => error);
      assert(saved, 'Withdraw read authority only after the original refusal commits');
      assert.equal(denied.code, 'SubmissionUnknown');
      assert.equal(submissions.length, 2);
      assert(submissions[0].status < 300);
      assert(submissions[1].status >= 400);
      assert.deepEqual(submissions[1].body, {code: 'ClientHostFailure'});
      assert.equal(lookups.length, 0);
      await assert.rejects(client.lookupSubmission(withdrawnRef),
        {code: 'ClientConnectionDenied', status: 403});
      assert.deepEqual(lookups, [{status: 403, body: {code: 'ClientConnectionDenied'}}]);
      currentAccount = account;
      const recovered = await client.lookupSubmission(withdrawnRef);
      assert.equal(lookups.length, 2);
      assert.equal(lookups[1].status, 200);
      assert.equal(recovered.kind, 'preparation_failed');
      assert.deepEqual(recovered.submissionRef, withdrawnRef);
      assert.deepEqual(recovered.problem, expected);
      assert.equal(recovered.admission, undefined);
      const db = new DatabaseSync(journal, {readOnly: true});
      try {
        assert.deepEqual(retained(db, withdrawnRef), saved);
        assert.equal(db.prepare("SELECT revision FROM actql_records WHERE namespace = 'public_index'").all().length, 0);
      } finally { db.close(); }
      assert.equal(submissions.length, 2);
      assert.deepEqual(starts, []);
      const acquisition = provider.snapshot();
      assert.deepEqual(acquisition, {
        sourceIo: 0, sourceReads: 0, sourceReadSessions: 0, sourceReadCommands: [], sourceProviderOpens: [],
      });
      console.log(JSON.stringify({submissions: submissions.length, lookupStatuses: lookups.map(({status}) => status),
        savedRevision: Number(saved.revision), physicalStarts: starts.length, provider: acquisition}));
    } finally {
      DatabaseSync.prototype.exec = execute;
      globalThis.fetch = originalFetch;
      currentAccount = account;
    }
  } else if (operation === 'explain-source') {
    client = await connect(connection);
    const program = JSON.parse(await readFile(input, 'utf8'));
    currentAccount = undefined;
    await assert.rejects(client.explain(program), {code: 'RunObservationAccessDenied'});
    currentAccount = account;
    const explanation = await client.explain(program);
    const withoutRead = JSON.parse(account);
    withoutRead.entries = withoutRead.entries.filter(entry => entry.entry_id !== 'run-read');
    const withdrawnAccount = Buffer.from(JSON.stringify(withoutRead));
    let granted = false;
    let withdrew = false;
    observeReadAccount = () => {
      if (granted) {
        withdrew = true;
        return withdrawnAccount;
      }
      granted = true;
      return account;
    };
    try {
      await assert.rejects(client.explain(program), {code: 'RunObservationAccessDenied'});
    } finally {
      observeReadAccount = undefined;
    }
    assert(granted && withdrew, 'The same explanation reads the Account again before disclosure');
    assert.deepEqual(await client.explain(program), explanation);
    assert.deepEqual(starts, []);
    console.log(JSON.stringify({explanation, provider: provider.snapshot()}));
  } else if (operation === 'failed-submit' || operation === 'failed-replay') {
    client = await connect(connection);
    const first = operation === 'failed-submit';
    const previous = first ? undefined : JSON.parse(await readFile(handoff, 'utf8'));
    const submission = previous?.submission ?? client.newSubmission({nonce: 'https-failed-source'});
    const run = await client.run(await readFile(input, 'utf8'), {format: 'json', submissionRef: submission});
    const status = await run.status();
    assert.equal(status.status, 'failed');
    assert.deepEqual(starts, first ? [run.ref] : []);
    const lookup = await client.lookupSubmission(submission);
    assert.equal(lookup.kind, 'ready');
    assert.deepEqual(lookup.admission.ref, run.ref);
    if (!first) {
      const withoutRunRead = JSON.parse(account);
      withoutRunRead.entries = withoutRunRead.entries.filter(entry => entry.entry_id !== 'run-read');
      currentAccount = Buffer.from(JSON.stringify(withoutRunRead));
      try {
        await assert.rejects(run.reconcile(), {code: 'ClientConnectionDenied'});
      } finally {
        currentAccount = account;
      }
    }
    assert.equal((await run.reconcile()).status, 'failed');
    if (provider) {
      assert.equal(status.result_availability.answer.state, 'unavailable');
      await assert.rejects(run.result('answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
    }
    // The Host still owns its connection. A second writer can start only
    // after the original acquisition has returned its Journal transaction.
    const database = new DatabaseSync(journal);
    try { database.exec('BEGIN IMMEDIATE; ROLLBACK'); } finally { database.close(); }
    const observed = {submission, ref: run.ref, runId: status.run_id};
    if (first) await writeFile(handoff, JSON.stringify(observed));
    else assert.deepEqual(observed, previous);
    failedObservation = {ref: observed.ref, runId: observed.runId, starts: starts.length};
  } else {
    if (operation === 'read') {
      await assert.rejects(connect({...connection, workspaceId: 'another-workspace'}),
        {code: 'ClientConnectionDenied'});
    }
    client = await connect(operation === 'read' ? {...connection, workspaceId: 'https-source-interop'} : connection);
    assert.equal(client.profile.workspaceId, operation === 'read' ? 'https-source-interop' : undefined);
    let run;
    let savedRequestId;
    if (operation === 'submit') {
      const submission = client.newSubmission({nonce: 'https-source'});
      const program = await readFile(input, 'utf8');
      const {epoch, nonce} = submission;
      const cid = original => 'sha256:' + createHash('sha256').update(JSON.stringify(original)).digest('hex');
      const epochCid = cid({authority_scope_cid: epoch.authorityScopeCid, epoch_nonce: epoch.epochNonce,
        expires_at: epoch.expiresAt, not_before: epoch.notBefore, version: epoch.version});
      const requestId = cid({caller_nonce: nonce, epoch_cid: epochCid, version: 'actql-submission-identity/0.1'});
      const start = () => client.run(program, {format: 'json', submissionRef: submission});
      const withoutWrite = JSON.parse(account);
      withoutWrite.entries = withoutWrite.entries.filter(entry => entry.entry_id !== 'https-submit');
      currentAccount = Buffer.from(JSON.stringify(withoutWrite));
      let refused;
      const originalFetch = globalThis.fetch;
      globalThis.fetch = async (...args) => {
        const response = await originalFetch(...args);
        if (!response.ok) refused = {status: response.status, body: await response.clone().json()};
        return response;
      };
      try {
        const report = await client.check('SELECT 42 AS answer', {
          kind: 'text', format: 'sql', scope: 'bound_input',
        });
        assert.equal(report.outcome, 'completed');
        assert.equal(report.report?.verdict, 'verified');
        assert.deepEqual(report.report?.runnable, {verdict: 'yes', reasons: []});
        assert.deepEqual(await client.checkpoints({limit: 1}), {items: []});
        assert.deepEqual(await client.lookupRequest(requestId), {kind: 'not_found'});
        currentAccount = Buffer.from(JSON.stringify({...withoutWrite,
          entries: withoutWrite.entries.filter(entry => entry.entry_id !== 'run-read')}));
        await assert.rejects(client.checkpoints({limit: 1}), {code: 'ClientConnectionDenied'});
        await assert.rejects(client.lookupRequest(requestId), {code: 'ClientConnectionDenied'});
        currentAccount = Buffer.from(JSON.stringify(withoutWrite));
        const checkSource = (relation = 'fixture.records') => client.check('SELECT id FROM ' + relation, {
          kind: 'text', format: 'sql', scope: 'bound_input',
        });
        assert.equal((await checkSource()).report?.verdict, 'verified');
        const unprovedAbsence = await checkSource('fixture.absent');
        requireProtectedSource(unprovedAbsence);
        assert(!JSON.stringify(unprovedAbsence.report).includes('fixture.absent'));
        const sourceDocument = JSON.parse(program);
        await checkSourceRegistration(client, sourceDocument, true);
        const withoutSource = {...withoutWrite,
          entries: withoutWrite.entries.filter(entry => entry.entry_id !== 'read-source-0')};
        currentAccount = Buffer.from(JSON.stringify(withoutSource));
        const deniedSource = await checkSource();
        const absentSource = await checkSource('fixture.absent');
        assert.deepEqual(requireProtectedSource(deniedSource), requireProtectedSource(absentSource));
        await checkSourceRegistration(client, sourceDocument, false);
        assert.equal(provider?.snapshot().sourceIo, 0);
        currentAccount = Buffer.from(JSON.stringify(withoutWrite));
        await assert.rejects(start());
        assert.deepEqual(refused, {status: 403, body: {code: 'ACTQL_E_ACCOUNT_NO_MATCH'}});
        assert.deepEqual(starts, []);
      } finally {
        globalThis.fetch = originalFetch;
        currentAccount = account;
      }
      run = await start();
      const changed = JSON.stringify({...JSON.parse(program), id: 'different-original'});
      const attemptId = 'changed-https-source-intent';
      await assert.rejects(
        client.run(changed, {format: 'json', submissionRef: submission, attemptId}),
        error => {
          assert.equal(error.code, 'SubmissionConflict');
          assert.deepEqual(error.outcome.submissionRef, submission);
          assert.deepEqual(error.outcome.attemptRef, {operation: 'submit', attemptId});
          assert.equal(error.outcome.reason, 'intent');
          return true;
        });
      const withoutRunRead = JSON.parse(account);
      withoutRunRead.entries = withoutRunRead.entries.filter(entry => entry.entry_id !== 'run-read');
      const probe = new DatabaseSync(':memory:');
      const statement = Object.getPrototypeOf(probe.prepare('SELECT 1'));
      probe.close();
      const methods = ['get', 'all', 'iterate'];
      const originalStatements = methods.map(method => statement[method]);
      let runReads = 0;
      for (const [index, method] of methods.entries()) {
        statement[method] = function(...args) {
          if (args.includes('client_runs') && this.sourceSQL.includes('actql_records')) runReads++;
          return originalStatements[index].apply(this, args);
        };
      }
      try {
        currentAccount = Buffer.from(JSON.stringify(withoutRunRead));
        await assert.rejects(client.lookupRequest(requestId), {code: 'ClientConnectionDenied'});
        await assert.rejects(client.lookupSubmission(submission), {code: 'ClientConnectionDenied'});
        assert.equal(runReads, 0);
        currentAccount = account;
        assert.deepEqual((await client.lookupSubmission(submission)).admission.ref, run.ref);
        assert(runReads > 0, 'The probe observed the original Run read with its current grant');
      } finally {
        currentAccount = account;
        for (const [index, method] of methods.entries()) statement[method] = originalStatements[index];
      }
      const request = await client.lookupRequest(requestId);
      assert.equal(request.kind, 'found');
      assert.deepEqual(request.ref, run.ref);
      await writeFile(handoff, JSON.stringify({submission, ref: run.ref, request}));
    } else {
      const {submission, ref, request} = JSON.parse(await readFile(handoff, 'utf8'));
      savedRequestId = request.requestId;
      assert.deepEqual(await client.lookupRequest(savedRequestId), request);
      const lookup = await client.lookupSubmission(submission);
      assert.equal(lookup.kind, 'ready');
      assert.deepEqual(lookup.admission.ref, ref);
      run = await client.attach(ref);
      assert.deepEqual(run.ref, ref);
    }
    const status = await run.wait({signal: AbortSignal.timeout(10000)});
    assert.equal(status.status, 'succeeded');
    if (operation === 'read') {
      const cancellation = await client.cancelRequest(savedRequestId);
      assert.equal(cancellation.kind, 'already_terminal');
      assert.equal(cancellation.requestId, savedRequestId);
      assert.deepEqual(cancellation.ref, run.ref);
      const post = (command, body, token) => fetch(endpoint + 'actql/client/0.1/' + command, {
        method: 'POST',
        headers: {'content-type': 'application/json', authorization: 'Bearer ' + token},
        body: JSON.stringify({connection: {mode: 'remote', owner: 'remote', runners: [], consentRefs: [],
          workspaceId: 'https-source-interop'}, ...body}),
      });
      const cid = run.ref.runDefinitionCid;
      const missingRef = {...run.ref, runDefinitionCid: cid.slice(0, -1) + (cid.endsWith('0') ? '1' : '0')};
      for (const [operation, original, missing] of [
        ['lookup-request', {requestId: savedRequestId}, {requestId: savedRequestId + '-missing'}],
        ['attach', {ref: run.ref}, {ref: missingRef}],
      ]) {
        const foreignObservation = async body => {
          const denied = await post(operation, body, 'phase2-other-principal');
          return {status: denied.status, body: await denied.json()};
        };
        const existing = await foreignObservation(original);
        assert.deepEqual(existing, {status: 403, body: {code: 'ClientConnectionDenied'}}, operation);
        assert.deepEqual(await foreignObservation(missing), existing, operation + ' must conceal an absent original');
      }
      const withoutResultRead = JSON.parse(account);
      withoutResultRead.entries = withoutResultRead.entries.filter(entry =>
        entry.entry_id !== 'read-result-' + JSON.parse(names).indexOf('earlier'));
      currentAccount = Buffer.from(JSON.stringify(withoutResultRead));
      try {
        await assert.rejects(run.result('earlier').all(), {code: 'ResultAccessDenied', rowsYielded: 0});
        assert.equal((await run.status()).status, 'succeeded');
      } finally {
        currentAccount = account;
      }
      const call = async (command, args = {}) => {
        const response = await post(command, {ref: run.ref, ...args}, 'phase2-source-fixture');
        assert.equal(response.status, 200);
        return response.json();
      };
      const attached = await call('attach');
      const selector = {cancelId: 'https-source-terminal-cancel', expectedRevision: attached.revision};
      const result = await call('cancel', {...selector,
        attemptRef: {operation: 'cancel', attemptId: 'https-source-terminal-attempt'}});
      assert.equal(result.kind, 'already_satisfied');
      assert.equal(result.cancellation.kind, 'already_terminal');
      const lookup = await call('lookup-cancellation', selector);
      assert.equal(lookup.kind, 'found');
      assert.deepEqual(lookup.cancellation, result.cancellation);
    }
    const rows = operation === 'read' ? Object.fromEntries(await Promise.all(
      JSON.parse(names).map(async name => [name, await run.result(name).all()]))) : {};
    const siblingReaders = operation === 'read'
      ? await observeSiblingResultReaders(assert, run.result('earlier'), rows.earlier)
      : undefined;
    assert.deepEqual(starts, operation === 'submit' ? [run.ref] : []);
    if (observeStartOrder) {
      assert.equal(sourceOrder.length, 4);
      for (const stage of [0, 1]) {
        const points = sourceOrder.filter(point => point.stage === stage);
        assert.deepEqual(points.map(point => point.event), ['open', 'read']);
        assert(points.every(point =>
          point.runRows === 1 && point.runStarted &&
          point.runDefinitionCid === run.ref.runDefinitionCid && point.revision > 0));
        assert(points[1].revision >= points[0].revision);
        if (points[0].sourceStart !== null || points[1].sourceStart !== null) {
          assert.equal(points[0].sourceStart?.phase, 'started_unconfirmed');
          assert.match(points[0].sourceStart?.revision, /^[1-9][0-9]*$/u);
          assert(BigInt(points[0].sourceStart.revision) <= BigInt(points[0].revision));
          assert.deepEqual(points[1].sourceStart, points[0].sourceStart);
        }
      }
    }
    console.log(JSON.stringify({ref: run.ref, rows, siblingReaders, provider: provider?.snapshot(),
      sourceOrder: observeStartOrder ? sourceOrder : undefined}));
  }
} finally {
  if (observeStartOrder) process.stderr.write('SourceStartOrder ' + JSON.stringify(sourceOrder) + '\\n');
  await client?.close();
  server.closeAllConnections();
  await new Promise((resolve, reject) => server.close(error => error ? reject(error) : resolve()));
  try {
    assert.deepEqual(await host.close(), {pending: false});
    if (failedObservation) console.log(JSON.stringify({...failedObservation, provider: provider?.snapshot()}));
  } finally { provider?.restore(); }
}
`;

async function prepareHttpsSourceFixture(name: string, preferBroadForSecond = false, repeatedSourceAttempts?: number) {
  const installed = await fixture(name, {https: true, cancellation: true, residentQueryAlias: true,
    preferBroadForSecond, repeatedSourceAttempts});
  const {root, sourceDirectory, runtime} = installed;
  const env = {...process.env, HOME: join(root, 'home'), ACTQL_NATIVE_LOCAL_RUNTIME: runtime.runtime};
  child([cli, '--mode', 'local', '--config-root', sourceDirectory, '--config-file', 'config.json',
    'adopt', '--json'], root, env, 'https-adopt');
  return {...installed, env, remote: httpsSourceCaller(installed, env)};
}

function httpsSourceCaller(installed: Awaited<ReturnType<typeof fixture>>, env: NodeJS.ProcessEnv) {
  const {root, sourceDirectory, names, program, journal} = installed;
  execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
    '-keyout', 'host.key', '-out', 'host.crt', '-days', '1', '-subj', '/CN=localhost',
    '-addext', 'subjectAltName=IP:127.0.0.1'], {cwd: sourceDirectory, stdio: 'ignore', timeout: 15000});
  return (phase: string, databases?: Record<string, string>) =>
    child(['--input-type=module', '-e', remoteOperation, root, sourceDirectory, phase, program,
      JSON.stringify(names), journal, ...(databases === undefined ? [] : [JSON.stringify(databases)])],
    consumer, env, 'https-' + phase);
}

async function checkDuckDbSourceStartOrder() {
  const {sourceFiles: [left, right], remote} = await prepareHttpsSourceFixture('duckdb-source-start-order', true);
  assert(left && right && left !== right);
  const databases = {left, right};
  const submitted = remote('submit-source-start-order', databases);
  const restored = remote('read', databases);
  assert.notEqual(restored.pid, submitted.pid);
  const started = JSON.parse(submitted.stdout);
  const read = JSON.parse(restored.stdout);
  assert.deepEqual(read.ref, started.ref);
  assert.deepEqual(read.provider.sourceProviderOpens, []);
  assert.equal(read.provider.sourceReads, 0);
}

async function checkHttpsSourceReplay() {
  const {root, sourceDirectory, expected, sourceFiles, program, journal, env, remote} =
    await prepareHttpsSourceFixture('https-source-replay', true);
  const [left, right] = sourceFiles;
  const databases = {left, right};
  remote('wide-body');
  const remotePlan = remote('narrow-body', databases);
  const localPlan = child(['--input-type=module', '-e', sdkOperation, root, 'plan-values', program],
    consumer, env, 'sdk-plan-values');
  assert.deepEqual(JSON.parse(remotePlan.stdout), JSON.parse(localPlan.stdout));
  for (const file of sourceFiles) await rename(file, file + '.plan-held');
  let choices: ReturnType<typeof staticSourceChoices>;
  let compiledPlanCid: string;
  try {
    const planned = JSON.parse(remote('explain-source', databases).stdout);
    assert.deepEqual(planned.provider, {
      sourceIo: 0, sourceReads: 0, sourceReadSessions: 0, sourceReadCommands: [], sourceProviderOpens: [],
    });
    const local = child(['--input-type=module', '-e', sdkOperation, root, 'explain-source', program],
      consumer, env, 'sdk-explain-source');
    assert.deepEqual(JSON.parse(local.stdout), planned.explanation);
    assertUnobservedSourcePlan(planned.explanation.plan);
    compiledPlanCid = planned.explanation.plan.compiled_plan_cid;
    assert.match(compiledPlanCid, /^sha256:[0-9a-f]{64}$/u);
    const native = child([cli, '--mode', 'local', '--config-root', sourceDirectory, '--config-file', 'config.json',
      'explain', '--format', 'aql-json', '--program-file', basename(program), '--explanation-json'],
    root, env, 'cli-explain-source');
    const nativeExplanation = JSON.parse(native.stdout);
    assert.equal(nativeExplanation.plan.compiled_plan_cid, compiledPlanCid);
    const operators = (steps: readonly {operator: string | null}[]) => steps.map(step => step.operator);
    const logicalOperators = operators(planned.explanation.plan.logical_map.steps);
    assertUnobservedSourcePlan(nativeExplanation.plan);
    assert.deepEqual(operators(nativeExplanation.plan.logical_map.steps), logicalOperators);
    assert(logicalOperators.includes('join'));
    choices = staticSourceChoices(planned.explanation);
    assert.deepEqual(staticSourceChoices(nativeExplanation), choices);
    assert.deepEqual(choices.map(choice => choice.acquisition), ['query', 'query']);
    assert.deepEqual(choices.map(choice => choice.reason), [null, 'host_preferred'],
      'The native Query delegates its filter and the explicit Broad priority leaves the other filter on the Host');
    const db = new DatabaseSync(journal, {readOnly: true});
    try {
      assert.equal(db.prepare(`SELECT 1 FROM actql_records WHERE
        namespace IN ('client_runs','client_run_execution_decisions') LIMIT 1`).get(), undefined);
    } finally { db.close(); }
  } finally {
    for (const file of sourceFiles) await rename(file + '.plan-held', file);
  }
  const submitted = remote('submit-source-start-order', databases);
  const {ref, provider}: {ref: RunReference; provider: ReturnType<ReturnType<typeof observeTwoSourceProvider>['snapshot']>} =
    JSON.parse(submitted.stdout);
  assert.deepEqual(provider.sourceProviderOpens, [left, right]);
  assert.equal(provider.sourceReadSessions, 2);
  // Native pushes the checked predicate. Broad reads the unfiltered rows and
  // evaluates the same predicate in the shared residual before the JOIN.
  assert.match(provider.sourceReadCommands.find(command => command.database === left)?.sql ?? '', /\bWHERE\b/iu);
  const broad = provider.sourceReadCommands.find(command => command.database === right)?.sql;
  assert.ok(broad);
  assert.doesNotMatch(broad, /\bWHERE\b/iu);
  const original = await stat(journal);
  const committed = inspectCommittedSourceRun(journal);
  const db = new DatabaseSync(journal, {readOnly: true});
  let savedCompiledPlanCid: string;
  try {
    const saved = db.prepare(`SELECT json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'),
        '$.compiled_plan_cid') AS plan FROM actql_records WHERE namespace = 'client_runs'
        AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?`)
      .all(ref.runDefinitionCid);
    assert.equal(saved.length, 1);
    const {plan} = saved[0];
    assert(typeof plan === 'string');
    assert.equal(plan, compiledPlanCid);
    savedCompiledPlanCid = plan;
  } finally { db.close(); }
  const manifest = inspectNamedResultManifest(journal, ref.runDefinitionCid);
  const receipt = inspectSourceReceipt(journal);
  const sources = readCommittedRunSourceEvidence(root, ref.runDefinitionCid, sourceFiles);
  assert.deepEqual(sources.map(item => item.source_contract_cid).sort(), choices.map(item => item.view?.contract_cid).sort());
  assert(sources.every(item => item.completeness === 'complete'));
  for (const path of [program, ...sourceFiles]) await rename(path, path + '.withheld');
  const restored = remote('read', databases);
  assert.notEqual(restored.pid, submitted.pid);
  const {ref: cold, rows} = JSON.parse(restored.stdout);
  assert.deepEqual(cold, ref);
  assert.deepEqual(JSON.parse(restored.stdout).provider, {
    sourceIo: 0, sourceReads: 0, sourceReadSessions: 0, sourceReadCommands: [], sourceProviderOpens: [],
  });
  for (const result of expected) {
    const actual = rows[result.resultName];
    assert.deepEqual(result.unordered ? actual.toSorted((a: {id: number}, b: {id: number}) => a.id - b.id) : actual,
      result.rows);
  }
  const reopened = await stat(journal);
  assert.equal(reopened.dev, original.dev);
  assert.equal(reopened.ino, original.ino);
  assert.equal(inspectCommittedSourceRun(journal), committed);
  assert.deepEqual(inspectNamedResultManifest(journal, ref.runDefinitionCid), manifest);
  assert.deepEqual(inspectSourceReceipt(journal), receipt);
  const evidence = {case: 'duckdb-static-source-explanation', sourceSha,
    explained: ['cli', 'sdk-local', 'https'], compiledPlanCid, providerIo: 0, runsDuringExplain: 0,
    submitPid: submitted.pid, coldPid: restored.pid, coldSourceOpens: 0};
  const sourceReceipts = sources.map(({source_contract_cid, source_evidence_cid, completeness}) =>
    ({contractCid: source_contract_cid, evidenceCid: source_evidence_cid, completeness}));
  report.push({...evidence, choices, run: ref, coldRunDefinitionCid: cold.runDefinitionCid,
    savedCompiledPlanCid, sourceReceipts});
  console.log(JSON.stringify({...evidence, runDefinitionCid: ref.runDefinitionCid,
    choices: choices.map(({acquisition, reason}) => ({acquisition, reason}))}));
}

function staticSourceChoices(view: {context: {items: Array<{
  kind: string; stage_input?: {stage_ordinal: number; input_port_ordinal: number};
  source_view?: {connector: string; resource: string; contract_cid: string};
  acquisition_method?: string; not_delegated_reason?: string | null;
}>}}) {
  return view.context.items.filter(item => item.kind === 'source').map(item => {
    assert(Object.hasOwn(item, 'acquisition_method') && typeof item.acquisition_method === 'string');
    assert(Object.hasOwn(item, 'not_delegated_reason') &&
      (item.not_delegated_reason === null || typeof item.not_delegated_reason === 'string'));
    return {input: item.stage_input, view: item.source_view,
      acquisition: item.acquisition_method, reason: item.not_delegated_reason};
  });
}

// The same adopted LIST_FILES input is valid for CSV. Selecting Iceberg in
// its original declaration must refuse before the data root is opened.
const localProjectFileDiagnostic = String.raw`
import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';

const [directory, format, addon] = process.argv.slice(1);
const require = createRequire(import.meta.url);
const path = require.resolve(addon);
const native = require(path);
const descriptors = Object.getOwnPropertyDescriptors(native);
const openFileRoot = descriptors.openFileRoot.value;
let dataOpens = 0;
descriptors.openFileRoot.value = function (...args) {
  if (args[0] === join(directory, 'data')) dataOpens++;
  return Reflect.apply(openFileRoot, native, args);
};
require.cache[path].exports = Object.create(Object.getPrototypeOf(native), descriptors);
const {connect} = await import('@actql/node');
const query = 'FROM LIST_FILES(local) |> SELECT path';
const client = await connect({mode: 'local', owner: 'local', durability: 'durable', installation: {directory}});
const runCount = () => {
  const db = new DatabaseSync(join(directory, 'state/client.sqlite3'), {readOnly: true});
  try {return db.prepare("SELECT count(*) AS n FROM actql_records WHERE namespace = 'client_runs'").get().n;}
  finally {db.close();}
};
try {
  const check = () => client.check(query, {format: 'aql', kind: 'text', scope: 'bound_input'});
  if (format === 'csv') {
    assert.equal((await check()).report.verdict, 'verified');
    const run = await client.run(query, {format: 'aql'});
    assert.equal((await run.wait()).status, 'succeeded');
    assert(dataOpens > 0);
    assert.equal(runCount(), 1);
  } else {
    const before = runCount();
    assert.equal(before, 0);
    await assert.rejects(check(), {code: 'LocalIcebergUnsupported'});
    const submissionRef = client.newSubmission({nonce: 'adopted-iceberg-refusal'});
    const problem = {code: 'LocalIcebergUnsupported', classification: 'operation_failed'};
    await assert.rejects(client.run(query, {format: 'aql', submissionRef}), error => {
      assert.equal(error.code, 'SubmissionNotAccepted');
      assert.deepEqual(error.outcome.problem, problem);
      return true;
    });
    const original = await client.lookupSubmission(submissionRef);
    assert.equal(original.kind, 'not_accepted');
    assert.deepEqual(original.problem, problem);
    assert.equal(dataOpens, 0);
    assert.equal(runCount(), before);
  }
} finally {await client.close();}
`;

async function checkLocalProjectFileDiagnostic() {
  const native = process.platform === 'darwin' ? `directory-darwin-${process.arch}.node` : 'local-files-linux-x64.node';
  const addon = join(localNode, '_build', 'native', native);
  const runtime = platformPackage;
  for (const format of ['csv', 'iceberg']) {
    const directory = join(scratch.path, 'project-file-' + format);
    const source = await writeFiniteValuesOperatorFixture({artifactDirectory: platformPackage, artifact, directory});
    const config = JSON.parse(await readFile(join(source, 'config.json'), 'utf8'));
    config.native.local.installation_files.push('actql.config.json', 'connectors.json');
    config.native.local.installation_files.sort();
    const account = JSON.parse(await readFile(join(source, 'account.json'), 'utf8'));
    account.entries.push({...permission('read-local-files', 'files', 'read'), connection: {any_of: ['local']}});
    account.entries.sort((a: {entry_id: string}, b: {entry_id: string}) => a.entry_id.localeCompare(b.entry_id));
    const documents = {'config.json': config, 'account.json': account,
      'actql.config.json': {version: 'actql-config/0.1', connectors: 'connectors.json'},
      'connectors.json': {version: 'actql-connectors/0.1', connections: {local: {
        connector: 'local', root: '../data', tables: {events: {
          format, path: 'events.csv', key: ['id'], columns: {id: 'int64', name: 'string'},
        }},
      }}},
    };
    await Promise.all(Object.entries(documents).map(([file, body]) => writeFile(join(source, file), canonicalText(body))));
    await mkdir(join(directory, 'data'));
    await writeFile(join(directory, 'data', 'events.csv'), 'id,name\n1,A\n');
    await adoptNativeLocalForTest({runtime, directory, configurationDirectory: source,
      environment: {...process.env, ACTQL_TEST_NATIVE_LOCAL_CLI: join(platformPackage, 'bin/actql-native-client')}});
    child(['--input-type=module', '-e', localProjectFileDiagnostic, directory, format, addon],
      consumer, process.env, 'project-file-diagnostic-' + format);
    const program = 'list-files.aql';
    await writeFile(join(directory, program), 'FROM LIST_FILES(local) |> SELECT path');
    const env = {...process.env, ACTQL_NATIVE_LOCAL_RUNTIME: await nativeLocalAdoptionRuntimeForTest(runtime)};
    const checked = child([cli, '--mode', 'local', '--config-root', source, '--config-file', 'config.json',
      '--input-root', directory, 'check', '--program-file', program, '--format', 'aql', '--json'],
    directory, env, 'cli-project-file-diagnostic-' + format, format === 'csv' ? 0 : 1);
    if (format === 'csv') assert.equal(JSON.parse(checked.stdout).report.verdict, 'verified');
    else assert.match(checked.stderr, /LocalIcebergUnsupported/u);
  }
}

const localProjectStoreStaging = String.raw`
import assert from 'node:assert/strict';
import {mkdir, readFile, stat, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {connect} from '@actql/node';

const [project, directory] = process.argv.slice(1);
process.chdir(project);
const data = join(project, 'data');
const staged = join(data, '.actql-store-' + 'a1'.repeat(32));
const contents = 'unpublished original';
await writeFile(staged, contents, {flag: 'wx'});
const before = await stat(staged, {bigint: true});
const client = await connect({mode: 'local', durability: 'durable', installation: {directory}});
try {
  const query = 'FROM LIST_FILES(local) |> SELECT path';
  const list = async () => {
    const run = await client.run(query, {format: 'aql'});
    assert.equal((await run.wait()).status, 'succeeded');
    return (await run.result('main').all()).map(row => row.path).sort();
  };
  assert.deepEqual(await list(), []);
  const similar = ['events.csv', '.actql-store-' + 'a'.repeat(63),
    '.actql-store-' + 'a'.repeat(63) + 'g', '.actql-store-' + 'a'.repeat(64) + '.csv'];
  for (const name of similar) await writeFile(join(data, name), 'id,name\n1,A\n', {flag: 'wx'});
  await mkdir(join(data, 'nested'));
  const nested = join(data, 'nested', '.actql-store-' + 'F0'.repeat(32));
  await writeFile(nested, contents, {flag: 'wx'});
  assert.deepEqual(await list(), similar.toSorted());
  const after = await stat(staged, {bigint: true});
  assert.deepEqual([after.dev, after.ino, after.size, after.mtimeNs, after.ctimeNs],
    [before.dev, before.ino, before.size, before.mtimeNs, before.ctimeNs]);
  assert.equal(await readFile(staged, 'utf8'), contents);
  assert.equal(await readFile(nested, 'utf8'), contents);
} finally {await client.close();}
`;

async function prepareLocalProjectListing(name: string, source: 'events' | 'versioned-files' = 'events') {
  const project = join(scratch.path, name);
  const directory = join(project, '.actql');
  const configuration = join(project, 'actql.config.json');
  const home = join(project, 'home');
  await mkdir(join(project, 'data'), {recursive: true, mode: 0o700});
  await mkdir(home, {mode: 0o700});
  const local = source === 'versioned-files'
    ? {connector: 'local', root: './data', version: 'content'}
    : {connector: 'local', root: './data', tables: {events: {
      format: 'csv', path: 'events.csv', key: ['id'], columns: {id: 'int64', name: 'string'},
    }}};
  const documents = {
    'actql.config.json': {version: 'actql-config/0.1', connectors: './connectors.json',
      model_tasks: './model-tasks.json', state_dir: './.actql'},
    'connectors.json': {version: 'actql-connectors/0.1', connections: {local}},
    'model-tasks.json': {version: 'actql-model-tasks/0.1', tasks: {}, providers: {}},
  };
  for (const [name, body] of Object.entries(documents)) await writeFile(join(project, name), canonicalText(body));
  const env = {...process.env, HOME: home, ACTQL_NATIVE_LOCAL_RUNTIME: await nativeLocalAdoptionRuntimeForTest(platformPackage)};
  child([cli, ...projectInitialAdoptionArguments({configuration, stateDirectory: directory})],
    project, env, name + '-adopt');
  return {project, directory, configuration, env};
}

async function checkLocalProjectStoreStaging() {
  const {project, directory, env} = await prepareLocalProjectListing('project-file-store-staging');
  child(['--input-type=module', '-e', localProjectStoreStaging, project, directory],
    consumer, env, 'project-file-store-staging-list');
}

const localProjectListingRows = String.raw`
import assert from 'node:assert/strict';
import {connect} from '@actql/node';

const [project, directory, query] = process.argv.slice(1);
process.chdir(project);
const client = await connect({mode: 'local', durability: 'durable', installation: {directory}});
try {
  const run = await client.run(query, {format: 'aql'});
  const state = await run.wait();
  assert.equal(state.status, 'succeeded', JSON.stringify(state));
  console.log(JSON.stringify(await run.result('main').all()));
} finally {await client.close();}
`;

async function checkLocalProjectListingCapacity() {
  const name = 'project-file-listing-capacity';
  const {project, directory, configuration, env} = await prepareLocalProjectListing(name);
  const data = join(project, 'data');
  const matching = Array.from({length: 256}, (_, index) => ({
    path: 'file-' + String(index).padStart(3, '0') + '.csv',
  }));
  const outside = {path: 'other.txt'};
  for (const {path} of matching) await writeFile(join(data, path), '', {flag: 'wx'});

  const native = (label: string, args: string[]) => child(
    [cli, '--config', configuration, ...args], project, env, name + '-' + label);
  for (const [label, source, expected] of [
    ['256', 'LIST_FILES(local)', matching],
    ['257', 'LIST_FILES(local)', [...matching, outside]],
    ['256-of-257', "LIST_FILES(local, glob => '*.csv')", matching],
  ] as const) {
    if (label === '257') await writeFile(join(data, outside.path), '', {flag: 'wx'});
    const query = 'FROM ' + source + ' |> SELECT path |> ORDER BY path';
    const program = 'listing-' + label + '.aql';
    await writeFile(join(project, program), query, {flag: 'wx'});
    const run = JSON.parse(native(label + '-run',
      ['run', '--format', 'aql', '--program-file', program, '--json']).stdout);
    assert.equal(run.status, 'succeeded', JSON.stringify(run));
    const rows = native(label + '-result', ['result', run.run_id, '--result', 'main', '--format', 'json']);
    assert.deepEqual(JSON.parse(rows.stdout), expected);
    const sdk = child(['--input-type=module', '-e', localProjectListingRows, project, directory, query],
      consumer, env, name + '-sdk-' + label);
    assert.deepEqual(JSON.parse(sdk.stdout), expected);
  }
}

const projectListingUnionContentClient = String.raw`
import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {connect} from '@actql/node';

const [project, directory, file, reference, phase, expectation] = process.argv.slice(1);
process.chdir(project);
let starts = 0;
const client = await connect({mode: 'local', durability: 'durable', installation: {
  directory,
  authorization: {observe(event) {if (event === 'physical_start_reserved') starts++;}},
}});
try {
  let run;
  if (phase === 'submit') {
    const source = await readFile(file, 'utf8');
    const checked = await client.check(source, {kind: 'text', format: 'sql', scope: 'bound_input'});
    assert.equal(checked.report?.verdict, 'verified');
    assert.equal(starts, 0);
    const submissionRef = client.newSubmission();
    run = await client.run(source, {format: 'sql', submissionRef});
    await writeFile(reference, JSON.stringify(submissionRef), {flag: 'wx'});
  } else {
    const saved = await client.lookupSubmission(JSON.parse(await readFile(reference, 'utf8')));
    assert.equal(saved.kind, 'ready');
    run = await client.attach(saved.admission.ref);
  }
  const state = await run.wait();
  assert.equal(state.status, 'succeeded');
  assert.equal(state.control?.physical_stop, 'confirmed');
  assert.equal(state.checkpoint, undefined);
  const rows = await run.result(expectation === 'serialization' ? 'answer' : 'main').all();
  const result = rows.map(row => {
    if (expectation === 'serialization') {
      assert.deepEqual(Object.keys(row).sort(), ['content', 'media_type', 'name', 'row_count', 'size_bytes']);
      assert.equal(row.media_type, 'application/x-ndjson');
      assert.equal(row.content.metadata.media_type, row.media_type);
      assert.equal(Number(row.content.metadata.size_bytes), Number(row.size_bytes));
      return {name: row.name, rowCount: Number(row.row_count), kind: row.content.$actql_ref,
        cid: row.content.metadata.content_cid, sizeBytes: Number(row.size_bytes)};
    }
    if (expectation === 'keys') {
      assert.deepEqual(row.content_resource, row.resource);
      assert.deepEqual(row.content_version, row.version);
    }
    return {path: row.path, resource: row.resource, version: row.version,
      size: Number(row.size_bytes), kind: row.content.$actql_ref, cid: row.content.metadata.content_cid,
      contentSize: Number(row.content.metadata.size_bytes)};
  });
  if (phase === 'cold') assert.equal(starts, 0);
  console.log(JSON.stringify({runId: state.run_id, rows: result, starts}));
} finally {await client.close();}
`;

async function checkProjectListingUnionContent(
  mode: 'listing' | 'serialization' | 'versioned-files' | 'source-receipts' = 'listing',
) {
  const dirName = mode === 'serialization' ? 'pure-lookup-serialize'
    : mode === 'versioned-files' ? 'project-listing-versioned-files'
    : mode === 'source-receipts' ? 'project-listing-source-receipts' : 'project-listing-union-content';
  const listing = (glob: string) => `FROM LIST_FILES(local, glob => '${glob}') |> SELECT path, size_bytes, resource, version`;
  const select = 'SELECT f.path AS path, f.size_bytes AS size_bytes, c.content AS content';
  const joinKeys = ', f.resource, f.version, c.resource AS content_resource, c.version AS content_version';
  const keyedJoin = ' AS f JOIN local.contents AS c ON f.resource = c.resource AND f.version = c.version';
  const union = "WITH left_files AS (" + listing('left-*') + "), right_files AS (" + listing('right-*') +
    "), input_files AS (FROM left_files |> UNION ALL (FROM right_files)) " + select;
  const single = select + ' FROM LIST_FILES(local)' + keyedJoin;
  const files = [{path: 'left-000.jsonl', body: '{"id":1}\n'}, {path: 'right-001.jsonl', body: '{"id":20}\n'}];
  const order = (left: {path: string}, right: {path: string}) => left.path.localeCompare(right.path);
  const serializedBody = files.map(({path}) => JSON.stringify({path}) + '\n').join('');
  const serialized = 'SELECT c.path AS path FROM LIST_FILES(local)' + keyedJoin + ' ' +
    '|> ASSERT UNIQUE BY (path) ' +
    "|> SERIALIZE FORMAT JSONL ORDER BY path OPTIONS (name = 'lookup.jsonl', max_rows = 2, max_bytes = 512) " +
    '|> RESULT answer';
  type ProjectContentRow = {
    path: string; resource?: string; version?: string; size: number; kind: string; cid: string; contentSize: number;
  };
  type ProjectResultRow = ProjectContentRow | {name: string; rowCount: number; kind: string; cid: string; sizeBytes: number};
  const versionedFiles = [{path: 'left-000.jsonl', body: '{"id":1}\n'}, {path: 'right-001.jsonl', body: '{"id":2}\n'}];
  const cases = mode === 'serialization'
    ? [['lookup-serialize', serialized, files, 'serialization']] as const
    : mode === 'source-receipts' ? [['single-listing', single, files.slice(0, 1), 'content']] as const
    : mode === 'versioned-files' ? [
      ['direct-join', single, versionedFiles, 'content'],
      ['union-join', union + ' FROM input_files' + keyedJoin, versionedFiles, 'content'],
    ] as const : [
      ['single-listing', single, files.slice(0, 1), 'content'],
      ['union-one-row', union + ' FROM input_files' + keyedJoin, files.slice(0, 1), 'content'],
      ['union-two-rows', union + joinKeys + ' FROM input_files' + keyedJoin, files, 'keys'],
    ] as const;
  const check = async (entry: 'cli' | 'sdk') => {
    const label = dirName + '-' + entry;
    const {project, directory, configuration, env} = await prepareLocalProjectListing(label,
      mode === 'versioned-files' ? 'versioned-files' : 'events');
    const data = join(project, 'data');
    const native = (phase: string, args: string[]) =>
      child([cli, '--config', configuration, ...args], project, env, label + '-' + phase);
    const sdk = (phase: string, file: string, ref: string, expectation: 'content' | 'keys' | 'serialization') =>
      child(['--input-type=module', '-e', projectListingUnionContentClient, project, directory, file,
        join(project, ref), phase, expectation], consumer, env, label + '-' + phase);
    for (const [name, sql, inputs, expectation] of cases) {
      for (const input of inputs) await writeFile(join(data, input.path), input.body, {flag: 'wx'});
      const program = name + '.sql', reference = name + '.reference.json';
      await writeFile(join(project, program), sql, {flag: 'wx'});
      let submitted: {pid: number};
      let runId: string;
      let original: ProjectResultRow[] | undefined;
      if (entry === 'cli') {
        const args = ['--format', 'sql', '--program-file', program, '--json'];
        const checked = native(name + '-check', ['check', ...args]);
        assert.equal(JSON.parse(checked.stdout).report.verdict, 'verified');
        const ref = native(name + '-ref', ['new-submission', '--request-id', name]);
        await writeFile(join(project, reference), ref.stdout, {flag: 'wx'});
        const run = native(name + '-run', ['run', ...args, '--submission-ref-file', reference,
          '--operation-attempt-id', name]);
        const state: RunState = JSON.parse(run.stdout);
        assert.equal(state.status, 'succeeded');
        assert.equal(state.control?.physical_stop, 'confirmed');
        ({run_id: runId} = state);
        submitted = run;
        if (mode === 'versioned-files' || mode === 'source-receipts') {
          const result = native(name + '-result', ['result', runId, '--result', 'main', '--format', 'json']);
          const rows: {path: string; size_bytes: number | string; content: {
            $actql_ref: string; metadata: {content_cid: string; size_bytes: number | string};
          }}[] = JSON.parse(result.stdout);
          original = rows.map(({path, size_bytes, content}) => ({
            path, size: Number(size_bytes), kind: content.$actql_ref, cid: content.metadata.content_cid,
            contentSize: Number(content.metadata.size_bytes),
          }));
        }
      } else {
        const run = sdk('submit', join(project, program), reference, expectation);
        ({runId, rows: original} = JSON.parse(run.stdout));
        submitted = run;
      }
      const observeSourceReceipts = () => {
        const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
        const database = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile), {readOnly: true});
        try {
          const runs = database.prepare(`SELECT revision,
            json_extract(CAST(body AS TEXT), '$.source_progress') AS progress FROM actql_records
            WHERE namespace = 'client_runs'
              AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_id') = ?`).all(runId);
          assert.equal(runs.length, 1, 'The original public Run owns the Source receipts');
          const {revision, progress} = runs[0];
          assert(typeof revision === 'number' && Number.isSafeInteger(revision));
          assert(typeof progress === 'string');
          const receipts: unknown[][] = JSON.parse(progress);
          assert.equal(receipts.length, 2);
          const [direct, lookup] = receipts;
          assert.equal(direct[2], null, 'The listing is the original Direct occurrence');
          assert(typeof lookup[2] === 'number' && Number.isSafeInteger(lookup[2]) && lookup[2] >= 0,
            'The right content input is the checked Lookup occurrence');
          const committed = receipts.map(receipt => {
            const [stage, input, , state, receivedRevision] = receipt;
            assert(typeof stage === 'number' && Number.isSafeInteger(stage) && stage >= 0);
            assert(typeof input === 'number' && Number.isSafeInteger(input) && input >= 0);
            assert.equal(state, 'received');
            assert.equal(receipt.length, 5, 'This read-only Run seals no Source body');
            assert(typeof receivedRevision === 'string' && /^[1-9][0-9]*$/u.test(receivedRevision));
            return BigInt(receivedRevision);
          });
          assert(committed[0] >= 2n && committed[1] >= committed[0] + 2n && committed[1] <= BigInt(revision),
            'Direct receipt precedes the Lookup entry and receipt on the same Run');
          const modelOrEffect = database.prepare(`SELECT count(*) AS n FROM actql_records WHERE namespace IN
            ('client_model_call_originals', 'client_model_call_settlements', 'client_effect_row_receipt',
             'client_lookup_activation_originals', 'client_lookup_page_originals')`).get()?.n;
          assert.equal(modelOrEffect, 0);
          return {revision, receipts};
        } finally { database.close(); }
      };
      const sourceReceipts = mode === 'source-receipts' ? observeSourceReceipts() : undefined;
      for (const input of inputs) await rename(join(data, input.path), join(project, name + '-' + input.path));
      if (sourceReceipts && entry === 'cli') {
        const observed = native(name + '-cold-status', ['status', runId, '--json']);
        assert.notEqual(observed.pid, submitted.pid);
        const state: RunState = JSON.parse(observed.stdout);
        assert.deepEqual([state.run_id, state.status, state.control?.physical_stop], [runId, 'succeeded', 'confirmed']);
      }
      const cold = sdk('cold', join(project, program), reference, expectation);
      assert.notEqual(cold.pid, submitted.pid);
      const saved: {runId: string; rows: ProjectResultRow[]; starts: number} = JSON.parse(cold.stdout);
      assert.equal(saved.runId, runId);
      assert.equal(saved.starts, 0);
      const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
      const journal = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile), {readOnly: true});
      try {
        assert.equal(journal.prepare("SELECT count(*) AS n FROM actql_records WHERE namespace = 'client_effect_row_receipt'")
          .get()?.n, 0);
      } finally { journal.close(); }
      if (expectation === 'serialization') {
        assert.deepEqual(saved.rows, [{name: 'lookup.jsonl', rowCount: inputs.length, kind: 'content',
          cid: 'sha256:' + createHash('sha256').update(serializedBody).digest('hex'),
          sizeBytes: Buffer.byteLength(serializedBody)}]);
        if (original) assert.deepEqual(saved.rows, original);
      } else {
        const listingRows = (values: ProjectResultRow[]) => values.map(row => {
          assert('path' in row);
          return row;
        }).toSorted(order);
        const rows = listingRows(saved.rows);
        const contents = (values: ProjectContentRow[]) => values.map(({path, size, kind, cid, contentSize}) =>
          ({path, size, kind, cid, contentSize}));
        if (original) assert.deepEqual(rows, listingRows(original));
        assert.deepEqual(contents(rows),
          inputs.map(({path, body}) => ({path, size: Buffer.byteLength(body), kind: 'content',
            cid: 'sha256:' + createHash('sha256').update(body).digest('hex'), contentSize: Buffer.byteLength(body)})));
        if (expectation === 'keys') {
          assert.equal(new Set(rows.map(({resource, version}) => JSON.stringify([resource, version]))).size, inputs.length);
        }
      }
      if (sourceReceipts) assert.deepEqual(observeSourceReceipts(), sourceReceipts);
      report.push({case: name, entry, runId, rows: saved.rows.length, contentCids: saved.rows.map(row => row.cid),
        coldPid: cold.pid, addedStarts: saved.starts, ...(sourceReceipts && {sourceReceipts})});
    }
  };
  const results = await Promise.allSettled([check('cli'), check('sdk')]);
  const failures = results.flatMap((result, index) => result.status === 'rejected'
    ? [new Error(`Project listing UNION content ${index === 0 ? 'CLI' : 'SDK'}`, {cause: result.reason})] : []);
  if (failures.length) throw new AggregateError(failures, 'Project listing UNION content failed');
}

async function checkInitialFragmentWorkRefusal() {
  await checkInitialInputRefusal('fragment-work', {sourceFreeMaxWork: 1},
    {code: 'ClientProgramRuntimeFragmentWorkLimit', classification: 'operation_failed'});
  await checkInitialInputRefusal('values-rows', {valuesMaxRows: 1},
    {code: 'ClientProgramUnsupported', classification: 'implementation_limit'});
}

async function checkInitialInputRefusal(kind: string,
  capacity: Pick<Parameters<typeof writeFiniteValuesOperatorFixture>[0], 'sourceFreeMaxWork' | 'valuesMaxRows'>,
  problem: {code: string; classification: string}) {
  const directory = join(scratch.path, `initial-${kind}-refusal`);
  const source = await writeFiniteValuesOperatorFixture({artifactDirectory: platformPackage, artifact,
    directory, resultName: 'answer', ...capacity});
  const env = {...process.env, HOME: join(directory, 'home'),
    ACTQL_NATIVE_LOCAL_RUNTIME: await nativeLocalAdoptionRuntimeForTest(platformPackage)};
  const cliCall = (label: string, args: string[], status = 0) =>
    child([cli, '--mode', 'local', '--config-root', source, '--config-file', 'config.json',
      '--input-root', directory, ...args], directory, env, `${kind}-cli-${label}`, status);
  const sdkCall = (action: string, ref: string) =>
    child(['--input-type=module', '-e', sdkOperation, directory, action, program, '', ref, '', '',
      JSON.stringify(problem)], consumer, env, `${kind}-sdk-${action}`);
  const program = join(directory, 'program.json');
  const cliRef = join(directory, 'cli-ref.json');
  const sdkRef = join(directory, 'sdk-ref.json');
  await writeFile(program, valuesDeriveDocument, {flag: 'wx'});
  cliCall('adopt', ['adopt', '--json']);
  const nonce = `original-${kind}-limit`;
  const issued = cliCall('reference', ['new-submission', '--request-id', nonce]);
  await writeFile(cliRef, issued.stdout, {flag: 'wx'});
  const submissionArgs = ['run', '--format', 'aql-json', '--json', '--program-file',
    basename(program), '--submission-ref-file', basename(cliRef), '--request-id', nonce,
    '--operation-attempt-id', nonce];
  const refused = cliCall('submit', submissionArgs, 1);
  assert.equal(refused.stdout, '');
  const diagnostic = JSON.parse(refused.stderr);
  assert.equal(diagnostic.code, problem.code);
  if (problem.code === 'ClientProgramUnsupported') {
    assert.equal(diagnostic.message, 'The original input could not be prepared with the installed implementation limits.');
  }
  const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
  const databasePath = join(directory, stateDirectory, journalDatabaseFile);
  const database = new DatabaseSync(databasePath, {readOnly: true});
  let originalCliRequestId: string;
  try {
    const originals = database.prepare(`SELECT namespace, record_key, revision, body FROM actql_records
      WHERE namespace IN ('client_submitted_intents', 'client_submission_preparing_attempt')
      ORDER BY namespace, record_key`);
    const retained = originals.all();
    const submitted = retained.find(row => row.namespace === 'client_submitted_intents');
    assert.equal(retained.length, 2);
    assert.ok(typeof submitted?.record_key === 'string');
    assert.equal(submitted.revision, 0);
    originalCliRequestId = submitted.record_key;

    const replayed = cliCall('replay', submissionArgs, 1);
    assert.notEqual(replayed.pid, refused.pid);
    assert.equal(replayed.stdout, '');
    assert.deepEqual(JSON.parse(replayed.stderr), diagnostic);
    assert.deepEqual(originals.all(), retained);
  } finally { database.close(); }
  const submitted = sdkCall('submit-initial-refusal', sdkRef);
  const original = JSON.parse(submitted.stdout);

  await rename(program, program + '.withheld');
  for (const [path, first] of [[cliRef, refused], [sdkRef, submitted]] as const) {
    const native = cliCall('lookup', ['lookup-submission', '--submission-ref-file', basename(path)]);
    const sdk = sdkCall('lookup-refusal', path);
    const nativeSaved = JSON.parse(native.stdout);
    const sdkSaved = JSON.parse(sdk.stdout);
    assert.match(nativeSaved.requestId, /^sha256:[a-f0-9]{64}$/u);
    assert.notEqual(nativeSaved.requestId, nativeSaved.submissionRef.nonce);
    const byRequest = cliCall('lookup-request', ['lookup-request', '--request-id', nativeSaved.requestId]);
    assert.equal(new Set([first.pid, sdk.pid, native.pid, byRequest.pid]).size, 4);
    assert.deepEqual(JSON.parse(byRequest.stdout), nativeSaved);
    assert.equal(nativeSaved.phase, 'not_accepted');
    assert.equal(sdkSaved.kind, 'not_accepted');
    assert.deepEqual(sdkSaved.submissionRef, JSON.parse(await readFile(path, 'utf8')));
    assert.deepEqual(nativeSaved.submissionRef, sdkSaved.submissionRef);
    assert.equal(nativeSaved.intentCid, sdkSaved.intentCid);
    assert.deepEqual(nativeSaved.problem, problem);
    assert.deepEqual(sdkSaved.problem, problem);
    assert.equal(sdkSaved.admission, undefined);
    if (path === sdkRef) assert.deepEqual(sdkSaved, original);
    else {
      assert.equal(nativeSaved.requestId, originalCliRequestId);
      assert.equal(nativeSaved.revision, '0');
    }
  }
  const reopened = new DatabaseSync(databasePath, {readOnly: true});
  try {
    assert.equal(reopened.prepare(`SELECT COUNT(*) AS count FROM actql_records
      WHERE namespace IN ('client_runs', 'client_run_execution_decisions', 'public_index')`).get()?.count, 0);
  } finally { reopened.close(); }
}

const localProjectCsvExtent = String.raw`
import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {connect} from '@actql/node';

const [directory, program, expectedFile, action, handoff, projectRoot, checkRunnable] = process.argv.slice(1);
const expected = JSON.parse(await readFile(expectedFile, 'utf8'));
const small = action === 'small';
const recover = small || action === 'recover';
if (projectRoot) process.chdir(projectRoot);
let starts = 0;
const open = async () => connect({mode: 'local', durability: 'durable',
  ...(projectRoot ? {project: JSON.parse(await readFile('actql.config.json', 'utf8'))} : {}),
  installation: {directory,
    resolveSourceSecret() { throw new Error('A Project Local File cannot resolve a provider credential'); },
    authorization: {observe(event) {if (event === 'physical_start_reserved') starts++;}}},
});
const client = await open();
async function terminal(run, refused, resultLimit = false, sourceUnavailable = false) {
  const state = await run.wait();
  assert.equal(state.status, refused ? 'failed' : 'succeeded', JSON.stringify(state));
  assert.equal(state.control?.physical_stop, 'confirmed');
  assert.equal(state.result_available, !refused);
  if (sourceUnavailable) {
    assert.equal(state.terminal_error?.code, 'ACTQL_E_SOURCE_READ_UNAVAILABLE');
    assert.equal(state.result_availability.main.reason, 'not_published');
  } else if (refused) {
    assert.equal(state.terminal_error?.code, 'ACTQL_E_EXECUTION_LIMIT');
    assert.match(state.terminal_error?.message, resultLimit
      ? /^Result publication exceeded its byte limit of 65536; requested [0-9]+ with [0-9]+ available[.]$/u
      : /execution_bytes/u);
    assert.equal(state.result_availability.main.reason, 'not_published');
  } else {
    assert.deepEqual(await run.result('main').all(), expected);
  }
  return state;
}
async function next(host, requestId) {
  const query = await host.sql('SELECT 42 AS n', undefined, {requestId});
  assert.deepEqual(await query.execution.result('main').all(), [{n: 42}]);
}
try {
  if (action === 'content') {
    const {submissionRef, runId, cid, size} = JSON.parse(await readFile(handoff, 'utf8'));
    const lookup = await client.lookupSubmission(submissionRef);
    assert.equal(lookup.kind, 'ready');
    const run = await client.attach(lookup.admission.ref);
    assert.equal((await run.wait()).run_id, runId);
    const rows = await run.result('main').all();
    assert.equal(rows.length, 1);
    const {path, media_type, content} = rows[0];
    assert.deepEqual([path, media_type, content.$actql_ref], ['README.md', 'text/markdown', 'content']);
    assert.deepEqual([content.metadata.media_type, content.metadata.size_bytes, content.metadata.content_cid],
      [media_type, size, cid]);
    assert.equal(starts, 0);
  } else if (action === 'explain-source') {
    const sql = await readFile(program, 'utf8');
    const explanation = await client.explain(sql, {format: 'sql'});
    assert.equal(starts, 0);
    console.log(JSON.stringify(explanation));
  } else if (action === 'cold') {
    const originals = JSON.parse(await readFile(handoff, 'utf8'));
    for (const original of originals) {
      const lookup = await client.lookupSubmission(original.submissionRef);
      assert.equal(lookup.kind, 'ready');
      assert.deepEqual(lookup.admission.ref, original.ref);
      const run = await client.attach(original.ref);
      assert.deepEqual(run.ref, original.ref);
      const state = await terminal(run, original.refused, !!original.terminalError, original.sourceUnavailable);
      assert.equal(state.run_id, original.runId);
      if (original.terminalError) assert.deepEqual(state.terminal_error, original.terminalError);
    }
    assert.equal(starts, 0);
    console.log(JSON.stringify({reopened: originals.length, rows: expected.length, addedStarts: starts}));
  } else {
    const sql = await readFile(program, 'utf8');
    const format = program.endsWith('.json') ? 'json' : 'sql';
    const checked = format === 'json'
      ? await client.check(JSON.parse(sql), {kind: 'program', scope: 'bound_input'})
      : await client.check(sql, {kind: 'text', format, scope: 'bound_input'});
    assert.equal(checked.report?.verdict, 'verified', JSON.stringify(checked));
    if (checkRunnable) assert.equal(checked.report?.runnable?.verdict, 'yes', JSON.stringify(checked));
    const submissionRef = client.newSubmission();
    const named = action === 'recover';
    const requestId = 'sdk-csv-input';
    const run = await client.run(sql, {format, ...(named ? {requestId} : {submissionRef})});
    const resultLimit = action === 'result-limit';
    const sourceUnavailable = action === 'source-unavailable';
    const refused = small || resultLimit || sourceUnavailable;
    const state = await terminal(run, refused, resultLimit, sourceUnavailable);
    const runId = state.run_id;
    const terminalError = resultLimit || sourceUnavailable ? state.terminal_error : undefined;
    if (recover) {
      const before = starts;
      const lookup = named ? await client.lookupRequest(requestId) : await client.lookupSubmission(submissionRef);
      assert.equal(lookup.kind, named ? 'found' : 'ready');
      const ref = named ? lookup.ref : lookup.admission.ref;
      assert.deepEqual(ref, run.ref);
      const saved = await (await client.attach(ref)).status();
      assert.equal(saved.run_id, runId);
      assert.equal(saved.status, refused ? 'failed' : 'succeeded');
      assert.equal(saved.control.physical_stop, 'confirmed');
      assert.deepEqual(saved.terminal_error, (await run.status()).terminal_error);
      assert.equal(starts, before);
      await next(client, 'csv-next');
    }
    const original = {ref: run.ref, submissionRef, runId, refused, terminalError,
      ...(sourceUnavailable ? {sourceUnavailable} : {})};
    if (!named) await writeFile(handoff, JSON.stringify(resultLimit ? [original] : original), {flag: 'wx'});
  }
} finally {await client.close();}
if (recover) {
  const reopened = await open();
  try {await next(reopened, 'csv-reopen');} finally {await reopened.close();}
}
`;

type ProjectCsvLayout = Parameters<typeof projectCsvBindingInputs>[0];
const projectCsvJoinRows = [
  {oid: 'O1', pid: 'P1', name: 'One', amount: '100'},
  {oid: 'O1', pid: 'P2', name: 'One', amount: '200'},
  {oid: 'O2', pid: 'P3', name: 'Two', amount: '300'},
  {oid: 'O3', pid: 'P4', name: null, amount: '9007199254740993'},
  {oid: 'O4', pid: null, name: null, amount: null},
] as const;

async function checkInstalledLeftJoins() {
  const cases = [
    ['literal-left', "SELECT a.id,b.amount FROM (SELECT 'a' AS id) a " +
      "LEFT JOIN (SELECT 'a' AS id,100 AS amount) b ON a.id=b.id", [{id: 'a', amount: 100}]],
    ['empty-side', "SELECT a.id,b.amount FROM (SELECT 'a' AS id) a " +
      "LEFT JOIN (SELECT 'a' AS id,100 AS amount WHERE 1=0) b ON a.id=b.id", [{id: 'a', amount: null}]],
    ['unicode', "SELECT a.id,b.amount FROM (SELECT '桃😀' AS id) a " +
      "LEFT JOIN (SELECT '桃😀' AS id,100 AS amount) b ON a.id=b.id", [{id: '桃😀', amount: 100}]],
    ['compound-left', "SELECT a.id,b.amount FROM (SELECT 'a' AS id,1 AS k) a " +
      "LEFT JOIN (SELECT 'a' AS id,1 AS k,100 AS amount) b ON a.id=b.id AND a.k=b.k", [{id: 'a', amount: 100}]],
  ] as const;
  for (const [name, sql, expected] of cases) {
    await checkInstalledProjectQuery(name, sql, expected, {});
  }
  await checkInstalledProjectQuery(
    'csv-left-left', 'SELECT o.id AS oid,p.id AS pid,c.name,p.amount FROM local.orders o ' +
    'LEFT JOIN local.payments p ON o.customer_id=p.customer_id AND o.region=p.region ' +
    'LEFT JOIN local.customers c ON o.customer_id=c.id ORDER BY oid,pid',
    projectCsvJoinRows, {local: ['orders', 'payments', 'customers']},
  );
}

async function checkProjectCsvBindings() {
  const layouts: Readonly<Record<string, ProjectCsvLayout>> = {
    'two-single': {local: ['orders', 'payments']},
    'two-split': {local: ['orders'], billing: ['payments']},
    'three-single': {local: ['orders', 'payments', 'customers']},
    'three-two-connections': {local: ['orders', 'payments'], accounts: ['customers']},
    'three-split': {local: ['orders'], billing: ['payments'], accounts: ['customers']},
    'four-single': {local: ['orders', 'payments', 'customers', 'order_tags']},
    'four-split': {local: ['orders', 'order_tags'], billing: ['payments'], accounts: ['customers']},
  };
  const failures: unknown[] = [];
  for (const [name, layout] of Object.entries(layouts)) {
    function table(name: ProjectCsvLayout[string][number]) {
      const connection = Object.entries(layout).find(([, members]) => members.includes(name))?.[0];
      return connection === undefined ? undefined : connection + '.' + name;
    }
    const customers = table('customers');
    const tags = table('order_tags');
    const sql = 'SELECT o.id AS oid,p.id AS pid,' + (customers ? 'c.name,' : '') +
      (tags ? 't.label AS tag,' : '') + 'p.amount FROM local.orders o ' +
      'LEFT JOIN ' + table('payments') + ' p ON o.customer_id=p.customer_id AND o.region=p.region ' +
      (customers ? 'LEFT JOIN ' + customers + ' c ON o.customer_id=c.id ' : '') +
      (tags ? 'LEFT JOIN ' + tags + ' t ON o.id=t.order_id ' : '') + 'ORDER BY oid,pid';
    const expected = projectCsvJoinRows.map(({oid, pid, name, amount}) => ({
      oid, pid, ...(customers ? {name} : {}), ...(tags ? {tag: oid === 'O2' ? 'priority' : null} : {}), amount,
    }));
    const queries = [
      ['select', 'SELECT id FROM local.orders ORDER BY id', ['O1', 'O2', 'O3', 'O4'].map(id => ({id}))],
      ['join', sql, expected],
    ] as const;
    for (const [operation, sql, rows] of queries) {
      const label = 'csv-' + name + '-' + operation;
      try {
        await checkInstalledProjectQuery(label, sql, rows, layout, true);
      } catch (error) {
        failures.push(new Error(label, {cause: error}));
      }
    }
  }
  if (failures.length > 0) throw new AggregateError(failures, 'Installed Project CSV binding checks failed');
}

async function checkProjectCsvSets() {
  const reference = join(scratch.path, 'csv-set-duckdb');
  const available = ['orders', 'payments', 'customers'] as const;
  const {files} = projectCsvBindingInputs({local: available});
  await mkdir(reference);
  await Promise.all(Object.entries(files).map(([file, body]) => writeFile(join(reference, file), body)));
  const instance = await DuckDBInstance.create(':memory:');
  const failures: Error[] = [];
  try {
    const duckdb = await instance.connect();
    try {
      await duckdb.run('CREATE SCHEMA local');
      for (const table of available) {
        const path = join(reference, table + '.csv').replaceAll("'", "''");
        await duckdb.run(`CREATE VIEW local.${table} AS SELECT * FROM read_csv('${path}', all_varchar = true)`);
      }
      const left = 'SELECT customer_id AS member, region AS label FROM local.orders';
      const right = 'SELECT customer_id AS member, region AS label FROM local.payments';
      const third = "SELECT id AS member, 'east' AS label FROM local.customers";
      const pair = ['orders', 'payments'] as const;
      for (const [name, operator] of [
        ['union-all', 'UNION ALL'], ['union-distinct', 'UNION DISTINCT'],
        ['intersect', 'INTERSECT DISTINCT'], ['except', 'EXCEPT DISTINCT'],
      ]) {
        const set = `${left} ${operator} ${right}`;
        const cases = [
          ['two', set, pair],
          ['three', `${set} ${operator} ${third}`, available],
          ['repeated', `${set} ${operator} ${left}`, pair],
          ['filtered', `${left} WHERE region = 'west' ${operator} ${right}`, pair],
          ['projection', `SELECT customer_id AS member FROM local.orders ${operator}
            SELECT customer_id AS member FROM local.payments`, pair],
          ['cte', `WITH combined AS (${set}) SELECT member, label FROM combined`, pair],
        ] as const;
        for (const [shape, query, tables] of cases) {
          const label = `csv-set-${name}-${shape}`;
          const sql = query + (shape === 'projection' ? ' ORDER BY member' : ' ORDER BY member, label');
          try {
            const expected = (await duckdb.runAndReadAll(sql)).getRowObjects();
            await checkInstalledProjectQuery(label, sql, expected, {local: tables}, true,
              tables.map(table => `connector://local/${table}#records`));
          } catch (cause) {
            failures.push(new Error(label, {cause}));
          }
        }
      }
    } finally { duckdb.closeSync(); }
  } finally { instance.closeSync(); }
  if (failures.length) throw new AggregateError(failures, 'Installed Project CSV set operations');
}

async function checkProjectCheckEnvironment() {
  const project = join(scratch.path, 'project-check-environment');
  const directory = join(project, '.actql');
  const env = {...process.env, HOME: join(scratch.path, 'project-check-environment-home'),
    ACTQL_NATIVE_LOCAL_RUNTIME: await nativeLocalAdoptionRuntimeForTest(platformPackage)};
  child([cli, 'init', '--template', 'source-free', project], scratch.path, env, 'project-check-environment-init');
  const seeds = `WITH amounts AS (
    SELECT 1 AS id, 'a' AS grp, CAST(1.25 AS DOUBLE) AS amount
    UNION ALL SELECT 2, 'a', CAST(2.5 AS DOUBLE)
    UNION ALL SELECT 3, 'b', CAST(-0.25 AS DOUBLE)
    UNION ALL SELECT 4, 'b', CAST(1 AS DOUBLE)
  ) `;
  const cases = [
    {name: 'double-sum', sql: seeds + 'SELECT SUM(amount) AS total FROM amounts', rows: [{total: 4.5}]},
    {name: 'double-avg', sql: seeds + 'SELECT AVG(amount) AS mean FROM amounts', rows: [{mean: 1.125}]},
    {name: 'double-sum-over', sql: seeds +
      'SELECT id, SUM(amount) OVER(PARTITION BY grp) AS total FROM amounts ORDER BY id',
    rows: [{id: 1, total: 3.75}, {id: 2, total: 3.75}, {id: 3, total: 0.75}, {id: 4, total: 0.75}]},
    {name: 'time-format', sql:
      "SELECT FORMAT_TIMESTAMP('yyyy/MM/dd HH:mm:ss.SSS', TIMESTAMP '2026-01-02 03:04:05.123456+00') AS t",
    rows: [{t: '2026/01/02 03:04:05.123'}]},
    {name: 'regexp-contains', sql: "SELECT REGEXP_CONTAINS('abc', 'b') AS result", rows: [{result: true}]},
  ];
  const fileCase = {name: 'csv-double-sum',
    sql: 'SELECT SUM(CAST(amount AS DOUBLE)) AS total FROM local.payments', rows: [{total: 30}]};
  const digest = (body: string | Buffer) => createHash('sha256').update(body).digest('hex');
  const failures: Error[] = [];
  for (const test of [...cases, fileCase]) {
    await writeFile(join(project, test.name + '.sql'), test.sql, {flag: 'wx'});
    await writeFile(join(project, test.name + '.json'), JSON.stringify(test.rows), {flag: 'wx'});
  }
  for (const phase of ['before', 'after'] as const) {
    if (phase === 'after') {
      const {connectors} = projectCsvBindingInputs({local: ['payments']});
      const local = connectors.connections.local!;
      const payments = local.tables.payments!;
      const bindings = {...connectors, connections: {local: {...local, tables: {
        payments: {...payments, columns: {...payments.columns, amount: 'string'}},
      }}}};
      await mkdir(join(project, 'data'), {recursive: true});
      await writeFile(join(project, 'data', 'payments.csv'), 'id,customer_id,region,amount\nP1,C1,east,10\nP2,C2,west,20\n');
      await writeFile(join(project, 'connectors.json'), canonicalText(bindings));
      child([cli, 'adopt', '--json'], project, env, 'project-check-environment-adopt');
    }
    for (const test of phase === 'before' ? cases : [...cases, fileCase]) {
      const program = join(project, test.name + '.sql');
      const expected = join(project, test.name + '.json');
      const sourceSha256 = digest(await readFile(program));
      assert.equal(sourceSha256, digest(test.sql));
      for (const entry of ['cli', 'sdk'] as const) {
        const label = `project-check-environment-${phase}-${entry}-${test.name}`;
        try {
          if (entry === 'cli') {
            const args = ['--format', 'sql', '--program-file', basename(program), '--json'];
            const checked = JSON.parse(child([cli, 'check', ...args], project, env, label + '-check').stdout);
            assert.equal(checked.report?.verdict, 'verified', JSON.stringify(checked));
            assert.equal(checked.report?.runnable?.verdict, 'yes', JSON.stringify(checked));
            const run = JSON.parse(child([cli, 'run', ...args], project, env, label + '-run').stdout);
            assert.equal(run.status, 'succeeded', JSON.stringify(run));
            assert.equal(run.control?.physical_stop, 'confirmed');
            const result = child([cli, 'result', run.run_id, '--result', 'main', '--format', 'jsonl'],
              project, env, label + '-result');
            assert.deepEqual(result.stdout.trim().split('\n').map(line => JSON.parse(line)), test.rows);
          } else {
            child(['--input-type=module', '-e', localProjectCsvExtent, directory, program, expected,
              'submit', join(project, label + '.json'), '', 'yes'], consumer, env, label);
          }
          report.push({case: label, sourceSha256, rows: test.rows, physicalStop: 'confirmed'});
        } catch (cause) {
          failures.push(new Error(label, {cause}));
        }
      }
    }
  }
  if (failures.length) throw new AggregateError(failures, 'Project registration preserves the installed checker');
}

async function checkProjectBoundedSqlOperators(mode: 'full' | 'window-group-startup') {
  const layout = {local: ['orders', 'payments']} as const;
  const base = projectCsvBindingInputs(layout);
  const sourceRefs = layout.local.map(table => `connector://local/${table}#records`);
  const failures: Error[] = [];
  const orderedJoin = ' ORDER BY order_id NULLS LAST, payment_id NULLS LAST';
  const fullJoin = 'SELECT l.id AS order_id, r.id AS payment_id FROM local.orders AS l ' +
    'FULL JOIN local.payments AS r ON l.customer_id = r.customer_id' + orderedJoin;
  const window = 'SELECT id, ROW_NUMBER() OVER(ORDER BY id) AS row_no, ' +
    'LAG(amount, 1, CAST(0 AS INT64)) OVER(ORDER BY id) AS prev_amount, ' +
    'LEAD(amount, 1, CAST(0 AS INT64)) OVER(ORDER BY id) AS next_amount, ' +
    'FIRST_VALUE(amount) OVER(ORDER BY id ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING) AS first_amount, ' +
    'LAST_VALUE(amount) OVER(ORDER BY id ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING) AS last_amount ' +
    'FROM local.payments ORDER BY id';
  const windowReference = window.replaceAll('AS INT64', 'AS BIGINT')
    .replace('ROW_NUMBER() OVER(ORDER BY id) AS row_no',
      'CAST(ROW_NUMBER() OVER(ORDER BY id) AS DOUBLE) AS row_no');
  const id = (prefix: string, index: number) => prefix + String(index).padStart(4, '0');
  for (const rows of mode === 'full' ? [1, 5, 1000] : [1000]) {
    const directory = join(scratch.path, `bounded-sql-reference-${rows}`);
    await mkdir(directory);
    const payments = Array.from({length: rows}, (_, index) => {
      const entry = index + 1;
      const amount = entry === 1 ? '9007199254740993' : String(entry * 3);
      return [id('P', entry), `${entry}.25`, entry % 2 === 1 ? 'east' : 'west', amount].join(',');
    });
    const orderKeys = rows === 1 ? [1] : rows === 5 ? [2, 4, 6] : [2, 4, 6, 8];
    const orders = orderKeys.map(entry => [id('O', entry), `${entry}.25`, 'east'].join(','));
    const files = {
      'orders.csv': 'id,customer_id,region\n' + orders.join('\n') + '\n',
      'payments.csv': 'id,customer_id,region,amount\n' + payments.join('\n') + '\n',
    };
    await Promise.all(Object.entries(files).map(([file, body]) => writeFile(join(directory, file), body)));
    const db = await DuckDBInstance.create(':memory:');
    try {
      const reference = await db.connect();
      try {
        await reference.run('CREATE SCHEMA local');
        const csv = (table: string) => `read_csv('${join(directory, table + '.csv').replaceAll("'", "''")}', all_varchar = true)`;
        await reference.run(`CREATE VIEW local.orders AS SELECT * FROM ${csv('orders')}`);
        await reference.run('CREATE VIEW local.payments AS SELECT id, customer_id, region, ' +
          `CAST(amount AS BIGINT) AS amount FROM ${csv('payments')}`);
        const cases = [
          {name: 'full-join', sql: fullJoin, reference: fullJoin, sources: sourceRefs, layout, inputs: {...base, files}},
          {name: 'window-values', sql: window, reference: windowReference,
            sources: [sourceRefs[1]!], layout: {local: ['payments']} as const,
            inputs: {...projectCsvBindingInputs({local: ['payments']}), files: {'payments.csv': files['payments.csv']}}},
        ];
        if (rows === 5) {
          const nullKeys = 'SELECT l.id AS order_id, r.id AS payment_id FROM ' +
            "(SELECT id, NULLIF(customer_id, '2.25') AS join_key FROM local.orders) AS l FULL JOIN " +
            "(SELECT id, NULLIF(customer_id, '2.25') AS join_key FROM local.payments) AS r " +
            'ON l.join_key = r.join_key' + orderedJoin;
          const emptyRight = fullJoin.replace('local.payments AS r',
            '(SELECT id, customer_id FROM local.payments WHERE FALSE) AS r');
          const emptyLeft = fullJoin.replace('local.orders AS l',
            '(SELECT id, customer_id FROM local.orders WHERE FALSE) AS l');
          for (const [name, sql] of [['full-join-nulls', nullKeys], ['full-join-empty-left', emptyLeft],
            ['full-join-empty-right', emptyRight]] as const) {
            cases.push({...cases[0]!, name, sql, reference: sql});
          }
        }
        const paymentsOnly = cases[1]!;
        for (const aggregate of ['SUM', 'COUNT', 'MIN', 'MAX'] as const) {
          const axis = (region: string) =>
            `${aggregate}(amount) FILTER (WHERE region = '${region}')`;
          const sample = (region: string) => aggregate === 'COUNT'
            ? `CAST(${axis(region)} AS DOUBLE) AS ${region}` : `${axis(region)} AS ${region}`;
          cases.push({...paymentsOnly, name: 'pivot-' + aggregate.toLowerCase(),
            sql: 'WITH input AS (SELECT amount, region FROM local.payments) SELECT east, west ' +
              `FROM input PIVOT(${aggregate}(amount) FOR region IN ('east' AS east, 'west' AS west))`,
            reference: `SELECT ${sample('east')}, ${sample('west')} FROM local.payments`});
        }
        if (rows === 1000) {
          const decimal = 'WITH balances AS (SELECT id, region, CAST(customer_id AS DECIMAL(38,2)) AS balance ' +
            'FROM local.payments) ';
          const running = 'SUM(balance) OVER(ORDER BY id ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)';
          const regional = 'SUM(balance) OVER(PARTITION BY region ORDER BY id ' +
            'ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING)';
          const ordered = ' FROM balances ORDER BY id';
          cases.push({
            ...paymentsOnly, name: 'decimal-window-two-sums',
            sql: decimal + `SELECT id, ${running} AS running, ${regional} AS regional` + ordered,
            reference: decimal + `SELECT id, CAST(${running} AS VARCHAR) AS running, ` +
              `CAST(${regional} AS VARCHAR) AS regional` + ordered,
          });
        }
        if (rows === 5) {
          const decimal = 'WITH amounts AS (SELECT region, CAST(customer_id AS DECIMAL(18,2)) AS amount ' +
            'FROM local.payments) ';
          const orderedString = "STRING_AGG(region, ',' ORDER BY id)";
          const aggregates = [
            ['sum-decimal', decimal + 'SELECT SUM(amount) AS total FROM amounts',
              decimal + 'SELECT CAST(SUM(amount) AS VARCHAR) AS total FROM amounts'],
            ['group-by-decimal', decimal + 'SELECT amount, COUNT(*) AS n FROM amounts GROUP BY amount ORDER BY amount',
              decimal + 'SELECT CAST(amount AS VARCHAR) AS amount, CAST(COUNT(*) AS DOUBLE) AS n ' +
                'FROM amounts GROUP BY amounts.amount ORDER BY amounts.amount'],
            ['group-sum-decimal', decimal + 'SELECT region, SUM(amount) AS total FROM amounts GROUP BY region ORDER BY region',
              decimal + 'SELECT region, CAST(SUM(amount) AS VARCHAR) AS total FROM amounts GROUP BY region ORDER BY region'],
            ['string-aggregate-count', `SELECT ${orderedString} AS combined, COUNT(*) AS n FROM local.payments`,
              `SELECT ${orderedString} AS combined, CAST(COUNT(*) AS DOUBLE) AS n FROM local.payments`],
          ] as const;
          for (const [name, sql, reference] of aggregates) cases.push({...paymentsOnly, name, sql, reference});
          const byRegionAndBand = "WITH amounts AS (SELECT id, region, " +
            "CASE WHEN amount > 12 THEN 'priority' ELSE 'standard' END AS band, " +
            'CAST(customer_id AS DECIMAL(18,2)) AS amount FROM local.payments) ';
          const groups = 'FROM amounts GROUP BY region, band ORDER BY region, band';
          cases.push({
            ...paymentsOnly, name: 'group-two-keys-decimal-sum-string-agg-count',
            sql: byRegionAndBand + 'SELECT region, band, SUM(amount) AS total, ' +
              `${orderedString} AS combined, COUNT(*) AS n ${groups}`,
            reference: byRegionAndBand + 'SELECT region, band, CAST(SUM(amount) AS VARCHAR) AS total, ' +
              `${orderedString} AS combined, CAST(COUNT(*) AS DOUBLE) AS n ${groups}`,
          });
          const expressions = [
            ['case-zero', "CASE WHEN region = 'east' THEN amount ELSE CAST(0 AS INT64) END"],
            ['case-null', "CASE WHEN region = 'east' THEN amount ELSE NULL END"],
            ['if', "IF(region = 'east', amount, NULL)"],
            ['coalesce', 'COALESCE(amount, CAST(0 AS INT64))'],
            ['cast', 'CAST(amount AS INT64)'],
          ] as const;
          for (const [name, expression] of expressions) {
            const sql = `SELECT SUM(${expression}) AS total FROM local.payments`;
            cases.push({...paymentsOnly, name: 'sum-int64-' + name, sql, reference: sql.replaceAll('AS INT64', 'AS BIGINT')});
          }
        }
        const startupWindow = 'SELECT id, ROW_NUMBER() OVER(ORDER BY id) AS row_no FROM local.payments ORDER BY id';
        const startupGroupSum = 'SELECT id, SUM(amount) AS total FROM local.payments GROUP BY id ORDER BY id';
        const startupGroupCount = 'SELECT id, COUNT(*) AS n FROM local.payments GROUP BY id ORDER BY id';
        const selectedCases = mode === 'full' ? cases : [
          {...paymentsOnly, name: 'row-number', sql: startupWindow, reference: startupWindow.replace(
            'ROW_NUMBER() OVER(ORDER BY id)', 'CAST(ROW_NUMBER() OVER(ORDER BY id) AS DOUBLE)')},
          {...paymentsOnly, name: 'group-by-id-sum-int64', sql: startupGroupSum, reference: startupGroupSum},
          {...paymentsOnly, name: 'group-by-id', sql: startupGroupCount,
            reference: startupGroupCount.replace('COUNT(*)', 'CAST(COUNT(*) AS DOUBLE)')},
        ];
        for (const {name, sql, reference: contrast, sources, layout: chosen, inputs} of selectedCases) {
          try {
            const result = (await reference.runAndReadAll(contrast)).getRowObjects();
            const expected = JSON.parse(JSON.stringify(result, (_, value) =>
              typeof value === 'bigint' ? value.toString() : value)) as object[];
            await checkInstalledProjectQuery(`${name}-${rows}`, sql, expected, chosen, true, sources, inputs);
          } catch (cause) {
            const failure = new Error(`${name} (${rows} input rows)`, {cause});
            if (mode === 'window-group-startup') throw failure;
            failures.push(failure);
          }
        }
      } finally { reference.closeSync(); }
    } finally { db.closeSync(); }
  }
  if (failures.length) throw new AggregateError(failures, 'Installed bounded SQL operators');
}

async function checkInstalledProjectQuery(
  name: string, sql: string, expected: readonly object[], layout: ProjectCsvLayout, checkCli = false,
  expectedSources?: readonly string[],
  inputs: {files: Record<string, string>; connectors: unknown} = projectCsvBindingInputs(layout),
  unavailableSource?: string,
) {
  const {files, connectors} = inputs;
  const project = join(scratch.path, name);
  const directory = join(project, '.actql');
  const home = join(project, 'home');
  const data = join(project, 'data');
  const program = join(project, 'query.sql');
  const expectedFile = join(project, 'expected.json');
  const handoff = join(project, 'sdk.json');
  await mkdir(home, {recursive: true, mode: 0o700});
  await mkdir(data, {mode: 0o700});
  await Promise.all([
    writeFile(join(project, 'actql.config.json'), canonicalText({version: 'actql-config/0.1',
      connectors: './connectors.json', model_tasks: './model-tasks.json', state_dir: './.actql'})),
    writeFile(join(project, 'connectors.json'), canonicalText(connectors)),
    writeFile(join(project, 'model-tasks.json'), canonicalText({version: 'actql-model-tasks/0.1', tasks: {}, providers: {}})),
    ...Object.entries(files).map(([file, body]) => writeFile(join(data, file), body)),
    writeFile(program, sql),
    writeFile(expectedFile, JSON.stringify(expected)),
  ]);
  const env = {...process.env, HOME: home};
  const native = (...args: string[]) => child([cli, ...args], project, env, name + '-' + args[0]);
  const sdk = (action: string, file: string) => child(['--input-type=module', '-e', localProjectCsvExtent,
    directory, program, expectedFile, action, file], consumer, env, name + '-sdk-' + action);
  native('adopt');
  if (checkCli) {
    const checked = JSON.parse(native('check', '--format', 'sql', '--program-file', basename(program), '--json').stdout);
    assert.equal(checked.report?.verdict, 'verified', JSON.stringify(checked));
  }
  let explainedSources: ReturnType<typeof staticSourceChoices> | undefined;
  if (selection === '--static-source-explanation') {
    for (const file of Object.keys(files)) await rename(join(data, file), join(data, file + '.explain-held'));
    try {
      const cliExplanation = JSON.parse(native('explain', '--format', 'sql', '--program-file', basename(program),
        '--explanation-json').stdout);
      const sdkExplanation = JSON.parse(sdk('explain-source', handoff).stdout);
      const choices = staticSourceChoices(cliExplanation);
      assert.deepEqual(choices, staticSourceChoices(sdkExplanation));
      assert.deepEqual(choices.map(item => item.acquisition), ['whole', 'whole']);
      assert(choices.every(item => typeof item.reason === 'string'));
      assert.deepEqual(choices.map(item => item.view?.resource).sort(), ['orders', 'payments']);
      explainedSources = choices;
      for (const result of [cliExplanation, sdkExplanation]) assertUnobservedSourcePlan(result.plan);
      const journal = new DatabaseSync(join(directory, localSqliteFormat.storeLocation.stateDirectory,
        localSqliteFormat.storeLocation.journalDatabaseFile), {readOnly: true});
      try {
        assert.equal(journal.prepare(`SELECT 1 FROM actql_records
          WHERE namespace IN ('client_runs','client_run_execution_decisions') LIMIT 1`).get(), undefined);
      } finally {journal.close();}
      assert.deepEqual(countSourceCredentialJournalEntries(directory), {grants: 0, uses: 0, claims: 0});
    } finally {
      for (const file of Object.keys(files)) await rename(join(data, file + '.explain-held'), join(data, file));
    }
  }
  const issued = native('new-submission', '--request-id', name);
  const refArgs = ['--submission-ref-file', 'submission.json'];
  await writeFile(join(project, 'submission.json'), issued.stdout, {flag: 'wx'});
  if (unavailableSource !== undefined) {
    assert(Object.hasOwn(files, unavailableSource));
    await rename(join(data, unavailableSource), join(data, unavailableSource + '.withheld'));
  }
  const submitted = child([cli, 'run', '--format', 'sql', '--program-file', basename(program),
    '--json', ...refArgs, '--operation-attempt-id', name], project, env, name + '-run',
    unavailableSource === undefined ? 0 : 1);
  const run: RunState = JSON.parse(submitted.stdout);
  assert.equal(run.status, unavailableSource === undefined ? 'succeeded' : 'failed', JSON.stringify(run));
  assert.equal(run.control?.physical_stop, 'confirmed');
  if (unavailableSource !== undefined) {
    assert.match(submitted.stderr, /LocalOriginalSourceWorkUnavailable:source-(filesystem|unavailable)/u);
    assert.equal(run.terminal_error?.code, 'ACTQL_E_SOURCE_READ_UNAVAILABLE');
    assert.equal(run.result_available, false);
    assert.equal(run.result_availability.main.reason, 'not_published');
  }
  const lookup = JSON.parse(native('lookup-submission', ...refArgs).stdout);
  assert.equal(lookup.phase, 'ready');
  const sdkSubmitted = sdk(unavailableSource === undefined ? 'submit' : 'source-unavailable', handoff);
  const originals = [
    {ref: lookup.ref as RunReference, submissionRef: JSON.parse(issued.stdout), runId: run.run_id,
      refused: unavailableSource !== undefined, terminalError: run.terminal_error,
      sourceUnavailable: unavailableSource !== undefined},
    JSON.parse(await readFile(handoff, 'utf8')),
  ];
  assert.notEqual(originals[0].runId, originals[1].runId);
  for (const file of Object.keys(files)) {
    if (file !== unavailableSource) await rename(join(data, file), join(data, file + '.withheld'));
  }
  const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
  const replay = join(project, 'replay.json');
  await writeFile(replay, JSON.stringify(originals), {flag: 'wx'});
  const database = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile), {readOnly: true});
  const sourceEvidence = () => originals.map(({ref}) =>
    readCommittedRunSourceEvidence(directory, ref.runDefinitionCid, Object.keys(files).map(file => join(data, file))));
  try {
    // Result delivery may be recorded, but it must leave the execution decisions intact.
    const decisions = database.prepare(`SELECT record_key, revision, body FROM actql_records
      WHERE namespace = 'client_run_execution_decisions' ORDER BY record_key`);
    const before = decisions.all();
    assert(before.length > 0, name);
    const acquisitions = expectedSources || explainedSources ? sourceEvidence() : undefined;
    if (explainedSources && acquisitions) {
      const contracts = explainedSources.map(value => value.view?.contract_cid).sort();
      for (const evidence of acquisitions) {
        assert.deepEqual(evidence.map(value => value.source_contract_cid).sort(), contracts);
        assert(evidence.every(value => value.completeness === 'complete'));
      }
    }
    if (expectedSources && acquisitions) {
      for (const evidence of acquisitions) {
        assert.deepEqual(evidence.map(value => value.source_ref).sort(), [...expectedSources].sort(),
          'Each Run acquires the exact Sources once');
      }
    }
    if (unavailableSource === undefined) {
      const output = native('result', run.run_id, '--result', 'main', '--format', 'jsonl');
      const jsonl = output.stdout.trim();
      assert.deepEqual(jsonl === '' ? [] : jsonl.split('\n').map(line => JSON.parse(line)), expected);
    } else {
      for (const {ref} of originals) assert.equal(
        publicationWiresForRun(database, 'actql-public-index-entry/0.1', ref.runDefinitionCid).length, 0,
      );
    }
    const cold = sdk('cold', replay);
    assert.notEqual(cold.pid, submitted.pid);
    assert.notEqual(cold.pid, sdkSubmitted.pid);
    assert.deepEqual(JSON.parse(cold.stdout), {reopened: 2, rows: expected.length, addedStarts: 0});
    assert.deepEqual(decisions.all(), before, name);
    if (acquisitions) assert.deepEqual(sourceEvidence(), acquisitions);
  } finally {
    database.close();
  }
  if (checkCli) {
    report.push({case: name, layout, runs: originals.map(({runId}) => runId),
      rows: expected.length, physicalStop: 'confirmed', coldAddedStarts: 0,
      ...(explainedSources ? {explainedSources} : {}),
      ...(expectedSources ? {sourcesPerRun: expectedSources.length} : {})});
  }
  return {directory, originals};
}

const localFilePredicateInputs = ['csv', 'declared-json', 'mock'] as const;
type LocalFilePredicateInput = typeof localFilePredicateInputs[number];

function orderedFileRows() {
  return Array.from({length: 4097}, (_, id) => ({key: 'same', id: String(id)}));
}

async function prepareLocalFilePredicateInput(kind: LocalFilePredicateInput, root: string,
  fixture?: 'publish' | 'refuse' | 'mixed-join') {
  if (kind === 'declared-json') {
    const source = await writeFiniteValuesOperatorFixture({
      artifactDirectory: platformPackage, artifact, directory: root,
      resultName: 'main',
    });
    const config = JSON.parse(await readFile(join(source, 'config.json'), 'utf8'));
    const account = JSON.parse(await readFile(join(source, 'account.json'), 'utf8'));
    const mixed = fixture === 'mixed-join';
    const items = fixture && !mixed ? orderedFileRows() : undefined;
    if (items) {
      const path = join(source, 'environment.json');
      const {evidence_bundle_cid: original, ...environment} = JSON.parse(await readFile(path, 'utf8'));
      assert.equal(config.native.check_environment.evidence_bundle_cid, original);
      const capacity = environment.host_policy_profile.capacity;
      assert.equal(capacity.max_artifact_rows, 1000);
      if (fixture === 'publish') {
        // Keep the original byte, node and Store ceilings for this row-only boundary.
        capacity.max_artifact_rows = items.length;
        const cid = nativeFixtureContractCid(environment);
        config.native.check_environment.evidence_bundle_cid = cid;
        await writeFile(path, canonicalText({...environment, evidence_bundle_cid: cid}));
      }
    }
    const text = {type: 'string', nullable: false};
    await writeDeclaredQuerySource({source, directory: root,
      local: config.native.local, account, connection: mixed ? 'local' : 'records',
      sources: items ? [
        {resource: 'items', alias: 'records.items', orderedIdentity: ['key', 'id'],
          schema: {key: text, id: {type: 'int64', nullable: false}},
          facts: {relation_keys: {candidate_keys: [['key', 'id']]}}, rows: items},
      ] : mixed ? [
        {resource: 'orders', alias: 'local.orders', identity: 'id',
          schema: {id: text, amount: {type: 'int64', nullable: false}, customer_id: text},
          facts: {relation_keys: {candidate_keys: [['id']]}},
          rows: [{id: 'o1', customer_id: 'a', amount: '101'}, {id: 'o2', customer_id: 'b', amount: '99'}]},
        {resource: 'customers', alias: 'local.customers', identity: 'id',
          schema: {id: text, name: text}, facts: {relation_keys: {candidate_keys: [['id']]}},
          rows: [{id: 'a', name: 'Ann'}, {id: 'b', name: 'Bob'}]},
      ] : [
        {resource: 'usage', alias: 'records.usage', identity: 'account_id',
          schema: {account_id: text, active_users: {type: 'int64', nullable: false}, trend: text},
          facts: {relation_keys: {candidate_keys: [['account_id']]}}, rows: predicateUsage},
        {resource: 'accounts', alias: 'records.accounts', identity: 'id',
          schema: {id: text, name: text}, facts: {relation_keys: {candidate_keys: [['id']]}}, rows: predicateAccounts},
      ],
    });
    account.entries.sort((a: {entry_id: string}, b: {entry_id: string}) => a.entry_id.localeCompare(b.entry_id));
    await writeFile(join(source, 'config.json'), canonicalText(config));
    await writeFile(join(source, 'account.json'), canonicalText(account));
    const readInstallation = JSON.parse(await readFile(join(source, 'read-installation.json'), 'utf8'));
    const {data_policy_cids: _, ...resultRead} = readInstallation.native.result_read;
    readInstallation.native.result_read = {...resultRead, accepted_run_policy: true, result_names: ['main']};
    await writeFile(join(source, 'read-installation.json'), canonicalText(readInstallation));
    return {state: root, nativeOptions: ['--mode', 'local', '--config-root', source, '--config-file', 'config.json',
      '--input-root', root],
      inputFiles: [join(root, 'query-source.json')]};
  }
  const state = join(root, '.actql');
  const configuration = join(root, 'actql.config.json');
  if (kind === 'mock') {
    return {state, nativeOptions: ['--mode', 'local', '--config', configuration, '--state-dir', state],
      inputFiles: [join(root, 'mock/data.json')]};
  }

  const data = join(root, 'data');
  await mkdir(data, {mode: 0o700});
  const usage = join(data, 'usage.csv');
  const accounts = join(data, 'accounts.csv');
  await Promise.all([
    writeFile(configuration, canonicalText({version: 'actql-config/0.1', connectors: './connectors.json',
      model_tasks: './model-tasks.json', state_dir: './.actql'})),
    writeFile(join(root, 'connectors.json'), canonicalText({version: 'actql-connectors/0.1', connections: {
      records: {connector: 'local', root: './data', tables: {
        usage: {path: 'usage.csv', columns: {account_id: 'string', active_users: 'int64', trend: 'string'}, key: ['account_id']},
        accounts: {path: 'accounts.csv', columns: {id: 'string', name: 'string'}, key: ['id']},
      }},
    }})),
    writeFile(join(root, 'model-tasks.json'), canonicalText({version: 'actql-model-tasks/0.1', tasks: {}, providers: {}})),
    writeFile(usage, 'account_id,active_users,trend\n' +
      predicateUsage.map(row => [row.account_id, row.active_users, row.trend].join(',')).join('\n') + '\n'),
    writeFile(accounts, 'id,name\n' + predicateAccounts.map(row => [row.id, row.name].join(',')).join('\n') + '\n'),
  ]);
  return {state, nativeOptions: ['--mode', 'local', '--config', configuration, '--state-dir', state],
    inputFiles: [usage, accounts]};
}

async function checkLocalFilePredicates(full = false) {
  const runtime = await nativeLocalAdoptionRuntimeForTest(platformPackage);
  assert(runtime);
  const failures: Error[] = [];
  for (const kind of localFilePredicateInputs) {
    const queries = kind === 'mock'
      ? localSourcePredicateCases('snowflake.usage_30d', 'salesforce.accounts')
      : localSourcePredicateCases('records.usage', 'records.accounts');
    const large = kind === 'declared-json' && !full
      ? ['SELECT id FROM records.items', 'SELECT id FROM records.items WHERE id >= 0'].flatMap((sql, index) => {
        const name = index === 0 ? 'ordered-key-whole' : 'ordered-key-query';
        const rows = orderedFileRows().map(({id}) => ({id}));
        return [{name, fixture: 'publish' as const, sql, rows},
          {name: name + '-over-limit', fixture: 'refuse' as const, sql, rows}];
      }) : [];
    // Keep the original filtered CTE and both matching customers. Dropping
    // the filter adds Bob, and a swapped or missing input cannot return Ann.
    const filtered = 'big AS (SELECT id, customer_id FROM local.orders WHERE amount > 100)';
    const customers = 'people AS (SELECT id, name FROM local.customers)';
    const mixed = kind === 'declared-json' && !full
      ? ['big JOIN local.customers AS c', 'local.customers AS c JOIN big'].map((from, index) => ({
        name: index === 0 ? 'cte-left' : 'cte-right',
        fixture: 'mixed-join' as const,
        sql: 'WITH ' + filtered + '\n' +
          'SELECT big.id, c.name FROM ' + from + ' ON big.customer_id = c.id',
        rows: [{id: 'o1', name: 'Ann'}],
      })) : [];
    if (mixed.length) {
      // Vary the filtered input independently of CTE declaration and JOIN order.
      const orders = 'big AS (SELECT id, customer_id FROM local.orders)';
      const selectedCustomers = "people AS (SELECT id, name FROM local.customers WHERE id = 'a')";
      for (const [order, declarations] of [
        ['whole-first', [customers, filtered]], ['query-first', [filtered, customers]],
        ['orders-first-filter-customers', [orders, selectedCustomers]],
        ['customers-first-filter-customers', [selectedCustomers, orders]],
      ] as const) {
        for (const [side, from] of [['left', 'big JOIN people AS c'], ['right', 'people AS c JOIN big']]) {
          mixed.push({
            name: 'cte-' + order + '-' + side,
            fixture: 'mixed-join',
            sql: 'WITH ' + declarations.join(', ') + '\n' +
              'SELECT big.id, c.name FROM ' + from + ' ON big.customer_id = c.id',
            rows: [{id: 'o1', name: 'Ann'}],
          });
        }
      }
    }
    for (const query of [...queries, ...large, ...mixed]) {
      const fixture = 'fixture' in query ? query.fixture : undefined;
      if (!full && !fixture && query.name !== 'integer' && query.name !== 'join') continue;
      const label = 'local-predicate-' + kind + '-' + query.name;
      try {
        const root = join(scratch.path, label);
        const home = join(scratch.path, label + '-home');
        await mkdir(home, {mode: 0o700});
        const env: NodeJS.ProcessEnv = {...process.env, HOME: home, ACTQL_NATIVE_LOCAL_RUNTIME: runtime};
        if (kind === 'mock') {
          child([cli, 'init', '--template', 'churn-risk-mock', root], scratch.path, env, label + '-init');
        } else if (kind === 'csv') {
          await mkdir(root, {mode: 0o700});
        }
        const {state, nativeOptions, inputFiles} = await prepareLocalFilePredicateInput(kind, root, fixture);
        const native = (...args: string[]): ReturnType<typeof child> => child([cli, ...nativeOptions, ...args], root, env, label + '-' + args[0]);
        native('adopt');
        const program = join(root, 'predicate.sql');
        const expected = join(root, 'expected-values.json');
        await writeFile(program, query.sql);
        await writeFile(expected, JSON.stringify(query.rows));
        const checked = JSON.parse(native('check', '--format', 'sql', '--program-file', basename(program), '--json').stdout);
        assert.equal(checked.report?.verdict, 'verified', JSON.stringify(checked));
        assert.equal(checked.report?.runnable?.verdict, 'yes', JSON.stringify(checked));
        if (fixture === 'refuse') {
          const failed = child([cli, ...nativeOptions, 'run', '--format', 'sql', '--program-file', basename(program),
            '--json'], root, env, label + '-run', 1);
          assert.match(failed.stderr, /\bLocalResultPublicationNotReady\b/u);
          const id = failed.stderr.match(/originalSubmissionRequestId=(sha256:[a-f0-9]{64})/u)?.[1];
          assert(id);
          const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
          const db = new DatabaseSync(join(state, stateDirectory, journalDatabaseFile), {readOnly: true});
          try {
            const records = db.prepare(projectRequestLookupRows);
            const before = records.all();
            assert.equal(before.filter(row => row.namespace === 'client_runs').length, 1);
            assert(before.some(row => row.namespace === 'client_run_execution_decisions'));
            assert(!before.some(row => row.namespace === 'public_index' || row.namespace === 'committed_result'));
            for (const input of inputFiles) await rename(input, input + '.withheld');
            const cold = native('lookup-request', '--request-id', id);
            assert.notEqual(cold.pid, failed.pid);
            assert.equal(JSON.parse(cold.stdout).requestId, id);
            assert.deepEqual(records.all(), before, 'Cold lookup must not start or publish another execution');
          } finally { db.close(); }
          continue;
        }
        const submitted = native('run', '--format', 'sql', '--program-file', basename(program), '--json');
        const result: RunState = JSON.parse(submitted.stdout);
        assert.equal(result.status, 'succeeded', JSON.stringify(result));
        assert.equal(result.control?.physical_stop, 'confirmed');
        const handoff = join(root, 'sdk-result.json');
        const sdk = child(['--input-type=module', '-e', localProjectCsvExtent, state, program, expected,
          'submit', handoff, '', 'runnable'], consumer, env, label + '-sdk');
        const original = JSON.parse(await readFile(handoff, 'utf8'));
        assert.notEqual(original.runId, result.run_id);
        const executionRows = () => {
          const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
          const db = new DatabaseSync(join(state, stateDirectory, journalDatabaseFile), {readOnly: true});
          try {
            const rows = db.prepare(projectRequestLookupRows).all();
            const runs = rows.filter(row => row.namespace === 'client_runs').map(row => row.record_key);
            assert.equal(runs.length, 2);
            const decisions = rows.filter(row => row.namespace === 'client_run_execution_decisions');
            assert(decisions.length > 0);
            return {runs, decisions};
          } finally { db.close(); }
        };
        const before = fixture === 'mixed-join' ? executionRows() : undefined;
        for (const input of inputFiles) await rename(input, input + '.withheld');
        const output = native('result', result.run_id, '--result', 'main', '--format', 'jsonl');
        assert.notEqual(output.pid, submitted.pid);
        assert.deepEqual(output.stdout.trimEnd().split('\n').filter(Boolean).map(line => JSON.parse(line)), query.rows);
        await writeFile(handoff, JSON.stringify([original]));
        const cold = child(['--input-type=module', '-e', localProjectCsvExtent, state, program, expected,
          'cold', handoff], consumer, env, label + '-cold-sdk');
        assert.notEqual(cold.pid, sdk.pid);
        assert.deepEqual(JSON.parse(cold.stdout), {reopened: 1, rows: query.rows.length, addedStarts: 0});
        if (before) assert.deepEqual(executionRows(), before, 'Cold reads must not repeat execution');
        report.push({case: label, cli: result.run_id, sdk: original.runId,
          orderedRows: query.rows, physicalStop: 'confirmed', coldAddedStarts: 0});
      } catch (cause) {
        failures.push(new Error(label, {cause}));
      }
    }
  }
  if (failures.length) throw new AggregateError(failures, 'Installed Local File predicate checks failed');
}

async function checkCsvCliRecovery(project: string, directory: string, env: NodeJS.ProcessEnv,
  label: string, expected: readonly unknown[], limit?: RegExp, format = 'sql') {
  const call = (name: string, args: string[], exit = 0) => child([cli, '--mode', 'local',
    '--config', join(project, 'actql.config.json'), '--state-dir', directory, ...args],
  project, env, 'csv-return-' + label + '-' + name, exit);
  const ref = 'csv-return-submission.json';
  const epoch = call('ref', ['new-submission', '--request-id', 'csv-return-' + label]);
  await writeFile(join(project, ref), epoch.stdout, {flag: 'wx'});
  const submitted = call('run', ['run', '--format', format, '--program-file', 'csv-return.' + format,
    '--json', '--submission-ref-file', ref, '--operation-attempt-id', 'csv-return-' + label], limit ? 1 : 0);
  const state = JSON.parse(submitted.stdout);
  assert.equal(state.status, limit ? 'failed' : 'succeeded');
  assert.equal(state.control.physical_stop, 'confirmed');
  const result = (id: string, name: string, ...priorPids: number[]) => {
    const read = call(name, ['result', id, '--result', 'main', '--format', 'jsonl']);
    for (const pid of priorPids) assert.notEqual(read.pid, pid);
    return read.stdout.trim().split('\n').map(line => JSON.parse(line));
  };
  if (limit) {
    assert.equal(state.result_available, false);
    assert.equal(state.terminal_error.code, 'ACTQL_E_EXECUTION_LIMIT');
    assert.match(state.terminal_error.message, limit);
    const bytes = /^Result publication exceeded its byte limit of (\d+); requested (\d+) with (\d+) available[.]$/u
      .exec(state.terminal_error.message);
    if (bytes) {
      const [, ceiling, requested, available] = bytes;
      assert(Number(requested) > Number(available));
      assert(submitted.stderr.includes('result_wire_bytes limit (requested ' + requested +
        ' additional bytes, ' + available + ' bytes available, limit ' + ceiling + ' bytes)'));
    }
    assert.match(submitted.stderr, /ACTQL_E_EXECUTION_LIMIT/u);
    assert.equal(state.result_availability.main.reason, 'not_published');
  }
  const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
  const snapshot = () => nativeCapacityRunRecords(join(directory, stateDirectory, journalDatabaseFile));
  const beforeRead = limit ? snapshot() : undefined;
  const lookup = JSON.parse(call('lookup', ['lookup-submission', '--submission-ref-file', ref]).stdout);
  assert.equal(lookup.phase, 'ready');
  assert.equal(lookup.requestId, state.run_id);
  const cold = call('status', ['status', state.run_id, '--json']);
  assert.notEqual(cold.pid, submitted.pid);
  const saved = JSON.parse(cold.stdout);
  assert.equal(saved.run_id, state.run_id);
  assert.equal(saved.status, state.status);
  assert.equal(saved.control.physical_stop, 'confirmed');
  assert.deepEqual(saved.terminal_error, state.terminal_error);
  if (limit) {
    assert.equal(saved.result_available, false);
    assert.equal(saved.result_availability.main.reason, 'not_published');
    assert.deepEqual(snapshot(), beforeRead, 'Cold lookup and status must preserve the failed Run and publication records');
  } else {
    assertSourceAvailability(state, saved, ['main'], true);
    assert.deepEqual(result(state.run_id, 'rows', submitted.pid, cold.pid), expected);
  }
  await writeFile(join(project, 'csv-next.sql'), 'SELECT 42 AS n', {flag: 'wx'});
  const answer = call('next', ['run', '--format', 'sql', '--program-file', 'csv-next.sql', '--json']);
  const next = JSON.parse(answer.stdout);
  assert.equal(next.status, 'succeeded');
  assert.notEqual(next.run_id, state.run_id);
  assert.deepEqual(result(next.run_id, 'answer', answer.pid), [{n: 42}]);
  return state.terminal_error;
}

// Run each check in order on its adopted Host, even after a sibling fails.
async function collectCsvCheck<T>(failures: Error[], label: string, check: () => T | Promise<T>) {
  try {
    return await check();
  } catch (cause) {
    failures.push(new Error('Project CSV ' + label, {cause}));
    return undefined;
  }
}

async function checkProjectCsvRecovery() {
  const runtime = await nativeLocalAdoptionRuntimeForTest(platformPackage);
  assert(runtime);
  const failures: Error[] = [];
  const check = async (count: number) => {
    const project = join(scratch.path, 'csv-return-' + count);
    const directory = join(project, '.actql');
    const configuration = join(project, 'actql.config.json');
    const program = join(project, 'csv-return.sql');
    const home = join(project, 'home');
    const env = {...process.env, HOME: home, ACTQL_NATIVE_LOCAL_RUNTIME: runtime};
    const data = join(project, 'data');
    await mkdir(data, {recursive: true, mode: 0o700});
    await mkdir(home, {mode: 0o700});
    const rows = Array.from({length: count}, (_, i) => ({id: i + (count === 4097 ? 904 : 1), score: i % 9 - 4}));
    const expected = rows.filter(row => row.id > 4996).map(row => ({id: String(row.id), score: String(row.score)}));
    assert.equal(expected.length, count === 10001 ? 5005 : 4);
    const expectedFile = join(project, 'expected.json');
    await Promise.all([
      writeFile(configuration, canonicalText({version: 'actql-config/0.1', connectors: './connectors.json',
        model_tasks: './model-tasks.json', state_dir: './.actql'})),
      writeFile(join(project, 'connectors.json'), canonicalText({version: 'actql-connectors/0.1', connections: {
        local: {connector: 'local', root: './data', tables: {records: {
          path: 'records.csv', columns: {id: 'int64', score: 'int64'}, key: ['id'],
        }}},
      }})),
      writeFile(join(project, 'model-tasks.json'), canonicalText({version: 'actql-model-tasks/0.1', tasks: {}, providers: {}})),
      writeFile(join(data, 'records.csv'), ['id,score', ...rows.map(r => r.id + ',' + r.score)].join('\n') + '\n'),
      writeFile(program, 'SELECT id, score\nFROM local.records\nWHERE id > 4996 AND score >= -4\nORDER BY id;\n'),
      writeFile(expectedFile, JSON.stringify(expected)),
    ]);
    child([cli, ...projectInitialAdoptionArguments({configuration, stateDirectory: directory})],
      project, env, 'csv-return-adopt-' + count);
    await collectCsvCheck(failures, count + ' CLI', () => checkCsvCliRecovery(project, directory, env,
      String(count), expected));
    await collectCsvCheck(failures, count + ' SDK', () => child(['--input-type=module', '-e',
      localProjectCsvExtent, directory, program, expectedFile, 'recover',
      join(project, 'sdk.json')], consumer, env, 'csv-return-sdk-' + count));
    assert.deepEqual(countSourceCredentialJournalEntries(directory), {grants: 0, uses: 0, claims: 0});
  };
  for (const count of [4097, 5000, 10001]) {
    await collectCsvCheck(failures, count + ' fixture', () => check(count));
  }
  if (failures.length) throw new AggregateError(failures, 'Installed CSV recovery failed');
}

async function adoptCsvBudget(project: string, limited: string, env: NodeJS.ProcessEnv, csvBody: Buffer,
  requestMemory: {retainedBytes: number; executionBytes: number}, resultBytes?: number) {
  const source = await writeFiniteValuesOperatorFixture({artifactDirectory: platformPackage, artifact,
    directory: limited, requestMemory, resultBytes});
  const files = ['actql.config.json', 'connectors.json', 'model-tasks.json'];
  const config = JSON.parse(await readFile(join(source, 'config.json'), 'utf8'));
  config.native.local.installation_files.push(...files);
  config.native.local.installation_files.sort();
  const account = JSON.parse(await readFile(join(source, 'account.json'), 'utf8'));
  for (const resource of ['files', 'records']) {
    account.entries.push({...permission('read-local-' + resource, resource, 'read'), connection: {any_of: ['local']}});
  }
  account.entries.sort((a: {entry_id: string}, b: {entry_id: string}) => a.entry_id.localeCompare(b.entry_id));
  await writeFile(join(source, 'config.json'), canonicalText(config));
  await writeFile(join(source, 'account.json'), canonicalText(account));
  for (const file of files) {
    const bytes = await readFile(join(project, file));
    await writeFile(join(source, file), bytes, {flag: 'wx'});
    assert.deepEqual(await readFile(join(source, file)), bytes);
  }
  await mkdir(join(source, 'data'), {mode: 0o700});
  const limitedCsv = join(source, 'data', 'records.csv');
  await writeFile(limitedCsv, csvBody, {flag: 'wx'});
  await adoptNativeLocalForTest({runtime: platformPackage, directory: limited, configurationDirectory: source,
    environment: {...env, ACTQL_TEST_NATIVE_LOCAL_CLI: join(platformPackage, 'bin/actql-native-client')}});
  return source;
}

async function checkPurePublicationBudget(project: string, env: NodeJS.ProcessEnv,
  rows: readonly {id: number; payload: string}[]) {
  const resultBytes = 65_536;
  const expectedFile = join(project, 'projected-payloads.json');
  await writeFile(expectedFile, JSON.stringify(rows.map(({payload}) => ({payload}))), {flag: 'wx'});
  const body = Buffer.from(['id,payload,tag', ...rows.map(r => [r.id, r.payload, r.id % 3].join(','))].join('\n') + '\n');
  const payload = rows[0]!.payload;
  assert(rows.every(row => row.payload === payload));
  assert(rows.length * Buffer.byteLength(payload) > resultBytes);
  const values = {version: 'actql/0.1', id: 'payload', stages: [{id: 'main', inputs: {}, steps: [
    {as: 'input', values: {schema: {id: {type: 'number', nullable: false}}, rows: rows.map(({id}) => ({id}))}},
    {as: 'projected', from: 'input', derive: {payload: {literal: payload}}},
  ], results: {rows: {from: 'projected', fields: ['payload']}}}],
  results: {main: {from: {stage: 'main', result: 'rows'}}}};
  const failures: Error[] = [];
  const errors = [];
  for (const [kind, format, input] of [
    ['values', 'json', JSON.stringify(values)], ['csv', 'sql', 'SELECT payload FROM local.records'],
  ] as const) {
    const label = 'result-bytes-' + kind;
    const directory = join(project, label);
    const source = await adoptCsvBudget(project, directory, env, body,
      {retainedBytes: 512 * 1024 * 1024, executionBytes: 512 * 1024 * 1024}, resultBytes);
    const program = join(source, 'csv-return.' + format);
    await writeFile(program, input, {flag: 'wx'});
    const native = await collectCsvCheck(failures, label + ' CLI', () =>
      checkCsvCliRecovery(source, directory, env, label, [],
        /^Result publication exceeded its byte limit of 65536; requested [0-9]+ with [0-9]+ available[.]$/u, format));
    if (native) errors.push(native);
    await collectCsvCheck(failures, label + ' SDK', async () => {
      const handoff = join(directory, 'original.json');
      const sdk = (action: string) => child(['--input-type=module', '-e', localProjectCsvExtent,
        directory, program, expectedFile, action, handoff, source], consumer, env, label + '-' + action);
      const first = sdk('result-limit');
      const [original] = JSON.parse(await readFile(handoff, 'utf8'));
      errors.push(original.terminalError);
      await rename(join(source, 'data/records.csv'), join(source, 'data/records.withheld'));
      const cold = sdk('cold');
      assert.notEqual(first.pid, cold.pid);
      assert.deepEqual(JSON.parse(cold.stdout), {reopened: 1, rows: rows.length, addedStarts: 0});
    });
  }
  if (failures.length) throw new AggregateError(failures, 'Pure publication byte limits');
  assert.equal(errors.length, 4);
  for (const error of errors) assert.deepEqual(error, errors[0]);
  report.push({case: 'pure-result-bytes', rows: rows.length, resultBytes, terminalError: errors[0]});
}

async function checkLargeProjectCsvSourceProgress() {
  const {body, payload} = generatedProjectCsvRows(6000, 520);
  const bytes = Buffer.byteLength(body);
  assert.equal(bytes, 3_166_905);
  const right = generatedProjectCsvRows(3, 520).body;
  const types = {id: 'int64', payload: 'string', tag: 'int64'} as const;
  const table = (path: string) => ({path, columns: types, key: ['id']});
  const counts = (n: number) => ['0', '1', '2'].map(tag => ({tag, payload, n}));
  const aggregate = (name: string) =>
    `SELECT tag, payload, COUNT(*) AS n FROM local.${name} GROUP BY tag, payload`;
  const cases = [
    {name: 'result', tables: ['orders'], sql: aggregate('orders') + ' ORDER BY tag', expected: counts(2000)},
    {name: 'join', tables: ['orders', 'payments'], sql: `WITH counts AS (${aggregate('orders')})
      SELECT c.tag, c.payload, c.n FROM counts c JOIN local.payments p ON c.tag = p.tag ORDER BY c.tag`,
      expected: counts(2000)},
    {name: 'union-all', tables: ['orders', 'payments'], sql: `WITH combined AS (
      ${aggregate('orders')} UNION ALL ${aggregate('payments')})
      SELECT tag, payload, n FROM combined ORDER BY n, tag`,
      expected: [...counts(1), ...counts(2000)]},
    {name: 'later-source-unavailable', tables: ['orders', 'payments'], sql: `WITH counts AS (${aggregate('orders')})
      SELECT c.tag, c.payload, c.n FROM counts c JOIN local.payments p ON c.tag = p.tag ORDER BY c.tag`,
      expected: [], unavailable: 'payments.csv'},
  ] as const;
  const checks = await Promise.allSettled(cases.map(async ({name, tables, sql, expected, ...conditions}) => {
    const files = Object.fromEntries(tables.map(member => [member + '.csv', member === 'orders' ? body : right]));
    const connectors = {version: 'actql-connectors/0.1', connections: {local: {
      connector: 'local', root: './data',
      tables: Object.fromEntries(tables.map(member => [member, table(member + '.csv')])),
    }}};
    const unavailable = 'unavailable' in conditions ? conditions.unavailable : undefined;
    const {directory, originals} = await checkInstalledProjectQuery(
      'project-csv-source-progress-' + name, sql, expected, {local: tables}, true,
      unavailable ? undefined : tables.map(member => `connector://local/${member}#records`),
      {files, connectors}, unavailable,
    );
    const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
    const database = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile), {readOnly: true});
    try {
      for (const {ref} of originals) {
        const positions = assertProjectCsvSourcesHaveNoBodies(database, ref.runDefinitionCid);
        assert.equal(positions.length, tables.length);
        assert.deepEqual(positions.map(position => position[3]), unavailable
          ? ['received', 'started_unconfirmed'] : tables.map(() => 'received'));
      }
    } finally { database.close(); }
    report.push({case: 'large-csv-source-progress-' + name, bytes,
      sourceBodies: 0, sourceReservedBytes: 0, sourceReservedObjects: 0});
  }));
  const issues = checks.flatMap((result, index) => result.status === 'rejected'
    ? [new Error(cases[index].name, {cause: result.reason})] : []);
  for (const entry of ['cli', 'sdk'] as const) {
    try {
      await checkInstalledProjectFileStore({
        artifact, consumer, platformPackage, cli, report,
        root: join(scratch.path, 'project-csv-source-progress-store'),
      }, {kind: 'ordinary', entry, authored: projectFileStoreLargeCsv(body)});
    } catch (cause) {
      issues.push(new Error(`Large Model-free Project CSV STORE (${entry})`, {cause}));
    }
  }
  if (issues.length) throw new AggregateError(issues, 'Large Model-free Project CSV Source progress');
}

async function checkLocalProjectCsvExtent() {
  const project = join(scratch.path, 'project-csv-extent');
  const data = join(project, 'data');
  const home = join(project, 'home');
  await mkdir(data, {recursive: true, mode: 0o700});
  await mkdir(home, {mode: 0o700});
  const directory = join(project, '.actql');
  const configuration = join(project, 'actql.config.json');
  const program = join(project, 'csv-extent.sql');
  const expectedFile = join(project, 'expected.json');
  const csv = join(data, 'records.csv');
  const {rows, body} = generatedProjectCsvRows(6000, 210);
  const inputBytes = Buffer.byteLength(body);
  assert(inputBytes > 1024 * 1024);
  await Promise.all([
    writeFile(configuration, canonicalText({version: 'actql-config/0.1',
      connectors: './connectors.json', model_tasks: './model-tasks.json', state_dir: './.actql'})),
    writeFile(join(project, 'connectors.json'), canonicalText({version: 'actql-connectors/0.1', connections: {
      local: {connector: 'local', root: './data', tables: {records: {
        path: 'records.csv', columns: {id: 'int64', payload: 'string', tag: 'int64'}, key: ['id'],
      }}},
    }})),
    writeFile(join(project, 'model-tasks.json'), canonicalText({
      version: 'actql-model-tasks/0.1', tasks: {}, providers: {},
    })),
    writeFile(program, 'SELECT id, payload FROM local.records ORDER BY id\n'),
    writeFile(expectedFile, JSON.stringify(rows.map(({id, payload}) => ({id: String(id), payload})))),
    writeFile(csv, body),
  ]);
  const runtime = await nativeLocalAdoptionRuntimeForTest(platformPackage);
  assert(runtime);
  const env = {...process.env, HOME: home, ACTQL_NATIVE_LOCAL_RUNTIME: runtime};
  child([cli, ...projectInitialAdoptionArguments({configuration, stateDirectory: directory})],
    project, env, 'csv-extent-adopt');
  const noSourceCredentials = {grants: 0, uses: 0, claims: 0};
  assert.deepEqual(countSourceCredentialJournalEntries(directory), noSourceCredentials);
  const cliCall = (label: string, args: string[]) => child([cli, '--mode', 'local', '--config', configuration,
    '--state-dir', directory, ...args], project, env, 'csv-extent-cli-' + label);
  const sdkCall = (action: string, handoff: string, state = directory) => child(['--input-type=module', '-e', localProjectCsvExtent,
    state, program, expectedFile, action, handoff, ...(state === directory ? [] : [source])], consumer, env, 'csv-extent-sdk-' + action + (state === directory ? '' : '-limited'));

  const failures: Error[] = [];
  const initial = await collectCsvCheck(failures, 'original extent', async () => {
    const checked = cliCall('check', ['check', '--format', 'sql', '--program-file', basename(program), '--json']);
    assert.equal(JSON.parse(checked.stdout).report.verdict, 'verified');
    const submission = 'cli-submission.json';
    const epoch = cliCall('new-submission', ['new-submission', '--request-id', 'large-project-csv']);
    await writeFile(join(project, submission), epoch.stdout, {flag: 'wx'});
    const native = cliCall('run', ['run', '--format', 'sql', '--program-file', basename(program), '--json',
      '--submission-ref-file', submission, '--operation-attempt-id', 'large-project-csv']);
    const nativeState = JSON.parse(native.stdout);
    assert.equal(nativeState.status, 'succeeded');
    assert.equal(nativeState.control.physical_stop, 'confirmed');
    assert.deepEqual(countSourceCredentialJournalEntries(directory), noSourceCredentials);
    const status = cliCall('status', ['status', nativeState.run_id, '--json']);
    assert.notEqual(status.pid, native.pid);
    assertSourceAvailability(nativeState, JSON.parse(status.stdout), ['main'], true);
    const lookup = JSON.parse(cliCall('lookup', ['lookup-submission', '--submission-ref-file', submission]).stdout);
    assert.equal(lookup.phase, 'ready');

    const sdkFile = join(project, 'sdk-run.json');
    const sdk = sdkCall('submit', sdkFile);
    assert.deepEqual(countSourceCredentialJournalEntries(directory), noSourceCredentials);
    return {epoch, native, nativeState, lookup, sdkFile, sdk};
  });
  // The smaller budget belongs to its own adopted Run. Keep the Project,
  // connectors, source bytes and program identical across the two admissions.
  const limited = join(project, 'limited');
  const source = await adoptCsvBudget(project, limited, env, await readFile(csv),
    {retainedBytes: 512 * 1024 * 1024, executionBytes: 96 * 1024 * 1024});
  const limitedCsv = join(source, 'data', 'records.csv');
  await collectCsvCheck(failures, 'Pure publication', () =>
    checkPurePublicationBudget(project, env, rows.slice(0, 400)));
  const smallFile = join(project, 'sdk-small.json');
  const small = await collectCsvCheck(failures, 'limited SDK', () => sdkCall('small', smallFile, limited));
  await collectCsvCheck(failures, 'limited CLI', async () => {
    await writeFile(join(source, 'csv-return.sql'), await readFile(program), {flag: 'wx'});
    await checkCsvCliRecovery(source, limited, env, 'limited', [], /execution_bytes/u);
  });
  if (!initial || !small || failures.length) throw new AggregateError(failures, 'Installed CSV extent failed');
  const {epoch, native, nativeState, lookup, sdkFile, sdk} = initial;
  const originals = [
    {ref: lookup.ref, submissionRef: JSON.parse(epoch.stdout), runId: nativeState.run_id, refused: false},
    JSON.parse(await readFile(sdkFile, 'utf8')),
  ];
  const refused = JSON.parse(await readFile(smallFile, 'utf8'));
  assert.equal(refused.refused, true);
  assert.equal(new Set([...originals, refused].map(original => original.runId)).size, 3);
  // Exercise both the global count and grouped reader with an unused int64 column.
  const aggregates = [
    ['count', 'SELECT COUNT(*) AS n FROM local.records', [{n: rows.length}]],
    ['group', 'SELECT tag, COUNT(*) AS n FROM local.records GROUP BY tag ORDER BY tag',
      ['0', '1', '2'].map(tag => ({tag, n: rows.length / 3}))],
  ] as const;
  const casts = [
    ['signed', "CAST('1' AS INT64)", '1'],
    ['decimal', "CAST('1.25' AS DECIMAL(8,2))", '1.25'],
    ['null-int', 'CAST(NULL AS INT64)', null],
    ['null-text', 'CAST(NULL AS STRING)', null],
  ] as const;
  const castQueries = casts.flatMap(([name, expression, value]) => {
    const withCast = 'WITH x AS (SELECT id, ' + expression + ' AS a FROM local.records) ';
    return [
      [name + '-select', withCast + 'SELECT id, a FROM x ORDER BY id',
        rows.map(({id}) => ({id: String(id), a: value}))],
      [name + '-count', withCast + 'SELECT COUNT(*) AS n FROM x', [{n: rows.length}]],
    ] as const;
  });
  for (const [name, sql, expected] of [...aggregates, ...castQueries]) {
    const query = join(project, name + '.sql');
    const result = join(project, name + '-expected.json');
    const request = 'csv-' + name;
    const ref = name + '-submission.json';
    await writeFile(query, sql, {flag: 'wx'});
    await writeFile(result, JSON.stringify(expected), {flag: 'wx'});
    const issued = cliCall(name + '-new', ['new-submission', '--request-id', request]);
    await writeFile(join(project, ref), issued.stdout, {flag: 'wx'});
    const run = JSON.parse(cliCall(name, ['run', '--format', 'sql', '--program-file', basename(query),
      '--json', '--submission-ref-file', ref, '--operation-attempt-id', request]).stdout);
    assert.equal(run.status, 'succeeded');
    const output = cliCall(name + '-result', ['result', run.run_id, '--result', 'main', '--format', 'jsonl']);
    assert.deepEqual(output.stdout.trim().split('\n').map(line => JSON.parse(line)), expected);
    child(['--input-type=module', '-e', localProjectCsvExtent, directory, query, result,
      'submit', join(project, name + '-sdk.json')], consumer, env, 'csv-extent-sdk-' + name);
  }
  await rename(csv, csv + '.withheld');
  await rename(limitedCsv, limitedCsv + '.withheld');
  const reopen = async (state: string, entries: typeof originals, name: string) => {
    const replayFile = join(project, name);
    await writeFile(replayFile, JSON.stringify(entries), {flag: 'wx'});
    const replay = sdkCall('cold', replayFile, state);
    for (const owner of [native, sdk, small]) assert.notEqual(replay.pid, owner.pid);
    assert.deepEqual(JSON.parse(replay.stdout), {reopened: entries.length, rows: rows.length, addedStarts: 0});
    return replay.pid;
  };
  const replayPid = await reopen(directory, originals, 'replay.json');
  const sourceCredentials = countSourceCredentialJournalEntries(directory);
  assert.deepEqual(sourceCredentials, noSourceCredentials);
  const limitedReplayPid = await reopen(limited, [refused], 'limited-replay.json');
  report.push({case: 'adopted-project-csv-extent', inputBytes, rows: rows.length,
    nativePid: native.pid, sdkPid: sdk.pid, replayPid, limitedReplayPid, addedStarts: 0, sourceCredentials});

  const markdown = Buffer.from('original bytes Ω\r\n');
  const input = join(data, 'README.md');
  const sql = 'content.sql';
  await writeFile(input, markdown, {flag: 'wx'});
  await writeFile(join(project, sql), 'SELECT c.path, c.version, c.media_type, c.content ' +
    "FROM LIST_FILES(local, glob => 'README.md') AS f " +
    'JOIN local.contents AS c ON f.resource = c.resource AND f.version = c.version', {flag: 'wx'});
  const args = ['--format', 'sql', '--program-file', sql, '--json'];
  assert.equal(JSON.parse(cliCall('content-check', ['check', ...args]).stdout).report.verdict, 'verified');
  const ref = cliCall('content-ref', ['new-submission', '--request-id', 'native-markdown-content']);
  await writeFile(join(project, 'content-ref.json'), ref.stdout, {flag: 'wx'});
  const submitted = cliCall('content', ['run', ...args, '--submission-ref-file', 'content-ref.json',
    '--operation-attempt-id', 'native-markdown-content']);
  const state = JSON.parse(submitted.stdout);
  assert.equal(state.status, 'succeeded');
  assert.equal(state.control.physical_stop, 'confirmed');
  await rename(input, join(project, 'withheld.md'));
  await rename(join(project, sql), join(project, 'withheld.sql'));
  const handoff = join(project, 'content-run.json');
  await writeFile(handoff, JSON.stringify({submissionRef: JSON.parse(ref.stdout), runId: state.run_id,
    cid: 'sha256:' + createHash('sha256').update(markdown).digest('hex'), size: markdown.length}), {flag: 'wx'});
  assert.notEqual(sdkCall('content', handoff).pid, submitted.pid);
}

const projectCsvResponseCheck = String.raw`
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {connect} from '@actql/node';
const [project, evidence] = process.argv.slice(1);
const records = JSON.parse(await readFile(evidence, 'utf8'));
process.chdir(project);
let starts = 0;
const client = await connect({mode: 'local', owner: 'local', durability: 'durable', installation: {
  directory: '.actql', authorization: {observe(event) {if (event === 'physical_start_reserved') starts++;}},
}});
try {
  const states = [];
  for (const {submissionRef, ref, code, message} of records) {
    const lookup = await client.lookupSubmission(submissionRef);
    assert.equal(lookup.kind, 'ready');
    assert.deepEqual(lookup.admission.ref, ref);
    const run = await client.attach(ref);
    const state = await run.status();
    assert.deepEqual(
      [state.status, state.control?.physical_stop, state.result_available,
        state.terminal_error?.code, state.terminal_error?.message],
      ['failed', 'confirmed', false, code, message],
    );
    states.push(state);
    await assert.rejects(run.result('main').all(), {code: 'ResultUnavailable', rowsYielded: 0});
  }
  assert.equal(starts, 0);
  console.log(JSON.stringify(states));
} finally {await client.close();}
`;

async function checkProjectCsvResponseDiagnostics() {
  const project = join(scratch.path, 'csv-response-diagnostics');
  const home = join(project, 'home');
  const csv = join(project, 'data', 'records.csv');
  await mkdir(join(project, 'data'), {recursive: true, mode: 0o700});
  await mkdir(home, {mode: 0o700});
  await Promise.all([
    writeFile(join(project, 'actql.config.json'), canonicalText({
      version: 'actql-config/0.1', connectors: './connectors.json', state_dir: './.actql',
    })),
    writeFile(join(project, 'connectors.json'), canonicalText({
      version: 'actql-connectors/0.1', connections: {local: {connector: 'local', root: './data', tables: {
        records: {path: 'records.csv', columns: {id: 'int64', name: 'string'}, key: ['id']},
      }}},
    })),
    writeFile(join(project, 'csv.sql'), 'SELECT id, name FROM local.records ORDER BY id'),
    writeFile(csv, 'id,name\n1,A\n'),
  ]);
  const env = {...process.env, HOME: home};
  const cliCall = (label: string, args: string[], expected = 0) =>
    child([cli, ...args], project, env, 'csv-response-' + label, expected);
  cliCall('adopt', ['adopt']);
  const expected = [
    ['duplicate', 'id,name\n1,A\n1,B\n', 'DuplicateLocalCsvKey'],
    ['int64', 'id,name\n9223372036854775808,A\n', 'InvalidLocalCsvInt64'],
    ['width', 'id,name\n1,A,extra\n', 'InvalidLocalCsvWidth'],
    ['encoding', Buffer.concat([Buffer.from('id,name\n1,'), Buffer.from([0xff])]), 'InvalidLocalCsvEncoding'],
  ] as const;
  const evidence = [];
  for (const [name, body, reason] of expected) {
    await writeFile(csv, body);
    const reference = name + '-submission.json';
    const issued = cliCall(name + '-issue', ['new-submission', '--request-id', name]);
    await writeFile(join(project, reference), issued.stdout, {flag: 'wx'});
    const run = cliCall(name, ['run', 'csv.sql', '--format', 'sql', '--json',
      '--submission-ref-file', reference, '--operation-attempt-id', name], 1);
    const code = 'ACTQL_E_SOURCE_INVALID_RESPONSE';
    const message = 'The CSV response did not match its declaration (' + reason + ')';
    assert(run.stderr.includes(code + ': ' + message), run.stderr);
    const state: RunState = JSON.parse(run.stdout);
    assert.equal(state.status, 'failed');
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.equal(state.result_available, false);
    assert.deepEqual(state.terminal_error, {code, message});
    const lookup = JSON.parse(cliCall(name + '-lookup', ['lookup-submission', '--submission-ref-file', reference]).stdout);
    assert.equal(lookup.phase, 'ready');
    evidence.push({name, submissionRef: JSON.parse(issued.stdout), ref: lookup.ref, code, message, pid: run.pid,
      runId: state.run_id, revision: state.revision});
  }
  await rename(csv, csv + '.withheld');
  const evidenceFile = join(project, 'source-diagnostics.json');
  await writeFile(evidenceFile, canonicalText(evidence), {flag: 'wx'});
  const cold = child(['--input-type=module', '-e', projectCsvResponseCheck, project, evidenceFile], consumer, env,
    'csv-response-cold');
  const states = JSON.parse(cold.stdout);
  assert.equal(states.length, evidence.length);
  for (const [index, original] of evidence.entries()) {
    const sdkState = states[index];
    assert.notEqual(cold.pid, original.pid);
    const status = cliCall(original.name + '-status', ['status', sdkState.run_id, '--json']);
    assert.notEqual(status.pid, original.pid);
    const observed = JSON.parse(status.stdout);
    assert.equal(observed.run_id, sdkState.run_id);
    assert.equal(observed.run_id, original.runId);
    assert.equal(observed.revision, original.revision);
    assert.equal(observed.status, 'failed');
    assert.equal(observed.result_available, false);
    assert.equal(observed.control.physical_stop, 'confirmed');
    assert.deepEqual(observed.terminal_error, sdkState.terminal_error);
  }
}

async function checkAdoptedSourceNamespace() {
  for (const complete of [true, false]) {
    const operation = complete ? 'check-source-namespace' : 'check-incomplete-source-namespace';
    const installed = await fixture(operation, {https: true, residentQueryAlias: true});
    const {root, sourceDirectory, sourceFiles, program, runtime} = installed;
    const configPath = join(sourceDirectory, 'config.json');
    const config = JSON.parse(await readFile(configPath, 'utf8'));
    const profilePaths = complete ? ['source-installation.json'] : [];
    Object.assign(config.native.local, {
      sourceNamespace: {name: 'fixture-aliases', profilePaths},
      sourceSelectorNamespace: {name: 'fixture-selectors', profilePaths},
    });
    await writeFile(configPath, canonicalText(config));
    const accountPath = join(sourceDirectory, 'account.json');
    const account = JSON.parse(await readFile(accountPath, 'utf8'));
    account.entries.push(...['aliases', 'selectors'].map(domain => ({
      ...permission('inspect-' + domain, 'fixture-' + domain, 'inspect_absence'),
      connection: {any_of: ['actql-source-namespace']},
    })));
    account.entries.sort((left: {entry_id: string}, right: {entry_id: string}) => left.entry_id.localeCompare(right.entry_id));
    await writeFile(accountPath, canonicalText(account));
    const env = {...process.env, HOME: join(root, 'home'), ACTQL_NATIVE_LOCAL_RUNTIME: runtime.runtime};
    const native = ['--mode', 'local', '--config-root', sourceDirectory, '--config-file', 'config.json'];
    child([cli, ...native, 'adopt', '--json'], root, env, operation + '-adopt');
    const [left, right] = sourceFiles;
    for (const file of sourceFiles) await rename(file, file + '.withheld');
    const observed = httpsSourceCaller(installed, env)(operation, {left, right});
    if (complete) {
      child(['--input-type=module', '-e', sdkOperation, root, 'check-complete-source-namespace', program],
        consumer, env, operation + '-sdk');
      const document = 'alias-absence.sql';
      await writeFile(join(sourceDirectory, document), 'SELECT id FROM fixture.absent');
      const checked = child([cli, ...native, 'check', '--format', 'sql', '--program-file', document, '--json'],
        root, env, operation + '-cli', 1);
      const result = JSON.parse(checked.stdout);
      assert.equal(result.report.verdict, 'invalid');
      assert.deepEqual(result.report.reasons.map(({code, facts}: {code: string; facts: unknown}) => ({code, facts})),
        [{code: 'query_alias_absent', facts: {namespace: 'fixture-aliases',
          reference: [{value: 'fixture', quoted: false}, {value: 'absent', quoted: false}]}}]);
    }
    report.push({case: operation, ...JSON.parse(observed.stdout)});
  }
}

async function checkLocalSourceRegistrationVisibility() {
  for (const canRead of [true, false]) {
    const action = canRead ? 'check-visible-source-registration' : 'check-hidden-source-registration';
    const {root, sourceDirectory, sourceFiles, program, runtime, journal} =
      await fixture('local-' + action, {residentQueryAlias: true});
    const path = join(sourceDirectory, 'account.json');
    const account = JSON.parse(await readFile(path, 'utf8'));
    const entries = account.entries.filter((entry: {entry_id: string}) => canRead || entry.entry_id !== 'read-source-0');
    if (canRead) {
      // A current permission is insufficient without the original complete namespace.
      entries.push({...permission('inspect-source-absence', 'fixture-sources', 'inspect_absence'),
        connection: {any_of: ['actql-source-namespace']}});
      entries.sort((left: {entry_id: string}, right: {entry_id: string}) => left.entry_id.localeCompare(right.entry_id));
    } else {
      assert.equal(entries.length + 1, account.entries.length);
    }
    await writeFile(path, canonicalText({...account, entries}));
    const env = {...process.env, HOME: join(root, 'home'), ACTQL_NATIVE_LOCAL_RUNTIME: runtime.runtime};
    child([cli, '--mode', 'local', '--config-root', sourceDirectory, '--config-file', 'config.json',
      'adopt', '--json'], root, env, 'adopt-local-' + action);
    if (canRead) {
      await checkPublicCliDiagnostics({cli, root, sourceDirectory, journal, env}, child);
      const standalone = join(root, 'standalone-explain');
      await mkdir(standalone);
      await chmod(standalone, 0o755);
      const adoptedConfiguration = await readFile(join(sourceDirectory, 'config.json'), 'utf8');
      const {version, native: {check_environment}} = JSON.parse(adoptedConfiguration);
      await writeFile(join(standalone, 'config.json'), canonicalText({version, native: {check_environment}}));
      await writeFile(join(standalone, check_environment.file), await readFile(join(sourceDirectory, check_environment.file)));
      await writeFile(join(standalone, 'constant.sql'), 'SELECT 42 AS n');
      const args = [cli, '--mode', 'local', '--config-root', standalone, '--config-file', 'config.json',
        'explain', '--format', 'sql', '--program-file', 'constant.sql'];
      const text = child(args, standalone, env, 'standalone-explain-text');
      assert.match(text.stdout, /Run: not started by EXPLAIN\nProvider I\/O: 0/u);
      const publicInstallation = join(root, 'public-installation');
      await mkdir(publicInstallation);
      await chmod(publicInstallation, 0o755);
      // Keep the installed shape but supply no account, runtime or state.
      // The same configuration directory must be private before those reads.
      await writeFile(join(publicInstallation, 'config.json'), adoptedConfiguration);
      await writeFile(join(publicInstallation, 'constant.sql'), 'SELECT 42 AS n');
      const invalidRoot = child([cli, '--mode', 'local', '--config-root', publicInstallation,
        '--config-file', 'config.json', 'explain', '--format', 'sql', '--program-file', 'constant.sql'],
      publicInstallation, env, 'explain-nonprivate-installation', 1);
      assert.equal(invalidRoot.stdout, '');
      assert.match(invalidRoot.stderr, /LocalConfigurationRootUntrusted/u);
      const plan = JSON.parse(child([...args, '--json'], standalone, env, 'standalone-explain-json').stdout);
      const {version: planVersion, provider_io, compiled_plan_cid, logical_map} = plan;
      assert.equal(planVersion, 'actql-plan-view/0.1');
      assertUnobservedSourcePlan(plan);
      assert.match(compiled_plan_cid, /^sha256:[0-9a-f]{64}$/u);
      assert.deepEqual(logical_map.steps.map((step: {operator: string}) => step.operator),
        ['values', 'derive', 'select']);
      const hidden = child([...args, '--explanation-json'],
        standalone, env, 'standalone-explain-requires-run-read', 1);
      assert.equal(hidden.stdout.trim(), '');
      assert.match(hidden.stderr, /LocalRunStateReadAuthorizationDenied/u);
      const constant = 'SELECT 42 AS n -- ';
      const exact = constant.padEnd(65_536, 'x');
      await writeFile(join(standalone, 'constant.sql'), exact);
      assert.equal(JSON.parse(child([...args, '--json'], standalone, env,
        'standalone-explain-exact-input').stdout).provider_io, 0);
      await writeFile(join(standalone, 'constant.sql'), exact + 'x');
      const over = child([...args, '--json'], standalone, env, 'standalone-explain-input-overflow', 1);
      assert.equal(over.stdout.trim(), '');
      assert.match(over.stderr, /LocalInputReadUnavailable/u);
      await writeFile(join(standalone, 'source.sql'), 'SELECT id FROM fixture.records');
      const source = child([...args.slice(0, -1), 'source.sql', '--json'],
        standalone, env, 'standalone-explain-unadopted-source', 1);
      assert.equal(source.stdout.trim(), '');
      const unadoptedSource = JSON.parse(source.stderr) as {code: string; message: string};
      assert.equal(unadoptedSource.code, 'ACTQL_E_PREPARATION_FAILED');
      assert.match(unadoptedSource.message, /\[Frontend\]$/u);
      assert.deepEqual((await readdir(standalone)).sort(),
        ['config.json', 'constant.sql', 'source.sql', check_environment.file].sort());
      const evidence = {case: 'explicit-source-free-explanation', sourceSha, compiledPlanCid: compiled_plan_cid,
        providerIo: provider_io, planVersion, plainExit: text.status, structuredWithoutRunReadExit: hidden.status,
        inputOverflowExit: over.status, unadoptedSourceExit: source.status,
        unadoptedSourceCode: unadoptedSource.code, unadoptedSourcePhase: 'Frontend'};
      report.push(evidence);
      console.log(JSON.stringify(evidence));
    }
    for (const file of sourceFiles) await rename(file, file + '.withheld');
    const args = [cli, '--mode', 'local', '--config-root', sourceDirectory, '--config-file', 'config.json'];
    const file = join(sourceDirectory, 'protected-alias.sql');
    const flags = ['--format', 'sql', '--program-file', basename(file)];
    if (canRead) {
      await writeFile(file, 'SELECT id FROM fixture.records');
      const checked = child([...args, 'check', ...flags, '--json'], root, env, action + '-check');
      assert.equal(JSON.parse(checked.stdout).report.verdict, 'verified');
      const compile = ['explain', ...flags];
      const cliPlan = JSON.parse(child([...args, ...compile, '--json'],
        root, env, action + '-plain-explain').stdout);
      const cliExplanation = JSON.parse(child([...args, ...compile, '--explanation-json'],
        root, env, action + '-explain').stdout);
      const sdkExplanation = JSON.parse(child(['--input-type=module', '-e', sdkOperation, root,
        'explain-source-sql', file], consumer, env, action + '-sdk-explain').stdout);
      for (const plan of [cliPlan, cliExplanation.plan, sdkExplanation.plan]) {
        assert.equal(plan.provider_io, 0);
        assert.equal(plan.compiled_plan_cid, sdkExplanation.plan.compiled_plan_cid);
        assert.deepEqual(plan.logical_map, sdkExplanation.plan.logical_map);
      }
      const sources = (view: {context: {items: Array<{kind: string; request_kind: string}>}}) =>
        view.context.items.filter(item => item.kind === 'source');
      assert.deepEqual(sources(cliExplanation), sources(sdkExplanation));
      assert.deepEqual(sources(cliExplanation).map(item => item.request_kind), ['direct']);
      const db = new DatabaseSync(journal, {readOnly: true});
      try {
        assert.equal(db.prepare("SELECT 1 FROM actql_records WHERE namespace = 'client_runs' LIMIT 1").get(), undefined);
      } finally {db.close();}
    } else {
      const observe = async (name: string) => {
        await writeFile(file, 'SELECT id FROM fixture.' + name);
        const label = 'protected-alias-' + name;
        const checked = JSON.parse(child([...args, 'check', ...flags, '--json'], root, env, label + '-check').stdout);
        assert.equal(checked.report.verdict, 'undetermined');
        assert.deepEqual(checked.report.reasons, []);
        assert.deepEqual(checked.report.requirements, []);
        const cli = ['--json', '--explanation-json'].map(presentation => {
          const refused = child([...args, 'explain', ...flags, presentation], root, env, label + presentation, 1);
          assert.equal(refused.stdout.trim(), '');
          assert.doesNotMatch(refused.stderr, /fixture[.](?:records|absent)|LocalBusinessOriginalUnavailable/u);
          return refused.stderr.trim();
        });
        const sdk = JSON.parse(child(['--input-type=module', '-e', sdkOperation, root, 'protected-alias', file],
          consumer, env, label + '-sdk').stdout);
        assert.deepEqual(checked.report.coverage, sdk.coverage);
        return {sdk, cli};
      };
      assert.deepEqual(await observe('records'), await observe('absent'));
      const db = new DatabaseSync(journal, {readOnly: true});
      try {
        assert.equal(db.prepare("SELECT 1 FROM actql_records WHERE namespace = 'client_runs' LIMIT 1").get(), undefined);
      } finally {db.close();}
    }
    child(['--input-type=module', '-e', sdkOperation, root, action, program], consumer, env, 'sdk-local-' + action);
  }
}

async function checkHttpsInitialRefusalDisclosure() {
  const {sourceFiles, remote} = await prepareHttpsSourceFixture('initial-refusal-disclosure', false, 1);
  const [left, right] = sourceFiles;
  const observed = remote('initial-refusal-disclosure', {left, right});
  report.push({case: 'initial-refusal-disclosure', ...JSON.parse(observed.stdout)});
}

async function checkHttpsFailedAcquisition() {
  const {sourceFiles, journal, remote} = await prepareHttpsSourceFixture('https-source-failed-acquisition');
  const unavailable = sourceFiles.at(-1);
  assert(unavailable);
  const withheld = unavailable + '.withheld';
  await rename(unavailable, withheld);
  const failed = remote('failed-submit');
  const original = inspectFailedOriginal(journal);
  const failedState = JSON.parse(failed.stdout);
  assert.equal(failedState.starts, 1);

  await rename(withheld, unavailable);
  const replay = remote('failed-replay');
  assert.notEqual(replay.pid, failed.pid);
  assert.deepEqual(JSON.parse(replay.stdout), {...failedState, starts: 0});
  assert.deepEqual(inspectFailedOriginal(journal), original);
}

async function checkHttpsFailedSecondSourceTable() {
  const {sourceFiles, journal, remote} = await prepareHttpsSourceFixture('https-source-missing-right-table');
  assert.equal(sourceFiles.length, 2);
  const [left, right] = sourceFiles;
  const databases = {left, right};
  async function renameRightTable(from: 'records' | 'missing_records', to: 'records' | 'missing_records') {
    const database = await DuckDBInstance.create(right, {storage_compatibility_version: 'v1.0.0'});
    try {
      const connection = await database.connect();
      try { await connection.run(`ALTER TABLE ${from} RENAME TO ${to}`); }
      finally { connection.closeSync(); }
    } finally { database.closeSync(); }
  }
  await renameRightTable('records', 'missing_records');
  const failed = remote('failed-submit', databases);
  const {provider, ...failedState} = JSON.parse(failed.stdout) as {
    provider: ReturnType<ReturnType<typeof observeTwoSourceProvider>['snapshot']>;
    ref: RunReference; runId: string; starts: number;
  };
  assert.equal(failedState.starts, 1);
  assert.deepEqual(provider.sourceProviderOpens, [left, right]);
  assert.equal(provider.sourceReadSessions, 1);
  assert.deepEqual([...new Set(provider.sourceReadCommands.map(command => command.database))], [left]);
  const original = inspectFailedOriginal(journal);

  await renameRightTable('missing_records', 'records');
  const replay = remote('failed-replay', databases);
  assert.notEqual(replay.pid, failed.pid);
  assert.deepEqual(JSON.parse(replay.stdout), {...failedState, starts: 0, provider: {
    sourceIo: 0, sourceReads: 0, sourceReadSessions: 0, sourceReadCommands: [], sourceProviderOpens: [],
  }});
  assert.deepEqual(inspectFailedOriginal(journal), original);
}

async function checkCancelledSaveReplay() {
  const environment = {...process.env,
    ACTQL_NATIVE_LOCAL_RUNTIME: await nativeLocalAdoptionRuntimeForTest(platformPackage)};
  const {cases, failures} = await runInstalledSaveCancellationReplay({root: scratch.path, consumer,
    binary: join(platformPackage, 'bin/actql-native-client'), environment,
    prepare: async producer => {
      const {root, sourceDirectory, journal, payloadDirectory, program} =
        await fixture('cancelled-save-from-' + producer, {cancellation: true, submissionTtlMs: 86_400_000});
      const options = ['--mode', 'local', '--config-root', sourceDirectory, '--config-file', 'config.json'];
      child([cli, ...options, 'adopt', '--json'], root, environment, 'adopt-cancelled-save');
      return {root, sourceDirectory, journal, payloadDirectory, options, input: basename(program)};
    },
    run: async (args, cwd) => {
      const step = child([cli, ...args], cwd, environment, 'cancelled-save-' + args[0]);
      return {pid: step.pid, code: step.status, signal: step.signal, stdout: step.stdout, stderr: step.stderr};
    }});
  report.push(...cases);
  if (failures.length) throw new AggregateError(failures, 'Installed cancelled Save recovery checks failed');
}

const terminalContentOperation = `
import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {createHash} from 'node:crypto';
import {createServer} from 'node:https';
import {join} from 'node:path';
import {connect} from '@actql/node';
import {getSubmissionAttempt} from '@actql/sdk';
const [directory, mode, phase, program, result, selection] = process.argv.slice(1);
const reference = name => join(directory, 'terminal-reference-' + name + '.json');
const epochCase = 'submission-epoch';
const epochPhase = selection === epochCase;
const geometryCase = selection === 'saved-result-geometry';
const observed = epochPhase && phase === 'read' ? JSON.parse(await readFile(reference(selection), 'utf8')) : undefined;
const realNow = Date.now;
if (observed) Date.now = () => Math.max(realNow(), observed.submissionRef.epoch.expiresAt + 1);
let server, host, starts = 0, client, denyResult = false;
const observe = operation => {if (operation === 'physical_start_reserved') starts++;};
const open = async () => {
  if (mode === 'local') {
    client = await connect({mode, owner: 'local', durability: 'durable',
      installation: {directory, authorization: {observe}}});
  } else {
    const {openInstalledRemoteHttpHost} = await import('@actql/local-node/http-host');
    const [account, key, cert] = await Promise.all(['source/account.json', 'host.key', 'host.crt']
      .map(name => readFile(join(directory, name))));
    const originalAccount = JSON.parse(account);
    const withoutResult = Buffer.from(JSON.stringify({...originalAccount,
      entries: originalAccount.entries.filter(entry => entry.entry_id !== 'result-main-read')}));
    host = await openInstalledRemoteHttpHost({directory,
      authenticate: header => header === 'Bearer terminal-test' ? 'operator' : undefined,
      authorization: {principal: 'operator', connection: 'cli', realization: 'source-free-values',
        currentAccount: principal => principal === 'operator' ? (denyResult ? withoutResult : account) : undefined, observe}});
    server = createServer({key, cert}, host.handler);
    await new Promise((resolve, reject) => {server.once('error', reject); server.listen(0, '127.0.0.1', resolve);});
    client = await connect({mode, endpoint: 'https://127.0.0.1:' + server.address().port + '/',
      token: 'terminal-test', durability: 'durable'});
  }
};
const run = async () => {
  if (phase === 'refuse-missing-journal') {
    await assert.rejects(open(), {code: 'LocalHostOpeningUnavailable'});
    assert.equal(client, undefined);
    assert.equal(host, undefined);
    assert.equal(starts, 0);
    console.log(JSON.stringify({starts}));
    return;
  }
  await open();
  const reopen = async name => {
    const {ref, submissionRef} = JSON.parse(await readFile(reference(name), 'utf8'));
    const lookup = await client.lookupSubmission(submissionRef);
    assert.equal(lookup.kind, 'ready');
    assert.deepEqual(lookup.admission.ref, ref);
    return await client.attach(ref);
  };
  let execution;
  let damaged;
  let expired;
  const indexRefusal = {code: 'ResultReadFailed', rowsYielded: 0};
  if (phase === 'submit') {
    const source = await readFile(program, 'utf8');
    const check = await client.check(JSON.parse(source), {kind: 'program', scope: 'bound_input'});
    assert.equal(check.outcome, 'completed');
    assert.equal(check.report.verdict, 'verified');
    const submissionRef = client.newSubmission({nonce: 'terminal-content-' + selection});
    const unused = epochPhase ? client.newSubmission({nonce: 'unused-original-epoch'}) : undefined;
    execution = await client.run(source, {format: 'json', submissionRef});
    await writeFile(reference(selection), JSON.stringify({ref: execution.ref, submissionRef, unused}), {flag: 'wx'});
  } else if (phase === 'read-corrupt-index') {
    damaged = await reopen('original');
    await assert.rejects(damaged.result(result).all(), indexRefusal);
    execution = await reopen('control');
  } else {
    execution = await reopen(selection);
    if (observed) {
      assert(Date.now() > observed.submissionRef.epoch.expiresAt);
      assert.deepEqual(observed.submissionRef.epoch, observed.unused.epoch);
      const source = await readFile(program, 'utf8');
      const absent = await client.lookupSubmission(observed.unused);
      assert.equal(absent.kind, 'unresolvable');
      await assert.rejects(client.run(source, {format: 'json', submissionRef: observed.unused}), error => {
        const attempt = getSubmissionAttempt(error);
        expired = {code: error.code, kind: attempt?.kind, reason: attempt?.reason};
        assert.equal(typeof expired.code, 'string');
        return true;
      });
      assert.deepEqual(await client.lookupSubmission(observed.unused), absent);
      const original = await client.lookupSubmission(observed.submissionRef);
      assert.equal(original.kind, 'ready');
      assert.deepEqual(original.admission.ref, execution.ref);
    }
  }
  const state = phase === 'read' && selection === 'ordered-result-dependencies'
    ? await execution.status() : await execution.wait();
  assert.equal(state.status, 'succeeded');
  if (selection === 'ordered-result-dependencies') {
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.equal(state.result_available, true);
    assert.equal(starts, phase === 'submit' ? 1 : 0);
    const results = {};
    for (const name of ['first', 'second']) {
      const selected = execution.result(name);
      results[name] = {
        rows: await selected.all(),
        artifact: (await selected.describe()).resultArtifactCid,
      };
    }
    console.log(JSON.stringify({ref: execution.ref, runId: state.run_id, revision: state.revision, starts, results}));
    return;
  }
  if (geometryCase) {
    assert.equal(state.control.physical_stop, 'confirmed');
    assert.equal(starts, phase === 'submit' ? 1 : 0);
    const summary = {ref: execution.ref, runId: state.run_id, starts};
    if (phase === 'submit') {
      console.log(JSON.stringify(summary));
      return;
    }
    const expected = JSON.parse(await readFile(join(directory, 'expected-results.json'), 'utf8'));
    const row = expected[result];
    assert(row);
    const selected = execution.result(result);
    const bytes = Buffer.byteLength(JSON.stringify(row));
    if (result === 'many') {
      await assert.rejects(selected.all({maxRowWireBytes: bytes - 1}),
        {code: 'ResultRowWireLimit', rowsYielded: 0});
    }
    const reader = selected.rows({maxRowWireBytes: bytes});
    const received = [];
    for await (const value of reader) received.push(value);
    assert.deepEqual(received, [row]);
    const artifact = (await selected.describe()).resultArtifactCid;
    const verifyRelease = async (attemptId, body) => {
      const delivered = await selected.deliveryAttempt(attemptId);
      assert.equal(delivered.kind, 'found');
      assert.equal(delivered.record?.state, 'succeeded');
      const receipt = delivered.hostReleaseReceipt;
      assert(receipt);
      assert.equal(receipt.run_definition_cid, execution.ref.runDefinitionCid);
      assert.equal(receipt.result_artifact_cid, artifact);
      assert.equal(receipt.result_name, result);
      assert.equal(receipt.delivered_byte_count, Buffer.byteLength(body));
      assert.equal(receipt.delivered_sha256, createHash('sha256').update(body).digest('hex'));
    };
    await verifyRelease(reader.attemptId, JSON.stringify(row) + '\\n');
    if (mode === 'remote' && result === 'many') {
      const wires = JSON.parse(await readFile(join(directory, 'expected-text-wires.json'), 'utf8'));
      const read = (format, attemptId) => fetch('https://127.0.0.1:' + server.address().port + '/actql/client/0.1/read', {
        method: 'POST', headers: {'content-type': 'application/json', authorization: 'Bearer terminal-test'},
        body: JSON.stringify({connection: {mode: 'remote', owner: 'remote', consentRefs: [], runners: []},
          ref: execution.ref, resultName: result, format, attemptId}),
        signal: AbortSignal.timeout(10000),
      });
      denyResult = true;
      try {
        await assert.rejects(selected.all(), {code: 'ResultAccessDenied', rowsYielded: 0});
        for (const format of ['json', 'csv']) {
          const denied = await read(format, 'geometry-denied-' + format);
          assert.equal(denied.status, 403);
          assert.deepEqual(await denied.json(), {code: 'ResultAccessDenied'});
        }
        assert.equal((await execution.status()).run_id, state.run_id);
      } finally { denyResult = false; }
      for (const format of ['json', 'csv']) {
        const attemptId = 'geometry-https-' + format;
        const response = await read(format, attemptId);
        assert.equal(response.status, 200);
        assert.equal(await response.text(), wires[format]);
        await verifyRelease(attemptId, wires[format]);
      }
    }
    assert.equal(starts, 0);
    console.log(JSON.stringify({...summary, artifact}));
    return;
  }
  const rows = await execution.result(result).all();
  if (damaged) {
    // A successful read from the neighboring Run must not repair the damaged index.
    await assert.rejects(damaged.result(result).all(), indexRefusal);
  }
  if (phase !== 'submit') assert.equal(starts, 0);
  const original = {ref: execution.ref, rows, starts, runId: epochPhase ? state.run_id : undefined};
  let renewed;
  if (observed) {
    const fresh = client.newSubmission({nonce: 'fresh-original-epoch'});
    assert(Date.now() < fresh.epoch.expiresAt);
    assert.notDeepEqual(fresh.epoch, observed.unused.epoch);
    const source = await readFile(program, 'utf8');
    const control = await client.run(source, {format: 'json', submissionRef: fresh});
    const controlState = await control.wait();
    assert.equal(controlState.status, 'succeeded');
    assert.notEqual(controlState.run_id, state.run_id);
    // A new Run creates its own availability receipt and expiry for the same content.
    const content = output => output.map(({name, content}) => [name, content.metadata.content_cid]);
    assert.deepEqual(content(await control.result(result).all()), content(rows));
    assert.equal(starts, 1);
    renewed = {runId: controlState.run_id, starts};
  }
  console.log(JSON.stringify({...original, expired, renewed}));
};
const failures = [];
try {
  await run();
} catch (error) {
  failures.push(error);
}
try {
  try {await client?.close();}
  finally {
    if (server) {
      server.closeAllConnections();
      await new Promise(resolve => server.close(resolve));
    }
    if (host) {
      const closed = await host.close();
      if (geometryCase) assert.deepEqual(closed, {pending: false});
    }
  }
} catch (error) {
  failures.push(error);
} finally {
  Date.now = realNow;
}
if (failures.length === 1) throw failures[0];
if (failures.length > 1) throw new AggregateError(failures, 'Terminal Content operation and cleanup failed');
`;

async function prepareTerminalContentFixture(mode: 'local' | 'remote', label: string,
  capacity?: {source: string; rows: number}) {
  const input = terminalMockScenario('terminal-content');
  const runtime = await nativeLocalAdoptionRuntimeForTest(platformPackage);
  assert(runtime);
  const directory = join(scratch.path, `${label}-${mode}`);
  const configurationDirectory = await writeFiniteValuesOperatorFixture({
    artifactDirectory: platformPackage, artifact, directory, resultName: input.result,
    numericRows: capacity?.rows,
  });
  const env: NodeJS.ProcessEnv = {...process.env, HOME: join(directory, 'home'), ACTQL_NATIVE_LOCAL_RUNTIME: runtime};
  child([cli, '--mode', 'local', '--config-root', configurationDirectory, '--config-file', 'config.json',
    'adopt', '--json'], directory, env, `${label}-adopt-${mode}`);
  if (mode === 'remote') {
    execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
      '-keyout', 'host.key', '-out', 'host.crt', '-days', '1', '-subj', '/CN=localhost',
      '-addext', 'subjectAltName=IP:127.0.0.1'], {cwd: directory, stdio: 'ignore', timeout: 15000});
    env.NODE_EXTRA_CA_CERTS = join(directory, 'host.crt');
  }
  const program = join(directory, input.path);
  await writeFile(program, capacity?.source ?? input.source, {flag: 'wx'});
  const run = (phase: 'submit' | 'read' | 'read-corrupt-index' | 'refuse-missing-journal', selection = 'original') =>
    child(['--input-type=module', '-e', terminalContentOperation, directory, mode, phase, program, input.result, selection],
      consumer, env, `${label}-${mode}-${phase}`);
  return {directory, configurationDirectory, program, run, env};
}

async function checkOrderedResultDependencies(entry: 'cli' | 'sdk' = 'cli') {
  const directory = join(scratch.path, 'ordered-result-dependencies');
  const names = ['first', 'second'];
  const source = await writeFiniteValuesOperatorFixture({
    artifactDirectory: platformPackage, artifact, directory, resultName: names[0], resultNames: names,
    resultFormats: ['jsonl'],
  });
  const runtime = await nativeLocalAdoptionRuntimeForTest(platformPackage);
  const env: NodeJS.ProcessEnv = {...process.env, HOME: join(directory, 'home'),
    ACTQL_NATIVE_LOCAL_RUNTIME: runtime};
  const native = (label: string, args: string[]) =>
    child([cli, '--mode', 'local', '--config-root', source, '--config-file', 'config.json',
      '--input-root', directory, ...args], directory, env, 'ordered-result-dependencies-' + label);
  const seed = {id: 'seed', inputs: {}, steps: [
    {as: 'rows', values: {schema: {id: {type: 'number', nullable: false}}, rows: [{id: 2}, {id: 1}]}},
  ], results: {
    ascending: {from: 'rows', fields: ['id'], order_by: [{id: 'asc'}]},
    descending: {from: 'rows', fields: ['id'], order_by: [{id: 'desc'}]},
  }};
  const stages = [seed, ...names.map((id, index) => ({
    id, inputs: {rows: {result: {stage: 'seed', result: index === 0 ? 'ascending' : 'descending'}}},
    steps: [{from: 'rows', select: ['id'], as: 'selected'}],
    results: {out: {from: 'selected', fields: ['id']}},
  }))];
  const results = Object.fromEntries(names.map(stage => [stage, {from: {stage, result: 'out'}}]));
  const program = join(directory, 'program.json');
  await writeFile(program, JSON.stringify({version: 'actql/0.1', id: 'ordered-result-dependencies', stages, results}));
  native('adopt', ['adopt', '--json']);
  const expectedRows = [['first', [1, 2]], ['second', [2, 1]]] as const;
  if (entry === 'sdk') {
    type OrderedResults = {
      ref: RunReference;
      runId: string;
      revision: number;
      starts: number;
      results: Record<string, {rows: {id: number}[]; artifact: string}>;
    };
    const sdk = (phase: 'submit' | 'read') =>
      child(['--input-type=module', '-e', terminalContentOperation, directory, 'local',
        phase, program, names[0], 'ordered-result-dependencies'],
      consumer, env, 'ordered-result-dependencies-sdk-' + phase);
    const submitted = sdk('submit');
    const before = JSON.parse(submitted.stdout) as OrderedResults;
    assert.equal(before.starts, 1);
    for (const [name, expected] of expectedRows) {
      assert.deepEqual(before.results[name].rows, expected.map(id => ({id})));
      assert.match(before.results[name].artifact, /^sha256:[0-9a-f]{64}$/u);
    }
    assert.notEqual(before.results.first.artifact, before.results.second.artifact);
    await rename(program, program + '.withheld');
    const read = sdk('read');
    assert.notEqual(read.pid, submitted.pid);
    const cold = JSON.parse(read.stdout) as OrderedResults;
    assert.equal(cold.starts, 0);
    assert.deepEqual(cold.ref, before.ref);
    assert.equal(cold.runId, before.runId);
    assert.equal(cold.revision, before.revision);
    assert.deepEqual(cold.results, before.results);
    return;
  }
  const execution = native('submit', ['run', program, '--format', 'json', '--json']);
  const state = JSON.parse(execution.stdout);
  assert.equal(state.status, 'succeeded');
  assert.equal(state.control.physical_stop, 'confirmed');
  for (const [name, expected] of expectedRows) {
    const read = native(name, ['result', state.run_id, '--result', name, '--format', 'jsonl']);
    assert.notEqual(read.pid, execution.pid);
    assert.deepEqual(read.stdout.trimEnd().split('\n').map(line => JSON.parse(line).id), expected);
  }
}

async function checkSavedResultReadGeometry() {
  const directory = join(scratch.path, 'saved-result-geometry');
  const payloads = {
    small: {payload: [true]},
    many: {
      left: Array.from({length: 4608}, (_, index) => index % 2),
      right: Array.from({length: 4096}, (_, index) => 1 - index % 2),
    },
    boundary: {payload: {text: '界'.repeat(2048)}},
  };
  assert(payloads.many.left.length + payloads.many.right.length > 8192);
  const names = Object.keys(payloads).sort();
  const expected = Object.fromEntries(Object.entries(payloads).map(([name, fields]) => [name,
    Object.fromEntries(Object.entries(fields).map(([field, value]) => [field, {$json: value}]))]));
  const csvCell = (value: string) => '"' + value.replaceAll('"', '""') + '"';
  const wideWires = {
    json: '[' + JSON.stringify(expected.many) + ']',
    csv: Object.keys(expected.many).map(csvCell).join(',') + '\n' +
      Object.values(expected.many).map(value => csvCell(JSON.stringify(value))).join(',') + '\n',
  };
  const stages = Object.entries(payloads).map(([id, fields]) => ({id, inputs: {}, steps: [
    {as: 'seed', values: {schema: {unit: {type: 'boolean', nullable: false}}, rows: [{unit: true}]}},
    {as: 'derived', derive: Object.fromEntries(Object.entries(fields).map(([field, value]) => [field,
      {typed_literal: {type: 'json', value: JSON.stringify(value)}}]))},
  ], results: {out: {from: 'derived', fields: Object.keys(fields)}}}));
  const results = Object.fromEntries(names.map(stage => [stage, {from: {stage, result: 'out'}}]));
  const program = join(directory, 'program.json');
  // Three saved bodies, one JSONL delivery per name and entry, four short
  // reads, and four additional CLI/HTTPS deliveries of the same wide body.
  const storeObjects = names.length + names.length * 3 + 4 + 4;
  const source = await writeFiniteValuesOperatorFixture({artifactDirectory: platformPackage, artifact,
    directory, resultName: 'small', resultNames: names, resultFormats: ['csv', 'json', 'jsonl'],
    resultBytes: 65536, storeObjects});
  const runtime = await nativeLocalAdoptionRuntimeForTest(platformPackage);
  const env: NodeJS.ProcessEnv = {...process.env, HOME: join(directory, 'home'),
    ACTQL_NATIVE_LOCAL_RUNTIME: runtime};
  const native = (label: string, args: string[], status = 0) =>
    child([cli, '--mode', 'local', '--config-root', source, '--config-file', 'config.json',
      '--input-root', directory, ...args], directory, env, `geometry-cli-${label}`, status);
  await writeFile(program, JSON.stringify({version: 'actql/0.1', id: 'saved-result-geometry', stages, results}));
  await writeFile(join(directory, 'expected-results.json'), JSON.stringify(expected));
  await writeFile(join(directory, 'expected-text-wires.json'), JSON.stringify(wideWires));
  native('adopt', ['adopt', '--json']);
  const sdk = (mode: 'local' | 'remote', phase: 'submit' | 'read', name: string) =>
    child(['--input-type=module', '-e', terminalContentOperation, directory, mode, phase, program,
      name, 'saved-result-geometry'], consumer, env, `geometry-${mode}-${phase}-${name}`);
  const submitted = sdk('local', 'submit', 'small');
  const original = JSON.parse(submitted.stdout) as {ref: RunReference; runId: string; starts: number};
  assert.equal(original.starts, 1);
  await rename(program, program + '.withheld');
  const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
  const journal = join(directory, stateDirectory, journalDatabaseFile);
  const manifest = inspectNamedResultManifest(journal, original.ref.runDefinitionCid);
  const artifacts = Object.fromEntries(names.map(name => [name, manifest.results[name].result_artifact_cid]));
  const retained = inspectCommittedSourceRun(journal);
  const handoff = JSON.parse(await readFile(join(directory, 'terminal-reference-saved-result-geometry.json'), 'utf8'));
  await writeFile(join(directory, 'ref.json'), JSON.stringify(handoff.ref));
  await writeFile(join(directory, 'submission.json'), JSON.stringify(handoff.submissionRef));
  const failures: Error[] = [];
  for (const [name, row] of Object.entries(expected)) {
    const args = ['read', '--ref-file', 'ref.json', '--submission-ref-file', 'submission.json',
      '--result-name', name, '--purpose', 'inspection'];
    const wire = JSON.stringify(row) + '\n';
    const bytes = Buffer.byteLength(wire);
    const wires = name === 'many' ? {jsonl: wire, ...wideWires} : {jsonl: wire};
    for (const [format, expectedWire] of Object.entries(wires)) {
      try {
        const read = [...args, '--format', format];
        let shortOutputPid: number | undefined;
        if (name === 'small' && format === 'jsonl') {
          const refused = native('small-output-one-byte-short', [...read,
            '--attempt-id', 'geometry-small-output-short', '--max-output-bytes', String(bytes - 1)], 1);
          assert.match(refused.stderr, /LocalReadPreparationRefused cause=Delivery\b/u);
          assert.equal(refused.stdout, '');
          assert.notEqual(refused.pid, submitted.pid);
          shortOutputPid = refused.pid;
        }
        if (name === 'many' && format === 'jsonl') {
          const refused = native('one-byte-short', [...read, '--attempt-id', 'geometry-row-short',
            '--max-output-bytes', String(bytes - 2)], 1);
          assert.match(refused.stderr, /LocalReadPreparationRefused cause=RowFrame/u);
          assert.equal(refused.stdout, '');
        }
        const delivered = native(name + '-' + format, [...read, '--attempt-id', 'geometry-' + name + '-' + format,
          '--max-output-bytes', String(format === 'jsonl' ? bytes : 65536)]);
        assert.equal(delivered.stdout, expectedWire);
        assert.notEqual(delivered.pid, submitted.pid);
        if (shortOutputPid !== undefined) assert.notEqual(delivered.pid, shortOutputPid);
      } catch (cause) {
        failures.push(new Error(`Saved ${name} Result through CLI in ${format}`, {cause}));
      }
    }
  }
  execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
    '-keyout', 'host.key', '-out', 'host.crt', '-days', '1', '-subj', '/CN=localhost',
    '-addext', 'subjectAltName=IP:127.0.0.1'], {cwd: directory, stdio: 'ignore', timeout: 15000});
  env.NODE_EXTRA_CA_CERTS = join(directory, 'host.crt');
  for (const name of Object.keys(payloads)) {
    for (const mode of ['local', 'remote'] as const) {
      try {
        const read = sdk(mode, 'read', name);
        assert.notEqual(read.pid, submitted.pid);
        assert.deepEqual(JSON.parse(read.stdout), {...original, starts: 0, artifact: artifacts[name]});
      } catch (cause) {
        failures.push(new Error(`Saved ${name} Result through ${mode}`, {cause}));
      }
    }
  }
  assertColdSourceRun(retained, inspectCommittedSourceRun(journal), names, true);
  assert.deepEqual(inspectNamedResultManifest(journal, original.ref.runDefinitionCid), manifest);
  if (failures.length > 0) throw new AggregateError(failures, 'Saved Result geometry comparisons failed');
}

async function checkTerminalSerializationCapacity() {
  const input = terminalMockScenario('terminal-content');
  const adoptedRows = 10001;
  const failures: Error[] = [];
  for (const rows of [10000, adoptedRows]) {
    const program = JSON.parse(input.source);
    const [values, serialization] = program.stages[0].steps;
    const valuesRows = Array.from({length: rows}, (_, index) => ({id: rows - index}));
    values.values.rows = valuesRows;
    const bytes = valuesRows.map(row => JSON.stringify(row) + '\n').join('');
    serialization.serialize.bounds = {max_rows: adoptedRows, max_bytes: 200000};
    const source = JSON.stringify(program);
    const verify = (answer: {row_count: number; size_bytes: number;
      content: {metadata: {content_cid: string}}}[]) => {
      assert.equal(answer.length, 1);
      assert.equal(answer[0].row_count, rows);
      assert.equal(answer[0].size_bytes, Buffer.byteLength(bytes));
      assert.equal(answer[0].content.metadata.content_cid,
        'sha256:' + createHash('sha256').update(bytes).digest('hex'));
    };
    const checkEntry = async (entry: 'cli' | 'sdk', label: string) => {
      const fixture = await prepareTerminalContentFixture('local', label, {source, rows: adoptedRows});
      const {directory, configurationDirectory, run, env} = fixture;
      const native = (phase: string, args: string[]) =>
        child([cli, '--mode', 'local', '--config-root', configurationDirectory,
          '--config-file', 'config.json', ...args], directory, env, label + '-' + phase);
      let readSaved: () => void;
      if (entry === 'cli') {
        const execution = native('submit', ['run', fixture.program, '--format', input.format, '--json']);
        const state = JSON.parse(execution.stdout);
        assert.equal(state.status, 'succeeded');
        const read = ['result', state.run_id, '--result', input.result, '--format', 'jsonl'];
        const original = JSON.parse(native('result', read).stdout);
        verify([original]);
        readSaved = () => {
          const cold = native('cold', read);
          assert.notEqual(cold.pid, execution.pid);
          assert.deepEqual(JSON.parse(cold.stdout), original);
          const saved = JSON.parse(native('status', ['status', state.run_id, '--json']).stdout);
          assert.equal(saved.run_id, state.run_id);
          assert.equal(saved.status, 'succeeded');
        };
      } else {
        const execution = run('submit');
        const original = JSON.parse(execution.stdout);
        verify(original.rows);
        assert.equal(original.starts, 1);
        readSaved = () => {
          const cold = run('read');
          assert.notEqual(cold.pid, execution.pid);
          assert.deepEqual(JSON.parse(cold.stdout), {...original, starts: 0});
        };
      }
      const {native: {run: {store_name: storeName}}} =
        JSON.parse(await readFile(join(configurationDirectory, 'run-installation.json'), 'utf8'));
      const store = join(directory, storeName);
      const contents = (await readdir(store)).filter(file => /^captured-content-[0-9a-f]{64}$/u.test(file));
      assert.equal(contents.length, 1);
      const holding = join(store, contents[0]);
      const original = await stat(holding, {bigint: true});
      await rename(fixture.program, fixture.program + '.withheld');
      readSaved();
      const cold = await stat(holding, {bigint: true});
      assert.deepEqual([cold.dev, cold.ino, cold.mtimeNs, cold.ctimeNs],
        [original.dev, original.ino, original.mtimeNs, original.ctimeNs]);
      assert.equal(await readFile(holding, 'utf8'), bytes);
      report.push({case: label, outcome: 'passed', rows, sizeBytes: Buffer.byteLength(bytes),
        contentCid: 'sha256:' + createHash('sha256').update(bytes).digest('hex')});
    };
    for (const entry of ['cli', 'sdk'] as const) {
      const label = `terminal-capacity-${rows}-${entry}`;
      try {
        await checkEntry(entry, label);
      } catch (error) {
        report.push({case: label, outcome: 'failed'});
        failures.push(new Error(label, {cause: error}));
      }
    }
  }
  if (failures.length > 0) throw new AggregateError(failures, 'Installed terminal serialization capacity');
}

async function checkExpiredSubmissionEpoch() {
  for (const mode of ['local', 'remote'] as const) {
    const {run} = await prepareTerminalContentFixture(mode, 'expired-submission');
    const live = run('submit', 'submission-epoch');
    const cold = run('read', 'submission-epoch');
    assert.notEqual(live.pid, cold.pid);
    const original = JSON.parse(live.stdout);
    const {expired, renewed, ...retained} = JSON.parse(cold.stdout);
    assert.equal(original.starts, 1);
    assert.equal(typeof expired.code, 'string');
    assert.deepEqual(retained, {...original, starts: 0});
    assert.notEqual(renewed.runId, original.runId);
    assert.equal(renewed.starts, 1);
  }
}

async function checkTerminalContent() {
  const variant = 'terminal-content';
  for (const mode of ['local', 'remote'] as const) {
    const {directory, configurationDirectory, program, run} = await prepareTerminalContentFixture(mode, variant);
    const original = run('submit');
    const answer = JSON.parse(original.stdout);
    checkTerminalMockRows(variant, answer.rows);
    const {native: {run: {store_name: storeName}}} =
      JSON.parse(await readFile(join(configurationDirectory, 'run-installation.json'), 'utf8'));
    const store = join(directory, storeName);
    const files = (await readdir(store)).filter(name => /^captured-content-[0-9a-f]{64}$/u.test(name));
    assert.equal(files.length, 1);
    const holding = join(store, files[0]);
    const originalHolding = await stat(holding, {bigint: true});
    const bytes = '{"id":1}\n{"id":2}\n';
    assert.equal(await readFile(holding, 'utf8'), bytes);
    const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
    const journal = join(directory, stateDirectory, journalDatabaseFile);
    const index = new DatabaseSync(journal, {readOnly: true});
    let originalIndexKey: string;
    try {
      const keys = index.prepare("SELECT record_key FROM actql_records WHERE namespace = 'public_index'").all();
      assert.equal(keys.length, 1);
      const key = keys[0]?.record_key;
      assert(typeof key === 'string');
      originalIndexKey = key;
    } finally { index.close(); }
    const control = JSON.parse(run('submit', 'control').stdout);
    assert.notDeepEqual(control.ref, answer.ref);
    checkTerminalMockRows(variant, control.rows);
    const originalJournal = await stat(journal, {bigint: true});
    const withheldJournal = journal + '.withheld';
    await rename(journal, withheldJournal);
    let refused;
    try {
      refused = run('refuse-missing-journal');
      await assert.rejects(stat(journal), {code: 'ENOENT'});
    } finally {
      await rename(withheldJournal, journal);
    }
    assert.deepEqual(JSON.parse(refused.stdout), {starts: 0});
    await rename(program, program + '.withheld');
    const cold = run('read');
    assert.equal(new Set([original.pid, refused.pid, cold.pid]).size, 3);
    assert.deepEqual(JSON.parse(cold.stdout), {...answer, starts: 0});
    const reopenedJournal = await stat(journal, {bigint: true});
    assert.deepEqual([reopenedJournal.dev, reopenedJournal.ino], [originalJournal.dev, originalJournal.ino]);
    const current = await stat(holding, {bigint: true});
    assert.deepEqual([current.dev, current.ino, current.mtimeNs, current.ctimeNs],
      [originalHolding.dev, originalHolding.ino, originalHolding.mtimeNs, originalHolding.ctimeNs]);
    assert.equal(await readFile(holding, 'utf8'), bytes);

    // Damage only the first Run's committed index while both Hosts are closed.
    const damaged = new DatabaseSync(journal);
    try {
      const update = damaged.prepare("UPDATE actql_records SET body = ? WHERE namespace = 'public_index' AND record_key = ?")
        .run(Buffer.from('[]'), originalIndexKey);
      assert.equal(update.changes, 1);
    } finally { damaged.close(); }
    const isolated = run('read-corrupt-index');
    assert.notEqual(isolated.pid, cold.pid);
    assert.deepEqual(JSON.parse(isolated.stdout), {...control, starts: 0});
  }
}

const pureProjectMockSdk = String.raw`
const [fixture, project, phase, handoff] = process.argv.slice(1);
const {runInstalledTerminalMockWorkflow} = await import(fixture);
const consumer = process.cwd();
process.chdir(project);
await runInstalledTerminalMockWorkflow(consumer, {
  phase, variant: 'terminal-infer', handoffPath: handoff, directory: project,
});
`;

async function checkPureProjectMockInfer() {
  const fixture = new URL('../adapters/host-node/fixtures/mock-project-terminal-public.mjs', import.meta.url).href;
  const root = join(scratch.path, 'pure-project-mock-infer');
  const original = terminalMockScenario('terminal-infer');
  await mkdir(root, {mode: 0o700});
  const check = async (entry: 'cli' | 'sdk') => {
    const project = join(root, entry);
    const home = join(root, entry + '-home');
    await mkdir(home, {mode: 0o700});
    const env: NodeJS.ProcessEnv = {...process.env, HOME: home};
    delete env.OPENAI_API_KEY;
    child([cli, 'init', '--template', 'churn-risk-mock', project], root, env, 'pure-mock-init-' + entry);
    const data = join(project, 'mock/data.json');
    const contents = await readFile(data);
    const program = join(project, original.path);
    await writeFile(program, original.source, {flag: 'wx'});
    const state = join(project, '.actql');
    const journal = join(state, localSqliteFormat.storeLocation.stateDirectory,
      localSqliteFormat.storeLocation.journalDatabaseFile);
    const writeCount = () => {
      const database = new DatabaseSync(journal, {readOnly: true});
      try {
        return database.prepare(`SELECT namespace, count(*) AS total FROM actql_records
          WHERE namespace IN ('client_model_call_originals', 'client_model_call_settlements', 'client_effect_row_receipt')
          GROUP BY namespace ORDER BY namespace`).all().map(row => ({...row}));
      } finally {database.close();}
    };
    const withdraw = async () => {
      await rename(program, program + '.withheld');
      const answers = join(project, 'mock/churn-risk.v1.answers.yaml');
      await rename(answers, answers + '.withheld');
    };
    let submitted, cold, modelRecords;
    if (entry === 'cli') {
      const configuration = join(project, 'actql.config.json');
      child([cli, ...projectInitialAdoptionArguments({configuration, stateDirectory: state})],
        project, env, 'pure-mock-cli-adopt');
      const native = (label: string, ...args: string[]) =>
        child([cli, '--mode', 'local', '--config', configuration, '--state-dir', state, ...args],
          project, env, 'pure-mock-cli-' + label);
      const issued = native('new', 'new-submission', '--request-id', 'pure-project-mock');
      await writeFile(join(project, 'submission.json'), issued.stdout, {flag: 'wx'});
      const input = ['--submission-ref-file', 'submission.json'];
      submitted = native('submit', 'run', original.path, '--format', original.format,
        '--operation-attempt-id', 'pure-project-mock', '--json', ...input);
      const completed = JSON.parse(submitted.stdout);
      assert.equal(completed.status, 'succeeded');
      assert.equal(completed.control.physical_stop, 'confirmed');
      const saved = JSON.parse(native('lookup', 'lookup-submission', ...input).stdout);
      assert.equal(saved.phase, 'ready');
      assert.deepEqual(saved.submissionRef, JSON.parse(issued.stdout));
      await writeFile(join(project, 'ref.json'), JSON.stringify(saved.ref), {flag: 'wx'});
      modelRecords = writeCount();
      await withdraw();
      cold = native('cold', 'read', '--ref-file', 'ref.json', ...input,
        '--result-name', original.result, '--purpose', 'cli-read', '--format', 'jsonl',
        '--attempt-id', 'pure-project-mock-cold', '--max-output-bytes', '65536');
      checkTerminalMockRows('terminal-infer', cold.stdout.trim().split('\n').map(row => JSON.parse(row)));
      const observed = JSON.parse(native('status', 'status', completed.run_id, '--json').stdout);
      assert.equal(observed.run_id, completed.run_id);
      assert.equal(observed.status, 'succeeded');
    } else {
      const handoff = join(project, 'terminal-infer-receipt.json');
      const sdk = (phase: 'capture' | 'recover') => child(['--input-type=module', '-e',
        pureProjectMockSdk, fixture, project, phase, handoff], consumer, env, 'pure-mock-sdk-' + phase);
      submitted = sdk('capture');
      modelRecords = writeCount();
      await withdraw();
      cold = sdk('recover');
    }
    assert.deepEqual(modelRecords, [
      {namespace: 'client_model_call_originals', total: original.modelStarts},
      {namespace: 'client_model_call_settlements', total: original.modelStarts},
    ]);
    assert.notEqual(submitted.pid, cold.pid);
    assert.deepEqual(writeCount(), modelRecords);
    assert.deepEqual(await readFile(data), contents);
    report.push({case: 'pure-project-mock-infer', entry, submitPid: submitted.pid, coldPid: cold.pid,
      modelStarts: original.modelStarts, coldModelStarts: 0, writes: 0});
  };
  const failures: Error[] = [];
  for (const entry of ['cli', 'sdk'] as const) {
    try {
      await check(entry);
    } catch (cause) {
      report.push({case: 'pure-project-mock-infer', entry, outcome: 'failed'});
      failures.push(new Error(`Pure Project Mock INFER (${entry})`, {cause}));
    }
  }
  if (failures.length) throw new AggregateError(failures, 'Installed Pure Project Mock INFER');
}

const dealReviewResultRefusalSdk = String.raw`
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {connect} from '@actql/node';
import {createHostObservationConnection} from '@actql/local-node/observation';

const [project, state, program, expected, problemWire, observer] = process.argv.slice(1);
const {workflowWorkObservation} = await import(observer);
const work = workflowWorkObservation({createObservation: createHostObservationConnection});
process.chdir(project);
let starts = 0;
const client = await connect({mode: 'local', profile: 'mock', installation: {
  directory: state, observation: work.connection,
  authorization: {observe(event) { if (event === 'physical_start_reserved') starts++; }},
}});
let receipt;
try {
  const source = await readFile(program, 'utf8');
  const check = await client.check(source, {kind: 'text', scope: 'bound_input', format: 'aql'});
  assert.equal(check.outcome, 'completed');
  assert.equal(check.report.verdict, 'verified');
  assert.equal(check.report.runnable.verdict, expected);
  assert.equal(starts, 0);
  const submissionRef = client.newSubmission({nonce: 'deal-review-' + expected});
  const options = {format: 'aql', submissionRef};
  if (expected === 'no') {
    const problem = JSON.parse(problemWire);
    assert.deepEqual(check.report.runnable.reasons.map(reason => reason.code), [problem.classification]);
    let initial;
    await assert.rejects(client.run(source, options), error => {
      assert.equal(error.code, 'SubmissionNotAccepted');
      initial = error.outcome;
      return true;
    });
    const saved = await client.lookupSubmission(submissionRef);
    assert.deepEqual(saved, initial);
    assert.equal(saved.kind, 'not_accepted');
    assert.deepEqual(saved.submissionRef, submissionRef);
    assert.deepEqual(saved.problem, problem);
    assert.equal(saved.admission, undefined);
    receipt = {check: expected, saved, starts};
  } else {
    const run = await client.run(source, options);
    const waiting = await run.wait();
    assert.equal(waiting.status, 'waiting_checkpoint');
    assert.equal(waiting.control?.physical_stop, 'confirmed');
    assert.equal(waiting.result_available, false);
    assert(waiting.checkpoint?.id);
    receipt = {check: expected, runId: waiting.run_id, status: waiting.status};
  }
} finally {await client.close();}
if (expected === 'no') {
  assert.equal(starts, 0);
  const observed = work.snapshot();
  assert.equal(observed.complete, true);
  assert.deepEqual([observed.sourceAcquisitionStarts, observed.modelCallStarts, observed.effectReplacementReturns], [0, 0, 0]);
  receipt.work = {sourceStarts: observed.sourceAcquisitionStarts, modelSends: observed.modelCallStarts};
}
console.log(JSON.stringify(receipt));
`;

async function checkDealReviewResultRefusal() {
  const fixture = 'deal-review-result-refusal';
  const effect = 'deal-review.aql', result = 'deal-review-result.aql';
  const problem = {code: 'ClientProgramUnsupported', classification: 'implementation_limit'};
  const observer = new URL('../adapters/host-node/fixtures/work-observation.fixture.mjs', import.meta.url).href;
  const runtime = await nativeLocalAdoptionRuntimeForTest(platformPackage);
  assert(runtime);
  const failures: Error[] = [];
  for (const entry of ['cli', 'sdk'] as const) {
    const label = fixture + '-' + entry;
    const project = join(scratch.path, label);
    const home = join(scratch.path, 'home-' + label);
    await mkdir(home, {mode: 0o700});
    const env: NodeJS.ProcessEnv = {...process.env, HOME: home, ACTQL_NATIVE_LOCAL_RUNTIME: runtime};
    const state = join(project, entry === 'cli' ? '.actql' : '.actql-node');
    const native = (step: string, args: string[], expected = 0): ReturnType<typeof child> =>
      child([cli, ...args], project, env, label + '-' + step, expected);
    const data = join(project, 'mock/data.json');
    let before: Buffer;
    try {
      child([cli, 'init', '--template', 'deal-review-mock', project], scratch.path, env, label + '-init');
      before = await readFile(data);
      const [prefix, update, ...extra] = (await readFile(join(project, effect), 'utf8'))
        .split("\n|> WHERE review.outcome = 'ok' AND review.value.changed\n");
      assert(update?.startsWith('|> RESULT updates\n|> EFFECT UPDATE salesforce.Opportunity\n') && extra.length === 0);
      const statement = prefix.trim().replace(/\s+/gu, ' ') + ' |> RESULT main';
      assert.equal(createHash('sha256').update(statement).digest('hex'),
        '69602d1c33200315338c05839f9ccd0c6e8d63dedad0e75c14ac1f3ea1e88287');
      await writeFile(join(project, result), statement, {flag: 'wx'});
    } catch (cause) {
      failures.push(new Error(label + ': initialize original project', {cause}));
      continue;
    }
    for (const [program, expected] of [[result, 'no'], [effect, 'yes']] as const) {
      try {
        let receipt: object;
        if (entry === 'sdk') {
          const response = child(['--input-type=module', '-e', dealReviewResultRefusalSdk,
            project, state, program, expected, JSON.stringify(problem), observer], consumer, env, label + '-' + expected);
          receipt = JSON.parse(response.stdout);
        } else {
          const args = [program, '--format', 'aql', '--json'];
          const checked = JSON.parse(native('check-' + expected, ['check', ...args]).stdout);
          assert.equal(checked.outcome, 'completed');
          assert.equal(checked.report.verdict, 'verified');
          assert.equal(checked.report.runnable.verdict, expected);
          if (expected === 'no') {
            assert.deepEqual(checked.report.runnable.reasons.map(({code}: {code: string}) => code), [problem.classification]);
            const issued = native('reference', ['new-submission', '--request-id', 'deal-review-result']);
            const file = 'deal-review-submission.json';
            await writeFile(join(project, file), issued.stdout, {flag: 'wx'});
            const selector = ['--submission-ref-file', file];
            const refused = native('submit', ['run', ...args, ...selector,
              '--operation-attempt-id', 'deal-review-result'], 1);
            assert.equal(refused.stdout, '');
            assert.equal(JSON.parse(refused.stderr).code, problem.code);
            const lookup = native('saved', ['lookup-submission', ...selector]);
            assert.notEqual(lookup.pid, refused.pid);
            const saved = JSON.parse(lookup.stdout);
            assert.equal(saved.phase, 'not_accepted');
            assert.deepEqual(saved.submissionRef, JSON.parse(issued.stdout));
            assert.deepEqual(saved.problem, problem);
            assert.equal(saved.ref, undefined);
            receipt = {check: expected, saved};
          } else {
            const waiting = JSON.parse(native('waiting', ['run', ...args, '--stop-before', 'commit']).stdout);
            assert.equal(waiting.status, 'waiting_checkpoint');
            assert.equal(waiting.control?.physical_stop, 'confirmed');
            assert.equal(waiting.result_available, false);
            assert(waiting.checkpoint?.checkpoint_id);
            receipt = {check: expected, runId: waiting.run_id, status: waiting.status};
          }
        }
        if (expected === 'no') {
          const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
          const journal: DatabaseSync = new DatabaseSync(join(state, stateDirectory, journalDatabaseFile), {readOnly: true});
          try {
            const records = journal.prepare(`SELECT revision, CAST(body AS TEXT) AS body
              FROM actql_records WHERE namespace = 'client_submitted_intents'`).all();
            assert.equal(records.length, 1);
            assert.equal(records[0].revision, 0);
            const original = JSON.parse(String(records[0].body));
            assert.equal(original.phase, 'preparation_failed');
            assert.deepEqual({code: original.preparation_problem_code, classification: original.preparation_problem_classification}, problem);
            assert.equal(original.run_admission, undefined);
            assert.equal(original.run_state_original, undefined);
            for (const namespace of ['client_runs', 'client_run_execution_decisions', 'client_lookup_activation_originals',
              'client_lookup_page_originals', 'client_model_call_originals', 'client_model_call_settlements',
              'client_effect_row_receipt', 'public_index']) {
              assert.equal(journal.prepare('SELECT count(*) AS total FROM actql_records WHERE namespace = ?')
                .get(namespace)?.total, 0, namespace);
            }
          } finally {journal.close();}
          Object.assign(receipt, {savedRuns: 0, savedStartDecisions: 0, savedModelAttempts: 0});
        }
        assert.deepEqual(await readFile(data), before);
        report.push({case: fixture, entry, program, ...receipt});
      } catch (cause) {
        failures.push(new Error(label + ': ' + program, {cause}));
      }
    }
  }
  if (failures.length) throw new AggregateError(failures, 'Installed deal-review Effect and RESULT limit');
}

const readOnlyEffectClient = String.raw`
import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {connect} from '@actql/node';
const [project, installation, profile, program, journal, handoff, phase, key, certificate] = process.argv.slice(1);
process.chdir(project);
const statement = await readFile(program, 'utf8');
let physicalStarts = 0;
const observe = event => { if (event === 'physical_start_reserved') physicalStarts++; };
let client, listener, host;
try {
  if (profile === 'https') {
    const {openInstalledRemoteHttpHost} = await import('@actql/local-node/http-host');
    const principal = 'numeric-operator';
    const account = await readFile(join(project, 'source/account.json'));
    host = await openInstalledRemoteHttpHost({directory: installation,
      authenticate: authorization => authorization === 'Bearer read-only-effect' ? principal : undefined,
      authorization: {principal, connection: 'cli', realization: 'source-free-values',
        currentAccount: subject => subject === principal ? account : undefined, observe}});
    listener = createServer({key: await readFile(key), cert: await readFile(certificate)}, host.handler);
    await new Promise((resolve, reject) => {
      listener.once('error', reject);
      listener.listen(0, '127.0.0.1', resolve);
    });
    client = await connect({mode: 'remote', durability: 'durable', token: 'read-only-effect',
      endpoint: 'https://127.0.0.1:' + listener.address().port + '/'});
  } else {
    client = await connect({mode: 'local', owner: 'local', durability: 'durable',
      ...(profile === 'mock' ? {profile} : {}), installation: {directory: installation, authorization: {observe}}});
  }
  const saved = phase === 'cold' ? JSON.parse(await readFile(handoff, 'utf8')) : {};
  const refused = {};
  for (const api of ['run', 'aql']) {
    const submissionRef = phase === 'cold' ? saved[api].submissionRef :
      client.newSubmission({nonce: 'read-only-effect-' + profile + '-' + api});
    const problem = {code: 'ACTQL_E_READ_ONLY_EFFECT', classification: 'operation_failed'};
    if (phase === 'cold') assert.deepEqual(await client.lookupSubmission(submissionRef), saved[api]);
    const operation = api === 'run'
      ? client.run(statement, {format: 'aql', readOnly: true, submissionRef})
      : client.aql(statement, undefined, {submissionRef}).all();
    await assert.rejects(operation, error => {
      assert.equal(error.code, 'SubmissionNotAccepted');
      assert.equal(error.outcome.kind, 'not_accepted');
      assert.deepEqual(error.outcome.problem, problem);
      assert.deepEqual(error.outcome.submissionRef, submissionRef);
      assert.equal(error.outcome.admission, undefined);
      refused[api] = error.outcome;
      return true;
    });
    assert.deepEqual(await client.lookupSubmission(submissionRef), refused[api]);
  }
  if (phase === 'cold') assert.deepEqual(refused, saved);
  else await writeFile(handoff, JSON.stringify(refused), {flag: 'wx'});
  assert.equal(physicalStarts, 0);
  const db = new DatabaseSync(journal, {readOnly: true});
  try {
    const count = db.prepare("SELECT count(*) AS n FROM actql_records WHERE namespace IN (" +
      "'client_runs', 'client_checkpoint_id_index', 'client_effect_ledger_entries', " +
      "'client_model_call_originals', 'client_model_call_settlements', 'client_effect_row_receipt')").get();
    assert.equal(count.n, 0);
  } finally { db.close(); }
  console.log(JSON.stringify({physicalStarts, approvals: 0, modelCalls: 0, writes: 0, refused}));
} finally {
  try {
    await client?.close();
  } finally {
    try {
      if (listener?.listening) {
        listener.closeAllConnections();
        await new Promise((resolve, reject) => listener.close(error => error ? reject(error) : resolve()));
      }
    } finally { await host?.close(); }
  }
}
`;

async function checkReadOnlyEffect(project: string, installation: string, profile: 'mock' | 'ordinary' | 'https',
  program: string, name: string, env: NodeJS.ProcessEnv, tls: string[] = []) {
  const journal = join(installation, localSqliteFormat.storeLocation.stateDirectory,
    localSqliteFormat.storeLocation.journalDatabaseFile);
  const handoff = join(project, 'read-only-effect-' + name + '-refusals.json');
  const run = (phase: 'initial' | 'cold') => child(['--input-type=module', '-e',
    readOnlyEffectClient, project, installation, profile, program, journal, handoff, phase, ...tls],
    consumer, env, 'read-only-effect-' + name + '-' + phase);
  const initial = run('initial'), cold = run('cold');
  assert.notEqual(initial.pid, cold.pid);
  report.push({case: 'read-only-effect', profile: name, initialPid: initial.pid, coldPid: cold.pid,
    ...JSON.parse(cold.stdout)});
}

async function checkReadOnlyMockEffect(name: 'mock' | 'adopted-mock') {
  const project = join(scratch.path, 'read-only-effect-' + name);
  const home = join(scratch.path, 'home-read-only-effect-' + name);
  await mkdir(home, {mode: 0o700});
  const runtime = await nativeLocalAdoptionRuntimeForTest(platformPackage);
  assert(runtime);
  const env = {...process.env, HOME: home, ACTQL_NATIVE_LOCAL_RUNTIME: runtime};
  child([cli, 'init', '--template', 'deal-review-mock', project],
    scratch.path, env, 'read-only-effect-init-' + name);
  const data = join(project, 'mock/data.json'), original = await readFile(data);
  const installation = join(project, '.actql');
  if (name === 'adopted-mock') {
    child([cli, ...projectInitialAdoptionArguments({
      configuration: join(project, 'actql.config.json'), stateDirectory: installation,
    })], project, env, 'read-only-effect-adopt-mock');
  }
  if (name === 'adopted-mock') {
    const statement = await readFile(join(project, 'deal-review.aql'), 'utf8');
    const command = child([cli, 'aql', '--json', statement], project, env, 'cli-read-only-effect', 1);
    assert.equal(command.stdout, '');
    assert.equal(JSON.parse(command.stderr).code, 'ACTQL_E_READ_ONLY_EFFECT');
    const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
    const journal = new DatabaseSync(join(installation, stateDirectory, journalDatabaseFile), {readOnly: true});
    try {
      assert.equal(journal.prepare(`SELECT 1 FROM actql_records WHERE namespace IN
        ('client_submitted_intents', 'client_runs', 'client_run_execution_decisions',
         'client_checkpoint_id_index', 'client_lookup_activation_originals', 'physical_objects',
         'client_model_call_originals', 'client_effect_row_receipt', 'public_index') LIMIT 1`).get(), undefined);
    } finally { journal.close(); }
    report.push({case: 'cli-read-only-effect', pid: command.pid, accepted: 0, starts: 0, writes: 0});
  }
  await checkReadOnlyEffect(project, installation, 'mock', join(project, 'deal-review.aql'), name, env);
  assert.deepEqual(await readFile(data), original);
}

const effectMappingQuery = 'SELECT o.id AS id, o.StageName, o.NextStep FROM salesforce.opportunities AS o';
const effectMappingUpdate = '|> ASSERT UNIQUE BY (id) |> RESULT updates |> EFFECT UPDATE ';
const defaultEffectMappingTarget = 'salesforce.Opportunity';
const effectMappingRuleMismatch = {code: 'ACTQL_E_EFFECT_MAPPING_RULE_MISMATCH', classification: 'operation_failed'};
const effectMappingRefusalCases = [
  {name: 'text', assignment: "StageName = 'Closed Won'", problem: effectMappingRuleMismatch},
  {name: 'wrong-type', assignment: 'StageName = 7', problem: effectMappingRuleMismatch},
  {name: 'null', assignment: 'StageName = NULL', problem: effectMappingRuleMismatch},
  {name: 'empty', where: 'WHERE FALSE', assignment: "StageName = 'Closed Won'", problem: effectMappingRuleMismatch},
  {name: 'unknown-field', assignment: "Nope = 'x'",
    problem: {code: 'ClientProgramUnsupported', classification: 'implementation_limit'}},
  {name: 'protected-target', target: 'salesforce.NonExistentObject', assignment: "StageName = 'Closed Won'",
    problem: {code: 'ClientProgramRejected', classification: 'operation_failed'}},
].map(({name, assignment, target, where, problem}) => {
  const protectedTarget = target !== undefined;
  return {
    name,
    input: [effectMappingQuery, where,
      effectMappingUpdate + `${target ?? defaultEffectMappingTarget} ID id SET (${assignment})`,
    ].filter(Boolean).join(' '),
    problem,
    runnable: {verdict: 'no', reasons: [{code: protectedTarget ? 'unresolved_protected' : 'implementation_limit'}]},
  };
});
const installedPrePlanRefusalSdk = String.raw`
import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {connect} from '@actql/node';
const [project, program, selector, phase, expectedJson] = process.argv.slice(1);
const {problem, runnable, explainRefusal, format = 'aql', parameters, profile = 'mock'} = JSON.parse(expectedJson);
process.chdir(project);
let starts = 0;
globalThis.fetch = () => assert.fail('Refused submission tried to use the network');
const client = await connect({mode: 'local', ...(profile === null ? {} : {profile}), installation: {directory: join(project, '.actql'),
  authorization: {observe(event) { if (event === 'physical_start_reserved') starts++; }}}});
let original;
try {
  const ref = phase === 'submit' ? client.newSubmission({nonce: 'effect-mapping-sdk'}) :
    JSON.parse(await readFile(selector, 'utf8'));
  if (phase === 'submit') {
    const input = await readFile(program, 'utf8');
    if (runnable) {
      const checked = await client.check(input, {kind: 'text', scope: 'bound_input', format, parameters});
      assert.deepEqual(checked.report?.runnable, runnable);
    }
    if (explainRefusal) {
      await assert.rejects(client.explain(input, {format, parameters}), {code: explainRefusal, status: 422});
    }
    await assert.rejects(client.run(input, {format, parameters, submissionRef: ref}), error => {
      assert.equal(error.code, 'SubmissionNotAccepted');
      original = error.outcome;
      return true;
    });
    await writeFile(selector, JSON.stringify(ref), {flag: 'wx'});
  }
  const saved = await client.lookupSubmission(ref);
  assert.equal(saved.kind, 'not_accepted');
  if (problem) assert.deepEqual(saved.problem, problem);
  assert.deepEqual(saved.submissionRef, ref);
  assert.equal(saved.admission, undefined);
  if (phase === 'submit') assert.deepEqual(saved, original);
  assert.equal(starts, 0);
  console.log(JSON.stringify({saved, starts}));
} finally {
  await client.close();
}
`;

async function checkEffectMappingRefusal(entry: 'cli' | 'sdk',
  scenario: typeof effectMappingRefusalCases[number]) {
  const label = 'effect-mapping-' + entry + '-' + scenario.name;
  const project = join(scratch.path, label);
  const runtime = await nativeLocalAdoptionRuntimeForTest(platformPackage);
  assert(runtime);
  const home = join(scratch.path, 'home-' + label);
  await mkdir(home, {mode: 0o700});
  const env = {...process.env, HOME: home, ACTQL_NATIVE_LOCAL_RUNTIME: runtime};
  child([cli, 'init', '--template', 'deal-review-mock', project], scratch.path, env, label + '-init');
  const input = 'mapping-refused.aql';
  const selector = 'submission.json';
  const data = join(project, 'mock/data.json');
  const before = await readFile(data);
  await writeFile(join(project, input), scenario.input, {flag: 'wx'});
  const native = (phase: string, args: string[], expected = 0) =>
    child([cli, ...args], project, env, label + '-' + phase, expected);
  const args = [input, '--format', 'aql', '--json'];
  if (entry === 'cli') {
    assert.deepEqual(JSON.parse(native('check', ['check', ...args]).stdout).report.runnable, scenario.runnable);
    const issued = native('reference', ['new-submission', '--request-id', 'effect-mapping-cli']);
    const ref = JSON.parse(issued.stdout);
    await writeFile(join(project, selector), issued.stdout, {flag: 'wx'});
    const reference = ['--submission-ref-file', selector];
    const initial = native('submit', ['run', ...args, ...reference, '--operation-attempt-id', 'effect-mapping-cli'], 1);
    assert.equal(initial.stdout, '');
    assert.equal(JSON.parse(initial.stderr).code, scenario.problem.code);
    const cold = native('cold', ['lookup-submission', ...reference]);
    assert.notEqual(initial.pid, cold.pid);
    const saved = JSON.parse(cold.stdout);
    assert.equal(saved.phase, 'not_accepted');
    assert.deepEqual(saved.problem, scenario.problem);
    assert.deepEqual(saved.submissionRef, ref);
    assert.equal(saved.ref, undefined);
  } else {
    const sdk = (phase: string) => child(['--input-type=module', '-e', installedPrePlanRefusalSdk,
      project, input, selector, phase, JSON.stringify(scenario)], consumer, env, label + '-' + phase);
    const initial = sdk('submit'), cold = sdk('cold');
    assert.notEqual(initial.pid, cold.pid);
    assert.deepEqual(JSON.parse(initial.stdout), JSON.parse(cold.stdout));
  }
  const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
  const journal = new DatabaseSync(join(project, '.actql', stateDirectory, journalDatabaseFile), {readOnly: true});
  try {
    assert.equal(journal.prepare(`SELECT count(*) AS n FROM actql_records
      WHERE namespace IN ('client_runs', 'client_run_execution_decisions', 'client_model_call_originals',
      'client_model_call_settlements', 'client_effect_ledger_entries', 'client_effect_row_receipt',
      'physical_objects', 'public_index', 'client_checkpoint_id_index')`).get()?.n, 0);
  } finally {
    journal.close();
  }
  assert.deepEqual(await readFile(data), before);
}

async function checkConfirmedSubmissionRefusalParity() {
  const runtime = await nativeLocalAdoptionRuntimeForTest(platformPackage);
  assert(runtime);
  const cases = [
    {name: 'syntax', source: 'SELECT ('},
    {name: 'parameters', source: 'SELECT 1 AS n', parameters: {unbound: 'invalid'}},
    {name: 'relation', source: 'SELECT id FROM missing.unregistered'},
  ] as const;
  const failures: Error[] = [];
  for (const selected of cases) {
    const label = 'confirmed-submission-refusal-' + selected.name;
    try {
      const project = join(scratch.path, label);
      const home = join(scratch.path, label + '-home');
      await mkdir(home, {mode: 0o700});
      const env: NodeJS.ProcessEnv = {...process.env, HOME: home, ACTQL_NATIVE_LOCAL_RUNTIME: runtime};
      child([cli, 'init', '--template', 'deal-review-mock', project], scratch.path, env, label + '-init');
      const native = (phase: string, args: readonly string[], status = 0): ReturnType<typeof child> =>
        child([cli, ...args], project, env, label + '-' + phase, status);
      const installation = join(project, '.actql');
      const data = join(project, 'mock/data.json');
      const originalData = await readFile(data);
      native('adopt', projectInitialAdoptionArguments({
        configuration: join(project, 'actql.config.json'), stateDirectory: installation,
      }));
      const document = 'rejected.sql';
      await writeFile(join(project, document), selected.source, {flag: 'wx'});
      const parameters = 'parameters' in selected ? selected.parameters : undefined;
      const parameterArgs = parameters ? ['--parameters-file', 'invalid-parameters.json'] : [];
      if (parameters) await writeFile(join(project, parameterArgs[1]), canonicalText(parameters), {flag: 'wx'});
      const command = ['run', '--program-file', document, '--format', 'sql', '--json', ...parameterArgs];
      const noReference = native('submit-without-reference', command, 1);
      assert.equal(noReference.stdout, '');
      const oldDiagnostic = JSON.parse(noReference.stderr);
      const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
      const journal = join(installation, stateDirectory, journalDatabaseFile);
      const records = () => {
        const db = new DatabaseSync(journal, {readOnly: true});
        try {
          assert.equal(db.prepare(`SELECT 1 FROM actql_records
            WHERE namespace IN ('client_runs', 'client_run_execution_decisions', 'client_lookup_activation_originals',
              'client_lookup_page_originals', 'physical_objects', 'client_model_call_originals',
              'client_effect_row_receipt', 'public_index', 'client_checkpoint_id_index') LIMIT 1`).get(), undefined);
          return db.prepare(`SELECT revision FROM actql_records
            WHERE namespace = 'client_submitted_intents' ORDER BY revision`).all();
        } finally { db.close(); }
      };
      assert.deepEqual(records(), []);
      const cliRef = 'cli-submission.json';
      const issued = native('issue', ['new-submission', '--request-id', label]);
      await writeFile(join(project, cliRef), issued.stdout, {flag: 'wx'});
      const reference = ['--submission-ref-file', cliRef];
      const attempt = [...command, ...reference, '--operation-attempt-id', label];
      const first = native('submit', attempt, 1);
      assert.equal(first.stdout, '');
      const observation = native('lookup', ['lookup-submission', ...reference]);
      assert.notEqual(observation.pid, first.pid);
      const saved = JSON.parse(observation.stdout);
      assert.equal(saved.phase, 'not_accepted');
      assert.deepEqual(saved.submissionRef, JSON.parse(issued.stdout));
      assert.equal(saved.ref, undefined);
      assert.equal(JSON.parse(first.stderr).code, saved.problem.code);
      const replay = native('replay', attempt, 1);
      assert.notEqual(replay.pid, first.pid);
      assert.equal(replay.stdout, '');
      assert.deepEqual(JSON.parse(replay.stderr), JSON.parse(first.stderr));
      assert.deepEqual(records().map(row => row.revision), [0]);

      const sdk = (phase: 'submit' | 'cold') => child(['--input-type=module', '-e',
        installedPrePlanRefusalSdk, project, document, 'sdk-submission.json', phase,
        JSON.stringify({format: 'sql', parameters})], consumer, env, label + '-sdk-' + phase);
      const sdkFirst = sdk('submit');
      const sdkCold = sdk('cold');
      assert.notEqual(sdkFirst.pid, sdkCold.pid);
      assert.deepEqual(JSON.parse(sdkFirst.stdout), JSON.parse(sdkCold.stdout));
      const sdkState = JSON.parse(sdkCold.stdout).saved;
      assert.deepEqual({kind: saved.phase, problem: saved.problem}, {kind: sdkState.kind, problem: sdkState.problem});
      assert.deepEqual(records().map(row => row.revision), [0, 0]);
      assert.deepEqual(await readFile(data), originalData);
      report.push({case: label, noReferenceCode: oldDiagnostic.code,
        outcome: {kind: saved.phase, problem: saved.problem}, cli: {firstPid: first.pid, coldPid: observation.pid},
        sdk: {firstPid: sdkFirst.pid, coldPid: sdkCold.pid}});
    } catch (cause) {
      failures.push(new Error(label, {cause}));
    }
  }
  if (failures.length > 0) throw new AggregateError(failures, 'Confirmed submission refusal parity');
}

async function checkProjectMultipleLookupResultRefusal() {
  const label = 'project-multiple-lookup-result-refusal';
  const {project, directory, configuration, env} = await prepareLocalProjectListing(label);
  const listing = (side: 'left' | 'right') => `SELECT c.path AS path FROM LIST_FILES(local, glob => '${side}-*') AS f ` +
    'JOIN local.contents AS c ON f.resource = c.resource AND f.version = c.version';
  const source = `WITH first_lookup AS (${listing('left')}), second_lookup AS (${listing('right')}) ` +
    'FROM first_lookup |> UNION ALL (FROM second_lookup)';
  const program = 'multiple-lookups.sql';
  await writeFile(join(project, program), source, {flag: 'wx'});
  await writeFile(join(project, 'data/left-source.txt'), 'left', {flag: 'wx'});
  await writeFile(join(project, 'data/right-source.txt'), 'right', {flag: 'wx'});
  const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
  const observe = () => {
    const db = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile), {readOnly: true});
    try {
      return db.prepare(`SELECT namespace, count(*) AS count FROM actql_records
        WHERE namespace IN ('client_runs', 'client_run_execution_decisions', 'physical_objects',
          'client_lookup_activation_originals', 'client_lookup_page_originals',
          'client_model_call_originals', 'client_model_call_settlements', 'public_index')
        GROUP BY namespace ORDER BY namespace`).all();
    } finally { db.close(); }
  };
  const baseline = observe();
  assert(!baseline.some(row => row.namespace === 'client_runs'));
  const cliRun = async () => {
    const native = (step: string, args: string[], exit = 0) =>
      child([cli, '--config', configuration, ...args], project, env, label + '-cli-' + step, exit);
    const file = 'cli-submission.json';
    const ref = native('ref', ['new-submission', '--request-id', label]);
    await writeFile(join(project, file), ref.stdout, {flag: 'wx'});
    const attempt = native('submit', ['run', '--format', 'sql', '--json', '--program-file', program,
      '--submission-ref-file', file, '--operation-attempt-id', label], 1);
    assert.equal(attempt.stdout, '');
    const lookup = native('lookup', ['lookup-submission', '--submission-ref-file', file]);
    const saved = JSON.parse(lookup.stdout);
    assert.notEqual(lookup.pid, attempt.pid);
    assert.equal(saved.phase, 'not_accepted');
    assert.equal(saved.admission, undefined);
    assert.deepEqual(saved.submissionRef, JSON.parse(ref.stdout));
    assert.equal(JSON.parse(attempt.stderr).code, saved.problem.code);
    return {kind: saved.phase, problem: saved.problem};
  };
  const sdkRun = async () => {
    const result = (phase: 'submit' | 'cold') => child(['--input-type=module', '-e', installedPrePlanRefusalSdk,
      project, program, 'sdk-submission.json', phase,
      JSON.stringify({format: 'sql', profile: null, explainRefusal: 'ClientProgramUnsupported'})],
      consumer, env, label + '-sdk-' + phase);
    const first = result('submit');
    const cold = result('cold');
    assert.notEqual(first.pid, cold.pid);
    assert.deepEqual(JSON.parse(first.stdout), JSON.parse(cold.stdout));
    const {saved: {kind, problem}} = JSON.parse(cold.stdout);
    return {kind, problem};
  };
  // Run both even if one public entry returns a different rejection.
  const results = await Promise.allSettled([cliRun(), sdkRun()]);
  assert.deepEqual(observe(), baseline);
  const failures = results.flatMap(result => result.status === 'rejected' ? [result.reason] : []);
  if (failures.length) throw new AggregateError(failures, 'Multiple Lookup Result refusal');
  for (const result of results) {
    assert.deepEqual(result, {status: 'fulfilled', value: {kind: 'not_accepted',
      problem: {code: 'ClientProgramUnsupported', classification: 'implementation_limit'}}});
  }
  report.push({case: label, sourceSha, cli: results[0], sdk: results[1], runs: 0});
}

async function checkCliPrePlanRefusal() {
  const runtime = await nativeLocalAdoptionRuntimeForTest(platformPackage);
  assert(runtime);
  const scenario = effectMappingRefusalCases.find(item => item.name === 'text');
  assert(scenario);
  const failures: Error[] = [];
  for (const profile of ['init', 'adopted'] as const) {
    const label = 'cli-pre-plan-refusal-' + profile;
    try {
      const project = join(scratch.path, label);
      const state = join(project, '.actql');
      const home = join(scratch.path, label + '-home');
      const env: NodeJS.ProcessEnv = {...process.env, HOME: home, ACTQL_NATIVE_LOCAL_RUNTIME: runtime};
      const native = (step: string, args: string[], status = 0): ReturnType<typeof child> =>
        child([cli, ...args], project, env, label + '-' + step, status);
      await mkdir(home, {mode: 0o700});
      child([cli, 'init', '--template', 'deal-review-mock', project], scratch.path, env, label + '-init');
      if (profile === 'adopted') {
        native('adopt', [...projectInitialAdoptionArguments({
          configuration: join(project, 'actql.config.json'), stateDirectory: state,
        }), '--json']);
      }
      const negative = 'mapping-refused.aql';
      await writeFile(join(project, negative), scenario.input, {flag: 'wx'});
      const data = join(project, 'mock/data.json');
      const beforeData = await readFile(data);
      const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
      const records = () => nativeCapacityRunRecords(join(state, stateDirectory, journalDatabaseFile));
      const beforeRecords = records();
      assert.deepEqual(beforeRecords, []);
      const negativeArgs = [negative, '--format', 'aql', '--json'];
      assert.deepEqual(JSON.parse(native('check-refusal', ['check', ...negativeArgs]).stdout).report.runnable,
        scenario.runnable);

      const reference = async (nonce: string) => {
        const issued = native(nonce + '-issue', ['new-submission', '--request-id', nonce]);
        const file = nonce + '-reference.json';
        await writeFile(join(project, file), issued.stdout, {flag: 'wx'});
        return {ref: JSON.parse(issued.stdout), args: ['--submission-ref-file', file]};
      };
      const first = native('refused-without-ref', ['run', ...negativeArgs], 1);
      assert.equal(first.stdout, '');
      assert.equal(JSON.parse(first.stderr).code, scenario.problem.code);
      assert.deepEqual(records(), beforeRecords, 'A reference-free refusal does not persist a submission');

      const rejected = await reference('rejected');
      const refused = native('refused-with-ref', ['run', ...negativeArgs, ...rejected.args,
        '--operation-attempt-id', 'refused-pre-plan'], 1);
      assert.equal(refused.stdout, '');
      assert.deepEqual(JSON.parse(refused.stderr), JSON.parse(first.stderr));
      const recorded = records();
      assert.deepEqual(recorded.map(row => [row.namespace, row.revision]), [['client_submitted_intents', 0]]);
      const cold = native('lookup-rejected', ['lookup-submission', ...rejected.args]);
      assert.notEqual(cold.pid, refused.pid);
      const saved = JSON.parse(cold.stdout);
      assert.equal(saved.phase, 'not_accepted');
      assert.deepEqual(saved.submissionRef, rejected.ref);
      assert.deepEqual(saved.problem, scenario.problem);
      assert.equal(saved.ref, undefined);
      assert.deepEqual(records(), recorded, 'Looking up a refusal starts no Run');

      const positiveArgs = ['deal-review.aql', '--format', 'aql', '--json'];
      const positive = JSON.parse(native('check-waiting', ['check', ...positiveArgs]).stdout);
      assert.equal(positive.report.runnable.verdict, 'yes');
      const accepted = await reference('accepted');
      const without = JSON.parse(native('waiting-without-ref', ['run', ...positiveArgs, '--stop-before', 'commit']).stdout);
      const withReference = JSON.parse(native('waiting-with-ref', ['run', ...positiveArgs, '--stop-before', 'commit',
        ...accepted.args, '--operation-attempt-id', 'accepted-pre-plan']).stdout);
      for (const waiting of [without, withReference]) {
        assert.equal(waiting.status, 'waiting_checkpoint');
        assert(waiting.checkpoint?.checkpoint_id);
        assert.equal(waiting.control?.physical_stop, 'confirmed');
      }
      assert.notEqual(without.run_id, withReference.run_id);
      const held = JSON.parse(native('lookup-accepted', ['lookup-submission', ...accepted.args]).stdout);
      assert.equal(held.phase, 'ready');
      assert.equal(held.requestId, withReference.run_id);
      assert.deepEqual(held.submissionRef, accepted.ref);
      assert.deepEqual(await readFile(data), beforeData);
      report.push({case: 'cli-pre-plan-refusal', profile, refusedPid: refused.pid, lookupPid: cold.pid,
        problem: saved.problem, savedRefusalRevision: recorded[0].revision,
        waitingRuns: [without.run_id, withReference.run_id]});
    } catch (cause) {
      failures.push(new Error(label, {cause}));
    }
  }
  if (failures.length) throw new AggregateError(failures, 'Installed CLI pre-Plan refusal checks failed');
}

async function checkOrderedMockFileEffect(modelCount: 2 | 3) {
  const fixture = nativeOrderedMockModelDeleteFixture(modelCount);
  const runtime = await nativeLocalAdoptionRuntimeForTest(platformPackage);
  assert(runtime);
  const entries = modelCount === 2 ? ['cli', 'sdk', 'sdk-return-refused'] as const : ['cli', 'sdk'] as const;
  for (const entry of entries) {
    const project = join(scratch.path, 'ordered-mock-effect-' + entry);
    const home = join(project, 'home');
    await mkdir(home, {recursive: true, mode: 0o700});
    for (const [file, body] of Object.entries(fixture.files)) {
      const destination = join(project, file);
      await mkdir(dirname(destination), {recursive: true, mode: 0o700});
      await writeFile(destination, body, {flag: 'wx'});
    }
    const state = join(project, '.actql');
    const journal = join(state, 'state/client.sqlite3');
    const target = join(project, 'mock/data.json');
    const handoff = join(project, 'effect-reference.json');
    const configuration = join(project, 'actql.config.json');
    const environment: NodeJS.ProcessEnv = {...process.env, HOME: home, ACTQL_NATIVE_LOCAL_RUNTIME: runtime};
    const observedEnvironment: NodeJS.ProcessEnv = {...environment,
      ACTQL_NATIVE_TIMINGS: '1', ACTQL_NATIVE_ACCEPTANCE_OBSERVATIONS: '1'};
    const native = async (operation: string, args: string[]) => {
      const command = [cli, '--mode', 'local', '--config', configuration, '--state-dir', state, ...args];
      const label = 'ordered-mock-native-' + operation;
      if (operation !== 'run' && operation !== 'approve') return child(command, project, environment, label);
      // Native intentionally drops diagnostics when its pipe is backpressured.
      // Keep the entire original stream and launcher trailer in the fixture's file.
      const stderrPath = join(project, label + '.stderr.log');
      const observed = await captureNativeMockCommand(process.execPath, command, {
        cwd: project, env: observedEnvironment, stderrPath,
        timeout: 15000, maxBuffer: 1048576, killSignal: 'SIGTERM',
      }).catch((cause: Error) => {
        report.push({label, stderrPath, ...cause});
        throw cause;
      });
      const {pid} = observed;
      assert(pid !== undefined && pid > 0);
      assert.throws(() => process.kill(pid, 0), {code: 'ESRCH'});
      report.push({label, status: 0, signal: null, ...observed});
      return {...observed, pid};
    };
    const nativeObservations = (stderr: string) =>
      nativeProjectAcceptanceObservations(nativeLauncherEnvelope(stderr, 'required').native);
    const sdk = (phase: 'submit' | 'approve' | 'cold' | 'refuse-source-return') => child(
      ['--input-type=module', '-e', directFileEffectOperation, project, phase, handoff,
        JSON.stringify({mockModelProject: true, countDelegateReplacements: entry !== 'sdk-return-refused',
          modelDocumentPath: fixture.programFile, format: 'json',
          resultName: fixture.resultName, expectedRows: fixture.rows}), 'local'],
      consumer, environment, 'ordered-mock-sdk-' + entry + '-' + phase);
    const count = (definition: string) => {
      const database = new DatabaseSync(journal, {readOnly: true});
      try {
        const attempts = database.prepare(`SELECT entry.record_key AS attempt, settled.revision,
          json_extract(CAST(settled.body AS TEXT), '$.scope_cid') AS scope,
          json_extract(json_extract(CAST(entry.body AS TEXT), '$.attempt'), '$.model_task_cid') AS task,
          json_extract(CAST(entry.body AS TEXT), '$.slot') AS slot,
          json_extract(CAST(entry.body AS TEXT), '$.dependency') AS dependency,
          (SELECT json_extract(leaf.value, '$.cid')
            FROM json_each(CAST(settled.body AS TEXT), '$.evidence') AS leaf
            WHERE json_extract(leaf.value, '$.role') = 'model_capture_bundle') AS bundle
          FROM actql_records AS entry LEFT JOIN actql_records AS settled
            ON settled.namespace = 'client_model_call_settlements' AND settled.record_key = entry.record_key
          WHERE entry.namespace = 'client_model_call_originals'
            AND json_extract(CAST(entry.body AS TEXT), '$.run_definition_cid') = ?
          ORDER BY entry.record_key`).all(definition);
        assert.equal(attempts.length, modelCount);
        assert.equal(new Set(attempts.map(row => row.scope)).size, modelCount);
        assert.equal(new Set(attempts.map(row => row.task)).size, 2);
        assert(attempts.every(row => typeof row.scope === 'string' && typeof row.task === 'string' &&
          row.slot === 0 && row.revision === 0));
        const independent = attempts.filter(row => row.dependency === null);
        assert.equal(independent.length, 1);
        const dependent = attempts.flatMap(row => typeof row.dependency === 'string'
          ? [{row, proof: JSON.parse(row.dependency)}] : []);
        assert.equal(dependent.length, modelCount - 1);
        let [producer] = independent;
        for (let stage = 1; stage < modelCount; stage++) {
          const consumers = dependent.filter(({proof}) => proof.ports[0]?.producer_scope_cid === producer.scope);
          assert.equal(consumers.length, 1);
          const [{row, proof}] = consumers;
          const port = requireDeclaredModelResultPort(proof, producer.scope, row.scope);
          assert.deepEqual(proof.producers, [{
            scope_cid: producer.scope,
            slots: [{attempt_cid: producer.attempt, bundle_cid: producer.bundle, raw_cid: null, slot: 0}],
          }]);
          assert.deepEqual([port.input, port.stage, port.step], [0, stage, 1]);
          if (stage > 1) assert.equal(row.task, producer.task);
          producer = row;
        }
        const writes = database.prepare(
          "SELECT count(*) AS rows FROM actql_records WHERE namespace = 'client_effect_row_receipt'",
        ).get()!.rows;
        return {attempts, writes};
      } finally { database.close(); }
    };
    child([cli, ...projectInitialAdoptionArguments({configuration, stateDirectory: state})],
      project, environment, 'ordered-mock-adopt-' + entry);
    const adopted = new DatabaseSync(journal, {readOnly: true});
    try {
      const selected = adopted.prepare(`SELECT CAST(body AS TEXT) AS body
        FROM actql_records WHERE namespace = 'client_local_settings'
        AND record_key = 'file:upstream-model-outputs.json' AND revision = 0`).get();
      assert.equal(selected?.body, fixture.files['mock/upstream-model-outputs.json']);
    } finally { adopted.close(); }
    if (entry === 'sdk-return-refused') {
      const result = sdk('refuse-source-return');
      assert.deepEqual(JSON.parse(result.stdout), {refusedReturns: 1});
      assert.equal(await readFile(target, 'utf8'), fixture.before);
      const database = new DatabaseSync(journal, {readOnly: true});
      try {
        const runs = database.prepare(
          "SELECT count(*) AS rows FROM actql_records WHERE namespace = 'client_runs'",
        ).get()!.rows;
        assert.equal(runs, 1);
        const records = database.prepare(`SELECT namespace, count(*) AS total FROM actql_records
          WHERE namespace IN ('client_model_call_originals', 'client_model_call_settlements',
            'client_effect_row_receipt') GROUP BY namespace ORDER BY namespace`).all();
        const modelOrEffect = records.reduce((sum, row) => sum + Number(row.total), 0);
        assert.equal(modelOrEffect, 0, JSON.stringify(records));
      } finally { database.close(); }
      report.push({case: 'ordered-mock-query-return-refused', sourceReturns: 1, modelAttempts: 0, writes: 0});
      continue;
    }
    let started, ref, runId: string, checkpoint: string;
    if (entry === 'cli') {
      const referenceFile = join(project, 'submission.json');
      const reference = await native('new-submission', ['new-submission', '--request-id', 'ordered-mock-effect']);
      const submissionRef = JSON.parse(reference.stdout);
      await writeFile(referenceFile, JSON.stringify(submissionRef), {flag: 'wx'});
      started = await native('run', ['run', fixture.programFile, '--format', 'aql-json', '--stop-before', 'commit',
        '--submission-ref-file', basename(referenceFile), '--operation-attempt-id', 'ordered-mock-effect']);
      const display = started.stdout.split('\n');
      assert(display.includes('Stored Effect Preview (read-only; not approval):'));
      assert(display.includes('  Effect: "delete"  Target: "connector://salesforce/Account"'));
      assert(display.includes('    Row: "001Acme"'));
      assert(display.includes('      After: {"state":"absent"}'));
      const [observed] = nativeObservations(started.stderr);
      assert.deepEqual(observed.events.map(event => event.tag),
        Array.from({length: modelCount}, () => [0, 1, 2]).flat());
      assert.equal(new Set(observed.events.filter(event => event.tag === 1).map(event => event.identity)).size, modelCount);
      const lookedUp = await native('lookup', ['lookup-submission', '--submission-ref-file', basename(referenceFile)]);
      const lookup = JSON.parse(lookedUp.stdout);
      assert.equal(lookup.phase, 'ready');
      ref = lookup.ref;
      runId = JSON.parse(display.find(line => line.startsWith('Run: '))!.slice(5));
      const saved = JSON.parse((await native('waiting', ['status', runId, '--json'])).stdout);
      assert.equal(saved.status, 'waiting_checkpoint');
      assert.equal(saved.run_id, runId);
      assert.equal(saved.result_available, false);
      checkpoint = saved.checkpoint.checkpoint_id;
      assert(display.includes(`  Original CID: ${JSON.stringify(saved.checkpoint.checkpoint_cid)}`));
      await writeFile(handoff, JSON.stringify({submissionRef, ref, runId, checkpoint}), {flag: 'wx'});
    } else {
      started = sdk('submit');
      const saved = JSON.parse(started.stdout);
      assert.equal(saved.state.status, 'waiting_checkpoint');
      ({ref, runId, checkpoint} = JSON.parse(await readFile(handoff, 'utf8')));
      assert.equal(saved.state.run_id, runId);
    }
    assert.equal(await readFile(target, 'utf8'), fixture.before);
    const before = count(ref.runDefinitionCid);
    assert.equal(before.writes, 0);
    const approved = entry === 'cli'
      ? await native('approve', ['approve', checkpoint, '--wait', '--json'])
      : sdk('approve');
    const response = JSON.parse(approved.stdout);
    const applied = entry === 'sdk' ? response.state : response;
    assert.equal(applied.status, 'succeeded');
    assert.equal(applied.run_id, runId);
    if (entry === 'cli') {
      const [observed] = nativeObservations(approved.stderr);
      assert.deepEqual(observed.events.map(event => event.tag), [5, 6, 7, 8, 9, 10, 11]);
    } else {
      assert.equal(response.replacements, 1);
    }
    const appliedFile = await readFile(target, 'utf8');
    assert.deepEqual(JSON.parse(appliedFile), fixture.after);
    const written = await stat(target, {bigint: true});
    const cold = sdk('cold');
    assert.equal(new Set([started.pid, approved.pid, cold.pid]).size, 3);
    const restored = JSON.parse(cold.stdout);
    assert.deepEqual(restored.ref, ref);
    assert.equal(restored.state.run_id, runId);
    assert.deepEqual(restored.rows, fixture.rows);
    assert.equal(restored.replacements, 0);
    assert.equal(await readFile(target, 'utf8'), appliedFile);
    assert.equal((await stat(target, {bigint: true})).ino, written.ino);
    assert.deepEqual(count(ref.runDefinitionCid), {attempts: before.attempts, writes: 1});
    report.push({case: 'ordered-mock-model-effect', entry, runId, modelAttempts: modelCount,
      beforeApprovalWrites: 0, writes: 1, coldAdds: 0, preview: entry === 'cli'});
  }
}

async function prepareDirectFileEffectHttpsAdoption(project: string, directory: string, home: string) {
  const {resultName} = effectDefinition.effect;
  const source = await writeFiniteValuesOperatorFixture({artifactDirectory: platformPackage, artifact, directory,
    configuredHttps: true, cancellation: true, resultName});
  const read = async (name: string) => JSON.parse(await readFile(join(source, name), 'utf8'));
  const [config, account, readInstallation, connections, catalog] = await Promise.all([
    read('config.json'), read('account.json'), read('read-installation.json'),
    readFile(join(project, 'connectors.json'), 'utf8'), readFile(join(project, 'mock/catalog.json'), 'utf8'),
  ]);
  const local = config.native.local;
  const attestation = 'key/initial-host-attestation';
  const connection = 'salesforce', resource = 'Account', realization = 'nullable-write';
  const submit = permission('https-effect-submit', realization, 'write');
  const targetPermission = (name: string, operation: string, outcome: 'allow' | 'delegate') =>
    ({...permission(name, resource, operation), outcome, connection: {any_of: [connection]}});
  // The HTTPS peer and the reviewer both use the same Account admitted before submission.
  account.entries = [
    permission('local-run', 'run', ['cancel', 'publish', 'read', 'resolve', 'submit']),
    submit,
    permission('local-sign', attestation, 'sign'),
    permission('result-updates-read', 'result/' + resultName, 'read'),
    targetPermission('mock-read', 'read', 'allow'),
    targetPermission('mock-update', 'effect', 'delegate'),
  ].sort((left, right) => left.entry_id.localeCompare(right.entry_id));
  local.source_file = 'config.json';
  local.effect_review_readers = [local.principal];
  local.initial_host_signing = {principal: local.principal, connection: local.connection, resource: attestation};
  config.native.source = {kind: 'declared_file', data_file: join(project, 'mock/data.json'), connections, catalog};
  const {data_policy_cids: _, ...resultRead} = readInstallation.native.result_read;
  readInstallation.native.result_read = {...resultRead, accepted_run_policy: true};
  const operator = join(home, '.config', 'actql');
  await mkdir(operator, {recursive: true, mode: 0o700});
  await Promise.all([
    ...Object.entries({'account.json': account, 'config.json': config, 'read-installation.json': readInstallation})
      .map(([name, body]) => writeFile(join(source, name), canonicalText(body), {mode: 0o600})),
    writeFile(join(operator, 'host.json'), canonicalText({version: 'actql-host/0.1'}), {mode: 0o600, flag: 'wx'}),
  ]);
  return {source, https: {connection: submit.connection.any_of[0], realization}};
}

async function checkDirectFileEffect(mode: 'local' | 'remote',
  approval: 'sdk' | 'cli' | 'crash' | 'source-failure' | 'cancel-request' | 'cancel-run'
    | 'cancel-prepared' | 'overlap' = 'sdk', decision?: 'permit' | 'reject',
  createFromSource?: ReturnType<typeof fileCreateMockProject>) {
  const name = createFromSource
    ? (createFromSource.model ? 'create-from-model-' : 'create-from-source-') + mode
    : decision === undefined
    ? approval === 'sdk' ? mode : approval + '-' + mode
    : 'decision-' + decision + '-' + mode;
  const project = join(scratch.path, 'direct-file-effect-' + name);
  const home = join(project, 'home');
  await mkdir(home, {recursive: true, mode: 0o700});
  const overlap = approval === 'overlap' ? overlappingResourceMockProject() : undefined;
  for (const [file, body] of Object.entries(overlap?.files ?? createFromSource?.files ?? effectFiles)) {
    const destination = join(project, file);
    await mkdir(dirname(destination), {recursive: true, mode: 0o700});
    await writeFile(destination, body, {flag: 'wx'});
  }
  const runtime = await nativeLocalAdoptionRuntimeForTest(platformPackage);
  assert(runtime);
  const environment: NodeJS.ProcessEnv = {...process.env, HOME: home, ACTQL_NATIVE_LOCAL_RUNTIME: runtime};
  const state = join(project, '.actql');
  let https;
  let adoption = [...projectInitialAdoptionArguments({
    configuration: join(project, 'actql.config.json'), stateDirectory: state,
  })];
  let lookupConfiguration = ['--mode', 'local', '--config', join(project, 'actql.config.json'), '--state-dir', state];
  if (mode === 'remote') {
    execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
      '-keyout', 'host.key', '-out', 'host.crt', '-days', '1', '-subj', '/CN=localhost',
      '-addext', 'subjectAltName=IP:127.0.0.1'], {cwd: project, stdio: 'ignore', timeout: 15000});
    environment.NODE_EXTRA_CA_CERTS = join(project, 'host.crt');
    const configured = await prepareDirectFileEffectHttpsAdoption(project, state, home);
    https = configured.https;
    lookupConfiguration = ['--mode', 'local', '--config-root', configured.source, '--config-file', 'config.json'];
    adoption = [...lookupConfiguration, 'adopt', '--initialize-signing', '--json'];
  }
  child([cli, ...adoption], project, environment, 'direct-file-effect-adopt');
  const target = join(project, 'mock/data.json');
  const handoffName = 'effect-reference.json';
  const handoff = join(project, handoffName);
  const cancellation = approval === 'cancel-request' || approval === 'cancel-run';
  const effectInput = overlap ? {
    documentPath: overlap.programFile, format: 'json', resultName: 'updates', overlappingTargets: true,
  } : createFromSource ? {
    ...(createFromSource.model
      ? {mockModelProject: true, modelDocumentPath: createFromSource.programFile, format: 'json',
        countDelegateReplacements: true}
      : {documentPath: createFromSource.programFile, format: 'aql-json'}),
    resultName: createFromSource.resultName, expectedRows: createFromSource.rows,
  } : {...effectDefinition.effect, decision, https, cancelRequestName: cancellation ? 'paused-file-effect' : undefined};
  const step = (phase: 'submit' | 'approve' | 'approve-crash' | 'recover' | 'cold' | 'fail-source' | 'cold-failed'
    | 'cancel-request' | 'cancel-run' | 'cold-cancelled' | 'prepare-crash' | 'cancel-prepared'
    | 'cold-prepared-cancelled', requestId = '') =>
    child(['--input-type=module', '-e', directFileEffectOperation, project, phase, handoff,
      JSON.stringify(effectInput), mode, requestId],
    consumer, environment, 'direct-file-effect-' + name + '-' + phase,
    phase === 'approve-crash' || phase === 'prepare-crash' ? 'SIGKILL' : 0);
  if (approval === 'cancel-prepared') {
    const first = step('prepare-crash');
    const lookup = () => JSON.parse(child([cli, ...lookupConfiguration, '--input-root', project,
      'lookup-submission', '--submission-ref-file', handoffName],
    project, environment, 'direct-file-effect-' + name + '-cli-lookup').stdout);
    const preparing = lookup();
    assert.equal(preparing.phase, 'preparing');
    const cancelled = step('cancel-prepared', preparing.requestId);
    const cold = step('cold-prepared-cancelled', preparing.requestId);
    const final = lookup();
    assert.equal(final.phase, 'preparation_failed');
    assert.deepEqual(final.problem, JSON.parse(cold.stdout).problem);
    assert.notEqual(cancelled.pid, first.pid);
    assert.notEqual(cold.pid, cancelled.pid);
    assert.deepEqual(JSON.parse(cold.stdout), JSON.parse(cancelled.stdout));
    assert.equal(await readFile(target, 'utf8'), effectBefore);
    return;
  }
  if (overlap) {
    const before = await effectTargetSnapshot(target);
    assert.equal(before.bytes, overlap.before);
    const first = step('submit');
    assert.deepEqual(await effectTargetSnapshot(target), before);
    const cold = step('cold-failed');
    assert.notEqual(cold.pid, first.pid);
    assert.deepEqual(JSON.parse(cold.stdout), JSON.parse(first.stdout));
    assert.deepEqual(await effectTargetSnapshot(target), before);
    await assert.rejects(stat(target + '.actql-write.lock'), {code: 'ENOENT'});
    return;
  }
  if (approval === 'source-failure') {
    const first = step('fail-source');
    assert.equal(await readFile(target + '.withheld', 'utf8'), effectBefore);
    const cold = step('cold-failed');
    assert.notEqual(cold.pid, first.pid);
    assert.deepEqual(JSON.parse(cold.stdout), JSON.parse(first.stdout));
    if (mode === 'local') {
      const {runId} = JSON.parse(await readFile(handoff, 'utf8'));
      const status = child([cli, '--mode', 'local', '--config', join(project, 'actql.config.json'),
        '--state-dir', state, 'status', runId, '--json'], project, environment, 'failed-file-effect-status');
      const saved = JSON.parse(status.stdout);
      assert.equal(saved.run_id, runId);
      assert.equal(saved.status, 'failed');
      assert.equal(saved.control.physical_stop, 'confirmed');
      assert.equal(saved.result_available, false);
      assert.equal(saved.terminal_error?.code, 'ACTQL_E_SOURCE_READ_UNAVAILABLE');
      assert.equal(saved.terminal_error?.message, 'LocalOriginalSourceWorkUnavailable:source-filesystem');
    }
    return;
  }
  const first = step('submit');
  assert.equal(await readFile(target, 'utf8'), createFromSource?.before ?? effectBefore);
  if (decision === 'reject') return;
  if (cancellation) {
    const cancelled = step(approval);
    const cold = step('cold-cancelled');
    assert.notEqual(cancelled.pid, first.pid);
    assert.notEqual(cold.pid, cancelled.pid);
    assert.deepEqual(JSON.parse(cancelled.stdout), JSON.parse(first.stdout));
    assert.deepEqual(JSON.parse(cold.stdout), JSON.parse(first.stdout));
    assert.equal(await readFile(target, 'utf8'), effectBefore);
    return;
  }
  let approved;
  if (approval === 'cli') {
    const {checkpoint} = JSON.parse(await readFile(handoff, 'utf8'));
    approved = child([cli, '--mode', 'local', '--config', join(project, 'actql.config.json'),
      '--state-dir', state, 'approve', checkpoint, '--wait', '--json'],
    project, environment, 'direct-file-effect-cli-approval');
    assert.equal(JSON.parse(approved.stdout).status, 'succeeded');
  } else if (approval === 'crash') {
    const stopped = step('approve-crash');
    assert.notEqual(stopped.pid, first.pid);
    assert.equal(await readFile(target, 'utf8'), effectAfter);
    const applied = await stat(target, {bigint: true});
    // Let the original 30-second execution claim expire naturally.
    await delay(31_000);
    approved = step('recover');
    assert.notEqual(approved.pid, stopped.pid);
    assert.deepEqual(JSON.parse(approved.stdout), JSON.parse(first.stdout));
    assert.equal((await stat(target, {bigint: true})).ino, applied.ino);
  } else {
    approved = step('approve');
    if (createFromSource?.model) {
      const submitted = JSON.parse(first.stdout);
      const applied = JSON.parse(approved.stdout);
      assert.equal(submitted.replacements, 0);
      assert.equal(applied.replacements, 1);
      assert.deepEqual(applied.ref, submitted.ref);
      assert.equal(applied.state.run_id, submitted.state.run_id);
      assert.deepEqual(applied.rows, createFromSource.rows);
    } else assert.deepEqual(JSON.parse(approved.stdout), JSON.parse(first.stdout));
  }
  assert.notEqual(approved.pid, first.pid);
  const applied = await readFile(target, 'utf8');
  if (createFromSource) createFromSource.assertCreatedFile(applied);
  else assert.equal(applied, effectAfter);
  const appliedFile = createFromSource ? await stat(target, {bigint: true}) : undefined;
  const database = join(state, 'state/client.sqlite3');
  const original = await stat(database);
  await rename(target, target + '.withheld');
  const cold = step('cold');
  assert.notEqual(cold.pid, approved.pid);
  if (createFromSource?.model) {
    const applied = JSON.parse(approved.stdout);
    const restored = JSON.parse(cold.stdout);
    assert.deepEqual(restored.ref, applied.ref);
    assert.equal(restored.state.run_id, applied.state.run_id);
    assert.equal(restored.replacements, 0);
    assert.deepEqual(restored.rows, applied.rows);
    const journal = new DatabaseSync(database, {readOnly: true});
    try {
      const counts = journal.prepare(`SELECT entry.record_key,
        (SELECT count(*) AS rows FROM actql_records AS settlement
          WHERE settlement.namespace = 'client_model_call_settlements'
            AND settlement.record_key = entry.record_key) AS settlements
        FROM actql_records AS entry
        WHERE entry.namespace = 'client_model_call_originals'
          AND json_extract(CAST(entry.body AS TEXT), '$.run_definition_cid') = ?`)
        .all(applied.ref.runDefinitionCid);
      assert.equal(counts.length, 1);
      assert.equal(counts[0].settlements, 1);
    } finally { journal.close(); }
  } else assert.deepEqual(JSON.parse(cold.stdout), JSON.parse(first.stdout));
  const reopened = await stat(database);
  assert.equal(reopened.dev, original.dev);
  assert.equal(reopened.ino, original.ino);
  assert.equal(await readFile(target + '.withheld', 'utf8'), applied);
  if (appliedFile) {
    await assert.rejects(stat(target), {code: 'ENOENT'});
    assert.equal((await stat(target + '.withheld', {bigint: true})).ino, appliedFile.ino);
  }
}

const projectRequestLookupRows = `SELECT namespace, record_key, revision, hex(body) AS body FROM actql_records
  WHERE namespace IN ('client_submitted_intents', 'client_runs', 'client_run_execution_decisions',
    'committed_result', 'public_index', 'publication_contract')
  ORDER BY namespace, record_key`;

type ProjectRequestLookupRow = {namespace: string; record_key: string; revision: number; body: string};

const projectRequestLookupClient = String.raw`
import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {DatabaseSync} from 'node:sqlite';
import {connect} from '@actql/node';
const [project, handoff, databasePath, snapshots] = process.argv.slice(1);
const {records, originals} = JSON.parse(await readFile(handoff, 'utf8'));
const database = new DatabaseSync(databasePath, {readOnly:true});
const rows = database.prepare(${JSON.stringify(projectRequestLookupRows)});
const saved = () => rows.all().map(row => ({...row}));
let starts = 0;
let refreshed, delivered;
process.chdir(project);
try {
  const client = await connect({mode:'local', owner:'local', durability:'durable', installation:{directory:'.actql',
    authorization:{observe(event) {if (event === 'physical_start_reserved') starts++;}}}});
  try {
    assert.deepEqual(saved(), originals, 'Opening the SDK keeps the original rows');
    for (const record of records) {
      const request = await client.lookupRequest(record.requestId);
      assert.equal(request.kind, 'found');
      assert.equal(request.requestId, record.requestId);
      assert.deepEqual(request.ref, record.ref);
      assert.deepEqual(saved(), originals, 'SDK request lookup is read-only');
      const lookup = await client.lookupSubmission(record.submissionRef);
      assert.equal(lookup.kind, 'ready');
      assert.deepEqual(lookup.admission.ref, record.ref);
      assert.deepEqual(saved(), originals, 'SDK submission lookup is read-only');
      const run = await client.attach(record.ref);
      assert.deepEqual(run.ref, record.ref);
      assert.deepEqual(saved(), originals, 'SDK attach is read-only');
      const state = await run.status();
      assert.equal(state.run_id, record.runId);
      assert.equal(state.status, record.status);
      assert.equal(state.control?.physical_stop, 'confirmed');
      assert.equal(state.result_available, record.status === 'succeeded');
      if (state.status === 'failed') {
        assert.deepEqual(saved(), originals, 'A failed Run has no Result availability to refresh');
        await assert.rejects(run.result('main').all(), {code:'ResultUnavailable', rowsYielded:0});
        assert.deepEqual(saved(), originals, 'A refused Result read changes no original');
        continue;
      }
      assert.equal(state.result_availability?.main?.state, 'available');
      refreshed = saved();
      const repeated = await run.status();
      const {updated_at: firstAt, result_availability: firstAvailability, ...firstState} = state;
      const {updated_at: repeatedAt, result_availability: repeatedAvailability, ...repeatedState} = repeated;
      assert.deepEqual(repeatedState, firstState);
      assert(Date.parse(repeatedAt) >= Date.parse(firstAt));
      assert.deepEqual(repeatedAvailability, {main:{...firstAvailability.main, observed_at:repeatedAt}});
      assert.deepEqual(saved(), refreshed, 'Equivalent status does not write another revision');
      assert.deepEqual(await run.result('main').all(), [{value:42}]);
      delivered = saved();
    }
  } finally {await client.close();}
  assert(refreshed && delivered);
  assert.deepEqual(saved(), delivered, 'SDK close does not change retained rows');
  assert.equal(starts, 0);
  await writeFile(snapshots, JSON.stringify({refreshed, delivered}), {flag:'wx'});
} finally {database.close();}
`;

async function checkProjectRequestLookup() {
  const project = join(scratch.path, 'project-request-lookup');
  const home = join(project, 'home'), data = join(project, 'data');
  await mkdir(data, {recursive:true, mode:0o700});
  await mkdir(home, {mode:0o700});
  const state = join(project, '.actql');
  const files = {
    'actql.config.json': canonicalText({version:'actql-config/0.1', connectors:'./connectors.json',
      model_tasks:'./model-tasks.json', state_dir:'./.actql'}),
    'model-tasks.json': canonicalText({version:'actql-model-tasks/0.1', tasks:{}, providers:{}}),
    'connectors.json': canonicalText({version:'actql-connectors/0.1', connections:{local:{connector:'local',
      root:'./data', tables:{records:{path:'records.csv', columns:{id:'int64', name:'string'}, key:['id']}}}}}),
    'data/records.csv': 'id,name\n1,A\n1,B\n',
    'failed.sql': 'SELECT id, name FROM local.records ORDER BY id\n',
    'success.sql': 'SELECT 42 AS value\n',
  };
  await Promise.all(Object.entries(files).map(([name, value]) => writeFile(join(project, name), value)));
  const env = {...process.env, HOME:home};
  const cliCall = (label: string, args: string[], expected = 0) =>
    child([cli, ...args], project, env, 'project-request-lookup-' + label, expected);
  cliCall('adopt', ['adopt']);
  const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
  const databasePath = join(state, stateDirectory, journalDatabaseFile);
  const database = new DatabaseSync(databasePath, {readOnly:true});
  try {
    const rows = database.prepare(projectRequestLookupRows);
    const saved = () => rows.all().map(row => ({...row})) as ProjectRequestLookupRow[];
    const before = saved();
    const issue = async (nonce: string, file: string) => {
      const issued = cliCall(nonce, ['new-submission', '--request-id', nonce]);
      await writeFile(join(project, file), issued.stdout, {flag:'wx'});
    };
    const byReference = (file: string) => JSON.parse(cliCall(file,
      ['lookup-submission', '--submission-ref-file', file]).stdout);
    const byRequest = (requestId: string, expected = 0) => cliCall('id', ['lookup-request', '--request-id', requestId], expected);
    await issue('original-unsubmitted', 'unsubmitted.json');
    const unsubmitted = byReference('unsubmitted.json');
    assert.deepEqual(saved(), before);
    assert.equal(unsubmitted.history, 'unresolved');
    assert.match(byRequest(unsubmitted.requestId, 1).stderr, /\bLocalRequestHistoryUnavailable\b/u);
    assert.deepEqual(saved(), before);

    const failed = cliCall('failed', ['run', 'failed.sql', '--format', 'sql', '--json',
      '--output', 'failed-result.jsonl'], 1);
    assert.match(failed.stderr, /reconcile with lookup-request; do not resend this operation/u);
    const failureId = failed.stderr.match(/originalSubmissionRequestId=(sha256:[a-f0-9]{64})/u)?.[1];
    assert(failureId);
    const failedState: RunState = JSON.parse(failed.stdout);
    assert.equal(failedState.run_id, failureId);
    assert.equal(failedState.status, 'failed');
    assert.equal(failedState.control?.physical_stop, 'confirmed');
    assert.equal(failedState.result_available, false);
    await assert.rejects(stat(join(project, 'failed-result.jsonl')), {code: 'ENOENT'});
    await issue('original-success', 'success.json');
    const success = cliCall('success', ['run', 'success.sql', '--format', 'sql', '--json',
      '--submission-ref-file', 'success.json', '--operation-attempt-id', 'original-success']);
    const successState = JSON.parse(success.stdout);
    assert.equal(successState.status, 'succeeded');
    const retained = saved();
    assert.equal(retained.filter(row => row.namespace === 'client_runs').length, 2);
    await rename(join(data, 'records.csv'), join(data, 'records.withheld'));
    const positive = byReference('success.json');
    assert.deepEqual(saved(), retained, 'CLI submission lookup is read-only');
    const records = [[failureId, failureId, 'failed', failed],
      [positive.requestId, successState.run_id, 'succeeded', success]] as const;
    const handoff = records.map(([requestId, runId, status, submitted]) => {
      const observed = byRequest(requestId);
      const original = JSON.parse(observed.stdout);
      assert.deepEqual(saved(), retained, 'CLI request lookup is read-only');
      const cold = byRequest(requestId);
      assert.deepEqual(saved(), retained, 'Cold CLI request lookup is read-only');
      assert.equal(original.phase, 'ready');
      assert.equal(original.requestId, requestId);
      assert.equal(new Set([submitted.pid, observed.pid, cold.pid]).size, 3);
      assert.deepEqual(JSON.parse(cold.stdout), original);
      if (status === 'succeeded') assert.deepEqual(original, positive);
      return {...original, status, runId};
    });
    const requestRecords = join(project, 'observed.json');
    const snapshots = join(project, 'sdk-snapshots.json');
    await writeFile(requestRecords, canonicalText({records:handoff, originals:retained}));
    const sdk = child(['--input-type=module', '-e', projectRequestLookupClient,
      project, requestRecords, databasePath, snapshots], consumer, env, 'project-request-lookup-sdk-cold');
    assert.notEqual(sdk.pid, failed.pid);
    assert.notEqual(sdk.pid, success.pid);
    const {refreshed, delivered}: {refreshed: ProjectRequestLookupRow[]; delivered: ProjectRequestLookupRow[]} =
      JSON.parse(await readFile(snapshots, 'utf8'));
    assertProjectRequestAvailability(retained, refreshed, positive.requestId);
    assertProjectRequestDelivery(refreshed, delivered, positive.ref.runDefinitionCid);
    assert.deepEqual(saved(), delivered);

    const nonce = 'same-source-different-format';
    await issue(nonce, 'same-source.json');
    const selection = ['--request-id', nonce, '--submission-ref-file', 'same-source.json',
      '--operation-attempt-id', 'same-source-submit', '--json'];
    const file = cliCall('same-source-file', ['run', 'success.sql', ...selection]);
    const originalRun = JSON.parse(file.stdout);
    assert.equal(originalRun.status, 'succeeded');
    assert.equal(originalRun.control?.physical_stop, 'confirmed');
    const afterFile = saved();
    const equivalent = cliCall('same-source-inline', ['run', '--source', files['success.sql'],
      '--format', 'aql-text', ...selection]);
    assert.notEqual(equivalent.pid, file.pid);
    const replayed = JSON.parse(equivalent.stdout);
    assert.equal(replayed.run_id, originalRun.run_id);
    assert.equal(replayed.status, originalRun.status);
    const afterReplay = saved();
    assert.deepEqual(afterReplay.filter(row => row.namespace === 'client_runs'),
      afterFile.filter(row => row.namespace === 'client_runs'));
    const conflict = cliCall('same-source-conflict', ['run', '--source', files['success.sql'],
      '--format', 'aql', ...selection], 1);
    assert.equal(conflict.stdout, '');
    assert.match(conflict.stderr, /\bLocalSubmissionIntentConflict\b/u);
    assert.deepEqual(saved(), afterReplay);
    const cold = JSON.parse(cliCall('same-source-cold', ['status', originalRun.run_id, '--json']).stdout);
    assert.equal(cold.run_id, originalRun.run_id);
    assert.equal(cold.status, 'succeeded');
  } finally {database.close();}
}

function assertProjectRequestAvailability(
  before: ProjectRequestLookupRow[], after: ProjectRequestLookupRow[], requestId: string,
) {
  const isOriginal = (row: ProjectRequestLookupRow) =>
    row.namespace === 'client_submitted_intents' && row.record_key === requestId;
  const original = before.find(isOriginal), refreshed = after.find(isOriginal);
  assert(original && refreshed, 'Status retains the original submission row');
  assert.equal(refreshed.revision, original.revision + 1);
  assert.deepEqual(after.filter(row => !isOriginal(row)), before.filter(row => !isOriginal(row)),
    'Status leaves every other original row unchanged');
}

function assertProjectRequestDelivery(
  before: ProjectRequestLookupRow[], after: ProjectRequestLookupRow[], definition: string,
) {
  const key = (row: ProjectRequestLookupRow) => row.namespace + '/' + row.record_key;
  const originals = new Set(before.map(key));
  assert.deepEqual(after.filter(row => originals.has(key(row))), before,
    'Delivery keeps the original submission, Run, execution decisions and publication bytes');
  const versions = new Set<string>();
  const deliveryVersions = ['actql-result-read-grant/0.1', 'actql-delivery-attempt/0.1',
    'actql-delivery-record/0.1', 'actql-result-delivery-receipt/0.1'];
  for (const row of after.filter(row => !originals.has(key(row)))) {
    assert.equal(row.namespace, 'publication_contract');
    const body = JSON.parse(Buffer.from(row.body, 'hex').toString('utf8'));
    assert(deliveryVersions.includes(body.version), body.version);
    if ('run_definition_cid' in body) assert.equal(body.run_definition_cid, definition);
    if ('result_name' in body) assert.equal(body.result_name, 'main');
    versions.add(body.version);
  }
  assert.deepEqual([...versions].sort(), deliveryVersions.sort());
}

const projectFileCancelObserver = String.raw`
import assert from 'node:assert/strict';
import {connect} from '@actql/node';
const [directory, reference, submitted, action] = process.argv.slice(1);
const ref = JSON.parse(reference);
let starts = 0;
const client = await connect({mode:'local', owner:'local', durability:'durable', installation:{directory,
  authorization:{observe(event) {if (event === 'physical_start_reserved') starts++;}}}});
try {
  const lookup = await client.lookupSubmission(JSON.parse(submitted));
  assert.equal(lookup.kind, 'ready');
  assert.deepEqual(lookup.admission.ref, ref);
  const run = await client.attach(ref);
  assert.deepEqual(run.ref, ref);
  const cancellation = action === 'cancel' ? await run.cancel() : undefined;
  const state = await run.status();
  assert.equal(state.result_available, false);
  if (action === 'cold') {
    await assert.rejects(run.result('main').all(), {code:'ResultUnavailable', rowsYielded:0});
  }
  assert.equal(starts, 0);
  console.log(JSON.stringify({pid:process.pid, ref, runId:state.run_id, status:state.status,
    stop:state.control?.physical_stop, cancellation:cancellation?.kind, starts}));
} finally {await client.close();}
`;

const projectFileCancelReadRace = String.raw`
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {connect} from '@actql/node';
const [project, databasePath, cancelAt, sql = 'SELECT COUNT(*) AS n FROM local.records'] = process.argv.slice(1);
const directory = join(project, '.actql');
const reader = ${JSON.stringify(projectFileCancelObserver)};
const starts = [];
let observations = 0, original, accepted, boundary, matchMiss, copyMiss, copyAttempted = false;
const client = await connect({mode:'local', owner:'local', durability:'durable', installation:{directory,
  authorization:{observe(event, detail) {if (event === 'physical_start_reserved') starts.push(detail.ref);}}}});
const submissionRef = client.newSubmission({nonce:'file-current-read-race'});
function observe(action) {
  const child = spawnSync(process.execPath, ['--input-type=module', '-e', reader,
    directory, JSON.stringify(starts[0]), JSON.stringify(submissionRef), action],
    {encoding:'utf8', timeout:15000});
  assert.ifError(child.error);
  assert.equal(child.status, 0, child.stderr);
  assert.notEqual(child.pid, process.pid);
  const state = JSON.parse(child.stdout);
  assert.equal(state.pid, child.pid);
  assert.deepEqual(state.ref, starts[0]);
  return state;
}
function selectRace(key, revision, selectedBoundary) {
  original = {key, revision:Number(revision)};
  boundary = selectedBoundary;
  if (cancelAt !== 'none') {
    accepted = observe('cancel');
    assert.equal(accepted.cancellation, 'accepted');
    assert.equal(accepted.stop, 'unknown', 'The live owner has not returned its work');
  }
}
const prepare = DatabaseSync.prototype.prepare;
let sawRetainedMatch = false;
DatabaseSync.prototype.prepare = function(sql) {
  const statement = Reflect.apply(prepare, this, [sql]);
  if (this.location() !== databasePath) return statement;
  const projectedHeader = sql.startsWith('SELECT record_key, revision, length(body) AS body_bytes FROM main.actql_records');
  const header = projectedHeader || sql.startsWith("SELECT revision, length(body), typeof(body) = 'blob' FROM actql_records");
  const exactCopy = sql.startsWith('SELECT body FROM main.actql_records') &&
    sql.includes('AND revision = ?3 AND length(body) = ?4');
  const exactMatch = sql.startsWith('SELECT 1 FROM main.actql_records') &&
    sql.includes('AND revision = ?3 AND length(body) = length(?4) AND body = ?4');
  // The pinned SDK uses the same exact guard in a batch with one guard and no body targets.
  const batchMatch = sql.startsWith('WITH wanted(ord,ns,k,cap) AS (SELECT NULL,NULL,NULL,NULL WHERE 0),guards(ns,k,rev,body) AS (VALUES (?,?,?,?)),matched(ok)') &&
    sql.includes('r.body IS NOT g.body');
  if (!header && !exactCopy && !exactMatch && !batchMatch) return statement;
  const database = this, iterate = statement.iterate;
  statement.iterate = function(...args) {
    const selected = args[0] === 'client_runs' && starts.length === 1;
    const retainedMatch = selected && (exactMatch || batchMatch) && !database.isTransaction;
    if (retainedMatch) sawRetainedMatch = true;
    const target = cancelAt === 'later' ? 2 : 1;
    const raceMatch = retainedMatch && !original && ++observations === target;
    if (raceMatch) {
      selectRace(args[1], args[2], batchMatch ? 'retained-batch' : 'retained-match');
      if (cancelAt === 'none') {
        // Change only a copy of the bound bytes. The stored row and its revision stay intact.
        args[3] = Uint8Array.from(args[3]);
        assert(args[3].byteLength > 0);
        args[3][0] ^= 1;
      }
    }
    const raceCopy = selected && exactCopy && !copyAttempted && args[1] === original?.key &&
      Number(args[2]) === original.revision && (boundary === 'header-copy' || cancelAt === 'none');
    if (raceCopy) {
      copyAttempted = true;
      // A failed retained guard alone can fall back to a valid fresh copy.
      // Without cancellation, make that real copy miss as well and keep the original Run unchanged.
      if (cancelAt === 'none') args[2] = BigInt(original.revision + 1);
    }
    const result = Reflect.apply(iterate, this, args);
    if (!selected || (!header && !raceCopy && !raceMatch)) return result;
    const next = result.next;
    result.next = function(...step) {
      const row = Reflect.apply(next, this, step);
      if (header && !sawRetainedMatch && !original && !database.isTransaction && !row.done &&
          ++observations === target) {
        selectRace(args[1], row.value[projectedHeader ? 1 : 0], 'header-copy');
      }
      if (raceCopy) copyMiss = row.done;
      if (raceMatch) matchMiss = batchMatch ? !row.done && row.value[0] === 0n : row.done;
      return row;
    };
    return result;
  };
  return statement;
};
try {
  const submit = client.run(sql,
    {format:'sql', submissionRef, signal:AbortSignal.timeout(15_000)});
  try {
    if (cancelAt === 'none') await assert.rejects(submit, {code:'SubmissionUnknown'});
    else assert.deepEqual((await submit).ref, starts[0]);
  } finally {DatabaseSync.prototype.prepare = prepare;}
  assert(original, 'The original Run must reach the selected SQLite observation');
  if (boundary !== 'header-copy') {
    assert.equal(matchMiss, true, 'SQLite must reject the retained revision and body match');
  }
  if (boundary === 'header-copy' || cancelAt === 'none') {
    assert.equal(copyMiss, true, 'The original header and its exact SQLite body read must disagree');
  }
  assert.equal(starts.length, 1);
  const lookup = await client.lookupSubmission(submissionRef);
  assert.equal(lookup.kind, 'ready');
  assert.deepEqual(lookup.admission.ref, starts[0]);
} finally {await client.close();}

const database = new DatabaseSync(databasePath, {readOnly:true});
try {
  const saved = database.prepare("SELECT namespace, record_key, revision, hex(body) AS body FROM actql_records " +
    "WHERE namespace IN ('client_runs','client_submitted_intents','client_run_execution_decisions','public_index','committed_result') " +
    "ORDER BY namespace,record_key");
  const before = saved.all();
  const runs = before.filter(row => row.namespace === 'client_runs');
  assert.equal(runs.length, 1);
  assert.equal(runs[0].record_key, original.key);
  assert.equal(before.filter(row => row.namespace === 'client_submitted_intents').length, 1);
  assert.equal(before.filter(row => row.namespace === 'public_index' || row.namespace === 'committed_result').length, 0);
  if (cancelAt === 'none') assert.equal(runs[0].revision, original.revision);
  else assert(runs[0].revision > original.revision);
  const cold = observe('cold');
  assert.equal(cold.status, cancelAt === 'none' ? 'needs_reconciliation' : 'cancelled');
  assert.equal(cold.stop, cancelAt === 'none' ? 'unknown' : 'confirmed');
  if (accepted) {
    assert.equal(cold.runId, accepted.runId);
    assert.notEqual(cold.pid, accepted.pid);
  }
  assert.deepEqual(saved.all(), before, 'Cold reads leave the original Run and start records unchanged');
  const savedDigest = createHash('sha256').update(JSON.stringify(before)).digest('hex');
  console.log(JSON.stringify({cancelAt, boundary, original, matchMiss, copyMiss, accepted, cold, starts:starts.length,
    publicRows:0, addedStarts:cold.starts, savedDigest}));
} finally {database.close();}
`;

async function checkProjectFileCancelReadRace() {
  for (const [cancelAt, large] of [['first', false], ['later', false], ['none', false], ['later', true]] as const) {
    const project = join(scratch.path, 'project-file-read-race-' + cancelAt + (large ? '-large-csv' : ''));
    const home = join(project, 'home'), data = join(project, 'data');
    await mkdir(home, {recursive:true, mode:0o700});
    await mkdir(data, {mode:0o700});
    const csv = large ? generatedProjectCsvRows(6000, 520).body :
      'id,name\n' + Array.from({length:4096}, (_, id) => id + ',row\n').join('');
    if (large) assert.equal(Buffer.byteLength(csv), 3_166_905);
    const columns = large ? {id:'int64', payload:'string', tag:'int64'} : {id:'int64', name:'string'};
    const files = {
      'actql.config.json': canonicalText({version:'actql-config/0.1', connectors:'./connectors.json',
        model_tasks:'./model-tasks.json', state_dir:'./.actql'}),
      'model-tasks.json': canonicalText({version:'actql-model-tasks/0.1', tasks:{}, providers:{}}),
      'connectors.json': canonicalText({version:'actql-connectors/0.1', connections:{local:{connector:'local',
        root:'./data', tables:{records:{path:'records.csv', columns, key:['id']}}}}}),
      'data/records.csv': csv,
    };
    await Promise.all(Object.entries(files).map(([name, value]) => writeFile(join(project, name), value)));
    const env = {...process.env, HOME:home};
    child([cli, 'adopt'], project, env, 'file-read-race-adopt-' + cancelAt);
    const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
    const databasePath = join(project, '.actql', stateDirectory, journalDatabaseFile);
    const sql = large ? ['SELECT tag, payload, COUNT(*) AS n FROM local.records GROUP BY tag, payload'] : [];
    const result = child(['--input-type=module', '-e', projectFileCancelReadRace, project, databasePath, cancelAt, ...sql],
      consumer, env, 'file-read-race-sdk-' + cancelAt + (large ? '-large-csv' : ''));
    const saved = JSON.parse(result.stdout);
    if (large) {
      const database = new DatabaseSync(databasePath, {readOnly: true});
      try { assertProjectCsvSourcesHaveNoBodies(database, saved.cold.ref.runDefinitionCid); }
      finally { database.close(); }
    }
    report.push({...saved, ...(large ? {sourceBytes: Buffer.byteLength(csv), sourceReservedBytes: 0} : {})});
  }
}

async function checkFirstLocalOpening() {
  await checkLocalOpening(join(scratch.path, 'first-local'));
  const empty = join(scratch.path, 'first-local-empty');
  await mkdir(empty, {mode: 0o700});
  await checkLocalOpening(empty);
  const occupied = join(scratch.path, 'first-local-occupied');
  await mkdir(occupied, {mode: 0o700});
  await writeFile(join(occupied, 'owned.txt'), 'keep this original');
  child(['--input-type=module', '-e', sdkOperation, occupied, 'refuse-populated-local'],
    consumer, process.env, 'refuse-populated-local');
  assert.deepEqual(await readdir(occupied), ['owned.txt']);
  assert.equal(await readFile(join(occupied, 'owned.txt'), 'utf8'), 'keep this original');
}

async function checkLocalOpening(root: string) {
  const run = (action: string) =>
    child(['--input-type=module', '-e', sdkOperation, root, action], consumer, process.env, action);
  const first = run('first-open-values');
  const database = join(root, 'state', 'client.sqlite3');
  const metadata = await stat(database);
  const cold = run('read-default-values');
  const current = await stat(database);
  assert.notEqual(cold.pid, first.pid);
  assert.deepEqual(JSON.parse(cold.stdout), JSON.parse(first.stdout));
  assert.equal(current.dev, metadata.dev);
  assert.equal(current.ino, metadata.ino);
}

function joinedCliApprovalJournal(project: string, run: RunReference, checkpoint: string) {
  const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
  const database = new DatabaseSync(join(project, stateDirectory, journalDatabaseFile), {readOnly: true});
  try {
    const saved = database.prepare(`SELECT revision,
        json_extract(CAST(body AS TEXT), '$.checkpoint') AS checkpoint
      FROM actql_records WHERE namespace = 'client_runs'
        AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?`)
      .get(run.runDefinitionCid) as {revision: number; checkpoint: string | null} | undefined;
    if (saved === undefined) return {outcome: 'run_record_missing'} as const;
    const pending = saved.checkpoint === null ? undefined : JSON.parse(saved.checkpoint) as {
      checkpoint: string;
      state: string;
      resolution_cid: string | null;
    };
    const original = pending === undefined ? undefined : JSON.parse(pending.checkpoint) as {checkpoint_id: string};
    const state = pending === undefined ? undefined : JSON.parse(pending.state) as RunState;
    const calls = database.prepare(`SELECT count(*) AS entries, count(settled.record_key) AS settlements
      FROM actql_records AS entry LEFT JOIN actql_records AS settled
      ON settled.namespace = 'client_model_call_settlements' AND settled.record_key = entry.record_key
      WHERE entry.namespace = 'client_model_call_originals'
        AND json_extract(CAST(entry.body AS TEXT), '$.run_definition_cid') = ?`)
      .get(run.runDefinitionCid) as {entries: number; settlements: number};
    return {outcome: 'observed' as const, revision: saved.revision, status: state?.status,
      sameCheckpoint: original?.checkpoint_id === checkpoint,
      retainedResolution: pending?.resolution_cid != null, ...calls};
  } finally {
    database.close();
  }
}

async function checkJoinedModelClient(mode: 'local' | 'remote', scenario: 'allow' | 'approval' | 'reply-loss' |
  'dependent-allow' | 'dependent-approval' = 'allow') {
  const requireModelApproval = scenario === 'approval' || scenario === 'dependent-approval';
  const serial = scenario === 'dependent-allow' || scenario === 'dependent-approval';
  const replyLoss = scenario === 'reply-loss';
  const suffix = scenario === 'allow' ? '' : '-' + scenario;
  const inputs = await installedModelInputs(modelContext, 'joined-model-' + mode + suffix, 16, ['answer']);
  const {root, environment} = inputs;
  const independent = !replyLoss && !serial;
  const evidence = await observeInstalledModel({...inputs, joinedFile: independent, standardProviderPair: independent,
    dependent: replyLoss ? 'lost-reply' : serial ? 'completed' : null,
    installedClientJoin: {
      adopt: project => adoptInstalledModelClient(project, platformPackage, environment, mode === 'remote', {requireModelApproval}),
      async verify(project, certificate, fixture, providerCalls) {
        const program = join(root, 'program.json');
        const handoff = join(root, 'original.json');
        await writeFile(program, canonicalText(fixture.program));
        const invoke = (phase: JoinedModelPhase, path: string) =>
          invokeJoinedModelClient(consumer, project, mode, certificate, environment, phase, path);
        const file = join(project, 'source-data.json');
        if (replyLoss) {
          const fresh = await invoke('submit-reply-loss', program);
          assert.equal(fresh.original.clientClose, 'returned');
          assert.deepEqual(fresh.original.hostClose, mode === 'remote' ? {pending: false} : undefined);
          assert.equal(providerCalls(), 2);
          const original = retainedDependentModelPrefix(project, fresh.original.ref);
          await writeFile(handoff, canonicalText(fresh.original));
          await rename(file, file + '.withheld');
          const cold = await invoke('saved-reply-loss', handoff);
          assert.notEqual(cold.pid, fresh.pid);
          assert.deepEqual(cold.original, fresh.original);
          assert.deepEqual(retainedDependentModelPrefix(project, cold.original.ref), original);
          assert.equal(providerCalls(), 2);
          return {fresh, cold, original};
        }
        if (requireModelApproval) {
          const waiting = await invoke('submit-for-approval', program);
          assert.equal(waiting.original.status, 'waiting_checkpoint');
          assert.equal(providerCalls(), 0);
          await writeFile(handoff, canonicalText(waiting.original));
          await rename(file, file + '.withheld');
          let resumed;
          let cliApproval: {checkpoint: string; pid: number; elapsed: number} | undefined;
          let remoteApproval: typeof cliApproval;
          try {
            if (mode === 'local') {
              const checkpoint = waiting.original.checkpoint;
              assert(checkpoint);
              const started = performance.now();
              const runtime = await nativeLocalAdoptionRuntimeForTest(platformPackage);
              assert(runtime);
              const decision = execFileAsync(process.execPath, [cli, '--mode', 'local',
                '--config-root', join(project, 'source'), '--config-file', 'config.json',
                'approve', checkpoint, '--signer', 'direct-model-reviewer', '--wait', '--json'],
              {cwd: root, timeout: 90000,
                env: {...environment, ACTQL_NATIVE_LOCAL_RUNTIME: runtime, NODE_EXTRA_CA_CERTS: certificate}});
              const {stdout} = await decision.catch(error => {
                let journal: ReturnType<typeof joinedCliApprovalJournal> | {outcome: 'unavailable'};
                try {
                  journal = joinedCliApprovalJournal(project, waiting.original.ref, checkpoint);
                } catch {
                  journal = {outcome: 'unavailable'};
                }
                const evidence = {joinedCliApproval: journal, providerCalls: providerCalls()};
                report.push(evidence);
                console.error(JSON.stringify(evidence));
                throw error;
              });
              assert(decision.child.pid);
              const next = JSON.parse(stdout);
              assert.equal(next.run_id, waiting.original.runId);
              assert.equal(next.status, 'waiting_checkpoint');
              const nextCheckpoint = next.checkpoint.checkpoint_id;
              assert.equal(typeof nextCheckpoint, 'string');
              assert.notEqual(nextCheckpoint, checkpoint);
              assert.equal(providerCalls(), 1);
              cliApproval = {checkpoint, pid: decision.child.pid, elapsed: Math.round(performance.now() - started)};
              await writeFile(handoff, canonicalText({...waiting.original, checkpoint: nextCheckpoint}));
            } else if (serial) {
              const first = await invoke('approve-saved-first', handoff);
              const checkpoint = waiting.original.checkpoint;
              assert(checkpoint && first.original.checkpoint && first.original.approvalMilliseconds);
              assert.equal(first.original.status, 'waiting_checkpoint');
              assert.deepEqual(first.original.approved, [checkpoint]);
              assert.equal(first.original.approvalMilliseconds.length, 1);
              assert.deepEqual(first.original.ref, waiting.original.ref);
              assert.equal(first.original.runId, waiting.original.runId);
              assert.equal(providerCalls(), 1);
              remoteApproval = {checkpoint, pid: first.pid, elapsed: first.original.approvalMilliseconds[0]};
              await writeFile(handoff, canonicalText({...waiting.original, checkpoint: first.original.checkpoint}));
            }
            resumed = await invoke('approve-saved', handoff);
          } catch (error) {
            report.push({modelWaiting: {pid: waiting.pid, runId: waiting.original.runId, checkpoint: waiting.original.checkpoint},
              sourceWithheld: true, providerCalls: providerCalls()});
            throw error;
          }
          const {approved, approvalMilliseconds, ...result} = resumed.original;
          const firstApproval = cliApproval ?? remoteApproval;
          const checkpoints = [...(firstApproval ? [firstApproval.checkpoint] : []), ...(approved ?? [])];
          const durations = [...(firstApproval ? [firstApproval.elapsed] : []), ...(approvalMilliseconds ?? [])];
          assert.equal(checkpoints.length, 2);
          assert.equal(new Set(checkpoints).size, 2);
          assert.equal(durations.length, 2);
          assert.deepEqual(result.rows, fixture.expectedRows);
          assert.equal(result.runId, waiting.original.runId);
          assert.deepEqual(result.ref, waiting.original.ref);
          assert.equal(providerCalls(), 2);
          const cold = await invoke('saved', handoff);
          const processes = [waiting.pid, resumed.pid, cold.pid, ...(firstApproval ? [firstApproval.pid] : [])];
          assert.equal(new Set(processes).size, processes.length);
          assert.deepEqual(cold.original, result);
          assert.equal(providerCalls(), 2);
          console.log(JSON.stringify({mode, sourceSha, approvalMilliseconds: durations}));
          return {waiting, cliApproval, ...(remoteApproval ? {remoteApproval} : {}), resumed, cold};
        }
        let denied;
        if (mode === 'remote') {
          const rejected = await invoke('submit-without-infer', program);
          assert.equal(providerCalls(), 0);
          const deniedHandoff = join(root, 'denied-original.json');
          await writeFile(deniedHandoff, canonicalText(rejected.original));
          const observed = await invoke('saved-without-infer', deniedHandoff);
          assert.notEqual(observed.pid, rejected.pid);
          assert.deepEqual(observed.original, rejected.original);
          assert.equal(providerCalls(), 0);
          denied = {fresh: rejected, cold: observed};
        }
        const fresh = await invoke('submit', program);
        assert.deepEqual(fresh.original.rows, fixture.expectedRows);
        assert.equal(providerCalls(), 2);
        await writeFile(handoff, canonicalText(fresh.original));
        await rename(file, file + '.withheld');
        const cold = await invoke('saved', handoff);
        assert.notEqual(cold.pid, fresh.pid);
        assert.deepEqual(cold.original, fresh.original);
        assert.equal(providerCalls(), 2);
        return {fresh, cold, denied};
      },
    }});
  report.push({mode, ...(serial ? {scenario} : {}), joinedModel: evidence});
  console.log(replyLoss
    ? `Installed ${mode} dependent Model retained the first settlement and stopped the original unknown reply without a resend`
    : `Installed ${mode} joined Model published both provider replies and reread the Run without a resend`);
}

async function checkAdoptedDependentModelRecovery() {
  const cases: PromiseSettledResult<void>[] = [];
  for (const scenario of ['dependent-allow', 'dependent-approval'] as const) {
    cases.push(...await Promise.allSettled([checkJoinedModelClient('local', scenario),
      checkJoinedModelClient('remote', scenario)]));
  }
  return cases;
}

function checkAdoptedDependentModelReplyLoss() {
  return Promise.allSettled([checkJoinedModelClient('local', 'reply-loss'),
    checkJoinedModelClient('remote', 'reply-loss')]);
}

const modelResumeAuthorityClient = String.raw`
import assert from 'node:assert/strict';
import {createPrivateKey, sign} from 'node:crypto';
import {once} from 'node:events';
import {existsSync} from 'node:fs';
import {readFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {join} from 'node:path';
import {connect} from '@actql/node';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import {signCheckpointAnswer} from '@actql/sdk';
const [project, phase, authority, input, key, certificate, commitFixture] = process.argv.slice(1);
const principal = 'numeric-operator';
const original = await readFile(join(project, 'source/account.json'));
let account = original;
const denied = authority === 'deny' && (phase === 'reconcile' || phase === 'cold');
if (denied) {
  const configured = JSON.parse(original);
  const infer = configured.entries.filter(entry => entry.entry_id === 'direct-task');
  assert.equal(infer.length, 1);
  assert.deepEqual(infer[0].operation.any_of, ['infer']);
  account = Buffer.from(JSON.stringify({...configured, entries: configured.entries.filter(entry => entry !== infer[0])}));
}
const host = await openInstalledRemoteHttpHost({directory: project,
  authenticate: header => header === 'Bearer model-resume-fixture' ? principal : undefined,
  authorization: {principal, connection: 'cli', realization: 'source-free-values',
    currentAccount: subject => subject === principal ? account : undefined}});
let reconcileRequests = 0;
const listener = createServer({key: await readFile(key), cert: await readFile(certificate)}, (request, response) => {
  if (phase === 'overlap' && request.method === 'POST') {
    if (request.url === '/actql/client/0.1/resolve') process.send('resolve');
    if (request.url === '/actql/client/0.1/reconcile' && ++reconcileRequests === 2) process.send('reconcile');
  }
  host.handler(request, response);
});
const observeReply = (promise, project) => promise.then(
  value => ({kind: 'returned', value: project(value)}),
  error => ({kind: 'rejected', code: error.code, status: error.status, message: error.message}),
);
function runReply(state) {
  return {runId: state.run_id, status: state.status, revision: state.revision, control: state.control,
    terminalError: state.terminal_error, resultAvailable: state.result_available};
}
let client;
try {
  await new Promise((resolve, reject) => {listener.once('error', reject); listener.listen(0, '127.0.0.1', resolve);});
  client = await connect({mode: 'remote', durability: 'durable', token: 'model-resume-fixture',
    endpoint: 'https://127.0.0.1:' + listener.address().port + '/'});
  const supplied = JSON.parse(await readFile(input, 'utf8'));
  const submissionRef = phase === 'submit' ? client.newSubmission({nonce: 'model-resume-authority'}) : supplied.submissionRef;
  const run = phase === 'submit' ? await client.run(supplied, {submissionRef}) : await client.attach(supplied.ref);
  const lookup = await client.lookupSubmission(submissionRef);
  assert.equal(lookup.kind, 'ready');
  assert.deepEqual(lookup.admission.ref, run.ref);
  if (phase === 'submit') {
    const waiting = await run.wait({signal: AbortSignal.timeout(12000)});
    assert.equal(waiting.status, 'waiting_checkpoint');
    assert(waiting.checkpoint?.id);
    const {items} = await client.checkpoints({checkpointId: waiting.checkpoint.id});
    assert.deepEqual(items.map(({kind, checkpointId}) => [kind, checkpointId]), [['model_invocation', waiting.checkpoint.id]]);
    const signer = createPrivateKey(await readFile(join(project, 'source/direct-model-reviewer-key.pem')));
    const answer = await signCheckpointAnswer(items[0], 'approved', {
      keyId: 'direct-model-reviewer-key', reviewerId: 'direct-model-reviewer', sign: bytes => sign(null, bytes, signer),
    });
    console.log(JSON.stringify({ref: run.ref, submissionRef, runId: waiting.run_id, answer}));
  } else if (phase === 'commit') {
    assert.equal((await run.status()).status, 'waiting_checkpoint');
    const {stopAfterCommittedEffectApproval} = await import(commitFixture);
    stopAfterCommittedEffectApproval(project, run.ref.runDefinitionCid);
    await client.resolveCheckpoints([supplied.answer]);
    assert.fail('The Model Host returned from its approval COMMIT without stopping');
  } else {
    assert.deepEqual(run.ref, supplied.ref);
    const signal = AbortSignal.timeout(12000);
    if (phase === 'overlap') {
      const held = once(process, 'message', {signal});
      const original = observeReply(run.reconcile({signal}), runReply);
      const [notice] = await held;
      assert.equal(notice, 'provider-held');
      const [first, answer, competing] = await Promise.all([
        original,
        observeReply(client.resolveCheckpoints([supplied.answer]), reply => reply.results.map(
          item => ({status: item.status, code: item.code, checkpointCid: item.checkpointCid}))),
        observeReply(run.reconcile({signal}), runReply),
      ]);
      console.error(JSON.stringify({first, answer, competing}));
      assert.equal(first.kind, 'returned');
      assert.equal(first.value.runId, supplied.runId);
      if (competing.kind === 'returned') assert.equal(competing.value.runId, supplied.runId);
    } else {
      const reconciled = await run.reconcile({signal});
      assert.equal(reconciled.run_id, supplied.runId);
      if (denied || phase === 'cold') {
        assert.equal(reconciled.status, denied ? 'failed' : 'succeeded', JSON.stringify(reconciled));
      }
    }
    const state = await run.wait({until: 'terminal', signal});
    assert.equal(state.run_id, supplied.runId);
    assert.equal(state.status, denied ? 'failed' : 'succeeded', JSON.stringify(state));
    assert.equal(state.result_available, !denied);
    const result = run.result('answer');
    if (denied) await assert.rejects(result.all(), {code: 'ResultUnavailable', rowsYielded: 0});
    console.log(JSON.stringify({ref: run.ref, runId: state.run_id, revision: state.revision, status: state.status,
      control: state.control, terminalError: state.terminal_error, rows: denied ? undefined : await result.all()}));
  }
} finally {
  try {await client?.close();}
  finally {
    if (listener.listening) {
      listener.closeAllConnections();
      await new Promise((resolve, reject) => listener.close(error => error ? reject(error) : resolve()));
    }
    await host.close();
    if (phase === 'overlap' && process.connected) process.disconnect();
  }
}
`;

async function checkHttpsModelResumeAuthority(cases: readonly ('allow' | 'deny' | 'overlap')[] = ['allow', 'deny']) {
  const scenario = 'direct-project-https';
  const profile = adoptedDirectModelProfile(scenario);
  const installer = fileURLToPath(new URL('./fixtures/adopted-direct-model-project.mjs', import.meta.url));
  const commitFixture = new URL('./fixtures/committed-effect-approval.fixture.mjs', import.meta.url).href;
  for (const authority of cases) {
    const caseRoot = join(scratch.path, `https-model-resume-${authority}`);
    await mkdir(caseRoot, {mode: 0o700});
    const directory = join(caseRoot, 'project');
    const key = join(caseRoot, 'key.pem'), certificate = join(caseRoot, 'ca.pem');
    execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048', '-keyout', key, '-out', certificate,
      '-days', '1', '-subj', '/CN=localhost', '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'], {stdio: 'ignore'});
    let calls = 0;
    let failure: unknown;
    const providerEntered = Promise.withResolvers<void>();
    const releaseProvider = Promise.withResolvers<void>();
    const provider = createServer({key: await readFile(key), cert: await readFile(certificate)}, async (request, response) => {
      calls += 1;
      try {
        assert.equal(request.method, 'POST');
        assert.equal(request.url, profile.path);
        let wire = '';
        for await (const piece of request) { wire += piece; assert(wire.length <= 32768); }
        checkAdoptedDirectModelRequest(profile, request.headersDistinct, wire);
        if (authority === 'overlap' && calls === 1) {
          providerEntered.resolve();
          await releaseProvider.promise;
        }
        response.writeHead(200, {'content-type': 'application/json', 'x-request-id': 'model-resume-authority'});
        response.end(profile.response);
      } catch (error) { failure = error; response.destroy(); }
    });
    await new Promise<void>((resolve, reject) => {
      provider.once('error', reject);
      provider.listen(0, '127.0.0.1', resolve);
    });
    try {
      const env = {...process.env, NODE_EXTRA_CA_CERTS: certificate,
        ACTQL_TEST_NATIVE_LOCAL_CLI: join(platformPackage, 'bin/actql-native-client')};
      const endpoint = `https://localhost:${(provider.address() as AddressInfo).port}${profile.path}`;
      await execFileAsync(process.execPath, [installer, directory, endpoint, sourceSha, scenario, certificate],
        {cwd: consumer, env, timeout: 30000});
      const args = (phase: string, path: string) => ['--input-type=module', '-e', modelResumeAuthorityClient,
        directory, phase, authority, path, key, certificate, commitFixture];
      const invoke = async (phase: 'submit' | 'commit' | 'reconcile' | 'cold', path: string) => {
        const processCall = execFileAsync(process.execPath, args(phase, path), {cwd: consumer, env, timeout: 30000});
        const pid = processCall.child.pid;
        assert(pid);
        if (phase === 'commit') {
          await assert.rejects(processCall, {code: committedEffectApprovalExit});
          report.push({authority, phase, pid, calls});
          return {pid, value: undefined};
        }
        const {stdout} = await processCall.catch(error => {
          report.push({authority, phase, pid, calls, stderr: error.stderr});
          throw error;
        });
        assert.ifError(failure);
        return {pid, value: JSON.parse(stdout)};
      };
      const program = join(caseRoot, 'program.json');
      await writeFile(program, canonicalText(adoptedDirectModelProgram));
      const submitted = await invoke('submit', program);
      assert.equal(calls, 0);
      const handoff = join(caseRoot, 'approval.json');
      await writeFile(handoff, canonicalText(submitted.value));
      const committed = await invoke('commit', handoff);
      assert.equal(calls, 0);
      const overlap = async () => {
        const child = spawn(process.execPath, args('overlap', handoff), {cwd: consumer, env,
          stdio: ['ignore', 'pipe', 'pipe', 'ipc'], signal: AbortSignal.timeout(30000), killSignal: 'SIGKILL'});
        const pid = child.pid;
        assert(pid);
        const finished = once(child, 'close');
        assert(child.stdout && child.stderr);
        const stdout = text(child.stdout), stderr = text(child.stderr);
        const arrivals = new Set<string>();
        const bothEntered = Promise.withResolvers<void>();
        child.on('message', operation => {
          if (operation === 'resolve' || operation === 'reconcile') arrivals.add(operation);
          if (arrivals.size === 2) bothEntered.resolve();
        });
        const exitedEarly = finished.then(async ([code, signal]) => {
          if (arrivals.size === 2) return;
          const replies = (await stderr).trim();
          report.push({authority, pid, whileProviderHeld: [...arrivals].sort(), calls, code, signal, replies});
          assert.fail('Model overlap Host exited before both requests arrived: ' + replies);
        });
        try {
          await Promise.race([providerEntered.promise, exitedEarly]);
          assert.equal(calls, 1);
          await new Promise<void>((resolve, reject) => child.send('provider-held', error => error ? reject(error) : resolve()));
          await Promise.race([bothEntered.promise, exitedEarly]);
          assert.equal(calls, 1);
          releaseProvider.resolve();
          const [code, stoppedBy] = await finished;
          const replies = (await stderr).trim();
          report.push({authority, pid, whileProviderHeld: [...arrivals].sort(), replies, calls});
          assert.deepEqual([code, stoppedBy], [0, null], replies);
          assert.ifError(failure);
          return {pid, value: JSON.parse(await stdout)};
        } finally {
          releaseProvider.resolve();
          if (child.exitCode === null && child.signalCode === null) child.kill('SIGKILL');
        }
      };
      const resumed = authority === 'overlap' ? await overlap() : await invoke('reconcile', handoff);
      assert.equal(calls, authority === 'deny' ? 0 : 1);
      if (authority !== 'deny') assert.deepEqual(resumed.value.rows, [{id: 'original-text', outcome: 'ok', value: {answer: true}}]);
      const cold = await invoke('cold', handoff);
      assert.equal(new Set([submitted.pid, committed.pid, resumed.pid, cold.pid]).size, 4);
      assert.deepEqual(cold.value, resumed.value);
      assert.equal(calls, authority === 'deny' ? 0 : 1);
      report.push({authority, approvalCommitBeforeDispatch: true, calls, terminal: cold.value});
    } finally {
      provider.closeAllConnections();
      await new Promise<void>((resolve, reject) => provider.close(error => error ? reject(error) : resolve()));
    }
  }
}

function checkHttpsModelResumeCompetition() {
  return checkHttpsModelResumeAuthority(['overlap']);
}

function requireAdoptedModelCheck(outcome: {outcome: string; report?: {verdict: string; runnable: unknown}},
  journal: string, modelAvailable = true) {
  assert.equal(outcome.outcome, 'completed');
  assert.equal(outcome.report?.verdict, 'verified');
  assert.deepEqual(outcome.report?.runnable, modelAvailable
    ? {verdict: 'yes', reasons: []}
    : {verdict: 'no', reasons: [{code: 'implementation_limit'}]});
  assertNoAdoptedModelRun(journal);
}

function assertNoAdoptedModelRun(journal: string) {
  const database = new DatabaseSync(journal, {readOnly: true});
  try {
    assert.equal(database.prepare("SELECT 1 FROM actql_records WHERE namespace = 'client_runs' LIMIT 1").get(),
      undefined);
  } finally {database.close();}
}

const projectFileCheckSql = 'SELECT id, name FROM local.events';

const projectFileCheckClient = String.raw`
import assert from 'node:assert/strict';
import {join} from 'node:path';
import {connect} from '@actql/node';
const [project, sql] = process.argv.slice(1);
process.chdir(project);
let physicalStarts = 0;
const client = await connect({mode: 'local', owner: 'local', durability: 'durable', installation: {
  directory: project, restConnectors: {projectDirectory: join(project, 'source')},
  authorization: {observe(name) {
    if (name === 'physical_start_reserved') physicalStarts++;
  }},
}});
try {
  const checked = await client.check(sql, {kind: 'text', format: 'sql', scope: 'bound_input'});
  assert.equal(checked.outcome, 'completed', JSON.stringify(checked));
  assert.equal(checked.report.verdict, 'verified', JSON.stringify(checked.report));
  assert.equal(physicalStarts, 0);
  console.log(JSON.stringify(checked.report));
} finally {await client.close();}
`;

const projectModelApprovalClient = String.raw`
import assert from 'node:assert/strict';
import {createHash, createPrivateKey, sign} from 'node:crypto';
import {createServer} from 'node:https';
import fs, {renameSync, writeFileSync} from 'node:fs';
import {readFile, rename, writeFile} from 'node:fs/promises';
import {homedir} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {setTimeout as delay} from 'node:timers/promises';
import {mock} from 'node:test';
import {connect} from '@actql/node';
import {signCheckpointAnswer} from '@actql/sdk';
const assertNoAdoptedModelRun = ${assertNoAdoptedModelRun.toString()};
const requireAdoptedModelCheck = ${requireAdoptedModelCheck.toString()};
const requireProtectedSource = ${requireProtectedSource.toString()};
const protectedLookupCheck = ${protectedLookupCheck.toString()};
const [project, phase, document, journal, modelOccurrences, sources, expectedRefusal, expectedCheckpoint, acceptanceWire] =
  process.argv.slice(1);
const acceptance = acceptanceWire ? JSON.parse(acceptanceWire) : undefined;
if (acceptance?.outcome === 'expired' && (phase === 'expire-source' || phase === 'cold')) {
  assert(Number.isSafeInteger(acceptance.sourceExpiryMs));
  mock.timers.enable({apis: ['Date'], now: acceptance.sourceExpiryMs});
}
if (acceptance?.expireLaterSourceApproval && (phase === 'approve' || phase === 'cold')) {
  assert(Number.isSafeInteger(acceptance.sourceExpiryMs));
  mock.timers.enable({apis: ['Date'], now: phase === 'cold' ? acceptance.sourceExpiryMs : Date.now()});
}
process.chdir(project);
const format = document.endsWith('.sql') ? 'sql' : document.endsWith('.aql') ? 'aql'
  : acceptance?.submissionTextFormat;
const wire = await readFile(document, 'utf8');
const original = format ? wire : JSON.parse(wire);
let physicalStarts = 0;
const observe = name => { if (name === 'physical_start_reserved') physicalStarts++; };
let client, listener, host;
async function open() {
  if (acceptance?.transport !== 'https') {
    return connect({mode: 'local', owner: 'local', durability: 'durable',
      installation: {directory: project, authorization: {observe}}});
  }
  const {openInstalledRemoteHttpHost} = await import('@actql/local-node/http-host');
  const principal = 'numeric-operator';
  const adoptedAccount = await readFile(join(project, 'source/account.json'));
  let account = adoptedAccount;
  if (acceptance.outcome === 'revoked' && (phase === 'reconcile' || phase === 'cold')) {
    const original = JSON.parse(adoptedAccount);
    const entries = original.entries.filter(entry => entry.entry_id !== 'direct-task');
    assert.equal(entries.length, original.entries.length - 1, 'Change only current infer authority');
    account = Buffer.from(JSON.stringify({...original, entries}));
  }
  host = await openInstalledRemoteHttpHost({directory: project,
    authenticate: header => header === 'Bearer fixture-engine-acceptance' ? principal : undefined,
    authorization: {principal, connection: 'cli', realization: 'https-source-query',
      currentAccount: subject => subject === principal ? account : undefined, observe}});
  const [key, cert] = await Promise.all([readFile(acceptance.key), readFile(acceptance.certificate)]);
  listener = createServer({key, cert}, host.handler);
  await new Promise((resolve, reject) => {
    listener.once('error', reject);
    listener.listen(0, '127.0.0.1', resolve);
  });
  return connect({mode: 'remote', endpoint: 'https://127.0.0.1:' + listener.address().port + '/',
    token: 'fixture-engine-acceptance', durability: 'durable'});
}
async function signedAnswer(run, item, effect) {
  const reviewer = ${JSON.stringify(projectFileStoreReviewer)};
  const keyFile = effect ? join(homedir(), '.config', 'actql', reviewer.privateKeyFile)
    : join(project, 'source/direct-model-reviewer-key.pem');
  const key = createPrivateKey(await readFile(keyFile));
  return await signCheckpointAnswer(item, 'approved', {
    keyId: effect ? reviewer.keyId : 'direct-model-reviewer-key',
    reviewerId: effect ? reviewer.id : 'direct-model-reviewer',
    ...(effect ? {authorityScopeCid: run.ref.authorityScopeCid} : {}),
    sign: bytes => sign(null, bytes, key),
  });
}
async function runPhase() {
  if (phase === 'open') {
    assert.equal(physicalStarts, 0);
    console.log(JSON.stringify({physicalStarts}));
    return;
  }
  if (phase === 'explain-adopted-source') {
    const explanation = await client.explain(original, {format});
    assert.equal(physicalStarts, 0);
    console.log(JSON.stringify(explanation));
    return;
  }
  if (phase === 'read-explained-source-cold') {
    const run = await client.attach(JSON.parse(await readFile(acceptance.reference, 'utf8')));
    const status = await run.status();
    assert.equal(status.status, 'succeeded');
    assert.equal(status.control.physical_stop, 'confirmed');
    const rows = await run.result('answer').all();
    assert.equal(physicalStarts, 0);
    console.log(JSON.stringify({ref: run.ref, rows, physicalStarts},
      (_, value) => typeof value === 'bigint' ? String(value) : value));
    return;
  }
  if (phase === 'check-http-selected' || phase === 'check-http-unselected') {
    const checked = await client.check(original, {kind: 'program', scope: 'bound_input'});
    requireAdoptedModelCheck(checked, journal, phase === 'check-http-selected');
    assert.equal(physicalStarts, 0);
    console.log(JSON.stringify({verdict: checked.report.verdict, runnable: checked.report.runnable, physicalStarts}));
    return;
  }
  if (phase === 'check-unavailable-model') {
    const checked = await client.check(original, {kind: 'program', scope: 'bound_input'});
    requireAdoptedModelCheck(checked, journal, false);
    assert.equal(physicalStarts, 0);
    const submissionRef = client.newSubmission({nonce: 'unselected-sdk'});
    let refusal;
    await assert.rejects(client.run(original, {submissionRef}), error => {
      assert.equal(error.code, 'SubmissionPreparationFailed');
      refusal = error.outcome;
      assert.equal(refusal.kind, 'preparation_failed');
      assert.deepEqual(refusal.submissionRef, submissionRef);
      assert.deepEqual(refusal.problem, {code: 'ClientProgramUnsupported', classification: 'implementation_limit'});
      assert.equal(refusal.admission, undefined);
      return true;
    });
    assert.deepEqual(await client.lookupSubmission(submissionRef), refusal);
    assert.equal(physicalStarts, 0);
    console.log(JSON.stringify({runnable: checked.report.runnable, physicalStarts, problem: refusal.problem}));
    return;
  }
  if (phase === 'cancellation-submission-reference' || phase === 'issue-submission-reference') {
    assert.equal(physicalStarts, 0);
    console.log(JSON.stringify(client.newSubmission({nonce: phase === 'cancellation-submission-reference'
      ? 'model-send-cancellation' : 'project-model-approval'})));
    return;
  }
  if (phase === 'protected-lookup-submit' || phase === 'result-policy-submit') {
    const checked = await client.check(original, format
      ? {kind: 'text', format, scope: 'bound_input'}
      : {kind: 'program', scope: 'bound_input'});
    const check = phase === 'protected-lookup-submit' ? protectedLookupCheck(checked) : checked.report.runnable;
    if (phase === 'result-policy-submit') {
      requireAdoptedModelCheck(checked, journal, false);
      await assert.rejects(client.explain(original, format ? {format} : undefined),
        {code: 'ClientProgramUnsupported', status: 422});
    }
    assertNoAdoptedModelRun(journal);
    const submissionRef = client.newSubmission({nonce: document});
    await writeFile(document + '.submission.json', JSON.stringify(submissionRef), {flag: 'wx'});
    let outcome;
    await assert.rejects(client.run(original, {format, submissionRef}), error => {
      assert.equal(error.code, 'SubmissionNotAccepted');
      outcome = error.outcome;
      assert.equal(outcome.kind, 'not_accepted');
      assert.deepEqual(outcome.submissionRef, submissionRef);
      return true;
    });
    assertNoAdoptedModelRun(journal);
    assert.equal(physicalStarts, 0);
    console.log(JSON.stringify({check, outcome, physicalStarts}));
    return;
  }
  if (phase === 'protected-lookup-cold') {
    const outcome = await client.lookupSubmission(original);
    assert.equal(outcome.kind, 'not_accepted');
    assert.deepEqual(outcome.submissionRef, original);
    assertNoAdoptedModelRun(journal);
    assert.equal(physicalStarts, 0);
    console.log(JSON.stringify({outcome, physicalStarts}));
    return;
  }
  const emptyResult = phase === 'run-empty-result' || phase === 'read-empty-result';
  const cutInitialSettlement = phase === 'cut-initial-settlement';
  const cutDeferredSource = phase === 'cut-deferred-source';
  const repeatSubmission = cutDeferredSource || phase === 'resubmit-settled-initial' || phase === 'resubmit-settled-store';
  const initiallyAllowed = phase === 'run-cancellation-allow' || cutInitialSettlement || repeatSubmission;
  const submitting = phase === 'submit' || phase === 'run-empty-result' || initiallyAllowed;
  const submissionRef = initiallyAllowed ? JSON.parse(await readFile('submission.json', 'utf8'))
    : submitting ? client.newSubmission({nonce: 'project-model-approval'}) : original;
  let explained;
  if ((submitting && !repeatSubmission) || phase === 'check-units') {
    if (sources !== 'none') {
      const file = await client.check('FROM LIST_FILES(local) |> SELECT path', {kind: 'text', format: 'aql', scope: 'bound_input'});
      assert.equal(file.report.verdict, 'verified', JSON.stringify(file));
    }
    if (sources === 'csv-file-store') {
      const table = await client.check(${JSON.stringify(projectFileCheckSql)}, {kind: 'text', format: 'sql', scope: 'bound_input'});
      assert.equal(table.report.verdict, 'verified', JSON.stringify(table));
      assert.equal(physicalStarts, 0);
    }
    // Check structured JSON through the Program contract. The subsequent SDK
    // submission still uses the same original bytes as the CLI replay.
    const checked = format === 'json'
      ? await client.check(JSON.parse(wire), {kind: 'program', scope: 'bound_input'})
      : await client.check(original, format ? {kind: 'text', format, scope: 'bound_input'} : {kind: 'program', scope: 'bound_input'});
    if (phase === 'check-units') {
      requireAdoptedModelCheck(checked, journal);
      assert.equal(physicalStarts, 0);
      console.log(JSON.stringify({physicalStarts}));
      return;
    }
    if (!acceptance?.internalResult) {
      explained = await client.explain(original, format ? {format} : undefined);
      assert.equal(explained.plan.provider_io, 0);
      assert.deepEqual(explained.context.items.filter(item => item.kind === 'model_task').map(item => item.task_id),
        Array(Number(modelOccurrences)).fill('model-task:first.v1'));
    }
    requireAdoptedModelCheck(checked, journal);
    assert.equal(physicalStarts, 0);
  }
  if (submitting) {
    if (cutInitialSettlement) {
      const {stopAfterCommittedModelSettlement} = await import(acceptance.settlementFixture);
      stopAfterCommittedModelSettlement({slot: acceptance.rows - 1, stop(boundary, detail, runId) {
        writeFileSync('submission.json.settlement.json', JSON.stringify({boundary, detail, runId}),
          {flag: 'wx', mode: 0o600});
        process.exit(77);
      }});
    }
    if (cutDeferredSource) {
      const {stopAfterCommittedSourceReceipt} = await import(acceptance.settlementFixture);
      const originalSource = JSON.parse(await readFile('submission.json.source-cut-request.json', 'utf8'));
      stopAfterCommittedSourceReceipt({...originalSource, journal, stop(detail) {
        writeFileSync('submission.json.source-cut-receipt.json', JSON.stringify(detail), {flag: 'wx', mode: 0o600});
        process.exit(77);
      }});
    }
    if (format) await client.run(original, {format, submissionRef});
    else await client.run(original, {submissionRef});
    assert(!cutInitialSettlement, 'The submitting owner must stop after durable Model settlement');
    assert(!cutDeferredSource, 'The resuming owner must stop after committing the selected Source receipt');
  }
  const lookup = await client.lookupSubmission(submissionRef);
  assert.equal(lookup.kind, 'ready');
  const run = await client.attach(lookup.admission.ref);
  const signal = () => AbortSignal.timeout(acceptance?.internalResult ? 60000 : 15000);
  if (phase === 'cancel-observed-model-send') {
    const cancellation = await run.cancel({signal: signal()});
    assert.equal(cancellation.kind, 'accepted');
    assert.equal(physicalStarts, 0);
    console.log(JSON.stringify({ref: run.ref, cancellation}));
    return;
  }
  if (phase === 'observe-cancelled-model-reconciliation') {
    const state = await run.reconcile({signal: signal()});
    assert.equal(physicalStarts, 0);
    console.log(JSON.stringify({ref: run.ref, state}));
    return;
  }
  if (phase === 'settlement-reconcile' || phase === 'settlement-status' || phase === 'settlement-result') {
    if (phase === 'settlement-reconcile') await run.reconcile({signal: signal()});
    const state = phase === 'settlement-reconcile' ? await run.wait({signal: signal()}) : await run.status();
    if (phase !== 'settlement-reconcile') assert.equal(physicalStarts, 0);
    const results = phase === 'settlement-result' ? {
      first: await run.result('first').all({signal: signal()}),
      answer: await run.result('answer').all({signal: signal()}),
    } : undefined;
    console.log(JSON.stringify({ref: run.ref, state, results}));
    return;
  }
  if (phase === 'cancel-lookup-approval') {
    const waiting = await run.wait({signal: signal()});
    assert.equal(waiting.status, 'waiting_checkpoint');
    assert.equal(waiting.checkpoint?.id, expectedCheckpoint);
    const {items} = await client.checkpoints({checkpointId: expectedCheckpoint});
    assert.deepEqual(items.map(item => [item.kind, item.checkpointId]), [['model_invocation', expectedCheckpoint]]);
    const answer = await signedAnswer(run, items[0], false);
    assert.equal((await run.cancel()).kind, 'accepted');
    const state = await run.wait({until: 'terminal', signal: signal()});
    assert.deepEqual([state.status, state.control?.physical_stop, state.result_available],
      ['cancelled', 'confirmed', false]);
    const refused = await client.resolveCheckpoints([answer]).catch(error => {
      assert.equal(error.code, 'CheckpointAnswerDenied');
      return undefined;
    });
    if (refused !== undefined) assert.deepEqual(refused.results.map(item => item.status), ['invalid']);
    await assert.rejects(run.result('answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
    console.log(JSON.stringify({runId: state.run_id, state, ref: run.ref}));
    return;
  }
  if (phase === 'approve-later-source') {
    const waiting = await run.wait({signal: signal()});
    assert.equal(waiting.checkpoint.kind, 'read_access');
    const {items} = await client.checkpoints({checkpointId: waiting.checkpoint.id});
    assert.deepEqual(items.map(item => item.kind), ['read_access']);
    // The installed reviewer grants a shorter lifetime than the Run.
    const expires = Date.now() + 15000;
    assert(expires < Date.parse(items[0].expiresAt));
    const reviewer = ${JSON.stringify(projectFileStoreReviewer)};
    const key = createPrivateKey(await readFile(join(homedir(), '.config', 'actql', reviewer.privateKeyFile)));
    const answer = await signCheckpointAnswer({...items[0], expiresAt: new Date(expires).toISOString()}, 'approved',
      {keyId: reviewer.keyId, reviewerId: reviewer.id, sign: bytes => sign(null, bytes, key)});
    assert.deepEqual((await client.resolveCheckpoints([answer])).results.map(item => item.status), ['committed']);
    const next = await run.wait({signal: signal()});
    assert.equal(next.checkpoint.kind, 'model_invocation');
    assert.equal(next.control?.physical_stop, 'confirmed');
    console.log(JSON.stringify({runId: next.run_id, ref: run.ref, expires,
      sourceCheckpoint: items[0].checkpointId, sourceCheckpointCid: items[0].checkpointCid}));
    return;
  }
  if (phase === 'cancel') assert.equal((await run.cancel()).kind, 'accepted');
  if (phase === 'reconcile' || phase === 'resume-settlement' || phase === 'resume-settlement-store') await run.reconcile();
  if (phase === 'submit' || phase === 'approve' || phase === 'advance' || phase === 'approve-effect' ||
      phase === 'commit' || phase === 'cut-settlement' || phase === 'settlement-observed-approve') {
    const waiting = await run.wait({signal: signal()});
    assert.equal(waiting.status, 'waiting_checkpoint', JSON.stringify(waiting));
    const checkpoint = waiting.checkpoint?.id;
    assert(checkpoint);
    const {items} = await client.checkpoints({checkpointId: checkpoint});
    const effect = phase === 'approve-effect';
    const kind = effect ? 'effect_set'
      : phase === 'submit' && acceptance?.expireLaterSourceApproval ? 'read_access' : 'model_invocation';
    if (effect || expectedCheckpoint) assert.equal(checkpoint, expectedCheckpoint);
    assert.deepEqual(items.map(item => [item.kind, item.checkpointId]), [[kind, checkpoint]]);
    if (phase === 'submit') {
      console.log(JSON.stringify({submissionRef, ref: run.ref, runId: waiting.run_id, checkpoint,
        ...(acceptance?.outcome === 'expired' ? {sourceExpiryAt: items[0].expiresAt} : {}),
        ...(acceptance && !acceptance.internalResult ? {explained, waitingPlan: await run.explain()} : {})}));
    } else {
      const answer = await signedAnswer(run, items[0], effect);
      if (phase === 'commit') {
        const {stopAfterCommittedEffectApproval} = await import(acceptance.commitFixture);
        stopAfterCommittedEffectApproval(project, run.ref.runDefinitionCid);
      }
      if (phase === 'cut-settlement') {
        const {stopAfterCommittedModelSettlement} = await import(acceptance.settlementFixture);
        const {resolution_cid: resolutionCid} = JSON.parse(answer.resolutionWire);
        stopAfterCommittedModelSettlement({slot: 0, stop(boundary, detail, runId) {
          assert.equal(detail.runDefinitionCid, run.ref.runDefinitionCid);
          writeFileSync(document + '.settlement.json', JSON.stringify({boundary, detail, runId, resolutionCid}),
            {flag: 'wx', mode: 0o600});
          process.exit(77);
        }});
      }
      const answered = client.resolveCheckpoints([answer]);
      const expireSource = async () => {
        const cutoff = signal();
        while (!fs.existsSync('source-expiry-request')) await delay(10, undefined, {signal: cutoff});
        assert(Date.now() < acceptance.sourceExpiryMs);
        mock.timers.setTime(acceptance.sourceExpiryMs);
        writeFileSync('source-expiry-ack.tmp', String(Date.now()), {flag: 'wx'});
        renameSync('source-expiry-ack.tmp', 'source-expiry-ack');
      };
      const [decision] = await Promise.all([answered,
        acceptance?.expireLaterSourceApproval && phase === 'approve' ? expireSource() : undefined]);
      assert.deepEqual(decision.results.map(item => item.status), ['committed']);
      assert.notEqual(phase, 'cut-settlement', 'The Model owner must stop at the durable settlement');
      if (phase === 'settlement-observed-approve') {
        await run.wait({signal: signal()});
        await delay(15000);
        assert.fail('The external observer must stop the original SDK owner');
      }
    }
  }
  if (phase === 'advance' || phase === 'resume-settlement-store' || phase === 'resubmit-settled-store') {
    const next = await run.wait({signal: signal()});
    assert.equal(next.status, 'waiting_checkpoint');
    assert.equal(next.control?.physical_stop, 'confirmed');
    assert.equal(next.result_available, false);
    assert(next.checkpoint?.id);
    console.log(JSON.stringify({runId: next.run_id, checkpoint: next.checkpoint.id,
      checkpointKind: next.checkpoint.kind, ref: run.ref}));
    return;
  }
  if (phase !== 'submit') {
    const state = phase === 'cold' || phase === 'expire-source' || phase === 'read-empty-result' || phase === 'observe-settlement' ? await run.status()
      : await run.wait({until: 'terminal', signal: signal()});
    if (phase === 'observe-settlement') {
      assert.equal(state.status, 'resuming');
      assert.equal(state.result_available, false);
      assert.equal(physicalStarts, 0);
      console.log(JSON.stringify({submissionRef, ref: run.ref, runId: state.run_id, state}));
      return;
    }
    if (acceptance?.expireLaterSourceApproval) {
      assert.deepEqual([state.status, state.control?.physical_stop, state.result_available],
        ['failed', 'confirmed', false]);
      assert.equal(state.terminal_error?.code, 'ACTQL_E_DELEGATION_UNAVAILABLE');
      if (phase === 'cold') assert.equal(physicalStarts, 0);
      console.log(JSON.stringify({runId: state.run_id, ref: run.ref, state, physicalStarts}));
      return;
    }
    if (acceptance && ['cancel', 'expired', 'reply-loss', 'revoked'].includes(acceptance.outcome)) {
      const expected = {cancel: 'cancelled', expired: 'cancelled', 'reply-loss': 'needs_reconciliation', revoked: 'failed'}[acceptance.outcome];
      assert.equal(state.status, expected, JSON.stringify(state));
      assert.equal(state.result_available, false);
      if (acceptance.outcome !== 'reply-loss' || acceptance.modelCancellation !== undefined) {
        assert.equal(state.control?.physical_stop, 'confirmed');
      }
      if (acceptance.outcome === 'revoked') {
        assert.equal(state.terminal_error?.code, 'ACTQL_E_RESUME_REVALIDATION_FAILED');
      }
      await assert.rejects(run.result('answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
      if (phase === 'cold' || phase === 'expire-source' ||
          (phase === 'reconcile' && acceptance.outcome === 'cancel' && acceptance.sourceAfterInfer)) {
        assert.equal(physicalStarts, 0);
      }
      console.log(JSON.stringify({submissionRef, ref: run.ref, runId: state.run_id, state}));
      return;
    }
    if (expectedRefusal) {
      assert.deepEqual([state.status, state.control?.physical_stop, state.result_available, state.terminal_error?.code],
        ['failed', 'confirmed', false, expectedRefusal]);
      await assert.rejects(run.result('answer').all());
      if (phase === 'cold') assert.equal(physicalStarts, 0);
      console.log(JSON.stringify({submissionRef, ref: run.ref, runId: state.run_id, state}));
      return;
    }
    assert.equal(state.status, 'succeeded', JSON.stringify(state));
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.equal(state.result_available, true);
    const rows = await run.result('answer').all();
    const savedPlan = acceptance && !acceptance.internalResult || project.endsWith('-values-file-store')
      ? await run.explain() : undefined;
    if (emptyResult) {
      assert.equal(state.checkpoint, undefined);
      assert.equal(physicalStarts, submitting ? 1 : 0);
    }
    if (phase === 'cold') assert.equal(physicalStarts, 0);
    console.log(JSON.stringify({submissionRef, ref: run.ref, runId: state.run_id, savedPlan,
      ...(emptyResult ? {revision: state.revision} : {}), rows}));
  }
}

async function inProcessCsvPublication() {
  const csv = join(project, 'data/events.csv');
  const originalOpen = fs.openSync;
  let sourceOpens = 0;
  fs.openSync = function(path, ...args) {
    if (String(path).endsWith('/events.csv')) sourceOpens++;
    return originalOpen.call(this, path, ...args);
  };
  function records() {
    const db = new DatabaseSync(journal, {readOnly: true});
    try {
      return db.prepare("SELECT namespace, record_key, revision, body FROM actql_records " +
        "WHERE namespace IN ('client_model_call_originals', 'client_model_call_settlements', 'public_index') " +
        "ORDER BY namespace, record_key").all();
    } finally {db.close();}
  }
  async function result(run, state) {
    assert.deepEqual([state.status, state.control?.physical_stop, state.result_available],
      ['succeeded', 'confirmed', true], JSON.stringify(state));
    const answer = run.result('answer');
    const rows = await answer.all();
    assert.equal(rows.length, 1);
    const [{name, content, media_type, row_count, size_bytes}] = rows;
    const body = '{"outcome":"ok"}\n';
    const contentCid = 'sha256:' + createHash('sha256').update(body).digest('hex');
    assert.deepEqual([name, content.$actql_ref, media_type, Number(row_count), Number(size_bytes),
      content.metadata.content_cid], ['one.jsonl', 'content', 'application/x-ndjson', 1, Buffer.byteLength(body), contentCid]);
    const {resultArtifactCid} = await answer.describe();
    assert.match(resultArtifactCid, /^sha256:[0-9a-f]{64}$/u);
    return {runId: state.run_id, revision: state.control.revision, resultArtifactCid, rows};
  }
  try {
    const warm = await open();
    let submissionRef, ref, first, sourceReads;
    try {
      requireAdoptedModelCheck(await warm.check(original, {kind: 'program', scope: 'bound_input'}), journal);
      assert.equal(physicalStarts, 0);
      const beforeSource = sourceOpens;
      submissionRef = warm.newSubmission({nonce: 'model-csv-publication-in-process'});
      const run = await warm.run(original, {submissionRef});
      ref = run.ref;
      const waiting = await run.wait({signal: AbortSignal.timeout(15000)});
      assert.equal(waiting.status, 'waiting_checkpoint', JSON.stringify(waiting));
      assert.equal(waiting.result_available, false);
      const {items} = await warm.checkpoints({checkpointId: waiting.checkpoint.id});
      assert.deepEqual(items.map(item => [item.kind, item.checkpointId]),
        [['model_invocation', waiting.checkpoint.id]]);
      const answer = await signedAnswer(run, items[0], false);
      assert.deepEqual((await warm.resolveCheckpoints([answer])).results.map(item => item.status), ['committed']);
      first = await result(run, await run.wait({until: 'terminal', signal: AbortSignal.timeout(15000)}));
      assert.equal(first.runId, waiting.run_id);
      sourceReads = sourceOpens - beforeSource;
      assert.equal(sourceReads, 1);
    } finally {await warm.close();}

    const saved = records();
    for (const namespace of ['client_model_call_originals', 'client_model_call_settlements']) {
      assert.equal(saved.filter(row => row.namespace === namespace).length, 1, namespace);
    }
    assert.equal(saved.filter(row => row.namespace === 'public_index').length, 1);
    const starts = physicalStarts, reads = sourceOpens;
    await rename(csv, csv + '.withheld');
    const cold = await open();
    try {
      const submission = await cold.lookupSubmission(submissionRef);
      assert.equal(submission.kind, 'ready');
      assert.deepEqual(submission.admission.ref, ref);
      const run = await cold.attach(ref);
      const resumed = await run.reconcile();
      assert.deepEqual(await result(run, resumed), first);
    } finally {await cold.close();}
    assert.deepEqual(records(), saved);
    assert.equal(sourceOpens, reads);
    assert.equal(physicalStarts, starts);
    console.log(JSON.stringify({pid: process.pid, runId: first.runId, sourceReads,
      resultArtifactCid: first.resultArtifactCid, additionalSourceReads: 0, additionalStarts: 0}));
  } finally {fs.openSync = originalOpen;}
}
try {
  if (phase === 'in-process-csv-publication') await inProcessCsvPublication();
  else {
    client = await open();
    await runPhase();
  }
} catch (error) {
  if (acceptance?.internalResult) {
    console.error(JSON.stringify({engineInternalPhase: phase,
      errorName: error?.name ?? null, errorCode: error?.code ?? null,
      causeName: error?.cause?.name ?? null, causeCode: error?.cause?.code ?? null}));
  }
  throw error;
} finally {
  try { await client?.close(); } finally {
    try {
      if (listener?.listening) {
        listener.closeAllConnections();
        await new Promise((resolve, reject) => listener.close(error => error ? reject(error) : resolve()));
      }
    } finally { await host?.close(); }
  }
}
`;

const installedModelPreparationRefusalSdk = String.raw`
import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {connect} from '@actql/node';

const [project, program, receipt, phase, code, outcomeKind, format = 'aql'] = process.argv.slice(1);
process.chdir(project);
let physicalStarts = 0;
const client = await connect({mode: 'local', owner: 'local', durability: 'durable', installation: {
  directory: project, authorization: {observe(event) {
    if (event === 'physical_start_reserved') physicalStarts++;
  }},
}});
try {
  const expected = {code, classification: code === 'ClientProgramUnsupported' ? 'implementation_limit' : 'operation_failed'};
  const wire = await readFile(program, 'utf8');
  const original = format === 'json' ? JSON.parse(wire) : wire;
  const runArguments = format === 'json' ? {} : {format: 'aql'};
  if (outcomeKind === 'ready') {
    const submissionRef = phase === 'submit'
      ? client.newSubmission({nonce: 'csv-model-item-limit-sdk'})
      : JSON.parse(await readFile(receipt, 'utf8'));
    let run;
    if (phase === 'submit') {
      run = await client.run(original, {...runArguments, submissionRef});
      await writeFile(receipt, JSON.stringify(submissionRef), {flag: 'wx'});
    } else {
      const saved = await client.lookupSubmission(submissionRef);
      assert.equal(saved.kind, 'ready');
      run = await client.attach(saved.admission.ref);
    }
    const state = await run.status();
    assert.deepEqual([state.status, state.control?.physical_stop, state.result_available, state.terminal_error?.code],
      ['failed', 'confirmed', false, code]);
    await assert.rejects(run.result('answer').all(), {code: 'ResultUnavailable', rowsYielded: 0});
    if (phase === 'cold') assert.equal(physicalStarts, 0);
    console.log(JSON.stringify({phase: 'ready', runId: state.run_id, ref: run.ref,
      revision: state.control.revision, problem: state.terminal_error}));
  } else if (phase === 'submit') {
    const submissionRef = client.newSubmission({nonce: format === 'json' ? 'undeclared-writer-sdk' : 'lookup-model-egress-sdk'});
    await assert.rejects(client.run(original, {...runArguments, submissionRef}), error => {
      assert.equal(error.code, 'SubmissionPreparationFailed');
      const outcome = error.outcome;
      assert.equal(outcome.kind, 'preparation_failed');
      assert.deepEqual(outcome.problem, expected);
      assert.deepEqual(outcome.submissionRef, submissionRef);
      assert.equal(outcome.admission, undefined);
      return true;
    });
    await writeFile(receipt, JSON.stringify(submissionRef), {flag: 'wx'});
  } else {
    const reference = JSON.parse(await readFile(receipt, 'utf8'));
    const outcome = await client.lookupSubmission(reference);
    assert.equal(outcome.kind, 'preparation_failed');
    assert.deepEqual(outcome.problem, expected);
    assert.deepEqual(outcome.submissionRef, reference);
    assert.equal(outcome.admission, undefined);
    await assert.rejects(client.run(original, {...runArguments, submissionRef: reference}), error => {
      assert.equal(error.code, 'SubmissionPreparationFailed');
      assert.deepEqual(error.outcome, outcome);
      return true;
    });
    console.log(JSON.stringify({phase: outcome.kind, problem: outcome.problem}));
  }
  if (outcomeKind !== 'ready') assert.equal(physicalStarts, 0);
} finally {
  await client.close();
}
`;

type ModelPreparationRefusalCase = 'lookup-model-egress' | 'csv-model-egress' | 'csv-store-model-egress' | 'csv-model-policy-mismatch'
  | 'csv-model-item-limit' | 'csv-store-model-item-limit' | 'undeclared-effect-writer';

async function undeclaredEffectWriterProgram() {
  const wbtest = await readFile(new URL(
    '../src/run_publication_host/client_published_store_selection_wbtest.mbt', import.meta.url), 'utf8');
  const document = wbtest.match(/^\s*#\|(\{"version":"actql\/0\.1","id":"published-store-selection",.+\})$/mu)?.[1];
  const steps = wbtest.match(/let content_steps =\n\s*#\|(\},.+\],"results":\{"out")$/mu)?.[1];
  assert(document && steps, 'Expected the original published STORE with Model fixture');
  return canonicalText(JSON.parse(document.replace('}],"results":{"out"', steps)
    .replace('"from":"selected"', '"from":"content_output"')
    .replace('model-task:risk-score.v1', 'model-task:first.v1')));
}

const csvModelInput = 'SELECT name AS id, name AS text FROM local.events WHERE id = 1';
const fileModelSteps = [
  '|> ASSERT UNIQUE BY (id)',
  '|> INFER `model-task:first.v1` ITEM KEY (id) INPUT (text = text) AS assessment',
  '|> SELECT assessment.outcome AS outcome',
];
const csvModelProgram = [csvModelInput, ...fileModelSteps, '|> RESULT answer'].join('\n');

const valuesModelStoreProgram = [
  "SELECT 'key-a' AS id, 'alpha' AS text",
  '|> ASSERT UNIQUE BY (id)',
  '|> INFER `model-task:first.v1` ITEM KEY (id) INPUT (text = text) AS assessment',
  '|> SELECT assessment.outcome AS outcome',
  "|> SERIALIZE FORMAT JSONL ORDER BY outcome OPTIONS (name = 'one.jsonl', max_rows = 1, max_bytes = 512)",
  '|> RESULT answer',
  '|> EFFECT STORE destination.files SET (path = name, content = content)',
].join('\n');

// Structured original for the same selected terminal Content edge. The
// serializer reads the checked Model output directly and keeps its order.
const valuesModelJsonResult = {
  id: 'values-infer-store-local-https', version: 'actql/0.1',
  stages: [{
    id: 'main', inputs: {},
    steps: [
      {values: {schema: {id: {type: 'string', nullable: false}, text: {type: 'string', nullable: false}},
        rows: [{id: 'original-text', text: 'first'}]}, as: 'input'},
      {assert_rows: {unique_by: ['id']}, as: 'unique'},
      {infer: {contract: 'model-task:first.v1', key: 'id', input: {text: {field: 'text'}}}, as: 'inferred'},
      {serialize: {format: 'jsonl', fields: ['outcome'], name: 'one.jsonl', preserve_order: true,
        bounds: {max_rows: 1, max_bytes: 512}}, as: 'attachment'},
    ],
    results: {answer: {from: 'attachment', fields: ['name', 'content', 'media_type', 'size_bytes', 'row_count']}},
  }],
  results: {answer: {from: {stage: 'main', result: 'answer'}}},
};

const valuesModelTwoStageResult = {
  ...valuesModelJsonResult,
  id: 'values-two-stage-model-result',
  stages: [{
    id: 'seed', inputs: {},
    steps: [{values: {
      schema: {
        id: {type: 'string', nullable: false},
        text: {type: 'string', nullable: false},
        original: {type: 'string', nullable: false},
      },
      rows: [{id: 'original-text', text: 'first', original: 'first'}],
    }, as: 'values'}],
    results: {rows: {from: 'values', fields: ['id', 'text', 'original']}},
  }, ...valuesModelJsonResult.stages.map(stage => ({
    ...stage,
    inputs: {seed: {result: {stage: 'seed', result: 'rows'}}},
    steps: [{from: 'seed', filter: 'original = text', as: 'input'}, ...stage.steps.slice(1)],
  }))],
};

function valuesEmptyResultModelProgram() {
  const [seed, model] = valuesModelTwoStageResult.stages;
  const [step] = seed.steps;
  assert('values' in step && step.values);
  return {
    ...valuesModelTwoStageResult,
    id: 'values-empty-result-model',
    stages: [{...seed, steps: [{...step, values: {...step.values, rows: []}}]}, model],
  };
}

const valuesModelStoreJsonProgram = {
  ...valuesModelJsonResult,
  stages: valuesModelJsonResult.stages.map(stage => ({
    ...stage,
    effects: {save00: {command: {
      from: {result: 'answer'},
      target: {published_store: {target_ref: 'connector://destination/files',
        mapping_ref: 'mapping:destination.local.files.store.v1'}},
      contract: 'command:destination.local.files.store.v1',
      input: {path: {field: 'name'}, content: {field: 'content'}},
    }}},
  })),
};

const modelSourceFanInCases = [
  {name: 'one-result-two-receiving-ports', sends: ['first/first']},
  {name: 'one-source-two-predecessor-models', sends: ['first:a', 'first:b', 'first:a/first:b']},
] as const;

function modelSourceFanInProgram(name: typeof modelSourceFanInCases[number]['name']) {
  const [terminal] = valuesModelStoreJsonProgram.stages;
  const infer = terminal.steps[2].infer;
  assert(infer);
  const fields = ['id', 'text'];
  const seed = {
    id: 'seed',
    inputs: {events: {connector: 'local', resource: 'events', view: 'records'}},
    steps: [{from: 'events', filter: {eq: [{field: 'id'}, {literal: 1}]}},
      {select: [{id: 'name'}, {text: 'name'}], as: 'source_rows'}],
    results: {rows: {from: 'source_rows', fields}},
  };
  const branch = (name: 'a' | 'b') => [
    {from: 'source_rows', derive: {branch_text: {concat_strict: [{field: 'text'}, {literal: ':' + name}]}},
      as: name + '_text'},
    {from: name + '_text', select: ['id', {text: 'branch_text'}], as: name + '_input'},
    {from: name + '_input', assert_rows: {unique_by: ['id']}, as: name + '_keyed'},
    {from: name + '_keyed', infer, as: 'model_' + name},
  ];
  const joinForModel = (left: string, right: string) => [
    {from: left, join: {with: right, kind: 'inner', cardinality: 'one_to_one', max_output_rows: 1,
      on: [{left: 'id', right: 'id'}], select: {id: 'left.id', left_text: 'left.text', right_text: 'right.text'}},
      as: 'joined'},
    {from: 'joined', derive: {text: {concat_strict: [{field: 'left_text'}, {literal: '/'}, {field: 'right_text'}]}},
      as: 'input'},
    ...terminal.steps.slice(1),
  ];
  const imported = {result: {stage: 'seed', result: 'rows'}};
  const stages = name === 'one-result-two-receiving-ports' ? [
    seed, {...terminal, inputs: {left_rows: imported, right_rows: imported},
      steps: joinForModel('left_rows', 'right_rows')},
  ] : [{...terminal, inputs: seed.inputs,
    steps: [...seed.steps, ...branch('a'), ...branch('b'), ...joinForModel('model_a', 'model_b')]}];
  return {...valuesModelStoreJsonProgram, id: name, stages};
}

function requireProjectModelStoreContent(rows: Array<{
  name: string; row_count: number | string; size_bytes: number | string;
  content: {$actql_ref: string; metadata: {content_cid: string}};
}>, rowCount: number, expectedContent: string, contentCid: string) {
  assert.equal(rows.length, 1);
  const [row] = rows;
  assert.deepEqual([row.name, Number(row.row_count), Number(row.size_bytes),
    row.content.$actql_ref, row.content.metadata.content_cid],
  ['one.jsonl', rowCount, Buffer.byteLength(expectedContent), 'content', contentCid]);
}

async function checkModelSourceFanIn({name, sends}: typeof modelSourceFanInCases[number]) {
  const root = join(scratch.path, name);
  const project = join(root, 'sdk-file-store'), home = join(root, 'home');
  const destination = join(project, 'destination');
  const journal = join(project, localSqliteFormat.storeLocation.stateDirectory,
    localSqliteFormat.storeLocation.journalDatabaseFile);
  const program = 'original.json', reference = 'submission.json';
  const source = canonicalText(modelSourceFanInProgram(name));
  await mkdir(join(home, '.config', 'actql'), {recursive: true, mode: 0o700});
  const {key, certificate} = issueProjectModelTestCertificate(root);
  const env: NodeJS.ProcessEnv = {...process.env, HOME: home, NODE_EXTRA_CA_CERTS: certificate,
    ACTQL_TEST_NATIVE_LOCAL_CLI: join(platformPackage, 'bin/actql-native-client')};
  const runtime = await realpath(join(localNode, '_build/local-runtime'));
  const installer = fileURLToPath(new URL('./fixtures/adopted-direct-model-project.mjs', import.meta.url));
  const profile = adoptedDirectModelProfile('direct-project');
  const received: string[] = [];
  let failure: unknown;
  const provider = createServer({key: await readFile(key), cert: await readFile(certificate)}, async (request, response) => {
    try {
      assert.equal(request.method, 'POST');
      assert.equal(request.url, profile.path);
      let wire = '';
      for await (const piece of request) { wire += piece; assert(wire.length <= 32768); }
      const {text} = JSON.parse(JSON.parse(wire).messages[1].content);
      assert(sends.some(expected => text === expected));
      assert(!received.includes(text), 'Each original Model occurrence sends once');
      if (text === sends.at(-1)) assert.equal(received.length, sends.length - 1);
      checkAdoptedDirectModelRequest(profile, request.headersDistinct, wire, text);
      received.push(text);
      response.writeHead(200, {'content-type': 'application/json', 'x-request-id': 'ph1-original'});
      response.end(profile.response);
    } catch (error) { failure ??= error; response.destroy(); }
  });
  const listening = once(provider, 'listening');
  provider.listen(0, '127.0.0.1');
  await listening;
  try {
    const endpoint = `https://localhost:${(provider.address() as AddressInfo).port}${profile.path}`;
    const policy = join(root, 'policy-program.json');
    await writeFile(policy, canonicalText({file: program, format: 'json', source, fixture: {
      modelItems: sends.length, storeReview: 'external-signature',
      ...(engineStoreDefaultsFile ? {engineStoreDefaultsFile} : {}),
    }}), {flag: 'wx'});
    const sources = 'csv-file-store';
    await execFileAsync(process.execPath, [installer, project, endpoint, sourceSha, 'direct-project',
      certificate, sources, runtime, '--match-model-policy', policy], {cwd: consumer, env, timeout: 30000});
    const sdk = async (phase: string, document: string, checkpoint = '') => {
      const operation = execFileAsync(process.execPath, ['--input-type=module', '-e', projectModelApprovalClient,
        project, phase, document, journal, String(sends.length), sources, '', checkpoint],
      {cwd: consumer, env, timeout: 30000});
      const {stdout} = await operation;
      assert(operation.child.pid);
      return {pid: operation.child.pid, value: JSON.parse(stdout)};
    };
    const explained = await sdk('explain-adopted-source', program);
    const context: WireExplanationContext = explained.value.context;
    assert.equal(explained.value.plan.provider_io, 0);
    assert.deepEqual(context.items.flatMap(item => item.kind === 'source'
      ? [[item.source_view.connector, item.source_view.resource]] : []), [['local', 'events']]);
    const transfers = context.stage_result_links ?? [];
    if (name === 'one-result-two-receiving-ports') {
      assert.equal(transfers.length, 2);
      assert.deepEqual(transfers[0].producer, transfers[1].producer);
      assert.notEqual(transfers[0].consumer.port_id, transfers[1].consumer.port_id);
    }
    assert.deepEqual(received, []);
    const submitted = await sdk('submit', program);
    const {runId, ref, submissionRef} = submitted.value;
    const runDefinitionCid: string = ref.runDefinitionCid;
    await writeFile(join(project, reference), canonicalText(submissionRef), {flag: 'wx'});
    const sourceProgress = () => {
      const db = new DatabaseSync(journal, {readOnly: true});
      try {
        const rows = db.prepare(`SELECT CAST(revision AS TEXT) AS revision, CAST(body AS TEXT) AS wire
          FROM actql_records WHERE namespace = 'client_runs'`).all();
        assert.equal(rows.length, 1);
        const original = JSON.parse(String(rows[0].wire));
        assert.equal(JSON.parse(original.run_definition).run_definition_cid, runDefinitionCid);
        const progress = JSON.parse(original.source_progress) as unknown[][];
        assert.equal(progress.length, 1);
        const [receipt] = progress;
        assert.deepEqual(receipt.slice(0, 3), [0, 0, null]);
        assert(assertSourceReceived(receipt, receipt.length === 6 ? 'stored' : 'absent') <= BigInt(String(rows[0].revision)));
        return receipt;
      } finally { db.close(); }
    };
    const sourceReceipt = sourceProgress();
    const checkpoints = [submitted.value.checkpoint];
    const pids = [submitted.pid];
    const beforeStore = (sent: number) => {
      assert.ifError(failure);
      assert.equal(received.length, sent);
      const original = readModelResponseCommits(journal, runDefinitionCid);
      assert.equal(original.runId, runId);
      assert.equal(original.publicIndex, 0);
      assert.equal(original.calls.length, sent);
      assert(original.calls.every(call => call.saved !== null));
      assert.deepEqual(sourceProgress(), sourceReceipt);
    };
    beforeStore(0);
    // Each signing owner must use the original shared Source after it is withdrawn.
    await rename(join(project, 'data/events.csv'), join(project, 'held-events.csv'));
    for (let sent = 1; sent <= sends.length; sent++) {
      assert.deepEqual(await readdir(destination), []);
      const next = await sdk('advance', reference, checkpoints.at(-1));
      assert.deepEqual([next.value.runId, next.value.ref], [runId, ref]);
      assert.equal(next.value.checkpointKind, sent === sends.length ? 'effect_set' : 'model_invocation');
      assert(!checkpoints.includes(next.value.checkpoint));
      checkpoints.push(next.value.checkpoint);
      pids.push(next.pid);
      beforeStore(sent);
    }
    assert.deepEqual(await readdir(destination), []);
    const applied = await sdk('approve-effect', reference, checkpoints.at(-1));
    pids.push(applied.pid);
    assert.deepEqual([applied.value.runId, applied.value.ref], [runId, ref]);
    const content = '{"outcome":"ok"}\n';
    const contentCid = 'sha256:' + createHash('sha256').update(content).digest('hex');
    assert.deepEqual(await readdir(destination), ['one.jsonl']);
    const file = join(destination, 'one.jsonl');
    assert.equal(await readFile(file, 'utf8'), content);
    const originalFile = await stat(file, {bigint: true});
    requireProjectModelStoreContent(applied.value.rows, 1, content, contentCid);
    const published = readEnginePublicationReceipt(journal, runDefinitionCid, 1);
    const original = readModelResponseCommits(journal, runDefinitionCid);
    assert.equal(original.calls.length, sends.length);
    assert(original.calls.every(call => call.saved !== null));
    assert.equal(new Set(original.calls.map(call => call.saved?.scope)).size, sends.length);
    const cold = await sdk('cold', reference);
    pids.push(cold.pid);
    assert.equal(new Set(pids).size, pids.length, 'Every approval and the cold read run in separate processes');
    assert.deepEqual(cold.value, applied.value);
    assert.deepEqual(readModelResponseCommits(journal, runDefinitionCid), original);
    assert.deepEqual(sourceProgress(), sourceReceipt);
    assert.deepEqual(readEnginePublicationReceipt(journal, runDefinitionCid, 1), published);
    const coldFile = await stat(file, {bigint: true});
    assert.deepEqual([coldFile.ino, coldFile.mtimeNs], [originalFile.ino, originalFile.mtimeNs]);
    assert.equal(await readFile(file, 'utf8'), content);
    assert.ifError(failure);
    assert.deepEqual([...received].sort(), [...sends].sort());
    report.push({case: name, sourceSha, runId, pids, checkpoints, sourceReceipt, transfers,
      modelSends: received.length, modelInputs: received, contentCid, publicationReceiptCid: published.receiptCid,
      physicalStop: 'confirmed', additionalStarts: 0, additionalSends: 0});
  } finally {
    provider.closeAllConnections();
    await new Promise<void>((resolve, reject) => provider.close(error => error ? reject(error) : resolve()));
  }
}

const sharedLookupModelStoreProgram = (() => {
  const [terminal] = valuesModelStoreJsonProgram.stages;
  return {
    id: 'shared-file-lookup-model-store',
    version: 'actql/0.1',
    stages: [{
      id: 'listing',
      inputs: {files: {connector: 'local', resource: 'files', view: 'records',
        request: {glob: null, paths: ['first']}}},
      steps: [{from: 'files', select: ['path', 'resource', 'version'], as: 'listed'}],
      results: {rows: {from: 'listed', fields: ['path', 'resource', 'version']}},
    }, {
      ...terminal,
      inputs: {listed: {result: {stage: 'listing', result: 'rows'}},
        contents: {connector: 'local', resource: 'contents', view: 'records'}},
      steps: [
        {from: 'listed', join: {with: 'contents', kind: 'inner',
          on: [{left: 'resource', right: 'resource'}, {left: 'version', right: 'version'}],
          select: {id: 'left.path', text: 'right.path'}}, as: 'joined'},
        {from: 'joined', assert_rows: {unique_by: ['id']}, as: 'unique'},
        {...terminal.steps[2], from: 'unique', as: 'first'},
        {...terminal.steps[2], from: 'unique', as: 'second'},
        {...terminal.steps[3], from: 'second'},
      ],
      results: {...terminal.results, first: {from: 'first', fields: ['id', 'outcome']}},
    }],
    results: {...valuesModelStoreJsonProgram.results, first: {from: {stage: 'main', result: 'first'}}},
  };
})();

const joinedListingShapes = ['join', 'top-k-by', 'cross-join'] as const;

function sharedLookupJoinedListingProgram(shape: typeof joinedListingShapes[number]) {
  const [listing, main] = sharedLookupModelStoreProgram.stages;
  const [lookup, ...remaining] = main.steps;
  assert('join' in lookup && lookup.join);
  const listedFields = {listing_name: 'left.path', listing_ref: 'left.resource', listing_version: 'left.version'};
  const preceding = shape === 'top-k-by' ? [
    {from: 'listed', assert_rows: {unique_by: ['path']}, as: 'unique_listed'},
    {from: 'unique_listed', top_k_by: {partition_by: [], k: 1, by: [{path: 'desc'}]}, as: 'top_listed'},
    {from: 'top_listed', select: [{listing_name: 'path'}, {listing_ref: 'resource'},
      {listing_version: 'version'}], as: 'lookup_left'},
  ] : [shape === 'cross-join' ? {
    from: 'listed', cross_join: {with: 'events', right_rows: 'one', max_output_rows: 1, select: listedFields},
    as: 'lookup_left',
  } : {
    from: 'listed', join: {with: 'events', kind: 'inner', cardinality: 'one_to_one', max_output_rows: 1,
      on: [{left: 'path', right: 'name'}], select: listedFields}, as: 'lookup_left',
  }];
  const inputs = shape === 'top-k-by' ? main.inputs : {
    ...main.inputs, events: {connector: 'local', resource: 'events', view: 'records'},
  };
  const selectedListing = shape === 'top-k-by' ? {...listing, inputs: {files: {
    ...listing.inputs.files, request: {glob: null, paths: ['events.csv', 'first']},
  }}} : listing;
  return {...sharedLookupModelStoreProgram, id: `shared-file-lookup-reference-${shape}`, stages: [
    selectedListing, {...main, inputs, steps: [
      ...preceding,
      {...lookup, from: 'lookup_left', join: {...lookup.join,
        on: [{left: 'listing_ref', right: 'resource'}, {left: 'listing_version', right: 'version'}],
        select: {id: 'left.listing_name', text: 'right.path'}}},
      ...remaining,
    ]},
  ]};
}

const sharedLookupModelResultProgram = (() => {
  const [listing, main] = sharedLookupModelStoreProgram.stages;
  const [join, unique, first, second] = main.steps;
  assert(second && 'infer' in second && second.infer);
  return {
    id: 'shared-file-lookup-model-result',
    version: 'actql/0.1',
    stages: [listing, {id: main.id, inputs: main.inputs, steps: [
      join, unique, first,
      {from: 'unique', derive: {second_text: {concat_strict: [{field: 'text'}, {literal: ':second'}]}},
        as: 'second_input'},
      {...second, from: 'second_input', infer: {...second.infer, input: {text: {field: 'second_text'}}}},
    ], results: {first: {from: 'first', fields: ['outcome']}, answer: {from: 'second', fields: ['outcome']}}}],
    results: sharedLookupModelStoreProgram.results,
  };
})();

const settlementCutPaths = ['events.csv', 'first'] as const;
const sharedLookupSettlementCutProgram = (() => {
  const [listing, main] = sharedLookupModelResultProgram.stages;
  return {...sharedLookupModelResultProgram, stages: [{
    ...listing, inputs: {files: {connector: 'local', resource: 'files', view: 'records',
      request: {glob: null, paths: settlementCutPaths}}},
  }, {...main, results: {
    first: {from: 'first', fields: ['id', 'outcome']},
    answer: {from: 'second', fields: ['id', 'outcome']},
  }}]};
})();

const sharedLookupSettlementCuts = {'after-first': 2, 'during-second': 3, 'after-second': 4} as const;
type SharedLookupSettlementCut = keyof typeof sharedLookupSettlementCuts;
type SharedLookupSettlementSelection = `lookup-result-settlement-${SharedLookupSettlementCut}-${'cli' | 'sdk'}`;

function sharedLookupModelImportStoreProgram(receivers: 'direct' | 'mixed' | 'two-direct') {
  const [listing, main] = sharedLookupModelStoreProgram.stages;
  const [join, unique, first, second, serialize] = main.steps;
  const imported = {result: {stage: 'lookup_rows', result: 'rows'}};
  const boundary = receivers === 'two-direct' ? {
    id: 'lookup_rows', inputs: {...main.inputs,
      events: {connector: 'local', resource: 'events', view: 'records'},
      labels: {connector: 'local', resource: 'labels', view: 'records'}},
    steps: [join,
      {from: 'joined', join: {with: 'events', kind: 'inner', cardinality: 'one_to_one', max_output_rows: 1,
        on: [{left: 'id', right: 'name'}], select: {id: 'left.id', event_id: 'right.id'}}, as: 'events_for_file'},
      {from: 'events_for_file', join: {with: 'labels', kind: 'inner', cardinality: 'one_to_one', max_output_rows: 1,
        on: [{left: 'event_id', right: 'id'}], select: {id: 'left.id', text: 'right.name'}}, as: 'joined_direct'},
      {...unique, from: 'joined_direct'}],
    results: {rows: {from: 'unique', fields: ['id', 'text']}},
  } : {id: 'lookup_rows', inputs: main.inputs, steps: [join, unique],
    results: {rows: {from: 'unique', fields: ['id', 'text']}}};
  const secondInput = receivers === 'mixed'
    ? [{from: 'second_rows', select: ['id', 'text'], as: 'selected'}]
    : [];
  return {...sharedLookupModelStoreProgram, id: `shared-file-lookup-model-store-${receivers}`, stages: [
    listing, boundary, {...main, inputs: {first_rows: imported, second_rows: imported}, steps: [
      {...first, from: 'first_rows'},
      ...secondInput,
      {...second, from: receivers === 'mixed' ? 'selected' : 'second_rows'},
      serialize,
    ]},
  ]};
}

const independentLookupCsvInputs = {
  events: 'id,name\n1,csv-left-1\n2,csv-left-2\n',
  labels: 'id,name\n1,label-1\n2,label-2\n',
};
const sharedLookupTwoDirectCsvInputs = {
  events: 'id,name\n1,first\n2,other\n',
  labels: 'id,name\n1,label-for-first\n2,label-for-other\n',
};
type IndependentLookupOutput = 'result' | 'serialize' | 'store';
const independentLookupExtras = 'id,name\n1,extra-1\n2,extra-2\n';
function independentLookupModelInputs(acquisitions: 3 | 4) {
  return ['first', ...[1, 2].map(id => 'csv-left-' + id + ':label-' + id +
    (acquisitions === 4 ? ':extra-' + id : ''))];
}
const independentLookupRows = ['csv-left-1', 'csv-left-2', 'first'].map(id => ({id, outcome: 'ok'}));

function independentLookupModelProgram(output: IndependentLookupOutput, acquisitions: 3 | 4) {
  const [listing, main] = sharedLookupModelStoreProgram.stages;
  const [terminal] = valuesModelStoreJsonProgram.stages;
  const [lookup, unique, first, second, serializer] = main.steps;
  assert('serialize' in serializer && serializer.serialize);
  const serialization = serializer.serialize;
  const fields = ['id', 'outcome'];
  const result = output === 'result' ? {from: 'ordered', fields} : terminal.results.answer;
  const csvInput = acquisitions === 4 ? 'csv_triplets' : 'csv_pairs';
  const textFields = acquisitions === 4 ? ['id', 'label', 'extra'] : ['id', 'label'];
  const confirmedRows = acquisitions === 4 ? [
    {from: 'csv_pairs', join: {with: 'extras', kind: 'inner', cardinality: 'one_to_one', max_output_rows: 2,
      on: [{left: 'join_id', right: 'id'}], select: {id: 'left.id', label: 'left.label', extra: 'right.name'}},
      as: 'csv_triplets'},
  ] : [];
  return {id: acquisitions === 3 ? `independent-lookup-model-${output}`
    : `independent-lookup-model-four-${output}`, version: 'actql/0.1', stages: [listing, {
    id: main.id,
    inputs: {...main.inputs,
      events: {connector: 'local', resource: 'events', view: 'records'},
      labels: {connector: 'local', resource: 'labels', view: 'records'},
      ...(acquisitions === 4 ? {extras: {connector: 'local', resource: 'extras', view: 'records'}} : {})},
    steps: [lookup, unique, first,
      {from: 'events', join: {with: 'labels', kind: 'inner', cardinality: 'one_to_one', max_output_rows: 2,
        on: [{left: 'id', right: 'id'}], select: {
          id: 'left.name', label: 'right.name', ...(acquisitions === 4 ? {join_id: 'left.id'} : {}),
        }}, as: 'csv_pairs'},
      ...confirmedRows,
      {from: csvInput, derive: {text: {concat_strict: textFields.flatMap((field, index) =>
        index === 0 ? [{field}] : [{literal: ':'}, {field}])}},
        as: 'csv_input'},
      {from: 'csv_input', assert_rows: {unique_by: ['id']}, as: 'csv_unique'},
      {...second, from: 'csv_unique'},
      {from: 'first', select: fields, as: 'first_rows'},
      {from: 'second', select: fields, as: 'second_rows'},
      {from: 'first_rows', append: {with: 'second_rows'}, as: 'both'},
      {from: 'both', sort: [{id: 'asc'}], as: 'ordered'},
      ...(output !== 'result' ? [{...serializer, from: 'ordered', serialize: {...serialization, fields,
        bounds: {...serialization.bounds, max_rows: independentLookupRows.length}}}] : []),
    ],
    results: {answer: result},
    ...(output === 'store' ? {effects: terminal.effects} : {}),
  }], results: {answer: {from: {stage: main.id, result: 'answer'}}}};
}

type EngineAcceptanceTransport = 'cli' | 'local' | 'https';
type EngineAcceptance = {transport: EngineAcceptanceTransport; rows: typeof engineAcceptanceRows[number] | 2 | 100 | 128 | 129;
  internalResult?: true;
  sameUnit?: true;
  sourceAfterInfer?: true | 'registered-query';
  successorAfterSettlement?: true;
  modelCancellation?: 'approval' | 'allow';
  expireLaterSourceApproval?: true;
  outcome: 'success' | 'cancel' | 'expired' | 'capacity' | 'reply-loss' | 'revoked' | 'restart-after-settlement'};
const engineRowName = (id: number) => 'engine-row-' + id;
const engineComputedTextSuffix = ':computed';
const engineSuccessorTextSuffix = ':successor';
const engineResultRowCount = (acceptance?: EngineAcceptance) => acceptance?.sourceAfterInfer ? 2 : acceptance?.rows ?? 1;
const engineResultContent = (acceptance?: EngineAcceptance) => {
  if (!acceptance?.sourceAfterInfer) return '{"outcome":"ok"}\n'.repeat(engineResultRowCount(acceptance));
  const registered = acceptance.sourceAfterInfer === 'registered-query' ? {registered_amount: 7} : {};
  return [1, 2].map(id => JSON.stringify({label: engineRowName(id), outcome: 'ok', ...registered}) + '\n').join('');
};

type ModelUnitImportCase = {
  entry: 'cli' | 'sdk';
  input: 'csv' | 'values';
  intermediates: 0 | 1 | 3;
  store: boolean;
  checkOnly?: 'two-models' | 'postposed';
  emptySeed?: true;
  inProcess?: 'result-import' | 'same-unit';
  acceptance?: EngineAcceptance;
  selectedSibling?: 'events' | 'labels';
  repeatedSourceResult?: true;
};

const selectedSiblingValues = {events: 'events-only', labels: 'labels-only'} as const;
const selectedSiblingCsvInputs = {
  events: 'id,name\n1,' + selectedSiblingValues.events + '\n',
  labels: 'id,name\n1,' + selectedSiblingValues.labels + '\n',
};

function selectedSiblingModelProgram(selected: keyof typeof selectedSiblingValues) {
  const fields = ['id', 'text'];
  const [main] = valuesModelJsonResult.stages;
  return {
    ...valuesModelJsonResult,
    id: 'selected-sibling-result-' + selected,
    stages: [{
      id: 'seed',
      inputs: {events: {connector: 'local', resource: 'events', view: 'records'},
        labels: {connector: 'local', resource: 'labels', view: 'records'}},
      steps: [
        {from: 'events', select: [{id: 'name'}, {text: 'name'}], as: 'events_projection'},
        {from: 'labels', select: [{id: 'name'}, {text: 'name'}], as: 'labels_projection'},
      ],
      // Name order is the reverse of Source declaration order.
      results: {z_events: {from: 'events_projection', fields},
        a_labels: {from: 'labels_projection', fields}},
    }, {
      ...main,
      inputs: {chosen: {result: {stage: 'seed', result: selected === 'events' ? 'z_events' : 'a_labels'}}},
      steps: [{from: 'chosen', select: fields, as: 'input'}, ...main.steps.slice(1).map(step =>
        step.serialize ? {...step, serialize: {...step.serialize, fields: ['id', 'outcome']}} : step)],
    }],
  };
}

// The temporary adoption probe needs an existing policy covering both Sources.
function coveringSiblingPolicyProbe(selected: keyof typeof selectedSiblingValues) {
  const original = selectedSiblingModelProgram(selected);
  const [seed, consumer] = original.stages;
  const fields = ['id', 'text'];
  return {...original, stages: [{...seed,
    steps: [...seed.steps, {from: 'events_projection', append: {with: 'labels_projection'}, as: 'both'}],
    results: {...seed.results, both: {from: 'both', fields}},
  }, {...consumer, inputs: {chosen: {result: {stage: 'seed', result: 'both'}}}}]};
}

function repeatedSourceResultModelProgram() {
  const [terminal] = valuesModelJsonResult.stages;
  const fields = ['id', 'text'];
  const capture = {
    id: 'capture', inputs: {events: {connector: 'local', resource: 'events', view: 'records'}},
    steps: [{from: 'events', filter: {eq: [{field: 'id'}, {literal: 1}]}},
      {select: [{id: 'name'}, {text: 'name'}], as: 'source_rows'}],
    results: {rows: {from: 'source_rows', fields}},
  };
  // Both named ports refer to the same checked Result. The joined Unit
  // exports its own Result, which the Model Unit again uses at two ports.
  const inputs = (stage: string) => ({
    left_rows: {result: {stage, result: 'rows'}},
    right_rows: {result: {stage, result: 'rows'}},
  });
  const combine = [
    {from: 'left_rows', join: {with: 'right_rows', kind: 'inner', cardinality: 'one_to_one',
      max_output_rows: 1, on: [{left: 'id', right: 'id'}],
      select: {id: 'left.id', left_text: 'left.text', right_text: 'right.text'}},
      as: 'matched'},
    {from: 'matched', derive: {text: {concat_strict: [{field: 'left_text'}, {literal: '/'}, {field: 'right_text'}]}},
      as: 'extended'},
    {from: 'extended', select: fields, as: 'input'},
  ];
  return {...valuesModelJsonResult, id: 'repeated-source-whole-result', stages: [
    capture,
    {id: 'joined', inputs: inputs('capture'), steps: combine, results: {rows: {from: 'input', fields}}},
    {...terminal, inputs: inputs('joined'), steps: [...combine, ...terminal.steps.slice(1)]},
  ]};
}

function checkRepeatedSourceResultPlan(explanation: {
  context: WireExplanationContext;
  plan: {provider_io: number; logical_map: {steps: {step_id: string; key: {stage_ordinal: number}}[]}};
}) {
  assert.equal(explanation.plan.provider_io, 0);
  assert.deepEqual(explanation.context.items.flatMap(item => item.kind === 'source'
    ? [[item.source_view.connector, item.source_view.resource]] : []), [['local', 'events']]);
  const stages = new Map(explanation.plan.logical_map.steps.map(step => [step.step_id, step.key.stage_ordinal]));
  const transfers = explanation.context.stage_result_links ?? [];
  assert.equal(transfers.length, 4);
  for (const producer of [0, 1]) {
    const matching = transfers.filter(link => stages.get(link.producer.step_id) === producer);
    assert.equal(matching.length, 2);
    assert.deepEqual(matching[0].producer, matching[1].producer);
    assert(matching.every(link => stages.get(link.consumer.step_id) === producer + 1));
    assert.notEqual(matching[0].consumer.port_id, matching[1].consumer.port_id);
  }
}

function modelUnitImportProgram({input, intermediates, store, checkOnly, inProcess, acceptance,
  selectedSibling, repeatedSourceResult}: ModelUnitImportCase) {
  if (repeatedSourceResult) return repeatedSourceResultModelProgram();
  if (selectedSibling) return selectedSiblingModelProgram(selectedSibling);
  const csv = input === 'csv';
  const seedName = acceptance?.sameUnit ? 'captured_input' : 'input';
  const seed = csv ? {
    id: 'seed', inputs: {events: {connector: 'local', resource: 'events', view: 'records'}},
    steps: [
      {from: 'events', filter: acceptance
        ? {lte: [{field: 'id'}, {literal: acceptance.rows}]}
        : {eq: [{field: 'id'}, {literal: 1}]}},
      {select: [{id: 'name'}, {text: 'name'}], as: seedName},
    ],
    results: {rows: {from: seedName, fields: ['id', 'text']}},
  } : valuesModelTwoStageResult.stages[0];
  // CSV capture precedes the intermediates. With no external capture the
  // literal Values producer is itself the first pre-Model stage.
  const middle = Array.from({length: csv ? intermediates : intermediates - 1}, (_, index) => ({
    id: 'intermediate_' + index,
    inputs: {previous: {result: {stage: index === 0 ? 'seed' : 'intermediate_' + (index - 1), result: 'rows'}}},
    steps: [{from: 'previous', select: ['id', 'text'], as: 'projection'}],
    results: {rows: {from: 'projection', fields: ['id', 'text']}},
  }));
  const root = store ? valuesModelStoreJsonProgram : valuesModelJsonResult;
  const main = root.stages[0];
  if (inProcess === 'same-unit') {
    return {...root, stages: [{...main, inputs: seed.inputs, steps: [...seed.steps, ...main.steps.slice(1)]}]};
  }
  const reviewed = {result: {stage: 'main', result: 'reviewed'}};
  const modelSteps = main.steps.slice(1).map(step => acceptance && step.serialize ? {
    ...step, serialize: {...step.serialize,
      ...(acceptance.sourceAfterInfer ? {fields: acceptance.sourceAfterInfer === 'registered-query'
        ? ['label', 'outcome', 'registered_amount'] : ['label', 'outcome']} : {}),
      bounds: {max_rows: engineResultRowCount(acceptance),
        max_bytes: Buffer.byteLength(engineResultContent(acceptance)) -
          Number(acceptance.outcome === 'capacity')},
    },
  } : step);
  const firstInput = acceptance ? [
    {from: acceptance.sameUnit ? seedName : 'original',
      derive: {model_text: {concat_strict: [{field: 'text'}, {literal: engineComputedTextSuffix}]}},
      as: 'computed'},
    {from: 'computed', select: ['id', {text: 'model_text'}], as: 'input'},
  ] : [{from: 'original', select: ['id', 'text'], as: 'input'}];
  const firstSteps = [...firstInput, ...modelSteps];
  if (acceptance?.sameUnit) {
    assert(csv && !store && !checkOnly);
    return {...root, stages: [{...main, inputs: seed.inputs, steps: [...seed.steps, ...firstSteps]}]};
  }
  const first = {
    ...main,
    inputs: {original: {result: {stage: middle.at(-1)?.id ?? 'seed', result: 'rows'}}},
    steps: firstSteps,
  };
  if (acceptance?.sourceAfterInfer) {
    assert(csv && !checkOnly);
    const serializer = firstSteps.at(-1);
    assert(serializer && 'serialize' in serializer);
    const {effects} = valuesModelStoreJsonProgram.stages[0];
    const registered = acceptance.sourceAfterInfer === 'registered-query';
    return {...root, stages: [seed, ...middle, {
      id: first.id, inputs: first.inputs, steps: firstSteps.slice(0, -1),
      results: {rows: {from: 'inferred', fields: ['id', 'outcome']}},
    }, {
      id: 'late_join',
      inputs: {prior: {result: {stage: first.id, result: 'rows'}},
        labels: registered ? {connector: 'crm/main', resource: 'r', view: 'v'}
          : {connector: acceptance.expireLaterSourceApproval ? 'records' : 'local',
            resource: 'labels', view: 'records'}},
      steps: [...(registered ? [
        {from: 'labels', filter: 'amount = 7', as: 'matching'},
        {from: 'prior', cross_join: {with: 'matching', right_rows: 'one', max_output_rows: 2,
          select: {id: 'left.id', label: 'left.id', outcome: 'left.outcome', registered_amount: 'right.amount'}}},
      ] : [{from: 'prior', join: {with: 'labels', kind: 'inner', cardinality: 'one_to_one',
        max_output_rows: 2, on: [{left: 'id', right: 'name'}],
        select: {id: 'left.id', label: 'right.name', outcome: 'left.outcome'}}}]),
      ...(acceptance.successorAfterSettlement ? [
        {derive: {successor_text: {concat_strict: [{field: 'label'}, {literal: engineSuccessorTextSuffix}]}},
          as: 'successor_input'},
        {from: 'successor_input', select: ['id', 'label', {text: 'successor_text'}]},
        {assert_rows: {unique_by: ['id']}},
        {...main.steps[2], as: 'successor'},
        // INFER emits the key and its outcome. The matched label equals this key.
        {from: 'successor', select: ['id', {label: 'id'}, 'outcome']},
      ] : []),
      {sort: [{id: 'asc'}]}, serializer],
      results: main.results,
      ...(store ? {effects} : {}),
    }], results: {answer: {from: {stage: 'late_join', result: 'answer'}}}};
  }
  if (!checkOnly) return {...root, stages: [seed, ...middle, first]};
  const {effects, ...before} = valuesModelStoreJsonProgram.stages[0];
  const terminal = checkOnly === 'postposed' ? {
    ...main, id: 'write', inputs: {reviewed},
    steps: [
      {from: 'reviewed', select: ['outcome'], as: 'rows'},
      {...main.steps.at(-1)!, serialize: {
        format: 'jsonl', fields: ['outcome'], name: 'one.jsonl', order_by: [{outcome: 'asc'}],
        bounds: {max_rows: 1, max_bytes: 512},
      }},
    ],
  } : {
    ...main, id: 'write', inputs: {reviewed},
    steps: [{from: 'reviewed', select: [{id: 'outcome'}, {text: 'outcome'}], as: 'input'},
      ...main.steps.slice(1)],
  };
  return {...root, stages: [seed, ...middle, {
    ...before, inputs: first.inputs, steps: firstSteps.slice(0, -1),
    results: {reviewed: {from: 'inferred', fields: ['outcome']}},
  }, {...terminal, effects}], results: {answer: {from: {stage: 'write', result: 'answer'}}}};
}

type EngineTaskAttempt = {task: number; attempt: number; logical_step_ids: string[];
  strategy_revision: number; candidates: {state: string; registration: string}[]};
type EngineRunPlan = {
  run_ref: RunReference;
  plan_view: {logical_map: {steps: {step_id: string; operator: string | null}[]}};
  execution_attempts?: EngineTaskAttempt[];
};

function checkEngineRunPlan(
  logical: EngineRunPlan['plan_view']['logical_map'], waiting: EngineRunPlan, recovered: EngineRunPlan,
  retirementOriginal?: ReturnType<typeof readEngineInternalPlan>,
): {infer: number; serialize: number} {
  assert.deepEqual(waiting.run_ref, recovered.run_ref);
  assert.deepEqual(waiting.plan_view, recovered.plan_view);
  assert.deepEqual(logical, recovered.plan_view.logical_map);
  const logicalSteps = new Map(logical.steps.map(step => [step.step_id, step.operator]));
  const tasks = recovered.execution_attempts;
  assert(tasks, 'The recovered Run projects its observed task attempts');
  const selectedRegistration = (item: EngineTaskAttempt) => {
    const selected = item.candidates.filter(candidate => candidate.state === 'selected');
    assert.equal(selected.length, 1);
    assert(typeof selected[0].registration === 'string' && selected[0].registration.length > 0);
    return selected[0].registration;
  };
  for (const item of tasks) {
    assert(Number.isSafeInteger(item.strategy_revision) && item.strategy_revision >= 0);
    selectedRegistration(item);
    assert(item.logical_step_ids.length > 0 && item.logical_step_ids.every(id => logicalSteps.has(id)));
  }
  const placement = (item: EngineTaskAttempt) =>
    [item.logical_step_ids, item.strategy_revision, selectedRegistration(item)] as const;
  const waitingAttempts = waiting.execution_attempts ?? [];
  for (const before of waitingAttempts) {
    const after: EngineTaskAttempt | undefined =
      tasks.find(item => item.task === before.task && item.attempt === before.attempt);
    assert(after, 'The saved plan keeps the original task attempt');
    assert.deepEqual(placement(after), placement(before), 'The original attempt keeps its selected placement');
  }
  let taskOwners = tasks;
  if (retirementOriginal) {
    assert.deepEqual(retirementOriginal.planView, recovered.plan_view);
    assert.deepEqual(tasks, retirementOriginal.attempts.toSorted((a, b) => a.task - b.task || a.attempt - b.attempt));
    assert.deepEqual(waitingAttempts.map(item => [item.task, item.attempt]), [[0, 1], [1, 1], [2, 1], [3, 1]]);
    const initial = tasks.filter(item => item.attempt === 1);
    assert.deepEqual(initial, waitingAttempts);
    // Approval revisits the retained stages and INFER placement in its own attempt.
    // SERIALIZE is the only new Task and the Query Source keeps its first decision.
    const continued = tasks.filter(item => item.attempt !== 1);
    assert.deepEqual(continued.map(item => item.task), [1, 2, 3, 4]);
    const serialization = continued[3];
    assert(Number.isSafeInteger(serialization.attempt) && serialization.attempt > 1);
    assert(continued.every(item => item.attempt === serialization.attempt));
    assert.deepEqual(continued.slice(0, 3).map(placement), initial.slice(1).map(placement));
    taskOwners = [...initial, serialization];
    assert.deepEqual(taskOwners.map(item => item.logical_step_ids.map(id => logicalSteps.get(id))),
      [['filter', 'select'], ['select'], ['derive', 'select', 'assert_rows'], ['infer'], ['serialize']]);
    assert.deepEqual(taskOwners.flatMap(item => item.logical_step_ids), logical.steps.map(step => step.step_id));
  } else {
    assert.equal(new Set(tasks.map(item => item.task)).size, tasks.length,
      'Every observed task has exactly one attempt');
    assert(tasks.every(item => item.attempt === 1), 'Every observed task belongs to the first attempt');
  }
  const model = taskOwners.filter(item => item.logical_step_ids.some(id => logicalSteps.get(id) === 'infer'));
  const content = taskOwners.filter(item => item.logical_step_ids.some(id => logicalSteps.get(id) === 'serialize'));
  assert.equal(model.length, 1, 'Exactly one INFER task');
  assert.equal(content.length, 1, 'Exactly one SERIALIZE task');
  assert.notEqual(model[0].task, content[0].task, 'INFER and SERIALIZE have separate task owners');
  return {infer: model[0].task, serialize: content[0].task};
}

function readEngineInternalPlan(journal: string, runDefinitionCid: string) {
  const database = new DatabaseSync(journal, {readOnly: true});
  try {
    const rows = database.prepare("SELECT body FROM actql_records WHERE namespace = 'client_runs'").all();
    assert.equal(rows.length, 1);
    const run = JSON.parse(Buffer.from(rows[0].body as Uint8Array).toString('utf8'));
    assert.equal(JSON.parse(run.run_definition).run_definition_cid, runDefinitionCid);
    const observation = JSON.parse(run.run_observation_originals);
    const {plan_view: planViewWire} = JSON.parse(observation.plan);
    const planView = JSON.parse(planViewWire) as EngineRunPlan['plan_view'];
    const attempts = database.prepare(`
      SELECT record_key, revision, body FROM actql_records
      WHERE namespace = 'client_run_execution_decisions' ORDER BY record_key
    `).all().map(row => {
      const [digest, owner, wire, ...extra] = Buffer.from(row.body as Uint8Array).toString('utf8').split('\n');
      assert.equal(extra.length, 0);
      assert.equal(owner, runDefinitionCid);
      assert.equal(digest, createHash('sha256').update(owner + '\n' + wire).digest('hex'));
      assert.equal(row.revision, 0);
      const attempt = JSON.parse(wire) as EngineTaskAttempt;
      assert(String(row.record_key).endsWith(`:${attempt.task}:${attempt.attempt}`));
      return attempt;
    });
    const coordinates = new Set<string>();
    const taskSteps = new Map<number, string[]>();
    for (const attempt of attempts) {
      assert(Number.isInteger(attempt.task) && attempt.task >= 0);
      assert(Number.isInteger(attempt.attempt) && attempt.attempt > 0);
      const coordinate = attempt.task + ':' + attempt.attempt;
      assert(!coordinates.has(coordinate), 'Repeated Task and attempt');
      coordinates.add(coordinate);
      const original = taskSteps.get(attempt.task);
      if (original) assert.deepEqual(attempt.logical_step_ids, original);
      else taskSteps.set(attempt.task, attempt.logical_step_ids);
    }
    return {planView, attempts};
  } finally {
    database.close();
  }
}

function checkEngineInternalTasks(
  journal: string,
  runDefinitionCid: string,
  waiting: ReturnType<typeof readEngineInternalPlan>,
  deferredQuery = false,
  successorAfterSettlement = false,
  recoveredAttempt?: number,
) {
  const saved = readEngineInternalPlan(journal, runDefinitionCid);
  assert.deepEqual(saved.planView, waiting.planView);
  const waitingSteps = new Set(waiting.attempts.flatMap(attempt => attempt.logical_step_ids));
  const taskFor = (operator: string, alreadyStarted?: boolean) => {
    const steps = saved.planView.logical_map.steps.filter(step =>
      step.operator === operator && (alreadyStarted === undefined || waitingSteps.has(step.step_id) === alreadyStarted));
    assert.equal(steps.length, 1, operator);
    const occurrences = saved.attempts.flatMap(attempt =>
      attempt.logical_step_ids.filter(id => id === steps[0].step_id).map(() => attempt.task));
    for (const attempt of saved.attempts) {
      assert(attempt.logical_step_ids.filter(id => id === steps[0].step_id).length <= 1, operator);
    }
    assert.equal(new Set(occurrences).size, 1, operator);
    return occurrences[0];
  };
  const filter = taskFor('filter', deferredQuery ? true : undefined);
  const infer = taskFor('infer', successorAfterSettlement ? true : undefined);
  const successor = successorAfterSettlement ? taskFor('infer', false) : undefined;
  const serialize = taskFor('serialize');
  assert(filter < infer && infer < serialize);
  if (successor !== undefined) assert(infer < successor && successor < serialize);
  assert(waiting.attempts.some(attempt => attempt.task === filter));
  if (recoveredAttempt !== undefined) {
    for (const original of waiting.attempts) {
      assert.deepEqual(saved.attempts.find(decision =>
        decision.task === original.task && decision.attempt === original.attempt), original);
    }
    assert.deepEqual(saved.attempts.filter(decision => decision.task === infer),
      waiting.attempts.filter(decision => decision.task === infer),
      'A settled Model keeps its original execution decision');
    const join = taskFor('join');
    const sort = taskFor('sort');
    if (successor === undefined) {
      assert.equal(sort, join);
    } else {
      assert(join < successor && successor < sort && sort <= serialize);
    }
    assert(infer < join && join < serialize);
    for (const task of new Set([join, sort, serialize])) {
      assert.deepEqual(saved.attempts.filter(decision => decision.task === task).map(decision => decision.attempt),
        [recoveredAttempt], 'A newly started Task keeps the admitted recovery attempt');
    }
  }
  return {filter, infer, ...(successor === undefined ? {} : {successor}), serialize};
}

function readEnginePublicationReceipt(journal: string, runDefinitionCid: string, sourceCount: number) {
  const database = new DatabaseSync(journal, {readOnly: true});
  try {
    const published = publicationWiresForRun(database, 'actql-public-index-entry/0.1', runDefinitionCid);
    assert.equal(published.length, 1, 'One committed receipt for the original Run');
    const {run_receipt_cid: receiptCid} = JSON.parse(String(published[0].wire));
    assert(typeof receiptCid === 'string');
    const stored = database.prepare(`SELECT body FROM actql_records
      WHERE namespace = 'publication_contract' AND record_key = ?`).get(receiptCid);
    assert(stored);
    const body = Buffer.from(stored.body as Uint8Array);
    const receipt: {receipt_identity_cid: string; result_manifest: {run_definition_cid: string};
      source_evidence_cids: string[]; observation_set: {content_generation_cids: string[]};
      external_observation_evidence: {kind: string; evidence_cid: string}[]} = JSON.parse(body.toString('utf8'));
    assert.equal(receipt.receipt_identity_cid, receiptCid);
    assert.equal(receipt.result_manifest.run_definition_cid, runDefinitionCid);
    assert.equal(receipt.source_evidence_cids.length, sourceCount);
    assert.equal(new Set(receipt.source_evidence_cids).size, sourceCount);
    const generations = receipt.external_observation_evidence.filter(evidence => evidence.kind === 'content_generation');
    assert.equal(generations.length, 1, 'One retained Content generation occurrence in the receipt');
    const generationCid = generations[0].evidence_cid;
    assert.deepEqual(receipt.observation_set.content_generation_cids, [generationCid]);
    return {generationCid, receiptCid: receipt.receipt_identity_cid,
      digest: createHash('sha256').update(body).digest('hex')};
  } finally {
    database.close();
  }
}

async function checkLateRegisteredQueries() {
  const failures: Error[] = [];
  for (const entry of ['cli', 'sdk'] as const) {
    try {
      await checkProjectModelApproval('all', [], undefined, {
        entry, input: 'csv', intermediates: 1, store: false,
        acceptance: {transport: entry === 'cli' ? 'cli' : 'local', rows: 2,
          outcome: 'success', internalResult: true, sourceAfterInfer: 'registered-query'},
      });
    } catch (cause) {
      failures.push(new Error(`Late registered Query ${entry}`, {cause}));
    }
  }
  return failures;
}

async function checkEnginePublicAcceptance(output: 'result' | 'store' | undefined) {
  const failures = [];
  for (const store of [false, true]) {
    if (output && store !== (output === 'store')) continue;
    for (const transport of ['cli', 'local', 'https'] as const) {
      const controls = transport === 'https' ? ['cancel', 'capacity', 'reply-loss', 'revoked'] as const
        : ['cancel', 'capacity', 'reply-loss'] as const;
      const cases: EngineAcceptance[] = [
        ...engineAcceptanceRows.map(rows => ({transport, rows, outcome: 'success' as const})),
        ...controls.map(outcome => ({transport, rows: 1 as const, outcome})),
        ...(transport === 'cli' ? [] : [{transport, rows: 1 as const, outcome: 'restart-after-settlement' as const}]),
      ];
      for (const acceptance of cases) {
        const label = engineAcceptanceLabel(acceptance, store);
        try {
          await checkProjectModelApproval('all', [], undefined, {
            entry: transport === 'cli' ? 'cli' : 'sdk',
            input: 'csv', intermediates: 1, store, acceptance,
          });
        } catch (cause) {
          report.push({enginePublicAcceptance: label, sourceSha, status: 'failed'});
          failures.push(new Error('Engine public acceptance ' + label, {cause}));
        }
      }
    }
  }
  if (failures.length) throw new AggregateError(failures, 'Engine public acceptance');
}

function engineAcceptanceLabel({transport, rows, outcome, sameUnit, sourceAfterInfer, modelCancellation,
  successorAfterSettlement}: EngineAcceptance, store: boolean) {
  const label = [transport, store ? 'store' : 'result', rows, outcome];
  if (sameUnit) label.push('same-unit');
  if (sourceAfterInfer) label.push(sourceAfterInfer === 'registered-query' ? 'later-registered-query' : 'later-source');
  if (successorAfterSettlement) label.push('model-successor');
  if (modelCancellation !== undefined) label.push('model-cancel-' + modelCancellation);
  return label.join('/');
}

async function checkModelUnitImportMatrix(suite: 'standalone' | 'with-installed-run-shapes') {
  const sharedCoverage = suite === 'with-installed-run-shapes';
  const failures = [];
  for (const input of ['csv', 'values'] as const) {
    for (const intermediates of [1, 3] as const) {
      // Existing two-stage Result checks cover VALUES/1 without STORE.
      // Installed Run shapes a-m1-w1 covers VALUES/1 with STORE.
      if (sharedCoverage && input === 'values' && intermediates === 1) continue;
      for (const store of [false, true]) {
        for (const entry of ['cli', 'sdk'] as const) {
          try {
            await checkProjectModelApproval('all', [], undefined, {entry, input, intermediates, store});
          } catch (error) {
            failures.push(new Error(`Model Unit imports ${entry}/${input}/${intermediates}/${store ? 'store' : 'result'}`, {cause: error}));
          }
        }
      }
    }
  }
  for (const checkOnly of ['two-models', 'postposed'] as const) {
    // Installed Run shapes b-m1-w1 checks and executes postposed Content.
    if (sharedCoverage && checkOnly === 'postposed') continue;
    for (const entry of ['cli', 'sdk'] as const) {
      try {
        await checkProjectModelApproval('all', [], undefined, {
          entry, input: 'values', intermediates: 1, store: true, checkOnly,
        });
      } catch (error) {
        failures.push(new Error(`Model Unit imports Check ${entry}/${checkOnly}`, {cause: error}));
      }
    }
  }
  if (failures.length) throw new AggregateError(failures, 'Installed Model Unit import checks failed');
}

async function checkInstalledModelPreparationRefusal(root: string, endpoint: string, certificate: string,
  installer: string, scenario: ModelPreparationRefusalCase, observeProvider: () => {modelSends: number; restGets: number}) {
  const project = join(root, scenario);
  const home = join(root, 'home-' + scenario);
  const lookup = scenario === 'lookup-model-egress';
  const mismatch = scenario === 'csv-model-policy-mismatch';
  const undeclaredWriter = scenario === 'undeclared-effect-writer';
  const itemLimit = scenario.endsWith('-item-limit');
  const store = scenario.startsWith('csv-store-');
  const phase = itemLimit ? 'ready' : 'preparation_failed';
  const itemLimitMessage = 'Model input exceeded its item limit';
  const problem = undeclaredWriter ? 'ClientProgramUnsupported' : itemLimit ? 'ACTQL_E_EXECUTION_LIMIT'
    : mismatch ? 'ACTQL_E_DISPATCH_PREPARATION_UNAVAILABLE' : 'ACTQL_E_EGRESS_PROVENANCE_UNKNOWN';
  const operator = join(home, '.config', 'actql');
  await mkdir(operator, {recursive: true, mode: 0o700});
  await writeFile(join(operator, 'host.json'), canonicalText({version: 'actql-host/0.1'}), {flag: 'wx'});
  const nativeCli = join(platformPackage, 'bin/actql-native-client');
  const env = {...process.env, HOME: home, NODE_EXTRA_CA_CERTS: certificate,
    ACTQL_TEST_NATIVE_LOCAL_CLI: nativeCli};
  const program = join(project, undeclaredWriter ? 'original.json' : 'original.aql');
  const source = undeclaredWriter ? await undeclaredEffectWriterProgram() : (lookup ? [
    'SELECT f.path AS id, f.path AS text, c.content AS original, f.path AS tag',
    'FROM LIST_FILES(local) AS f',
    'JOIN local.contents AS c USING (resource, version)',
    '|> ASSERT UNIQUE BY (id)',
    '|> INFER `model-task:first.v1` ITEM KEY (id) INPUT (text = text) KEEP (id, tag, original) AS assessment',
    '|> SELECT id, tag, original, assessment.outcome AS outcome, assessment.value AS value',
    '|> RESULT answer;',
  ] : [
    itemLimit ? csvModelInput.replace('WHERE id = 1', 'WHERE id <= 2') : csvModelInput,
    '|> ASSERT UNIQUE BY (id)',
    '|> INFER `model-task:first.v1` ITEM KEY (id) INPUT (text = text) AS assessment',
    '|> SELECT assessment.outcome AS outcome',
    ...(store
      ? ["|> SERIALIZE FORMAT JSONL ORDER BY outcome OPTIONS (name = 'one.jsonl', max_rows = 1, max_bytes = 512)"]
      : []),
    '|> RESULT answer',
    ...(store
      ? ['|> EFFECT STORE destination.files SET (path = name, content = content)']
      : []),
  ]).join('\n');
  const policyInput = project + '.policy-program.json';
  await writeFile(policyInput, canonicalText({file: basename(program), format: undeclaredWriter ? 'json' : 'aql', source,
    ...(undeclaredWriter ? {fixture: {modelItems: 1, logicalStoreOnly: true,
      modelDataPolicy: JSON.parse(modelObservationPolicy([]))}} : {})}), {flag: 'wx'});
  await execFileAsync(process.execPath, [installer, project, endpoint, sourceSha, 'direct-project', certificate,
    lookup ? 'lookup-file-store' : undeclaredWriter ? 'csv' : 'csv-file-store', platformPackage,
    itemLimit || undeclaredWriter ? '--match-model-policy' : mismatch ? '--mismatched-model-policy' : '--omit-resource-classifications',
    policyInput], {cwd: consumer, env, timeout: 30000});
  if (undeclaredWriter) {
    const config = JSON.parse(await readFile(join(project, 'source', 'config.json'), 'utf8'));
    assert.equal(config.native.local.effect_http_installation, undefined);
    const connectors = JSON.parse(await readFile(join(project, 'source', 'connectors.json'), 'utf8'));
    assert.deepEqual(Object.keys(connectors.connections), ['local']);
    await assert.rejects(stat(join(project, 'destination')), {code: 'ENOENT'});
  }
  const native = (...args: string[]) => execFileAsync(process.execPath, [cli, '--mode', 'local', '--config-root',
    join(project, 'source'), '--config-file', 'config.json', '--input-root', project, ...args],
  {cwd: project, env, timeout: 30000});
  const assertStopped = (state: WireRunStateShape) => {
    assert.deepEqual([state.status, state.control?.physical_stop, state.result_available, state.terminal_error?.code],
      ['failed', 'confirmed', false, problem]);
  };
  const checkCli = async () => {
    const cliProgram = ['--format', undeclaredWriter ? 'aql-json' : 'aql', '--program-file', basename(program)];
    const issued = await native('new-submission', '--request-id', scenario + '-cli');
    await writeFile(join(project, 'cli-submission.json'), issued.stdout, {flag: 'wx'});
    const selector = ['--submission-ref-file', 'cli-submission.json'];
    const cliStart = native('run', ...cliProgram, '--json',
      ...selector, '--operation-attempt-id', scenario + '-cli');
    await assert.rejects(cliStart, (error: {code: number; stdout: string; stderr: string}) => {
      assert.equal(error.code, 1);
      if (itemLimit) {
        const stopped: WireRunStateShape = JSON.parse(error.stdout);
        assertStopped(stopped);
        assert.deepEqual(stopped.terminal_error, {code: problem, message: itemLimitMessage});
      } else if (undeclaredWriter) {
        assert.equal(error.stdout, '');
        assert.deepEqual(JSON.parse(error.stderr), {code: problem,
          message: 'The original input could not be prepared with the installed implementation limits.'});
      } else {
        assert.equal(error.stdout, '');
        assert(error.stderr.includes(problem), error.stderr);
      }
      return true;
    });
    const cliCold = native('lookup-submission', ...selector);
    const cliSaved = JSON.parse((await cliCold).stdout);
    assert(cliStart.child.pid && cliCold.child.pid && cliStart.child.pid !== cliCold.child.pid);
    assert.equal(cliSaved.phase, phase);
    assert.deepEqual(cliSaved.submissionRef, JSON.parse(issued.stdout));
    const cliStatus = async () => {
      const saved = JSON.parse((await native('status', '--ref-file', 'cli-run.json', ...selector, '--json')).stdout);
      assert.deepEqual(saved.ref, cliSaved.ref);
      assert.deepEqual(saved.submissionRef, cliSaved.submissionRef);
      return saved.state;
    };
    if (itemLimit) {
      assert(cliSaved.ref);
      await writeFile(join(project, 'cli-run.json'), JSON.stringify(cliSaved.ref), {flag: 'wx'});
      const state: WireRunStateShape = await cliStatus();
      assertStopped(state);
    } else {
      assert.equal(cliSaved.ref, undefined);
      assert.equal(cliSaved.problem.code, problem);
    }
    return {saved: cliSaved, coldPid: cliCold.child.pid, status: cliStatus};
  };
  const checkSdk = async () => {
    const sdkReceipt = join(project, 'sdk-submission.json');
    const sdk = (step: 'submit' | 'cold') => execFileAsync(process.execPath, ['--input-type=module', '-e',
      installedModelPreparationRefusalSdk, project, program, sdkReceipt, step, problem, phase,
      ...(undeclaredWriter ? ['json'] : [])], {cwd: consumer, env, timeout: 30000});
    const sdkStart = sdk('submit');
    const sdkStarted = await sdkStart;
    const sdkCold = sdk('cold');
    const sdkSaved = JSON.parse((await sdkCold).stdout);
    assert(sdkStart.child.pid && sdkCold.child.pid && sdkStart.child.pid !== sdkCold.child.pid);
    return {saved: sdkSaved, coldPid: sdkCold.child.pid, started: sdkStarted.stdout};
  };
  // Keep the two entrances on the same adopted Project and run their separate
  // submissions in order. A failed entrance still leaves the other observable.
  const beforeCli = observeProvider();
  const [cliOutcome] = await Promise.allSettled([checkCli()]);
  if (!undeclaredWriter && cliOutcome.status === 'rejected') throw cliOutcome.reason;
  const beforeSdk = observeProvider();
  const [sdkOutcome] = await Promise.allSettled([checkSdk()]);
  if (!undeclaredWriter && sdkOutcome.status === 'rejected') throw sdkOutcome.reason;
  const afterSdk = observeProvider();
  const providerCounts = {
    cli: {posts: beforeSdk.modelSends - beforeCli.modelSends, gets: beforeSdk.restGets - beforeCli.restGets},
    sdk: {posts: afterSdk.modelSends - beforeSdk.modelSends, gets: afterSdk.restGets - beforeSdk.restGets},
  };
  if (undeclaredWriter) {
    console.log(JSON.stringify({scenario, providerCounts}));
  }
  if (cliOutcome.status === 'rejected' || sdkOutcome.status === 'rejected') {
    const failures = [cliOutcome, sdkOutcome].flatMap((outcome, index) => outcome.status === 'rejected'
      ? [new Error(index === 0 ? 'CLI writer/preparation refusal' : 'SDK writer/preparation refusal', {cause: outcome.reason})]
      : []);
    throw new AggregateError(failures, scenario);
  }
  const {saved: cliSaved, coldPid: cliColdPid, status: cliStatus} = cliOutcome.value;
  const {saved: sdkSaved, coldPid: sdkColdPid, started: sdkStarted} = sdkOutcome.value;
  assert.equal(cliSaved.phase, sdkSaved.phase);
  if (itemLimit) {
    const cliStopped = await cliStatus();
    assertStopped(cliStopped);
    assert.equal(cliStopped.terminal_error?.message, itemLimitMessage);
    assert.deepEqual(cliStopped.terminal_error, sdkSaved.problem);
    assert.deepEqual(sdkSaved, JSON.parse(sdkStarted));
  } else {
    assert.deepEqual(cliSaved.problem, sdkSaved.problem);
  }
  if (undeclaredWriter) {
    assert.deepEqual(providerCounts, {cli: {posts: 0, gets: 0}, sdk: {posts: 0, gets: 0}});
    await assert.rejects(stat(join(project, 'destination')), {code: 'ENOENT'});
  } else {
    assert.deepEqual(await readdir(join(project, 'destination')), []);
  }

  const database = new DatabaseSync(join(project, localSqliteFormat.storeLocation.stateDirectory,
    localSqliteFormat.storeLocation.journalDatabaseFile), {readOnly: true});
  try {
    assert.equal(database.prepare("SELECT count(*) AS n FROM actql_records WHERE namespace = 'client_runs'").get()?.n,
      itemLimit ? 2 : 0);
    assert.deepEqual(database.prepare(`SELECT namespace FROM actql_records
      WHERE namespace IN ('public_index','committed_result','client_model_call_originals',
        'client_model_call_settlements','client_effect_row_receipt')`).all(), []);
  } finally {
    database.close();
  }
  return {scenario, problem: sdkSaved.problem, savedPhase: cliSaved.phase, runs: itemLimit ? 2 : 0,
    cliColdPid, sdkColdPid, ...(undeclaredWriter ? {providerCounts} : {})};
}

const csvApprovalSelections = ['csv-cli', 'csv-sdk'] as const;
const valuesResultSelections = ['values-result-cli', 'values-result-sdk',
  'values-result-two-stage-cli', 'values-result-two-stage-sdk'] as const;
const filteredCsvApprovals = [
  {selection: 'csv-model-filtered-cli', entry: 'cli', variant: 'csv', storeRefusal: ''},
  {selection: 'csv-model-filtered-sdk', entry: 'sdk', variant: 'csv', storeRefusal: ''},
  {selection: 'csv-store-model-filtered-cli', entry: 'cli', variant: 'csv-file-store', storeRefusal: ''},
  {selection: 'csv-store-model-filtered-sdk', entry: 'sdk', variant: 'csv-file-store', storeRefusal: ''},
  {selection: 'csv-store-model-filtered-allow-cli', entry: 'cli', variant: 'csv-file-store', storeRefusal: 'ACTQL_E_ACCOUNT_DENIED'},
  {selection: 'csv-store-model-filtered-allow-sdk', entry: 'sdk', variant: 'csv-file-store', storeRefusal: 'ACTQL_E_ACCOUNT_DENIED'},
] as const;
const sharedLookupApprovals = [
  {selection: 'shared-lookup-cli', entry: 'cli'},
  {selection: 'shared-lookup-sdk', entry: 'sdk'},
] as const;
const sharedLookupImportApprovals = [
  {selection: 'shared-lookup-direct-cli', entry: 'cli', receivers: 'direct'},
  {selection: 'shared-lookup-direct-sdk', entry: 'sdk', receivers: 'direct'},
  {selection: 'shared-lookup-mixed-cli', entry: 'cli', receivers: 'mixed'},
  {selection: 'shared-lookup-mixed-sdk', entry: 'sdk', receivers: 'mixed'},
] as const;
const sharedLookupTwoDirectApprovals = [
  {selection: 'shared-lookup-two-direct-cli', entry: 'cli', receivers: 'two-direct'},
  {selection: 'shared-lookup-two-direct-sdk', entry: 'sdk', receivers: 'two-direct'},
] as const;
const sharedLookupJoinedListingApprovals = joinedListingShapes.flatMap(shape =>
  (['cli', 'sdk'] as const).map(entry => ({selection: `shared-lookup-${shape}-listing-${entry}` as const, entry, shape})));
const independentLookupApprovals = ([3, 4] as const).flatMap(acquisitions =>
  (['store', 'result', 'serialize'] as const).flatMap(output =>
    (['cli', 'sdk'] as const).map(entry => ({
      selection: `independent-lookup-${acquisitions === 4 ? 'four-' : ''}${output}-${entry}` as const,
      entry, output, acquisitions,
    }))));
type ProjectModelApprovalSelection = 'all' | 'without-large-file' | 'cli' | 'sdk' | 'values-store'
  | 'lookup-result-cli' | 'lookup-result-sdk'
  | 'lookup-result-two-model-cli' | 'lookup-result-two-model-sdk' | 'lookup-result-cancel-second-sdk'
  | SharedLookupSettlementSelection
  | typeof csvApprovalSelections[number] | typeof valuesResultSelections[number]
  | typeof filteredCsvApprovals[number]['selection'] | typeof sharedLookupApprovals[number]['selection']
  | typeof sharedLookupImportApprovals[number]['selection']
  | typeof sharedLookupTwoDirectApprovals[number]['selection']
  | typeof sharedLookupJoinedListingApprovals[number]['selection']
  | typeof independentLookupApprovals[number]['selection']
  | 'csv-int64' | 'read-only-effect';

function issueProjectModelTestCertificate(root: string) {
  const key = join(root, 'key.pem'), certificate = join(root, 'ca.pem');
  execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048', '-keyout', key, '-out', certificate,
    '-days', '1', '-subj', '/CN=localhost', '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'], {stdio: 'ignore'});
  return {key, certificate};
}

async function prepareProjectModelHttpCheck(root: string, endpoint: string, certificate: string,
  selected: boolean, scenario: Parameters<typeof adoptedDirectModelProfile>[0],
  sources: 'file' | 'csv' | 'csv-file-store' = 'file') {
  const installer = fileURLToPath(new URL('./fixtures/adopted-direct-model-project.mjs', import.meta.url));
  const name = sources === 'csv-file-store' ? 'adopted-csv-explanation' :
    selected ? 'selected-execution' : 'unselected-execution';
  const project = join(root, name);
  const home = join(root, 'home-' + name);
  const env = {...process.env, HOME: home, NODE_EXTRA_CA_CERTS: certificate,
    ACTQL_TEST_NATIVE_LOCAL_CLI: join(platformPackage, 'bin/actql-native-client')};
  await mkdir(home, {mode: 0o700});
  if (sources !== 'file') {
    const operator = join(home, '.config', 'actql');
    await mkdir(operator, {recursive: true, mode: 0o700});
    await writeFile(join(operator, 'host.json'), canonicalText({version: 'actql-host/0.1'}),
      {mode: 0o600, flag: 'wx'});
  }
  await execFileAsync(process.execPath, [installer, project, endpoint, sourceSha, scenario, certificate,
    sources, platformPackage, ...(selected ? [] : ['--omit-execution-selection'])],
  {cwd: consumer, env, timeout: 30000});
  const program = join(project, 'original.json');
  const journal = join(project, localSqliteFormat.storeLocation.stateDirectory,
    localSqliteFormat.storeLocation.journalDatabaseFile);
  await writeFile(program, canonicalText(adoptedDirectModelProgram));
  const native = (...args: string[]) => execFileAsync(process.execPath, [cli, '--mode', 'local', '--config-root',
    join(project, 'source'), '--config-file', 'config.json', '--input-root', project, ...args],
  {cwd: project, env, timeout: 90000});
  const input = ['--format', 'json', '--program-file', basename(program), '--json'];
  return {project, env, program, journal, native, input};
}

async function checkAndRejectUnavailableModel(
  {project, env, program, journal, native, input}: Awaited<ReturnType<typeof prepareProjectModelHttpCheck>>,
  requestId: string,
) {
  const checked = JSON.parse((await native('check', ...input)).stdout);
  requireAdoptedModelCheck(checked, journal, false);
  const sdk = JSON.parse((await execFileAsync(process.execPath,
    ['--input-type=module', '-e', projectModelApprovalClient, project, 'check-unavailable-model', program, journal],
    {cwd: consumer, env, timeout: 30000})).stdout);
  assert.deepEqual(sdk.runnable, checked.report.runnable);
  assert.equal(sdk.physicalStarts, 0);

  const issued = await native('new-submission', '--request-id', requestId);
  const reference = requestId + '.json';
  await writeFile(join(project, reference), issued.stdout);
  const selector = ['--submission-ref-file', reference];
  await assert.rejects(native('run', ...input, ...selector, '--operation-attempt-id', requestId),
    (error: {code: number; stdout: string; stderr: string}) => {
      assert.equal(error.code, 1);
      assert.equal(error.stdout, '');
      assert.match(error.stderr, /ClientProgramUnsupported/);
      return true;
    });
  const lookup = JSON.parse((await native('lookup-submission', ...selector)).stdout);
  assert.equal(lookup.phase, 'preparation_failed');
  assert.deepEqual(lookup.submissionRef, JSON.parse(issued.stdout));
  assert.deepEqual(lookup.problem, sdk.problem);
  assert.equal(lookup.ref, undefined);
  requireAdoptedModelCheck(checked, journal, false);
  return {cli: checked.report.runnable, sdk};
}

const contentBeforeModelCheckProgram = {
  version: 'actql/0.1',
  id: 'c1-serialized-input-original',
  stages: [{id: 'main', inputs: {}, steps: [
    {values: {schema: {id: {type: 'number', nullable: false}}, rows: [{id: 7}]}, as: 'seed'},
    {serialize: {format: 'jsonl', fields: ['id'], name: 'out.jsonl',
      preserve_order: true, bounds: {max_rows: 1, max_bytes: 128}}, as: 'attachment'},
    {assert_rows: {unique_by: ['name']}},
    {infer: {contract: 'model-task:first.v1', key: 'name', input: {text: {field: 'name'}}}, as: 'classified'},
  ], results: {answer: {from: 'classified', fields: ['name', 'outcome', 'value']}}}],
  results: {answer: {from: {stage: 'main', result: 'answer'}}},
};

async function checkSerializedCsvModelRefusal() {
  const root = join(scratch.path, 'serialized-csv-model-refusal');
  await mkdir(root, {mode: 0o700});
  const {key, certificate} = issueProjectModelTestCertificate(root);
  const scenario = 'direct-project';
  const profile = adoptedDirectModelProfile(scenario);
  const [unit] = contentBeforeModelCheckProgram.stages;
  const [, serialization, assertRows, infer] = unit.steps;
  assert(serialization.serialize);
  const {format, name, bounds} = serialization.serialize;
  const programText = canonicalText({...contentBeforeModelCheckProgram, id: 'serialized-csv-model-resume',
    stages: [{...unit, inputs: {events: {connector: 'local', resource: 'events', view: 'records'}}, steps: [
      {from: 'events', select: ['id', 'name'], as: 'selected'},
      {...serialization, from: 'selected', serialize: {format, name, bounds, fields: ['name'], order_by: [{id: 'asc'}]}},
      assertRows, infer,
    ]}]});
  const programSha256 = createHash('sha256').update(programText).digest('hex');
  let requests = 0;
  const provider = createServer({key: await readFile(key), cert: await readFile(certificate)}, (_, response) => {
    requests++;
    response.destroy();
  });
  const listening = once(provider, 'listening');
  provider.listen(0, '127.0.0.1');
  await listening;
  const endpoint = `https://localhost:${(provider.address() as AddressInfo).port}${profile.path}`;
  const failures: Error[] = [];
  try {
    for (const csvRows of [0, 1] as const) {
      const directory = join(root, `rows-${csvRows}`);
      await mkdir(directory);
      const csvText = csvRows === 0 ? 'id,name\n' : 'id,name\n1,first\n';
      const evidence = {case: 'serialized-csv-model-refusal', sourceSha, csvRows, programSha256,
        csvSha256: createHash('sha256').update(csvText).digest('hex')};
      const before = requests;
      try {
        const {project, env, journal, program} = await prepareProjectModelHttpCheck(
          directory, endpoint, certificate, true, scenario, 'csv');
        await writeFile(join(project, 'data/events.csv'), csvText);
        await writeFile(program, programText);
        // Both the CSV case and the VALUES case require the same checked and
        // saved refusal, with no physical start before or after submission.
        const {stdout} = await execFileAsync(process.execPath,
          ['--input-type=module', '-e', projectModelApprovalClient, project,
            'check-unavailable-model', basename(program), journal], {cwd: consumer, env, timeout: 30000});
        const sdk = JSON.parse(stdout);
        const database = new DatabaseSync(journal, {readOnly: true});
        try {
          const phases = database.prepare(`SELECT json_extract(CAST(body AS TEXT), '$.phase') AS phase
            FROM actql_records WHERE namespace = 'client_submitted_intents'`).all().map(row => row.phase);
          const execution = database.prepare(`SELECT namespace FROM actql_records
            WHERE namespace IN ('client_runs', 'model_evidence_custody', 'client_model_call_originals',
              'client_model_call_settlements', 'client_effect_row_receipt', 'public_index')`).all();
          assert.deepEqual(phases, ['preparation_failed']);
          assert.deepEqual(execution, []);
          assert.equal(requests - before, 0);
          report.push({...evidence, status: 'passed', sdk, submissionPhases: phases, runs: 0, requests: 0});
        } finally {database.close();}
      } catch (cause) {
        report.push({...evidence, status: 'failed', requests: requests - before});
        failures.push(new Error(`Serialized CSV to Model refusal (${csvRows} input rows)`, {cause}));
      }
    }
    if (failures.length) throw new AggregateError(failures, 'Installed serialized CSV Model refusal');
  } finally {
    provider.closeAllConnections();
    await new Promise<void>((resolve, reject) => provider.close(error => error ? reject(error) : resolve()));
  }
}

async function checkAdoptedCsvExplanation(root: string, origin: string, key: string, certificate: string) {
  const scenario = 'direct-project-https';
  const {project, env, journal, native} = await prepareProjectModelHttpCheck(root,
    origin + adoptedDirectModelProfile(scenario).path, certificate, true, scenario, 'csv-file-store');
  const program = join(project, 'csv-explanation.sql');
  const csv = join(project, 'data/events.csv');
  const programArgs = ['--format', 'sql', '--program-file', basename(program)];
  const submissionRef = join(project, 'csv-explanation-submission.json');
  const runRef = join(project, 'csv-explanation-run.json');
  await writeFile(program, "SELECT name FROM local.events WHERE id = 1 |> RESULT answer\n");
  // The same authored CSV request needs the adopted Project publication.
  const standalone = join(root, 'csv-explain-environment-only');
  await mkdir(standalone, {mode: 0o700});
  const configuration = join(project, 'source');
  const {version, native: {check_environment}} =
    JSON.parse(await readFile(join(configuration, 'config.json'), 'utf8'));
  await writeFile(join(standalone, 'config.json'), canonicalText({version, native: {check_environment}}));
  await writeFile(join(standalone, check_environment.file),
    await readFile(join(configuration, check_environment.file)));
  const refusal = child([cli, '--mode', 'local', '--config-root', standalone, '--config-file', 'config.json',
    '--input-root', project, 'explain', ...programArgs, '--json'], project, env, 'unadopted-csv-explanation', 1);
  assert.equal(refusal.stdout.trim(), '');
  const problem = JSON.parse(refusal.stderr) as {code: string; message: string};
  assert.equal(problem.code, 'ACTQL_E_PREPARATION_FAILED');
  assert.match(problem.message, /\[Frontend\]$/u);
  assertNoAdoptedModelRun(journal);
  assert.deepEqual((await readdir(standalone)).sort(), ['config.json', check_environment.file].sort());
  report.push({case: 'unadopted-csv-explanation', sourceSha, code: problem.code, phase: 'Frontend',
    exit: refusal.status, runs: 0});
  const sdk = async (phase: string, transport: 'local' | 'https') => {
    const command = execFileAsync(process.execPath, ['--input-type=module', '-e', projectModelApprovalClient,
      project, phase, program, journal, '0', 'csv-file-store', '', '',
      JSON.stringify({transport, key, certificate, reference: runRef})], {cwd: consumer, env, timeout: 30000});
    const {stdout} = await command;
    assert(command.child.pid);
    return {pid: command.child.pid, value: JSON.parse(stdout)};
  };
  await rename(csv, csv + '.explain-held');
  let choices: ReturnType<typeof staticSourceChoices>;
  let compiledPlanCid: string;
  try {
    const planned = JSON.parse((await native('explain', ...programArgs, '--explanation-json')).stdout);
    const local = await sdk('explain-adopted-source', 'local');
    const https = await sdk('explain-adopted-source', 'https');
    choices = staticSourceChoices(planned);
    compiledPlanCid = planned.plan.compiled_plan_cid;
    for (const result of [planned, local.value, https.value]) {
      assertUnobservedSourcePlan(result.plan);
      assert.equal(result.plan.compiled_plan_cid, planned.plan.compiled_plan_cid);
      assert.deepEqual(result.plan.logical_map, planned.plan.logical_map);
      assert.deepEqual(staticSourceChoices(result), choices);
    }
    assert.deepEqual(choices.map(item => [item.view?.connector, item.view?.resource, item.acquisition, item.reason]),
      [['local', 'events', 'query', 'implementation_unavailable']]);
    const db = new DatabaseSync(journal, {readOnly: true});
    try {
      assert.equal(db.prepare(`SELECT 1 FROM actql_records WHERE
        namespace IN ('client_runs','client_run_execution_decisions') LIMIT 1`).get(), undefined);
    } finally {db.close();}
  } finally {await rename(csv + '.explain-held', csv);}
  const submission = await native('new-submission', '--request-id', 'adopted-csv-explanation');
  await writeFile(submissionRef, submission.stdout, {flag: 'wx'});
  const submitted = native('run', ...programArgs, '--json', '--submission-ref-file', basename(submissionRef),
    '--operation-attempt-id', 'adopted-csv-explanation');
  const run = JSON.parse((await submitted).stdout);
  assert(submitted.child.pid);
  assert.deepEqual([run.status, run.control.physical_stop], ['succeeded', 'confirmed']);
  await rename(csv, csv + '.explain-held');
  try {
    const saved = JSON.parse((await native('explain', '--run', run.run_id, '--json')).stdout);
    assert.equal(saved.plan_view.compiled_plan_cid, compiledPlanCid);
    await writeFile(runRef, JSON.stringify(saved.run_ref), {flag: 'wx'});
    const {pid: coldPid, value: cold} = await sdk('read-explained-source-cold', 'https');
    assert.notEqual(coldPid, submitted.child.pid);
    assert.deepEqual(cold.ref, saved.run_ref);
    const receipts = readCommittedRunSourceEvidence(project, cold.ref.runDefinitionCid, [csv]);
    assert.deepEqual(receipts.map(value => [value.source_contract_cid, value.completeness]),
      [[choices[0].view?.contract_cid, 'complete']]);
    assert.deepEqual([cold.rows, cold.physicalStarts], [[{name: 'first'}], 0]);
    const evidence = {case: 'adopted-csv-explanation', sourceSha, providerIo: 0, runsDuringExplain: 0,
      explained: ['cli', 'sdk-local', 'https'], compiledPlanCid,
      submitPid: submitted.child.pid, coldPid, physicalStarts: cold.physicalStarts};
    const sourceReceipts = receipts.map(({source_contract_cid, source_evidence_cid, completeness}) =>
      ({contractCid: source_contract_cid, evidenceCid: source_evidence_cid, completeness}));
    report.push({...evidence, choices, run: saved.run_ref, coldRunDefinitionCid: cold.ref.runDefinitionCid,
      savedCompiledPlanCid: saved.plan_view.compiled_plan_cid, sourceReceipts});
    console.log(JSON.stringify({...evidence, runDefinitionCid: cold.ref.runDefinitionCid,
      choices: choices.map(({acquisition, reason}) => ({acquisition, reason}))}));
  } finally {await rename(csv + '.explain-held', csv);}
}

type ProjectModelHttpCheckCase = 'check-http-selected' | 'check-http-unselected' | 'content-before-model';

async function checkProjectModelHttpParity(phase: 'check' | 'explain' = 'check') {
  if (phase === 'explain') {
    await checkProjectModelHttpCase(phase);
    return;
  }
  const cases: readonly ProjectModelHttpCheckCase[] = [
    'check-http-selected', 'check-http-unselected', 'content-before-model',
  ];
  const failures: Error[] = [];
  for (const selected of cases) {
    try {
      await checkProjectModelHttpCase(selected);
    } catch (cause) {
      report.push({case: selected, sourceSha, status: 'failed'});
      failures.push(new Error(selected, {cause}));
    }
  }
  if (failures.length) throw new AggregateError(failures, 'Installed Model HTTP Check cases failed');
}

async function checkProjectModelHttpCase(phase: ProjectModelHttpCheckCase | 'explain') {
  const root = join(scratch.path, phase === 'explain' ? 'http-static-explanation' : phase);
  await mkdir(root, {mode: 0o700});
  const {key, certificate} = issueProjectModelTestCertificate(root);
  let modelSends = 0, restGets = 0, requests = 0, connections = 0;
  const provider = createServer({key: await readFile(key), cert: await readFile(certificate)}, (request, response) => {
    requests++;
    if (request.method === 'POST') modelSends++;
    if (request.method === 'GET') restGets++;
    response.destroy();
  });
  provider.on('connection', () => { connections++; });
  const peerTraffic = () => ({connections, requests, modelSends, restGets});
  const noPeerTraffic = {connections: 0, requests: 0, modelSends: 0, restGets: 0};
  const listening = once(provider, 'listening');
  provider.listen(0, '127.0.0.1');
  await listening;
  try {
    const scenario = 'direct-project';
    const origin = `https://localhost:${(provider.address() as AddressInfo).port}`;
    const endpoint = origin + adoptedDirectModelProfile(scenario).path;
    if (phase === 'explain') {
      const {project, env, journal, native, input} = await prepareProjectModelHttpCheck(
        root, endpoint, certificate, true, scenario);
      const adoptedPlan = JSON.parse((await native('explain', ...input)).stdout);
      assert.equal(adoptedPlan.provider_io, 0);
      assert(adoptedPlan.logical_map.steps.some((step: {operator: string}) => step.operator === 'infer'));
      const source = join(project, 'source');
      const standalone = join(root, 'model-check-environment-only');
      await mkdir(standalone, {mode: 0o700});
      const {version, native: {check_environment}} = JSON.parse(await readFile(join(source, 'config.json'), 'utf8'));
      await writeFile(join(standalone, 'config.json'), canonicalText({version, native: {check_environment}}));
      await writeFile(join(standalone, check_environment.file), await readFile(join(source, check_environment.file)));
      await assert.rejects(execFileAsync(process.execPath, [cli, '--mode', 'local', '--config-root',
        standalone, '--config-file', 'config.json', '--input-root', project, 'explain', ...input],
      {cwd: project, env, timeout: 90000}), (error: {code: number; stdout: string; stderr: string}) => {
        assert.equal(error.code, 1);
        assert.equal(error.stdout, '');
        assert.match(error.stderr, /LocalOriginalModelUnavailable/u);
        return true;
      });
      assert.deepEqual((await readdir(standalone)).sort(), ['config.json', check_environment.file].sort());
      assertNoAdoptedModelRun(journal);
      assert.deepEqual(peerTraffic(), noPeerTraffic);
      await checkAdoptedCsvExplanation(root, origin, key, certificate);
      assert.deepEqual(peerTraffic(), noPeerTraffic);
      return;
    }
    const selected = phase !== 'check-http-unselected';
    const projectCheck = await prepareProjectModelHttpCheck(root, endpoint, certificate, selected, scenario);
    if (phase === 'content-before-model') {
      const {project} = projectCheck;
      const program = join(project, 'content-before-model.json');
      await writeFile(program, canonicalText(contentBeforeModelCheckProgram));
      const refused = await checkAndRejectUnavailableModel({...projectCheck, program,
        input: ['--format', 'json', '--program-file', basename(program), '--json'],
      }, 'content-before-model-cli');
      assert.deepEqual(peerTraffic(), noPeerTraffic);
      const evidence = {case: 'content-before-model', sourceSha, ...refused, ...peerTraffic(), runs: 0};
      report.push(evidence);
      console.log(JSON.stringify(evidence));
      return;
    }
    const {project, env, program, journal, native, input} = projectCheck;
    const readCheckJournal = () => {
      const database = new DatabaseSync(journal, {readOnly: true});
      try {
        const work = database.prepare(`SELECT count(*) AS total FROM actql_records
          WHERE namespace IN ('client_model_call_scopes', 'client_model_call_originals',
            'client_model_call_settlements')`).get()!.total;
        const {uses, claims} = countSourceCredentialJournalEntries(project);
        return {modelWork: work, credentialUses: uses, credentialClaims: claims};
      } finally { database.close(); }
    };
    const checked = JSON.parse((await native('check', ...input)).stdout);
    requireAdoptedModelCheck(checked, journal, selected);
    const noModelWork = {modelWork: 0, credentialUses: 0, credentialClaims: 0};
    const cliJournal = readCheckJournal();
    assert.deepEqual(cliJournal, noModelWork);
    assert.deepEqual(peerTraffic(), noPeerTraffic);
    const sdk = JSON.parse((await execFileAsync(process.execPath,
      ['--input-type=module', '-e', projectModelApprovalClient, project, phase, program, journal],
      {cwd: consumer, env, timeout: 30000})).stdout);
    assert.deepEqual(sdk.runnable, checked.report.runnable);
    const sdkJournal = readCheckJournal();
    assert.deepEqual(sdkJournal, noModelWork);
    assert.equal(sdk.physicalStarts, 0);
    assert.deepEqual(peerTraffic(), noPeerTraffic);
    const evidence = {case: phase, sourceSha,
      cli: {verdict: checked.report.verdict, runnable: checked.report.runnable},
      sdk, journal: {cli: cliJournal, sdk: sdkJournal}, ...peerTraffic(), runs: 0};
    report.push(evidence);
    console.log(JSON.stringify(evidence));
  } finally {
    provider.closeAllConnections();
    await new Promise<void>((resolve, reject) => provider.close(error => error ? reject(error) : resolve()));
  }
}

function checkSelectedSiblingModelApproval(entry: 'cli' | 'sdk', resource: keyof typeof selectedSiblingValues) {
  return checkProjectModelApproval('all', [], undefined, {
    entry, input: 'csv', intermediates: 0, store: false, selectedSibling: resource,
  });
}

type LookupOccurrenceAuthorityCase = {
  entry: 'cli' | 'sdk';
  lookup: 'declared' | 'site';
  denied: boolean;
};

async function checkProjectModelApproval(cases: ProjectModelApprovalSelection,
  refusalCases: ModelPreparationRefusalCase[] = [],
  csvSizing?: {variant: 'original' | 1 | 2 | 4 | 'structure'; observeBytes: (bytes: number) => void},
  units?: ModelUnitImportCase,
  lookupAuthority?: LookupOccurrenceAuthorityCase) {
  const csvVariant = csvSizing?.variant ?? 'original';
  const largeFileOnly = cases === 'cli' || cases === 'sdk';
  const lookupResultEntry = cases.startsWith('lookup-result-') ? (cases.endsWith('-cli') ? 'cli' : 'sdk') : undefined;
  const lookupResult = lookupResultEntry !== undefined;
  const settlementCut = (Object.keys(sharedLookupSettlementCuts) as SharedLookupSettlementCut[])
    .find(cut => cases === `lookup-result-settlement-${cut}-${lookupResultEntry}`);
  const cancelSecondLookupModel = cases === 'lookup-result-cancel-second-sdk';
  const sharedPureLookup = cases.startsWith('lookup-result-two-model-') || cancelSecondLookupModel || settlementCut !== undefined;
  const csvModelEntry = cases === 'csv-cli' ? 'cli' : cases === 'csv-sdk' ? 'sdk' : undefined;
  const csvInt64Only = cases === 'csv-int64';
  const filteredCsv = filteredCsvApprovals.find(({selection}) => selection === cases);
  const sharedLookupImports = [...sharedLookupImportApprovals, ...sharedLookupTwoDirectApprovals]
    .find(({selection}) => selection === cases);
  const twoDirectLookup = sharedLookupImports?.receivers === 'two-direct';
  const joinedListingLookup = sharedLookupJoinedListingApprovals.find(({selection}) => selection === cases);
  const independentLookup = independentLookupApprovals.find(({selection}) => selection === cases);
  const independentModelInputs = independentLookup && independentLookupModelInputs(independentLookup.acquisitions);
  const sharedLookupEntry = independentLookup?.entry ?? joinedListingLookup?.entry ?? sharedLookupImports?.entry ??
    sharedLookupApprovals.find(({selection}) => selection === cases)?.entry;
  const valuesResultEntry = cases.startsWith('values-result-') ? (cases.endsWith('-cli') ? 'cli' : 'sdk') : undefined;
  const twoStageValuesResult = cases.startsWith('values-result-two-stage-');
  const readOnlyEffect = cases === 'read-only-effect';
  const valuesStoreOnly = units?.store ?? (cases === 'values-store' || readOnlyEffect);
  const acceptance = units?.acceptance;
  const sibling = units?.selectedSibling;
  const repeatedSourceResult = units?.repeatedSourceResult;
  const scenario = readOnlyEffect ? 'direct-project-https' : 'direct-project';
  const profile = adoptedDirectModelProfile(scenario);
  const installer = fileURLToPath(new URL('./fixtures/adopted-direct-model-project.mjs', import.meta.url));
  const unitName = units && (acceptance
    ? 'engine-' + engineAcceptanceLabel(acceptance, units.store).replaceAll('/', '-')
    : sibling ? `selected-sibling-${units.entry}-${sibling}`
    : repeatedSourceResult ? `repeated-source-result-${units.entry}`
    : `model-units-${units.entry}-${units.input}-${units.intermediates}-${units.inProcess ?? units.checkOnly ?? (units.emptySeed ? 'empty-result' : units.store ? 'store' : 'result')}`);
  const authorityName = lookupAuthority &&
    `lookup-authority-${lookupAuthority.entry}-${lookupAuthority.lookup}-${lookupAuthority.denied ? 'deny' : 'allow'}`;
  const root = join(scratch.path, authorityName ?? unitName ?? (refusalCases.length ? 'project-model-preparation-refusal'
    : sharedPureLookup ? cases : lookupResultEntry ? `pure-lookup-infer-${lookupResultEntry}`
    : filteredCsv ? cases : valuesStoreOnly ? 'values-model-store' : csvInt64Only ? 'project-model-approval-csv-int64'
    : csvModelEntry ? `project-model-approval-csv-${csvModelEntry}-${csvVariant}`
    : valuesResultEntry || sharedLookupEntry ? cases : 'project-model-approval'));
  await mkdir(root, {mode: 0o700});
  const {key, certificate} = issueProjectModelTestCertificate(root);
  let modelSends = 0, restGets = 0;
  let cancelWhileProviderHeld: (() => Promise<void>) | undefined, providerReturns = 0;
  let expireSourceWhileProviderHeld: (() => Promise<void>) | undefined;
  let modelInput = 'first';
  const acceptedInputs = new Set<string>();
  const settlementInputs = new Set<string>();
  const expectedSettlementInputs = settlementCutPaths.flatMap(path => [path, path + ':second']);
  const expectedContent = independentLookup ? independentLookupRows.map(canonicalText).join('\n') + '\n'
    : engineResultContent(acceptance);
  const sourceEvidenceCount = acceptance?.sourceAfterInfer ? 2 : 1;
  const expectedContentCid = 'sha256:' + createHash('sha256').update(expectedContent).digest('hex');
  let savedMaterialBytes: number | undefined;
  let failure: unknown;
  const provider = createServer({key: await readFile(key), cert: await readFile(certificate)}, async (request, response) => {
    try {
      if (request.method === 'GET') restGets++;
      assert.equal(request.method, 'POST');
      assert.equal(request.url, profile.path);
      modelSends++;
      let wire = '';
      for await (const piece of request) { wire += piece; assert(wire.length <= 32768); }
      if (acceptance) {
        const {messages} = JSON.parse(wire);
        const {text} = JSON.parse(messages[1].content);
        assert(typeof text === 'string');
        const match = /^engine-row-([1-9][0-9]*)(:computed|:successor)$/u.exec(text);
        assert(match, 'INFER must receive the value produced by the local computed column');
        const id = Number(match[1]);
        assert(Number.isSafeInteger(id) && id >= 1 && id <= acceptance.rows,
          'The filtered-out CSV row must never be sent');
        assert(!acceptedInputs.has(text), 'An already entered Model input must never be sent again');
        assert(match[2] === engineComputedTextSuffix || acceptance.successorAfterSettlement);
        checkAdoptedDirectModelRequest(profile, request.headersDistinct, wire, engineRowName(id) + match[2]);
        acceptedInputs.add(text);
      } else if (settlementCut !== undefined) {
        const {messages} = JSON.parse(wire);
        const {text} = JSON.parse(messages[1].content);
        assert(expectedSettlementInputs.includes(text), 'Expected the saved Lookup source row and occurrence');
        assert(!settlementInputs.has(text), 'Each Model input can be sent only once across cut and recovery');
        checkAdoptedDirectModelRequest(profile, request.headersDistinct, wire, text);
        settlementInputs.add(text);
      } else if (independentLookup) {
        const {text} = JSON.parse(JSON.parse(wire).messages[1].content);
        assert(independentModelInputs?.includes(text), 'Model input must come from its own checked Source');
        assert(!acceptedInputs.has(text), 'An original Model row must not be sent twice');
        checkAdoptedDirectModelRequest(profile, request.headersDistinct, wire, text);
        acceptedInputs.add(text);
      } else checkAdoptedDirectModelRequest(profile, request.headersDistinct, wire, modelInput);
      if (acceptance?.outcome === 'reply-loss') {
        if (acceptance.modelCancellation !== undefined) {
          assert(cancelWhileProviderHeld);
          assert.equal(response.headersSent, false);
          response.once('close', () => { providerReturns++; });
          await cancelWhileProviderHeld();
          return;
        }
        response.destroy();
        return;
      }
      if (expireSourceWhileProviderHeld) await expireSourceWhileProviderHeld();
      response.writeHead(200, {'content-type': 'application/json', 'x-request-id': 'ph1-original'});
      response.end(profile.response);
    } catch (error) { failure ??= error; response.destroy(); }
  });
  const listening = once(provider, 'listening');
  provider.listen(0, '127.0.0.1');
  await listening;
  try {
    const endpoint = `https://localhost:${(provider.address() as AddressInfo).port}${profile.path}`;
    if (refusalCases.length) {
      for (const refusalCase of refusalCases) {
        report.push(await checkInstalledModelPreparationRefusal(root, endpoint, certificate, installer, refusalCase,
          () => ({modelSends, restGets})));
      }
      assert.deepEqual({modelSends, restGets}, {modelSends: 0, restGets: 0});
      assert.ifError(failure);
      return;
    }
    for (const entry of ['cli', 'sdk'] as const) {
      if (units && units.entry !== entry) continue;
      if (lookupAuthority && lookupAuthority.entry !== entry) continue;
      if (lookupResultEntry && entry !== lookupResultEntry) continue;
      if (readOnlyEffect && entry !== 'sdk') continue;
      if (largeFileOnly && entry !== cases) continue;
      if (csvModelEntry && entry !== csvModelEntry) continue;
      if (filteredCsv && entry !== filteredCsv.entry) continue;
      if (valuesResultEntry && entry !== valuesResultEntry) continue;
      if (sharedLookupEntry && entry !== sharedLookupEntry) continue;
      // The public CLI resolves its runtime from the Native platform package.
      // Adopt its library paths before opening the same installation through it.
      const runtimeArguments = entry === 'cli' ? [platformPackage] : [];
      // Both installations use exactly the same VALUES Program and reviewer.
      const variants = units ? [units.store ? 'json-values-file-store' : 'values-result'] as const
        : lookupAuthority ? [lookupAuthority.lookup === 'declared' ? 'declared-lookup-file-store' : 'lookup-file-store'] as const
        : lookupResult ? ['lookup-result'] as const
        : sharedLookupEntry ? ['shared-lookup-file-store'] as const
        : filteredCsv ? [filteredCsv.variant]
        : valuesResultEntry ? ['values-result'] as const : csvInt64Only ? ['csv-int64'] as const : [
        'none', 'unused-declared', 'file', 'file-rest', 'listing', 'file-store', 'large-file-store', 'large-file',
        'values-file-store', 'json-values-file-store', 'declared', 'declared-file-store', 'csv', 'csv-file-store', 'sdk-open-csv-file-store', 'lookup-file-store', 'two-row-source-lookup-file-store',
        'large-lookup-file-store', 'declared-lookup-file-store',
        'resident-first-lookup-file-store', 'resident-last-lookup-file-store',
      ] as const;
      for (const variant of variants) {
        const jsonValuesStore = variant === 'json-values-file-store';
        const valuesResult = variant === 'values-result';
        const valuesStore = variant === 'values-file-store' || jsonValuesStore;
        if ((jsonValuesStore && readOnlyEffect) || valuesStore !== valuesStoreOnly ||
          (largeFileOnly && variant !== 'large-file') || (csvModelEntry && variant !== 'csv') ||
          (cases === 'without-large-file' && (variant === 'large-file' || variant === 'csv'))) continue;
        const large = variant.startsWith('large-');
        const lookup = lookupResult || variant.endsWith('lookup-file-store');
        const twoRowSource = variant === 'two-row-source-lookup-file-store';
        const sharedLookup = variant === 'shared-lookup-file-store' || sharedPureLookup;
        const deferredRegisteredQuery = acceptance?.sourceAfterInfer === 'registered-query';
        const resident = variant.startsWith('resident-') || deferredRegisteredQuery;
        const declared = variant.startsWith('declared');
        const sdkOpen = variant === 'sdk-open-csv-file-store';
        if (sdkOpen && entry !== 'cli') continue;
        const signed64 = variant === 'csv-int64';
        const csv = units ? units.input === 'csv' : variant === 'csv' || variant === 'csv-file-store' || sdkOpen || signed64;
        const expectedModelOccurrences = sharedLookup || units?.checkOnly === 'two-models' ||
          acceptance?.successorAfterSettlement ? 2 : 1;
        const expectedModelSends = independentModelInputs ? independentModelInputs.length
          : settlementCut !== undefined ? 4
          : acceptance ? acceptance.rows * expectedModelOccurrences : (sharedLookup ? 2 : 1);
        const sources = resident ? 'resident-lookup-file-store' : valuesStore || valuesResult ? 'csv-file-store'
          : lookup && !declared ? 'lookup-file-store' : large || variant === 'listing' ? 'file-store'
          : variant === 'unused-declared' ? 'declared' : sdkOpen || signed64 ? 'csv-file-store' : variant;
        const before = modelSends;
        modelInput = repeatedSourceResult ? 'first/first/first/first'
          : twoDirectLookup ? 'label-for-first' : variant === 'values-file-store' ? 'alpha' : 'first';
        const csvSuffix = typeof csvVariant === 'number' ? `-text-${csvVariant}x`
          : csvVariant === 'structure' ? '-structure' : '';
        const name = authorityName ?? (independentLookup
          ? `${entry}-independent-lookup-${independentLookup.acquisitions === 4 ? 'four-' : ''}${independentLookup.output === 'store' ? 'file-store' : independentLookup.output}`
          : `${entry}-${variant}${csvSuffix}${twoStageValuesResult ? '-two-stage' : ''}`);
        const project = join(root, name);
        const home = join(root, 'home-' + name);
        const env: NodeJS.ProcessEnv = {...process.env, HOME: home, NODE_EXTRA_CA_CERTS: certificate,
          ACTQL_TEST_NATIVE_LOCAL_CLI: join(platformPackage, 'bin/actql-native-client')};
        await mkdir(home, {mode: 0o700});
        let deferredRegisteredContract: string | undefined;
        if (resident) {
          const {environment, sourceOriginal} = await inspectNativeLocalSourceFixture();
          const source = sourceOriginal.native.source;
          const view = environment.source_views.find(item => item.contract_cid === source.source_contract_cid);
          assert(view);
          if (deferredRegisteredQuery) deferredRegisteredContract = source.source_contract_cid;
          source.engine.library = duckdbLibrary;
          const {schema} = view.output as {schema: {cid: string}};
          Object.assign(source, {query_aliases: [{name: 'fixture.records', source_ref: source.source_ref,
            schema_contract_cid: schema.cid}]});
          const database = join(home, 'records.duckdb');
          const db = await DuckDBInstance.create(database, {storage_compatibility_version: 'v1.0.0'});
          try {
            const connection = await db.connect();
            try {
              await connection.run('CREATE TABLE records(id DOUBLE NOT NULL, amount DOUBLE)');
              await connection.run(deferredRegisteredQuery
                ? 'INSERT INTO records VALUES (1, 7), (2, 9)'
                : 'INSERT INTO records VALUES (1, 7)');
            } finally { connection.closeSync(); }
          } finally { db.closeSync(); }
          await writeFile(project + '.resident.json', canonicalText({database, environment, source}), {flag: 'wx'});
        }
        const store = independentLookup ? independentLookup.output === 'store' : variant.endsWith('file-store');
        const storeRefusal = acceptance?.outcome === 'capacity'
          ? 'ACTQL_E_EXECUTION_LIMIT' : filteredCsv?.storeRefusal ?? '';
        const cutSettlement = acceptance?.outcome === 'restart-after-settlement';
        const cutInitialSettlement = cutSettlement && acceptance?.sourceAfterInfer === true;
        const engineStopped = acceptance && acceptance.outcome !== 'success' && !cutSettlement ? acceptance.outcome : undefined;
        const signedStore = store && !storeRefusal && !readOnlyEffect;
        if (sources.endsWith('file-store')) {
          const operator = join(home, '.config', 'actql');
          await mkdir(operator, {recursive: true, mode: 0o700});
          // The adopted external reviewer supplies its own Host document.
          if (!(signedStore || acceptance && store) || entry === 'cli') {
            await writeFile(join(operator, 'host.json'), canonicalText({version: 'actql-host/0.1'}),
              {mode: 0o600, flag: 'wx'});
          }
        }
        const format = jsonValuesStore || valuesResult || sharedLookup ? 'json' : valuesStore || csv ? 'aql'
          : store || large || declared || lookupResult || variant === 'listing' ? 'sql' : 'json';
        const program = join(project, 'original.' + format), reference = join(project, 'submission.json');
        const journal = join(project, localSqliteFormat.storeLocation.stateDirectory,
          localSqliteFormat.storeLocation.journalDatabaseFile);
        const select = lookup
          ? declared
            ? 'SELECT f.name AS id, f.name AS text FROM drive.files AS f JOIN drive.contents AS c USING (resource, version)'
            : (twoRowSource
              ? "WITH listed AS (SELECT path, resource, version FROM LIST_FILES(local, paths => ['events.csv', 'first'])), " +
                'chosen AS (SELECT path, resource, version FROM listed ORDER BY path DESC LIMIT 1) ' +
                'SELECT f.path AS id, c.path AS text FROM chosen AS f '
              : large
              ? "WITH chosen AS (SELECT path, resource, version FROM LIST_FILES(local) WHERE path = 'first') " +
                'SELECT f.path AS id, c.path AS text FROM chosen AS f '
              : "SELECT f.path AS id, c.path AS text FROM LIST_FILES(local, paths => ['first']) AS f ") +
              'JOIN local.contents AS c ON f.resource = c.resource AND f.version = c.version'
          : declared ? "SELECT name AS id, name AS text FROM drive.files WHERE name = 'first'"
          : signed64 ? 'SELECT id, name AS text FROM local.events WHERE id = 1'
          : csv ? csvModelInput
          : large ? "SELECT path AS id, path AS text FROM LIST_FILES(local) WHERE path = 'first'"
          : "SELECT path AS id, path AS text FROM LIST_FILES(local, paths => ['first'])";
        const authoritySelect = lookupAuthority && (lookupAuthority.lookup === 'declared'
          ? "WITH documents AS (" + select + "), selected AS (SELECT name FROM local.events WHERE id = 1)"
          : "WITH documents AS (" + select + "), selected AS (SELECT name FROM records.labels WHERE name = 'first')")
          + ' SELECT d.id, d.text FROM documents AS d JOIN selected AS s ON d.id = s.name MAX_OUTPUT_ROWS 1';
        const infer = ' ' + fileModelSteps.join(' ');
        const save = " |> SERIALIZE FORMAT JSONL ORDER BY outcome OPTIONS (name = 'one.jsonl', max_rows = 1, max_bytes = 512)" +
          ' |> RESULT answer |> EFFECT STORE destination.files SET (path = name, content = content)';
        const records = 'selected_records AS (SELECT id, amount FROM fixture.records WHERE amount = 7)';
        const documents = "documents AS (SELECT c.path AS path, 1 AS id FROM LIST_FILES(local, paths => ['first']) AS f " +
          'JOIN local.contents AS c ON f.resource = c.resource AND f.version = c.version)';
        const mixed = variant === 'resident-first-lookup-file-store' ? [records, documents] : [documents, records];
        const statement = resident
          ? 'WITH ' + mixed.join(', ') + ' SELECT d.path AS id, d.path AS text FROM documents AS d ' +
            'JOIN selected_records AS r ON d.id = r.id MAX_OUTPUT_ROWS 1' + infer
          : select + infer;
        // The structure variant adds two intermediate relations and more
        // projected columns while keeping the same Model row and result.
        const literal = typeof csvVariant === 'number' ? 'z'.repeat(2048 * csvVariant) : undefined;
        const csvSelect = csvVariant === 'structure'
          ? 'WITH original_rows AS (SELECT id, name, name AS review_key, name AS review_text FROM local.events WHERE id = 1), ' +
            'matching_rows AS (SELECT review_key, review_text, name FROM original_rows WHERE review_key = review_text) ' +
            'SELECT review_key AS id, review_text AS text FROM matching_rows WHERE name = review_text'
          : literal === undefined ? undefined : csvModelInput + ` AND name < '${literal}'`;
        const csvProgram = csvSelect === undefined ? csvModelProgram
          : [csvSelect, ...fileModelSteps, '|> RESULT answer'].join('\n');
        const source = units?.emptySeed ? canonicalText(valuesEmptyResultModelProgram())
          : units ? canonicalText(modelUnitImportProgram(units))
          : variant === 'csv' ? csvProgram
          : valuesResult ? canonicalText(twoStageValuesResult ? valuesModelTwoStageResult : valuesModelJsonResult)
          : independentLookup ? canonicalText(independentLookupModelProgram(independentLookup.output, independentLookup.acquisitions))
          : sharedPureLookup ? canonicalText(settlementCut !== undefined
            ? sharedLookupSettlementCutProgram : sharedLookupModelResultProgram)
          : joinedListingLookup ? canonicalText(sharedLookupJoinedListingProgram(joinedListingLookup.shape))
          : sharedLookup ? canonicalText(sharedLookupImports
            ? sharedLookupModelImportStoreProgram(sharedLookupImports.receivers) : sharedLookupModelStoreProgram)
          : jsonValuesStore ? canonicalText(valuesModelStoreJsonProgram)
          : valuesStore ? valuesModelStoreProgram : format !== 'json'
          ? (authoritySelect === undefined ? statement : authoritySelect + infer) + (store ? save : ' |> RESULT answer')
          : canonicalText(adoptedDirectModelProgram);
        const policyInput = project + '.policy-program.json';
        const storeReview = entry === 'cli' ? 'initial-local' : 'external-signature';
        const policySource = sibling ? canonicalText(coveringSiblingPolicyProbe(sibling)) : source;
        await writeFile(policyInput, canonicalText({file: basename(program), format, source: policySource,
          ...(signedStore || acceptance || sharedPureLookup || independentLookup || sibling ? {fixture: {
            modelItems: expectedModelSends, ...(signedStore || acceptance && store ? {storeReview} : {}),
            ...(lookupAuthority === undefined ? {} : {lookupAuthority: {
              lookup: lookupAuthority.lookup, denied: lookupAuthority.denied,
            }}),
            ...(settlementCut !== undefined ? {additionalResultNames: ['first']} : {}),
            ...(acceptance ? {engineCsvRows: acceptance.rows} : {}),
            ...(acceptance?.successorAfterSettlement ? {dependentModel: 'explain'} : {}),
            ...(cutInitialSettlement ? {settledEffectRecovery: true} : {}),
            ...(acceptance?.modelCancellation === undefined ? {} : {modelCancellation: acceptance.modelCancellation}),
            ...((acceptance?.internalResult || sharedLookup) && engineStoreDefaultsFile
              ? {engineStoreDefaultsFile} : {}),
            ...(acceptance?.sourceAfterInfer === true && !acceptance.expireLaterSourceApproval ? {secondTable: true} : {}),
            ...(acceptance?.expireLaterSourceApproval ? {expireLaterSourceApproval: true} : {}),
            ...(sibling ? {secondTable: true, csvInputs: selectedSiblingCsvInputs, engineStoreDefaultsFile} : {}),
            ...(independentLookup ? {secondTable: true, csvInputs: {
              ...independentLookupCsvInputs,
              ...(independentLookup.acquisitions === 4 ? {extras: independentLookupExtras} : {}),
            },
              ...(engineStoreDefaultsFile ? {engineStoreDefaultsFile} : {})} : {}),
            ...(twoDirectLookup ? {secondTable: true, csvInputs: sharedLookupTwoDirectCsvInputs} : {}),
            ...(joinedListingLookup?.shape === 'join' ? {csvInputs: {events: sharedLookupTwoDirectCsvInputs.events}} : {}),
            ...(joinedListingLookup?.shape === 'cross-join' ? {csvInputs: {events: 'id,name\n1,first\n'}} : {}),
          }} : {})}), {flag: 'wx'});
        const runtime = await realpath(runtimeArguments[0] ?? join(localNode, '_build/local-runtime'));
        await execFileAsync(process.execPath, [installer, project, endpoint, sourceSha, scenario, certificate,
          sources, runtime, csv && !filteredCsv ? '--eight-row-source' : '--match-model-policy', policyInput], {cwd: consumer, env, timeout: 30000});
        if (sibling) await writeFile(program, source);
        const observeStoreReview = acceptance && !engineStopped && signedStore ? observeEffectRetirement(project) : undefined;
        if (twoRowSource) assert.deepEqual((await readdir(join(project, 'data'))).sort(), ['events.csv', 'first']);
        if (filteredCsv) {
          const csvWire = await readFile(join(project, 'data/events.csv'), 'utf8');
          assert.equal(csvWire.split('\n').length - 2, 256);
        }
        if (large) {
          // The adopted directory already contains events.csv and first.
          // Keep all 256 physical observations but only one Model call.
          const data = join(project, 'data');
          for (let i = 0; i < 254; i++) await writeFile(join(data, 'empty-' + i), '', {flag: 'wx'});
          assert.equal((await readdir(data)).length, 256);
        }
        if (readOnlyEffect) {
          await checkReadOnlyEffect(project, project, 'ordinary', program, 'ordinary', env);
          await checkReadOnlyEffect(project, project, 'https', program, 'https', env, [key, certificate]);
          assert.deepEqual(await readdir(join(project, 'destination')), []);
          assert.equal(modelSends, before);
          assert.equal(restGets, 0);
          continue;
        }
        const lookupOriginals = () => {
          const db = new DatabaseSync(journal, {readOnly: true});
          try {
            const rows = db.prepare(`SELECT namespace, record_key, revision, body FROM actql_records
              WHERE namespace IN ('client_lookup_activation_originals','client_lookup_page_originals')
              ORDER BY namespace, record_key`).all();
            if (settlementCut !== undefined) {
              assertTwoKeySettlementLookup(rows);
            } else {
              assert.deepEqual(rows.map(row => row.namespace), ['client_lookup_activation_originals', 'client_lookup_page_originals']);
              assert.equal(rows[0].record_key, rows[1].record_key);
            }
            if (twoRowSource) {
              const activation = JSON.parse(Buffer.from(rows[0].body as Uint8Array).toString('utf8'));
              assert.equal(JSON.parse(activation.key_set).tuples.length, 1);
            }
            return rows.map(row => [row.namespace, row.record_key, row.revision,
              createHash('sha256').update(row.body as Uint8Array).digest('hex')]);
          } finally {db.close();}
        };
        let originals: ReturnType<typeof lookupOriginals> | undefined;
        let beforeFirstModelApproval: {modelSends: number; effectReceipts: number} | undefined;
        const deferredSourceStage = acceptance?.sourceAfterInfer
          ? (JSON.parse(source).stages as {id: string}[]).findIndex(stage => stage.id === 'late_join')
          : undefined;
        let firstSourceReceipt: unknown[] | undefined;
        let terminalSourceProgress: unknown[][] | undefined;
        let deferredBeforeApproval: unknown[] | undefined;
        let deferredAfterModelApproval: unknown[] | undefined;
        let sourceApprovalRevision: bigint | undefined;
        let sourceLoanBeforeApproval: {scopeCid: string; inputCid: string; ackRevision: string} | undefined;
        const deferredSourceProgress = (runId: string) => {
          assert(deferredSourceStage !== undefined && deferredSourceStage > 0);
          const {run, revision} = retainedRun(runId);
          assert(typeof run.source_progress === 'string', 'The original Run must carry Source progress');
          const progress: unknown[][] = JSON.parse(run.source_progress);
          assert(Array.isArray(progress) && progress.length === 2 && progress.every(Array.isArray));
          const original = progress.find(row => row[0] === 0 && row[1] === 0 && row[2] === null);
          const deferred = progress.find(row => row[0] === deferredSourceStage && row[1] === 0 && row[2] === null);
          assert(original && deferred, 'The two states must belong to their authored Direct Source occurrences');
          return {progress, original, deferred, revision};
        };
        let repeatedSourceReceipt: unknown[] | undefined;
        let repeatedSourceAtPublication: unknown[] | undefined;
        const singleSourceReceipt = (runId: string) => {
          const {run, revision} = retainedRun(runId);
          assert(typeof run.source_progress === 'string');
          const progress: unknown[][] = JSON.parse(run.source_progress);
          assert.equal(progress.length, 1);
          const [receipt] = progress;
          assert.deepEqual(receipt.slice(0, 3), [0, 0, null]);
          assert(assertSourceReceived(receipt, receipt.length === 6 ? 'stored' : 'absent') <= revision);
          return receipt;
        };
        // The signing and cold processes cannot obtain the selected row again.
        const withdrawInput = async (runId: string) => {
          if (csvModelEntry !== undefined || twoStageValuesResult) {
            const db = new DatabaseSync(journal, {readOnly: true});
            try {
              const material = db.prepare(`SELECT sum(length(CAST(body AS BLOB))) AS bytes FROM actql_records
                WHERE namespace = 'client_task_run_materials'`).get();
              const predicateBytes = Buffer.byteLength(literal ?? '');
              assert(material && typeof material.bytes === 'number' && material.bytes > predicateBytes);
              savedMaterialBytes = material.bytes;
              report.push({projectModelApprovalWaiting: name, predicateBytes,
                savedMaterialBytes, modelSends: modelSends - before});
            } finally {db.close();}
          }
          if (repeatedSourceResult) {
            assert.equal(modelSends, before);
            assert.deepEqual(modelWork(), {entries: 0, settlements: 0});
            assert(!storeEvidence().some(([namespace]) => namespace === 'public_index'));
            repeatedSourceReceipt = singleSourceReceipt(runId);
          }
          if (lookup) originals = lookupOriginals();
          if (sharedLookup) beforeFirstModelApproval = {modelSends, effectReceipts: await checkUnwritten()};
          if (resident && !deferredRegisteredQuery) {
            await rename(join(project, 'records.duckdb'), join(project, 'withheld.duckdb'));
          }
          if (lookup || large || declared || csv) {
            const input = declared ? 'drive.json' : csv ? 'data/events.csv' : 'data/first';
            await rename(join(project, input), join(project, 'held-first'));
            if (settlementCut !== undefined) {
              await rename(join(project, 'data/events.csv'), join(project, 'held-events.csv'));
            }
            if (deferredSourceStage !== undefined) {
              const {progress, original, deferred, revision} = deferredSourceProgress(runId);
              const received = assertSourceReceived(original);
              assert(cutInitialSettlement ? received <= revision : received < revision);
              assert.deepEqual(deferred, [deferredSourceStage, 0, null, 'not_started']);
              sourceApprovalRevision = revision;
              assert.equal(sourceRetirement(runId).retirement, undefined);
              firstSourceReceipt = original;
              deferredBeforeApproval = deferred;
              if (acceptance?.outcome === 'success') {
                const saved = retainedRun(runId);
                assert.equal(saved.revision, revision);
                const checkpoint = JSON.parse(JSON.parse(saved.run.checkpoint).checkpoint);
                assert.deepEqual([checkpoint.kind, checkpoint.run_id, checkpoint.run_definition_cid],
                  ['model_invocation', runId, saved.runDefinitionCid]);
                const database = new DatabaseSync(journal, {readOnly: true});
                try {
                  const exact = database.prepare('SELECT revision, body FROM actql_records WHERE namespace = ? AND record_key = ?');
                  const scope = exact.get('client_model_call_scopes', saved.runDefinitionCid);
                  assert(scope?.body instanceof Uint8Array);
                  assert.equal(scope.revision, 0);
                  assert.equal(scope.body.byteLength, 142);
                  const pair = Buffer.from(scope.body);
                  const scopeCid = pair.toString('utf8', 0, 71);
                  const inputCid = pair.toString('utf8', 71);
                  assert.match(scopeCid, /^sha256:[0-9a-f]{64}$/u);
                  assert.match(inputCid, /^sha256:[0-9a-f]{64}$/u);
                  assert.deepEqual(checkpoint.required_artifact,
                    {artifact_type: 'model_invocation_scope', artifact_cid: scopeCid});
                  const loan = exact.get('model_evidence_custody', `captured-input:${saved.runDefinitionCid}:${inputCid}`);
                  assert(loan?.body instanceof Uint8Array && loan.body.byteLength > 0);
                  assert.equal(loan.revision, 0);
                  const holding = readModelApprovalSourceReservations(project, saved.runDefinitionCid);
                  assert.deepEqual(holding.map(item => item.slot), [progress.indexOf(original)]);
                  assert.equal(modelSends, before);
                  sourceLoanBeforeApproval = {scopeCid, inputCid, ackRevision: received.toString()};
                } finally {database.close();}
              }
            }
          }
        };
        const destination = join(project, 'destination');
        const retainDeferredReceipt = (runId: string) => {
          const {original, deferred, revision} = deferredSourceProgress(runId);
          assert.deepEqual(original, firstSourceReceipt);
          assert(sourceApprovalRevision !== undefined);
          const receivedRevision = assertSourceReceived(deferred, 'stored');
          assert(sourceApprovalRevision < receivedRevision && receivedRevision <= revision);
          deferredAfterModelApproval = deferred;
        };
        const effectReceiptCount = () => {
          const db = new DatabaseSync(journal, {readOnly: true});
          try {
            return db.prepare("SELECT count(*) AS n FROM actql_records WHERE namespace='client_effect_row_receipt'").get()?.n;
          } finally {db.close();}
        };
        const checkUnwritten = async () => {
          assert.deepEqual(await readdir(destination), []);
          const effectReceipts = effectReceiptCount();
          assert.strictEqual(effectReceipts, 0);
          return effectReceipts;
        };
        const storeEvidence = () => {
          const db = new DatabaseSync(journal, {readOnly: true});
          try {
            return db.prepare(`SELECT namespace, record_key, revision, body FROM actql_records WHERE namespace IN
              ('client_run_execution_decisions', 'client_model_call_originals', 'client_model_call_settlements',
               'client_effect_ledger_entries', 'client_effect_row_receipt', 'public_index', 'committed_result')
              ORDER BY namespace, record_key`).all().map(({namespace, record_key, revision, body}) => {
              assert(typeof record_key === 'string' && body instanceof Uint8Array);
              return [namespace, record_key, revision, createHash('sha256').update(body).digest('hex')] as const;
            });
          } finally {db.close();}
        };
        const originalDecisions = new Map<string, ReturnType<typeof storeEvidence>[number]>();
        const checkOriginalDecisions = () => {
          const decisions = new Map(storeEvidence().filter(([namespace]) => namespace === 'client_run_execution_decisions')
            .map(row => [row[1], row] as const));
          for (const [key, original] of originalDecisions) {
            assert.deepEqual(decisions.get(key), original, 'A retained physical decision must survive the next process');
          }
          for (const [key, current] of decisions) originalDecisions.set(key, current);
          return decisions.size;
        };
        const modelWork = () => {
          const records = storeEvidence();
          const entries = records.filter(row => row[0] === 'client_model_call_originals');
          const settlements = records.filter(row => row[0] === 'client_model_call_settlements');
          const attempts = new Set(entries.map(row => row[1]));
          for (const [, attempt] of settlements) {
            assert(attempts.has(attempt), 'Each Model settlement belongs to its original entered attempt');
          }
          return {entries: entries.length, settlements: settlements.length};
        };
        const retainedRun = (runId?: string) => {
          const database = new DatabaseSync(journal, {readOnly: true});
          try {
            const rows = database.prepare(`SELECT record_key, body, CAST(revision AS TEXT) AS revision
              FROM actql_records WHERE namespace = 'client_runs'`).all();
            assert.equal(rows.length, 1);
            const scope = rows[0].record_key;
            assert(typeof scope === 'string');
            const run = JSON.parse(Buffer.from(rows[0].body as Uint8Array).toString('utf8'));
            const definition = JSON.parse(run.run_definition);
            assert.equal(typeof definition.run_id, 'string');
            if (runId !== undefined) assert.equal(definition.run_id, runId);
            assert.match(definition.run_definition_cid, /^sha256:[0-9a-f]{64}$/u);
            return {run, scope, revision: BigInt(String(rows[0].revision)), runId: String(definition.run_id),
              runDefinitionCid: String(definition.run_definition_cid)};
          } finally { database.close(); }
        };
        const sourceRetirement = (runId: string) => {
          const {run, revision, runDefinitionCid} = retainedRun(runId);
          assert(typeof run.source_progress === 'string');
          const database = new DatabaseSync(journal, {readOnly: true});
          try {
            const retirement = database.prepare(`SELECT revision, CAST(body AS TEXT) AS marker
              FROM actql_records WHERE namespace = 'model_run_source_retirement' AND record_key = ?`)
              .get(runDefinitionCid);
            return {revision, runDefinitionCid, retirement,
              expectedMarker: createHash('sha256').update(run.source_progress).digest('hex')};
          } finally { database.close(); }
        };
        const assertSourceRetired = (runId: string) => {
          const saved = sourceRetirement(runId);
          assert(saved.retirement);
          assert.deepEqual({...saved.retirement}, {revision: 0, marker: saved.expectedMarker});
          assert.deepEqual(readModelApprovalSourceReservations(project, saved.runDefinitionCid), []);
          return saved;
        };
        const retainedCheckpoint = (runId: string) => {
          const {run, runDefinitionCid} = retainedRun(runId);
          const original = JSON.parse(run.checkpoint);
          const checkpoint = JSON.parse(original.checkpoint);
          assert.match(checkpoint.checkpoint_cid, /^sha256:[0-9a-f]{64}$/u);
          return {checkpointCid: String(checkpoint.checkpoint_cid), runDefinitionCid};
        };
        const stored = async () => {
          assert.deepEqual(await readdir(destination), ['one.jsonl']);
          const output = join(destination, 'one.jsonl');
          assert.equal(await readFile(output, 'utf8'), expectedContent);
          assert.equal(effectReceiptCount(), 1);
          const {ino, mtimeNs} = await stat(output, {bigint: true});
          return {ino, mtimeNs};
        };
        const invoke = async (args: string[], cwd: string, timeout: number,
          parseOutput = JSON.parse) => {
          const startedAt = performance.now();
          const operation = execFileAsync(process.execPath, args, {cwd, env, timeout});
          const {stdout} = await operation;
          assert(operation.child.pid);
          return {pid: operation.child.pid, value: parseOutput(stdout), elapsedMs: Math.round(performance.now() - startedAt)};
        };
        const nativeArguments = (...args: string[]) => ['--mode', 'local', '--config-root', join(project, 'source'),
          '--config-file', 'config.json', '--input-root', project, ...args];
        const native = (...args: string[]) => invoke([cli, ...nativeArguments(...args)], project, 90000);
        let sourceExpiryMs: number | undefined;
        const sdkArguments = (phase: string, document: string, checkpoint = '') => ['--input-type=module', '-e',
          projectModelApprovalClient, project, phase, document, journal, String(expectedModelOccurrences),
          sources, storeRefusal, checkpoint, acceptance ? JSON.stringify({...acceptance, key, certificate, sourceExpiryMs,
            submissionTextFormat: entry === 'cli' && cutInitialSettlement && format === 'json' ? format : undefined,
            commitFixture: new URL('./fixtures/committed-effect-approval.fixture.mjs', import.meta.url).href,
            settlementFixture: new URL('./fixtures/committed-model-settlement.fixture.mjs', import.meta.url).href}) : ''];
        const sdk = (phase: string, document: string, checkpoint = '') =>
          invoke(sdkArguments(phase, document, checkpoint), consumer, acceptance?.internalResult ? 600000 : 30000);
        if (sibling) {
          const original = basename(program);
          const selector = original + '.submission.json';
          const input = ['--format', format, '--program-file', original, '--json'];
          const problem = {code: 'ClientProgramUnsupported', classification: 'implementation_limit'};
          const beforeStore = storeEvidence();
          let firstPid: number;
          let coldPid: number;
          if (entry === 'cli') {
            const check = await native('check', ...input);
            requireAdoptedModelCheck(check.value, journal, false);
            const reference = (await native('new-submission', '--request-id', original)).value;
            await writeFile(join(project, selector), canonicalText(reference), {flag: 'wx'});
            const submitted = execFileAsync(process.execPath, [cli, ...nativeArguments(
              'run', ...input, '--submission-ref-file', selector, '--operation-attempt-id', original,
            )], {cwd: project, env, timeout: 90000});
            await assert.rejects(submitted, (error: {code: number; stdout: string; stderr: string}) => {
              assert.equal(error.code, 1);
              assert.equal(error.stdout, '');
              const lines = error.stderr.trim().split('\n').filter(line => !line.startsWith('ACTQL_PROFILE '));
              assert.equal(JSON.parse(lines.join('\n')).code, problem.code);
              return true;
            });
            assert(submitted.child.pid);
            firstPid = submitted.child.pid;
            const cold = await native('lookup-submission', '--submission-ref-file', selector);
            coldPid = cold.pid;
            assert.deepEqual(cold.value.submissionRef, reference);
            assert.equal(cold.value.phase, 'not_accepted');
            assert.equal(cold.value.admission, undefined);
            assert.deepEqual(cold.value.problem, problem);
          } else {
            const first = await sdk('result-policy-submit', original);
            const cold = await sdk('protected-lookup-cold', selector);
            firstPid = first.pid;
            coldPid = cold.pid;
            assert.deepEqual(first.value.outcome, cold.value.outcome);
            assert.equal(cold.value.outcome.admission, undefined);
            assert.deepEqual(cold.value.outcome.problem, problem);
            assert.equal(first.value.physicalStarts, 0);
            assert.equal(cold.value.physicalStarts, 0);
          }
          assert.notEqual(firstPid, coldPid);
          assertNoAdoptedModelRun(journal);
          assert.deepEqual(storeEvidence(), beforeStore);
          assert.equal(modelSends, before);
          assert.equal(restGets, 0);
          report.push({case: 'selected-sibling-result', sourceSha, selectedSource: sibling,
            entry, firstPid, coldPid, outcome: {kind: 'not_accepted', problem}, modelSends: 0});
          continue;
        }
        if (lookupAuthority?.denied) {
          const contentName = declared ? 'drive.contents' : 'local.contents';
          const missingProgram = join(project, 'absent.' + format);
          const absent = source.replace('JOIN ' + contentName, 'JOIN ' + contentName + '_absent');
          assert.notEqual(absent, source);
          await writeFile(missingProgram, absent, {flag: 'wx'});
          const disclosures = [];
          const processes: {firstPid: number; coldPid: number}[] = [];
          for (const candidate of [program, missingProgram]) {
            const original = basename(candidate);
            const savedReference = original + '.submission.json';
            const input = ['--format', format, '--program-file', original, '--json'];
            if (entry === 'cli') {
              const check = protectedLookupCheck((await native('check', ...input)).value);
              const reference = (await native('new-submission', '--request-id', original)).value;
              await writeFile(join(project, savedReference), canonicalText(reference), {flag: 'wx'});
              const operation = execFileAsync(process.execPath, [
                cli, ...nativeArguments('run', ...input, '--submission-ref-file', savedReference,
                  '--operation-attempt-id', original),
              ], {cwd: project, env, timeout: 90000});
              const diagnostic = await operation.then(
                () => assert.fail('The protected CLI submission must exit 1'),
                (error: {code: number; stdout: string; stderr: string}) => {
                  assert.equal(error.code, 1);
                  assert.equal(error.stdout, '');
                  const lines = error.stderr.trim().split('\n').filter(line => !line.startsWith('ACTQL_PROFILE '));
                  return JSON.parse(lines.join('\n')) as {code: string; message: string};
                });
              const cold = await native('lookup-submission', '--submission-ref-file', savedReference);
              assert(operation.child.pid);
              assert.notEqual(cold.pid, operation.child.pid);
              const {submissionRef, requestId, intentCid, ...disclosure} = cold.value;
              assert.deepEqual(submissionRef, reference);
              assert.equal(submissionRef.nonce, original);
              assert.match(requestId, /^sha256:[0-9a-f]{64}$/u);
              const database = new DatabaseSync(journal, {readOnly: true});
              try {
                const row = database.prepare(`SELECT CAST(body AS TEXT) AS body FROM actql_records
                  WHERE namespace = 'client_submitted_intents' AND record_key = ?`).get(requestId);
                assert(row && typeof row.body === 'string');
                assert.deepEqual(JSON.parse(JSON.parse(row.body).reference), reference);
              } finally { database.close(); }
              assert.match(intentCid, /^sha256:[0-9a-f]{64}$/u);
              assert.equal(disclosure.history, 'retained');
              assert.equal(disclosure.phase, 'not_accepted');
              assert.equal(disclosure.problem.code, diagnostic.code);
              disclosures.push({check, diagnostic, disclosure,
                publicOutcome: {kind: disclosure.phase, problem: disclosure.problem}});
              processes.push({firstPid: operation.child.pid, coldPid: cold.pid});
            } else {
              const first = await sdk('protected-lookup-submit', original);
              const cold = await sdk('protected-lookup-cold', savedReference);
              assert.notEqual(cold.pid, first.pid);
              assert.equal(first.value.physicalStarts, 0);
              assert.equal(cold.value.physicalStarts, 0);
              assert.deepEqual(cold.value.outcome, first.value.outcome);
              const {submissionRef, intentCid, ...disclosure} = first.value.outcome;
              assert.deepEqual(submissionRef, JSON.parse(await readFile(join(project, savedReference), 'utf8')));
              assert.match(intentCid, /^sha256:[0-9a-f]{64}$/u);
              disclosures.push({check: first.value.check, disclosure,
                publicOutcome: {kind: disclosure.kind, problem: disclosure.problem}});
              processes.push({firstPid: first.pid, coldPid: cold.pid});
            }
            assertNoAdoptedModelRun(journal);
          }
          assert.deepEqual(disclosures[0], disclosures[1], 'The refused operation must not disclose whether its Source exists');
          assert.deepEqual([modelSends - before, restGets], [0, 0]);
          assert.deepEqual(modelWork(), {entries: 0, settlements: 0});
          await checkUnwritten();
          const db = new DatabaseSync(journal, {readOnly: true});
          try {
            assert.equal(db.prepare(`SELECT 1 FROM actql_records
              WHERE namespace IN ('client_lookup_activation_originals','client_lookup_page_originals',
                'committed_result','public_index','client_effect_row_receipt') LIMIT 1`).get(), undefined);
          } finally { db.close(); }
          report.push({case: name, sourceSha, entry, lookup: lookupAuthority.lookup, denied: true,
            phase: 'before-admission', protectedDisclosure: disclosures[0],
            publicOutcome: disclosures[0].publicOutcome,
            processes: {denied: processes[0], absent: processes[1]},
            modelSends: 0, effectReceipts: 0, lookupActivations: 0});
          continue;
        }
        let registeredQueryChoice: ReturnType<typeof staticSourceChoices>[number] | undefined;
        if (deferredRegisteredQuery) {
          assert(deferredSourceStage !== undefined && deferredRegisteredContract);
          const original = entry === 'cli'
            ? await native('explain', '--format', format, '--program-file', basename(program), '--explanation-json')
            : await sdk('explain-adopted-source', basename(program));
          assert.equal(original.value.plan.provider_io, 0);
          const choices = staticSourceChoices(original.value).filter(choice =>
            choice.view?.contract_cid === deferredRegisteredContract);
          assert.equal(choices.length, 1, 'The later Source is the adopted DuckDB View');
          [registeredQueryChoice] = choices;
          assert.deepEqual([registeredQueryChoice.input?.stage_ordinal, registeredQueryChoice.acquisition],
            [deferredSourceStage, 'query']);
          assert.equal(modelSends, before);
        }
        if (acceptance?.modelCancellation !== undefined) {
          const authorized = acceptance.modelCancellation;
          const input = ['--format', format, '--program-file', basename(program), '--json'];
          let waiting: {pid: number; runId: string; checkpoint: string} | undefined;
          if (entry === 'cli') {
            const check = await native('check', ...input);
            requireAdoptedModelCheck(check.value, journal);
            const issued = await native('new-submission', '--request-id', name);
            await writeFile(reference, canonicalText(issued.value), {flag: 'wx'});
            if (authorized === 'approval') {
              const original = await native('run', ...input, '--submission-ref-file', basename(reference),
                '--operation-attempt-id', name);
              assert.equal(original.value.status, 'waiting_checkpoint');
              assert.equal(original.value.control?.physical_stop, 'confirmed');
              assert.equal(original.value.checkpoint?.kind, 'model_invocation');
              waiting = {pid: original.pid, runId: original.value.run_id, checkpoint: original.value.checkpoint.checkpoint_id};
            }
          } else if (authorized === 'approval') {
            const original = await sdk('submit', basename(program));
            await writeFile(reference, canonicalText(original.value.submissionRef), {flag: 'wx'});
            waiting = {pid: original.pid, runId: original.value.runId, checkpoint: original.value.checkpoint};
          } else {
            const issued = await sdk('cancellation-submission-reference', basename(program));
            await writeFile(reference, canonicalText(issued.value), {flag: 'wx'});
          }
          assert.equal(modelSends - before, 0);
          let witness: {active: ReturnType<typeof readModelResponseCommits>; leaseGeneration: string | null;
            runDefinitionCid: string; cancellationPid: number; liveReconciliationPid?: number} | undefined;
          const reconcileCancellation = (runId: string) => entry === 'cli'
            ? native('reconcile', runId, '--json')
            : sdk('observe-cancelled-model-reconciliation', reference);
          cancelWhileProviderHeld = async () => {
            assert.equal(modelSends - before, 1);
            assert.equal(providerReturns, 0);
            const {run, runId, runDefinitionCid} = retainedRun(waiting?.runId);
            const active = readModelResponseCommits(journal, runDefinitionCid);
            const checkpoint = typeof run.checkpoint === 'string' ? JSON.parse(run.checkpoint) : undefined;
            const lease = typeof checkpoint?.resume_intent === 'string' ? JSON.parse(checkpoint.resume_intent) : undefined;
            assert.equal(active.checkpointId, waiting?.checkpoint);
            let leaseGeneration: string | null = null;
            if (waiting) {
              assert.equal(lease?.state, 'claimed');
              assert(typeof lease.generation === 'string');
              assert.match(lease.generation, /^[1-9][0-9]{0,18}$/u);
              assert(BigInt(lease.generation) <= 9223372036854775807n);
              leaseGeneration = lease.generation;
            } else {
              assert.equal(lease, undefined);
            }
            assert.deepEqual(active.calls.map(call => [call.slot, call.saved]), [[0, null]]);
            assert.deepEqual([active.publicIndex, active.committedResults], [0, 0]);
            const cancellation = entry === 'cli'
              ? await native('cancel', runId, '--json')
              : await sdk('cancel-observed-model-send', reference);
            assert.equal(entry === 'cli' ? cancellation.value.action : cancellation.value.cancellation.kind, 'accepted');
            assert.equal(cancellation.value.ref.runDefinitionCid, runDefinitionCid);
            let liveReconciliationPid: number | undefined;
            if (waiting) {
              const original = readModelResponseCommits(journal, runDefinitionCid);
              const prior = storeEvidence();
              const observed = await reconcileCancellation(runId);
              const state: RunState = observed.value.state ?? observed.value;
              assert.deepEqual([state.run_id, state.status, state.control?.physical_stop,
                state.control?.cancellation_requested, state.result_available],
              [runId, 'resuming', 'unknown', true, false]);
              assert.equal(state.control?.revision, original.revision);
              assert.deepEqual(readModelResponseCommits(journal, runDefinitionCid), original);
              assert.deepEqual(storeEvidence(), prior);
              assert.deepEqual([modelSends - before, providerReturns], [1, 0]);
              liveReconciliationPid = observed.pid;
            }
            witness = {active, leaseGeneration,
              runDefinitionCid, cancellationPid: cancellation.pid, liveReconciliationPid};
          };
          const stopped = waiting
            ? entry === 'cli'
              ? await native('approve', waiting.checkpoint, '--signer', 'direct-model-reviewer', '--wait', '--json')
              : await sdk('approve', reference, waiting.checkpoint)
            : entry === 'cli'
              ? await native('run', ...input, '--submission-ref-file', basename(reference), '--operation-attempt-id', name)
              : await sdk('run-cancellation-allow', basename(program));
          assert.ifError(failure);
          assert(witness, 'Cancellation must observe the original entered call before the one transport returns');
          assert.equal(providerReturns, 1);
          const {active, runDefinitionCid, leaseGeneration, cancellationPid, liveReconciliationPid} = witness;
          const stoppedState: RunState = stopped.value.state ?? stopped.value;
          const assertStopped = (state: RunState) => {
            assert.deepEqual([state.run_id, state.status, state.control?.cancellation_requested,
              state.control?.physical_stop, state.result_available, state.next_action],
            [active.runId, 'needs_reconciliation', true, 'confirmed', false,
              {kind: 'reconcile_run', reason: 'execution_unknown'}]);
          };
          assertStopped(stoppedState);
          const frozen = storeEvidence();
          const stoppedOriginal = readModelResponseCommits(journal, runDefinitionCid);
          assert.deepEqual(stoppedOriginal.calls, active.calls);
          assert.deepEqual([stoppedOriginal.publicIndex, stoppedOriginal.committedResults], [0, 0]);
          assert(stoppedOriginal.revision > active.revision);
          const cold = entry === 'cli' ? await native('status', active.runId, '--json') : await sdk('cold', reference);
          const coldState: RunState = cold.value.state ?? cold.value;
          assertStopped(coldState);
          assert.deepEqual([coldState.revision, coldState.control, coldState.terminal_error],
            [stoppedState.revision, stoppedState.control, stoppedState.terminal_error]);
          const reconciled = await reconcileCancellation(active.runId);
          const reconciledState: RunState = reconciled.value.state ?? reconciled.value;
          assertStopped(reconciledState);
          assert.deepEqual([reconciledState.revision, reconciledState.control, reconciledState.terminal_error],
            [coldState.revision, coldState.control, coldState.terminal_error]);
          const pids = [stopped.pid, cancellationPid, cold.pid, reconciled.pid,
            ...(waiting ? [waiting.pid] : []), ...(liveReconciliationPid === undefined ? [] : [liveReconciliationPid])];
          assert.equal(new Set(pids).size, pids.length);
          assert.deepEqual(storeEvidence(), frozen);
          assert.deepEqual(readModelResponseCommits(journal, runDefinitionCid), stoppedOriginal);
          assert.equal(effectReceiptCount(), 0);
          assert.deepEqual([modelSends - before, restGets, providerReturns], [1, 0, 1]);
          report.push({case: 'model-send-cancellation', sourceSha, entry, authority: authorized,
            runId: active.runId, runDefinitionCid, leaseGeneration, activeRevision: active.revision,
            stoppedRevision: stoppedOriginal.revision, physicalStop: 'confirmed', modelEntries: 1,
            modelSettlements: 0, publicIndex: 0, additionalModelSends: 0, pids});
          continue;
        }
        if (units?.emptySeed) {
          const input = ['--format', format, '--program-file', basename(program), '--json'];
          const started = await (async () => {
            if (entry === 'sdk') {
              const result = await sdk('run-empty-result', basename(program));
              await writeFile(reference, canonicalText(result.value.submissionRef));
              return {pid: result.pid, runId: result.value.runId, revision: result.value.revision, sdk: result.value};
            }
            const checked = await native('check', ...input);
            requireAdoptedModelCheck(checked.value, journal);
            const issued = await native('new-submission', '--request-id', name);
            await writeFile(reference, canonicalText(issued.value));
            const result = await native('run', ...input,
              '--submission-ref-file', basename(reference), '--operation-attempt-id', name);
            const state: RunState = result.value;
            assert.deepEqual([state.status, state.control?.physical_stop, state.checkpoint],
              ['succeeded', 'confirmed', undefined], JSON.stringify(state));
            return {pid: result.pid, runId: state.run_id};
          })();
          const {run, runDefinitionCid} = retainedRun(started.runId);
          assert.equal(run.physical_start_claimed, true);
          const {planView, attempts} = readEngineInternalPlan(journal, runDefinitionCid);
          const modelSteps = planView.logical_map.steps.filter(step => step.operator === 'infer');
          assert.equal(modelSteps.length, 1);
          assert.equal(attempts.filter(attempt => attempt.logical_step_ids.includes(modelSteps[0].step_id)).length, 1);
          const published = readEnginePublicationReceipt(journal, runDefinitionCid, 0);
          const frozen = storeEvidence();
          const cold = await (async () => {
            if (entry === 'sdk') {
              const result = await sdk('read-empty-result', reference);
              assert.deepEqual(result.value, started.sdk);
              return {pids: [result.pid], rows: result.value.rows, revision: result.value.revision};
            }
            const original = savedRunState(journal, started.runId);
            const startedAt = Date.now();
            const status = await native('status', started.runId, '--json');
            const finishedAt = Date.now();
            const state: RunState = status.value;
            assertSavedRunReread(journal, original, state, ['answer'], {startedAt, finishedAt});
            assert.deepEqual([state.run_id, state.status, state.control?.physical_stop,
              state.result_available, state.checkpoint], [started.runId, 'succeeded', 'confirmed', true, undefined]);
            const result = await native('result', started.runId, '--result', 'answer', '--format', 'jsonl');
            return {pids: [status.pid, result.pid], rows: [result.value], revision: state.revision};
          })();
          assert.equal(new Set([started.pid, ...cold.pids]).size, 1 + cold.pids.length);
          assert.equal(cold.rows.length, 1);
          const [{content, media_type, name: contentName, row_count, size_bytes}] = cold.rows;
          assert.deepEqual(Object.keys(cold.rows[0]).sort(), ['content', 'media_type', 'name', 'row_count', 'size_bytes']);
          assert.deepEqual([contentName, content.$actql_ref, media_type, Number(row_count), Number(size_bytes)],
            ['one.jsonl', 'content', 'application/x-ndjson', 0, 0]);
          const emptyCid = 'sha256:' + createHash('sha256').update('').digest('hex');
          assert.deepEqual([content.metadata.content_cid, content.metadata.media_type, Number(content.metadata.size_bytes)],
            [emptyCid, media_type, 0]);
          assert.deepEqual(storeEvidence(), frozen);
          assert.deepEqual(readEnginePublicationReceipt(journal, runDefinitionCid, 0), published);
          const retained = retainedRun(started.runId);
          assert.equal(retained.runDefinitionCid, runDefinitionCid);
          assert.equal(retained.run.physical_start_claimed, true);
          assert.deepEqual(modelWork(), {entries: 0, settlements: 0});
          await checkUnwritten();
          assert.ifError(failure);
          assert.deepEqual({modelSends: modelSends - before, restGets}, {modelSends: 0, restGets: 0});
          report.push({case: 'values-empty-result-model', entry, runId: started.runId, revision: cold.revision,
            submitPid: started.pid, coldPids: cold.pids, contentCid: emptyCid, publicationReceiptCid: published.receiptCid,
            rowCount: 0, sizeBytes: 0, physicalStop: 'confirmed', modelSends: 0, additionalStarts: 0});
          continue;
        }
        if (units?.inProcess) {
          const qualified = await sdk('in-process-csv-publication', basename(program));
          assert.equal(qualified.value.pid, qualified.pid);
          assert.deepEqual({modelSends: modelSends - before, restGets}, {modelSends: 1, restGets: 0});
          report.push({case: units.inProcess, modelSends: modelSends - before, ...qualified.value});
          continue;
        }
        const projectSelection = () => {
          const database = new DatabaseSync(journal, {readOnly: true});
          try {
            return database.prepare("SELECT body FROM actql_records WHERE namespace=? AND record_key=?")
              .get('client_local_settings', 'project-source-selection')?.body;
          } finally {database.close();}
        };
        if (csv) assert.equal(projectSelection(), undefined);
        if (sdkOpen) {
          // Open the same installed Project in a separate process before the CLI Check.
          const opened = await sdk('open', basename(program));
          assert.equal(opened.value.physicalStarts, 0);
          assert.equal(modelSends, before);
        }
        if (sources === 'file-rest') {
          // Select the retained Project through its SDK opening before either
          // CLI or SDK consumes the same adopted Source definitions.
          await invoke(['--input-type=module', '-e', projectFileCheckClient, project, projectFileCheckSql],
            consumer, 30000);
          assert.equal(restGets, 0);
        }
        const selectionAfterOpen = csv || valuesStore || sharedLookup ? projectSelection() : undefined;
        let submitted, approved, runId;
        let initialPlan;
        let explainedPlan;
        let waitingSourceBodyCount: number | undefined;
        let runDefinitionCid: string | undefined;
        let internalWaitingPlan: ReturnType<typeof readEngineInternalPlan> | undefined;
        let modelApprovalPid: number | undefined;
        let firstLookupModel: ReturnType<typeof storeEvidence> | undefined;
        const checkSharedLookupCheckpoint = async (pid: number, original: string, next: string) => {
          assert(next && next !== original);
          assert(originals && beforeFirstModelApproval);
          const after = lookupOriginals();
          const receiptCount = (records: typeof after, namespace: string) =>
            records.filter(([kind]) => kind === namespace).length;
          const betweenApprovals = {
            modelSendsBetweenApprovals: modelSends - beforeFirstModelApproval.modelSends,
            additionalLookupActivationRecordsBetweenApprovals: receiptCount(after, 'client_lookup_activation_originals') -
              receiptCount(originals, 'client_lookup_activation_originals'),
            additionalLookupPageRecordsBetweenApprovals: receiptCount(after, 'client_lookup_page_originals') -
              receiptCount(originals, 'client_lookup_page_originals'),
            effectWritesBetweenApprovals: await checkUnwritten() - beforeFirstModelApproval.effectReceipts,
          };
          assert.deepEqual(betweenApprovals, {
            modelSendsBetweenApprovals: 1,
            additionalLookupActivationRecordsBetweenApprovals: 0,
            additionalLookupPageRecordsBetweenApprovals: 0,
            effectWritesBetweenApprovals: 0,
          });
          assert.equal(restGets, 0);
          assert.deepEqual(after, originals);
          assert.deepEqual(modelWork(), {entries: 1, settlements: 1});
          if (independentLookup) {
            assert.deepEqual([...acceptedInputs], independentModelInputs?.slice(0, 1));
            // Approval and cold read must borrow the CSV originals admitted for the second Model.
            const csvFiles = ['events.csv', 'labels.csv'];
            if (independentLookup.acquisitions === 4) csvFiles.push('extras.csv');
            for (const file of csvFiles) {
              await rename(join(project, 'data', file), join(project, 'held-' + file));
            }
          }
          if (sharedPureLookup) {
            firstLookupModel = storeEvidence().filter(([namespace]) =>
              namespace === 'client_model_call_originals' || namespace === 'client_model_call_settlements');
            assert.equal(firstLookupModel.length, 2);
            modelInput = 'first:second';
          }
          return {firstModelApprovalPid: pid, ...betweenApprovals};
        };
        const checkSettlementCut = async (cut: SharedLookupSettlementCut, submittedPid: number,
          runId: string, initialCheckpoint: string, ref: RunReference) => {
          assert(originals);
          const snapshot = () => readModelResponseCommits(journal, ref.runDefinitionCid);
          const count = sharedLookupSettlementCuts[cut];
          const digest = createHash('sha256').update(source).digest('hex');
          const assertScopes = (saved: ReturnType<typeof snapshot>, sizes: number[]) => {
            const scopes = new Map<string, number[]>();
            for (const {saved: settlement} of saved.calls) {
              assert(settlement, 'Every entered slot at the stop must have its original response saved');
              const slots = scopes.get(settlement.scope) ?? [];
              slots.push(settlement.slot);
              scopes.set(settlement.scope, slots);
            }
            const actual = [...scopes.values()].map(slots => slots.sort((a, b) => a - b))
              .sort((a, b) => b.length - a.length);
            assert.deepEqual(actual, sizes.map(size => Array.from({length: size}, (_, slot) => slot)));
          };
          const assertCurrent = (state: RunState) => assert.equal(state.run_id, runId);
          assert.equal(snapshot().calls.length, 0);
          const approvalArgs = (checkpoint: string) =>
            ['approve', checkpoint, '--signer', 'direct-model-reviewer', '--wait', '--json'];
          let checkpoint = initialCheckpoint;
          let first: ReturnType<typeof snapshot> | undefined;
          let firstApprovalPid: number | undefined;
          if (cut !== 'after-first') {
            const next = entry === 'cli' ? await native(...approvalArgs(checkpoint))
              : await sdk('advance', reference, checkpoint);
            firstApprovalPid = next.pid;
            if (entry === 'cli') {
              assertCurrent(next.value);
              assert.deepEqual([next.value.status, next.value.control?.physical_stop, next.value.checkpoint?.kind],
                ['waiting_checkpoint', 'confirmed', 'model_invocation']);
            } else {
              assert.equal(next.value.runId, runId);
              assert.deepEqual(next.value.ref, ref);
              assert.equal(next.value.checkpointKind, 'model_invocation');
            }
            const nextCheckpoint = entry === 'cli' ? next.value.checkpoint.checkpoint_id : next.value.checkpoint;
            assert(nextCheckpoint && nextCheckpoint !== checkpoint);
            checkpoint = nextCheckpoint;
            first = snapshot();
            assertScopes(first, [2]);
            assert.deepEqual([...settlementInputs].sort(), [...settlementCutPaths].sort());
            assert.deepEqual(lookupOriginals(), originals);
            await checkUnwritten();
          }
          const cliRuntime = entry === 'cli' ? await nativeLocalAdoptionRuntimeForTest(platformPackage) : undefined;
          if (entry === 'cli') assert(cliRuntime);
          let last = snapshot();
          const stopped = await stopAfterObservedModelCommit({
            executable: entry === 'cli' ? join(platformPackage, 'bin/actql-native-client') : process.execPath,
            args: entry === 'cli' ? nativeArguments(...approvalArgs(checkpoint))
              : sdkArguments('settlement-observed-approve', reference, checkpoint),
            cwd: entry === 'cli' ? project : consumer,
            env: cliRuntime ? {...env, ACTQL_NATIVE_LOCAL_RUNTIME: cliRuntime} : env,
            timeout: entry === 'cli' ? 90000 : 30000,
            observe() {
              last = snapshot();
              assert(last.calls.length <= count && last.publicIndex === 0 && last.committedResults === 0,
                'The original owner passed the selected cut');
              if (last.calls.length === count && last.calls.every(call => call.saved !== null) &&
                  last.checkpointId === checkpoint && last.expires !== undefined) return last;
            },
          }).catch(async error => {
            await writeFile(join(project, 'settlement-cut-unreached.json'), JSON.stringify({
              sourceSha, programSha256: digest, cut, entry, last, modelInputs: [...settlementInputs],
            }, null, 2) + '\n');
            throw error;
          });
          const frozen = stopped.committed;
          assert.equal(frozen.runId, runId);
          assert.equal(frozen.checkpointId, checkpoint);
          assert.match(String(frozen.resolutionCid), /^sha256:[0-9a-f]{64}$/u);
          assertScopes(frozen, cut === 'after-first' ? [2] : cut === 'during-second' ? [2, 1] : [2, 2]);
          if (first) {
            const frozenCalls = new Map(frozen.calls.map(call => [call.attempt, call]));
            for (const original of first.calls) assert.deepEqual(frozenCalls.get(original.attempt), original);
          }
          const originalInputs = [...settlementInputs].sort();
          assert.equal(originalInputs.length, count);
          assert(settlementCutPaths.every(path => settlementInputs.has(path)));
          const cutEvidence = {sourceSha, programSha256: digest, cut, entry, runId, ref,
            checkpoint, ownerPid: stopped.pid, observerPid: stopped.observerPid, originalInputs, frozen, lookup: originals};
          await writeFile(join(project, 'settlement-cut.json'), canonicalText(cutEvidence), {flag: 'wx'});
          assert.deepEqual(lookupOriginals(), originals);
          await checkUnwritten();
          assert(frozen.expires !== undefined);
          const remaining = frozen.expires - Date.now();
          assert(remaining < 90000, 'Use the original lease expiry');
          if (remaining >= 0) await delay(remaining + 1);

          const observed = entry === 'cli' ? await native('status', runId, '--json')
            : await sdk('settlement-status', reference);
          const observedState = entry === 'cli' ? observed.value : observed.value.state;
          assertCurrent(observedState);
          assert.deepEqual([observedState.status, observedState.control?.physical_stop, observedState.result_available],
            ['resuming', 'unknown', false]);
          assert.deepEqual(snapshot().calls, frozen.calls);
          assert.deepEqual([...settlementInputs].sort(), originalInputs);
          const reconciled = entry === 'cli' ? await native('reconcile', runId, '--json')
            : await sdk('settlement-reconcile', reference);
          const resumed: RunState = reconciled.value.state ?? reconciled.value;
          assertCurrent(resumed);
          let secondApprovalPid: number | undefined;
          if (cut === 'after-first') {
            assert.deepEqual([resumed.status, resumed.control?.physical_stop, resumed.result_available, resumed.checkpoint?.kind],
              ['waiting_checkpoint', 'confirmed', false, 'model_invocation']);
            const second = resumed.checkpoint?.id ??
              (resumed.checkpoint && 'checkpoint_id' in resumed.checkpoint ? resumed.checkpoint.checkpoint_id : undefined);
            assert(typeof second === 'string' && second !== initialCheckpoint);
            assert.deepEqual(snapshot().calls, frozen.calls);
            assert.deepEqual([...settlementInputs].sort(), originalInputs);
            const completed = entry === 'cli' ? await native(...approvalArgs(second))
              : await sdk('approve', reference, second);
            secondApprovalPid = completed.pid;
          } else {
            assert.deepEqual([resumed.status, resumed.control?.physical_stop, resumed.result_available],
              ['succeeded', 'confirmed', true]);
          }
          const final = snapshot();
          assertScopes(final, [2, 2]);
          assert.equal(final.publicIndex, 1);
          assert(final.committedResults > 0);
          assert.equal(final.runId, runId);
          for (const original of frozen.calls) {
            assert.deepEqual(final.calls.find(call => call.attempt === original.attempt), original);
          }
          assert.deepEqual([...settlementInputs].sort(), expectedSettlementInputs.toSorted());
          const firstSendsAfterCut = [...settlementInputs].filter(input => !originalInputs.includes(input)).sort();
          assert.equal(firstSendsAfterCut.length, 4 - count);
          assert(firstSendsAfterCut.every(input => input.endsWith(':second')));
          const coldPids: number[] = [];
          const cold = await (async () => {
            if (entry === 'sdk') {
              const result = await sdk('settlement-result', reference);
              coldPids.push(result.pid);
              assert.deepEqual(result.value.ref, ref);
              return result.value;
            }
            const status = await native('status', runId, '--json');
            coldPids.push(status.pid);
            const results: Record<string, unknown[]> = {};
            for (const name of ['first', 'answer']) {
              const command = execFileAsync(process.execPath,
                [cli, ...nativeArguments('result', runId, '--result', name, '--format', 'jsonl')],
                {cwd: project, env, timeout: 90000});
              const {stdout} = await command;
              assert(command.child.pid);
              coldPids.push(command.child.pid);
              results[name] = stdout.trim().split('\n').map(line => JSON.parse(line));
            }
            return {state: status.value, results};
          })();
          assertCurrent(cold.state);
          assert.deepEqual([cold.state.status, cold.state.control?.physical_stop, cold.state.result_available],
            ['succeeded', 'confirmed', true]);
          if (cut !== 'after-first') assert.equal(cold.state.revision, resumed.revision);
          for (const name of ['first', 'answer']) {
            const expected = settlementCutPaths.map(id => ({id, outcome: 'ok'}));
            assert.deepEqual(cold.results[name].map((row: unknown) => canonicalText(row)).sort(),
              expected.map(row => canonicalText(row)).sort());
          }
          assert.deepEqual(snapshot(), final);
          assert.deepEqual(lookupOriginals(), originals);
          await checkUnwritten();
          assert.equal(restGets, 0);
          assert.equal(modelSends - before, 4);
          assert.ifError(failure);
          const pids = [submittedPid, firstApprovalPid, stopped.observerPid, stopped.pid, observed.pid, reconciled.pid,
            secondApprovalPid, ...coldPids].filter(pid => pid !== undefined);
          assert.equal(new Set(pids).size, pids.length);
          report.push({case: 'shared-lookup-model-settlement-cut', ...cutEvidence,
            originalState: observedState, final, coldState: cold.state, coldRows: cold.results, coldPids,
            firstSendsAfterCut, repeatedSends: 0, additionalLookup: 0, reconcilePid: reconciled.pid});
        };
        let sharedLookupApproval: Awaited<ReturnType<typeof checkSharedLookupCheckpoint>> | undefined;
        let settlementRestart: {cutPid: number; observerPid: number; saved: ReturnType<typeof readOriginalModelCalls>} | undefined;
        let initialSettlementRestart: {observerPid: number; saved: ReturnType<typeof readModelResponseCommits>;
          sourceLoan?: {received: unknown[]; unstarted: unknown[]; reservedBytes: number;
            settledSlots: number[]}} | undefined;
        let deferredSourceCut: {pid: number; receipt: unknown[]} | undefined;
        let verifyStoreReviewRetired: ReturnType<ReturnType<typeof observeEffectRetirement>> | undefined;
        const readWaitingStoreReview = (runId: string) => {
          if (observeStoreReview === undefined) return;
          checkOriginalDecisions();
          const review = retainedCheckpoint(runId);
          assert.equal(review.runDefinitionCid, runDefinitionCid);
          verifyStoreReviewRetired = observeStoreReview(review.runDefinitionCid, runId, review.checkpointCid);
        };
        if (cutInitialSettlement) {
          assert(acceptance);
          const issued = await sdk('issue-submission-reference', basename(program));
          await writeFile(reference, canonicalText(issued.value), {flag: 'wx'});
          const startedAt = performance.now();
          const cut = execFileAsync(process.execPath, sdkArguments('cut-initial-settlement', basename(program)),
            {cwd: consumer, env, timeout: 30000});
          await assert.rejects(cut, {code: 77});
          const cutElapsedMs = Math.round(performance.now() - startedAt);
          assert(cut.child.pid);
          const committed = JSON.parse(await readFile(reference + '.settlement.json', 'utf8'));
          assert.equal(committed.boundary, 'infer_model_settlement_committed');
          assert.equal(committed.detail.slot, acceptance.rows - 1);
          ({runId, runDefinitionCid} = retainedRun(committed.runId));
          assert.equal(committed.detail.runDefinitionCid, runDefinitionCid);
          const frozen = readModelResponseCommits(journal, runDefinitionCid);
          assert.equal(frozen.checkpointId, undefined, 'The original initial Model did not use a checkpoint');
          assert.deepEqual(frozen.calls.map(call => call.slot).sort((a, b) => a - b),
            Array.from({length: acceptance.rows}, (_, slot) => slot));
          assert(frozen.calls.every(call => call.saved !== null));
          assert(frozen.calls.some(call => call.attempt === committed.detail.attemptCid));
          assert.equal(frozen.publicIndex, 0);
          assert.equal(modelSends - before, acceptance.rows);
          const activeSources = readModelApprovalSourceReservations(project, runDefinitionCid);
          assert.equal(activeSources.length, 1);
          waitingSourceBodyCount = activeSources.length;
          const cutPlan = readEngineInternalPlan(journal, runDefinitionCid);
          internalWaitingPlan = cutPlan;
          checkOriginalDecisions();
          await withdrawInput(runId);
          const pending = deferredSourceProgress(runId);
          const beforeObservation = storeEvidence();
          await checkUnwritten();

          const observer = entry === 'cli' ? await native('status', runId, '--json')
            : await sdk('settlement-status', reference);
          const observed = entry === 'cli' ? observer.value : observer.value.state;
          assert.equal(observed.run_id, runId);
          assert(['running', 'resuming', 'needs_reconciliation'].includes(observed.status), JSON.stringify(observed));
          assert.equal(observed.result_available, false);
          assert.deepEqual(readModelResponseCommits(journal, runDefinitionCid), frozen);
          assert.deepEqual(deferredSourceProgress(runId), pending);
          assert.deepEqual(storeEvidence(), beforeObservation);
          assert.deepEqual(readModelApprovalSourceReservations(project, runDefinitionCid), activeSources);
          assert.equal(modelSends - before, acceptance.rows);
          submitted = {pid: cut.child.pid, value: observer.value, elapsedMs: cutElapsedMs};
          initialSettlementRestart = {observerPid: observer.pid, saved: frozen};
          if (entry === 'sdk' && store) {
            assertSourceReceived(pending.original);
            assert.deepEqual(pending.deferred, [deferredSourceStage, 0, null, 'not_started']);
            const [originalSource] = activeSources;
            assert.equal(originalSource.slot, 0);
            const {reservedBytes, heldBytes, reservedObjects} = originalSource;
            assert(typeof heldBytes === 'number' && heldBytes > 0);
            assert.equal(reservedBytes, heldBytes);
            assert.equal(reservedObjects, 1);
            const expectedInputs = Array.from({length: acceptance.rows},
              (_, slot) => engineRowName(slot + 1) + engineComputedTextSuffix);
            assert.deepEqual([...acceptedInputs].sort(), expectedInputs.sort());
            // The cut preserves the original call scope and receipts before the
            // separate execution-decision projections have been saved.
            const calls = readOriginalModelCalls(journal, runDefinitionCid, acceptance.rows);
            assert.equal(calls.runId, runId);
            for (const [slot, call] of calls.calls.entries()) {
              assert(call.kind === 'saved');
              const settled: ReturnType<typeof readModelResponseCommits>['calls'][number] | undefined =
                frozen.calls.find(candidate => candidate.slot === slot);
              assert(settled?.saved);
              assert.equal(call.attemptCid, settled.attempt);
              assert.equal(call.settlementDigest, settled.saved.digest);
            }
            initialSettlementRestart.sourceLoan = {received: pending.original, unstarted: pending.deferred,
              reservedBytes, settledSlots: frozen.calls.map(call => call.slot).sort((a, b) => a - b)};
          }

          if (!store) {
            const scope = retainedRun(runId).scope;
            const address = pending.deferred.slice(0, 3);
            await writeFile(reference + '.source-cut-request.json', canonicalText({scope, runDefinitionCid, address}),
              {flag: 'wx', mode: 0o600});
            const receiptCut = execFileAsync(process.execPath,
              sdkArguments('cut-deferred-source', basename(program)), {cwd: consumer, env, timeout: 30000});
            await assert.rejects(receiptCut, {code: 77});
            assert(receiptCut.child.pid);

            const receipt = JSON.parse(await readFile(reference + '.source-cut-receipt.json', 'utf8'));
            const afterCut = deferredSourceProgress(runId);
            assert.deepEqual([receipt.runId, receipt.runDefinitionCid, receipt.address], [runId, runDefinitionCid, address]);
            assert.deepEqual(afterCut.original, pending.original);
            const received = assertSourceReceived(afterCut.deferred);
            assert.deepEqual(afterCut.deferred, [...address, 'received', receipt.bodyCid, receipt.received]);
            assert(pending.revision < BigInt(receipt.started) && BigInt(receipt.started) < received);
            assert.equal(afterCut.revision, received);
            const sourceHoldings = readModelApprovalSourceReservations(project, runDefinitionCid);
            assert.equal(sourceHoldings.length, 2);
            assert.deepEqual(sourceHoldings.find(holding => holding.slot === activeSources[0].slot), activeSources[0]);
            const deferredSlot = afterCut.progress.indexOf(afterCut.deferred);
            const deferredHolding = sourceHoldings.find(holding => holding.slot === deferredSlot);
            assert(deferredHolding && typeof deferredHolding.heldBytes === 'number' && deferredHolding.heldBytes > 0);
            assert(typeof deferredHolding.reservedBytes === 'number' && deferredHolding.reservedBytes >= deferredHolding.heldBytes);
            assert.equal(deferredHolding.reservedObjects, 1);
            const afterReceipt = readModelResponseCommits(journal, runDefinitionCid);
            assert.equal(BigInt(afterReceipt.revision), received);
            assert.deepEqual(afterReceipt, {...frozen, revision: afterReceipt.revision});
            assert.equal(modelSends - before, acceptance.rows);
            deferredSourceCut = {pid: receiptCut.child.pid, receipt: afterCut.deferred};
            await rename(join(project, 'data/labels.csv'), join(project, 'held-labels'));
          }

          const resumed = entry === 'cli'
            ? await native('run', '--format', format, '--program-file', basename(program), '--json',
              '--submission-ref-file', basename(reference), '--operation-attempt-id', name)
            : await sdk(signedStore ? 'resubmit-settled-store' : 'resubmit-settled-initial', basename(program));
          assert.equal(entry === 'cli' ? resumed.value.run_id : resumed.value.runId, runId);
          assert.equal(modelSends - before, expectedModelSends);
          if (signedStore) {
            const review = entry === 'cli' ? resumed.value.checkpoint : resumed.value;
            assert.equal(entry === 'cli' ? review.kind : review.checkpointKind, 'effect_set');
            const checkpoint = entry === 'cli' ? review.checkpoint_id : review.checkpoint;
            await checkUnwritten();
            retainDeferredReceipt(runId);
            readWaitingStoreReview(runId);
            modelApprovalPid = resumed.pid;
            approved = entry === 'cli' ? await native('approve', checkpoint, '--wait', '--json')
              : await sdk('approve-effect', reference, checkpoint);
          } else {
            approved = resumed;
          }
          if (entry === 'cli') {
            const state = approved.value;
            assert.deepEqual([state.run_id, state.status, state.control?.physical_stop], [runId, 'succeeded', 'confirmed']);
          } else {
            assert.equal(approved.value.runId, runId);
          }
        } else if (acceptance?.expireLaterSourceApproval) {
          const submitted = await sdk('submit', program);
          assert.equal(modelSends - before, 0);
          assert.deepEqual(modelWork(), {entries: 0, settlements: 0});
          const runId = submitted.value.runId;
          await checkUnwritten();
          const {deferred: unopened} = deferredSourceProgress(runId);
          assert.equal(unopened[3], 'not_started');
          await writeFile(reference, canonicalText(submitted.value.submissionRef), {flag: 'wx'});
          const source = await sdk('approve-later-source', reference);
          assert.deepEqual(source.value.ref, submitted.value.ref);
          assert.equal(source.value.runId, runId);
          assert.equal(modelSends - before, 0);
          const {deferred: approvedSource} = deferredSourceProgress(runId);
          assert.deepEqual(approvedSource, [...unopened, source.value.sourceCheckpoint, source.value.sourceCheckpointCid]);
          await checkUnwritten();
          sourceExpiryMs = source.value.expires;
          assert(sourceExpiryMs !== undefined && sourceExpiryMs > Date.now());
          const expiry = sourceExpiryMs;
          expireSourceWhileProviderHeld = async () => {
            assert.deepEqual(modelWork(), {entries: 1, settlements: 0});
            assert.deepEqual(deferredSourceProgress(runId).deferred, approvedSource);
            await writeFile(join(project, 'source-expiry-request'), '', {flag: 'wx'});
            const timeout = AbortSignal.timeout(4000);
            const ack = join(project, 'source-expiry-ack');
            while (!existsSync(ack)) await delay(10, undefined, {signal: timeout});
            assert.equal(Number(await readFile(ack, 'utf8')), expiry);
          };
          try {
            const stopped = await sdk('approve', reference);
            const durable = storeEvidence();
            assert(!durable.some(([namespace]) => namespace === 'public_index' || namespace === 'committed_result'));
            const cold = await sdk('cold', reference);
            const state = ({run_id, status, revision, result_available, control, terminal_error}: RunState) =>
              ({run_id, status, revision, result_available, control, terminal_error});
            assert.equal(new Set([submitted.pid, source.pid, stopped.pid, cold.pid]).size, 4);
            assert.deepEqual(cold.value.ref, submitted.value.ref);
            assert.deepEqual(state(cold.value.state), state(stopped.value.state));
            assert.equal(cold.value.state.run_id, runId);
            assert.equal(cold.value.physicalStarts, 0);
            assert.deepEqual(storeEvidence(), durable);
            assert.deepEqual(modelWork(), {entries: 1, settlements: 1});
            assert.deepEqual(deferredSourceProgress(runId).deferred, approvedSource);
            assert.equal(modelSends - before, 1);
            assert.equal(restGets, 0);
            await checkUnwritten();
            assert.ifError(failure);
            report.push({case: 'source-expiry-during-model', runId, sourceApprovalPid: source.pid,
              submitPid: submitted.pid, modelApprovalPid: stopped.pid, coldPid: cold.pid,
              modelSends: 1, settlements: 1, state: cold.value.state, coldPhysicalStarts: 0});
          } finally {
            expireSourceWhileProviderHeld = undefined;
          }
          continue;
        } else if (entry === 'cli') {
          if (sources !== 'none') {
            const fileCheck = join(project, 'list-files.aql');
            await writeFile(fileCheck, 'FROM LIST_FILES(local) |> SELECT path');
            const checked = await native('check', '--format', 'aql', '--program-file', basename(fileCheck), '--json');
            assert.equal(checked.value.report.verdict, 'verified');
          }
          if (sources === 'file-rest' || sources === 'csv-file-store') {
            const sql = 'project-file.sql';
            await writeFile(join(project, sql), projectFileCheckSql);
            const projected = await native('check', '--format', 'sql', '--program-file', sql, '--json');
            assert.equal(projected.value.report.verdict, 'verified', JSON.stringify(projected.value.report));
            const explained = await native('explain', '--format', 'sql', '--program-file', sql, '--explanation-json');
            assert.equal(explained.value.plan.provider_io, 0);
            const reads = explained.value.context.items.filter((item: {kind: string}) => item.kind === 'source');
            assert.deepEqual(reads.map(({source_view}: {source_view: {connector: string; resource: string}}) =>
              [source_view.connector, source_view.resource]), [['local', 'events']]);
            assert.equal(restGets, 0);
          }
          const modelCheck = await native('check', '--format', format, '--program-file', basename(program), '--json');
          if (units?.checkOnly) {
            requireAdoptedModelCheck(modelCheck.value, journal);
            assert.equal(modelSends, before);
            assert.deepEqual(await readdir(destination), []);
            report.push({projectModelApprovalCheck: unitName});
            continue;
          }
          if (!acceptance?.internalResult) {
            const modelExplain = await native('explain', '--format', format, '--program-file', basename(program), '--explanation-json');
            explainedPlan = modelExplain.value;
            assert.equal(modelExplain.value.plan.provider_io, 0);
            if (repeatedSourceResult) checkRepeatedSourceResultPlan(explainedPlan);
            if (store || valuesResult) {
              const {plan, facts} = modelExplain.value;
              assert.equal(plan.version, store ? 'actql-effectful-static-plan-view/0.1' : 'actql-plan-view/0.1');
              const map = (store ? plan.computation.plan_view : plan).logical_map;
              const serialization = map.steps.filter((step: {operator: string | null}) => step.operator === 'serialize');
              assert.equal(serialization.length, 1);
              const [step] = serialization;
              const fact = facts.steps.find((candidate: {step_id: string}) => candidate.step_id === step.step_id);
              const portIds = (role: string) => step.ports
                .filter((port: {role: string}) => port.role === role).map((port: {port_id: string}) => port.port_id);
              assert.equal(facts.logical_map_cid, map.self_cid);
              assert.equal(fact?.operator, 'serialize');
              assert.deepEqual(fact.input_ports, portIds('input'));
              assert.deepEqual(fact.output_ports, portIds('output'));
            }
            assert.deepEqual(modelExplain.value.context.items.filter((item: {kind: string}) => item.kind === 'model_task')
              .map((item: {task_id: string}) => item.task_id), Array(expectedModelOccurrences).fill('model-task:first.v1'));
          }
          requireAdoptedModelCheck(modelCheck.value, journal);
          assert.equal(modelSends, before);
          assert.equal(restGets, 0);
          const issued = await native('new-submission', '--request-id', name);
          await writeFile(reference, canonicalText(issued.value));
          submitted = await native('run', '--format', format, '--program-file', basename(program), '--json',
            '--submission-ref-file', basename(reference), '--operation-attempt-id', name);
          assert.equal(submitted.value.status, 'waiting_checkpoint');
          runId = submitted.value.run_id;
          assert.equal(modelSends, before);
          if (signedStore || storeRefusal || lookupResult) await checkUnwritten();
          else if (store || valuesResult) assert.deepEqual(await readdir(destination), []);
          if (acceptance ? !acceptance.internalResult : valuesStore) {
            initialPlan = await native('explain', '--run', runId, '--json');
            assert.equal(modelSends, before);
            assert.deepEqual(await readdir(destination), []);
          }
          if (acceptance) {
            ({runDefinitionCid} = retainedCheckpoint(runId));
            if (acceptance.internalResult) internalWaitingPlan = readEngineInternalPlan(journal, runDefinitionCid);
            const source = readModelApprovalSourceReservations(project, runDefinitionCid);
            assert(source.length > 0 && source.every(({heldBytes, reservedBytes, reservedObjects}) =>
              typeof heldBytes === 'number' && heldBytes > 0 && heldBytes === reservedBytes && reservedObjects === 1),
              'The original waiting Model owns its selected CSV evidence and reservation');
            waitingSourceBodyCount = source.length;
            assert.deepEqual(modelWork(), {entries: 0, settlements: 0});
            checkOriginalDecisions();
          }
          await withdrawInput(runId);
          let checkpoint = submitted.value.checkpoint.checkpoint_id;
          if (settlementCut !== undefined) {
            const original = await native('lookup-submission', '--submission-ref-file', basename(reference));
            assert.deepEqual([original.value.kind, original.value.phase], ['local_submission_lookup', 'ready']);
            await checkSettlementCut(settlementCut, submitted.pid, runId, checkpoint, original.value.ref);
            continue;
          }
          if (sharedLookup) {
            const next = await native('approve', checkpoint, '--signer', 'direct-model-reviewer', '--wait', '--json');
            assert.equal(next.value.run_id, runId);
            assert.equal(next.value.status, 'waiting_checkpoint');
            assert.equal(next.value.control?.physical_stop, 'confirmed');
            assert.equal(next.value.result_available, false);
            assert.equal(next.value.checkpoint.kind, 'model_invocation');
            sharedLookupApproval = await checkSharedLookupCheckpoint(next.pid, checkpoint, next.value.checkpoint.checkpoint_id);
            checkpoint = next.value.checkpoint.checkpoint_id;
          }
          if (engineStopped === 'cancel') {
            await native('cancel', runId, '--json');
            approved = await native('status', runId, '--json');
          } else {
            const resolved = await native('approve', checkpoint,
              '--signer', 'direct-model-reviewer', '--wait', '--json');
            assert.equal(resolved.value.control?.physical_stop, 'confirmed');
            assert.equal(resolved.value.run_id, runId);
            if (signedStore && !engineStopped) {
              assert.equal(resolved.value.status, 'waiting_checkpoint');
              assert.equal(resolved.value.checkpoint?.kind, 'effect_set');
              assert.equal(resolved.value.result_available, false);
              const effect = resolved.value.checkpoint.checkpoint_id;
              assert(effect && effect !== checkpoint);
              assert.equal(modelSends - before, expectedModelSends);
              await checkUnwritten();
              if (deferredSourceStage !== undefined) retainDeferredReceipt(runId);
              readWaitingStoreReview(runId);
              modelApprovalPid = resolved.pid;
              approved = await native('approve', effect, '--wait', '--json');
            } else {
              approved = resolved;
            }
            if (!storeRefusal && engineStopped !== 'reply-loss') {
              assert.equal(approved.value.status, 'succeeded', JSON.stringify(approved.value));
              assert.equal(approved.value.control?.physical_stop, 'confirmed');
              assert.equal(approved.value.run_id, runId);
            }
          }
        } else {
          if (units?.checkOnly) {
            assert.equal((await sdk('check-units', program)).value.physicalStarts, 0);
            assert.equal(modelSends, before);
            assert.deepEqual(await readdir(destination), []);
            report.push({projectModelApprovalCheck: unitName});
            continue;
          }
          if (repeatedSourceResult) {
            const explained = await sdk('explain-adopted-source', basename(program));
            checkRepeatedSourceResultPlan(explained.value);
          }
          submitted = await sdk('submit', program);
          if (acceptance && !acceptance.internalResult) {
            explainedPlan = submitted.value.explained;
            initialPlan = {pid: submitted.pid, value: submitted.value.waitingPlan};
          }
          runId = submitted.value.runId;
          await writeFile(reference, canonicalText(submitted.value.submissionRef));
          assert.equal(modelSends, before);
          if (signedStore || storeRefusal || lookupResult) await checkUnwritten();
          else if (store || valuesResult) assert.deepEqual(await readdir(destination), []);
          if (acceptance) {
            ({runDefinitionCid} = retainedCheckpoint(runId));
            if (acceptance.internalResult) internalWaitingPlan = readEngineInternalPlan(journal, runDefinitionCid);
            assert.equal(runDefinitionCid, submitted.value.ref.runDefinitionCid);
            const source = readModelApprovalSourceReservations(project, runDefinitionCid);
            assert(source.length > 0 && source.every(({heldBytes, reservedBytes, reservedObjects}) =>
              typeof heldBytes === 'number' && heldBytes > 0 && heldBytes === reservedBytes && reservedObjects === 1),
              'The original waiting Model owns its selected CSV evidence and reservation');
            waitingSourceBodyCount = source.length;
            assert.deepEqual(modelWork(), {entries: 0, settlements: 0});
            checkOriginalDecisions();
          }
          await withdrawInput(runId);
          let modelCheckpoint = submitted.value.checkpoint;
          if (settlementCut !== undefined) {
            await checkSettlementCut(settlementCut, submitted.pid, runId, modelCheckpoint, submitted.value.ref);
            continue;
          }
          if (sharedLookup) {
            const next = await sdk('advance', reference, modelCheckpoint);
            assert.equal(next.value.runId, runId);
            assert.deepEqual(next.value.ref, submitted.value.ref);
            assert.equal(next.value.checkpointKind, 'model_invocation');
            sharedLookupApproval = await checkSharedLookupCheckpoint(next.pid, modelCheckpoint, next.value.checkpoint);
            modelCheckpoint = next.value.checkpoint;
          }
          if (engineStopped === 'cancel') {
            approved = await sdk('cancel', reference);
          } else if (engineStopped === 'expired') {
            const expires = Date.parse(submitted.value.sourceExpiryAt);
            assert(Number.isSafeInteger(expires) && expires > Date.now());
            sourceExpiryMs = expires + 1;
            approved = await sdk('expire-source', reference);
          } else if (engineStopped === 'revoked') {
            await assert.rejects(execFileAsync(process.execPath, sdkArguments('commit', reference),
              {cwd: consumer, env, timeout: 30000}), {code: committedEffectApprovalExit});
            assert.equal(modelSends, before);
            approved = await sdk('reconcile', reference);
          } else if (cutSettlement || signedStore && !engineStopped) {
            if (cutSettlement) {
              assert(runDefinitionCid);
              const cut = execFileAsync(process.execPath, sdkArguments('cut-settlement', reference),
                {cwd: consumer, env, timeout: 30000});
              await assert.rejects(cut, {code: 77});
              assert(cut.child.pid);
              const committed = JSON.parse(await readFile(reference + '.settlement.json', 'utf8'));
              assert.equal(committed.boundary, 'infer_model_settlement_committed');
              assert.equal(committed.runId, runId);
              assert.equal(committed.detail.runDefinitionCid, runDefinitionCid);
              assert.equal(committed.detail.slot, 0);
              assert.equal(modelSends - before, 1);
              await checkUnwritten();
              const saved = readOriginalModelCalls(journal, runDefinitionCid, 1);
              assert.equal(saved.runId, runId);
              const [original] = saved.calls;
              assert(original.kind === 'saved' && original.attemptCid === committed.detail.attemptCid);
              const lease = readJoinedModelLease(project, submitted.value.ref);
              assert.equal(lease.resolution, committed.resolutionCid);
              assert.deepEqual(lease.settlements, [original.attemptCid]);
              const beforeObserver = storeEvidence();
              assert(!beforeObserver.some(([namespace]) => namespace === 'public_index' || namespace === 'committed_result'));
              const remaining = lease.expires - Date.now();
              assert(remaining < 90_000, 'The original lease fits the existing saved-response test boundary');
              if (remaining >= 0) await delay(remaining + 1);
              assert(Date.now() > lease.expires);
              const observer = await sdk('observe-settlement', reference);
              assert.equal(observer.value.runId, runId);
              assert.deepEqual(observer.value.ref, submitted.value.ref);
              assert.deepEqual(readJoinedModelLease(project, submitted.value.ref), lease);
              assert.deepEqual(storeEvidence(), beforeObserver);
              checkOriginalDecisions();
              assert.equal(modelSends - before, 1);
              settlementRestart = {cutPid: cut.child.pid, observerPid: observer.pid, saved};
            }
            const waiting = cutSettlement
              ? await sdk(signedStore ? 'resume-settlement-store' : 'resume-settlement', reference)
              : await sdk('advance', reference, sharedLookup ? modelCheckpoint : '');
            if (!signedStore) {
              approved = waiting;
            } else {
              assert.equal(waiting.value.runId, runId);
              assert.deepEqual(waiting.value.ref, submitted.value.ref);
              assert.equal(waiting.value.checkpointKind, 'effect_set');
              assert.notEqual(waiting.value.checkpoint, modelCheckpoint);
              assert(waiting.value.checkpoint);
              assert.equal(modelSends - before, expectedModelSends);
              await checkUnwritten();
              if (deferredSourceStage !== undefined) retainDeferredReceipt(runId);
              readWaitingStoreReview(runId);
              modelApprovalPid = waiting.pid;
              approved = await sdk('approve-effect', reference, waiting.value.checkpoint);
            }
          } else if (cancelSecondLookupModel) {
            const cancelled = await sdk('cancel-lookup-approval', reference, modelCheckpoint);
            assert.equal(cancelled.value.runId, runId);
            assert.deepEqual(cancelled.value.ref, submitted.value.ref);
            assert(sharedLookupApproval && firstLookupModel);
            assert.equal(new Set([submitted.pid, sharedLookupApproval.firstModelApprovalPid, cancelled.pid]).size, 3);
            assert.deepEqual(lookupOriginals(), originals);
            assert.deepEqual(storeEvidence().filter(([namespace]) =>
              namespace === 'client_model_call_originals' || namespace === 'client_model_call_settlements'), firstLookupModel);
            assert.deepEqual(modelWork(), {entries: 1, settlements: 1});
            assert.equal(modelSends - before, 1);
            assert.equal(restGets, 0);
            await checkUnwritten();
            assert.ifError(failure);
            report.push({projectModelApproval: cases, runId, status: 'cancelled',
              submitPid: submitted.pid, cancelPid: cancelled.pid, ...sharedLookupApproval});
            continue;
          } else {
            approved = await sdk('approve', reference, sharedPureLookup || independentLookup ? modelCheckpoint : '');
          }
          assert.equal(approved.value.runId, runId);
          assert.deepEqual(approved.value.ref, submitted.value.ref);
        }
        if (failure) throw failure;
        if (acceptance && engineStopped) {
          const sent = ['cancel', 'expired', 'revoked'].includes(engineStopped) ? 0 : acceptance.rows;
          assert.equal(modelSends - before, sent);
          assert.equal(acceptedInputs.size, sent);
          const frozen = storeEvidence();
          assert.deepEqual(modelWork(), {entries: sent, settlements: engineStopped === 'reply-loss' ? 0 : sent});
          assert(!frozen.some(row => row[0] === 'public_index' || row[0] === 'committed_result'));
          const deferredAtStop = deferredSourceStage === undefined ? undefined : deferredSourceProgress(runId);
          const terminalSourceRetirement = deferredAtStop && engineStopped === 'cancel'
            ? assertSourceRetired(runId) : undefined;
          const cold = entry === 'cli' ? await native('status', runId, '--json') : await sdk('cold', reference);
          const state = entry === 'cli' ? cold.value : cold.value.state;
          const original = entry === 'cli' ? approved.value : approved.value.state;
          const sameObservation = (value: RunState) => [value.status, value.run_id, value.revision,
            value.result_available, value.control, value.terminal_error];
          assert.deepEqual(sameObservation(state), sameObservation(original));
          const terminal = engineStopped === 'cancel' || engineStopped === 'expired' ? 'cancelled'
            : engineStopped === 'reply-loss' ? 'needs_reconciliation' : 'failed';
          assert.deepEqual([state.run_id, state.status, state.result_available], [runId, terminal, false]);
          if (engineStopped !== 'reply-loss') assert.equal(state.control?.physical_stop, 'confirmed');
          if (engineStopped === 'capacity') assert.equal(state.terminal_error?.code, 'ACTQL_E_EXECUTION_LIMIT');
          if (engineStopped === 'revoked') {
            assert.equal(state.terminal_error?.code, 'ACTQL_E_RESUME_REVALIDATION_FAILED');
          }
          assert.equal(new Set([submitted.pid, approved.pid, cold.pid]).size, 3);
          assert.deepEqual(storeEvidence(), frozen);
          let reconcilePid: number | undefined;
          if (engineStopped === 'reply-loss') {
            const reconciliation = {kind: 'reconcile_run', reason: 'execution_unknown'};
            assert.deepEqual(state.next_action, reconciliation);
            const reconciled = entry === 'cli' ? await native('reconcile', runId, '--json')
              : await sdk('reconcile', reference);
            reconcilePid = reconciled.pid;
            assert.equal(new Set([submitted.pid, approved.pid, cold.pid, reconcilePid]).size, 4);
            const observed = reconciled.value.state ?? reconciled.value;
            assert.deepEqual([observed.run_id, observed.status, observed.result_available],
              [runId, 'needs_reconciliation', false]);
            assert.deepEqual(observed.next_action, reconciliation);
            if (entry === 'sdk') assert.deepEqual(reconciled.value.ref, submitted.value.ref);
            assert.deepEqual(storeEvidence(), frozen);
          }
          assert.equal(effectReceiptCount(), 0);
          assert.deepEqual(await readdir(destination), []);
          let sourceBodyCounts: number[] | undefined;
          if (engineStopped !== 'reply-loss') {
            assert(runDefinitionCid && waitingSourceBodyCount !== undefined);
            const released = readModelApprovalSourceReservations(project, runDefinitionCid);
            assert.deepEqual(released, []);
            sourceBodyCounts = [waitingSourceBodyCount, released.length];
          }
          if (terminalSourceRetirement) {
            assert.deepEqual(sourceRetirement(runId), terminalSourceRetirement);
          }
          const deferredAfterColdRead = deferredAtStop ? deferredSourceProgress(runId) : undefined;
          if (deferredAtStop) {
            assert.deepEqual(deferredAfterColdRead, deferredAtStop);
            if (engineStopped === 'cancel') {
              assert.deepEqual(sourceBodyCounts, [1, 0]);
              assert.deepEqual(deferredAtStop.original, firstSourceReceipt);
              assert.deepEqual(deferredAtStop.deferred, deferredBeforeApproval);
            }
          }
          let retirementReplayPid: number | undefined;
          if (terminalSourceRetirement && entry === 'sdk' && store) {
            // The SDK connection advances the submission epoch authority clock.
            // Every other journal record, including the original retirement, must stay fixed.
            const database = new DatabaseSync(journal, {readOnly: true});
            try {
              const readRecords = database.prepare(`SELECT namespace, record_key, revision, body
                FROM actql_records
                WHERE NOT (namespace = 'client_submission_epoch' AND record_key = 'authority')
                ORDER BY namespace, record_key`);
              const records = () => readRecords.all().map(({namespace, record_key, revision, body}) => {
                assert(body instanceof Uint8Array);
                return {namespace, record_key, revision, digest: createHash('sha256').update(body).digest('hex')};
              });
              const beforeReplay = records();
              const replay = await sdk('reconcile', reference);
              retirementReplayPid = replay.pid;
              assert.equal(new Set([submitted.pid, approved.pid, cold.pid, replay.pid]).size, 4);
              assert.deepEqual(replay.value.ref, submitted.value.ref);
              assert.deepEqual(sameObservation(replay.value.state), sameObservation(state));
              assert.deepEqual(assertSourceRetired(runId), terminalSourceRetirement);
              assert.deepEqual(deferredSourceProgress(runId), deferredAtStop);
              assert.deepEqual(storeEvidence(), frozen);
              assert.deepEqual(records(), beforeReplay);
              assert.equal(effectReceiptCount(), 0);
              assert.deepEqual(await readdir(destination), []);
            } finally { database.close(); }
          }
          assert.equal(modelSends - before, sent);
          assert.equal(restGets, 0);
          const evidence = {enginePublicAcceptance: engineAcceptanceLabel(acceptance, store),
            sourceSha, status: 'passed', runId, terminal, modelSends: sent, writes: 0,
            coldPid: cold.pid, ...(reconcilePid === undefined ? {} : {reconcilePid}), reason: state.terminal_error?.code,
            ...(retirementReplayPid === undefined ? {} : {retirementReplayPid, additionalRetirementWrites: 0}),
            physicalStop: state.control?.physical_stop, sourceBodyCounts,
            ...(deferredAfterColdRead ? {sourceApprovalRevision: sourceApprovalRevision?.toString(),
              deferredBeforeApproval, deferredAfterColdRead: deferredAfterColdRead.deferred} : {}),
            additionalModelSends: 0, additionalWrites: 0};
          report.push(evidence);
          console.log(JSON.stringify(evidence));
          continue;
        }
        if (acceptance) {
          assert.equal(acceptedInputs.size, expectedModelSends);
          assert.deepEqual(modelWork(), {entries: expectedModelSends, settlements: expectedModelSends});
          assert(runDefinitionCid);
          assert.deepEqual(readModelApprovalSourceReservations(project, runDefinitionCid), []);
        }
        const retainedExecutionDecisions = acceptance ? checkOriginalDecisions() : undefined;
        if (lookup) assert.deepEqual(lookupOriginals(), originals);
        assert.equal(modelSends - before, expectedModelSends);
        assert.equal(restGets, 0);
        if (storeRefusal) {
          const stopped = entry === 'cli' ? approved.value : approved.value.state;
          const beforeCold = storeEvidence();
          assert(!beforeCold.some(([namespace]) => namespace === 'public_index' || namespace === 'committed_result'));
          const cold = entry === 'cli' ? await native('status', runId, '--json') : await sdk('cold', reference);
          const observed = entry === 'cli' ? cold.value : cold.value.state;
          for (const state of [stopped, observed]) {
            assert.equal(state.run_id, runId);
            assert.deepEqual([state.status, state.control?.physical_stop, state.result_available, state.terminal_error?.code],
              ['failed', 'confirmed', false, storeRefusal]);
          }
          assert.equal(observed.revision, stopped.revision);
          if (entry === 'sdk') assert.deepEqual(cold.value.ref, submitted.value.ref);
          assert.equal(new Set([submitted.pid, approved.pid, cold.pid]).size, 3);
          await checkUnwritten();
          assert.deepEqual(storeEvidence(), beforeCold);
          assert.equal(modelSends - before, 1);
          assert.equal(restGets, 0);
          report.push({projectModelApproval: cases, runId, refusal: storeRefusal,
            submitPid: submitted.pid, approvalPid: approved.pid, coldPid: cold.pid, modelSends: 1, writes: 0});
          continue;
        }
        const committed = store ? await stored() : undefined;
        const publishedReceipt = acceptance && runDefinitionCid
          ? readEnginePublicationReceipt(journal, runDefinitionCid, sourceEvidenceCount) : undefined;
        if (deferredSourceStage !== undefined) {
          if (!store) retainDeferredReceipt(runId);
          const {progress, original, deferred} = deferredSourceProgress(runId);
          assert.deepEqual(original, firstSourceReceipt);
          assert.deepEqual(deferred, deferredAfterModelApproval);
          terminalSourceProgress = progress;
          // The recovery and cold read must both work without the withdrawn inputs.
          if (deferredSourceCut) assert.deepEqual(deferred, deferredSourceCut.receipt);
          else if (deferredRegisteredQuery) {
            await rename(join(project, 'records.duckdb'), join(project, 'withheld.duckdb'));
          } else {
            await rename(join(project, 'data/labels.csv'), join(project, 'held-labels'));
          }
        }
        const terminalSourceRetirement = deferredSourceStage === undefined ? undefined : assertSourceRetired(runId);
        const beforeColdStore = signedStore || acceptance || lookupResult || independentLookup || repeatedSourceResult ? storeEvidence() : undefined;
        if (repeatedSourceResult) {
          assert(repeatedSourceReceipt && beforeColdStore);
          repeatedSourceAtPublication = singleSourceReceipt(runId);
          assert.equal(repeatedSourceAtPublication.at(-1), repeatedSourceReceipt.at(-1));
          if (repeatedSourceAtPublication.length === repeatedSourceReceipt.length) {
            assert.deepEqual(repeatedSourceAtPublication, repeatedSourceReceipt);
          }
          assert.deepEqual(modelWork(), {entries: 1, settlements: 1});
          assert.equal(beforeColdStore.filter(([namespace]) => namespace === 'public_index').length, 1);
          await checkUnwritten();
        }
        const sendsBeforeColdRead = modelSends;
        const getsBeforeColdRead = restGets;
        const independentReceipts = independentLookup ? retainedRun(runId).run.source_progress : undefined;
        const cold = await (async () => {
          if (entry === 'cli' && (lookupAuthority || filteredCsv || valuesResult || sharedLookup ||
            acceptance?.sourceAfterInfer || (store && (csv || valuesStore)))) {
            const status = await native('status', runId, '--json');
            assert.equal(status.value.run_id, runId);
            assert.equal(status.value.status, 'succeeded');
            assert.equal(status.value.control?.physical_stop, 'confirmed');
            assert.equal(status.value.result_available, true);
            if (filteredCsv) assert.equal(status.value.control?.revision, approved.value.control?.revision);
            if (independentLookup?.output === 'result') {
              const result = await invoke([cli, ...nativeArguments('result', runId, '--result', 'answer', '--format', 'jsonl')],
                project, 90000, stdout => stdout.trimEnd().split('\n').map(line => JSON.parse(line)));
              return {pid: result.pid, value: {rows: result.value}};
            }
            const result = await native('result', runId, '--result', 'answer', '--format', 'jsonl');
            if (store && !valuesResult) assert.deepEqual(projectSelection(), selectionAfterOpen);
            return {pid: result.pid, value: {rows: [result.value]}};
          }
          const saved = await sdk('cold', reference);
          assert.equal(saved.value.runId, runId);
          assert.deepEqual(saved.value.submissionRef, JSON.parse(await readFile(reference, 'utf8')));
          return saved;
        })();
        if (store) {
          assert.deepEqual(await stored(), committed);
          requireProjectModelStoreContent(cold.value.rows,
            independentLookup ? independentLookupRows.length : engineResultRowCount(acceptance),
            expectedContent, expectedContentCid);
        } else if (independentLookup?.output === 'result') {
          assert.deepEqual(cold.value.rows, independentLookupRows);
          await checkUnwritten();
        } else if (valuesResult || acceptance?.sourceAfterInfer || independentLookup?.output === 'serialize') {
          assert.equal(cold.value.rows.length, 1);
          const [{name, content, media_type, size_bytes, row_count}] = cold.value.rows;
          const bytes = expectedContent;
          const cid = expectedContentCid;
          assert.deepEqual(Object.keys(cold.value.rows[0]).sort(), ['content', 'media_type', 'name', 'row_count', 'size_bytes']);
          assert.deepEqual([name, content.$actql_ref, media_type, Number(size_bytes), Number(row_count)],
            ['one.jsonl', 'content', 'application/x-ndjson', Buffer.byteLength(bytes),
              independentLookup ? independentLookupRows.length : engineResultRowCount(acceptance)]);
          assert.deepEqual([content.metadata.content_cid, content.metadata.media_type, Number(content.metadata.size_bytes)],
            [cid, media_type, Buffer.byteLength(bytes)]);
          assert.deepEqual(await readdir(destination), []);
          const database = new DatabaseSync(journal, {readOnly: true});
          try {
            assert.equal(database.prepare("SELECT 1 FROM actql_records WHERE namespace = 'client_effect_row_receipt' LIMIT 1").get(),
              undefined);
          } finally { database.close(); }
        } else if (format !== 'json' || sharedPureLookup) assert.deepEqual(cold.value.rows, [{outcome: 'ok'}]);
        else assert.deepEqual(cold.value.rows, expectedDirectModelResult(scenario).rows);
        if (lookupResult) {
          await checkUnwritten();
          assert.deepEqual(modelWork(), {entries: expectedModelSends, settlements: expectedModelSends});
          if (sharedPureLookup) {
            assert(firstLookupModel);
            const finalEvidence = storeEvidence();
            for (const original of firstLookupModel) {
              assert.deepEqual(finalEvidence.find(([namespace, key]) =>
                namespace === original[0] && key === original[1]), original);
            }
          }
        }
        if (beforeColdStore) assert.deepEqual(storeEvidence(), beforeColdStore);
        if (terminalSourceRetirement) {
          assert.deepEqual(sourceRetirement(runId), terminalSourceRetirement);
        }
        if (repeatedSourceAtPublication) assert.deepEqual(singleSourceReceipt(runId), repeatedSourceAtPublication);
        if (entry === 'sdk') assert.deepEqual(cold.value, approved.value);
        let planPid: number | undefined;
        let engineTasks: ReturnType<typeof checkEngineRunPlan> | ReturnType<typeof checkEngineInternalTasks> | undefined;
        if (acceptance?.internalResult && !store) await checkUnwritten();
        if (acceptance ? !acceptance.internalResult : valuesStore) {
          const saved = entry === 'cli' ? await native('explain', '--run', runId, '--json') : cold;
          planPid = saved.pid;
          assert.notEqual(planPid, submitted.pid);
          assert.notEqual(planPid, approved.pid);
          const plan = entry === 'cli' ? saved.value : saved.value.savedPlan;
          assert.equal(plan.plan_view.logical_map.steps.filter(
            (step: {operator: string}) => step.operator === 'serialize').length, 1);
          if (entry === 'cli') {
            assert(initialPlan);
            assert.notEqual(planPid, initialPlan.pid);
            assert.deepEqual(plan.run_ref, initialPlan.value.run_ref);
            assert.deepEqual(plan.plan_view, initialPlan.value.plan_view);
          } else assert.deepEqual(plan.run_ref, submitted.value.ref);
          if (acceptance) {
            assert(initialPlan && explainedPlan && runDefinitionCid);
            assert.notEqual(planPid, initialPlan.pid);
            const logical = store ? explainedPlan.plan.computation.plan_view.logical_map : explainedPlan.plan.logical_map;
            type View = {connector: string; resource: string};
            const items: {kind: string; source_view?: View}[] = explainedPlan.context.items;
            const reads: (View | undefined)[] = items.filter(item => item.kind === 'source').map(item => item.source_view);
            assert.deepEqual(reads.map(view => [view?.connector, view?.resource]), [['local', 'events']]);
            const retirementOriginal = selection === '--project-model-source-retirement'
              ? readEngineInternalPlan(journal, runDefinitionCid) : undefined;
            engineTasks = checkEngineRunPlan(logical, initialPlan.value, plan, retirementOriginal);
            assert.equal(plan.execution_attempts.length, retainedExecutionDecisions);
          }
          if (store) assert.deepEqual(await stored(), committed);
        }
        assert.equal(new Set([submitted.pid, approved.pid, cold.pid]).size, 3);
        if (sharedLookup) {
          assert(sharedLookupApproval);
          const pids = [submitted.pid, sharedLookupApproval.firstModelApprovalPid, approved.pid, cold.pid];
          if (signedStore) {
            assert(modelApprovalPid);
            pids.push(modelApprovalPid);
          }
          assert.equal(new Set(pids).size, pids.length);
          assert.deepEqual(modelWork(), {entries: expectedModelSends, settlements: expectedModelSends});
        }
        if (signedStore) assert(modelApprovalPid && ![submitted.pid, approved.pid, cold.pid].includes(modelApprovalPid));
        if (settlementRestart) {
          assert(runDefinitionCid);
          const pids = [submitted.pid, settlementRestart.cutPid, settlementRestart.observerPid, approved.pid, cold.pid];
          if (modelApprovalPid !== undefined) pids.push(modelApprovalPid);
          assert.equal(new Set(pids).size, pids.length);
          assert.deepEqual(readOriginalModelCalls(journal, runDefinitionCid, 1), settlementRestart.saved);
        }
        if (initialSettlementRestart) {
          assert(runDefinitionCid);
          const pids = [submitted.pid, initialSettlementRestart.observerPid, approved.pid, cold.pid];
          if (deferredSourceCut) pids.push(deferredSourceCut.pid);
          if (modelApprovalPid !== undefined) pids.push(modelApprovalPid);
          assert.equal(new Set(pids).size, pids.length);
          const resumed = readModelResponseCommits(journal, runDefinitionCid).calls;
          const initialAttempts = new Set(initialSettlementRestart.saved.calls.map(call => call.attempt));
          assert.deepEqual(resumed.filter(call => initialAttempts.has(call.attempt)), initialSettlementRestart.saved.calls);
          const successor = resumed.filter(call => !initialAttempts.has(call.attempt));
          if (acceptance?.successorAfterSettlement) {
            assert.equal(successor.length, acceptance.rows);
            assert(successor.every(call => call.saved !== null));
            const scopes = new Set(successor.map(call => call.saved?.scope));
            assert.equal(scopes.size, 1);
            const firstScope = initialSettlementRestart.saved.calls[0]?.saved?.scope;
            assert(firstScope && !scopes.has(firstScope));
          } else {
            assert.deepEqual(successor, []);
          }
        }
        const terminalLookupOriginals = lookup ? lookupOriginals() : undefined;
        if (lookup) assert.deepEqual(terminalLookupOriginals, originals);
        const sharedLookupReport = sharedLookupApproval && terminalLookupOriginals && {
          ...sharedLookupApproval, lookupReceipts: terminalLookupOriginals.length,
        };
        if (sharedLookup) assert(sharedLookupReport);
        if (independentLookup) {
          assert.deepEqual([...acceptedInputs].sort(), independentModelInputs?.toSorted());
          assert(beforeColdStore);
          assert.equal(beforeColdStore.filter(([namespace]) => namespace === 'public_index').length, 1);
          assert.equal(effectReceiptCount(), store ? 1 : 0);
          const {run} = retainedRun(runId);
          assert.equal(run.source_progress, independentReceipts);
          const sourceProgress = JSON.parse(run.source_progress) as unknown[][];
          const received = sourceProgress.filter(source => source[3] === 'received');
          assert.equal(received.filter(source => source[2] === null).length, independentLookup.acquisitions);
          assert.equal(received.filter(source => source[2] !== null).length, 1);
        }
        assert.equal(modelSends - before, expectedModelSends);
        assert.equal(restGets, 0);
        if (units || sharedLookup) assert.deepEqual({modelSends, restGets}, {modelSends: sendsBeforeColdRead, restGets: getsBeforeColdRead});
        const deferredAfterColdRead = terminalSourceProgress
          ? deferredSourceProgress(runId) : undefined;
        if (deferredAfterColdRead) assert.deepEqual(deferredAfterColdRead.progress, terminalSourceProgress);
        if (sourceLoanBeforeApproval) {
          assert(runDefinitionCid);
          const {scopeCid} = sourceLoanBeforeApproval;
          const settled = readModelResponseCommits(journal, runDefinitionCid);
          assert.equal(settled.runId, runId);
          assert.equal(settled.calls.length, expectedModelSends);
          assert(settled.calls.every(call => call.saved?.scope === scopeCid),
            'The settled Model must have used the input held before the other Source started');
        }
        const verified = {
          projectModelApproval: independentLookup?.selection ?? joinedListingLookup?.selection ??
            sharedLookupImports?.selection ?? unitName ?? name,
          runId, modelSends: modelSends - before, restGets, coldPid: cold.pid,
          ...(filteredCsv ? {scenario: store ? 'csv-store-model-filtered' : 'csv-model-filtered'} : {}),
          ...sharedLookupReport,
          ...(signedStore ? {modelApprovalPid, effectApprovalPid: approved.pid} : {}),
          ...(signedStore || filteredCsv || units || twoStageValuesResult || lookupResult || independentLookup ? {
            submitPid: submitted.pid, approvalPid: approved.pid, additionalModelSends: modelSends - sendsBeforeColdRead,
            additionalSourceGets: restGets - getsBeforeColdRead,
          } : {}),
          ...(planPid === undefined ? {} : {planPid}),
          ...(repeatedSourceResult ? {case: 'repeated-source-result', sourceSha, originalSource: repeatedSourceReceipt,
            publicationSource: repeatedSourceAtPublication, resultCid: expectedContentCid,
            modelEntries: 1, settlements: 1, publications: 1, additionalAcquisitions: 0} : {}),
        };
        report.push(verified);
        if (acceptance) {
          assert(publishedReceipt && runDefinitionCid);
          assert.deepEqual(readEnginePublicationReceipt(journal, runDefinitionCid, sourceEvidenceCount), publishedReceipt);
          if (store) {
            assert(verifyStoreReviewRetired);
            verifyStoreReviewRetired('succeeded');
          }
          const label = engineAcceptanceLabel(acceptance, store);
          if (acceptance.internalResult) {
            assert(internalWaitingPlan);
            try {
              const recoveredAttempt = deferredSourceCut === undefined
                ? undefined : Number(assertSourceReceived(deferredSourceCut.receipt) + 1n);
              engineTasks = checkEngineInternalTasks(journal, runDefinitionCid, internalWaitingPlan,
                deferredRegisteredQuery, acceptance.successorAfterSettlement, recoveredAttempt);
            } catch (error) {
              console.log(JSON.stringify({engineInternalResult: label, sourceSha,
                status: 'failed', check: 'execution-decisions', ...verified,
                rows: acceptance.rows, contentCid: expectedContentCid, runReceiptCid: publishedReceipt.receiptCid}));
              throw error;
            }
          }
          assert(waitingSourceBodyCount !== undefined);
          const released = readModelApprovalSourceReservations(project, runDefinitionCid);
          assert.deepEqual(released, []);
          const evidence = {...(acceptance.internalResult ? {engineInternalResult: label} : {enginePublicAcceptance: label}),
            sourceSha, status: 'passed', ...verified, tasks: engineTasks,
            terminal: 'succeeded', sourceBodyCounts: [waitingSourceBodyCount, released.length],
            contentCid: expectedContentCid, rows: acceptance.rows, replacedFiles: store ? 1 : 0,
            ...(acceptance.internalResult ? {submitMs: submitted.elapsedMs, approvalMs: approved.elapsedMs} : {}),
            ...(deferredAfterColdRead ? {
              resultRows: engineResultRowCount(acceptance),
              ...(sourceLoanBeforeApproval ? {sourceLoanBeforeApproval} : {}),
              ...(registeredQueryChoice ? {registeredQueryChoice} : {}),
              sourceApprovalRevision: sourceApprovalRevision?.toString(),
              deferredBeforeApproval, deferredAfterModelApproval,
              deferredAfterColdRead: deferredAfterColdRead.deferred,
              deferredSourceReceiptsBeforeApproval: Number(deferredBeforeApproval?.[3] === 'received'),
              deferredSourceReceiptsAfterApproval: Number(deferredAfterModelApproval?.[3] === 'received'),
              additionalDeferredSourceReceiptsOnColdRead: Number(
                deferredAfterColdRead.deferred[4] !== deferredAfterModelApproval?.[4]),
            } : {}),
            retainedExecutionDecisions,
            generationEvidenceCid: publishedReceipt.generationCid, runReceiptCid: publishedReceipt.receiptCid,
            ...(store ? {effectReviewRetired: true} : {}),
            ...(settlementRestart ? {settlementCutPid: settlementRestart.cutPid, settlementObserverPid: settlementRestart.observerPid,
              additionalModelSendsAfterSettlement: 0} : {}),
            ...(initialSettlementRestart ? {settlementCutPid: submitted.pid,
              settlementObserverPid: initialSettlementRestart.observerPid,
              additionalModelSendsAfterSettlement: expectedModelSends - acceptance.rows,
              ...(acceptance.successorAfterSettlement ? {repeatedModelSendsAfterSettlement: 0} : {}),
              ...(initialSettlementRestart.sourceLoan ? {sourceLoanAtSettlement: initialSettlementRestart.sourceLoan} : {})} : {}),
            ...(deferredSourceCut ? {sourceReceiptCutPid: deferredSourceCut.pid, resumePid: approved.pid,
              additionalSourceReceiptsAfterCut: 0} : {}),
            physicalGenerationCount: 'requires-common-dag-evidence'};
          report.push(evidence);
          console.log(JSON.stringify(evidence));
        }
        if (twoStageValuesResult || units && !acceptance) {
          console.log(JSON.stringify({sourceSha, ...verified, store,
            savedRows: cold.value.rows.length, retainedFile: committed !== undefined}));
        }
      }
    }
    if (csvModelEntry) {
      if (failure !== undefined) throw failure;
      assert(savedMaterialBytes !== undefined);
      csvSizing?.observeBytes(savedMaterialBytes);
      return;
    }
    if (units || largeFileOnly || valuesStoreOnly || csvInt64Only || valuesResultEntry || filteredCsv ||
      sharedLookupEntry || sharedPureLookup) {
      assert.ifError(failure);
      return;
    }
    const providerBefore = {modelSends, restGets};
    const projectCheck = await prepareProjectModelHttpCheck(root, endpoint, certificate, false, scenario);
    const {cli: cliRunnable, sdk: sdkStatic} = await checkAndRejectUnavailableModel(projectCheck, 'unselected-cli');
    assert.deepEqual({modelSends, restGets}, providerBefore);
    assert.ifError(failure);
    report.push({projectModelApproval: 'unselected-execution', cli: cliRunnable, sdk: sdkStatic,
      additionalModelSends: modelSends - providerBefore.modelSends, additionalSourceGets: restGets - providerBefore.restGets});
  } finally {
    provider.closeAllConnections();
    await new Promise<void>((resolve, reject) => provider.close(error => error ? reject(error) : resolve()));
  }
}

const signed64CsvConsumer = `
import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {connect} from '@actql/node';
const [directory, source, name, phase] = process.argv.slice(1);
const reference = join(directory, name + '.reference.json');
let starts = 0;
const client = await connect({mode: 'local', owner: 'local', durability: 'durable',
  installation: {directory: join(directory, '.actql'), authorization: {observe(event) {
    if (event === 'physical_start_reserved') starts++;
  }}}});
try {
  let run;
  if (phase === 'fresh') {
    run = await client.run(await readFile(source, 'utf8'), {format: 'json', requestId: name});
    await writeFile(reference, JSON.stringify(run.ref), {flag: 'wx'});
  } else {
    run = await client.attach(JSON.parse(await readFile(reference, 'utf8')));
  }
  const state = await run.wait();
  assert.equal(state.status, 'succeeded');
  const result = run.result('answer');
  const description = await result.describe();
  const reader = result.rows();
  const rows = [];
  for await (const row of reader) rows.push(row);
  const read = await result.deliveryAttempt(reader.attemptId);
  assert.equal(read.kind, 'found');
  assert.equal(read.record?.state, 'succeeded');
  assert.equal(read.record?.exposure, 'exact');
  const receipt = read.hostReleaseReceipt;
  assert(receipt);
  assert.equal(read.record.result_delivery_receipt_cid, receipt.result_delivery_receipt_cid);
  assert.equal(read.record.delivered_sha256, receipt.delivered_sha256);
  assert.equal(read.record.confirmed_byte_count, receipt.delivered_byte_count);
  assert.equal(receipt.run_definition_cid, run.ref.runDefinitionCid);
  assert.equal(receipt.result_artifact_cid, description.resultArtifactCid);
  assert.equal(receipt.result_name, 'answer');
  console.log(JSON.stringify({ref: run.ref, runId: state.run_id, revision: state.revision,
    artifact: description.resultArtifactCid, manifest: receipt.result_manifest_cid, rows, starts}));
} finally {
  await client.close();
}
`;

async function checkFilteredCsvModelApprovals() {
  const failures: Error[] = [];
  for (const {selection} of filteredCsvApprovals) {
    try {
      await checkProjectModelApproval(selection);
    } catch (cause) {
      failures.push(new Error(selection, {cause}));
    }
  }
  if (failures.length) throw new AggregateError(failures, 'Filtered CSV Model recovery failed');
}

async function checkProjectCsvModelApproval() {
  const failures: unknown[] = [];
  const previous = new Map<typeof csvApprovalSelections[number], number>();
  const baseline = new Map<typeof csvApprovalSelections[number], number>();
  for (const variant of ['original', 1, 2, 4, 'structure'] as const) {
    const results = await Promise.allSettled(csvApprovalSelections.map(entry =>
      checkProjectModelApproval(entry, [], {
        variant,
        observeBytes(bytes) {
          const before = (variant === 'structure' ? baseline : previous).get(entry) ?? 0;
          assert(bytes > before, `${entry} saved material did not grow for ${variant}: ${bytes} bytes`);
          if (variant === 'original') baseline.set(entry, bytes);
          previous.set(entry, bytes);
        },
      }),
    ));
    for (const result of results) {
      if (result.status === 'rejected') failures.push(result.reason);
    }
  }
  if (failures.length) throw new AggregateError(failures, 'Installed Project CSV approval failed');
}

async function checkInstalledSigned64Csv() {
  const name = 'installed-signed64-csv';
  const directory = join(scratch.path, name);
  const env = {...process.env, HOME: join(scratch.path, name + '-home'),
    ACTQL_NATIVE_LOCAL_RUNTIME: await nativeLocalAdoptionRuntimeForTest(platformPackage)};
  child([cli, 'init', '--template', 'source-free', directory], scratch.path, env, name + '-init');
  const native = (phase: string, args: string[]) => child([cli, ...args], directory, env, name + '-' + phase);
  assert.equal(
    native('external-sql', ['sql', "SELECT CAST('9007199254740993' AS INT64) AS n", '--format', 'csv']).stdout,
    '"n"\n9007199254740993\n',
  );

  const originalRunRows = () => {
    const journal = new DatabaseSync(join(directory, '.actql/state/client.sqlite3'), {readOnly: true});
    try {
      return journal.prepare("SELECT record_key, revision, body FROM actql_records WHERE namespace = 'client_runs' ORDER BY record_key")
        .all();
    } finally { journal.close(); }
  };

  const rows = [
    {n: '-9223372036854775808', label: '日本語,"quoted"', score: 1},
    {n: '-9007199254740993', label: 'minus', score: 2},
    {n: '0', label: 'zero', score: 3},
    {n: '9007199254740993', label: 'plus', score: 4},
    {n: '9223372036854775807', label: 'max', score: 5},
    {n: null, label: null, score: 6},
  ];
  const header = '"n","label","score"\n';
  const csv = header + String.raw`-9223372036854775808,"日本語,""quoted""",1
-9007199254740993,"minus",2
0,"zero",3
9007199254740993,"plus",4
9223372036854775807,"max",5
\N,\N,6
`;
  const program = (values: readonly (typeof rows)[number][]) => ({
    version: 'actql/0.1', id: 'signed64-csv',
    stages: [{id: 'main', inputs: {}, steps: [{values: {schema: {
      n: {type: 'int64', nullable: true}, label: {type: 'string', nullable: true},
      score: {type: 'number', nullable: false},
    }, rows: values}, as: 'input'}],
    results: {answer: {from: 'input', fields: ['n', 'label', 'score']}}}],
    results: {answer: {from: {stage: 'main', result: 'answer'}}},
  });

  for (const [caseId, expected, expectedCsv] of [['rows', rows, csv], ['empty', [], header]] as const) {
    const source = join(directory, caseId + '.json');
    await writeFile(source, JSON.stringify(program(expected)), {flag: 'wx'});
    const sdk = (phase: 'fresh' | 'cold') => child(['--input-type=module', '-e', signed64CsvConsumer,
      directory, source, caseId, phase], consumer, env, name + '-' + caseId + '-' + phase);
    const submitted = sdk('fresh');
    const original = JSON.parse(submitted.stdout);
    assert.deepEqual(original.rows, expected);
    assert.equal(original.starts, 1);
    await rename(source, source + '.withheld');

    const beforeRead = originalRunRows();
    const readArgs = ['result', original.runId, '--result', 'answer', '--format'];
    const json = native(caseId + '-json', [...readArgs, 'json']);
    const jsonl = native(caseId + '-jsonl', [...readArgs, 'jsonl']);
    const stdoutCsv = native(caseId + '-csv', [...readArgs, 'csv']);
    assert.deepEqual(JSON.parse(json.stdout), expected);
    assert.deepEqual(jsonl.stdout.trimEnd().split('\n').filter(Boolean).map(line => JSON.parse(line)), expected);
    assert.equal(stdoutCsv.stdout, expectedCsv);
    const output = caseId + '.csv';
    const receiptFile = caseId + '.receipt.json';
    const delivered = native(caseId + '-file', [...readArgs, 'csv', '--output', output, '--receipt', receiptFile, '--json']);
    const response = JSON.parse(delivered.stdout);
    assert.equal(response.run.run_id, original.runId);
    assert.equal(response.run.revision, original.revision);
    assert.equal(response.delivery_status, 'delivered');
    assert.equal(response.deliveries.length, 1);
    const receipt = JSON.parse(await readFile(join(directory, receiptFile), 'utf8'));
    assert.deepEqual(receipt, response.deliveries[0].receipt);
    assert.equal(receipt.result_name, 'answer');
    assert.equal(receipt.run_definition_cid, original.ref.runDefinitionCid);
    assert.equal(receipt.result_artifact_cid, original.artifact);
    assert.equal(receipt.result_manifest_cid, original.manifest);
    assert.equal(receipt.delivered_byte_count, Buffer.byteLength(expectedCsv));
    assert.equal(receipt.delivered_sha256, createHash('sha256').update(expectedCsv).digest('hex'));
    assert.equal(await readFile(join(directory, output), 'utf8'), expectedCsv);
    native(caseId + '-verify', ['verify', 'output', receiptFile, output, '--json']);
    const cold = sdk('cold');
    assert.equal(new Set([submitted.pid, stdoutCsv.pid, delivered.pid, cold.pid]).size, 4);
    assert.deepEqual(JSON.parse(cold.stdout), {...original, starts: 0});
    assert.deepEqual(originalRunRows(), beforeRead);
    console.log(JSON.stringify({caseId, ...original, csvBytes: receipt.delivered_byte_count,
      csvSha256: receipt.delivered_sha256, receiptCid: receipt.result_delivery_receipt_cid, coldStarts: 0}));
  }
}

const signed64SumConsumer = `
import {getSubmissionCheckObservation} from '@actql/sdk';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {join} from 'node:path';
import {connect} from '@actql/node';
const [directory, file, adopted] = process.argv.slice(1);
const cases = JSON.parse(await readFile(file, 'utf8'));
const client = await connect({mode: 'local', durability: 'durable',
  installation: {directory: adopted ? directory : join(directory, '.actql')}});
try {
  for (const {name, source, format, rows, issue, conditional, rejected, resultName = 'main', registration} of cases) {
    if (rejected) {
      const checkReason = checked => {
        assert.equal(checked?.report?.verdict, 'invalid');
        const revision = checked.report.inputs.find(input => input.document_id === 'source')?.revision;
        assert(revision);
        assert.deepEqual(checked.report.reasons, [{...rejected.reason, location: {...rejected.reason.location, revision}}]);
      };
      checkReason(await client.check(source, {kind: 'text', format, scope: 'bound_input'}));
      const submissionRef = client.newSubmission();
      await assert.rejects(client.run(source, {format, submissionRef}), error => {
        assert.equal(error.code, 'SubmissionNotAccepted');
        assert.equal(error.outcome.kind, 'not_accepted');
        assert.deepEqual(error.outcome.submissionRef, submissionRef);
        assert.deepEqual(error.outcome.problem, rejected.problem);
        checkReason(getSubmissionCheckObservation(error));
        return true;
      });
      const saved = await client.lookupSubmission(submissionRef);
      assert.equal(saved.kind, 'not_accepted');
      assert.deepEqual(saved.problem, rejected.problem);
      console.log(JSON.stringify({name, problem: saved.problem}));
      continue;
    }
    if (issue) {
      const checked = await client.check(source, {kind: 'text', format, scope: 'bound_input'});
      assert.equal(checked.report?.verdict, 'invalid');
      assert.deepEqual(checked.report.reasons.map(reason => [reason.code, reason.facts?.issue]),
        [['query_expression_invalid', issue]]);
      console.log(JSON.stringify({name, issue}));
      continue;
    }
    if (conditional) {
      const checked = await client.check(source, {kind: 'text', format, scope: 'bound_input'});
      assert.equal(checked.report?.verdict, 'verified');
    }
    const run = await client.run(source, {format, requestId: 'sum-sdk-' + name});
    const state = await run.wait({until: 'terminal'});
    if (rows === null) {
      assert.equal(state.status, 'failed');
      assert.equal(state.result_available, false);
      assert.equal(state.terminal_error?.code, 'ACTQL_E_INT64_SUM_OUT_OF_RANGE');
    } else {
      assert.equal(state.status, 'succeeded');
      const result = run.result(resultName);
      if (!conditional) {
        const description = await result.describe();
        assert.deepEqual(description.columns.find(column => column.name === 'total')?.contract,
          {type: 'int64', nullable: true});
      }
      assert.deepEqual(await result.all(), rows);
      if (registration) {
        const plan = await run.explain();
        assert(plan.execution_attempts?.some(({candidates}) =>
          candidates.some(candidate => candidate.registration === registration && candidate.state === 'selected')));
      }
    }
    console.log(JSON.stringify({name, runId: state.run_id, status: state.status, rows, terminal: state.terminal_error}));
  }
} finally {await client.close();}
`;

function assertNativeSigned64SumRefusal(state: RunState, submittedPid: number,
  coldStatus: () => {pid: number; stdout: string}) {
  assert.equal(state.status, 'failed');
  assert.equal(state.result_available, false);
  assert.equal(state.terminal_error?.code, 'ACTQL_E_INT64_SUM_OUT_OF_RANGE');
  assert.equal(state.control?.physical_stop, 'confirmed');
  const cold = coldStatus();
  assert.notEqual(cold.pid, submittedPid);
  const observed: RunState = JSON.parse(cold.stdout);
  assert.equal(observed.run_id, state.run_id);
  assert.equal(observed.revision, state.revision);
  assert.equal(observed.status, state.status);
  assert.equal(observed.result_available, state.result_available);
  assert.equal(observed.control?.physical_stop, state.control?.physical_stop);
  assert.deepEqual(observed.terminal_error, state.terminal_error);
}

async function checkInstalledSigned64Sum() {
  const label = 'installed-signed64-sum';
  const directory = join(scratch.path, label);
  const runtime = await nativeLocalAdoptionRuntimeForTest(platformPackage);
  const env = {...process.env, HOME: join(scratch.path, label + '-home'), ACTQL_NATIVE_LOCAL_RUNTIME: runtime};
  child([cli, 'init', '--template', 'source-free', directory], scratch.path, env, label + '-init');
  const native = (name: string, args: string[], expected = 0) => child([cli, ...args], directory,
    env, label + '-' + name, expected);
  const inputs = ['9223372036854775807', '9007199254740993', '-9007199254740993', null];
  const wireArray = (values: readonly (string | null)[]) => 'ARRAY<INT64>[' + values
    .map(value => value === null ? 'NULL' : "CAST('" + value + "' AS INT64)").join(',') + ']';
  const relation = 'UNNEST(' + wireArray(inputs) + ') AS n';
  const main = {version: 'actql/0.1', id: 'signed64-sum', stages: [{id: 'main', inputs: {},
    steps: [{values: {schema: {n: {type: 'int64', nullable: true}}, rows: inputs.map(n => ({n}))}, as: 'input'},
      {group: {by: [], aggregates: {total: {fn: 'sum', field: 'n'}}}, as: 'sum'}],
    results: {rows: {from: 'sum', fields: ['total']}}}],
  results: {main: {from: {stage: 'main', result: 'rows'}}}};
  const exact = [{total: '9223372036854775807'}];
  const formatSql = 'sql' as const;
  const cases = [
    {name: 'sql', source: 'SELECT SUM(n) AS total FROM ' + relation, format: formatSql, rows: exact},
    {name: 'pipe', source: 'FROM ' + relation + ' |> AGGREGATE SUM(n) AS total',
      format: 'aql-text' as const, rows: exact},
    {name: 'program', source: JSON.stringify(main), format: 'json' as const, rows: exact},
    {name: 'group', format: formatSql, rows: [{k: 'min', total: '-9223372036854775808'},
      {k: 'negative', total: '-9007199254740993'}, {k: 'null', total: null},
      {k: 'positive', total: '9007199254740993'}],
      source: "WITH r AS (SELECT 'min' AS k, CAST('-9223372036854775808' AS INT64) AS n" +
        " UNION ALL SELECT 'min', CAST(0 AS INT64)" +
        " UNION ALL SELECT 'negative', CAST('-9007199254740993' AS INT64)" +
        " UNION ALL SELECT 'null', CAST(NULL AS INT64)" +
        " UNION ALL SELECT 'positive', CAST('9007199254740993' AS INT64))" +
        ' SELECT k, SUM(n) AS total FROM r GROUP BY k ORDER BY k'},
    {name: 'window', format: formatSql, rows: inputs.map((_, p) => ({p, total: exact[0].total})),
      source: 'SELECT p, SUM(n) OVER (ORDER BY p ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING) AS total FROM ' +
        relation + ' WITH OFFSET AS p ORDER BY p'},
    {name: 'empty', format: formatSql, rows: [{total: null}],
      source: 'SELECT SUM(n) AS total FROM UNNEST(ARRAY<INT64>[]) AS n'},
    {name: 'overflow', format: formatSql, rows: null, source: 'SELECT SUM(n) AS total FROM UNNEST(' +
      wireArray(['9223372036854775807', '1']) + ') AS n'},
    {name: 'underflow', format: formatSql, rows: null, source: 'SELECT SUM(n) AS total FROM UNNEST(' +
      wireArray(['-9223372036854775808', '-1']) + ') AS n'},
    ...[
      ['avg', 'AVG(n)', 'avg_int64_unsupported'],
      ['number-cast', 'SUM(CAST(n AS NUMBER))', 'int64_to_number_unsupported'],
      ['decimal-cast', 'SUM(CAST(n AS DECIMAL(20,0)))', 'int64_to_decimal_unsupported'],
    ].map(([name, expression, issue]) => ({
      name, format: formatSql, source: 'SELECT ' + expression + ' AS total FROM ' + relation, issue,
    })),
  ];
  const conditional = [true, false].flatMap(group => [0, 1, 2].map(count => {
    const values = [4, -3].slice(0, count);
    const totals = {pos: count ? 4 : 0, neg: count === 2 ? -3 : 0};
    return {name: 'conditional-' + (group ? 'group-' : 'all-') + count, conditional: true, format: formatSql,
      source: 'WITH t AS (SELECT 1 AS k, n FROM UNNEST(ARRAY<NUMBER>[' + values.join(',') + ']) AS n) SELECT ' +
        (group ? 'k, ' : '') + 'COALESCE(SUM(CASE WHEN n > 0 THEN n ELSE 0 END), 0) AS pos, ' +
        'COALESCE(SUM(CASE WHEN n < 0 THEN n ELSE 0 END), 0) AS neg FROM t' + (group ? ' GROUP BY k' : ''),
      rows: group && !count ? [] : [group ? {k: 1, ...totals} : totals]};
  }));
  const prefix = 'WITH t AS (SELECT 1 AS n) SELECT a.n FROM t AS a WHERE EXISTS (SELECT 1 FROM t AS b WHERE b.n = ';
  const offset = Buffer.byteLength(prefix);
  const exists = {name: 'exists-constant', format: formatSql, source: prefix + 'a.n)', rejected: {
    reason: {code: 'query_syntax_invalid', location: {kind: 'text', document_id: 'source', precision: 'exact',
      start_byte: offset, end_byte: offset}},
    problem: {code: 'ClientProgramInvalidInput', classification: 'invalid_input'},
  }};
  for (const scenario of [...cases, ...conditional, exists]) {
    const path = scenario.name + (scenario.format === 'json' ? '.json' : '.sql');
    await writeFile(join(directory, path), scenario.source, {flag: 'wx'});
    if ('rejected' in scenario) {
      const checked = JSON.parse(native(scenario.name + '-check', ['check', path, '--format', 'sql', '--json'], 1).stdout);
      assert.equal(checked.report.verdict, 'invalid');
      const revision = checked.report.inputs.find((input: {document_id: string}) => input.document_id === 'source')?.revision;
      assert(revision);
      assert.deepEqual(checked.report.reasons, [{...scenario.rejected.reason,
        location: {...scenario.rejected.reason.location, revision}}]);
      const original = native(scenario.name + '-ref', ['new-submission', '--request-id', scenario.name]);
      const file = scenario.name + '-ref.json';
      await writeFile(join(directory, file), original.stdout, {flag: 'wx'});
      const selector = ['--submission-ref-file', file];
      const refused = native(scenario.name, ['run', path, '--format', 'sql', '--json', ...selector,
        '--operation-attempt-id', scenario.name], 1);
      assert.equal(refused.stdout, '');
      assert.deepEqual(JSON.parse(refused.stderr), {code: scenario.rejected.problem.code,
        message: 'The original input could not be prepared.'});
      const lookup = native(scenario.name + '-cold', ['lookup-submission', ...selector]);
      assert.notEqual(lookup.pid, refused.pid);
      const saved = JSON.parse(lookup.stdout);
      assert.deepEqual(saved.submissionRef, JSON.parse(original.stdout));
      assert.equal(saved.kind, 'local_submission_lookup');
      assert.equal(saved.history, 'retained');
      assert.equal(saved.phase, 'not_accepted');
      assert.deepEqual(saved.problem, scenario.rejected.problem);
      assert.equal(saved.ref, undefined);
      continue;
    }
    if ('conditional' in scenario) {
      const checked = JSON.parse(native(scenario.name + '-check', ['check', path, '--format', 'sql', '--json']).stdout);
      assert.equal(checked.report.verdict, 'verified');
    }
    if ('issue' in scenario) {
      const checked = JSON.parse(native(scenario.name, ['check', path, '--format', scenario.format, '--json'], 1).stdout);
      assert.equal(checked.report.verdict, 'invalid');
      assert.deepEqual(checked.report.reasons.map((reason: {code: string; facts?: {issue?: string}}) =>
        [reason.code, reason.facts?.issue]), [['query_expression_invalid', scenario.issue]]);
    } else {
      const destination = scenario.name + '-result.json';
      const deliveryArgs = scenario.rows !== null ? [] : scenario.name === 'overflow'
        ? ['--output', destination]
        : ['--deliver', 'main=json:' + destination];
      const submitted = native(scenario.name, ['run', path, '--format', scenario.format, '--json', ...deliveryArgs],
        scenario.rows === null ? 1 : 0);
      const state: RunState = JSON.parse(submitted.stdout);
      if (scenario.rows === null) {
        assertNativeSigned64SumRefusal(state, submitted.pid,
          () => native(scenario.name + '-cold', ['status', state.run_id, '--json']));
        await assert.rejects(stat(join(directory, destination)), {code: 'ENOENT'});
      } else {
        assert.equal(state.status, 'succeeded');
        assert.deepEqual(JSON.parse(native(scenario.name + '-result', ['result', state.run_id,
          '--result', 'main', '--format', 'json']).stdout), scenario.rows);
      }
    }
  }
  for (const [group, selected] of [['values', cases.slice(0, 3)],
    ['group-window-empty', cases.slice(3, 6)], ['overflow', cases.slice(6, 8)], ['checks', cases.slice(8)],
    ['conditional-group', conditional.slice(0, 3)], ['conditional-all', conditional.slice(3)],
    ['exists', [exists]]] as const) {
    const sdkCases = join(directory, group + '-sdk-cases.json');
    await writeFile(sdkCases, JSON.stringify(selected), {flag: 'wx'});
    const sdk = child(['--input-type=module', '-e', signed64SumConsumer, directory, sdkCases], consumer,
      env, label + '-sdk-' + group);
    assert.equal(sdk.stdout.trimEnd().split('\n').length, selected.length);
    console.log(sdk.stdout.trimEnd());
  }
  await checkInstalledSigned64SumDuckDB();
}

async function checkInstalledSigned64SumDuckDB() {
  const exact = ['9223372036854775807', '9007199254740993', '-9007199254740993'];
  for (const [name, operands, rows] of [
    ['exact', exact, [{total: exact[0]}]],
    ['overflow', [exact[0], '1'], null],
  ] as const) {
    const label = 'installed-signed64-sum-duckdb-' + name;
    const {root, sourceDirectory, sourceFiles, program, runtime} =
      await fixture(label, {fileSource: 'joined', preferNativeCompute: true});
    const input = nativeJoinedFileInput();
    const [datasets] = Object.values(input.payload);
    assert(datasets);
    datasets.accounts.rows = operands.map((_, position) => ({
      id: 'sum-' + position, notes: 'exact input',
    }));
    datasets.usage.rows = operands.map((active_users, position) => ({
      id: 'sum-' + position, active_users, trend: 'exact input',
    }));
    await writeFile(sourceFiles[0], canonicalText(input.payload));
    const source = JSON.stringify({version: 'actql/0.1', id: 'duckdb-signed64-sum', stages: [
      input.source,
      {id: 'sum', inputs: {input: {result: {stage: input.source.id, result: 'rows'}}},
        steps: [{from: 'input', group: {by: [], aggregates: {total: {fn: 'sum', field: 'active_users'}}},
          as: 'total'}],
        results: {rows: {from: 'total', fields: ['total']}}},
    ], results: {answer: {from: {stage: 'sum', result: 'rows'}}}});
    const caseFile = join(sourceDirectory, 'int64-sum-sdk.json');
    await writeFile(program, source);
    await writeFile(caseFile, JSON.stringify([{name: label, source, format: 'json', rows,
      resultName: 'answer', registration: 'duckdb'}]), {flag: 'wx'});
    const env = {...process.env, HOME: join(root, 'home'), PATH: '', ACTQL_NATIVE_LOCAL_RUNTIME: runtime.runtime};
    const native = (phase: string, args: string[], expected = 0) =>
      child([cli, '--mode', 'local', '--config-root', sourceDirectory, '--config-file', 'config.json', ...args],
        root, env, label + '-' + phase, expected);
    native('adopt', ['adopt', '--json']);
    const submitted = native('submit', ['run', '--program-file', basename(program), '--format', 'json',
      '--json'], rows === null ? 1 : 0);
    const state: RunState = JSON.parse(submitted.stdout);
    if (rows === null) {
      assertNativeSigned64SumRefusal(state, submitted.pid, () => native('cold', ['status', state.run_id, '--json']));
    } else {
      assert.equal(state.status, 'succeeded');
      assert.equal(state.control?.physical_stop, 'confirmed');
      const plan = JSON.parse(native('explain', ['explain', '--run', state.run_id, '--json']).stdout);
      assert(plan.execution_attempts.some((attempt: {candidates: {registration: string; state: string}[]}) =>
        attempt.candidates.some(candidate => candidate.registration === 'duckdb' && candidate.state === 'selected')));
      const output = native('result', ['result', state.run_id, '--result', 'answer', '--format', 'jsonl']);
      assert.deepEqual(output.stdout.trimEnd().split('\n').map(line => JSON.parse(line)), rows);
    }
    const sdk = child(['--input-type=module', '-e', signed64SumConsumer, root, caseFile, 'adopted'],
      consumer, env, label + '-sdk');
    console.log(sdk.stdout.trimEnd());
  }
}

async function checkInstalledSourceInterop() {
  const checks = await Promise.allSettled([
    checkDuckDBSources(), checkFileSources(), checkSourceAcquisitionRefusals(), checkInstalledSigned64Csv(), checkInstalledSigned64Sum(),
    checkCancelledSaveReplay(), checkControlledFileModelEffect(modelContext),
    checkHttpsSourceReplay(), checkLocalSourceRegistrationVisibility(), checkAdoptedSourceNamespace(),
    checkLocalProjectFileDiagnostic(), checkLocalProjectStoreStaging(), checkLocalProjectListingCapacity(),
    checkLocalProjectCsvExtent(), checkLargeProjectCsvSourceProgress(), checkProjectCsvRecovery(),
    checkInitialFragmentWorkRefusal(),
    checkInstalledLeftJoins(), checkProjectCsvBindings(), checkLocalFilePredicates(), checkProjectRequestLookup(), checkProjectFileCancelReadRace(),
    checkFirstLocalOpening(), checkRefusedInitialAdoption({platformPackage, artifact, cli, scratch: scratch.path}, child),
    checkHttpsFailedAcquisition(), checkHttpsInitialRefusalDisclosure(),
    checkHttpsFailedSecondSourceTable(), checkTerminalContent(), checkExpiredSubmissionEpoch(),
    checkDirectFileEffect('local'), checkDirectFileEffect('remote'),
    checkDirectFileEffect('local', 'sdk', 'permit'), checkDirectFileEffect('remote', 'sdk', 'permit'),
    checkDirectFileEffect('local', 'sdk', 'reject'), checkDirectFileEffect('remote', 'sdk', 'reject'),
    checkProjectCsvResponseDiagnostics(),
    checkDirectFileEffect('local', 'cli'), checkDirectFileEffect('local', 'crash'),
    checkDirectFileEffect('local', 'cli', undefined, fileCreateMockProject({fromSource: true})),
    checkDirectFileEffect('local', 'sdk', undefined, fileCreateMockProject({fromModel: true})),
    checkDirectFileEffect('local', 'source-failure'), checkDirectFileEffect('remote', 'source-failure'),
    checkDirectFileEffect('local', 'overlap'),
    checkDirectFileEffect('local', 'cancel-run'), checkDirectFileEffect('remote', 'cancel-request'),
    checkDirectFileEffect('local', 'cancel-prepared'), checkDirectFileEffect('remote', 'cancel-prepared'),
  ]);
  checks.push(...await Promise.allSettled([checkAdoptedDuckDbPhysicalIdentifiers({
    root: join(scratch.path, 'duckdb-physical-identifiers'), consumer,
    cli: join(platformPackage, 'bin/actql-native-client'),
  }).then(evidence => {report.push(evidence);})]));
  checks.push(...await Promise.allSettled([checkAdoptedDuckDbQueryRowBound({
    root: join(scratch.path, 'duckdb-query-row-bound'), consumer,
    cli: join(platformPackage, 'bin/actql-native-client'),
  }).then(evidence => {report.push(evidence);})]));
  checks.push(...await Promise.allSettled([checkAdoptedDuckDbOrder({
    root: join(scratch.path, 'duckdb-ordered-source'), consumer,
    cli: join(platformPackage, 'bin/actql-native-client'),
  }).then(evidence => {report.push(evidence);})]));
  checks.push(...await Promise.allSettled([checkJoinedModelClient('local'), checkJoinedModelClient('remote')]));
  checks.push(...await Promise.allSettled([checkJoinedModelClient('local', 'approval'), checkJoinedModelClient('remote', 'approval')]));
  checks.push(...await checkAdoptedDependentModelRecovery());
  checks.push(...await checkAdoptedDependentModelReplyLoss());
  checks.push(...await Promise.allSettled([
    checkProjectModelHttpParity(), checkProjectModelHttpParity('explain'),
    checkProjectModelApproval('without-large-file'),
    checkProjectCsvModelApproval(),
    checkProjectModelApproval('values-store'),
    ...valuesResultSelections.map(entry => checkProjectModelApproval(entry)),
    checkFilteredCsvModelApprovals(),
    checkProjectModelApproval('all', ['csv-model-egress', 'csv-store-model-egress', 'csv-model-policy-mismatch', 'csv-model-item-limit', 'csv-store-model-item-limit']),
  ]));
  if (selection === '--interop-with-installed-run-shapes') {
    checks.push(...await Promise.allSettled([checkModelUnitImportMatrix('with-installed-run-shapes')]));
  }
  checks.push(...await Promise.allSettled([checkHttpsModelResumeAuthority()]));
  checks.push(...await Promise.allSettled([checkHttpsModelResumeCompetition()]));
  checks.push(...await Promise.allSettled([
    checkDirectFileModelEffect(modelContext, 'local'), checkDirectFileModelEffect(modelContext, 'remote'),
    checkDirectFileModelEffect(modelContext, 'local', 'allow'),
    checkProjectFileModelApproval(modelContext, 'cli'),
    checkProjectFileModelApproval(modelContext, 'sdk'),
  ]));
  const failures = checks.flatMap(result => result.status === 'rejected' ? [result.reason] : []);
  const [duckdb, file] = checks;
  const comparison = {sourceSha,
    ...(duckdb.status === 'fulfilled' ? duckdb.value : {}),
    ...(file.status === 'fulfilled' ? file.value : {}),
  };
  report.push(comparison);
  console.log(JSON.stringify(comparison));
  if (failures.length > 0) throw new AggregateError(failures, 'Installed Local interoperability failed');
}

try {
  if (selection === '--lookup-before-source-review-sdk' || lookupBeforeSourceReviewCapacity) {
    assert(engineStoreDefaultsFile);
    const kind = lookupBeforeSourceReviewCapacity ? 'lookup-before-source-review-capacity' : 'lookup-before-source-review';
    await checkInstalledProjectFileStore({root: join(scratch.path, kind),
      consumer, cli, platformPackage, artifact, report}, {entry: 'sdk', kind, productStoreDefaults: engineStoreDefaultsFile});
  } else if (selection === '--lookup-two-source-reviews-https') {
    const root = join(scratch.path, 'lookup-two-source-reviews-https');
    await mkdir(root, {mode: 0o700});
    const https = issueProjectModelTestCertificate(root);
    const failures: unknown[] = [];
    for (const secondDecision of ['approved', 'rejected'] as const) {
      try {
        await checkInstalledProjectFileStore({root, consumer, cli, platformPackage, artifact, report},
          {entry: 'sdk', https, kind: 'lookup-two-source-reviews', secondDecision});
      } catch (cause) {
        failures.push(new Error(`Two Source reviews (HTTPS, second ${secondDecision})`, {cause}));
      }
    }
    if (failures.length > 0) throw new AggregateError(failures, 'HTTPS Source reviews failed');
  } else if (selection === '--lookup-two-source-reviews') {
    const failures: unknown[] = [];
    for (const entry of ['cli', 'sdk'] as const) {
      for (const secondDecision of ['approved', 'rejected'] as const) {
        try {
          await checkInstalledProjectFileStore({root: join(scratch.path, 'lookup-two-source-reviews'),
            consumer, cli, platformPackage, artifact, report}, {entry, kind: 'lookup-two-source-reviews', secondDecision});
        } catch (cause) {
          failures.push(new Error(`Two Source reviews (${entry}, second ${secondDecision})`, {cause}));
        }
      }
    }
    if (failures.length > 0) throw new AggregateError(failures, 'Two Source reviews failed');
  } else if (selection === '--project-source-diagnostics') {
    await checkProjectCsvResponseDiagnostics();
  } else if (selection === '--project-lookup-occurrence-authority') {
    const failures = [];
    for (const entry of ['cli', 'sdk'] as const)
      for (const lookup of ['declared', 'site'] as const)
        for (const denied of [false, true]) {
          try {
            await checkProjectModelApproval('all', [], undefined, undefined, {entry, lookup, denied});
          } catch (cause) {
            failures.push(new Error(`Lookup occurrence authority (${entry}, ${lookup}, denied=${denied})`, {cause}));
          }
        }
    if (failures.length) throw new AggregateError(failures, 'Lookup occurrence authority');
    const outcome = (entry: 'cli' | 'sdk', lookup: 'declared' | 'site') => {
      const match = report.filter(record => 'publicOutcome' in record && 'entry' in record &&
        record.entry === entry && 'lookup' in record && record.lookup === lookup);
      assert.equal(match.length, 1);
      return 'publicOutcome' in match[0] ? match[0].publicOutcome : assert.fail('Missing protected Lookup refusal');
    };
    for (const lookup of ['declared', 'site'] as const) {
      assert.deepEqual(outcome('cli', lookup), outcome('sdk', lookup));
    }
  } else if (selection === '--project-file-model-approval') {
    const failures: unknown[] = [];
    for (const entry of ['cli', 'sdk'] as const) {
      try {
        await checkProjectFileModelApproval(modelContext, entry);
      } catch (cause) {
        failures.push(new Error(`Installed Model approval followed by direct File Effect (${entry})`, {cause}));
      }
    }
    if (failures.length) throw new AggregateError(failures, 'Installed Model approval followed by direct File Effect');
  } else if (selection === '--ordered-file-model-effect') {
    await checkDirectFileModelEffect(modelContext, 'local', 'delegate', {ordered: true});
  } else if (selection === '--ordered-file-model-effect-cli') {
    await checkDirectFileModelEffect(modelContext, 'local', 'delegate', {ordered: true, entry: 'cli'});
  } else if (selection === '--file-effect-with-unused-model') {
    const failures: unknown[] = [];
    for (const entry of ['cli', 'sdk'] as const) {
      try {
        await checkDirectFileModelEffect(modelContext, 'local', 'delegate', {entry, withoutInfer: true});
      } catch (cause) {
        failures.push(new Error(`Installed File Effect with an unused Model (${entry})`, {cause}));
      }
    }
    if (failures.length) throw new AggregateError(failures, 'Installed File Effect with an unused Model');
  } else if (selection === '--ordered-file-model-reply-loss') {
    await checkOrderedFileModelReplyLoss(modelContext);
  } else if (selection === '--deal-review-result-refusal') {
    await checkDealReviewResultRefusal();
  } else if (selection === '--pure-project-mock-infer') {
    await checkPureProjectMockInfer();
  } else if (selection === '--controlled-file-model-effect') {
    await checkControlledFileModelEffect(modelContext);
  } else if (selection === '--read-only-effect') {
    const failures: unknown[] = [];
    for (const check of [() => checkReadOnlyMockEffect('mock'), () => checkReadOnlyMockEffect('adopted-mock'),
      () => checkProjectModelApproval('read-only-effect')]) {
      try { await check(); } catch (error) { failures.push(error); }
    }
    if (failures.length) throw new AggregateError(failures, 'Installed read-only Effect checks failed');
  } else if (selection === '--ordered-mock-model-effect') {
    await checkOrderedMockFileEffect(2);
  } else if (selection === '--ordered-mock-model-effect-three-stage') {
    await checkOrderedMockFileEffect(3);
  } else if (selection === '--adopted-source-namespace') {
    await checkAdoptedSourceNamespace();
  } else if (selection === '--duckdb-source-start-order') {
    await checkDuckDbSourceStartOrder();
  } else if (selection === '--static-source-explanation') {
    const failures: unknown[] = [];
    for (const check of [
      checkLocalSourceRegistrationVisibility,
      () => checkProjectModelHttpParity('explain'),
      checkHttpsSourceReplay,
      () => checkInstalledProjectQuery('csv-static-source-explanation',
        'SELECT o.id AS oid,p.id AS pid,p.amount FROM local.orders o ' +
        'LEFT JOIN local.payments p ON o.customer_id=p.customer_id AND o.region=p.region ORDER BY oid,pid',
        projectCsvJoinRows.map(({oid, pid, amount}) => ({oid, pid, amount})),
        {local: ['orders', 'payments']}, true),
    ]) {
      try { await check(); } catch (error) { failures.push(error); }
    }
    if (failures.length) throw new AggregateError(failures, 'Installed static Source explanations');
  } else if (selection === '--file-create-from-model') {
    await checkDirectFileEffect('local', 'sdk', undefined, fileCreateMockProject({fromModel: true}));
  } else if (selection === '--signed64-sum') {
    await checkInstalledSigned64Sum();
  } else if (selection === '--signed64-csv') {
    await checkInstalledSigned64Csv();
  } else if (selection === '--terminal-serialization-capacity') {
    await checkTerminalSerializationCapacity();
  } else if (selection === '--cli-pre-plan-refusal') {
    await checkCliPrePlanRefusal();
  } else if (selection === '--confirmed-submission-refusal-parity') {
    await checkConfirmedSubmissionRefusalParity();
  } else if (selection === '--effect-mapping-refusal') {
    const failures = [];
    for (const scenario of effectMappingRefusalCases) {
      for (const entry of ['cli', 'sdk'] as const) {
        try {
          await checkEffectMappingRefusal(entry, scenario);
        } catch (cause) {
          failures.push(new Error(`Effect Mapping refusal ${scenario.name} (${entry})`, {cause}));
        }
      }
    }
    if (failures.length) throw new AggregateError(failures, 'Effect Mapping refusal checks failed');
  } else if (selection === '--initial-fragment-work-refusal') {
    await checkInitialFragmentWorkRefusal();
  } else if (selection === '--project-file-listing-capacity') {
    await checkLocalProjectListingCapacity();
    await checkInstalledProjectFileStore({
      artifact, consumer, platformPackage, cli, report,
      root: join(scratch.path, 'project-file-listing-capacity-store'),
    }, {kind: 'single-listing', count: 256, entry: 'cli'});
  } else if (selection === '--serialized-csv-model-refusal') {
    await checkSerializedCsvModelRefusal();
  } else if (selection === '--empty-result-consumers') {
    const failures: Error[] = [];
    for (const entry of ['cli', 'sdk'] as const) {
      const cases = [
        ['INFER', () => checkProjectModelApproval('all', [], undefined,
          {entry, input: 'values', intermediates: 1, store: false, emptySeed: true})],
        ...([0, 1, 'ordered'] as const).map(rows => [
          rows === 'ordered' ? 'STORE (ordered Result)' : `STORE (${rows} rows)`,
          () => checkInstalledProjectFileStore({
            artifact, consumer, platformPackage, cli, report, root: join(scratch.path, 'prior-result-store'),
          }, {kind: 'ordinary', entry, authored: projectFileStorePriorResult(rows)}),
        ] as const),
      ] as const;
      for (const [operation, check] of cases) {
        try {
          await check();
        } catch (cause) {
          failures.push(new Error(`Prior Result to ${operation} (${entry})`, {cause}));
        }
      }
    }
    if (failures.length) throw new AggregateError(failures, 'Installed prior Result consumer checks failed');
  } else if (selection === '--project-file-store') {
    const root = join(scratch.path, 'project-file-store');
    const installed = {artifact, consumer, platformPackage, cli, report};
    const failures: unknown[] = [];
    const check = async (selected: InstalledProjectFileStoreCase, directory: string, label: string) => {
      try {
        await checkInstalledProjectFileStore({...installed, root: join(root, directory)}, selected);
      } catch (cause) {
        failures.push(new Error(`Project File STORE ${selected.entry} ${label}`, {cause}));
      }
    };
    const entries = ['cli', 'sdk'] as const;
    if (storeCase === 'claim-recovery' || storeCase === 'receipt-recovery') {
      const cut = storeCase === 'claim-recovery' ? 'claim' : 'receipts';
      for (const entry of entries) {
        const reconcilerEntries = cut === 'receipts' && entry === 'cli' ? ['cli'] as const : entries;
        for (const reconcile of reconcilerEntries) {
          const label = `${cut}-${entry}-to-${reconcile}`;
          await check({kind: 'recovery', entry, cut, reconcile}, label, label);
        }
      }
    } else if (storeCase === 'keyed-1' || storeCase === 'keyed-1-cli') {
      const authored = projectFileStoreKeyedSource();
      for (const entry of storeCase === 'keyed-1-cli' ? ['cli'] as const : entries) {
        await check({kind: 'ordinary', entry, authored}, 'keyed-1', 'keyed-1');
      }
    } else if (storeCase === 'cli-82' || storeCase === 'cli-101' || storeCase === 'sdk-101') {
      const count = storeCase === 'cli-82' ? 82 : 101;
      const entry = storeCase === 'sdk-101' ? 'sdk' : 'cli';
      await check({kind: 'single-listing', entry, count}, storeCase, storeCase);
    } else if (storeCase === 'listing-publication-capacity' || storeCase === 'sdk-listing-publication-capacity') {
      const entry = storeCase === 'sdk-listing-publication-capacity' ? 'sdk' : 'cli';
      for (const count of [82, 101] as const) {
        const name = `${entry}-${count}-publication-capacity`;
        await check({kind: 'single-listing', entry, count, publicationLimit: '64-kib'}, name, name);
      }
    }
    if (storeCase === undefined || storeCase === 'initial-refusal') {
      for (const entry of entries) {
        for (const boundary of ['rows', 'bytes'] as const) {
          await check({kind: 'initial-refusal', entry, boundary}, 'initial-' + boundary, boundary);
        }
      }
    }
    if (storeCase === 'review-resource-refusal') {
      const authored = projectFileStoreLargeCsv(generatedProjectCsvRows(6000, 520).body);
      const selectedEntries = reviewResourceRefusalEntry === undefined ? entries
        : [reviewResourceRefusalEntry] as const;
      for (const axis of ['execution', 'retention'] as const) {
        for (const entry of selectedEntries) {
          await check({kind: 'review-resource-refusal', entry, axis, authored}, 'review-' + axis, axis);
        }
      }
    }
    if (storeCase === undefined || storeCase === 'review-boundary') {
      for (const entry of entries) {
        for (const count of [135, 136] as const) {
          const label = `review-${count}`;
          await check({kind: 'review-boundary', entry, count}, label, label);
        }
      }
    }
    if (storeCase === undefined || storeCase === 'publication-capacity') {
      for (const entry of entries) {
        for (const boundary of ['exact', 'one-byte-over', 'claim-cut'] as const) {
          await check({kind: 'capacity', entry, boundary}, `${entry}-${boundary}`, boundary);
        }
      }
    }
    if (storeCase === undefined || storeCase === 'wide-environment') {
      const wide = projectFileStoreWideEnvironmentCases();
      const ordinary = storeCase === undefined ? [...projectFileStoreOrdinaryCases(), ...wide] : wide;
      for (const entry of entries) {
        for (const authored of ordinary) {
          await check({kind: 'ordinary', entry, authored}, 'ordinary', authored.name);
        }
      }
    }
    if (storeCase === undefined || storeCase === 'three-csv-serialize') {
      for (const entry of entries) {
        for (const authored of projectFileStoreThreeCsvCases()) {
          await check({kind: 'ordinary', entry, authored}, 'three-csv-serialize', authored.name);
        }
      }
    }
    if (storeCase === undefined || storeCase === 'shared-result-serialize') {
      for (const entry of entries) {
        for (const authored of projectFileStoreSharedResultCases()) {
          await check({kind: 'ordinary', entry, authored}, 'shared-result-serialize', authored.name);
        }
      }
    }
    const splitEntries = storeCase === 'split-51-50-cli' ? ['cli'] as const
      : storeCase === 'split-51-50-sdk' ? ['sdk'] as const
      : storeCase === undefined || storeCase === 'split-51-50' ? entries : [];
    for (const entry of splitEntries) {
      await check({kind: 'split-listing', entry, observeFirstFailure: storeCase === 'split-51-50-sdk'},
        'split-51-50', '51+50');
    }
    if (failures.length) throw new AggregateError(failures, 'Installed Project File STORE checks failed');
  } else if (selection === '--joined-https-model-lease') {
    await checkJoinedHttpsSecondLease(modelContext);
  } else if (selection === '--ordered-result-dependencies-sdk') {
    await checkOrderedResultDependencies('sdk');
  } else if (selection === '--saved-result-read-geometry') {
    const checks = await Promise.allSettled([checkSavedResultReadGeometry(), checkOrderedResultDependencies()]);
    const failures = checks.flatMap(result => result.status === 'rejected' ? [result.reason] : []);
    if (failures.length) throw new AggregateError(failures, 'Installed saved Result checks failed');
  } else if (selection === '--lookup-model-egress') {
    const cases = await Promise.allSettled([
      checkProjectModelApproval('all', ['lookup-model-egress', 'csv-model-egress', 'csv-store-model-egress',
        'csv-model-policy-mismatch', 'csv-model-item-limit', 'csv-store-model-item-limit']),
      checkFilteredCsvModelApprovals(),
    ]);
    const failures = cases.flatMap(result => result.status === 'rejected' ? [result.reason] : []);
    if (failures.length) throw new AggregateError(failures, 'Installed Model egress and filtered CSV recovery failed');
  } else if (selection === '--model-effect-writer-undeclared') {
    await checkProjectModelApproval('all', ['undeclared-effect-writer']);
  } else if (selection === '--values-model-store') {
    await checkProjectModelApproval('values-store');
  } else if (internalResult) {
    await checkProjectModelApproval('all', [], undefined, {
      entry: internalResult.transport === 'cli' ? 'cli' : 'sdk',
      input: 'csv', intermediates: internalResult.sameUnit ? 0 : 1, store: false,
      acceptance: {...internalResult, outcome: 'success', internalResult: true},
    });
  } else if (selectedSibling) {
    await checkSelectedSiblingModelApproval(selectedSibling.entry, selectedSibling.resource);
  } else if (sourceExpiresWhileSending) {
    await checkProjectModelApproval('all', [], undefined, {
      entry: 'sdk', input: 'csv', intermediates: 1, store: true,
      acceptance: {transport: 'local', rows: 1, outcome: 'success', internalResult: true,
        sourceAfterInfer: true, expireLaterSourceApproval: true},
    });
  } else if (laterRegisteredQueryAcceptance) {
    const failures = await checkLateRegisteredQueries();
    if (failures.length) throw new AggregateError(failures, 'Late registered Query approval and cold read');
  } else if (laterSourceAcceptance) {
    const failures: Error[] = [];
    for (const entry of ['cli', 'sdk'] as const) {
      for (const store of [false, true]) {
        for (const outcome of ['success', 'cancel', 'restart-after-settlement'] as const) {
          try {
            await checkProjectModelApproval('all', [], undefined, {
              entry, input: 'csv', intermediates: 1, store,
              acceptance: {transport: entry === 'cli' ? 'cli' : 'local', rows: outcome === 'restart-after-settlement' ? 2 : 100,
                outcome, internalResult: true, sourceAfterInfer: true},
            });
          } catch (cause) {
            failures.push(new Error(`Late Source ${entry}/${store ? 'store' : 'result'}/${outcome}`, {cause}));
          }
        }
        try {
          await checkProjectModelApproval('all', [], undefined, {
            entry, input: 'csv', intermediates: 1, store,
            acceptance: {transport: entry === 'cli' ? 'cli' : 'local', rows: 2,
              outcome: 'restart-after-settlement', internalResult: true, sourceAfterInfer: true,
              successorAfterSettlement: true},
          });
        } catch (cause) {
          failures.push(new Error(`Late Source ${entry}/${store ? 'store' : 'result'}/model-successor-after-settlement`, {cause}));
        }
      }
      for (const resource of ['events', 'labels'] as const) {
        try {
          await checkSelectedSiblingModelApproval(entry, resource);
        } catch (cause) {
          failures.push(new Error(`Selected Result Source ${entry}/${resource}`, {cause}));
        }
      }
    }
    for (const entry of ['cli', 'sdk'] as const) {
      try {
        await checkInstalledProjectFileStore({root: join(scratch.path, 'lookup-before-source-review'),
          consumer, cli, platformPackage, artifact, report}, {entry, kind: 'lookup-before-source-review',
          productStoreDefaults: engineStoreDefaultsFile!});
      } catch (cause) {
        failures.push(new Error(`Lookup before delegated Source ${entry}`, {cause}));
      }
    }
    try {
      await checkInstalledProjectFileStore({root: join(scratch.path, 'lookup-before-source-review-capacity'),
        consumer, cli, platformPackage, artifact, report}, {entry: 'sdk', kind: 'lookup-before-source-review-capacity',
        productStoreDefaults: engineStoreDefaultsFile!});
    } catch (cause) {
      failures.push(new Error('Lookup before delegated Source (Store object capacity)', {cause}));
    }
    failures.push(...await checkLateRegisteredQueries());
    if (failures.length) throw new AggregateError(failures, 'Late Source approval and cold read');
  } else if (selection === '--engine-public-acceptance') {
    await checkEnginePublicAcceptance(engineAcceptanceOutput);
  } else if (selection === '--cancelled-save-replay') {
    await checkCancelledSaveReplay();
  } else if (selection === '--model-send-cancellation') {
    const failures: Error[] = [];
    const entries = modelCancellationSdkOnly ? ['sdk'] as const : ['cli', 'sdk'] as const;
    for (const entry of entries) {
      for (const modelCancellation of ['approval', 'allow'] as const) {
        try {
          await checkProjectModelApproval('all', [], undefined, {
            entry, input: 'csv', intermediates: 0, store: false,
            acceptance: {transport: entry === 'cli' ? 'cli' : 'local', rows: 2, sameUnit: true,
              internalResult: true, outcome: 'reply-loss', modelCancellation},
          });
        } catch (cause) {
          failures.push(new Error(`Cancellation of entered Model POST (${entry}/${modelCancellation})`, {cause}));
        }
      }
    }
    if (failures.length) throw new AggregateError(failures, 'Installed cancellation of entered Model POST');
  } else if (repeatedSourceResultEntry) {
    await checkProjectModelApproval('all', [], undefined, {
      entry: repeatedSourceResultEntry, input: 'csv', intermediates: 1, store: false, repeatedSourceResult: true,
    });
  } else if (selection === '--model-unit-imports') {
    await checkModelUnitImportMatrix('standalone');
  } else if (selection === '--model-csv-publication-in-process') {
    const failures: Error[] = [];
    for (const inProcess of ['result-import', 'same-unit'] as const) {
      try {
        await checkProjectModelApproval('values-result-sdk', [], undefined,
          {entry: 'sdk', input: 'csv', intermediates: 0, store: false, inProcess});
      } catch (cause) {
        failures.push(new Error(`In-process CSV Model publication (${inProcess})`, {cause}));
      }
    }
    if (failures.length) throw new AggregateError(failures, 'In-process CSV Model publication');
  } else if (selection === '--values-model-result') {
    const cases = await Promise.allSettled(valuesResultSelections.map(entry => checkProjectModelApproval(entry)));
    const failures = cases.flatMap(result => result.status === 'rejected' ? [result.reason] : []);
    if (failures.length) throw new AggregateError(failures, 'Installed Model JSONL Result checks failed');
  } else if (largeModelApprovalEntry !== undefined) {
    await checkProjectModelApproval(largeModelApprovalEntry);
  } else if (selection === '--project-model-approval') {
    await checkProjectModelApproval('all');
  } else if (selection === '--model-http-check-parity') {
    await checkProjectModelHttpParity();
  } else if (selection === '--project-model-approval-csv') {
    await checkProjectCsvModelApproval();
  } else if (selection === '--project-model-source-retirement') {
    const failures: unknown[] = [];
    for (const outcome of ['expired', 'cancel', 'success'] as const) {
      try {
        await checkProjectModelApproval('all', [], undefined, {
          entry: 'sdk', input: 'csv', intermediates: 1, store: false,
          acceptance: {transport: 'local', rows: 1, outcome},
        });
      } catch (cause) {
        failures.push(new Error(`CSV Model Source retirement (${outcome})`, {cause}));
      }
    }
    if (failures.length) throw new AggregateError(failures, 'CSV Model Source retirement');
  } else if (selection === '--project-model-source-fan-in-sdk') {
    const failures: Error[] = [];
    const cases = modelSourceFanInCases.filter(({name}) =>
      (name === 'one-source-two-predecessor-models') === deferredModelSourceFanIn);
    for (const testCase of cases) {
      try {
        await checkModelSourceFanIn(testCase);
      } catch (cause) {
        report.push({case: testCase.name, sourceSha, status: 'failed'});
        failures.push(new Error(testCase.name, {cause}));
      }
    }
    if (failures.length) throw new AggregateError(failures, 'Model Source fan-in');
  } else if (selection === '--project-shared-lookup-model-approval' || selection === '--project-shared-lookup-model-imports' ||
    selection === '--project-shared-lookup-two-direct-inputs' || selection === '--project-shared-lookup-joined-listing') {
    const failures = [];
    const approvals = selection === '--project-shared-lookup-model-imports' ? sharedLookupImportApprovals
      : selection === '--project-shared-lookup-two-direct-inputs' ? sharedLookupTwoDirectApprovals
      : selection === '--project-shared-lookup-joined-listing' ? sharedLookupJoinedListingApprovals : sharedLookupApprovals;
    for (const {entry, selection: approval} of approvals) {
      if (sharedLookupSdkOnly && entry !== 'sdk') continue;
      try {
        await checkProjectModelApproval(approval);
      } catch (cause) {
        const label = selection === '--project-shared-lookup-model-approval' ? entry : approval;
        failures.push(new Error(`Shared Lookup approval (${label})`, {cause}));
      }
    }
    if (failures.length) throw new AggregateError(failures, 'Shared Lookup approval checks failed');
  } else if (selection === '--project-independent-lookup-models') {
    const failures = [];
    for (const {selection: approval} of independentLookupApprovals) {
      try {
        await checkProjectModelApproval(approval);
      } catch (cause) {
        failures.push(new Error(`Independent Lookup approval (${approval})`, {cause}));
      }
    }
    if (failures.length) throw new AggregateError(failures, 'Independent Lookup approval checks failed');
  } else if (selection === '--project-model-approval-csv-int64') {
    await checkProjectModelApproval('csv-int64');
  } else if (selection === '--project-csv-bindings') {
    await checkProjectCsvBindings();
  } else if (selection === '--project-csv-sets') {
    await checkProjectCsvSets();
  } else if (selection === '--project-bounded-sql-operators') {
    await checkProjectBoundedSqlOperators('full');
  } else if (selection === '--project-window-group-startup') {
    await checkProjectBoundedSqlOperators('window-group-startup');
  } else if (selection === '--project-check-environment') {
    await checkProjectCheckEnvironment();
  } else if (selection === '--project-listing-union-content') {
    const results = await Promise.allSettled([
      checkProjectListingUnionContent(),
      checkProjectListingUnionContent('versioned-files'),
    ]);
    const failures = results.flatMap(result => result.status === 'rejected' ? [result.reason] : []);
    if (failures.length) throw new AggregateError(failures, 'Installed Project listing Content checks failed');
  } else if (selection === '--project-listing-source-receipts') {
    await checkProjectListingUnionContent('source-receipts');
  } else if (selection === '--project-multiple-lookup-result-refusal') {
    await checkProjectMultipleLookupResultRefusal();
  } else if (selection === '--pure-lookup-consumers') {
    const cases = [
      ['Lookup INFER CLI', () => checkProjectModelApproval('lookup-result-cli')],
      ['Lookup INFER SDK', () => checkProjectModelApproval('lookup-result-sdk')],
      ['Lookup SERIALIZE CLI and SDK', () => checkProjectListingUnionContent('serialization')],
    ] as const;
    const results = await Promise.allSettled(cases.map(([, check]) => check()));
    const failures = results.flatMap((result, index) => result.status === 'rejected'
      ? [new Error(cases[index][0], {cause: result.reason})] : []);
    if (failures.length) throw new AggregateError(failures, 'Installed Lookup consumer checks failed');
  } else if (selection === '--pure-lookup-model-resume') {
    const cases = ['lookup-result-two-model-cli', 'lookup-result-two-model-sdk',
      'lookup-result-cancel-second-sdk'] as const;
    const results = await Promise.allSettled(cases.map(approval => checkProjectModelApproval(approval)));
    const failures = results.flatMap((result, index) => result.status === 'rejected'
      ? [new Error(cases[index], {cause: result.reason})] : []);
    if (failures.length) throw new AggregateError(failures, 'Saved Pure Lookup Model checks failed');
  } else if (selection === '--project-shared-lookup-model-settlement-cuts') {
    const start = report.length;
    const failures: Error[] = [];
    for (const cut of Object.keys(sharedLookupSettlementCuts) as SharedLookupSettlementCut[]) {
      for (const entry of ['cli', 'sdk'] as const) {
        const name = `lookup-result-settlement-${cut}-${entry}` as const;
        try {
          await checkProjectModelApproval(name);
        } catch (cause) {
          failures.push(new Error(name, {cause}));
        }
      }
    }
    assert.equal(report.length - start + failures.length, 6);
    if (failures.length) throw new AggregateError(failures, 'Installed shared Lookup settlement cuts failed');
    assert.equal(new Set(report.slice(start).map(result => (result as {programSha256: string}).programSha256)).size, 1);
  } else if (selection === '--local-file-predicates') {
    await checkLocalFilePredicates(true);
  } else if (selection === '--project-file-cancel-read-race') {
    await checkProjectFileCancelReadRace();
  } else if (selection === '--project-request-lookup') {
    await checkProjectRequestLookup();
  } else if (selection === '--adopted-dependent-model-recovery') {
    const cases = await checkAdoptedDependentModelRecovery();
    const failures = cases.flatMap(result => result.status === 'rejected' ? [result.reason] : []);
    if (failures.length > 0) throw new AggregateError(failures, 'Adopted dependent Model recovery checks failed');
  } else if (selection === '--adopted-dependent-model-reply-loss') {
    const cases = await checkAdoptedDependentModelReplyLoss();
    const failures = cases.flatMap(result => result.status === 'rejected' ? [result.reason] : []);
    if (failures.length > 0) throw new AggregateError(failures, 'Adopted dependent Model reply-loss checks failed');
  } else {
    await checkInstalledSourceInterop();
  }
  scratch.passed();
} finally {
  await writeFile(join(scratch.path, 'report.json'), JSON.stringify(report, null, 2) + '\n');
  console.log(join(scratch.path, 'report.json'));
}
