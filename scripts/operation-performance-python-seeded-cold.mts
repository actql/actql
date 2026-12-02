import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {dirname, isAbsolute, join} from 'node:path';
import {isDeepStrictEqual} from 'node:util';
import {assessPublicLatencySamples, digest, evidenceHash, integer, outcome,
  type PublicLatencySample} from './operation-performance-sample-summary.mjs';
import {bindPythonOrdinaryLatency, pythonReleaseLatencyLimits} from './python-release-latency-policy.mjs';
import operationCases from './fixtures/python-ordinary-operation-cases.json' with {type: 'json'};

const operationNames = ['cold-existing', 'cold-new-run'] as const;
const warmOperations = ['warm-select', 'warm-result', 'warm-status', 'warm-join', 'warm-union',
  'warm-decimal-sum', 'warm-parameters', 'warm-unicode'] as const;
type WarmOperation = typeof warmOperations[number];
export const pythonReleaseOperations = ['first-init', ...operationNames, ...warmOperations] as const;
const warmCount = 100;
type SeededOperation = typeof operationNames[number];
type RecordValue = Record<string, unknown>;
type SidecarReader = (name: string) => Promise<unknown>;
type RunRef = {namespaceId: string; authorityScopeCid: string; runDefinitionCid: string};

const sampleCount = 30;
const expectedRows = [{id: 1}];
const resultName = 'answer';
const sql = 'SELECT 1 AS id';
const cid = (value: unknown) => typeof value === 'string' && /^sha256:[a-f0-9]{64}$/u.test(value);

export function isSeededPythonColdOperation(value: unknown): value is SeededOperation {
  return operationNames.some(name => name === value);
}

function record(value: unknown, message: string): RecordValue {
  assert(value && typeof value === 'object' && !Array.isArray(value), message);
  return value as RecordValue;
}

function runRef(value: unknown): RunRef {
  const ref = record(value, 'Missing original public Run');
  assert.deepEqual(Object.keys(ref).sort(), ['authorityScopeCid', 'namespaceId', 'runDefinitionCid']);
  assert(ref.namespaceId === 'local' && cid(ref.authorityScopeCid) && cid(ref.runDefinitionCid), 'Invalid original local Run');
  return ref as RunRef;
}

function countClock(value: unknown): number {
  assert(integer(value), 'Missing original monotonic clock');
  return value;
}

function parentWait(child: RecordValue, command: RecordValue, exactProcessInterval = true) {
  assert(integer(child.pid) && child.pid !== 0 && child.pid === command.pid && command.code === 0,
    'Python child did not exit successfully under its recorded parent');
  const start = countClock(command.processStartedNs), end = countClock(command.processEndedNs);
  const parentStart = countClock(command.startedNs), parentEnd = countClock(command.endedNs);
  assert(parentStart <= start && start < end && end <= parentEnd && command.wallNs === parentEnd - parentStart,
    'Python process clock escaped the original wait');
  assert(integer(child.wallNs) && (exactProcessInterval ? child.wallNs === end - start : child.wallNs >= end - start),
    'Python public interval differs from its original process wait');
  assert.deepEqual([child.cpuUserUs, child.cpuSystemUs, child.cpuScope, child.peakRssBytes, child.rssScope],
    [command.cpuUserUs, command.cpuSystemUs, command.cpuScope, command.childReportedMaximumRssBytes, command.memoryScope],
    'Python child CPU or RSS differs from the original wait');
  return {start, end};
}

function phasesMatch(child: RecordValue, operation: SeededOperation | 'first-init', wait: {start: number; end: number}) {
  const timing = record(child.publicTiming, 'Missing public process timing');
  assert.equal(timing.kind, 'process-result-close', 'Missing Python Result and first close interval');
  const clocks = [wait.start, timing.startNs, timing.observedNs, timing.closeStartNs,
    timing.closeEndNs, timing.endNs, wait.end].map(countClock);
  assert(clocks.every((clock, index) => index === 0 || clock >= clocks[index - 1]!),
    'Public clocks escaped the actual child process or first close');
  const setup = operation === 'first-init' ? ['seed-result'] : operation === 'cold-new-run' ? ['new-result'] : ['attach-original','saved-result'];
  const phases = ['import','open', ...setup, 'close'].flatMap(phase => ['entered','returned'].map(event => ({phase,event})));
  assert(Array.isArray(child.phases) && child.phases.length === phases.length, 'Incomplete public phase receipt');
  const observed = child.phases.map((value, index) => {
    const phase = record(value, 'Invalid public phase record');
    assert.deepEqual({phase:phase.phase,event:phase.event}, phases[index], 'Public phase order changed');
    return countClock(phase.monotonicNs);
  });
  assert(observed.every((clock, index) => index === 0 || clock >= observed[index - 1]!),
    'Public phases moved out of chronological order');
  assert.equal(observed[0], timing.startNs, 'Public start differs from the import boundary');
  assert.equal(observed.at(-2), timing.closeStartNs, 'First close start differs from the phase record');
  assert.equal(observed.at(-1), timing.closeEndNs, 'First close return differs from the phase record');
  assert(observed.at(-4)! <= (timing.observedNs as number) && (timing.observedNs as number) <= observed.at(-3)!,
    'Result validation clock escaped the original Result operation');
}

export async function verifySeededPythonColdChild(value: unknown, label: string, operation: SeededOperation | 'first-init',
  readSidecar: SidecarReader, expectedState?: unknown, seed?: RunRef, mode: 'final' | 'diagnostic' = 'final') {
  const child = record(value, 'Missing original Python child');
  const command = record(child.command, 'Missing original Python wait receipt');
  const route = record(child.route, 'Missing original public route');
  const config = record(await readSidecar(label + '-config.json'), 'Missing original Python child configuration');
  const state = route.stateId;
  assert(typeof command.cwd === 'string' && isAbsolute(command.cwd) && state === join(command.cwd,'existing-state') &&
    (expectedState === undefined || state === expectedState), 'Unexpected original SQLite state directory');
  assert.deepEqual(route, {operation,fixture:sql,expected:expectedRows,resultName,stateId:state},
    'Changed authored Python cold operation or named Result');
  assert.equal(child.routeSha256, evidenceHash(route), 'Changed original public route digest');
  assert.equal(config.operation, operation);
  assert.equal(config.resultName, resultName);
  assert.equal(config.stateId, state);
  assert.equal(config.seededCold, true);
  assert.equal(config.mode, mode);
  assert.equal(config.count, 1);
  assert.deepEqual(config.originalRun, seed ?? null, 'Child config selected a foreign original Run');
  assert(typeof config.venv === 'string' && isAbsolute(config.venv) && command.executable === join(config.venv,'bin/python') &&
    typeof config.consumer === 'string' && isAbsolute(config.consumer), 'Different ordinary Python interpreter or install');
  assert(Array.isArray(command.args) && command.args.length === 5, 'Invalid original Python child argv');
  assert.deepEqual(command.args.slice(0,2), ['-I','-B']);
  assert(typeof command.args[2] === 'string' && command.args[2].endsWith('/scripts/benchmark-ordinary-processes.py') &&
    command.args[3] === '--sample' && command.args[4] === join(command.cwd,label + '-config.json') &&
    config.resultPath === join(command.cwd,label + '-child.json'),
  'Unbound original Python sample command');
  assert.deepEqual(command, await readSidecar(label + '.command.json'), 'Original parent wait bytes disagree with the report');
  const original = record(await readSidecar(label + '-child.json'), 'Missing original Python child receipt');
  for (const field of ['pid','route','routeSha256','publicTiming','phases','samples','originalRun','seedRun','actualSha256','cleanup','failure']) {
    assert.deepEqual(child[field], original[field], 'Child receipt differs at ' + field);
  }
  assert.equal(record(child.cleanup, 'Missing first close receipt').closed, true, 'First Python close did not succeed');
  assert(!child.failure && !record(child.cleanup, 'Missing first close receipt').failure, 'Python child retained a failure');
  phasesMatch(child, operation, parentWait(child,command));

  const ref = runRef(child.originalRun);
  assert(Array.isArray(child.samples), 'Missing named Result sample receipt');
  const actual = operation === 'cold-existing' ? record(child.samples[0], 'Missing Saved Result sample') : child;
  assert.equal(child.samples.length, operation === 'cold-existing' ? 1 : 0, 'Unexpected child Result population');
  assert.equal(actual.actualSha256, evidenceHash(expectedRows), 'Different independent typed Result');
  if (operation === 'cold-existing') {
    assert.deepEqual(ref, seed, 'Saved opened a different original Run');
    assert(actual.pid === child.pid && actual.iteration === 0 && actual.completed === true && actual.verified === true,
      'Saved Result did not complete under the original child');
  }
  if (operation === 'cold-new-run') {
    assert(seed && ref.authorityScopeCid === seed.authorityScopeCid, 'Cold query selected a foreign authority');
    assert.notEqual(ref.runDefinitionCid, seed.runDefinitionCid, 'Cold query reused the original Run');
    assert.deepEqual(child.seedRun, seed);
  }
  return {child, ref, state, executable:command.executable, consumer:config.consumer, actualSha256:actual.actualSha256};
}

function closedStoreIdentity(value: unknown, role: string) {
  const selected = record(value, 'Missing original closed ' + role + ' file identity');
  assert(typeof selected.device === 'string' && /^(0|[1-9][0-9]*)$/u.test(selected.device) &&
    typeof selected.inode === 'string' && /^[1-9][0-9]*$/u.test(selected.inode), 'Invalid original ' + role + ' file identity');
  assert.deepEqual(Object.keys(selected).sort(), ['device','inode'], 'Unexpected original ' + role + ' identity fields');
  return {device:selected.device,inode:selected.inode};
}

function inventory(value: unknown, refs: readonly RunRef[], perRun: number, expectedRows?: readonly (readonly unknown[])[]) {
  const evidence = record(value, 'Missing closed SQLite Run and delivery inventory');
  assert.equal(evidence.status, 'observed', 'Closed SQLite Run and delivery inventory was refused');
  const store = closedStoreIdentity(evidence.store, 'Journal');
  const publicationStore = closedStoreIdentity(evidence.publicationStore, 'Publication Store');
  assert(!isDeepStrictEqual(store, publicationStore), 'Journal and Publication Store reused one physical file');
  const adoption = record(evidence.journalAdoption, 'Missing original Journal adoption row');
  assert(adoption.key === 'namespace:21:client_local_adoption:adoption' && adoption.revision === '0' &&
    digest(adoption.sha256) && cid(adoption.configurationCustodyCid) && cid(adoption.intentCid),
  'Invalid original Journal adoption row');
  const {lineage, acknowledgements} = evidence;
  assert(Array.isArray(lineage) && Array.isArray(acknowledgements) && lineage.length === refs.length &&
    acknowledgements.length === refs.length, 'Closed SQLite Run or acknowledgement population differs');
  const unique = new Map(['attemptCid','recordCid','receiptCid','grantCid','egressAdmissionCid'].map(key => [key, new Set<unknown>()]));
  const rowKeys = new Set<unknown>();
  for (const [position,ref] of refs.entries()) {
    const rows = record(lineage[position], 'Missing original Run lineage');
    const ack = record(acknowledgements[position], 'Missing original delivery acknowledgement');
    assert.deepEqual(rows.reference, ref, 'Closed SQLite Run differs from the public reference');
    assert.deepEqual(ack.reference, ref, 'Closed delivery acknowledgement is for a different Run');
    if (expectedRows !== undefined) {
      const delivery = expectedRows[position]!.map(row => JSON.stringify(row) + '\n').join('');
      assert(ack.deliveredBytes === Buffer.byteLength(delivery) &&
        ack.deliveredSha256 === createHash('sha256').update(delivery).digest('hex'),
      'Closed terminal acknowledgement differs from the original typed Result');
    }
    for (const role of ['run','locator','submission']) {
      const physical = record(rows[role], 'Missing physical Run lineage row');
      assert(typeof physical.key === 'string' && typeof physical.generation === 'string' &&
        /^\d+$/u.test(physical.generation) && digest(physical.sha256) && !rowKeys.has(physical.key),
      'Invalid or reused Run, locator or submission row');
      rowKeys.add(physical.key);
    }
    const carrier = record(ack.carrier, 'Missing original durable Result carrier');
    assert(cid(carrier.manifestCid) && cid(carrier.artifactCid) && integer(carrier.physicalBytes) &&
      carrier.physicalBytes > 0 && digest(carrier.physicalSha256) && digest(carrier.sealedRecordSha256),
    'Invalid original durable Result carrier');
    assert(cid(ack.indexCid) && ack.indexCid === carrier.indexCid && cid(ack.publicationRequestCid) &&
      cid(carrier.bindingCid) && cid(carrier.materialCid) && cid(carrier.runReceiptCid) && cid(carrier.storeAuthorityCid) &&
      ack.bindingSha256 === evidenceHash([ref.namespaceId, carrier.storeAuthorityCid, publicationStore.device, publicationStore.inode]),
    'Original Run and Publication Store binding differs');
    const payload = closedStoreIdentity({device:carrier.device,inode:carrier.inode}, 'sealed carrier');
    const allocation = record(carrier.allocation, 'Missing original Publication carrier allocation and reservation');
    const directory = closedStoreIdentity({device:allocation.device,inode:allocation.inode}, 'carrier allocation');
    assert(!isDeepStrictEqual(directory, payload) && !isDeepStrictEqual(payload, publicationStore) &&
      typeof allocation.revision === 'string' && /^[1-9][0-9]*$/u.test(allocation.revision) && digest(allocation.bodySha256) &&
      allocation.reservedBytes === carrier.physicalBytes && allocation.reservedObjects === 1,
    'Original Publication carrier allocation or sealed reservation differs');
    assert(Array.isArray(ack.attempts) && ack.attempts.length === perRun, 'Closed terminal delivery count differs');
    for (const value of ack.attempts) {
      const attempt = record(value, 'Missing terminal delivery receipt');
      assert(cid(attempt.egressAdmissionCid) && digest(attempt.custodySha256) &&
        attempt.manifestCid === carrier.manifestCid && attempt.artifactCid === carrier.artifactCid,
      'Terminal delivery differs from the stored original Result');
      for (const [field,seen] of unique) {
        assert(cid(attempt[field]) && !seen.has(attempt[field]), 'Reused terminal delivery custody');
        seen.add(attempt[field]);
      }
    }
  }
  return {store,publicationStore,adoption,lineage,acknowledgements};
}

export async function assessPythonSeededColdEvidence(reportValue: unknown, operation: SeededOperation,
  cohortValue: unknown, readSidecar: SidecarReader) {
  return verifySeededColdPopulation(reportValue,operation,cohortValue,readSidecar);
}

export async function assessPythonSavedReopenEvidence(reportValue: unknown, cohortValue: unknown, readSidecar: SidecarReader,
  install: {interpreter: unknown; consumer: unknown}) {
  return verifySeededColdPopulation(reportValue,'cold-existing',cohortValue,readSidecar,install);
}

async function verifySeededColdPopulation(reportValue: unknown, operation: SeededOperation, cohortValue: unknown,
  readSidecar: SidecarReader, reopenInstall?: {interpreter: unknown; consumer: unknown}) {
  const missing: string[] = [], failures: string[] = [];
  try {
    const report = record(reportValue, 'Missing seeded Python process report');
    const cohort = record(cohortValue, 'Missing ordinary Python wheel cohort');
    assert(cohort.package_version === '0.0.3' && report.sourceSha === cohort.source_sha &&
      (cohort.platform === 'linux-x64' || cohort.platform === 'darwin-arm64'),
    'Foreign seeded Python report source, version or platform');
    const environment = record(report.environment, 'Missing original Python host platform');
    const platform = cohort.platform === 'linux-x64' ? ['linux','x86_64'] : ['darwin','arm64'];
    assert.deepEqual([environment.platform, environment.architecture], platform, 'Foreign platform in original Python process report');
    assert(digest(environment.pythonExecutableSha256) && report.environmentSha256 === evidenceHash(environment),
      'Foreign Python interpreter or environment digest');
    const selectedRuntime = {moduleSha256:cohort.module_sha256,imageSha256:cohort.image_sha256};
    assert(digest(selectedRuntime.moduleSha256) && digest(selectedRuntime.imageSha256), 'Missing selected Python module and image');
    const protocol = record(report.protocol, 'Missing selected Python process protocol');
    assert.deepEqual(report.runtime, selectedRuntime, 'Foreign selected Python module or image');
    assert.deepEqual(protocol.runtime, selectedRuntime, 'Foreign Python runtime protocol');
    assert(protocol.adapter === 'python' && protocol.operation === operation && protocol.fixture === sql &&
      protocol.resultName === resultName && report.historyProtocolSha256 === evidenceHash(protocol),
    'Foreign seeded Python operation protocol');
    assert(Array.isArray(report.latency) && report.latency.length === 1, 'Missing seeded Python latency series');
    const series = record(report.latency[0], 'Missing seeded Python latency series');
    assert.equal(series.operation, operation);
    const mode = reopenInstall ? 'diagnostic' : 'final';
    if (series.mode !== mode) return outcome([], [reopenInstall
      ? 'independent v0.0.3 Saved reopen observation' : 'final v0.0.3 seeded Python process observations']);
    assert.equal(protocol.closedStoreFormat, 'actql-paired-closed-sqlite/0.1',
      'Missing formal closed Journal and Publication Store protocol');
    const children = report.observations, samples = series.samples;
    assert(Array.isArray(children) && Array.isArray(samples), 'Missing original seeded Python child population');
    if (reopenInstall) assert(samples.length === 1, 'Saved reopen requires one independent process observation');
    else if (samples.length < sampleCount) missing.push('30 seeded Python latency samples');
    if (report.firstFailure || samples.some(sample => sample?.verified !== true || sample?.completed !== true)) {
      return outcome(['Seeded Python collection retained a public failure'], missing);
    }
    assert(report.executionPath === 'python-sdk' && report.installedPayloadsUnchanged === true &&
      record(report.cleanup, 'Missing Python cleanup evidence').closed === true && series.profiled === false,
    'Missing ordinary installed Python custody, cleanup or uninstrumented collection');
    assert.equal(children.length, samples.length, 'Python child population differs from the samples');
    if (!samples.length) return outcome([], missing);

    const original = await verifySeededPythonColdChild(report.seed,'seed','first-init',readSidecar,undefined,undefined,mode);
    if (reopenInstall) assert(original.executable === reopenInstall.interpreter && original.consumer === reopenInstall.consumer &&
      (original.state as string).endsWith('/diagnostic-reopen/existing-state') && series.load === 'isolated' &&
      series.stoppedEarly === false && !report.packageFailure, 'Saved reopen used a foreign route or ordinary installation');
    const pids = new Set([original.child.pid]);
    const refs = [original.ref];
    for (const [index,value] of samples.entries()) {
      const sample = record(value, 'Invalid seeded Python latency sample');
      assert.equal(sample.iteration, index, 'Seeded Python sample order changed');
      assert.equal(sample.stateId, original.state);
      const observed = await verifySeededPythonColdChild(children[index],String(index),operation,readSidecar,original.state,original.ref,mode);
      assert(observed.executable === original.executable && observed.consumer === original.consumer,
        'Child used a different ordinary interpreter or install than the seed');
      assert(!pids.has(observed.child.pid), 'Seed or sample reused a Python child PID');
      pids.add(observed.child.pid);
      for (const field of ['pid','wallNs','cpuUserUs','cpuSystemUs','cpuScope','peakRssBytes','rssScope','publicTiming']) {
        assert(isDeepStrictEqual(sample[field], observed.child[field]), 'Sample differs from its waited child at ' + field);
      }
      assert.equal(sample.actualSha256, observed.actualSha256, 'Sample changed its original typed Result digest');
      assert.deepEqual(sample.originalRun, observed.ref, 'Sample changed its original Run reference');
      if (reopenInstall) {
        const seedWait = record(original.child.command,'Missing original Saved seed wait');
        const reopenWait = record(observed.child.command,'Missing original Saved reopen wait');
        assert(countClock(seedWait.endedNs) <= countClock(reopenWait.startedNs),
          'Saved reopened before the original seed process exited');
        const reopen = record(report.reopen,'Missing closed original Saved reopen diagnostic');
        assert.deepEqual(reopen,{...selectedRuntime,boundary:{
          case:'reopen-cache-miss',sameRun:true,newRuns:0,seedPid:original.child.pid,reopenedPid:observed.child.pid,
          seedClosed:true,reopenedClosed:true,originalRun:original.ref,reopenedRun:observed.ref,
        }},'Saved reopen does not match its original closed processes');
      }
      if (operation === 'cold-new-run') refs.push(observed.ref);
    }
    assert.equal(new Set(refs.map(ref => ref.runDefinitionCid)).size, refs.length, 'Cold query Run was reused');
    const seedKey = operation === 'cold-new-run' ? 'coldNewRunSeed' : 'coldExistingSeed';
    const finalKey = operation === 'cold-new-run' ? 'coldNewRunInventory' : 'coldExistingInventory';
    const seed = inventory(report[seedKey],[original.ref],1,reopenInstall ? [expectedRows] : undefined);
    const final = inventory(report[finalKey],refs,operation === 'cold-existing' ? samples.length + 1 : 1,
      reopenInstall ? [expectedRows] : undefined);
    assert.deepEqual(final.store, seed.store, 'Cold population changed its original SQLite Journal');
    assert.deepEqual(final.publicationStore, seed.publicationStore, 'Cold population changed its original Publication Store');
    assert.deepEqual(final.adoption, seed.adoption, 'Cold population changed its original Journal adoption');
    assert.deepEqual(final.lineage[0], seed.lineage[0], 'Cold population changed the seed Run, locator or submission');
    assert.deepEqual(final.acknowledgements[0].carrier, seed.acknowledgements[0].carrier, 'Cold population changed the seed carrier');
    assert(final.acknowledgements[0].attempts.some((item: unknown) =>
      isDeepStrictEqual(item, seed.acknowledgements[0].attempts[0])), 'Cold population lost the seed terminal ACK');
  } catch (error) {
    failures.push(error instanceof Error ? error.message : String(error));
  }
  return outcome(failures, missing);
}

function requireOriginalSampleCommand(command: RecordValue, cwd: string, label: string) {
  assert(Array.isArray(command.args) && command.args.length === 5 &&
    command.args[0] === '-I' && command.args[1] === '-B' &&
    typeof command.args[2] === 'string' && command.args[2].endsWith('/scripts/benchmark-ordinary-processes.py') &&
    command.args[3] === '--sample' && command.args[4] === join(cwd,label + '-config.json'),
  'Foreign original Python sample command');
}

function verifyOriginalUnseededChild(observation: RecordValue, child: RecordValue) {
  for (const field of ['pid','originalRun','publicTiming','actualSha256','cleanup','samples','failure','stoppedEarly','seedStatusRevision']) {
    assert.deepEqual(observation[field], child[field], 'Python child receipt differs at ' + field);
  }
  const cleanup = record(child.cleanup, 'Missing original Python first close');
  assert(cleanup.closed === true && !cleanup.failure && !child.failure, 'Original Python child or first close failed');
}

function processResultClocks(child: RecordValue, wait: {start: number; end: number}) {
  const timing = record(child.publicTiming, 'Missing original Result and first-close clocks');
  const clocks = [wait.start, timing.startNs, timing.observedNs, timing.closeStartNs,
    timing.closeEndNs, timing.endNs, wait.end].map(countClock);
  assert(timing.kind === 'process-result-close' &&
    clocks.every((clock, i) => i === 0 || clock >= clocks[i - 1]!),
  'Python child clocks escaped the original process wait or first close');
  return timing;
}

async function verifyFirstInitProcesses(report: RecordValue, readSidecar: SidecarReader) {
  const operation = 'first-init';
  const protocol = record(report.protocol, 'Missing Python initialization protocol');
  assert(protocol.fixture === sql && protocol.processClock === 'Immediately before process spawn through actual wait4 exit',
    'Foreign Python initialization fixture or process clock');
  const [series] = report.latency as RecordValue[];
  const expectedSha256 = evidenceHash(expectedRows);
  const fixtureSha256 = createHash('sha256').update(sql + '\n' + JSON.stringify(expectedRows) + '\n').digest('hex');
  assert(series && series.fixtureSha256 === fixtureSha256 && Array.isArray(series.samples) &&
    series.samples.length >= sampleCount && Array.isArray(report.observations) &&
    report.observations.length === series.samples.length && report.installedPayloadsUnchanged === true &&
    !report.firstFailure && record(report.cleanup, 'Missing Python initialization cleanup').closed === true,
  'Missing original Python initialization population');
  const pids = new Set<number>();
  for (const [index, entry] of report.observations.entries()) {
    const observation = record(entry, 'Missing original Python initialization observation');
    const sample = record(series.samples[index], 'Missing original Python initialization sample');
    const label = String(index);
    const command = record(await readSidecar(label + '.command.json'), 'Missing original Python initialization wait');
    const child = record(await readSidecar(label + '-child.json'), 'Missing original Python initialization child');
    const config = record(await readSidecar(label + '-config.json'), 'Missing original Python initialization configuration');
    assert.deepEqual(observation.command, command, 'Python initialization report differs from its original wait');
    const {cwd, pid} = command;
    assert(typeof cwd === 'string' && isAbsolute(cwd) && integer(pid) && pid > 0 && !pids.has(pid),
      'Python initialization reused a process or changed its measurement directory');
    pids.add(pid);
    const state = join(cwd,'new-state-' + label);
    assert(config.operation === operation && config.mode === 'final' && config.originalRun === null &&
      config.stateId === state && config.count === 1 && config.seededCold === undefined &&
      config.resultName === undefined && config.resultPath === join(cwd,label + '-child.json'),
    'Foreign original Python initialization configuration');
    requireOriginalSampleCommand(command,cwd,label);
    verifyOriginalUnseededChild(observation,child);
    assert.deepEqual(child.samples, [], 'Initialization may not replace its first Result with a Saved read');
    runRef(child.originalRun);
    assert.equal(child.actualSha256, expectedSha256, 'Original Python initialization Result differs');
    processResultClocks(child,parentWait(observation,command));
    assert(sample.pid === pid && sample.iteration === index && sample.stateId === state &&
      sample.actualSha256 === expectedSha256 && sample.verified === true && sample.completed === true &&
      sample.cohortSha256 === series.cohortSha256 && sample.fixtureSha256 === series.fixtureSha256 &&
      sample.environmentSha256 === series.environmentSha256 && sample.historyProtocolSha256 === series.historyProtocolSha256,
    'Foreign original Python initialization sample');
    for (const field of ['wallNs','cpuUserUs','cpuSystemUs','cpuScope','peakRssBytes','rssScope','publicTiming']) {
      assert.deepEqual(sample[field], observation[field], 'Python initialization sample differs from original ' + field);
    }
  }
}

async function verifyWarmProcess(report: RecordValue, operation: WarmOperation, readSidecar: SidecarReader) {
  const protocol = record(report.protocol, 'Missing original Python warm protocol');
  const queries = operationCases.queries;
  const fixture = Object.hasOwn(queries,operation) ? queries[operation as keyof typeof queries] : operationCases.seed;
  const expectedSha256 = evidenceHash(operation === 'warm-status' ? operationCases.statusExpected : fixture.expected);
  assert(protocol.fixture === fixture.text && protocol.resultName === resultName,
    'Foreign original Python warm SQL or named Result');
  const [series] = report.latency as RecordValue[];
  assert(series && Array.isArray(series.samples) && series.samples.length >= warmCount &&
    Array.isArray(report.observations) && report.observations.length === 1 &&
    report.installedPayloadsUnchanged === true && !report.firstFailure &&
    record(report.cleanup, 'Missing original Python warm cleanup').closed === true,
  'Missing original Python warm population or single Host');
  const observation = record(report.observations[0], 'Missing original Python warm observation');
  const command = record(await readSidecar('0.command.json'), 'Missing original Python warm wait');
  const child = record(await readSidecar('0-child.json'), 'Missing original Python warm child');
  const config = record(await readSidecar('0-config.json'), 'Missing original Python warm configuration');
  assert.deepEqual(observation.command, command, 'Python warm report differs from its original wait');
  const {cwd, pid} = command;
  assert(typeof cwd === 'string' && isAbsolute(cwd), 'Foreign Python warm measurement directory');
  const stateId = join(cwd,'existing-state');
  assert(config.operation === operation && config.mode === 'final' && config.originalRun === null &&
    config.stateId === stateId && config.count === series.samples.length &&
    config.seededCold === undefined && config.resultName === resultName && config.resultPath === join(cwd,'0-child.json'),
  'Foreign original Python warm configuration');
  requireOriginalSampleCommand(command,cwd,'0');
  verifyOriginalUnseededChild(observation,child);
  const seed = runRef(child.originalRun);
  const retained = operation === 'warm-status' || operation === 'warm-result';
  const seedStatusRevision = child.seedStatusRevision;
  assert(operation === 'warm-status' ? integer(seedStatusRevision) : seedStatusRevision === undefined,
    'Missing or foreign original warm Status revision');
  const runs = new Set([seed.runDefinitionCid]);
  const references = [seed];
  assert(Array.isArray(child.samples) && child.samples.length === series.samples.length && child.stoppedEarly !== true,
    'Python warm child population differs from the report');
  const wait = parentWait(observation,command,false);
  const {observedNs, closeStartNs} = processResultClocks(child,wait);
  const binding = {cohortSha256:series.cohortSha256, fixtureSha256:series.fixtureSha256,
    environmentSha256:series.environmentSha256,historyProtocolSha256:series.historyProtocolSha256};
  assert.deepEqual(config.warmStreamBinding,{...binding,operation,mode:'final',sourceSha:report.sourceSha},
    'Foreign original warm row stream binding');
  let previousEnd = countClock(observedNs);
  for (const [index, value] of child.samples.entries()) {
    const sample = record(value, 'Missing original Python warm sample');
    const timing = record(sample.publicTiming, 'Missing original Python warm sample clocks');
    const start = countClock(timing.startNs), end = countClock(timing.endNs);
    const publicReturn = countClock(timing.publicReturnNs);
    const run = runRef(sample.originalRun);
    if (retained) assert.deepEqual(run,seed,'Warm retained operation selected a different original Run');
    else {
      assert(run.authorityScopeCid === seed.authorityScopeCid && !runs.has(run.runDefinitionCid),
        'Warm query reused an original Run or selected a foreign authority');
      runs.add(run.runDefinitionCid);
      references.push(run);
    }
    assert(sample.statusRevision === seedStatusRevision,'Warm Status changed the original Status revision');
    assert(sample.pid === pid && sample.iteration === index && sample.completed === true && sample.verified === true &&
      sample.actualSha256 === expectedSha256 && timing.kind === (operation === 'warm-status' ? 'public-status' : 'public-result') &&
      previousEnd <= start && start <= publicReturn && publicReturn <= end && timing.observedNs === end && end <= countClock(closeStartNs) &&
      sample.wallNs === end - start, 'Python warm sample differs from its original Result, process or clock');
    assert.deepEqual(series.samples[index], {...binding,...sample,stateId,hostId:String(pid)},
      'Python warm report differs from original child sample ' + index);
    previousEnd = end;
  }
  inventory(report.warmPairInventory,references,operation === 'warm-result' ? child.samples.length + 1 : 1,
    [expectedRows,...references.slice(1).map(() => fixture.expected)]);
}

export async function assessPythonReleaseProcess(report: RecordValue, operation: string, cohort: RecordValue, read: SidecarReader) {
  if (isSeededPythonColdOperation(operation)) return assessPythonSeededColdEvidence(report, operation, cohort, read);
  try {
    assert(pythonReleaseOperations.some(name => name === operation), 'Foreign original Python operation');
    if (operation === 'first-init') await verifyFirstInitProcesses(report, read);
    else await verifyWarmProcess(report, operation as WarmOperation, read);
    return outcome([], []);
  } catch (error) {
    return outcome([error instanceof Error ? error.message : String(error)], []);
  }
}

interface RetainedPythonColdSelection {
  sourceSha: string;
  platform: 'linux-x64' | 'darwin-arm64';
  cohortSha256: string;
  consumerSha256: string;
  sqliteProfileSha256: string;
  sqliteProfileFreezeSha256: string;
  measurementReports: Readonly<Record<SeededOperation, string> & Partial<Record<'first-init' | WarmOperation, string>>>;
}

type BoundedArchiveReader = (relativePath: string, maximumBytes: number) => Promise<Uint8Array>;

/** Recheck the original cold process populations inside one already authenticated platform artifact. */
export async function verifyRetainedPythonSeededCold(selection: RetainedPythonColdSelection, read: BoundedArchiveReader) {
  const {sourceSha, platform, cohortSha256} = selection;
  assert(/^[a-f0-9]{40}$/u.test(sourceSha) && ['linux-x64','darwin-arm64'].includes(platform));
  const recorded: Record<string, string> = {};
  const metadataMaximum = 4 * 1024 ** 2;
  const observationMaximum = 16 * 1024 ** 2;
  async function original(path: string, maximum: number, expected?: string) {
    const bytes = Buffer.from(await read(path, maximum));
    assert(bytes.byteLength > 0 && bytes.byteLength <= maximum && !Object.hasOwn(recorded,path),
      'Missing, oversized or duplicate archive member: ' + path);
    const sha = createHash('sha256').update(bytes).digest('hex');
    if (expected !== undefined) assert.equal(sha, expected, 'Foreign archive bytes: ' + path);
    recorded[path] = sha;
    const value = record(JSON.parse(new TextDecoder('utf-8', {fatal:true}).decode(bytes)), 'Invalid archive member: ' + path);
    return {value, bytes};
  }
  const includesWarm = warmOperations.some(operation => selection.measurementReports[operation] !== undefined);
  const selectedOperations = includesWarm ? pythonReleaseOperations
    : selection.measurementReports['first-init'] === undefined ? operationNames : (['first-init', ...operationNames] as const);
  assert([cohortSha256, selection.consumerSha256, selection.sqliteProfileSha256, selection.sqliteProfileFreezeSha256,
    ...selectedOperations.map(operation => selection.measurementReports[operation])].every(digest), 'Incomplete archive pins');
  const cohort = await original('packages/cohort/cohort.json', metadataMaximum, cohortSha256);
  assert(cohort.value.source_sha === sourceSha && cohort.value.platform === platform && cohort.value.package_version === '0.0.3',
    'Foreign retained wheel source, platform or version');
  const consumer = (await original('consumer.json',metadataMaximum,selection.consumerSha256)).value;
  assert(typeof consumer.venv === 'string' && isAbsolute(consumer.venv) &&
    typeof consumer.sitePackages === 'string' && isAbsolute(consumer.sitePackages),
  'Missing original Python installation paths');
  const interpreter = join(consumer.venv,'bin/python');
  const measurementRoot = join(dirname(dirname(consumer.venv)), 'measurements');
  const identity = record(consumer.interpreterIdentity, 'Missing original Python installation identity');
  assert(typeof identity.python === 'string' && identity.python.length > 0 && digest(identity.pythonExecutableSha256),
    'Invalid original Python installation identity');
  const profile = (await original('sqlite-profile.json',metadataMaximum,selection.sqliteProfileSha256)).value;
  const freeze = (await original('sqlite-profile-freeze.json',metadataMaximum,selection.sqliteProfileFreezeSha256)).value;
  const collectionIdentity = {sourceSha, platform, cohortSha256, interpreter, clock:'python.perf_counter_ns'};
  assert(profile.purpose === 'python-sqlite-comparison-profile' && profile.sourceSha === sourceSha &&
    profile.platform === platform && profile.cohortSha256 === cohortSha256 && profile.status === 'passed',
  'Selected SQLite profile did not pass for this wheel');
  assert.deepEqual([profile.missing,profile.failures],[[],[]], 'Incomplete selected SQLite profile');
  const controlFiles = record(profile.controlFiles,'Missing selected SQLite controls');
  assert(Object.keys(controlFiles).length > 0, 'Missing selected SQLite controls');
  assert(digest(freeze.collectionSha256), 'Missing original SQLite collection pin');
  const collection = (await original('sqlite-controls/collection.json',metadataMaximum,freeze.collectionSha256 as string)).value;
  const frozenNs = countClock(freeze.frozenNs);
  assert.deepEqual(freeze,{...collectionIdentity,purpose:'python-sqlite-profile-freeze',frozenNs,
    profileSha256:selection.sqliteProfileSha256,collectionSha256:freeze.collectionSha256}, 'Foreign SQLite profile freeze');
  assert(digest(collection.startSha256), 'Missing original SQLite collection start pin');
  const startedNs = countClock(collection.startedNs), completedNs = countClock(collection.completedNs);
  assert(0 < startedNs && startedNs <= completedNs && completedNs <= frozenNs, 'SQLite collection escaped its freeze');
  assert.deepEqual(collection,{...collectionIdentity,purpose:'python-sqlite-control-collection',
    startedNs,completedNs,startSha256:collection.startSha256,controlFiles}, 'Foreign SQLite control collection');
  const start = (await original('sqlite-controls/collection-start.json',4096,collection.startSha256 as string)).value;
  assert.deepEqual(start,{...collectionIdentity,purpose:'python-sqlite-control-collection-start',startedNs},
    'Foreign SQLite control collection start');

  let previousWaitEnd = frozenNs;
  const operations = [];
  for (const operation of selectedOperations) {
    const directory = 'measurements/' + operation + '/';
    const report = (await original(directory + 'measurements.json',observationMaximum,selection.measurementReports[operation])).value;
    assert(bindPythonOrdinaryLatency(report,{adapter:'python',sourceSha,manifestFile:'cohort.json',manifestSha256:cohortSha256},
      cohort.bytes,operation), 'Invalid archived Python latency binding');
    const environment = record(report.environment, 'Missing archived Python environment');
    assert.equal(environment.python, identity.python, 'Foreign measurement Python version');
    assert.equal(environment.pythonExecutableSha256, identity.pythonExecutableSha256, 'Foreign measurement executable');
    assert(Array.isArray(report.latency));
    const series = record(report.latency[0], 'Missing archived Python series');
    assert(series.mode === 'final' && series.profiled === false && series.load === 'isolated' && series.stoppedEarly === false,
      'Incomplete or instrumented Python population');
    assert(report.packageFailure == null, 'Archived Python collection retained a package failure');
    let remaining = observationMaximum;
    let firstProcessStart: number | undefined;
    const readSidecar = async (name: string) => {
      const {value, bytes} = await original(directory + name, remaining);
      remaining -= bytes.byteLength;
      if (name.endsWith('-config.json')) {
        assert(value.venv === consumer.venv && value.consumer === consumer.sitePackages,
          'Original child configuration used a foreign installation');
      }
      if (name.endsWith('.command.json')) {
        assert.equal(value.executable, interpreter, 'Original wait used a foreign interpreter');
        assert.equal(value.cwd, join(measurementRoot,operation), 'Original wait used a foreign measurement directory');
        const parentStart = countClock(value.startedNs), processStart = countClock(value.processStartedNs);
        assert(parentStart > frozenNs && parentStart >= previousWaitEnd && processStart >= parentStart,
          'Original wait preceded the SQLite freeze or overlapped another wait');
        previousWaitEnd = countClock(value.endedNs);
        firstProcessStart ??= processStart;
      }
      return value;
    };
    if (isSeededPythonColdOperation(operation)) {
      const structural = await assessPythonSeededColdEvidence(report, operation, cohort.value,readSidecar);
      assert(structural.status === 'passed', [operation,...structural.failures,...structural.missing].join(': '));
    } else {
      assert.deepEqual(report.runtime, {moduleSha256: cohort.value.module_sha256, imageSha256: cohort.value.image_sha256},
        'Original Python operation used a foreign runtime');
      if (operation === 'first-init') await verifyFirstInitProcesses(report,readSidecar);
      else await verifyWarmProcess(report,operation,readSidecar);
    }
    const minimum = operation.startsWith('warm-') ? warmCount : sampleCount;
    const latency = assessPublicLatencySamples(series.samples as PublicLatencySample[],minimum,operation,
      pythonReleaseLatencyLimits(operation));
    assert(latency.failures.length === 0 && latency.missing.length === 0,
      [operation,...latency.failures,...latency.missing].join(': '));
    assert(firstProcessStart !== undefined, 'No original Python waits');
    operations.push({operation,firstProcessStart,lastWaitEnd:previousWaitEnd,summary:latency.summary});
  }
  return {purpose:'python-seeded-cold-originals',sourceSha,platform,cohortSha256,frozenNs,operations,files:recorded};
}
