import {runtimeField, runtimeIsError, runtimeUnboxedReferenceOption}
  from '../host-common/compiler-binding.generated.mjs';
import type {SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import type {runtimeCore} from '../host-common/runtime-core.mjs';
import {localSqliteFormat} from '../store-local/local-sqlite-format.generated.mjs';
import type {NodeValuesJournal} from './client-values-journal-bootstrap.mjs';
import {createInferEntryPersistenceGate, type ModelCallReceipt} from './infer-entry-persistence.mjs';
import type {ModelCallJournal, SelectNodeModelJournal} from './installed-model-continuation.mjs';

type Journal = Pick<NodeValuesJournal, 'scopedFacts'>;
type Run = Readonly<{
  compiled: object; request: object; definition: object;
  current(): boolean;
  fundBody(bytes: bigint): boolean;
  fundRun(stage: string, bytes: number, retainedLow: number, retainedHigh: number, nodes: number, depth: number): boolean;
  fundEntry(bytes: number): boolean;
  maxScopeBytes: bigint;
}>;
type OriginalRun = Readonly<{
  compiled: object; request: object; definition: object;
  current: Run['current']; fund_body: Run['fundBody']; fund_run: Run['fundRun'];
  max_scope_bytes: bigint; max_reservations: bigint;
}>;
export type NodeRemainingPublicationCapacity = () => Readonly<{bytes: bigint; objects: bigint}>;
type EvidenceStorage = Readonly<{
  key: Uint8Array;
  max_record_bytes: number;
  remaining_capacity: NodeRemainingPublicationCapacity;
  fund(bytes: bigint): boolean;
}>;
type InputReceipt = Readonly<{ownerId: string; cid: string; runId: string; runDefinitionCid: string}>;
type InputOriginal = Readonly<{owner_id: string; cid: string; run_id: string; run_definition_cid: string}>;
export type NodeModelJournalOriginal = Pick<Run, 'compiled' | 'request' | 'definition'> & Readonly<{publication: object}>;
type ModelScopeLocation = Readonly<{scope_cid: string; input_cid: string}>;
type CapturedInputRun = Pick<Run, 'current' | 'fundBody' | 'fundRun'>;
type CapturedInputOriginal = Pick<OriginalRun, 'current' | 'fund_body' | 'fund_run' | 'max_reservations'>;
type EvidenceControl = Pick<ReturnType<typeof runtimeCore>['publicationControl'],
  'withNodeModelSourceEvidence' | 'withNodeModelCompletionEvidence'>;
export type NodeModelRunEvidence = Readonly<{
  retainSources(evidence: readonly unknown[]): Promise<void>;
  retainCompletion(observation: unknown, invocation: unknown): Promise<void>;
}>;
type SavedModelCallEntry = Readonly<{attempt: object; authority: object}>;
type SavedModelSettlement = 'SavedSuccess' | 'SavedFailure';
type SavedModelCall = Readonly<{
  entry: SavedModelCallEntry;
  settlement?: Readonly<{
    state: SavedModelSettlement;
    original: Readonly<{capture: object; records: object; attachment?: object}>;
    bundle: object;
    bundle_wire: string;
    bundle_cid: string;
  }>;
}>;
export type RestoredModelCall = Readonly<{
  slot: number;
  attemptCid: string;
}> & (Readonly<{state: 'EnteredUnknown'}> | Readonly<{state: SavedModelSettlement; bundleCid: string}>);
type RestoredModelCallData = Readonly<{attempt_cid: string; state: RestoredModelCall['state'];
  bundle_cid?: string; stopped?: object}>;
type SettlementCapture = Readonly<{exporter: object; wire: string}>;
type ModelEntryClock = Readonly<{lease: object; clock(): bigint}>;
type ModelResumeJournal = ModelEntryClock & Readonly<{
  journal: ReturnType<typeof bindNodeModelResumeAuthorization>['journal'];
}>;
type NodeModelResumeLease = Readonly<{claim: Readonly<{claimant: string; generation: bigint}>; intent_id: string}>;
type NodeModelResumeTarget = Readonly<{checkpoint_cid: string}>;
type NodeModelResumeAuthorization = Readonly<{
  decision_subject_cid: string; configuration_cid: string | undefined;
  requested_claims: readonly string[]; observed_claims: readonly string[];
  reviewer_id: string; resolution_cid: string;
}>;
type ModelEntryResume = ModelEntryClock & Readonly<{
  claim: Readonly<{claimant: string; generation: bigint}>;
  intent_id: string;
  checkpoint_cid: string;
  resolution_cid: string;
}>;
export type NodeModelEvidenceLoan = <Value extends SynchronousRuntimeData>(
  use: (evidence: Omit<EvidenceStorage, 'fund'>) => Value,
) => Promise<Value>;
type Runtime = Readonly<{
  clientReadNodeModelResumeAuthorization(journal: Journal['scopedFacts'], target: NodeModelResumeTarget,
    lease: NodeModelResumeLease, scopeCid: string, at: bigint, access: object): unknown;
  clientBindNodeModelEntryWrite(journal: Journal['scopedFacts'], run: OriginalRun,
    entry: object, prepared: object, fund: Run['fundEntry'], resume?: ModelEntryResume): object;
  clientReadNodeModelCallEntry(journal: Journal['scopedFacts'], run: OriginalRun,
    prepared: object, slot: number): object;
  clientReadNodeModelCallSlot(journal: Journal['scopedFacts'], run: OriginalRun, prepared: object,
    publisher: object, slot: number, evidence: EvidenceStorage, raw: object | undefined): object;
  clientRestoreNodeModelCall(journal: Journal['scopedFacts'], run: OriginalRun, prepared: object,
    publisher: object, slot: number, evidence: EvidenceStorage, raw: object | undefined): object;
  clientBindNodeModelSettlementWrite(journal: Journal['scopedFacts'], run: OriginalRun,
    active: object, prepared: object, entry: object, publisher: object,
    exporter: object | undefined, wire: string, fund: Run['fundEntry'], evidence: EvidenceStorage,
    retainRefusedStop: ((proof: object) => undefined) | undefined): () => unknown;
  clientRetainNodeModelCapturedInput(journal: Journal['scopedFacts'], first: NodeModelJournalOriginal, prepared: object,
    run: CapturedInputOriginal, evidence: EvidenceStorage, runId: string, definition: string, wire: string): object;
  clientReadNodeModelCapturedInput(journal: Journal['scopedFacts'],
    receipt: InputOriginal, evidence: EvidenceStorage): object;
  clientRetainNodeModelSourceEvidence(journal: Journal['scopedFacts'], first: NodeModelJournalOriginal,
    run: CapturedInputOriginal, storage: EvidenceStorage, evidence: readonly unknown[]): object;
  clientRetainNodeModelCompletionEvidence(journal: Journal['scopedFacts'], first: NodeModelJournalOriginal,
    run: CapturedInputOriginal, storage: EvidenceStorage, observation: unknown, invocation: unknown): object;
  clientNodeModelJournalOriginal(first: object): unknown;
  clientNodeResumedModelJournalOriginal(resumed: object, publication: object): unknown;
  clientNodeEffectModelJournalOriginal(claim: object, compiled: object): unknown;
  clientReadNodeModelScopes(journal: Journal['scopedFacts'], definitionCid: string, fund: Run['fundBody']): object;
  clientRestoreNodeModelCall(journal: Journal['scopedFacts'], run: OriginalRun, prepared: object,
    publisher: object, slot: number, evidence: EvidenceStorage, raw: object | undefined): object;
  clientProgramInferCaptureExportIdentity(exporter: object): string | undefined;
  clientProgramReleaseInferCaptureBundle(bundle: object): void;
}>;

function receive<Value>(returned: unknown): Value {
  if (runtimeIsError(returned)) throw runtimeField(returned, 0);
  return runtimeField(returned, 0) as Value;
}

function bindWrite<Value>(value: object) {
  const save = runtimeField(value, 0) as () => unknown;
  const recover = runtimeField(value, 1) as () => unknown;
  return {save: () => receive<Value>(save()), observeCommitted: () => receive<boolean>(recover())};
}

function modelRunOriginal(run: Run): OriginalRun {
  return {compiled: run.compiled, request: run.request, definition: run.definition,
    current: run.current, fund_body: run.fundBody, fund_run: run.fundRun,
    max_scope_bytes: run.maxScopeBytes, max_reservations: BigInt(localSqliteFormat.ordinaryReservationLimit)};
}

function modelInputOriginal(run: CapturedInputRun): CapturedInputOriginal {
  return {current: run.current, fund_body: run.fundBody, fund_run: run.fundRun,
    max_reservations: BigInt(localSqliteFormat.ordinaryReservationLimit)};
}

function modelJournalOriginal(returned: unknown): NodeModelJournalOriginal {
  const original = runtimeUnboxedReferenceOption(returned);
  if (original === undefined) throw new Error('ModelCallEntryJournalOriginalUnavailable');
  return original as NodeModelJournalOriginal;
}

export function nodeResumedModelJournalOriginal(moon: unknown, resumed: object, publication: object): NodeModelJournalOriginal {
  return modelJournalOriginal((moon as Runtime).clientNodeResumedModelJournalOriginal(resumed, publication));
}

export function nodeModelJournalOriginal(moon: unknown, first: object): NodeModelJournalOriginal {
  return modelJournalOriginal((moon as Runtime).clientNodeModelJournalOriginal(first));
}

export function nodeEffectModelJournalOriginal(moon: unknown,
  control: Pick<ReturnType<typeof runtimeCore>['publicationControl'], 'withNodeEffectCompiledRun'>,
  claim: object, compiled: unknown): NodeModelJournalOriginal {
  return control.withNodeEffectCompiledRun(compiled, original =>
    modelJournalOriginal((moon as Runtime).clientNodeEffectModelJournalOriginal(claim, original)));
}

export function readNodeModelScopes(moon: unknown, {scopedFacts}: Journal, definitionCid: string, fund: Run['fundBody']) {
  return receive<readonly ModelScopeLocation[]>((moon as Runtime).clientReadNodeModelScopes(scopedFacts, definitionCid, fund));
}

function inputOriginal(receipt: InputReceipt): InputOriginal {
  return {owner_id: receipt.ownerId, cid: receipt.cid, run_id: receipt.runId, run_definition_cid: receipt.runDefinitionCid};
}

export function readNodeModelCapturedInput(moon: unknown, {scopedFacts}: Journal, receipt: InputReceipt,
    withEvidence: NodeModelEvidenceLoan, fund: EvidenceStorage['fund']) {
  const runtime = moon as Runtime;
  return withEvidence(evidence => receive<Uint8Array>(runtime.clientReadNodeModelCapturedInput(scopedFacts,
    inputOriginal(receipt), {...evidence, fund})));
}

export function bindNodeModelCapturedInput(moon: unknown, {scopedFacts}: Journal, first: NodeModelJournalOriginal,
  prepared: object, run: CapturedInputRun,
  withEvidence: NodeModelEvidenceLoan, fundEvidence: EvidenceStorage['fund'],
  withCaptureScratch: (use: (fund: EvidenceStorage['fund']) => InputOriginal) => InputOriginal) {
  const runtime = moon as Runtime;
  const original = modelInputOriginal(run);
  return Object.freeze({
    retainModelInput({runId, runDefinitionCid, bodyWire}: Readonly<{
      runId: string; runDefinitionCid: string; bodyWire: string;
    }>): Promise<InputReceipt> {
      return withEvidence(evidence => {
        const receipt = withCaptureScratch(fund => receive<InputOriginal>(runtime.clientRetainNodeModelCapturedInput(
          scopedFacts, first, prepared, original, {...evidence, fund}, runId, runDefinitionCid, bodyWire)));
        return Object.freeze({ownerId: receipt.owner_id, cid: receipt.cid,
          runId: receipt.run_id, runDefinitionCid: receipt.run_definition_cid});
      });
    },
    readModelInput(receipt: InputReceipt) {
      return readNodeModelCapturedInput(moon, {scopedFacts}, receipt, withEvidence, fundEvidence);
    },
  });
}

export function bindNodeModelRunEvidence(moon: unknown, {scopedFacts}: Journal, first: NodeModelJournalOriginal, run: CapturedInputRun,
  control: EvidenceControl, withEvidence: NodeModelEvidenceLoan, fund: EvidenceStorage['fund']): NodeModelRunEvidence {
  const runtime = moon as Runtime;
  const original = modelInputOriginal(run);
  return Object.freeze({
    retainSources(sources) {
      return withEvidence(evidence => control.withNodeModelSourceEvidence(sources, values => {
        receive(runtime.clientRetainNodeModelSourceEvidence(scopedFacts, first, original, {...evidence, fund}, values));
      }));
    },
    retainCompletion(observation, invocation) {
      return withEvidence(evidence => control.withNodeModelCompletionEvidence(observation, invocation, (observed, invoked) => {
        receive(runtime.clientRetainNodeModelCompletionEvidence(
          scopedFacts, first, original, {...evidence, fund}, observed, invoked));
      }));
    },
  });
}

export function bindNodeModelResumeAuthorization(moon: unknown, {scopedFacts}: Journal,
    target: NodeModelResumeTarget, lease: NodeModelResumeLease, scopeCid: string,
    clock: () => bigint, access: object) {
  const runtime = moon as Runtime;
  const claim = Object.freeze({intentId: lease.intent_id, claimant: lease.claim.claimant,
    generation: Number(lease.claim.generation)});
  return Object.freeze({claim, journal: Object.freeze({
    admitResume(presented: typeof claim, {checkpointCid}: Readonly<{checkpointCid?: string}>) {
      const refuse = () => Object.assign(new Error('ResumeClaimStale'), {code: 'ResumeClaimStale'});
      if (checkpointCid !== target.checkpoint_cid || presented.intentId !== claim.intentId ||
          presented.claimant !== claim.claimant || presented.generation !== claim.generation) throw refuse();
      const current = runtimeUnboxedReferenceOption(receive(runtime.clientReadNodeModelResumeAuthorization(
        scopedFacts, target, lease, scopeCid, clock(), access))) as NodeModelResumeAuthorization | undefined;
      if (current === undefined) throw refuse();
      return Object.freeze({...claim, kind: 'model_invocation' as const, checkpointCid,
        resolutionCid: current.resolution_cid, decisionSubjectCid: current.decision_subject_cid,
        requiredArtifactCid: scopeCid, configurationCid: current.configuration_cid ?? null,
        authority: current.reviewer_id, requestedClaims: current.requested_claims, observedClaims: current.observed_claims});
    },
  })});
}

export function bindNodeModelEntryJournal(moon: unknown, {scopedFacts}: Journal, run: Run) {
  const runtime = moon as Runtime;
  const original = modelRunOriginal(run);
  function entryWrite(entry: object, prepared: object, resume?: ModelEntryResume) {
    const write = bindWrite<object>(runtime.clientBindNodeModelEntryWrite(
      scopedFacts, original, entry, prepared, run.fundEntry, resume));
    let confirmedEntry: object | undefined;
    let settlementSelected = false;
    return Object.freeze({
      save(): undefined {
        confirmedEntry = write.save();
        return undefined;
      },
      observeCommitted: write.observeCommitted,
      settlement(active: object, publisher: object, capture: SettlementCapture | undefined,
        fundIndex: (bytes: number) => boolean, evidence: EvidenceStorage,
        retainRefusedStop?: (proof: object) => undefined) {
        if (settlementSelected || confirmedEntry === undefined) {
          throw new Error('ModelCallEntryJournalOriginalUnavailable');
        }
        settlementSelected = true;
        const save = runtime.clientBindNodeModelSettlementWrite(
          scopedFacts, original, active, prepared, confirmedEntry, publisher, capture?.exporter, capture?.wire ?? '',
          fundIndex, evidence, retainRefusedStop);
        const saved = receive<object>(save());
        return {state: runtimeField(saved, 0) as SavedModelSettlement | 'StoppedWriteRefused',
          reportRecoveredFailure: runtimeUnboxedReferenceOption(runtimeField(saved, 1)) as (() => void) | undefined};
      },
    });
  }
  return Object.freeze({
    entryWrite,
    readEntry(preparedCallSet: object, slot: number): SavedModelCallEntry | undefined {
      return runtimeUnboxedReferenceOption(receive(
        runtime.clientReadNodeModelCallEntry(scopedFacts, original, preparedCallSet, slot),
      )) as SavedModelCallEntry | undefined;
    },
    readSlot(preparedCallSet: object, publisher: object, slot: number, evidence: EvidenceStorage,
        raw?: object): SavedModelCall | undefined {
      return runtimeUnboxedReferenceOption(receive(runtime.clientReadNodeModelCallSlot(
        scopedFacts, original, preparedCallSet, publisher, slot, evidence, raw))) as SavedModelCall | undefined;
    },
  });
}

type SelectedCalls = Pick<ReturnType<SelectNodeModelJournal>,
  'calls' | 'resumeAuthorization' | 'persistOriginalSettlement' | 'readBundle' | 'restoreCalls' | 'readRestoredBundle' | 'unresolved'>;

export function bindNodeModelContinuationCalls(moon: unknown, journal: Journal, run: Run,
  preparedCallSet: object, publisher: object, scopeCid: string, withEvidence: NodeModelEvidenceLoan,
  fundEvidence: EvidenceStorage['fund'], fundIndex: Run['fundEntry'],
  resumeJournal?: ModelResumeJournal, stopRecovery?: (proof: object) => never,
  retainLiveStop = false): SelectedCalls {
  const runtime = moon as Runtime;
  const bound = bindNodeModelEntryJournal(moon, journal, run);
  const runOriginal = modelRunOriginal(run);
  let restoredUnknown = false;
  type Entry = ReturnType<ModelCallJournal['readModelAttemptOriginals']>;
  const entries = new Map<number, {
    saved: Entry;
    write: ReturnType<typeof bound.entryWrite>;
    admitted: boolean;
    settlement?: {state: SavedModelSettlement; bundleCid?: string};
    refusedStop?: object;
  }>();
  const unavailable = () => new Error('ModelCallEntryJournalOriginalUnavailable');
  function original(reference: Parameters<ModelCallJournal['readModelAttemptOriginals']>[0]) {
    const selected = entries.get(reference.ordinal);
    if (selected?.admitted !== true || selected.saved.entry.attemptCid !== reference.attemptCid ||
        selected.saved.entry.scopeCid !== reference.scopeCid) throw unavailable();
    return selected;
  }
  function enter(reference: Parameters<ModelCallJournal['enterImmediateModelCall']>[0],
      entry: object, provenance: ModelCallReceipt['provenance'], resume?: ModelEntryResume): ModelCallReceipt {
    if (reference.scopeCid !== scopeCid) throw unavailable();
    const {attemptWire, authorityWire, ...identity} = reference;
    const receipt = Object.freeze({...identity, provenance, state: 'EnteredUnknown'} as const);
    const write = bound.entryWrite(entry, preparedCallSet, resume);
    const selected = {write, saved: {entry: receipt, attemptWire, authorityWire}, admitted: false};
    entries.set(receipt.ordinal, selected);
    write.save();
    selected.admitted = true;
    return receipt;
  }
  const observe = (reference: Parameters<ModelCallJournal['observeImmediateModelCall']>[0]) =>
    ({state: original(reference).settlement?.state ?? 'EnteredUnknown'} as const);
  function readBundle(slot: number, known: {bundleCid: string; state: SavedModelSettlement}, beforeRead?: (bytes: number) => void) {
    return withEvidence(storage => {
      const read = bound.readSlot(preparedCallSet, publisher, slot, {...storage,
        fund(bytes) {
          beforeRead?.(Number(bytes));
          return fundEvidence(bytes);
        }});
      const settlement = read?.settlement;
      if (settlement === undefined) throw unavailable();
      try {
        if (settlement.bundle_cid !== known.bundleCid || settlement.state !== known.state) throw unavailable();
        return {wire: settlement.bundle_wire, cid: settlement.bundle_cid, count: 1};
      } finally {
        runtime.clientProgramReleaseInferCaptureBundle(settlement.bundle);
      }
    });
  }
  return Object.freeze({
    resumeAuthorization: resumeJournal?.journal,
    restoreCalls(sendMask) {
      return withEvidence(storage => {
        const restored: RestoredModelCall[] = [];
        const evidence = {...storage, fund: fundEvidence};
        for (const [slot, maySend] of sendMask.entries()) {
          if (maySend) continue;
          const saved = runtimeUnboxedReferenceOption(receive(runtime.clientRestoreNodeModelCall(
            journal.scopedFacts, runOriginal, preparedCallSet, publisher, slot, evidence, undefined))) as RestoredModelCallData | undefined;
          if (saved === undefined) throw unavailable();
          const stopped = runtimeUnboxedReferenceOption(saved.stopped) as object | undefined;
          if (stopped !== undefined) {
            if (stopRecovery !== undefined) stopRecovery(stopped);
            throw Object.assign(new Error('ModelSavedTerminalFailure'), {code: 'ModelSavedTerminalFailure'});
          }
          const {state, attempt_cid: attemptCid, bundle_cid: bundleCid} = saved;
          if (state === 'EnteredUnknown') {
            restoredUnknown = true;
            restored.push({slot, attemptCid, state});
          } else {
            restored.push({slot, attemptCid, state, bundleCid: bundleCid!});
          }
        }
        return restored;
      });
    },
    readRestoredBundle(call, beforeRead) {
      return readBundle(call.slot, call, beforeRead);
    },
    calls: Object.freeze({
      enterImmediateModelCall: (reference, _decision, entry) => enter(reference, entry, 'immediate'),
      enterResumedCall(claim, reference, entry) {
        if (resumeJournal === undefined) throw unavailable();
        return enter(reference, entry, 'deferred', {lease: resumeJournal.lease, clock: resumeJournal.clock,
          claim: {claimant: claim.claimant, generation: BigInt(claim.generation)},
          intent_id: claim.intentId, checkpoint_cid: reference.checkpointCid,
          resolution_cid: reference.resolutionCid});
      },
      readModelAttemptOriginals: reference => original(reference).saved,
      observeImmediateModelCall: observe,
      observeResumedCall: observe,
      readModelCalls({scopeCid: selectedScope, checkpointCid, slots}) {
        if (selectedScope !== scopeCid) throw unavailable();
        return {checkpointCid: checkpointCid ?? null, slots: slots.map(({ordinal, slotCid}) => {
          const selected = entries.get(ordinal);
          if (selected?.admitted !== true) return {ordinal, slotCid, state: 'Unsent' as const, attempts: []};
          const settlement = selected.settlement;
          return {ordinal, slotCid, state: settlement?.state ?? 'EnteredUnknown', attempts: [
            {...selected.saved.entry, settlement: settlement === undefined ? undefined
              : {evidence: {model_capture_bundle: settlement.bundleCid === undefined ? undefined : {cid: settlement.bundleCid}}}},
          ]};
        })};
      },
    } satisfies ModelCallJournal),
    async persistOriginalSettlement(operation, receipt, capture) {
      const selected = original(receipt);
      if (selected.settlement !== undefined) return selected.settlement;
      const exported = capture === undefined ? undefined :
        {exporter: capture.exporter as object, wire: capture.wire};
      const bundleCid = exported === undefined ? undefined : runtime.clientProgramInferCaptureExportIdentity(exported.exporter);
      if (exported !== undefined && bundleCid === undefined) throw unavailable();
      const saved = await withEvidence(storage =>
        operation.withCurrentModelSettlement(capture?.settlement, active => selected.write.settlement(
          active, publisher, exported, fundIndex, {...storage, fund: fundEvidence},
          retainLiveStop ? proof => {
            if (capture !== undefined || run.current() !== true) throw unavailable();
            selected.refusedStop = proof;
            return undefined;
          } : undefined)));
      if (saved.state === 'StoppedWriteRefused') {
        if (selected.refusedStop === undefined) throw unavailable();
        return saved;
      }
      selected.settlement = {state: saved.state, bundleCid};
      return saved;
    },
    readBundle(receipt, beforeRead) {
      const known = original(receipt).settlement;
      if (known?.bundleCid === undefined) throw unavailable();
      return readBundle(receipt.ordinal, {state: known.state, bundleCid: known.bundleCid}, beforeRead);
    },
    unresolved() {
      if (restoredUnknown) return true;
      for (const [ordinal, entry] of entries) {
        if (entry.settlement !== undefined || entry.refusedStop !== undefined) continue;
        if (entry.admitted) return true;
        try {
          if (entry.write.observeCommitted() || bound.readEntry(preparedCallSet, ordinal) !== undefined) return true;
        } catch {
          return true;
        }
      }
      return false;
    },
  } satisfies SelectedCalls);
}

// Dispatch and resume call this same bound save. Only the original known
// transaction return and its exact read can reach the Common acknowledgement.
export function bindNodeModelEntryJournalPersistence<View>(
  moon: Parameters<typeof createInferEntryPersistenceGate<View>>[0]['moon'],
  journal: Journal,
  run: Run,
  preparedCallSet: object,
  ioNotification: Parameters<typeof createInferEntryPersistenceGate<View>>[0]['ioNotification'],
) {
  const bound = bindNodeModelEntryJournal(moon, journal, run);
  const gate = createInferEntryPersistenceGate({moon, preparedCallSet, ioNotification});
  const entries = new WeakMap<object, ReturnType<typeof bound.entryWrite>>();
  return Object.freeze({
    begin(entry: object) {
      return gate(entry, () => {
        const original = bound.entryWrite(entry, preparedCallSet);
        entries.set(entry, original);
        original.save();
        return original;
      }, () => true);
    },
    observeCommitted(entry: object): boolean {
      return entries.get(entry)?.observeCommitted() ?? false;
    },
    readEntry: (slot: number) => bound.readEntry(preparedCallSet, slot),
    settlement(entry: object, active: object, publisher: object, capture: SettlementCapture,
      fundIndex: (bytes: number) => boolean, evidence: EvidenceStorage) {
      const original = entries.get(entry);
      if (original === undefined) throw new Error('ModelCallEntryJournalOriginalUnavailable');
      return original.settlement(active, publisher, capture, fundIndex, evidence);
    },
  });
}
