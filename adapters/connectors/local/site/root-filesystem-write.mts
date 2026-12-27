type FilesystemExports = typeof import('../../../../_build/js/release/build/platform_node/local_filesystem/local_filesystem.js');

export type RootFileWriterRuntime = Pick<FilesystemExports,
  'clientIsProjectFileStoreStagingPath' | 'clientIsNodeStoreOwnerArtifact' | 'clientCloseNodeRootFile' |
  'clientPublishNodeRootFile' | 'clientWriteNodeRootFile'>;
export type RootPayloadWriterRuntime = RootFileWriterRuntime & Pick<FilesystemExports,
  'clientStageNodePayloadFile' | 'clientStopNodePayloadFile' | 'clientSealNodePayloadFile' |
  'clientRunNodePayloadFileOperation'>;

type Borrow = (chunk: Buffer, write: (loan: unknown) => void) => unknown;

export function writeRootFileBytes(moon: RootFileWriterRuntime, bytes: Buffer, quantum: number,
  beforeWrite: (length: number) => void, borrow: Borrow) {
  return moon.clientWriteNodeRootFile(bytes, quantum, length => {
    beforeWrite(length);
    return undefined;
  }, (offset, length, write) => {
    borrow(Buffer.prototype.subarray.call(bytes, offset, offset + length),
      loan => write(loan as Parameters<typeof write>[0]));
    return undefined;
  });
}

type Cleanup = (run: (loan: unknown) => number) => unknown;

export function closeRootFile(moon: RootFileWriterRuntime, cleanup: Cleanup, close: () => unknown) {
  return moon.clientCloseNodeRootFile(run => cleanup(loan => run(loan as Parameters<typeof run>[0])) as number,
    close as Parameters<RootFileWriterRuntime['clientCloseNodeRootFile']>[1]);
}

export function publishRootFile(moon: RootFileWriterRuntime, overwrite: boolean,
  borrow: (run: (loan: unknown) => void) => unknown, beforeRename = () => true) {
  return borrow(loan => moon.clientPublishNodeRootFile(
    loan as Parameters<RootFileWriterRuntime['clientPublishNodeRootFile']>[0], overwrite, beforeRename));
}

type PayloadLoan = Parameters<RootPayloadWriterRuntime['clientStageNodePayloadFile']>[0];
type PayloadBorrow = (run: (loan: unknown) => string) => unknown;

function runPayloadFile(moon: RootPayloadWriterRuntime, operation: (loan: PayloadLoan) => string, borrow: PayloadBorrow) {
  return moon.clientRunNodePayloadFileOperation(operation, run => borrow(loan => run(loan as PayloadLoan)) as string);
}

export const stageRootPayloadFile = (moon: RootPayloadWriterRuntime, borrow: PayloadBorrow) =>
  runPayloadFile(moon, moon.clientStageNodePayloadFile, borrow);
export const stopRootPayloadFile = (moon: RootPayloadWriterRuntime, borrow: PayloadBorrow) =>
  runPayloadFile(moon, moon.clientStopNodePayloadFile, borrow);
export const sealRootPayloadFile = (moon: RootPayloadWriterRuntime, borrow: PayloadBorrow) =>
  runPayloadFile(moon, moon.clientSealNodePayloadFile, borrow);
