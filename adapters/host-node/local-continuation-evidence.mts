// Local Host storage port for continuation evidence.
//
// Captured operator inputs, the invocation request, the prepared invocation,
// the review projection and the continuation record are private evidence.
// They are held as encrypted objects in the Local publication Store under the
// `local-continuation-private` holding namespace; this port never writes their
// plaintext. It owns only Host concerns: the installation key file, the
// per-continuation retention ledger and the retirement decision. Encryption,
// physical holdings, sharing and retryable deletion belong to the Store.
//
// Retention is explicit. A continuation's holdings stay while its preparation
// waits, resumes, has an unfinished Run or is unknown to the journal. A
// terminal Run exit, or a rejected, cancelled, expired or invalidated
// preparation, permits retirement of its captured inputs, prepared invocation,
// review projections and continuation records. The invocation request is the
// preparation's identity (a later `resume` or `status` of the same attempt
// still answers from it) and is retained with the journal row. There is no
// time-based deletion. Key rotation is out of scope: the ledger records the
// key id of every holding and a different installation key is refused before
// any decryption.
import {createHash, randomUUID} from 'node:crypto';
import {mkdir, open as openFile, readFile, readdir, rename, lstat, link, unlink} from
  'node:fs/promises';
import {dirname, join, resolve} from 'node:path';
import {checked} from '../host-common/runtime-result.mjs';
import {createPhysicalHoldingRecordReader} from '../store-local/physical-holding-record-reader.mjs';
import {createPhysicalHoldingRecordWriter} from '../store-local/physical-holding-record-writer.mjs';
import {syncDirectoryPath} from '../store-local/publication-store-io.mjs';
import {publicationStoreContract} from '../store-local/publication-store-format.mjs';
import {openLocalPublicationStore, readBoundedLocalMetadata,
  assertOriginalPreparedLocalPublicationStoreOwnership,
  assertOriginalPreparedLocalPublicationStoreFirstInitialization} from '../store-local/publication-store.mjs';
import {withOriginalFile} from './source-profile-json.mjs';
import {selectOriginalInferMetadataAcquisition,
  selectOriginalInferStoreBootstrapAcquisition} from './infer-operation.mjs';
import {readContinuationLedgerBounded} from './bounded-continuation-metadata.mjs';
import {listContinuationLedgerNamesBounded} from './bounded-continuation-directory.mjs';

import type {BinaryLike} from 'node:crypto';
import type {BigIntStats} from 'node:fs';
import type {MetadataOriginal} from '../store-local/publication-store-io.mjs';
import type {ActivePhysicalRecordWriter} from '../store-local/physical-holding-record-writer.mjs';

type Store = Awaited<ReturnType<typeof openLocalPublicationStore>>;
type StoreBindingEvidence = ReturnType<Store['originalModelStorageBindingEvidence']>;
type ModelBinding = Readonly<{kind: 'model-original-storage-binding'; identity: string; wire: string}>;
type Ledger = Awaited<ReturnType<typeof readContinuationLedgerBounded>>;
type Holding = Ledger['holdings'][number];
type EvidenceName = (typeof NAMES)[number];
type RetainCleanup = (cleanup: Readonly<{status(): Readonly<{pending: boolean}>}>) => unknown;
type Cleanup = Readonly<{status(): Readonly<{pending: boolean}>; retry(): unknown}>;
type PhysicalFailure = {code?: string; cleanupHandle?: Cleanup; cleanupPending?: boolean; cleanupError?: unknown};
type Holder = Readonly<{close(): unknown}>;
type Current = () => unknown;
type InstallationOptions = Readonly<{storeDirectory: string; storeAuthorityCid: string;
  preparedOwnership: Parameters<typeof assertOriginalPreparedLocalPublicationStoreOwnership>[0];
  assertCurrent: Current; rootAdmission: KeyRootAdmission; runtime?: unknown}>;
type AdoptedStore = Readonly<{storeAuthorityCid: unknown; status(): Readonly<{closed: boolean}>}>;
type EvidenceOptions = Readonly<{stateDirectory: string; key: Uint8Array; keyId: string;
  contractControl?: unknown;
  preparation(id: string): Readonly<{status: string; runStatus?: unknown}> | undefined;
  isTerminalRunOutcome(outcome: unknown): boolean;
  busyTimeoutMs?: number; store?: Readonly<Record<string, unknown>>}>;
type EvidenceInput = Readonly<{name: string; wire: string; artifactCid?: string}>;
type EvidenceReadLimits = Readonly<{maxBytes?: number}>;
type PhysicalHoldingObjects = Pick<NonNullable<Awaited<ReturnType<Store['inspectPhysicalHolding']>>>, 'objects'>;
type ModelBindingOriginal = Readonly<{evidence: StoreBindingEvidence; handle: ModelBinding}>;

export const PRIVATE_EVIDENCE_KEY_FILE = 'private-evidence.key';
const LEDGER_VERSION = 'actql-local-continuation-retention/0.1';
const HOLDING_VERSION = 'actql-local-continuation-holding/0.1';
const NAMESPACE = 'local-continuation-private';
const NAMES = Object.freeze(['captured_input', 'invocation_request',
  'prepared_invocation', 'review_projection', 'continuation_record',
  'source_capture', 'original_model_state'] as const);
const ATTEMPT = /^[A-Za-z0-9._:-]{1,128}$/u;
const CONTINUATION_STORE_CAPACITY = Object.freeze({capacityBytes: 1024 * 1024 * 1024,
  maxObjectBytes: 4 * 1024 * 1024, maxObjects: 100_000});

const fail: (code: string, cause?: unknown, message?: string) => never = (code, cause, message = code) => {
  throw Object.assign(new Error(message, {cause}), {code});
};
const cidOf = (bytes: BinaryLike) =>
  `sha256:${createHash('sha256').update(bytes).digest('hex')}`;

export type SourceCaptureFileHolding = Readonly<{
  holding_cid: string; semantic_cid: string; object_cid: string; bytes: number;
}>;
type SourceCaptureLogicalHolding = Readonly<{source_holding_cid: string; source_semantic_cid: string}>;

async function durableWrite(path: string, bytes: Uint8Array, mode = 0o600) {
  await mkdir(dirname(path), {recursive: true, mode: 0o700});
  const temporary = `${path}.${process.pid}.${randomUUID()}.tmp`;
  const handle = await openFile(temporary, 'wx', mode);
  try {
    await handle.writeFile(bytes);
    await handle.sync();
  } finally { await handle.close(); }
  await rename(temporary, path);
  const directory = await openFile(dirname(path), 'r');
  try { await directory.sync(); } finally { await directory.close(); }
}

// A selected original save keeps the exact acquired FD on failed close. Its
// existing queue/Store cleanup consumes this private carrier; retry is only
// close, never another write/rename or a claim that the save did not commit.
async function closeOriginalWriteHandle(handle: Holder, primary: unknown, failed: boolean) {
  try {
    if (await handle.close() === false) fail('ContinuationWriteCleanupPending');
  } catch (closeFailure) {
    let original: Holder | undefined = handle, flight: Promise<Readonly<{pending: boolean}>> | undefined;
    const status = () => Object.freeze({pending: original !== undefined});
    const cleanupHandle = Object.freeze({status, retry() {
      if (flight !== undefined) return flight;
      if (original === undefined) return Promise.resolve(status());
      flight = Promise.resolve().then(() => original!.close()).then(result => {
        if (result === false) fail('ContinuationWriteCleanupPending');
        original = undefined;
        return status();
      }).finally(() => { flight = undefined; });
      return flight;
    }});
    const reason = failed ? primary : closeFailure;
    const failure: PhysicalFailure = reason !== null && typeof reason === 'object' &&
      Object.isExtensible(reason) && (reason as PhysicalFailure).cleanupHandle === undefined
      ? reason as PhysicalFailure : new Error('ContinuationWriteCleanupPending', {cause: reason}) as Error & PhysicalFailure;
    failure.cleanupHandle = cleanupHandle;
    failure.cleanupPending = true;
    failure.cleanupError = closeFailure;
    throw failure;
  }
}

async function durableOriginalWrite(path: string, bytes: Uint8Array, current: Current) {
  current();
  await mkdir(dirname(path), {recursive: true, mode: 0o700});
  current();
  const temporary = `${path}.${process.pid}.${randomUUID()}.tmp`;
  const handle = await openFile(temporary, 'wx', 0o600);
  let primary: unknown, failed = false;
  try {
    current();
    await handle.writeFile(bytes);
    current();
    await handle.sync();
    current();
  } catch (error) { primary = error; failed = true; throw error; }
  finally { await closeOriginalWriteHandle(handle, primary, failed); }
  current();
  await rename(temporary, path);
  current();
  const directory = await openFile(dirname(path), 'r');
  primary = undefined; failed = false;
  try { current(); await directory.sync(); current(); }
  catch (error) { primary = error; failed = true; throw error; }
  finally { await closeOriginalWriteHandle(directory, primary, failed); }
  current();
}

type KeyRootAdmission = 'new' | 'current' | undefined;
type KeyMode = 'fresh' | 'retained' | 'publication' | 'checkpoint';
type KeyDirectoryPlan = 'create' | 'reopen' | 'observe-store' | 'skip';
type KeyStoreAdmission = 'unopened' | 'occupied';
type KeyStartup = Readonly<{mode: KeyMode; rootAdmission?: KeyRootAdmission;
  hasSuppliedResultKey?: boolean; publicationBound?: boolean; publicationContract?: Buffer;
  observeStore?(): Promise<KeyStoreAdmission>}>;
type KeyRead = (name: string, maximum: number) => Promise<Buffer>;
type KeyCreate = (name: string, bytes: Uint8Array) => Promise<Buffer>;
type KeySelection = Readonly<{key: Buffer; replacement: Uint8Array}>;
type NodeKeyRuntime = Readonly<{
  clientPlanNodeContentEvidenceDirectory(mode: KeyMode, rootAdmission: string,
    hasSuppliedResultKey: boolean, directoryExists: boolean, storeAdmission: string): unknown;
  clientSelectNodeEvidenceKey(installation: object | undefined, authority: string, fresh: boolean,
    read: KeyRead, create: KeyCreate, publicationContract: Buffer | undefined, requireAdopted: boolean): Promise<unknown>;
  clientConfirmNodeContentEvidenceStore(pending: boolean, contract: Buffer, wire: Buffer | undefined,
    adopting: boolean): unknown;
}>;

async function readPrivateEvidenceInstallationFile(path: string, maximum: number, current: Current,
  observe?: (original: MetadataOriginal) => void) {
  current();
  try {
    const body = await readBoundedLocalMetadata(path, maximum, undefined, undefined, true, undefined, observe);
    try {current(); return body;}
    catch (cause) {body.fill(0); throw cause;}
  } catch (cause) {
    const error = cause as PhysicalFailure | undefined;
    if (error?.cleanupHandle === undefined && error?.code === 'ENOENT') {
      fail('PrivateEvidenceKeyUnavailable', cause,
        'PrivateEvidenceKeyUnavailable: The original private evidence is incomplete. Reinstall the Local Host to create a new key.');
    }
    if (error?.cleanupHandle === undefined && error?.code === 'ELOOP') fail('PrivateEvidenceKeyExposed', cause);
    if (error?.cleanupHandle === undefined && error?.code === 'InvalidPublicationStoreObject') {
      fail('InvalidPrivateEvidenceKey', cause);
    }
    throw cause;
  }
}

function checkedKeyResult(result: unknown): unknown {
  try {return checked(result);}
  catch (cause) {
    if ((cause as PhysicalFailure | undefined)?.code === 'MoonBitHostFailure') throw (cause as Error).cause;
    throw cause;
  }
}

async function observePrivateEvidenceDirectory(directory: string) {
  try {
    const original = await lstat(directory);
    if (!original.isDirectory() || (original.mode & 0o077) !== 0) fail('PrivateEvidenceKeyExposed');
    return true;
  } catch (cause) {
    if ((cause as PhysicalFailure | undefined)?.code === 'ENOENT') return false;
    throw cause;
  }
}

async function contentKeyRuntime(runtime?: unknown) {
  return (runtime ?? await import(new URL('../../_build/js/release/build/' +
    'connectors_builtin_node/connectors_builtin_node.js', import.meta.url).href)) as NodeKeyRuntime;
}

export const PRIVATE_EVIDENCE_BINDING_FILE = 'private-evidence-binding';

function sameBindingFile(observed: BigIntStats, original: MetadataOriginal) {
  return observed.isFile() && observed.dev === original.dev && observed.ino === original.ino &&
    observed.size === original.size && observed.mode === original.mode && observed.mtimeNs === original.mtimeNs;
}

async function prepareNodeEvidenceKey(stateDirectory: string, authority: string,
  startup: KeyStartup, current: Current, runtime?: unknown, installation?: object) {
  const moon = await contentKeyRuntime(runtime);
  current();
  const exists = await observePrivateEvidenceDirectory(stateDirectory);
  const planFor = (storeAdmission = '') => checkedKeyResult(moon.clientPlanNodeContentEvidenceDirectory(
    startup.mode, startup.rootAdmission ?? '', startup.hasSuppliedResultKey ?? false, exists, storeAdmission)) as KeyDirectoryPlan;
  let plan = planFor();
  if (plan === 'observe-store') plan = planFor(await startup.observeStore!());
  if (plan === 'skip') return undefined;
  if (plan === 'observe-store') return fail('InvalidPrivateEvidenceInstallation');
  const createDirectory = plan === 'create';
  if (createDirectory) {
    current();
    try {await mkdir(stateDirectory, {mode: 0o700});}
    catch (cause) {
      if ((cause as PhysicalFailure | undefined)?.code === 'EEXIST') fail('PrivateEvidenceInitializationConflict', cause);
      throw cause;
    }
    await syncPrivateEvidenceInitializationPath(stateDirectory, current);
  }
  let binding: MetadataOriginal | undefined;
  const observesBinding = (name: string) => startup.publicationContract !== undefined && name === PRIVATE_EVIDENCE_BINDING_FILE;
  const read: KeyRead = (name, maximum) => readPrivateEvidenceInstallationFile(join(stateDirectory, name), maximum, current,
    observesBinding(name) ? original => {binding = original;} : undefined);
  const create: KeyCreate = async (name, bytes) => {
    const path = join(stateDirectory, name);
    const temporary = join(stateDirectory, `.private-evidence-${randomUUID()}`);
    await writePrivateEvidenceInitializationFile(temporary, bytes, current);
    const staged = observesBinding(name) ? await lstat(temporary, {bigint: true}) : undefined;
    current();
    // Publish the completed original exclusively and make its name durable.
    await link(temporary, path);
    await unlink(temporary);
    await syncPrivateEvidenceInitializationPath(stateDirectory, current);
    if (staged !== undefined) {
      const observed = await lstat(path, {bigint: true});
      if (!sameBindingFile(observed, staged)) fail('PrivateEvidenceKeyUnavailable');
      binding = observed;
    }
    return Buffer.alloc(0);
  };
  const key = checkedKeyResult(await moon.clientSelectNodeEvidenceKey(installation, authority,
    createDirectory, read, create, startup.publicationContract, startup.mode === 'checkpoint')) as KeySelection;
  return {...key, binding, reopened: !createDirectory};
}

export async function openNodeEvidenceKey(
  stateDirectory: string, authority: string, startup: KeyStartup, current: Current = () => {},
  runtime?: unknown, installation?: object,
) {
  const selected = startup.publicationBound === true
    ? {...startup, publicationContract: Buffer.from(JSON.stringify(publicationStoreContract(authority)))} : startup;
  return (await prepareNodeEvidenceKey(stateDirectory, authority, selected, current, runtime, installation))?.key
    ?? fail('PrivateEvidenceKeyUnavailable');
}

export async function preparePrivateEvidenceKeyInstallation(stateDirectory: string,
  {storeDirectory, storeAuthorityCid, preparedOwnership, assertCurrent, rootAdmission, runtime}: InstallationOptions) {
  const current = () => {
    assertCurrent();
    assertOriginalPreparedLocalPublicationStoreOwnership(preparedOwnership, storeDirectory);
  };
  current();
  if (resolve(stateDirectory) !== resolve(storeDirectory, '..', 'checkpoints')) {
    fail('InvalidPrivateEvidenceInstallation');
  }
  const moon = await contentKeyRuntime(runtime);
  const storePath = join(storeDirectory, 'store.json');
  const expected = Buffer.from(JSON.stringify(publicationStoreContract(storeAuthorityCid)));
  let firstStoreObservation: Promise<KeyStoreAdmission> | undefined;
  function observeStore() {
    return firstStoreObservation ??= (async () => {
      try {
        await assertOriginalPreparedLocalPublicationStoreFirstInitialization(preparedOwnership, storeDirectory);
        return 'unopened';
      } catch (cause) {
        if ((cause as PhysicalFailure | undefined)?.code === 'PublicationStoreFirstInitializationUnavailable') return 'occupied';
        throw cause;
      }
    })();
  }
  const selected = await prepareNodeEvidenceKey(stateDirectory, storeAuthorityCid, {
    mode: 'publication', rootAdmission, publicationContract: expected, observeStore,
  }, current, moon);
  if (selected === undefined) return undefined;
  const {key, reopened} = selected;
  const bindingPath = join(stateDirectory, PRIVATE_EVIDENCE_BINDING_FILE);
  let binding = selected.binding;
  let replacement = selected.replacement;
  let storeConfirmed = false;
  async function assertBindingCurrent() {
    current();
    const observed = await lstat(bindingPath, {bigint: true}).catch(cause => {
      if ((cause as PhysicalFailure).code === 'ENOENT') fail('PrivateEvidenceKeyUnavailable', cause);
      throw cause;
    });
    if (binding === undefined || !sameBindingFile(observed, binding) ||
        observed.ctimeNs !== binding.ctimeNs) fail('PrivateEvidenceKeyUnavailable');
    current();
  }
  async function confirmStore(adopting: boolean) {
    let wire: Buffer | undefined;
    try {wire = await readPrivateEvidenceInstallationFile(storePath, expected.byteLength, current);}
    catch (cause) {
      if ((cause as PhysicalFailure | undefined)?.cleanupHandle !== undefined ||
          ((cause as Error | undefined)?.cause as PhysicalFailure | undefined)?.code !== 'ENOENT') throw cause;
    }
    checkedKeyResult(moon.clientConfirmNodeContentEvidenceStore(replacement.byteLength !== 0, expected, wire, adopting));
    if (wire === undefined) {
      if (await observeStore() !== 'unopened') fail('PrivateEvidenceAdoptedStateMissing');
      return;
    }
    if (replacement.byteLength !== 0) {
      await syncPrivateEvidenceInitializationPath(storePath, current);
      // Only the exact binding name is authoritative. A crash can leave a
      // private, binding-only staging file, which is never selected on reopen.
      const temporary = join(stateDirectory, `.private-evidence-adoption-${randomUUID()}`);
      await writePrivateEvidenceInitializationFile(temporary, replacement, current);
      const staged = await lstat(temporary, {bigint: true});
      await assertBindingCurrent();
      await rename(temporary, bindingPath);
      const observed = await lstat(bindingPath, {bigint: true});
      if (!sameBindingFile(observed, staged)) fail('PrivateEvidenceKeyUnavailable');
      binding = observed;
      await syncPrivateEvidenceInitializationPath(bindingPath, current);
      replacement = new Uint8Array(0);
    }
    storeConfirmed = true;
  }
  try {
    if (reopened) {
      await confirmStore(false);
      await syncPrivateEvidenceInitializationPath(bindingPath, current);
      await syncPrivateEvidenceInitializationPath(join(stateDirectory, PRIVATE_EVIDENCE_KEY_FILE), current);
    }
    current();
  } catch (cause) {key.fill(0); throw cause;}
  return Object.freeze({key, keyId: cidOf(key), async adoptStore(store: AdoptedStore) {
    current();
    const status = store.status;
    if (typeof status !== 'function' || store.storeAuthorityCid !== storeAuthorityCid ||
        Reflect.apply(status, store, [])?.closed !== false) {
      fail('InvalidPrivateEvidenceInstallation');
    }
    if (storeConfirmed) await assertBindingCurrent();
    else await confirmStore(true);
    current();
  }});
}

async function syncPrivateEvidenceInitializationPath(path: string, current: Current) {
  current();
  await withOriginalFile(path, name => openFile(name, 'r'), async handle => {
    current(); await handle.sync(); current();
  });
  await withOriginalFile(dirname(path), name => openFile(name, 'r'), async handle => {
    current(); await handle.sync(); current();
  });
  current();
}

async function writePrivateEvidenceInitializationFile(path: string, bytes: Uint8Array, current: Current) {
  current();
  // The existing original-file custody helper captures close before write or
  // sync. Its failure carrier retries that same close, never this write.
  await withOriginalFile(path, name => openFile(name, 'wx', 0o600), async handle => {
    current(); await handle.writeFile(bytes); current(); await handle.sync(); current();
  });
  current();
  await withOriginalFile(dirname(path), name => openFile(name, 'r'), async handle => {
    current(); await handle.sync(); current();
  });
  current();
}

const holdingCidOf = (prepareAttemptId: string, name: string, semanticCid: string) => cidOf(
  Buffer.from(JSON.stringify({version: HOLDING_VERSION,
    prepare_attempt_id: prepareAttemptId, name, semantic_cid: semanticCid}),
  'utf8'));

// The largest encrypted envelope (base64 ciphertext plus fixed JSON fields)
// a plaintext of `maxBytes` can occupy in the private Store.
const envelopeBound = (maxBytes: number) => Math.ceil(maxBytes / 3) * 4 + 256;

// The combined Journal owns admission and capacity. These are the existing
// continuation names and the same physical writer, without a Store DB loan.
export function openSourceCaptureFiles(stateDirectory: string,
  control: NonNullable<Parameters<typeof readContinuationLedgerBounded>[4]>) {
  const privateStore = join(stateDirectory, 'private-store');
  const attempts = join(stateDirectory, 'attempts');
  const objects = join(privateStore, 'objects');
  const holdings = join(privateStore, 'physical-holdings');
  const deletions = join(privateStore, 'physical-holding-deletions');
  const staging = join(privateStore, 'staging');
  const writers = new Set<ActivePhysicalRecordWriter>();
  const readPhysical = createPhysicalHoldingRecordReader(CONTINUATION_STORE_CAPACITY, [NAMESPACE]);
  const writePhysical = createPhysicalHoldingRecordWriter(staging, syncDirectoryPath, writers);
  const cidHex = (cid: string) => {
    if (!/^sha256:[0-9a-f]{64}$/u.test(cid)) fail('SourceCaptureCustodyUnavailable');
    return cid.slice(7);
  };
  const holdingPath = (cid: string) => join(holdings, `${cidHex(cid)}.json`);
  const deletionPath = (cid: string) => join(deletions, `${cidHex(cid)}.json`);
  // Use the existing temporary filename shape, scoped by the Run-specific
  // holding and by the kind of write. A restarted owner can name one file.
  function stageName(kind: 'holding' | 'object' | 'deletion', holdingCid: string, objectCid?: string) {
    const hex = createHash('sha256').update(kind).update('\0').update(cidHex(holdingCid))
      .update('\0').update(objectCid === undefined ? '' : cidHex(objectCid)).digest('hex');
    return `object-${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20, 32)}`;
  }

  async function markAt(path: string) {
    try { return await lstat(path, {bigint: true}); }
    catch (error) {
      if ((error as PhysicalFailure | null | undefined)?.code !== 'ENOENT') throw error;
      return undefined;
    }
  }

  async function clearStage(path: string, name: string, bytes: number, current: Current) {
    current();
    const pendingPath = join(staging, name);
    const pending = await markAt(pendingPath);
    const final = await markAt(path);
    current();
    if (final !== undefined && (!final.isFile() || final.size !== BigInt(bytes))) fail('SourceCaptureCustodyUnavailable');
    if (pending === undefined) {
      if (final !== undefined && final.nlink !== 1n) fail('SourceCaptureCustodyUnavailable');
      return;
    }
    if (!pending.isFile() ||
        (final === undefined ? pending.nlink !== 1n || pending.size > BigInt(bytes)
          : pending.nlink !== 2n || final.nlink !== 2n || pending.ino !== final.ino || pending.dev !== final.dev)) {
      fail('SourceCaptureCustodyUnavailable');
    }
    // With no final name, only this Run's exclusive pending file may remain.
    // With both names, they must be the same complete, size-checked file.
    current();
    await unlink(pendingPath);
    await syncDirectoryPath(staging);
    current();
  }

  const attempt = (runId: string) => {
    if (!ATTEMPT.test(runId)) fail('SourceCaptureCustodyUnavailable');
    const id = `effect-${runId}`;
    return {id, path: join(attempts, `${id}.json`)};
  };
  // Each closed Source holding has a fixed role and three fixed-length CIDs.
  // This bounds the existing file shape at the existing object count.
  const limits = {maxWireBytes: 512 + 384 * CONTINUATION_STORE_CAPACITY.maxObjects,
    maxLedgerEntries: CONTINUATION_STORE_CAPACITY.maxObjects};

  async function readLedger(runId: string, keyId: string, definitionCid: string, current: Current) {
    const {id, path} = attempt(runId);
    current();
    if (!(await lstat(stateDirectory)).isDirectory()) fail('SourceCaptureCustodyUnavailable');
    let ledger: Ledger;
    try {
      if (!(await lstat(attempts)).isDirectory()) fail('SourceCaptureCustodyUnavailable');
      current();
      ledger = await readContinuationLedgerBounded(path, id, limits, undefined, control);
    }
    catch (error) {
      current();
      const failure = error as {code?: string; cause?: PhysicalFailure} | null | undefined;
      if (failure?.code === 'ENOENT' ||
          (failure?.code === 'ContinuationMetadataUnavailable' && failure.cause?.code === 'ENOENT')) {
        return undefined;
      }
      throw error;
    }
    current();
    if (ledger.request_cid !== definitionCid || ledger.key_id !== keyId || ledger.abandoned === true) {
      fail('SourceCaptureCustodyUnavailable');
    }
    return ledger;
  }

  function captureHolding(entry: Holding, record: Awaited<ReturnType<typeof readPhysical.readPhysicalHoldingAt>>) {
    const object = record?.objects[0];
    if (record === undefined || object === undefined || record.objects.length !== 1 ||
        record.manifest_cid !== entry.semantic_cid || typeof object.cid !== 'string') {
      fail('SourceCaptureCustodyUnavailable');
    }
    return {holding_cid: entry.holding_cid, semantic_cid: entry.semantic_cid,
      object_cid: object.cid, bytes: object.byte_count};
  }

  const physicalRecord = (holding: SourceCaptureFileHolding) =>
    readPhysical.admitPhysicalHolding({version: 'actql-local-physical-holding/0.1', namespace: NAMESPACE,
      holding_cid: holding.holding_cid, manifest_cid: holding.semantic_cid,
      objects: [{cid: holding.object_cid, byte_count: holding.bytes}]}).bytes;

  const logicalHolding = (entry: Holding) => ({
    source_holding_cid: entry.holding_cid, source_semantic_cid: entry.semantic_cid,
  });

  async function read(runId: string, keyId: string, definitionCid: string, current: Current,
    select?: (logical: readonly SourceCaptureLogicalHolding[]) => number) {
    const ledger = await readLedger(runId, keyId, definitionCid, current);
    const entries = ledger?.holdings ?? [];
    const count = select?.(entries.map(logicalHolding)) ?? entries.length;
    const retained: SourceCaptureFileHolding[] = [];
    if (count === 0) return {ledger, retained};
    for (const directory of [privateStore, objects, holdings]) {
      if (!(await lstat(directory)).isDirectory()) fail('SourceCaptureCustodyUnavailable');
    }
    current();
    for (const entry of entries.slice(0, count)) {
      if (entry.name !== 'source_capture' || entry.state !== 'held' || entry.key_id !== keyId) {
        fail('SourceCaptureCustodyUnavailable');
      }
      const record = await readPhysical.readPhysicalHoldingAt(holdingPath(entry.holding_cid), entry.holding_cid);
      current();
      retained.push(captureHolding(entry, record));
    }
    return {ledger, retained};
  }

  async function publish(runId: string, keyId: string, definitionCid: string,
    previous: Ledger | undefined, selected: SourceCaptureFileHolding, ciphertext: Uint8Array, current: Current,
    confirmRoster?: (synced: readonly SourceCaptureFileHolding[]) => void) {
    const {id, path} = attempt(runId);
    current();
    if (!(await lstat(stateDirectory)).isDirectory()) fail('SourceCaptureCustodyUnavailable');
    for (const directory of [attempts, privateStore, objects, holdings, staging]) {
      current();
      try { await mkdir(directory, {mode: 0o700}); await syncDirectoryPath(dirname(directory)); }
      catch (error) { if ((error as PhysicalFailure | null | undefined)?.code !== 'EEXIST') throw error; }
      if (!(await lstat(directory)).isDirectory()) fail('SourceCaptureCustodyUnavailable');
    }
    const ledger = previous ?? {version: LEDGER_VERSION, prepare_attempt_id: id,
      request_cid: definitionCid, key_id: keyId, holdings: []};
    const holding: Holding = {name: 'source_capture', semantic_cid: selected.semantic_cid,
      holding_cid: selected.holding_cid, key_id: keyId, state: 'held'};
    const record = physicalRecord(selected);
    await durableOriginalWrite(path, Buffer.from(JSON.stringify({...ledger,
      holdings: [...ledger.holdings, holding]}), 'utf8'), current);
    current();
    await writePhysical(holdingPath(selected.holding_cid), record, false, holdings,
      stageName('holding', selected.holding_cid));
    current();
    if (confirmRoster !== undefined) {
      const synced = await read(runId, keyId, definitionCid, current);
      confirmRoster(synced.retained);
      current();
    }
    await writePhysical(join(objects, cidHex(selected.object_cid)), Buffer.from(ciphertext), false, objects,
      stageName('object', selected.holding_cid, selected.object_cid));
    current();
  }

  async function readRetirement(runId: string, keyId: string, definitionCid: string, current: Current) {
    const ledger = await readLedger(runId, keyId, definitionCid, current);
    if (ledger === undefined) return undefined;
    if (ledger.holdings.length === 0) fail('SourceCaptureCustodyUnavailable');
    const logical: SourceCaptureLogicalHolding[] = [];
    const held: SourceCaptureFileHolding[] = [];
    for (const entry of ledger.holdings) {
      if (entry.name !== 'source_capture' || entry.state !== 'held' || entry.key_id !== keyId) fail('SourceCaptureCustodyUnavailable');
      logical.push(logicalHolding(entry));
      const record = await readPhysical.readPhysicalHoldingAt(holdingPath(entry.holding_cid), entry.holding_cid);
      current();
      if (record !== undefined) held.push(captureHolding(entry, record));
    }
    return {ledger, logical, held};
  }

  // The Journal has authenticated this exact uncharged suffix. No ciphertext
  // can have been written for it. Preserve every preceding retained holding.
  async function discardUnchargedHolding(ledger: Ledger, holdingCid: string, current: Current) {
    const last = ledger.holdings.at(-1);
    if (last?.holding_cid !== holdingCid) fail('SourceCaptureCustodyUnavailable');
    const path = holdingPath(holdingCid);
    current();
    const record = await readPhysical.readPhysicalHoldingAt(path, holdingCid);
    current();
    if (record === undefined) {
      const maximumMetadata = physicalRecord({holding_cid: holdingCid, semantic_cid: last.semantic_cid,
        object_cid: holdingCid, bytes: CONTINUATION_STORE_CAPACITY.maxObjectBytes}).byteLength;
      await clearStage(path, stageName('holding', holdingCid), maximumMetadata, current);
    } else {
      const selected = captureHolding(last, record);
      const objectPath = join(objects, cidHex(selected.object_cid));
      const objectStage = join(staging, stageName('object', holdingCid, selected.object_cid));
      if (await markAt(objectPath) !== undefined || await markAt(objectStage) !== undefined)
        fail('SourceCaptureCustodyUnavailable');
      await clearStage(path, stageName('holding', holdingCid), physicalRecord(selected).byteLength, current);
      current();
      await unlink(path);
      await syncDirectoryPath(holdings);
    }
    const ledgerPath = join(attempts, `${ledger.prepare_attempt_id}.json`);
    const retained = ledger.holdings.slice(0, -1);
    if (retained.length === 0) {
      current();
      await unlink(ledgerPath);
      await syncDirectoryPath(attempts);
    } else {
      await durableOriginalWrite(ledgerPath, Buffer.from(JSON.stringify({...ledger, holdings: retained}), 'utf8'), current);
    }
    current();
  }

  async function retire(ledger: Ledger,
    verify: (entry: SourceCaptureFileHolding, deletionRecorded: boolean) => Promise<void>, current: Current) {
    current();
    try { await mkdir(deletions, {mode: 0o700}); await syncDirectoryPath(privateStore); }
    catch (error) { if ((error as PhysicalFailure | null | undefined)?.code !== 'EEXIST') throw error; }
    for (const directory of [privateStore, objects, holdings, staging, deletions]) {
      if (!(await lstat(directory)).isDirectory()) fail('SourceCaptureCustodyUnavailable');
    }
    const removed: SourceCaptureLogicalHolding[] = [];
    for (const entry of ledger.holdings) {
      const {holding_cid, semantic_cid} = entry;
      current();
      const path = holdingPath(holding_cid), pendingPath = deletionPath(holding_cid);
      const record = await readPhysical.readPhysicalHoldingAt(path, holding_cid);
      const pending = await readPhysical.readPhysicalHoldingAt(pendingPath, holding_cid);
      const original = pending ?? record;
      if (original === undefined || (record !== undefined && pending !== undefined &&
          JSON.stringify(record) !== JSON.stringify(pending))) fail('SourceCaptureCustodyUnavailable');
      const selected = captureHolding(entry, original);
      const holdingBytes = physicalRecord(selected);
      await clearStage(path, stageName('holding', holding_cid), holdingBytes.length, current);
      await clearStage(pendingPath, stageName('deletion', holding_cid), holdingBytes.length, current);
      if (pending === undefined) {
        await writePhysical(pendingPath, holdingBytes, false, deletions, stageName('deletion', holding_cid));
        current();
      }
      await verify(selected, true);
      const objectPath = join(objects, cidHex(selected.object_cid));
      await clearStage(objectPath, stageName('object', holding_cid, selected.object_cid), selected.bytes, current);
      current();
      if (record !== undefined) await unlink(path);
      await syncDirectoryPath(holdings);
      current();
      try {
        const mark = await lstat(objectPath);
        if (!mark.isFile() || mark.size !== selected.bytes || mark.nlink !== 1) fail('SourceCaptureCustodyUnavailable');
        current();
        await unlink(objectPath);
      } catch (error) { if ((error as PhysicalFailure | null | undefined)?.code !== 'ENOENT') throw error; }
      await syncDirectoryPath(objects);
      current();
      removed.push({source_holding_cid: holding_cid, source_semantic_cid: semantic_cid});
    }
    return removed;
  }

  async function finishRetirement(runId: string, ledger: Ledger | undefined, current: Current) {
    for (const directory of [attempts, privateStore, deletions]) {
      current();
      if (!(await lstat(directory)).isDirectory()) fail('SourceCaptureCustodyUnavailable');
    }
    for (const entry of ledger?.holdings ?? []) {
      current();
      try { await unlink(deletionPath(entry.holding_cid)); }
      catch (error) { if ((error as PhysicalFailure | null | undefined)?.code !== 'ENOENT') throw error; }
    }
    await syncDirectoryPath(deletions);
    current();
    try { await unlink(attempt(runId).path); }
    catch (error) { if ((error as PhysicalFailure | null | undefined)?.code !== 'ENOENT') throw error; }
    await syncDirectoryPath(attempts);
    current();
  }

  return Object.freeze({privateStore, read, publish, readRetirement, discardUnchargedHolding, retire, finishRetirement, keyId: cidOf});
}

// `preparation(id)` returns undefined when the journal has no preparation,
// else {status, runStatus}. The journal supplies its Core-owned outcome
// classifier; this storage port owns no Run state vocabulary.
export function openContinuationEvidence({stateDirectory, key, keyId,
  contractControl, preparation, isTerminalRunOutcome, busyTimeoutMs = 60_000, store: storeOptions}: EvidenceOptions) {
  if (!(key instanceof Uint8Array) || key.byteLength !== 32 ||
      typeof keyId !== 'string' || typeof preparation !== 'function' ||
      typeof isTerminalRunOutcome !== 'function') {
    fail('InvalidContinuationEvidencePort');
  }
  const ledgers = join(stateDirectory, 'attempts');
  const ledgerPath = (id: string) => {
    if (typeof id !== 'string' || !ATTEMPT.test(id)) fail('InvalidPrepareAttemptId');
    return join(ledgers, `${id}.json`);
  };
  const configuration = Object.freeze({
    directory: join(stateDirectory, 'private-store'),
    storeAuthorityCid: cidOf(Buffer.from(
      'actql-local-host-continuation-store/0.1', 'utf8')),
    ...CONTINUATION_STORE_CAPACITY,
    maxContractNodes: 4096,
    maxContractDepth: 64,
    ...storeOptions,
  });

  // One Store owner at a time: each operation opens, works and closes. A
  // Store left with a pending deletion keeps its in-process cleanup owner
  // and is reused until that deletion completes (or the process exits,
  // after which the next owner recovers the durable deletion record).
  let retained: Store | undefined;
  let queue: Promise<unknown> = Promise.resolve();
  async function openStore(acquisition?: unknown, ownerId?: string, requestCid?: string) {
    const deadline = Date.now() + busyTimeoutMs;
    for (;;) {
      try {
        const bootstrap = acquisition === undefined ? undefined
          : selectOriginalInferStoreBootstrapAcquisition(acquisition, ownerId, requestCid);
        return await openLocalPublicationStore({...configuration,
          privateEvidenceKey: Buffer.from(key)}, contractControl, undefined, bootstrap);
      } catch (error) {
        if ((error as PhysicalFailure | null | undefined)?.code !== 'PublicationStoreBusy' || Date.now() > deadline) {
          throw error;
        }
        await new Promise(done => setTimeout(done, 10 + Math.random() * 30));
      }
    }
  }
  function withStore<Value>(work: (store: Store, keep: RetainCleanup) => Promise<Value>,
    acquisition?: unknown, ownerId?: string, requestCid?: string) {
    if (acquisition !== undefined) {
      selectOriginalInferStoreBootstrapAcquisition(acquisition, ownerId, requestCid);
    }
    const operation = queue.then(async pending => {
      if ((pending as PhysicalFailure | null | undefined)?.cleanupHandle?.status().pending) throw pending;
      if (acquisition !== undefined) {
        selectOriginalInferStoreBootstrapAcquisition(acquisition, ownerId, requestCid);
      }
      const store = retained ?? await openStore(acquisition, ownerId, requestCid);
      retained = undefined;
      const cleanups: Parameters<RetainCleanup>[0][] = [];
      let workFailure: unknown;
      let workFailed = false;
      try {
        // Keep the acquired Store in this existing cleanup scope even if the
        // same original operation changed during opening. No fallback open.
        if (acquisition !== undefined) {
          selectOriginalInferStoreBootstrapAcquisition(acquisition, ownerId, requestCid);
        }
        cleanups.push(...await store.recoverPhysicalHoldingDeletions());
        if (acquisition !== undefined) {
          selectOriginalInferStoreBootstrapAcquisition(acquisition, ownerId, requestCid);
        }
        return await work(store, cleanup => cleanups.push(cleanup));
      } catch (error) {
        workFailed = true;
        workFailure = error;
        throw error;
      } finally {
        if (cleanups.some(item => item.status().pending)) retained = store;
        else {
          try {
            if (await store.close() === false) fail('ContinuationStoreCleanupPending');
          }
          catch (closeFailure) {
            // Pending original metadata/FD custody keeps this exact Store.
            // Neither a failed close nor its Error is successful cleanup.
            retained = store;
            throw workFailed ? workFailure : closeFailure;
          }
        }
      }
    });
    queue = operation.catch(error => (error as PhysicalFailure | null | undefined)?.cleanupHandle?.status().pending ? error : undefined);
    return operation;
  }

  async function readOriginalLedger(id: string, acquisition: unknown) {
    const selected = selectOriginalInferMetadataAcquisition(acquisition, id);
    const ledger = await readContinuationLedgerBounded(ledgerPath(id), id,
      selected!.metadata, undefined, contractControl as Parameters<typeof readContinuationLedgerBounded>[4]);
    selectOriginalInferMetadataAcquisition(acquisition, id, ledger.request_cid);
    return ledger;
  }

  async function readLedger(id: string, acquisition?: unknown): Promise<Ledger | undefined> {
    if (acquisition !== undefined) {
      // A's actual operation/installation issuer owns this nominal selection.
      // Validate before constructing queued I/O, then again after its wait.
      selectOriginalInferMetadataAcquisition(acquisition, id);
      const operation = queue.then(async pending => {
        if ((pending as PhysicalFailure | null | undefined)?.cleanupHandle?.status().pending) throw pending;
        return readOriginalLedger(id, acquisition);
      });
      // The existing queue retains the same failed physical handle, without
      // another Owner/map/reservation. Subsequent I/O waits for confirmed close.
      queue = operation.catch(error => (error as PhysicalFailure | null | undefined)?.cleanupHandle?.status().pending ? error : undefined);
      return operation;
    }
    // Existing non-Model Evidence path. This is not a fallback from a refused
    // original acquisition and is not claimed as bounded/funded by this unit.
    let text;
    try { text = await readFile(ledgerPath(id), 'utf8'); }
    catch (error) {
      if ((error as PhysicalFailure | null | undefined)?.code === 'ENOENT') return undefined;
      throw error;
    }
    let ledger: Ledger | undefined;
    try { ledger = JSON.parse(text); }
    catch (error) { fail('InvalidContinuationLedger', error); }
    if (ledger?.version !== LEDGER_VERSION ||
        ledger.prepare_attempt_id !== id ||
        !Array.isArray(ledger.holdings)) {
      fail('InvalidContinuationLedger');
    }
    return ledger;
  }
  const writeLedger = (ledger: Ledger) => durableWrite(ledgerPath(ledger.prepare_attempt_id),
    Buffer.from(JSON.stringify(ledger), 'utf8'));
  // Refuse a different installation key before any decryption.
  const sameKey = (entry: Pick<Ledger, 'key_id'>) => {
    if (entry.key_id !== keyId) fail('PrivateEvidenceKeyMismatch');
  };

  // Hold one item under one continuation: reuse this continuation's holding,
  // else share an existing holding of the same evidence held by another
  // continuation, else encrypt and commit a new one.
  async function holdOne(store: Store, prepareAttemptId: string, entry: Holding, wire: string) {
    const record = (holding: PhysicalHoldingObjects) => Object.freeze({
      version: 'actql-local-physical-holding/0.1', namespace: NAMESPACE,
      holding_cid: entry.holding_cid, manifest_cid: entry.semantic_cid,
      objects: holding.objects,
    });
    const verify = async () => {
      const stored = await store.readPrivateEvidence(entry.name,
        entry.semantic_cid, entry.holding_cid);
      if (!stored.equals(Buffer.from(wire, 'utf8'))) {
        fail('PrivateEvidenceConflict');
      }
    };
    if (await store.inspectPhysicalHolding(entry.holding_cid) !== undefined) {
      return verify();
    }
    for (const name of await listLedgers()) {
      if (name === prepareAttemptId) continue;
      const other = await readLedger(name);
      const source = other?.holdings.find(item => item.state === 'held' &&
        item.key_id === keyId && item.name === entry.name &&
        item.semantic_cid === entry.semantic_cid);
      if (source === undefined) continue;
      const held = await store.inspectPhysicalHolding(source.holding_cid);
      if (held?.namespace !== NAMESPACE) continue;
      try {
        await store.sharePhysicalHolding(source.holding_cid, record(held));
        return verify();
      } catch (error) {
        // The source retired concurrently: hold an own copy instead.
        if (!['PublicationPhysicalHoldingRetiring',
          'PublicationPhysicalHoldingUnavailable'].includes((error as PhysicalFailure | null | undefined)?.code as string)) {
          throw error;
        }
      }
    }
    const prepared = await store.preparePrivateEvidence(entry.name, wire,
      entry.semantic_cid);
    try {
      await store.commitPhysicalHolding(record({objects: [{
        cid: prepared.physicalCid, byte_count: prepared.bytes}]}),
      [prepared.prepared]);
    } finally {
      if (prepared.prepared.status().pending) await prepared.prepared.release();
    }
    return verify();
  }

  // Original Model saves borrow the same Store lifecycle but not another
  // continuation's metadata. No cross-Run scan or ordinary fallback here.
  async function holdOneOriginalModelState(store: Store, prepareAttemptId: string, entry: Holding, wire: string,
    acquisition: unknown, retainCleanup: RetainCleanup) {
    const current = () => selectOriginalInferStoreBootstrapAcquisition(acquisition,
      prepareAttemptId);
    const verify = async () => {
      const stored = await store.readPrivateEvidence(entry.name,
        entry.semantic_cid, entry.holding_cid);
      current();
      if (!stored.equals(Buffer.from(wire, 'utf8'))) fail('PrivateEvidenceConflict');
    };
    current();
    const existing = await store.inspectPhysicalHolding(entry.holding_cid);
    current();
    if (existing !== undefined) return verify();
    const prepared = await store.preparePrivateEvidence(entry.name, wire,
      entry.semantic_cid);
    retainCleanup(prepared.prepared);
    try {
      current();
      await store.commitPhysicalHolding(Object.freeze({
        version: 'actql-local-physical-holding/0.1', namespace: NAMESPACE,
        holding_cid: entry.holding_cid, manifest_cid: entry.semantic_cid,
        objects: [{cid: prepared.physicalCid, byte_count: prepared.bytes}],
      }), [prepared.prepared]);
      current();
    } finally {
      if (prepared.prepared.status().pending) await prepared.prepared.release();
    }
    return verify();
  }

  async function listLedgers(acquisition?: unknown) {
    if (acquisition !== undefined) {
      selectOriginalInferMetadataAcquisition(acquisition);
      const operation = queue.then(async pending => {
        if ((pending as PhysicalFailure | null | undefined)?.cleanupHandle?.status().pending) throw pending;
        const selected = selectOriginalInferMetadataAcquisition(acquisition);
        const names = await listContinuationLedgerNamesBounded(ledgers, selected!.directory);
        selectOriginalInferMetadataAcquisition(acquisition);
        return names;
      });
      queue = operation.catch(error => (error as PhysicalFailure | null | undefined)?.cleanupHandle?.status().pending ? error : undefined);
      return operation;
    }
    let names;
    try { names = await readdir(ledgers); }
    catch (error) {
      if ((error as PhysicalFailure | null | undefined)?.code === 'ENOENT') return [];
      throw error;
    }
    return names.filter(name => /^[A-Za-z0-9._:-]{1,128}\.json$/u.test(name))
      .map(name => name.slice(0, -'.json'.length)).sort();
  }

  function needed(ledger: Ledger) {
    const current = preparation(ledger.prepare_attempt_id);
    if (current === undefined) return ledger.abandoned !== true;
    if (current.status === 'ended') return false;
    if (current.status === 'run_created') {
      return !isTerminalRunOutcome(current.runStatus);
    }
    return true;
  }

  const reference = (prepareAttemptId: string, name: string, wire: string) => {
    if (!NAMES.includes(name as EvidenceName) || typeof wire !== 'string') {
      fail('InvalidContinuationEvidence');
    }
    ledgerPath(prepareAttemptId);
    const semanticCid = cidOf(Buffer.from(wire, 'utf8'));
    return Object.freeze({name, semantic_cid: semanticCid,
      holding_cid: holdingCidOf(prepareAttemptId, name, semanticCid),
      key_id: keyId});
  };

  // The installation's same private Evidence custody survives individual
  // Store open/close operations. Never keep a closed Store's graph alive in
  // an escaped view, or treat a copied wire/CID as this nominal custody.
  let originalModelBinding: ModelBindingOriginal | undefined;
  async function observeOriginalModelBinding(acquisition?: unknown, ownerId?: string, requestCid?: string) {
    return withStore(async store => {
      const handle = await store.observeOriginalModelStorageBinding();
      if (acquisition !== undefined) {
        selectOriginalInferStoreBootstrapAcquisition(acquisition, ownerId, requestCid);
      }
      const evidence = store.originalModelStorageBindingEvidence(handle);
      const body = JSON.parse(evidence.wire);
      if (body.key_generation_cid !== keyId || body.private_namespace !== NAMESPACE) {
        fail('PrivateEvidenceKeyMismatch');
      }
      if (originalModelBinding === undefined) {
        originalModelBinding = {evidence, handle: Object.freeze({
          kind: 'model-original-storage-binding', identity: evidence.identity,
          wire: evidence.wire})};
      } else if (evidence.wire !== originalModelBinding.evidence.wire) {
        fail('OriginalModelStorageBindingChanged');
      }
      return originalModelBinding.handle;
    }, acquisition, ownerId, requestCid);
  }

  // Reuse the same Evidence Owner for both ordinary existing reads and the
  // selected original Model read. The latter never falls back on refusal.
  async function openEvidence(prepareAttemptId: string, acquisition?: unknown) {
      const ledger = await readLedger(prepareAttemptId, acquisition);
      if (ledger === undefined) fail('ContinuationEvidenceNotFound');
      sameKey(ledger);
      // `maxBytes` bounds the read before any stored byte is loaded: a
      // holding whose physical envelope could exceed it is refused from its
      // recorded size, and the decrypted bytes are checked again.
      const bytes = async (name: string, semanticCid: string, {maxBytes}: EvidenceReadLimits = {}) => {
        if (maxBytes !== undefined &&
            (!Number.isSafeInteger(maxBytes) || maxBytes < 1)) {
          fail('InvalidEvidenceReadLimit');
        }
        const current = await readLedger(prepareAttemptId, acquisition);
        if (current === undefined) fail('ContinuationEvidenceNotHeld');
        sameKey(current);
        if (current.request_cid !== ledger.request_cid) {
          fail('ContinuationRequestMismatch');
        }
        const entry = current?.holdings.find(item => item.name === name &&
          item.semantic_cid === semanticCid);
        if (entry === undefined) fail('ContinuationEvidenceNotHeld');
        sameKey(entry);
        // Same payload bytes do not merge two continuations' custody. Reuse
        // the original holding derivation before opening the physical Store;
        // the semantic CID and a mutable metadata entry are not its authority.
        if (!NAMES.includes(name as EvidenceName) ||
            !/^sha256:[0-9a-f]{64}$/u.test(semanticCid) ||
            entry.holding_cid !== holdingCidOf(prepareAttemptId, name, semanticCid)) {
          fail('ContinuationEvidenceNotHeld');
        }
        if (entry.state !== 'held') fail('ContinuationEvidenceRetired');
        if (acquisition !== undefined) selectOriginalInferStoreBootstrapAcquisition(acquisition, prepareAttemptId, ledger.request_cid);
        const stored = await withStore(async store => {
          if (acquisition !== undefined) selectOriginalInferMetadataAcquisition(acquisition, prepareAttemptId, ledger.request_cid);
          if (maxBytes !== undefined) {
            const holding = await store.inspectPhysicalHolding(
              entry.holding_cid);
            const physical = holding?.objects?.[0]?.byte_count;
            if (!Number.isSafeInteger(physical)) {
              fail('ContinuationEvidenceNotHeld');
            }
            if (physical! > envelopeBound(maxBytes)) {
              fail('EvidenceReadLimitExceeded');
            }
          }
          return store.readPrivateEvidence(name, semanticCid,
            entry.holding_cid);
        }, acquisition, prepareAttemptId, ledger.request_cid);
        if (acquisition !== undefined) selectOriginalInferMetadataAcquisition(acquisition, prepareAttemptId, ledger.request_cid);
        if (maxBytes !== undefined && stored.byteLength > maxBytes) {
          fail('EvidenceReadLimitExceeded');
        }
        if (cidOf(stored) !== semanticCid) fail('ArtifactIntegrityFailed');
        return stored;
      };
      return Object.freeze({
        requestCid: ledger.request_cid,
        // Semantic CIDs of the held items named `name` (the ledger is the
        // exact reference list; nothing is inferred from Store contents).
        held: (name: string) => Object.freeze(ledger.holdings
          .filter(item => item.name === name && item.state === 'held')
          .map(item => item.semantic_cid)),
        bytes,
        // A self-addressed review has a different identity from its complete
        // encrypted plaintext bytes. This is only the same original holding's
        // private association; the caller must still admit the review with
        // Common and its sealed Checkpoint. It grants no arbitrary Store read.
        async artifactBytes(name: string, artifactCid: string, options?: EvidenceReadLimits) {
          if (name !== 'review_projection' ||
              !/^sha256:[0-9a-f]{64}$/u.test(artifactCid)) {
            fail('ContinuationEvidenceNotHeld');
          }
          const current = await readLedger(prepareAttemptId, acquisition);
          if (current === undefined) fail('ContinuationEvidenceNotHeld');
          sameKey(current);
          if (current.request_cid !== ledger.request_cid) fail('ContinuationRequestMismatch');
          const entries = current.holdings.filter(item => item.name === name &&
            item.artifact_cid === artifactCid);
          if (entries.length !== 1) fail('ContinuationEvidenceNotHeld');
          return bytes(name, entries[0].semantic_cid, options);
        },
        record: async (name: string, cid: string): Promise<unknown> => JSON.parse(
          (await bytes(name, cid)).toString('utf8')),
      });
  }

  return Object.freeze({
    keyId,
    observeOriginalModelStorageBinding: observeOriginalModelBinding,
    async observeOriginalModelStorageBindingSelected(ownerId: string, requestCid: string, acquisition: unknown) {
      // The original operation issues the acquisition for its current phase.
      // This physical port neither manufactures a park nor replaces a missing
      // nominal selection with the ordinary installation opening path.
      selectOriginalInferStoreBootstrapAcquisition(acquisition, ownerId, requestCid);
      if (typeof ownerId !== 'string' || typeof requestCid !== 'string') {
        fail('InferOriginalMetadataAcquisitionUnavailable');
      }
      const handle = await observeOriginalModelBinding(acquisition, ownerId, requestCid);
      selectOriginalInferStoreBootstrapAcquisition(acquisition, ownerId, requestCid);
      return handle;
    },
    async originalModelStorageBindingEvidence(handle: unknown) {
      if (originalModelBinding === undefined || handle !== originalModelBinding.handle) {
        fail('ForeignOriginalModelStorageBinding');
      }
      // This checks the actual selected Store after its admission await.
      // Nominal origin is required first; value equality is only a fence.
      await observeOriginalModelBinding();
      return originalModelBinding.evidence;
    },
    async originalModelStorageBindingEvidenceSelected(handle: unknown, ownerId: string, requestCid: string, acquisition: unknown) {
      // Re-observe only this already-issued nominal binding using the same
      // parked original's Store opening envelope. This is not the initial
      // pre-park installation observation and cannot issue a new binding.
      selectOriginalInferStoreBootstrapAcquisition(acquisition, ownerId, requestCid);
      if (originalModelBinding === undefined || handle !== originalModelBinding.handle) {
        fail('ForeignOriginalModelStorageBinding');
      }
      await observeOriginalModelBinding(acquisition, ownerId, requestCid);
      selectOriginalInferStoreBootstrapAcquisition(acquisition, ownerId, requestCid);
      return originalModelBinding.evidence;
    },

    // The exact reference and holding of one evidence item of a continuation.
    reference,

    // Hold `items` ({name, wire}) for one continuation; returns their
    // semantic CIDs in order. The ledger names every holding before the
    // Store commits it, so a crash never leaves unowned evidence.
    async hold(prepareAttemptId: string, requestCid: string, items: readonly EvidenceInput[]) {
      const entries = items.map(({name, wire, artifactCid}) => {
        if (artifactCid !== undefined &&
            (name !== 'review_projection' ||
             !/^sha256:[0-9a-f]{64}$/u.test(artifactCid))) {
          fail('InvalidContinuationEvidence');
        }
        return {...reference(prepareAttemptId, name, wire), state: 'held' as const,
          ...(artifactCid === undefined ? {} : {artifact_cid: artifactCid})};
      });
      const ledger = await readLedger(prepareAttemptId) ?? {
        version: LEDGER_VERSION, prepare_attempt_id: prepareAttemptId,
        request_cid: requestCid, key_id: keyId, holdings: []};
      sameKey(ledger);
      if (ledger.request_cid !== requestCid) fail('ContinuationRequestMismatch');
      for (const entry of entries) {
        const existing = ledger.holdings.find(item =>
          item.holding_cid === entry.holding_cid);
        if (existing === undefined) ledger.holdings.push(entry);
        else if (existing.state !== 'held') fail('ContinuationEvidenceRetired');
        else if (existing.artifact_cid !== entry.artifact_cid) fail('PrivateEvidenceConflict');
      }
      await writeLedger(ledger);
      await withStore(async store => {
        for (const [index, entry] of entries.entries()) {
          await holdOne(store, prepareAttemptId, entry, items[index].wire);
        }
      });
      return entries.map(entry => entry.semantic_cid);
    },

    // Same Evidence/Store owner and exact original acquisition. This closed
    // save does not infer a fresh ledger from missing bytes and never falls
    // back to ordinary metadata or another Run's sharing scan. Source/prime
    // callers continue to use the separate existing ordinary hold API.
    async holdOriginalModelState(prepareAttemptId: string, requestCid: string, wire: string, acquisition: unknown) {
      const current = () => selectOriginalInferMetadataAcquisition(acquisition,
        prepareAttemptId, requestCid);
      current();
      selectOriginalInferStoreBootstrapAcquisition(acquisition, prepareAttemptId, requestCid);
      if (typeof wire !== 'string') fail('InvalidPrivateEvidence');
      return withStore(async (store, retainCleanup) => {
        current();
        const ledger = await readOriginalLedger(prepareAttemptId, acquisition);
        current();
        sameKey(ledger);
        if (ledger.request_cid !== requestCid) fail('ContinuationRequestMismatch');
        const entry = {...reference(prepareAttemptId, 'original_model_state', wire), state: 'held' as const};
        const existing = ledger.holdings.find(item => item.holding_cid === entry.holding_cid);
        const selected = current();
        if (existing === undefined) {
          if (ledger.holdings.length >= selected!.metadata.maxLedgerEntries) {
            fail('ContinuationLedgerEntriesLimit');
          }
          ledger.holdings.push(entry);
        } else if (existing.state !== 'held') fail('ContinuationEvidenceRetired');
        const metadataWire = JSON.stringify(ledger);
        if (Buffer.byteLength(metadataWire, 'utf8') > selected!.metadata.maxWireBytes) {
          fail('InvalidContinuationLedger');
        }
        current();
        // Preserve write-ahead custody before physical publication. A failed
        // or lost response never rewrites this as unsaved or retries the hold.
        await durableOriginalWrite(ledgerPath(prepareAttemptId), Buffer.from(metadataWire, 'utf8'), current);
        current();
        await holdOneOriginalModelState(store, prepareAttemptId, entry, wire,
          acquisition, retainCleanup);
        current();
        return entry.semantic_cid;
      }, acquisition, prepareAttemptId, requestCid);
    },

    // Existing ordinary Evidence API is not relabelled as funded original I/O.
    open: (prepareAttemptId: string) => openEvidence(prepareAttemptId),
    async openOriginalModelState(prepareAttemptId: string, acquisition: unknown) {
      // The separate trusted Store role is mandatory before even the first
      // selected metadata read. Ordinary Source/prime paths remain unchanged.
      selectOriginalInferStoreBootstrapAcquisition(acquisition, prepareAttemptId);
      return openEvidence(prepareAttemptId, acquisition);
    },
    async listOriginalModelMetadata(acquisition: unknown) {
      selectOriginalInferMetadataAcquisition(acquisition);
      return listLedgers(acquisition);
    },

    // A continuation whose Checkpoint was never committed has no remaining
    // need: its evidence may be retired even though the journal has no row.
    async abandon(prepareAttemptId: string) {
      const ledger = await readLedger(prepareAttemptId);
      if (ledger === undefined || preparation(prepareAttemptId) !== undefined) {
        return;
      }
      await writeLedger({...ledger, abandoned: true});
    },

    // Retire every holding whose continuation has no remaining need. A failed
    // deletion stays `retiring` in the ledger and in the Store's durable
    // deletion record; the next call (or Store recovery) retries it.
    async settle() {
      const retired: string[] = [];
      const pending: {prepare_attempt_id: string; holding_cid: string; code: string}[] = [];
      for (const id of await listLedgers()) {
        const ledger = await readLedger(id);
        // A terminal Run, abandonment or missing journal row does not prove
        // release of original Model state needed by retained Results,
        // reconciliation or pending cleanup. The exact original Owner's
        // release observation is not connected here yet; keep this role.
        // This holding does not own or settle the Model/Ledger token itself.
        const releasable = ledger!.holdings.filter(item =>
          item.name !== 'invocation_request' &&
          item.name !== 'original_model_state' && item.state !== 'retired');
        if (releasable.length === 0 || needed(ledger!)) continue;
        for (const item of releasable) item.state = 'retiring';
        await writeLedger(ledger!);
        await withStore(async (store, keep) => {
          for (const item of releasable) {
            const result = await store.retirePhysicalHolding(item.holding_cid);
            if (result.deleted) {
              item.state = 'retired';
              delete item.cleanup_error;
              retired.push(item.holding_cid);
            } else {
              keep(result.cleanup);
              item.cleanup_error = (result.cleanup.status().errors.at(-1) as PhysicalFailure | null | undefined)?.code ??
                'PrivateEvidenceDeletionPending';
              pending.push({prepare_attempt_id: id,
                holding_cid: item.holding_cid, code: item.cleanup_error});
            }
          }
        });
        await writeLedger(ledger!);
      }
      return Object.freeze({retired, pending});
    },

    // Release this process's Store owner if one is still retained. Waiting
    // evidence is never deleted here.
    async close() {
      const closing = queue;
      const pending = await closing;
      if ((pending as PhysicalFailure | null | undefined)?.cleanupHandle?.status().pending) {
        try { await (pending as PhysicalFailure).cleanupHandle!.retry(); }
        catch { throw pending; }
        if ((pending as PhysicalFailure).cleanupHandle!.status().pending) throw pending;
      }
      // Do not overwrite a newer queued operation across the close await.
      // Confirmed close can retire this old error/handle, not its successor.
      if (queue === closing) queue = Promise.resolve();
      const store = retained;
      if (store !== undefined) {
        if (await store.close() === false) fail('ContinuationStoreCleanupPending');
        retained = undefined;
      }
    },
  });
}
