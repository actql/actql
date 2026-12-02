import {fail} from './publication-store-io.mjs';
import {originalPreparedStoreOwnership} from './prepared-publication-store-ownership.mjs';

type Owner = ReturnType<typeof originalPreparedStoreOwnership>;
type Identity = Readonly<{device: bigint; inode: bigint}>;
type PublicationDatabase = Identity & Readonly<{authorityCid: string}>;
const originals = new WeakMap<object, (owner?: unknown) => PublicationDatabase>();

export function observeOriginalLocalPublisherDatabase(store: object, owner?: unknown): PublicationDatabase {
  const observe = originals.get(store);
  if (observe === undefined) fail('PublicationStoreOwnershipLost');
  return observe(owner);
}

export function retainOriginalLocalPublisherDatabase(
  view: object, prepared: Owner, authorityCid: string, assertCurrent: () => unknown, observeFile: () => Identity,
) {
  if (originals.has(view)) fail('PublicationStoreOwnershipLost');
  originals.set(view, owner => {
    assertCurrent();
    if (owner !== undefined && originalPreparedStoreOwnership(owner) !== prepared) {
      fail('PublicationStoreOwnershipLost');
    }
    if (prepared.phase !== 'adopted' || prepared.closing ||
        prepared.ownership?.executionReceipt() === undefined) fail('PublicationStoreOwnershipLost');
    return {...observeFile(), authorityCid};
  });
}
