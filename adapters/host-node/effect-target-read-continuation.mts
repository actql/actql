// Target-read approval is decided before any computation begins. The durable
// Checkpoint owner retains the submission and exact installed target inventory;
// this adapter neither retries a provider call nor owns another approval ledger.
import {canonicalJson as canonicalValueJson} from '../../packages/sdk/host-port.mjs';
import {recordCheckpointApproval} from '../host-common/checkpoint-approval.mjs';
import {ExecutionAuthorizationError} from '../host-common/authorization-gate.mjs';
import {loadCheckpointRuntime} from './checkpoint-runtime.mjs';
import {EFFECT_TARGET_CONTINUATION, effectTargetReadInventory} from './effect-target-read-inventory.mjs';

import type {EffectTarget as InstalledTarget} from './client-checkpoint-admission-inputs.mjs';
import type {createAuthorizationGate} from '../host-common/authorization-gate.mjs';
import type {SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import type {CheckpointContinuationClaim, CheckpointContinuationJournal} from './client-checkpoints.mjs';
import type {EffectTarget, ReadTuple} from './effect-target-read-inventory.mjs';

type Awaitable<Value> = Value | PromiseLike<Value>;
type Authorization = ReturnType<typeof createAuthorizationGate>;
type Decision = Awaited<ReturnType<Authorization['authorize']>>;
type AuthorizeOptions = Parameters<Authorization['authorize']>[2];
type ResumeOptions = Parameters<Authorization['resume']>[2];
type Admission = NonNullable<Decision['admission']>;
type Claim = Readonly<Pick<Admission, 'intentId' | 'claimant' | 'generation'> & {
  runId: string; prepareAttemptId?: string | null;
}>;
type Journal = Pick<CheckpointContinuationJournal, 'persistCheckpoint' | 'submitResolution'>;
type CheckpointInput = Parameters<Journal['persistCheckpoint']>[0];
type TargetGate = Readonly<{
  scopeCid: string; configurationCid?: string; contextCid: string;
  assertCurrent?(): SynchronousRuntimeData;
  authorize(options?: AuthorizeOptions): Awaitable<Decision>;
  resume(options?: ResumeOptions): Awaitable<Decision>;
  current(options?: AuthorizeOptions): Awaitable<Decision>;
  close(): SynchronousRuntimeData;
  cleanup?(): SynchronousRuntimeData;
  cleanupPending?(): boolean;
}>;
type TargetBinding = Readonly<{
  version: 'actql-effect-target-read-binding/0.1'; submission: unknown;
  inventory_cid: string; targets: readonly EffectTarget[];
}>;
type Saved = Readonly<{
  version: typeof EFFECT_TARGET_CONTINUATION; run_definition_cid: string; unit_id: string;
  inventory_cid: string; targets: readonly EffectTarget[]; submission: unknown; pending_target: number;
}>;
type UncheckedSaved = Readonly<{[Key in keyof Saved]?: unknown}>;
type CheckpointView = Readonly<{
  checkpointCid: string; requiredArtifact?: Readonly<{cid: string}> | null;
  subject?: Readonly<{kind?: string; unit_id?: string}>; closure?: string;
}>;
type ClaimContext = Readonly<{
  continuation: Saved; claim: Claim; view: CheckpointView; assertCurrent(): SynchronousRuntimeData;
}>;
type Checkpoints = Readonly<{
  journal: CheckpointContinuationJournal;
  inspectEffectTargetApprovals(runId: string, runDefinitionCid: string):
    Awaitable<readonly Readonly<{view: CheckpointView; continuation: UncheckedSaved}>[]>;
  effectTargetAuthorization(input: Readonly<{
    runId: string; runDefinitionCid: string; unitId: string; declaredResults: readonly string[];
    inventoryCid: string; target: EffectTarget; continuation(): string; beforeDefer(): void;
    journalPort?: Journal; effectTargetAuthority?: TargetAuthority;
  }>): Awaitable<TargetGate>;
}>;
type TargetReadOriginal = Readonly<{checkpoint_cid: string; scope_cid?: string; unit_id?: string; approved: boolean}>;
type RetainedTargetApprovals = Readonly<{
  records(runId: string, indices: readonly number[]):
    Awaitable<readonly Readonly<{view: TargetReadOriginal; continuation: UncheckedSaved}>[]>;
  current(checkpointCid: string): boolean;
}>;
type TargetAuthority = InstalledTarget['authorization'];
type Options = Readonly<{
  checkpoints?: Checkpoints; firstTargetAuthorization?: Checkpoints['effectTargetAuthorization'];
  runId: string; runDefinitionCid: string; unitId: string;
  declaredResults: readonly string[]; submission: unknown; inventory: unknown; principalId: string;
  resume?: ClaimContext; signal?: AbortSignal; journalPort?: Journal; effectTargetAuthority?: TargetAuthority;
  allowDefer?: boolean; retainedApprovals?: RetainedTargetApprovals;
  assertCurrent?(): SynchronousRuntimeData; assertOriginalCurrent?(): SynchronousRuntimeData;
}>;


const same = (left: unknown, right: unknown) => canonicalValueJson(left, {dataKeys: true}) ===
  canonicalValueJson(right, {dataKeys: true});
const refusals = new WeakSet<object>();
export const isEffectTargetReadRefusal = (error: unknown): boolean => error !== null &&
  typeof error === 'object' && refusals.has(error);
function targetReadRefusal(code: string) {
  const error = Object.assign(new Error(code), {code});
  refusals.add(error);
  return error;
}

export function assertEffectTargetReadBinding(binding: unknown, expected?: unknown) {
  if ((binding as Partial<TargetBinding> | null | undefined)?.version !== 'actql-effect-target-read-binding/0.1' ||
      (binding as TargetBinding).submission === null || typeof (binding as TargetBinding).submission !== 'object' ||
      !Array.isArray((binding as TargetBinding).targets) || (binding as TargetBinding).targets.length === 0 ||
      !/^sha256:[0-9a-f]{64}$/u.test((binding as TargetBinding).inventory_cid ?? '') ||
      expected !== undefined && !same(binding, expected)) {
    throw targetReadRefusal('EffectTargetBindingChanged');
  }
}

type TargetReadOwner = Readonly<{
  inventoryCid: string;
  captureBinding(): TargetBinding;
  enterComputation(): void;
  prepare(): Promise<{status: 'ready'} | {status: 'waiting_checkpoint'; checkpoint: Decision['checkpoint']}>;
  authorize(tuple: ReadTuple, options?: Readonly<{signal?: AbortSignal}>): Promise<Decision>;
  close(): boolean;
  cleanup(): boolean;
  cleanupPending(): boolean;
}>;

export async function effectTargetReadContinuation(options: Options): Promise<TargetReadOwner> {
  const runtime = await loadCheckpointRuntime();
  return runtime.openEffectTargetReadContinuation(options, {
    encode: (value: unknown) => canonicalValueJson(value, {dataKeys: true}),
    bindInventory: effectTargetReadInventory,
    continuationVersion: EFFECT_TARGET_CONTINUATION,
    refusal: targetReadRefusal,
    isRefusal: isEffectTargetReadRefusal,
    rememberRefusal: (error: object) => {refusals.add(error);},
    denied: (decision: Decision) => new ExecutionAuthorizationError(decision),
    recordApproval: recordCheckpointApproval,
    resumeJournal: (checkpoints: Checkpoints, claim: Claim) => ({...checkpoints.journal,
      persistCheckpoint: (checkpoint: CheckpointInput) => checkpoints.journal.completeResume(
        claim as CheckpointContinuationClaim, {checkpoint}) as ReturnType<Journal['persistCheckpoint']>}),
  }) as Promise<TargetReadOwner>;
}
