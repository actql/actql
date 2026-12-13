import {runtimeField, runtimeIsError, runtimeUnboxedReferenceOption}
  from '../host-common/compiler-binding.generated.mjs';
import type {SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import type {runtimeCore} from '../host-common/runtime-core.mjs';
import type {bindCombinedKeyedRawPublication} from '../store-local/combined-keyed-raw-publication.mjs';
import {localSqliteFormat} from '../store-local/local-sqlite-format.generated.mjs';
import type {NodeValuesJournal} from './client-values-journal-bootstrap.mjs';
import type {OpenedSourceCaptures, SourceCaptureStore} from './acquired-effect-continuation.mjs';
import type {openSourceCaptureFiles, SourceCaptureFileHolding} from './local-continuation-evidence.mjs';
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
  files: object;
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
type RestoredModelResponseAdmission = Readonly<{
  checkpoint_cid: string; intent_id: string; claimant: string; generation: number; resolution_cid: string;
}>;
type RestoredModelAttempt = Readonly<{attempt_wire: string; authority_wire: string; authority_cid: string;
  deferred?: RestoredModelResponseAdmission}>;
export type RestoredModelCall = Readonly<{
  slot: number;
  attemptCid: string;
}> & (Readonly<{state: 'EnteredUnknown'; original?: RestoredModelAttempt}> | Readonly<{state: SavedModelSettlement; bundleCid: string}>);
type RestoredModelCallData = Readonly<{attempt_cid: string; state: RestoredModelCall['state'];
  bundle_cid?: string; stopped?: object; original?: RestoredModelAttempt}>;
type SettlementCapture = Readonly<{exporter: object; wire: string}>;
type ModelRawStore = Pick<ReturnType<typeof bindCombinedKeyedRawPublication>, 'readModelRawResponseDescriptor'>;
type ModelRawHolding = Readonly<{semantic_cid: string; holding_cid: string}>;
type AdmittedModelRawHolding = Readonly<{value: object; retained_bytes: bigint}>;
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
export type NodeModelResourceCutEvidenceLoan = <Value extends SynchronousRuntimeData>(
  bounds: Readonly<{maxWireBytes: number; maxDirectoryEntries: number}>, current: () => void,
  use: (input: Omit<EvidenceStorage, 'fund'>, settlement: Omit<EvidenceStorage, 'fund'>,
    originalStateFiles: object) => Value,
) => Promise<Value>;
type CutLayout = Readonly<{layout?: unknown; installation: unknown; runtimeArtifactCid: string;
  layoutArtifactCid: string; probability?: unknown}>;
type CutOrigin = Readonly<{scope: object; compiled: object; definition: object; graph: unknown;
  layout?: unknown; installation: unknown; runtime_artifact_cid: string; layout_artifact_cid: string;
  probability?: unknown; storage: object}>;
type CutEnvelope = Readonly<{maxWireBytes: number; maxNodes: number; maxDepth: number}>;
type CutClaim = Readonly<{claimant: string; generation: number; intentId: string;
  checkpointCid: string; resolutionCid: string}>;
type Runtime = Readonly<{
  clientBindNodeOriginalModelStorage(files: object, key: Uint8Array, maxWire: bigint, current: () => void): unknown;
  clientNodeOriginalModelStateOriginWire(origin: CutOrigin, bytes: number, nodes: number, depth: number): unknown;
  clientCaptureNodeModelCutSlotOriginals(journal: Journal['scopedFacts'], run: OriginalRun, prepared: object,
    evidence: Readonly<{publisher: object; input_storage: EvidenceStorage; settlement_storage: EvidenceStorage;
      raw(slot: number): object | undefined}>): unknown;
  clientSaveNodeOriginalModelState(cut: object, origin: CutOrigin, park: unknown, key: Uint8Array,
    originWire: string, stateWire: string, maxWire: number, maxNodes: number, maxDepth: number,
    maxReservations: bigint, fund: EvidenceStorage['fund'], current: () => void): unknown;
  clientFinishNodeModelResourceCut(matched: object, run: OriginalRun, prepared: object, claim?: ModelEntryResume): unknown;
  clientReadNodeModelResumeAuthorization(journal: Journal['scopedFacts'], target: NodeModelResumeTarget,
    lease: NodeModelResumeLease, scopeCid: string, at: bigint, access: object): unknown;
  clientBindNodeModelEntryWrite(journal: Journal['scopedFacts'], run: OriginalRun,
    entry: object, prepared: object, fund: Run['fundEntry'], resume?: ModelEntryResume): object;
  clientReadNodeModelCallEntry(journal: Journal['scopedFacts'], run: OriginalRun,
    prepared: object, slot: number): object;
  clientReadNodeModelCallSlot(journal: Journal['scopedFacts'], run: OriginalRun, prepared: object,
    publisher: object, slot: number, evidence: EvidenceStorage, raw: object | undefined,
    beforeRead: (bytes: number) => void): object;
  clientReadNodeModelSettlementRawHolding(journal: Journal['scopedFacts'], run: OriginalRun, prepared: object,
    publisher: object, slot: number, evidence: EvidenceStorage): unknown;
  clientAdmitNodeModelRawHolding(wire: string, semanticCid: string, fund: EvidenceStorage['fund']): unknown;
  clientRestoreNodeModelCall(journal: Journal['scopedFacts'], run: OriginalRun, prepared: object,
    publisher: object, slot: number, evidence: EvidenceStorage, raw: object | undefined): object;
  clientBindNodeModelSettlementWrite(journal: Journal['scopedFacts'], run: OriginalRun,
    active: object, prepared: object, entry: object | undefined, publisher: object,
    exporter: object | undefined, wire: string, fund: Run['fundEntry'], evidence: EvidenceStorage,
    retainRefusedStop: ((proof: object) => undefined) | undefined, restoredSlot?: number): () => unknown;
  clientRetainNodeStoppedUnknownModelEvidence(journal: Journal['scopedFacts'], run: OriginalRun, active: object,
    entry: object, publisher: object, evidence: EvidenceStorage): unknown;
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
  clientNodeEffectCaptureModelJournalOriginal(capture: object, compiled: object): unknown;
  clientReadNodeModelScopes(journal: Journal['scopedFacts'], definitionCid: string, fund: Run['fundBody']): object;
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

function modelRunOriginal(run: Omit<Run, 'fundEntry'>): OriginalRun {
  return {compiled: run.compiled, request: run.request, definition: run.definition,
    current: run.current, fund_body: run.fundBody, fund_run: run.fundRun,
    max_scope_bytes: run.maxScopeBytes, max_reservations: BigInt(localSqliteFormat.ordinaryReservationLimit)};
}

type SourceCaptureRun = CapturedInputRun & Pick<Run, 'request' | 'definition'>;
type ScopedSourceCaptureRun = Pick<OriginalRun, 'request' | 'definition' |
  'current' | 'fund_body' | 'fund_run' | 'max_reservations'>;
type SourceCaptureResume = ModelEntryClock & Readonly<{scope_cid: string}>;
type SourceCaptureReadResume = Readonly<{opened(): object; clock(): bigint}>;
type SourceCaptureResumption = Readonly<{
  read?: Readonly<{model?: SourceCaptureResume; source?: SourceCaptureReadResume;
    afterAdmission?(): unknown}>;
  write?: Readonly<{current(): object; clock(): bigint}>;
}>;

type SourceCaptureRuntime = Readonly<{
  clientAuthorizeNodeSourceCaptureRead(journal: Journal['scopedFacts'], run: ScopedSourceCaptureRun,
    runId: string, definitionCid: string, model: SourceCaptureResume | undefined,
    source: SourceCaptureReadResume | undefined): unknown;
  clientSelectNodeSourceCaptureRetainedPrefix(admitted: object,
    logical: Readonly<SourceCaptureRetirement['logical']>, writing: boolean): unknown;
  clientPrepareNodeSourceCapture(journal: Journal['scopedFacts'], run: ScopedSourceCaptureRun, claim: object | undefined,
    retained: readonly SourceCaptureFileHolding[], directory: string, key: Uint8Array, wire: string,
    resumed: object | undefined, clock: (() => bigint) | undefined): unknown;
  clientNodeSourceCaptureCiphertext(prepared: object): unknown;
  clientConfirmNodeSourceCaptureRoster(prepared: object, synced: readonly SourceCaptureFileHolding[]): unknown;
  clientConfirmNodeSourceCapture(prepared: object, retained: readonly SourceCaptureFileHolding[], directory: string): unknown;
  clientOpenNodeSourceCaptureRoster(admitted: object, retained: readonly SourceCaptureFileHolding[]): unknown;
  clientReadNodeSourceCapture(roster: object, directory: string, index: number, maxBytes: number, key: Uint8Array): unknown;
}>;

type SourceCaptureFiles = ReturnType<typeof openSourceCaptureFiles>;
type SourceCaptureRetirement = NonNullable<Awaited<ReturnType<SourceCaptureFiles['readRetirement']>>>;
type SourceCaptureExecutionOwner = Readonly<{token: string; anchor_identity: string}>;
type SourceCaptureRetirementRuntime = Readonly<{
  clientSelectNodeSourceCaptureCleanup(journal: Journal['scopedFacts'], saved: object,
    fund: Run['fundBody'], current: () => boolean, stopped: (token: string, identity: string) => boolean,
    drained: SourceCaptureExecutionOwner | undefined): unknown;
  clientInspectNodeSourceCaptureCleanup(cleanup: object, logical: SourceCaptureRetirement['logical'],
    held: SourceCaptureRetirement['held'], fund: Run['fundBody']): unknown;
  clientBeginNodeSourceCaptureRetirement(cleanup: object, namespaceId: string, cold: boolean,
    prunedSuffix: boolean, logical: SourceCaptureRetirement['logical'], held: SourceCaptureRetirement['held'], fund: Run['fundBody']): unknown;
  clientCheckNodeSourceCaptureRetirementObject(selected: object, holding: SourceCaptureFileHolding,
    directory: string, key: Uint8Array, deletionRecorded: boolean, fund: Run['fundBody']): unknown;
  clientFinishNodeSourceCaptureRetirement(selected: object, removed: SourceCaptureRetirement['logical']): unknown;
  clientCompleteNodeSourceCaptureRetirement(selected: object): unknown;
  clientReleaseNodeEmptySourceCapture(cleanup: object): unknown;
}>;

function sourceCaptureUnavailable() {
  return Object.assign(new Error('SourceCaptureCustodyUnavailable'), {code: 'SourceCaptureCustodyUnavailable'});
}

export function bindNodeSourceCaptureFiles(moon: unknown, {scopedFacts}: Journal,
  run: SourceCaptureRun, files: SourceCaptureFiles, withKey: NodeModelEvidenceLoan,
  assertOwnerCurrent: () => void, physicalClaim?: object,
  resumption?: SourceCaptureResumption): Pick<SourceCaptureStore, 'retainComputationSource'> & Readonly<{
    openComputationSources(view: Readonly<{runId: string; runDefinitionCid: string}>): Promise<OpenedSourceCaptures>;
  }> {
  const runtime = moon as SourceCaptureRuntime;
  const original: ScopedSourceCaptureRun = {
    request: run.request, definition: run.definition,
    current() {assertOwnerCurrent(); return run.current();},
    fund_body: run.fundBody, fund_run: run.fundRun,
    max_reservations: BigInt(localSqliteFormat.ordinaryReservationLimit),
  };
  function current() {
    if (!original.current()) throw sourceCaptureUnavailable();
  }
  async function read(runId: string, definitionCid: string, writing = false) {
    current();
    const admitted = receive<object>(runtime.clientAuthorizeNodeSourceCaptureRead(
      scopedFacts, original, runId, definitionCid, resumption?.read?.model,
      writing ? undefined : resumption?.read?.source));
    if (!writing && resumption?.read?.afterAdmission !== undefined) await resumption.read.afterAdmission();
    const keyId = await withKey(({key}) => files.keyId(key));
    const retained = await files.read(runId, keyId, definitionCid, current, logical =>
      receive<number>(runtime.clientSelectNodeSourceCaptureRetainedPrefix(admitted, logical, writing)));
    return {...retained, keyId, admitted};
  }

  return Object.freeze({
    async retainComputationSource(runId, definitionCid, wire) {
      if (physicalClaim === undefined && resumption?.write === undefined) throw sourceCaptureUnavailable();
      const {keyId, ledger, retained} = await read(runId, definitionCid, true);
      const selectedCapture = await withKey(({key}) => {
        current();
        if (files.keyId(key) !== keyId) throw sourceCaptureUnavailable();
        return receive<object>(runtime.clientPrepareNodeSourceCapture(scopedFacts, original, physicalClaim,
          retained, files.privateStore, key, wire, resumption?.write?.current(), resumption?.write?.clock));
      });
      const prepared = runtimeUnboxedReferenceOption(runtimeField(selectedCapture, 0)) as object | undefined;
      if (prepared === undefined) return runtimeField(selectedCapture, 1) as string;
      const cipher = receive<object>(runtime.clientNodeSourceCaptureCiphertext(prepared));
      const selected = runtimeField(cipher, 0) as SourceCaptureFileHolding;
      await files.publish(runId, keyId, definitionCid, ledger, selected, runtimeField(cipher, 1) as Uint8Array, current,
        synced => {receive(runtime.clientConfirmNodeSourceCaptureRoster(prepared, synced));});
      const synced = await files.read(runId, keyId, definitionCid, current);
      return receive<string>(runtime.clientConfirmNodeSourceCapture(prepared, synced.retained, files.privateStore));
    },
    async openComputationSources({runId, runDefinitionCid}) {
      const {keyId, retained, admitted} = await read(runId, runDefinitionCid);
      const roster = receive<object>(runtime.clientOpenNodeSourceCaptureRoster(admitted, retained));
      return {references: retained.map(holding => holding.semantic_cid), read: (index, maxBytes) => withKey(({key}) => {
        current();
        if (files.keyId(key) !== keyId) throw sourceCaptureUnavailable();
        return Buffer.from(receive<Uint8Array>(runtime.clientReadNodeSourceCapture(roster, files.privateStore, index, maxBytes, key)));
      })};
    },
  });
}

export async function retireNodeModelSourceCaptureFiles(moon: unknown, {scopedFacts}: Journal,
  saved: object, files: SourceCaptureFiles, withKey: NodeModelEvidenceLoan,
  fund: Run['fundBody'], current: () => boolean, namespaceId: string, cold: boolean,
  stopped: (token: string, identity: string) => boolean, drained?: SourceCaptureExecutionOwner) {
  const runtime = moon as SourceCaptureRetirementRuntime;
  function requireCurrent() {
    if (!current()) throw sourceCaptureUnavailable();
  }
  const admitted = runtimeUnboxedReferenceOption(receive(runtime.clientSelectNodeSourceCaptureCleanup(
    scopedFacts, saved, fund, current, stopped, drained)));
  if (admitted === undefined) return;
  const cleanup = runtimeField(admitted, 0) as object;
  const runId = runtimeField(admitted, 1) as string;
  const definitionCid = runtimeField(admitted, 2) as string;
  const keyId = await withKey(({key}) => files.keyId(key));
  let original = await files.readRetirement(runId, keyId, definitionCid, requireCurrent);
  const decision = receive<object>(runtime.clientInspectNodeSourceCaptureCleanup(
    cleanup, original?.logical ?? [], original?.held ?? [], fund));
  const suffix = runtimeUnboxedReferenceOption(runtimeField(decision, 0)) as string | undefined;
  if (suffix !== undefined) {
    if (original === undefined) throw sourceCaptureUnavailable();
    await files.discardUnchargedHolding(original.ledger, suffix, requireCurrent);
  }
  if (runtimeField(decision, 1) === true) {
    receive(runtime.clientReleaseNodeEmptySourceCapture(cleanup));
    return;
  }
  if (suffix !== undefined) original = await files.readRetirement(runId, keyId, definitionCid, requireCurrent);
  const retirement = runtimeUnboxedReferenceOption(receive(runtime.clientBeginNodeSourceCaptureRetirement(cleanup,
    namespaceId, cold, suffix !== undefined, original?.logical ?? [], original?.held ?? [], fund))) as object | undefined;
  if (retirement === undefined) return;
  let selected = runtimeField(retirement, 0) as object;
  try {
    const capacityReturned = runtimeField(retirement, 1);
    if (typeof capacityReturned !== 'boolean') throw sourceCaptureUnavailable();
    if (!capacityReturned) {
      if (original === undefined) throw sourceCaptureUnavailable();
      const removed = await files.retire(original.ledger, async (entry, recorded) => {
        await withKey(({key}) => {
          if (files.keyId(key) !== keyId) throw sourceCaptureUnavailable();
          receive(runtime.clientCheckNodeSourceCaptureRetirementObject(selected, entry, files.privateStore, key, recorded, fund));
        });
      }, requireCurrent);
      selected = receive<object>(runtime.clientFinishNodeSourceCaptureRetirement(selected, removed));
    }
    await files.finishRetirement(runId, original?.ledger, requireCurrent);
    receive(runtime.clientCompleteNodeSourceCaptureRetirement(selected));
  } catch (cause) {
    // Only selected physical retirement transfers cleanup to Host close.
    throw Object.assign(new Error('PublicationStoreCleanupPending', {cause}),
      {code: 'PublicationStoreCleanupPending'});
  }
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

export function nodeEffectCaptureModelJournalOriginal(moon: unknown,
  control: Pick<ReturnType<typeof runtimeCore>['publicationControl'], 'withNodeEffectCompiledRun'>,
  capture: object, compiled: unknown): NodeModelJournalOriginal {
  return control.withNodeEffectCompiledRun(compiled, original =>
    modelJournalOriginal((moon as Runtime).clientNodeEffectCaptureModelJournalOriginal(capture, original)));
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
  function saveSettlement(active: object, prepared: object, entry: object | undefined, publisher: object,
      capture: SettlementCapture | undefined, fund: Run['fundEntry'], evidence: EvidenceStorage,
      retainRefusedStop?: (proof: object) => undefined, restoredSlot?: number) {
    const save = runtime.clientBindNodeModelSettlementWrite(
      scopedFacts, original, active, prepared, entry, publisher, capture?.exporter, capture?.wire ?? '',
      fund, evidence, retainRefusedStop, restoredSlot);
    const saved = receive<object>(save());
    return {state: runtimeField(saved, 0) as SavedModelSettlement | 'StoppedWriteRefused',
      reportRecoveredFailure: runtimeUnboxedReferenceOption(runtimeField(saved, 1)) as (() => void) | undefined};
  }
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
      retainStopped(active: object, publisher: object, evidence: EvidenceStorage) {
        if (confirmedEntry === undefined) throw new Error('ModelCallEntryJournalOriginalUnavailable');
        receive(runtime.clientRetainNodeStoppedUnknownModelEvidence(
          scopedFacts, original, active, confirmedEntry, publisher, evidence));
      },
      settlement(active: object, publisher: object, capture: SettlementCapture | undefined,
        fundIndex: (bytes: number) => boolean, evidence: EvidenceStorage,
        retainRefusedStop?: (proof: object) => undefined) {
        if (settlementSelected || confirmedEntry === undefined) {
          throw new Error('ModelCallEntryJournalOriginalUnavailable');
        }
        settlementSelected = true;
        return saveSettlement(active, prepared, confirmedEntry, publisher, capture, fundIndex, evidence, retainRefusedStop);
      },
    });
  }
  return Object.freeze({
    entryWrite,
    settleRestoredResponse(active: object, prepared: object, slot: number, publisher: object,
        capture: SettlementCapture, fund: Run['fundEntry'], evidence: EvidenceStorage) {
      return saveSettlement(active, prepared, undefined, publisher, capture, fund, evidence, undefined, slot);
    },
    readEntry(preparedCallSet: object, slot: number): SavedModelCallEntry | undefined {
      return runtimeUnboxedReferenceOption(receive(
        runtime.clientReadNodeModelCallEntry(scopedFacts, original, preparedCallSet, slot),
      )) as SavedModelCallEntry | undefined;
    },
    readSlot(preparedCallSet: object, publisher: object, slot: number, evidence: EvidenceStorage,
        raw?: object, beforeRead: (bytes: number) => void = () => {}): SavedModelCall | undefined {
      return runtimeUnboxedReferenceOption(receive(runtime.clientReadNodeModelCallSlot(
        scopedFacts, original, preparedCallSet, publisher, slot, evidence, raw, beforeRead))) as SavedModelCall | undefined;
    },
  });
}

type SelectedCalls = Pick<ReturnType<SelectNodeModelJournal>,
  'calls' | 'resumeAuthorization' | 'persistOriginalSettlement' | 'retainStoppedModelEvidence' | 'readBundle' | 'restoreCalls' | 'readRestoredBundle' |
  'unresolved' | 'resourceCut'>;

function bindNodeModelResourceCutJournal(moon: unknown, journal: Journal, run: OriginalRun,
  prepared: object, publisher: object, withEvidence: NodeModelResourceCutEvidenceLoan,
  fund: EvidenceStorage['fund'], raw: (slot: number) => object | undefined, resume?: ModelResumeJournal) {
  const runtime = moon as Runtime;
  const unavailable = () => new Error('ModelOriginalCurrentCutUnavailable');
  return Object.freeze({
    open(scope: object, graph: unknown, layout: CutLayout, envelope: CutEnvelope,
        bounds: Parameters<NodeModelResourceCutEvidenceLoan>[0], current: () => void) {
      return withEvidence(bounds, current, (input, _, files) => {
        const storage = receive<object>(runtime.clientBindNodeOriginalModelStorage(files, input.key,
          BigInt(bounds.maxWireBytes), current));
        const origin = {scope, compiled: run.compiled, definition: run.definition, graph, layout: layout.layout,
          installation: layout.installation, runtime_artifact_cid: layout.runtimeArtifactCid,
          layout_artifact_cid: layout.layoutArtifactCid, probability: layout.probability, storage};
        const originWire = receive<string>(runtime.clientNodeOriginalModelStateOriginWire(origin,
          envelope.maxWireBytes, envelope.maxNodes, envelope.maxDepth));
        return {origin, originWire};
      });
    },
    capture(bounds: Parameters<NodeModelResourceCutEvidenceLoan>[0], current: () => void) {
      return withEvidence(bounds, current, (input, settlement) =>
        receive<object>(runtime.clientCaptureNodeModelCutSlotOriginals(journal.scopedFacts, run, prepared,
          {publisher, input_storage: {...input, fund}, settlement_storage: {...settlement, fund}, raw})));
    },
    save(cut: object, {origin, originWire}: Readonly<{origin: CutOrigin; originWire: string}>, park: unknown,
        stateWire: string, envelope: CutEnvelope, bounds: Parameters<NodeModelResourceCutEvidenceLoan>[0],
        current: () => void) {
      return withEvidence(bounds, current, input => receive<object>(runtime.clientSaveNodeOriginalModelState(
        cut, origin, park, input.key, originWire, stateWire, envelope.maxWireBytes, envelope.maxNodes,
        envelope.maxDepth, run.max_reservations, fund, current)));
    },
    finish(matched: object, claim?: CutClaim): void {
      if (claim !== undefined && resume === undefined) throw unavailable();
      const selected = claim === undefined ? undefined : {lease: resume!.lease, clock: resume!.clock,
        claim: {claimant: claim.claimant, generation: BigInt(claim.generation)}, intent_id: claim.intentId,
        checkpoint_cid: claim.checkpointCid, resolution_cid: claim.resolutionCid};
      receive(runtime.clientFinishNodeModelResourceCut(matched, run, prepared, selected));
    },
  });
}
export type NodeModelResourceCutJournal = ReturnType<typeof bindNodeModelResourceCutJournal>;

export function bindNodeModelContinuationCalls(moon: unknown, journal: Journal, run: Run,
  preparedCallSet: object, publisher: object, scopeCid: string, withEvidence: NodeModelEvidenceLoan,
  fundEvidence: EvidenceStorage['fund'], fundIndex: Run['fundEntry'],
  resumeJournal?: ModelResumeJournal, stopRecovery?: (proof: object) => never,
  cutEvidence?: NodeModelResourceCutEvidenceLoan, rawStore?: ModelRawStore,
  retainLiveStop = false): SelectedCalls {
  const runtime = moon as Runtime;
  const bound = bindNodeModelEntryJournal(moon, journal, run);
  const runOriginal = modelRunOriginal(run);
  const restoredUnknown = new Map<number, string>();
  let retainedRaw = 0n;
  const rawBySlot = new Map<number, object>();
  const fundRead: EvidenceStorage['fund'] = bytes => fundEvidence(retainedRaw + bytes);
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
  function rawHolding(slot: number, storage: EvidenceStorage) {
    return runtimeUnboxedReferenceOption(receive(runtime.clientReadNodeModelSettlementRawHolding(journal.scopedFacts,
      runOriginal, preparedCallSet, publisher, slot, storage))) as ModelRawHolding | undefined;
  }
  async function savedRaw(slot: number, holding: ModelRawHolding | undefined, beforeRead?: (bytes: number) => void) {
    const admitted = rawBySlot.get(slot);
    if (admitted !== undefined || rawStore === undefined || holding === undefined) return admitted;
    const {semantic_cid: semanticCid, holding_cid: holdingCid} = holding;
    const result = await rawStore.readModelRawResponseDescriptor(semanticCid, holdingCid, async (_bytes, original) => {
      const wire = original.releaseBytes();
      const selected = receive<AdmittedModelRawHolding>(runtime.clientAdmitNodeModelRawHolding(wire, semanticCid, fundRead));
      await original.confirm({name: 'model_raw_descriptor', semanticCid, holdingCid, wire});
      if (!run.current()) throw unavailable();
      return selected;
    }, bytes => {
      beforeRead?.(bytes);
      if (!fundRead(4n * BigInt(bytes))) throw unavailable();
    });
    retainedRaw += result.retained_bytes;
    rawBySlot.set(slot, result.value);
    return result.value;
  }
  async function readBundle(slot: number, known: {bundleCid: string; state: SavedModelSettlement}, beforeRead?: (bytes: number) => void) {
    const holding = rawStore === undefined || rawBySlot.has(slot) ? undefined :
      await withEvidence(storage => rawHolding(slot, {...storage, fund: fundRead}));
    const raw = await savedRaw(slot, holding, beforeRead);
    return withEvidence(storage => {
      const read = bound.readSlot(preparedCallSet, publisher, slot, {...storage, fund: fundRead}, raw, beforeRead);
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
    resourceCut: cutEvidence === undefined ? undefined : bindNodeModelResourceCutJournal(
      moon, journal, runOriginal, preparedCallSet, publisher, cutEvidence, fundRead, slot => rawBySlot.get(slot), resumeJournal),
    async restoreCalls(sendMask) {
      if (rawStore !== undefined) {
        const holdings = await withEvidence(storage => sendMask.map((maySend, slot) =>
          maySend ? undefined : rawHolding(slot, {...storage, fund: fundRead})));
        for (const [slot, holding] of holdings.entries()) await savedRaw(slot, holding);
      }
      return withEvidence(storage => {
        const restored: RestoredModelCall[] = [];
        const evidence = {...storage, fund: fundRead};
        for (const [slot, maySend] of sendMask.entries()) {
          if (maySend) continue;
          const saved = runtimeUnboxedReferenceOption(receive(runtime.clientRestoreNodeModelCall(
            journal.scopedFacts, runOriginal, preparedCallSet, publisher, slot, evidence, rawBySlot.get(slot)))) as RestoredModelCallData | undefined;
          if (saved === undefined) throw unavailable();
          const stopped = runtimeUnboxedReferenceOption(saved.stopped) as object | undefined;
          if (stopped !== undefined) {
            if (stopRecovery !== undefined) stopRecovery(stopped);
            throw Object.assign(new Error('ModelSavedTerminalFailure'), {code: 'ModelSavedTerminalFailure'});
          }
          const {state, attempt_cid: attemptCid, bundle_cid: bundleCid} = saved;
          if (state === 'EnteredUnknown') {
            restoredUnknown.set(slot, attemptCid);
            const original = runtimeUnboxedReferenceOption(saved.original) as RestoredModelAttempt | undefined;
            restored.push({slot, attemptCid, state, original: original === undefined ? undefined : {...original,
              deferred: runtimeUnboxedReferenceOption(original.deferred) as RestoredModelResponseAdmission | undefined}});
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
    retainStoppedModelEvidence(operation, receipt) {
      const selected = original(receipt);
      return withEvidence(storage =>
        operation.withCurrentModelSettlement(undefined, active => selected.write.retainStopped(
          active, publisher, {...storage, fund: fundEvidence})));
    },
    async persistOriginalSettlement(operation, receipt, capture) {
      const restored = restoredUnknown.get(receipt.ordinal);
      const selected = restored === undefined ? original(receipt) : undefined;
      if (selected?.settlement !== undefined) return selected.settlement;
      const exported = capture === undefined ? undefined :
        {exporter: capture.exporter as object, wire: capture.wire};
      const bundleCid = exported === undefined ? undefined : runtime.clientProgramInferCaptureExportIdentity(exported.exporter);
      if (exported !== undefined && bundleCid === undefined) throw unavailable();
      if (selected === undefined) {
        if (restored !== receipt.attemptCid || receipt.scopeCid !== scopeCid ||
            capture === undefined || exported === undefined) throw unavailable();
        const saved = await withEvidence(storage =>
          operation.withCurrentModelSettlement(capture.settlement, active =>
            bound.settleRestoredResponse(active, preparedCallSet, receipt.ordinal, publisher,
              exported, fundIndex, {...storage, fund: fundEvidence})));
        if (saved.state === 'StoppedWriteRefused') throw unavailable();
        restoredUnknown.delete(receipt.ordinal);
        return {...saved, bundleCid};
      }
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
      if (restoredUnknown.size !== 0) return true;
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
