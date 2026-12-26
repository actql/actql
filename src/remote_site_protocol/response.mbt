///|
#derive(Eq, Debug)
pub(all) enum RemoteDispatchResponseKind {
  DispatchReply
  StatusReply
}

///|
/// A transport response is an authenticated observation candidate. It does
/// not become Coordinator state until the common transition is made durable.
struct RemoteDispatchResponse {
  kind : RemoteDispatchResponseKind
  dispatch_request_cid : String
  revision : Int32
  execution : Int32
  evidence_state : Int32
  cleanup : Int32
  material_available : Bool
  quarantined_capacity : Bool
  evidence : RemoteExecutionEvidence?
  subject : RemoteManagedOutputSubject?
  measurement : RemoteManagedOutputMeasurement?
  source_observation : RemoteSourceObservation?
}

///|
fn emit_response_state(
  writer : @encode.Writer,
  record : DispatchRecord,
) -> Unit raise {
  @encode.begin_array(writer)
  for value in dispatch_record_state_codes(record) {
    @encode.number_value(writer, value.to_double())
  }
  @encode.end_array(writer)
}

///|
/// Emit the bounded transport acknowledgement for an exact Site record.
pub fn remote_dispatch_reply_json(
  record : DispatchRecord,
) -> Result[String, DispatchIssue] {
  let writer = @encode.writer(4096, 16, 2) catch {
    _ => return Err(InvalidDispatch)
  }
  try {
    @encode.begin_object(writer)
    @encode.key(writer, "dispatch_request_cid")
    @encode.string_value(writer, record.request.dispatch_request_cid)
    @encode.key(writer, "revision")
    @encode.number_value(writer, record.revision.to_double())
    @encode.key(writer, "state")
    emit_response_state(writer, record)
    @encode.key(writer, "version")
    @encode.string_value(writer, "actql-remote-dispatch-response/0.1")
    @encode.end_object(writer)
  } catch {
    _ => return Err(InvalidDispatch)
  }
  Ok(@encode.finish(writer) catch { _ => return Err(InvalidDispatch) })
}

///|
fn emit_response_wire_record(
  writer : @encode.Writer,
  cid : String,
  wire : String,
) -> Unit raise {
  @encode.begin_object(writer)
  @encode.key(writer, "cid")
  @encode.string_value(writer, cid)
  @encode.key(writer, "wire")
  @encode.string_value(writer, wire)
  @encode.end_object(writer)
}

///|
/// Project a typed status from the original Site record. Local delivery keeps
/// the same evidence and state admission as wire delivery.
pub fn prepare_remote_dispatch_status(
  record : DispatchRecord,
  evidence : RemoteExecutionEvidence?,
  subject : RemoteManagedOutputSubject?,
  measurement : RemoteManagedOutputMeasurement?,
  source_observation~ : RemoteSourceObservation? = None,
) -> Result[RemoteDispatchResponse, DispatchIssue] {
  let complete = match (evidence, subject, measurement) {
    (Some(execution), Some(output), Some(measured)) => {
      if !remote_managed_output_subject_matches_evidence(
          output,
          execution,
          record.request,
        ) ||
        !remote_managed_output_subject_matches_measurement(output, measured) {
        return Err(InvalidDispatch)
      }
      true
    }
    (None, None, None) => false
    _ => return Err(InvalidDispatch)
  }
  if (record.evidence is EvidenceDurable(_, _, _)) != complete {
    return Err(InvalidDispatch)
  }
  if source_observation is Some(source) &&
    (
      !complete ||
      !remote_source_observation_matches_dispatch(source, record.request)
    ) {
    return Err(InvalidDispatch)
  }
  Ok({
    kind: StatusReply,
    dispatch_request_cid: record.request.dispatch_request_cid,
    revision: record.revision,
    execution: execution_state_code(record.execution),
    evidence_state: evidence_state_code(record.evidence),
    cleanup: cleanup_state_code(record.cleanup),
    material_available: record.material_available,
    quarantined_capacity: record.quarantined_capacity,
    evidence,
    subject,
    measurement,
    source_observation,
  })
}

///|
/// Emit a complete status observation. Durable evidence must be transported
/// as one exact typed tuple; CID-only or partial evidence is never emitted.
pub fn remote_dispatch_status_json(
  record : DispatchRecord,
  evidence : RemoteExecutionEvidence?,
  subject : RemoteManagedOutputSubject?,
  measurement : RemoteManagedOutputMeasurement?,
  source_observation~ : RemoteSourceObservation? = None,
) -> Result[String, DispatchIssue] {
  let status = match
    prepare_remote_dispatch_status(
      record,
      evidence,
      subject,
      measurement,
      source_observation~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let evidence_values = match
    (status.evidence, status.subject, status.measurement) {
    (Some(execution), Some(output), Some(measured)) => {
      let execution_wire = match remote_execution_evidence_json(execution) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let subject_wire = match remote_managed_output_subject_json(output) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let measurement_wire = match
        remote_managed_output_measurement_json(measured) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      Some(
        (
          execution, execution_wire, output, subject_wire, measured, measurement_wire,
        ),
      )
    }
    (None, None, None) => None
    _ => return Err(InvalidDispatch)
  }
  let writer = @encode.writer(524288, 64, 3) catch {
    _ => return Err(InvalidDispatch)
  }
  try {
    @encode.begin_object(writer)
    @encode.key(writer, "dispatch_request_cid")
    @encode.string_value(writer, record.request.dispatch_request_cid)
    @encode.key(writer, "evidence")
    match evidence_values {
      Some(values) =>
        emit_response_wire_record(
          writer,
          remote_execution_evidence_cid(values.0),
          values.1,
        )
      None => @encode.null_value(writer)
    }
    @encode.key(writer, "measurement")
    match evidence_values {
      Some(values) =>
        emit_response_wire_record(
          writer,
          remote_managed_output_measurement_cid(values.4),
          values.5,
        )
      None => @encode.null_value(writer)
    }
    @encode.key(writer, "revision")
    @encode.number_value(writer, record.revision.to_double())
    @encode.key(writer, "state")
    emit_response_state(writer, record)
    match source_observation {
      Some(value) => {
        @encode.key(writer, "source_observation")
        @encode.string_value(writer, remote_source_observation_json(value))
      }
      None => ()
    }
    @encode.key(writer, "subject")
    match evidence_values {
      Some(values) =>
        emit_response_wire_record(
          writer,
          remote_managed_output_subject_cid(values.2),
          values.3,
        )
      None => @encode.null_value(writer)
    }
    @encode.key(writer, "version")
    @encode.string_value(writer, "actql-remote-dispatch-status/0.1")
    @encode.end_object(writer)
  } catch {
    _ => return Err(InvalidDispatch)
  }
  Ok(@encode.finish(writer) catch { _ => return Err(InvalidDispatch) })
}

///|
priv suberror ResponseJsonStop {
  ResponseJsonStop
}

///|
fn[T] response_decoded(
  value : Result[T, @decode.Issue],
) -> T raise ResponseJsonStop {
  match value {
    Ok(result) => result
    Err(_) => raise ResponseJsonStop
  }
}

///|
fn response_root(bytes : Bytes) -> @decode.Cursor raise ResponseJsonStop {
  if bytes.length() > 524288 {
    raise ResponseJsonStop
  }
  let node = match
    @source.parse_json_bytes(bytes, {
      max_input_bytes: 524288,
      max_nodes: 64,
      max_depth: 3,
    }) {
    Ok(value) => value
    Err(_) => raise ResponseJsonStop
  }
  response_decoded(
    @decode.admit(node, {
      max_nodes: 64,
      max_depth: 3,
      max_string_bytes: 262144,
      max_total_string_bytes: 524288,
    }),
  )
}

///|
fn response_text(
  object : @decode.ObjectView,
  name : String,
) -> String raise ResponseJsonStop {
  response_decoded(
    @decode.text(response_decoded(@decode.required(object, name))),
  )
}

///|
fn response_int_cursor(cursor : @decode.Cursor) -> Int32 raise ResponseJsonStop {
  let value = response_decoded(@decode.safe_integer(cursor))
  if value < 0L || value > 2147483647L {
    raise ResponseJsonStop
  }
  value.to_int()
}

///|
fn response_int(
  object : @decode.ObjectView,
  name : String,
) -> Int32 raise ResponseJsonStop {
  response_int_cursor(response_decoded(@decode.required(object, name)))
}

///|
fn response_state(
  object : @decode.ObjectView,
) -> (Int32, Int32, Int32, Bool, Bool) raise ResponseJsonStop {
  let cursor = response_decoded(@decode.required(object, "state"))
  let elements = response_decoded(@decode.elements(cursor))
  if elements.length() != 5 {
    raise ResponseJsonStop
  }
  let execution = response_int_cursor(elements[0])
  let evidence = response_int_cursor(elements[1])
  let cleanup = response_int_cursor(elements[2])
  let material = response_int_cursor(elements[3])
  let quarantined = response_int_cursor(elements[4])
  if (material != 0 && material != 1) ||
    (quarantined != 0 && quarantined != 1) ||
    !valid_site_observation(
      execution,
      evidence,
      cleanup,
      material == 1,
      quarantined == 1,
    ) {
    raise ResponseJsonStop
  }
  (execution, evidence, cleanup, material == 1, quarantined == 1)
}

///|
fn response_wire_record(
  cursor : @decode.Cursor,
) -> (String, String) raise ResponseJsonStop {
  let object = response_decoded(@decode.closed_object(cursor, ["cid", "wire"]))
  (response_text(object, "cid"), response_text(object, "wire"))
}

///|
fn response_evidence(
  object : @decode.ObjectView,
  request : DispatchRequest,
) -> (
  RemoteExecutionEvidence?,
  RemoteManagedOutputSubject?,
  RemoteManagedOutputMeasurement?,
) raise ResponseJsonStop {
  let evidence_cursor = match @decode.lookup(object, "evidence") {
    Some(value) => value
    None => raise ResponseJsonStop
  }
  let subject_cursor = match @decode.lookup(object, "subject") {
    Some(value) => value
    None => raise ResponseJsonStop
  }
  let measurement_cursor = match @decode.lookup(object, "measurement") {
    Some(value) => value
    None => raise ResponseJsonStop
  }
  if @decode.is_null(evidence_cursor) &&
    @decode.is_null(subject_cursor) &&
    @decode.is_null(measurement_cursor) {
    return (None, None, None)
  }
  if @decode.is_null(evidence_cursor) ||
    @decode.is_null(subject_cursor) ||
    @decode.is_null(measurement_cursor) {
    raise ResponseJsonStop
  }
  let evidence_wire = response_wire_record(evidence_cursor)
  let subject_wire = response_wire_record(subject_cursor)
  let measurement_wire = response_wire_record(measurement_cursor)
  let evidence = match
    admit_remote_execution_evidence_json(
      evidence_wire.1,
      evidence_wire.0,
      request,
    ) {
    Ok(value) => value
    Err(_) => raise ResponseJsonStop
  }
  let subject = match
    admit_remote_managed_output_subject_json(
      subject_wire.1,
      subject_wire.0,
      request,
    ) {
    Ok(value) => value
    Err(_) => raise ResponseJsonStop
  }
  let measurement = match
    admit_remote_managed_output_measurement_json(
      measurement_wire.1,
      measurement_wire.0,
    ) {
    Ok(value) => value
    Err(_) => raise ResponseJsonStop
  }
  if !remote_managed_output_subject_matches_evidence(subject, evidence, request) ||
    !remote_managed_output_subject_matches_measurement(subject, measurement) {
    raise ResponseJsonStop
  }
  (Some(evidence), Some(subject), Some(measurement))
}

///|
priv enum DispatchReplyEnvelope {
  Report(String, RemoteDispatchResponseKind, @decode.ObjectView)
  Absent(String)
}

///|
/// Decode the closed outer object once. An Absent reply has exactly two
/// text fields, so its shape already implies the poll node and depth bounds.
fn dispatch_reply_envelope(
  body : String,
  not_seen_only~ : Bool = false,
) -> Result[DispatchReplyEnvelope, DispatchIssue] {
  try {
    let (root, within_poll) = if not_seen_only {
      (
        evidence_root(body, not_seen_max_bytes, 8, 1) catch {
          EvidenceJsonStop => raise ResponseJsonStop
        },
        true,
      )
    } else {
      let bytes = @utf8.encode(body)
      (response_root(bytes), bytes.length() <= not_seen_max_bytes)
    }
    let common = ["dispatch_request_cid", "revision", "state", "version"]
    let object = response_decoded(
      @decode.closed_object(
        root,
        common + ["evidence", "measurement", "source_observation", "subject"],
      ),
    )
    let cid = response_text(object, "dispatch_request_cid")
    match response_text(object, "version") {
      "actql-remote-dispatch-response/0.1" =>
        if @decode.object_has_only_fields(object, common) {
          Ok(Report(cid, DispatchReply, object))
        } else {
          Err(InvalidDispatch)
        }
      "actql-remote-dispatch-status/0.1" => Ok(Report(cid, StatusReply, object))
      "actql-remote-dispatch-not-seen/0.1" =>
        if within_poll &&
          @decode.object_has_only_fields(object, [
            "dispatch_request_cid", "version",
          ]) {
          Ok(Absent(cid))
        } else {
          Err(InvalidDispatch)
        }
      _ => Err(InvalidDispatch)
    }
  } catch {
    ResponseJsonStop => Err(InvalidDispatch)
  }
}

///|
fn admit_dispatch_report(
  object : @decode.ObjectView,
  request : DispatchRequest,
  expected : RemoteDispatchResponseKind,
) -> Result[RemoteDispatchResponse, DispatchIssue] {
  try {
    let (execution, evidence_state, cleanup, material, quarantined) = response_state(
      object,
    )
    let (evidence, subject, measurement) = match expected {
      DispatchReply => (None, None, None)
      StatusReply => response_evidence(object, request)
    }
    let source_observation = match
      @decode.lookup(object, "source_observation") {
      None => None
      Some(cursor) => {
        if expected != StatusReply ||
          evidence is None ||
          subject is None ||
          measurement is None {
          raise ResponseJsonStop
        }
        let wire = response_decoded(@decode.text(cursor))
        match admit_remote_source_observation_json(wire, request) {
          Ok(value) => Some(value)
          Err(_) => raise ResponseJsonStop
        }
      }
    }
    Ok({
      kind: expected,
      dispatch_request_cid: request.dispatch_request_cid,
      revision: response_int(object, "revision"),
      execution,
      evidence_state,
      cleanup,
      material_available: material,
      quarantined_capacity: quarantined,
      evidence,
      subject,
      measurement,
      source_observation,
    })
  } catch {
    ResponseJsonStop => Err(InvalidDispatch)
  }
}

///|
/// Re-admit an exact remote response. TLS authentication protects the live
/// channel but does not replace this dispatch, state, or evidence admission.
pub fn admit_remote_dispatch_response_json(
  body : String,
  request : DispatchRequest,
  expected : RemoteDispatchResponseKind,
) -> Result[RemoteDispatchResponse, DispatchIssue] {
  guard dispatch_reply_envelope(body) is Ok(Report(cid, kind, object)) &&
    cid == request.dispatch_request_cid &&
    kind == expected else {
    return Err(InvalidDispatch)
  }
  admit_dispatch_report(object, request, expected)
}

///|
/// Convert an admitted transport observation into the existing Coordinator
/// transition. Durability is still required before this transition commits.
pub fn prepare_coordinator_response_observation(
  record : CoordinatorDispatchIntentRecord,
  response : RemoteDispatchResponse,
) -> Result[CoordinatorDispatchTransition, DispatchIssue] {
  if record.request.dispatch_request_cid != response.dispatch_request_cid {
    return Err(DispatchIdentityMismatch)
  }
  prepare_coordinator_observation(
    record,
    response.revision,
    response.execution,
    response.evidence_state,
    response.cleanup,
    response.material_available,
    response.quarantined_capacity,
    response.evidence,
    response.subject,
    response.measurement,
  )
}

///|
fn initial_dispatch_state(
  execution : Int32,
  evidence : Int32,
  cleanup : Int32,
  material_available : Bool,
  quarantined_capacity : Bool,
) -> Bool {
  execution == execution_state_code(Accepted) &&
  evidence == evidence_state_code(NoEvidence) &&
  cleanup == cleanup_state_code(CleanupActive) &&
  !material_available &&
  !quarantined_capacity
}

///|
/// Only an initial Dispatch reply leaves the send waiting for progress.
/// A status observation of that same state answers its own waiter.
pub fn remote_dispatch_response_is_acceptance(
  response : RemoteDispatchResponse,
) -> Bool {
  response.kind is DispatchReply &&
  initial_dispatch_state(
    response.execution,
    response.evidence_state,
    response.cleanup,
    response.material_available,
    response.quarantined_capacity,
  )
}

///|
pub fn remote_dispatch_response_kind(
  response : RemoteDispatchResponse,
) -> RemoteDispatchResponseKind {
  response.kind
}

///|
pub fn remote_dispatch_response_revision(
  response : RemoteDispatchResponse,
) -> Int32 {
  response.revision
}

///|
pub fn remote_dispatch_response_projection(
  response : RemoteDispatchResponse,
) -> Array[Int32] {
  [
    response.revision,
    response.execution,
    response.evidence_state,
    response.cleanup,
    if response.material_available {
      1
    } else {
      0
    },
    if response.quarantined_capacity {
      1
    } else {
      0
    },
  ]
}

///|
pub fn remote_dispatch_response_evidence(
  response : RemoteDispatchResponse,
) -> RemoteExecutionEvidence? {
  response.evidence
}

///|
pub fn remote_dispatch_response_subject(
  response : RemoteDispatchResponse,
) -> RemoteManagedOutputSubject? {
  response.subject
}

///|
pub fn remote_dispatch_response_measurement(
  response : RemoteDispatchResponse,
) -> RemoteManagedOutputMeasurement? {
  response.measurement
}

///|
pub fn remote_dispatch_response_source_observation(
  response : RemoteDispatchResponse,
) -> RemoteSourceObservation? {
  response.source_observation
}
