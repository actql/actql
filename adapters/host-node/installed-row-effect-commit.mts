import {refusedEffectPreparation} from '../host-common/effect-preparation-result.mjs';
import {canonicalJson as canonicalValueJson} from '../../packages/sdk/host-port.mjs';
import {snapshotEffectDispatchClaim} from './effect-physical-dispatch.mjs';

import type {requireAuthorizedDispatch} from '../host-common/authorization-gate.mjs';
import type {effectApplicationControl} from '../host-common/effect-application-control.mjs';
import type {EffectDispatchClaim} from './effect-physical-dispatch.mjs';
import type {openEffectLedger} from './effect-ledger.mjs';

type Decision = Awaited<ReturnType<typeof requireAuthorizedDispatch>>;
type ApprovalDecision = Pick<Decision, 'basis' | 'checkpointCid' | 'resolutionCid'>;
type MappingApproval = Readonly<{mapping: Readonly<{approval?: string}>}>;
type ApprovalMember =
  | (MappingApproval & Readonly<{kind: 'create' | 'update' | 'upsert' | 'delete'}>)
  | Readonly<{kind: 'command'}>;
type MemberRef = Readonly<{kind: ApprovalMember['kind']; resource: string}>;
type Row = Readonly<{
  target_row_identity?: unknown;
  intended_changes?: Readonly<{value?: unknown}>;
  after?: Readonly<{value?: unknown}>;
}>;
type RequestEntry = Readonly<{request: unknown; requestCid: string; value?: unknown; target?: unknown}>;
type PreviewRequestFacts = Pick<RequestEntry, 'value' | 'target'>;
type RequestFacts = Pick<RequestEntry, 'requestCid' | 'value' | 'target'>;
type MappedRequestRow = Readonly<{value?: unknown; selector?: unknown}>;
type RowEvidence<Original = Row> = Readonly<{
  entry: PreviewRequestFacts; row: Original; encode(value: unknown): string;
}>;
export function createInstalledMappedRequestMatch(moon: Readonly<{
  clientEffectMappedRowMatches(kind: MemberRef['kind'], evidence: RowEvidence<MappedRequestRow>): boolean;
}>) {
  return (kind: MemberRef['kind'], entry: PreviewRequestFacts, row: MappedRequestRow) =>
    moon.clientEffectMappedRowMatches(kind, {entry, row, encode});
}
export type InstalledRowPreviewMatches = (
  kind: MemberRef['kind'], entry: PreviewRequestFacts, previewRow: Row,
) => boolean;
export type InstalledRowRequestMatches = (
  kind: MemberRef['kind'], entry: RequestFacts,
  expectedRequestCid: string | undefined, previewRow: Row,
) => boolean;
type RowPreviewRuntime = Readonly<{
  clientEffectRowPreviewMatches(kind: MemberRef['kind'], evidence: RowEvidence): boolean;
}>;
type RowRequestRuntime = Readonly<{
  clientEffectRowRequestMatches(kind: MemberRef['kind'], requestCid: string,
    evidence: RowEvidence & Readonly<{expectedRequestCid: string | undefined}>): boolean;
}>;
type EffectControl = ReturnType<typeof effectApplicationControl>;
type Ledger = ReturnType<typeof openEffectLedger>;
type Preview = Parameters<EffectControl['admitMemberRow']>[0];
type SettleInput = Readonly<{
  ledger: Pick<Ledger, 'recordAdmittedRowOutcome' | 'commitAdmittedRowOutcome'>;
  claim: EffectDispatchClaim;
  applyPreview: Preview;
  memberIndex: number;
  rowIndex: number;
  projected?: Readonly<{kind?: string; outcome?: Readonly<{state?: string}>}>;
}>;
type OutcomeReceipt = ReturnType<Ledger['recordAdmittedRowOutcome']>['receipt'];
type TerminalTransition = ReturnType<Ledger['commitAdmittedRowOutcome']>['transition'];
type OutcomePorts = Readonly<{
  outcomeState(): string | undefined;
  record(): OutcomeReceipt;
  commit(): TerminalTransition;
  invalidOutcome(): never;
}>;
type Admission<Member> = Readonly<{
  applyPreview: Preview;
  memberIndex: number;
  rowIndex: number;
  claim: EffectDispatchClaim;
  member: Member;
  entry: RequestEntry;
  previewRow: Row;
}>;
type CommitControls<Member extends MemberRef> = Readonly<{
  moon: RowPreviewRuntime & RowRequestRuntime & CommitAdmissionRuntime & Readonly<{
    strategyEffectPreviewOrderedRowCid: EffectControl['previewOrderedRowCid'];
    clientAdmitEffectCommitScopes(members: readonly (readonly string[])[],
      decisions: readonly (Decision | undefined)[], subjectCid: string,
      reject: () => never): ReadonlyMap<string, Decision>;
    clientSettleEffectResponse(kind: string, ports: OutcomePorts):
      Readonly<{outcomeReceipt: OutcomeReceipt; terminal: TerminalTransition}> | undefined;
  }>;
  effect: Pick<EffectControl, 'admitMemberRow' | 'dispatchKeyCid'>;
  ownerOf(member: Member): Readonly<{
    connection: string;
    owned: Readonly<{assertRequestFinalized?(request: unknown, keyCid: string): unknown}>;
  }>;
  fail(code: string): never;
}>;

// Command has no contract minimum. Only legacy Mapping DATA uses this reader.
export const approvalOf = (member: MappingApproval) => member.mapping.approval;
const encode = (value: unknown) => canonicalValueJson(value, {dataKeys: true});

type CommitAdmissionRuntime = Readonly<{
  clientAdmitEffectCommitRow<Row>(member: ApprovalMember, decision: ApprovalDecision | undefined,
    admitOriginal: () => Row, approvalRefusal: () => Error): Row;
}>;

export function createInstalledRowRequestMatch(moon: RowRequestRuntime): InstalledRowRequestMatches {
  return (kind, entry, expectedRequestCid, row) =>
    moon.clientEffectRowRequestMatches(kind, entry.requestCid, {entry, row, expectedRequestCid, encode});
}

export function createInstalledRowEffectCommit<Member extends MemberRef>({
  moon, effect, ownerOf, fail,
}: CommitControls<Member>) {
  const reject: CommitControls<Member>['fail'] = fail;
  const admitCommittedRow = <Original,>(member: ApprovalMember, decision: ApprovalDecision | undefined,
    admitOriginal: () => Original) => moon.clientAdmitEffectCommitRow(member, decision, admitOriginal,
    () => refusedEffectPreparation(Object.assign(new Error('InstalledRowEffectApprovalRequired'),
      {code: 'InstalledRowEffectApprovalRequired'})));
  const scopeKey = (member: Member) => JSON.stringify([ownerOf(member).connection, member.resource]);
  const matchesPreview: InstalledRowPreviewMatches = (kind, entry, row) =>
    moon.clientEffectRowPreviewMatches(kind, {entry, row, encode});
  const matchesRequest = createInstalledRowRequestMatch(moon);
  const commitDecisions = (decisions: readonly (Decision | undefined)[] | undefined,
    subjectCid: string, members: readonly Member[]) => moon.clientAdmitEffectCommitScopes(
    members.map(member => [ownerOf(member).connection, member.resource]), decisions ?? [], subjectCid,
    () => reject('InstalledRowEffectCommitNotAuthorized'));

  const settle = ({ledger, claim, applyPreview, memberIndex, rowIndex,
    projected}: SettleInput) => {
    let outcome: NonNullable<SettleInput['projected']>['outcome'];
    const row = {claim, preview: applyPreview, memberIndex, previewRowIndex: rowIndex};
    return moon.clientSettleEffectResponse(projected?.kind ?? '', {
      outcomeState() {
        outcome = projected?.outcome;
        return outcome?.state;
      },
      record: () => ledger.recordAdmittedRowOutcome({...row,
        outcomeWire: canonicalValueJson(outcome, {dataKeys: true})}).receipt,
      commit: () => ledger.commitAdmittedRowOutcome(row).transition,
      invalidOutcome: () => reject('InvalidInstalledRowEffectOutcome'),
    });
  };

  // Bind a row's request to its admitted Preview row: the request must write
  // exactly the approved value to exactly the approved target, under its
  // claim.
  const admitRow = ({applyPreview, memberIndex, rowIndex, claim, member,
    entry, previewRow}: Admission<Member>) => {
    ownerOf(member).owned.assertRequestFinalized?.(entry.request, effect.dispatchKeyCid(claim.key));
    if (!matchesRequest(member.kind, entry, claim.canonicalRequestCid, previewRow)) {
      reject('ForeignInstalledRowEffectRequest');
    }
    const rowPreviewCid = moon.strategyEffectPreviewOrderedRowCid(
      applyPreview, memberIndex, rowIndex);
    if (typeof rowPreviewCid !== 'string') {
      reject('InvalidInstalledRowEffectDispatch');
    }
    const ownedClaim = snapshotEffectDispatchClaim(claim);
    effect.admitMemberRow(applyPreview, memberIndex, rowIndex, member.kind,
      ownedClaim.scope, rowPreviewCid, ownedClaim.locator, ownedClaim.key);
    return ownedClaim;
  };

  return {scopeKey, commitDecisions, settle, admitRow, admitCommittedRow, matchesPreview, matchesRequest};
}
