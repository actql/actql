// Physical custody of one encrypted private publication body. The semantic
// binding must already have been issued by the MoonBit publication owner.
const holdingNames = [
  'effect_preview', 'effect_capture', 'effect_catalog', 'credential_raw_observation', 'model_capture_bundle',
  'model_slot_capture', 'model_invocation_evidence', 'model_call_attempt', 'model_attempt_accounting',
  'model_attempt_outcome', 'model_dispatch_authority', 'model_attachment_admission', 'observation_set',
  'run_invocation', 'source_evidence', 'model_raw_response', 'lookup_raw_response', 'content_input_artifact',
  'content_evidence', 'content_generation', 'installation_publication',
] as const;

type Awaitable<Value> = Value | PromiseLike<Value>;
type BindingFields = Readonly<{semanticCid: string; holdingCid: string; wire: string}>;
type HoldingBinding = BindingFields & Readonly<{name: string; contentCid?: string; byteCount?: number}>;
type RawName = 'model_raw_response' | 'lookup_raw_response';
type WireName = Exclude<typeof holdingNames[number], RawName>;
type WireBinding = BindingFields & Readonly<{name: WireName; contentCid?: never; byteCount?: never}>;
type RawBinding = BindingFields & Readonly<{contentCid: string; byteCount: number}>;
type HoldingRequest = [binding: WireBinding, rawBytes?: undefined, beforeCommit?: BeforeHoldingCommit] |
  [binding: RawBinding & Readonly<{name: RawName}>, rawBytes: Uint8Array];
type PhysicalHolding = Readonly<{
  version: 'actql-local-physical-holding/0.1';
  namespace: 'publication-private';
  holding_cid: string;
  manifest_cid: string;
  objects: readonly Readonly<{cid: string; byte_count: number}>[];
}>;
export type BeforeHoldingCommit = (record: PhysicalHolding) => Awaitable<void>;
type PreparedOwner = Readonly<{
  status(): Readonly<{pending: boolean}>;
  release(): Awaitable<unknown>;
}>;
type EncryptedObject = Readonly<{physicalCid: string; bytes: number; prepared: PreparedOwner}>;
type RawConfirmation = Readonly<{record: PhysicalHolding}>;
type HoldingStore = Readonly<{
  preparePrivateEvidence?(name: string, wire: string, semanticCid: string): Awaitable<EncryptedObject>;
  confirmPrivateEvidence?(binding: WireBinding): Awaitable<PhysicalHolding | undefined>;
  prepareLookupRawEvidence?(binding: RawBinding, bytes: Uint8Array): Awaitable<readonly EncryptedObject[]>;
  prepareModelRawEvidence?(binding: RawBinding, bytes: Uint8Array): Awaitable<readonly EncryptedObject[]>;
  confirmLookupRawEvidence?(binding: RawBinding): Awaitable<RawConfirmation | undefined>;
  confirmModelRawEvidence?(binding: RawBinding): Awaitable<RawConfirmation | undefined>;
  commitPhysicalHolding(record: PhysicalHolding, prepared: readonly PreparedOwner[]): Awaitable<unknown>;
}>;
type HoldingStatus = Readonly<{
  committed: boolean;
  abandoned: boolean;
  abandoning: boolean;
  operationPending: boolean;
  preparedPending: boolean;
}>;
type HoldingOwner = Readonly<{
  binding: HoldingBinding;
  status(): HoldingStatus;
  retry(): Promise<PhysicalHolding>;
  commit(): Promise<PhysicalHolding>;
  abort(): Promise<boolean>;
}>;
type WritableFailure = {
  message?: string;
  code?: string;
  cleanupPending?: boolean;
  cleanupHandle?: PreparedOwner | HoldingOwner;
  reconciliationFailure?: unknown;
};

const fail: (code: string) => never = code => {
  throw Object.assign(new Error(code), {code});
};
const pendingCleanup = (owner: HoldingOwner) => Object.assign(
  new Error('PrivatePublicationHoldingCleanupPending'),
  {code: 'PrivatePublicationHoldingCleanupPending',
    cleanupPending: true, cleanupHandle: owner},
);

// Check all diagnostic slots before attaching any of them. Extensibility does
// not make existing own/inherited read-only properties or accessors writable.
// Keep that original failure as the cause without invoking diagnostic setters
// or replacing/recreating its custody owner.
const writableFailure = (error: unknown): WritableFailure => {
  if (error !== null && typeof error === 'object' && Object.isExtensible(error)) {
    let writable = true;
    for (const field of ['cleanupPending', 'cleanupHandle', 'reconciliationFailure']) {
      let receiver: object | null = error;
      while (receiver !== null) {
        const descriptor = Object.getOwnPropertyDescriptor(receiver, field);
        if (descriptor !== undefined) {
          if (descriptor.writable !== true) writable = false;
          break;
        }
        receiver = Object.getPrototypeOf(receiver);
      }
      if (!writable) break;
    }
    if (writable) return error as WritableFailure;
  }
  const failure = new Error((error as WritableFailure | null | undefined)?.message, {cause: error}) as Error & WritableFailure;
  if (typeof (error as WritableFailure | null | undefined)?.code === 'string') failure.code = (error as WritableFailure).code;
  return failure;
};

export function preparePrivatePublicationHolding(store: HoldingStore, ...request: HoldingRequest): HoldingOwner;
export function preparePrivatePublicationHolding(store: HoldingStore, binding: HoldingBinding, rawBytes?: Uint8Array,
  beforeCommit?: BeforeHoldingCommit) {
  const lookupRaw = binding?.name === 'lookup_raw_response';
  const raw = lookupRaw || binding?.name === 'model_raw_response';
  const prepareRaw = lookupRaw ? 'prepareLookupRawEvidence' : 'prepareModelRawEvidence';
  const confirmRaw = lookupRaw ? 'confirmLookupRawEvidence' : 'confirmModelRawEvidence';
  if (!store || typeof (raw ? store[confirmRaw] :
      store.confirmPrivateEvidence) !== 'function' ||
      typeof (raw ? store[prepareRaw] :
        store.preparePrivateEvidence) !== 'function' ||
      typeof store.commitPhysicalHolding !== 'function' ||
      !binding || !(holdingNames as readonly string[]).includes(binding.name) ||
      typeof binding.semanticCid !== 'string' ||
      typeof binding.holdingCid !== 'string' ||
      typeof binding.wire !== 'string' ||
      (raw && !(rawBytes instanceof Uint8Array)) ||
      (!raw && rawBytes !== undefined)) {
    fail('InvalidPrivatePublicationHolding');
  }
  const owned = Object.freeze({...binding});
  // This is the original transport backing, not a reconstructed String.
  // Its retention is part of the Model caller's funded phase until retirement.
  let originalBytes = rawBytes;
  let prepared: readonly PreparedOwner[] | undefined;
  let constructionCleanup: PreparedOwner | undefined;
  let record: PhysicalHolding | undefined;
  let committed = false;
  let abandoned = false;
  let abandoning = false;
  let flight: Promise<PhysicalHolding> | undefined;
  let abortFlight: Promise<boolean> | undefined;
  const releaseUnused = async () => {
    if (constructionCleanup !== undefined) {
      await constructionCleanup.release();
      // False can mean an already retired handle OR a still-owned visible
      // holding after an unknown commit. Only this same handle's status can
      // distinguish them; pending custody must survive for exact retry.
      if (constructionCleanup.status().pending !== false) throw pendingCleanup(owner);
      constructionCleanup = undefined;
    }
    for (const handle of prepared ?? []) {
      if (handle.status().pending === true) await handle.release();
      if (handle.status().pending !== false) throw pendingCleanup(owner);
    }
  };
  const rawBinding = raw ? Object.freeze({semanticCid: owned.semanticCid,
    holdingCid: owned.holdingCid, wire: owned.wire, contentCid: owned.contentCid,
    byteCount: owned.byteCount}) as RawBinding : undefined;
  const confirm = async () => raw
    ? (await store[confirmRaw]!(rawBinding!))?.record
    : store.confirmPrivateEvidence!(owned as WireBinding);
  const status = () => Object.freeze({
    committed, abandoned, abandoning,
    operationPending: flight !== undefined || abortFlight !== undefined,
    preparedPending: constructionCleanup !== undefined ||
      prepared?.some(handle => handle.status().pending === true) === true,
  });
  const owner: HoldingOwner = {
    binding: owned,
    status,
    retry() { return owner.commit(); },
    commit() {
      if (abandoned || abandoning) return Promise.reject(Object.assign(
        new Error('PrivatePublicationHoldingAbandoned'),
        {code: 'PrivatePublicationHoldingAbandoned'},
      ));
      if (flight !== undefined) return flight;
      if (committed) return Promise.resolve(record!);
      let operation: Promise<PhysicalHolding>;
      operation = (async () => {
        const existing = await confirm();
        if (existing !== undefined) {
          if (beforeCommit !== undefined) await beforeCommit(existing);
          await releaseUnused();
          record = existing;
          committed = true;
          // The same Store confirmation and prepared cleanup both succeeded.
          // Retire only this owner's aliases, not escaped handles or backing.
          prepared = undefined;
          originalBytes = undefined;
          return existing;
        }
        if (prepared === undefined) {
          if (constructionCleanup !== undefined) {
            await releaseUnused();
          }
          let encrypted: readonly EncryptedObject[];
          try {
            encrypted = raw ? await store[prepareRaw]!(
              rawBinding!, originalBytes!,
            ) : [await store.preparePrivateEvidence!(
              owned.name, owned.wire, owned.semanticCid,
            )];
          } catch (error) {
            if ((error as WritableFailure | null | undefined)?.cleanupPending === true &&
                (error as WritableFailure).cleanupHandle !== undefined) {
              constructionCleanup = (error as WritableFailure).cleanupHandle as PreparedOwner;
            }
            throw error;
          }
          prepared = encrypted.map(object => object.prepared);
          record = Object.freeze({
            version: 'actql-local-physical-holding/0.1',
            namespace: 'publication-private',
            holding_cid: owned.holdingCid,
            manifest_cid: owned.semanticCid,
            objects: Object.freeze(encrypted.map(object => Object.freeze({
              cid: object.physicalCid, byte_count: object.bytes,
            }))),
          });
        }
        if (beforeCommit !== undefined) await beforeCommit(record!);
        try {
          await store.commitPhysicalHolding(record!, prepared);
        } catch (error) {
          let reconciled: PhysicalHolding | undefined;
          try { reconciled = await confirm(); }
          catch (failure) {
            error = writableFailure(error);
            (error as WritableFailure).reconciliationFailure = failure;
          }
          if (reconciled === undefined) throw error;
        }
        const verified = await confirm();
        if (verified === undefined) fail('PrivatePublicationHoldingUnknown');
        await releaseUnused();
        record = verified;
        committed = true;
        prepared = undefined;
        originalBytes = undefined;
        return verified;
      })().catch((error: unknown) => {
        if ((record !== undefined && !committed) || constructionCleanup !== undefined ||
            prepared?.some(handle => handle.status().pending === true)) {
          error = writableFailure(error);
          (error as WritableFailure).cleanupPending = true;
          (error as WritableFailure).cleanupHandle = owner;
        }
        throw error;
      }).finally(() => {
        if (flight === operation) flight = undefined;
      });
      flight = operation;
      return operation;
    },
    abort() {
      if (abortFlight !== undefined) return abortFlight;
      abandoning = true;
      let operation: Promise<boolean>;
      operation = (async () => {
        if (flight !== undefined) {
          try { await flight; }
          catch { /* Reconcile against the Store below. */ }
        }
        const existing = await confirm();
        if (existing !== undefined) {
          await releaseUnused();
          record = existing;
          committed = true;
          prepared = undefined;
          originalBytes = undefined;
          return false;
        }
        await releaseUnused();
        abandoned = true;
        prepared = undefined;
        originalBytes = undefined;
        return true;
      })().finally(() => {
        if (abortFlight === operation) abortFlight = undefined;
        abandoning = false;
      });
      abortFlight = operation;
      return operation;
    },
  };
  return Object.freeze(owner);
}
