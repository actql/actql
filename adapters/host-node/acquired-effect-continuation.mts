// Connect original Node capabilities to the Source Read owner.
import {runtimeTriple} from '../host-common/compiler-binding.generated.mjs';
import {canonicalJson} from '../../packages/sdk/host-port.mjs';
import {checked} from '../host-common/runtime-result.mjs';
import {recordCheckpointApproval, checkpointApprovalFacts} from '../host-common/checkpoint-approval.mjs';
import {ExecutionAuthorizationError} from '../host-common/authorization-gate.mjs';
import {refusedEffectPreparation} from '../host-common/effect-preparation-result.mjs';
import {loadCheckpointRuntime} from './checkpoint-runtime.mjs';
import {validInstallationBinding} from './ordinary-source-binding.mjs';

import type {CheckpointRuntime} from './checkpoint-runtime.mjs';
import type {createAuthorizationGate} from '../host-common/authorization-gate.mjs';
import type {CapturedOccurrence} from './client-checkpoint-admission-inputs.mjs';
import type {CheckpointContinuationJournal} from './client-checkpoints.mjs';
import type {SynchronousRuntimeData} from '../host-common/runtime-result.mjs';

type Awaitable<Value> = Value | PromiseLike<Value>;
type Authorization = ReturnType<typeof createAuthorizationGate>;
type Scope = Parameters<Authorization['authorize']>[1];
type Decision = Awaited<ReturnType<Authorization['authorize']>>;
type AuthorizationOptions = Parameters<Authorization['authorize']>[2];
type ResumeOptions = Parameters<Authorization['resume']>[2];
type Journal = CheckpointContinuationJournal;
type Admission = NonNullable<Decision['admission']>;
type Claim = Readonly<Pick<Admission, 'intentId' | 'claimant' | 'generation'> & {
  runId: string; prepareAttemptId?: string | null;
}>;
type Occurrence = Readonly<{stage: number; input: number; task: number; computeTask?: number}>;
type InstallationBinding = typeof validInstallationBinding extends (value: unknown) => value is infer Binding ? Binding : never;
type SourceScope = Occurrence & Readonly<{
  checkedSource: CapturedOccurrence['checkedSource']; readTuple: Scope; physicalBinding: unknown; physicalPolicy?: unknown;
  installationBinding?: InstallationBinding;
}>;
type PreparedSource = Readonly<{
  occurrence: Occurrence; checkedSource: CapturedOccurrence['checkedSource']; readTuple: Scope; physicalBinding: unknown; physicalPolicy?: unknown;
}>;
type Preparation = Readonly<{checkedOwner: unknown; requestIdentity: unknown}>;
type Retention = Readonly<{requirement?: unknown; capacity: unknown; referenceIssuer?: unknown; wholeInput?: boolean}>;
type SourceAdapter = Readonly<{
  ordinaryRecoveryBinding?(prepared: PreparedSource, original: Preparation & Readonly<{occurrence: Occurrence}>): unknown;
  retainedCapture(prepared: PreparedSource): Retention;
}>;
type Source = Readonly<{occurrence: Occurrence; preparedSource: PreparedSource; adapter: SourceAdapter}>;
// The resumed Source decision projects the exact read scope. The Checkpoint
// still carries the principal separately in the original decision's facts.
type SourceDecision = Omit<Decision, 'tuple'> & Readonly<{tuple: Scope}>;
type ReadAddress = Readonly<{sourceRef?: string; connection?: string; resource?: string}>;
type SourceAccess = ReadAddress & Readonly<{authorization: Readonly<{
  authorize(...args: Parameters<Authorization['authorize']>): Promise<SourceDecision>;
}>}>;
type CurrentSourceAccess<Access extends SourceAccess> = Readonly<Pick<Access, Extract<keyof Access, keyof ReadAddress>> & {
  authorization: SourceAccess['authorization'];
  assertCurrent(): void;
}>;
type View = Readonly<{
  kind: string; prepareAttemptId: string | null; runId: string; runDefinitionCid: string; checkpointCid?: string;
}>;
type SavedContinuation = Readonly<{
  version: string; run_definition_cid: string; unit_id: string; submission: unknown; pending_task: number | null;
  capture_started_at: string | null; capture_completed_at: string | null;
  sources: readonly Readonly<{scope: SourceScope; capture_cid?: string}>[];
}>;
type Restoration = Readonly<{view: View; continuation: SavedContinuation}>;
type Resume = Restoration & Readonly<{
  view: View & Readonly<{checkpointCid: string}>;
  active: boolean; claim: Claim; assertCurrent(): void;
}>;
type Gate = Readonly<{
  scopeCid?: string;
  authorize(options?: AuthorizationOptions): Awaitable<Decision>;
  resume(options?: ResumeOptions): Awaitable<Decision>;
  assertCurrent(): SynchronousRuntimeData;
  close(): boolean;
}>;
type Checkpoints = SourceCaptureStore & Readonly<{
  journal: Journal;
  computationSourceAuthorization(options: Readonly<{
    runId: string; runDefinitionCid: string; unitId: string; occurrence: SourceScope; declaredResults: readonly string[];
    beforeDefer(): Promise<void>; continuation(): Promise<string>; journalPort?: Journal;
  }>): Awaitable<Gate>;
}>;
export type OpenedSourceCaptures = Readonly<{
  references: readonly string[];
  read(index: number, maxBytes: number): Awaitable<Buffer>;
}>;
export type SourceCaptureStore = Readonly<{
  retainComputationSource(runId: string, runDefinitionCid: string, wire: string): Awaitable<string>;
  retireComputationSources(runId: string): Awaitable<unknown>;
  openComputationSources(view: View): Awaitable<OpenedSourceCaptures>;
}>;
type OriginalInput = Readonly<{version: string; schema_cid: string; rows_cid: string; rows: readonly string[]}>;
type RecordBase = Readonly<{
  version: string; run_definition_cid: string; scope: SourceScope; acquisition: unknown; binding: string;
  source_evidence_wire: string; checkpoint_cid?: string; earlier_checkpoint_cids?: readonly string[];
  capture_started_at: string; capture_completed_at: string;
}>;
type CaptureRecord = RecordBase & Readonly<{
  input_kind?: string; source_identity?: unknown; schema_cid?: unknown; rows_cid?: unknown; rows: unknown;
  requirement_cid?: string; descriptor?: string; original_input?: OriginalInput | null;
}>;
type Capture = Readonly<{
  inputKind?: string; requirement?: unknown; acquisition?: unknown;
  capture: Readonly<{source(): unknown; originalRead?(): unknown}>;
}>;
type RestoredCapture = Capture & Readonly<{
  identity: unknown; logicalInput: unknown; wholeCapacity?: unknown; capturedSource: unknown;
  checkedSource: unknown; occurrence: Occurrence;
  capture: Readonly<{
    originalRead(): unknown; originalCapturedInput?(): unknown; retainTask(dag: unknown, task: number): unknown;
    close(): Promise<void>;
  }>;
  close(): Promise<void>;
}>;
type OriginalInputTuple = ReturnType<typeof runtimeTriple<string, string, readonly string[]>>;
type Runtime = Readonly<{
  clientProgramExportWholeSourceCapture(source: unknown, capacity: unknown, binding: string): unknown;
  clientProgramExportSourceCapture(source: unknown, requirement: unknown, binding: string): unknown;
  clientProgramExportQuerySourceOriginalRead(read: unknown, requirement: unknown): unknown;
  clientProgramSourceCaptureExportRequirement(exported: unknown): string;
  clientProgramSourceCaptureExportDescriptor(exported: unknown): string;
  clientProgramSourceCaptureExportRows(exported: unknown): readonly string[];
  clientProgramEffectAcquisitionCount(prepared: unknown): number;
  clientProgramRestoreWholeSourceCapture(capacity: unknown, binding: string, savedBinding: string,
    savedIdentity: readonly string[], schemaCid: string, rowsCid: string, rows: readonly string[],
    ledger: unknown, custodyAvailable: () => boolean, referenceIssuer: unknown): unknown;
  clientProgramRestoreSourceCapture(requirement: unknown, requirementCid: string, binding: string, savedBinding: string,
    descriptor: string, rows: readonly string[], ledger: unknown, capacity: unknown, custodyAvailable: () => boolean,
    referenceIssuer: unknown, original: OriginalInputTuple | undefined): unknown;
  clientProgramSourceCaptureSource(owner: unknown): unknown;
  clientProgramCapturedTaskSourceMatches(prepared: unknown, capturedSource: unknown, task: number): boolean;
  clientProgramIdentifyWholeCapturedSourceRelation(source: unknown, capacity: unknown): unknown;
  clientProgramIdentifyWholeCapturedEffectSourceRelation(source: unknown, capacity: unknown): unknown;
  clientProgramIdentifyQueryCapturedSourceRelation(source: unknown, requirement: unknown): unknown;
  clientProgramIdentifyQueryCapturedEffectSourceRelation(source: unknown, requirement: unknown): unknown;
  clientProgramIssueWholeSourceInputLogical(prepared: unknown, source: unknown, identity: unknown, capacity: unknown): unknown;
  clientProgramIssueEffectWholeSourceInputLogical(prepared: unknown, source: unknown, identity: unknown, capacity: unknown): unknown;
  clientProgramIssueCapturedTaskSourceLogical(prepared: unknown, source: unknown, identity: unknown, requirement: unknown, task: number): unknown;
  clientProgramEffectIssueCapturedSourceLogicalAt(prepared: unknown, source: unknown, identity: unknown, requirement: unknown, task: number): unknown;
  clientProgramCloseSourceCapture(owner: unknown, quantum?: number): boolean;
  clientProgramSourceCaptureOriginalRead(owner: unknown): unknown;
  clientProgramRestoredWholeSourceCaptureInput(owner: unknown): unknown;
  clientProgramSourceCaptureRetainInput(owner: unknown, dag: unknown, task: number): unknown;
  clientProgramSourceCaptureRetainTask(owner: unknown, dag: unknown, task: number): unknown;
}>;
type Definition = Readonly<{identity: string; wire: string}>;
type Options = Readonly<{
  checkpoints?: Checkpoints; sourceCaptures?: SourceCaptureStore; moon: Runtime;
  authorizeSource?: Checkpoints['computationSourceAuthorization'];
  sourceApprovalCurrent?(checkpointCid: string, scopeCid: string): boolean;
  acquired: Readonly<{
    kind?: string; prepared: unknown; requestIdentity: unknown; runDefinition: Definition;
    control: Readonly<{runDefinitionRunId(definition: Definition): string}>;
  }>;
  submission: unknown; declaredResults: readonly string[]; principalId: string; unitId: string;
  resume?: Resume; restore?: Restoration; signal?: AbortSignal; currentRun?(): boolean;
  assertUpdateSelectionCurrent?(): SynchronousRuntimeData;
  assertContinuationCurrent?(): SynchronousRuntimeData;
}>;


type SourceReadOwner = Readonly<{
  restoringModel: boolean;
  nextJournal: Journal | undefined;
  accessFor<Access extends SourceAccess>(base: Access, occurrence: Occurrence): CurrentSourceAccess<Access>;
  prepared(sources: readonly Source[]): Promise<void>;
  beforeRead(source: Source): Promise<
    {retained: CaptureRecord; waiting?: never; enter?: never} |
    {waiting: Decision['checkpoint']; retained?: never; enter?: never} |
    {enter(): void; waiting?: never; retained?: never}>;
  restore(source: Source, record: CaptureRecord, ledger: unknown):
    {captured: RestoredCapture; sourceEvidenceWire: string};
  captured(source: Source, capture: Capture, evidence: string, started: string, completed: string,
    originalApproval?: SourceDecision): Promise<void>;
  retainAll(): Promise<SavedContinuation>;
  times(): {captureStartedAt: string | undefined; captureCompletedAt: string | undefined};
  close(): Promise<void>;
}>;

export function openAcquiredSourceRead(options: Options, runtime: CheckpointRuntime): SourceReadOwner | undefined {
  return runtime.openAcquiredSourceReadContinuation(options, {
    encode: canonicalJson,
    refusal: (code: string) => Object.assign(new Error(code), {code}),
    selection_changed: () => refusedEffectPreparation(Object.assign(
      new Error('InstalledEffectOriginalSelectionChanged'), {code: 'InstalledEffectOriginalSelectionChanged'})),
    denied: (decision: Decision) => new ExecutionAuthorizationError(decision),
    approval_facts: checkpointApprovalFacts,
    record_approval: recordCheckpointApproval,
    installation_binding_valid: validInstallationBinding,
    checked,
  }) as SourceReadOwner | undefined;
}

export function acquiredEffectContinuation(options: Options & {sourceCaptures: SourceCaptureStore}): Promise<SourceReadOwner>;
export function acquiredEffectContinuation(options: Options): Promise<SourceReadOwner | undefined>;
export async function acquiredEffectContinuation(options: Options): Promise<SourceReadOwner | undefined> {
  if (options.sourceCaptures === undefined && options.checkpoints === undefined) return undefined;
  return openAcquiredSourceRead(options, await loadCheckpointRuntime());
}
