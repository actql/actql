// Effect admission and compiler types shared with the installed Host.
import type {runtimeCore} from '../host-common/runtime-core.mjs';
import type {issuedEffectSetReceiptWires} from '../host-common/effect-receipt-custody.mjs';
import type {WireConnection, WireRunRef, WireRunState} from '../../packages/client-wire/index.js';
import type {openClientRequestJournal} from './client-request-journal.mjs';
import type {installUpdateTargetOriginals} from './installed-update-originals.mjs';

type Journal = Pick<ReturnType<typeof openClientRequestJournal>, 'admitOrLookupDefinition' | 'resolveDefinition' |
  'lookupDefinition' | 'lookupRunDefinition' | 'lookupSubmittedIntent' | 'reserveDispatch' | 'reservePhysicalStart' |
  'originalSubmittedIntent' | 'recordReconciliationState' | 'lookupReconciliationState' | 'markPreDispatchFailure'>;
type DefinitionOptions = Parameters<Journal['admitOrLookupDefinition']>[1];
export type Retained = NonNullable<ReturnType<Journal['resolveDefinition']>>;
export type RunDefinition = NonNullable<Retained['runDefinition']>;
type AdmissionMaterial = NonNullable<Retained['runAdmissionEvidence']>;
type OriginalIntent = ReturnType<Journal['originalSubmittedIntent']>;
export type Publication = Parameters<Journal['admitOrLookupDefinition']>[3] &
  Pick<ReturnType<typeof runtimeCore>['publicationControl'], 'effectReconciliationRunState' |
    'adoptCheckedClientEffectInferRun' | 'originalCheckedClientEffectPublication'>;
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
  }> & Parameters<Journal['admitOrLookupDefinition']>[2] & Parameters<Journal['lookupSubmittedIntent']>[2] &
  Parameters<Journal['originalSubmittedIntent']>[2] & Parameters<Journal['reserveDispatch']>[2] &
  Parameters<Journal['reservePhysicalStart']>[2] & Parameters<Journal['lookupDefinition']>[1];
type MaybePromise<Value> = Value | PromiseLike<Value>;
export type ResultPolicy = NonNullable<AdmissionMaterial['resultPolicyOriginal']>;
type UpdateOriginals = ReturnType<typeof installUpdateTargetOriginals>;
type ReserveOriginal = Parameters<UpdateOriginals['captureRun']>[1];
export type CapturedPrepared = Parameters<UpdateOriginals['validatePreparedOriginal']>[2];
export type UpdateSelection = Partial<Pick<ReturnType<UpdateOriginals['restoreRun']>,
  'updateTargetSelections' | 'assertUpdateSelectionCurrent'>>;
export type RetainedUpdateMaterial = Parameters<UpdateOriginals['restoreRun']>[0];
export type RunUpdateEvidence = Parameters<UpdateOriginals['validateRun']>[0]['evidence'];
export type QueryTime = Readonly<{queryTimePreparation?: unknown; queryTime?: unknown}>;
export type Policy = Readonly<{createdAt: string; expiresAt: string; executionContextCid: string; hostPolicyCid: string}>;
export type Accept = Readonly<{prepared: unknown; authorityScopeCid: string; requestId: string; namespaceId: string;
  principalId: string; connection: WireConnection; lookupExpiresAt: string; submission?: DefinitionOptions['submission']}>;
type RequestFacts = Pick<Accept, 'prepared' | 'authorityScopeCid' | 'requestId'>;
type AcceptFacts = RequestFacts & Pick<Accept, 'namespaceId' | 'principalId' | 'connection'>;
type StartAuthority = Pick<Accept, 'namespaceId' | 'principalId' | 'connection'> &
  Readonly<{ref: WireRunRef; runDefinition: RunDefinition}>;
export type DefinitionFacts = Readonly<{prepared: unknown; identity: unknown; compilation: unknown; allowed: unknown; definition: unknown;
  runDefinition: RunDefinition; queryTimePreparation?: unknown; modelCompiled?: unknown; resultPolicyOriginal?: ResultPolicy}>;
export type InitialPreparation = Pick<DefinitionFacts, 'prepared' | 'identity' | 'compilation' | 'allowed' | 'definition' |
  'queryTimePreparation' | 'modelCompiled'>;
export type PreparationResponse = (Partial<InitialPreparation> & Readonly<{then?: unknown}>) | null | undefined;
export type Compile = (() => unknown) & {initialOriginal?: InitialPreparation};
export type Owner = Pick<Accept, 'prepared' | 'namespaceId' | 'principalId' | 'connection'> &
  Readonly<{identity: unknown; compile: Compile; requiresQueryTime: boolean}>;
export type Restore = Pick<Owner, 'prepared' | 'identity' | 'namespaceId'> &
  Readonly<{ref: WireRunRef; originalSubmittedIntent?: OriginalIntent}>;
export type StartOptions = Readonly<{beforePhysicalStart?(): unknown; started?(): unknown; signal?: AbortSignal}>;
type ReceiptSet = Parameters<typeof issuedEffectSetReceiptWires>[0];
export type Reconciliation = Readonly<{issuedSet: ReceiptSet; ledger: unknown; preview: object; updatedAt?: string}>;
type ExecutionFacts = Omit<DefinitionFacts, 'prepared'> & QueryTime & UpdateSelection & Readonly<{
  prepared: object; ref: WireRunRef; owner: unknown; originalSubmittedIntent?: OriginalIntent; preparedExecution?: unknown; signal?: AbortSignal;
}>;
export type EvidenceReader = (maxOptionalBytes?: number) => AdmissionMaterial | undefined;
export type Installation<Value> = Readonly<{moon: Runtime; publicationControl?: Publication; journal: Journal;
  authorizeRequest(input: AcceptFacts): MaybePromise<Policy | null | undefined>;
  authorizeRunStart(input: StartAuthority): MaybePromise<boolean>;
  prepareExecution?(input: ExecutionFacts): unknown;
  execute(input: ExecutionFacts): MaybePromise<Value>;
  prepareDefinition?(input: DefinitionFacts): PreparationResponse;
  captureDefinitionExplanation?(input: DefinitionFacts, evidence: EvidenceReader, hasIntent: boolean):
    Readonly<{ticket: unknown; evidence?: AdmissionMaterial}> | undefined;
  assertRequestedStopAvailable?(): unknown;
  requestIdentityFor?(input: RequestFacts): unknown;
  inferPlanFor?(prepared: unknown): unknown;
  modelPlanBindingsFor?(prepared: unknown, compiled: unknown, definition: RunDefinition): AdmissionMaterial['modelPlanBindings'];
  resultPolicyOriginalFor?(prepared: unknown): ResultPolicy | undefined;
  validateInstallation?(input: Pick<DefinitionFacts, 'prepared' | 'compilation'>): unknown;
  updateTargetOriginals?: UpdateOriginals;
  reserveOriginal?: ReserveOriginal;
  localPolicySigning?: boolean;
  now?: () => string;
}>;

export type EffectCompilerInstallation = Pick<Installation<unknown>, 'moon' | 'validateInstallation' |
  'updateTargetOriginals' | 'inferPlanFor' | 'resultPolicyOriginalFor'> &
  Readonly<{control: Publication; now(): string}>;
