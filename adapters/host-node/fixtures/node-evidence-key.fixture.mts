// Physical key file operations used by the legacy Node evidence fixtures.
import {randomUUID} from 'node:crypto';
import {lstatSync} from 'node:fs';
import {mkdir, opendir, open as openFile, lstat, link, unlink} from
  'node:fs/promises';
import {dirname, join} from 'node:path';
import {checked} from '../../host-common/runtime-result.mjs';
import {readBounded as readBoundedLocalMetadata} from '../../store-local/publication-store-io.mjs';
import {withOriginalFile} from '../source-profile-json.mjs';

type Cleanup = Readonly<{status(): Readonly<{pending: boolean}>; retry(): unknown}>;
type PhysicalFailure = {code?: string; cleanupHandle?: Cleanup; cleanupPending?: boolean; cleanupError?: unknown};
type Current = () => unknown;

export const PRIVATE_EVIDENCE_KEY_FILE = 'private-evidence.key';
const fail: (code: string, cause?: unknown, message?: string) => never = (code, cause, message = code) => {
  throw Object.assign(new Error(message, {cause}), {code});
};
type KeyMode = 'fresh' | 'retained' | 'recovering';
type KeyDirectoryPlan = 'create' | 'create-files' | 'reopen' | 'observe-store' | 'skip';
type KeyStartup = Readonly<{mode: KeyMode}>;
type KeyRead = (name: string, maximum: number) => Promise<Buffer>;
type KeyCreate = (name: string, bytes: Uint8Array) => Promise<Buffer>;
type KeySelection = Readonly<{key: Buffer}>;
type NodeKeyRuntime = Readonly<{
  clientPlanNodeContentEvidenceDirectory(mode: KeyMode, rootAdmission: string,
    hasSuppliedResultKey: boolean, directoryExists: boolean, storeAdmission: string): unknown;
  clientSelectNodeEvidenceKey(installation: object | undefined, authority: string, fresh: boolean,
    read: KeyRead, create: KeyCreate, publicationContract: Buffer | undefined, requireAdopted: boolean): Promise<unknown>;
}>;

async function readPrivateEvidenceInstallationFile(path: string, maximum: number, current: Current) {
  current();
  try {
    const body = await readBoundedLocalMetadata(path, maximum, undefined, undefined, true);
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
  return (runtime ?? await import(new URL('../../../_build/js/release/build/' +
    'connectors_builtin_node/connectors_builtin_node.js', import.meta.url).href)) as NodeKeyRuntime;
}

export const PRIVATE_EVIDENCE_BINDING_FILE = 'private-evidence-binding';

export async function openNodeEvidenceKey(stateDirectory: string, authority: string,
  startup: KeyStartup, assertCurrent: Current = () => {}, runtime?: unknown, installation?: object) {
  const moon = await contentKeyRuntime(runtime);
  assertCurrent();
  const directory = await observePrivateEvidenceDirectory(stateDirectory);
  const planFor = (storeAdmission = '') => checkedKeyResult(moon.clientPlanNodeContentEvidenceDirectory(
    startup.mode, '', false, directory !== undefined, storeAdmission)) as KeyDirectoryPlan;
  let plan = planFor();
  if (plan === 'observe-store' && startup.mode === 'recovering') {
    const observed = await withOriginalFile(stateDirectory, name => opendir(name), async original =>
      (await original.read()) === null ? 'unopened' : 'occupied');
    plan = planFor(observed);
  }
  if (plan === 'skip') return fail('PrivateEvidenceKeyUnavailable');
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
  const read: KeyRead = (name, maximum) => readPrivateEvidenceInstallationFile(join(stateDirectory, name), maximum, current);
  const create: KeyCreate = async (name, bytes) => {
    const path = join(stateDirectory, name);
    const temporary = join(stateDirectory, `.private-evidence-${randomUUID()}`);
    await writePrivateEvidenceInitializationFile(temporary, bytes, current);
    current();
    // Publish the completed original exclusively and make its name durable.
    await link(temporary, path);
    await unlink(temporary);
    await syncPrivateEvidenceInitializationPath(stateDirectory, current);
    return Buffer.alloc(0);
  };
  const key = checkedKeyResult(await moon.clientSelectNodeEvidenceKey(installation, authority,
    createFiles, read, create, undefined, false)) as KeySelection;
  if (startup.mode === 'recovering' && !createFiles) {
    try {
      await syncPrivateEvidenceInitializationPath(join(stateDirectory, PRIVATE_EVIDENCE_BINDING_FILE), current);
      await syncPrivateEvidenceInitializationPath(join(stateDirectory, PRIVATE_EVIDENCE_KEY_FILE), current);
    } catch (cause) {key.key.fill(0); throw cause;}
  }
  return key.key;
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
