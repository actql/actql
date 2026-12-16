import {createHash} from 'node:crypto';
import {lstat} from 'node:fs/promises';
import {exactKeys, fail, readBounded, writeExclusive} from './publication-store-io.mjs';
import {isNodeStoreOwnerArtifact} from '../host-common/sqlite-transaction.mjs';

type OpeningDirectory = (path: string) => Promise<readonly string[]>;
type OpeningMetadata = (path: string) => Promise<Buffer>;
type OpeningStoreFormat = Readonly<{version: string; isolation: string}>;
type OpeningFailureFields = {
  code?: unknown;
  cleanupHandle?: unknown;
  cleanupPending?: boolean;
  cleanupError?: unknown;
  primaryFailure?: unknown;
};
type OpeningCause = Readonly<OpeningFailureFields> | null | undefined;

// The explicit profile publisher initializes these directories before any Run.
export const publicationStoreWorkDirectories = [
  'objects', 'contracts', 'staging', 'prepared-custody', 'effect-capture-custody', 'prepared-schemas',
  'attempts', 'deliveries', 'indexes', 'retention-extensions', 'metadata-inventories',
  'metadata-deletions', 'physical-holdings', 'physical-holding-deletions', 'deletions', 'clocks',
] as const;

export function publicationStoreContract(storeAuthorityCid: string) {
  return Object.freeze({
    version: 'actql-local-publication-store/0.1',
    isolation: 'execution-namespace',
    store_authority_cid: storeAuthorityCid,
  });
}

export async function admitExistingStoreFormat(root: string, storeContractPath: string,
  storeContract: OpeningStoreFormat, storeContractBytes: Buffer,
  readOpeningDirectory: OpeningDirectory, readOpeningMetadata: OpeningMetadata) {
  let existingNames: readonly string[] | undefined;
  try {
    const state = await lstat(root);
    if (!state.isDirectory() || state.isSymbolicLink()) {
      fail('UnknownPublicationStoreFormat');
    }
    existingNames = (await readOpeningDirectory(root)).filter(name => !isNodeStoreOwnerArtifact(name));
  } catch (error) {
    if ((error as OpeningCause)?.code !== 'ENOENT') throw error;
  }
  // The lock database can survive an interrupted first open.
  if ((existingNames?.length as number) > 0) {
    if (!existingNames!.includes('store.json')) {
      // The legacy owner directory is evidence of an unsupported partial Store.
      const legacy = existingNames!.some(name => [
        'objects', 'contracts', 'indexes', 'staging', 'owner',
      ].includes(name));
      throw Object.assign(new Error(legacy ?
        'LegacyPublicationStoreFormat' : 'UnknownPublicationStoreFormat'), {
        code: legacy ? 'LegacyPublicationStoreFormat' :
          'UnknownPublicationStoreFormat', target: root,
      });
    }
    let previous: Readonly<{
      version?: unknown; isolation?: unknown; store_authority_cid?: unknown;
    }> | null;
    try {
      previous = JSON.parse(await readOpeningMetadata(storeContractPath) as unknown as string);
    } catch (cause) {
      const failure: Error & OpeningFailureFields = Object.assign(new Error('UnknownPublicationStoreFormat',
        {cause}), {code: 'UnknownPublicationStoreFormat', target: root});
      // This reader precedes Store ownership. The same original failed FD
      // must remain visible to installed initialization cleanup; wrapping a
      // format refusal must not make that cleanup appear complete.
      if ((cause as OpeningCause)?.cleanupHandle !== undefined) {
        failure.cleanupHandle = (cause as OpeningCause)!.cleanupHandle;
        failure.cleanupPending = true;
        failure.cleanupError = (cause as OpeningCause)!.cleanupError;
        failure.primaryFailure = (cause as OpeningCause)!.primaryFailure ?? cause;
      }
      throw failure;
    }
    if (previous?.version === storeContract.version &&
        previous?.isolation === undefined &&
        typeof previous?.store_authority_cid === 'string') {
      throw Object.assign(new Error('LegacyPublicationStoreFormat'), {
        code: 'LegacyPublicationStoreFormat', target: root});
    }
    if (!exactKeys(previous, ['version', 'isolation',
      'store_authority_cid'] as const) ||
        previous.version !== storeContract.version ||
        previous.isolation !== storeContract.isolation) {
      throw Object.assign(new Error('UnknownPublicationStoreFormat'), {
        code: 'UnknownPublicationStoreFormat', target: root});
    }
    if (!Buffer.from(JSON.stringify(previous), 'utf8')
      .equals(storeContractBytes)) {
      fail('PublicationStoreAuthorityMismatch');
    }
  }
}

export async function createStoreContract(root: string, storeContractPath: string, storeContractBytes: Buffer,
  readOpeningMetadata: OpeningMetadata, syncDirectory: (path: string) => unknown) {
  let createdStore = false;
  try {
    await writeExclusive(storeContractPath, storeContractBytes);
    await syncDirectory(root);
    createdStore = true;
  } catch (error) {
    if ((error as OpeningCause)?.cleanupHandle !== undefined ||
        (error as OpeningCause)?.code !== 'EEXIST') throw error;
    const existing = await readOpeningMetadata(storeContractPath);
    if (!existing.equals(storeContractBytes)) {
      fail('PublicationStoreAuthorityMismatch');
    }
  }
  return createdStore;
}

type InstallationStorageBinding = Readonly<{
  handle: Readonly<{kind: 'installation-publication-storage-binding'}>;
  evidence: Readonly<{storeContractWire: string; storeAuthorityCid: string; keyGenerationCid: string;
    privateNamespace: 'publication-private'}>;
}>;
export function createOriginalStoreStorageBindings(
  configuration: Readonly<{storeAuthorityCid: string; directory: string}>,
  storeContractPath: string, storeContractBytes: Buffer,
  active: () => unknown, privateEvidenceKey: () => Uint8Array,
) {
  // Read-only original Store observation for the separate installation
  // publication Owner. This is not Model RunEvidence or a semantic issuer.
  // A caller must fund the read/hash/control overlap and independently admit
  // its publication, installation and generation before using these DATA.
  let originalInstallationPublicationStorageBinding: InstallationStorageBinding | undefined;
  let originalInstallationPublicationStorageBindingReaders = 0;
  const observeOriginalInstallationPublicationStorageBinding = async () => {
    active();
    if (originalInstallationPublicationStorageBindingReaders !== 0) {
      fail('PublicationStoreCleanupPending');
    }
    originalInstallationPublicationStorageBindingReaders++;
    const bytes = await readBounded(storeContractPath, 256, () => {
      originalInstallationPublicationStorageBindingReaders--;
    });
    active();
    // Preserve the exact immutable original contract wire, not a parsed and
    // reserialized replacement. readBounded retains its same FD on failed close.
    if (!bytes.equals(storeContractBytes)) fail('PublicationStoreAuthorityMismatch');
    if (originalInstallationPublicationStorageBinding === undefined) {
      const evidence = Object.freeze({
        storeContractWire: storeContractBytes.toString('utf8'),
        storeAuthorityCid: configuration.storeAuthorityCid,
        keyGenerationCid: `sha256:${createHash('sha256').update(privateEvidenceKey()).digest('hex')}`,
        privateNamespace: 'publication-private',
      });
      originalInstallationPublicationStorageBinding = {evidence,
        handle: Object.freeze({kind: 'installation-publication-storage-binding'})};
    }
    return originalInstallationPublicationStorageBinding.handle;
  };

  return {
    observeOriginalInstallationPublicationStorageBinding,
    originalInstallationPublicationStorageBindingEvidence(handle: unknown) {
      active();
      if (originalInstallationPublicationStorageBinding === undefined ||
          handle !== originalInstallationPublicationStorageBinding.handle) {
        fail('ForeignOriginalInstallationPublicationStorageBinding');
      }
      return originalInstallationPublicationStorageBinding.evidence;
    },
    get installationPublicationStorageBindingReaders() { return originalInstallationPublicationStorageBindingReaders; },
    clearInstallationPublicationStorageBinding() { originalInstallationPublicationStorageBinding = undefined; },
  };
}
