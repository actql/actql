///|
#external
pub type JsEffectSettlementPorts

///|
#external
pub type JsEffectSettlementValue

///|
extern "js" fn JsEffectSettlementValue::is_absent(self : Self) -> Bool = "(value) => value === undefined"

///|
extern "js" fn JsEffectSettlementValue::projection_kind(self : Self) -> String = "(projection) => projection?.kind ?? ''"

///|
extern "js" fn JsEffectSettlementValue::has_provider_evidence(
  self : Self,
) -> Bool = "(projection) => projection?.providerEvidence !== undefined"

///|
fn effect_response_projection(
  kind : String,
) -> @effect.EffectResponseProjection {
  match kind {
    "provider-response" => ProviderResponse
    "typed-response" | "typed-success-response" | "typed-failure-response" =>
      TerminalResponse
    _ => Unverified
  }
}

///|
fn effect_outcome_state(state : String) -> @effect.EffectRowState? {
  match state {
    "applied" => Some(@effect.Applied)
    "failed" => Some(@effect.Failed)
    _ => None
  }
}

///|
#export_name("clientStartEffectResponseConfirmation")
pub fn client_start_effect_response_confirmation(
  confirmation : JsEffectSettlementValue,
  projection : JsEffectSettlementValue,
  operation_phase : String,
  start : (
    JsEffectSettlementValue,
    JsEffectSettlementValue,
    () -> String,
    (JsEffectSettlementValue) -> JsEffectSettlementValue,
  ) -> JsEffectSettlementValue,
  invalid_plan : () -> String,
) -> JsEffectSettlementValue {
  if confirmation.is_absent() ||
    !@effect.effect_response_needs_confirmation(
      effect_response_projection(projection.projection_kind()),
      () => projection.has_provider_evidence(),
    ) {
    return no_effect_settlement()
  }
  start(
    confirmation,
    projection,
    () => {
      match operation_phase {
        "apply" => "apply-confirm"
        "resume" => "resume-confirm"
        _ => invalid_plan()
      }
    },
    confirmed => if confirmed.is_absent() { projection } else { confirmed },
  )
}

///|
extern "js" fn effect_recovery_continuation(
  continuation : ((JsEffectSettlementValue) -> JsEffectSettlementValue) -> JsEffectSettlementValue,
) -> JsEffectSettlementValue =
  #|continuation => continuation

///|
extern "js" fn JsEffectSettlementValue::continue_recovery(
  self : Self,
  finish : (JsEffectSettlementValue) -> JsEffectSettlementValue,
) -> JsEffectSettlementValue = "(continueRecovery, finish) => continueRecovery(finish)"

///|
#export_name("clientContinueEffectResponseRecovery")
pub fn client_continue_effect_response_recovery(
  recovered : JsEffectSettlementValue,
  finish : (JsEffectSettlementValue) -> JsEffectSettlementValue,
) -> JsEffectSettlementValue {
  if recovered.is_absent() {
    finish(no_effect_settlement())
  } else {
    recovered.continue_recovery(finish)
  }
}

///|
#export_name("clientRecoverEffectResponseProjection")
pub fn client_recover_effect_response_projection(
  confirmation : JsEffectSettlementValue,
  outcome_is_recorded : () -> Bool,
  commit_original : () -> Unit,
  project_stored : () -> JsEffectSettlementValue,
) -> JsEffectSettlementValue {
  let result : Result[
    @effect.EffectRecoveredProjection[JsEffectSettlementValue],
    Unit,
  ] = @effect.recover_effect_response_projection(
    !confirmation.is_absent(),
    outcome_is_recorded,
    () => {
      commit_original()
      Ok(())
    },
    () => Ok(project_stored()),
  )
  match result {
    Ok(RetainedOutcome) =>
      effect_recovery_continuation(_ => no_effect_settlement())
    Ok(Reprojected(projected)) =>
      effect_recovery_continuation(finish => finish(projected))
    Err(_) => abort("Unreachable JS recovery port result")
  }
}

///|
extern "js" fn JsEffectSettlementPorts::outcome_state(self : Self) -> String = "(ports) => ports.outcomeState() ?? ''"

///|
extern "js" fn JsEffectSettlementPorts::record(
  self : Self,
) -> JsEffectSettlementValue = "(ports) => ports.record()"

///|
extern "js" fn JsEffectSettlementPorts::commit(
  self : Self,
) -> JsEffectSettlementValue = "(ports) => ports.commit()"

///|
extern "js" fn JsEffectSettlementPorts::invalid_outcome(
  self : Self,
) -> JsEffectSettlementValue = "(ports) => ports.invalidOutcome()"

///|
extern "js" fn no_effect_settlement() -> JsEffectSettlementValue = "() => undefined"

///|
extern "js" fn committed_effect_settlement(
  receipt : JsEffectSettlementValue,
  transition : JsEffectSettlementValue,
) -> JsEffectSettlementValue =
  #|(outcomeReceipt, terminal) => Object.freeze({outcomeReceipt, terminal})

///|
#export_name("clientSettleEffectResponse")
pub fn client_settle_effect_response(
  projection_kind : String,
  ports : JsEffectSettlementPorts,
) -> JsEffectSettlementValue {
  // Synchronous JS port exceptions leave this call with their original
  // identity. Only returns from these calls are wrapped as successful writes.
  let result : Result[
    (JsEffectSettlementValue, JsEffectSettlementValue)?,
    @effect.EffectResponseSettlementIssue[Unit],
  ] = @effect.settle_effect_response(
    effect_response_projection(projection_kind),
    () => effect_outcome_state(ports.outcome_state()),
    () => Ok(ports.record()),
    () => Ok(ports.commit()),
  )
  match result {
    Ok(None) => no_effect_settlement()
    Ok(Some((receipt, transition))) =>
      committed_effect_settlement(receipt, transition)
    Err(InvalidOutcome) => ports.invalid_outcome()
    Err(Store(_)) => abort("Unreachable JS settlement port result")
  }
}
