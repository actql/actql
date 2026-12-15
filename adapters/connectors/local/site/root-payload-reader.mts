import {openLocalFileRoot, physicalReadChild, type RootFileReaderRuntime} from './root-filesystem.mjs';

type Identity = Readonly<{device: bigint; inode: bigint}>;
type File = Identity & Readonly<{name: string; bytes: bigint; sha256: string}>;
type Limits = Readonly<{
  maxFileBytes: number; maxReadBytes: number; windowBytes: number; currentWindow?: () => number;
}>;

function fail(code = 'LocalPublicationPayloadChanged'): never {
  throw Object.assign(new Error(code), {code});
}

// The existing operation retains this child before opening and until its
// native close acknowledges retirement.
export function prepareLocalPayloadReader(moon: RootFileReaderRuntime, native: unknown, path: string, managed: Identity,
  assertCurrent: () => undefined) {
  let opened: ReturnType<typeof openLocalFileRoot> | undefined;
  const child = physicalReadChild({moon, namespace: native, path, assertCurrent}, fail,
    value => (value as {pending?: unknown} | null)?.pending === false,
    options => {
      opened = openLocalFileRoot(options);
      return opened;
    });
  // openLocalFileRoot already checks the same owner on every reader check.
  const readerCurrent = () => undefined;
  return Object.freeze({
    withReclamation(action: Parameters<ReturnType<ReturnType<typeof openLocalFileRoot>['openReader']>['withPayloadReclamation']>[0]) {
      const reader = child.start({assertCurrent: readerCurrent,
        limits: {maxEntries: 1, maxDepth: 1, maxPathBytes: 256, maxFiles: 1, maxFileBytes: 0, maxReadBytes: 0}});
      if (opened?.metadata.dev !== managed.device || opened.metadata.ino !== managed.inode) return fail();
      reader.withPayloadReclamation(action);
    },
    observeGeneration(original: Parameters<ReturnType<ReturnType<typeof openLocalFileRoot>['openReader']>['observePayloadGeneration']>[0],
      maxFileBytes: number, signal?: AbortSignal) {
      const reader = child.start({assertCurrent: readerCurrent, signal,
        limits: {maxEntries: 1, maxDepth: 1, maxPathBytes: 256, maxFiles: 1, maxFileBytes, maxReadBytes: maxFileBytes}});
      if (opened?.metadata.dev !== managed.device || opened.metadata.ino !== managed.inode) return fail();
      return reader.observePayloadGeneration(original);
    },
    start(original: File, {maxFileBytes, maxReadBytes, windowBytes, currentWindow}: Limits,
      accept: ((chunk: Buffer) => unknown) | undefined, signal?: AbortSignal) {
      if (original.name.includes('/') || !Number.isSafeInteger(windowBytes) ||
          windowBytes < 1 || windowBytes > 65536) return fail();
      const reader = child.start({
        assertCurrent: readerCurrent, signal,
        limits: {maxEntries: 1, maxDepth: 1, maxPathBytes: 256, maxFiles: 1, maxFileBytes, maxReadBytes},
      });
      if (opened?.metadata.dev !== managed.device || opened.metadata.ino !== managed.inode) return fail();
      return reader.observeContent(original.name,
        {device: original.device, inode: original.inode, size: original.bytes, digest: 'sha256:' + original.sha256},
        accept === undefined ? undefined : {windowBytes, currentWindow, accept});
    },
    close: child.close, status: child.status,
  });
}
