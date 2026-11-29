// Explicit ABI ports test facade custody and forwarding only. Actual Common
// admission and its immutable projection are qualified separately.
type Evidence = {name: string; wire: string};
type Call = {name: 'admit'; args: [string, string, ...number[]]; value: Evidence} |
  {name: 'facts'; value: Evidence};
export const calls: Call[] = [];
export function clientValuesHostAdmitRunEvidenceValue(name: string, wire: string, ...limits: number[]) {
  const value = {name, wire};
  calls.push({name: 'admit', args: [name, wire, ...limits], value});
  return {$tag: 1, _0: value};
}
export const clientValuesHostRunEvidenceValueIdentity = () => 'fixture:review';
export const clientValuesHostRunEvidenceValueWire = (value: Evidence) => value.wire;
export function clientValuesHostEffectReviewProjectionBindingFacts(value: Evidence) {
  calls.push({name: 'facts', value});
  return value.name === 'review_projection'
    ? ['original Preview', 'original Authoring Context', 'original scope', 'effect_scope_approved']
    : [];
}
