import {checked} from '../../host-common/runtime-result.mjs';
import type {SynchronousRuntimeData} from '../../host-common/runtime-result.mjs';
import {tuplePair} from '../../host-common/runtime-tuple.mjs';
type TransferLimits = Readonly<{
  maxChunks: number;
  maxManifestBytes: number;
  maxReferencedBytes: number | bigint;
}>;

type Quantity = number | bigint;
type DestinationReceipt = Extract<SynchronousRuntimeData, object>;
type PhysicalChunk = Readonly<{cid: string; byteLength: Quantity; rowCount: number}>;
type PhysicalManifest = Readonly<{
  version: string;
  schemaContractCid: string;
  viewContractCid: string;
  codecContractCid: string;
  rowCount: number;
  chunks: readonly PhysicalChunk[];
}>;
type TransferDeclaration = Readonly<{
  coordinatorAuthority: string;
  transferAttemptId: string;
  route: 'direct' | 'store';
  sourceSite: string;
  sourceSiteGeneration: number;
  destinationSite: string;
  destinationSiteGeneration: number;
  sourceMaterialGeneration: string;
  physicalManifest: PhysicalManifest;
  limits: TransferLimits;
  capacityBytes: Quantity;
  expiresAtMilliseconds: Quantity;
  sourceGrantCid: string;
  destinationGrantCid: string;
  routeCapabilityCid: string;
}>;

// The generated Common bridge still owns all opaque handles and Result admission.
export type TransferFixtureBindings = {
  strategyRemoteTransferPrepare(
    coordinatorAuthority: string, transferAttemptId: string, route: number, sourceSite: string,
    sourceSiteGeneration: number, destinationSite: string, destinationSiteGeneration: number,
    sourceMaterialGeneration: string, manifestVersion: string, schemaContractCid: string,
    viewContractCid: string, codecContractCid: string, rowCount: number, chunkCids: readonly string[],
    chunkByteLengths: readonly bigint[], chunkRowCounts: readonly number[], maxChunks: number,
    maxManifestBytes: number, maxReferencedBytes: bigint, capacityBytes: bigint, expiresAtMs: bigint,
    sourceGrantCid: string, destinationGrantCid: string, routeCapabilityCid: string,
  ): unknown;
  strategyRemoteTransferIdentity(request: unknown): string;
  strategyRemoteTransferJson(request: unknown): unknown;
  strategyRemoteTransferManifestJson(request: unknown): unknown;
  strategyRemoteTransferAdmitJson(
    body: string, manifestBody: string, claimedRequestCid: string, claimedManifestCid: string,
    maxChunks: number, maxManifestBytes: number, maxReferencedBytes: bigint,
  ): unknown;
  strategyRemoteTransferAdmissionEnvelopeJson(request: unknown): unknown;
  strategyRemoteTransferAdmissionEnvelopeAdmitJson(
    body: string, claimedRequestCid: string, claimedManifestCid: string, maxChunks: number,
    maxManifestBytes: number, maxReferencedBytes: bigint,
  ): unknown;
  strategyRemoteTransferReplyJson(record: unknown): unknown;
  strategyRemoteTransferReplyAdmitJson(body: string, request: unknown): unknown;
  strategyRemoteTransferStoreUploadReplyAdmitJson(body: string, request: unknown, kind: number): unknown;
  strategyRemoteTransferStoreUploadReplyProjection(reply: unknown): readonly string[];
  strategyRemoteTransferDestinationReceiptPrepare(
    request: unknown, destinationMaterialGeneration: string,
  ): unknown;
  strategyRemoteTransferDestinationReceiptJson(receipt: unknown): unknown;
  strategyRemoteTransferDestinationReceiptIdentity(receipt: unknown): string;
  strategyRemoteTransferDestinationReceiptAdmitJson(
    body: string, request: unknown, claimedReceiptCid: string,
  ): unknown;
  strategyRemoteTransferDestinationReceiptProjection(receipt: unknown): readonly string[];
  strategyRemoteTransferProjection(request: unknown): readonly string[];
  strategyRemoteTransferJournalKey(request: unknown): readonly string[];
  strategyRemoteTransferChunkCids(request: unknown): readonly string[];
  strategyRemoteTransferChunkByteLengths(request: unknown): readonly bigint[];
  strategyRemoteTransferChunkRowCounts(request: unknown): readonly number[];
  strategyRemoteTransferActiveAt(request: unknown, trustedNowMs: bigint): boolean;
  strategyRemoteTransferOpen(request: unknown): unknown;
  strategyRemoteTransferStartPrepare(record: unknown): unknown;
  strategyRemoteTransferSourceSettledPrepare(
    record: unknown, integrityVerified: boolean, storeObjectSealed: boolean,
  ): unknown;
  strategyRemoteTransferDestinationCommitPrepare(record: unknown): unknown;
  strategyRemoteTransferFailurePrepare(
    record: unknown, cancelled: boolean, sourceAccessStopped: boolean,
  ): unknown;
  strategyRemoteTransferCleanupPrepare(
    record: unknown, sourceAccessStopped: boolean, destinationTemporaryReclaimed: boolean,
    objectUseReleased: boolean,
  ): unknown;
  strategyRemoteTransferTransitionProjection(
    transition: unknown,
  ): readonly [readonly number[], readonly number[]];
  strategyRemoteTransferTransitionJournalKey(transition: unknown): readonly string[];
  strategyRemoteTransferTransitionCommit(transition: unknown, durable: boolean): unknown;
  strategyRemoteTransferRecordProjection(record: unknown): readonly number[];
  strategyRemoteTransferRecordIsDestinationCommitted(record: unknown): boolean;
  strategyRemoteTransferDirectCleanupConfirmed(record: unknown): boolean;
  strategyRemoteTransferDirectProgress(record: unknown): number;
  strategyRemoteTransferDirectCancelDecision(record: unknown): number;
  strategyRemoteTransferRecordRevision(record: unknown): number;
  strategyRemoteTransferRecordRestore(request: unknown, state: readonly number[]): unknown;
};

// These projections only drive the external physical peers in the integration
// fixtures. Admission, transitions, persistence evidence and identity are Common data.
export function bindTransferFixture(moon: TransferFixtureBindings) {
  const requestFields = (request: TransferDeclaration): Parameters<TransferFixtureBindings['strategyRemoteTransferPrepare']> => {
    const physical = request.physicalManifest;
    const chunks = physical.chunks;
    return [
      request.coordinatorAuthority,
      request.transferAttemptId,
      request.route === 'direct' ? 0 : 1,
      request.sourceSite,
      request.sourceSiteGeneration,
      request.destinationSite,
      request.destinationSiteGeneration,
      request.sourceMaterialGeneration,
      physical.version,
      physical.schemaContractCid,
      physical.viewContractCid,
      physical.codecContractCid,
      physical.rowCount,
      chunks.map(chunk => chunk.cid),
      chunks.map(chunk => BigInt(chunk.byteLength)),
      chunks.map(chunk => chunk.rowCount),
      request.limits.maxChunks,
      request.limits.maxManifestBytes,
      BigInt(request.limits.maxReferencedBytes),
      BigInt(request.capacityBytes),
      BigInt(request.expiresAtMilliseconds),
      request.sourceGrantCid,
      request.destinationGrantCid,
      request.routeCapabilityCid,
    ];
  };
  return Object.freeze({
    prepare: (request: TransferDeclaration) => checked(
      moon.strategyRemoteTransferPrepare(...requestFields(request)),
    ),
    identity: moon.strategyRemoteTransferIdentity,
    requestJson: (value: unknown) => checked(moon.strategyRemoteTransferJson(value)) as string,
    manifestJson: (value: unknown) => checked(
      moon.strategyRemoteTransferManifestJson(value),
    ) as string,
    admitJson: (body: string, manifestBody: string, claimedRequestCid: string, claimedManifestCid: string, limits: TransferLimits) => {
      return checked(moon.strategyRemoteTransferAdmitJson(
        body,
        manifestBody,
        claimedRequestCid,
        claimedManifestCid,
        limits.maxChunks,
        limits.maxManifestBytes,
        BigInt(limits.maxReferencedBytes),
      ));
    },
    admissionEnvelopeJson: (value: unknown) => checked(
      moon.strategyRemoteTransferAdmissionEnvelopeJson(value),
    ) as string,
    admitAdmissionEnvelopeJson: (body: string, claimedRequestCid: string, claimedManifestCid: string, limits: TransferLimits) => {
      return checked(moon.strategyRemoteTransferAdmissionEnvelopeAdmitJson(
        body,
        claimedRequestCid,
        claimedManifestCid,
        limits.maxChunks,
        limits.maxManifestBytes,
        BigInt(limits.maxReferencedBytes),
      ));
    },
    replyJson: (value: unknown) => checked(
      moon.strategyRemoteTransferReplyJson(value),
    ) as string,
    admitReplyJson: (body: string, request: unknown) => checked(
      moon.strategyRemoteTransferReplyAdmitJson(body, request),
    ),
    admitStoreUploadAdmissionReply: (body: string, request: unknown) => checked(
      moon.strategyRemoteTransferStoreUploadReplyAdmitJson(body, request, 0),
    ),
    storeUploadReplyProjection: moon.strategyRemoteTransferStoreUploadReplyProjection,
    prepareDestinationReceipt: (request: unknown, materialGeneration: string) => checked(
      moon.strategyRemoteTransferDestinationReceiptPrepare(
        request,
        materialGeneration,
      ),
    ),
    destinationReceiptJson: (receipt: unknown) => checked(
      moon.strategyRemoteTransferDestinationReceiptJson(receipt),
    ) as string,
    destinationReceiptIdentity:
      moon.strategyRemoteTransferDestinationReceiptIdentity,
    admitDestinationReceiptJson: (body: string, request: unknown, claimedReceiptCid: string) =>
      checked(moon.strategyRemoteTransferDestinationReceiptAdmitJson(
        body,
        request,
        claimedReceiptCid,
      )) as DestinationReceipt,
    destinationReceiptProjection:
      moon.strategyRemoteTransferDestinationReceiptProjection,
    requestProjection: moon.strategyRemoteTransferProjection,
    journalKey: moon.strategyRemoteTransferJournalKey,
    chunks: (request: unknown) => {
      const cids = moon.strategyRemoteTransferChunkCids(request);
      const byteLengths = moon.strategyRemoteTransferChunkByteLengths(request);
      const rowCounts = moon.strategyRemoteTransferChunkRowCounts(request);
      if (cids.length !== byteLengths.length ||
          cids.length !== rowCounts.length) {
        throw new Error('Remote Transfer projection mismatch');
      }
      return Object.freeze(cids.map((cid, index) => Object.freeze({
        cid,
        byteLength: byteLengths[index],
        rowCount: rowCounts[index],
      })));
    },
    activeAt: moon.strategyRemoteTransferActiveAt,
    open: moon.strategyRemoteTransferOpen,
    prepareStart: (value: unknown) => checked(
      moon.strategyRemoteTransferStartPrepare(value),
    ),
    prepareSourceSettled: (value: unknown, integrityVerified: boolean, objectSealed: boolean) => checked(
      moon.strategyRemoteTransferSourceSettledPrepare(
        value,
        integrityVerified,
        objectSealed,
      ),
    ),
    prepareDestinationCommit: (value: unknown) => checked(
      moon.strategyRemoteTransferDestinationCommitPrepare(value),
    ),
    prepareFailure: (value: unknown, cancelled: boolean, sourceAccessStopped: boolean) => checked(
      moon.strategyRemoteTransferFailurePrepare(
        value,
        cancelled,
        sourceAccessStopped,
      ),
    ),
    prepareCleanup: (value: unknown, sourceAccessStopped: boolean, destinationTemporaryReclaimed: boolean, objectUseReleased: boolean) => checked(moon.strategyRemoteTransferCleanupPrepare(
      value,
      sourceAccessStopped,
      destinationTemporaryReclaimed,
      objectUseReleased,
    )),
    transitionProjection: (value: unknown) => tuplePair(
      moon.strategyRemoteTransferTransitionProjection(value),
    ) as ReturnType<TransferFixtureBindings['strategyRemoteTransferTransitionProjection']> | undefined,
    transitionKey: moon.strategyRemoteTransferTransitionJournalKey,
    commitTransition: (value: unknown, durable: boolean) => checked(
      moon.strategyRemoteTransferTransitionCommit(value, durable),
    ),
    recordProjection: moon.strategyRemoteTransferRecordProjection,
    recordIsDestinationCommitted:
      moon.strategyRemoteTransferRecordIsDestinationCommitted,
    directCleanupConfirmed:
      moon.strategyRemoteTransferDirectCleanupConfirmed,
    directTransferProgress:
      moon.strategyRemoteTransferDirectProgress,
    directCancelDecision:
      moon.strategyRemoteTransferDirectCancelDecision,
    revision: moon.strategyRemoteTransferRecordRevision,
    restore: (request: unknown, state: unknown) => {
      if (!Array.isArray(state) || state.length !== 9 ||
          state.some(value => !Number.isSafeInteger(value))) {
        throw new TypeError('Invalid Remote Transfer state');
      }
      return checked(moon.strategyRemoteTransferRecordRestore(request, state));
    },
  });
}
