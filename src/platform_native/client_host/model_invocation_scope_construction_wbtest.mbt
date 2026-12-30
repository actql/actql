///|
test "installed Model scope uses its measured checkpoint extent with 1000 ordered slots" {
  let count = 1000
  let id = "sha256:" + "0".repeat(64)
  let boundary : @publication.ModelInvocationBoundary = {
    unit_id: "fixture-unit",
    task_index: 0L,
    strategy_revision: 0L,
    inference_barrier_cid: id,
    account_id: "fixture-account",
    configuration_cid: id,
    entry_id: "infer",
    principal: "fixture-principal",
    connection: "models/mock",
    resource: id,
    context_cid: id,
    installation_revision_cid: id,
    configuration_contract_cid: id,
    provider_configuration_cid: id,
  }
  let slots = Array::makei(count, index => {
    // A deterministic, distinct fixture identity with the registered size.
    let digits = index.to_string()
    Json::string("sha256:" + "a".repeat(64 - digits.length()) + digits)
  })
  let body : Json = {
    "version": Json::string("actql-model-invocation-scope/0.1"),
    "run_definition_cid": Json::string(id),
    "task_index": Json::number(0),
    "strategy_revision": Json::number(0),
    "inference_barrier_cid": Json::string(id),
    "input_artifact_cid": Json::string(id),
    "model_call_slot_cids": Json::array(slots),
    "provider_binding_cid": Json::string(id),
    "authorization_context": {
      "account_id": Json::string(boundary.account_id),
      "configuration_cid": Json::string(id),
      "entry_id": Json::string(boundary.entry_id),
      "principal": Json::string(boundary.principal),
      "connection": Json::string(boundary.connection),
      "resource": Json::string(id),
      "operation": Json::string("infer"),
      "boundary": Json::string("activation"),
      "context_cid": Json::string(id),
    },
  }
  let limits = @checkpoint.installed_checkpoint_wire_limits()
  let measure = @encode.construction_measuring_writer(
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  )
  @encode.emit_json(body, measure)
  let geometry = @encode.finish_construction_measurement(measure)
  let (sealed_bytes, sealed_nodes) = native_model_invocation_scope_extent(
    geometry, limits,
  ).unwrap()
  for
    tight in [
      { ..limits, max_wire_bytes: sealed_bytes - 1, },
      { ..limits, max_nodes: sealed_nodes - 1, },
    ] {
    assert_true(
      native_model_invocation_scope_extent(geometry, tight)
      is Err(Model(@infer.Model(@model.Ledger(@resources.RetentionLimit)))),
    )
  }
  assert_true(
    native_model_invocation_scope_extent(geometry, {
      ..limits,
      max_wire_bytes: sealed_bytes,
      max_nodes: sealed_nodes,
    })
    is Ok(_),
  )
  let (retained, working) = native_model_invocation_scope_construction(
    geometry, sealed_bytes, count, boundary,
  ).unwrap()
  // Bounds measured on the official parent immediately before Scope issuance.
  assert_true(retained > 2L * sealed_bytes.to_int64() && retained <= 430217L)
  assert_true(working >= retained && working <= 124399701L)
  let scope = @publication.seal_run_evidence_value(
    "model_invocation_scope",
    body.stringify(),
    sealed_bytes,
    geometry.nodes + 1,
    geometry.depth,
  ).unwrap()
  assert_eq(
    @publication.run_evidence_value_wire_usage(scope),
    Some((sealed_bytes, geometry.nodes + 1, geometry.depth)),
  )
  let wire = @publication.run_evidence_value_json(scope)
  let cold = @checkpoint.admit_model_original_evidence(
    "model_invocation_scope", wire,
  )
  assert_eq(
    @publication.run_evidence_value_identity(cold),
    @publication.run_evidence_value_identity(scope),
  )
  let restored = @json.parse(wire)
  guard restored is Object(fields) &&
    fields.get("model_call_slot_cids") is Some(Array(cold_slots)) else {
    fail("The restored scope must preserve the original call order")
  }
  assert_eq(cold_slots, slots)
  assert_true(
    @publication.seal_run_evidence_value(
      "model_invocation_scope",
      body.stringify(),
      sealed_bytes - 1,
      geometry.nodes + 1,
      geometry.depth,
    )
    is Err(@publication.RunEvidenceEncoding),
  )
}

///|
test "pre-Entry scope capacity refusal reaches the original saved Model diagnostic" {
  let refusals : Array[(@resources.LedgerIssue, String)] = [
    (@resources.RetentionLimit, "model.retention_limit"),
    (@resources.ExecutionLimit, "model.execution_limit"),
  ]
  for (capacity, reason) in refusals {
    let compute = model_fixed_compute_issue(
      @infer.Model(@model.Ledger(capacity)),
    )
    let execution : @local.LocalValuesExecutionIssue = Driver(
      Execution(@strategy.Compute(compute)),
    )
    let direct = original_values_terminal_failure(Execution(execution))
    guard direct.diagnostic() is (Some(code), Some(message)) else {
      fail("The original Values stop must keep its capacity failure")
    }
    assert_eq(code, "ACTQL_E_EXECUTION_LIMIT")
    assert_true(message.contains(reason))
    let effect = file_effect_terminal_failure(
      NativeLocalDirectFileEffectIssue::Execution(execution),
    ).unwrap()
    let (effect_code, effect_message) = effect.diagnostic()
    assert_eq(effect_code, code)
    assert_true(effect_message.contains(reason))
  }
  assert_true(
    model_fixed_compute_issue(
      @infer.Model(@model.Ledger(@resources.ForeignOwner)),
    )
    is @connector.ComputeUnsupported,
  )
}
