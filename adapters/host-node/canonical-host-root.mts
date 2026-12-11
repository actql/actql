import {lstatSync, opendirSync} from 'node:fs';
import {basename, dirname, join, resolve} from 'node:path';
import {isNodeStoreOwnerArtifact} from '../host-common/sqlite-transaction.mjs';
import {assertUnusedDeliveryAttemptIndex} from '../store-local/delivery-attempt-schema.mjs';
import {captureOriginalLocalExecutionOwner}
  from '../store-local/prepared-publication-store-ownership.mjs';
import {localSqliteFormat} from '../store-local/local-sqlite-format.generated.mjs';
import {publicationStoreContract, publicationStoreWorkDirectories}
  from '../store-local/publication-store-format.mjs';
import {readBounded} from '../store-local/publication-store-io.mjs';
import {readHostRootAccountAdoption} from './host-root-format.mjs';
import {PRIVATE_EVIDENCE_BINDING_FILE, PRIVATE_EVIDENCE_KEY_FILE} from './local-continuation-evidence.mjs';
import {mockAccountDirectory} from './ordinary-mock-account.mjs';

export type CanonicalRootRoster = Readonly<{
  kind?: never; accountDirectory: typeof mockAccountDirectory;
}> | Readonly<{
  kind: 'configured'; files: readonly string[]; publicationAuthority?: string; accountDirectory?: never;
}>;
type Entry = readonly [name: string, kind: 'directory' | 'file'];

export function noAccountOriginal(): never {
  throw Object.assign(new Error('LocalAccountJournalOriginalUnavailable'), {code: 'LocalAccountJournalOriginalUnavailable'});
}

function requireEntries(path: string, required: readonly Entry[], optional: readonly Entry[] = [], publication = false) {
  const remaining = new Map(required);
  const allowed = new Map([...optional, ...required]);
  const directory = opendirSync(path, {bufferSize: 1});
  try {
    for (let entry = directory.readSync(); entry !== null; entry = directory.readSync()) {
      if (publication && entry.isFile() && isNodeStoreOwnerArtifact(entry.name)) continue;
      const kind = allowed.get(entry.name);
      if (kind === undefined || !(kind === 'directory' ? entry.isDirectory() : entry.isFile())) {
        noAccountOriginal();
      }
      remaining.delete(entry.name);
    }
    if (remaining.size !== 0) noAccountOriginal();
  } finally {directory.closeSync();}
}

const publishedHost: readonly Entry[] = [['host-format.json', 'file'], ['checkpoints', 'directory']];
const publishedAccountIntent: Entry = ['account-initialization.json', 'file'];

export function hasCanonicalHostDatabase(root: string): boolean {
  const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
  return lstatSync(join(root, stateDirectory, journalDatabaseFile), {throwIfNoEntry: false}) !== undefined;
}

export function rejectCanonicalHostState(root: string): void {
  if (hasCanonicalHostDatabase(root)) {
    throw Object.assign(new Error('UnknownHostRootFormat'), {code: 'UnknownHostRootFormat', root});
  }
}

export function canonicalHostEvidenceDirectory(root: string, prepublished: boolean) {
  return prepublished ? join(root, 'checkpoints', 'combined') : join(root, 'checkpoints');
}

export async function admitFreshCanonicalHostRoot(root: string, stateDirectory: string | undefined,
    roster: CanonicalRootRoster | undefined, ownership: object, current: () => undefined) {
  const publication = join(root, 'publication');
  const assertExclusiveSource = () => {
    current();
    captureOriginalLocalExecutionOwner(ownership);
  };
  assertExclusiveSource();
  const required: Entry[] = [['publication', 'directory']];
  if (stateDirectory !== undefined) required.push([stateDirectory, 'directory']);
  const optional: Entry[] = [];
  if (roster?.accountDirectory === mockAccountDirectory) optional.push([mockAccountDirectory, 'directory']);
  if (roster?.kind === 'configured') {
    for (const selected of roster.files) {
      const name = basename(selected);
      if (dirname(resolve(selected)) === root &&
          !['requests', 'checkpoints', 'state', 'publication', 'results', 'source', 'account',
            'host-format.json', 'account-initialization.json', mockAccountDirectory].includes(name)) {
        optional.push([name, 'file']);
      }
    }
  }
  const publicationAuthority = roster?.kind === 'configured' ? roster.publicationAuthority : undefined;
  const published = publicationAuthority !== undefined &&
    lstatSync(join(root, 'host-format.json'), {throwIfNoEntry: false}) !== undefined;
  requireEntries(root, published ? [...required, ...publishedHost] : required,
    published ? [...optional, publishedAccountIntent] : optional);
  if (!published) {
    requireEntries(publication, [], [], true);
    return false;
  }

  // Explicit connector publication starts the old Publisher but opens no
  // Run Journal. The original unadopted root marker and an unused Publisher
  // are both required before first combined installation can continue.
  if (await readHostRootAccountAdoption(root, ownership) !== undefined) noAccountOriginal();
  requireEntries(join(root, 'checkpoints'), [
    [PRIVATE_EVIDENCE_BINDING_FILE, 'file'], [PRIVATE_EVIDENCE_KEY_FILE, 'file'],
  ]);
  requireEntries(publication, [['store.json', 'file'],
    ['delivery-attempts.sqlite3', 'file'], ['delivery-attempts-index.json', 'file'],
    ...publicationStoreWorkDirectories.map((name): Entry => [name, 'directory'])], [], true);
  for (const name of publicationStoreWorkDirectories) requireEntries(join(publication, name), []);

  const contract = await readBounded(join(publication, 'store.json'), 4096, undefined, undefined, true);
  if (!contract.equals(Buffer.from(JSON.stringify(publicationStoreContract(publicationAuthority))))) {
    noAccountOriginal();
  }
  const coverage = await readBounded(join(publication, 'delivery-attempts-index.json'), 4096, undefined, undefined, true);
  if (!coverage.equals(Buffer.from('{"version":1,"phase":"ready"}'))) noAccountOriginal();
  assertUnusedDeliveryAttemptIndex(join(publication, 'delivery-attempts.sqlite3'),
    assertExclusiveSource, noAccountOriginal);
  return true;
}
