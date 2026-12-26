///|
// Project only decisions carried by the exact operator original. The Account
// and its adopted configuration still own which tuples can be delegated.
struct NativeOperatorPolicy {
  account_file : String?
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
    guard @decode.closed_object(cursor, [
        "version", "calendar", "account_config", "effect_policy", "signers",
      ])
      is Ok(fields) else {
      return Err(InvalidInput)
    }
    guard @decode.required(fields, "version").bind(value => @decode.text(value))
      is Ok("actql-host/0.1") else {
      return Err(Encoding)
    }
    if @decode.lookup(fields, "signers") is Some(_) {
      guard admit_native_local_public_host_configuration(body)
        is Ok(configuration) &&
        configuration.signer_count() > 0 else {
        return Err(InvalidInput)
      }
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
    let account_file = match @decode.field(fields, "account_config") {
      Missing => None
      ExplicitNull => return Err(InvalidInput)
      Present(value) => {
        guard @decode.text(value) is Ok(path) &&
          registered_project_installation_file(path) is Some(name) else {
          return Err(InvalidInput)
        }
        Some(name)
      }
    }
    Ok({ account_file, effect, })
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

///|
// A path selects the already adopted Account. It cannot replace that Account
// or change the bytes used to derive its identity. Pin both physical originals.
fn NativeLocalOperatorHostOriginal::bind_operator_account(
  self : Self,
  adopted : Bytes,
  construction : ((@authorization.AccountConfigurationConstruction) -> Bool)?,
) -> Result[Self, NativeLocalAdoptionIssue] {
  let policy = match self.policy {
    Ok(policy) => policy
    Err(issue) => return Err(issue)
  }
  guard policy.account_file is Some(name) else { return Ok(self) }
  let observation = match self.root.observe_file(name) {
    Ok(value) => value
    Err(issue) => return Err(Filesystem(issue))
  }
  guard observation.generation() is Ok(current) &&
    current.size == adopted.length().to_int64() else {
    return Err(ForeignAccount)
  }
  match local_account_read(self.root, name, Some(current.size), construction) {
    Ok((body, generation)) if generation == current &&
      body == adopted &&
      observation.check_current() is Ok(_) =>
      Ok({ ..self, account: Some(observation), })
    Ok(_) => Err(ForeignAccount)
    Err(issue) => Err(issue)
  }
}
