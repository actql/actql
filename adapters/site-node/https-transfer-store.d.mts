import type {TlsOptions} from 'node:tls';
import type {remoteTransferControl} from '../host-common/remote-transfer-control.mjs';
import type {openLocalPublicationStore} from '../store-local/publication-store.mjs';
import type {openSqliteTransferJournal} from './sqlite-transfer-journal.mjs';
import type {openSqliteTransferStoreJournal} from './sqlite-transfer-store-journal.mjs';

type Control = ReturnType<typeof remoteTransferControl>;
type Store = Awaited<ReturnType<typeof openLocalPublicationStore>>;
type Peer = Readonly<{siteKey: string; siteGeneration: number}>;
type Tls = Required<Pick<TlsOptions, 'key' | 'cert' | 'ca'>>;
type ClientOptions = Tls & {
  origin: string; servername?: string; control: Control; request: unknown;
  signal?: AbortSignal; maxResponseBytes?: number;
};
type UploadSource = Readonly<{
  cid: string; bytes: number | bigint | string;
  consume(accept: (frame: Uint8Array) => void | Promise<void>, signal?: AbortSignal): Promise<unknown>;
}>;

export function startHttpsTransferObjectStore(options: Tls & {
  host?: string; port?: number; peerAuthorities: Map<string, Peer>; control: Control;
  store: Store; useJournal: ReturnType<typeof openSqliteTransferStoreJournal>;
  authorize(operation: Readonly<{request: unknown; phase: string; peer: Peer}>): boolean | Promise<boolean>;
  observe?(event: Readonly<{kind: 'upload-commit-replied'; requestCid: string}>): void | Promise<void>;
  clock?: () => number | bigint;
  maxControlBytes?: number; maxManifestBytes?: number; maxChunks?: number;
  maxReferencedBytes?: bigint; maxFrameBytes?: number;
}): Promise<Readonly<{origin: string; port: number; close(): Promise<boolean>}>>;

export function uploadHttpsTransferObject(options: ClientOptions & {
  sourceBodies: readonly UploadSource[];
}): Promise<unknown>;

export function waitForHttpsTransferDestinationCommit(options: ClientOptions):
  Promise<ReturnType<Control['admitReplyJson']>>;

export function receiveHttpsTransferObject(options: ClientOptions & {
  useId: string; journal: ReturnType<typeof openSqliteTransferJournal>;
  destinationStore: Store;
}): Promise<Readonly<{
  request: unknown; record: ReturnType<Control['admitReplyJson']>;
  receipt: ReturnType<Control['prepareDestinationReceipt']>;
  holding: NonNullable<Awaited<ReturnType<Store['inspectPhysicalHolding']>>>;
}>>;
