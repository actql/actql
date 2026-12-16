// Export the original checked Serialize completion through the existing
// Result view, physical payload and completed-Run publication owners. This
// adapter borrows completion/custody; it does not issue a Run or hold bytes.
import {retainCompletedResultPublicationPayload, storeCompletedResultPublicationPayload} from
  '../host-common/durable-result-payload.mjs';
import type {RetainPublicationPayload, StagePublicationPayload} from '../host-common/durable-result-payload.mjs';

import type {publishCompletedEffectFreeRun} from '../host-common/completed-run-publication.mjs';
import type {contentGenerationControl} from '../host-common/content-generation-control.mjs';
import type {outputExportControl} from '../host-common/output-export-control.mjs';

type Payload = Parameters<typeof storeCompletedResultPublicationPayload>;
type PayloadPublication = Payload[5];
type CompletedExecution = Parameters<typeof publishCompletedEffectFreeRun>[0]['execution'];
type StoredResult = Awaited<ReturnType<CompletedExecution['storePublicationResult']>>;
// resultStart checks the same selected output limits for shape and finite quantities.
type CheckedOutputLimits = Payload[4];
// The installed owners issue artifact, derivation, ordering and durable binding.
// exportCompletedRunResultSet checks all four contract shapes before publication.
type PublishedPayload = Awaited<ReturnType<typeof storeCompletedResultPublicationPayload>> &
  Readonly<{publication: StoredResult['publication']}>;
type ContentControl = ReturnType<typeof contentGenerationControl>;
type Publication = Pick<PayloadPublication, 'runDefinition' | 'invocation' | 'retention' | 'evidenceContext'> &
  Readonly<{outputLimits: unknown; contractLimits: Parameters<ContentControl['resultOccurrence']>[3]}>;
type Compiled = Parameters<ContentControl['resultOccurrence']>[0];
type SerializationPublicationOptions = Readonly<{
  moon: Readonly<{clientProgramResultCount(preparedProgram: unknown): number}>;
  core: Readonly<{
    contentGenerationControl: Pick<ContentControl, 'completedOutput' | 'resultOccurrence' | 'resultStart' |
      'resultAdvance' | 'resultFinish' | 'resultCancel'>;
    outputExportControl: Payload[1] & Pick<ReturnType<typeof outputExportControl>, 'rowsComplete' | 'advance'>;
    publicationControl: PayloadPublication['control'] & Readonly<{
      checkClientCompiledRunOwner(compiled: Compiled, preparedProgram: unknown): unknown;
    }>;
  }>;
  compiled: Compiled;
  preparedProgram: unknown;
  generation: object;
  contractLimits: Publication['contractLimits'];
  remainingWork(): number;
  chargeWork(delta: number): unknown;
  quantum?: number;
}>;

const yieldToHost = () => new Promise<void>(resolve => setImmediate(resolve));
const issue = (code: string) => Object.assign(new Error(code), {code});
const quantity = (value: number) => Number.isInteger(value) && value >= 0 && value <= 2147483647;

export function serializationPublicationExecution({moon, core, compiled,
  preparedProgram, generation, contractLimits, remainingWork, chargeWork,
  quantum = 32}: SerializationPublicationOptions) {
  const control = core.contentGenerationControl;
  core.publicationControl.checkClientCompiledRunOwner(compiled, preparedProgram);
  if (compiled.kind !== 'serialization' || typeof remainingWork !== 'function' ||
      typeof chargeWork !== 'function' || !quantity(quantum) || quantum < 1 || quantum > 64) {
    throw new TypeError('InvalidContentPublicationExecution');
  }
  // This also verifies the exact original live generation, not an admitted
  // saved envelope or another Run's equal-identity completion.
  control.completedOutput(compiled, generation);
  const occurrences = Object.freeze(Array.from({
    length: moon.clientProgramResultCount(preparedProgram),
  }, (_, index) => control.resultOccurrence(compiled, preparedProgram, index, contractLimits)));
  const select = (index: number, publication: Publication) => {
    if (!Number.isSafeInteger(index) || occurrences[index] === undefined) {
      throw new TypeError('InvalidContentPublicationResult');
    }
    const output = control.completedOutput(compiled, generation);
    const occurrence = control.resultOccurrence(compiled, preparedProgram, index,
      publication.contractLimits);
    const expected = occurrences[index];
    if (occurrence.name !== expected.name || occurrence.task !== expected.task ||
        occurrence.definitionContract.identity !== expected.definitionContract.identity) {
      throw new TypeError('ForeignContentPublicationResult');
    }
    // Reserve this view's workspace on the original Run Ledger before
    // entering this adapter. Its mapper work consumes that same allowance;
    // the existing payload owner enforces its physical export limits.
    const selection = control.resultStart(preparedProgram, index, output,
      publication.outputLimits);
    return {occurrence, selection};
  };
  const begin = async (selection: Parameters<ContentControl['resultFinish']>[0], signal?: AbortSignal) => {
    for (;;) {
      signal?.throwIfAborted();
      const remaining = remainingWork();
      if (!quantity(remaining)) throw new TypeError('InvalidGeneratedContentWorkAllowance');
      if (remaining === 0) throw issue('GeneratedContentWorkLimit');
      const granted = Math.min(quantum, remaining);
      const next = control.resultAdvance(selection, granted);
      if (!quantity(next.work) || next.work > granted || typeof next.ready !== 'boolean') {
        throw issue('InvalidGeneratedContentAdvance');
      }
      if (chargeWork(next.work) !== true) throw issue('GeneratedContentWorkLimit');
      if (next.issue !== undefined) {
        throw Object.assign(issue('GeneratedContentResultFailed'), {cause: next.issue});
      }
      signal?.throwIfAborted();
      if (next.ready) break;
      if (next.work === 0) throw issue('InvalidGeneratedContentAdvance');
      await yieldToHost();
    }
    return control.resultFinish(selection);
  };
  const readBatch: Parameters<typeof retainCompletedResultPublicationPayload>[9] = async (handle, signal) => {
    for (;;) {
      signal?.throwIfAborted();
      const remaining = remainingWork();
      if (!quantity(remaining)) throw new TypeError('InvalidGeneratedContentWorkAllowance');
      if (remaining === 0) {
        // Exhausted input requires no new transition. Observe that
        // original cursor, not a speculative positive-work poll.
        if (core.outputExportControl.rowsComplete(handle)) return undefined;
        throw issue('GeneratedContentWorkLimit');
      }
      const granted = Math.min(quantum, remaining);
      const next = core.outputExportControl.advance(handle, granted);
      if (!quantity(next.work) || next.work > granted ||
          typeof next.complete !== 'boolean' ||
          next.batch !== undefined && typeof next.batch !== 'string') {
        throw issue('InvalidGeneratedContentAdvance');
      }
      // A failed frame may already have consumed traversal work. The
      // same original Run allowance sees it before failure cleanup.
      if (chargeWork(next.work) !== true) throw issue('GeneratedContentWorkLimit');
      if (next.issue !== undefined) {
        throw Object.assign(issue('GeneratedContentResultFailed'), {cause: next.issue});
      }
      signal?.throwIfAborted();
      if (next.batch !== undefined) return next.batch;
      if (next.complete) return undefined;
      if (next.work === 0) throw issue('InvalidGeneratedContentAdvance');
      await yieldToHost();
    }
  };
  function projection(occurrence: typeof occurrences[number], publication: Publication) {
    return {control: core.publicationControl, definition: occurrence.definitionContract,
      runDefinition: publication.runDefinition, invocation: publication.invocation,
      retention: publication.retention, evidenceContext: publication.evidenceContext,
      limits: publication.contractLimits};
  }
  return Object.freeze({status: 'host-tasks-completed' as const, resultInventory: occurrences,
    publicationInventory: Object.freeze({occurrences}),
    async storePublicationResult(index: number, store: Payload[0], publication: Publication, signal?: AbortSignal) {
      signal?.throwIfAborted();
      const {occurrence, selection} = select(index, publication);
      try {
        const stored = await storeCompletedResultPublicationPayload(store,
          core.outputExportControl, undefined, index, publication.outputLimits as CheckedOutputLimits,
          projection(occurrence, publication), signal, () => begin(selection, signal), readBatch) as PublishedPayload;
        return Object.freeze({...stored, occurrence: Object.freeze({name: occurrence.name,
          task: occurrence.task, definition: occurrence.definitionContract})});
      } finally { control.resultCancel(selection); }
    },
    async retainPublicationResult<Retained extends object>(index: number, publication: Publication,
      retain: (source: Readonly<{selection: object; generation: object}>,
        ...args: Parameters<RetainPublicationPayload<Retained>>) => ReturnType<RetainPublicationPayload<Retained>>,
      signal?: AbortSignal, resource?: unknown,
      stage?: StagePublicationPayload<Readonly<{selection: object; generation: object}>, Retained>) {
      signal?.throwIfAborted();
      const {occurrence, selection} = select(index, publication);
      try {
        return await retainCompletedResultPublicationPayload(core.outputExportControl, selection, index,
          publication.outputLimits as CheckedOutputLimits, projection(occurrence, publication),
          (handle, identity) => retain({selection, generation}, handle, identity),
          signal, () => begin(selection, signal), resource, readBatch,
          stage === undefined ? undefined : (...args) => stage({selection, generation}, ...args));
      } finally { control.resultCancel(selection); }
    }});
}
