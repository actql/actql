///|
/// The history selected by the caller's authorized read of one operation.
pub(all) enum ControlOperationHistory {
  ControlOperationUnobserved
  ControlOperationReceiptUnavailable
  ControlOperationReceiptRetained(RunEvidenceValue)
}

///|
/// Shared admission limits for local Debug operation references and evidence.
pub fn local_debug_control_evidence_limits() -> (Int32, Int32, Int32) {
  (4096, 64, 8)
}

///|
pub(all) enum ControlHistoryReadIssue[OriginalIssue] {
  ControlHistoryReadDenied
  InvalidControlHistoryLookup
  ControlHistoryReadLimit
  CorruptControlHistoryReceipt
  ControlHistoryOriginalIssue(OriginalIssue)
}

///|
/// Read and project one original operation under the caller's current authorization.
pub fn[OriginalIssue] read_control_operation_history(
  operation_wire : String,
  current : () -> Bool,
  select : (@json.CanonicalValue) -> Result[
    ControlOperationHistory,
    OriginalIssue,
  ],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, ControlHistoryReadIssue[OriginalIssue]] {
  guard current() else { return Err(ControlHistoryReadDenied) }
  let (bytes, nodes, depth) = local_debug_control_evidence_limits()
  guard parse_interactive_run_control_shape(
      "control_operation_ref", operation_wire, bytes, nodes, depth,
    )
    is Ok(reference) else {
    return Err(InvalidControlHistoryLookup)
  }
  let history = match select(reference) {
    Ok(history) => history
    Err(issue) => return Err(ControlHistoryOriginalIssue(issue))
  }
  project_control_operation_lookup(
    reference, history, max_wire_bytes, max_nodes, max_depth,
  ).map_err(issue => {
    match issue {
      ControlReadContract(Encoding) => ControlHistoryReadLimit
      ControlReadContract(InvalidField(_)) if history
        is ControlOperationReceiptRetained(_) => CorruptControlHistoryReceipt
      _ => InvalidControlHistoryLookup
    }
  })
}

///|
pub(all) enum LocalDebugResumeCompletion {
  ResumeAccepted(String, Double)
  ResumeAcceptanceUnknown
  ResumeExpired
  ResumeDenied
  InvalidResumeAcceptance
}

///|
pub(all) enum LocalDebugResumeReplyIssue {
  InvalidLocalDebugResumeReply
  LocalDebugResumeExpired
  LocalDebugResumeDenied
  LocalDebugResumeReplyLimit
}

///|
/// Finish command accounting after checking the owner's acknowledgment. An
/// unknown commit can be observed separately via history, never here.
pub fn[Reply] project_local_debug_resume_reply(
  command_cid : String,
  accepted_from_revision : Double,
  completion : LocalDebugResumeCompletion,
  finish_command : () -> Unit,
  read_accepted : () -> Reply?,
  unknown_reply : (String) -> Reply,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[Reply, LocalDebugResumeReplyIssue] {
  match completion {
    ResumeAccepted(cid, revision) => {
      guard cid == command_cid && revision == accepted_from_revision + 1.0 else {
        return Err(InvalidLocalDebugResumeReply)
      }
      finish_command()
      guard read_accepted() is Some(reply) else {
        return Err(InvalidLocalDebugResumeReply)
      }
      Ok(reply)
    }
    ResumeAcceptanceUnknown => {
      finish_command()
      try {
        let writer = @encode.writer(max_bytes, max_nodes, max_depth)
        @encode.begin_ordered_object(writer)
        emit_control_lookup_without_receipt(
          writer, "unknown", "control_acceptance_unknown", max_nodes, max_depth,
        )
        @encode.end_object(writer)
        Ok(unknown_reply(@encode.finish(writer)))
      } catch {
        _ => Err(LocalDebugResumeReplyLimit)
      }
    }
    ResumeExpired => Err(LocalDebugResumeExpired)
    ResumeDenied => Err(LocalDebugResumeDenied)
    InvalidResumeAcceptance => Err(InvalidLocalDebugResumeReply)
  }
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
      ControlOperationUnobserved =>
        emit_control_lookup_without_receipt(
          output, "unknown", "control_operation_unobserved", max_nodes, max_depth,
        )
      ControlOperationReceiptUnavailable =>
        emit_control_lookup_without_receipt(
          output, "history_unavailable", "control_receipt_not_retained", max_nodes,
          max_depth,
        )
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
        // admit_run_evidence_value and receipt sealing require outcome, observed_state and its updated_at.
        let outcome = evidence_string(receipt.value, "outcome").unwrap()
        let observed = @json.object_field(receipt.value, "observed_state").unwrap()
        if outcome == "accepted" &&
          @json.object_field(observed, "resume_origin") is Some(origin) &&
          evidence_string(origin, "kind") == Some("manual") &&
          evidence_string(origin, "command_cid") !=
          evidence_string(original, "command_cid") {
          return Err(ControlReadContract(InvalidField("resume_origin")))
        }
        // Root and observation objects, their seven keys, and four scalar values.
        let envelope_nodes = 13
        // The receipt is under the root. The reference is also under observation.
        let receipt_ancestors = 1
        let reference_ancestors = 2
        let remaining = control_lookup_remaining_nodes(
          receipt.value,
          max_nodes - envelope_nodes,
          max_depth - receipt_ancestors,
        )
        ignore(
          control_lookup_remaining_nodes(
            original,
            remaining,
            max_depth - reference_ancestors,
          ),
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
fn emit_control_lookup_without_receipt(
  output : @encode.Writer,
  state : String,
  reason : String,
  max_nodes : Int32,
  max_depth : Int32,
) -> Unit raise @encode.EncodeFailure {
  // The root object has two keys, each with a scalar one level below it.
  let reply_nodes = 5
  let reply_depth = 2
  if max_nodes < reply_nodes || max_depth < reply_depth {
    raise @encode.OutputLimit
  }
  @encode.ordered_key(output, "reason")
  @encode.string_value(output, reason)
  @encode.ordered_key(output, "state")
  @encode.string_value(output, state)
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
    @json.ReplayedArray(_) => raise @encode.InvalidStructure
    @json.Null | @json.Bool(_) | @json.Number(_) | @json.String(_) => ()
  }
  remaining
}
