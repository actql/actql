///|
/// The history selected by the caller's authorized read of one operation.
pub(all) enum ControlOperationHistory {
  ControlOperationUnobserved
  ControlOperationReceiptUnavailable
  ControlOperationReceiptRetained(RunEvidenceValue)
}

///|
/// Project the selected history for an admitted control_operation_ref. The
/// observation comes from the original receipt, independently of live state.
pub fn project_control_operation_lookup(
  operation_ref : @json.CanonicalValue,
  history : ControlOperationHistory,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, RunControlReadIssue] {
  guard max_bytes > 0 && max_nodes > 0 && max_depth > 0 else {
    return Err(ControlReadContract(InvalidLimits))
  }
  try {
    let output = @encode.writer(max_bytes, max_nodes, max_depth)
    @encode.begin_ordered_object(output)
    match history {
      ControlOperationUnobserved | ControlOperationReceiptUnavailable => {
        // The API counts the root, two keys and their two scalar values.
        if max_nodes < 5 || max_depth < 2 {
          raise @encode.OutputLimit
        }
        let (state, reason) = if history is ControlOperationUnobserved {
          ("unknown", "control_operation_unobserved")
        } else {
          ("history_unavailable", "control_receipt_not_retained")
        }
        @encode.ordered_key(output, "reason")
        @encode.string_value(output, reason)
        @encode.ordered_key(output, "state")
        @encode.string_value(output, state)
      }
      ControlOperationReceiptRetained(receipt) => {
        let mismatch = ControlReadContract(InvalidField("operation_ref"))
        guard receipt.name == "control_operation_receipt" &&
          @json.object_field(receipt.value, "operation_ref") is Some(original) &&
          @json.object_field(original, "run_ref") is Some(original_run) &&
          @json.object_field(operation_ref, "run_ref") is Some(expected_run) &&
          interactive_integer(original, "accepted_from_revision") ==
          interactive_integer(operation_ref, "accepted_from_revision") else {
          return Err(mismatch)
        }
        for field in ["namespaceId", "authorityScopeCid", "runDefinitionCid"] {
          if evidence_string(original_run, field) !=
            evidence_string(expected_run, field) {
            return Err(mismatch)
          }
        }
        for field in ["operation_id", "command_cid"] {
          if evidence_string(original, field) !=
            evidence_string(operation_ref, field) {
            return Err(mismatch)
          }
        }
        let outcome = evidence_string(receipt.value, "outcome").unwrap()
        let observed = @json.object_field(receipt.value, "observed_state").unwrap()
        if outcome == "accepted" &&
          @json.object_field(observed, "resume_origin") is Some(origin) &&
          evidence_string(origin, "kind") == Some("manual") &&
          evidence_string(origin, "command_cid") !=
          evidence_string(original, "command_cid") {
          return Err(ControlReadContract(InvalidField("resume_origin")))
        }
        // Count the public envelope and observation, including their keys.
        // The two embedded trees start at receipt depth 2 and ref depth 3.
        let remaining = control_lookup_remaining_nodes(
          receipt.value,
          max_nodes - 13,
          max_depth - 1,
        )
        ignore(
          control_lookup_remaining_nodes(original, remaining, max_depth - 2),
        )
        @encode.ordered_key(output, "observation")
        @encode.begin_ordered_object(output)
        @encode.ordered_key(output, "observed_at")
        @json.emit_value(
          @json.object_field(observed, "updated_at").unwrap(),
          output,
        )
        @encode.ordered_key(output, "operation_ref")
        @json.emit_value(original, output)
        @encode.ordered_key(output, "original_receipt_cid")
        @encode.string_value(output, receipt.identity)
        @encode.ordered_key(output, "outcome")
        @encode.string_value(output, outcome)
        @encode.end_object(output)
        @encode.ordered_key(output, "receipt")
        @json.emit_value(receipt.value, output)
        @encode.ordered_key(output, "state")
        @encode.string_value(output, "found")
      }
    }
    @encode.end_object(output)
    Ok(@encode.finish(output))
  } catch {
    _ => Err(ControlReadContract(Encoding))
  }
}

///|
/// Client description bounds count object keys and scalar depth as well as
/// containers. The bounded JSON writer separately owns the emitted UTF-8 bytes.
fn control_lookup_remaining_nodes(
  value : @json.CanonicalValue,
  max_nodes : Int32,
  max_depth : Int32,
) -> Int32 raise @encode.EncodeFailure {
  if max_nodes < 1 || max_depth < 1 {
    raise @encode.OutputLimit
  }
  let mut remaining = max_nodes - 1
  match value {
    @json.Object(fields) => {
      let length = @json.array_count(fields)
      if length > remaining {
        raise @encode.OutputLimit
      }
      remaining -= length
      for index in 0..<length {
        let (_, child_value) = @json.array_at(fields, index).unwrap()
        remaining = control_lookup_remaining_nodes(
          child_value,
          remaining,
          max_depth - 1,
        )
      }
    }
    @json.Array(items) =>
      for index in 0..<@json.array_count(items) {
        remaining = control_lookup_remaining_nodes(
          @json.array_at(items, index).unwrap(),
          remaining,
          max_depth - 1,
        )
      }
    @json.Null | @json.Bool(_) | @json.Number(_) | @json.String(_) => ()
  }
  remaining
}
