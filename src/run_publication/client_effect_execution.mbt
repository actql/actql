///|
pub(all) enum ClientEffectDispatchProgress[Cause] {
  ExecutionAdvanced
  ExecutionDeferred
  ExecutionInterrupted(Cause)
}

///|
pub(all) enum ClientEffectExecutionOutcome[Value, Cause] {
  Completed(Value)
  DispatchFailed(Cause)
  CompletionFailed(Cause, Error)
  RepeatDeferral
}

///|
pub(all) struct ClientEffectExecutionCompletion[Receipts, Value] {
  read_receipts : () -> Receipts raise
  settle_unpublished : ((Receipts) -> Value? raise)?
  publish : (Receipts) -> Value raise
}

///|
pub(all) struct ClientEffectLiveInterruption[Value, Cause] {
  stale_claim : (Cause) -> Bool raise
  denied_evidence : (Cause) -> Bool raise
  observe_failure : (Cause) -> Unit raise
  pre_send_refusal : (Cause) -> Bool raise
  refuse_unsent : () -> Value? raise
}

///|
fn[Receipts, Value] ClientEffectExecutionCompletion::settle(
  self : Self[Receipts, Value],
  receipts : Receipts,
) -> Value? raise {
  match self.settle_unpublished {
    Some(settle) => settle(receipts)
    None => None
  }
}

///|
/// The approved entry alone can dispatch. Once the send returns, only its
/// retained receipts can decide the terminal result. An interruption may
/// record a refusal or an unresolved outcome, but cannot publish or resend.
pub fn[Receipts, Value, Cause, Reply] client_run_approved_effect(
  dispatch : ((ClientEffectDispatchProgress[Cause]) -> Reply raise) -> Reply raise,
  completion : ClientEffectExecutionCompletion[Receipts, Value],
  interruption : ClientEffectLiveInterruption[Value, Cause]?,
  finish : (ClientEffectExecutionOutcome[Value, Cause]) -> Reply,
) -> Reply raise {
  dispatch(progress => {
    let outcome = match progress {
      ExecutionAdvanced => {
        let receipts = (completion.read_receipts)()
        let terminal = match completion.settle(receipts) {
          Some(value) => value
          None => (completion.publish)(receipts)
        }
        Completed(terminal)
      }
      ExecutionDeferred => RepeatDeferral
      ExecutionInterrupted(cause) =>
        match interruption {
          Some(live) =>
            if (live.stale_claim)(cause) || (live.denied_evidence)(cause) {
              DispatchFailed(cause)
            } else {
              match
                (try {
                  (live.observe_failure)(cause)
                  let receipts = (completion.read_receipts)()
                  let settled = completion.settle(receipts)
                  if settled is Some(_) || !(live.pre_send_refusal)(cause) {
                    Ok(settled)
                  } else {
                    Ok((live.refuse_unsent)())
                  }
                } catch {
                  secondary => Err(secondary)
                }) {
                Ok(Some(value)) => Completed(value)
                Ok(None) => DispatchFailed(cause)
                Err(secondary) => CompletionFailed(cause, secondary)
              }
            }
          None => DispatchFailed(cause)
        }
    }
    finish(outcome)
  })
}

///|
pub(all) enum ClientRecordedEffectEvidence[Receipts, Value] {
  AppliedReceipts
  MayRemainUnpublished((Receipts) -> Value? raise, (Receipts) -> Bool raise)
}

///|
/// The recorded entry can only observe and settle the original attempt. It
/// receives no dispatch port and leaves an unresolved receipt in custody.
pub fn[Receipts, Value, Reply] client_reconcile_recorded_effect(
  observe : ((Receipts) -> Reply raise) -> Reply raise,
  evidence : ClientRecordedEffectEvidence[Receipts, Value],
  publish : (Receipts) -> Value raise,
  finish : (Value?) -> Reply,
) -> Reply raise {
  observe(receipts => {
    let outcome = match evidence {
      AppliedReceipts => Some(publish(receipts))
      MayRemainUnpublished(settle, can_publish) =>
        match settle(receipts) {
          Some(value) => Some(value)
          None =>
            if can_publish(receipts) {
              Some(publish(receipts))
            } else {
              None
            }
        }
    }
    finish(outcome)
  })
}
