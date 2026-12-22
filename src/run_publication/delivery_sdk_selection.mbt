///|
/// Original operator selection for the installed Python row sink. This is
/// metadata only, never current authorization, a grant or a delivery attempt.
#derive(Eq, Debug)
struct LocalSDKResultReadSelection {
  wire : String
  cid : String
  data_policy_cid : String
  accepted_run_policy : Bool
  scope : LocalSDKResultReadScope
  principal : String
  connection : String
  max_bytes : Int64
}

///|
/// The ordinary Local Result Store budget also bounds a selected full stream.
pub const LOCAL_SDK_RESULT_STREAM_BYTES : Int64 = 536870912L

///|
// The read subject and the source of its data policy are independent.
#derive(Eq, Debug)
pub(all) enum LocalSDKResultReadScope {
  RequestedOriginal
  RequestedNamedOriginal
  WorkerAnswer
}

///|
pub(all) enum LocalSDKResultReadCapacity {
  BoundedRead
  FullStream
}

///|
#derive(Eq, Debug)
pub(all) enum LocalSDKReadSelectionIssue {
  InvalidBinding
  ForeignOriginal
  Encoding
}

///|
fn local_sdk_result_read_wire(
  run_policy_profile_cid : String,
  data_policy_cid : String,
  scope : LocalSDKResultReadScope,
  principal : String,
  connection : String,
  accepted_run_policy : Bool,
  max_bytes : Int64,
) -> Result[String, LocalSDKReadSelectionIssue] {
  let wire = try {
    let writer = @encode.writer(8192, 32, 4)
    @encode.begin_object(writer)
    if accepted_run_policy {
      @encode.key(writer, "accepted_run_policy")
      @encode.bool_value(writer, true)
    }
    @encode.key(writer, "connection")
    @encode.string_value(writer, connection)
    if !accepted_run_policy {
      @encode.key(writer, "data_policy_cids")
      @encode.begin_array(writer)
      @encode.string_value(writer, data_policy_cid)
      @encode.end_array(writer)
    }
    @encode.key(writer, "formats")
    @encode.begin_array(writer)
    @encode.string_value(writer, "jsonl")
    @encode.end_array(writer)
    @encode.key(writer, "max_bytes")
    @encode.number_value(writer, max_bytes.to_double())
    @encode.key(writer, "max_uses")
    @encode.number_value(writer, 1.0)
    @encode.key(writer, "principal")
    @encode.string_value(writer, principal)
    @encode.key(writer, "purpose")
    @encode.string_value(writer, "python-local-read")
    @encode.key(writer, "result_selection")
    @encode.begin_object(writer)
    @encode.key(writer, "authority")
    match scope {
      RequestedOriginal => {
        @encode.string_value(writer, "original_result_read")
        @encode.key(writer, "kind")
        @encode.string_value(writer, "requested_original_result")
      }
      RequestedNamedOriginal => {
        @encode.string_value(writer, "named_result_read")
        @encode.key(writer, "kind")
        @encode.string_value(writer, "requested_original_result")
      }
      WorkerAnswer => {
        @encode.string_value(writer, "named_result_read")
        @encode.key(writer, "kind")
        @encode.string_value(writer, "finite_result_names")
        @encode.key(writer, "names")
        @encode.begin_array(writer)
        @encode.string_value(writer, "answer")
        @encode.end_array(writer)
      }
    }
    @encode.end_object(writer)
    @encode.key(writer, "run_policy_profile_cid")
    @encode.string_value(writer, run_policy_profile_cid)
    @encode.key(writer, "sink")
    @encode.string_value(writer, "sdk-rows")
    @encode.key(writer, "version")
    @encode.string_value(writer, "actql-local-sdk-result-read-selection/0.1")
    @encode.end_object(writer)
    @encode.finish(writer)
  } catch {
    _ => return Err(Encoding)
  }
  Ok(wire)
}

///|
fn seal_local_sdk_result_read_selection(
  wire : String,
  data_policy_cid : String,
  scope : LocalSDKResultReadScope,
  principal : String,
  connection : String,
  accepted_run_policy : Bool,
  max_bytes : Int64,
) -> LocalSDKResultReadSelection {
  {
    wire,
    cid: "sha256:" + @sha.hex(@utf8.encode(wire)),
    data_policy_cid,
    accepted_run_policy,
    scope,
    principal,
    connection,
    max_bytes,
  }
}

///|
/// Select the existing jsonl SDK sink. The selected scope is metadata, and
/// carries neither the current Account nor a Run or Result grant.
pub fn issue_local_sdk_result_read_selection(
  run_policy_profile_cid : String,
  data_policy_cid : String,
  scope~ : LocalSDKResultReadScope = RequestedOriginal,
  principal~ : String = "local-cli",
  connection~ : String = "local",
  accepted_run_policy~ : Bool = false,
  capacity~ : LocalSDKResultReadCapacity = BoundedRead,
) -> Result[LocalSDKResultReadSelection, LocalSDKReadSelectionIssue] {
  if !valid_contract_cid(run_policy_profile_cid) ||
    !valid_contract_cid(data_policy_cid) ||
    (
      scope is WorkerAnswer &&
      (
        principal != "local-cli" ||
        connection != "local" ||
        accepted_run_policy ||
        capacity is FullStream
      )
    ) ||
    !local_sdk_read_subject_fits(principal) ||
    !local_sdk_read_subject_fits(connection) {
    return Err(InvalidBinding)
  }
  let max_bytes = match capacity {
    BoundedRead => 65536L
    FullStream => LOCAL_SDK_RESULT_STREAM_BYTES
  }
  local_sdk_result_read_wire(
    run_policy_profile_cid, data_policy_cid, scope, principal, connection, accepted_run_policy,
    max_bytes,
  ).map(wire => {
    seal_local_sdk_result_read_selection(
      wire, data_policy_cid, scope, principal, connection, accepted_run_policy, max_bytes,
    )
  })
}

///|
fn local_sdk_read_subject_fits(subject : String) -> Bool {
  @scalar.admit_utf8_length(subject, 256) is Ok(count) && count > 0
}

///|
/// Project the connection candidate from a bounded retained named read.
/// The caller still admits the complete body with an observed principal.
pub fn local_sdk_requested_named_result_read_candidate_connection(
  wire : Bytes,
) -> String? {
  guard @source.parse_json_bytes_preserving(wire, {
      max_input_bytes: 8192,
      max_nodes: 64,
      max_depth: 4,
    })
    is Ok(value) &&
    @decode.admit(value, {
      max_nodes: 64,
      max_depth: 4,
      max_string_bytes: 1024,
      max_total_string_bytes: 8192,
    })
    is Ok(cursor) &&
    @decode.closed_object(cursor, [
      "accepted_run_policy", "connection", "data_policy_cids", "formats", "max_bytes",
      "max_uses", "principal", "purpose", "result_selection", "run_policy_profile_cid",
      "sink", "version",
    ])
    is Ok(object) &&
    @decode.lookup(object, "result_selection") is Some(selection) &&
    @decode.closed_object(selection, ["authority", "kind"]) is Ok(role) &&
    @decode.lookup(role, "authority") is Some(authority) &&
    @decode.text(authority) is Ok("named_result_read") &&
    @decode.lookup(role, "kind") is Some(kind) &&
    @decode.text(kind) is Ok("requested_original_result") &&
    @decode.lookup(object, "connection") is Some(field) &&
    @decode.text(field) is Ok(connection) &&
    local_sdk_read_subject_fits(connection) else {
    return None
  }
  Some(connection)
}

///|
/// Admit the selected metadata by exact whole-body equality. A Project
/// caller may opt into the explicit accepted-Run selector. A historical
/// literal selector still admits its own exact bytes.
pub fn admit_local_sdk_result_read_selection(
  wire : String,
  run_policy_profile_cid : String,
  data_policy_cid : String,
  principal~ : String = "local-cli",
  connection~ : String = "local",
  permits_accepted_run_policy~ : Bool = false,
  requested_named~ : Bool = false,
) -> Result[LocalSDKResultReadSelection, LocalSDKReadSelectionIssue] {
  if !valid_contract_cid(run_policy_profile_cid) ||
    !valid_contract_cid(data_policy_cid) ||
    !local_sdk_read_subject_fits(principal) ||
    !local_sdk_read_subject_fits(connection) {
    return Err(InvalidBinding)
  }
  let accepted_run_policy = wire.has_prefix("{\"accepted_run_policy\":")
  if accepted_run_policy && !permits_accepted_run_policy {
    return Err(ForeignOriginal)
  }
  let requested = if requested_named {
    RequestedNamedOriginal
  } else {
    RequestedOriginal
  }
  let (scope, max_bytes) = if local_sdk_result_read_wire(
      run_policy_profile_cid, data_policy_cid, requested, principal, connection,
      accepted_run_policy, 65536L,
    )
    is Ok(expected) &&
    expected == wire {
    (requested, 65536L)
  } else if local_sdk_result_read_wire(
      run_policy_profile_cid,
      data_policy_cid,
      requested,
      principal,
      connection,
      accepted_run_policy,
      LOCAL_SDK_RESULT_STREAM_BYTES,
    )
    is Ok(expected) &&
    expected == wire {
    (requested, LOCAL_SDK_RESULT_STREAM_BYTES)
  } else if !requested_named &&
    !accepted_run_policy &&
    principal == "local-cli" &&
    connection == "local" &&
    local_sdk_result_read_wire(
      run_policy_profile_cid,
      data_policy_cid,
      WorkerAnswer,
      principal,
      connection,
      false,
      65536L,
    )
    is Ok(expected) &&
    expected == wire {
    (WorkerAnswer, 65536L)
  } else {
    return Err(ForeignOriginal)
  }
  Ok(
    seal_local_sdk_result_read_selection(
      wire, data_policy_cid, scope, principal, connection, accepted_run_policy, max_bytes,
    ),
  )
}

///|
pub fn local_sdk_result_read_selection_wire(
  original : LocalSDKResultReadSelection,
) -> String {
  original.wire
}

///|
pub fn local_sdk_result_read_selection_cid(
  original : LocalSDKResultReadSelection,
) -> String {
  original.cid
}

///|
/// The original issuer's selected Policy reference, not classification or
/// current read authority. The actual retained compiled body remains required.
pub fn local_sdk_result_read_selection_data_policy_cid(
  original : LocalSDKResultReadSelection,
) -> String {
  original.data_policy_cid
}

///|
/// Parameters for the existing delivery issuer, not an issued read grant.
pub fn local_sdk_result_read_selection_parameters(
  original : LocalSDKResultReadSelection,
) -> (String, String, String, String?, String, Int64, Int32) {
  (
    original.principal,
    original.connection,
    "python-local-read",
    if original.scope is WorkerAnswer {
      Some("answer")
    } else {
      None
    },
    "jsonl",
    original.max_bytes,
    1,
  )
}

///|
/// Metadata selection only. Actual membership, current permission and finite
/// committed material are independently checked by the original read Owners.
pub fn local_sdk_result_read_selection_accepts_name(
  original : LocalSDKResultReadSelection,
  name : String,
) -> Bool {
  match original.scope {
    WorkerAnswer => name == "answer"
    RequestedOriginal | RequestedNamedOriginal => !name.is_empty()
  }
}

///|
pub fn local_sdk_result_read_selection_uses_installed_result_authority(
  original : LocalSDKResultReadSelection,
) -> Bool {
  original.scope is RequestedOriginal
}

///|
/// Select the existing named Result authority for a requested original name.
pub fn local_sdk_result_read_selection_uses_requested_named_authority(
  original : LocalSDKResultReadSelection,
) -> Bool {
  original.scope is RequestedNamedOriginal
}

///|
/// A selector for a bounded same-Run policy original. The committed Result,
/// actual policy closure and current Account still need proof.
pub fn local_sdk_result_read_selection_uses_accepted_run_policy(
  original : LocalSDKResultReadSelection,
) -> Bool {
  original.accepted_run_policy
}
