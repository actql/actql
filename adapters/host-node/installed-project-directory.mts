import {localProjectFilesystem} from './local-files-native.mjs';
import {prepareLocalFileWrite} from '../connectors/local/site/root-file-writer.mjs';
import {openLocalFileRoot, physicalReadChild} from '../connectors/local/site/root-filesystem.mjs';
import type {RootFileReaderRuntime} from '../connectors/local/site/root-filesystem.mjs';
import type {RootFileWriterRuntime} from '../connectors/local/site/root-filesystem-write.mjs';

type ListingItem = (path: string, version: string, size: bigint, seconds: bigint,
  nanos: number) => boolean;
type ListingLimits = Readonly<{
  depth: number; path_bytes: number; entries: number; files: number;
  select_file: NonNullable<Parameters<RootFileReaderRuntime['clientWalkNodeProjectDirectory']>[1]['select_file']>;
  file_bytes: number; read_bytes: number; examined_bytes: number; duration_ms: number;
}>;
type OpenDirectory = (path: string, contentVersion: boolean, current: () => boolean,
  limits: ListingLimits) => Readonly<{
  list(checkProject: () => boolean, accept: ListingItem): Promise<boolean>;
  close(): Promise<boolean>;
}>;
export type InstalledProjectDirectoryAbi = Readonly<{
  clientInstallLocalProjectFiles(original: unknown, open: OpenDirectory): boolean;
}>;

const runtime = new URL('../../_build/js/release/build/platform_node/local_filesystem/local_filesystem.js', import.meta.url);
const closed = (status: unknown) => status !== null && typeof status === 'object' &&
  Object.getOwnPropertyDescriptor(status, 'pending')?.value === false;
function fail(code: string): never {
  throw Object.assign(new Error(code), {code});
}

type FileWriteLayout = Readonly<{
  nativeOriginalBytes: number;
  maxRootBytes: number;
  maxNameBytes: number;
  maxDepth: number;
  writeQuantumBytes: number;
}>;

export function installedProjectFileWritePort(moon: RootFileWriterRuntime) {
  let native: Readonly<{localFileWriteConstructionProfile?(): FileWriteLayout}>;
  try {
    native = localProjectFilesystem() as typeof native;
  } catch (cause) {
    if ((cause as {code?: string} | null)?.code === 'LocalFilesNativeUnavailable') return undefined;
    throw cause;
  }
  const layout = native.localFileWriteConstructionProfile?.();
  if (layout === undefined) return undefined;
  return Object.freeze({
    layout,
    prepare(rootPath: string, path: string, temporaryName: string, maxBytes: bigint,
      overwrite: boolean, device: bigint, inode: bigint, current: () => boolean) {
      const child = prepareLocalFileWrite({moon, native, rootPath, path, temporaryName,
        maxBytes: Number(maxBytes), overwrite, writeQuantumBytes: layout.writeQuantumBytes,
        rootMatches: (observedDevice, observedInode) => observedDevice === device && observedInode === inode,
        assertCurrent() {
          if (!current()) fail('LocalFileOriginalChanged');
        }});
      return Object.freeze({
        start: child.start,
        write(bytes: Uint8Array) {
          child.write(Buffer.from(bytes.buffer, bytes.byteOffset, bytes.byteLength));
        },
        readStaging: child.readStaging,
        publish: child.publish,
        close: child.close,
      });
    },
  });
}

export function installProjectDirectory(abi: InstalledProjectDirectoryAbi, original: unknown) {
  if (!abi.clientInstallLocalProjectFiles(original, (path, contentVersion, current, limits) => {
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
            maxDurationMs: limits.duration_ms, selectFile: limits.select_file,
            beforeEnumeration() {
              if (!checkProject()) fail('LocalProjectBindingUnavailable');
            },
            onFile({path, metadata, version}) {
              if (!accept(path, version, metadata.size, metadata.modifiedSeconds,
                Number(metadata.modifiedNanos))) fail('LocalFileListingRefused');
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
