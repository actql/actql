import {randomUUID} from 'node:crypto';
import {closeSync, constants, fstatSync, lstatSync, mkdirSync, openSync, readSync} from 'node:fs';
import {mkdir, open, readFile, rename, rm, type FileHandle} from 'node:fs/promises';
import {homedir, userInfo} from 'node:os';
import {dirname, isAbsolute, join, resolve} from 'node:path';
import {nodeStartupStateRoot} from '@actql/client-wire';
import {ClientError} from '@actql/sdk';
import {instantiateInstalledNodeHost} from './installed-host-component.mjs';
import {retainInstalledHostInitializationFailure, retainInstalledRuntimeOpening, type InstalledRuntimeOpening}
  from './installed-host-cleanup.mjs';
import type * as Transport from './installed-source-http-transport.mjs';
import {openLocalAdvisoryLock, readNodeLocalRuntime} from './local-files-native.mjs';
import {readBoundedConfigurationUtf8} from './source-profile-json.mjs';

type Reply<T> = Readonly<{$tag: 1; _0: T}> | Readonly<{$tag: 0; _0: unknown}>;
type SourceHttp = ReturnType<typeof Transport.bindInstalledSourceHttp>;
type OnStop = (stop: () => void) => () => void;
type CommitFile = () => Promise<void>;
type Originals = Readonly<{profile: Uint8Array; site: Uint8Array}>;
type PublicationHost = Readonly<{
  clientHasRetainedConnectorPublication(directory: string, exists: (path: string) => boolean): boolean;
  clientOpenRetainedConnectorPublication(artifact: string, directory: string, principal: string,
    filesystem: unknown, crypto: unknown, journal: unknown): InstalledRuntimeOpening<unknown>;
  clientCheckRetainedConnectorPublicationAccount(original: unknown, accountWire: Uint8Array): Reply<unknown>;
  clientCloseInstalledLocalRuntime(original: unknown): Promise<Reply<unknown>>;
  clientConnectorPublicationInputLimits(): Readonly<{profile: number; site: number}>;
  clientReadConnectorPublicationProfile(wire: Uint8Array, effect: boolean): Reply<unknown>;
  clientConnectorPublicationProfileSitePath(profile: unknown): string;
  clientConnectorPublicationProfileNeedsEnvironment(profile: unknown): boolean;
  clientPrepareConnectorProfilePublication(profile: unknown, wire: Uint8Array, principal: string,
    environment: Uint8Array): Reply<unknown>;
  clientPublishInstalledConnectorProfile(prepared: unknown, filesystem: unknown, crypto: unknown, runtime: string,
    prepare: SourceHttp['prepare'], resolve: SourceHttp['resolve'], hasSecretResolver: boolean,
    runCommand: typeof Transport.runInstalledSourceCredentialCommand, decode: typeof Transport.decodeInstalledSourceGzip,
    journal: (root: string, name: string, maxBodyBytes: bigint) => Reply<unknown>,
    ca: (path: string, maxBytes: number) => Promise<Uint8Array>,
    readCurrent: (account: string) => Originals | undefined, live: () => boolean, cancellation: () => unknown,
    onStop: OnStop, stageWrite: (path: string, bytes: Uint8Array) => Promise<CommitFile>, close: () => Promise<void>,
    retain: (cause: unknown, retryHttp: () => boolean) => Promise<unknown>): Promise<unknown>;
}>;
type LocalIo = Readonly<{
  nodeLocalFilesystem(openAdvisoryDescriptor: typeof openLocalAdvisoryLock): unknown;
  nodeLocalCrypto(): unknown;
  openNodeLocalJournal(path: string, fresh: boolean, maxBodyBytes: bigint): Reply<unknown>;
}>;
type ProfileOptions = Readonly<{directory?: string; signal?: AbortSignal; resolveSecret?: unknown}>;

function checked<T>(reply: Reply<T>): T {
  if (reply.$tag === 0) throw new ClientError(String(reply._0));
  return reply._0;
}

function localStateRoot() {
  const supplied = process.env.ACTQL_LOCAL_STATE_DIR;
  const root = nodeStartupStateRoot(supplied !== undefined, supplied ?? '',
    path => resolve(path), relative => resolve(join(homedir(), relative)));
  if (root === null) throw new ClientError('InvalidLocalStateDirectory');
  return root;
}

// Bounded observation of a file selected by the Host. A growing file supplies
// only one lookahead byte, which the Host observes as changed input.
function readOriginal(path: string, maximum: number, pending: Set<number>) {
  const descriptor = openSync(path, constants.O_RDONLY | constants.O_NOFOLLOW);
  pending.add(descriptor);
  try {
    const current = fstatSync(descriptor);
    if (!current.isFile() || current.size > maximum) return Buffer.alloc(0);
    const buffer = Buffer.alloc(maximum + 1);
    let used = 0;
    while (used < buffer.length) {
      const count = readSync(descriptor, buffer, used, buffer.length - used, used);
      if (count === 0) break;
      used += count;
    }
    return buffer.subarray(0, used);
  } finally {
    closeSync(descriptor);
    pending.delete(descriptor);
  }
}

function openPublicationJournal(io: LocalIo, root: string, name: string, maxBodyBytes: bigint,
  pending: Set<number>): Reply<unknown> {
  try {
    mkdirSync(root, {recursive: true, mode: 0o700});
    const parent = lstatSync(root);
    if (!parent.isDirectory() || parent.uid !== process.geteuid?.() || (parent.mode & 0o077) !== 0) {
      throw new ClientError('ConnectorPublicationJournalUnavailable');
    }
    const path = join(root, name);
    const file = lstatSync(path, {throwIfNoEntry: false});
    if (file !== undefined && (!file.isFile() || file.uid !== parent.uid || file.nlink !== 1)) {
      throw new ClientError('ConnectorPublicationJournalUnavailable');
    }
    if (file === undefined) {
      const descriptor = openSync(path,
        constants.O_CREAT | constants.O_EXCL | constants.O_NOFOLLOW | constants.O_WRONLY, 0o600);
      pending.add(descriptor);
      closeSync(descriptor);
      pending.delete(descriptor);
    }
    return io.openNodeLocalJournal(path, file === undefined || file.size === 0, maxBodyBytes);
  } catch (cause) {
    return {$tag: 0, _0: cause};
  }
}

export async function publishConnectorProfile(effect: boolean, profilePath: string | undefined,
  {directory, signal, resolveSecret}: ProfileOptions) {
  signal?.throwIfAborted();
  const root = directory === undefined ? localStateRoot() : resolve(directory);
  const principal = userInfo().username;
  const filesystemUrl = new URL('../../_build/js/release/build/platform_node/local_filesystem/local_filesystem.js',
    import.meta.url);
  const [{host, componentCid}, io, transport] = await Promise.all([
    instantiateInstalledNodeHost<PublicationHost>(), import(filesystemUrl.href) as Promise<LocalIo>,
    import('./installed-source-http-transport.mjs'),
  ]);
  if (componentCid === undefined) throw new ClientError('LocalRuntimeComponentObservationUnavailable');
  const filesystem = io.nodeLocalFilesystem(openLocalAdvisoryLock);
  const crypto = io.nodeLocalCrypto();
  const hasRetained = () => host.clientHasRetainedConnectorPublication(root,
    path => lstatSync(path, {throwIfNoEntry: false}) !== undefined);
  const retained = hasRetained() ? await retainInstalledRuntimeOpening(
    host.clientOpenRetainedConnectorPublication((await readNodeLocalRuntime()).artifact,
      root, principal, filesystem, crypto, io.openNodeLocalJournal),
    owner => host.clientCloseInstalledLocalRuntime(owner), (code, cause) => new ClientError(code, {cause}),
  ) : undefined;
  const sourceFiles = transport.createInstalledSourcePhysicalFiles();
  const {prepare, resolve: resolveCredential} = transport.bindInstalledSourceHttp(sourceFiles, resolveSecret);
  const pending = new Set<number>();
  let writer: FileHandle | undefined;
  let temporary: string | undefined;
  const close = async () => {
    for (const descriptor of pending) {
      closeSync(descriptor);
      pending.delete(descriptor);
    }
    if (writer !== undefined) {
      await writer.close();
      writer = undefined;
    }
    if (temporary !== undefined) {
      await rm(temporary, {force: true});
      temporary = undefined;
    }
    await sourceFiles.close();
  };
  try {
    if (profilePath === undefined || !isAbsolute(profilePath)) {
      throw new ClientError(effect ? 'InvalidInstalledEffectProfile' : 'InvalidInstalledSourceProfile');
    }
    const limits = host.clientConnectorPublicationInputLimits();
    const original = Buffer.from(await readBoundedConfigurationUtf8(profilePath, {maxBytes: limits.profile}));
    const profile = checked(host.clientReadConnectorPublicationProfile(original, effect));
    const sitePath = host.clientConnectorPublicationProfileSitePath(profile);
    const originalSite = Buffer.from(await readBoundedConfigurationUtf8(sitePath, {maxBytes: limits.site}));
    const environment = host.clientConnectorPublicationProfileNeedsEnvironment(profile)
      ? await readFile(new URL('../../spec/local-check-environment.json', import.meta.url))
      : new Uint8Array(0);
    const prepared = checked(host.clientPrepareConnectorProfilePublication(profile, originalSite, principal, environment));
    const observed = (account: string) => {
      try {
        if (retained === undefined) {
          if (hasRetained()) return undefined;
        } else if (host.clientCheckRetainedConnectorPublicationAccount(retained.original, Buffer.from(account)).$tag === 0) {
          return undefined;
        }
        return {profile: readOriginal(profilePath, original.length, pending),
          site: readOriginal(sitePath, originalSite.length, pending)};
      } catch {
        return undefined;
      }
    };
    const result = await host.clientPublishInstalledConnectorProfile(
    prepared, filesystem, crypto, componentCid,
    prepare, resolveCredential, typeof resolveSecret === 'function',
    transport.runInstalledSourceCredentialCommand, transport.decodeInstalledSourceGzip,
    (directory, name, maxBodyBytes) => openPublicationJournal(io, directory, name, maxBodyBytes, pending),
    async (path, maxBytes) => Buffer.from(await readBoundedConfigurationUtf8(path, {maxBytes})),
    observed, () => !signal?.aborted, () => signal?.reason,
    stop => {
      signal?.addEventListener('abort', stop, {once: true});
      if (signal?.aborted) stop();
      return () => signal?.removeEventListener('abort', stop);
    },
    async (destination, bytes) => {
      await mkdir(dirname(destination), {recursive: true});
      const path = `${destination}.${randomUUID()}`;
      writer = await open(path, 'wx', 0o600);
      temporary = path;
      await writer.writeFile(bytes);
      await writer.close();
      writer = undefined;
      return async () => {
        await rename(path, destination);
        temporary = undefined;
      };
    }, close,
    (cause, retryHttp) => retainInstalledHostInitializationFailure(cause, {sourceProfile: {async close() {
      if (!retryHttp()) throw new ClientError('ConnectorPublicationCleanupPending');
      await close();
    }}}),
    );
    await retained?.close();
    return result;
  } catch (cause) {
    if (retained === undefined) throw cause;
    throw await retainInstalledHostInitializationFailure(cause, {journal: retained});
  }
}
