import type {IncomingMessage, ServerResponse} from 'node:http';
import type {HostInstallation, LocalRunObserver, HostDecider} from './index.js';
export type {LocalRunObserver, HostDecider, HostDecisionView, SourceDecider, SourceDecisionView} from './index.js';
export type {HostCapacityPolicy, HostLookupExecutionPolicy} from './host-policy.js';
export type InstalledRemoteHostOptions =
  Pick<HostInstallation, 'hostCapacityPolicy' | 'llm' | 'modelSdkRegistrations' | 'inferEvidence' | 'verifyRequestValuePolicy' | 'resolveSourceSecret' | 'resolveEffectSecret' | 'observation'> & Readonly<{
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
    /** Answer a delegated decision posed by this Host within its installed answering authority. */
    decide?: HostDecider;
    /** Optional diagnostics for the original Run’s start and confirmed cleanup. */
    observe?: LocalRunObserver;
  }>;
}>;
export declare function openInstalledRemoteHttpHost(options: InstalledRemoteHostOptions): Promise<Readonly<{
  /** Attach directly to a Node HTTP(S) server. */
  handler: (request: IncomingMessage, response: ServerResponse) => Promise<void>;
  close: () => Promise<Readonly<{pending: false}>>;
}>>;
