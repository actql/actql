// Connect the common byte/candidate owner to the existing physical Store and
// ReferenceIssuer. This adapter has no encoder, identity codec, journal or
// cleanup state machine; the caller retains its original holding responsibility.
import {preparePrivatePublicationHolding} from '../host-common/private-publication-holding.mjs';

import type {contentCaptureControl} from '../host-common/content-capture-control.mjs';
import type {bindCombinedKeyedRawPublication} from '../store-local/combined-keyed-raw-publication.mjs';
import type {SelectedPhysicalHoldingRecord} from '../store-local/physical-holding-record-reader.mjs';

type CombinedStore = ReturnType<typeof bindCombinedKeyedRawPublication>;
type PhysicalContentStore = Awaited<ReturnType<CombinedStore['capturedContent']>>;
type StoreIdentity = Pick<CombinedStore, 'storeAuthorityCid'>;
type Control = Pick<ReturnType<typeof contentCaptureControl>, 'inspect' | 'issuer' | 'issue'>;
type Candidate = Parameters<Control['inspect']>[0];
type CleanupHandle = Readonly<{
  status(): Readonly<{pending: boolean}>;
  retry(): unknown;
}>;
type StoredReader = {pending: boolean; cleanup: CleanupHandle | undefined};
type CleanupFailure = Readonly<{cleanupHandle?: CleanupHandle}> | null | undefined;
type ContentProvenance = 'GeneratedContent' | 'CapturedContent';
type ContentStore = StoreIdentity & Pick<PhysicalContentStore, 'inspectPhysicalHolding' | 'commitPhysicalHolding'> &
  Readonly<{status(): Readonly<{closed: boolean}>}>;
type Holding = Pick<SelectedPhysicalHoldingRecord, 'namespace' | 'holding_cid' | 'objects'>;
type StoredContentOriginal = Readonly<{
  candidate: Candidate;
  issued: ReturnType<Control['issue']>;
  holding: SelectedPhysicalHoldingRecord;
  storeAuthorityCid: string;
  workspaceScopeCid: string;
  effectiveDataPolicyCid: string;
}>;
type ContentIssueOptions = Readonly<{
  store: ContentStore;
  control: Control;
  candidate: Candidate;
  holdingCid: string;
  workspaceScopeCid: string;
  effectiveDataPolicyCid: string;
  available(): unknown;
  authorize(contentCid: string): unknown;
  limits: Parameters<Control['issue']>[2];
  retainOriginal?: (original: StoredContentOriginal) => unknown;
}>;
type PrivateHolding = ReturnType<typeof preparePrivatePublicationHolding>;
type RecoveryBinding = Readonly<{
  name: 'content_input_artifact' | 'content_evidence' | 'content_generation';
  semanticCid: string;
  holdingCid: string;
  wire: string;
}>;
type RetainedEvidence = Readonly<{
  bindings: readonly RecoveryBinding[];
  holdings: readonly PrivateHolding[];
  retry(options?: Readonly<{signal?: AbortSignal}>): Promise<RetainedEvidence>;
}>;
type EvidenceOptions = Readonly<{
  store: Parameters<typeof preparePrivatePublicationHolding>[0] & StoreIdentity;
  publications: Readonly<{
    checkedClientSerializationRecoveryBindings(compiled: unknown, generation: unknown,
      storeAuthorityCid: string): readonly RecoveryBinding[];
  }>;
  compiled: unknown;
  generation: unknown;
  retainHoldings(holdings: readonly PrivateHolding[], retained: RetainedEvidence): unknown;
  signal?: AbortSignal;
}>;
type RestoreOptions = Omit<ContentIssueOptions, 'store' | 'holdingCid' | 'retainOriginal'> & Readonly<{
  store: ContentStore & Pick<PhysicalContentStore, 'confirmPrivateEvidence'>;
  publications: Readonly<{
    capturedContentGenerationCount(capturedRun: unknown): number;
    capturedContentGenerationStorage(capturedRun: unknown, runDefinition: unknown,
      storeAuthorityCid: string, index: number): Readonly<{
        holdingCid: string; manifestCid: string; contentCid: string; byteCount: bigint;
        bindings: readonly RecoveryBinding[];
      }>;
  }>;
  capturedRun: unknown;
  runDefinition: unknown;
  index: number;
  assertCurrent(): unknown;
  readers: Set<StoredReader>;
  retainOriginal(original: StoredContentOriginal): unknown;
  signal?: AbortSignal;
}>;
type ConsumeOptions = Readonly<{
  store: StoreIdentity & Pick<PhysicalContentStore, 'consumePhysicalHolding'>;
  original: Readonly<{holding: Holding; storeAuthorityCid: string}>;
  readers: Set<StoredReader>;
  assertCurrent(): unknown;
  accept(bytes: Uint8Array): unknown;
}>;


// Persist the exact common-issued input/derivation/generation inventory through
// the existing encrypted publication holdings. Register custody before any I/O;
// an uncertain commit is reconciled by that same holding, never by generating
// bytes again or inventing a new evidence identity.
export async function retainGeneratedContentEvidence({store, publications,
  compiled, generation, retainHoldings, signal}: EvidenceOptions) {
  if (typeof retainHoldings !== 'function') {
    throw new TypeError('Content evidence requires retained cleanup custody');
  }
  const bindings = publications.checkedClientSerializationRecoveryBindings(
    compiled, generation, store.storeAuthorityCid);
  const holdings = Object.freeze(bindings.map(binding =>
    preparePrivatePublicationHolding(store, binding)));
  // The existing Run composition keeps these same handles even if registration
  // or a later Store operation fails. This adapter does not retire committed
  // holdings or assume that cancellation proves no write occurred.
  const recheck = () => {
    const current = publications.checkedClientSerializationRecoveryBindings(
      compiled, generation, store.storeAuthorityCid);
    if (current.length !== bindings.length || current.some((binding, index) =>
      (['name', 'semanticCid', 'holdingCid', 'wire'] as const).some(key =>
        binding[key] !== bindings[index][key]))) {
      throw new TypeError('Content recovery binding changed');
    }
  };
  // Retrying sequences the same existing holding handles. It does not create
  // another preparation or retain a second commit/cleanup state machine.
  const retained: RetainedEvidence = Object.freeze({bindings, holdings,
    async retry({signal: retrySignal = signal} = {}) {
      for (const holding of holdings) {
        retrySignal?.throwIfAborted();
        recheck();
        await holding.retry();
        retrySignal?.throwIfAborted();
        recheck();
      }
      return retained;
    }});
  retainHoldings(holdings, retained);
  return retained.retry();
}

export async function issueStoredGeneratedContent({store, control, candidate,
  holdingCid, workspaceScopeCid, effectiveDataPolicyCid, available,
  authorize, limits, retainOriginal}: ContentIssueOptions) {
  return issueStoredContent({store, control, candidate, holdingCid,
    workspaceScopeCid, effectiveDataPolicyCid, available, authorize, limits, retainOriginal},
  'GeneratedContent');
}

// Both provenances use the exact same physical custody and ReferenceIssuer
// boundary. Neither variant treats a provider envelope as proof of stored bytes.
export async function issueStoredCapturedContent(options: ContentIssueOptions) {
  return issueStoredContent(options, 'CapturedContent');
}

// Restore physical custody selected by the existing authenticated captured-Run
// owner. The enclosing Command owner must still bind this candidate and issued
// value to its original saved input; these Store checks issue no input or grant.
export async function restoreStoredGeneratedContentOriginal({store, publications, control,
  capturedRun, runDefinition, index, candidate, workspaceScopeCid, effectiveDataPolicyCid,
  available, authorize, assertCurrent, limits, readers, retainOriginal, signal}: RestoreOptions) {
  const fail: (code: string) => never = code => {throw Object.assign(new Error(code), {code});};
  if (!Number.isSafeInteger(index) || index < 0 || !(readers instanceof Set) ||
      typeof assertCurrent !== 'function' || typeof available !== 'function' ||
      typeof authorize !== 'function' || typeof retainOriginal !== 'function') {
    fail('InvalidStoredContentRecovery');
  }
  const value = control.inspect(candidate);
  const fence = () => {
    const result = assertCurrent();
    if (result !== undefined) {
      if (result instanceof Promise) void result.catch(() => {});
      fail('InvalidStoredContentCurrentFence');
    }
  };
  const current = () => {
    signal?.throwIfAborted();
    fence();
    const live = !store.status().closed && available() === true && authorize(value.identity) === true;
    fence(); // An authority callback may begin this same parent's retirement.
    if (!live || store.status().closed) {
      fail('StoredContentRecoveryUnavailable');
    }
    signal?.throwIfAborted();
  };
  current();
  if (index >= publications.capturedContentGenerationCount(capturedRun)) {
    fail('StoredContentRecoveryBindingMismatch');
  }
  const binding = publications.capturedContentGenerationStorage(capturedRun,
    runDefinition, store.storeAuthorityCid, index);
  if (value.storeCid !== store.storeAuthorityCid || value.workspaceScopeCid !== workspaceScopeCid ||
      value.effectiveDataPolicyCid !== effectiveDataPolicyCid ||
      value.identity !== binding.manifestCid || value.contentCid !== binding.contentCid ||
      BigInt(value.sizeBytes) !== binding.byteCount || binding.bindings.length !== 3) {
    fail('StoredContentRecoveryBindingMismatch');
  }
  const read: StoredReader = {pending: true, cleanup: undefined};
  readers.add(read); // Same parent custody before any evidence/holding reader.
  try {
    for (const proof of binding.bindings) {
      current();
      if (await store.confirmPrivateEvidence(proof) === undefined) {
        fail('StoredContentRecoveryEvidenceUnavailable');
      }
      current();
    }
    const issued = await issueStoredGeneratedContent({store, control, candidate,
      holdingCid: binding.holdingCid, workspaceScopeCid, effectiveDataPolicyCid,
      available, authorize, limits, retainOriginal});
    current();
    return issued;
  } catch (cause) {
    if ((cause as CleanupFailure)?.cleanupHandle !== undefined) read.cleanup = (cause as CleanupFailure)!.cleanupHandle;
    throw cause;
  } finally {
    read.pending = false;
    if (read.cleanup === undefined) readers.delete(read);
  }
}

// Borrow bytes only after the enclosing Run owner has selected its original
// issued Content. The reader collection belongs to that same owner; this is
// neither a CID lookup capability nor another holding/cleanup owner.
export async function consumeStoredContentOriginal({store, original, readers,
  assertCurrent, accept}: ConsumeOptions) {
  if (typeof accept !== 'function' || typeof assertCurrent !== 'function' ||
      original?.storeAuthorityCid !== store.storeAuthorityCid ||
      original.holding?.namespace !== 'content' || original.holding.objects.length !== 1) {
    throw new TypeError('InvalidStoredContentConsumer');
  }
  const read: StoredReader = {pending: true, cleanup: undefined};
  readers.add(read); // Retain before authority callbacks or acquiring the FD.
  try {
    assertCurrent();
    const result = await store.consumePhysicalHolding(original.holding.holding_cid, 0,
      async bytes => {
        assertCurrent();
        await accept(bytes);
        assertCurrent();
      });
    // consumePhysicalHolding confirms the full hash, version and original FD
    // close before returning. A delivered prefix is not publication evidence.
    assertCurrent();
    return result;
  } catch (cause) {
    if ((cause as CleanupFailure)?.cleanupHandle !== undefined) read.cleanup = (cause as CleanupFailure)!.cleanupHandle;
    throw cause;
  } finally {
    read.pending = false;
    if (read.cleanup === undefined) readers.delete(read);
  }
}

export async function closeStoredContentReaders(readers: Set<StoredReader>) {
  for (const read of readers) {
    if (read.pending) return false;
    if (read.cleanup!.status().pending) await read.cleanup!.retry();
    if (read.cleanup!.status().pending) return false;
    readers.delete(read);
  }
  return true;
}

async function issueStoredContent({store, control, candidate,
  holdingCid, workspaceScopeCid, effectiveDataPolicyCid, available,
  authorize, limits, retainOriginal}: ContentIssueOptions, prefix: ContentProvenance) {
  if (typeof available !== 'function' || typeof authorize !== 'function') {
    throw new TypeError('Missing Content holding authority callbacks');
  }
  if (retainOriginal !== undefined && typeof retainOriginal !== 'function') {
    throw new TypeError('InvalidContentOriginalReceiver');
  }
  const value = control.inspect(candidate);
  const fail: (code: string) => never = code => { throw Object.assign(new Error(code), {code}); };
  if (value.storeCid !== store.storeAuthorityCid ||
      value.workspaceScopeCid !== workspaceScopeCid ||
      value.effectiveDataPolicyCid !== effectiveDataPolicyCid) {
    fail(`${prefix}BindingMismatch`);
  }
  const live = () => available() === true && store.status().closed === false;
  if (!live()) fail(`${prefix}HoldingUnavailable`);
  const holding = await store.inspectPhysicalHolding(holdingCid);
  if (holding?.namespace !== 'content' ||
      holding.manifest_cid !== value.identity ||
      holding.objects.length !== 1 ||
      holding.objects[0].cid !== value.contentCid ||
      holding.objects[0].byte_count !== value.sizeBytes) {
    fail(`${prefix}HoldingMismatch`);
  }
  // Inspection alone does not confirm directory durability after a lost
  // commit response. Reconcile the exact holding, never generate/upload again.
  await store.commitPhysicalHolding(holding, []);
  if (!live()) fail(`${prefix}HoldingUnavailable`);
  const issuer = control.issuer((mediaType, wire) => live() &&
    (mediaType === undefined || mediaType === value.mediaType) &&
    wire === value.wire,
  // ReferenceIssuer passes the exact canonical envelope, not its identity CID.
  // Keep that occurrence check before consulting current authority by identity.
  wire => wire === value.wire && live() &&
    authorize(value.identity) === true);
  // Failure deliberately leaves the existing Store holding untouched. Its
  // cleanup/recovery owner, not this issuance adapter, decides lawful retirement.
  const issued = control.issue(candidate, issuer, limits);
  // The original issuer invokes Host authority callbacks synchronously. A
  // callback can retire availability even while returning its prior decision;
  // do not hand off that issued value without the same holding's current fence.
  if (!live()) fail(`${prefix}HoldingUnavailable`);
  if (retainOriginal !== undefined) {
    // Borrow the exact observation confirmed above, not a holding reconstructed
    // later from a Ref/CID. This private DATA/original binding is not a byte
    // loan, a read grant or proof of a consumer phase's allocation.
    const original = Object.freeze({candidate, issued, holding,
      storeAuthorityCid: store.storeAuthorityCid,
      workspaceScopeCid, effectiveDataPolicyCid});
    if (retainOriginal(original) !== undefined) {
      throw new TypeError('InvalidContentOriginalReceiver');
    }
    // The existing Source/holding receiver may begin retirement synchronously.
    // Its prior successful issuance does not permit a late handoff.
    if (!live()) fail(`${prefix}HoldingUnavailable`);
  }
  return issued;
}
