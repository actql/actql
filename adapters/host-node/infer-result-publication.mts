// Project the checked INFER Result selections into the existing completed-Run
// publisher. The common Invocation binding retains the real completed output;
// this adapter neither creates a completion nor serializes semantic evidence.
import {retainCompletedResultPublicationPayload, storeCompletedResultPublicationPayload,
  type RetainPublicationPayload, type StagePublicationPayload} from
  '../host-common/durable-result-payload.mjs';
import {localContractLimits} from './local-publication-limits.mjs';
import {checked} from '../host-common/runtime-result.mjs';
import type {runtimeCore} from '../host-common/runtime-core.mjs';
import type {ResultOriginal} from './infer-result-custody.mjs';

type PayloadArguments = Parameters<typeof storeCompletedResultPublicationPayload>;
type ContractLimits = PayloadArguments[5]['limits'];
type Definition = ReturnType<ReturnType<typeof runtimeCore>['publicationControl']['admit']>;
type Control = PayloadArguments[5]['control'] & Readonly<{
  checkClientCompiledRunOwner(compiled: unknown, prepared: unknown): void;
  admit(kind: 'result_definition', wire: string, limits: ContractLimits): Definition;
}>;
type Operation = Readonly<{
  withResult<Result>(binding: unknown, index: number, consume: (original: ResultOriginal) => Promise<Result>,
    signal?: AbortSignal): Promise<Result>;
}>;
type Runtime = Readonly<{
  clientProgramResultCount(prepared: unknown): number;
  clientProgramInferPublicationBegin(binding: unknown, index: number): unknown;
  clientProgramInferPublicationSelection(owner: unknown): unknown;
  strategyPublicationContractJson(contract: unknown): string;
  clientProgramInferResultDefinition(selection: unknown): unknown;
  clientProgramInferResultName(selection: unknown): string;
  clientProgramResultName(prepared: unknown, index: number): string;
  clientProgramDefinitionCid(prepared: unknown): string;
  clientProgramInferResultTask(selection: unknown): number;
  clientProgramInferPublicationRelease(owner: unknown): boolean;
}>;
type Options = Readonly<{
  moon: Runtime; core: Readonly<{publicationControl: Control; outputExportControl: PayloadArguments[1]}>;
  operation: Operation; binding: unknown; compiled: Readonly<{kind: string}>; preparedProgram: unknown;
}>;
type Publication = Pick<PayloadArguments[5], 'runDefinition' | 'invocation' | 'retention' | 'evidenceContext'> &
  Readonly<{outputLimits: PayloadArguments[4]; contractLimits: ContractLimits}>;
type PublicationContext = PayloadArguments[5] & Readonly<{definition: Definition}>;

export function inferPublicationExecution({moon, core, operation, binding,
  compiled, preparedProgram}: Options) {
  const control = core.publicationControl;
  control.checkClientCompiledRunOwner(compiled, preparedProgram);
  if (compiled.kind !== 'infer' || typeof operation?.withResult !== 'function') {
    throw new TypeError('InvalidInferPublicationExecution');
  }
  const occurrences = Object.freeze(Array.from({
    length: moon.clientProgramResultCount(preparedProgram),
  }, (_, index) => {
    // Direct Results have no optional compiled transformation. The existing
    // binding-owned selection covers both direct and transformed Results.
    const owner = checked(moon.clientProgramInferPublicationBegin(binding, index));
    try {
      const selection = moon.clientProgramInferPublicationSelection(owner);
      const definitionContract = control.admit('result_definition',
        moon.strategyPublicationContractJson(
          moon.clientProgramInferResultDefinition(selection)), localContractLimits);
      const name = moon.clientProgramInferResultName(selection);
      const definition = JSON.parse(definitionContract.wire);
      if (name !== moon.clientProgramResultName(preparedProgram, index) ||
          definition.program_definition_cid !==
            moon.clientProgramDefinitionCid(preparedProgram)) {
        throw new TypeError('ForeignInferPublicationResult');
      }
      return Object.freeze({name,
        task: moon.clientProgramInferResultTask(selection), definitionContract});
    } finally {
      moon.clientProgramInferPublicationRelease(owner);
    }
  }));
  function withResult<Result>(index: number, publication: Publication, signal: AbortSignal | undefined,
    use: (original: ResultOriginal, context: PublicationContext) => Promise<Result>) {
    if (!Number.isSafeInteger(index) || occurrences[index] === undefined) {
      throw new TypeError('InvalidInferPublicationResult');
    }
    const occurrence = occurrences[index];
    return operation.withResult(binding, index, original => {
      const {selection} = original;
      const definition = control.admit('result_definition',
        moon.strategyPublicationContractJson(moon.clientProgramInferResultDefinition(selection)),
        publication.contractLimits);
      if (definition.identity !== occurrence.definitionContract.identity ||
          moon.clientProgramInferResultName(selection) !== occurrence.name ||
          moon.clientProgramInferResultTask(selection) !== occurrence.task) {
        throw new TypeError('ForeignInferPublicationResult');
      }
      return use(original, {control, definition, runDefinition: publication.runDefinition,
        invocation: publication.invocation, retention: publication.retention,
        evidenceContext: publication.evidenceContext, limits: publication.contractLimits});
    }, signal);
  }
  return Object.freeze({status: 'host-tasks-completed' as const,
    resultInventory: occurrences,
    publicationInventory: Object.freeze({occurrences}),
    async storePublicationResult(index: number, store: PayloadArguments[0], publication: Publication, signal?: AbortSignal) {
      return withResult(index, publication, signal, async ({storeExport}, context) => {
        const stored = await storeCompletedResultPublicationPayload(store,
          core.outputExportControl, undefined, index, publication.outputLimits, context, signal, storeExport);
        const occurrence = occurrences[index];
        return Object.freeze({...stored, occurrence: Object.freeze({
          name: occurrence.name, task: occurrence.task, definition: context.definition})});
      });
    },
    async retainPublicationResult<Retained extends object>(index: number, publication: Publication,
      retain: (source: Readonly<{infer: object}>,
        ...args: Parameters<RetainPublicationPayload<Retained>>) => ReturnType<RetainPublicationPayload<Retained>>,
      signal?: AbortSignal, resource?: unknown, stage?: StagePublicationPayload<Readonly<{infer: object}>, Retained>) {
      return withResult(index, publication, signal, ({owner, storeExport}, context) =>
        retainCompletedResultPublicationPayload(core.outputExportControl, owner, index,
          publication.outputLimits, context, (handle, identity) => retain({infer: owner}, handle, identity),
          signal, (_, result, limits) => storeExport(undefined, result, limits), resource, undefined,
          stage === undefined ? undefined : (...args) => stage({infer: owner}, ...args)));
    },
  });
}
