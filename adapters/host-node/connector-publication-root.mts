import {homedir} from 'node:os';
import {readFile} from 'node:fs/promises';
import {join, resolve} from 'node:path';
import {nodeStartupStateRoot} from '../../packages/client-wire/index.mjs';
import {closePreparedLocalPublicationStoreOwnership, prepareCanonicalLocalPublicationOwnership,
  assertOriginalPreparedLocalPublicationStoreOwnership} from '../store-local/prepared-publication-store-ownership.mjs';
import {noAccountOriginal, prepareCanonicalRoot} from './canonical-host-root.mjs';
import {rejectLegacyHostControlRoot} from './host-root-format.mjs';
import {originalInitialControlClose, retainInstalledHostInitializationFailure, retainInstalledRuntimeOpening,
  type InstalledRuntimeOpening} from './installed-host-cleanup.mjs';
import {instantiateInstalledNodeHost} from './installed-host-component.mjs';
import {openLocalAdvisoryLock} from './local-files-native.mjs';
import recipeModule from './host-journal-service-recipe.cjs';

export const installedHostRuntimeUrl = new URL('../../_build/js/release/build/' +
  'connectors_builtin_node/connectors_builtin_node.js', import.meta.url);

export function loadInstalledHostRuntime() {
  return import(installedHostRuntimeUrl.href);
}

export function localStateRoot() {
  const supplied = process.env.ACTQL_LOCAL_STATE_DIR;
  const root = nodeStartupStateRoot(supplied !== undefined, supplied ?? '',
    path => resolve(path), relative => resolve(join(homedir(), relative)));
  if (root === null) throw new TypeError('InvalidLocalStateDirectory');
  return root;
}

type Reply = Readonly<{$tag: 1; _0: unknown}> | Readonly<{$tag: 0; _0: unknown}>;
type PublicationHost = Readonly<{
  clientOpenRetainedConnectorPublication(artifact: string, directory: string, principal: string,
    filesystem: unknown, crypto: unknown, journal: unknown): InstalledRuntimeOpening<unknown>;
  clientCheckRetainedConnectorPublication(original: unknown): Reply;
  clientCloseInstalledLocalRuntime(original: unknown): Promise<Reply>;
}>;
type PublicationIo = Readonly<{
  nodeLocalFilesystem(openLinuxAdvisoryDescriptor: typeof openLocalAdvisoryLock): unknown;
  nodeLocalCrypto(): unknown;
  openNodeLocalJournal: unknown;
}>;

function refusal(code: string, cause?: unknown) {
  return Object.assign(new Error(code, {cause}), {code});
}

async function openRetainedPublication(root: string, principal: string) {
  const [{host}, io, artifact] = await Promise.all([
    instantiateInstalledNodeHost<PublicationHost>(),
    import(new URL('../../_build/js/release/build/platform_node/local_filesystem/local_filesystem.js',
      import.meta.url).href) as Promise<PublicationIo>,
    readFile(new URL('../../_build/local-runtime/artifact.json', import.meta.url), 'utf8'),
  ]);
  const opened = host.clientOpenRetainedConnectorPublication(artifact, root, principal,
    io.nodeLocalFilesystem(openLocalAdvisoryLock), io.nodeLocalCrypto(), io.openNodeLocalJournal);
  const {original, close} = await retainInstalledRuntimeOpening(opened,
    owner => host.clientCloseInstalledLocalRuntime(owner), refusal);
  return {close, assertCurrent() {
    const current = host.clientCheckRetainedConnectorPublication(original);
    if (current.$tag === 0) throw refusal('LocalAccountJournalOriginalChanged', current._0);
  }};
}

export async function prepareConnectorPublicationRoot(root: string, profilePath: unknown) {
  return withConnectorPublicationRoot(root, profilePath, undefined, loadInstalledHostRuntime);
}

export async function withConnectorPublicationRoot<T>(root: string, profilePath: unknown,
  retainedPrincipal: string | undefined, publish: () => Promise<T>) {
  const directory = join(root, 'publication');
  const {ownershipBounds} = recipeModule.declareHostJournalServiceRecipe({ordinary: true});
  let ownership: object | undefined, retained: Awaited<ReturnType<typeof openRetainedPublication>> | undefined;
  const original = {async close() {
    if (retained !== undefined) {
      await retained.close();
      retained = undefined;
    }
    if (ownership === undefined) return {pending: false};
    const returned = await closePreparedLocalPublicationStoreOwnership(ownership);
    if (!returned.pending) ownership = undefined;
    return returned;
  }};
  const close = originalInitialControlClose(original);
  const assertStoreCurrent = () => assertOriginalPreparedLocalPublicationStoreOwnership(ownership, directory);
  try {
    const files = typeof profilePath === 'string' ? [profilePath] : [];
    const selected = await prepareCanonicalRoot(root, retainedPrincipal === undefined ? {kind: 'configured', files} : undefined,
      async () => ownership = await prepareCanonicalLocalPublicationOwnership(directory, ownershipBounds, undefined),
      () => undefined, rejectLegacyHostControlRoot);
    if (retainedPrincipal === undefined) {
      if (selected.kind !== 'fresh') throw refusal('UnknownHostRootFormat');
      assertStoreCurrent();
      await close();
      return await publish();
    }
    if (selected.kind !== 'retained') noAccountOriginal();
    retained = await openRetainedPublication(root, retainedPrincipal);
    const result = await publish();
    assertStoreCurrent();
    retained.assertCurrent();
    await close();
    return result;
  } catch (cause) {
    throw await retainInstalledHostInitializationFailure(cause, {journal: original, closeJournal: close});
  }
}
