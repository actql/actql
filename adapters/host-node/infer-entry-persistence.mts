// Installation-only physical save observation. Common owns the Entry/view,
// current authority, one-shot send gate, outcome and cleanup responsibility.
// Fund this adapter's handles/closures/Promise in the installed profile before
// connecting it to a public continuation. It installs no capability itself.
type Provenance = 'immediate' | 'deferred';
type EntryOriginal = Readonly<{entry: object; slot: number; attemptWire: string; authorityWire: string}>;
type ResumeClaim = Readonly<{runId: string; intentId: string; claimant: string; generation: number}>;
type DeferredReference = Omit<ResumeClaim, 'runId'> & Readonly<{checkpointCid: string; resolutionCid: string}>;
type ModelCallReference = Readonly<{
  runId: string; runDefinitionCid: string; preparedInvocationCid: string;
  scopeCid: string; providerBindingCid: string; inputArtifactCid: string;
  taskIndex: number; strategyRevision: number;
  ordinal: number; slotCid: string; attemptIndex: number; attemptCid: string;
  authorityCid?: string; provenance?: Provenance;
}> & Partial<DeferredReference>;
type ImmediateReference = ModelCallReference & Readonly<{attemptWire: string; authorityWire: string}>;
type ResumedReference = ImmediateReference & Pick<DeferredReference, 'checkpointCid' | 'resolutionCid'>;
type Reference = ImmediateReference | ResumedReference;
export type ModelCallReceipt = ModelCallReference & Readonly<{provenance: Provenance; state: string}>;
type AttemptOriginals = Readonly<{entry: Omit<ModelCallReceipt, 'state'>; attemptWire: string; authorityWire: string}>;
type ImmediateChoice = Readonly<{decision?: unknown; parentResume?: Readonly<{claim: ResumeClaim; checkpointCid: string}>}>;
type EnterImmediate = ImmediateChoice & Readonly<{preparedCallSet?: unknown}>;
export type ModelCallEntryJournal = Readonly<{
  readModelAttemptOriginals(reference: ModelCallReference): AttemptOriginals;
  enterImmediateModelCall(reference: ImmediateReference, input: EnterImmediate,
    entry: EntryOriginal['entry']): ModelCallReceipt;
  enterResumedCall(claim: ResumeClaim, reference: ResumedReference,
    entry: EntryOriginal['entry']): ModelCallReceipt;
}>;
type Runtime<View> = Readonly<{
  clientProgramBeginInferCallEntryPersistence(entry: object, preparedCallSet: unknown,
    startSave: (saved: () => void, uncertain: () => void) => void): View | undefined;
}>;
type PersistenceGateOptions<View> = Readonly<{
  moon: Runtime<View>; preparedCallSet: unknown;
  ioNotification: Readonly<{notify(): unknown}>;
}>;
type PersistenceOptions<View> = PersistenceGateOptions<View> & Readonly<{
  journal: ModelCallEntryJournal;
  settled?(entry: object | undefined, receipt: ModelCallReceipt | undefined): void;
}>;

// A known durable return can supply this original Entry's acknowledgement.
// COMMIT uncertainty remains Unknown even if independent recovery later reads
// the row. The persistence view never starts another save for the same Entry.
export function createInferEntryPersistenceGate<View>({moon, preparedCallSet,
  ioNotification}: PersistenceGateOptions<View>) {
  if (typeof moon?.clientProgramBeginInferCallEntryPersistence !== 'function' ||
      typeof ioNotification?.notify !== 'function') {
    throw new TypeError('InferEntryPersistenceUnavailable');
  }
  return function begin<Receipt>(entry: object, save: () => Receipt | PromiseLike<Receipt>,
    confirm: (receipt: Receipt) => boolean, settled?: (entry: object, receipt: Receipt | undefined) => void) {
    return moon.clientProgramBeginInferCallEntryPersistence(entry, preparedCallSet, (saved, uncertain) => {
      const retire = (receipt: Receipt | undefined) => {
        try { settled?.(entry, receipt); }
        catch { /* Physical notification is not authority. */ }
        try { ioNotification.notify(); } catch { /* Wake is not authority. */ }
      };
      const unknown = () => { uncertain(); retire(undefined); };
      let persisted: Receipt | PromiseLike<Receipt>;
      try { persisted = save(); }
      catch { unknown(); return; }
      Promise.resolve(persisted).then(receipt => {
        let accepted: Receipt | undefined;
        try {
          if (confirm(receipt) === true) {
            accepted = receipt;
            saved();
          } else uncertain();
        } catch { uncertain(); }
        finally { retire(accepted); }
      }, unknown);
    });
  };
}

export function createNodeInferEntryPersistence<View>({moon, preparedCallSet, journal,
  ioNotification, settled}: PersistenceOptions<View>) {
  if (typeof journal?.readModelAttemptOriginals !== 'function' ||
      typeof journal?.enterImmediateModelCall !== 'function' ||
      typeof journal?.enterResumedCall !== 'function' ||
      settled !== undefined && typeof settled !== 'function') {
    throw new TypeError('InferEntryPersistenceUnavailable');
  }
  const gate = createInferEntryPersistenceGate({moon, preparedCallSet, ioNotification});
  function begin(original: EntryOriginal, reference: Reference, provenance: Provenance, enter: () => ModelCallReceipt) {
    if (original?.entry === undefined || reference?.ordinal !== original.slot ||
        reference.attemptWire !== original.attemptWire ||
        reference.authorityWire !== original.authorityWire) {
      throw new TypeError('InferEntryPersistenceBindingMismatch');
    }
    const {entry, attemptWire, authorityWire} = original;
    const selected = Object.freeze({...reference});
    return gate(entry, enter, receipt => {
      const saved = journal.readModelAttemptOriginals(receipt);
      return receipt?.state === 'EnteredUnknown' && receipt.provenance === provenance &&
        saved.attemptWire === attemptWire && saved.authorityWire === authorityWire &&
        Object.entries(selected).every(([key, value]) =>
          key === 'attemptWire' || key === 'authorityWire' ||
          ((receipt as ModelCallReceipt & Readonly<Record<string, unknown>>)[key] === value &&
            (saved.entry as typeof saved.entry & Readonly<Record<string, unknown>>)[key] === value));
    }, settled);
  }
  return Object.freeze({
    beginImmediate(original: EntryOriginal, reference: ImmediateReference, {decision, parentResume}: ImmediateChoice = {}) {
      return begin(original, reference, 'immediate', () =>
        journal.enterImmediateModelCall(reference, {decision, preparedCallSet, parentResume}, original.entry));
    },
    beginResumed(original: EntryOriginal, reference: ResumedReference, claim: ResumeClaim) {
      return begin(original, reference, 'deferred', () =>
        journal.enterResumedCall(claim, reference, original.entry));
    },
  });
}
