import {invokeDeclaredRowUpdate} from '../host-common/owned-invocation-context.mjs';
import {canonicalJson as canonicalValueJson} from '../../packages/sdk/host-port.mjs';
import {checked} from '../host-common/runtime-result.mjs';
import {runtimeField, runtimeIsError, runtimeUnboxedReferenceOption} from '../host-common/compiler-binding.generated.mjs';
import type {RunJournalEffectRecovery} from './installed-row-effect-recovery.mjs';
import {captureClaimedEffectResponse} from './effect-physical-dispatch.mjs';

import type {NodeValuesJournal} from './client-values-journal-bootstrap.mjs';
import type {bindNodeJournalReadFunding} from './result-access.mjs';
import type {ControlWork, prepareInstalledEffectControlConstruction} from './installed-effect-plan.mjs';
import {selectInstalledEffectWriteBranch} from './installed-effect-recipe.mjs';
import type {InstalledEffectPlanRecipe} from './installed-effect-recipe.mjs';
import type {openEffectLedger} from './effect-ledger.mjs';
import type {EffectDispatchClaim} from './effect-physical-dispatch.mjs';
import type {createInstalledRowEffectCommit} from './installed-row-effect-commit.mjs';
import type {createInstalledRowEffectCapability, createInstalledRowEffectReadDecision,
  createInstalledRowEffectTargetAuthorization} from './installed-row-effect-authorization.mjs';
import type {createInstalledRowEffectPhysicalOperation, createInstalledRowEffectReadOperations} from './installed-row-effect-physical-read.mjs';

type Awaitable<Value> = Value | PromiseLike<Value>;
type Current = () => undefined;
type MemberRef = Readonly<{resource: string; memberIndex: number}> & (
  Readonly<{kind: 'command'; command: object}>
  | Readonly<{kind: 'create' | 'update' | 'upsert' | 'delete'; mapping: Readonly<{approval?: string}>}>);
type Entry = Readonly<{request: unknown; requestCid: string; value?: unknown; target: unknown}>;
type PreviewRow = Readonly<{
  row_preview_cid: string; before: Readonly<{state: string}>; target_guard?: Readonly<{state: string}>;
  target_row_identity?: unknown; intended_changes?: Readonly<{value?: unknown}>; after?: Readonly<{value?: unknown}>;
}>;
type ObservedPreflight = Readonly<{observedRows: readonly string[]}>;
type ClaimField = keyof EffectDispatchClaim;
type Ledger = ReturnType<typeof openEffectLedger>;
type RefusedClaim = Extract<ReturnType<Ledger['claimDispatch']>, {claimed: false}>;
type UpdateSlot = Parameters<typeof invokeDeclaredRowUpdate>[3] & Readonly<{operationIndex: number}>;
type UpdateDeclaration = Parameters<typeof invokeDeclaredRowUpdate>[0];
type CredentialInvocation = Parameters<typeof invokeDeclaredRowUpdate>[1];
type ReadAuthorization<Member extends MemberRef> = ReturnType<typeof createInstalledRowEffectTargetAuthorization<Member>>;
type ReadPorts<Member extends MemberRef> = ReturnType<typeof createInstalledRowEffectReadOperations<Member>>;
type CommitPorts<Member extends MemberRef> = Pick<ReturnType<typeof createInstalledRowEffectCommit<Member>>,
  'scopeKey' | 'commitDecisions' | 'admitRow' | 'settle'>;
type CapabilityPorts<Member extends MemberRef> = ReturnType<typeof createInstalledRowEffectCapability<Member>>;
type Grant = Readonly<Record<string, unknown> & {then?: never}>;
type GrantFacts = Readonly<{
  operation: string; decision: unknown; resource: string; runInvocationCid: string; dispatchRequestCid: string;
}>;
type Site = Readonly<{
  credential?: unknown; callResource?: unknown;
  issueReadGrant(facts: GrantFacts & Readonly<{maxUses: number}>): Grant;
  issueEffectGrant(facts: GrantFacts & Readonly<{subjectCid: string}>): Grant;
}>;
type Hook = Readonly<{resource: string; operation: string; receiver: object; request: (...args: never[]) => unknown}>;
type GrantControl = ControlWork & Partial<Pick<ReturnType<typeof prepareInstalledEffectControlConstruction>, 'grant'>>;
type Physical = Readonly<{observation?: Readonly<{useCid?: unknown; statusCode?: unknown; body?: unknown}>; headers?: unknown}>;
type Projection = Readonly<{kind?: string; providerEvidence?: unknown; outcome?: Readonly<{state?: string}>}>;
type Driver = Readonly<{
  writeOperation?(member: unknown): unknown;
  operation?: unknown;
  recheckRequests?(facts: object): Awaitable<unknown>;
  send(facts: object): Awaitable<Physical>;
}> & Partial<UpdateDeclaration>;
type Owner = Readonly<{
  installed: readonly object[]; installedCommands: readonly object[]; owned: Driver; site: Site;
  beforeSendCheck?: Hook; responseConfirmation?: Hook; updateWriteSlot?: UpdateSlot;
}>;
type PhysicalOperation<Member extends MemberRef> = (
  facts: Parameters<ReturnType<typeof createInstalledRowEffectPhysicalOperation<Member>>>[0],
) => unknown;
type RouteInput<Member extends MemberRef> = Readonly<{
  members: readonly Member[]; entries: readonly (readonly Entry[])[] | undefined;
  previewRows: readonly (readonly PreviewRow[])[] | undefined; runInvocationCid: string; dispatches: readonly string[];
  subjectCid: string; applyPreview: unknown;
  targetReads?: Parameters<ReadAuthorization<Member>>[0]['targetReads']; assertCurrent?: Current;
  dispatchIndexes: readonly (readonly number[])[]; physicalOperations?: PhysicalOperation<Member>;
  controlConstruction?: GrantControl; operationPhase?: string;
}>;
type ConfirmationInput = Readonly<{
  memberIndex: number; rowIndex: number; projected: Projection | undefined; current: unknown; signal?: AbortSignal;
}>;
type ConfirmationPhase = 'apply-confirm' | 'resume-confirm';
export type EffectTargetMemberRuntime = Readonly<{
  clientReadEffectTargetMembers<Member, Decision>(count: number, select: (index: number) => Member,
    authorize: (member: Member, index: number) => Promise<Decision>,
    observe: (member: Member, decision: Decision, index: number) => Promise<void>): Promise<void>;
}>;
type ConfirmationRuntime = EffectTargetMemberRuntime & Readonly<{
  clientStartEffectResponseConfirmation(hook: Hook | undefined, projection: Projection | undefined, phase: string,
    start: (hook: Hook, projection: Projection, requirePhase: () => ConfirmationPhase,
      adopt: (confirmed: unknown) => Projection) => Promise<Projection>,
    invalidPlan: () => never): Promise<Projection> | undefined;
}>;
type DispatchBinding<Member extends MemberRef> = Readonly<{
  members: readonly Readonly<{claims: readonly EffectDispatchClaim[]}>[];
  subjectCid: string; signal?: AbortSignal; decisions: Parameters<CommitPorts<Member>['commitDecisions']>[0];
}>;
type DispatchInput = Readonly<{memberIndex: number; rowIndex: number; claim: EffectDispatchClaim; currentPreflight: object}>;
type RowDispatchWork = Readonly<{
  claim: EffectDispatchClaim; requestCid: string; memberIndex: number; rowIndex: number;
  preview: unknown;
  send(): Awaitable<Physical>;
  project(physical: Physical): Readonly<{
    projected: Projection | undefined; confirmation: Promise<Projection> | undefined;
  }>;
}>;
export type RunJournalRowDispatch = (work: RowDispatchWork) => Promise<Readonly<{claimed: boolean}>>;
type Journal = NodeValuesJournal['scopedFacts'];
type ReadFunding = ReturnType<typeof bindNodeJournalReadFunding>;
type JournalDispatchAccess = Readonly<{
  current(): boolean;
  fund_body: ReadFunding['body'];
  fund_run: ReadFunding['run'];
  fund_nested: ReadFunding['nested'];
}>;
type ObservedEffectResponse = Physical & Readonly<{
  observation: Readonly<{useCid: string; statusCode: number; body: Uint8Array}>;
}>;
type JournalOutcomeWork = Pick<RowDispatchWork, 'claim' | 'memberIndex' | 'rowIndex' | 'preview'>;
type SavedJournalResponse = Readonly<{
  member_index: number; row_index: number; dispatch: unknown;
  response: unknown;
}>;
type SavedJournalHttpResponse = Readonly<{
  credential_use_cid: string; status_code: number; body: Uint8Array;
}>;
type JournalEffectProgress = ReturnType<RunJournalEffectRecovery['prepare']>;
type JournalEffectSelection = Parameters<RunJournalEffectRecovery['prepare']>;
type JournalEffectClaims = readonly (readonly EffectDispatchClaim[])[];
type SavedResponseRead = Readonly<{member_index: number; canonical_request_cid: string}>;
type JournalOutcomeRow = Readonly<{dispatch: unknown; locator: unknown; key: unknown;
  member_index: number; row_index: number; outcome_wire: string}>;
type JournalDispatchRuntime = Readonly<{
  clientSelectNodeUnsettledEffectResponseReads(journal: Journal, resume: object,
    members: JournalEffectClaims, access: JournalDispatchAccess, includeUnanswered: boolean): unknown;
  clientReadNodeUnsettledEffectResponses(journal: Journal, resume: object,
    members: JournalEffectClaims, access: JournalDispatchAccess, includeUnanswered: boolean,
    authorized: readonly SavedResponseRead[]): unknown;
  clientRecordNodeEffectDispatchBatchResponse(journal: Journal, resume: object, dispatches: readonly unknown[],
    credential: string, status: number, bytes: Uint8Array, access: JournalDispatchAccess): unknown;
  clientDriveNodeEffectDispatchBatch(journal: Journal, resume: object, claims: readonly EffectDispatchClaim[],
    dispatchAccess: JournalDispatchAccess, recordAccess: JournalDispatchAccess, clock: () => bigint,
    mockSource: boolean, send: RowDispatchWork['send']): Promise<unknown>;
  clientNodeEffectDispatchResumeClaimStale(issue: unknown): boolean;
  clientUseNodeEffectBatchResponse(batch: unknown,
    recorded: (dispatches: readonly unknown[], physical: ObservedEffectResponse) => Promise<boolean>,
    retained: () => Promise<boolean>): Promise<boolean>;
  clientNodeEffectProjectionIsTerminal(kind: string, state: () => string): boolean;
  clientRecordNodeEffectDispatchBatchOutcomes(journal: Journal, resume: object, preview: unknown,
    rows: readonly JournalOutcomeRow[],
    credential: string, status: number, bytes: Uint8Array,
    recordAccess: JournalDispatchAccess): unknown;
}>;

type RecordEffectOutcome = (preview: unknown, rows: readonly JournalOutcomeRow[],
  credential: string, status: number, bytes: Uint8Array) => unknown;

function recordEffectOutcome(runtime: JournalDispatchRuntime, record: RecordEffectOutcome,
    recorded: ((entries: readonly unknown[]) => void) | undefined) {
  return (work: JournalOutcomeWork, dispatch: unknown, observation: ObservedEffectResponse['observation'],
      projection: Projection | undefined) => {
    const outcome = journalEffectOutcome(runtime, work, dispatch, projection);
    if (outcome === undefined) return false;
    const {useCid, statusCode, body} = observation;
    const terminal = checked(record(work.preview, [outcome],
      useCid, statusCode, body)) as readonly unknown[];
    recorded?.(terminal);
    return true;
  };
}

class EffectJournalEvidenceAccessDenied extends Error {
  readonly code = 'EffectEvidenceAccessDenied';
}

export function isEffectJournalEvidenceAccessDenied(cause: unknown): boolean {
  return cause instanceof EffectJournalEvidenceAccessDenied;
}

async function readAuthorizedJournalResponses(
    {members, signal}: Parameters<RunJournalEffectRecovery['recover']>[0],
    authorizeEvidenceRead: Parameters<RunJournalEffectRecovery['recover']>[1],
    select: (claims: JournalEffectClaims) => unknown,
    read: (claims: JournalEffectClaims, authorized: readonly SavedResponseRead[]) => unknown) {
  const claims = members.map(member => member.claims);
  const selected = checked(select(claims)) as readonly SavedResponseRead[];
  const current: (() => void)[] = [];
  for (const {member_index: memberIndex, canonical_request_cid: canonicalRequestCid} of selected) {
    signal?.throwIfAborted();
    const admitted = await authorizeEvidenceRead({memberIndex, canonicalRequestCid});
    if (typeof admitted !== 'function') {
      throw new EffectJournalEvidenceAccessDenied('EffectEvidenceAccessDenied');
    }
    current.push(admitted);
  }
  signal?.throwIfAborted();
  // Later application callbacks can invalidate an earlier admission.
  for (const assertCurrent of current) assertCurrent();
  return checked(read(claims, selected)) as readonly SavedJournalResponse[];
}

function journalEffectOutcome(runtime: JournalDispatchRuntime, work: JournalOutcomeWork, dispatch: unknown,
    projection: Projection | undefined): JournalOutcomeRow | undefined {
  if (!runtime.clientNodeEffectProjectionIsTerminal(projection?.kind ?? '', () => projection?.outcome?.state ?? '')) return;
  const {locator, key} = work.claim;
  return {dispatch, locator, key, member_index: work.memberIndex, row_index: work.rowIndex,
    outcome_wire: canonicalValueJson(projection?.outcome, {dataKeys: true})};
}

function recoveredJournalEffectProgress(result: unknown): JournalEffectProgress {
  const original = checked(result) as Pick<JournalEffectProgress, 'members' | 'frontier' | 'recorded' | 'has_saved_dispatches'> &
    Readonly<{target_guards(work: number): unknown}>;
  return {members: original.members, frontier: work => checked(original.frontier(work)),
    has_saved_dispatches: original.has_saved_dispatches,
    targetGuards: work => checked(original.target_guards(work)), recorded: original.recorded};
}

function recordJournalOutcome(runtime: JournalDispatchRuntime, journal: Journal, resume: object,
    recordAccess: JournalDispatchAccess, recorded: ((entries: readonly unknown[]) => void) | undefined) {
  return recordEffectOutcome(runtime,
    (preview, rows, credential, status, bytes) =>
      runtime.clientRecordNodeEffectDispatchBatchOutcomes(journal, resume, preview, rows,
        credential, status, bytes, recordAccess), recorded);
}

class EffectJournalResumeClaimStale extends Error {
  readonly code = 'ResumeClaimStale';
}

export function isEffectJournalResumeClaimStale(cause: unknown): boolean {
  return cause instanceof EffectJournalResumeClaimStale;
}

function projectJournalEffectResponse(runtime: JournalDispatchRuntime,
    acquire: (work: RowDispatchWork) => Promise<unknown>,
    record: ReturnType<typeof recordEffectOutcome>, recorded: ((entries: readonly unknown[]) => void) | undefined) {
  return async (work: RowDispatchWork): Promise<Readonly<{claimed: boolean}>> => {
    const batch = checked(await acquire(work));
    const claimed = await runtime.clientUseNodeEffectBatchResponse(batch, async (dispatches, physical) => {
      const {projected, confirmation} = work.project(physical);
      const result = confirmation === undefined ? projected : await confirmation;
      if (!record(work, dispatches[0], physical.observation, result)) recorded?.(dispatches);
      return true;
    }, async () => false);
    return {claimed};
  };
}

export function bindJournalEffectRowDispatch(moon: unknown, journal: Journal, resume: object,
    dispatchAccess: JournalDispatchAccess, recordAccess: JournalDispatchAccess, clock: () => bigint, mockSource: boolean,
    recorded?: (entries: readonly unknown[]) => void) {
  const runtime = moon as JournalDispatchRuntime;
  return projectJournalEffectResponse(runtime, async work => {
    const result = await runtime.clientDriveNodeEffectDispatchBatch(
      journal, resume, [work.claim], dispatchAccess, recordAccess, clock, mockSource, work.send);
    if (runtimeIsError(result)) {
      const cause = runtimeField(result, 0);
      if (runtime.clientNodeEffectDispatchResumeClaimStale(cause)) {
        throw new EffectJournalResumeClaimStale('ResumeClaimStale', {cause});
      }
    }
    return result;
  }, recordJournalOutcome(runtime, journal, resume, recordAccess, recorded), recorded);
}

export function bindDirectJournalEffectRowDispatch(moon: unknown, prepared: object,
    dispatchAccess: JournalDispatchAccess, recordAccess: JournalDispatchAccess, mockSource: boolean,
    cancellationRequested: () => boolean, observeUncertainCancellation: () => void, recorded: (entries: readonly unknown[]) => void) {
  const runtime = moon as JournalDispatchRuntime & Readonly<{
    clientDriveNodeDirectEffectBatch(prepared: object, claims: readonly EffectDispatchClaim[],
      dispatchAccess: JournalDispatchAccess, recordAccess: JournalDispatchAccess,
      mockSource: boolean, cancellationRequested: () => boolean,
      observeUncertainCancellation: () => void, send: RowDispatchWork['send']): Promise<unknown>;
    clientRecordNodeDirectEffectOutcomes(prepared: object, preview: unknown, rows: readonly JournalOutcomeRow[],
      credential: string, status: number, bytes: Uint8Array, recordAccess: JournalDispatchAccess): unknown;
  }>;
  return projectJournalEffectResponse(runtime, work => runtime.clientDriveNodeDirectEffectBatch(
    prepared, [work.claim], dispatchAccess, recordAccess, mockSource, cancellationRequested, observeUncertainCancellation, work.send),
  recordEffectOutcome(runtime, (preview, rows, credential, status, bytes) =>
    runtime.clientRecordNodeDirectEffectOutcomes(prepared, preview, rows, credential, status, bytes, recordAccess),
  recorded), recorded);
}

export function bindRunJournalEffectRecovery(moon: unknown, journal: Journal, opened: Readonly<{input: object}>,
    dispatchAccess: JournalDispatchAccess, recordAccess: JournalDispatchAccess, clock: () => bigint,
    mockSource: boolean, confirmSources: RunJournalEffectRecovery['confirmSources']): RunJournalEffectRecovery {
  const runtime = moon as JournalDispatchRuntime & Readonly<{
    clientRecoverNodeEffectProgress(opened: object, preview: unknown, program: string, node: string,
      keys: JournalEffectSelection[1], maxRows: number, maxWork: number): unknown;
  }>;
  return {
    prepare({preview, programId, nodeId, maxRows, maxWork}, keys) {
      return recoveredJournalEffectProgress(runtime.clientRecoverNodeEffectProgress(opened, preview, programId, nodeId,
        keys, maxRows, maxWork));
    },
    dispatch: recorded => bindJournalEffectRowDispatch(moon, journal, opened.input,
      dispatchAccess, recordAccess, clock, mockSource, recorded),
    async recover(facts, authorizeEvidenceRead, recorded, project, lookup) {
      const {members, preview, signal} = facts;
      const includeUnanswered = lookup !== undefined;
      const responses = await readAuthorizedJournalResponses(facts, authorizeEvidenceRead,
        claims => runtime.clientSelectNodeUnsettledEffectResponseReads(journal, opened.input,
          claims, dispatchAccess, includeUnanswered),
        (claims, authorized) => runtime.clientReadNodeUnsettledEffectResponses(journal, opened.input,
          claims, dispatchAccess, includeUnanswered, authorized));
      const record = recordJournalOutcome(runtime, journal, opened.input, recordAccess, recorded);
      for (const saved of responses) {
        signal?.throwIfAborted();
        const {member_index: memberIndex, row_index: rowIndex, dispatch} = saved;
        const work = {claim: members[memberIndex].claims[rowIndex], memberIndex, rowIndex, preview};
        const stored = runtimeUnboxedReferenceOption(saved.response) as SavedJournalHttpResponse | undefined;
        if (stored !== undefined) {
          const observation = {useCid: stored.credential_use_cid, statusCode: stored.status_code, body: stored.body};
          record(work, dispatch, observation, await project(memberIndex, rowIndex, observation));
        } else if (lookup !== undefined) {
          const resolved = await lookup(memberIndex, rowIndex);
          if (resolved === undefined) continue;
          signal?.throwIfAborted();
          const {observation, projected} = resolved;
          checked(runtime.clientRecordNodeEffectDispatchBatchResponse(journal, opened.input, [dispatch],
            observation.useCid, observation.statusCode, observation.body, recordAccess));
          record(work, dispatch, observation, projected);
        }
      }
    },
    confirmSources,
  };
}

export function bindRunJournalRecordedEffect(moon: unknown, journal: Journal, opened: object, access: JournalDispatchAccess) {
  const runtime = moon as JournalDispatchRuntime & Readonly<{
    clientRecoverNodeRecordedEffectProgress(original: object, preview: unknown, program: string, node: string,
      keys: JournalEffectSelection[1], maxRows: number, maxWork: number): unknown;
    clientSelectNodeRecordedEffectResponseReads(journal: Journal, original: object, members: JournalEffectClaims,
      access: JournalDispatchAccess): unknown;
    clientReadNodeRecordedEffectResponses(journal: Journal, original: object, members: JournalEffectClaims,
      access: JournalDispatchAccess, authorized: readonly SavedResponseRead[]): unknown;
    clientSaveNodeCatalogEffectResponse(journal: Journal, original: object, dispatch: unknown,
      response: SavedJournalHttpResponse, access: JournalDispatchAccess): unknown;
    clientSaveNodeRecordedEffectOutcome(journal: Journal, original: object, preview: unknown, outcome: JournalOutcomeRow,
      response: SavedJournalHttpResponse, access: JournalDispatchAccess): unknown;
  }>;
  let original = opened;
  const prepare: RunJournalEffectRecovery['prepare'] = ({preview, programId, nodeId, maxRows, maxWork}, keys) =>
    recoveredJournalEffectProgress(runtime.clientRecoverNodeRecordedEffectProgress(original, preview, programId, nodeId,
      keys, maxRows, maxWork));
  const recover: RunJournalEffectRecovery['recover'] = async (facts, authorizeEvidenceRead, recorded, project, lookup) => {
    const {members, preview, signal} = facts;
    const responses = await readAuthorizedJournalResponses(facts, authorizeEvidenceRead,
      claims => runtime.clientSelectNodeRecordedEffectResponseReads(journal, original, claims, access),
      (claims, authorized) => runtime.clientReadNodeRecordedEffectResponses(journal, original, claims, access, authorized));
    for (const saved of responses) {
      signal?.throwIfAborted();
      const {member_index: memberIndex, row_index: rowIndex, dispatch} = saved;
      const stored = runtimeUnboxedReferenceOption(saved.response) as SavedJournalHttpResponse | undefined;
      let response = stored;
      let projected;
      if (stored !== undefined) {
        projected = await project(memberIndex, rowIndex,
          {useCid: stored.credential_use_cid, statusCode: stored.status_code, body: stored.body});
      } else {
        const resolved = await lookup?.(memberIndex, rowIndex);
        if (resolved === undefined) continue;
        const {observation, projected: value} = resolved;
        response = {credential_use_cid: observation.useCid, status_code: observation.statusCode, body: observation.body};
        projected = value;
      }
      signal?.throwIfAborted();
      const outcome = journalEffectOutcome(runtime,
        {claim: members[memberIndex].claims[rowIndex], memberIndex, rowIndex, preview}, dispatch, projected);
      if (response === undefined || outcome === undefined) continue;
      if (stored === undefined) {
        original = checked(runtime.clientSaveNodeCatalogEffectResponse(journal, original, dispatch, response, access)) as object;
      }
      const savedOutcome = checked(runtime.clientSaveNodeRecordedEffectOutcome(journal, original, preview,
        outcome, response, access));
      original = runtimeField(savedOutcome, 0) as object;
      recorded(runtimeField(savedOutcome, 1) as readonly unknown[]);
    }
  };
  return {prepare, recover, current: () => original};
}
type RouteControls<Member extends MemberRef> = Readonly<{
  moon: ConfirmationRuntime;
  recipeOf(member: Member): InstalledEffectPlanRecipe | undefined;
  ownerOf(member: Member): Owner;
  fail(code: string, cause?: unknown): never;
  guarded(kind: Member['kind']): boolean;
  permissionsOf(member: Member): readonly string[];
  decideTargetRead: ReadAuthorization<Member>;
  resourceFields(member: Member): Readonly<{runOriginal?: object}>;
  readDecision: ReturnType<typeof createInstalledRowEffectReadDecision<Member>>;
  admitCommittedRow: ReturnType<typeof createInstalledRowEffectCommit<Member>>['admitCommittedRow'];
  installedEffectWriteOperation(owned: Driver, member: Member, updateWriteSlot: UpdateSlot | undefined): unknown;
  projectOwnedResponse(member: Member, facts: object, controlConstruction: GrantControl | undefined): Projection | undefined;
}> & ReadPorts<Member> & CommitPorts<Member> & CapabilityPorts<Member>;

export function createInstalledRowEffectPhysicalRoute<Member extends MemberRef>({
  moon, recipeOf, ownerOf, fail, guarded, decideTargetRead, describeMember, resourceFields, checkRows,
  observeRows, admitCapability, routeOf, readDecision, commitDecisions, admitCommittedRow, scopeKey,
  admitRow, installedEffectWriteOperation, permissionsOf, projectOwnedResponse, settle,
}: RouteControls<Member>) {
  const reject: RouteControls<Member>['fail'] = fail;
  // Current use and physical dispatch over one set of members. `entries`
  // and `previewRows` are each member's rows in the approved Preview's order.
  const physicalRoute = ({members, entries, previewRows, runInvocationCid,
    dispatches, subjectCid, applyPreview, targetReads, assertCurrent,
    dispatchIndexes, physicalOperations, controlConstruction, operationPhase = 'apply'}: RouteInput<Member>) => {
    // A saved route cannot borrow the fresh capture's parent merely from its
    // recipe or CID. The recovery owner must supply its actual retainer first.
    if (typeof physicalOperations !== 'function' && members.some(member =>
      (recipeOf(member)?.credentialOperations !== undefined ||
        recipeOf(member)?.physicalWrite !== undefined))) {
      reject('InstalledEffectPhysicalPlanUnavailable');
    }
    // Once the durable claim exists, selection drift does not establish an
    // unsent outcome. Preserve the claim and any retained response for recovery.
    const assertClaimedCurrent: Current = () => {
      try { assertCurrent?.(); }
      catch (error) { reject('InstalledRowEffectSelectionChangedAfterClaim', error); }
    };
    // Every apply carries its exact returned refresh into dispatch. A later
    // refresh may finish before this one is sent; equal capability DATA does
    // not substitute that later Catalog for this original current observation.
    let currentsByPreflight = new WeakMap<object, readonly unknown[]>();
    let hasRefreshed = false, closing = false, active = 0;
    const requireOpen = () => { if (closing) reject('InstalledRowEffectRouteRetired'); };
    const retire = () => {
      closing = true;
      if (active !== 0) return false;
      // SAME route/closure inventory. A fulfilled prepare did not sever these
      // aliases, and an active refresh/send still owns its original locals.
      currentsByPreflight = new WeakMap<object, readonly unknown[]>();
      entries = undefined;
      previewRows = undefined;
      return true;
    };
    const current = async <Preflight extends ObservedPreflight>({signal, preflight}:
      Readonly<{signal?: AbortSignal; preflight: Preflight}>) => {
      requireOpen();
      active++;
      try {
        assertCurrent?.();
        if (preflight === null || typeof preflight !== 'object') {
          reject('InvalidInstalledRowEffectRoute');
        }
        for (const member of members) {
          const {installed, installedCommands} = ownerOf(member);
          const available = member.kind === 'command'
            ? installedCommands.includes(member.command) : installed.includes(member.mapping);
          if (!available) {
            reject('InstalledRowEffectMappingNotInstalled');
          }
        }
        const fresh: unknown[] = [];
        const currentVersions = new Map<string, string | undefined>();
        await moon.clientReadEffectTargetMembers(members.length, index => members[index], async (member, index) => {
          assertCurrent?.();
          return guarded(member.kind) ? decideTargetRead({member, runInvocationCid,
            dispatchRequestCid: dispatches[index], rowCount: entries![index].length, subjectCid, signal,
            targetReads, assertCurrent, controlConstruction}) : undefined;
        }, async (member, read, index) => {
          const {owned} = ownerOf(member);
          assertCurrent?.();
          const memberEntries = entries![index];
          const description = await describeMember({member, maxRows: memberEntries.length, runInvocationCid,
            dispatchRequestCid: dispatches[index], label: `apply-${index}`,
            approval: read?.approval, signal, assertCurrent, physicalOperations, operationPhase, controlConstruction});
          assertCurrent?.();
          await owned.recheckRequests?.({member, entries: memberEntries,
            current: description, controlConstruction, ...resourceFields(member)});
          assertCurrent?.();
          fresh.push(description);
          if (read === undefined) {
            await checkRows({members: [member], entries: [memberEntries], runInvocationCid, dispatches: [dispatches[index]],
              subjectOf: () => subjectCid, signal, assertCurrent, physicalOperations, controlConstruction, operationPhase});
            assertCurrent?.();
            return;
          }
          const observed = await observeRows({member, entries: memberEntries,
            current: description, read, signal, assertCurrent, physicalOperations, operationPhase,
            runInvocationCid, dispatchRequestCid: dispatches[index]});
          assertCurrent?.();
          for (const [rowIndex, row] of observed.entries()) {
            const original = previewRows![index][rowIndex];
            if ((row.state === 'absent') !== (original.before.state === 'absent')) {
              // A fresh read cannot switch a sealed creation into an update, or
              // a sealed update into creation. Nothing has been claimed/sent.
              reject('InstalledRowEffectTargetPresenceChanged');
            }
            if (row.state !== 'absent') currentVersions.set(original.row_preview_cid, row.versionCid);
          }
        });
        const capabilities = members.map((member, index) => admitCapability(
          member, entries![index], fresh[index], runInvocationCid,
          dispatches[index], controlConstruction));
        signal?.throwIfAborted();
        assertCurrent?.();
        if (currentVersions.size !== preflight.observedRows.length) reject('ForeignInstalledRowEffectObservation');
        const refreshed = Object.freeze({...preflight,
          guardVersions: Object.freeze(preflight.observedRows.map(row => {
            if (!currentVersions.has(row)) reject('ForeignInstalledRowEffectObservation');
            return currentVersions.get(row);
          })),
          capabilities: Object.freeze(capabilities.map(value => value.identity)),
          routes: Object.freeze(capabilities.map(routeOf))});
        currentsByPreflight.set(refreshed, Object.freeze(fresh));
        hasRefreshed = true;
        return refreshed;
      } finally { active--; }
    };
    const startResponseConfirmation = ({memberIndex, rowIndex, projected, current: description, signal}: ConfirmationInput) => {
      const member = members[memberIndex];
      if (member === undefined) reject('InvalidInstalledRowEffectConfirmation');
      const {site, responseConfirmation} = ownerOf(member);
      // Keep the synchronous path unchanged when there is no read to start.
      const unavailable = () => reject('InstalledEffectConfirmationPlanUnavailable');
      async function start(confirmation: Hook, originalProjection: Projection,
        requirePhase: () => ConfirmationPhase, adopt: (confirmed: unknown) => Projection) {
        requireOpen();
        active++;
        try {
          const sourceIndex = dispatchIndexes[memberIndex]?.[rowIndex];
          const entry = entries![memberIndex]?.[sourceIndex!];
          if (entry === undefined || typeof physicalOperations !== 'function') {
            return unavailable();
          }
          const phase = requirePhase();
          signal?.throwIfAborted();
          assertClaimedCurrent();
          // Effect approval/current cannot stand in for this separately scoped
          // read. Keep the original request/dispatch and already captured reply.
          const decision = await readDecision(member, confirmation.resource,
            subjectCid, signal, assertClaimedCurrent);
          assertClaimedCurrent();
          const facts = {operation: confirmation.operation, decision,
            resource: confirmation.resource, runInvocationCid,
            dispatchRequestCid: dispatches[memberIndex], maxUses: 1};
          const originalAuthorization = controlConstruction === undefined ? site.issueReadGrant(facts)
            : (controlConstruction.grant ?? controlConstruction)(site, site.issueReadGrant, [facts]);
          assertClaimedCurrent();
          const confirmed = await physicalOperations({member, rowIndex: sourceIndex!,
            phase, operation: confirmation.operation,
            site, originalAuthorization,
            useId: `${dispatches[memberIndex]}-${phase}-${subjectCid}-${rowIndex}`,
            resource: confirmation.resource, purpose: 'read', runInvocationCid,
            dispatchRequestCid: dispatches[memberIndex], assertCurrent: assertClaimedCurrent, signal,
            invoke: (context: unknown) => Reflect.apply(confirmation.request, confirmation.receiver,
              [{member, request: entry.request, current: description, ...context as object,
                providerEvidence: originalProjection.providerEvidence, signal, controlConstruction}])});
          assertClaimedCurrent();
          signal?.throwIfAborted();
          return adopt(confirmed);
        } finally {active--;}
      }
      return moon.clientStartEffectResponseConfirmation(responseConfirmation, projected, operationPhase,
        start, unavailable);
    };
    const prepareDispatch = ({members: claims, subjectCid: activeSubject, signal,
      decisions}: DispatchBinding<Member>, direct = false) => {
      requireOpen();
      assertCurrent?.();
      if (activeSubject !== subjectCid || !hasRefreshed) {
        reject('InvalidInstalledRowEffectRoute');
      }
      const commits = commitDecisions(decisions, subjectCid, members);
      let admit = admitCommittedRow;
      if (direct) {
        // A Mapping's approval requirement covers its whole member. Check it
        // before the direct caller can prepare the set in the Journal.
        for (const member of members) {
          admitCommittedRow(member, commits.get(scopeKey(member)), () => undefined);
        }
        admit = (_member, _decision, admitOriginal) => admitOriginal();
      }
      return <Response extends Readonly<{claimed: boolean}>>(
        dispatch: (work: RowDispatchWork) => Promise<Response>) => async (input: DispatchInput) => {
        const {memberIndex, rowIndex, claim, currentPreflight} = input;
        requireOpen();
        active++;
        try {
          assertCurrent?.();
          const now = currentsByPreflight.get(currentPreflight);
          if (now === undefined) reject('InvalidInstalledRowEffectRoute');
          const member = members[memberIndex];
          const sourceIndex = dispatchIndexes[memberIndex]?.[rowIndex];
          const entry = entries![memberIndex]?.[sourceIndex!];
          const expected = claims[memberIndex]?.claims[rowIndex];
          if (member === undefined || entry === undefined || !claim ||
              !expected || (['scope', 'locator', 'key', 'basis',
                'intentFingerprintCid', 'canonicalRequestCid'] as ClaimField[]).some(field =>
                expected[field] === undefined ||
                expected[field] !== claim[field])) {
            reject('InvalidInstalledRowEffectDispatch');
          }
          const {owned, site, beforeSendCheck, updateWriteSlot} = ownerOf(member);
          const managedPlanRecipe = recipeOf(member);
          signal?.throwIfAborted();
          const {previewRow, ownedClaim} = admit(member, commits.get(scopeKey(member)), () => {
            const previewRow = previewRows![memberIndex][sourceIndex!];
            const ownedClaim = admitRow({applyPreview, memberIndex, rowIndex, claim, member, entry, previewRow});
            return {previewRow, ownedClaim};
          });
          await owned.recheckRequests?.({member, entries: [entry],
            current: now[memberIndex], controlConstruction, ...resourceFields(member)});
          assertCurrent?.();
          const branch = member.kind === 'upsert'
            ? selectInstalledEffectWriteBranch(managedPlanRecipe, member.kind, previewRow) : undefined;
          const operation = branch === undefined ? installedEffectWriteOperation(owned, member, updateWriteSlot) as string
            : managedPlanRecipe!.rowOperations[branch.operationIndex].operation;
          if (branch !== undefined && !permissionsOf(member).includes(operation)) {
            reject('InstalledEffectPhysicalPlanUnavailable');
          }
          const grantFacts = {operation,
            decision: commits.get(scopeKey(member)), resource: member.resource,
            runInvocationCid, dispatchRequestCid: dispatches[memberIndex], subjectCid};
          const grantConstructor = managedPlanRecipe?.grantConstruction;
          const grant = controlConstruction === undefined ? site.issueEffectGrant(grantFacts)
            : grantConstructor !== undefined && grantConstructor.receiver === site &&
                grantConstructor.method === site.issueEffectGrant
              ? controlConstruction(site, grantConstructor.method as Site['issueEffectGrant'], [grantFacts], grantConstructor.capacity)
              : (controlConstruction.grant ?? controlConstruction)(site, site.issueEffectGrant, [grantFacts]);
          return await dispatch({
            claim: ownedClaim, requestCid: entry.requestCid, memberIndex, rowIndex, preview: applyPreview,
            send: () => {
              assertClaimedCurrent();
              const useId = `${dispatches[memberIndex]}-write-${subjectCid}-${rowIndex}`;
              if (managedPlanRecipe?.physicalWrite !== undefined) {
                if (typeof physicalOperations !== 'function') reject('InstalledEffectPhysicalPlanUnavailable');
                return physicalOperations({member, rowIndex: sourceIndex!, phase: 'write',
                  operation, assertCurrent: assertClaimedCurrent, signal,
                  invoke: (physicalOperation: unknown) => owned.send({member, request: entry.request, current: now[memberIndex],
                    authorization: {...grant, useId}, credential: site.credential, signal, physicalOperation,
                    ...resourceFields(member)})}) as Awaitable<Physical>;
              }
              if (managedPlanRecipe?.credentialOperations !== undefined) {
                if (typeof physicalOperations !== 'function') reject('InstalledEffectPhysicalPlanUnavailable');
                const send = () => physicalOperations({member, rowIndex: sourceIndex!, phase: 'write',
                  operation, site, originalAuthorization: grant, useId,
                  ...(branch === undefined ? {} : {credentialSlot: branch.slot}),
                  resource: member.resource, purpose: 'effect', runInvocationCid,
                  dispatchRequestCid: dispatches[memberIndex], assertCurrent: assertClaimedCurrent, signal,
                  invoke: ({authorization, credential, callResource}: CredentialInvocation) => {
                    const invocation = {member, request: entry.request, current: now[memberIndex],
                      authorization, credential, callResource, signal, ...resourceFields(member)};
                    return updateWriteSlot === undefined ? owned.send(invocation)
                      : invokeDeclaredRowUpdate(owned as UpdateDeclaration, invocation,
                        managedPlanRecipe.rowOperations[updateWriteSlot.operationIndex].operation, updateWriteSlot);
                  }}) as Awaitable<Physical>;
                if (beforeSendCheck === undefined) return send();
                return (async () => {
                  // The SAME durable dispatch already owns this possible send.
                  // A fresh acquisition decision is still required for Form
                  // access; effect commit cannot stand in for a read grant.
                  const decision = await readDecision(member, beforeSendCheck.resource,
                    subjectCid, signal, assertClaimedCurrent);
                  assertClaimedCurrent();
                  const checkGrantFacts = {operation: beforeSendCheck.operation,
                    decision, resource: beforeSendCheck.resource, runInvocationCid,
                    dispatchRequestCid: dispatches[memberIndex], maxUses: 1};
                  const originalAuthorization = controlConstruction === undefined ? site.issueReadGrant(checkGrantFacts)
                    : (controlConstruction.grant ?? controlConstruction)(site, site.issueReadGrant, [checkGrantFacts]);
                  await physicalOperations({member, rowIndex: sourceIndex!, phase: 'write-check',
                    operation: beforeSendCheck.operation, site, originalAuthorization,
                    useId: `${dispatches[memberIndex]}-write-check-${subjectCid}-${rowIndex}`,
                    resource: beforeSendCheck.resource, purpose: 'read', runInvocationCid,
                    dispatchRequestCid: dispatches[memberIndex], assertCurrent: assertClaimedCurrent, signal,
                    invoke: (context: unknown) => Reflect.apply(beforeSendCheck.request, beforeSendCheck.receiver,
                      [{member, request: entry.request, ...context as object, signal, controlConstruction}])});
                  assertClaimedCurrent();
                  return send();
                })();
              }
              return owned.send({member, request: entry.request, current: now[memberIndex],
                authorization: {...grant, useId}, credential: site.credential,
                callResource: site.callResource, signal, ...resourceFields(member)});
            },
            project(physical) {
              assertClaimedCurrent();
              const projected = projectOwnedResponse(member, {member, memberIndex, rowIndex,
                preview: applyPreview, request: entry.request, current: now[memberIndex],
                observation: physical.observation, headers: physical.headers}, controlConstruction);
              const confirmation = startResponseConfirmation({memberIndex, rowIndex, projected,
                current: now[memberIndex], signal});
              return {projected, confirmation};
            },
          });
        } finally { active--; }
      };
    };
    const bindDispatchThrough = <Response extends Readonly<{claimed: boolean}>>(
        dispatch: (work: RowDispatchWork) => Promise<Response>) =>
      (binding: DispatchBinding<Member>) => prepareDispatch(binding)(dispatch);
    const prepareDirectDispatch = (binding: DispatchBinding<Member>) => prepareDispatch(binding, true);
    const bindDispatch = (ledger: Ledger) => bindDispatchThrough(async work => {
      const captured = await captureClaimedEffectResponse<Physical, ReturnType<Ledger['recordResponse']>['response'], never>({
        ledger, claim: work.claim, requestCid: work.requestCid, execute: work.send,
      });
      if (!captured.claimed) {
        assertClaimedCurrent();
        return Object.freeze({claimed: false,
          ownership: Object.freeze({action: (captured.ownership as RefusedClaim).action})});
      }
      const {projected, confirmation} = work.project(captured.physical);
      const settledProjection = confirmation === undefined ? projected : await confirmation;
      const settled = settle({ledger, claim: work.claim, applyPreview: work.preview,
        memberIndex: work.memberIndex, rowIndex: work.rowIndex, projected: settledProjection});
      return Object.freeze({claimed: true, physical: settledProjection, ...(settled ?? {})});
    });
    return {current, bindDispatch, bindDispatchThrough, prepareDirectDispatch,
      startResponseConfirmation, assertClaimedCurrent, retire};
  };

  return physicalRoute;
}
