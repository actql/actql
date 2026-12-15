// The original continuation owns these Maps, its retained input leases and
// one installation of the SQLite Journal. Verification borrows those owners
// without making new dispatch or Store authority.
import {checked} from '../host-common/runtime-result.mjs';
import {authorizationDispatchFacts} from '../host-common/authorization-gate.mjs';
import {diagnosticObserver} from '../host-common/diagnostic-observer.mjs';
import {canonicalJson} from '../../packages/sdk/host-port.mjs';
import {bytesCid} from './local-account-config.mjs';
import {checkCapturedInventory, createInstalledModelInputCustody} from './installed-model-input-custody.mjs';

import type {runtimeCore} from '../host-common/runtime-core.mjs';
import type {bindCombinedKeyedRawPublication} from '../store-local/combined-keyed-raw-publication.mjs';
import type {CheckpointRuntime} from './checkpoint-runtime.mjs';
import type {openNodeInferOperation} from './infer-operation.mjs';
import type {Deferral} from './client-checkpoints.mjs';
import type {ModelCheckpointCallSet} from '../host-common/authorization-gate.mjs';
import type {ModelCallEntryJournal, ModelCallReceipt} from './infer-entry-persistence.mjs';

type Originals = ModelCheckpointCallSet;
type Scope = Pick<ModelCallReceipt, typeof scopeKeys[number]>;
type ScopeReference = Scope & Readonly<{checkpointCid?: string}>;
type Slot = Pick<ModelCallReceipt, 'ordinal' | 'slotCid'> &
  Readonly<{modelTaskCid: string; fixedRequestCid: string}>;
type CallSetFacts = ScopeReference & Readonly<{slots: readonly Slot[]; runValidUntil?: string}>;
type Inventory = Omit<CallSetFacts, 'slots'> & Readonly<{
  fixedInputCustody: Readonly<Record<string, unknown>>;
  retryBinding: Readonly<{owner: 'single_attempt_model_execution'; maxAttempts: 1}>;
  slots: readonly (Slot & Readonly<{maxAttempts: 1}>)[];
}>;
type RunIdentity = Pick<Scope, 'runId' | 'runDefinitionCid' | 'preparedInvocationCid'>;
type AttemptIdentity = Pick<ModelCallReceipt, 'attemptCid' | 'attemptIndex'>;
type CurrentCut = Readonly<{
  scope_cid: string; input_artifact_cid: string; fixed_input_receipt_cid: string;
  run_version: number; slots: readonly unknown[];
}>;
type EntryReference = Parameters<ModelCallEntryJournal['readModelAttemptOriginals']>[0];
type Entry = Omit<ModelCallReceipt, 'state'>;
type Settlement = Readonly<{entry: EntryReference; state: 'SavedSuccess' | 'SavedFailure';
  durable: true; evidence: Readonly<Record<string, unknown>>; retryAllowed: false}>;
type SavedCallFacts = Readonly<{attemptCid: string; slotCid: string; captureCid: string; state: Settlement['state']}>;
type ParkFacts = Readonly<{identity: Scope; phase: 'parked' | 'stopping'; cut: CurrentCut}>;
type SavedFacts = ParkFacts & Readonly<{
  documentCid: string; holdingCid: string; storageBindingCid: string; resourceStateCid: string; documentWire: string;
}>;
type JournalObservationFacts = Readonly<{identity: Scope}>;
type Claim = Parameters<ModelCallEntryJournal['enterResumedCall']>[0];
export type ModelCallView = Readonly<{checkpointCid: string | null; slots: readonly Readonly<{
  ordinal: number; slotCid: string; state: CallObservation['state'];
  attempts: readonly (Entry & Readonly<{
    settlement?: Readonly<{evidence?: Readonly<{model_capture_bundle?: Readonly<{cid: string}>}>}> | null;
  }>)[];
}>[]}>;
type Journal = ModelCallEntryJournal & ModelCallObservationJournal &
  Required<Pick<Deferral['journal'], 'admitResume'>> & Readonly<{
  readModelCalls(identity: ScopeReference): ModelCallView;
  getRunState(runId: string): Readonly<{status: string}> | undefined;
  isTerminalRunOutcome(status: unknown): boolean;
  hasUnresolvedModelCalls(runId: string): boolean;
  discoverModelCallSets(selection: Readonly<{runId: string; limit: number}>): readonly Readonly<{
    scopeCid: string; checkpointCid: string | null; inventory: unknown;
    originals: Readonly<{fixedInputReceiptWire?: string}>;
  }>[];
  registerImmediateModelCallSet(input: Readonly<{
    modelCallSet: Originals; declaredResults: unknown;
    parentResume?: Readonly<{claim: Claim; checkpointCid: string}>;
  }>): ModelCallView;
  observeOriginalModelJournal(identity: ScopeReference): object;
  originalModelJournalObservationFacts(observation: object): JournalObservationFacts;
  installOriginalModelJournalPort(observation: object): object;
  originalModelJournalPortCurrent(port: object): unknown;
  originalModelJournalPortInvalidationCurrent(port: object, receipt: object, reference: object,
    park: unknown, request: unknown): unknown;
  reconfirmOriginalModelJournal(observation: object): unknown;
  prepareOriginalModelCurrentCut(observation: object, receipts: Readonly<{parkReceipt: unknown; savedReceipt: unknown}>): object;
  commitOriginalModelCurrentCut(reference: object, claim?: Claim): unknown;
  originalModelCurrentCutObservation(reference: object): object | undefined;
  originalModelCurrentCutOperationStatus(reference: object): Readonly<{state: string}>;
  invalidateOriginalModelCurrentCut(reference: object, request: unknown): object;
}>;
export type ModelCallObservationJournal = Readonly<{
  observeImmediateModelCall(entry: Entry): AwaitableObservation;
  observeResumedCall(entry: Entry): AwaitableObservation;
}>;
type CallObservation = Readonly<{state: 'EnteredUnknown' | 'SavedSuccess' | 'SavedFailure' | 'Unsent'}>;
type AwaitableObservation = CallObservation | PromiseLike<CallObservation>;
type InputCustody = ReturnType<typeof createInstalledModelInputCustody>;
type Token = ReturnType<InputCustody['retain']>;
type StoredInput = Parameters<InputCustody['retain']>;
type Receipt = StoredInput[1];
type Snapshot = StoredInput[2];
type SourceInventory = Readonly<{originals: Originals & ModelInputOriginal; inventory: Inventory;
  scopeCid: string; checkpointCid: string | null;
  restored?: Readonly<{input: Token; sendMask: readonly boolean[]}>}>;
type ApprovedFixedInput = Readonly<{
  body: Uint8Array; receipt: Receipt; checkpointWire: string; reviewWire: string; inventoryWire: string;
}>;
type PendingEntry = Readonly<{entry: unknown; slot: number; callWire: string; attemptWire: string; authorityWire: string}>;
type LiveOwner = Readonly<{
  available: boolean; decision?: unknown; pending?: PendingEntry;
  operation: Pick<ReturnType<typeof openNodeInferOperation>, 'entryCurrent'>;
  currentProvider(): boolean;
}>;
type ResourceCut = Readonly<{
  facts?: ParkFacts;
  current(): boolean;
  invalidationCurrent(request: unknown): unknown;
}>;
type InputIdentity = Readonly<{digest: string; receipt: Receipt; scopeCid: string; inputArtifactCid: string}>;
type CheckpointInstallation = Readonly<{
  journal: Journal;
  readModelInput(receipt: Receipt): Promise<Uint8Array<ArrayBufferLike>>;
  originalModelStateSavedFacts(observation: unknown): SavedFacts;
  originalModelStateSavedObservationCurrent(observation: unknown): unknown;
}>;
type Control = Pick<ReturnType<typeof runtimeCore>['publicationControl'],
  'admit' | 'admitRunEvidence' | 'modelScopedPrivateHoldingCid'>;
type CombinedStore = ReturnType<typeof bindCombinedKeyedRawPublication>;
type PhysicalContentStore = Awaited<ReturnType<CombinedStore['capturedContent']>>;
type Store = Pick<PhysicalContentStore, 'inspectPhysicalHolding' | 'readPrivateEvidence' | 'confirmPrivateEvidence'> &
  Pick<CombinedStore, 'readModelRawResponseDescriptor'>;
type Runtime = Readonly<{
  strategyRunEvidenceAdmit(name: string, wire: string, maxBytes: number, maxNodes: number, maxDepth: number): unknown;
  clientProgramVerifyInferAttachmentAdmission(capture: unknown, authority: unknown, attachment: unknown): unknown;
  clientProgramReadInferCaptureBundle(wire: string, cid: string): unknown;
  clientProgramReleaseInferCaptureBundle(bundle: unknown): unknown;
}>;
type Ports<Installation extends CheckpointInstallation> = Readonly<{
  moon: Runtime; control: Control; store?: Store; storeAuthorityCid: string;
  namespaceId: string; authorityScopeCid: string; runtime: CheckpointRuntime;
  getCheckpoints?(): Installation | undefined;
  observeDiagnostic?: unknown;
}>;
type ModelInputOriginal = Pick<Snapshot['originals'],
  'originalRunWire' | 'preparedInvocationWire' | 'scopeWire' | 'providerBindingWire' |
  'inputArtifactWire' | 'slotWires' | 'expectedBoundary'>;
type EvidenceRole = typeof roles[number];
type StoredBodies = Partial<Record<EvidenceRole, string>>;
type StoredEvidence = Partial<Record<EvidenceRole, Readonly<{cid: string; holdingCid: string}>>>;
type SettledRecord = Readonly<{bodies: StoredBodies; evidence: StoredEvidence;
  state: Settlement['state']; terminalFailure?: true}>;

export const limits = Object.freeze({maxWireBytes: 1048576, maxNodes: 100000, maxDepth: 100});
export const fail: (code: string) => never = code => { throw Object.assign(new Error(code), {code}); };
const parseCore = <Facts extends object>(wire: string): Facts => {
  const value = JSON.parse(wire) as {ok: boolean; code?: string} & Facts;
  if (value.ok !== true) fail(value.code ?? 'InstalledModelAdmissionRejected');
  const {ok, ...facts} = value;
  return facts as Facts;
};
export const same = (a: unknown, b: unknown) => canonicalJson(a) === canonicalJson(b);
export const scopeKeys = ['runId', 'runDefinitionCid', 'preparedInvocationCid', 'scopeCid',
  'providerBindingCid', 'inputArtifactCid', 'taskIndex', 'strategyRevision'] as const;
export const select = <Value extends object, Key extends keyof Value>(value: Value, keys: readonly Key[]) =>
  Object.fromEntries(keys.map(key => [key, value[key]])) as Pick<Value, Key>;
export const entryIdentity = (entry: Entry): Settlement['entry'] => select(entry, entry.provenance === 'deferred'
  ? ['runId', 'runDefinitionCid', 'preparedInvocationCid', 'checkpointCid',
      ...scopeKeys.slice(3), 'ordinal', 'slotCid', 'attemptIndex', 'attemptCid',
      'intentId', 'claimant', 'generation', 'resolutionCid']
  : [...scopeKeys, 'provenance', 'ordinal', 'slotCid', 'attemptIndex', 'attemptCid', 'authorityCid']) as Settlement['entry'];
const originalKeys = ['originalRunWire', 'preparedInvocationWire', 'scopeWire',
  'providerBindingWire', 'inputArtifactWire', 'slotWires', 'expectedBoundary'] as const;
// Hash opaque original wires without the configuration canonicalizer's text normalization.
const originalDigest = (originals: ModelInputOriginal) => bytesCid(Buffer.from(canonicalJson(select(originals, originalKeys))));
const roles = ['model_call_attempt', 'model_attempt_accounting', 'model_attempt_outcome',
  'model_dispatch_authority', 'model_slot_capture', 'model_capture_bundle', 'model_attachment_admission'] as const;


export function createInstalledModelContinuationCustody<Installation extends CheckpointInstallation>({moon, control, store, storeAuthorityCid, namespaceId,
  authorityScopeCid, runtime, getCheckpoints, observeDiagnostic}: Ports<Installation>) {
  const live = new WeakMap<object, LiveOwner>();
  // Route only the original bare park to its existing installed operation's
  // completed Common comparison. Escaped park refs retain no new callback or
  // Owner graph through this weak membership; the operation keeps its borrow.
  const originalResourceCuts = new WeakMap<object, WeakRef<ResourceCut>>();
  function originalResourceCut(park: unknown): ResourceCut & Readonly<{facts: ParkFacts}> {
    const original = originalResourceCuts.get(park as object)?.deref();
    if (original?.facts === undefined || !original.current()) {
      fail('ModelOriginalCurrentCutUnavailable');
    }
    return original as ResourceCut & Readonly<{facts: ParkFacts}>;
  }
  // Synchronous journal checks need the previously authenticated receipt and
  // original digest while a Run is waiting or unknown. They do not need input
  // rows, submitted programs or responses, and cannot authorize a fresh send.
  const inventories = new Map<string, InputIdentity>();
  const diagnostic = diagnosticObserver(observeDiagnostic);
  let checkpointInstallation: Readonly<{checkpoints: Installation; journal: Journal}> | undefined;
  const {retain, ownedInput, release, usage, changed, hasRetainedReceipt, firstRetained, leaseReceiptWire} =
    createInstalledModelInputCustody({inventorySize: () => inventories.size, retireReceipt, diagnostic, fail});
  function retireReceipt(receiptWire: string) {
    const held = inventories.get(receiptWire);
    if (held === undefined || hasRetainedReceipt(receiptWire)) return;
    const journal = checkpoints().journal;
    const state = journal.getRunState(held.receipt.runId);
    const records = journal.discoverModelCallSets({runId: held.receipt.runId, limit: 100});
    const absent = records.length < 100 &&
      !records.some(record => record.originals.fixedInputReceiptWire === receiptWire);
    if (absent || state !== undefined && journal.isTerminalRunOutcome(state.status) &&
        !journal.hasUnresolvedModelCalls(held.receipt.runId)) {
      inventories.delete(receiptWire);
      changed();
    }
  }
  const checkpoints = () => {
    const value = getCheckpoints?.();
    if (value === undefined) fail('InstalledModelJournalRequired');
    if (checkpointInstallation !== undefined &&
        (checkpointInstallation.checkpoints !== value || checkpointInstallation.journal !== value.journal)) {
      fail('InstalledModelJournalChanged');
    }
    return value;
  };
  function installOriginalJournal() {
    const value = checkpoints();
    if (value.journal === undefined) fail('InstalledModelJournalRequired');
    checkpointInstallation ??= {checkpoints: value, journal: value.journal};
    return value;
  }
  function admittedInventory(originals: Originals, immediate: boolean, token?: Token): Inventory {
    const retained = token ?? firstRetained(originals.fixedInputReceiptWire);
    const prior = inventories.get(originals.fixedInputReceiptWire);
    if (retained === undefined && prior === undefined || retained?.available === false) {
      fail('ModelFixedInputCustodyUnavailable');
    }
    const admitted = retained === undefined ? prior! : {
      digest: originalDigest(retained.snapshot!.originals), receipt: retained.receipt,
      scopeCid: retained.snapshot!.scopeCid, inputArtifactCid: retained.snapshot!.inputArtifactCid};
    if (originalDigest(originals as Originals & ModelInputOriginal) !== admitted.digest) fail('ModelFixedInputOriginalMismatch');
    const facts = parseCore<CallSetFacts>((immediate ? runtime.modelImmediateCallSetAdmit
      : runtime.modelCallSetAdmit)(canonicalJson(originals)));
    if (facts.scopeCid !== admitted.scopeCid ||
        facts.inputArtifactCid !== admitted.inputArtifactCid) fail('ModelFixedInputOriginalMismatch');
    if (retained !== undefined && getCheckpoints !== undefined) {
      inventories.set(originals.fixedInputReceiptWire, admitted);
    }
    return inventoryWithInput(facts, admitted.receipt);
  }
  function inventoryWithInput(facts: CallSetFacts, receipt: Receipt): Inventory {
    return JSON.parse(canonicalJson({...facts, fixedInputCustody: {...receipt, inputArtifactCid: facts.inputArtifactCid},
      retryBinding: {owner: 'single_attempt_model_execution', maxAttempts: 1},
      slots: facts.slots.map(slot => ({...slot, maxAttempts: 1}))})) as Inventory;
  }
  async function readSettled({originals, entry, attemptWire, authorityWire}:
    Readonly<{originals: Originals; entry: Entry; attemptWire: string; authorityWire: string}>,
    retainRecord?: (record: SettledRecord) => void, beforeRead?: (bytes: number) => void): Promise<Settlement | null> {
    if (store === undefined) fail('ModelSavedCustodyUnavailable');
    const definition = control.admit('run_definition',
      (JSON.parse(originals.originalRunWire) as {runDefinitionWire: string}).runDefinitionWire, limits);
    const bodies: StoredBodies = {};
    const evidence: StoredEvidence = {};
    for (const name of roles) {
      const holdingCid = control.modelScopedPrivateHoldingCid(definition, storeAuthorityCid, entry, name);
      const holding = await store.inspectPhysicalHolding(holdingCid);
      if (holding === undefined) break;
      // Optional Evidence reserves its copy envelope before private decoding.
      // Normal execution restoration keeps its existing Store-owned limits.
      beforeRead?.(holding.objects.reduce((sum, object) => sum + object.byte_count, 0));
      // The Store's selected holding reader already checks the exact manifest CID.
      const wire = new TextDecoder('utf-8', {fatal: true}).decode(
        await store.readPrivateEvidence(name, holding.manifest_cid as string, holdingCid));
      if (await store.confirmPrivateEvidence({name, semanticCid: holding.manifest_cid, holdingCid, wire}) === undefined) {
        fail('ModelSettlementCustodyLost');
      }
      bodies[name] = wire;
      evidence[name] = {cid: holding.manifest_cid as string, holdingCid};
    }
    if (roles.slice(0, 4).some(role => bodies[role] === undefined)) return null;
    if (bodies.model_call_attempt !== attemptWire || bodies.model_dispatch_authority !== authorityWire) {
      fail('ModelSettlementAttemptMismatch');
    }
    if (bodies.model_slot_capture === undefined || bodies.model_capture_bundle === undefined) {
      if (roles.slice(0, 4).some(role => bodies[role] === undefined)) return null;
      const admitted = JSON.parse(runtime.modelStoppedCallAdmit(canonicalJson(originals), entry.ordinal,
        attemptWire, authorityWire, bodies.model_attempt_accounting!, bodies.model_attempt_outcome!));
      if (admitted.ok !== true) return null;
      if (admitted.attemptCid !== entry.attemptCid || admitted.slotCid !== entry.slotCid ||
          admitted.accountingCid !== evidence.model_attempt_accounting!.cid ||
          admitted.outcomeCid !== evidence.model_attempt_outcome!.cid) fail('ModelStoppedProofMismatch');
      const record = Object.freeze({bodies, evidence, state: 'SavedFailure', terminalFailure: true as const});
      retainRecord?.(record);
      return {entry: entryIdentity(entry), state: 'SavedFailure', durable: true,
        evidence: {...evidence, terminalFailure: true}, retryAllowed: false};
    }
    const capture = control.admitRunEvidence('model_slot_capture', bodies.model_slot_capture, limits);
    // The physical Model owner seals this inventory into its slot capture.
    // Store schema admission alone cannot substitute another Ref or call.
    checked(moon.clientProgramVerifyInferAttachmentAdmission(
      checked(moon.strategyRunEvidenceAdmit('model_slot_capture', capture.wire, 16384, 1024, 20)),
      checked(moon.strategyRunEvidenceAdmit('model_dispatch_authority', authorityWire, 16384, 1024, 20)),
      bodies.model_attachment_admission === undefined ? undefined : checked(
        moon.strategyRunEvidenceAdmit('model_attachment_admission', bodies.model_attachment_admission,
          16384, 1024, 20))));
    const outcome = JSON.parse(capture.wire).outcome;
    const bundle = checked(moon.clientProgramReadInferCaptureBundle(bodies.model_capture_bundle,
      evidence.model_capture_bundle!.cid));
    try {
      const document = JSON.parse(bodies.model_capture_bundle);
      if (document.captures.length !== (outcome === 'ok' ? 1 : 0)) fail('ModelSettlementResponseMismatch');
      const observationWire = outcome === 'ok' ? canonicalJson(document.captures[0].evidence) : undefined;
      const admitSaved = (rawWire: string | undefined) => parseCore<SavedCallFacts>(runtime.modelSavedCallAdmit(
        canonicalJson(originals), entry.ordinal, attemptWire, authorityWire, bodies.model_attempt_accounting!,
        bodies.model_attempt_outcome!, bodies.model_slot_capture!, observationWire, rawWire));
      const savedOutcome = JSON.parse(bodies.model_attempt_outcome!) as {
        reported_response?: {raw_response_artifact_cid: string};
      };
      let facts: SavedCallFacts;
      if (savedOutcome.reported_response !== undefined) {
        const semanticCid = savedOutcome.reported_response?.raw_response_artifact_cid;
        const holdingCid = control.modelScopedPrivateHoldingCid(definition, storeAuthorityCid, entry,
          'model_raw_response', 'entered');
        facts = await store.readModelRawResponseDescriptor(semanticCid, holdingCid,
          async (_bytes, raw) => {
            const wire = raw.releaseBytes();
            const admitted = admitSaved(wire);
            await raw.confirm({name: 'model_raw_descriptor', semanticCid, holdingCid, wire});
            return admitted;
          }, beforeRead);
      } else {
        facts = admitSaved(undefined);
      }
      if (facts.attemptCid !== entry.attemptCid || facts.slotCid !== entry.slotCid ||
          facts.captureCid !== evidence.model_slot_capture!.cid) fail('ModelSettlementProofMismatch');
      const record = Object.freeze({bodies, evidence, state: facts.state});
      retainRecord?.(record);
      return {entry: entryIdentity(entry), state: facts.state, durable: true, evidence, retryAllowed: false};
    } finally { moon.clientProgramReleaseInferCaptureBundle(bundle); }
  }
  const verifier = Object.freeze({
    admitOriginalRun: ({originalRunWire}: Pick<Originals, 'originalRunWire'>) =>
      parseCore<RunIdentity>(runtime.modelOriginalRunAdmit(originalRunWire)),
    admitCallSet: (originals: Originals) => admittedInventory(originals, false),
    admitImmediateCallSet: (originals: Originals) => admittedInventory(originals, true),
    admitAttempt: ({originals, slot, attemptWire, authorityWire, attemptIndex}: Readonly<{
      originals: Originals; slot: Slot; attemptWire: string; authorityWire: string; attemptIndex: number;
    }>) =>
      parseCore<AttemptIdentity>(runtime.modelImmediateCallAttemptAdmit(canonicalJson(originals), slot.ordinal,
        attemptWire, authorityWire, attemptIndex)),
    // JSON serialization preserves journal data strings verbatim. The bounded
    // Common issuer supplies canonical data identities, not current grants.
    projectOriginalJournalIdentity: ({originals, row}: Readonly<{originals: Originals; row: object}>) =>
      parseCore<Readonly<Record<string, unknown>>>(
        runtime.modelOriginalJournalIdentity(JSON.stringify(originals), JSON.stringify(row))),
    projectOriginalCurrentCut: ({facts}: Readonly<{facts: JournalObservationFacts}>) =>
      parseCore<{cut: CurrentCut}>(runtime.modelOriginalJournalCutData(JSON.stringify(facts))).cut,
    originalStateSaved: Object.freeze({
      inspect: (observation: unknown) => checkpoints().originalModelStateSavedFacts(observation),
      current: (observation: unknown) => checkpoints().originalModelStateSavedObservationCurrent(observation),
    }),
    originalResourceCut: Object.freeze({
      inspect: (park: unknown) => originalResourceCut(park).facts,
      current: (park: unknown) => {
        const original = originalResourceCuts.get(park as object)?.deref();
        return original?.facts !== undefined && original.current() ? park : undefined;
      },
      invalidationCurrent: (request: unknown, park: unknown) => originalResourceCut(park).invalidationCurrent(request),
    }),
    admitImmediateEntry({decision, preparedCallSet, inventory, originals, slot, attemptIndex,
      attemptCid, attemptWire, authorityWire, at}: Readonly<{
        decision: unknown; preparedCallSet: unknown; inventory: Inventory; originals: Originals; slot: Slot;
        attemptIndex: number; attemptCid: string; attemptWire: string; authorityWire: string; at: string;
      }>) {
      const owner = live.get(preparedCallSet as object);
      const facts = authorizationDispatchFacts(decision);
      const pending = owner?.pending;
      if (!owner?.available || owner.decision !== decision || facts === undefined ||
          facts.configurationCid !== (originals as Originals & ModelInputOriginal).expectedBoundary.configuration_cid ||
          facts.principal !== (originals as Originals & ModelInputOriginal).expectedBoundary.principal ||
          pending?.slot !== slot.ordinal || pending.callWire !== originals.slotWires[slot.ordinal] ||
          pending.attemptWire !== attemptWire || pending.authorityWire !== authorityWire ||
          !owner.operation.entryCurrent(pending.entry, preparedCallSet) ||
          owner.currentProvider() !== true || Date.parse(at) >= Date.parse(inventory.runValidUntil!)) {
        fail('ModelImmediateOwnerRejected');
      }
      const attempted = parseCore<AttemptIdentity>(runtime.modelImmediateCallAttemptAdmit(canonicalJson(originals),
        slot.ordinal, attemptWire, authorityWire, attemptIndex));
      if (attempted.attemptCid !== attemptCid) fail('ModelImmediateOwnerRejected');
      const authority = control.admitRunEvidence('model_dispatch_authority', authorityWire, limits);
      return {...select(inventory, scopeKeys), ordinal: slot.ordinal, slotCid: slot.slotCid,
        attemptIndex, attemptCid, authorityCid: authority.identity, current: true,
        admittedAt: at, runValidUntil: inventory.runValidUntil!, dispatchValidUntil: inventory.runValidUntil!};
    },
    verifySettlement: readSettled,
  });
  // The canonical Journal has already checked the approval, Review and the
  // complete immutable scope. The installed execution borrows that same
  // inventory and retains only the decoded fixed input it consumes.
  function retainApprovedInput(input: ApprovedFixedInput) {
    const {body, receipt, checkpointWire, reviewWire, inventoryWire} = input;
    const snapshot = decodeSnapshot(body);
    const facts = JSON.parse(inventoryWire) as CallSetFacts;
    const {scopeCid, checkpointCid} = facts;
    const fixedInputReceiptWire = canonicalJson(receipt);
    if (checkpointCid === undefined || snapshot.scopeCid !== scopeCid ||
        snapshot.inputArtifactCid !== facts.inputArtifactCid || receipt.runId !== facts.runId ||
        receipt.runDefinitionCid !== facts.runDefinitionCid) fail('ModelSnapshotBindingMismatch');
    const originals = Object.freeze({...snapshot.originals, fixedInputReceiptWire, checkpointWire, reviewWire});
    const inventory = inventoryWithInput(facts, receipt);
    const retained = retainSnapshot(fixedInputReceiptWire, receipt, snapshot, body.byteLength);
    return Object.freeze({input: retained, restore(sendMask: readonly boolean[]): SourceInventory {
      if (sendMask.length !== inventory.slots.length) fail('ModelSnapshotBindingMismatch');
      return Object.freeze({originals, inventory, scopeCid, checkpointCid,
        restored: Object.freeze({input: retained, sendMask: Object.freeze(sendMask)})});
    }});
  }
  function retainDirectInput(scopeCid: string, receipt: Receipt, body: Uint8Array,
      readMask: (count: number) => readonly boolean[]) {
    const snapshot = decodeSnapshot(body);
    if (snapshot.version !== 'actql-installed-model-input/0.1' || snapshot.scopeCid !== scopeCid) {
      fail('ModelSnapshotBindingMismatch');
    }
    const fixedInputReceiptWire = canonicalJson(receipt);
    const originals = Object.freeze({...snapshot.originals, fixedInputReceiptWire});
    const input = retainSnapshot(fixedInputReceiptWire, receipt, snapshot, body.byteLength);
    try {
      const inventory = admittedInventory(originals as Originals, true, input);
      const sendMask = readMask(inventory.slots.length);
      if (inventory.runId !== receipt.runId ||
          inventory.runDefinitionCid !== receipt.runDefinitionCid || sendMask.length !== inventory.slots.length) {
        fail('ModelSnapshotBindingMismatch');
      }
      return Object.freeze({originals, inventory, scopeCid, checkpointCid: null,
        restored: Object.freeze({input, sendMask: Object.freeze(sendMask)})});
    } catch (error) { release(input); throw error; }
  }
  function decodeSnapshot(body: Uint8Array<ArrayBufferLike>): Snapshot {
    const wire = new TextDecoder('utf-8', {fatal: true}).decode(body);
    return JSON.parse(wire) as Snapshot;
  }
  function retainSnapshot(receiptWire: string, receipt: Receipt, snapshot: Snapshot, bytes: number): Token {
    checkCapturedInventory(snapshot.capturedContent, receipt.runDefinitionCid,
      snapshot.capturedContentBinding, fail);
    return retain(receiptWire, receipt, snapshot, bytes);
  }
  async function prime(record: SourceInventory) {
    if (record.restored !== undefined) {
      const {input} = record.restored;
      ownedInput(input, record.inventory.runDefinitionCid);
      if (leaseReceiptWire(input) !== record.originals.fixedInputReceiptWire) {
        fail('ModelFixedInputCustodyUnavailable');
      }
      return input;
    }
    const receiptWire = record.originals.fixedInputReceiptWire;
    const receipt = JSON.parse(receiptWire) as Receipt;
    if (receipt.runId !== record.inventory.runId ||
        receipt.runDefinitionCid !== record.inventory.runDefinitionCid) fail('ModelSnapshotBindingMismatch');
    const bytes = await checkpoints().readModelInput(receipt);
    const snapshot = decodeSnapshot(bytes);
    if (snapshot.version !== 'actql-installed-model-input/0.1' ||
        snapshot.scopeCid !== record.scopeCid || receipt.runId !== record.inventory.runId ||
        receipt.runDefinitionCid !== record.inventory.runDefinitionCid) fail('ModelSnapshotBindingMismatch');
    const token = retainSnapshot(receiptWire, receipt, snapshot, bytes.byteLength);
    try {
      admittedInventory(record.originals, record.checkpointCid === null, token);
      return token;
    } catch (error) { release(token); throw error; }
  }
function projectObservation<Observed extends CallObservation | Readonly<{state: 'StoppedWriteRefused'}>>(
    entry: Entry, result: Observed): Observed {
    diagnostic('model_call_observed', {ref: {namespaceId, authorityScopeCid,
      runDefinitionCid: entry.runDefinitionCid}, task: entry.taskIndex,
      attempt: entry.attemptIndex, attemptCid: entry.attemptCid, slot: entry.ordinal,
      outcome: {SavedSuccess: 'succeeded', SavedFailure: 'failed', StoppedWriteRefused: 'unknown',
        EnteredUnknown: 'unknown', Unsent: 'pending'}[result.state]});
    return result;
  }
  async function observe(entry: Entry, journal: ModelCallObservationJournal = checkpoints().journal) {
    const result = await (entry.provenance === 'immediate'
      ? journal.observeImmediateModelCall(entry)
      : journal.observeResumedCall(entry));
    return projectObservation(entry, result);
  }
  return Object.freeze({live, originalResourceCuts, diagnostic, retain, ownedInput, release, usage, leaseReceiptWire,
    retireReceipt, checkpoints, installOriginalJournal, admittedInventory, readSettled, verifier, prime, retainApprovedInput, retainDirectInput, observe,
    projectObservation,
    get checkpointInstallation() { return checkpointInstallation; }});
}
