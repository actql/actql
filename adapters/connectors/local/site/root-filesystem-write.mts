import {clientCleanupNodeRootFile, clientPublishNodeRootFile, clientWriteNodeRootFile,
  clientStageNodePayloadFile, clientStopNodePayloadFile, clientSealNodePayloadFile} from '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';

type Borrow = (chunk: Buffer, write: (loan: unknown) => void) => unknown;

export function writeRootFileBytes(bytes: Buffer, quantum: number,
  beforeWrite: (length: number) => void, borrow: Borrow) {
  return clientWriteNodeRootFile(bytes, quantum, beforeWrite, (offset, length, write) => {
    borrow(Buffer.prototype.subarray.call(bytes, offset, offset + length), loan => write(loan as Parameters<typeof write>[0]));
  });
}

type Cleanup = (run: (loan: unknown) => number) => unknown;

export function closeRootFile(cleanup: Cleanup, close: () => unknown) {
  const error = cleanup(loan => clientCleanupNodeRootFile(loan as Parameters<typeof clientCleanupNodeRootFile>[0]));
  return error === 0 ? close() : Object.freeze({outcome: 'pending', errno: error});
}

export function publishRootFile(overwrite: boolean, borrow: (run: (loan: unknown) => void) => unknown) {
  return borrow(loan => clientPublishNodeRootFile(loan as Parameters<typeof clientPublishNodeRootFile>[0], overwrite));
}

type PayloadLoan = Parameters<typeof clientStageNodePayloadFile>[0];
type PayloadBorrow = (run: (loan: unknown) => string) => unknown;

function runPayloadFile(operation: (loan: PayloadLoan) => string, borrow: PayloadBorrow) {
  const code = borrow(loan => operation(loan as PayloadLoan));
  if (code !== '') throw Object.assign(new Error(String(code)), {code});
}

export const stageRootPayloadFile = (borrow: PayloadBorrow) => runPayloadFile(clientStageNodePayloadFile, borrow);
export const stopRootPayloadFile = (borrow: PayloadBorrow) => runPayloadFile(clientStopNodePayloadFile, borrow);
export const sealRootPayloadFile = (borrow: PayloadBorrow) => runPayloadFile(clientSealNodePayloadFile, borrow);
