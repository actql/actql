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
extern "js" fn no_effect_settlement() -> JsEffectSettlementValue = "() => undefined"
