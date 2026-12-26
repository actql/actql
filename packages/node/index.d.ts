import type {HostInstallation} from '@actql/local-node';
export type {HostCapacityPolicy, HostLookupExecutionPolicy,
  InferEvidenceCaptureScope, HostDecider, HostDecisionView, SourceDecider,
  SourceDecisionView} from '@actql/local-node';
import type {Client, ConnectionOptions, ConnectionStringOptions, Durability} from '@actql/sdk';

export {ClientError, RequestHeld, signCheckpointAnswer} from '@actql/sdk';
export type {Client, Execution, Result, Reader, RunReference,
  ConfirmedProfile, ReadOptions, RequestLookup, RequestLookupTarget, RequestRecovery,
  DeliveryAttemptLookup, ResultPromise, ResultReference, DynamicRow,
  QueryOptions, QueryParameters, StandardSchemaV1, CheckpointSummary, CheckpointSigner, SignedCheckpointAnswer} from '@actql/sdk';

export type {InstalledModelSdkRegistration} from '@actql/local-node';
export type EmbeddedHostInstallation = HostInstallation;

export type EmbeddedLocalOptions = Readonly<{
  mode: 'local';
  /** Embedded Local selects its existing Local Host when omitted. */
  owner?: 'local';
  runtime?: 'embedded';
  endpoint?: never;
  token?: never;
  durability?: Durability;
  consentRefs?: readonly string[];
  /** Original project profile override; unavailable physical suppliers refuse before Host I/O. */
  profile?: string;
  /** Project file data, with relative paths rooted at restConnectors.projectDirectory or cwd. */
  project?: Readonly<Record<string, unknown>>;
  installation?: EmbeddedHostInstallation;
}>;

export type NodeConnectionOptions = ConnectionOptions | EmbeddedLocalOptions;

export declare function connect(options: NodeConnectionOptions): Promise<Client>;
export declare function connect(connectionString: string,
  options?: ConnectionStringOptions): Promise<Client>;

export type OpenOptions = Readonly<{
  /** Absolute or relative state directory; defaults to CWD/.actql. */
  stateDir?: string;
  /** Explicit Project profile selection; Mock consents to its limited initial setup. */
  profile?: string;
  durability?: Durability;
  consentRefs?: readonly string[];
  installation?: Omit<EmbeddedHostInstallation, 'directory'>;
}>;
export interface LocalSession extends Client {
  readonly info: Readonly<{stateDir: string}>;
}
/** Reuses the installed Local Host and its awaited close/async-dispose owner. */
export declare function open(options?: OpenOptions): Promise<LocalSession>;
