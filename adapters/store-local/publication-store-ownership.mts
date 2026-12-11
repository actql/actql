import {openNodeStoreOwnerLease} from '../host-common/sqlite-transaction.mjs';
import {retainStoreOpeningFailure} from './publication-store-io.mjs';

export async function acquireStoreOwnership(root: string, key?: Uint8Array) {
  try {
    const lease = openNodeStoreOwnerLease(root);
    return Object.freeze({
      assertCurrent() {lease.current();},
      async release() {return lease.close();},
      executionReceipt: lease.current,
      priorExecutionStopped(receipt: Readonly<{identity: string; token: string}>) {
        return lease.priorStopped(receipt.identity, receipt.token);
      },
    });
  } catch (cause) {
    throw await retainStoreOpeningFailure(cause, undefined, key);
  }
}
