import type {openSqliteCheckpointJournal} from './sqlite-checkpoint-journal.mjs';

// Installation-only physical save observation. Common owns the Entry/view,
// current authority, one-shot send gate, outcome and cleanup responsibility.
// Fund this adapter's handles/closures/Promise in the installed profile before
// connecting it to a public continuation. It installs no capability itself.
type Provenance = 'immediate' | 'deferred';
type EntryOriginal = Readonly<{entry: object; slot: number; attemptWire: string; authorityWire: string}>;
type OriginalJournal = ReturnType<typeof openSqliteCheckpointJournal>;
type ImmediateReference = Parameters<OriginalJournal['enterImmediateModelCall']>[0];
type ResumedReference = Parameters<OriginalJournal['enterResumedCall']>[1];
type Reference = ImmediateReference | ResumedReference;
export type ModelCallReceipt = Omit<ReturnType<OriginalJournal['enterImmediateModelCall']>,
  'admittedAt' | 'modelGrantExpiresAt' | 'admission'>;
type AttemptOriginals = Readonly<{entry: Omit<ModelCallReceipt, 'state'>; attemptWire: string; authorityWire: string}>;
type EnterImmediate = NonNullable<Parameters<OriginalJournal['enterImmediateModelCall']>[1]>;
type ImmediateChoice = Omit<EnterImmediate, 'preparedCallSet'>;
type ResumeClaim = Parameters<OriginalJournal['enterResumedCall']>[0];
export type ModelCallEntryJournal = Readonly<{
  readModelAttemptOriginals(reference: Parameters<OriginalJournal['readModelAttemptOriginals']>[0]): AttemptOriginals;
  enterImmediateModelCall(reference: ImmediateReference, input: EnterImmediate,
    entry: EntryOriginal['entry']): ModelCallReceipt;
  enterResumedCall(claim: ResumeClaim, reference: ResumedReference,
    entry: EntryOriginal['entry']): ModelCallReceipt;
}>;
type Runtime<View, Observation> = Readonly<{
  clientProgramCreateInferCallEntryPersistence(entry: object, preparedCallSet: unknown,
    poll: () => Observation): View | undefined;
  clientProgramAcknowledgeSavedInferCallEntry(entry: object, preparedCallSet: unknown): unknown;
  clientProgramInferCallEntryPersistencePending(): Observation;
  clientProgramInferCallEntryPersistenceUnknown(): Observation;
  clientProgramInferCallEntryPersistenceSaved(ack: unknown): Observation;
}>;
type PersistenceGateOptions<View, Observation> = Readonly<{
  moon: Runtime<View, Observation>; preparedCallSet: unknown;
  ioNotification: Readonly<{notify(): unknown}>;
}>;
type PersistenceOptions<View, Observation> = PersistenceGateOptions<View, Observation> & Readonly<{
  journal: ModelCallEntryJournal;
  settled?(entry: object | undefined, receipt: ModelCallReceipt | undefined): void;
}>;

// A known durable return can supply this original Entry's acknowledgement.
// COMMIT uncertainty remains Unknown even if independent recovery later reads
// the row. The persistence view never starts another save for the same Entry.
export function createInferEntryPersistenceGate<View, Observation>({moon, preparedCallSet,
  ioNotification}: PersistenceGateOptions<View, Observation>) {
  if (typeof moon?.clientProgramCreateInferCallEntryPersistence !== 'function' ||
      typeof moon?.clientProgramAcknowledgeSavedInferCallEntry !== 'function' ||
      typeof moon?.clientProgramInferCallEntryPersistencePending !== 'function' ||
      typeof moon?.clientProgramInferCallEntryPersistenceUnknown !== 'function' ||
      typeof moon?.clientProgramInferCallEntryPersistenceSaved !== 'function' ||
      typeof ioNotification?.notify !== 'function') {
    throw new TypeError('InferEntryPersistenceUnavailable');
  }
  const views = new WeakMap<object, View>();
  return function begin<Receipt>(entry: object, save: () => Receipt | PromiseLike<Receipt>,
    confirm: (receipt: Receipt) => boolean, settled?: (entry: object, receipt: Receipt | undefined) => void) {
    const existing = views.get(entry);
    if (existing !== undefined) return existing;
    let observation = moon.clientProgramInferCallEntryPersistencePending();
    const view = moon.clientProgramCreateInferCallEntryPersistence(entry, preparedCallSet, () => observation);
    if (view === undefined) return undefined;
    views.set(entry, view);
    const retire = (receipt: Receipt | undefined) => {
      try { settled?.(entry, receipt); }
      catch { /* Physical notification is not authority. */ }
      try { ioNotification.notify(); } catch { /* Wake is not authority. */ }
    };
    const unknown = () => {
      observation = moon.clientProgramInferCallEntryPersistenceUnknown();
      retire(undefined);
    };
    let persisted: Receipt | PromiseLike<Receipt>;
    try { persisted = save(); }
    catch {
      unknown();
      return view;
    }
    Promise.resolve(persisted).then(receipt => {
      let accepted: Receipt | undefined;
      try {
        if (confirm(receipt) === true) {
          accepted = receipt;
          const ack = moon.clientProgramAcknowledgeSavedInferCallEntry(entry, preparedCallSet);
          observation = ack === undefined
            ? moon.clientProgramInferCallEntryPersistenceUnknown()
            : moon.clientProgramInferCallEntryPersistenceSaved(ack);
        } else observation = moon.clientProgramInferCallEntryPersistenceUnknown();
      } catch {
        observation = moon.clientProgramInferCallEntryPersistenceUnknown();
      } finally {
        retire(accepted);
      }
    }, unknown);
    return view;
  };
}

export function createNodeInferEntryPersistence<View, Observation>({moon, preparedCallSet, journal,
  ioNotification, settled}: PersistenceOptions<View, Observation>) {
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
