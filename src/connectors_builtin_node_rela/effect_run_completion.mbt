///|
#export_name("clientCompleteEffectRunPublication")
pub fn client_complete_effect_run_publication(
  progress : @publication_js.JsEffectRunCompletionValue,
  issue : () -> @js_async.Promise[@publication_js.JsEffectRunCompletionValue],
  publish : (@publication_js.JsEffectRunCompletionValue) -> @js_async.Promise[
    @publication_js.JsEffectRunCompletionValue,
  ],
) -> @js_async.Promise[@publication_js.JsEffectRunCompletionValue] {
  @publication_js.complete_effect_run_publication_js(progress, issue, publish)
}
