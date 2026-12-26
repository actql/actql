import type {Client, RunReference} from '@actql/sdk';
import type {HostCapacityPolicy, HostLookupExecutionPolicy, HostRequestValuePolicyVerifier} from './host-policy.js';
import type {HostObservationConnection} from './observation.js';
export type {HostCapacityPolicy, HostLookupExecutionPolicy,
  HostRequestValuePolicySubject, HostRequestValuePolicyValue,
  HostRequestValuePolicyVerifier} from './host-policy.js';

export type InstalledConnectorEntry = Readonly<{
  name: string;
  registration?: string;
  revision?: string;
  providerBundle?: string;
  responseHeaders?: readonly string[];
  /** Finite Connector-owned files consumed by implementation binding. */
  implementationFiles?: readonly Readonly<{path: string; href: string}>[];
  /** The selected loader's returned module is checked before use. */
  source?: Readonly<{
    profileVersion: string;
    effectCapture?: 'native_query' | 'row_query' | 'row';
    load: () => unknown;
  }>;
  effect?: Readonly<{
    profileVersion: string;
    load: () => unknown;
    identityProfile?: Readonly<{
      continuation: string;
      continuationBinding: 'binding_cid' | 'publication_generation_cid';
      dispatch: string;
      recovery: string;
      source: string;
      targetCheck: string;
      unit: string;
    }>;
  }>;
}>;

/** One optional disclosure of an original INFER call set. The callback sees
 * identities and policy only. An attempt is absent before physical dispatch. */
export type InferEvidenceCaptureScope = Readonly<{
  runId: string;
  subject: Readonly<{runDefinitionCid: string; authorityScopeCid: string}>;
  target: string;
  destination: string;
  purpose: 'capture';
  kind: 'full' | 'typed-input' | 'usage';
  policy: Readonly<{kind: string; cid: string; wire: string}>;
  calls: readonly Readonly<{modelCallSlotCid: string; attemptCid?: string}>[];
  maxCalls: number;
  maxBytes: number;
}>;

/** The exact delegated operation selected by the installed Host. */
export type HostDecisionView = Readonly<{
  boundary: 'acquisition' | 'activation' | 'transfer' | 'effect_commit';
  tuple: Readonly<{principal: string; connection: string; resource: string; operation: string}>;
  subject: Readonly<Record<'account_id' | 'configuration_cid' | 'entry_id' | 'principal' |
    'connection' | 'resource' | 'operation' | 'boundary' | 'subject_cid' | 'context_cid', string>>;
  subjectArtifactCid: string | null;
  decisionSubjectCid: string;
  answeringAuthorities: readonly string[];
  requiredClaims: readonly string[];
}>;
export type SourceDecisionView = HostDecisionView & Readonly<{boundary: 'acquisition'}>;
/** Answer the installed Host's exact delegated operation. The callback may await. */
export type HostDecider = (view: HostDecisionView, options: Readonly<{signal: AbortSignal}>) => unknown;
export type SourceDecider = (view: SourceDecisionView, options: Readonly<{signal: AbortSignal}>) => unknown;

type LocalRunBudgetDiagnostic = Readonly<{
  code: 'MoonBitHostFailure';
  phase: 'local_managed_advance';
  task: number;
  budget: Readonly<{requested: string; remaining: string; policy: string; requestedIsLowerBound: boolean}>;
}> & (Readonly<{kind: 'resource'; dimension: 'retained_bytes' | 'execution_bytes'}> |
  Readonly<{kind: 'value_capture_work'; step: number; workLimit: number}>);

export type LocalRunObserver = (operation: 'physical_start_reserved' | 'dispatch_cleanup_completed' | 'dispatch_failed',
  detail: Readonly<{ref: RunReference; resourceUsage?: Readonly<Record<string, string>>;
    code?: 'CapturedRunExecutionFailed'; primaryCode?: 'MoonBitHostFailure';
    primaryDiagnostic?: LocalRunBudgetDiagnostic}>,
  options: Readonly<{signal: AbortSignal}>) => unknown;

type LocalHostAuthorization = Readonly<
  {observe: LocalRunObserver; decide?: HostDecider} | {observe?: LocalRunObserver; decide: HostDecider}
>;

/** Project REST definitions use the same Local Host as built-in connectors. */
export type RestConnectorOptions = Readonly<{
  /** Adopt connectors.json and its definition files from this Project directory. */
  projectDirectory?: string;
  /** Each connection alias selects a synchronous transformation of a received JSON row array. */
  decodePage?: Readonly<Record<string, (rowsJson: string) => string>>;
}>;

export type SourcePublicationOptions = Readonly<{
  directory?: string;
  projectDirectory: string;
  decodePage?: RestConnectorOptions['decodePage'];
  signal?: AbortSignal;
}> |
  Readonly<{
    directory?: string;
    sourceProfilePath?: string;
    resolveSourceSecret?: HostInstallation['resolveSourceSecret'];
    signal?: AbortSignal;
  }>;

export type EffectPublicationOptions = Readonly<{
  directory?: string;
  effectProfilePath?: string;
  resolveEffectSecret?: HostInstallation['resolveEffectSecret'];
  signal?: AbortSignal;
}>;

export declare function publishSource(options?: SourcePublicationOptions): Promise<unknown>;
export declare function publishEffect(options?: EffectPublicationOptions): Promise<unknown>;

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

/** Select an adopted installation and supply its process-local callbacks. */
export type HostInstallation = Readonly<{
  directory?: string;
  /** Select the text reference already bound to the adopted Source installation. */
  sourceProfilePath?: string;
  hostCapacityPolicy?: HostCapacityPolicy;
  verifyRequestValuePolicy?: HostRequestValuePolicyVerifier;
  inferEvidence?: Readonly<{
    /** Omitted keeps full physical Evidence. typed-input selects retained logical inputs;
     * usage selects only available Store-confirmed token/provenance observations.
     * Both require original parent publication funding; missing stays incomplete.
     * Neither reconstructs unavailable originals or implies disclosure permission. */
    kind?: 'typed-input' | 'usage';
    target: string | readonly string[]; destination: string; maxBytes: number;
    authorizeCapture: (scope: InferEvidenceCaptureScope) => boolean | Promise<boolean>;
    sink: Readonly<{
      capture: (originals: Readonly<Record<string, unknown>>) => Promise<Readonly<Record<string, unknown>>>;
      record: (receipt: Readonly<Record<string, unknown>>) => Promise<void>;
    }>;
  }>;
  resolveSourceSecret?: (...args: any[]) => any;
  resolveEffectSecret?: (...args: any[]) => any;
  authorization?: LocalHostAuthorization;
  restConnectors?: RestConnectorOptions;
  /** Frozen Host-approved records captured before loading the installed SDK. */
  modelSdkRegistrations?: readonly InstalledModelSdkRegistration[];
  llm?: Readonly<{transport: (...args: any[]) => any}>;
  observation?: HostObservationConnection;
}>;
/** The embedded Host adopts configuration and authority from this directory. */
export type LocalHostInstallation = Readonly<Pick<HostInstallation,
  'authorization' | 'directory' | 'sourceProfilePath' | 'hostCapacityPolicy' | 'observation' | 'restConnectors'>>;
type LocalConnectionOptions = Readonly<{
  /** Same data as actql.config.json. Paths use restConnectors.projectDirectory or cwd. */
  project?: Readonly<Record<string, unknown>>;
  mode: 'local'; owner?: 'local'; runtime?: 'embedded'; durability?: 'volatile' | 'durable';
  consentRefs?: readonly string[]; profile?: string; installation?: LocalHostInstallation;
}>;
export declare function connect(options: LocalConnectionOptions): Promise<Client>;

export interface LocalHost {
  /** Open an independent Client using this Host's installed authority and settings. */
  connect(): Promise<Client>;
  /** Close the Host after all its Clients have closed. A refused close can be retried. */
  close(): Promise<void>;
}
/** Open one process-local Host and explicitly share it with multiple Clients. */
export declare function openLocalHost(options: LocalConnectionOptions): Promise<LocalHost>;
/** Configure SDK-free generation for one protected Local Host deployment. Supply the
 * returned callback as llm.transport on the HTTP Host. */
export declare function createHttpChatProvider(options: HttpChatProviderOptions):
  NonNullable<HostInstallation['llm']>['transport'];
export type HttpChatProviderOptions = Readonly<{
  providerId: string; modelSelector: string; modelId: string; endpoint: string;
  /** A generation mode registered in the installed runtime. */
  apiMode?: string;
  credentialEnvironment: string;
  dataHandlingContractWire: string;
  rawPolicies: Readonly<Record<'retention' | 'metadata' | 'clock' | 'data', Readonly<{wire: string; cid: string}>>>;
  generation: Readonly<{temperature: number; topP: number; maxOutputTokens: number; seed?: number}>;
  budget: Readonly<{maxCalls: bigint; maxRows: number; maxTokens: bigint; maxCostUnits: bigint; maxDurationMs: bigint}>;
  transportTimeouts: Readonly<{connectMs: number; headersMs: number; bodyMs: number; callMs: number}>;
  observeEgress(): unknown;
}>;
