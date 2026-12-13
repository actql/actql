import {clientCloseNodeRootFile, clientPublishNodeRootFile, clientWriteNodeRootFile,
  clientStageNodePayloadFile, clientStopNodePayloadFile, clientSealNodePayloadFile,
  clientRunNodePayloadFileOperation} from '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';

type Borrow = (chunk: Buffer, write: (loan: unknown) => void) => unknown;

export function writeRootFileBytes(bytes: Buffer, quantum: number,
  beforeWrite: (length: number) => void, borrow: Borrow) {
  return clientWriteNodeRootFile(bytes, quantum, length => {
    beforeWrite(length);
    return undefined;
  }, (offset, length, write) => {
    borrow(Buffer.prototype.subarray.call(bytes, offset, offset + length),
      loan => write(loan as Parameters<typeof write>[0]));
    return undefined;
  });
}

type Cleanup = (run: (loan: unknown) => number) => unknown;

export function closeRootFile(cleanup: Cleanup, close: () => unknown) {
  return clientCloseNodeRootFile(run => cleanup(loan => run(loan as Parameters<typeof run>[0])) as number,
    close as Parameters<typeof clientCloseNodeRootFile>[1]);
}

export function publishRootFile(overwrite: boolean, borrow: (run: (loan: unknown) => void) => unknown) {
  return borrow(loan => clientPublishNodeRootFile(loan as Parameters<typeof clientPublishNodeRootFile>[0], overwrite));
}

type PayloadLoan = Parameters<typeof clientStageNodePayloadFile>[0];
type PayloadBorrow = (run: (loan: unknown) => string) => unknown;

function runPayloadFile(operation: (loan: PayloadLoan) => string, borrow: PayloadBorrow) {
  return clientRunNodePayloadFileOperation(operation, run => borrow(loan => run(loan as PayloadLoan)) as string);
}

export const stageRootPayloadFile = (borrow: PayloadBorrow) => runPayloadFile(clientStageNodePayloadFile, borrow);
export const stopRootPayloadFile = (borrow: PayloadBorrow) => runPayloadFile(clientStopNodePayloadFile, borrow);
export const sealRootPayloadFile = (borrow: PayloadBorrow) => runPayloadFile(clientSealNodePayloadFile, borrow);
