// Effect admission and compiler types shared with the installed Host.
import type {runtimeCore} from '../host-common/runtime-core.mjs';
import type {WireRunRef} from '../../packages/client-wire/index.js';
import type {installUpdateTargetOriginals} from './installed-update-originals.mjs';

export type RunDefinition = Readonly<{name: 'run_definition'; identity: string; wire: string}>;
export type ResultPolicy = Readonly<{kind: 'data_policy'; cid: string; wire: string}>;
type PublicationControl = ReturnType<typeof runtimeCore>['publicationControl'];
export type Runtime = Readonly<{
    clientRequestAuthorityScopeCid(identity: unknown): string;
    clientRequestCallerId(identity: unknown): string;
    clientProgramEffectTargetSelections?(prepared: unknown): string | undefined;
    clientProgramEffectTargetSelectionOriginal?(prepared: unknown): readonly unknown[];
    clientProgramEffectCompilationIssueCode(result: unknown): string | undefined;
    clientProgramEffectRunStartCurrent(allowed: unknown, definition: unknown, now: string): boolean;
    clientProgramEffectAcquisitionCount(prepared: unknown): number;
    clientProgramEffectSerializationOccurrences?(prepared: unknown): readonly unknown[];
    clientProgramCompileLocalEffectsWithSourceFreePolicyBody(prepared: unknown, cid: string, wire: string,
      bytes: number, nodes: number, depth: number): unknown;
    clientProgramCompileLocalEffects(prepared: unknown): unknown;
    clientProgramCompileLocalEffectsWithInfer(prepared: unknown, infer: unknown): unknown;
    clientProgramCompileLocalEffectsWithInfers(prepared: unknown, infers: readonly unknown[]): unknown;
    clientProgramEffectRequestIdentity(prepared: unknown, authorityScopeCid: string, requestId: string, intentCid: string): unknown;
    clientProgramSourceFreeInputIntentCid(): string;
    clientSubmittedIntentEffectCompatible(intent: unknown, prepared: unknown): boolean;
    clientSubmittedIntentRequestsCommitStop(intent: unknown): boolean;
    clientProgramIssueAllowedEffectRun(compilation: unknown, executionContextCid: string,
      hostPolicyCid: string, expiresAt: string): unknown;
    clientProgramIssueEffectRunDefinition(allowed: unknown, namespace: string, runId: string,
      createdAt: string, expiresAt: string): unknown;
    clientProgramEffectCompilationResultNames(compilation: unknown): readonly string[];
    clientProgramAllowedEffectRunPrepared(allowed: unknown): unknown;
    clientProgramAllowedEffectRunAuthorization(allowed: unknown): unknown;
    clientProgramAdmitAllowedEffectRun(compilation: unknown, preparedEvidence: unknown, authorization: unknown): unknown;
    clientProgramBindCompiledEffectRun(prepared: unknown, allowed: unknown, definition: unknown): unknown;
    strategyPublicationContractIdentity(contract: unknown): string;
    strategyPublicationContractJson(contract: unknown): string;
    strategyRunEvidenceJson(original: unknown): string;
    strategyRunEvidenceAdmit(name: string, wire: string, bytes: number, nodes: number, depth: number): unknown;
    strategyPublicationAdmit(name: 'run_definition', wire: string, bytes: number, nodes: number, depth: number): unknown;
  }>;
type UpdateOriginals = ReturnType<typeof installUpdateTargetOriginals>;
export type UpdateSelection = Partial<Pick<ReturnType<UpdateOriginals['restoreRun']>,
  'updateTargetSelections' | 'assertUpdateSelectionCurrent'>>;
export type QueryTime = Readonly<{queryTimePreparation?: unknown; queryTime?: unknown}>;
export type Policy = Readonly<{createdAt: string; expiresAt: string; executionContextCid: string; hostPolicyCid: string}>;
export type DefinitionFacts = Readonly<{prepared: unknown; identity: unknown; compilation: unknown; allowed: unknown; definition: unknown;
  runDefinition: RunDefinition; queryTimePreparation?: unknown; modelCompiled?: unknown; resultPolicyOriginal?: ResultPolicy}>;
export type InitialPreparation = Pick<DefinitionFacts, 'prepared' | 'identity' | 'compilation' | 'allowed' | 'definition' |
  'queryTimePreparation' | 'modelCompiled'>;
export type PreparationResponse = (Partial<InitialPreparation> & Readonly<{then?: unknown}>) | null | undefined;
type EffectSubmissionOriginal = Readonly<{intent: unknown; referenceWire: string; assertCurrent(): void}>;
export type EffectExecutionFacts = Omit<DefinitionFacts, 'prepared'> & QueryTime & UpdateSelection & Readonly<{
  prepared: object; ref: WireRunRef; owner: unknown; originalSubmittedIntent?: EffectSubmissionOriginal;
  preparedExecution?: unknown; signal?: AbortSignal;
}>;
export type EffectDefinitionPreparation = (input: DefinitionFacts) => PreparationResponse;
export type EffectResultPolicy = (prepared: unknown) => ResultPolicy | undefined;
export type EffectCompilerInstallation = Readonly<{
  moon: Runtime;
  control: Pick<PublicationControl, 'originalCheckedClientEffectPublication'>;
  now(): string;
  validateInstallation?(input: Pick<DefinitionFacts, 'prepared' | 'compilation'>): unknown;
  updateTargetOriginals?: UpdateOriginals;
  inferPlanFor?(prepared: unknown): unknown;
  resultPolicyOriginalFor?: EffectResultPolicy;
}>;
