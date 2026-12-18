import type {LocalHostInstallation} from '@actql/local-node';
export type {HostCapacityPolicy, HostLookupExecutionPolicy, SourceProfilePaths, EffectProfilePaths,
  InstalledConnectorTable, CalendarArtifactInstallation, InferEvidenceCaptureScope} from '@actql/local-node';
import type {Client, ConnectionOptions, ConnectionStringOptions, Durability} from '@actql/sdk';

export {ClientError, RequestHeld, signCheckpointAnswer} from '@actql/sdk';
export type {Client, Execution, Result, Reader, RunReference,
  ConfirmedProfile, ReadOptions, RequestLookup, RequestLookupTarget, RequestRecovery,
  DeliveryAttemptLookup, ResultPromise, ResultReference, DynamicRow,
  QueryOptions, QueryParameters, StandardSchemaV1, CheckpointSummary, CheckpointSigner, SignedCheckpointAnswer} from '@actql/sdk';

type InstalledModelSdkImage = Readonly<{
  packageName: string; version: string; path: string; cid: `sha256:${string}`;
}>;
type InstalledModelSdkPackageImage = Readonly<{
  name: string;
  version: string;
  images: readonly Readonly<{path: string; bytes: number; sha256: string}>[];
  dependencies: readonly Readonly<{name: string; package: number}>[];
}>;
type InstalledModelSdkSupport = 'supported' | 'experimental' | 'unsupported' | 'unavailable';
type InstalledModelSdkRoute = Readonly<{
  selector: string; modelId: string; apiMode: string; endpoint: string;
  /** Only supported grants structured generation on this selected route. */
  structuredCapability: Readonly<{operation: 'structured_generate';
    adapter: InstalledModelSdkSupport; model: InstalledModelSdkSupport}>;
  providerOptions: Readonly<Record<string, string | boolean | number>>;
  /** Nonsecret reference and header, checked against the verified adapter. */
  credential?: Readonly<{reference: string; header: string}>;
}>;
export type InstalledModelSdkRegistration = Readonly<{
  providerId: string;
  adapter: InstalledModelSdkImage;
  sdk: InstalledModelSdkImage & Readonly<{exportName: string}>;
  lock: InstalledModelSdkImage;
  /** Host-approved file facts for an externally installed adapter and its dependencies.
   * Entry zero describes the adapter. Dependency indices refer to this same frozen array.
   * Registrations for the same adapter reuse the approved frozen array. */
  packageImages?: readonly InstalledModelSdkPackageImage[];
  defaultSelector: string;
  /** Every exact alias resolves to one approved model, API mode and endpoint. */
  routes: readonly InstalledModelSdkRoute[];
}>;

export type EmbeddedHostInstallation = LocalHostInstallation & Readonly<{
  /** Original provider registrations for the explicitly selected INFER startup. */
  modelSdkRegistrations?: readonly InstalledModelSdkRegistration[];
}>;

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
  installation?: EmbeddedHostInstallation;
}>;

export type EmbeddedLocalHybridOptions = Readonly<{
  mode: 'hybrid';
  owner: 'local';
  runtime?: 'embedded';
  endpoint?: never;
  token?: never;
  durability?: Durability;
  consentRefs?: readonly string[];
  runners?: readonly string[];
  movementPolicyRef: string;
  cloudConnectionRef: string;
}>;

export type NodeConnectionOptions = ConnectionOptions |
  EmbeddedLocalOptions | EmbeddedLocalHybridOptions;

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
