import {join} from 'node:path';
import {lstatSync} from 'node:fs';
import {localSqliteProjectSourceFileNames, type LocalSqliteProjectSourceFiles}
  from '../store-local/local-sqlite-state-directory.mjs';
import {localSqlitePublicationFormat} from '../store-local/local-sqlite-format.generated.mjs';
import {checked} from '../host-common/runtime-result.mjs';
import {projectNodeLocalSettings} from './client-values-journal-adoption.mjs';
import type {NodeValuesAccountSubject} from './client-values-journal-adoption.mjs';
import {MAX_CONFIGURATION_BYTES} from './local-account-config.mjs';

type SourceName = typeof localSqliteProjectSourceFileNames[number];
type SourceFile = ReturnType<LocalSqliteProjectSourceFiles['read']>;
type VisitSource = (root: string, observedAt: string, account: unknown, original: Uint8Array,
  principal: string, connection: string, visit: (name: string, body: Uint8Array) => boolean) => unknown;
export type NodeValuesBootstrapSubject = NodeValuesAccountSubject & Readonly<{connection: string}>;
type SourceRuntime = Readonly<{
  clientVisitNodeLocalStandardSource: VisitSource;
  clientVisitNodeLocalConfiguredSource: VisitSource;
  clientSelectNodeLocalStoreAuthority(root: string, principal: string, original: Uint8Array): unknown;
}>;
function fail(): never {
  throw Object.assign(new Error('LocalAccountJournalOriginalChanged'), {code: 'LocalAccountJournalOriginalChanged'});
}
type Identity = ReturnType<LocalSqliteProjectSourceFiles['identity']>;
type Directory = Readonly<{path: string; identity: Identity}>;
const selected = localSqliteProjectSourceFileNames.filter(name => name !== 'account.json');
const {resultsDirectory} = localSqlitePublicationFormat.storeLocation;
function limit(name: SourceName, subject: NodeValuesAccountSubject) {
  if (name === 'account.json' && subject.profile === 'configured') return MAX_CONFIGURATION_BYTES;
  return name === 'run-policy-profile.json' || name === 'sdk-read.json' ? 8192 : 65536;
}

export function prepareOrdinaryValuesProjectSource(moon: unknown, root: string, observedAt: string,
  account: unknown, original: Uint8Array, subject: NodeValuesBootstrapSubject,
) {
  const runtime = moon as SourceRuntime;
  const visit = subject.profile === 'configured'
    ? runtime?.clientVisitNodeLocalConfiguredSource : runtime?.clientVisitNodeLocalStandardSource;
  if (typeof visit !== 'function' ||
      typeof runtime?.clientSelectNodeLocalStoreAuthority !== 'function') return fail();
  const bodies = new Map<SourceName, Buffer>();
  checked(visit.call(runtime, join(root, 'source'), observedAt, account, original, subject.principal, subject.connection,
    (name, body) => {
      const key = localSqliteProjectSourceFileNames.find(value => value === name);
      if (key === undefined || bodies.has(key) || !(body instanceof Uint8Array) ||
          body.length === 0 || body.length > limit(key, subject)) return false;
      bodies.set(key, Buffer.from(body));
      return true;
    }));
  if (bodies.size !== localSqliteProjectSourceFileNames.length ||
      bodies.get('account.json')?.equals(original) !== true) return fail();
  return Object.freeze({
    write(files: LocalSqliteProjectSourceFiles & Readonly<{create(name: SourceName, body: Uint8Array): SourceFile}>) {
      const published = new Map<SourceName, SourceFile>();
      for (const file of localSqliteProjectSourceFileNames) {
        const expected = bodies.get(file);
        if (expected === undefined) return fail();
        const observed = files.create(file, expected);
        if (!observed.body.equals(expected)) return fail();
        published.set(file, observed);
      }
      return readOrdinaryValuesProjectSource(moon, root, {...files, read(name) {
        return published.get(name) ?? fail();
      }}, subject, false, original);
    },
  });
}

export function readOrdinaryValuesProjectSource(moon: unknown, installationRoot: string,
  files: LocalSqliteProjectSourceFiles, subject: NodeValuesAccountSubject, retained: boolean,
  accountOriginal?: Uint8Array) {
  const source: Directory = Object.freeze({path: join(installationRoot, 'source'), identity: files.identity()});
  const watch = (name: SourceName) => {
    const path = join(source.path, name);
    const original = lstatSync(path, {bigint: true, throwIfNoEntry: false});
    const file = files.read(name, limit(name, subject));
    if (original?.isFile() !== true || original.dev !== file.identity.device ||
        original.ino !== file.identity.inode || original.size !== file.identity.size) return fail();
    const assertCurrent = () => {
      const observed = lstatSync(path, {bigint: true, throwIfNoEntry: false});
      if (observed?.isFile() !== true || observed.dev !== original.dev || observed.ino !== original.ino ||
          observed.size !== original.size || observed.ctimeNs !== original.ctimeNs ||
          observed.mtimeNs !== original.mtimeNs) return fail();
    };
    assertCurrent();
    return {file, assertCurrent};
  };
  const watchedAccount = watch('account.json');
  const account = watchedAccount.file;
  if (accountOriginal !== undefined && !account.body.equals(accountOriginal)) return fail();
  const results: Directory = Object.freeze({path: join(installationRoot, resultsDirectory),
    identity: files.resultsIdentity()});
  const watchedStore = watch('store.json');
  const store = watchedStore.file;
  const settings = selected.map(name => ({name, ...(name === 'store.json' ? store : files.read(name, limit(name, subject)))}));
  const requireSetting = (name: SourceName) => settings.find(file => file.name === name)?.body ?? fail();
  const policyFiles = Object.freeze({...subject, bytes: Object.freeze([
    account.body, requireSetting('retention.json'), requireSetting('retention-policy.json'), store.body,
    requireSetting('result-policy.json'), requireSetting('run-policy-profile.json'), requireSetting('sdk-read.json'),
  ])});
  const storage = projectNodeLocalSettings(moon, settings, results, retained);
  const assertStoreCurrent = () => {
    const observed = lstatSync(source.path, {bigint: true, throwIfNoEntry: false});
    if (observed?.isDirectory() !== true || observed.dev !== source.identity.device ||
        observed.ino !== source.identity.inode) return fail();
    watchedAccount.assertCurrent();
    watchedStore.assertCurrent();
  };
  return Object.freeze({source, account, results, store, ...storage, policyFiles, assertStoreCurrent});
}

export function selectOrdinaryValuesStoreAuthority(moon: unknown,
  project: Pick<ReturnType<typeof readOrdinaryValuesProjectSource>, 'source' | 'store'>, principal: string) {
  const runtime = moon as SourceRuntime;
  if (typeof runtime?.clientSelectNodeLocalStoreAuthority !== 'function') return fail();
  const authorityCid = checked(runtime.clientSelectNodeLocalStoreAuthority(project.source.path, principal, project.store.body));
  if (typeof authorityCid !== 'string') return fail();
  return authorityCid;
}
