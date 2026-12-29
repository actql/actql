///|
pub(all) enum ClientEffectCommandContentIssue {
  InvalidLimits
  Limit
  ForeignInput
  MissingContentInput
  Unavailable
  Command(@stage_results.EffectPlanBindingIssue)
  Export(@execution.CompletedExportIssue)
}
