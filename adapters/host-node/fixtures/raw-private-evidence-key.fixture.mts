import {createHash, randomBytes} from 'node:crypto';
import {mkdir, open as openFile, stat} from 'node:fs/promises';
import {join} from 'node:path';
import {readBounded as readBoundedLocalMetadata} from '../../store-local/publication-store-io.mjs';
import {PRIVATE_EVIDENCE_KEY_FILE} from '../local-continuation-evidence.mjs';

type PhysicalFailure = {code?: string; cleanupHandle?: unknown};
const fail: (code: string, cause?: unknown) => never = (code, cause) => {
  throw Object.assign(new Error(code, {cause}), {code});
};
const cidOf = (bytes: Buffer) => `sha256:${createHash('sha256').update(bytes).digest('hex')}`;

// Installation key setup (Host work): one random 32-byte key, owner-only.
export async function createPrivateEvidenceKey(stateDirectory: string) {
  await mkdir(stateDirectory, {recursive: true, mode: 0o700});
  const path = join(stateDirectory, PRIVATE_EVIDENCE_KEY_FILE);
  const key = randomBytes(32);
  try {
    const handle = await openFile(path, 'wx', 0o600);
    try {
      await handle.writeFile(key);
      await handle.sync();
    } finally { await handle.close(); }
  } finally { key.fill(0); }
  const directory = await openFile(stateDirectory, 'r');
  try { await directory.sync(); } finally { await directory.close(); }
  return path;
}

// The key and its id (`sha256:` over the key bytes). The id identifies the
// key generation; it never reveals the key.
export async function loadPrivateEvidenceKey(stateDirectory: string) {
  const path = join(stateDirectory, PRIVATE_EVIDENCE_KEY_FILE);
  let key;
  try {
    const info = await stat(path);
    if (!info.isFile() || (info.mode & 0o077) !== 0) {
      fail('PrivateEvidenceKeyExposed');
    }
    // The installation key already has a fixed 32-byte contract. Enforce it
    // on the original FD before allocation/read, not after an unbounded
    // readFile. This clamp is not the original bootstrap's complete funding.
    key = await readBoundedLocalMetadata(path, 32, undefined, undefined, true);
  } catch (error) {
    // A failed original close still belongs to installed initialization;
    // preserve its retry handle rather than replacing it with a shape error.
    if ((error as PhysicalFailure | null | undefined)?.cleanupHandle !== undefined) throw error;
    if ((error as PhysicalFailure | null | undefined)?.code === 'ENOENT') fail('PrivateEvidenceKeyUnavailable');
    if ((error as PhysicalFailure | null | undefined)?.code === 'InvalidPublicationStoreObject') {
      fail('InvalidPrivateEvidenceKey', error);
    }
    throw error;
  }
  if (key.byteLength !== 32) {
    key.fill(0);
    fail('InvalidPrivateEvidenceKey');
  }
  return Object.freeze({key, keyId: cidOf(key)});
}
