// Target-read approval is decided before any computation begins. The durable
// Checkpoint owner retains the submission and exact installed target inventory;
// this adapter neither retries a provider call nor owns another approval ledger.
import {canonicalJson as canonicalValueJson} from '../../packages/sdk/host-port.mjs';
import {recordCheckpointApproval} from '../host-common/checkpoint-approval.mjs';
import {ExecutionAuthorizationError} from '../host-common/authorization-gate.mjs';
import {EFFECT_TARGET_CONTINUATION, effectTargetReadInventory} from
  './effect-target-read-inventory.mjs';

import type {EffectTarget as InstalledTarget} from './client-checkpoint-admission-inputs.mjs';
import type {createAuthorizationGate} from '../host-common/authorization-gate.mjs';
import type {SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import type {EffectAuthorizationJournal} from './client-checkpoints.mjs';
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
type Journal = Pick<EffectAuthorizationJournal, 'persistCheckpoint' | 'submitResolution'>;
type CheckpointInput = Parameters<Journal['persistCheckpoint']>[0];
type ResumeClaim = Pick<Claim, 'intentId' | 'claimant' | 'generation'> & (
  Readonly<{runId: string; prepareAttemptId?: never}> |
  Readonly<{runId?: never; prepareAttemptId: string}>);
type TargetJournal = Journal & Readonly<{
  committedApprovalAt(checkpointCid: string): Readonly<{current: boolean}>;
  completeResume(claim: ResumeClaim, outcome: Readonly<{checkpoint: CheckpointInput}>): unknown;
}>;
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
type EarlierCleanup = Readonly<{
  status(): Readonly<{pending: boolean}>;
  retry(): unknown;
}>;
type AttachedFailure = {
  code?: unknown; cleanupHandle?: EarlierCleanup; cleanupPending?: boolean;
};
type State = {
  target: EffectTarget;
  gate?: TargetGate; released?: boolean; closeAttempted?: boolean;
  recorded?: boolean; checkpointCid?: string; admission?: Admission;
  decision?: Pick<Decision, 'action' | 'basis'>;
};
type Checkpoints = Readonly<{
  journal: TargetJournal;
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
const fail: (code: string) => never = code => {
  const error = Object.assign(new Error(code), {code});
  refusals.add(error);
  throw error;
};
const awaitingApproval = (decision: Decision) => decision.action === 'unsupported' &&
  decision.basis === 'delegate' && ['decision_function_not_configured',
    'checkpoint_journal_not_configured'].includes(decision.reason!);

export function assertEffectTargetReadBinding(binding: unknown, expected?: unknown) {
  if ((binding as Partial<TargetBinding> | null | undefined)?.version !== 'actql-effect-target-read-binding/0.1' ||
      (binding as TargetBinding).submission === null || typeof (binding as TargetBinding).submission !== 'object' ||
      !Array.isArray((binding as TargetBinding).targets) || (binding as TargetBinding).targets.length === 0 ||
      !/^sha256:[0-9a-f]{64}$/u.test((binding as TargetBinding).inventory_cid ?? '') ||
      expected !== undefined && !same(binding, expected)) {
    fail('EffectTargetBindingChanged');
  }
}

export async function effectTargetReadContinuation({checkpoints, firstTargetAuthorization, runId,
  runDefinitionCid, unitId, declaredResults, submission, inventory,
  principalId, resume, signal, journalPort, effectTargetAuthority,
  allowDefer = true, retainedApprovals, assertCurrent = () => {}, assertOriginalCurrent}: Options) {
  const openTargetAuthorization = firstTargetAuthorization ?? checkpoints?.effectTargetAuthorization;
  if (openTargetAuthorization === undefined || (resume !== undefined && checkpoints === undefined)) {
    fail('EffectTargetCheckpointUnavailable');
  }
  submission = JSON.parse(canonicalValueJson(submission, {dataKeys: true}));
  const bound = effectTargetReadInventory(inventory);
  const states = bound.targets.map((target): State => ({target}));
  assertOriginalCurrent?.();
  const savedRecords = retainedApprovals !== undefined
    ? await retainedApprovals.records(runId, states.map(state => state.target.index))
    : firstTargetAuthorization === undefined
      ? (await checkpoints!.inspectEffectTargetApprovals(runId, runDefinitionCid)).map(({view, continuation}) => ({
        view: {checkpoint_cid: view.checkpointCid, scope_cid: view.requiredArtifact?.cid,
          unit_id: view.subject?.unit_id, approved: view.closure === 'resolved'}, continuation,
      })) : [];
  assertOriginalCurrent?.();
  let live = true;
  let ready = false;
  let pendingTarget: number | undefined;
  let entered = false;
  const cleanupPending = () => states.some(state =>
    state.gate !== undefined && !state.released);
  const close = () => {
    // Revoke further use immediately, independently of physical completion.
    live = false;
    let failure: unknown;
    for (const state of states) {
      if (state.gate === undefined || state.released) continue;
      try {
        // Close-only gates must close synchronously and remain retryable on
        // false/throw. Full gates retain their existing cleanup owner.
        const recover = state.closeAttempted &&
          typeof state.gate.cleanup === 'function';
        state.closeAttempted = true;
        const result = recover ? state.gate.cleanup!() : state.gate.close();
        state.released = result !== false &&
          (typeof state.gate.cleanupPending !== 'function' ||
            state.gate.cleanupPending() === false);
      } catch (error) { failure ??= error; }
    }
    if (failure !== undefined) throw failure;
    return !cleanupPending();
  };
  const approvalCurrent = (checkpointCid: string) => {
    if (retainedApprovals !== undefined) return retainedApprovals.current(checkpointCid);
    try { return checkpoints!.journal.committedApprovalAt(checkpointCid).current === true; }
    catch (error) {
      if ((error as AttachedFailure | null | undefined)?.code === 'ResolutionNotCommitted') fail('ResolutionNotCommitted');
      throw error;
    }
  };
  const current = () => {
    if (!live) fail('EffectTargetReadOwnerClosed');
    signal?.throwIfAborted();
    assertCurrent();
    if (assertOriginalCurrent !== undefined) {
      for (const state of states) {
        if (state.gate === undefined) continue;
        if (typeof state.gate.assertCurrent !== 'function') {
          fail('EffectTargetReadOwnerClosed');
        }
        const result = state.gate.assertCurrent();
        if (typeof (result as {then?: unknown} | null | undefined)?.then === 'function') {
          void Promise.resolve(result).catch(() => {});
          fail('EffectTargetReadOwnerClosed');
        }
      }
    }
    resume?.assertCurrent();
  };
  const scopeCurrent = (state: State) => {
    current();
    if (state.checkpointCid !== undefined && !approvalCurrent(state.checkpointCid)) {
      fail('ApprovalExpired');
    }
  };
  const continuation = () => canonicalValueJson({version: EFFECT_TARGET_CONTINUATION,
    run_definition_cid: runDefinitionCid, unit_id: unitId,
    submission, inventory_cid: bound.inventoryCid, targets: bound.targets,
    pending_target: pendingTarget}, {dataKeys: true});
  const validate: (saved: UncheckedSaved) => asserts saved is Saved = saved => {
    if (saved?.version !== EFFECT_TARGET_CONTINUATION ||
        saved.run_definition_cid !== runDefinitionCid || saved.unit_id !== unitId ||
        saved.inventory_cid !== bound.inventoryCid || !same(saved.targets, bound.targets) ||
        !same(saved.submission, submission) || !Number.isSafeInteger(saved.pending_target) ||
        states[saved.pending_target as number] === undefined) fail('EffectTargetBindingChanged');
  };
  if (resume !== undefined) validate(resume.continuation);
  const port = resume === undefined ? journalPort : {...checkpoints!.journal,
    persistCheckpoint: (checkpoint: CheckpointInput) => checkpoints!.journal.completeResume(
      resume.claim as ResumeClaim,
      {checkpoint}) as ReturnType<Journal['persistCheckpoint']>,
  };
  try {
    for (const state of states) {
      assertOriginalCurrent?.();
      state.gate = await openTargetAuthorization({runId,
        runDefinitionCid, unitId, declaredResults, inventoryCid: bound.inventoryCid,
        target: state.target, continuation,
        ...(effectTargetAuthority === undefined ? {} : {effectTargetAuthority}),
        beforeDefer() {
          current();
          if (!allowDefer) fail('EffectTargetReadRepeatDeferralUnsupported');
          pendingTarget = state.target.index;
        },
        ...(port === undefined ? {} : {journalPort: port}),
      });
      assertOriginalCurrent?.();
    }
    for (const {view, continuation: saved} of savedRecords) {
      validate(saved);
      const state = states[saved.pending_target];
      if (view.scope_cid !== state.gate!.scopeCid ||
          view.unit_id !== unitId || state.recorded === true) {
        fail('EffectTargetBindingChanged');
      }
      state.recorded = true;
      if (view.approved) {
        // Currency and committed approval are checked below. A rejection is
        // never interpreted as permission, including after process restart.
        if (!approvalCurrent(view.checkpoint_cid)) fail('ApprovalExpired');
        state.checkpointCid = view.checkpoint_cid;
      }
    }
  } catch (error) {
    const errors: unknown[] = [];
    try { close(); } catch (failure) { errors.push(failure); }
    if (!cleanupPending()) throw error;
    // Construction has no returned owner. Transfer this same closure through
    // the dispatch owner's existing cleanup-handle protocol. Keep any cleanup
    // responsibility already attached to the primary construction failure.
    const earlier = (error as AttachedFailure | null | undefined)?.cleanupHandle;
    let earlierReleased = earlier === undefined && (error as AttachedFailure | null | undefined)?.cleanupPending !== true;
    const attachable = error !== null && typeof error === 'object' &&
      Object.isExtensible(error) && ['cleanupHandle', 'cleanupPending'].every(key => {
        const descriptor = Object.getOwnPropertyDescriptor(error, key);
        return descriptor === undefined || descriptor.writable === true;
      });
    const failure = (attachable ? error
      : Object.assign(new Error('EffectTargetReadCleanupPending', {cause: error}),
        {code: (error as AttachedFailure | null | undefined)?.code ?? 'EffectTargetReadCleanupPending', primaryFailure: error})) as Error & AttachedFailure;
    if (isEffectTargetReadRefusal(error)) refusals.add(failure);
    const status = () => Object.freeze({pending: cleanupPending() || !earlierReleased,
      errors: Object.freeze([...errors])});
    const handle = Object.freeze({status, async retry() {
      try { close(); } catch (failure) { errors.push(failure); }
      if (!earlierReleased) {
        try {
          if (typeof earlier?.retry !== 'function' ||
              typeof earlier?.status !== 'function') {
            throw new Error('EffectTargetReadCleanupOwnerMissing');
          }
          if (earlier.status().pending !== false) await earlier.retry();
          earlierReleased = earlier.status().pending === false;
        } catch (failure) { errors.push(failure); }
      }
      failure.cleanupPending = status().pending;
      return status();
    }});
    // Define own data fields so inherited setters/read-only fields cannot
    // intercept this handoff. Non-writable own metadata uses the wrapper.
    Object.defineProperties(failure, {
      cleanupHandle: {value: handle, writable: true},
      cleanupPending: {value: true, writable: true},
    });
    throw failure;
  }
  const owner = Object.freeze({
    inventoryCid: bound.inventoryCid,
    captureBinding: () => JSON.parse(canonicalValueJson({
      version: 'actql-effect-target-read-binding/0.1', submission,
      inventory_cid: bound.inventoryCid, targets: bound.targets}, {dataKeys: true})) as TargetBinding,
    enterComputation() {
      current();
      if (!ready) fail('EffectTargetReadNotPrepared');
      if (!entered && resume !== undefined) {
        const admission = states.find(state => state.admission !== undefined)?.admission;
        if (admission === undefined) fail('EffectTargetResumeAdmissionUnavailable');
        admission.enter();
        entered = true;
      }
    },
    async prepare() {
      for (const state of states) {
        current();
        const resumed = resume !== undefined &&
          resume.continuation.pending_target === state.target.index;
        let decision: Decision | (Pick<Decision, 'basis' | 'checkpoint' | 'error'> & {action: 'dispatch'});
        if (resumed) {
          decision = await state.gate!.resume({signal, resumption: {claim: {
            checkpointCid: resume.view.checkpointCid, claim: resume.claim}}});
          if (decision.action === 'dispatch') {
            state.checkpointCid = resume.view.checkpointCid;
            state.admission = decision.admission;
          }
        } else if (state.checkpointCid !== undefined) {
          scopeCurrent(state);
          decision = await state.gate!.current({signal});
          if (awaitingApproval(decision)) {
            decision = {action: 'dispatch'};
          }
        } else {
          decision = await state.gate!.authorize({signal});
        }
        if (decision.action === 'waiting') {
          if (!allowDefer) fail('EffectTargetReadRepeatDeferralUnsupported');
          return {status: 'waiting_checkpoint' as const, checkpoint: decision.checkpoint};
        }
        current();
        if (isEffectTargetReadRefusal(decision.error)) throw decision.error;
        if (decision.action !== 'dispatch') throw new ExecutionAuthorizationError(decision);
        state.decision = decision;
      }
      ready = true;
      return {status: 'ready' as const};
    },
    async authorize(tuple: ReadTuple, options: Readonly<{signal?: AbortSignal}> = {}) {
      current();
      if (!ready) fail('EffectTargetReadNotPrepared');
      const state = states.find(item => same(item.target.readTuple, tuple));
      if (state === undefined) fail('EffectTargetBindingChanged');
      scopeCurrent(state);
      // Current account allow/deny remains authoritative. Only the exact
      // unsupported-delegation result can consume the retained read approval.
      const decision = await state.gate!.current({signal: options.signal ?? signal});
      scopeCurrent(state);
      const delegated = awaitingApproval(decision);
      if (decision.action !== 'dispatch' &&
          !(delegated && (state.checkpointCid !== undefined ||
            state.decision?.basis === 'host_permit'))) return decision;
      return recordCheckpointApproval<Decision>(Object.freeze({...decision,
        action: 'dispatch', basis: state.checkpointCid === undefined
          ? state.decision?.basis ?? decision.basis : 'resumed_approval', reason: undefined,
        boundary: 'acquisition', tuple: Object.freeze({...tuple, principal: principalId}),
        subjectCid: state.gate!.scopeCid}), {
        kind: 'effect_target', principalId, runDefinitionCid,
        configurationCid: state.gate!.configurationCid,
        contextCid: state.gate!.contextCid,
        inventoryCid: bound.inventoryCid, checkpointCid: state.checkpointCid,
        readTuple: state.target.readTuple, physicalBindings: state.target.physicalBindings,
        assertCurrent() { scopeCurrent(state); },
        enter() {
          scopeCurrent(state);
          if (!entered && resume !== undefined) {
            const admission = states.find(item => item.admission !== undefined)?.admission;
            if (admission === undefined) fail('EffectTargetResumeAdmissionUnavailable');
            admission.enter();
            entered = true;
          }
        },
      });
    },
    close,
    cleanup: close,
    cleanupPending,
  });
  return owner;
}
