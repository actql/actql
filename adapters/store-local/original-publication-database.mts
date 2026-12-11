import {fail} from './publication-store-io.mjs';
import {originalPreparedStoreOwnership} from './prepared-publication-store-ownership.mjs';

type Owner = ReturnType<typeof originalPreparedStoreOwnership>;
type Identity = Readonly<{device: bigint; inode: bigint}>;
type PublicationDatabase = Identity & Readonly<{authorityCid: string}>;
type OriginalPublication = Readonly<{
  observe(owner?: unknown): PublicationDatabase;
  directory(): string;
}>;
const originals = new WeakMap<object, OriginalPublication>();

export function observeOriginalLocalPublisherDatabase(store: object, owner?: unknown): PublicationDatabase {
  const original = originals.get(store);
  if (original === undefined) fail('PublicationStoreOwnershipLost');
  return original.observe(owner);
}

export function requireOriginalLocalPublisherDirectory(store: object): string {
  const original = originals.get(store);
  if (original === undefined) fail('PublicationStoreOwnershipLost');
  return original.directory();
}

export function retainOriginalLocalPublisherDatabase(
  view: object, prepared: Owner, authorityCid: string, assertCurrent: () => unknown, observeFile: () => Identity,
) {
  if (originals.has(view)) fail('PublicationStoreOwnershipLost');
  function assertOwned(owner?: unknown) {
    assertCurrent();
    if (owner !== undefined && originalPreparedStoreOwnership(owner) !== prepared) {
      fail('PublicationStoreOwnershipLost');
    }
    if (prepared.phase !== 'adopted' || prepared.closing ||
        prepared.ownership === undefined) fail('PublicationStoreOwnershipLost');
    prepared.ownership.assertCurrent();
  }
  originals.set(view, {
    observe(owner) {
      assertOwned(owner);
      return {...observeFile(), authorityCid};
    },
    directory() {
      assertOwned();
      return prepared.root;
    },
  });
}
