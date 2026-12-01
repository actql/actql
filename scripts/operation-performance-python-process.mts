import {isDeepStrictEqual} from 'node:util';
import {pythonOperationCase, pythonQueryCase} from './operation-performance-python-input.mjs';
import {pythonRunReference, verifyPythonReopenBoundary} from './operation-performance-python-boundaries.mjs';
import type {RunReference} from './operation-performance-python-boundaries.mjs';
import {assessPythonClosedRunInventory, assessPythonRetainedDelivery} from './operation-performance-python-population.mjs';
import type {ColdRunInventory} from './operation-performance-python-population.mjs';
import {deliveryPopulation} from './operation-performance-python-sqlite-work.mjs';
import {pythonReleaseLatencyApplies} from './python-release-latency-policy.mjs';import {isSeededPythonColdOperation} from './operation-performance-python-seeded-cold.mjs';
import {evidenceHash, integer, nonempty, outcome} from './operation-performance-sample-summary.mjs';
import type {PublicLatencySample} from './operation-performance-sample-summary.mjs';

type Stage = {python: {interpreter?: unknown; packageVersion?: unknown}};
type Clock = NonNullable<PublicLatencySample['publicTiming']> & {publicReturnNs?: number};
type Sample = Omit<PublicLatencySample, 'publicTiming'> & {
  publicTiming?: Clock; iteration: number; pid?: unknown; stateId?: unknown; hostId?: unknown;
  originalRun?: Partial<RunReference>; statusRevision?: unknown; actualSha256?: unknown;
};
type Child = Omit<Sample, 'iteration'> & {
  route?: {operation?: unknown; fixture?: unknown; fixtureSha256?: unknown; resultName?: unknown; stateId?: unknown};
  command?: {args?: unknown; code?: unknown; executable?: unknown; pid?: unknown; wallNs?: unknown;
    startedNs?: unknown; endedNs?: unknown};
  cleanup?: {closed?: unknown; failure?: unknown}; failure?: unknown;
  phases?: {phase?: unknown; event?: unknown; monotonicNs: number}[];
  samples?: readonly Sample[]; seedStatusRevision?: unknown;
};
type SavedDelivery = NonNullable<Parameters<typeof assessPythonRetainedDelivery>[0]>;
type ProcessReport = {observations?: Child[]; seed?: Child;
  coldNewRunSeedStore?: unknown; coldNewRunInventory?: ColdRunInventory;
  coldSavedPopulation?: {sameRun?: unknown; newRuns?: unknown; seedPid?: unknown; reopenedPid?: unknown;
    originalRun?: unknown; reopenedRun?: unknown; deliveries?: {before?: SavedDelivery; after?: SavedDelivery}};
};

// Python reports carry waited child receipts beside the latency series. Validate the
// SDK route here because the shared timing policy also admits the independent CLI.
export function assessPythonProcessEvidence(stage: Stage, name: string, report: ProcessReport,
  series: {samples: readonly Sample[]; mode?: unknown}) {
  const failures: string[] = [], missing: string[] = [], pids = new Set<unknown>();
  const children = report.observations;
  const warm = name.startsWith('warm-');
  const coldNewRun = name === 'cold-new-run';
  const formal = series.mode === 'final' && pythonReleaseLatencyApplies(stage.python.packageVersion);
  const successful = series.samples.filter(sample => sample.completed === true && sample.verified === true);
  if (!nonempty(stage.python.interpreter) || !Array.isArray(children)) {
    return outcome([], ['original Python interpreter and child process receipts']);
  }

  function runIdentity(ref: Sample['originalRun']) {
    return pythonRunReference(ref) ? JSON.stringify([ref.namespaceId, ref.authorityScopeCid, ref.runDefinitionCid]) : undefined;
  }

  const setupEnd = (child: Child | undefined) => Array.isArray(child?.phases) ? child.phases.at(-3)?.monotonicNs : undefined;

  function checkChild(child: Child | undefined, operation: string, stateId: unknown, label: string) {
    if (!child?.route || !child?.command || !child?.publicTiming) {
      missing.push(label + ': original Python route, wait and close receipt');
      return;
    }
    const {route, command, publicTiming: timing} = child;
    const args = command.args;
    const sampleScript = Array.isArray(args) ? args[2] : undefined;
    const selected = pythonOperationCase(operation);
    if (route.operation !== operation || route.fixture !== selected.text ||
        route.resultName !== selected.resultName || route.fixtureSha256 !== evidenceHash(selected) ||
        !nonempty(route.stateId) || route.stateId !== stateId) {
      failures.push(label + ': different public route, fixture or state directory');
    }
    if (command.executable !== stage.python.interpreter || command.code !== 0 ||
        !Array.isArray(args) || args.length !== 5 || args[0] !== '-I' || args[1] !== '-B' ||
        typeof sampleScript !== 'string' || !sampleScript.endsWith('/scripts/benchmark-ordinary-processes.py') ||
        args[3] !== '--sample' || !nonempty(args[4]) ||
        !integer(child.pid) || child.pid === 0 || child.pid !== command.pid || pids.has(child.pid)) {
      failures.push(label + ': no distinct successful original Python child process');
    }
    pids.add(child.pid);
    const clocks = [timing.startNs, timing.observedNs, timing.closeStartNs, timing.closeEndNs, timing.endNs] as const;
    if (timing.kind !== 'process-result-close' || !clocks.every(integer) ||
        clocks.some((clock, index) => index > 0 && clock! < clocks[index - 1]!) ||
        !integer(command.wallNs) || !integer(child.wallNs) ||
        clocks[4]! - clocks[0]! > command.wallNs || command.wallNs > child.wallNs ||
        child.cleanup?.closed !== true || child.cleanup.failure || child.failure) {
      failures.push(label + ': missing successful public Result and original close');
    }
    if (formal) {
      const {startedNs, endedNs} = command;
      if (startedNs === undefined || endedNs === undefined) {
        missing.push(label + ': original Python launch and exit clocks');
      } else if (!integer(startedNs) || !integer(endedNs) || startedNs >= endedNs ||
          endedNs - startedNs !== command.wallNs || startedNs > timing.startNs! || timing.endNs! > endedNs) {
        failures.push(label + ': public clock escaped the original Python wait');
      }
      if (!operation.startsWith('warm-') && child.wallNs !== command.wallNs) {
        failures.push(label + ': cold timing differs from the original launch-to-exit wait');
      }
    }
    if (!Array.isArray(child.phases)) {
      missing.push(label + ': original public phase clocks');
    } else {
      const setup = operation === 'cold-existing' ? 'attach-original' : operation === 'cold-new-run' ? 'new-result' : 'seed-result';
      const sequence = ['import', 'open', setup, ...(operation === 'warm-status' ? ['seed-status'] : []), 'close'];
      const expected = sequence.flatMap(phase => [[phase, 'entered'], [phase, 'returned']]);
      const phases = child.phases;
      if (phases.length !== expected.length || phases.some((entry, index) => !entry ||
          entry.phase !== expected[index]?.[0] || entry.event !== expected[index]?.[1] || !integer(entry.monotonicNs) ||
          (index > 0 && entry.monotonicNs < phases[index - 1]!.monotonicNs)) ||
          phases[0]?.monotonicNs !== timing.startNs || phases.at(-2)?.monotonicNs !== timing.closeStartNs ||
          phases.at(-1)?.monotonicNs !== timing.closeEndNs ||
          (operation !== 'cold-existing' && (Number(timing.observedNs) < phases[4]!.monotonicNs || Number(timing.observedNs) > phases[5]!.monotonicNs))) {
        failures.push(label + ': public phase order or clocks differ from the original process');
      }
    }
    if (!runIdentity(child.originalRun)) {
      missing.push(label + ': original Run reference');
    }
  }

  if (isSeededPythonColdOperation(name)) {
    const seedRows = pythonQueryCase('first-init').expected;
    const sealedRows = pythonQueryCase(name).expected;
    const seed = report.seed;
    checkChild(seed, 'first-init', successful[0]?.stateId, 'cold seed');
    if (seed) {
      // The original Run must have delivered the seed's expected rows before
      // its first close and before any separate process reopens it.
      const expected = evidenceHash(seedRows);
      if (seed.actualSha256 === undefined) missing.push('cold seed: original Result digest');
      else if (seed.actualSha256 !== expected) failures.push('cold seed: independent Result oracle differs');
      if (!Array.isArray(seed.samples)) missing.push('cold seed: original Result observation inventory');
      else if (seed.samples.length) failures.push('cold seed: unexpected additional Result observation');
    }
    if (coldNewRun) {
      const refs = [seed?.originalRun, ...children.map(child => child?.originalRun)];
      if (!refs.every(pythonRunReference)) {
        missing.push('original seed and distinct cold Run references');
      } else if (new Set(refs.map(ref => ref.runDefinitionCid)).size !== refs.length ||
          refs.some(ref => ref.namespaceId !== refs[0]!.namespaceId || ref.authorityScopeCid !== refs[0]!.authorityScopeCid)) {
        failures.push('cold new query did not issue a distinct Run in the original seed authority');
      } else if (children.length === successful.length && successful.length > 0) {
        const inventory = report.coldNewRunInventory;
        const custody = assessPythonClosedRunInventory(inventory, refs);
        failures.push(...custody.failures);
        missing.push(...custody.missing);
        if (!inventory?.store || !report.coldNewRunSeedStore) missing.push('original closed cold seed and final SQLite Store');
        else if (!isDeepStrictEqual(inventory.store, report.coldNewRunSeedStore)) failures.push('cold new Run changed its seeded Store');
        const acks = inventory?.acknowledgements;
        if (!Array.isArray(acks)) missing.push('one durable acknowledgement per cold Run');
        else {
          const roles = ['attemptCid', 'recordCid', 'receiptCid', 'grantCid', 'egressAdmissionCid'] as const;
          const attempts = acks.map(ack => ack?.attempts?.[0]);
          if (acks.length !== refs.length || roles.some(role => new Set(attempts.map(attempt => attempt?.[role])).size !== refs.length) ||
              acks.some((ack, index) => !isDeepStrictEqual(ack?.reference, refs[index]) ||
                assessPythonRetainedDelivery({...ack, counts: deliveryPopulation(1)}, 1, index === 0 ? seedRows : sealedRows)
                  .status !== 'passed')) {
            failures.push('cold new query acknowledgement differs from its closed original Run');
          }
        }
      }
    } else {
      for (const child of children) {
        if (seed?.originalRun && runIdentity(child?.originalRun) !== runIdentity(seed.originalRun)) {
          failures.push('cold sample used a different original Run');
        }
      }
      if (formal && children.length === successful.length && successful.length > 0) {
        const saved = report.coldSavedPopulation;
        if (saved === undefined) missing.push('closed original cold Saved Run and durable acknowledgements');
        else {
          const {before, after} = saved.deliveries ?? {};
          try {
            verifyPythonReopenBoundary(saved, name);
            if (saved.sameRun !== true || saved.newRuns !== 0 || saved.seedPid !== seed?.pid ||
                saved.reopenedPid !== children.at(-1)?.pid || !isDeepStrictEqual(saved.originalRun, seed?.originalRun) ||
                !isDeepStrictEqual(saved.reopenedRun, seed?.originalRun) ||
                assessPythonRetainedDelivery(before, 1, sealedRows).status !== 'passed' ||
                assessPythonRetainedDelivery(after, successful.length + 1, sealedRows).status !== 'passed' ||
                !isDeepStrictEqual(before?.carrier, after?.carrier) ||
                !after?.attempts?.some(attempt => isDeepStrictEqual(attempt, before?.attempts?.[0]))) {
              failures.push('cold Saved changed its seed or original durable acknowledgements');
            }
          } catch {
            failures.push('cold Saved changed its seed or original durable acknowledgements');
          }
        }
      }
    }
  }
  const requiredChildren = warm ? (successful.length ? 1 : 0) : successful.length;
  if (children.length !== requiredChildren) missing.push('one original process receipt per selected child');
  const fields = ['pid', 'cpuUserUs', 'cpuSystemUs', 'cpuScope', 'peakRssBytes', 'rssScope', 'wallNs'] as const;
  if (warm && successful.length) {
    const child = children[0];
    checkChild(child, name, successful[0]!.stateId, 'warm process');
    const seed = runIdentity(child?.originalRun), chosen = new Set([seed]);
    const retained = name === 'warm-result' || name === 'warm-status';
    const seedStatusRevision = child?.seedStatusRevision;
    if (name === 'warm-status' && !integer(seedStatusRevision)) {
      missing.push('warm process: original seed status revision');
    }
    for (const sample of successful) {
      const raw = child?.samples?.[sample.iteration];
      if (!raw) { missing.push(`sample ${sample.iteration}: raw Python observation`); continue; }
      if (name === 'warm-status') {
        if (!integer(raw.statusRevision) || !integer(sample.statusRevision)) {
          missing.push(`sample ${sample.iteration}: original returned status revision`);
        } else if (raw.statusRevision !== sample.statusRevision) {
          failures.push(`sample ${sample.iteration}: status revision differs from the original child`);
        } else if (integer(seedStatusRevision) && raw.statusRevision !== seedStatusRevision) {
          failures.push(`sample ${sample.iteration}: original status revision changed`);
        }
      }
      const clock = raw.publicTiming;
      const startNs = Number(clock?.startNs), endNs = Number(clock?.endNs);
      const publicReturnNs = Number(clock?.publicReturnNs);
      if (!integer(clock?.publicReturnNs)) missing.push(`sample ${sample.iteration}: actual public return clock`);
      const original = runIdentity(raw.originalRun), selected = runIdentity(sample.originalRun);
      if (!original || !selected) {
        missing.push(`sample ${sample.iteration}: original Run reference`);
      } else {
        if (retained ? original !== seed : chosen.has(original) ||
            raw.originalRun?.namespaceId !== child?.originalRun?.namespaceId ||
            raw.originalRun?.authorityScopeCid !== child?.originalRun?.authorityScopeCid) {
          failures.push(`sample ${sample.iteration}: ${retained ? 'different retained original' : 'no fresh Run in the original authority'}`);
        }
        chosen.add(original);
      }
      if (sample.stateId !== child.route?.stateId || sample.hostId !== String(child.pid) ||
          raw.pid !== child.pid || raw.iteration !== sample.iteration ||
          raw.completed !== true || raw.verified !== true || raw.actualSha256 !== sample.actualSha256 ||
          original !== selected ||
          !fields.every(key => sample[key] === raw[key]) ||
          evidenceHash(raw.publicTiming) !== evidenceHash(sample.publicTiming) ||
          endNs - startNs !== raw.wallNs || startNs < Number(child.publicTiming?.startNs) ||
          startNs < Number(setupEnd(child)) || publicReturnNs < startNs || publicReturnNs > Number(clock?.observedNs) ||
          endNs > Number(child.publicTiming?.closeStartNs)) {
        failures.push(`sample ${sample.iteration}: differs from the original Python child observation`);
      }
    }
    if (child?.samples?.length !== series.samples.length) missing.push('complete warm raw child stream');
  } else if (!warm) {
    for (const sample of successful) {
      const child = children[sample.iteration];
      const label = `sample ${sample.iteration}`;
      checkChild(child, name, sample.stateId, label);
      if (!child) continue;
      const raw = child.samples;
      const coldExisting = name === 'cold-existing';
      const result = raw?.[0];
      const original = runIdentity(child.originalRun);
      const selected = runIdentity(sample.originalRun);
      if (!selected) missing.push(label + ': measurement original Run reference');
      else if (original && selected !== original) failures.push(label + ': measurement used a different original Run');
      if (!Array.isArray(raw) || (coldExisting ? raw.length !== 1 || result?.iteration !== 0 ||
          result.pid !== child.pid || result.completed !== true || result.verified !== true ||
          !runIdentity(result.originalRun) || runIdentity(result.originalRun) !== original : raw.length !== 0)) {
        failures.push(label + ': unexpected Python Result observation count or identity');
      }
      if (coldExisting && result) {
        const clock = result.publicTiming, processClock = child.publicTiming;
        if (!integer(clock?.publicReturnNs)) missing.push(label + ': actual public return clock');
        const {startNs, observedNs, endNs, publicReturnNs} = clock ?? {};
        if (clock?.kind !== 'public-result' || !integer(startNs) || !integer(observedNs) || !integer(endNs) ||
            startNs < Number(processClock?.startNs) || startNs > observedNs ||
            startNs < Number(setupEnd(child)) || Number(publicReturnNs) < startNs ||
            Number(publicReturnNs) > observedNs || observedNs > endNs || observedNs !== processClock?.observedNs ||
            endNs > Number(processClock?.closeStartNs) || endNs - startNs !== result.wallNs) {
          failures.push(label + ': Result clock differs from the original process');
        }
      }
      const resultDigest = coldExisting ? result?.actualSha256 : child.actualSha256;
      if (!fields.every(key => sample[key] === child[key]) || sample.actualSha256 !== resultDigest ||
          evidenceHash(sample.publicTiming) !== evidenceHash(child.publicTiming)) {
        failures.push(label + ': differs from the original Python child observation');
      }
    }
  }
  return outcome(failures, missing);
}
