import {runtimeField, runtimeIsError, runtimeTupleFromFields, runtimeUnboxedReferenceOption}
  from '../host-common/compiler-binding.generated.mjs';
import {journalNonnegativeI64} from '../host-common/runtime-result-delivery-control.mjs';
import {checked, type SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import {readCombinedRelationSample, writeCombinedRelationSample, type SampleAdoptionOriginal}
  from './client-relation-sample-adoption.mjs';
import type {DebugControl, DebugJournal} from './client-dispatch-owner.mjs';
import type {bindJournalSavedRunRead} from './client-saved-run-original.mjs';
import type {NodeValuesJournal} from './client-values-journal-bootstrap.mjs';
import type {WireRunRef} from '../../packages/client-wire/index.js';

type Reader = ReturnType<typeof bindJournalSavedRunRead>;
type Funding = Parameters<Reader>[3];
type Rows = Parameters<Parameters<NodeValuesJournal['scopedFacts']['write']>[0]>[0];
type Acceptance = Parameters<NonNullable<Parameters<DebugJournal['acceptDebugEntryResume']>[1]['capture']>>[0] &
  Readonly<{entry?: object; task?: object & {then?: never}}>;
type TaskPosition = {startRevision: number; controlRevision: number; stepId: string;
  nextStepId: string | null; committedGeneration: number};
type Park = Readonly<{kind: 'parked'; revision: number; pausedAt: number; expiresAt: number}>;
type EntryPark = Park & {entryStep?: {stepId: string; logicalMapCid: string}};
type TaskPark = Park & TaskPosition;
type Runtime = Readonly<{
  clientNodeCombinedDebugBoundary(step?: string, map?: string, task?: object): object;
  clientNodeCombinedDebugParkFields(value: object): unknown;
  clientReadNodeCombinedDebugPark(saved: object, at: string, current: () => boolean, refuseExpired: boolean): unknown;
  clientSelectNodeColdDebugEntry(saved: object, at: string, current: () => boolean): unknown;
  clientCommitNodeCombinedDebugPark(saved: object, journal: NodeValuesJournal['scopedFacts'],
    boundary: object, revision: number, at: (rows: Rows) => string, current: () => boolean,
    fundBody: Funding['body'], fundRun: Funding['nested']): unknown;
  clientCommitNodeCombinedDebugResume(saved: object, journal: NodeValuesJournal['scopedFacts'],
    command: string, at: (rows: Rows) => string, current: () => boolean,
    fundReceipt: Funding['body'], fundRun: Funding['nested']): unknown;
}>;

function fail(code: string): never {
  throw Object.assign(new Error(code), {code});
}

function debugResult(result: unknown) {
  if (runtimeIsError(result)) throw runtimeField(result, 0);
  return checked(result);
}

function decodePark(runtime: Runtime, observation: unknown): EntryPark | TaskPark {
  const revision = runtimeField(observation, 0) as number;
  const fields = runtime.clientNodeCombinedDebugParkFields(runtimeField(observation, 1) as object);
  const park = {kind: 'parked' as const, revision, pausedAt: Date.parse(runtimeField(fields, 0) as string),
    expiresAt: Date.parse(runtimeField(fields, 1) as string)};
  const stepId = runtimeUnboxedReferenceOption(runtimeField(fields, 2)) as string | undefined;
  const logicalMapCid = runtimeUnboxedReferenceOption(runtimeField(fields, 3)) as string | undefined;
  const task = runtimeUnboxedReferenceOption(runtimeField(fields, 4));
  if (task === undefined) {
    return {...park, ...(stepId === undefined || logicalMapCid === undefined ? {} : {entryStep: {stepId, logicalMapCid}})};
  }
  if (stepId === undefined) return fail('ClientRunDebugEntryOriginalUnavailable');
  return {...park, stepId, startRevision: runtimeField(task, 0) as number,
    controlRevision: runtimeField(task, 1) as number, committedGeneration: runtimeField(task, 2) as number,
    nextStepId: (runtimeUnboxedReferenceOption(runtimeField(task, 3)) as string | undefined) ?? null};
}

export function bindCombinedDebugJournal(moon: unknown, journal: NodeValuesJournal, readSaved: Reader,
  funding: () => Funding, logicalMapCid?: string, recordDebugBoundary?: (boundary: object & {then?: never}) => void) {
  const runtime = moon as Runtime;
  const scoped = journal.scopedFacts;
  const current = (check: () => unknown) => () => check() === true;
  function now(rows: Parameters<Reader>[1], fund: Funding) {
    const at = journal.observeSubmissionEpoch();
    const floor = journal.epoch.withOriginal(rows, bytes => fund.body(journalNonnegativeI64(bytes)),
      clock => clock.observedAt);
    return floor > at ? floor : at;
  }
  function original<T extends SynchronousRuntimeData>(rows: Parameters<Reader>[1], ref: WireRunRef,
    live: () => boolean, fund: Funding, use: (saved: object) => T): T {
    if (!live()) fail('ClientRunDebugEntryDenied');
    return journal.withPublisherInstallation(moon, (_, policy) => {
      if (policy === undefined || !live()) return fail('ClientRunDebugEntryDenied');
      return use(readSaved(ref, rows, live, fund, policy).original);
    });
  }
  function parkOf(rows: Parameters<Reader>[1], saved: object, live: () => boolean, fund: Funding, refuseExpired = false) {
    const selected = runtimeUnboxedReferenceOption(debugResult(runtime.clientReadNodeCombinedDebugPark(
      saved, new Date(Number(now(rows, fund))).toISOString(), live, refuseExpired)));
    return selected === undefined ? undefined : decodePark(runtime, selected);
  }
  function readPark(ref: WireRunRef, live: () => boolean) {
    const fund = funding();
    return scoped.read(rows => original(rows, ref, live, fund, saved => parkOf(rows, saved, live, fund)));
  }
  function commitPark(ref: WireRunRef, check: () => unknown, revision: number, boundary: object) {
    const live = current(check);
    const fund = funding();
    const saved = scoped.read(rows => original(rows, ref, live, fund, original => original));
    const committed = debugResult(runtime.clientCommitNodeCombinedDebugPark(
      saved, scoped, boundary, revision, rows => new Date(Number(now(rows, fund))).toISOString(),
      live, fund.body, fund.nested));
    const task = runtimeUnboxedReferenceOption(runtimeField(committed, 2)) as (object & {then?: never}) | undefined;
    if (task !== undefined) {
      if (recordDebugBoundary === undefined) return fail('ClientRunDebugEntryOriginalUnavailable');
      recordDebugBoundary(task);
    }
    return decodePark(runtime, committed);
  }
  function commitResume(ref: WireRunRef, check: () => unknown, wire: string,
    reserve: ((bytes: number) => unknown) | undefined, expected?: TaskPosition) {
    const live = current(check);
    const fund = funding();
    const {saved, park} = scoped.read(rows => original(rows, ref, live, fund, saved =>
      ({saved, park: parkOf(rows, saved, live, fund, true)})));
    if (park === undefined || (expected === undefined) !== !('controlRevision' in park)) {
      return fail('ClientRunDebugEntryRevisionConflict');
    }
    if (expected !== undefined && 'controlRevision' in park &&
        (expected.startRevision !== park.startRevision || expected.controlRevision !== park.controlRevision ||
          expected.stepId !== park.stepId ||
          expected.nextStepId !== park.nextStepId || expected.committedGeneration !== park.committedGeneration)) {
      return fail('ClientRunDebugEntryRevisionConflict');
    }
    const receipt = (bytes: bigint) => reserve === undefined ? fund.body(bytes)
      : reserve(Number(bytes)) === undefined;
    const accepted = debugResult(runtime.clientCommitNodeCombinedDebugResume(saved, scoped, wire,
      rows => new Date(Number(now(rows, fund))).toISOString(), live, receipt, fund.nested)) as Acceptance;
    return {park, accepted};
  }
  const debug: DebugJournal = {
    parkCombinedEntry({ref, expectedRevision, current: check, entryStep}) {
      const boundary = runtime.clientNodeCombinedDebugBoundary(entryStep?.stepId, entryStep?.logicalMapCid);
      const park = commitPark(ref, check, expectedRevision, boundary);
      if ('controlRevision' in park) return fail('ClientRunDebugEntryOriginalUnavailable');
      return park;
    },
    parkDebugTask(ref, input) {
      const task = runtimeTupleFromFields({0: input.startRevision, 1: input.controlRevision, 2: input.committedGeneration,
        3: input.nextStepId ?? undefined});
      const boundary = runtime.clientNodeCombinedDebugBoundary(input.stepId, logicalMapCid, task);
      const park = commitPark(ref, input.current, input.expectedRevision, boundary);
      if (!('controlRevision' in park)) return fail('ClientRunDebugEntryOriginalUnavailable');
      return park;
    },
    acceptDebugEntryResume(ref, input) {
      const {accepted} = commitResume(ref, input.current, input.commandWire, input.receiptOriginal?.reserve);
      input.capture?.(accepted);
      return accepted;
    },
    acceptDebugTaskResume(ref, input) {
      const {park: original, accepted} = commitResume(ref, input.current, input.commandWire, input.receiptOriginal?.reserve,
        input);
      if (!('controlRevision' in original)) return fail('ClientRunDebugEntryRevisionConflict');
      const handoff = {...original, ...accepted};
      // This handoff belongs to the original Driver after a known commit.
      // The request actor's current authority only governs the public reply.
      input.capture(handoff, () => {
        if (accepted.task === undefined || recordDebugBoundary === undefined) {
          fail('ClientRunDebugEntryOriginalUnavailable');
        }
        recordDebugBoundary(accepted.task);
      });
      return handoff;
    },
    debugPauseCurrent(ref, input) {
      const found = readPark(ref, current(input.current));
      if (found === undefined || found.revision !== input.parked.revision ||
          found.pausedAt !== input.parked.pausedAt || found.expiresAt !== input.parked.expiresAt) return false;
      if ('controlRevision' in found) {
        return input.parked.controlRevision === found.controlRevision &&
          input.startRevision === found.startRevision && input.parked.stepId === found.stepId &&
          input.parked.nextStepId === found.nextStepId && input.parked.committedGeneration === found.committedGeneration;
      }
      return input.parked.controlRevision === undefined &&
        (input.parked.entryStep === undefined || input.parked.entryStep.stepId === found.entryStep?.stepId &&
          input.parked.entryStep.logicalMapCid === found.entryStep.logicalMapCid);
    },
    readRetainedRelationSample(ref, selected, custody, control) {
      const fund = funding();
      const live = current(custody.current);
      const pause = custody.debugPause;
      if (pause !== undefined && !debug.debugPauseCurrent(ref, {...pause, current: live})) {
        return fail('ClientRunDebugEntryRevisionConflict');
      }
      const sample = scoped.read(rows => original(rows, ref, live, fund, saved =>
        readCombinedRelationSample(moon, rows, saved, ref, selected, control, custody, () => now(rows, fund),
          journal.sampleWireBytes, pause === undefined ? undefined : {
            startRevision: pause.startRevision, generation: String(pause.producer.generation),
            attemptSequence: String(pause.producer.attemptSequence),
          })));
      if (pause !== undefined && !debug.debugPauseCurrent(ref, {...pause, current: live})) {
        return fail('ClientRunDebugEntryRevisionConflict');
      }
      return sample;
    },
  };
  return {
    debug,
    readPark,
    readColdEntry(ref: WireRunRef, live: () => boolean) {
      const fund = funding();
      return scoped.read(rows => original(rows, ref, live, fund, saved => {
        const raw = runtimeUnboxedReferenceOption(debugResult(runtime.clientSelectNodeColdDebugEntry(
          saved, new Date(Number(now(rows, fund))).toISOString(), live)));
        if (raw === undefined) return fail('ClientRunDebugEntryOriginalUnavailable');
        const park = decodePark(runtime, raw);
        if ('controlRevision' in park || park.entryStep === undefined) {
          return fail('ClientRunDebugEntryOriginalUnavailable');
        }
        return {saved, park, definitionWire: runtimeField(raw, 2) as string,
          valuesRetention: runtimeField(raw, 3) as object, intent: runtimeField(raw, 4) as object & {then?: never},
          identity: runtimeField(raw, 5) as object, requestId: runtimeField(raw, 6) as string,
          referenceWire: runtimeField(raw, 7) as string};
      }));
    },
    bindSampleWriter(ref: WireRunRef, sample: SampleAdoptionOriginal, control: DebugControl) {
      return (ticket: object) => sample.visitAdoption(ticket, loan => {
        const fund = funding();
        const live = current(loan.current);
        return scoped.write(rows => original(rows, ref, live, fund, saved =>
          writeCombinedRelationSample(moon, rows, saved, ref, sample, control, loan, () => now(rows, fund),
            journal.submissionLimits.maxRecords, journal.sampleWireBytes, fund.body))).result;
      });
    },
  };
}
