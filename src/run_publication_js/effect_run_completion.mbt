///|
#external
pub type JsEffectRunCompletionValue

///|
extern "js" fn effect_progress_status(
  progress : JsEffectRunCompletionValue,
) -> String = "(progress) => progress.status"

///|
pub type JsEffectPublicationOutcome = @publication_host.ClientEffectPublication[
  JsEffectRunCompletionValue,
]

///|
extern "js" fn resolve_effect_progress(
  status : String,
  progress : JsEffectRunCompletionValue,
) -> @js_async.Promise[JsEffectRunCompletionValue] = "(status, progress) => Promise.resolve(Object.freeze({status, progress}))"

///|
extern "js" fn effect_published_reply(
  progress : JsEffectRunCompletionValue,
  issued : JsEffectRunCompletionValue,
  completed : JsEffectRunCompletionValue,
) -> JsEffectRunCompletionValue = "(progress, issuedSet, completed) => Object.freeze({status: 'published', progress, issuedSet, completed})"

///|
extern "js" fn effect_unpublished_reply(
  status : String,
  progress : JsEffectRunCompletionValue,
  issued : JsEffectRunCompletionValue,
) -> JsEffectRunCompletionValue = "(status, progress, issuedSet) => Object.freeze({status, progress, issuedSet})"

///|
pub type JsPublishEffectOutcome = () -> @js_async.Promise[
  JsEffectPublicationOutcome,
]

///|
extern "js" fn with_effect_receipt(
  issued : @js_async.Promise[JsEffectRunCompletionValue],
  publish : (JsEffectRunCompletionValue) -> @js_async.Promise[
    JsEffectRunCompletionValue,
  ],
) -> @js_async.Promise[JsEffectRunCompletionValue] = "(issued, publish) => issued.then(publish)"

///|
extern "js" fn map_effect_publication(
  published : @js_async.Promise[JsEffectPublicationOutcome],
  project : (JsEffectPublicationOutcome) -> JsEffectRunCompletionValue,
) -> @js_async.Promise[JsEffectRunCompletionValue] = "(published, project) => published.then(project)"

///|
/// A waiting Effect has no receipt. A publication refusal can classify an
/// issued Set, while failures in the receipt and Store ports retain their
/// original causes.
pub fn complete_effect_run_publication_js(
  progress : JsEffectRunCompletionValue,
  issue : () -> @js_async.Promise[JsEffectRunCompletionValue],
  publish : (JsEffectRunCompletionValue) -> @js_async.Promise[
    JsEffectPublicationOutcome,
  ],
) -> @js_async.Promise[JsEffectRunCompletionValue] {
  if effect_progress_status(progress) == "waiting" {
    return resolve_effect_progress("waiting", progress)
  }
  with_effect_receipt(issue(), issued => {
    map_effect_publication(publish(issued), outcome => {
      match outcome {
        @publication_host.Published(completed) =>
          effect_published_reply(progress, issued, completed)
        @publication_host.NeedsReconciliation =>
          effect_unpublished_reply("needs_reconciliation", progress, issued)
        @publication_host.Failed =>
          effect_unpublished_reply("failed", progress, issued)
      }
    })
  })
}

///|
extern "js" fn refused_effect_progress() -> JsEffectRunCompletionValue = "() => Object.freeze({status: 'refused', dispatched: 0})"

///|
pub fn report_refused_effect_publication_js(
  disposition : @publication.EffectRunPublicationDisposition,
  issued : JsEffectRunCompletionValue,
) -> JsEffectRunCompletionValue {
  let status = match disposition {
    @publication.NeedsReconciliation => "needs_reconciliation"
    @publication.Publishable | @publication.Failed => "failed"
  }
  effect_unpublished_reply(status, refused_effect_progress(), issued)
}
