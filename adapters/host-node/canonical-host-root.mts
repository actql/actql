import {lstatSync, opendirSync, type Dirent} from 'node:fs';
import {basename, dirname, join, resolve} from 'node:path';
import {assertNodeStoreOwnerFormat, isNodeStoreOwnerArtifact} from '../host-common/sqlite-transaction.mjs';
import {captureOriginalLocalExecutionOwner}
  from '../store-local/prepared-publication-store-ownership.mjs';
import {localSqliteFormat} from '../store-local/local-sqlite-format.generated.mjs';
import {mockAccountDirectory} from './ordinary-mock-account.mjs';

export type CanonicalRootRoster = Readonly<{
  kind?: never; accountDirectory: typeof mockAccountDirectory;
}> | Readonly<{
  kind: 'configured'; files: readonly string[]; accountDirectory?: never;
}>;
type ReadEntry = () => Dirent | null;
type RootAdmission = Readonly<{
  clientAdmitFreshCanonicalNodeRoot(read: ReadEntry, stateDirectory: string, requireState: boolean,
    requirePublication: boolean, mockAccount: string, hasMockAccount: boolean, configurationNames: readonly string[]): boolean;
  clientAdmitFreshCanonicalNodePublication(read: ReadEntry, ownerArtifact: (name: string) => boolean): boolean;
}>;
const runtimeUrl = new URL('../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js',
  import.meta.url);
export function loadCanonicalRootAdmission(): Promise<RootAdmission> {
  return import(runtimeUrl.href);
}

export function noAccountOriginal(): never {
  throw Object.assign(new Error('LocalAccountJournalOriginalUnavailable'), {code: 'LocalAccountJournalOriginalUnavailable'});
}

function readEntries(path: string, use: (read: ReadEntry) => boolean) {
  const directory = opendirSync(path, {bufferSize: 1});
  try {return use(() => directory.readSync());}
  finally {directory.closeSync();}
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

function requireFreshCanonicalHostEntries(root: string, stateDirectory: string, hasState: boolean,
    roster: CanonicalRootRoster | undefined, admission: RootAdmission, publication: string | undefined,
    requirePublication: boolean) {
  const configuredNames = roster?.kind === 'configured' ? roster.files
    .filter(path => dirname(resolve(path)) === root).map(path => basename(path)) : [];
  if (!readEntries(root, read => admission.clientAdmitFreshCanonicalNodeRoot(read, stateDirectory, hasState,
    requirePublication, mockAccountDirectory, roster?.accountDirectory === mockAccountDirectory, configuredNames))) {
    noAccountOriginal();
  }
  if (publication !== undefined &&
      !readEntries(publication, read => admission.clientAdmitFreshCanonicalNodePublication(read, isNodeStoreOwnerArtifact))) {
    noAccountOriginal();
  }
}

export function inspectFreshCanonicalHostRoot(root: string, stateDirectory: string, hasState: boolean,
    roster: CanonicalRootRoster | undefined, admission: RootAdmission) {
  if (lstatSync(root, {throwIfNoEntry: false}) === undefined) return;
  const path = join(root, 'publication');
  const publication = lstatSync(path, {throwIfNoEntry: false});
  // The existing Store open reports a non-directory publication path before acquiring ownership.
  if (publication !== undefined) {
    if (!publication.isDirectory()) return;
    assertNodeStoreOwnerFormat(path);
  }
  requireFreshCanonicalHostEntries(root, stateDirectory, hasState, roster, admission, publication === undefined ? undefined : path, false);
}

export function admitFreshCanonicalHostRoot(root: string, stateDirectory: string, hasState: boolean,
    roster: CanonicalRootRoster | undefined, ownership: object, admission: RootAdmission, current: () => undefined) {
  current();
  captureOriginalLocalExecutionOwner(ownership);
  requireFreshCanonicalHostEntries(root, stateDirectory, hasState, roster, admission, join(root, 'publication'), true);
}
