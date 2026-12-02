import {join} from 'node:path';
import {localSqliteProjectSourceFileNames, type LocalSqliteProjectSourceFiles}
  from '../store-local/local-sqlite-state-directory.mjs';
import {localSqlitePublicationFormat} from '../store-local/local-sqlite-format.generated.mjs';
import {checked} from '../host-common/runtime-result.mjs';
import {projectNodeLocalSettings} from './client-values-journal-adoption.mjs';

type SourceName = typeof localSqliteProjectSourceFileNames[number];
type SourceFile = ReturnType<LocalSqliteProjectSourceFiles['read']>;
type SourceRuntime = Readonly<{
  clientVisitNodeLocalStandardSource(root: string, observedAt: string, account: unknown, original: Uint8Array,
    principal: string, connection: string, visit: (name: string, body: Uint8Array) => boolean): unknown;
  clientSelectNodeLocalStoreAuthority(root: string, principal: string, original: Uint8Array): unknown;
}>;
function fail(): never {
  throw Object.assign(new Error('LocalAccountJournalOriginalChanged'), {code: 'LocalAccountJournalOriginalChanged'});
}
type Identity = ReturnType<LocalSqliteProjectSourceFiles['identity']>;
type Directory = Readonly<{path: string; identity: Identity}>;
const selected = localSqliteProjectSourceFileNames.filter(name => name !== 'account.json');
const {resultsDirectory} = localSqlitePublicationFormat.storeLocation;
const limit = (name: SourceName) =>
  name === 'run-policy-profile.json' || name === 'sdk-read.json' ? 8192 : 65536;

export function prepareOrdinaryValuesProjectSource(moon: unknown, root: string, observedAt: string,
  account: unknown, original: Uint8Array, principal: string, connection: string,
) {
  const runtime = moon as SourceRuntime;
  if (typeof runtime?.clientVisitNodeLocalStandardSource !== 'function' ||
      typeof runtime?.clientSelectNodeLocalStoreAuthority !== 'function') return fail();
  const bodies = new Map<SourceName, Buffer>();
  checked(runtime.clientVisitNodeLocalStandardSource(join(root, 'source'), observedAt, account, original, principal, connection,
    (name, body) => {
      const key = localSqliteProjectSourceFileNames.find(value => value === name);
      if (key === undefined || bodies.has(key) || !(body instanceof Uint8Array) ||
          body.length === 0 || body.length > limit(key)) return false;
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
      }}, original, principal, connection);
    },
  });
}

export function readOrdinaryValuesProjectSource(moon: unknown, installationRoot: string,
  files: LocalSqliteProjectSourceFiles, accountOriginal: Uint8Array, principal: string, connection: string) {
  const source: Directory = Object.freeze({path: join(installationRoot, 'source'), identity: files.identity()});
  const account = files.read('account.json', 65536);
  if (!account.body.equals(accountOriginal)) return fail();
  const results: Directory = Object.freeze({path: join(installationRoot, resultsDirectory),
    identity: files.resultsIdentity()});
  const settings = selected.map(name => ({name, ...files.read(name, limit(name))}));
  const store: SourceFile | undefined = settings.find(file => file.name === 'store.json');
  const runtime = moon as SourceRuntime;
  if (store === undefined || typeof runtime?.clientSelectNodeLocalStoreAuthority !== 'function') return fail();
  const authorityCid = checked(runtime.clientSelectNodeLocalStoreAuthority(source.path, principal, store.body));
  if (typeof authorityCid !== 'string') return fail();
  const requireSetting = (name: SourceName) => settings.find(file => file.name === name)?.body ?? fail();
  const policyFiles = Object.freeze({principal, connection, bytes: Object.freeze([
    account.body, requireSetting('retention.json'), requireSetting('retention-policy.json'), store.body,
    requireSetting('result-policy.json'), requireSetting('run-policy-profile.json'), requireSetting('sdk-read.json'),
  ])});
  const storage = projectNodeLocalSettings(moon, settings, results);
  return Object.freeze({source, account, results, store, ...storage, authorityCid, policyFiles});
}
