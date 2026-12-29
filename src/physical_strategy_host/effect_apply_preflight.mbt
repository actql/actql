///|
#derive(Debug)
pub(all) enum CapturedEffectApplyPreflightIssue {
  Plan(CapturedEffectPlanInventoryIssue)
  Binding(CapturedEffectCurrentBindingIssue)
  Guard(CapturedEffectGuardIssue)
  Capability(CapturedEffectCapabilityIssue)
  Risk(CapturedEffectRiskIssue)
  Keys(CapturedEffectApplyKeyIssue)
  Footprint(@effect.EffectFootprintIssue)
}

///|
/// Classify only the retained failed check's typed cause. This performs no
/// validation/current observation and grants no admission or mutation permit.
pub fn captured_effect_apply_preflight_target_version_changed(
  issue : CapturedEffectApplyPreflightIssue,
) -> Bool {
  match issue {
    Guard(Current(@effect.StalePreview(_, _))) => true
    _ => false
  }
}
