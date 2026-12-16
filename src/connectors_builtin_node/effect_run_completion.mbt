///|
#export_name("clientRejectStrategyPreflight")
pub fn client_reject_strategy_preflight(
  ports : @publication_js.JsStrategyPreflightPorts,
) -> Unit {
  @publication_js.reject_strategy_preflight_js(ports)
}

///|
#export_name("clientCompleteEffectRunPublication")
pub fn client_complete_effect_run_publication(
  progress : @publication_js.JsEffectRunCompletionValue,
  issue : () -> @js_async.Promise[@publication_js.JsEffectRunCompletionValue],
  publish : (@publication_js.JsEffectRunCompletionValue) -> @js_async.Promise[
    @publication_js.JsEffectPublicationOutcome,
  ],
) -> @js_async.Promise[@publication_js.JsEffectRunCompletionValue] {
  @publication_js.complete_effect_run_publication_js(progress, issue, publish)
}

///|
#export_name("clientPublishEffectOutcome")
pub fn client_publish_effect_outcome(
  disposition : @publication.EffectRunPublicationDisposition,
  publish : () -> @js_async.Promise[@publication_js.JsEffectRunCompletionValue],
) -> @js_async.Promise[@publication_js.JsEffectPublicationOutcome] {
  @publication_js.publish_effect_outcome_js(disposition, publish)
}

///|
#export_name("clientPublishCompletedEffect")
pub fn client_publish_completed_effect(
  ports : @publication_js.JsCompletedEffectPublicationPorts,
) -> @js_async.Promise[@publication_js.JsEffectPublicationOutcome] {
  @publication_js.publish_completed_effect_js(ports)
}

///|
#export_name("clientReportRefusedEffectPublication")
pub fn client_report_refused_effect_publication(
  disposition : @publication.EffectRunPublicationDisposition,
  issued : @publication_js.JsEffectRunCompletionValue,
) -> @publication_js.JsEffectRunCompletionValue {
  @publication_js.report_refused_effect_publication_js(disposition, issued)
}

///|
#export_name("clientRunApprovedEffectExecution")
pub fn client_run_approved_effect_execution(
  ports : @publication_js.JsApprovedEffectExecution,
) -> @js_async.Promise[@publication_js.JsEffectExecutionValue] {
  @publication_js.run_approved_effect_js(ports)
}

///|
#export_name("clientReconcileRecordedEffectExecution")
pub fn client_reconcile_recorded_effect_execution(
  ports : @publication_js.JsRecordedEffectExecution,
) -> @js_async.Promise[@publication_js.JsEffectExecutionValue] {
  @publication_js.reconcile_recorded_effect_js(ports)
}
