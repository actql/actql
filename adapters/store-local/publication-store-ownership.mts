import {resolve} from 'node:path';
import {openNodeStoreOwnerLease} from '../host-common/sqlite-transaction.mjs';
import {lockPublicationStoreDirectory} from '../host-node/local-files-native.mjs';
import {retainStoreOpeningFailure} from './publication-store-io.mjs';

export function openStoreOwnerLease(root: string) {
  return openNodeStoreOwnerLease(resolve(root), lockPublicationStoreDirectory);
}

export async function acquireStoreOwnership(root: string, key?: Uint8Array) {
  try {
    const lease = openStoreOwnerLease(root);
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
