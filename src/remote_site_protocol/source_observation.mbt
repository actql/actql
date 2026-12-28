///|
/// A bounded, dispatch-bound completed Source observation candidate. Its
/// Source identity, policy and capture interval must still be checked against
/// the original Run by the publication owner before issuing an Invocation.
/// Persistence or authenticated transport grants no acquisition authority.
struct RemoteSourceObservation {
  request_cid : String
  run_definition_cid : String
  task : Int32
  source : @publication.RunEvidenceValue
  input : @publication.RunEvidenceValue
  source_snapshot : String?
  started_at : String
  completed_at : String
  wire : String
}

///|
const REMOTE_SOURCE_INPUT_WIRE_BYTES : Int32 = 32768

///|
const REMOTE_SOURCE_INPUT_NODES : Int32 = 256

///|
const REMOTE_SOURCE_INPUT_DEPTH : Int32 = 16

///|
pub fn prepare_remote_source_observation(
  request : DispatchRequest,
  task : Int32,
  source : @publication.RunEvidenceValue,
  input : @publication.RunEvidenceValue,
  started_at : String,
  completed_at : String,
) -> Result[RemoteSourceObservation, DispatchIssue] {
  if task < 0 ||
    started_at.is_empty() ||
    completed_at.is_empty() ||
    @utf8.encode(started_at).length() > 32 ||
    @utf8.encode(completed_at).length() > 32 ||
    !@publication.completed_source_observation_within_limits(source) {
    return Err(InvalidDispatch)
  }
  let source_wire = @publication.run_evidence_value_json(source)
  let input_wire = @publication.run_evidence_value_json(input)
  let source_snapshot = try {
    let facts = evidence_decoded(
      @decode.open_object(
        evidence_root(
          source_wire,
          @publication.COMPLETED_SOURCE_EVIDENCE_MAX_BYTES,
          @publication.COMPLETED_SOURCE_EVIDENCE_MAX_BYTES,
          @publication.COMPLETED_SOURCE_EVIDENCE_MAX_DEPTH,
        ),
      ),
    )
    if @publication.admit_completed_source_observation_binding(
        source,
        input,
        evidence_text(facts, "source_ref"),
        evidence_text(facts, "source_contract_cid"),
        evidence_text(facts, "authority_scope_cid"),
        evidence_text(facts, "effective_data_policy_cid"),
        @publication.COMPLETED_SOURCE_EVIDENCE_MAX_BYTES,
        @publication.COMPLETED_SOURCE_EVIDENCE_MAX_NODES,
        @publication.COMPLETED_SOURCE_EVIDENCE_MAX_DEPTH,
        input_order_limits=(
          REMOTE_SOURCE_INPUT_WIRE_BYTES,
          REMOTE_SOURCE_INPUT_NODES,
          REMOTE_SOURCE_INPUT_DEPTH,
        ),
      )
      is Err(_) {
      raise EvidenceJsonStop
    }
    @decode.lookup(facts, "snapshot_ref").bind(snapshot => {
      @decode.text(snapshot).to_option()
    })
  } catch {
    EvidenceJsonStop => return Err(InvalidDispatch)
  }
  let writer = @encode.writer(131072, 32, 2) catch {
    _ => return Err(InvalidDispatch)
  }
  let wire = try {
    @encode.begin_object(writer)
    for
      (key, value) in [
        ("capture_completed_at", completed_at),
        ("capture_started_at", started_at),
        ("dispatch_request_cid", request.dispatch_request_cid),
        ("input_logical_wire", input_wire),
        ("run_definition_cid", request.run_definition_cid),
        ("source_evidence_wire", source_wire),
      ] {
      @encode.key(writer, key)
      @encode.string_value(writer, value)
    }
    @encode.key(writer, "task_ordinal")
    @encode.number_value(writer, task.to_double())
    @encode.key(writer, "version")
    @encode.string_value(writer, "actql-remote-source-observation/0.1")
    @encode.end_object(writer)
    @encode.finish(writer)
  } catch {
    _ => return Err(InvalidDispatch)
  }
  Ok({
    request_cid: request.dispatch_request_cid,
    run_definition_cid: request.run_definition_cid,
    task,
    source,
    input,
    source_snapshot,
    started_at,
    completed_at,
    wire,
  })
}

///|
pub fn admit_remote_source_observation_json(
  wire : String,
  request : DispatchRequest,
) -> Result[RemoteSourceObservation, DispatchIssue] {
  try {
    let object = evidence_object(evidence_root(wire, 131072, 32, 2), [
      "capture_completed_at", "capture_started_at", "dispatch_request_cid", "input_logical_wire",
      "run_definition_cid", "source_evidence_wire", "task_ordinal", "version",
    ])
    if evidence_text(object, "version") != "actql-remote-source-observation/0.1" ||
      evidence_text(object, "dispatch_request_cid") !=
      request.dispatch_request_cid ||
      evidence_text(object, "run_definition_cid") != request.run_definition_cid {
      raise EvidenceJsonStop
    }
    let admit = fn(
      kind : String,
      field : String,
      wire_bytes : Int32,
      nodes : Int32,
      depth : Int32,
    ) raise EvidenceJsonStop {
      match
        @publication.admit_run_evidence_value(
          kind,
          evidence_text(object, field),
          wire_bytes,
          nodes,
          depth,
        ) {
        Ok(value) => value
        Err(_) => raise EvidenceJsonStop
      }
    }
    guard @publication.admit_completed_source_observation(
        evidence_text(object, "source_evidence_wire"),
      )
      is Ok(source) else {
      raise EvidenceJsonStop
    }
    let value = match
      prepare_remote_source_observation(
        request,
        evidence_int(object, "task_ordinal"),
        source,
        admit(
          "source_input_logical",
          "input_logical_wire",
          REMOTE_SOURCE_INPUT_WIRE_BYTES,
          REMOTE_SOURCE_INPUT_NODES,
          REMOTE_SOURCE_INPUT_DEPTH,
        ),
        evidence_text(object, "capture_started_at"),
        evidence_text(object, "capture_completed_at"),
      ) {
      Ok(value) => value
      Err(_) => raise EvidenceJsonStop
    }
    if value.wire != wire {
      raise EvidenceJsonStop
    }
    Ok(value)
  } catch {
    EvidenceJsonStop => Err(InvalidDispatch)
  }
}

///|
pub fn remote_source_observation_matches_dispatch(
  value : RemoteSourceObservation,
  request : DispatchRequest,
) -> Bool {
  value.request_cid == request.dispatch_request_cid &&
  value.run_definition_cid == request.run_definition_cid
}

///|
pub fn remote_source_observation_json(
  value : RemoteSourceObservation,
) -> String {
  value.wire
}

///|
/// Match the physical Source receipt retained for the exact checked task.
pub fn remote_source_observation_matches_capture(
  value : RemoteSourceObservation,
  original_task : Int32,
  snapshot_ref : String,
) -> Bool {
  value.task == original_task && value.source_snapshot == Some(snapshot_ref)
}

///|
/// The exact original wires and interval, never replacement Run materials.
pub fn remote_source_observation_projection(
  value : RemoteSourceObservation,
) -> (Int32, String, String, String, String) {
  (
    value.task,
    @publication.run_evidence_value_json(value.source),
    @publication.run_evidence_value_json(value.input),
    value.started_at,
    value.completed_at,
  )
}
