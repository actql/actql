import type {TlsOptions} from 'node:tls';
import type {remoteTransferControl} from '../host-common/remote-transfer-control.mjs';
import type {LocalRetainedStore} from '../store-local/files.mjs';
import type {openSqliteTransferJournal} from './sqlite-transfer-journal.mjs';

type TransferControl = ReturnType<typeof remoteTransferControl>;
type TransferTls = Required<Pick<TlsOptions, 'key' | 'cert' | 'ca'>>;
type SealedBody = Awaited<ReturnType<ReturnType<LocalRetainedStore['reserve']>['seal']>>;
type TransferPeer = Readonly<{sourceSite: string; sourceSiteGeneration: number}>;
type TransferAuthorization = Readonly<{
  request: unknown;
  phase: 'admit' | 'write' | 'commit' | 'cancel' | 'consume';
  peer: TransferPeer;
}>;
type TransferClaim = Readonly<{
  request: unknown;
  bodies: readonly SealedBody[];
  materialGeneration: string;
  destinationReceipt: unknown;
  destinationReceiptCid: string;
}>;

type ReceiverOptions = TransferTls & {
  host?: string;
  port?: number;
  sourceAuthorities: Map<string, {siteKey: string; siteGeneration: number}>;
  destinationSiteKey: string;
  destinationSiteGeneration: number;
  control: TransferControl;
  journal: ReturnType<typeof openSqliteTransferJournal>;
  store: LocalRetainedStore;
  authorize: (operation: TransferAuthorization) => boolean | Promise<boolean>;
  clock?: () => number;
  maxControlBytes?: number;
  maxManifestBytes?: number;
  maxChunks?: number;
  maxReferencedBytes?: bigint;
  maxFrameBytes?: number;
};

type TransferReceiver = Readonly<{
  origin: string;
  port: number;
  claim(requestCid: string): TransferClaim;
  consume(requestCid: string, authorizeConsumer: (claim: TransferClaim) => boolean | Promise<boolean>,
    accept: (index: number, frame: Uint8Array) => void | Promise<void>, signal?: AbortSignal): Promise<TransferClaim>;
  release(requestCid: string): Promise<boolean>;
  retryCleanup(requestCid: string, options?: {sourceStopped?: boolean}): Promise<boolean>;
  close(): Promise<boolean>;
}>;

export function startHttpsDirectTransferReceiver(options: ReceiverOptions): Promise<TransferReceiver>;

export function sendHttpsDirectTransfer(options: TransferTls & {
  origin: string;
  servername?: string;
  control: TransferControl;
  request: unknown;
  sourceBodies: ReadonlyArray<Pick<SealedBody, 'cid' | 'bytes' | 'consume'>>;
  signal?: AbortSignal;
  maxResponseBytes?: number;
}): Promise<Readonly<{
  requestCid: string;
  state: Readonly<ReturnType<TransferControl['recordProjection']>>;
}>>;
