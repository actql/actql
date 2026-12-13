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
import {lstatSync} from 'node:fs';
import {mkdir, opendir, open as openFile, readFile, rename, lstat, link, unlink} from
  'node:fs/promises';
import {dirname, join, resolve} from 'node:path';
import {checked} from '../host-common/runtime-result.mjs';
import {createPhysicalHoldingRecordReader} from '../store-local/physical-holding-record-reader.mjs';
import {createPhysicalHoldingRecordWriter} from '../store-local/physical-holding-record-writer.mjs';
import {syncDirectoryPath} from '../store-local/publication-store-io.mjs';
import {publicationStoreContract} from '../store-local/publication-store-format.mjs';
import {readBounded as readBoundedLocalMetadata} from '../store-local/publication-store-io.mjs';
import {assertOriginalPreparedLocalPublicationStoreOwnership,
  assertOriginalPreparedLocalPublicationStoreFirstInitialization} from '../store-local/prepared-publication-store-ownership.mjs';
import {withOriginalFile} from './source-profile-json.mjs';
import {readContinuationLedgerBounded} from './bounded-continuation-metadata.mjs';

import type {BinaryLike} from 'node:crypto';
import type {BigIntStats} from 'node:fs';
import type {MetadataOriginal} from '../store-local/publication-store-io.mjs';
import type {ActivePhysicalRecordWriter} from '../store-local/physical-holding-record-writer.mjs';
type Ledger = Awaited<ReturnType<typeof readContinuationLedgerBounded>>;
type Holding = Ledger['holdings'][number];
type Cleanup = Readonly<{status(): Readonly<{pending: boolean}>; retry(): unknown}>;
export type PhysicalFailure = {code?: string; cleanupHandle?: Cleanup; cleanupPending?: boolean; cleanupError?: unknown};
type Holder = Readonly<{close(): unknown}>;
type Current = () => unknown;
type InstallationOptions = Readonly<{storeDirectory: string; storeAuthorityCid: string;
  preparedOwnership: Parameters<typeof assertOriginalPreparedLocalPublicationStoreOwnership>[0];
  assertCurrent: Current; rootAdmission: KeyRootAdmission; runtime?: unknown}>;
type AdoptedStore = Readonly<{storeAuthorityCid: unknown; status(): Readonly<{closed: boolean}>}>;

export const PRIVATE_EVIDENCE_KEY_FILE = 'private-evidence.key';
export const LEDGER_VERSION = 'actql-local-continuation-retention/0.1';
export const NAMESPACE = 'local-continuation-private';
export const ATTEMPT = /^[A-Za-z0-9._:-]{1,128}$/u;
export const CONTINUATION_STORE_CAPACITY = Object.freeze({capacityBytes: 1024 * 1024 * 1024,
  maxObjectBytes: 4 * 1024 * 1024, maxObjects: 100_000});

export const fail: (code: string, cause?: unknown, message?: string) => never = (code, cause, message = code) => {
  throw Object.assign(new Error(message, {cause}), {code});
};
export const cidOf = (bytes: BinaryLike) =>
  `sha256:${createHash('sha256').update(bytes).digest('hex')}`;

export type SourceCaptureFileHolding = Readonly<{
  holding_cid: string; semantic_cid: string; object_cid: string; bytes: number;
}>;
type SourceCaptureLogicalHolding = Readonly<{source_holding_cid: string; source_semantic_cid: string}>;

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

export async function durableOriginalWrite(path: string, bytes: Uint8Array, current: Current) {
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
type KeyMode = 'fresh' | 'retained' | 'recovering' | 'publication' | 'checkpoint';
type KeyDirectoryPlan = 'create' | 'create-files' | 'reopen' | 'observe-store' | 'skip';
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
    return original;
  } catch (cause) {
    if ((cause as PhysicalFailure | undefined)?.code === 'ENOENT') return undefined;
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
  startup: KeyStartup, assertCurrent: Current, runtime?: unknown, installation?: object) {
  const moon = await contentKeyRuntime(runtime);
  assertCurrent();
  const directory = await observePrivateEvidenceDirectory(stateDirectory);
  const planFor = (storeAdmission = '') => checkedKeyResult(moon.clientPlanNodeContentEvidenceDirectory(
    startup.mode, startup.rootAdmission ?? '', startup.hasSuppliedResultKey ?? false,
    directory !== undefined, storeAdmission)) as KeyDirectoryPlan;
  let plan = planFor();
  if (plan === 'observe-store') {
    const observed = startup.mode === 'recovering'
      ? await withOriginalFile(stateDirectory, name => opendir(name), async original =>
          (await original.read()) === null ? 'unopened' : 'occupied')
      : await startup.observeStore!();
    plan = planFor(observed);
  }
  if (plan === 'skip') return undefined;
  if (plan === 'observe-store') return fail('InvalidPrivateEvidenceInstallation');
  const current = plan === 'create-files' ? () => {
    assertCurrent();
    const observed = lstatSync(stateDirectory, {throwIfNoEntry: false});
    if (directory === undefined || observed?.isDirectory() !== true || observed.dev !== directory.dev ||
        observed.ino !== directory.ino || (observed.mode & 0o077) !== 0) fail('PrivateEvidenceKeyUnavailable');
  } : assertCurrent;
  const createFiles = plan === 'create' || plan === 'create-files';
  if (plan === 'create') {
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
    createFiles, read, create, startup.publicationContract, startup.mode === 'checkpoint')) as KeySelection;
  if (startup.mode === 'recovering' && !createFiles) {
    try {
      await syncPrivateEvidenceInitializationPath(join(stateDirectory, PRIVATE_EVIDENCE_BINDING_FILE), current);
      await syncPrivateEvidenceInitializationPath(join(stateDirectory, PRIVATE_EVIDENCE_KEY_FILE), current);
    } catch (cause) {key.key.fill(0); throw cause;}
  }
  return {...key, binding, reopened: !createFiles};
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
  const readPhysical = createPhysicalHoldingRecordReader(CONTINUATION_STORE_CAPACITY, namespace => namespace === NAMESPACE);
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
