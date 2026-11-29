// Synthetic ABI ports isolate facade forwarding and same-module originals.
// Their DATA is intentionally not a canonical receipt or an execution/Store
// acknowledgement. Real Common semantics and a matching runtime are separate.
type Call = {name: string; args?: unknown[]};
type Preview = {fixturePreview: number; memberCount: number};
type Restored = {prepared: object; compilation: object; allowed: object; definition: object};
type FinalEvidence = {receipt: unknown; status: string; allUnattempted: boolean};
type Occurrence = {derivation: unknown; ordering: unknown};
export const control: {calls: Call[]; fail?: string; serial: number; status?: string} = {
  calls: [], fail: undefined, serial: 0,
};
const result = <T,>(name: string, args: unknown[], value: T) => {
  control.calls.push({name, args});
  return control.fail === name ? {$tag: 0, _0: 'fixture-refusal'}
    : {$tag: 1, _0: value};
};
export const clientValuesHostAdmitPublicationContract = (kind: string, wire: string, ...limits: number[]) =>
  result('contract', [kind, wire, ...limits], {cid: 'fixture:' + (++control.serial), wire});
export const clientValuesHostPublicationContractIdentity = (value: {cid: string}) => value.cid;
export const clientValuesHostPublicationContractWire = (value: {wire: string}) => value.wire;
export const clientValuesHostAdmitEffectPreviewIdentity = (...args: unknown[]) =>
  result('preview', args, {fixturePreview: ++control.serial, memberCount: 2});
export const clientValuesHostEffectPreviewMemberCount = (value: Preview) => value.memberCount;
export const clientValuesHostEffectPreviewSemanticIdentity = (value: Preview) => 'fixture:preview-semantic:' + value.fixturePreview;
export const clientValuesHostAdmitEffectRunMaterials = (...args: unknown[]) =>
  result('materials', args, {prepared: {}, compilation: {}, allowed: {}, definition: {}});
export const clientValuesHostRestoredEffectPrepared = (value: Restored) => value.prepared;
export const clientValuesHostRestoredEffectCompilation = (value: Restored) => value.compilation;
export const clientValuesHostRestoredEffectAllowed = (value: Restored) => value.allowed;
export const clientValuesHostRestoredEffectDefinition = (value: Restored) => value.definition;
export const clientValuesHostRestoredEffectRequest = () => [];
export const clientValuesHostAdmitEffectCheckpointBinding = (...args: unknown[]) =>
  result('checkpoint-binding', args, {wire: args[2]});
export const clientValuesHostEffectCheckpointBindingFields = (value: {wire: string}) =>
  result('checkpoint-fields', [value], ['sha256:' + 'a'.repeat(64), value.wire,
    'original Run', 'original unit', ...['b', 'c', 'd', 'e'].map(x => 'sha256:' + x.repeat(64))]);
export const clientValuesHostAdmitEffectCheckpointPreview = (...args: unknown[]) =>
  result('checkpoint-preview', args, {fixturePreview: ++control.serial, memberCount: 2});
export const clientValuesHostIssueEffectfulFinalRunReceipt = (...args: unknown[]) =>
  result('receipt', args, {cid: 'fixture:final', wire: 'fixture final receipt'});
export const clientValuesHostValidateEffectfulPublicationCommit = (...args: unknown[]) =>
  result('commit', args, undefined);
export const clientValuesHostAdmitEffectfulFinalRunEvidence = (...args: unknown[]) =>
  result('admit-full', args, {receipt: args[13], status: control.status || 'succeeded', allUnattempted: false});
export const clientValuesHostEffectfulFinalRunReceipt = (value: FinalEvidence) => value.receipt;
export const clientValuesHostEffectfulFinalRunStatus = (value: FinalEvidence) => {control.calls.push({name:'status'});return value.status;};
export const clientValuesHostEffectfulFinalRunAllUnattempted = (value: FinalEvidence) => value.allUnattempted;
export const clientValuesHostEffectfulFinalRunReconciliationState = (...args: [FinalEvidence, ...unknown[]]) =>
  args[0].status === 'needs_reconciliation' ? result('reconcile-retained', args, 'fixture reconciliation wire')
    : {$tag:0,_0:'not-an-unknown-partition'};
export const clientValuesHostEffectfulFinalRunFailedState = (...args: [FinalEvidence, ...unknown[]]) =>
  args[0].status === 'failed' ? result('failed-retained', args, 'fixture failed wire')
    : {$tag:0,_0:'not-a-known-failed-partition'};
export const clientValuesHostValidateRetainedEffectfulPublicationCommit = (...args: unknown[]) =>
  result('commit-retained', args, args[4]);
export const clientValuesHostAdmitOriginalResultOccurrenceEvidence = (...args: unknown[]) =>
  result('original-occurrence', args, {derivation: args[2], ordering: args[3]});
export const clientValuesHostResultOccurrenceDerivation = (value: Occurrence) => value.derivation;
export const clientValuesHostResultOccurrenceOrdering = (value: Occurrence) => value.ordering;
export const clientValuesHostIssueEffectSucceededRunStateWire = (...args: [unknown, unknown, unknown, FinalEvidence, ...unknown[]]) => {
  control.calls.push({name:'effect-state',args});
  return args[3].status === 'succeeded' ? 'fixture succeeded state' : undefined;
};
