import {join} from 'node:path';
import {lstatSync} from 'node:fs';
import {localSqliteProjectSourceFileNames, type LocalSqliteProjectSourceFiles}
  from '../store-local/local-sqlite-state-directory.mjs';
import {localSqlitePublicationFormat} from '../store-local/local-sqlite-format.generated.mjs';
import {checked} from '../host-common/runtime-result.mjs';
import {runtimeUnboxedReferenceOption} from '../host-common/compiler-binding.generated.mjs';
import {projectNodeLocalSettings} from './client-values-journal-adoption.mjs';
import {MAX_CONFIGURATION_BYTES} from './local-account-config.mjs';
import type {NodeValuesAccountSubject, NodeValuesPolicyFiles} from './client-values-journal-adoption.mjs';

type SourceName = typeof localSqliteProjectSourceFileNames[number];
type SourceFile = ReturnType<LocalSqliteProjectSourceFiles['read']>;
type SourceRuntime = Readonly<{
  clientVisitNodeLocalSource(root: string, observedAt: string, account: unknown, original: Uint8Array,
    subject: NodeValuesAccountSubject['original'], standardConnection: string | undefined,
    visit: (name: string, body: Uint8Array) => boolean): unknown;
  clientSelectNodeLocalStoreAuthority(root: string, principal: string, original: Uint8Array): unknown;
}>;
function fail(): never {
  throw Object.assign(new Error('LocalAccountJournalOriginalChanged'), {code: 'LocalAccountJournalOriginalChanged'});
}
type Identity = ReturnType<LocalSqliteProjectSourceFiles['identity']>;
type Directory = Readonly<{path: string; identity: Identity}>;
const selected = localSqliteProjectSourceFileNames.filter(name => name !== 'account.json');
const {resultsDirectory} = localSqlitePublicationFormat.storeLocation;
export function prepareOrdinaryValuesProjectSource(moon: unknown, root: string, observedAt: string,
  account: unknown, original: Uint8Array, subject: NodeValuesAccountSubject, standardConnection?: string,
) {
  const runtime = moon as SourceRuntime;
  if (typeof runtime?.clientVisitNodeLocalSource !== 'function') return fail();
  const bodies = new Map<SourceName, Buffer>();
  const current = runtimeUnboxedReferenceOption(checked(runtime.clientVisitNodeLocalSource(join(root, 'source'),
    observedAt, account, original, subject.original, standardConnection,
    (name, body) => {
      const key = localSqliteProjectSourceFileNames.find(value => value === name);
      if (key === undefined || bodies.has(key) || !(body instanceof Uint8Array) ||
          body.length === 0 || body.length > subject.fileByteLimit(key)) return false;
      bodies.set(key, Buffer.from(body));
      return true;
    })));
  if (bodies.size !== localSqliteProjectSourceFileNames.length ||
      bodies.get('account.json')?.equals(original) !== true) return fail();
  return Object.freeze({
    write(files: LocalSqliteProjectSourceFiles & Readonly<{
      create(name: SourceName, body: Uint8Array): SourceFile;
      createCurrentAccount(body: Uint8Array): SourceFile;
    }>) {
      const published = new Map<SourceName, SourceFile>();
      for (const file of localSqliteProjectSourceFileNames) {
        const expected = bodies.get(file);
        if (expected === undefined) return fail();
        const observed = files.create(file, expected);
        if (!observed.body.equals(expected)) return fail();
        published.set(file, observed);
      }
      const installed = readOrdinaryValuesProjectSource(moon, root, {...files, read(name) {
        return published.get(name) ?? fail();
      }}, subject, false, original);
      if (current !== undefined) {
        if (!(current instanceof Uint8Array)) return fail();
        const copy = files.createCurrentAccount(current);
        if (!copy.body.equals(installed.account.body) || (copy.identity.device === installed.account.identity.device &&
            copy.identity.inode === installed.account.identity.inode)) return fail();
      }
      return installed;
    },
  });
}

export function readOrdinaryValuesProjectSource(moon: unknown, installationRoot: string,
  files: LocalSqliteProjectSourceFiles, subject: NodeValuesAccountSubject, retained: boolean,
  accountOriginal?: Uint8Array, reserveAccount?: (size: number) => void) {
  const source: Directory = Object.freeze({path: join(installationRoot, 'source'), identity: files.identity()});
  const watch = (name: SourceName) => {
    const path = join(source.path, name);
    const original = lstatSync(path, {bigint: true, throwIfNoEntry: false});
    const reserve = name === 'account.json' ? reserveAccount : undefined;
    const limit = name === 'account.json' && reserve === undefined
      ? Math.min(subject.fileByteLimit(name), MAX_CONFIGURATION_BYTES) : subject.fileByteLimit(name);
    const file = files.read(name, limit, reserve);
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
  const settings = selected.map(name => ({name, ...(name === 'store.json' ? store : files.read(name, subject.fileByteLimit(name)))}));
  const requireSetting = (name: SourceName) => settings.find(file => file.name === name)?.body ?? fail();
  const policyFiles: NodeValuesPolicyFiles = Object.freeze({subject, bytes: Object.freeze([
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
