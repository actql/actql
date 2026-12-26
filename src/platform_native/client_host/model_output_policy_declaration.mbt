///|
/// One exact checked receiving port and producing Model occurrence. This
/// declaration is authenticated with its selected settings file and carries
/// no successful attempt, typed result, input-read, or exchange authority.
priv struct NativeModelOutputDeclaration {
  input : Int32
  stage : Int32
  step : Int32
  task : String
  binding : String
  profile : String
  schema : String
  receiving_binding : String
  classification : @environment.DataClassification
}

///|
/// Closed output evidence declared by the adopter. Transport and file custody
/// are kept by the caller that lends this original policy to a receiving Work.
priv struct NativeModelOutputPolicy {
  receiving_task : String
  receiving_profile : String
  declarations : Array[NativeModelOutputDeclaration]
}

///|
fn native_model_output_policy_cid(
  fields : @decode.ObjectView,
  field : String,
) -> String? {
  guard native_model_http_policy_text(fields, field, 71) is Some(cid) &&
    cid.length() == 71 &&
    cid.has_prefix("sha256:") else {
    return None
  }
  for index in 7..<71 {
    let digit = cid[index].to_int()
    if !((48 <= digit && digit <= 57) || (97 <= digit && digit <= 102)) {
      return None
    }
  }
  Some(cid)
}

///|
fn native_model_output_declaration(
  cursor : @decode.Cursor,
) -> NativeModelOutputDeclaration? {
  guard @decode.closed_object(cursor, [
      "classification", "input_index", "producer_binding_cid", "producer_profile_cid",
      "producer_schema_cid", "producer_stage", "producer_step", "producer_task_cid",
      "receiving_binding_cid",
    ])
    is Ok(fields) &&
    native_model_http_policy_integer(fields, "input_index", 0L, 2147483647L)
    is Some(input) &&
    native_model_http_policy_integer(fields, "producer_stage", 0L, 2147483647L)
    is Some(stage) &&
    native_model_http_policy_integer(fields, "producer_step", 0L, 2147483647L)
    is Some(step) &&
    native_model_output_policy_cid(fields, "producer_task_cid") is Some(task) &&
    native_model_output_policy_cid(fields, "producer_binding_cid")
    is Some(binding) &&
    native_model_output_policy_cid(fields, "producer_profile_cid")
    is Some(profile) &&
    native_model_output_policy_cid(fields, "producer_schema_cid")
    is Some(schema) &&
    native_model_output_policy_cid(fields, "receiving_binding_cid")
    is Some(receiving_binding) else {
    return None
  }
  let classification : @environment.DataClassification = match
    native_model_http_policy_text(fields, "classification", 16) {
    Some("public") => Public
    Some("internal") => Internal
    Some("confidential") => Confidential
    Some("restricted") => Restricted
    _ => return None
  }
  Some({
    input: input.to_int(),
    stage: stage.to_int(),
    step: step.to_int(),
    task,
    binding,
    profile,
    schema,
    receiving_binding,
    classification,
  })
}

///|
/// Admit only the existing closed wire. The caller funds the selected array
/// against its known receiving inventory (or the bounded adoption document).
fn read_native_model_output_policy(
  cursor : @decode.Cursor,
  max_declarations : Int32,
) -> NativeModelOutputPolicy? {
  guard @decode.closed_object(cursor, [
      "inputs", "receiving_profile_cid", "receiving_task_cid", "version",
    ])
    is Ok(fields) &&
    native_model_output_policy_cid(fields, "receiving_task_cid")
    is Some(receiving_task) &&
    native_model_output_policy_cid(fields, "receiving_profile_cid")
    is Some(receiving_profile) &&
    native_model_http_policy_text(fields, "version", 64) ==
    Some("actql-local-model-output-policy/0.1") &&
    @decode.lookup(fields, "inputs") is Some(inputs) &&
    @decode.array_length(inputs) is Some(count) &&
    count > 0 &&
    count <= max_declarations else {
    return None
  }
  let declarations = Array(capacity=count)
  let mut previous = (-1, -1, -1)
  for index in 0..<count {
    guard @decode.element_at(inputs, index).bind(
        native_model_output_declaration,
      )
      is Some(declaration) else {
      return None
    }
    let current = (declaration.input, declaration.stage, declaration.step)
    if current <= previous {
      return None
    }
    previous = current
    declarations.push(declaration)
  }
  Some({ receiving_task, receiving_profile, declarations, })
}

///|
/// Bind the same declaration against the checked receiving inventory and its
/// original provider evidence. A declaration may only strengthen the class.
fn NativeModelOutputPolicy::matches_receiving(
  self : Self,
  pending : @host.ClientInferPendingEgress,
  task : String,
  profile : String,
  binding : String,
) -> Bool {
  self.receiving_task == task &&
  self.receiving_profile == profile &&
  self.declarations.length() ==
  @host.client_infer_pending_egress_result_count(pending) &&
  self.declarations.all(declaration => {
    declaration.receiving_binding == binding &&
    @host.client_infer_pending_egress_accepts_classification(
      pending,
      declaration.classification,
    )
  })
}
