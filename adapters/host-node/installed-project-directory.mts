import {localProjectFilesystem} from './local-files-native.mjs';
import {openLocalFileRoot, physicalReadChild} from '../connectors/local/site/root-filesystem.mjs';
import {defaultFileMediaType} from '../host-common/file-media-type.mjs';
import type {RootFileReaderRuntime} from '../connectors/local/site/root-filesystem.mjs';

type ListingItem = (path: string, version: string, size: bigint, seconds: bigint,
  nanos: number, mediaType: string) => boolean;
type ListingLimits = Readonly<{
  depth: number; path_bytes: number; entries: number; files: number;
  file_bytes: number; read_bytes: number; examined_bytes: number; duration_ms: number;
}>;
type OpenDirectory = (path: string, contentVersion: boolean, current: () => boolean,
  limits: ListingLimits) => Readonly<{
  list(checkProject: () => boolean, accept: ListingItem): Promise<boolean>;
  close(): Promise<boolean>;
}>;
export type InstalledProjectDirectoryAbi = Readonly<{
  clientInstallLocalProjectFiles(original: unknown, directory: string, open: OpenDirectory): boolean;
}>;

const runtime = new URL('../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', import.meta.url);
const closed = (status: unknown) => status !== null && typeof status === 'object' &&
  Object.getOwnPropertyDescriptor(status, 'pending')?.value === false;
function fail(code: string): never {
  throw Object.assign(new Error(code), {code});
}

export function installProjectDirectory(abi: InstalledProjectDirectoryAbi, original: unknown, directory: string) {
  if (!abi.clientInstallLocalProjectFiles(original, directory, (path, contentVersion, current, limits) => {
    let child: ReturnType<typeof physicalReadChild> | undefined;
    let entered = false;
    let stopping = false;
    const assertCurrent = () => {
      if (stopping || !current()) fail('LocalFileReadUnavailable');
      return undefined;
    };
    return Object.freeze({
      async list(checkProject: () => boolean, accept: ListingItem) {
        if (entered || stopping) return false;
        entered = true;
        try {
          const moon: RootFileReaderRuntime = await import(runtime.href);
          assertCurrent();
          child = physicalReadChild({moon, namespace: localProjectFilesystem(), path, assertCurrent},
            fail, closed, openLocalFileRoot);
          const reader = child.start({assertCurrent, limits: {
            maxDepth: limits.depth, maxPathBytes: limits.path_bytes,
            maxEntries: limits.entries, maxFiles: limits.files,
            maxFileBytes: limits.file_bytes, maxReadBytes: limits.read_bytes,
          }});
          await reader.list({contentVersion, maxExaminedBytes: limits.examined_bytes,
            maxDurationMs: limits.duration_ms,
            beforeEnumeration() {
              if (!checkProject()) fail('LocalProjectBindingUnavailable');
            },
            onFile({path, metadata, version}) {
              if (!accept(path, version, metadata.size, metadata.modifiedSeconds,
                Number(metadata.modifiedNanos), defaultFileMediaType(path))) fail('LocalFileListingRefused');
            }});
          assertCurrent();
          return true;
        } catch {
          return false;
        }
      },
      async close() {
        stopping = true;
        return child === undefined || closed(await child.close());
      },
    });
  })) fail('LocalProjectBindingUnavailable');
}
