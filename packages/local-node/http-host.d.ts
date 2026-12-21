import type {IncomingMessage, ServerResponse} from 'node:http';
import type {HostInstallation, LocalRunObserver} from './index.js';
export type {LocalRunObserver} from './index.js';
export type {HostCapacityPolicy, HostLookupExecutionPolicy} from './host-policy.js';
type SourceDecisionView = Readonly<{
  boundary: 'acquisition';
  tuple: Readonly<{principal: string; connection: string; resource: string; operation: string}>;
  subject: Readonly<Record<'account_id' | 'configuration_cid' | 'entry_id' | 'principal' |
    'connection' | 'resource' | 'operation' | 'boundary' | 'subject_cid' | 'context_cid', string>>;
  subjectArtifactCid: string | null;
  decisionSubjectCid: string;
  answeringAuthorities: readonly string[];
  requiredClaims: readonly string[];
}>;
export type InstalledRemoteHostOptions = Pick<HostInstallation, 'requestMemory' | 'resolveSourceSecret'> & Readonly<{
  directory: string;
  /** Stable service Workspace ID. Omission refuses asserted Workspace connections. */
  workspaceId?: string;
  /** Enforce an actual numeric loopback HTTP listener and peer before auth.
   * The application still creates, explicitly binds and closes its server. */
  loopbackHttp?: boolean;
  /** Explicit encoded HTTP body limit (default 65536). Larger selections still
   * require the same Request's current Resource admission before allocation.
   * This is not a query/Run limit or an execution permission. */
  maxRequestBytes?: number;
  authenticate: (authorization: string | undefined) => string | undefined | Promise<string | undefined>;
  /** Binds the HTTPS Host to its adopted Account and checks the current
   * Account at the original authorization boundary for each operation. */
  authorization: Readonly<{
    principal: string;
    connection: string;
    realization: string;
    currentAccount(principal: string): Uint8Array | undefined;
    /** Answer a Source decision posed by this Host within its installed answering authority. */
    decide?: (view: SourceDecisionView, options: Readonly<{signal: AbortSignal}>) => unknown;
    /** Optional diagnostics for the original Run’s start and confirmed cleanup. */
    observe?: LocalRunObserver;
  }>;
}>;
export declare function openInstalledRemoteHttpHost(options: InstalledRemoteHostOptions): Promise<Readonly<{
  /** Attach directly to a Node HTTP(S) server. */
  handler: (request: IncomingMessage, response: ServerResponse) => Promise<void>;
  close: () => Promise<Readonly<{pending: false}>>;
}>>;
