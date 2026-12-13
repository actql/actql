///|
#external
pub type JsEffectRunCompletionValue

///|
extern "js" fn effect_progress_status(
  progress : JsEffectRunCompletionValue,
) -> String = "(progress) => progress.status"

///|
extern "js" fn effect_publication_error_code(
  cause : JsEffectRunCompletionValue,
) -> String = "(cause) => cause?.code"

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
extern "js" fn throw_effect_publication_error(
  cause : JsEffectRunCompletionValue,
) -> JsEffectRunCompletionValue = "(cause) => { throw cause; }"

///|
extern "js" fn with_effect_receipt(
  issued : @js_async.Promise[JsEffectRunCompletionValue],
  publish : (JsEffectRunCompletionValue) -> @js_async.Promise[
    JsEffectRunCompletionValue,
  ],
) -> @js_async.Promise[JsEffectRunCompletionValue] = "(issued, publish) => issued.then(publish)"

///|
extern "js" fn settle_effect_publication(
  publish : () -> @js_async.Promise[JsEffectRunCompletionValue],
  fulfilled : (JsEffectRunCompletionValue) -> JsEffectRunCompletionValue,
  rejected : (JsEffectRunCompletionValue) -> JsEffectRunCompletionValue,
) -> @js_async.Promise[JsEffectRunCompletionValue] =
  #|async (publish, fulfilled, rejected) => {
  #|  let completed;
  #|  try { completed = await publish(); } catch (cause) { return rejected(cause); }
  #|  return fulfilled(completed);
  #|}

///|
/// A waiting Effect has no receipt. A publication refusal can classify an
/// issued Set, while failure to issue that Set retains its original cause.
pub fn complete_effect_run_publication_js(
  progress : JsEffectRunCompletionValue,
  issue : () -> @js_async.Promise[JsEffectRunCompletionValue],
  publish : (JsEffectRunCompletionValue) -> @js_async.Promise[
    JsEffectRunCompletionValue,
  ],
) -> @js_async.Promise[JsEffectRunCompletionValue] {
  if effect_progress_status(progress) == "waiting" {
    return resolve_effect_progress("waiting", progress)
  }
  with_effect_receipt(issue(), issued => {
    settle_effect_publication(
      () => publish(issued),
      completed => effect_published_reply(progress, issued, completed),
      cause => {
        match effect_publication_error_code(cause) {
          "EffectfulRunNeedsReconciliation" =>
            effect_unpublished_reply("needs_reconciliation", progress, issued)
          "EffectfulRunFailed" =>
            effect_unpublished_reply("failed", progress, issued)
          _ => throw_effect_publication_error(cause)
        }
      },
    )
  })
}
