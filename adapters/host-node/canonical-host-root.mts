import {lstatSync, opendirSync} from 'node:fs';
import {basename, dirname, join, resolve} from 'node:path';
import {isNodeStoreOwnerArtifact} from '../host-common/sqlite-transaction.mjs';
import {captureOriginalLocalExecutionOwner}
  from '../store-local/prepared-publication-store-ownership.mjs';
import {localSqliteFormat} from '../store-local/local-sqlite-format.generated.mjs';
import {mockAccountDirectory} from './ordinary-mock-account.mjs';

export type CanonicalRootRoster = Readonly<{
  kind?: never; accountDirectory: typeof mockAccountDirectory;
}> | Readonly<{
  kind: 'configured'; files: readonly string[]; accountDirectory?: never;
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

export function hasCanonicalHostDatabase(root: string): boolean {
  const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
  return lstatSync(join(root, stateDirectory, journalDatabaseFile), {throwIfNoEntry: false}) !== undefined;
}

export function rejectCanonicalHostState(root: string): void {
  if (hasCanonicalHostDatabase(root)) {
    throw Object.assign(new Error('UnknownHostRootFormat'), {code: 'UnknownHostRootFormat', root});
  }
}

export function admitFreshCanonicalHostRoot(root: string, stateDirectory: string | undefined,
    roster: CanonicalRootRoster | undefined, ownership: object, current: () => undefined) {
  const publication = join(root, 'publication');
  current();
  captureOriginalLocalExecutionOwner(ownership);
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
  requireEntries(root, required, optional);
  requireEntries(publication, [], [], true);
}
