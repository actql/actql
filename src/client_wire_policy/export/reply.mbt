///|
/// DTO guards admit individual protocol objects. These checks bind identities
/// across admitted objects without serializing the response a second time.
fn response_same(left : WireValue, right : WireValue, name : String) -> Bool {
  wire_equal(wire_field(left, name), wire_field(right, name))
}

///|
fn response_matches(
  left : WireValue,
  key : String,
  right : WireValue,
  other : String,
) -> Bool {
  wire_equal(wire_field(left, key), wire_field(right, other))
}

///|
fn response_unique(items : FixedArray[WireValue], key : String) -> Bool {
  let names = Array::makei(items.length(), i => {
    wire_string(wire_field(items[i], key))
  })
  names.sort()
  for i in 1..<names.length() {
    if names[i - 1] == names[i] {
      return false
    }
  }
  true
}

///|
#export_name("wireResultDescription")
pub fn wire_result_description(value : WireValue, expected : WireValue) -> Bool {
  let serialization = wire_field(value, "serialization")
  let format = wire_string(wire_field(expected, "format"))
  run_reference_facts(wire_field(value, "ref")) ==
  run_reference_facts(wire_field(expected, "ref")) &&
  response_same(value, expected, "resultName") &&
  response_same(serialization, expected, "format") &&
  wire_string(wire_field(serialization, "version")) ==
  "actql-" + format + "/0.1" &&
  response_unique(wire_array(wire_field(value, "columns")), "name")
}

///|
fn explanation_step_key_matches(original : WireValue, fact : WireValue) -> Bool {
  let key = wire_field(original, "key")
  let facts_key = wire_field(fact, "key")
  let occurrence = wire_field(key, "occurrence")
  let facts_occurrence = wire_field(facts_key, "occurrence")
  response_same(key, facts_key, "self_cid") &&
  response_same(key, facts_key, "compiled_plan_cid") &&
  response_same(key, facts_key, "stage_ordinal") &&
  response_same(occurrence, facts_occurrence, "kind") &&
  (if wire_string(wire_field(occurrence, "kind")) == "operation" {
    response_same(occurrence, facts_occurrence, "operation_ordinal")
  } else {
    response_same(occurrence, facts_occurrence, "input_port_ordinal")
  })
}

///|
fn explanation_step_ports_match(original : WireValue, fact : WireValue) -> Bool {
  let input_ids = wire_array(wire_field(fact, "input_ports"))
  let output_ids = wire_array(wire_field(fact, "output_ports"))
  let mut input = 0
  let mut output = 0
  for port in wire_array(wire_field(original, "ports")) {
    let id = wire_field(port, "port_id")
    if wire_string(wire_field(port, "role")) == "input" {
      if input >= input_ids.length() || !wire_equal(id, input_ids[input]) {
        return false
      }
      input += 1
    } else {
      if output >= output_ids.length() || !wire_equal(id, output_ids[output]) {
        return false
      }
      output += 1
    }
  }
  input == input_ids.length() && output == output_ids.length()
}

///|
fn explanation_steps_match(logical : WireValue, facts : WireValue) -> Bool {
  let original = wire_array(wire_field(logical, "steps"))
  let explained = wire_array(wire_field(facts, "steps"))
  if original.length() != explained.length() {
    return false
  }
  for i in 0..<original.length() {
    let step = original[i]
    let fact = explained[i]
    if !response_same(step, fact, "step_id") ||
      !response_same(step, fact, "operator") ||
      !explanation_step_key_matches(step, fact) ||
      !explanation_step_ports_match(step, fact) {
      return false
    }
  }
  true
}

///|
#export_name("wireExplanationPlanBinding")
pub fn wire_explanation_plan_binding(
  plan : WireValue,
  facts : WireValue,
) -> Bool {
  let effectful = wire_string(wire_field(plan, "version")) ==
    "actql-effectful-static-plan-view/0.1"
  let component = if effectful {
    wire_field(wire_field(plan, "computation"), "plan_view")
  } else {
    plan
  }
  let logical = wire_field(component, "logical_map")
  response_same(logical, component, "compiled_plan_cid") &&
  response_same(facts, logical, "program_definition_cid") &&
  response_same(facts, component, "compiled_plan_cid") &&
  response_matches(facts, "logical_map_cid", logical, "self_cid") &&
  explanation_steps_match(logical, facts) &&
  (
    !effectful ||
    (
      response_same(logical, plan, "program_definition_cid") &&
      response_same(facts, plan, "parameter_values_cid")
    )
  )
}

///|
#export_name("wireExplanationBinding")
pub fn wire_explanation_binding(view : WireValue) -> Bool {
  let facts = wire_field(view, "facts")
  let binding = wire_field(wire_field(view, "context"), "binding")
  let plan = wire_field(view, "plan")
  wire_explanation_plan_binding(plan, facts) &&
  response_same(binding, facts, "program_definition_cid") &&
  response_same(binding, facts, "compiled_plan_cid") &&
  response_same(binding, facts, "logical_map_cid") &&
  response_same(binding, facts, "parameter_values_cid") &&
  (
    wire_string(wire_field(plan, "version")) !=
    "actql-effectful-static-plan-view/0.1" ||
    response_same(binding, plan, "check_environment_cid")
  )
}

///|
#export_name("wireControlLookup")
pub fn wire_control_lookup(value : WireValue, expected : WireValue) -> Bool {
  if wire_string(wire_field(value, "state")) != "found" {
    return true
  }
  let receipt = wire_field(value, "receipt")
  let observation = wire_field(value, "observation")
  let origin = wire_field(
    wire_field(receipt, "observed_state"),
    "resume_origin",
  )
  same_control_operation_ref(wire_field(receipt, "operation_ref"), expected) &&
  same_control_operation_ref(wire_field(observation, "operation_ref"), expected) &&
  response_matches(observation, "original_receipt_cid", receipt, "self_cid") &&
  (
    wire_string(wire_field(receipt, "outcome")) != "accepted" ||
    wire_string(optional_wire_field(origin, "kind")) != "manual" ||
    response_same(origin, expected, "command_cid")
  )
}

///|
#export_name("wireCheckpointPage")
pub fn wire_checkpoint_page(
  value : WireValue,
  limit : Double,
  id : WireValue,
  summary : (WireValue) -> Bool,
) -> Bool {
  let limits = @policy.request_limits().checkpoints
  guard @policy.valid_wait_revision(limit) &&
    limit >= 1.0 &&
    limit <= limits.maxPageItems.to_double() &&
    request_object(value) &&
    wire_has(value, "items") else {
    return false
  }
  for key in wire_object_keys(value) {
    if key != "items" && key != "next" {
      return false
    }
  }
  let entries = wire_field(value, "items")
  guard wire_is_array(entries) else { return false }
  let items = wire_array(entries)
  guard items.length().to_double() <= limit else { return false }
  for item in items {
    guard summary(item) &&
      (wire_undefined(id) || wire_equal(wire_field(item, "checkpointId"), id)) else {
      return false
    }
  }
  let next = wire_field(value, "next")
  response_unique(items, "checkpointCid") &&
  (wire_undefined(id) || !wire_has(value, "next")) &&
  (
    wire_undefined(next) ||
    @policy.request_text(wire_string(next), maximum=limits.maxCursorLength)
  )
}

///|
#export_name("wireResolveResults")
pub fn wire_resolve_results(
  value : WireValue,
  items : WireValue,
  check : (WireValue) -> Bool,
) -> Bool {
  guard wire_is_array(items) &&
    request_object(value) &&
    owner_wire_fields(value, ["results"]) &&
    wire_is_array(wire_field(value, "results")) else {
    return false
  }
  let actual = wire_array(wire_field(value, "results"))
  let requested = wire_array(items)
  guard actual.length() == requested.length() else { return false }
  for i in 0..<actual.length() {
    let result = actual[i]
    guard check(result) &&
      request_object(requested[i]) &&
      response_same(result, requested[i], "checkpointCid") else {
      return false
    }
    match wire_string(wire_field(result, "status")) {
      "committed" | "duplicate" => {
        guard !wire_undefined(wire_field(result, "decision")) &&
          !wire_undefined(wire_field(result, "resolutionCid")) else {
          return false
        }
      }
      _ => if wire_undefined(wire_field(result, "reason")) { return false }
    }
  }
  true
}

///|
#export_name("wireDeliveryLookup")
pub fn wire_delivery_lookup(
  value : WireValue,
  expected : WireValue,
  attempt_shape : (WireValue) -> Bool,
  record_shape : (WireValue) -> Bool,
  receipt_shape : (WireValue) -> Bool,
) -> Bool {
  guard request_object(expected) &&
    owner_wire_fields(expected, ["attemptId", "runDefinitionCid", "resultName"]) &&
    @policy.request_text(wire_string(wire_field(expected, "attemptId"))) &&
    @policy.wire_cid(wire_string(wire_field(expected, "runDefinitionCid"))) &&
    @policy.request_text(wire_string(wire_field(expected, "resultName"))) &&
    request_object(value) else {
    return false
  }
  if wire_string(wire_field(value, "kind")) == "not_found" {
    return owner_wire_fields(value, ["kind"])
  }
  guard owner_wire_fields(value, [
      "kind", "attempt", "record", "hostReleaseReceipt",
    ]) &&
    wire_string(wire_field(value, "kind")) == "found" else {
    return false
  }
  let attempt = wire_field(value, "attempt")
  let record = wire_field(value, "record")
  let receipt = wire_field(value, "hostReleaseReceipt")
  guard attempt_shape(attempt) &&
    response_matches(attempt, "attempt_id", expected, "attemptId") &&
    response_matches(
      attempt, "run_definition_cid", expected, "runDefinitionCid",
    ) &&
    response_matches(attempt, "result_name", expected, "resultName") else {
    return false
  }
  if wire_null(record) {
    return wire_null(receipt)
  }
  guard record_shape(record) &&
    response_same(record, attempt, "delivery_attempt_cid") &&
    (wire_number(wire_field(record, "sequence")) > 0.0) ==
    wire_has(record, "prior_record_cid") else {
    return false
  }
  if wire_string(wire_field(record, "state")) != "succeeded" {
    return !wire_has(record, "result_delivery_receipt_cid") &&
      wire_null(receipt)
  }
  guard receipt_shape(receipt) &&
    response_same(record, receipt, "result_delivery_receipt_cid") &&
    response_matches(
      record, "confirmed_byte_count", receipt, "delivered_byte_count",
    ) &&
    response_same(record, receipt, "delivered_sha256") else {
    return false
  }
  for
    key in [
      "run_definition_cid", "result_manifest_cid", "result_name", "result_artifact_cid",
      "serialization_contract_cid",
    ] {
    if !response_same(attempt, receipt, key) {
      return false
    }
  }
  true
}

///|
#export_name("wireRequestCancellation")
pub fn wire_request_cancellation(
  value : WireValue,
  expected : WireValue,
) -> Bool {
  @policy.request_text(wire_string(expected)) &&
  wire_equal(wire_field(value, "requestId"), expected) &&
  wire_undefined(wire_field(value, "ref")) ==
  wire_undefined(wire_field(value, "revision"))
}
