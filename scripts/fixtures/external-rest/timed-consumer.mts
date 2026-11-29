// Existing normal SDK/read/first-close/Saved protocol with timed input DATA.
// Product imports resolve only from the explicitly selected normal installation.
import assert from 'node:assert/strict';
import {readFile, writeFile, mkdir} from 'node:fs/promises';
import {join, resolve} from 'node:path';
import {createRequire} from 'node:module';
import {pathToFileURL} from 'node:url';
import {observeOwnScopedStateFds} from './conformance.mjs';
import {loadExternalRestModules} from './installed-modules.mjs';
import {resolveInstalledCompletionModules} from './timed-installed-context.fixture.mjs';
import {createTimedLogicalObservation, assertTimedLogicalObservation} from './logical-observation.fixture.mjs';
import {timedValuesProgram, timedSourceProgram, assertTimedRows, wallObservation,
  assertTimedValuesExplanation} from './timed-inputs.fixture.mjs';

import type {Client, DynamicRow, Execution, RunReference} from '@actql/sdk';
import type {NodeConnectionOptions} from '@actql/node';
import type {HostInstallation, InstalledConnectorTable} from '@actql/local-node';
import type {HostObservationConnection, createHostObservationConnection as observationFactory} from '@actql/local-node/observation';

type Configuration = {outputRoot: string; requestKind: 'values' | 'source'; consumerRoot: string;
  connectorId: string; connectorPackage: string; fixtureSecretPath: string; stateRoots: readonly string[];
  installation: Pick<HostInstallation, 'authorization' | 'directory' | 'sourceProfilePath' | 'sourceProfilePaths'>;
  executionProfile?: 'debug'; logicalObservation?: true};
type Status = Awaited<ReturnType<Execution['status']>>;
type ReadState = Status & {status: 'succeeded'; result_available: true; run_id: string};
type Explanation = Awaited<ReturnType<Execution['explain']>>;
type PriorRead = {reference: RunReference; rows: readonly DynamicRow[]; state: ReadState; explanation?: Explanation};
type Settlement = {value: Execution; failed?: never} | {failed: true; cause: unknown};
type Fixture = {
  withInstalledFamilyFirstClose: (client: Pick<Client, 'close'>, path: string, operate: () => Promise<void>) => Promise<unknown>;
  assertFamilyReadState: (state: Status, originalRunId?: string) => asserts state is ReadState;
  installedFamilyResultOnOriginal: (execution: Execution, ref: RunReference, name: string) => ReturnType<Execution['result']>;
};

// Exact shared recorded bytes, checked using the existing conformance inventory.
const recorded: Partial<Record<keyof Fixture, unknown>> = await import(
  new URL('./fixture-source/adapters/host-node/fixtures/installed-family-read.fixture.mjs', import.meta.url).href);
assert(typeof recorded.withInstalledFamilyFirstClose === 'function' &&
  typeof recorded.assertFamilyReadState === 'function' &&
  typeof recorded.installedFamilyResultOnOriginal === 'function');
const fixture = recorded as Fixture;
const {withInstalledFamilyFirstClose, installedFamilyResultOnOriginal} = fixture;
const assertFamilyReadState: Fixture['assertFamilyReadState'] = fixture.assertFamilyReadState;

const [configurationPath, phase] = process.argv.slice(2);
assert(configurationPath && (phase === 'read' || phase === 'saved'));
const configuration: Configuration = JSON.parse(await readFile(configurationPath, 'utf8'));
const requestKind = configuration.requestKind;
assert(['values', 'source'].includes(requestKind));
const outputRoot = resolve(configuration.outputRoot, phase);
await mkdir(outputRoot, {recursive: true});
const save = (name: string, value: unknown) => writeFile(join(outputRoot, name), JSON.stringify(value, null, 2) + '\n', {flag: 'wx'});
const scalarFailure = (failure: unknown) => {
  const cause = failure as {name?: unknown; message?: unknown; code?: unknown} | null | undefined;
  return {name: String(cause?.name ?? 'Error'), message: String(cause?.message ?? cause),
    ...(typeof cause?.code === 'string' ? {code: cause.code} : {})};
};
const initialReport = {requestKind, phase, counters: {installedResolutionAttempts: 0, publicStart: 0,
  publicStartSource: 0, publicAttach: 0, publicWait: 0, publicStatus: 0, publicResultAll: 0,
  publicClose: 0, publicExplain: 0, secretResolutions: 0}, firstCloseAcknowledged: false,
  compilerInvocations: {observable: false, value: null},
  internalModuleInitializationCount: {observable: false, value: null},
  generatedInstallationLoadBoundary: {required: requestKind === 'source', observed: false},
  performanceAcceptance: false};
const report: typeof initialReport & {
  generatedInstallationLoadBoundary: {loadedInstallationExports?: readonly string[]; initializationCount?: string};
  firstCloseFailure?: ReturnType<typeof scalarFailure>; primary?: ReturnType<typeof scalarFailure>;
  logicalObservationPersistenceFailure?: ReturnType<typeof scalarFailure>; physicalStop?: string;
  structuralExplanation?: ReturnType<typeof assertTimedValuesExplanation>;
  logicalObservation?: ReturnType<typeof assertTimedLogicalObservation>;
  fdAfterFirstClose?: ReturnType<typeof observeOwnScopedStateFds>; physicalObservationBoundary?: string;
  passed?: boolean;
} = initialReport;
let client: Client | undefined, primary: unknown, countedClose: Client['close'] | undefined;
let logicalObservation: ReturnType<typeof createTimedLogicalObservation<ReturnType<HostObservationConnection['status']>, HostObservationConnection>> | undefined;
let originalExplanation: Explanation | undefined, originalRef: RunReference | undefined, originalRunId: string | undefined;
try {
  if (Object.hasOwn(configuration, 'executionProfile')) {
    assert.equal(configuration.executionProfile, 'debug');
    assert.equal(requestKind, 'values');
  }
  if (Object.hasOwn(configuration, 'logicalObservation')) {
    assert.equal(configuration.logicalObservation, true);
    assert.equal(requestKind, 'values', 'LogicalMetadataSelectionIsSourceFreeOnly');
  }
  let connect: (options: NodeConnectionOptions) => Promise<Client>;
  let publicSdk: typeof import('@actql/sdk'), connectorTable: InstalledConnectorTable | undefined;
  let productModules: Awaited<ReturnType<typeof resolveInstalledCompletionModules>> |
    Awaited<ReturnType<typeof loadExternalRestModules>>['paths'];
  let loadedInstallationExports: readonly string[] | undefined;
  report.counters.installedResolutionAttempts++;
  if (requestKind === 'source') {
    const modules = await loadExternalRestModules({consumerRoot: resolve(configuration.consumerRoot),
      connectorPackage: configuration.connectorPackage});
    ({connect, publicSdk, connectorTable, paths: productModules, loadedInstallationExports} = modules);
    report.generatedInstallationLoadBoundary = {required: true, observed: true,
      loadedInstallationExports, initializationCount: 'UNOBSERVABLE'};
  } else {
    const modules = await resolveInstalledCompletionModules(resolve(configuration.consumerRoot),
      {observation: configuration.logicalObservation === true});
    publicSdk = createRequire(modules.node)('@actql/sdk');
    ({connect} = await import(pathToFileURL(modules.node).href) as Pick<typeof import('@actql/node'), 'connect'>);
    productModules = modules;
    if (modules.observation !== undefined) {
      const {createHostObservationConnection} = await import(pathToFileURL(modules.observation).href) as
        {createHostObservationConnection: typeof observationFactory};
      assert.equal(typeof createHostObservationConnection, 'function');
      logicalObservation = createTimedLogicalObservation(createHostObservationConnection);
    }
    assert(!Object.hasOwn(configuration.installation, 'sourceProfilePath'));
    assert(!Object.hasOwn(configuration.installation, 'sourceProfilePaths'));
  }
  // Capture the public getter from the SAME installed namespace once, before
  // the Host awaits and before the original submission pending is produced.
  const getSubmissionInput = publicSdk.getSubmissionInput;
  assert.equal(typeof getSubmissionInput, 'function');
  await save('installation-module.json', {productModules, loadedInstallationExports,
    generatedInstallationLoadBoundary: report.generatedInstallationLoadBoundary, HostOpened: false});
  const keys = requestKind === 'source'
    ? ['authorization', 'directory', 'sourceProfilePath', 'sourceProfilePaths']
    : ['authorization', 'directory'];
  assert(configuration.installation && Object.keys(configuration.installation).every(key => keys.includes(key)));
  let original: PriorRead | undefined;
  if (phase === 'saved') {
    const root = resolve(configuration.outputRoot, 'read');
    const outcome = JSON.parse(await readFile(join(root, 'outcome.json'), 'utf8'));
    assert(outcome.passed && outcome.publicCloseAcknowledged && outcome.scopedStateFd0);
    original = {reference: JSON.parse(await readFile(join(root, 'original-reference.json'), 'utf8')),
      rows: JSON.parse(await readFile(join(root, 'original-rows.json'), 'utf8')),
      state: JSON.parse(await readFile(join(root, 'original-state.json'), 'utf8'))};
    if (requestKind === 'values') original.explanation =
      JSON.parse(await readFile(join(root, 'original-explanation.json'), 'utf8'));
    assertFamilyReadState(original.state);
  }
  try {
    client = await connect({mode: 'local', owner: 'local', durability: 'durable', installation: {
      ...configuration.installation,
      ...(logicalObservation === undefined ? {} : {observation: logicalObservation.connection}),
      ...(requestKind === 'source' ? {connectorTable, async resolveSourceSecret() {
        report.counters.secretResolutions++;
        return readFile(configuration.fixtureSecretPath, 'utf8');
      }} : {}),
    }});
  } catch (cause) {
    await save('connect-failure.json', {clientReturned: false, publicCloseAttempted: false,
      publicCloseAcknowledged: false, primary: scalarFailure(cause),
      ownPhysicalObservation: observeOwnScopedStateFds(configuration.stateRoots)});
    throw cause;
  }
  const currentClient = client;
  const close = currentClient.close;
  countedClose = (...args: Parameters<Client['close']>) => {
    report.counters.publicClose++;
    const pending = Reflect.apply(close, currentClient, args) as ReturnType<Client['close']>;
    // Observe the real public return without replacing its Promise or issuing
    // another close. A rejected original close cannot manufacture an ACK.
    Promise.resolve(pending).then(() => {report.firstCloseAcknowledged = true;},
      cause => {report.firstCloseFailure = scalarFailure(cause);});
    return pending;
  };
  await withInstalledFamilyFirstClose({close: countedClose}, join(outputRoot, 'first-close.json'), async () => {
    const before = wallObservation();
    let execution: Execution;
    if (phase === 'read') {
      const program = requestKind === 'values' ? timedValuesProgram() : timedSourceProgram(configuration.connectorId);
      let pending;
      if (requestKind === 'values') {
        report.counters.publicStart++;
        pending = Object.hasOwn(configuration, 'executionProfile')
          ? currentClient.start(program, {executionProfile: configuration.executionProfile}) : currentClient.start(program);
      }
      else {report.counters.publicStartSource++; pending = currentClient.startSource(JSON.stringify(program), {format: 'json'});}
      const settled: Promise<Settlement> = Promise.resolve(pending).then(value => ({value}),
        cause => ({failed: true as const, cause}));
      let input: unknown;
      try {input = Reflect.apply(getSubmissionInput, publicSdk, [pending]);}
      catch (cause) {await save('original-submission-input.json', {available: false,
        projectionFailure: scalarFailure(cause)}); throw cause;}
      await save('original-submission-input.json', input === undefined ? {available: false} : {available: true, input});
      const outcome = await settled;
      if (outcome.failed) throw outcome.cause;
      assert.notEqual(input, undefined, 'OriginalTimedSubmissionInputUnavailable');
      execution = outcome.value;
      await save('original-reference.json', execution.ref);
      report.counters.publicWait++;
      const waited = await execution.wait();
      await save('original-wait.json', waited); assertFamilyReadState(waited);
    } else {
      report.counters.publicAttach++;
      assert(original);
      execution = await currentClient.attach(original.reference);
      assert.deepEqual(execution.ref, original.reference);
    }
    const result = installedFamilyResultOnOriginal(execution, execution.ref, 'rows');
    report.counters.publicResultAll++;
    // Preserve complete raw rows before metadata or any independent assertion.
    // In Saved this is the FIRST Result materialization before status/describe.
    const rows = await result.all();
    await save(phase === 'read' ? 'original-rows.json' : 'saved-rows.json', rows);
    const after = wallObservation();
    const observation = {before, after, ...assertTimedRows(rows,
      {requestKind, phase, before, after, originalRows: original?.rows})};
    await save('clock-observation.json', observation);
    report.counters.publicStatus++;
    const state = await execution.status();
    await save(phase === 'read' ? 'original-state.json' : 'saved-state.json', state);
    if (phase === 'saved') {assert(original); assertFamilyReadState(state, original.state.run_id);}
    else assertFamilyReadState(state);
    report.physicalStop = state.control?.physical_stop ?? 'UNOBSERVABLE';
    assert.equal(report.physicalStop, 'confirmed', 'ActualPublicPhysicalStopNotConfirmed');
    if (requestKind === 'values') {
      // This is a read of the SAME first admitted Run, after its full Result
      // and current status. No extra submission, compile or repair entrance.
      // Keep Saved's original first-all-before-status order unchanged above.
      report.counters.publicExplain++;
      const explanation = await execution.explain({maxWireBytes: 65536, maxNodes: 10000, maxDepth: 64});
      await save(phase === 'read' ? 'original-explanation.json' : 'saved-explanation.json', explanation);
      report.structuralExplanation = assertTimedValuesExplanation(explanation,
        execution.ref, original?.explanation);
      originalExplanation = explanation; originalRef = execution.ref; originalRunId = state.run_id;
    }
  });
  if (logicalObservation !== undefined) {
    // Read only after the SAME first close has drained/returned its actual
    // deliveries. No sleep, manual flush, callback ACK or second close.
    const snapshot = logicalObservation.snapshot();
    await save('logical-observation.json', snapshot);
    assert(originalExplanation && originalRef && originalRunId);
    assert(originalExplanation.explanation.state === 'projected');
    report.logicalObservation = assertTimedLogicalObservation(snapshot,
      originalExplanation as Parameters<typeof assertTimedLogicalObservation>[1], originalRef, originalRunId, phase);
  }
  assert.equal(report.counters.publicStart, phase === 'read' && requestKind === 'values' ? 1 : 0);
  assert.equal(report.counters.publicStartSource, phase === 'read' && requestKind === 'source' ? 1 : 0);
  assert.equal(report.counters.publicAttach, phase === 'saved' ? 1 : 0);
  assert.equal(report.counters.publicWait, phase === 'read' ? 1 : 0);
  assert.equal(report.counters.publicStatus, 1); assert.equal(report.counters.publicResultAll, 1);
  assert.equal(report.counters.publicExplain, requestKind === 'values' ? 1 : 0);
  assert.equal(report.counters.publicClose, 1);
  if (phase === 'saved' || requestKind === 'values') assert.equal(report.counters.secretResolutions, 0);
  report.passed = true;
} catch (cause) {
  primary = cause; report.passed = false; report.primary = scalarFailure(cause);
} finally {
  // Only setup failure before the shared helper's first attempt reaches this
  // branch. Never retry an attempted, failed or pending original close.
  if (client !== undefined && report.counters.publicClose === 0) {
    try {
      if (countedClose !== undefined) await countedClose();
      else {report.counters.publicClose++; await client.close(); report.firstCloseAcknowledged = true;}
    } catch (cause) {report.firstCloseFailure = scalarFailure(cause); primary ??= cause;}
  }
  report.physicalObservationBoundary = client === undefined
    ? 'After initialization/fixture failure, no public close ACK'
    : 'After the original first public close attempt; ACK recorded separately';
  report.fdAfterFirstClose = observeOwnScopedStateFds(configuration.stateRoots);
  if (logicalObservation !== undefined && report.logicalObservation === undefined) {
    try {await save('logical-observation-on-failure.json', logicalObservation.snapshot());}
    catch (cause) {
      report.logicalObservationPersistenceFailure = scalarFailure(cause);
      primary ??= cause;
    }
  }
  if (!primary && (!report.firstCloseAcknowledged || !report.fdAfterFirstClose.scopedStateFd0)) {
    primary = new Error('ActualOriginalCloseOrScopedPhysicalReleaseNotConfirmed');
    report.passed = false; report.primary = scalarFailure(primary);
  }
  await save('timed-consumer-report.json', report);
  await save('consumer-binding.json', {phase, requestKind,
    secretResolutions: report.counters.secretResolutions, counters: report.counters,
    generatedInstallationLoadBoundary: report.generatedInstallationLoadBoundary,
    compilerInvocations: report.compilerInvocations,
    internalModuleInitializationCount: report.internalModuleInitializationCount});
  await save('outcome.json', {passed: report.passed === true && primary === undefined,
    publicCloseAcknowledged: report.firstCloseAcknowledged,
    scopedStateFd0: report.fdAfterFirstClose.scopedStateFd0,
    ...(report.primary ? {primary: report.primary} : {})});
}
if (primary) throw primary;
