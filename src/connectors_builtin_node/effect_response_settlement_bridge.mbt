///|
#external
pub type JsEffectSettlementPorts

///|
#external
pub type JsEffectSettlementValue

///|
#export_name("clientEffectRowDataMatches")
pub fn client_effect_row_data_matches(left : String, right : String) -> Bool {
  @effect.effect_row_data_matches(left, right)
}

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
    "typed-success-response" | "typed-failure-response" => TerminalResponse
    _ => Unverified
  }
}

///|
#export_name("clientEffectResponseNeedsConfirmation")
pub fn client_effect_response_needs_confirmation(
  projection : JsEffectSettlementValue,
) -> Bool {
  @effect.effect_response_needs_confirmation(
    effect_response_projection(projection.projection_kind()),
    () => projection.has_provider_evidence(),
  )
}

///|
extern "js" fn retained_effect_outcome() -> JsEffectSettlementValue =
  #|() => Object.freeze({kind: 'retained-outcome'})

///|
extern "js" fn recovered_effect_projection(
  projected : JsEffectSettlementValue,
) -> JsEffectSettlementValue =
  #|(projected) => Object.freeze({kind: 'projection', projected})

///|
#export_name("clientRecoverEffectResponseProjection")
pub fn client_recover_effect_response_projection(
  confirmation_available : Bool,
  outcome_is_recorded : () -> Bool,
  commit_original : () -> Unit,
  project_stored : () -> JsEffectSettlementValue,
) -> JsEffectSettlementValue {
  let result : Result[
    @effect.EffectRecoveredProjection[JsEffectSettlementValue],
    Unit,
  ] = @effect.recover_effect_response_projection(
    confirmation_available,
    outcome_is_recorded,
    () => {
      commit_original()
      Ok(())
    },
    () => Ok(project_stored()),
  )
  match result {
    Ok(RetainedOutcome) => retained_effect_outcome()
    Ok(Reprojected(projected)) => recovered_effect_projection(projected)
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
    () => {
      match ports.outcome_state() {
        "applied" => Some(@effect.Applied)
        "failed" => Some(@effect.Failed)
        _ => None
      }
    },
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
