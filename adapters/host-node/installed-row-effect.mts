import {createInstalledRowEffectPlanCapture} from './installed-row-effect-plan-capture.mjs';
import {ownRuntimeRequestValidation} from '../host-common/node-http-request-validation.mjs';
// The standard Host's provider-neutral installed Effect for connectors whose
// writes change one provider object per row through a checked execution
// Mapping or a checked Command contract (see installed-row-source.mjs for the
// common Mapping generator and the credential Site). Capture, the Effect Set Preview, the Effect Ledger
// claims, apply, the Receipt, publication and recovery are the common
// owners'. The path of a member is selected by its Mapping's checked
// `effect_kind`: a `create` has no target; an `update` or `upsert` selects
// an original key whose observed presence determines the guarded branch.
// UPDATE and present-side UPSERT retain their observed version; an explicitly
// absent UPSERT remains conditional creation through the same provider Owner.
// A `command` binds its exact ResourceRef and input payload; its row states
// are not applicable, not an approximation of an update.
//
// Standard CREATE installations supply `write`: a fixed HTTP declaration,
// provider request mapping and response classifier, plus any provider-specific
// subject check. The Host derives the routine hooks inside this same owner.
// Conditional writes and other advanced installations supply an internal driver.
// A driver retains the following existing contract. Every kind:
// - `kinds`: the effect kinds it writes.
// - `prepareRequest({member, value, selector, current})`: the exact request
//   of one row from its mapped target value (and, for an update, its
//   selector), and `requestCid`, the identity of its exact request. Pure.
// - `requestFacts(request)`: `{value, target}`, the row value the request
//   writes and its target identity (absent for a create). The common owner
//   compares both with the Program's mapped value and selector, and with
//   the approved Preview, before anything derived from them is trusted.
// - `writeOperation(member)`: the grant operation of a row's send.
// - `send({member, request, current, authorization, credential,
//   callResource, signal})`: one physical send, called only inside a fresh
//   durable claim.
// - `project({member, memberIndex, rowIndex, preview, request, current,
//   observation, headers})`: the provider's classification `{kind,
//   outcome?}`. Only a typed success or failure carries an `effect_outcome`
//   and settles the row; anything else leaves it unknown, never resent.
// - `footprint({member, entries})`: an opaque footprint's
//   `{providerNamespace, resourceKind, boundaryCid}`, or the provider's
//   complete write footprint (`kind` and its fields).
// Optionally:
// - `prepareRequestChild({member, value, selector, current, content, signal,
//   rowIndex, authorizationForRow, assertCurrent})`: synchronously returns the same original
//   `{prepare, release, retry, status}` child. Capture retains it before await;
//   missing physical funding/read authority must refuse before acquisition.
//   CREATE uses the existing unindexed context without a target-read grant.
//   Guarded rows receive their exact rowIndex and a zero-argument read grant
//   supplier closed over that row and the original target-read decision. The
//   child may read before deriving conditional request bytes; observeTargets
//   must project that same original before observation at capture, not acquire
//   another target or append a condition to an already identified request.
// - `describe({member, runInvocationCid, dispatchRequestCid, label,
//   signal})`: the provider's current description of the member's Resource
//   (`current`), taken for the Preview and again for each apply.
// - `recheckRequests({member, entries, current})`: refuse requests the
//   current description no longer admits.
// - `issueCapability({member, entries, current, runInvocationCid,
//   dispatchRequestCid})`: the provider's formal capability issuance,
//   `{identity, route, binding}`; the common owner admits it (see
//   `admitCapability`). Without it, the common sealed capability is used.
// - `check` `{resource, operation}` and `checkRequest(...)` (create): a
//   provider read that must pass for every row before the Preview and again
//   before the Set is applied.
// - `targetRead` `{operation, slot?}` and `observeTargets({member, entries,
//   current, authorizationForRow, signal})` (update): the observed target of
//   each row, `{identity, versionCid, before}`. Only UPSERT also admits explicit
//   `{identity, state: 'absent'}` without a before value/version. The installed
//   provider must obtain it under the same original authorized complete lookup
//   and enforce its unique key atomically at creation, never overwrite a race.
//   No missing value, HTTP status or empty object is an absence observation.
//   When the Host decides target
//   reads through a resumed Checkpoint (`targetReads`), the driver's
//   `admitTargetReadApproval({member, decision})` admits the approval for
//   exactly the member's physical binding; the admitted approval grants the
//   reads and the describe.
// - `recoveryEntry({member, current, entries})`: data retained with the captured
//   computation to rebuild requests on recovery, and `recoverRequests({durable,
//   recorded, previewWire, body})`, with `requestCid(request)`, a rebuilt
//   request's identity. The three come together. Retained data is checked,
//   never authority: every rebuilt request must be exactly the one its claim
//   and approved Preview row name. `recoverMemberRequests` explicitly supports
//   composed recovery: the same full Preview and claims are passed with the
//   original global `memberIndexes`; result arrays follow that index order.
// - `prepareRecoveredContentChild(...)` optionally restores original Content
//   bindings for those already validated requests. Its factory performs no I/O;
//   the existing recovery owner retains the child before awaiting prepare.
// Commands require recheckRequests and all three recovery hooks. Target
// validation must use current reference authority; a parsed envelope alone
// is not an authority decision. An asynchronous recheck is awaited before send.
//
// The identities this factory issues (dispatch, recovery, unit, source,
// target check and continuation) use the versions of the installation's
// registered identity profile (`connector-bundle.json`, generated into the
// installed connector table), or the common default. No provider name or
// type appears here.
import {runtimeField, runtimeTupleFromFields} from '../host-common/compiler-binding.generated.mjs';
import {installedEffectSavedControlEntryLimit, installedEffectSavedControlResponseLimit, installedEffectRecipeForControlEntryLimit, prepareInstalledEffectRequestChild, prepareInstalledEffectCredentialChild} from './installed-effect-plan.mjs';
import {installedRowCredentialOperationSite} from './installed-row-source.mjs';
import {createHash} from 'node:crypto';
import {types as nodeTypes} from 'node:util';
import {bindInstalledEffectHttpExchange} from './installed-effect-http-transport.mjs';
import {borrowInstalledRegisteredCatalogReads, selectInstalledEffectCredentialOperation} from './installed-effect-recipe.mjs';
import {finalizedRowHttpRecovery} from './installed-row-effect-standard-write.mjs';
import {createInstalledRowEffectDriverControls} from './installed-row-effect-driver.mjs';
import {createInstalledRowEffectConstruction} from './installed-row-effect-construction.mjs';
import {createInstalledRowEffectClaims, createInstalledRowEffectRecoveryEntries} from './installed-row-effect-claims.mjs';
import {createInstalledRowEffectRecoveredMembers, createInstalledRowEffectRecoveryBacking} from './installed-row-effect-recovery-backing.mjs';
import {createInstalledRowEffectPhysicalRoute} from './installed-row-effect-physical-route.mjs';
import {createInstalledRowEffectRecovery} from './installed-row-effect-recovery.mjs';
import {createInstalledRowEffectCaptureEntry} from './installed-row-effect-capture-entry.mjs';
import {createInstalledRowEffectCaptureStage, finalizeCapturedEffectMemberRequests} from './installed-row-effect-capture-stage.mjs';
import {createInstalledRowEffectCaptureValues} from './installed-row-effect-capture-values.mjs';
import {createInstalledRowEffectFootprint, createInstalledRowEffectPreview,
  createInstalledRowEffectPreviewContext} from './installed-row-effect-preview.mjs';
import {approvalOf, createInstalledMappedRequestMatch, createInstalledRowEffectCommit} from './installed-row-effect-commit.mjs';
import {createInstalledRowEffectPhysicalOperation, createInstalledRowEffectReadChild,
  createInstalledRowEffectReadOperations} from './installed-row-effect-physical-read.mjs';
import type {InstalledEffectLocalDescribeLoan} from './installed-row-effect-physical-read.mjs';
import {createInstalledRowEffectCapability, createInstalledRowEffectReadDecision,
  createInstalledRowEffectTargetAuthorization} from './installed-row-effect-authorization.mjs';
import {createInstalledRowEffectMembers, createInstalledRowEffectRequests} from './installed-row-effect-members.mjs';
import {createInstalledRowEffectRunControls, createInstalledRowEffectRunLimits} from './installed-row-effect-run-controls.mjs';
import {createInstalledRowEffectOwnerProjection} from './installed-row-effect-owner-projection.mjs';
import {effectApplicationControl} from '../host-common/effect-application-control.mjs';
import {publicationCleanupControl} from '../host-common/publication-progress-control.mjs';
import {checked} from '../host-common/runtime-result.mjs';
import {CompletedRunPublicationError} from '../host-common/completed-run-publication.mjs';
import {canonicalJson} from './local-account-config.mjs';
import {canonicalJson as canonicalValueJson} from
  '../../packages/sdk/host-port.mjs';
import {preparePinnedEffectSourceHoldings, preparePinnedEffectSourceSet, retainPinnedEffectDependencyPayloads} from './effect-input-export.mjs';
import {localContractLimits} from './local-values-plan.mjs';
import {prepareInstalledRowCaptureChild, releaseInstalledRowCapture} from './installed-row-capture-cleanup.mjs';
import {createInstalledRowEffectCaptureRows} from './installed-row-effect-capture-rows.mjs';
import {prepareInstalledEffectCaptureChild, prepareInstalledEffectControlConstruction} from './installed-effect-plan.mjs';
import {assertUpdateTargetSelectionMembersCurrent} from './update-target-original-shape.mjs';
import {closeInstalledSourceConstruction} from './installed-host-services.mjs';

import type {SynchronousRuntimeData} from '../host-common/runtime-result.mjs';
import type {ControlWork} from './installed-effect-plan.mjs';
import type {InstalledEffectPlanRecipe, InstalledRegisteredCatalogRead} from './installed-effect-recipe.mjs';

type Construction = Parameters<typeof createInstalledRowEffectConstruction<{close(): unknown}>>[0];
type ConstructedOwner = Parameters<Construction['createRowEffectStage']>[0][0];
type Limits = Construction['defaultLimits'];
type CaptureControls = Parameters<typeof createInstalledRowEffectCaptureStage>[0];
type Capture = ReturnType<typeof createInstalledRowEffectCaptureStage>;
type CaptureInput = Parameters<Capture>[0];
type Member = CaptureInput['members'][number];
type RowMember = (Omit<Extract<Member, {mapping: object}>, 'stageIndex'> |
  Omit<Extract<Member, {command: object}>, 'stageIndex'>) & Readonly<{stageIndex?: number}>;
type ComposeDescriptor = Readonly<{effectId: string; kind: string; target?: string;
  mappingRef?: string; mappingCid?: string}>;
type RecoveryBase = Parameters<typeof createInstalledRowEffectRecovery>[0];
type RecoveryControls = Parameters<typeof createInstalledRowEffectRecovery<RowMember, RecoveryBase['owners'][number]>>[0];
type TargetControls = Parameters<typeof createInstalledRowEffectTargetAuthorization<RowMember>>[0];
type CapabilityControls = Parameters<typeof createInstalledRowEffectCapability<RowMember>>[0];
type ReadControls = Parameters<typeof createInstalledRowEffectReadOperations<RowMember>>[0];
type RouteControls = Parameters<typeof createInstalledRowEffectPhysicalRoute<RowMember>>[0];
type ProjectionControls = Parameters<typeof createInstalledRowEffectOwnerProjection>[0];
type ProjectionOwner = Exclude<NonNullable<ReturnType<ProjectionControls['rowInstallations']['get']>>, readonly unknown[]>;
type RunControls = Parameters<typeof createInstalledRowEffectRunControls>[0];
type RequestControls = Parameters<typeof createInstalledRowEffectRequests>[0];
type FootprintControls = Parameters<typeof createInstalledRowEffectFootprint<RowMember>>[0];
type RecoveryBackingControls = Parameters<typeof createInstalledRowEffectRecoveryBacking<RowMember>>[0];
type InstalledMapping = Extract<Member,{mapping:object}>['mapping'] & Readonly<{target: string}>;
type InstalledCommand = Extract<Member,{command:object}>['command'];
type Runtime = CaptureControls['moon'] & RecoveryControls['moon'] & CapabilityControls['moon'] & ReadControls['moon'] &
  Parameters<typeof createInstalledRowEffectMembers>[0]['moon'] & ProjectionOwner['moon'] &
  Parameters<typeof createInstalledRowEffectPreview<Member>>[0]['moon'] &
  Parameters<typeof createInstalledRowEffectPreviewContext<RowMember, unknown>>[0]['moon'] &
  Parameters<typeof createInstalledRowEffectCommit<RowMember>>[0]['moon'] &
  Parameters<typeof createInstalledMappedRequestMatch>[0] &
  Parameters<typeof createInstalledRowEffectClaims<RowMember>>[0]['moon'] &
  Readonly<{clientEffectRowTargetsExisting(kind: unknown): boolean;
    clientEffectRequestFactsAdmit: RequestControls['admitRequestFacts']}> &
  Parameters<typeof createInstalledRowEffectCaptureEntry>[0]['moon'] &
  Parameters<typeof createInstalledRowEffectPhysicalOperation<RowMember>>[0]['moon'] &
  RecoveryBackingControls['moon'] & Parameters<ReturnType<typeof createInstalledRowEffectConstruction>['installedRowEffectUnit']>[0] &
  Readonly<{clientProgramInstalledEffectManagedPlanShape?: import('./installed-effect-plan.mjs').InstalledEffectManagedShape}>;
type CaptureOwner = ReturnType<CaptureControls['ownerOf']>;
type TargetOwner = ReturnType<TargetControls['ownerOf']>;
type Driver = ConstructedOwner['owned'] & CaptureOwner['owned'] & TargetOwner['owned'] &
  ReturnType<CapabilityControls['ownerOf']>['owned'] & ReturnType<ReadControls['ownerOf']>['owned'] &
  ReturnType<RouteControls['ownerOf']>['owned'] & ReturnType<RequestControls['ownerOf']>['owned'] &
  ReturnType<FootprintControls['ownerOf']>['owned'] & ReturnType<RecoveryBackingControls['ownerOf']>['owned'] &
  RecoveryControls['owners'][number]['owned'] &
  Parameters<typeof createInstalledRowEffectRecoveryEntries>[0]['owners'][number]['owned'] & Readonly<{
    assertRequestFinalized?(request: unknown, requestTag: string): SynchronousRuntimeData;
    kinds?: readonly string[];
    describeOperation?: string;
    recoverRegisteredCatalog?(input: Readonly<{
      member: RegisteredCatalogMember;
      preview: unknown;
      invocationCid: string;
      rows: readonly Readonly<{sourceIndex: number; dispatchKeyCid: string}>[];
      recovery: Readonly<{memberIndex: number; kind: string; observationCid: string; wire: string}>;
      savedRequest(ordinal: number): SavedEffectRequest | undefined;
      reserveRecoveryInput(memberIndex: number, quote?: unknown): boolean;
    }>): {requestRows: readonly unknown[]; observation: unknown};
    registeredCatalogHttp?: RegisteredCatalogHttp;
    project(facts: object): NonNullable<ReturnType<RouteControls['projectOwnedResponse']>> & {then?: never};
  }>;
type Owner = Omit<ConstructedOwner,'moon'|'site'|'installed'|'installedCommands'|'storeMappings'|'owned'> &
  Omit<CaptureOwner & TargetOwner, 'owned' | 'site'> & Readonly<{
  moon: Runtime;
  installed: readonly InstalledMapping[];
  installedCommands: readonly InstalledCommand[];
  storeMappings: readonly (InstalledMapping & RunControls['owners'][number]['storeMappings'][number])[];
  owned: Driver;
  site: ConstructedOwner['site'] & TargetOwner['site'] & ReturnType<RouteControls['ownerOf']>['site'] &
    Readonly<{close(): unknown}>;
}>;
type Route = Readonly<{descriptor: ComposeDescriptor; owner: Owner}>;
type AdapterProjection = Readonly<Partial<Record<'prepareManagedPlan'|'prepareCaptured'|'prepareRecovered'|
  'environmentWire'|'effectSelectors'|'close', unknown>>>;
type OutputLimits = Parameters<ReturnType<typeof createInstalledRowEffectCaptureStage>>[0]['plan']['outputLimits'] &
  Readonly<Record<'maxResultFields'|'maxResultMappingWork'|'maxResultOrderWork'|'maxResultWorkspaceEntries'|
    'maxRows'|'maxValueNodes'|'maxValueTextBytes'|'maxValueDepth'|'maxValueWork'|'maxWireNodes'|'maxWireDepth'|
    'maxColumns'|'maxOrderWork'|'maxLogicalWireBytes'|'maxLogicalWireNodes'|'maxLogicalWireDepth'|
    'maxSchemaFields'|'maxSchemaBytes'|'maxSchemaNodes'|'maxSchemaDepth'|'maxBatchBytes', number>>;
type TargetRecipes = ReturnType<typeof createInstalledRowEffectPlanCapture>['prepareInstalledTargetPlanRecipes'];
type CapturedStage = Awaited<ReturnType<Capture>>;
type RoutedStage = Readonly<{
  environmentWire: string;
  assertPrepared: Parameters<typeof createInstalledRowEffectCaptureEntry>[0]['assertPrepared'];
  prepareManagedPlan: ReturnType<typeof createInstalledRowEffectMembers>['prepareManagedPlan'];
  prepareCaptured(facts: unknown): Promise<CapturedStage | undefined>;
  prepareRecovered(facts: unknown): ReturnType<ReturnType<typeof createInstalledRowEffectRecovery>>;
}>;
type SingleStage = Omit<RoutedStage,'assertPrepared'> & Readonly<{
  connectorBindings: readonly Readonly<{connectorId: string; bindingCid: string}>[];
  connectorRegistration: string; connectorRevision: string; connection: string;
  mappings: readonly Pick<InstalledMapping,'resource'|'target'|'mappingRef'|'mappingCid'>[];
  commands: readonly Pick<InstalledCommand,'resource'|'target'|'commandRef'|'commandCid'>[];
  effectSelectors: readonly (Pick<InstalledMapping,'target'|'mappingRef'|'mappingCid'> & {kind: Exclude<Member['kind'], 'command'>} |
    Pick<InstalledCommand,'target'|'commandRef'|'commandCid'> & {kind: 'command'})[];
  close(): unknown;
}>;

// Private provenance: copies of an adapter cannot introduce an installation.
const rowInstallations = new WeakMap<object, Owner | readonly Owner[]>();
const memberInstallations = new WeakMap<object, Owner>();
type CreateTargetInput = Readonly<{
  prepared: unknown; identity: unknown; compilation: unknown; managed: unknown; plan: unknown; invocation: unknown;
  proposals: readonly Readonly<{changesWire: string; selectorWire?: string}>[]; current: () => boolean; signal: AbortSignal;
  lendLocalDescribe?(resource: string, target: string, mappingCid: string, account: string,
    configuration: string, scope: unknown): ReturnType<InstalledEffectLocalDescribeLoan>;
}>;
type CreateTargetLoan = Readonly<{
  observe(): Promise<Readonly<{
    descriptor: Readonly<{effectId: string; stageIndex: number; memberIndex: number; resource: string}>;
    dispatchRequestCid: string;
    bindingCid: string;
    connection: string;
    permissions: readonly string[];
    approval: string | undefined;
    rows: readonly Readonly<{identity: unknown; value: unknown; requestCid: string;
      identityWire: string; proposalWire: string; beforeWire?: string; versionCid?: string}>[];
    capabilityCid: string;
    footprint: unknown;
    footprintWire: string;
  }>>;
  retainRecovery(keys: readonly unknown[]): Promise<Readonly<{kind: string; observationCid: string; wire: string}>>;
  close(): Promise<boolean>;
}>;
const createTargetLoans = new WeakMap<Owner, Readonly<{
  borrow(input: CreateTargetInput): CreateTargetLoan;
  savedCapability(original: SavedEffectMember, mapping: InstalledMapping, requests: readonly unknown[]): string;
}>>();
const ROUTING_VERSION = 'actql-installed-row-effect-routing/0.1';

const CAPABILITY_VERSION = 'actql-installed-row-effect-capability/0.1';
// The common identity profile of an installation that registers none.
const defaultProfile = Object.freeze({
  continuation: 'actql-installed-row-effect-continuation/0.1',
  continuationBinding: 'binding_cid',
  dispatch: 'actql-installed-row-effect-dispatch/0.1',
  recovery: 'actql-installed-row-effect-recovery/0.1',
  source: 'actql-installed-row-effect-source/0.1',
  targetCheck: 'actql-installed-row-effect-check/0.1',
  unit: 'actql-installed-row-effect-unit/0.1',
});
const kinds = Object.freeze(['create', 'update', 'upsert', 'delete', 'command']);
// A guarded write selects an existing target and is guarded by its observed
// version.
const guarded = (kind: unknown) => kind === 'update' || kind === 'upsert' || kind === 'delete';
const contractCidOf = (member: RowMember) => member.kind === 'command'
  ? member.command.commandCid : member.mapping.mappingCid;
const footprintKinds = Object.freeze(['exact_targets', 'collection',
  'opaque']);

const defaultLimits = Object.freeze({
  maxMembers: 16, maxRows: 200, maxWork: 10_000, maxFrontierWork: 1000,
  maxPinnedResults: 64, maxFields: 100, planWork: 10_000,
  preview: Object.freeze({maxWireBytes: 1_000_000, maxNodes: 100_000,
    maxDepth: 64}),
  key: Object.freeze({maxBytes: 4096, maxNodes: 64, maxDepth: 8}),
  locator: Object.freeze({maxBytes: 4096, maxNodes: 64, maxDepth: 8}),
  body: Object.freeze({maxBytes: 100_000, maxNodes: 10_000, maxDepth: 16}),
});

// The same constructor limits used by the installed owner and its pure recipe.
export const installedRowEffectConstructionLimits = (supplied?: Partial<Limits>): Limits => Object.freeze({...defaultLimits, ...supplied});

const fail: (code: string, cause?: unknown) => never = (code, cause) => {
  throw Object.assign(new Error(code, {cause}), {code});
};
const text = (value: unknown): value is string => typeof value === 'string' && value.length > 0;
const {captureManagedPlanDefinition, captureManagedDriverConstruction, captureManagedPlanRecipes,
  prepareInstalledTargetPlanRecipes: prepareManagedTargetPlanRecipes} = createInstalledRowEffectPlanCapture({fail, text});
const cidPattern = /^sha256:[0-9a-f]{64}$/u;
const cid = (value: unknown) => `sha256:${createHash('sha256')
  .update(canonicalJson(value)).digest('hex')}`;
const pendingCid = `sha256:${'0'.repeat(64)}`;
// Data comparisons preserve exact strings and JSON keys.
const sameValue = (left: unknown, right: unknown) =>
  canonicalValueJson(left, {dataKeys: true}) === canonicalValueJson(right, {dataKeys: true});
const {commandContentBorrower, commandContentRow, prepareInstalledCreateRows} = createInstalledRowEffectCaptureValues(fail);

const exportLimits = (output: OutputLimits) => [output.maxResultFields,
  output.maxResultMappingWork, output.maxResultOrderWork,
  output.maxResultWorkspaceEntries, output.maxRows, output.maxValueNodes,
  output.maxValueTextBytes, output.maxValueDepth, output.maxValueWork,
  output.maxWireBytes, output.maxWireNodes, output.maxWireDepth,
  output.maxColumns, output.maxOrderWork, output.maxLogicalWireBytes,
  output.maxLogicalWireNodes, output.maxLogicalWireDepth,
  output.maxSchemaFields, output.maxSchemaBytes, output.maxSchemaNodes,
  output.maxSchemaDepth, output.maxBatchBytes];

const optionalFunction = (value: unknown) => value === undefined ||
  typeof value === 'function';

// The actual Host supplies this private service. Capturing its methods does
// not issue a Run or turn limits into capacity; the retained owner validates
// the original preparation/Run before each physical use.
const managedTargetPlanOriginals = new WeakMap<ReturnType<TargetRecipes>, readonly unknown[]>();

export function prepareInstalledTargetPlanRecipes(moon: object, mappings: Parameters<TargetRecipes>[1],
  recipes: Parameters<TargetRecipes>[2]) {
  return prepareManagedTargetPlanRecipes(moon, mappings, recipes, cidPattern, localContractLimits,
    managedTargetPlanOriginals);
}

const {captureEffectResources, requireSynchronousEffectResource, installedEffectKinds,
  installedEffectWriteOperation, checkDriver, captureBeforeSendCheck, captureResponseConfirmation} =
  createInstalledRowEffectDriverControls({fail, text, optionalFunction, kinds, guarded});

const {installationFacts, selectionChanged, validateOwnerSelections, installedRowEffectOwnerBinding,
  installedRowEffectUpdateTargetReadAccess, installedRowEffectUpdateObservation,
  collectInstalledRowEffectUpdateObservations, installedRowEffectUpdateObservations, validateInstalledUpdateOwnerSelections} =
  createInstalledRowEffectOwnerProjection<Owner>({rowInstallations, installedEffectKinds});

export {installedRowEffectOwnerBinding, installedRowEffectUpdateTargetReadAccess, installedRowEffectUpdateObservation,
  collectInstalledRowEffectUpdateObservations, installedRowEffectUpdateObservations, validateInstalledUpdateOwnerSelections};

const {installedRowEffectUnit, installedRowEffectDescriptors, createInstalledRowEffect} =
  createInstalledRowEffectConstruction<SingleStage>({
    fail, text, optionalFunction, cid, cidPattern, defaultProfile, defaultLimits, localContractLimits,
    installedRowEffectConstructionLimits, managedTargetPlanOriginals,
    // Construction retains the checked installation before handing it to the
    // stage. Its public input still accepts the original opaque Core object.
    createRowEffectStage: createRowEffectStage as unknown as Parameters<typeof createInstalledRowEffectConstruction<SingleStage>>[0]['createRowEffectStage'],
    captureEffectResources, checkDriver, captureBeforeSendCheck, captureResponseConfirmation,
    captureManagedPlanDefinition, captureManagedPlanRecipes, captureManagedDriverConstruction,
  });

export {installedRowEffectUnit, installedRowEffectDescriptors, createInstalledRowEffect};

// Each physical occurrence retains its own admitted installation. Shared Run,
// Preview, claims and publication remain the existing stage's responsibility.
// This profile admits one existing CREATE or UPDATE family at a time. A retained-request driver
// must explicitly support recovery of its original members in the whole Set.
export function composeInstalledRowEffectOwners(effects: readonly unknown[], descriptors: readonly ComposeDescriptor[], environmentWire: string): RoutedStage {
  if (!Array.isArray(effects) || !Array.isArray(descriptors) ||
      effects.length !== descriptors.length || effects.length < 2 ||
      !['create', 'update'].includes(descriptors[0]?.kind) ||
      descriptors.some(value => value.kind !== descriptors[0].kind) ||
      new Set(descriptors.map(value => value.effectId)).size !== descriptors.length) {
    fail('InstalledEffectSetOwnerMismatch');
  }
  const owners = effects.map(effect => rowInstallations.get(effect as object)) as readonly (Owner | readonly Owner[] | undefined)[];
  if (owners.some(owner => owner === undefined || Array.isArray(owner) ||
      ((owner as Owner).owned.recoverRequests !== undefined &&
        (owner as Owner).owned.recoverMemberRequests === undefined))) fail('InstalledEffectSetOwnerMismatch');
  const first = owners[0] as Owner;
  // This standalone composition has no original Request construction borrow.
  // Preserve its installed envelope; a later managed Plan cannot retroactively
  // fund the Set, route and owner vectors constructed here.
  if (descriptors.length > first.limits.maxMembers || owners.some(owner => (owner as Owner).moon !== first.moon ||
      (owner as Owner).ledgerRoot !== first.ledgerRoot ||
      canonicalJson((owner as Owner).limits) !== canonicalJson(first.limits))) {
    fail('InstalledEffectSetOwnerMismatch');
  }
  const routes = Object.freeze(descriptors.map((descriptor, index) =>
    Object.freeze({descriptor: Object.freeze({...descriptor}), owner: owners[index] as Owner})));
  const freeze = <Value,>(value: Value): Value => {
    if (value !== null && typeof value === 'object') {
      Object.values(value).forEach(freeze);
      Object.freeze(value);
    }
    return value;
  };
  // Equal limits are data, not shared mutable bootstrap objects. Retain the
  // same numeric ceilings for this stage even if a later table is configured.
  const limits = freeze(JSON.parse(canonicalJson(first.limits)));
  return createRowEffectStage(Object.freeze([...new Set(owners)] as Owner[]), environmentWire, routes, limits);
}

// The installed loader retains the original private port while exposing its
// normal adapter projection. No descriptor or structural marker admits a port.
// Initialization may expose only an already-retained private projection.
// Canonicalize to the exact registered raw adapter, never structural copies
// or equal owner DATA. The original common close remains mandatory here.
export function resolveInstalledRowEffectConstruction<Original>(original: Original, projection: unknown): Original | undefined {
  if (original === projection) return original;
  const owner = rowInstallations.get(original as object);
  if (owner === undefined || rowInstallations.get(projection as object) !== owner ||
      !projection || nodeTypes.isProxy(projection)) return undefined;
  const fields = Object.getOwnPropertyDescriptors(projection);
  for (const key of ['prepareManagedPlan','prepareCaptured','prepareRecovered',
    'environmentWire','effectSelectors','close']) {
    if (!Object.hasOwn(fields[key] ?? {}, 'value') || fields[key].value !== (original as AdapterProjection)[key as keyof AdapterProjection]) return undefined;
  }
  return original;
}

export function retainInstalledRowEffectAdapter<Projection>(original: unknown, projection: Projection): Projection {
  const owner = rowInstallations.get(original as object);
  if (owner === undefined) return projection;
  if ((projection as AdapterProjection).prepareManagedPlan !== (original as AdapterProjection).prepareManagedPlan ||
      (projection as AdapterProjection).prepareCaptured !== (original as AdapterProjection).prepareCaptured ||
      (projection as AdapterProjection).prepareRecovered !== (original as AdapterProjection).prepareRecovered ||
      (projection as AdapterProjection).environmentWire !== (original as AdapterProjection).environmentWire ||
      (projection as AdapterProjection).effectSelectors !== (original as AdapterProjection).effectSelectors) {
    fail('ForeignInstalledEffectOccurrence');
  }
  rowInstallations.set(projection as object, owner);
  return projection;
}

/** Read visibility for publishing this retained adapter's Mapping inventory. */
export function installedRowEffectMappingAccess(adapter: object) {
  const owner = rowInstallations.get(adapter);
  if (owner === undefined || !('connection' in owner) || owner.installed.length === 0 ||
      owner.installedCommands.length !== 0) return undefined;
  return {connection: owner.connection, resources: [...new Set(owner.installed.map(mapping => mapping.resource))]};
}

// Startup and the saved loan use the same owner and recipe selection. A
// forecast alone cannot supply a missing saved CREATE check or write port.
function adoptedCreateRecovery(owner: Owner) {
  const {owned, moon} = owner;
  const target = createTargetLoans.get(owner);
  const driver = finalizedRowHttpRecovery(owned);
  const recipe = owner.managedPlanRecipes === undefined ? owner.managedPlanRecipe : owner.managedPlanRecipes.create;
  const recovery = recipe?.recoveryConstruction;
  if (target === undefined || driver === undefined || owned.check === undefined ||
      driver.targetCheck === undefined || owner.resources !== undefined ||
      owned.issueCapability !== undefined || recipe?.captureConstruction === undefined ||
      recovery === undefined || recovery.inputExtent !== undefined) return undefined;

  const captureCheck = selectInstalledEffectCredentialOperation(moon, recipe, 'capture-check');
  const resumeCheck = selectInstalledEffectCredentialOperation(moon, recipe, 'resume-check');
  const write = selectInstalledEffectCredentialOperation(moon, recipe, 'write');
  const confirmation = selectInstalledEffectCredentialOperation(moon, recipe, 'resume-confirm');
  if (captureCheck === undefined || captureCheck.perRow === false ||
      recipe.rowOperations[captureCheck.operationIndex]?.operation !== owned.check.operation ||
      resumeCheck === undefined || resumeCheck.perRow === false ||
      recipe.rowOperations[resumeCheck.operationIndex]?.operation !== owned.check.operation ||
      write === undefined || write.perRow === false) return undefined;
  const extent = recipe.memberOperations[recovery.operationIndex]?.extent;
  const physicalExtent = recipe.rowOperations[write.operationIndex]?.extent;
  const checkExtent = recipe.rowOperations[resumeCheck.operationIndex]?.extent;
  const confirmationExtent = confirmation === undefined ? undefined : recipe.rowOperations[confirmation.operationIndex]?.extent;
  if (extent === undefined || physicalExtent === undefined || checkExtent === undefined ||
      (driver.confirmation !== undefined && confirmationExtent === undefined)) return undefined;
  return {target, driver, extent, physicalExtent, checkExtent, confirmationExtent};
}

// Select the same checked named-Catalog recipe for startup, capture and
// saved application. The installed owner supplies the matching HTTP ports.
function adoptedCatalogRecovery(owner: Owner, kind: RegisteredCatalogMember['kind'],
  recipe = owner.managedPlanRecipes === undefined ? owner.managedPlanRecipe : owner.managedPlanRecipes[kind]) {
  const {owned, moon, installed} = owner;
  const {registeredCatalogHttp: http, recoverRegisteredCatalog: recover} = owned;
  const describeOperation = kind === 'delete' ? undefined : owned.describeOperation;
  const targeted = moon.clientEffectRowTargetsExisting(kind);
  const targetRead = targeted ? owned.targetRead : undefined;
  const targetOperation = targetRead?.operation;
  const targetSlot = targetRead?.slot;
  if (!installed.some(mapping => mapping.rules.some(rule => rule.effect_kind === kind)) ||
      !createTargetLoans.has(owner) || owned.recoveryEntry === undefined ||
      http === undefined || !http.secretPath || recover === undefined ||
      (targeted && (targetOperation === undefined || owned.observeTargets === undefined))) return undefined;
  const recoveryExtent = recipe?.recoveryConstruction?.inputExtent as
    ((preview: string, entries: readonly object[], member: number, quote?: unknown) => object) | undefined;
  const write = selectInstalledEffectCredentialOperation(moon, recipe, 'write');
  if (recipe === undefined || recoveryExtent === undefined || write === undefined) return undefined;
  const mutation = recipe.rowOperations[write.operationIndex];
  if (mutation === undefined) return undefined;
  const reads = borrowInstalledRegisteredCatalogReads(moon, recipe,
    {write: mutation.operation, describe: describeOperation, target: targetOperation, targetSlot});
  if (reads === undefined) return undefined;
  const describe = http.describe;
  if (kind === 'delete' ? reads.members.length !== 0 :
      reads.members.length === 0 || owned.describe === undefined || describe === undefined) return undefined;
  return {http, recover, recoveryExtent, reads, describe, describeOperation, write, mutation, recipe};
}

export function installedRowEffectAdoptedMappingAccess(adapter: object, captureCatalog = false) {
  const owner = rowInstallations.get(adapter);
  if (owner === undefined || !('connection' in owner)) return undefined;
  if (adoptedCreateRecovery(owner) === undefined &&
      (!captureCatalog || !installedEffectKinds(owner).some(kind =>
        isRegisteredCatalogMemberKind(kind) && adoptedCatalogRecovery(owner, kind) !== undefined))) return undefined;
  return installedRowEffectMappingAccess(adapter);
}

export function borrowInstalledRowEffectCreateTargets(adapter: object, input: CreateTargetInput) {
  const owner = rowInstallations.get(adapter);
  if (owner === undefined || !('connection' in owner)) fail('ForeignInstalledEffectOccurrence');
  const borrow = createTargetLoans.get(owner);
  if (borrow === undefined) fail('InstalledEffectCaptureConstructionUnavailable');
  return borrow.borrow(input);
}

type RegisteredCatalogMember = Readonly<{kind: 'create' | 'update' | 'upsert' | 'delete'; memberIndex: 0;
  effectId: string; resource: string; mapping: InstalledMapping}>;

function isRegisteredCatalogMemberKind(kind: string): kind is RegisteredCatalogMember['kind'] {
  return kind === 'create' || kind === 'update' || kind === 'upsert' || kind === 'delete';
}
type EffectHeaderPairs = readonly (readonly [string, string])[];
type RegisteredCatalogRead = Readonly<{
  path: string;
  headers?: EffectHeaderPairs;
  responseHeaders?: readonly string[];
  responsePreparation?: Readonly<{prepare(body: Uint8Array): readonly number[]; retire(): void}>;
  project(observation: SavedCreateReceipt['observation'], headers: EffectHeaderPairs): object;
}> & (Readonly<{method: 'GET'; body?: never}> | Readonly<{method: 'POST'; body: string}>);
export type RegisteredCatalogHttp = Readonly<{
  secretPath: string;
  write(request: unknown, current: () => void): Readonly<{method: string; path: string; body: string;
    headers?: EffectHeaderPairs; responseHeaders?: readonly string[]}>;
  describe?(resource: string, original: unknown, requests: readonly unknown[],
    scope: RegisteredCatalogReadScope): RegisteredCatalogRead;
  target(request: unknown, scope: RegisteredCatalogReadScope, original: unknown): RegisteredCatalogRead;
}>;

export type RegisteredCatalogReadScope = Readonly<{
  operation: string;
  slot?: string;
  resource: string;
  checksTarget: boolean;
}>;

type SavedRowsInput = Readonly<{
  member: SavedEffectMember;
  recovery: Readonly<{kind: string; observation_cid: string; wire: string}>;
  rows: readonly Readonly<{source_index: number; dispatch_key_cid: string}>[];
  signal: AbortSignal;
  afterValueWire(ordinal: number): string | undefined;
  previewWire: string;
  checkedPreview(): unknown;
  bindProfile(): SavedEffectProfileLoan | undefined;
  current(): boolean;
  reserveRecovery(extent: object, maxPreviewBytes: number): boolean;
}>;
export type SavedEffectRequest = Readonly<{
  logical_cid: string;
  request_cid: string;
  dispatch_key_cid: string;
  value_wire: string;
  selector_wire: string;
  body: string;
}>;
export type SavedEffectProfileLoan = Readonly<{
  profile: object;
  savedRequest(ordinal: number): SavedEffectRequest | undefined;
}>;
type SavedCreateHead = Readonly<{dispatchKeyCid: string; requestCid: string}>;
type SavedCreateReceipt = Readonly<{
  observation: Readonly<{useCid: string; statusCode: number; body: Uint8Array}>;
  headers?: EffectHeaderPairs;
}>;
function savedCreateProjection(projected: unknown) {
  const value = projected as {kind?: string; providerEvidence?: unknown; outcome?: unknown} | undefined;
  return {
    kind: value?.kind,
    providerEvidence: value?.providerEvidence,
    outcomeWire: value?.outcome === undefined ? undefined : canonicalJson(value.outcome),
  };
}
type SavedEffectMember = Readonly<{
  invocation_cid: string; effect_id: string; kind: string; binding_cid: string;
  capability_cid: string; target: string; mapping: string; mapping_cid: string;
}>;

// Native lends its authenticated Capture, Preview and keys in dispatch order.
// The saved Read funds this registered recovery extent and the actual
// Preview input before the first decode. The loan has no authority to send.
function borrowInstalledRowEffectSavedCreate(adapter: object, input: SavedRowsInput) {
  const owner = rowInstallations.get(adapter);
  if (owner === undefined || !('connection' in owner)) fail('ForeignInstalledEffectOccurrence');
  const {owned, bindingCid, connection, connectorRevision} = owner;
  const current = () => {
    if (!input.current()) fail('OriginalEffectTargetUnavailable');
  };
  current();
  const selectedPorts = adoptedCreateRecovery(owner);
  if (selectedPorts === undefined) fail('InstalledEffectRecoveryUnavailable');
  const {driver, target, extent, physicalExtent, checkExtent, confirmationExtent} = selectedPorts;
  const site = installedRowCredentialOperationSite(owner.site.credential);
  if (!('construction' in site) || site.construction === undefined) fail('InstalledEffectRecoveryUnavailable');
  const {authority} = site.construction.issuer;
  const credential = {scope: site.construction.scope, maxSecretBytes: site.construction.limits.maxSecretBytes,
    ca: site.credential.ca, resolveSecret: site.credential.resolveSecret, now: site.credential.now};
  const original = input.member;
  const count = input.rows.length;
  if (original.kind !== 'create' || original.binding_cid !== bindingCid ||
      count === 0 || count > owner.limits.maxRows ||
      !input.reserveRecovery(extent, owner.limits.preview.maxWireBytes)) {
    fail('InstalledEffectRecoveryUnavailable');
  }
  current();
  const profile = input.bindProfile();
  if (profile === undefined) fail('InstalledEffectRecoveryUnavailable');
  const mapping = owner.installed.find(candidate =>
    candidate.mappingCid === original.mapping_cid &&
    candidate.mappingRef === original.mapping && candidate.target === original.target &&
    candidate.rules.some(rule => rule.effect_kind === 'create'));
  if (mapping === undefined) fail('InstalledRowEffectMappingNotInstalled');
  const requestTags = new Array<string>(count);
  const changes = new Array<Readonly<{after: {value: unknown}}>>(count);
  for (const [ordinal, {source_index: sourceIndex, dispatch_key_cid: dispatchKeyCid}] of input.rows.entries()) {
    const valueWire = input.afterValueWire(ordinal);
    if (valueWire === undefined) fail('InstalledRowEffectContinuationMismatch');
    requestTags[sourceIndex] = dispatchKeyCid;
    changes[sourceIndex] = {after: {value: JSON.parse(valueWire)}};
  }
  const {kind, observation_cid: observationCid, wire} = input.recovery;
  const {requests: [restored]} = driver.recoverMemberRequests({
    members: [{kind: 'create', resource: mapping.resource}],
    body: {effects: [{changes}]},
    durable: {connectorRecovery: [{memberIndex: 0, kind, observationCid, wire}]},
    memberIndexes: [0], requestTags: [requestTags],
  });
  current();
  if (target.savedCapability(original, mapping, restored) !== original.capability_cid) {
    fail('InstalledRowEffectInstallationChanged');
  }
  const rows = input.rows.map(({source_index: sourceIndex}) => {
    const request = restored[sourceIndex], dispatchKeyCid = requestTags[sourceIndex];
    const projected = driver.projectRequest(request, dispatchKeyCid);
    if (projected.secretPath === undefined) fail('InstalledEffectCredentialSelectionUnavailable');
    return {request, projection: Object.freeze({
      ...projected, secretPath: projected.secretPath, authority, bindingCid, connection, connectorRevision, dispatchKeyCid,
    })};
  });
  const row = (rowIndex: number, head?: SavedCreateHead) => {
    current();
    const selected = rows[rowIndex];
    if (selected === undefined ||
        (head !== undefined && (head.dispatchKeyCid !== selected.projection.dispatchKeyCid ||
          head.requestCid !== selected.projection.requestCid))) fail('InvalidInstalledRowEffectDispatch');
    return selected;
  };
  const lendRead = (rowIndex: number, head: SavedCreateHead, projected: ReturnType<
    NonNullable<typeof driver.targetCheck>['projectRequest']>) => {
    const {projection} = row(rowIndex, head);
    const request = Object.freeze({...projected, secretPath: projection.secretPath});
    return {
      request,
      prepareExchange(grantCid: string) {
        return bindInstalledEffectHttpExchange(request, credential, grantCid, input.signal,
          () => { row(rowIndex, head); });
      },
    };
  };
  return Object.freeze({
    profile: profile.profile,
    physicalExtent,
    confirmationExtent,
    prepareMemberChecks() { return []; },
    rowChecks: [{
      physicalExtent: checkExtent,
      checksTarget: true,
      prepare(rowIndex: number, head: SavedCreateHead) {
        const selected = row(rowIndex, head), check = driver.targetCheck;
        if (check === undefined) fail('InstalledEffectRecoveryUnavailable');
        return Object.freeze({
          ...lendRead(rowIndex, head, check.projectRequest(selected.request)),
          projectResponse(receipt: SavedCreateReceipt & {accepted: boolean}) {
            row(rowIndex, head);
            check.projectResponse(selected.request, receipt);
            return {targetCurrent: true};
          },
        });
      },
    }],
    projectRequest: (rowIndex: number, head?: SavedCreateHead) => row(rowIndex, head).projection,
    prepareExchange(rowIndex: number, head: SavedCreateHead, grantCid: string) {
      const selected = row(rowIndex, head);
      return bindInstalledEffectHttpExchange(selected.projection, credential, grantCid, input.signal,
        () => { row(rowIndex, head); });
    },
    prepareConfirmation(rowIndex: number, head: SavedCreateHead, providerEvidence: unknown) {
      const selected = row(rowIndex, head), confirmation = driver.confirmation;
      if (confirmation === undefined || confirmationExtent === undefined) fail('InstalledEffectConfirmationPlanUnavailable');
      return Object.freeze({
        ...lendRead(rowIndex, head, confirmation.projectRequest(selected.request, providerEvidence)),
        physicalExtent: confirmationExtent,
        projectResponse(receipt: SavedCreateReceipt & {accepted: boolean}) {
          row(rowIndex, head);
          return savedCreateProjection(confirmation.projectResponse(selected.request, providerEvidence, receipt));
        },
      });
    },
    projectResponse(rowIndex: number, head: SavedCreateHead, receipt: SavedCreateReceipt) {
      const selected = row(rowIndex, head);
      if (receipt.observation.body.byteLength > selected.projection.maxResponseBytes) {
        fail('InstalledEffectRecoveryUnavailable');
      }
      return savedCreateProjection(owned.project({request: selected.request, ...receipt}));
    },
    close() { rows.length = 0; },
  });
}

export function borrowInstalledRowEffectSavedRows(adapter: object, input: SavedRowsInput) {
  const owner = rowInstallations.get(adapter);
  if (owner === undefined || !('connection' in owner)) fail('ForeignInstalledEffectOccurrence');
  const original = input.member;
  const {kind} = original;
  if (!isRegisteredCatalogMemberKind(kind)) return fail('InstalledEffectRecoveryUnavailable');
  const catalog = adoptedCatalogRecovery(owner, kind);
  if (kind === 'create' && catalog === undefined) return borrowInstalledRowEffectSavedCreate(adapter, input);
  if (catalog === undefined || original.binding_cid !== owner.bindingCid ||
      input.rows.length === 0 || input.rows.length > owner.limits.maxRows) fail('InstalledEffectRecoveryUnavailable');
  const {owned, moon, connection, connectorRegistration, connectorRevision} = owner;
  const {http, recover, recoveryExtent, reads, describe, write, mutation, recipe} = catalog;
  const mapping = owner.installed.find(candidate => candidate.mappingCid === original.mapping_cid &&
    candidate.mappingRef === original.mapping && candidate.target === original.target &&
    candidate.rules.some(rule => rule.effect_kind === kind));
  if (mapping === undefined) fail('InstalledRowEffectMappingNotInstalled');
  const member: RegisteredCatalogMember = {kind, memberIndex: 0,
    effectId: original.effect_id, resource: mapping.resource, mapping};
  const site = installedRowCredentialOperationSite(owner.site.credential);
  if (!('construction' in site) || site.construction === undefined) fail('InstalledEffectRecoveryUnavailable');
  const {authority} = site.construction.issuer;
  const credential = {scope: site.construction.scope, maxSecretBytes: site.construction.limits.maxSecretBytes,
    ca: site.credential.ca, resolveSecret: site.credential.resolveSecret, now: site.credential.now};
  const current = () => {
    if (!input.current()) fail('OriginalEffectTargetUnavailable');
  };
  current();
  const {kind: recoveryKind, observation_cid: observationCid, wire} = input.recovery;
  const recovery = {memberIndex: 0, kind: recoveryKind, observationCid, wire};
  const maxPreviewBytes = owner.limits.preview.maxWireBytes;
  if (!input.reserveRecovery(recoveryExtent(input.previewWire, [recovery], 0), maxPreviewBytes)) {
    fail('InstalledEffectRecoveryUnavailable');
  }
  const preview = input.checkedPreview();
  if (preview === undefined) fail('InstalledEffectRecoveryUnavailable');
  const profile = input.bindProfile();
  if (profile === undefined) fail('InstalledEffectRecoveryUnavailable');
  const rows = input.rows.map(({source_index: sourceIndex, dispatch_key_cid: dispatchKeyCid}) =>
    ({sourceIndex, dispatchKeyCid}));
  const {requestRows, observation} = recover({
    member, preview, invocationCid: original.invocation_cid, rows, recovery,
    savedRequest(ordinal) {
      current();
      return profile.savedRequest(ordinal);
    },
    reserveRecoveryInput(index, quote) {
      current();
      return index === 0 && (quote === undefined ||
        input.reserveRecovery(recoveryExtent(input.previewWire, [recovery], index, quote), maxPreviewBytes));
    },
  });
  if (requestRows.length !== rows.length) fail('InstalledRowEffectContinuationMismatch');

  const origin = credential.scope.resourceOrigin;
  const common = {connectorRegistration, resource: mapping.resource, origin, secretPath: http.secretPath,
    headers: [], responseHeaders: []};
  // The recipe funds request construction. The admitted DELETE Mapping has
  // no body, so its Native operation and transport share a zero body bound.
  const maxRequestBytes = kind === 'delete' ? 0 : write.maxRequestBytes;
  const requests = rows.map(({dispatchKeyCid, sourceIndex}, ordinal) => {
    const request = requestRows[ordinal];
    const requestCid = owned.requestCid(request);
    if (typeof requestCid !== 'string') fail('InstalledRowEffectContinuationMismatch');
    const projection = {...common, ...http.write(request, current), operation: mutation.operation, requestCid,
      dispatchKeyCid, authority, connection, connectorRevision, maxRequestBytes,
      maxResponseBytes: write.maxResponseBytes};
    return {sourceIndex, request, projection};
  });
  const row = (ordinal: number, head?: SavedCreateHead) => {
    current();
    const selected = requests[ordinal];
    if (selected === undefined ||
        (head !== undefined && (head.dispatchKeyCid !== selected.projection.dispatchKeyCid ||
          head.requestCid !== selected.projection.requestCid))) fail('InvalidInstalledRowEffectDispatch');
    return selected;
  };
  const readScope = ({resource, operation, slot, checksTarget}: InstalledRegisteredCatalogRead):
    RegisteredCatalogReadScope => Object.freeze({resource: resource ?? mapping.resource, operation, slot, checksTarget});
  const lendRead = (read: RegisteredCatalogRead, scope: RegisteredCatalogReadScope,
    slot: InstalledRegisteredCatalogRead['credential']) => {
    // Native treats this field as a body bound. The recipe retains the
    // header and exchange window separately.
    const request = {...common, resource: scope.resource, method: read.method, operation: scope.operation, path: read.path,
      headers: read.headers ?? common.headers,
      responseHeaders: read.responseHeaders ?? common.responseHeaders,
      ...(read.body === undefined ? {} : {body: read.body}),
      maxRequestBytes: read.body === undefined ? 0 : slot.maxRequestBytes,
      maxResponseBytes: slot.maxResponseBytes};
    const extent = slot.responseExtent as (bytes: number, body: Uint8Array, geometry?: readonly number[]) => object;
    return Object.freeze({
      request,
      prepareExchange(grantCid: string) {
        return bindInstalledEffectHttpExchange(request, credential, grantCid, input.signal, current);
      },
      projectResponse({observation: receipt, headers = []}: SavedCreateReceipt) {
        current();
        const preparation = read.responsePreparation;
        try {
          const geometry = preparation?.prepare(receipt.body);
          if (!input.reserveRecovery(extent(receipt.body.byteLength, receipt.body, geometry), maxPreviewBytes)) {
            fail('InstalledEffectRecoveryUnavailable');
          }
          return read.project(receipt, headers);
        } finally {
          preparation?.retire();
        }
      },
    });
  };
  return Object.freeze({
    profile: profile.profile,
    physicalExtent: mutation.extent,
    confirmationExtent: undefined,
    prepareMemberChecks() {
      current();
      return reads.members.map(read => {
        if (describe === undefined) fail('InstalledEffectRecoveryUnavailable');
        const scope = readScope(read), slot = read.credential;
        return {...lendRead(describe(mapping.resource, observation, requestRows, scope), scope, slot),
          physicalExtent: recipe.memberOperations[slot.operationIndex].extent};
      });
    },
    rowChecks: reads.rows.map(read => {
      const scope = readScope(read), slot = read.credential;
      return {
        physicalExtent: recipe.rowOperations[slot.operationIndex].extent,
        checksTarget: scope.checksTarget,
        prepare(ordinal: number, head: SavedCreateHead) {
          const selected = row(ordinal, head);
          return lendRead(http.target(selected.request, scope, observation), scope, slot);
        },
      };
    }),
    projectRequest: (ordinal: number, head?: SavedCreateHead) => row(ordinal, head).projection,
    prepareExchange(ordinal: number, head: SavedCreateHead, grantCid: string) {
      const selected = row(ordinal, head);
      return bindInstalledEffectHttpExchange(selected.projection, credential, grantCid, input.signal,
        () => { row(ordinal, head); });
    },
    prepareConfirmation(_ordinal: number, _head: SavedCreateHead, _evidence: unknown): never {
      fail('InstalledEffectConfirmationPlanUnavailable');
    },
    projectResponse(ordinal: number, head: SavedCreateHead, receipt: SavedCreateReceipt) {
      const selected = row(ordinal, head);
      if (receipt.observation.body.byteLength > selected.projection.maxResponseBytes) {
        fail('InstalledEffectRecoveryUnavailable');
      }
      return savedCreateProjection(owned.project({memberIndex: 0, rowIndex: selected.sourceIndex,
        preview, request: selected.request, ...receipt}));
    },
    close() { requests.length = 0; },
  });
}

function createRowEffectStage(owners: readonly [Owner], environmentWire: string): SingleStage;
function createRowEffectStage(owners: readonly Owner[], environmentWire: string,
  routes: readonly Route[], retainedLimits: Limits): RoutedStage;
function createRowEffectStage(owners: readonly Owner[], environmentWire: string,
  routes?: readonly Route[], retainedLimits?: Limits): SingleStage | RoutedStage {
  // Common runtime and limits were independently compared for
  // every retained owner before a composed stage can be constructed.
  const {moon} = owners[0];
  const limits = retainedLimits ?? owners[0].limits;
  const readManagedShape = moon.clientProgramInstalledEffectManagedPlanShape;
  const runLimits = createInstalledRowEffectRunLimits({moon, readManagedShape, limits, owners, fail});
  const recipes = owners.flatMap(owner => owner.managedTargetPlanRecipes !== undefined ? []
    : owner.managedPlanRecipes === undefined ? [owner.managedPlanRecipe] : Object.values(owner.managedPlanRecipes));
  let controlEntryBytes = installedEffectSavedControlEntryLimit(recipes);
  let controlResponseBytes = installedEffectSavedControlResponseLimit(recipes);
  for (const owner of owners) {
    const prepared = owner.managedTargetPlanRecipes;
    if (prepared === undefined) continue;
    controlEntryBytes = Math.max(controlEntryBytes, prepared.maxEntryBytes);
    controlResponseBytes = Math.max(controlResponseBytes, prepared.maxResponseBytes);
  }
  const controlRecipes = new Map(recipes.map(recipe => [recipe,
    installedEffectRecipeForControlEntryLimit(recipe, controlEntryBytes, controlResponseBytes)]));
  const singular = routes === undefined ? owners[0] : undefined;
  const assertPrepared = ({moon: runMoon, compilation}: {moon?: unknown; compilation?: unknown}) => {
    if (singular !== undefined) return;
    if (runMoon !== moon || compilation === undefined) fail('InstalledEffectSetOwnerMismatch');
    const program = JSON.parse(moon.clientProgramEffectCompilationPlanWire(compilation))
        .execution_material?.program as Readonly<{stages?: readonly Readonly<{inputs?: object; steps?: readonly object[]}>[]}> | undefined;
    const stage = program?.stages?.[0];
    // Routed UPDATE uses the existing checked Source/Model capture and the
    // member-scoped original-request recovery below. CREATE retains its
    // existing source-free profile; neither path admits multiple stages here.
    const update = routes!.every(route => route.descriptor.kind === 'update');
    if (program?.stages?.length !== 1 || stage === undefined ||
        !Array.isArray(stage.steps) || stage.steps.length === 0 ||
        (!update && (Object.keys(stage.inputs ?? {}).length !== 0 ||
          stage.steps.some(step => !Object.hasOwn(step, 'values'))))) {
      fail('InstalledEffectSetOwnerMismatch');
    }
  };
  const ownerOf = (member: object): Owner => {
    const owner = memberInstallations.get(member);
    if (owner === undefined || !owners.includes(owner)) fail('ForeignInstalledEffectOccurrence');
    return owner;
  };
  const targetPlanOf = (member: RowMember, owner: TargetOwner) => {
    if ((owner as Owner).managedTargetPlanRecipes === undefined) return undefined;
    const plan = (owner as Owner).managedTargetPlanRecipes!.byMapping[(member as Extract<RowMember, {mapping: object}>).mapping?.mappingCid];
    const mapping = (member as Extract<RowMember, {mapping: object}>).mapping;
    if (plan === undefined || !mapping.rules.some(rule =>
      rule.effect_kind === member.kind && rule.permissions?.includes(plan.writeOperation)) ||
      (plan.targetReadOperation === undefined) !== (member.kind === 'create')) {
      fail('ForeignInstalledEffectOccurrence');
    }
    return plan;
  };
  const recipeOf = (member: RowMember) => {
    const owner = ownerOf(member), target = targetPlanOf(member, owner);
    if (target !== undefined) return controlEntryBytes > target.entryLimit ||
      controlResponseBytes > target.responseLimit ? target.fallback : target.recipe;
    const recipe = owner.managedPlanRecipes === undefined
      ? owner.managedPlanRecipe : owner.managedPlanRecipes[member.kind];
    return controlRecipes.get(recipe);
  };
  const projectOwnedResponse = (member: RowMember, facts: object, construction: ControlWork | undefined): ReturnType<RouteControls['projectOwnedResponse']> => {
    const {owned} = ownerOf(member);
    const method = owned.project;
    if (construction === undefined) return Reflect.apply(method, owned, [facts]);
    const selected = recipeOf(member)?.projectConstruction;
    return selected !== undefined && selected.receiver === owned && selected.method === method
      ? construction(owned, method, [facts], selected.capacity)
      : construction(owned, method, [facts]);
  };
  const retainMember = <Value extends object,>(owner: object, member: Value): Readonly<Value> => {
    const retained = Object.freeze(member);
    memberInstallations.set(retained, owner as Owner);
    return retained;
  };
  const {bindRunResources, resourceFields, selectionFence} = createInstalledRowEffectRunControls<Owner>({
    owners, ownerOf, fail, selectionChanged,
    requireSynchronousEffectResource, validateOwnerSelections, assertUpdateTargetSelectionMembersCurrent,
  });
  const {selectOwner, scopes, permissionsOf, membersOf, prepareManagedPlan} = createInstalledRowEffectMembers<Owner>({
    moon, limits, owners, singular, routes, installedEffectKinds, retainMember, ownerOf,
    assertPrepared, installedRowEffectUnit, recipeOf, fail,
  });
  const effect = effectApplicationControl(moon as unknown as Parameters<typeof effectApplicationControl>[0]);
  const memberDispatch = (runInvocationCid: string, member: RowMember) => cid({
    version: ownerOf(member).profile.dispatch, run_invocation_cid: runInvocationCid,
    effect_id: member.effectId});
  const recoveryCid = (member: RowMember, dispatch: string) => cid({version: ownerOf(member).profile.recovery,
    dispatch_request_cid: dispatch});

  const targeted = moon.clientEffectRowTargetsExisting;
  const {entryOf, requestEntry, requestsOf} = createInstalledRowEffectRequests({
    ownerOf, cidPattern, admitRequestFacts: moon.clientEffectRequestFactsAdmit,
    matchesMappedRequest: createInstalledMappedRequestMatch(moon),
    resourceFields, commandContentRow, fail,
  });

  const {admitCapability, routeOf} = createInstalledRowEffectCapability<RowMember>({
    moon, ownerOf, recipeOf, cid, cidPattern, CAPABILITY_VERSION, contractCidOf, installedEffectWriteOperation, fail,
  });
  const readDecision = createInstalledRowEffectReadDecision({ownerOf});
  const checkSubject = (runInvocationCid: string, member: RowMember) => cid({
    version: ownerOf(member).profile.targetCheck, run_invocation_cid: runInvocationCid,
    effect_id: member.effectId});

  const prepareCredentialOperation = createInstalledRowEffectPhysicalOperation<RowMember>({
    moon, recipeOf, fail, installedRowCredentialOperationSite, prepareInstalledRowCaptureChild, prepareInstalledEffectCredentialChild,
  });
  const managedReadChild = createInstalledRowEffectReadChild<RowMember>({moon, ownerOf, recipeOf, requireSynchronousEffectResource, fail});
  const {describeMember, checkRows, observeRows} = createInstalledRowEffectReadOperations<RowMember>({
    moon, ownerOf, requestValidation: ownRuntimeRequestValidation(moon), recipeOf, managedReadChild,
    resourceFields, readDecision, sameValue, cidPattern, fail,
  }) as ReturnType<typeof createInstalledRowEffectReadOperations<RowMember>> &
    Pick<CaptureControls, 'describeMember' | 'checkRows' | 'observeRows'>;

  const decideTargetRead = createInstalledRowEffectTargetAuthorization<RowMember>({ownerOf, targetPlanOf, recipeOf, fail});

  const {scopeKey, commitDecisions, admitRow, admitCommittedRow, matchesPreview, matchesRequest} = createInstalledRowEffectCommit<RowMember>({
    moon, effect, ownerOf, fail,
  });

  const physicalRoute = createInstalledRowEffectPhysicalRoute<RowMember>({
    moon, recipeOf, ownerOf, fail, guarded, decideTargetRead, describeMember, resourceFields, checkRows,
    observeRows, admitCapability, routeOf, readDecision, commitDecisions, admitCommittedRow, scopeKey,
    admitRow, installedEffectWriteOperation, permissionsOf, projectOwnedResponse,
  }) as ReturnType<typeof createInstalledRowEffectPhysicalRoute<RowMember>> & CaptureControls['physicalRoute'];

  const {basePreflight, continuationOf} = createInstalledRowEffectPreviewContext<RowMember, Owner>({
    moon, contractCidOf, guarded, singular, ROUTING_VERSION, ownerOf, installationFacts,
  });
  const footprintOf = createInstalledRowEffectFootprint<RowMember>({
    ownerOf, recipeOf, footprintKinds, cidPattern, text, cid, contractCidOf, fail,
  });
  const authorPreview = createInstalledRowEffectPreview<Member>({moon, permissionsOf, pendingCid, fail});

  const {orderedSourceIndexes, claimsOf} = createInstalledRowEffectClaims<RowMember>({effect, moon, limits, ownerOf, recoveryCid, fail});

  const captureStage = createInstalledRowEffectCaptureStage({
    moon, fail, ownerOf, runLimits, prepareCredentialOperation, recipeOf, singular, cid, exportLimits,
    preparePinnedEffectSourceSet, guarded, targeted, checkSubject, decideTargetRead, describeMember,
    commandContentBorrower, resourceFields, prepareInstalledCreateRows, commandContentRow, requestEntry, requestsOf,
    observeRows, checkRows, admitCapability, footprintOf, retainPinnedEffectDependencyPayloads, authorPreview,
    matchesPreview, effect, preparePinnedEffectSourceHoldings, claimsOf, physicalRoute,
    orderedSourceIndexes, basePreflight, scopes, continuationOf,
  });

  const capture = createInstalledRowEffectCaptureEntry<Member, CaptureInput['control'],
    CaptureInput['plan'] & Parameters<Parameters<typeof createInstalledRowEffectCaptureEntry>[0]['captureStage']>[0]['plan'],
    CapturedStage>({
    moon, assertPrepared, installedRowEffectUnit, membersOf, runLimits, bindRunResources, selectionFence,
    memberDispatch, captureStage, fail,
  });
  // The capture stage selects the Journal form when given its retention port.
  const prepareCaptured = capture as RoutedStage['prepareCaptured'];

  const recoveredMembers = createInstalledRowEffectRecoveredMembers<InstalledMapping, InstalledCommand, Owner>({
    singular, selectOwner, sameValue, installationFacts, selectionChanged, installedEffectKinds, retainMember, fail,
  });

  const {validateRecoveredEntries, recoveredEntries} = createInstalledRowEffectRecoveryEntries<RowMember, Owner>({
    owners, singular, ownerOf, orderedSourceIndexes, resourceFields, entryOf, matchesRequest, fail,
  });

  const prepareRecoveredEntries = createInstalledRowEffectRecoveryBacking<RowMember>({
    moon, recipeOf, ownerOf, sameValue, prepareInstalledEffectRequestChild, recoveredEntries, validateRecoveredEntries, fail,
  });

  const prepareRecovered = createInstalledRowEffectRecovery<RowMember, Owner>({
    moon, localContractLimits, ROUTING_VERSION, singular, owners, ownerOf, text, selectionChanged, runLimits, readDecision,
    recoveredMembers, bindRunResources, selectionFence, memberDispatch, effect, prepareCredentialOperation,
    prepareRecoveredEntries, admitCapability, orderedSourceIndexes, physicalRoute, projectOwnedResponse,
    basePreflight, scopes, resourceFields, fail,
  });

  if (singular === undefined) {
    const adapter = Object.freeze({environmentWire, assertPrepared, prepareManagedPlan,
      prepareCaptured, prepareRecovered});
    rowInstallations.set(adapter, Object.freeze([...owners]));
    return adapter;
  }
  const {installed, installedCommands, connectorId, bindingCid,
    connectorRegistration, connectorRevision, connection, site, sourceInitialization} = singular;
  const borrowCreateTarget = (input: CreateTargetInput): CreateTargetLoan => {
    const {prepared, identity, compilation, managed, plan, invocation, signal, current: assertOriginal} = input;
    let proposalRows: CreateTargetInput['proposals'] | undefined = input.proposals;
    const current = (): undefined => {
      signal.throwIfAborted();
      if (assertOriginal() !== true) fail('OriginalEffectTargetUnavailable');
      signal.throwIfAborted();
    };
    current();
    type ControlRun = Parameters<typeof prepareInstalledEffectControlConstruction>[0];
    type ManagedEffect = NonNullable<CaptureInput['managedEffect']>;
    const runtime = moon as Runtime & ControlRun['runtime'] & ManagedEffect['runtime'] & Readonly<{
      clientProgramInstalledEffectManagedOperationPlan?: ControlRun['readPlan'];
    }>;
    const readPlan = runtime.clientProgramInstalledEffectManagedOperationPlan;
    if (compilation === undefined || typeof readPlan !== 'function' ||
        checked(readPlan(managed, prepared, identity)) !== plan) {
      fail('ForeignInstalledEffectManagedRun');
    }
    const run = {runtime, value: managed, prepared, request: identity, operationPlan: plan, readPlan};
    const controlConstruction = prepareInstalledEffectControlConstruction(run);
    const managedEffect = Object.assign(run, {controlConstruction,
      retireControlConstruction: controlConstruction.retire});
    const bounds = runLimits(managedEffect);
    // The original checked Effect compilation supplies member order.
    const unit = installedRowEffectUnit(moon, compilation);
    const members = membersOf(prepared, unit, bounds.maxMembers);
    if (members.length !== 1 || proposalRows.length < 1 || proposalRows.length > bounds.maxRowsPerMember) {
      fail('InstalledEffectProgramMismatch');
    }
    const [member] = members;
    const owner = ownerOf(member);
    const {owned, resources, connection: targetConnection} = owner;
    const recipe = recipeOf(member), capture = recipe?.captureConstruction;
    if (resources !== undefined || recipe === undefined || capture === undefined ||
        recipe.physicalWrite !== undefined) fail('InstalledEffectCaptureConstructionUnavailable');
    const {kind} = member;
    if (kind !== 'create' && kind !== 'update' && kind !== 'upsert' && kind !== 'delete') fail('InstalledEffectProgramMismatch');
    const targetedMember = targeted(kind);
    const catalog = adoptedCatalogRecovery(owner, kind, recipe);
    let lendLocalDescribe: InstalledEffectLocalDescribeLoan | undefined;
    if (catalog !== undefined) {
      const write = installedEffectWriteOperation(owned, member, owner.updateWriteSlot);
      const lend = input.lendLocalDescribe;
      const mapping = owner.installed.find(candidate => candidate === member.mapping);
      if (mapping === undefined || write !== catalog.mutation.operation) {
        fail('InstalledEffectCaptureConstructionUnavailable');
      }
      if (catalog.describeOperation !== undefined) {
        if (typeof lend !== 'function') fail('InstalledEffectCaptureConstructionUnavailable');
        lendLocalDescribe = (resource, account, configuration, scope) => {
          if (resource !== mapping.resource) return undefined;
          return lend(resource, mapping.target, mapping.mappingCid, account, configuration, scope);
        };
      }
    } else if (targetedMember || owned.check === undefined ||
        selectInstalledEffectCredentialOperation(moon, recipe, 'capture-check') === undefined) {
      fail('InstalledEffectCaptureConstructionUnavailable');
    }
    const runInvocationCid = moon.strategyPublicationContractIdentity(invocation);
    if (!cidPattern.test(runInvocationCid)) fail('InstalledEffectProgramMismatch');
    const dispatchRequestCid = memberDispatch(runInvocationCid, member), dispatches = [dispatchRequestCid];
    const requestChildren: Parameters<typeof prepareInstalledRowCaptureChild>[0]['children'] = [];
    const rowsOf: Parameters<typeof createInstalledRowEffectCaptureRows<Member>>[0]['rowsOf'] = [];
    const observations: Parameters<typeof createInstalledRowEffectCaptureRows<Member>>[0]['observations'] = [];
    let observed: Readonly<{description: Awaited<ReturnType<typeof describeMember>>;
      entries: Parameters<typeof finalizeCapturedEffectMemberRequests>[0]['requests']}> | undefined;
    let started = false, running = false, closing = false;
    const retireRequestAliases = () => {
      if (running) return false;
      rowsOf.length = 0;
      observations.length = 0;
      proposalRows = undefined;
      observed = undefined;
      return true;
    };
    const assertCurrent = () => {
      if (closing) fail('OriginalEffectTargetUnavailable');
      return current();
    };
    const physicalOperations: Parameters<typeof checkRows>[0]['physicalOperations'] =
      facts => prepareCredentialOperation({...facts, managedEffect, requestChildren, retireRequestAliases});
    const read = {runInvocationCid, signal, assertCurrent, physicalOperations, controlConstruction, operationPhase: 'capture'};
    const releaseControl = publicationCleanupControl(moon as unknown as Parameters<typeof publicationCleanupControl>[0]);
    let cleanup: CompletedRunPublicationError['cleanupHandle'];
    const release = async () => {
      if (cleanup !== undefined) {
        await cleanup.retry?.();
        const status = cleanup.status();
        if (!('pending' in status) || status.pending) return false;
      } else {
        const returned = new Error('InstalledEffectTargetRelease');
        try { await releaseInstalledRowCapture({children: requestChildren, control: releaseControl}, returned); }
        catch (error) {
          if (error instanceof CompletedRunPublicationError && error.cleanupHandle !== undefined) {
            cleanup = error.cleanupHandle;
          }
          if (error !== returned) throw error;
        }
      }
      cleanup = undefined;
      requestChildren.length = 0;
      return controlConstruction.retire();
    };
    let closingFlight: Promise<boolean> | undefined;
    return Object.freeze({
      async observe() {
        if (started || proposalRows === undefined) fail('OriginalEffectTargetUnavailable');
        started = running = true;
        // The common capture lends the already funded ordered proposal wires.
        const proposals = [proposalRows];
        try {
          assertCurrent();
          const targetRead = targetedMember ? await decideTargetRead({member, runInvocationCid, dispatchRequestCid,
            subjectCid: checkSubject(runInvocationCid, member), rowCount: proposals[0].length,
            signal, assertCurrent, controlConstruction}) : undefined;
          const description = catalog !== undefined && catalog.reads.members.length === 0 ? undefined
            : await describeMember({...read, member, dispatchRequestCid, label: 'preview-0',
              approval: targetRead?.approval, maxRows: proposals[0].length,
              ...(catalog === undefined ? {} : {preparationCurrent: assertCurrent, lendLocalDescribe})});
          assertCurrent();
          const {constructRows} = createInstalledRowEffectCaptureRows({
            member, index: 0, owned, description, moon, proposals, limits: bounds,
            recipeOf, managedEffect, prepared, identity, read: targetRead, controlConstruction,
            runInvocationCid, dispatches, signal, assertCurrent, resourceFields, physicalOperations, guarded, targeted,
            requestChildren, rowsOf, observations, prepareInstalledCreateRows, commandContentRow, requestEntry, requestsOf,
            observeRows, retireRequestAliases, fail,
          });
          const extent = capture.inputExtent as ((rows: typeof proposals[number]) => SynchronousRuntimeData) | undefined;
          await prepareInstalledRowCaptureChild({children: requestChildren, assertCurrent, signal,
            create: () => prepareInstalledEffectCaptureChild({run: managedEffect, memberIndex: member.memberIndex,
              perRow: false, rowIndex: 0, operationIndex: capture.operationIndex,
              operation: recipe.memberOperations[capture.operationIndex].operation!,
              ...(extent === undefined ? {} : {inputExtent: () =>
                controlConstruction(undefined, extent, [proposals[0]])}),
              construct: constructRows, requestsRetired: retireRequestAliases})});
          const rows = rowsOf[0];
          if (!Array.isArray(rows)) fail('InstalledEffectCaptureConstructionUnavailable');
          const entries = rows.map(row => row.entry);
          if (catalog === undefined) {
            await checkRows({...read, members, dispatches, entries: [entries],
              subjectOf: selected => checkSubject(runInvocationCid, selected)});
          }
          assertCurrent();
          const capability = admitCapability(member, entries, description, runInvocationCid, dispatchRequestCid, controlConstruction);
          const footprint = footprintOf(member, entries, controlConstruction);
          observed = {description, entries};
          return Object.freeze({
            descriptor: Object.freeze({effectId: member.effectId, stageIndex: member.stageIndex,
              memberIndex: member.memberIndex, resource: member.resource}),
            dispatchRequestCid, bindingCid, connection: targetConnection, approval: approvalOf(member),
            permissions: Object.freeze(permissionsOf(member)),
            capabilityCid: capability.identity, footprint,
            footprintWire: controlConstruction(undefined, JSON.stringify, [footprint]),
            rows: Object.freeze(rows.map(row => {
              if (!targetedMember) {
                // Named-Catalog CREATE maps Result fields to provider fields.
                // Approve and retain the checked write values used by recovery.
                const proposalWire = catalog === undefined ? row.proposalWire! : controlConstruction(undefined,
                  () => JSON.stringify({state: 'present', value: row.entry.value}), []);
                return Object.freeze({identity: row.identity, value: row.entry.value,
                  requestCid: row.entry.requestCid, identityWire: row.identityWire!, proposalWire});
              }
              if (!(kind === 'upsert' && row.state === 'absent') &&
                  (row.state !== 'present' || row.versionCid === undefined)) {
                fail('ForeignInstalledRowEffectObservation');
              }
              return controlConstruction(undefined, () => Object.freeze({identity: row.entry.target,
                value: row.entry.value, requestCid: row.entry.requestCid,
                identityWire: JSON.stringify(row.entry.target),
                proposalWire: kind === 'delete' ? 'null' : JSON.stringify({state: 'present', value: row.entry.value}),
                ...(row.state === 'absent' ? {} :
                  {beforeWire: JSON.stringify(row.before), versionCid: row.versionCid})}), []);
            })),
          });
        } finally {running = false;}
      },
      async retainRecovery(keys) {
        if (running || observed === undefined) return fail('InstalledEffectRecoveryUnavailable');
        const {description, entries} = observed;
        observed = undefined;
        running = true;
        try {
          assertCurrent();
          const finalized = await finalizeCapturedEffectMemberRequests({
            member, owned, recipe, managedEffect, moon, prepared, identity, requests: entries,
            keys, dispatchKeyCid: effect.dispatchKeyCid, requestChildren, requestEntry,
            retireRequestAliases, assertCurrent, signal, fail,
          });
          assertCurrent();
          return controlConstruction(undefined, () => {
            if (catalog !== undefined && keys.length !== finalized.length) fail('InstalledEffectRecoveryUnavailable');
            const value = owned.recoveryEntry?.({member, current: description, entries: finalized,
              ...(catalog === undefined ? {} : {registeredRequestTags: keys.map(effect.dispatchKeyCid)})});
            if (value === undefined || typeof value.kind !== 'string' ||
                typeof value.observationCid !== 'string' || typeof value.wire !== 'string') {
              return fail('InstalledEffectRecoveryUnavailable');
            }
            return {kind: value.kind, observationCid: value.observationCid, wire: value.wire};
          }, []);
        } finally {running = false;}
      },
      close() {
        if (running) return Promise.resolve(false);
        closing = true;
        retireRequestAliases();
        closingFlight ??= Promise.resolve().then(release).finally(() => { closingFlight = undefined; });
        return closingFlight;
      },
    });
  };
  createTargetLoans.set(singular, {
    borrow: borrowCreateTarget,
    savedCapability(original, mapping, requests) {
      const member = retainMember<RowMember>(singular, {kind: 'create', effectId: original.effect_id,
        memberIndex: 0, mapping, resource: mapping.resource});
      const entries = requests.map(request => ({request, requestCid: singular.owned.requestCid(request)}));
      return admitCapability(member, entries, undefined, original.invocation_cid,
        memberDispatch(original.invocation_cid, member)).identity;
    },
  });
  let constructionClosed = false;
  const adapter = Object.freeze({
    environmentWire,
    connectorBindings: Object.freeze([Object.freeze({connectorId,
      bindingCid})]),
    connectorRegistration, connectorRevision, connection,
    mappings: Object.freeze(installed.map(mapping => Object.freeze({
      resource: mapping.resource, target: mapping.target,
      mappingRef: mapping.mappingRef, mappingCid: mapping.mappingCid}))),
    commands: Object.freeze(installedCommands.map(command => Object.freeze({
      resource: command.resource, target: command.target,
      commandRef: command.commandRef, commandCid: command.commandCid}))),
    effectSelectors: Object.freeze([...installed.flatMap(mapping =>
      [...new Set(installedEffectKinds(singular))].filter(kind =>
        mapping.rules.some(rule => rule.effect_kind === kind)).map(kind =>
        Object.freeze({kind: kind as Exclude<Member['kind'], 'command'>, target: mapping.target,
          mappingRef: mapping.mappingRef, mappingCid: mapping.mappingCid}))),
    ...(!installedEffectKinds(singular).includes('command') ? [] : installedCommands.map(command =>
      Object.freeze({kind: 'command', target: command.target,
        commandRef: command.commandRef, commandCid: command.commandCid})))]),
    prepareManagedPlan, prepareCaptured, prepareRecovered,
    close() {
      const observed = site.close();
      if (sourceInitialization === undefined) return observed;
      return Promise.resolve(observed).then(value => {
        if (value === false) fail('InstalledEffectSiteCleanupPending');
        if (!constructionClosed) {
          closeInstalledSourceConstruction(sourceInitialization, adapter);
          constructionClosed = true;
        }
        return value;
      });
    },
  });
  rowInstallations.set(adapter, singular);
  return adapter;
}
