///|
#external
pub type JsApprovedEffectExecution

///|
#external
pub type JsRecordedEffectExecution

///|
#external
pub type JsEffectExecutionValue

///|
type JsEffectExecutionPredicate = (JsEffectExecutionValue) -> Bool

///|
type JsUseApprovedEffectExecution = (
  () -> @js_async.Promise[JsEffectExecutionValue],
  () -> JsEffectExecutionValue,
  (JsEffectExecutionValue) -> JsEffectExecutionValue,
  (JsEffectExecutionValue) -> JsEffectExecutionValue,
  JsEffectExecutionPredicate,
  JsEffectExecutionPredicate,
  (JsEffectExecutionValue) -> Unit,
  JsEffectExecutionPredicate,
  () -> JsEffectExecutionValue,
  (JsEffectExecutionValue, JsEffectExecutionValue) -> JsEffectExecutionValue,
  () -> JsEffectExecutionValue,
) -> @js_async.Promise[JsEffectExecutionValue]

///|
extern "js" fn with_approved_effect_execution(
  ports : JsApprovedEffectExecution,
  consume : JsUseApprovedEffectExecution,
) -> @js_async.Promise[JsEffectExecutionValue] =
  #|(ports, consume) => consume(ports.dispatch, ports.readReceipts,
  #|  ports.settleUnpublished, ports.publish, ports.isStaleClaim,
  #|  ports.isEvidenceDenied, ports.observeFailure, ports.isPreSendRefusal,
  #|  ports.refuseUnsent, ports.combineFailures, ports.repeatDeferral)

///|
type JsUseRecordedEffectExecution = (
  () -> @js_async.Promise[JsEffectExecutionValue],
  (JsEffectExecutionValue) -> JsEffectExecutionValue,
  JsEffectExecutionPredicate,
  (JsEffectExecutionValue) -> JsEffectExecutionValue,
) -> @js_async.Promise[JsEffectExecutionValue]

///|
extern "js" fn with_recorded_effect_execution(
  ports : JsRecordedEffectExecution,
  consume : JsUseRecordedEffectExecution,
) -> @js_async.Promise[JsEffectExecutionValue] =
  #|(ports, consume) => consume(ports.observe, ports.settleUnpublished,
  #|  ports.canPublish, ports.publish)

///|
extern "js" fn effect_execution_deferred(
  progress : JsEffectExecutionValue,
) -> Bool = "(progress) => 'status' in progress"

///|
extern "js" fn effect_execution_value_absent(
  value : JsEffectExecutionValue,
) -> Bool = "(value) => value === undefined"

///|
extern "js" fn effect_execution_no_value() -> JsEffectExecutionValue = "() => undefined"

///|
fn effect_execution_option(
  value : JsEffectExecutionValue,
) -> JsEffectExecutionValue? {
  if effect_execution_value_absent(value) {
    None
  } else {
    Some(value)
  }
}

///|
extern "js" fn effect_execution_status(
  status : JsEffectExecutionValue,
) -> JsEffectExecutionValue = "(status) => ({status})"

///|
extern "js" fn effect_execution_is_failed(
  status : JsEffectExecutionValue,
) -> Bool = "(status) => status === 'failed'"

///|
extern "js" fn resolve_effect_execution(
  reply : @js_async.Promise[JsResultDeliveryRowReply],
) -> @js_async.Promise[JsEffectExecutionValue] =
  #|(reply) => reply.then(({failed, value}) => {
  #|  if (failed) throw value;
  #|  return value;
  #|})

///|
fn effect_execution_promise(
  execute : async () -> JsEffectExecutionValue,
) -> @js_async.Promise[JsEffectExecutionValue] {
  resolve_effect_execution(
    @js_async.Promise::from_async(() => {
      delivery_reply(false, delivery_value(execute())) catch {
        JsDeliveryRefusal(cause) => delivery_reply(true, cause)
        error =>
          delivery_reply(true, delivery_internal_error(error.to_string()))
      }
    }),
  )
}

///|
pub fn run_approved_effect_js(
  ports : JsApprovedEffectExecution,
) -> @js_async.Promise[JsEffectExecutionValue] {
  with_approved_effect_execution(ports, (
    dispatch,
    read_receipts,
    settle_unpublished,
    publish,
    stale_claim,
    denied_evidence,
    observe_failure,
    pre_send_refusal,
    refuse_unsent,
    combine_failures,
    repeat_deferral,
  ) => {
    effect_execution_promise(() => {
      let execute : async () -> JsEffectExecutionValue = @publication.client_run_approved_effect(
        next => {
          () => {
            let attempted : Result[
              JsEffectExecutionValue,
              JsEffectExecutionValue,
            ] = Ok(delivery_await(dispatch)) catch {
              JsDeliveryRefusal(cause) => Err(delivery_cast(cause))
              error => raise error
            }
            let progress : @publication.ClientEffectDispatchProgress[
              JsEffectExecutionValue,
            ] = match attempted {
              Ok(value) =>
                if delivery_sync(() => effect_execution_deferred(value)) {
                  ExecutionDeferred
                } else {
                  ExecutionAdvanced
                }
              Err(cause) => ExecutionInterrupted(cause)
            }
            next(progress)()
          }
        },
        {
          read_receipts: () => delivery_sync(read_receipts),
          settle_unpublished: Some(receipts => {
            effect_execution_option(
              delivery_sync(() => settle_unpublished(receipts)),
            ).map(effect_execution_status)
          }),
          publish: receipts => delivery_sync(() => publish(receipts)),
        },
        Some({
          stale_claim: cause => delivery_sync(() => stale_claim(cause)),
          denied_evidence: cause => delivery_sync(() => denied_evidence(cause)),
          observe_failure: cause => delivery_sync(() => observe_failure(cause)),
          pre_send_refusal: cause => {
            delivery_sync(() => pre_send_refusal(cause))
          },
          refuse_unsent: () => {
            let status = delivery_sync(refuse_unsent)
            if effect_execution_is_failed(status) {
              Some(effect_execution_status(status))
            } else {
              None
            }
          },
        }),
        outcome => {
          () => {
            match outcome {
              Completed(value) => value
              DispatchFailed(cause) =>
                raise JsDeliveryRefusal(delivery_value(cause))
              CompletionFailed(cause, JsDeliveryRefusal(secondary)) =>
                raise JsDeliveryRefusal(
                  delivery_value(
                    delivery_sync(() => {
                      combine_failures(cause, delivery_cast(secondary))
                    }),
                  ),
                )
              CompletionFailed(_, error) => raise error
              RepeatDeferral => delivery_sync(repeat_deferral)
            }
          }
        },
      )
      execute()
    })
  })
}

///|
pub fn reconcile_recorded_effect_js(
  ports : JsRecordedEffectExecution,
) -> @js_async.Promise[JsEffectExecutionValue] {
  with_recorded_effect_execution(ports, (observe, settle, can_publish, publish) => {
    effect_execution_promise(() => {
      let execute : async () -> JsEffectExecutionValue = @publication.client_reconcile_recorded_effect(
        next => () => next(delivery_await(observe))(),
        @publication.MayRemainUnpublished(
          receipts => {
            effect_execution_option(delivery_sync(() => settle(receipts)))
          },
          receipts => delivery_sync(() => can_publish(receipts)),
        ),
        receipts => delivery_sync(() => publish(receipts)),
        outcome => () => outcome.unwrap_or_else(effect_execution_no_value),
      )
      execute()
    })
  })
}
