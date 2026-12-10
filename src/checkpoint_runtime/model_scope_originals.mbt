///|
pub(all) suberror ModelOriginalFailure {
  ModelOriginalFailed(String)
}

///|
pub fn model_original_text(
  value : Json,
  name : String,
) -> String raise ModelOriginalFailure {
  guard value is Object(object) && object.get(name) is Some(String(text)) else {
    raise ModelOriginalFailed("MissingModelOriginal:" + name)
  }
  text
}

///|
pub fn parse_model_original(text : String) -> Json raise ModelOriginalFailure {
  let bounds = installed_checkpoint_wire_limits()
  if @source.parse_json(text, {
      max_input_bytes: bounds.max_wire_bytes,
      max_nodes: bounds.max_nodes,
      max_depth: bounds.max_depth,
    })
    is Err(_) {
    raise ModelOriginalFailed("ModelOriginalLimits")
  }
  @core_json.parse(text) catch {
    _ => raise ModelOriginalFailed("InvalidModelOriginal")
  }
}

///|
pub fn admit_model_original_evidence(
  name : String,
  wire : String,
) -> @publication.RunEvidenceValue raise ModelOriginalFailure {
  let bounds = installed_checkpoint_wire_limits()
  match
    @publication.admit_run_evidence_value(
      name,
      wire,
      bounds.max_wire_bytes,
      bounds.max_nodes,
      bounds.max_depth,
    ) {
    Ok(value) => {
      if @publication.run_evidence_value_json(value) != wire {
        raise ModelOriginalFailed("NoncanonicalModelOriginal:" + name)
      }
      value
    }
    Err(issue) => raise ModelOriginalFailed(@debug.to_string(issue))
  }
}

///|
fn model_contract(
  name : String,
  wire : String,
) -> @publication.PublicationContract raise ModelOriginalFailure {
  let bounds = installed_checkpoint_wire_limits()
  match
    @publication.admit_publication_contract(
      name,
      wire,
      bounds.max_wire_bytes,
      bounds.max_nodes,
      bounds.max_depth,
    ) {
    Ok(value) => {
      if @publication.publication_contract_json(value) != wire {
        raise ModelOriginalFailed("NoncanonicalModelOriginal:" + name)
      }
      value
    }
    Err(issue) => raise ModelOriginalFailed(@debug.to_string(issue))
  }
}

///|
pub fn read_model_original_run(
  text : String,
) -> (@publication.RunPublicationAdmission, @publication.PublicationContract) raise ModelOriginalFailure {
  let original = parse_model_original(text)
  let template = admit_model_original_evidence(
    "bound_invocation_template",
    model_original_text(original, "boundInvocationTemplateWire"),
  )
  let prepared = admit_model_original_evidence(
    "prepared_invocation",
    model_original_text(original, "preparedInvocationWire"),
  )
  let authorization = admit_model_original_evidence(
    "run_authorization",
    model_original_text(original, "runAuthorizationWire"),
  )
  let plan = model_contract(
    "compiled_plan",
    model_original_text(original, "compiledPlanWire"),
  )
  let definition = model_contract(
    "run_definition",
    model_original_text(original, "runDefinitionWire"),
  )
  let admission = match
    @publication.admit_run_publication(template, prepared, authorization, plan) {
    Ok(value) => value
    Err(issue) => raise ModelOriginalFailed(@debug.to_string(issue))
  }
  if @publication.check_model_original_run_binding(admission, definition)
    is Err(_) {
    raise ModelOriginalFailed("ModelRunBindingMismatch")
  }
  (admission, definition)
}

///|
pub fn model_original_integer(
  value : Json,
  name : String,
) -> Int64 raise ModelOriginalFailure {
  guard value is Object(object) &&
    object.get(name) is Some(Number(number, ..)) &&
    @scalar.read_safe_integer(number) is Some(integer) else {
    raise ModelOriginalFailed("InvalidModelInteger:" + name)
  }
  integer
}

///|
fn model_boundary(
  value : Json,
) -> @publication.ModelInvocationBoundary raise ModelOriginalFailure {
  {
    unit_id: model_original_text(value, "unit_id"),
    task_index: model_original_integer(value, "task_index"),
    strategy_revision: model_original_integer(value, "strategy_revision"),
    inference_barrier_cid: model_original_text(value, "inference_barrier_cid"),
    account_id: model_original_text(value, "account_id"),
    configuration_cid: model_original_text(value, "configuration_cid"),
    entry_id: model_original_text(value, "entry_id"),
    principal: model_original_text(value, "principal"),
    connection: model_original_text(value, "connection"),
    resource: model_original_text(value, "resource"),
    context_cid: model_original_text(value, "context_cid"),
    installation_revision_cid: model_original_text(
      value, "installation_revision_cid",
    ),
    configuration_contract_cid: model_original_text(
      value, "configuration_contract_cid",
    ),
    provider_configuration_cid: model_original_text(
      value, "provider_configuration_cid",
    ),
  }
}

///|
pub fn model_original_field(
  value : Json,
  name : String,
) -> Json raise ModelOriginalFailure {
  guard value is Object(map) && map.get(name) is Some(item) else {
    raise ModelOriginalFailed("MissingModelOriginal:" + name)
  }
  item
}

///|
/// Restore the exact retained Run, scope, provider, input and ordered slots.
/// Their physical custody and current approval are established by the caller.
pub fn read_model_scope_originals(
  request : Json,
) -> @publication.BoundModelInvocationScope raise ModelOriginalFailure {
  let (admission, definition) = read_model_original_run(
    model_original_text(request, "originalRunWire"),
  )
  let prepared_wire = model_original_text(request, "preparedInvocationWire")
  if prepared_wire !=
    @publication.run_evidence_value_json(
      @publication.run_publication_prepared(admission),
    ) {
    raise ModelOriginalFailed("ModelPreparedInvocationMismatch")
  }
  let scope = admit_model_original_evidence(
    "model_invocation_scope",
    model_original_text(request, "scopeWire"),
  )
  let provider = admit_model_original_evidence(
    "model_provider_binding",
    model_original_text(request, "providerBindingWire"),
  )
  let input = admit_model_original_evidence(
    "model_input_artifact",
    model_original_text(request, "inputArtifactWire"),
  )
  guard model_original_field(request, "slotWires") is Array(wires) else {
    raise ModelOriginalFailed("MissingModelInventory")
  }
  if wires.length() > installed_checkpoint_wire_limits().max_nodes {
    raise ModelOriginalFailed("ModelOriginalLimits")
  }
  let slots : Array[@publication.RunEvidenceValue] = []
  for wire in wires {
    guard wire is String(text) else {
      raise ModelOriginalFailed("InvalidModelInventory")
    }
    slots.push(admit_model_original_evidence("model_call_slot", text))
  }
  let boundary = model_boundary(
    model_original_field(request, "expectedBoundary"),
  )
  let bound = match
    @publication.bind_model_invocation_scope(
      admission, definition, scope, provider, input, slots, boundary,
    ) {
    Ok(value) => value
    Err(issue) => raise ModelOriginalFailed(@debug.to_string(issue))
  }
  bound
}

///|
/// Project the bound scope from the original authenticated input snapshot.
pub fn read_captured_model_scope(
  snapshot : Json,
  expected_scope : String,
) -> @publication.BoundModelInvocationScope raise ModelOriginalFailure {
  if model_original_text(snapshot, "version") !=
    "actql-installed-model-input/0.1" ||
    model_original_text(snapshot, "scopeCid") != expected_scope {
    raise ModelOriginalFailed("ModelSnapshotBindingMismatch")
  }
  let scope = read_model_scope_originals(
    model_original_field(snapshot, "originals"),
  )
  if @publication.model_invocation_scope_cid(scope) != expected_scope ||
    @publication.model_invocation_scope_input_cid(scope) !=
    model_original_text(snapshot, "inputArtifactCid") {
    raise ModelOriginalFailed("ModelSnapshotBindingMismatch")
  }
  scope
}

///|
pub fn model_scope_fields(
  scope : @publication.BoundModelInvocationScope,
) -> Map[String, Json] {
  let (run_id, run_definition_cid, unit_id) = @publication.model_invocation_scope_run(
    scope,
  )
  let boundary = @publication.model_invocation_scope_boundary(scope)
  let ids = @publication.model_invocation_scope_slots(scope)
  let slots : Array[Json] = []
  for ordinal in 0..<ids.length() {
    let (slot_cid, model_task_cid, fixed_request_cid) = @publication.model_invocation_scope_slot(
      scope, ordinal,
    ).unwrap()
    slots.push(
      Json::object({
        "ordinal": Json::number(ordinal.to_double()),
        "slotCid": Json::string(slot_cid),
        "modelTaskCid": Json::string(model_task_cid),
        "fixedRequestCid": Json::string(fixed_request_cid),
      }),
    )
  }
  {
    "runId": Json::string(run_id),
    "runDefinitionCid": Json::string(run_definition_cid),
    "unitId": Json::string(unit_id),
    "preparedInvocationCid": Json::string(
      @publication.model_invocation_scope_prepared_cid(scope),
    ),
    "scopeCid": Json::string(@publication.model_invocation_scope_cid(scope)),
    "inputArtifactCid": Json::string(
      @publication.model_invocation_scope_input_cid(scope),
    ),
    "providerBindingCid": Json::string(
      @publication.model_invocation_scope_provider_cid(scope),
    ),
    "taskIndex": Json::number(boundary.task_index.to_double()),
    "strategyRevision": Json::number(boundary.strategy_revision.to_double()),
    "slots": Json::array(slots),
  }
}
