///|
priv suberror ClientStop {
  ClientStop(String)
}

///|
#borrow(bytes)
extern "C" fn write_stdout_ffi(bytes : Bytes, length : Int32) -> Bool = "actql_native_client_write_stdout"

///|
#borrow(bytes)
extern "C" fn fail_ffi(bytes : Bytes, length : Int32) -> Unit = "actql_native_client_fail"

///|
fn fail_command(message : String) -> Unit {
  let bytes = @utf8.encode(
    local_command_diagnostic_text(
      "ACTQL_E_COMMAND_FAILED",
      message,
      command_diagnostic_json.val,
    ),
  )
  fail_ffi(bytes, bytes.length())
}

///|
fn fail_cleanup_command(message : String) -> Unit {
  let bytes = @utf8.encode(
    local_command_diagnostic_text(
      "ACTQL_E_CLEANUP_PENDING",
      message,
      command_diagnostic_json.val,
    ),
  )
  fail_ffi(bytes, bytes.length())
}

///|
fn[T] stop(message : String) -> T raise ClientStop {
  raise ClientStop(message)
}

///|
fn required(
  matches : @argparse.Matches,
  name : String,
) -> String raise ClientStop {
  match matches.values.get(name) {
    Some([value]) if !value.is_empty() => value
    _ => stop("missing or repeated option --" + name)
  }
}

///|
fn optional(
  matches : @argparse.Matches,
  name : String,
) -> String? raise ClientStop {
  match matches.values.get(name) {
    None => None
    Some([value]) if !value.is_empty() => Some(value)
    _ => stop("invalid or repeated option --" + name)
  }
}

///|
fn positive_int(value : String, name : String) -> Int32 raise ClientStop {
  let parsed : Int32 = @string.from_str(value) catch {
    _ => stop("invalid integer option --" + name)
  }
  if parsed <= 0 {
    stop("invalid integer option --" + name)
  }
  parsed
}

///|
fn cancellation_revision(value : String) -> Int32 raise ClientStop {
  let parsed : Int32 = @string.from_str(value) catch {
    _ => stop("invalid integer option --expected-revision")
  }
  guard @client_sdk.client_cancellation_revision(parsed.to_double())
    is Some(revision) else {
    stop("invalid integer option --expected-revision")
  }
  revision
}

///|
fn text_file(
  root : String,
  name : String,
  maximum : Int64,
) -> String raise ClientStop {
  if command_preparation_invocation.val is Some(original) {
    return command_preparation_result(
      original.text_file(root, name, maximum),
      stage=Some("configuration-read"),
    )
  }
  match @files.read_bounded_text_file(root, name, maximum) {
    Ok(value) => value
    Err(_) => stop("failed to read bounded file " + name)
  }
}

///|
fn json_file(
  root : String,
  name : String,
  maximum : Int64,
) -> Json raise ClientStop {
  json_file_text(text_file(root, name, maximum), name, maximum)
}

///|
fn json_file_text(
  text : String,
  name : String,
  maximum : Int64,
) -> Json raise ClientStop {
  native_timing_count(17)
  match
    @source.parse_json_bytes_preserving(@utf8.encode(text), {
      max_input_bytes: maximum.to_int(),
      max_nodes: 8192,
      max_depth: 32,
    }) {
    Ok(_) => @json.parse(text) catch { _ => stop("invalid JSON file " + name) }
    Err(error) =>
      match error.issue {
        InputLimit | NodeLimit | DepthLimit =>
          stop("JSON file exceeds configured bounds " + name)
        _ => stop("invalid JSON file " + name)
      }
  }
}

///|
fn endpoint_url(value : String) -> String raise ClientStop {
  if !value.has_prefix("https://") ||
    value.length() > 4096 ||
    value.contains("?") ||
    value.contains("#") ||
    value.contains("@") {
    stop("invalid Client Host endpoint")
  }
  let authority = value[8:]
  let authority = if authority.has_suffix("/") {
    authority[:authority.length() - 1]
  } else {
    authority
  }
  if authority.is_empty() ||
    authority.contains("/") ||
    authority.contains("\\") ||
    authority.contains(" ") {
    stop("invalid Client Host endpoint")
  }
  "https://" + authority.to_owned() + "/"
}

///|
fn json_text(fields : Map[String, Json], name : String) -> String? {
  match fields.get(name) {
    Some(String(value)) => Some(value)
    _ => None
  }
}

///|
fn confirmed_profile(wire : String, connection : Json) -> Json raise ClientStop {
  let profile = @json.parse(wire) catch {
    _ => stop("invalid Client Host profile")
  }
  match wire_profile_issue(profile, connection) {
    Some(RequestedValueUnavailable) =>
      stop("requested durable profile is unavailable")
    Some(InvalidShape) | Some(ConnectionMismatch) =>
      stop("invalid Client Host profile")
    None => ()
  }
  profile
}

///|
fn admitted_run(wire : String, connection : Json) -> Bool {
  let value = @json.parse(wire) catch { _ => return false }
  wire_admission(value, connection)
}

///|
fn valid_reference(value : Json) -> Bool {
  wire_run_ref_shape(value)
}

///|
fn attached_reference_matches(
  request_wire : Bytes,
  reply_wire : String,
) -> Bool {
  let request_text = @utf8.decode(request_wire) catch { _ => return false }
  let request = @json.parse(request_text) catch { _ => return false }
  let reply = @json.parse(reply_wire) catch { _ => return false }
  guard request is Object(request_fields) &&
    request_fields.get("ref") is Some(requested_ref) &&
    reply is Object(reply_fields) &&
    reply_fields.get("ref") is Some(returned_ref) &&
    valid_reference(requested_ref) &&
    valid_reference(returned_ref) else {
    return false
  }
  guard requested_ref is Object(requested) && returned_ref is Object(returned) else {
    return false
  }
  json_text(requested, "namespaceId") == json_text(returned, "namespaceId") &&
  json_text(requested, "authorityScopeCid") ==
  json_text(returned, "authorityScopeCid") &&
  json_text(requested, "runDefinitionCid") ==
  json_text(returned, "runDefinitionCid")
}

///|
// The requested operation is reconstructed only from the bytes this command
// submitted. Numeric JSON spellings never change its integer revision.
fn cancellation_reference(request_wire : Bytes) -> Json? {
  let text = @utf8.decode(request_wire) catch { _ => return None }
  let value = @json.parse(text) catch { _ => return None }
  guard value is Object(fields) &&
    fields.get("ref") is Some(Object(reference)) &&
    fields.get("cancelId") is Some(cancel_id) &&
    fields.get("expectedRevision") is Some(revision) else {
    return None
  }
  let combined : Map[String, Json] = Map([])
  for key, value in reference {
    combined[key] = value
  }
  combined["cancelId"] = cancel_id
  combined["expectedRevision"] = revision
  let result = Json::object(combined)
  if wire_cancellation_ref_shape(result) {
    Some(result)
  } else {
    None
  }
}

///|
fn same_cancellation_target(
  left : Map[String, Json],
  right : Map[String, Json],
) -> Bool {
  json_text(left, "namespaceId") == json_text(right, "namespaceId") &&
  json_text(left, "authorityScopeCid") == json_text(right, "authorityScopeCid") &&
  json_text(left, "runDefinitionCid") == json_text(right, "runDefinitionCid")
}

///|
fn same_cancellation_reference(value : Json, expected : Json) -> Bool {
  guard wire_cancellation_ref_shape(value) &&
    wire_cancellation_ref_shape(expected) &&
    value is Object(actual) &&
    expected is Object(requested) &&
    actual.get("expectedRevision") is Some(Number(actual_revision, ..)) &&
    requested.get("expectedRevision") is Some(Number(requested_revision, ..)) else {
    return false
  }
  same_cancellation_target(actual, requested) &&
  json_text(actual, "cancelId") == json_text(requested, "cancelId") &&
  actual_revision == requested_revision
}

///|
fn valid_cancellation_outcome(value : Json, expected : Json) -> Bool {
  guard wire_cancellation_shape(value) &&
    value is Object(fields) &&
    expected is Object(requested) &&
    fields.get("cancelRef") is Some(cancel_ref) &&
    same_cancellation_reference(cancel_ref, expected) &&
    fields.get("ref") is Some(Object(reference)) &&
    same_cancellation_target(reference, requested) &&
    fields.get("revision") is Some(Number(revision, ..)) &&
    requested.get("expectedRevision") is Some(Number(original_revision, ..)) else {
    return false
  }
  revision >= original_revision &&
  (
    json_text(fields, "kind") != Some("accepted") ||
    revision > original_revision
  )
}

///|
fn valid_cancellation_reply(
  value : Json,
  request_wire : Bytes,
  lookup : Bool,
) -> Bool {
  guard cancellation_reference(request_wire) is Some(expected) else {
    return false
  }
  if !lookup {
    let request_text = @utf8.decode(request_wire) catch { _ => return false }
    let request = @json.parse(request_text) catch { _ => return false }
    guard wire_cancellation_attempt_shape(value) &&
      value is Object(fields) &&
      request is Object(requested) &&
      requested.get("attemptRef") is Some(attempt) &&
      fields.get("attemptRef") == Some(attempt) else {
      return false
    }
    match json_text(fields, "kind") {
      Some("accepted") | Some("already_satisfied") => {
        guard fields.get("cancellation") is Some(outcome) &&
          valid_cancellation_outcome(outcome, expected) &&
          outcome is Object(original) else {
          return false
        }
        if json_text(fields, "kind") == Some("accepted") {
          json_text(original, "kind") == Some("accepted")
        } else {
          json_text(original, "kind") == Some("already_requested") ||
          json_text(original, "kind") == Some("already_terminal")
        }
      }
      Some("refused") =>
        match fields.get("cancelRef") {
          None => true
          Some(reference) => same_cancellation_reference(reference, expected)
        }
      Some("conflict") =>
        fields.get("cancelRef") is Some(reference) &&
        same_cancellation_reference(reference, expected)
      _ => false
    }
  } else {
    guard wire_cancellation_lookup_shape(value) && value is Object(fields) else {
      return false
    }
    match json_text(fields, "kind") {
      Some("found") =>
        fields.get("cancellation") is Some(outcome) &&
        valid_cancellation_outcome(outcome, expected)
      Some("unknown") =>
        fields.get("cancelRef") is Some(reference) &&
        same_cancellation_reference(reference, expected)
      _ => false
    }
  }
}

///|
fn cancellation_unknown(request_wire : Bytes) -> String {
  guard cancellation_reference(request_wire) is Some(reference) else {
    return "CancellationUnknown"
  }
  let writer = @encode.writer(4096, 32, 4) catch {
    _ => return "CancellationUnknown"
  }
  let wire = try {
    @encode.emit_json(reference, writer)
    @encode.finish(writer)
  } catch {
    _ => return "CancellationUnknown"
  }
  "CancellationUnknown cancel-ref=" + wire + " lookup=lookup-cancellation"
}

///|
fn admitted_lookup_contract(
  name : String,
  value : Json,
  maximum : Int32,
) -> @publication.PublicationContract? {
  let writer = @encode.writer(maximum, 8192, 32) catch { _ => return None }
  let wire = try {
    @encode.emit_json(value, writer)
    @encode.finish(writer)
  } catch {
    _ => return None
  }
  match @publication.admit_publication_contract(name, wire, maximum, 8192, 32) {
    Ok(contract) => Some(contract)
    Err(_) => None
  }
}

///|
fn valid_attempt_lookup(
  value : Json,
  request_wire : Bytes,
  maximum : Int32,
) -> Bool {
  let request_text = @utf8.decode(request_wire) catch { _ => return false }
  let request = @json.parse(request_text) catch { _ => return false }
  guard request is Object(request_fields) &&
    request_fields.get("ref") is Some(Object(reference)) &&
    json_text(reference, "runDefinitionCid") is Some(run_definition) &&
    json_text(request_fields, "attemptId") is Some(attempt_id) &&
    json_text(request_fields, "resultName") is Some(result_name) &&
    value is Object(fields) else {
    return false
  }
  match json_text(fields, "kind") {
    Some("not_found") => fields.length() == 1
    Some("found") => {
      guard fields.length() == 4 &&
        fields.get("attempt") is Some(attempt_value) &&
        attempt_value is Object(attempt_fields) &&
        json_text(attempt_fields, "attempt_id") == Some(attempt_id) &&
        json_text(attempt_fields, "run_definition_cid") == Some(run_definition) &&
        json_text(attempt_fields, "result_name") == Some(result_name) &&
        admitted_lookup_contract("delivery_attempt", attempt_value, maximum)
        is Some(attempt) else {
        return false
      }
      match (fields.get("record"), fields.get("hostReleaseReceipt")) {
        (Some(Null), Some(Null)) => true
        (Some(record_value), Some(receipt_value)) => {
          guard record_value is Object(record_fields) &&
            admitted_lookup_contract("delivery_record", record_value, maximum)
            is Some(record) &&
            json_text(record_fields, "delivery_attempt_cid") ==
            Some(@publication.publication_contract_identity(attempt)) else {
            return false
          }
          if json_text(record_fields, "state") == Some("succeeded") {
            guard admitted_lookup_contract(
                "result_delivery_receipt", receipt_value, maximum,
              )
              is Some(receipt) else {
              return false
            }
            @publication.validate_delivery_success_evidence(
              attempt, receipt, record,
            )
            is Ok(_)
          } else {
            receipt_value is Null
          }
        }
        _ => false
      }
    }
    _ => false
  }
}

///|
fn encode_request_json(
  value : Json,
  maximum : Int32,
) -> String raise ClientStop {
  let writer = @encode.writer(maximum, 8192, 32) catch {
    _ => stop("request exceeds configured bounds")
  }
  try {
    @encode.emit_json(value, writer)
    @encode.finish(writer)
  } catch {
    _ => stop("request exceeds configured bounds")
  }
}

///|
fn valid_submission_ref(value : Json) -> Bool {
  guard wire_submission_ref_shape(value) &&
    value is Object(reference) &&
    reference.get("epoch") is Some(epoch_value) &&
    wire_submission_epoch_shape(epoch_value) &&
    epoch_value is Object(epoch) &&
    json_text(epoch, "authorityScopeCid") is Some(authority) &&
    json_text(epoch, "epochNonce") is Some(epoch_nonce) &&
    epoch.get("notBefore") is Some(Number(not_before, ..)) &&
    epoch.get("expiresAt") is Some(Number(expires_at, ..)) &&
    json_text(reference, "nonce") is Some(nonce) else {
    return false
  }
  let admitted = match
    @request_scope.prepare_submission_epoch(
      authority, epoch_nonce, not_before, expires_at,
    ) {
    Ok(admitted) => admitted
    Err(_) => return false
  }
  @request_scope.submission_request_id(admitted, nonce) is Ok(_)
}

///|
fn valid_original_submission_reply(
  value : Json,
  expected : Json,
  intent_cid : Json?,
  unresolved_history : Json?,
  selected : Json,
  lookup : Bool,
) -> Bool {
  if lookup {
    if !wire_submission_lookup_shape(value) {
      return false
    }
  } else if !wire_submission_outcome_shape(value) {
    return false
  }
  guard value is Object(fields) &&
    valid_submission_ref(expected) &&
    fields.get("submissionRef") == Some(expected) else {
    return false
  }
  if !lookup && fields.get("intentCid") != intent_cid {
    return false
  }
  let history = fields.get("unresolvedHistory")
  // A submit reply cannot introduce an acknowledgement the caller never sent.
  // Readonly lookup may return the original saved link, bound to this epoch.
  if !lookup && history != unresolved_history {
    return false
  }
  if history is Some(value) {
    guard wire_submission_restart_shape(value) &&
      value is Object(restart) &&
      restart.get("submissionRef") is Some(original) &&
      valid_submission_ref(original) &&
      original is Object(old_reference) &&
      old_reference.get("epoch") is Some(Object(old_epoch)) &&
      expected is Object(fresh_reference) &&
      fresh_reference.get("epoch") is Some(Object(fresh_epoch)) &&
      old_epoch.get("expiresAt") is Some(Number(old_expiry, ..)) &&
      fresh_epoch.get("expiresAt") is Some(Number(fresh_expiry, ..)) else {
      return false
    }
    if old_epoch.get("authorityScopeCid") !=
      fresh_epoch.get("authorityScopeCid") ||
      old_expiry >= fresh_expiry {
      return false
    }
  }
  match json_text(fields, "kind") {
    Some("ready") => {
      guard fields.get("admission") is Some(admission) &&
        wire_admission(admission, selected) &&
        admission is Object(admitted) &&
        admitted.get("ref") is Some(Object(run)) &&
        expected is Object(reference) &&
        reference.get("epoch") is Some(Object(epoch)) else {
        return false
      }
      run.get("authorityScopeCid") == epoch.get("authorityScopeCid")
    }
    Some("held") => {
      guard fields.get("held") is Some(held) &&
        expected is Object(reference) &&
        json_text(reference, "nonce") is Some(nonce) else {
        return false
      }
      wire_held(held, nonce) && wire_connection_shape(selected)
    }
    _ => true
  }
}

///|
fn valid_submission_reply(
  value : Json,
  request_wire : Bytes,
  selected : Json,
  lookup : Bool,
) -> Bool {
  let text = @utf8.decode(request_wire) catch { _ => return false }
  let request = @json.parse(text) catch { _ => return false }
  guard request is Object(request_fields) &&
    request_fields.get("submissionRef") is Some(expected) else {
    return false
  }
  let intent_cid = request_fields.get("intentCid")
  let unresolved_history = request_fields.get("unresolvedHistory")
  if lookup {
    return valid_original_submission_reply(
      value, expected, intent_cid, unresolved_history, selected, true,
    )
  }
  guard wire_submission_attempt_shape(value) &&
    value is Object(fields) &&
    fields.get("attemptRef") == request_fields.get("attemptRef") &&
    fields.get("attemptRef") is Some(Object(attempt)) &&
    json_text(attempt, "operation") == Some("submit") else {
    return false
  }
  if fields.get("outcome") is Some(original) {
    return valid_original_submission_reply(
      original, expected, intent_cid, unresolved_history, selected, false,
    )
  }
  if json_text(fields, "kind") == Some("refused") &&
    json_text(fields, "reason") == Some("authorization") {
    return true
  }
  fields.get("submissionRef") == Some(expected) &&
  fields.get("intentCid") == intent_cid
}

///|
fn valid_native_submission_name(name : String) -> Bool {
  guard wire_submission_name_shape(Json::string(name)) &&
    @utf8.encode(name).length() <= 256 else {
    return false
  }
  guard @canonical_value.normalize_nfc_lf(name) is Ok(normalized) &&
    normalized == name else {
    return false
  }
  for character in name.iter() {
    let unit = character.to_int()
    if unit >= 128 && unit <= 159 {
      return false
    }
  }
  true
}

///|
fn valid_named_submission_reply(
  value : Json,
  request_wire : Bytes,
  selected : Json,
) -> Bool {
  let text = @utf8.decode(request_wire) catch { _ => return false }
  let request = @json.parse(text) catch { _ => return false }
  guard wire_named_submission_attempt_shape(value) &&
    wire_connection_shape(selected) &&
    request is Object(request_fields) &&
    json_text(request_fields, "requestName") is Some(name) &&
    valid_native_submission_name(name) &&
    request_fields.get("submissionRef") is Some(candidate) &&
    valid_submission_ref(candidate) &&
    candidate is Object(candidate_ref) &&
    candidate_ref.get("epoch") is Some(Object(candidate_epoch)) &&
    value is Object(fields) &&
    fields.get("requestName") == request_fields.get("requestName") &&
    fields.get("intentCid") == request_fields.get("intentCid") &&
    fields.get("attemptRef") == request_fields.get("attemptRef") else {
    return false
  }
  if json_text(fields, "kind") != Some("observed") {
    return true
  }
  guard fields.get("outcome") is Some(outcome) &&
    outcome is Object(observation) &&
    observation.get("submissionRef") is Some(original) &&
    original is Object(reference) &&
    reference.get("epoch") is Some(Object(epoch)) &&
    epoch.get("authorityScopeCid") == candidate_epoch.get("authorityScopeCid") else {
    return false
  }
  valid_original_submission_reply(
    outcome,
    original,
    request_fields.get("intentCid"),
    None,
    selected,
    json_text(observation, "kind") == Some("unresolvable"),
  )
}

///|
fn request_body(
  operation : String,
  child : @argparse.Matches,
  root : String,
  connection : Json,
  maximum : Int32,
) -> Bytes raise ClientStop {
  let stop_before = if operation == "aql" || operation == "start" {
    native_requested_stop_before(child)
  } else {
    None
  }
  let fields : Map[String, Json] = Map([("connection", connection)])
  match operation {
    "connect" | "new-submission" => ()
    "aql" => {
      fields["submissionRef"] = json_file(
        root,
        required(child, "submission-ref-file"),
        8192L,
      )
      fields["kind"] = Json::string("aql")
      fields["input"] = remote_source_input(child, root, maximum)
      fields["parameters"] = remote_parameters(child, root, maximum)
    }
    "start" => {
      fields["submissionRef"] = json_file(
        root,
        required(child, "submission-ref-file"),
        8192L,
      )
      fields["kind"] = Json::string("program")
      fields["input"] = json_file(
        root,
        required(child, "program-file"),
        maximum.to_int64(),
      )
      fields["parameters"] = match optional(child, "parameters-file") {
        Some(name) => json_file(root, name, maximum.to_int64())
        None => Json::null()
      }
    }
    "lookup-submission" =>
      fields["submissionRef"] = json_file(
        root,
        required(child, "submission-ref-file"),
        8192L,
      )
    "resolve" => {
      let answer = json_file(
        root,
        required(child, "signed-answer-file"),
        maximum.to_int64(),
      )
      ignore(remote_signed_resolution_binding(answer))
      fields["items"] = Json::array([answer])
    }
    "lookup-request" =>
      fields["requestId"] = Json::string(required(child, "request-id"))
    "attach" | "status" | "reconcile" =>
      fields["ref"] = json_file(root, required(child, "ref-file"), 8192L)
    "cancel" | "lookup-cancellation" => {
      let reference = json_file(root, required(child, "ref-file"), 8192L)
      guard wire_run_ref_shape(reference) && reference is Object(original) else {
        stop("InvalidCancellationReference")
      }
      let cancel_id = Json::string(required(child, "cancel-id"))
      let revision = Json::number(
        cancellation_revision(required(child, "expected-revision")).to_double(),
      )
      let combined : Map[String, Json] = Map([])
      for key, value in original {
        combined[key] = value
      }
      combined["cancelId"] = cancel_id
      combined["expectedRevision"] = revision
      if !wire_cancellation_ref_shape(Json::object(combined)) {
        stop("InvalidCancellationReference")
      }
      fields["ref"] = reference
      fields["cancelId"] = cancel_id
      fields["expectedRevision"] = revision
      if operation == "cancel" {
        let attempt = Json::object(
          Map([
            ("operation", Json::string("cancel")),
            ("attemptId", Json::string(required(child, "operation-attempt-id"))),
          ]),
        )
        if !wire_operation_attempt_ref_shape(attempt) {
          stop("InvalidOperationAttemptReference")
        }
        fields["attemptRef"] = attempt
      }
    }
    "wait" => {
      fields["ref"] = json_file(root, required(child, "ref-file"), 8192L)
      fields["until"] = match optional(child, "until") {
        Some(value) => Json::string(value)
        None => Json::null()
      }
      fields["since"] = match native_wait_revision(child) {
        None => Json::null()
        Some(revision) => Json::number(revision.to_double())
      }
    }
    "read" | "delivery-attempt" => {
      fields["ref"] = json_file(root, required(child, "ref-file"), 8192L)
      fields["resultName"] = Json::string(required(child, "result-name"))
      fields["attemptId"] = Json::string(required(child, "attempt-id"))
      if operation == "read" {
        fields["format"] = Json::string("jsonl")
      }
    }
    _ => stop("unsupported Client operation")
  }
  if stop_before is Some(boundary) {
    fields["stopBefore"] = Json::string(boundary)
  }
  if operation == "aql" ||
    operation == "start" ||
    operation == "lookup-submission" {
    guard fields.get("submissionRef") is Some(original) &&
      valid_submission_ref(original) else {
      stop("InvalidSubmissionRef")
    }
    if optional(child, "request-id") is Some(nonce) &&
      original is Object(reference) &&
      json_text(reference, "nonce") != Some(nonce) {
      stop("InvalidSubmissionRef")
    }
    if operation != "lookup-submission" {
      let attempt = Json::object(
        Map([
          ("operation", Json::string("submit")),
          ("attemptId", Json::string(required(child, "operation-attempt-id"))),
        ]),
      )
      if !wire_operation_attempt_ref_shape(attempt) {
        stop("InvalidOperationAttemptReference")
      }
      fields["attemptRef"] = attempt
      let intent : Map[String, Json] = Map([])
      for key in ["kind", "input", "parameters"] {
        intent[key] = fields[key]
      }
      if stop_before is Some(boundary) {
        intent["stopBefore"] = Json::string(boundary)
      }
      let original_wire = encode_request_json(Json::object(intent), maximum)
      let admitted = match
        @run_host.prepare_client_submitted_intent(
          original_wire, maximum, 8192, 32,
        ) {
        Ok(value) => value
        Err(@run_host.Limit) =>
          stop("submitted intent exceeds configured bounds")
        Err(_) => stop("InvalidClientSubmittedIntent")
      }
      fields["intentCid"] = Json::string(
        @run_host.client_submitted_intent_cid(admitted),
      )
      if optional(child, "request-name") is Some(name) {
        if !valid_native_submission_name(name) {
          stop("InvalidSubmissionName")
        }
        fields["requestName"] = Json::string(name)
      }
    }
  }
  let writer = @encode.writer(maximum, 8192, 32) catch {
    _ => stop("request exceeds configured bounds")
  }
  let wire = try {
    @encode.emit_json(Json::object(fields), writer)
    @encode.finish(writer)
  } catch {
    _ => stop("request exceeds configured bounds")
  }
  @utf8.encode(wire)
}

///|
fn command() -> @argparse.Command {
  @argparse.Command(
    "actql",
    about="Check, explain, and run ActQL Programs",
    version=native_package_version(),
    subcommand_required=true,
    options=[
      @argparse.OptionArg(
        "mode",
        about="Host mode: local or remote",
        default_values=["remote"],
        global=true,
      ),
      @argparse.OptionArg(
        "config-root",
        about="Directory used to resolve configuration files",
        default_values=["."],
        global=true,
      ),
      @argparse.OptionArg(
        "config-file",
        about="Configuration file relative to --config-root",
        global=true,
      ),
      @argparse.OptionArg(
        "config",
        about="Path to the project configuration file",
        global=true,
      ),
      @argparse.OptionArg(
        "host-config",
        about="Operator Host configuration file (default: ~/.config/actql/host.json)",
        global=true,
      ),
      @argparse.OptionArg(
        "profile",
        about="Project configuration profile",
        global=true,
      ),
      @argparse.OptionArg(
        "state-dir",
        about="Local installation state directory",
        global=true,
      ),
      @argparse.OptionArg(
        "input-root",
        about="Directory used to resolve Program and parameter files",
        global=true,
      ),
      @argparse.OptionArg(
        "endpoint",
        about="Remote Host HTTPS endpoint",
        global=true,
      ),
      @argparse.OptionArg(
        "connection-root",
        about="Directory containing connection and reference files",
        global=true,
      ),
      @argparse.OptionArg(
        "connection-file",
        about="Host connection JSON file",
        global=true,
      ),
      @argparse.OptionArg(
        "token-root",
        about="Directory containing the authentication token file",
        global=true,
      ),
      @argparse.OptionArg(
        "token-file",
        about="Authentication token file",
        global=true,
      ),
      @argparse.OptionArg(
        "http-library",
        about="Path to the native HTTPS library",
        global=true,
      ),
      @argparse.OptionArg(
        "ca",
        about="TLS certificate authority file",
        global=true,
      ),
      @argparse.OptionArg(
        "cert",
        about="TLS client certificate file",
        global=true,
      ),
      @argparse.OptionArg(
        "key",
        about="TLS client private key file",
        global=true,
      ),
      @argparse.OptionArg(
        "max-request-bytes",
        about="Maximum encoded request size in bytes",
        default_values=["65536"],
        global=true,
      ),
      @argparse.OptionArg(
        "max-response-bytes",
        about="Maximum response size in bytes",
        default_values=["1048576"],
        global=true,
      ),
    ],
    subcommands=[
      // Project creation belongs to the installed Node launcher. Native
      // advertises that public entrance but never adopts an empty init call.
      @argparse.Command(
        "init",
        about="Create a project through the actql launcher",
        arg_required_else_help=true,
      ),
      @argparse.Command(
        "project-init-support",
        about="Report project binding implementation availability",
      ),
      @argparse.Command("schema", about="Print the Program JSON Schema"),
      @argparse.Command(
        "connector",
        about="Package an external REST connector definition",
        subcommand_required=true,
        subcommands=[
          @argparse.Command(
            "build",
            about="Write a data-only connector package to a new directory",
            positionals=[
              @argparse.PositionArg(
                "definition",
                about="Path to the connector definition",
              ),
              @argparse.PositionArg("output", about="New package directory"),
            ],
          ),
        ],
      ),
      @argparse.Command(
        "verify",
        about="Verify saved output against its receipt",
        subcommand_required=true,
        subcommands=[
          @argparse.Command(
            "output",
            about="Verify a saved output file against a delivery receipt",
            flags=[
              @argparse.FlagArg(
                "json",
                about="Print the command response and diagnostics as JSON",
              ),
            ],
            positionals=[
              @argparse.PositionArg(
                "receipt",
                about="Path to the output verification receipt",
              ),
              @argparse.PositionArg(
                "output",
                about="Path to the saved output file to verify",
              ),
            ],
          ),
        ],
      ),
      @argparse.Command(
        "check",
        about="Validate a Program without reading business data",
        flags=[
          @argparse.FlagArg(
            "json",
            about="Print the command response and diagnostics as JSON",
          ),
        ],
        positionals=[
          @argparse.PositionArg(
            "program",
            about="Path to the Program to check, explain, or run",
            conflicts_with=["program-file"],
          ),
        ],
        options=[
          @argparse.OptionArg("program-file", about="Path to a Program file", conflicts_with=[
            "program",
          ]),
          @argparse.OptionArg(
            "format",
            about="Program syntax: json, yaml, aql, or sql",
          ),
          @argparse.OptionArg(
            "parameters-file",
            about="JSON file of parameter values (alias: --params)",
            conflicts_with=["params"],
          ),
          @argparse.OptionArg("params", about="JSON file of parameter values", conflicts_with=[
            "parameters-file",
          ]),
          @argparse.OptionArg(
            "parameter-declarations-file",
            about="JSON file of named parameter value contracts",
          ),
        ],
      ),
      @argparse.Command(
        "explain",
        about="Show a Program plan or a saved Run plan",
        flags=[
          @argparse.FlagArg(
            "explanation-json",
            about="Read the structural Explanation for a Local Program as JSON",
          ),
          @argparse.FlagArg(
            "verbose",
            about="Include full plan identities and port details",
          ),
          @argparse.FlagArg(
            "json",
            about="Print the command response and diagnostics as JSON",
          ),
        ],
        positionals=[
          @argparse.PositionArg(
            "program",
            about="Path to the Program to check, explain, or run",
            conflicts_with=["program-file", "run", "ref-file"],
          ),
        ],
        options=[
          @argparse.OptionArg(
            "ref-file",
            about="Saved Remote Run reference JSON file",
            conflicts_with=[
              "program", "program-file", "run", "format", "parameters-file", "params",
              "parameter-declarations-file",
            ],
          ),
          @argparse.OptionArg(
            "explanation-language",
            about="Read the structural Explanation for a Local Program in en or ja",
          ),
          @argparse.OptionArg("program-file", about="Path to a Program file", conflicts_with=[
            "program", "run",
          ]),
          @argparse.OptionArg("run", about="Saved Run ID to explain", conflicts_with=[
            "program", "program-file", "format", "parameters-file", "params", "parameter-declarations-file",
          ]),
          @argparse.OptionArg(
            "format",
            about="Program syntax: json, yaml, aql, or sql",
          ),
          @argparse.OptionArg(
            "parameters-file",
            about="JSON file of parameter values (alias: --params)",
            conflicts_with=["params"],
          ),
          @argparse.OptionArg("params", about="JSON file of parameter values", conflicts_with=[
            "parameters-file",
          ]),
          @argparse.OptionArg(
            "parameter-declarations-file",
            about="JSON file of named parameter value contracts",
          ),
        ],
      ),
      @argparse.Command(
        "adopt",
        about="Adopt a Local installation and its signing or journal state",
        flags=[
          @argparse.FlagArg(
            "json",
            about="Print the command response and diagnostics as JSON",
          ),
          @argparse.FlagArg(
            "initialize-signing",
            about="Initialize Local signing state during adoption",
          ),
        ],
      ),
      @argparse.Command(
        "connect",
        about="Inspect the configured Host connection",
        flags=[
          @argparse.FlagArg(
            "json",
            about="Print the command response and diagnostics as JSON",
          ),
        ],
      ),
      @argparse.Command(
        "upgrade-policy",
        about="Apply a retention and store policy upgrade",
        flags=[
          @argparse.FlagArg(
            "json",
            about="Print the command response and diagnostics as JSON",
          ),
        ],
        options=[
          @argparse.OptionArg(
            "operation-id",
            about="Policy upgrade operation ID",
            required=true,
          ),
          @argparse.OptionArg(
            "retention-file",
            about="Retention policy JSON file",
            default_values=["retention.json"],
          ),
          @argparse.OptionArg("store-file", about="Store policy JSON file", default_values=[
            "store.json",
          ]),
        ],
      ),
      @argparse.Command(
        "lookup-policy-upgrade",
        about="Look up a policy upgrade by operation ID",
        flags=[
          @argparse.FlagArg(
            "json",
            about="Print the command response and diagnostics as JSON",
          ),
        ],
        options=[
          @argparse.OptionArg(
            "operation-id",
            about="Policy upgrade operation ID",
            required=true,
          ),
        ],
      ),
      @argparse.Command(
        "new-submission",
        about="Create a submission reference for a request",
        options=[
          @argparse.OptionArg(
            "request-id",
            about="Request ID used to identify a submission",
            required=true,
          ),
        ],
      ),
      @argparse.Command(
        "sql",
        about="Run a read-only SQL query and print Result rows",
        flags=[
          @argparse.FlagArg(
            "json",
            about="Print command diagnostics as JSON; --format controls Result rows",
          ),
        ],
        positionals=[
          @argparse.PositionArg(
            "query",
            about="Query text",
            num_args=@argparse.ValueRange::single(),
          ),
        ],
        options=[
          @argparse.OptionArg("params", about="JSON file of parameter values", conflicts_with=[
            "parameters-file",
          ]),
          @argparse.OptionArg(
            "parameters-file",
            about="JSON file of parameter values (alias: --params)",
            conflicts_with=["params"],
          ),
          @argparse.OptionArg(
            "parameter-declarations-file",
            about="JSON file of named parameter value contracts",
          ),
          @argparse.OptionArg(
            "format",
            about="Result row format: table, json, jsonl, or csv",
          ),
          @argparse.OptionArg(
            "output",
            about="Write Result rows to a new file instead of stdout",
          ),
        ],
      ),
      @argparse.Command(
        "aql",
        about="Run a Pipe query or submit a Program file",
        flags=[
          @argparse.FlagArg(
            "json",
            about="Print command diagnostics as JSON; --format controls Result rows",
          ),
        ],
        positionals=[
          @argparse.PositionArg("query", about="Query text", conflicts_with=[
            "program-file",
          ]),
        ],
        options=[
          @argparse.OptionArg("program-file", about="Path to a Program file", conflicts_with=[
            "query",
          ]),
          @argparse.OptionArg(
            "stop-before",
            about="Stop at a Checkpoint before the commit boundary",
          ),
          @argparse.OptionArg("params", about="JSON file of parameter values", conflicts_with=[
            "parameters-file",
          ]),
          @argparse.OptionArg(
            "parameters-file",
            about="JSON file of parameter values (alias: --params)",
            conflicts_with=["params"],
          ),
          @argparse.OptionArg(
            "parameter-declarations-file",
            about="JSON file of named parameter value contracts",
          ),
          @argparse.OptionArg(
            "format",
            about="Result row format: table, json, jsonl, or csv",
          ),
          @argparse.OptionArg(
            "output",
            about="Write Result rows to a new file instead of stdout",
          ),
          @argparse.OptionArg(
            "request-name",
            about="Submit under an original scoped request name",
            requires=["submission-ref-file", "operation-attempt-id"],
          ),
          @argparse.OptionArg(
            "request-id",
            about="Request ID used to identify a submission",
          ),
          @argparse.OptionArg(
            "submission-ref-file",
            about="Submission reference JSON file",
          ),
          @argparse.OptionArg(
            "operation-attempt-id",
            about="Operation attempt ID",
          ),
        ],
      ),
      @argparse.Command(
        "run",
        about="Run a Program and report its state",
        flags=[
          @argparse.FlagArg(
            "json",
            about="Print the command response and diagnostics as JSON",
          ),
        ],
        positionals=[
          @argparse.PositionArg(
            "program",
            about="Path to the Program to check, explain, or run",
            conflicts_with=["program-file"],
          ),
        ],
        options=[
          @argparse.OptionArg("program-file", about="Path to a Program file", conflicts_with=[
            "program",
          ]),
          @argparse.OptionArg(
            "stop-before",
            about="Stop at a Checkpoint before the commit boundary",
          ),
          @argparse.OptionArg(
            "parameters-file",
            about="JSON file of parameter values (alias: --params)",
            conflicts_with=["params"],
          ),
          @argparse.OptionArg("params", about="JSON file of parameter values", conflicts_with=[
            "parameters-file",
          ]),
          @argparse.OptionArg(
            "parameter-declarations-file",
            about="JSON file of named parameter value contracts",
          ),
          @argparse.OptionArg(
            "format",
            about="Program syntax: json, yaml, aql, or sql",
          ),
          @argparse.OptionArg(
            "result-name",
            about="Read this Result after a Remote Run succeeds",
            requires=["read-attempt-id"],
          ),
          @argparse.OptionArg(
            "read-attempt-id",
            about="Remote Result delivery attempt ID",
            requires=["result-name"],
          ),
          @argparse.OptionArg(
            "output",
            about="Write Result rows to a new file instead of stdout",
          ),
          @argparse.OptionArg(
            "deliver",
            about="Deliver a Result as result=format:file; repeat for multiple Results",
            action=Append,
          ),
          @argparse.OptionArg(
            "receipt",
            about="Write output verification receipts to a new file",
          ),
          @argparse.OptionArg(
            "request-name",
            about="Submit under an original scoped request name",
            requires=["submission-ref-file", "operation-attempt-id"],
          ),
          @argparse.OptionArg(
            "request-id",
            about="Request ID used to identify a submission",
            requires=["submission-ref-file"],
          ),
          @argparse.OptionArg(
            "submission-ref-file",
            about="Submission reference JSON file",
            requires=["operation-attempt-id"],
          ),
          @argparse.OptionArg(
            "operation-attempt-id",
            about="Operation attempt ID",
            requires=["submission-ref-file"],
          ),
        ],
      ),
      @argparse.Command(
        "start",
        about="Start a submission with explicit operation references",
        options=[
          @argparse.OptionArg(
            "program-file",
            about="Path to a Program file",
            required=true,
          ),
          @argparse.OptionArg(
            "stop-before",
            about="Stop at a Checkpoint before the commit boundary",
          ),
          @argparse.OptionArg(
            "parameters-file",
            about="JSON file of parameter values (alias: --params)",
          ),
          @argparse.OptionArg(
            "request-name",
            about="Submit under an original scoped request name",
            requires=["submission-ref-file", "operation-attempt-id"],
          ),
          @argparse.OptionArg(
            "request-id",
            about="Request ID used to identify a submission",
          ),
          @argparse.OptionArg(
            "submission-ref-file",
            about="Submission reference JSON file",
            required=true,
          ),
          @argparse.OptionArg(
            "operation-attempt-id",
            about="Operation attempt ID",
            required=true,
          ),
        ],
      ),
      @argparse.Command(
        "lookup-submission",
        about="Look up a submission by reference",
        options=[
          @argparse.OptionArg(
            "submission-ref-file",
            about="Submission reference JSON file",
            required=true,
          ),
        ],
      ),
      @argparse.Command(
        "resolve",
        about="Send one previously signed Checkpoint answer to a Remote Host",
        options=[
          @argparse.OptionArg(
            "signed-answer-file",
            about="Original signed Checkpoint answer JSON file",
            required=true,
          ),
        ],
      ),
      @argparse.Command(
        "approve",
        about="Approve a waiting Checkpoint",
        flags=[
          @argparse.FlagArg("wait", about="Wait for the Run after approving"),
          @argparse.FlagArg(
            "json",
            about="Print the command response and diagnostics as JSON",
          ),
        ],
        positionals=[
          @argparse.PositionArg(
            "checkpoint-id",
            about="Checkpoint ID to decide",
            num_args=@argparse.ValueRange::single(),
          ),
        ],
        options=[
          @argparse.OptionArg(
            "signer",
            about="Signer ID for the Checkpoint decision",
          ),
        ],
      ),
      @argparse.Command(
        "reject",
        about="Reject a waiting Checkpoint",
        flags=[
          @argparse.FlagArg(
            "json",
            about="Print the command response and diagnostics as JSON",
          ),
        ],
        positionals=[
          @argparse.PositionArg(
            "checkpoint-id",
            about="Checkpoint ID to decide",
            num_args=@argparse.ValueRange::single(),
          ),
        ],
        options=[
          @argparse.OptionArg(
            "signer",
            about="Signer ID for the Checkpoint decision",
          ),
        ],
      ),
      @argparse.Command("checkpoint", about="Read Remote Checkpoints", subcommands=[
        @argparse.Command(
          "list",
          about="List Checkpoints visible to this connection",
          options=[
            @argparse.OptionArg(
              "after",
              about="Continue after this page cursor",
            ),
            @argparse.OptionArg("limit", about="Maximum Checkpoints in a page"),
          ],
        ),
        @argparse.Command(
          "review",
          about="Read the original Checkpoint review artifact",
          positionals=[
            @argparse.PositionArg(
              "checkpoint-cid",
              about="Checkpoint content ID",
              num_args=@argparse.ValueRange::single(),
            ),
          ],
          options=[
            @argparse.OptionArg(
              "max-bytes",
              about="Maximum review artifact bytes",
            ),
          ],
        ),
      ]),
      @argparse.Command("inspect", about="Inspect an original Remote Run", options=[
        @argparse.OptionArg(
          "ref-file",
          about="Saved Remote Run reference JSON file",
          required=true,
        ),
      ]),
      @argparse.Command(
        "checkpoint-state",
        about="Read a Checkpoint state for a submission",
        options=[
          @argparse.OptionArg(
            "submission-ref-file",
            about="Submission reference JSON file",
            required=true,
          ),
          @argparse.OptionArg(
            "ref-file",
            about="Run or Checkpoint reference JSON file",
            required=true,
          ),
        ],
      ),
      @argparse.Command(
        "lookup-preparation-grant",
        about="Look up a preparation grant",
        options=[
          @argparse.OptionArg(
            "grant-ref-file",
            about="Preparation grant reference JSON file",
            required=true,
          ),
          @argparse.OptionArg(
            "operation-cid",
            about="Preparation operation content ID",
            required=true,
          ),
          @argparse.OptionArg(
            "issuer-file",
            about="Preparation grant issuer JSON file",
            required=true,
          ),
        ],
      ),
      @argparse.Command(
        "lookup-preparation-raw",
        about="Read preparation evidence using a grant",
        options=[
          @argparse.OptionArg(
            "submission-ref-file",
            about="Submission reference JSON file",
            required=true,
          ),
          @argparse.OptionArg(
            "ref-file",
            about="Run or Checkpoint reference JSON file",
            required=true,
          ),
          @argparse.OptionArg(
            "grant-ref-file",
            about="Preparation grant reference JSON file",
            required=true,
          ),
          @argparse.OptionArg(
            "operation-cid",
            about="Preparation operation content ID",
            required=true,
          ),
          @argparse.OptionArg(
            "use-id",
            about="Preparation grant use ID",
            required=true,
          ),
        ],
      ),
      @argparse.Command(
        "lookup-request",
        about="Look up a submission by request ID",
        options=[
          @argparse.OptionArg(
            "request-id",
            about="Request ID used to identify a submission",
            required=true,
          ),
        ],
      ),
      @argparse.Command("attach", about="Attach to a Run by reference", options=[
        @argparse.OptionArg(
          "ref-file",
          about="Run or Checkpoint reference JSON file",
          required=true,
        ),
      ]),
      @argparse.Command(
        "status",
        about="Show a Run state or watch for changes",
        groups=[
          @argparse.ArgGroup("run-reference", required=true, args=[
            "run", "run-id", "ref-file", "submission-ref-file",
          ]),
        ],
        flags=[
          @argparse.FlagArg(
            "json",
            about="Print the command response and diagnostics as JSON",
          ),
          @argparse.FlagArg("watch", about="Watch the Run for state changes"),
        ],
        positionals=[
          @argparse.PositionArg("run", about="Saved Run ID", conflicts_with=[
            "run-id", "ref-file", "submission-ref-file",
          ]),
        ],
        options=[
          @argparse.OptionArg(
            "ref-file",
            about="Run or Checkpoint reference JSON file",
          ),
          @argparse.OptionArg(
            "submission-ref-file",
            about="Submission reference JSON file",
          ),
          @argparse.OptionArg(
            "run-id",
            about="Run ID (alternative to the positional Run)",
            conflicts_with=["run"],
          ),
          @argparse.OptionArg("until", about="State to wait for"),
          @argparse.OptionArg(
            "timeout",
            about="Watch timeout, for example 30s or 2m",
          ),
        ],
      ),
      @argparse.Command(
        "wait",
        about="Wait for a Run to reach the selected state",
        options=[
          @argparse.OptionArg(
            "ref-file",
            about="Run or Checkpoint reference JSON file",
            required=true,
          ),
          @argparse.OptionArg("until", about="State to wait for"),
          @argparse.OptionArg("since", about="Run revision to wait from"),
        ],
      ),
      @argparse.Command(
        "cancel",
        about="Request cancellation at an expected Run revision",
        flags=[
          @argparse.FlagArg(
            "json",
            about="Print the cancellation observation as JSON",
          ),
        ],
        groups=[
          @argparse.ArgGroup("cancellation-run", required=true, args=[
            "run", "ref-file",
          ]),
        ],
        positionals=[
          @argparse.PositionArg("run", about="Saved Local Run ID", conflicts_with=[
            "ref-file", "submission-ref-file", "cancel-id", "expected-revision",
            "operation-attempt-id",
          ]),
        ],
        options=[
          @argparse.OptionArg(
            "ref-file",
            about="Run or Checkpoint reference JSON file",
            requires=["cancel-id", "expected-revision", "operation-attempt-id"],
          ),
          @argparse.OptionArg(
            "submission-ref-file",
            about="Submission reference JSON file",
          ),
          @argparse.OptionArg("cancel-id", about="Cancellation request ID", requires=[
            "ref-file",
          ]),
          @argparse.OptionArg(
            "expected-revision",
            about="Expected current Run revision",
            requires=["ref-file"],
          ),
          @argparse.OptionArg(
            "operation-attempt-id",
            about="Operation attempt ID",
            requires=["ref-file"],
          ),
        ],
      ),
      @argparse.Command(
        "lookup-cancellation",
        about="Look up a cancellation request",
        options=[
          @argparse.OptionArg(
            "ref-file",
            about="Run or Checkpoint reference JSON file",
            required=true,
          ),
          @argparse.OptionArg(
            "submission-ref-file",
            about="Submission reference JSON file",
          ),
          @argparse.OptionArg(
            "cancel-id",
            about="Cancellation request ID",
            required=true,
          ),
          @argparse.OptionArg(
            "expected-revision",
            about="Expected current Run revision",
            required=true,
          ),
        ],
      ),
      @argparse.Command(
        "reconcile",
        about="Reconcile a Run with pending work",
        flags=[
          @argparse.FlagArg(
            "json",
            about="Print the reconciliation observation as JSON",
          ),
        ],
        groups=[
          @argparse.ArgGroup("reconciliation-run", required=true, args=[
            "run", "ref-file",
          ]),
        ],
        positionals=[
          @argparse.PositionArg("run", about="Saved Local Run ID", conflicts_with=[
            "ref-file",
          ]),
        ],
        options=[
          @argparse.OptionArg(
            "ref-file",
            about="Run or Checkpoint reference JSON file",
          ),
        ],
      ),
      @argparse.Command(
        "result",
        about="Read saved Result rows from a Run",
        flags=[
          @argparse.FlagArg(
            "json",
            about="Print the delivery response as JSON; requires --output or --deliver",
          ),
        ],
        groups=[
          @argparse.ArgGroup("result-run", required=true, args=[
            "run", "ref-file",
          ]),
        ],
        positionals=[
          @argparse.PositionArg("run", about="Saved Run ID", conflicts_with=[
            "ref-file",
          ]),
        ],
        options=[
          @argparse.OptionArg(
            "ref-file",
            about="Saved Remote Run reference JSON file",
            conflicts_with=["run"],
            requires=["attempt-id"],
          ),
          @argparse.OptionArg(
            "attempt-id",
            about="Remote Result delivery attempt ID",
            requires=["ref-file"],
          ),
          @argparse.OptionArg(
            "result",
            about="Name of the saved Result to read",
          ),
          @argparse.OptionArg(
            "format",
            about="Result format: json, jsonl, csv, or arrow (default: jsonl)",
          ),
          @argparse.OptionArg(
            "output",
            about="Write Result rows to a new file instead of stdout",
          ),
          @argparse.OptionArg(
            "deliver",
            about="Deliver a Result as result=format:file; repeat for multiple Results",
            action=Append,
          ),
          @argparse.OptionArg(
            "receipt",
            about="Write output verification receipts to a new file",
          ),
        ],
      ),
      @argparse.Command(
        "read",
        about="Read a named Result with a delivery attempt",
        options=[
          @argparse.OptionArg(
            "ref-file",
            about="Run or Checkpoint reference JSON file",
            required=true,
          ),
          @argparse.OptionArg(
            "submission-ref-file",
            about="Submission reference JSON file",
          ),
          @argparse.OptionArg("purpose", about="Result delivery purpose"),
          @argparse.OptionArg("format", about="Output format"),
          @argparse.OptionArg(
            "max-output-bytes",
            about="Maximum delivered output size in bytes",
          ),
          @argparse.OptionArg(
            "result-name",
            about="Name of the saved Result",
            required=true,
          ),
          @argparse.OptionArg(
            "attempt-id",
            about="Result delivery attempt ID",
            required=true,
          ),
        ],
      ),
      @argparse.Command(
        "delivery-attempt",
        about="Look up a Result delivery attempt",
        options=[
          @argparse.OptionArg(
            "ref-file",
            about="Run or Checkpoint reference JSON file",
            required=true,
          ),
          @argparse.OptionArg(
            "submission-ref-file",
            about="Submission reference JSON file",
          ),
          @argparse.OptionArg("purpose", about="Result delivery purpose"),
          @argparse.OptionArg(
            "result-name",
            about="Name of the saved Result",
            required=true,
          ),
          @argparse.OptionArg(
            "attempt-id",
            about="Result delivery attempt ID",
            required=true,
          ),
        ],
      ),
    ],
  )
}

///|
async fn execute(matches : @argparse.Matches) -> String raise ClientStop {
  normalize_native_query_arguments(matches)
  match required(matches, "mode") {
    "local" => {
      normalize_native_status_arguments(matches)
      normalize_native_result_arguments(matches)
      if remote_only_command(matches) {
        stop("OperationRequiresRemoteHost")
      }
      if matches.subcommand is Some(("resolve", _)) {
        stop("RemoteResolutionRequiresRemoteHost")
      }
      return execute_native_local(matches)
    }
    "remote" => {
      if matches.subcommand is Some(("approve", _)) ||
        matches.subcommand is Some(("reject", _)) {
        stop(
          "RemoteCheckpointSignerUnavailable; use resolve with the original signed answer",
        )
      }
      if matches.subcommand is Some(("adopt", _)) ||
        matches.subcommand is Some(("checkpoint-state", _)) ||
        matches.subcommand is Some(("lookup-preparation-grant", _)) ||
        matches.subcommand is Some(("lookup-preparation-raw", _)) {
        stop("operation requires an explicit Local configuration")
      }
    }
    _ => stop("unsupported Client mode")
  }
  if optional(matches, "state-dir") is Some(_) {
    stop("Local installation directory is unavailable in Remote mode")
  }
  if matches.subcommand is Some((operation, child)) &&
    local_quick_query_requested(operation, child) {
    stop("QuickQueryRequiresLocalHost")
  }
  if optional(matches, "input-root") is Some(_) {
    stop("Local document root is unavailable in Remote mode")
  }
  if matches.subcommand is Some(("status", child)) &&
    (
      optional(child, "run-id") is Some(_) ||
      optional(child, "submission-ref-file") is Some(_)
    ) {
    stop("Original Local status selection is unavailable in Remote mode")
  }
  if matches.subcommand is Some((operation, child)) &&
    (
      operation == "lookup-cancellation" ||
      operation == "cancel" ||
      operation == "delivery-attempt" ||
      operation == "read"
    ) &&
    optional(child, "submission-ref-file") is Some(_) {
    stop("Original Local submission binding is unavailable in Remote mode")
  }
  if matches.subcommand is Some(("delivery-attempt", child)) &&
    optional(child, "purpose") is Some(_) {
    stop("Explicit Local delivery purpose is unavailable in Remote mode")
  }
  if matches.subcommand is Some(("read", child)) {
    for name in ["purpose", "format", "max-output-bytes"] {
      if optional(child, name) is Some(_) {
        stop("Explicit Local read options are unavailable in Remote mode")
      }
    }
  }
  let endpoint = endpoint_url(required(matches, "endpoint"))
  let request_max = positive_int(
    required(matches, "max-request-bytes"),
    "max-request-bytes",
  )
  let response_max = positive_int(
    required(matches, "max-response-bytes"),
    "max-response-bytes",
  )
  if request_max > 1048576 || response_max > 16777216 {
    stop("Client transport limit exceeds supported maximum")
  }
  let root = required(matches, "connection-root")
  let connection = json_file(root, required(matches, "connection-file"), 8192L)
  if !wire_connection_shape(connection) {
    stop("invalid Client connection")
  }
  let token = match
    @files.read_bounded_text_file(
      required(matches, "token-root"),
      required(matches, "token-file"),
      8192L,
      trim_newline=true,
    ) {
    Ok(value) if !value.is_empty() &&
      !value.contains("\n") &&
      !value.contains("\r") &&
      !value.contains(" ") => value
    _ => stop("invalid Client credential file")
  }
  guard matches.subcommand is Some((operation, child)) else {
    stop("missing Client operation")
  }
  let selected = prepare_remote_cli_command(
    matches, operation, child, root, connection, request_max, response_max,
  )
  let request_operation = if operation == "run" { "aql" } else { operation }
  let body = match selected {
    Some(command) => command.body
    None =>
      request_body(request_operation, child, root, connection, request_max)
  }
  let connect_body = request_body(
    "connect", child, root, connection, request_max,
  )
  let transport = begin_remote_http_transport(matches, response_max)
  defer transport.finish_compatibility()
  let named = optional(child, "request-name") is Some(_)
  let route = match request_operation {
    "aql" | "start" =>
      if named {
        "submit-named-intent"
      } else {
        "submit-intent"
      }
    _ => operation
  }
  let submitting = route == "submit-intent" || named
  let headers : Array[@http.NativeHttpHeader] = [
    { name: "authorization", value: "Bearer " + token, },
    { name: "content-type", value: "application/json", },
  ]
  let negotiation = transport.post(
    endpoint + "actql/client/0.1/connect",
    headers,
    connect_body,
  )
  let profile = match negotiation {
    Some(value) if value.status >= 200 && value.status < 300 => {
      let text = @utf8.decode(value.body) catch {
        _ => stop("invalid Client Host profile")
      }
      let confirmed = confirmed_profile(text, connection)
      if operation == "connect" {
        return text
      }
      confirmed
    }
    Some(value) => stop("ClientHostHTTP" + value.status.to_string())
    None => stop("ClientTransportUnknown")
  }
  if operation == "new-submission" || submitting {
    guard profile is Object(fields) &&
      fields.get("submissionEpoch") is Some(epoch) else {
      stop("SubmissionEpochUnavailable")
    }
    if operation == "new-submission" {
      let reference = Json::object(
        Map([
          ("epoch", epoch),
          ("nonce", Json::string(required(child, "request-id"))),
        ]),
      )
      if !valid_submission_ref(reference) {
        stop("InvalidSubmissionRef")
      }
      return encode_request_json(reference, response_max)
    }
  }
  let remote : RemoteCliHost = {
    transport,
    endpoint,
    headers,
    connection,
    request_max,
    response_max,
  }
  if selected is Some(command) {
    return remote.execute_command(command, child)
  }
  let reply = remote.exchange(route, body, child, submitting~, named~)
  if operation == "run" {
    return remote.finish_run(child, reply, named)
  }
  reply
}

///|
fn RemoteCliHost::exchange(
  self : Self,
  route : String,
  body : Bytes,
  child : @argparse.Matches,
  submitting~ : Bool = false,
  named~ : Bool = false,
  result_format~ : String = "jsonl",
  read_attempt~ : String? = None,
  public_errors~ : Bool = false,
) -> String raise ClientStop {
  let { transport, endpoint, headers, connection, response_max, .. } = self
  let attempt_id = if route == "read" {
    read_attempt.unwrap_or_else(() => required(child, "attempt-id"))
  } else {
    ""
  }
  let response = transport.post(
    endpoint + "actql/client/0.1/" + route,
    headers,
    body,
  )
  let result = match response {
    Some(value) => value
    None if submitting =>
      stop(
        "SubmissionUnknown submission-ref-file=" +
        required(child, "submission-ref-file"),
      )
    None if route == "read" =>
      stop("ResultReadUnknown attempt-id=" + attempt_id)
    None if route == "cancel" => stop(cancellation_unknown(body))
    None if route == "resolve" => stop("ResolutionUnknown")
    None => stop("ClientTransportUnknown")
  }
  if !@client_sdk.host_http_response_succeeded(result.status) {
    if submitting || route == "read" {
      match
        @client_sdk.classify_host_http_failure(
          route,
          result.status,
          remote_reply_code(result.body),
        ) {
        @client_sdk.Refused(code) if submitting &&
          @client_sdk.host_operation_is_submission(route) => stop(code)
        @client_sdk.OwnedReadRefusal(code) => stop(code)
        @client_sdk.Refused("ClientConnectionDenied") if route == "read" &&
          result.status == 403 =>
          stop("ClientConnectionDenied attempt-id=" + attempt_id)
        _ => ()
      }
    }
    if submitting {
      stop(
        "SubmissionUnknown submission-ref-file=" +
        required(child, "submission-ref-file"),
      )
    }
    if route == "read" {
      stop("ResultReadUnknown attempt-id=" + attempt_id)
    }
    if route == "cancel" && result.status >= 500 {
      stop(cancellation_unknown(body))
    }
    if route == "resolve" && result.status >= 500 {
      stop("ResolutionUnknown")
    }
    if public_errors && remote_reply_code(result.body) is Some(code) {
      stop(code)
    }
    stop("ClientHostHTTP" + result.status.to_string())
  }
  let text = @utf8.decode(result.body) catch {
    _ =>
      if submitting {
        stop(
          "SubmissionUnknown submission-ref-file=" +
          required(child, "submission-ref-file"),
        )
      } else if route == "read" {
        stop("ResultReadUnknown attempt-id=" + attempt_id)
      } else if route == "cancel" {
        stop(cancellation_unknown(body))
      } else if route == "resolve" {
        stop("ResolutionUnknown")
      } else {
        stop("invalid UTF-8 Host response")
      }
  }
  if submitting || route == "lookup-submission" {
    let invalid = (if submitting {
        "SubmissionUnknown"
      } else {
        "InvalidHostSubmissionLookup"
      }) +
      " submission-ref-file=" +
      required(child, "submission-ref-file")
    if @source.parse_json_bytes_preserving(result.body, {
        max_input_bytes: response_max,
        max_nodes: 8192,
        max_depth: 32,
      })
      is Err(_) {
      stop(invalid)
    }
    let outcome = @json.parse(text) catch { _ => stop(invalid) }
    if named {
      if !valid_named_submission_reply(outcome, body, connection) {
        stop(invalid)
      }
      return text
    }
    if !valid_submission_reply(
        outcome,
        body,
        connection,
        route == "lookup-submission",
      ) {
      stop(invalid)
    }
    if route == "submit-intent" && outcome is Object(attempt) {
      guard attempt.get("outcome") is Some(Object(fields)) else {
        // A typed refusal or conflict is this invocation's result, not a
        // durable receipt or an inferred permission to resubmit.
        return text
      }
      match json_text(fields, "kind") {
        Some("ready") =>
          return encode_request_json(fields["admission"], response_max)
        Some("held") => return encode_request_json(fields["held"], response_max)
        Some("not_accepted") | Some("preparation_failed") => {
          guard fields.get("problem") is Some(Object(problem)) &&
            json_text(problem, "code") is Some(code) else {
            stop("InvalidHostSubmissionOutcome")
          }
          stop(code)
        }
        _ =>
          stop(
            "SubmissionPreparing submission-ref-file=" +
            required(child, "submission-ref-file"),
          )
      }
    }
    return text
  }
  if route == "resolve" {
    verify_remote_resolution_reply(body, result.body, text, response_max)
    return text
  }
  if route == "attach" && !admitted_run(text, connection) {
    stop("InvalidHostAdmission")
  }
  if route == "attach" && !attached_reference_matches(body, text) {
    stop("ForeignHostAdmission")
  }
  if (route == "cancel" || route == "lookup-cancellation") &&
    @source.parse_json(text, {
      max_input_bytes: response_max,
      max_nodes: 128,
      max_depth: 8,
    })
    is Err(_) {
    stop("InvalidHostCancellation " + cancellation_unknown(body))
  }
  if route == "read" {
    if result_format != "jsonl" {
      if text.is_empty() ||
        (
          result_format == "json" &&
          (@json.parse(text) catch { _ => Json::null() }) is Null
        ) {
        stop("IncompleteResultStream attempt-id=" + attempt_id)
      }
      return text
    }
    if !text.has_suffix("\u{1e}") {
      stop("IncompleteResultStream attempt-id=" + attempt_id)
    }
    text[:text.length() - 1].to_owned()
  } else {
    let value = @json.parse(text) catch {
      _ =>
        if route == "cancel" || route == "lookup-cancellation" {
          stop("InvalidHostCancellation " + cancellation_unknown(body))
        } else {
          stop("invalid JSON Host response")
        }
    }
    if (route == "cancel" || route == "lookup-cancellation") &&
      !valid_cancellation_reply(value, body, route == "lookup-cancellation") {
      stop("InvalidHostCancellation " + cancellation_unknown(body))
    }
    if route == "lookup-request" &&
      !wire_request_lookup(value, required(child, "request-id")) {
      stop("InvalidHostRequestLookup")
    }
    if route == "delivery-attempt" &&
      !valid_attempt_lookup(value, body, response_max) {
      stop("InvalidHostAttemptLookup")
    }
    text
  }
}

///|
#borrow(bytes)
extern "C" fn report_failure_ffi(bytes : Bytes, length : Int32) -> Unit = "actql_native_client_report_failure"

///|
extern "C" fn exit_failure_ffi() -> Unit = "actql_native_client_exit_failure"

///|
extern "C" fn exit_argument_failure_ffi() -> Unit = "actql_native_client_exit_argument_failure"

///|
// Keep the selected reply and UTF8 alias inside this invocation action. Actual
// domain retirement after this return still checks all original escaped users.
async fn execute_and_write_native_reply(
  matches : @argparse.Matches,
  pending_reply : Ref[String?],
  pending_run_reply~ : Ref[LocalRunReply?] = Ref(None),
) -> Unit raise ClientStop {
  native_timing_begin(1)
  defer native_timing_end(1)
  local_command_diagnostic_reset()
  command_diagnostic_json.val = local_command_json_selected(matches)
  command_check_invalid_exit.val = false
  command_result_delivery_failed.val = false
  command_run_completion.val = if matches.subcommand is Some(("run", _)) {
    PendingRun
  } else {
    OtherCommand
  }
  // This fixed query reports implementation only, before any project/runtime
  // selection, file acquisition, Account, Store or signing preparation.
  if matches.subcommand is Some(("project-init-support", _)) {
    pending_reply.val = Some(local_project_init_support())
    return
  }
  // Language discovery returns the registered Program schema, without project
  // selection, installation IO, a Host or a Run. Main owns stdout/flush errors.
  if matches.subcommand is Some(("schema", _)) {
    pending_reply.val = Some(generated_program_schema())
    return
  }
  if matches.subcommand is Some(("connector", child)) {
    pending_reply.val = Some(local_connector_package_command(child))
    return
  }
  // Integrity verification reads explicit files and does not acquire a Host,
  // resolve a project, create an installation or grant payload access.
  if matches.subcommand is Some(("verify", child)) {
    pending_reply.val = Some(local_verify_output_command(child))
    return
  }
  // The same carrier is registered before the first project/runtime/Store IO.
  // Help/version and parse errors have already terminated without acquisition.
  prepare_native_command_invocation(
    matches,
    publication_snapshot_bytes=local_command_default_publication_snapshot(
      matches,
    ),
  )
  let selected = execute_native_project_selection(matches)
  let value = match selected {
    Ok(value) => value
    Err(original) => {
      ignore(original.issue())
      if original.retry_cleanup() is Err(_) {
        stop("ProjectConfigurationReadCleanupPending")
      } else {
        stop("ProjectConfigurationReadUnavailable")
      }
    }
  }
  if local_payload_already_streamed(matches) {
    return
  }
  if command_preparation_invocation.val is Some(original) {
    if original.remote_http is Some(_) {
      // Remote response parsing uses only detached DATA. Main publishes
      // it only after the original HTTP child and Read close.
      pending_reply.val = Some(value)
      return
    }
    // Static metadata is copied only after leaving its original Read. Keep the
    // same physical carrier and all aliases until main confirms every cleanup;
    // a partial close must never publish an adoption/check success beforehand.
    command_preparation_result(original.leave())
    if original.journal_read_open ||
      pending_reply.val is Some(_) ||
      value.length() > 1048576 {
      stop("LocalCommandReplyUnavailable")
    }
    pending_reply.val = Some(command_control_copy_text(value))
    if original.run_reply is Some(reply) {
      pending_run_reply.val = Some(reply)
      original.run_reply = None
    } else if matches.subcommand is Some(("run", child)) {
      pending_run_reply.val = Some(
        if child.flags.get("json").unwrap_or(false) {
          RunJson
        } else {
          RunHuman
        },
      )
    }
    // The real command-control copy now owns reporting. Cut the original
    // Read/Request payload alias before its physical child cleanup, keeping
    // the original cleanup/primary records and independently backed copy.
    original.reply_outcome = None
    return
  }
  let reply = if native_remote_raw_reply(matches) ||
    matches.subcommand is Some(("read", _)) {
    value
  } else {
    value + "\n"
  }
  let bytes = @utf8.encode(reply)
  if !write_stdout_ffi(bytes, bytes.length()) {
    stop("stdout write failed")
  }
}

///|
extern "C" fn capture_native_cli_sigpipe() -> Bool = "actql_native_client_capture_sigpipe"

///|
extern "C" fn restore_native_cli_sigpipe() -> Bool = "actql_native_client_restore_sigpipe"

///|
let native_cli_sigpipe_captured : Ref[Bool] = Ref(false)

///|
fn init {
  native_cli_sigpipe_captured.val = capture_native_cli_sigpipe()
  // The command's existing watch owns SIGINT and SIGTERM.
  @signal.set_global_cancellation_signals([])
}

///|
async fn main {
  if !native_cli_sigpipe_captured.val || !restore_native_cli_sigpipe() {
    fail_command("NativeCommandSignalSetupUnavailable")
  }
  native_timing_begin(0)
  local_command_diagnostic_reset()
  // Bound and retain ordinary process input before constructing the parser.
  // No pre-main provenance or private libc state is required.
  // These selected Darwin input ceilings include argv0 and terminal bytes;
  // they are not the initial-control or physical-capacity admission itself.
  // Help/version and argument failure acquire no Host/Root/Read resources.
  let selected_arguments = match
    command_preargument_bound(1048576, 1048576, 1048576, 8192) {
    Ok(selected) => selected
    Err(_) => {
      fail_command("LocalCommandArgumentsUnavailable")
      abort("native Client original argument failure")
    }
  }
  command_capture_native_entry()
  let control = parse_native_initial_command(selected_arguments) catch {
    NativeCommandArgumentStop(message) => {
      let bytes = @utf8.encode(
        local_command_diagnostic_text(
          "ACTQL_E_ARGUMENT_INVALID",
          message,
          command_diagnostic_json.val,
        ),
      )
      report_failure_ffi(bytes, bytes.length())
      exit_argument_failure_ffi()
      abort("native Client argument failure")
    }
    error => {
      fail_command(error.to_string())
      abort("native Client argument failure")
    }
  }
  native_timing_end(0)
  // At most one bounded UTF-16 metadata copy escapes into initial control.
  // It overlaps the retained Read original until actual child cleanup ACKs.
  let pending_reply : Ref[String?] = Ref(None)
  let pending_run_reply : Ref[LocalRunReply?] = Ref(None)
  let failed = try {
    control.consume_matches(matches => {
      execute_and_write_native_reply(matches, pending_reply, pending_run_reply~)
    })
    false
  } catch {
    ClientStop(message) => {
      let bytes = @utf8.encode(
        local_command_failure_text(
          message,
          command_diagnostic_json.val,
          primary=command_preparation_invocation.val.bind(value => value.primary),
        ),
      )
      report_failure_ffi(bytes, bytes.length())
      if command_preparation_invocation.val is Some(original) {
        // The failure is already reported. Release the diagnostic aliases
        // before their original Read and its physical children are returned.
        original.primary = None
        original.reply_outcome = None
      }
      true
    }
  }
  // stdout/flush, Library, component, context/domain/map, Host and FD retirement
  // are separate facts. An output or process exit never substitutes for ACK.
  // The published Run's stop Write runs during cleanup. Keep only its observed DATA
  // after that Read returns, and publish it after the remaining cleanup ACKs.
  let confirmed_published_stop : Ref[LocalStoppedRunReply?] = Ref(None)
  let observe_published_stop : ((LocalStoppedRunReply) -> Unit)? = pending_run_reply.val.map(_ => {
      run => {
        confirmed_published_stop.val = Some({
          delivery_run_id: run.delivery_run_id.map(command_control_copy_text),
          wire: command_control_copy_text(run.wire),
        })
      }
    },
  )
  native_timing_begin(5)
  let (pending_jsonl, command_cleanup) = @async.protect_from_cancel(() => {
    if local_finish_output_verification() is Err(_) {
      fail_cleanup_command("OutputVerificationCleanupPending")
    }
    if local_finish_result_receipt() is Err(_) {
      fail_cleanup_command("ResultReceiptCleanupPending")
    }
    let pending_jsonl = command_preparation_invocation.val
      .bind(original => original.remote_http)
      .map(remote => remote.raw_reply)
      .unwrap_or(false)
    let command_cleanup = local_finish_command_preparation(
      observe_published_stop~,
    )
    (pending_jsonl, command_cleanup)
  })
  native_timing_end(5)
  if command_cleanup is Err(issue) {
    let stage = match command_preparation_invocation.val {
      Some(original) => original.cleanup_stage
      None => "original-retained"
    }
    let observed = match (issue, command_preparation_invocation.val) {
      (CommandPair(@initial_arena.Read(_)), Some(original)) =>
        original.cleanup_read_observation()
      _ => ""
    }
    fail_cleanup_command(
      local_command_recovery_failure(
        "LocalCommandPreparationCleanupPending: " +
        stage +
        ": " +
        command_preparation_cleanup_kind(issue) +
        observed +
        " cause=" +
        command_preparation_cleanup_cause(issue),
      ),
    )
  }
  if failed {
    exit_failure_ffi()
  }
  if pending_reply.val is Some(body) {
    let body = local_run_reply_after_cleanup(
      pending_run_reply.val,
      body,
      confirmed_published_stop.val,
    ) catch {
      ClientStop(issue) => {
        fail_command(issue)
        abort("native Client Run presentation failure")
      }
    }
    let bytes = @utf8.encode(if pending_jsonl { body } else { body + "\n" })
    if !write_stdout_ffi(bytes, bytes.length()) {
      fail_command("stdout write failed")
    }
    pending_reply.val = None
  }
  command_initial_control_keep_alive(control)
  // The report has already been written/flushed and all original child
  // cleanup has acknowledged.
  if command_run_completion.val is FailedRun(diagnostic) {
    if diagnostic is Some(message) {
      let bytes = @utf8.encode(message)
      report_failure_ffi(bytes, bytes.length())
    }
    exit_failure_ffi()
  }
  if command_check_invalid_exit.val || command_result_delivery_failed.val {
    exit_failure_ffi()
  }
}
