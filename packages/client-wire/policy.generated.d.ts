import type {WireRunView, WireControlCommand, WireControlOperationRef} from './interactive-control.generated.js';
import type {WireAttachedRun, WireConnection, WireOwnerCursor, WireOwnerObservations, WireOwnerRef, WireRunRef} from './index.js';
export declare function originalHttpDeadline(now: number, expiresAt: number, operationTimeout: number, keyed: boolean): Readonly<{remaining: number; keyed: boolean}>;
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
export declare function sameControlOperationRef(left: WireControlOperationRef, right: WireControlOperationRef): boolean;
export declare function clientHttpViewIssue(operation: string, body: unknown, expected: WireRunRef | undefined,
  view: unknown, shapes: Readonly<{
    plan(value: unknown): boolean;
    inspect(value: unknown): boolean;
    explanation(value: unknown): boolean;
    context(value: unknown): boolean;
    staticExplanation(value: unknown): boolean;
    sample(value: unknown): boolean;
    control(value: unknown, original: WireControlOperationRef): boolean;
    withinLimits(value: unknown, limits: Readonly<{maxWireBytes: number; maxNodes: number; maxDepth: number}>): boolean;
    resumeRef(command: WireControlCommand): WireControlOperationRef;
  }>, encodedBytes: () => number): string | undefined;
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
export declare function credentialTokenFits(token: string, maximum: number): boolean;
export declare function modelHttpCredentialEnvironmentValid(name: string): boolean;
export declare function modelHttpChatAcceptsCompletion(installation: unknown): boolean;
export declare function registeredSdkRequestHeaderCountValid(count: number): boolean;
export declare function modelHttpRequestLimitsFit(bodyBytes: number, headerBytes: number, headerCount: number): boolean;
export declare function registeredSdkRequestMatches(provider: string, options: unknown, route: unknown,
  providerOptions: unknown, compareWire: (expected: unknown) => boolean,
  sameValue: (left: unknown, right: unknown) => boolean): boolean;
export declare function registeredSdkFactoryRouteMatches(provider: string, modelId: string, route: unknown): boolean;
export declare function modelHttpRequestBoundedTotal(limit: number, previous: number, incoming: number): number;
export declare function registeredSdkCredentialWirePositionValid(header: string, prefix: string,
  placeholder: string, maximum: number): boolean;
export declare function registeredSdkCredentialHeaderPosition(selected: number, position: number, header: string,
  marker: string, name: string, value: string): number;
export declare function registeredSdkCredentialReplacement(token: string, tokenMaximum: number, marker: string,
  prefix: string, headerBytes: number, headerMaximum: number): string | undefined;
export declare function validCredentialGrantCid(cid: string): boolean;
export declare function effectHttpReadLimits(): Readonly<{
  response_read_quantum: number; max_reads: number;
}>;
export declare function effectHttpOriginal(origin: string, resourceOrigin: string, path: string, method: string,
  environment: string | undefined, siteKey: string, body: string, limit: number,
  headers: readonly (readonly [string, string])[], authenticationName?: string, authenticationPrefix?: string): Readonly<{
    credentialReference: string;
    prepareRequest<Physical>(url: string, secret: string, verb: string, names: readonly string[],
      values: readonly string[], body: string, expiresAt: number, now: () => number,
      preparePhysical: () => Physical, refuse: (code: string) => never): Readonly<{
      verb: 'GET' | 'POST' | 'PUT' | 'PATCH' | 'DELETE';
      remaining: number;
      physical: Physical;
      assertCurrent(beforeClock: () => void): void;
      authorize(maximum: () => number, borrowSecret: (reference: string, expiresAt: number) => unknown,
        beforeClock: () => void): Promise<readonly [string, string]>;
    }>;
  }> | undefined;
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
export declare function installedHttpHostFields(names: readonly string[]): boolean;
export declare function installedHttpAuthorizationFields(names: readonly string[]): boolean;
export declare function defaultHttpRequestBytes(): number;
export declare function acceptsInstalledHttpRequest(directory: string, maximum: number): boolean;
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
type ObservationSettings = Extract<ObservationAdmission, {$tag: 1}>['_0'];
type ObservationNumber = Readonly<{$tag: 0} | {$tag: 1; _0: number}>;
type ObservationEvent = Readonly<{name: string; operation: string; event: string; primaryOnly: boolean}>;
type ObservationFacts = Readonly<{
  diagnostic: ObservationEvent | undefined;
  operation: string; event: string; outcome: string | undefined; checkVerdict: string | undefined;
  task: ObservationNumber; attempt: ObservationNumber; slot: ObservationNumber; revision: ObservationNumber;
  cleanupPending: boolean | -1; physicalStop: string | undefined;
  primaryDiagnostic: Readonly<{code: string; phase: string; kind: string;
    task: ObservationNumber; unit: ObservationNumber; step: ObservationNumber}> | undefined;
  definition: string | undefined; runId: string | undefined; attemptCid: string | undefined;
  ingress: boolean; httpMethod: string | undefined; statusCode: ObservationNumber; borrowed: readonly string[];
}>;
type ObservationAttribute = Readonly<{$tag: 0; _0: string; _1: string} |
  {$tag: 1; _0: string; _1: number} | {$tag: 2; _0: string; _1: boolean} | {$tag: 3; _0: string}>;
export declare function hostObservationProfile(ledgerAttributes: readonly string[]): Readonly<{
  limits: ObservationLimits;
  requiredAttributes: readonly string[];
  availableMeasurements: readonly ('duration' | 'resources' | 'rows')[];
  maxOperations: number; maxCorrelations: number; maxMeasurements: number; maxAttributes: number;
  version: 'actql-observation/0.1';
  validCid(value: string): boolean;
  validRunId(value: string): boolean;
  diagnostic(settings: ObservationSettings, name: string, phase: string | undefined):
    readonly ObservationEvent[];
  admitRecord(settings: ObservationSettings, operation: string, event: string,
    logical: readonly string[] | undefined, selectedRows: boolean):
    'skip' | 'emit' | 'limited' | 'rowsUnavailable' | 'requiredAttributeExcluded';
  localBudget(settings: ObservationSettings): Readonly<{
    nextSequence(): number;
    recordExtent(bytes: number): number;
    fitsRecord(bytes: number): boolean;
    canQueue(records: number, bytes: number, next: number): boolean;
    canRecordInSegment(records: number): boolean;
    canRetainOperation(children: number): boolean;
    canStartSegment(active: number): boolean;
  }>;
  project(settings: ObservationSettings, facts: ObservationFacts): readonly ObservationAttribute[];
  select(input: ObservationInput | undefined): ObservationAdmission;
}>;

type RequestLimits = Readonly<{
  formats: readonly ('json' | 'yaml' | 'aql-json' | 'aql-yaml' | 'aql' | 'aql-text' | 'sql')[];
  checkpoints: Readonly<{maxPageItems: number; maxCursorLength: number; maxReviewBytes: number; maxResolveItems: number}>;
  resources: Readonly<{maxQueryLength: number; maxListItems: number; maxInspectBytes: number;
    maxPeekFields: number; maxPeekRows: number; maxPeekBytes: number}>;
  description: Readonly<{maxWireBytes: number; maxNodes: number; maxDepth: number}>;
  checkpointCandidate: RequestLimits['description'];
}>;
type RequestShape = (value: unknown) => boolean;
type RequestShapes = Readonly<{
  keys(operation: string, body: unknown): readonly string[] | undefined;
  optional(operation: string, body: unknown): boolean;
  connection: RequestShape; run: RequestShape; submission: RequestShape;
  restart(value: unknown, fresh: unknown): boolean;
  submissionName: RequestShape; attempt: RequestShape; sample: RequestShape;
  control: RequestShape; command: RequestShape; resolve: RequestShape; cursor: RequestShape;
  cancellation: RequestShape;
}>;
export declare function clientRequestLimits(): RequestLimits;
export declare function clientWorkspaceAssertion(asserted: unknown, installed: unknown): boolean;
export declare function validClientSubmissionLabel(text: string, bytes: number): boolean;
export declare function admitClientRequest(limits: RequestLimits, shapes: RequestShapes, operation: string, body: unknown): boolean;

export declare function wireCancellationTarget(value: unknown, expected: unknown, validRef: (item: unknown) => boolean, validOutcome: (item: unknown) => boolean): boolean;

export declare function wireCancellationOutcome(value: unknown, expected: unknown, validRef: (item: unknown) => boolean, validOutcome: (item: unknown) => boolean): boolean;

export declare function wireCancellationLookup(value: unknown, expected: unknown, validRef: (item: unknown) => boolean, validOutcome: (item: unknown) => boolean): boolean;

export declare function wireCancellationAttempt(value: unknown, expected: unknown, attempt: unknown, validRef: (item: unknown) => boolean, validOutcome: (item: unknown) => boolean): boolean;

export declare function wireResultDescription(value: unknown, expected: unknown): boolean;

export declare function wireControlLookup(value: unknown, expected: unknown): boolean;

export declare function wireRequestCancellation(value: unknown, expected: unknown): boolean;

export declare function wireExplanationBinding(view: unknown): boolean;
export declare function wireExplanationPlanBinding(plan: unknown, facts: unknown): boolean;
export declare function validRunSampleReferenceView(view: unknown, expected: WireRunRef,
  shape: (value: unknown) => boolean): boolean;

export declare function wireCheckpointPage(value: unknown, limit: number, id: unknown, summary: (item: unknown) => boolean): boolean;

export declare function wireResolveResults(value: unknown, items: unknown, shape: (item: unknown) => boolean): boolean;

export declare function wireDeliveryLookup(value: unknown, expected: unknown, attempt: (item: unknown) => boolean, record: (item: unknown) => boolean, receipt: (item: unknown) => boolean): boolean;

export declare function wireResourceListing(value: unknown, expected: unknown): boolean;

export declare function wireResourceInspection(value: unknown, expected: unknown, size: (text: string) => number, parse: (text: string) => unknown): boolean;

export declare function wireResourcePeek(value: unknown, expected: unknown, size: (text: string) => number, parse: (text: string) => unknown): boolean;

export declare function wireEpochOrder(value: unknown): boolean;

export declare function wireSameSubmission(left: unknown, right: unknown): boolean;

export declare function wireSubmissionRestart(original: unknown, fresh: unknown): boolean;

type SubmissionShapes = Readonly<{
  request: RequestShapes;
  admission(value: unknown, selected: WireConnection): boolean;
  held(value: unknown, id: string): boolean;
  check: RequestShape;
  outcome: RequestShape;
  lookup: RequestShape;
}>;

export declare function wireSubmitReply(shapes: SubmissionShapes, value: unknown, selected: WireConnection, id: string): boolean;

export declare function wireSubmissionOutcome(shapes: SubmissionShapes, value: unknown, selected: WireConnection, expected: unknown, intent: unknown, history: unknown, provided: boolean): boolean;

export declare function wireSubmissionLookup(shapes: SubmissionShapes, value: unknown, selected: WireConnection, expected: unknown): boolean;

export declare function wireSubmissionAttempt(shapes: SubmissionShapes, value: unknown, selected: WireConnection, expected: unknown, intent: unknown, attempt: unknown, history: unknown): boolean;

export declare function wireNamedSubmissionAttempt(shapes: SubmissionShapes, value: unknown, selected: WireConnection, name: unknown, candidate: unknown, intent: unknown, attempt: unknown): boolean;
