import {installNodeValuesPlanFirstWrite, installNodeValuesPublicationBinding, restoreNodeValuesStart}
  from './client-values-first-write.mjs';
import {bindNodeValuesDispatch, installNodeValuesDispatchReservation, installNodeValuesPhysicalClaim, nodeValuesPendingStart}
  from './client-values-dispatch-reservation.mjs';
import type {BindNodeSourceCaptures, NodeValuesDispatchReservation, NodeValuesPhysicalContinuation,
  NodeValuesPendingStart, NodeValuesSettledStop} from './client-values-dispatch-reservation.mjs';
import {sourceFreePlanExecutionOwner, sourceFreeValuesPolicyOriginal, type sourceFreeValuesPlan} from './local-source-free-plan.mjs';
import {isBoundNodeModelWaitingCheckpoint} from './model-checkpoint-waiting-journal.mjs';
import {bindNodeModelCapturedInput, bindNodeModelRunEvidence, nodeEffectModelJournalOriginal,
  nodeModelJournalOriginal, readNodeModelScopes,
  type NodeModelEvidenceLoan, type NodeModelJournalOriginal} from './model-entry-journal.mjs';
import {runtimeField} from '../host-common/compiler-binding.generated.mjs';
import {encodeJournalWord64} from '../host-common/runtime-result-delivery-control.mjs';
import type {NodeValuesSourceSubmissionOriginal, NodeValuesSubmissionOriginal} from './client-submission.mjs';
import type {EffectDispatchClaim} from './effect-dispatch-claim.mjs';
import type {installNodeValuesClientDispatchOwner, RetainedDebugEntry} from './client-dispatch-owner.mjs';
import type {openNodeValuesJournal} from './client-values-journal-bootstrap.mjs';
import {localSqliteFormat} from '../store-local/local-sqlite-format.generated.mjs';
import type {AcceptedNodeValuesFirstWrite} from './client-values-first-write.mjs';
import type {prepareConfiguredSourceInputs} from './installed-managed-source.mjs';
import type {SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import type {WireRunState} from '../../packages/client-wire/index.d.ts';

type Journal = ReturnType<typeof openNodeValuesJournal>;
type Start = ReturnType<typeof installNodeValuesClientDispatchOwner>['start'];
type Track = ReturnType<typeof installNodeValuesClientDispatchOwner>['track'];
type TrackOptions = Parameters<Track>[1];
type DispatchScope = Parameters<TrackOptions['run']>[0];
type Submission = Parameters<Start>[0];
type Reference = Parameters<Start>[2]['ref'];
type DispatchDefinition = NonNullable<Parameters<Start>[2]['runDefinition']>;
type ValuesPlan = ReturnType<typeof sourceFreeValuesPlan>;
type FirstWrite = ReturnType<typeof installNodeValuesPlanFirstWrite>;
type ModelPlan = Parameters<FirstWrite['model']>[0];
type ContentPlan = Parameters<FirstWrite['content']>[0];
type CapturedTaskPlan = Parameters<FirstWrite['capturedTask']>[0];
type PreparedSources = Awaited<ReturnType<typeof prepareConfiguredSourceInputs>> & Pick<Parameters<Start>[3], 'keyedSource'>;
type SelectModelJournal = NonNullable<Parameters<Start>[3]['selectModelJournal']>;
type AuthorizeStart = Parameters<Parameters<ReturnType<typeof installNodeValuesDispatchReservation>>[0]['authorizeRunStart']>[0];
type StopFacts = Parameters<typeof bindNodeValuesDispatch>[3];
type BoundPlan = Readonly<{requested: object; managedRun: object}> & (
  | Readonly<{plan: ValuesPlan; compilation: object; model?: undefined; terminal?: undefined}>
  | Readonly<{plan: ContentPlan; terminal: true; model?: undefined; keyedContentAcquisition?: unknown;
      journalMaterial?: object; prepareSources?: () => Promise<PreparedSources>}>
  | Readonly<{plan: CapturedTaskPlan; capturedTask: Parameters<FirstWrite['capturedTask']>[2];
      prepareSources(): Promise<PreparedSources>; terminal?: undefined; model?: undefined}>
  | Readonly<{plan: ModelPlan; model: true; terminal?: undefined; keyedContentAcquisition?: unknown;
      prepareSources(): Promise<PreparedSources>}>
);
type InstalledPolicy = NonNullable<Parameters<typeof sourceFreeValuesPlan>[0]['installedValuesPolicy']>;
type RetainedRun = Readonly<{saved: object; definitionWire: string; valuesRetention?: object;
  debug?: {entry: RetainedDebugEntry; profile: string}}>;
type EffectFirstWrite = Parameters<NodeValuesSubmissionOriginal['effectFirstWrite']>[0];
type EffectCheckpointGate = Readonly<{
  body: object | string;
  binding: Readonly<{authorizationContextCid: string; environmentBindingCid: string}>;
  authorities: readonly Readonly<{keyId: string; reviewerId: string}>[];
  decisionSubjectCid: string;
  requestedClaims: readonly string[];
  configurationCid?: string;
}>;
type EffectCheckpointReceipt = Readonly<{checkpointCid: string; checkpointId: string;
  runId: string; runState: WireRunState; runStateWire: string}>;
export type EffectCaptureLocator = Readonly<{holding_cid: string; ciphertext_cid: string; byte_count: bigint}>;
type EffectCheckpointCapture = Readonly<{claims: readonly EffectDispatchClaim[]; originals: readonly Readonly<{
  namespace_name: string; row: Readonly<{key: string; revision: bigint; body: Uint8Array}>;
}>[]; source_shares: readonly Readonly<{original: object; member_source: object}>[]; source_record_bytes: number;
  publish(options: Readonly<{
    reserve(locator: EffectCaptureLocator): Promise<void>;
    fund(bytes: bigint): boolean;
  }>): Promise<EffectCaptureLocator>}>;
type EffectCheckpointCaptureParts = Omit<EffectCheckpointCapture, 'publish'>;
type PersistEffectCheckpoint = (input: EffectCheckpointGate, continuation: string, review: unknown,
  capture: EffectCheckpointCapture) => Promise<EffectCheckpointReceipt>;
type PersistEffectTargetCheckpoint = (input: EffectCheckpointGate, continuation: string,
  review: string) => Promise<EffectCheckpointReceipt>;
type PhysicalEffect = Parameters<NodeValuesPhysicalContinuation<unknown>>;
type EffectCheckpointReplacement = Readonly<{capture: object} &
  ({opened: object; model?: never} | {opened?: never; model: object})>;
type EffectWaitFunding = Pick<NodeValuesSubmissionOriginal, 'current' | 'fundBody' | 'fundRun' | 'fundEncode'>;
type EffectWaitAccess = Readonly<{current(): boolean; fund_body(bytes: bigint): boolean;
  fund_run: NodeValuesSubmissionOriginal['fundRun']; fund_nested: NodeValuesSubmissionOriginal['fundEncode']}>;
type EffectWaitingRuntime = Readonly<{
  clientCommitNodeEffectTargetWaiting(journal: Journal['scopedFacts'], claim: PhysicalEffect[1] | undefined,
    body: string, binding: Readonly<{authorization_context_cid: string; environment_binding_cid: string}>,
    at: string, access: EffectWaitAccess,
    approval: string, continuation: string, review: string,
    storage: Parameters<Parameters<NodeModelEvidenceLoan>[0]>[0] & {fund(bytes: bigint): boolean},
    maxReservations: bigint, resumed: EffectCheckpointReplacement | undefined, clock: (() => bigint) | undefined): SynchronousRuntimeData;
  clientReserveNodeEffectWaitingCapture(journal: Journal['scopedFacts'], claim: PhysicalEffect[1] | undefined,
    body: string, binding: Readonly<{authorization_context_cid: string; environment_binding_cid: string}>,
    at: string, fundRun: NodeValuesSubmissionOriginal['fundRun'],
    fundCheckpoint: NodeValuesSubmissionOriginal['fundEncode'],
    fundEncoding: (bytes: number, nodes: number, depth: number, held: number) => boolean,
    assertCurrent: () => void, approval: string, continuation: string,
    storage: Parameters<Parameters<NodeModelEvidenceLoan>[0]>[0] & {fund(bytes: bigint): boolean},
    capture: EffectCheckpointCaptureParts, locator: EffectCaptureLocator,
    resumed: EffectCheckpointReplacement | undefined, access: EffectWaitAccess | undefined,
    clock: (() => bigint) | undefined): object;
  clientCommitNodeEffectWaiting(journal: Journal['scopedFacts'], claim: PhysicalEffect[1] | undefined,
    assertCurrent: () => void, review: unknown,
    storage: Parameters<Parameters<NodeModelEvidenceLoan>[0]>[0] & {fund(bytes: bigint): boolean},
    maxReservations: bigint, capture: EffectCheckpointCaptureParts, resumed: EffectCheckpointReplacement | undefined,
    waiting: object, confirmed: EffectCaptureLocator): SynchronousRuntimeData;
}>;
type EffectStart = Readonly<{
  requested: object;
  definition: object;
  startCurrent(at: string): boolean;
  modelCompiled?: unknown;
  firstWrite: Omit<EffectFirstWrite, 'policy' | 'publisher'>;
  run(scope: Omit<DispatchScope, 'retainExecution'> & Readonly<{
    ref: Reference;
    claim: PhysicalEffect[1];
    persistCheckpoint: PersistEffectCheckpoint;
    persistTargetCheckpoint: PersistEffectTargetCheckpoint;
    selectModelJournal?: SelectModelJournal;
    observeUncertainCancellation?(): void;
    retainExecution(execution: Parameters<PhysicalEffect[0]>[0]): void;
  }>): Promise<Readonly<{checkpoint?: Readonly<{checkpointCid: string}>; status?: string}> | undefined>;
  observePublication(ref: Reference): boolean | Promise<boolean>;
}>;
type Installation = Readonly<{
  publisher: object;
  observePublication(ref: Reference): boolean | Promise<boolean>;
  journal: Journal;
  moon: unknown;
  control: Parameters<typeof installNodeValuesPlanFirstWrite>[2] & Parameters<typeof bindNodeModelRunEvidence>[4] &
    Parameters<typeof nodeEffectModelJournalOriginal>[1] &
    Pick<ReturnType<typeof import('../host-common/runtime-core.mjs').runtimeCore>['publicationControl'], 'withNodeCapturedTaskJournalOriginals'> &
    Readonly<{withCheckpointReview<Value extends SynchronousRuntimeData>(review: unknown,
      use: (review: unknown) => Value): Value}>;
  publicationOwner: object;
  namespaceId: string;
  now(): string;
  observeAdmission?(ref: Reference, requestId: string): void;
  authorizeAdmission?(submission: Submission): void;
  valuesAdmissionCommitted?(submission: Submission): void;
  debugProfile?(submission: Submission, intent: object): Readonly<{profile: string; current(): boolean}> | undefined;
  prepare(submission: Submission, installedPolicy: InstalledPolicy, original: NodeValuesSourceSubmissionOriginal,
    retained?: Omit<RetainedRun, 'saved'>): BoundPlan;
  authorizeStart(submission: Submission, run: AuthorizeStart): unknown;
  stopFacts(ref: Reference, failureObserved: boolean, submission: Submission): ReturnType<StopFacts>;
  start: Start;
  track(submission: Submission, ...args: Parameters<Track>): void;
  withModelEvidenceKey: NodeModelEvidenceLoan;
  withCheckpointEvidenceKey: NodeModelEvidenceLoan;
  fundModelEvidence(prepared: NodeValuesSourceSubmissionOriginal, bytes: bigint): boolean;
  withCapturedInputScratch(prepared: NodeValuesSourceSubmissionOriginal,
    use: Parameters<Parameters<typeof bindNodeModelCapturedInput>[7]>[0]):
    ReturnType<Parameters<typeof bindNodeModelCapturedInput>[7]>;
  bindModelJournal?(prepared: NodeValuesSourceSubmissionOriginal, original: NodeModelJournalOriginal,
    input: Parameters<SelectModelJournal>[0]): Omit<ReturnType<SelectModelJournal>, 'retainModelInput' | 'runEvidence'>;
  bindSourceCaptures?(prepared: NodeValuesSourceSubmissionOriginal, original: NodeModelJournalOriginal, ref: Reference,
    ...claim: Parameters<BindNodeSourceCaptures>): ReturnType<BindNodeSourceCaptures>;
  completePublication?(submission: Submission, accepted: AcceptedNodeValuesFirstWrite | undefined,
    funding: Pick<NodeValuesSubmissionOriginal, 'current' | 'fundBody'>, retainedPublication?: object): Readonly<{
      complete: NonNullable<Parameters<Start>[3]['completePublication']>;
      completeModelPublication?: Parameters<Start>[3]['completeModelPublication'];
      runTerminalContent?: NonNullable<Parameters<Start>[3]['runTerminalContent']>;
      observe(ref: Reference): boolean | Promise<boolean>;
    }>;
  allowPreworkCancellation?: true;
  settle?(submission: Submission, stop: NodeValuesSettledStop): Promise<void>;
  failPreDispatch?(submission: Submission, reserved: NodeValuesDispatchReservation,
    current: () => boolean, policy: InstalledPolicy, at?: string): void;
  failEffectDispatchBarrier(submission: Submission, committed: NodeValuesPendingStart,
    current: () => boolean, policy: InstalledPolicy): Promise<void>;
}>;

const isDispatchDefinition = (definition: BoundPlan['plan']['runDefinition']): definition is DispatchDefinition =>
  'name' in definition && definition.name === 'run_definition';

const unavailable = () => Object.assign(new Error('ClientNodeValuesSubmissionOriginalUnavailable'),
  {code: 'ClientNodeValuesSubmissionOriginalUnavailable'});

// The submission service has already authenticated and stored Preparing on
// this Journal. Use its retained Request and the installed compiler's exact
// Plan for the first write. The existing dispatch owner remains asynchronous.
export function installOrdinaryValuesRunSubmission(original: Installation) {
  const {journal, moon, control, publisher, publicationOwner, namespaceId,
    now, prepare, authorizeStart, stopFacts, start} = original;
  const firstWrite = installNodeValuesPlanFirstWrite(moon, journal, control);
  const reserve = installNodeValuesDispatchReservation(moon, journal.store);
  const claim = installNodeValuesPhysicalClaim(moon, journal.store, publicationOwner, publisher, original.observePublication);
  const selectPublicationBinding = installNodeValuesPublicationBinding(moon, publisher, namespaceId);

  function selectModelJournalFor(prepared: NodeValuesSourceSubmissionOriginal,
      modelOriginal: NodeModelJournalOriginal, ref: Reference): SelectModelJournal {
    const modelJournal = original.bindModelJournal;
    if (modelJournal === undefined) throw unavailable();
    const {current, fundBody, fundRun} = prepared;
    const inputRun = {current, fundBody: (bytes: bigint) => fundBody(encodeJournalWord64(bytes, 'i64')), fundRun};
    const runEvidence = bindNodeModelRunEvidence(moon, journal, modelOriginal, inputRun, control,
      original.withModelEvidenceKey, bytes => original.fundModelEvidence(prepared, bytes));
    const ports: ReturnType<SelectModelJournal>[] = [];
    return Object.assign((input: Parameters<SelectModelJournal>[0]) => {
      const port = modelJournal(prepared, modelOriginal, input);
      if (port.modelWaitingCheckpoint !== undefined &&
          !isBoundNodeModelWaitingCheckpoint(port.modelWaitingCheckpoint, journal.facts)) throw unavailable();
      const captured = bindNodeModelCapturedInput(moon, journal, modelOriginal, input.preparedCallSet, inputRun,
        original.withCheckpointEvidenceKey, input.coversCapturedInputWorkspace,
        write => original.withCapturedInputScratch(prepared, fund =>
          write(bytes => input.coversCapturedInputWorkspace(0n) && fund(bytes))));
      const selected = Object.freeze({...port, runEvidence, retainModelInput: captured.retainModelInput});
      ports.push(selected);
      return selected;
    }, {
      runEvidence,
      readRunScopes: () => readNodeModelScopes(moon, journal, ref.runDefinitionCid, inputRun.fundBody),
      unresolved: () => ports.some(port => port.unresolved()),
    });
  }

  function admitAndStart(submission: Submission, prepared: NodeValuesSourceSubmissionOriginal, bound: BoundPlan,
      policy: InstalledPolicy, sources?: PreparedSources, retained?: RetainedRun & {ref: Reference},
      debugEntry?: ReturnType<NonNullable<Installation['debugProfile']>>) {
    const {plan, requested, managedRun} = bound;
    const definition = plan.runDefinition;
    if (!isDispatchDefinition(definition) ||
        prepared.current() !== true) throw unavailable();
    const {referenceWire, intent, authorityScopeCid, observedAt, maxRecords,
      current, fundBody, fundSubmission, fundRun, fundEncode} = prepared;
    const currentAdmission = debugEntry === undefined ? current : () =>
      current() === true && debugEntry.current();
    const sampleProfile = debugEntry?.profile ?? retained?.debug?.profile;
    const ref = Object.freeze({namespaceId, authorityScopeCid, runDefinitionCid: definition.identity});
    if (retained !== undefined && (retained.ref.namespaceId !== ref.namespaceId ||
        retained.ref.authorityScopeCid !== ref.authorityScopeCid || retained.ref.runDefinitionCid !== ref.runDefinitionCid)) {
      throw unavailable();
    }
    try {
      original.authorizeAdmission?.(submission);
    } catch (error) {
      if (prepared.observeUnadmittedPreparationFailure !== undefined) {
        return prepared.observeUnadmittedPreparationFailure(error);
      }
      throw error;
    }
    const {sourceOriginals, ...dispatchSources} = sources ?? {};
    const admission = {
      request: requested, intent, referenceWire, scope: authorityScopeCid,
      submissionObservedAt: observedAt, maxRecords, current: currentAdmission,
      selectPublicationBinding, fundBody, fundDecode: fundSubmission, fundConstruction: fundEncode,
      sourceOriginals: sourceOriginals?.(),
      observeUnadmittedPreparationFailure: prepared.observeUnadmittedPreparationFailure,
    };
    const originalProgram = submission.preparedProgram;
    const modelJournal = bound.model === true ? original.bindModelJournal : undefined;
    let accepted: ReturnType<FirstWrite> | undefined;
    let restored: ReturnType<typeof restoreNodeValuesStart> | undefined;
    if (retained !== undefined) {
      const restore = (compiled: object, original: object, retention?: object) =>
        restoreNodeValuesStart(moon, journal.store, retained.saved, compiled, original,
          requested, selectPublicationBinding(original), policy.original, admission.sourceOriginals?.originals,
          retention, fundBody, fundEncode, current, retained.debug !== undefined);
      if ('capturedTask' in bound) {
        restored = control.withNodeCapturedTaskJournalOriginals(bound.plan.compiled, definition, restore);
      } else {
        const owner = sourceFreePlanExecutionOwner(bound.plan);
        const originalPolicy = sourceFreeValuesPolicyOriginal(bound.plan);
        if (owner === undefined || owner.program !== originalProgram || originalPolicy === undefined) throw unavailable();
        restored = control.withNodeValuesFirstWriteOriginals(owner.compiled, definition, originalPolicy.retention, restore);
      }
    } else if (bound.model === true) {
      if (typeof originalProgram !== 'object' || originalProgram === null ||
          modelJournal === undefined) throw unavailable();
      accepted = firstWrite.model(bound.plan, {...admission, prepared: originalProgram, installedPolicy: policy, managedRun});
    } else if (bound.terminal === true) {
      if (typeof originalProgram !== 'object' || originalProgram === null) throw unavailable();
      accepted = firstWrite.content(bound.plan, {...admission, prepared: originalProgram, installedPolicy: policy, managedRun},
        bound.journalMaterial);
    } else if ('capturedTask' in bound) {
      if (typeof originalProgram !== 'object' || originalProgram === null) throw unavailable();
      accepted = firstWrite.capturedTask(bound.plan,
        {...admission, prepared: originalProgram, installedPolicy: policy, managedRun}, bound.capturedTask);
    } else {
      if (sourceFreePlanExecutionOwner(bound.plan)?.program !== originalProgram) throw unavailable();
      accepted = firstWrite(bound.plan, {...admission, compilation: bound.compilation});
      original.valuesAdmissionCommitted?.(submission);
    }
    if (retained === undefined) original.observeAdmission?.(ref, prepared.request.requestId);
    const publication = original.completePublication?.(submission, accepted, {current, fundBody}, restored?.acceptedPublication);
    const modelOriginal = modelJournal === undefined || accepted === undefined ? undefined :
      nodeModelJournalOriginal(moon, accepted);
    const selectModelJournal = modelOriginal === undefined ? undefined :
      selectModelJournalFor(prepared, modelOriginal, ref);
    const bindCaptureStore = original.bindSourceCaptures;
    const bindSourceCaptures: BindNodeSourceCaptures | undefined = modelOriginal === undefined ||
      admission.sourceOriginals === undefined || bindCaptureStore === undefined ? undefined :
      (committed, assertSameOwner) => bindCaptureStore(prepared, modelOriginal, ref, committed, assertSameOwner);
    const dispatchOriginal = restored !== undefined ? {committed: nodeValuesPendingStart(restored.pending)} :
      accepted === undefined ? undefined : {accepted};
    if (dispatchOriginal === undefined) throw unavailable();
    const valuesDispatch = bindNodeValuesDispatch(reserve, claim, {
      ...dispatchOriginal, plan, requested, facts: journal.facts, referenceWire, ref, current, selectPublicationBinding, fundBody, fundSubmission,
      fundDecode: fundRun, fundEncode, bindSourceCaptures,
      authorizeRunStart: selected => retained?.debug === undefined ? authorizeStart(submission, selected) :
        retained.debug.entry.assertCurrent(),
      ...(publication === undefined ? {} : {observePublication: publication.observe}),
      allowPreworkCancellation: original.allowPreworkCancellation,
      ...(original.settle === undefined ? {} : {
        settle: (stop: NodeValuesSettledStop) => original.settle!(submission, stop),
      }),
    }, failureObserved => {
      const causes = stopFacts(ref, failureObserved, submission);
      return selectModelJournal?.unresolved() === true ? {...causes, unresolvedModelCalls: true} : causes;
    }, original.failPreDispatch === undefined ? undefined :
      reserved => original.failPreDispatch!(submission, reserved, current, policy));
    void start(submission, requested, {ref, runDefinition: definition},
      {plan, managedRun, valuesDispatch, ...dispatchSources,
        keyedContentAcquisition: bound.terminal === true || bound.model === true ? bound.keyedContentAcquisition : undefined,
        ...(selectModelJournal === undefined ? {} : {selectModelJournal}),
        ...(sampleProfile === undefined ? {} : {combinedDebugEntry: true, sampleProfile,
          retainedDebugEntry: retained?.debug?.entry}),
        ...(publication === undefined ? {} :
          {completePublication: publication.complete,
            completeModelPublication: bound.model === true ? publication.completeModelPublication : undefined,
            observeModelPublication: bound.model === true ? publication.observe : undefined,
            runTerminalContent: bound.terminal === true ? publication.runTerminalContent : undefined})});
    return Object.freeze({ref, durability: 'durable' as const, revision: 0});
  }
  function withInstalledPolicy<Value extends SynchronousRuntimeData>(submission: Submission, prepared: NodeValuesSourceSubmissionOriginal,
      use: (policy: InstalledPolicy) => Value): Value {
    if (prepared.request !== submission || prepared.journal !== journal || prepared.namespaceId !== namespaceId ||
        prepared.current() !== true) throw unavailable();
    return journal.withPublisherInstallation(moon, (_, policy) => {
      if (policy === undefined || prepared.authorityScopeCid !== policy.authorityScopeCid) throw unavailable();
      return use(policy);
    });
  }

  function submit(submission: Submission, prepared: NodeValuesSubmissionOriginal) {
    const observeFailure = prepared.observeUnadmittedPreparationFailure ?? ((error: unknown): never => {throw error;});
    let selected;
    try {
      selected = withInstalledPolicy(submission, prepared, policy =>
        ({bound: prepare(submission, policy, prepared), policy}));
    } catch (error) {
      return observeFailure(error);
    }
    const {bound, policy} = selected;
    let debugEntry: ReturnType<NonNullable<Installation['debugProfile']>>;
    try {
      debugEntry = original.debugProfile?.(submission, prepared.intent);
      if (debugEntry !== undefined && (!('compilation' in bound) || 'prepareSources' in bound)) {
        throw Object.assign(new Error('ClientProgramUnsupported'), {code: 'ClientProgramUnsupported'});
      }
    } catch (error) {
      return observeFailure(error);
    }
    if (bound.model === true && original.bindModelJournal === undefined) throw unavailable();
    return 'prepareSources' in bound && bound.prepareSources !== undefined
      ? bound.prepareSources().then(sources => admitAndStart(submission, prepared, bound, policy, sources), observeFailure)
      : admitAndStart(submission, prepared, bound, policy, undefined, undefined, debugEntry);
  }

  async function resumeRetainedRun(prepared: NodeValuesSourceSubmissionOriginal, ref: Reference, retained: RetainedRun) {
    const {request} = prepared;
    let selected;
    try {
      selected = withInstalledPolicy(request, prepared, policy =>
        ({bound: prepare(request, policy, prepared, retained), policy}));
    } catch (cause) {
      if ((cause as {code?: unknown})?.code === 'RunHostTaskDefinitionRejected') {
        // The current Source generation cannot adopt the retained Task Definition.
        throw Object.assign(new Error('ClientRunStartDenied', {cause}), {code: 'ClientRunStartDenied'});
      }
      throw cause;
    }
    const {bound, policy} = selected;
    if (bound.model === true || bound.terminal === true) throw unavailable();
    const sources = 'capturedTask' in bound ? await bound.prepareSources() : undefined;
    await admitAndStart(request, prepared, bound, policy, sources, {...retained, ref});
  }

  function bindEffectCheckpoint({current, fundBody, fundRun, fundEncode}: EffectWaitFunding,
      claim: PhysicalEffect[1] | undefined, assertSameOwner: () => void, fundEvidence: (bytes: bigint) => boolean,
      resumed?: EffectCheckpointReplacement, clock?: () => bigint) {
    const runtime = moon as EffectWaitingRuntime;
    let confirmed: Readonly<{cid: string; observe(): boolean; matchesRun(row: object): boolean}> | undefined;
    const checkpointInput = (gate: EffectCheckpointGate) => {
      const {body, binding, authorities, decisionSubjectCid, requestedClaims, configurationCid} = gate;
      return {
        body: typeof body === 'string' ? body : JSON.stringify(body),
        binding: {
          authorization_context_cid: binding.authorizationContextCid,
          environment_binding_cid: binding.environmentBindingCid,
        },
        approval: JSON.stringify({
          authorities: authorities.map(({keyId, reviewerId}) => ({key_id: keyId, reviewer_id: reviewerId})),
          configuration_cid: configurationCid ?? null,
          decision_subject_cid: decisionSubjectCid,
          requested_claims: [...requestedClaims].sort(),
        }),
      };
    };
    const assertCurrent = () => {
      if (current() !== true) throw unavailable();
      assertSameOwner();
    };
    const evidenceLimit = BigInt(localSqliteFormat.ordinaryReservationLimit);
    const access = {current() {assertCurrent(); return true;},
      fund_body: (bytes: bigint) => fundBody(encodeJournalWord64(bytes, 'i64')), fund_run: fundRun, fund_nested: fundEncode};
    const receiptOf = (receipt: SynchronousRuntimeData) => {
      const runStateWire = runtimeField(receipt, 3) as string;
      const checkpointCid = runtimeField(receipt, 0) as string;
      confirmed = {cid: checkpointCid, observe: runtimeField(receipt, 4) as () => boolean,
        matchesRun: runtimeField(receipt, 5) as (row: object) => boolean};
      return Object.freeze({checkpointCid,
        checkpointId: runtimeField(receipt, 1) as string, runId: runtimeField(receipt, 2) as string,
        runState: JSON.parse(runStateWire) as WireRunState, runStateWire});
    };
    const persist: PersistEffectCheckpoint = async (gate, continuation, review, capture) => {
      const {body, binding, approval} = checkpointInput(gate);
      const {publish, ...parts} = capture;
      let waiting: object | undefined;
      const confirmed = await publish({fund: fundEvidence, async reserve(locator) {
        waiting = await original.withCheckpointEvidenceKey(evidence =>
          runtime.clientReserveNodeEffectWaitingCapture(journal.scopedFacts, claim,
            body, binding, now(), fundRun, fundEncode, (bytes, nodes, depth, held) => fundEncode(bytes + held, nodes, depth),
            assertCurrent, approval, continuation, {...evidence, fund: fundEvidence}, parts, locator,
            resumed, access, clock));
      }});
      if (waiting === undefined) throw unavailable();
      const reserved = waiting;
      return original.withCheckpointEvidenceKey(evidence => receiptOf(control.withCheckpointReview(review,
        admitted => runtime.clientCommitNodeEffectWaiting(journal.scopedFacts, claim, assertCurrent,
          admitted, {...evidence, fund: fundEvidence}, evidenceLimit, parts, resumed, reserved, confirmed))));
    };
    const persistTarget: PersistEffectTargetCheckpoint = (gate, continuation, review) => original.withCheckpointEvidenceKey(evidence => {
      const {body, binding, approval} = checkpointInput(gate);
      return receiptOf(runtime.clientCommitNodeEffectTargetWaiting(journal.scopedFacts, claim, body, binding, now(),
        access, approval, continuation, review, {...evidence, fund: fundEvidence}, evidenceLimit, resumed, clock));
    });
    return {persist, persistTarget, observe(checkpointCid: string) {
      return confirmed?.cid === checkpointCid ? confirmed.observe() && confirmed.matchesRun : undefined;
    }};
  }

  return Object.freeze(Object.assign(submit, {
    resumeRetainedRun,
    selectPublicationBinding,
    bindResumedEffectCheckpoint(funding: EffectWaitFunding, resumed: EffectCheckpointReplacement,
        fundEvidence: (bytes: bigint) => boolean, clock: () => bigint) {
      return bindEffectCheckpoint(funding, undefined, () => {}, fundEvidence, resumed, clock);
    },
    effect(submission: Submission, prepared: NodeValuesSubmissionOriginal,
        prepare: (policy: InstalledPolicy) => EffectStart) {
      const {effect, committed, policy} = withInstalledPolicy(submission, prepared, policy => {
        const effect = prepare(policy);
        if (effect.modelCompiled !== undefined && original.bindModelJournal === undefined) throw unavailable();
        const committed = prepared.effectFirstWrite({...effect.firstWrite, policy: policy.original,
          publisher: selectPublicationBinding(effect.definition)});
        return {effect, committed, policy};
      });
      const {ref} = committed;
      original.observeAdmission?.(ref, prepared.request.requestId);
      const {referenceWire, current, fundBody, fundSubmission, fundRun, fundEncode} = prepared;
      const input = {
        committed, ref, requested: effect.requested, referenceWire, current,
        facts: journal.facts, selectPublicationBinding, fundBody, fundSubmission, fundDecode: fundRun, fundEncode,
        authorizeRunStart: (selected: AuthorizeStart) => authorizeStart(submission, selected),
        observePublication: effect.observePublication,
        ...(original.settle === undefined ? {} : {
          settle: (stop: NodeValuesSettledStop) => original.settle!(submission, stop),
        }),
      };
      original.track(submission, ref, {
        async run(scope) {
          const reservation = await reserve(input);
          scope.signal.throwIfAborted();
          const at = now();
          if (!effect.startCurrent(at)) {
            if (original.failPreDispatch === undefined) throw unavailable();
            original.failPreDispatch(submission, reservation, current, policy, at);
            return undefined;
          }
          const entered = claim(reservation, input, async (bindStop, originalClaim, assertSameOwner) => {
            const modelJournal = effect.modelCompiled === undefined ? undefined : selectModelJournalFor(prepared,
              nodeEffectModelJournalOriginal(moon, control, originalClaim, effect.modelCompiled), ref);
            const waiting = bindEffectCheckpoint(prepared, originalClaim, assertSameOwner,
              bytes => original.fundModelEvidence(prepared, bytes));
            let checkpoint: Readonly<{checkpointCid: string}> | undefined;
            let unresolvedEffect = false;
            const result = await effect.run({...scope, ref, claim: originalClaim, selectModelJournal: modelJournal,
              persistCheckpoint: waiting.persist, persistTargetCheckpoint: waiting.persistTarget,
              observeUncertainCancellation() {unresolvedEffect = true;}, retainExecution(execution) {
                const observe = bindStop(execution, waiting.observe);
                scope.retainExecution(execution, (receipt, outcome) => {
                  if (checkpoint !== undefined) return observe(receipt, {checkpoint,
                    causes: {...stopFacts(ref, false, submission), failureObserved: false}});
                  const failureObserved = outcome === 'failed';
                  return observe(receipt, {causes: {...stopFacts(ref, failureObserved, submission), failureObserved,
                    unresolvedEffects: unresolvedEffect}});
                });
              },
            });
            checkpoint = result?.checkpoint;
            return result;
          });
          if (entered.kind !== 'entered') throw unavailable();
          return entered.output;
        },
        barrierFailureOutcome: 'failed',
        observeStopped(outcome, beforeStart) {
          if (beforeStart && outcome === 'failed') {
            return original.failEffectDispatchBarrier(submission, committed, current, policy);
          }
        },
      });
      return Object.freeze({ref, durability: 'durable' as const, revision: 0});
    },
  }));
}
