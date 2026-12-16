///|
#external
pub type JsCompletedEffectPublicationPorts

///|
type JsCommitEffectPrivate = () -> @js_async.Promise[Unit]

///|
type JsUseCompletedEffectPorts = (
  JsDeliveryValue,
  JsDeliveryValue,
  JsDeliveryValue,
  () -> JsDeliveryValue,
  () -> JsDeliveryValue,
  JsPublishEffectOutcome,
  () -> @js_async.Promise[Unit],
) -> @js_async.Promise[JsEffectPublicationOutcome]

///|
extern "js" fn with_completed_effect_ports(
  ports : JsCompletedEffectPublicationPorts,
  consume : JsUseCompletedEffectPorts,
) -> @js_async.Promise[JsEffectPublicationOutcome] =
  #|(ports, use) => use(ports.store, ports.computation, ports.captureHolding,
  #|  ports.resultOwner, ports.preparePrivate, ports.publish, ports.releasePayloads)

///|
#external
priv type CompletedEffectPrivateHoldings

///|
extern "js" fn new_completed_effect_private_holdings() -> CompletedEffectPrivateHoldings = "() => new WeakMap()"

///|
let completed_effect_private_holdings : CompletedEffectPrivateHoldings = new_completed_effect_private_holdings()

///|
extern "js" fn completed_effect_private_holding(
  holdings : CompletedEffectPrivateHoldings,
  computation : JsDeliveryValue,
) -> JsDeliveryValue = "(holdings, computation) => holdings.get(computation)"

///|
extern "js" fn remember_completed_effect_private_holding(
  holdings : CompletedEffectPrivateHoldings,
  computation : JsDeliveryValue,
  holding : JsDeliveryValue,
) -> Unit = "(holdings, computation, holding) => { holdings.set(computation, holding); }"

///|
extern "js" fn completed_effect_field(
  value : JsDeliveryValue,
  field : String,
) -> JsDeliveryValue = "(value, field) => value[field]"

///|
extern "js" fn completed_effect_missing(value : JsDeliveryValue) -> Bool = "value => value === undefined"

///|
extern "js" fn completed_effect_callable(value : JsDeliveryValue) -> Bool = "value => typeof value === 'function'"

///|
extern "js" fn completed_effect_call(
  value : JsDeliveryValue,
  name : String,
  argument : JsDeliveryValue,
) -> @js_async.Promise[JsDeliveryValue] = "(value, name, argument) => value[name](argument)"

///|
extern "js" fn completed_effect_wire(
  value : JsDeliveryValue,
) -> JsDeliveryValue = "value => JSON.stringify(value)"

///|
extern "js" fn completed_effect_same(
  left : JsDeliveryValue,
  right : JsDeliveryValue,
) -> Bool = "(left, right) => left === right"

///|
extern "js" fn bind_completed_effect_commit(
  holding : JsDeliveryValue,
) -> JsCommitEffectPrivate = "holding => holding.commit.bind(holding)"

///|
extern "js" fn begin_completed_effect_publication(
  owner : JsDeliveryValue,
  holding : JsDeliveryValue,
) -> Unit =
  #|(owner, holding) => {
  #|  owner.privateEffectOwner = holding;
  #|  owner.publicationFailure = undefined;
  #|}

///|
extern "js" fn record_completed_effect_publication_failure(
  owner : JsDeliveryValue,
  error : JsDeliveryValue,
) -> Unit = "(owner, error) => { owner.publicationFailure = Object.freeze({error}); }"

///|
extern "js" fn mark_completed_effect_published(owner : JsDeliveryValue) -> Unit = "owner => { owner.capturePublished = true; }"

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
    store,
    computation,
    original_capture,
    result_owner,
    prepare_private,
    publish,
    release_payloads,
  ) => {
    effect_publication_promise(() => {
      let current_owner : Ref[JsDeliveryValue?] = Ref(None)
      let complete : async () -> JsEffectPublicationOutcome = @publication.client_publish_completed_effect({
          confirm_capture: next => {
            () => {
              let can_inspect = delivery_sync(() => {
                completed_effect_callable(
                  completed_effect_field(store, "inspectPhysicalHolding"),
                )
              })
              let confirmed = if can_inspect {
                let observed = delivery_await(() => {
                  completed_effect_call(
                    store,
                    "inspectPhysicalHolding",
                    completed_effect_field(original_capture, "holding_cid"),
                  )
                })
                delivery_sync(() => {
                  completed_effect_same(
                    completed_effect_wire(observed),
                    completed_effect_wire(original_capture),
                  )
                })
              } else {
                false
              }
              let captured = if confirmed { Some(()) } else { None }
              next(captured)()
            }
          },
          confirm_record: (_, next) => {
            () => {
              let record = delivery_sync(() => {
                completed_effect_field(result_owner(), "captureRecordOwner")
              })
              let confirmed = if completed_effect_missing(record) {
                false
              } else {
                let observed = delivery_await(() => {
                  completed_effect_call(
                    store,
                    "confirmPrivateEvidence",
                    completed_effect_field(record, "binding"),
                  )
                })
                !completed_effect_missing(observed)
              }
              next(confirmed)()
            }
          },
          open_private: _ => {
            let commit = delivery_sync(() => {
              let prior = completed_effect_private_holding(
                completed_effect_private_holdings, computation,
              )
              let holding = if completed_effect_missing(prior) {
                let holding = prepare_private()
                remember_completed_effect_private_holding(
                  completed_effect_private_holdings, computation, holding,
                )
                holding
              } else {
                prior
              }
              let owner = result_owner()
              begin_completed_effect_publication(owner, holding)
              current_owner.val = Some(owner)
              bind_completed_effect_commit(holding)
            })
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
              record_completed_effect_publication_failure(
                current_owner.val.unwrap(),
                effect_publication_failure(error),
              )
            })
          },
          succeeded: publication => {
            effect_publication_state(publication) == "succeeded"
          },
          mark_published: _ => {
            delivery_sync(() => {
              mark_completed_effect_published(current_owner.val.unwrap())
            })
          },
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
