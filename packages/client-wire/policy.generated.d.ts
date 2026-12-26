import type {WireRunView} from './interactive-control.generated.js';
import type {WireAttachedRun, WireConnection, WireOwnerCursor, WireOwnerObservations, WireOwnerRef, WireRunRef} from './index.js';
export declare function clientErrorHttpStatus(code: string): number;
export declare function clientPublicHttpError(code: string): Readonly<{status: number; code: string}>;
export declare function validWaitWireFields(until: unknown, since: unknown): boolean;
export declare function credentialHttpRequestHeaderLimit(): number;
export declare function ownCredentialResponseHeaderNames(names: unknown,
  validate: ((names: readonly string[]) => boolean) | undefined, reject: () => never): readonly string[];
export declare function waitAfterHttpReadFollowUp(configuredMs: number,
  wait: (durationMs: number) => Promise<void>): Promise<void> | null;
export declare function waitAfterHttpReadResponse(status: number, configuredMs: number,
  wait: (durationMs: number) => Promise<void>): Promise<void> | null;
export declare function admitAttachReference(ref: unknown, check: (ref: unknown) => boolean): WireRunRef | undefined;
export declare function admitAttachedRun(value: unknown, selected: WireConnection, requested: WireRunRef,
  check: (value: unknown, selected: WireConnection) => boolean): WireAttachedRun;
export declare function validInspectHostInput(validRef: boolean, validLimits: () => boolean): boolean;
export declare function readBoundedInspectWire(wire: unknown, maxBytes: number,
  measure: (text: string) => number, parse: (text: string) => unknown): unknown;
export declare function validRunInspectView(view: unknown, expected: WireRunRef | undefined,
  shape: (view: unknown) => boolean): view is WireRunView;
export declare function validInspectLegacyState(view: WireRunView): boolean;
export declare function inspectHasPark<T>(pause: T | undefined): pause is T;
export declare function validOwnerWireRequest(body: unknown, cursorShape: (value: unknown) => boolean): boolean;
export declare function ownerWireLimits(): Readonly<{maxEntries:number;maxWireBytes:number}>;
export declare function validOwnerWireReply(value: unknown, ref: WireRunRef,
  limits: {maxEntries:number;maxWireBytes:number;cursors?:readonly WireOwnerCursor[]},
  refShape: (value:unknown) => boolean, measure: (value:unknown, maxBytes:number) => boolean,
  shape: (value:unknown) => boolean): value is WireOwnerObservations;
export declare function ownerSnapshotChecks(value: WireOwnerObservations, ref: WireRunRef):
  readonly {expected:string; claim:unknown}[];
export declare function ownerSnapshotMatches(computed: string, expected: string): boolean;
export declare function defaultOwnerWireRequest(cursors?: readonly WireOwnerCursor[], maxEntries?: number, maxWireBytes?: number):
  {cursors:readonly WireOwnerCursor[];maxEntries:number;maxWireBytes:number};
type Position = {generation:string;revision:number;entryCid:string};
type Observed = Extract<WireOwnerObservations['owners'][number], {kind:'observed'}>;
export declare function ownerHostKey(value: unknown, admit: (value:unknown) => string): string;
export declare function validOwnerPosition(value: unknown, admit: (value:unknown) => boolean): value is Position;
export declare function validOwnerHostCursors(cursors: unknown, ownerKey: (value:unknown) => string): boolean;
export declare function prepareOwnerSources<T>(supplied: readonly T[], codecAvailable:boolean,
  capture: (source:T, isProblem:boolean) => T, ownerKey: (value:unknown) => string,
  validate: (kinds:readonly string[],keys:readonly string[],problems:readonly string[]) => boolean): readonly T[] | undefined;
export declare function projectOwnerSnapshot<T>(value: T, limit: number,
  validate: (fields:readonly string[],revision:()=>number,limit:number,measure:()=>number) => '' | 'acquisition_failed' | 'limit_exceeded',
  measure: () => number, capture: () => T): {snapshot?:T; snapshotProblem?: {kind:'limit_exceeded'|'acquisition_failed'}};
export declare function planOwnerHistory(formal: boolean, index: number, decode: () => unknown):
  {history:Observed['history'];read:boolean;after:Position|null};
export declare function projectOwnerHistory(page: unknown, owner: WireOwnerRef,
  problem: (kind:string) => boolean, project: () => unknown, sign: (position:Position) => string):
  {history:Observed['history'];head:Position|null|undefined};
export declare function ownerDisclosure<T>(collected: readonly unknown[], cursorKeys:readonly string[],
  ownerKey:(value:unknown) => string,
  select:(kinds:readonly WireOwnerRef['kind'][],dispositions:readonly number[],keys:readonly string[],cursors:readonly string[]) => T): T;
export declare function projectObservedOwner(owner: WireOwnerRef, snapshot: unknown, problem: unknown,
  history: Observed['history'], head: Position | null | undefined, digest: () => string):
  {view:Observed;vector:{owner:WireOwnerRef;snapshotCid?:string;historyHead?:Position|null}};
export declare function setUnmatchedOwnerCursors(envelope: unknown, indices: readonly number[]): void;
export declare function fitOwnerProjection(view: unknown, vector: unknown, slotBytes: number,
  fit: (slotBytes:number, history:boolean, snapshot:boolean, measure:(step:'full'|'drop_history'|'drop_snapshot')=>number)=>boolean,
  measure:()=>number, appendView:()=>void, appendVector:()=>void): boolean;
export declare function validOwnerCursorClock(value: unknown): value is number;
export declare function ownerCursorExpiry(now: number, maxAge: number): number;
export declare function ownerCursorTime(expiry: number, now: () => number): 'cursor_mismatch' | 'cursor_expired' | 'matched';
export declare function acceptedCredentialHttpStatus(accepted: boolean,
  status: () => number | undefined, requestedRange: boolean): boolean;
export declare function credentialHttpBearerPrefix(): string;
export declare function credentialHttpAuthorizationHeaders(
  presentation: string, secret: string): readonly (readonly [string, string])[];

export declare function httpsRequestBodyBudget(maximum: number): Readonly<{
  accept(bytes: number): boolean;
  received(): number;
  readCount(available: number, quantum: number): number;
}>;
export declare function httpsDeclaredBodyFits(value: string, maximum: number): boolean;
export declare function httpsExactRoute(method: string, path: string, expectedMethod: string, expectedPath: string): boolean;
export declare function httpsRoutePrefix(method: string, path: string, expectedMethod: string, prefix: string): boolean;
export declare function httpsExactRequestBody(announced: string, expected: string): Readonly<{
  accept(bytes: number): boolean;
  complete(): boolean;
}> | null;
export declare function httpsListenerPort(port: number): boolean;
export declare function httpsListenerProgress(): Readonly<{
  accepting(): boolean;
  stopAdmission(): boolean;
  draining(outstanding: number): boolean;
  listenerClosed(): boolean;
  recordListenerClosed(): void;
  finished(): boolean;
  finish(): void;
}>;
export declare function httpsResponseProgress(): Readonly<{
  mayReply(headersSent: boolean): boolean;
  start(status: number, headersSent: boolean, writeHead: () => void): boolean;
  write(bytes: number): boolean;
  end(): boolean;
}>;

export declare function nodeStartupStateRoot(
  hasOverride: boolean, supplied: string,
  resolvePath: (path: string) => string, resolveHome: (relative: string) => string,
): string | null;
export declare function nodeStartupFilePlatform(os: string, arch: string): 'darwin-arm64' | 'darwin-x64' | 'linux-x64-gnu' | null;
type ObservationLimit<T> = Readonly<{name: string; value: T}>;
type ObservationSelection = Readonly<{
  keys: readonly string[];
  requested: readonly string[] | undefined;
  removed: readonly string[] | undefined;
}>;
type ObservationInput = Readonly<{
  keys: readonly string[];
  scope: string | undefined;
  revision: string | undefined;
  limits: readonly ObservationLimit<number>[] | undefined;
  operations: ObservationSelection | undefined;
  correlationDisabled: boolean;
  correlations: ObservationSelection | undefined;
  measurements: ObservationSelection | undefined;
  attributes: ObservationSelection | undefined;
  events: Readonly<{keys: readonly string[]; level: string | undefined}> | undefined;
}>;
type ObservationLimits = readonly ObservationLimit<number>[];
type ObservationAdmission = Readonly<{$tag: 0; _0:
  'InvalidHostObservationConfiguration' | 'InvalidHostObservationSelection' |
  'InvalidHostObservationLimit' | 'UnsupportedObservationCostSource'}> |
  Readonly<{$tag: 1; _0: Readonly<{
    scope: string; revision: string; limits: ObservationLimits;
    operations: readonly string[]; correlations: readonly string[]; measurements: readonly string[];
    correlation: boolean; externalTrace: boolean; attributeExclusions: readonly string[];
    eventLevel: 'lifecycle' | 'diagnostic';
  }>}>;
export declare function hostObservationProfile(ledgerAttributes: readonly string[]): Readonly<{
  limits: ObservationLimits;
  requiredAttributes: readonly string[];
  availableMeasurements: readonly ('duration' | 'resources' | 'rows')[];
  maxOperations: number; maxCorrelations: number; maxMeasurements: number; maxAttributes: number;
  select(input: ObservationInput | undefined): ObservationAdmission;
}>;
