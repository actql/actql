///|
// Project only decisions carried by the exact operator original. The Account
// and its adopted configuration still own which tuples can be delegated.
struct NativeOperatorPolicy {
  effect : NativeOperatorDecision?
}

///|
priv enum NativeOperatorDecision {
  PermitEffect(String)
  ReviewEffect
  RejectEffect
}

///|
pub fn native_operator_policy(
  body : Bytes,
) -> Result[NativeOperatorPolicy, NativeLocalAdoptionIssue] {
  try {
    let cursor = native_local_operator_settings_cursor(
      None,
      @utf8.decode(body),
      max_input_bytes=65536,
      max_nodes=8192,
    )
    guard @decode.closed_object(cursor, ["version", "calendar", "effect_policy"])
      is Ok(fields) else {
      return Err(InvalidInput)
    }
    guard @decode.required(fields, "version").bind(value => @decode.text(value))
      is Ok("actql-host/0.1") else {
      return Err(Encoding)
    }
    let effect = match @decode.field(fields, "effect_policy") {
      Missing => None
      ExplicitNull => return Err(InvalidInput)
      Present(value) => {
        guard @decode.closed_object(value, ["decision", "policy_contract_cid"])
          is Ok(policy) &&
          @decode.required(policy, "policy_contract_cid").bind(value => {
            @decode.text(value)
          })
          is Ok(cid) &&
          @publication.valid_contract_cid(cid) else {
          return Err(InvalidInput)
        }
        match
          @decode.required(policy, "decision").bind(value => @decode.text(value)) {
          Ok("allow") => Some(PermitEffect(cid))
          Ok("review") => Some(ReviewEffect)
          Ok("deny") => Some(RejectEffect)
          _ => return Err(InvalidInput)
        }
      }
    }
    Ok({ effect, })
  } catch {
    _ => Err(InvalidInput)
  }
}

///|
pub fn NativeLocalOperatorHostOriginal::operator_policy(
  self : Self,
) -> Result[NativeOperatorPolicy, NativeLocalAdoptionIssue] {
  self.policy
}

///|
fn NativeLocalRunPolicyBinding::operator_effect_policy(
  self : Self,
) -> NativeOperatorDecision? {
  match self.host.session.settings.operator_host {
    None => None
    Some(original) =>
      match original.policy {
        Ok(policy) => policy.effect
        Err(_) => Some(RejectEffect)
      }
  }
}

///|
// Derive the answer only for this current Account match, Preview and Request.
// No permit crosses a physical gate. Each gate must bind its exact tuple again.
fn operator_effect_answer(
  policy : NativeOperatorDecision?,
  account : @authorization.AdmittedAccountConfiguration,
  tuple : @authorization.AccessTuple,
  preview : String,
  context : String,
) -> @authorization.RuntimeAction? {
  guard policy is Some(PermitEffect(cid)) &&
    @authorization.evaluate_account(account, tuple) is Delegate(matched) &&
    @authorization.prepare_decision_request(
      matched,
      configuration_cid=account.configuration_cid(),
      boundary=EffectCommit,
      subject_cid=preview,
      context_cid=context,
      answering_authorities=[cid],
      required_claims=["effect_scope_approved"],
    )
    is Ok(request) else {
    return None
  }
  @authorization.admit_host_answer(
    request,
    Permit({ subject: request.subject(), authority: cid, }, [
      "effect_scope_approved",
    ]),
  ).to_option()
}
