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
type RowEvidence = Readonly<{entry: PreviewRequestFacts; row: Row; encode(value: unknown): string}>;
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
    expectedRequestCid: string, hasExpectedRequest: boolean,
    evidence: RowEvidence): boolean;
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
  moon: RowPreviewRuntime & RowRequestRuntime & Readonly<{
    strategyEffectPreviewOrderedRowCid: EffectControl['previewOrderedRowCid'];
    strategyEffectCommitDecisionsAdmit(members: readonly (readonly string[])[],
      decisions: readonly (readonly string[])[], subjectCid: string): boolean;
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
  clientAdmitEffectCommitRow<Row>(requirement: string, basis: string, checkpointCid: string,
    resolutionCid: string, admitOriginal: () => Row, approvalRefusal: () => Error): Row;
}>;

export function createInstalledRowEffectCommitAdmission(moon: CommitAdmissionRuntime) {
  // A Mapping that requires approval is written only under a commit the Host
  // resumed from a resolved Checkpoint of this sealed Set; an account allow
  // alone is not an approval. Decided from the commit decision before the
  // row's claim, so the Set's prepared intents show nothing was sent.
  const approvalRefusal = () => refusedEffectPreparation(Object.assign(
    new Error('InstalledRowEffectApprovalRequired'), {code: 'InstalledRowEffectApprovalRequired'}));
  return function admitCommittedRow<Row>(member: ApprovalMember, decision: ApprovalDecision | undefined,
    admitOriginal: () => Row): Row {
    return moon.clientAdmitEffectCommitRow(
      member.kind === 'command' ? '' : approvalOf(member) ?? '',
      decision?.basis ?? '',
      typeof decision?.checkpointCid === 'string' ? decision.checkpointCid : '',
      typeof decision?.resolutionCid === 'string' ? decision.resolutionCid : '',
      admitOriginal, approvalRefusal);
  };
}

export function createInstalledRowRequestMatch(moon: RowRequestRuntime): InstalledRowRequestMatches {
  return (kind, entry, expectedRequestCid, row) =>
    moon.clientEffectRowRequestMatches(kind, entry.requestCid, expectedRequestCid ?? '',
      typeof expectedRequestCid === 'string', {entry, row, encode});
}

export function createInstalledRowEffectCommit<Member extends MemberRef>({
  moon, effect, ownerOf, fail,
}: CommitControls<Member>) {
  const reject: CommitControls<Member>['fail'] = fail;
  const scopeKey = (member: Member) => JSON.stringify([ownerOf(member).connection, member.resource]);
  const matchesPreview: InstalledRowPreviewMatches = (kind, entry, row) =>
    moon.clientEffectRowPreviewMatches(kind, {entry, row, encode});
  const matchesRequest = createInstalledRowRequestMatch(moon);
  const commitDecisions = (decisions: readonly (Decision | undefined)[] | undefined,
    subjectCid: string, members: readonly Member[]) => {
    const originals = [...(decisions ?? [])];
    const facts = originals.map(decision => {
      const tuple = decision?.tuple;
      return tuple == null || decision?.subjectCid === undefined
        ? [] : [tuple.connection, tuple.resource, decision.action,
          decision.boundary, decision.subjectCid, tuple.operation];
    });
    const admitted = moon.strategyEffectCommitDecisionsAdmit(
      members.map(member => [ownerOf(member).connection, member.resource]),
      facts, subjectCid,
    );
    if (!admitted) reject('InstalledRowEffectCommitNotAuthorized');
    return new Map(facts.map(([connection, resource], index) => [
      JSON.stringify([connection, resource]), originals[index]!,
    ]));
  };

  // Settle one row from a typed provider outcome. Anything else leaves the
  // row's possible dispatch unknown; it is never resent.
  const settle = ({ledger, claim, applyPreview, memberIndex, rowIndex,
    projected}: SettleInput) => {
    if (projected?.kind !== 'typed-success-response' &&
        projected?.kind !== 'typed-failure-response') return undefined;
    const outcome = projected.outcome;
    if (!['applied', 'failed'].includes(outcome?.state as string)) {
      reject('InvalidInstalledRowEffectOutcome');
    }
    const recorded = ledger.recordAdmittedRowOutcome({claim,
      preview: applyPreview, memberIndex, previewRowIndex: rowIndex,
      outcomeWire: canonicalValueJson(outcome, {dataKeys: true})});
    const terminal = ledger.commitAdmittedRowOutcome({claim,
      preview: applyPreview, memberIndex, previewRowIndex: rowIndex});
    return Object.freeze({outcomeReceipt: recorded.receipt,
      terminal: terminal.transition});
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

  return {scopeKey, commitDecisions, settle, admitRow, matchesPreview, matchesRequest};
}
