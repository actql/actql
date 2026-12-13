///|
#external
pub type JsCompletedEffectPublicationPorts

///|
type JsCommitEffectPrivate = () -> @js_async.Promise[Unit]

///|
type JsUseCompletedEffectPorts = (
  () -> @js_async.Promise[Bool],
  () -> @js_async.Promise[Bool],
  () -> JsCommitEffectPrivate,
  JsPublishEffectOutcome,
  (JsDeliveryValue) -> Unit,
  () -> Unit,
  () -> @js_async.Promise[Unit],
) -> @js_async.Promise[JsEffectPublicationOutcome]

///|
extern "js" fn with_completed_effect_ports(
  ports : JsCompletedEffectPublicationPorts,
  consume : JsUseCompletedEffectPorts,
) -> @js_async.Promise[JsEffectPublicationOutcome] =
  #|(ports, use) => use(ports.confirmCapture, ports.confirmRecord,
  #|  ports.openPrivate, ports.publish, ports.rememberFailure,
  #|  ports.markPublished, ports.releasePayloads)

///|
extern "js" fn effect_publication_state(
  publication : JsEffectRunCompletionValue,
) -> String = "(completed) => completed.publication.state"

///|
extern "js" fn effect_publication_idempotent(
  publication : JsEffectRunCompletionValue,
) -> Bool = "(completed) => completed.publication.idempotent"

///|
extern "js" fn completed_effect_port_error(code : String) -> JsDeliveryValue = "(code) => Object.assign(new Error(code), {code})"

///|
extern "js" fn resolve_effect_publication(
  reply : @js_async.Promise[JsResultDeliveryRowReply],
) -> @js_async.Promise[JsEffectPublicationOutcome] =
  #|(reply) => reply.then(({failed, value}) => {
  #|  if (failed) throw value;
  #|  return value;
  #|})

///|
fn effect_publication_failure(error : Error) -> JsDeliveryValue {
  match error {
    JsDeliveryRefusal(cause) => cause
    @publication.ClientEffectCaptureUnavailable =>
      completed_effect_port_error("CompletedEffectfulCaptureUnavailable")
    @publication.ClientEffectCaptureRecordUnavailable =>
      completed_effect_port_error("CompletedEffectfulCaptureRecordUnavailable")
    error => delivery_internal_error(error.to_string())
  }
}

///|
fn effect_publication_promise(
  publish : async () -> JsEffectPublicationOutcome,
) -> @js_async.Promise[JsEffectPublicationOutcome] {
  resolve_effect_publication(
    @js_async.Promise::from_async(() => {
      delivery_reply(false, delivery_value(publish())) catch {
        error => delivery_reply(true, effect_publication_failure(error))
      }
    }),
  )
}

///|
pub fn publish_effect_outcome_js(
  disposition : @publication.EffectRunPublicationDisposition,
  publish : () -> @js_async.Promise[JsEffectRunCompletionValue],
) -> @js_async.Promise[JsEffectPublicationOutcome] {
  effect_publication_promise(() => {
    @publication.client_publish_effect_outcome(disposition, () => {
      delivery_await(publish)
    })
  })
}

///|
pub fn publish_completed_effect_js(
  ports : JsCompletedEffectPublicationPorts,
) -> @js_async.Promise[JsEffectPublicationOutcome] {
  with_completed_effect_ports(ports, (
    confirm_capture,
    confirm_record,
    open_private,
    publish,
    remember_failure,
    mark_published,
    release_payloads,
  ) => {
    effect_publication_promise(() => {
      let complete : async () -> JsEffectPublicationOutcome = @publication.client_publish_completed_effect({
          confirm_capture: next => {
            () => {
              let captured = if delivery_await(confirm_capture) {
                Some(())
              } else {
                None
              }
              next(captured)()
            }
          },
          confirm_record: (_, next) => {
            () => next(delivery_await(confirm_record))()
          },
          open_private: _ => {
            let commit = delivery_sync(open_private)
            next => {
              () => {
                let prepared = Ok(delivery_await(commit)) catch {
                  error => Err(error)
                }
                next(prepared)()
              }
            }
          },
          publish: (_, next) => {
            () => {
              let published = Ok(delivery_await(publish)) catch {
                error => Err(error)
              }
              next(published)()
            }
          },
          remember_failure: error => {
            delivery_sync(() => {
              remember_failure(effect_publication_failure(error))
            })
          },
          succeeded: publication => {
            effect_publication_state(publication) == "succeeded"
          },
          mark_published: _ => delivery_sync(mark_published),
          idempotent: effect_publication_idempotent,
          release_payloads: (_, finish) => {
            () => {
              delivery_await(release_payloads)
              finish()()
            }
          },
          finish: result => () => result,
        },
      )
      complete()
    })
  })
}
