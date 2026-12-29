///|
// These are bounded response DATA. Neither encoding an accepted original nor
// echoing an attempt is a physical COMMIT, stop or cleanup acknowledgment.
fn cancellation_response_reference(
  writer : @encode.Writer,
  identity : ClientCancellationIdentity,
  operation : Bool,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  @encode.key(writer, "namespaceId")
  @encode.string_value(writer, identity.namespace_id)
  @encode.key(writer, "authorityScopeCid")
  @encode.string_value(writer, identity.authority_scope_cid)
  @encode.key(writer, "runDefinitionCid")
  @encode.string_value(writer, identity.run_definition_cid)
  if operation {
    @encode.key(writer, "cancelId")
    @encode.string_value(writer, identity.cancel_id)
    @encode.key(writer, "expectedRevision")
    @encode.number_value(writer, identity.expected_revision.to_double())
  }
  @encode.end_object(writer)
}

///|
fn cancellation_response_attempt(
  writer : @encode.Writer,
  attempt_id : String,
) -> Unit raise @encode.EncodeFailure {
  @encode.key(writer, "attemptRef")
  @encode.begin_object(writer)
  @encode.key(writer, "operation")
  @encode.string_value(writer, "cancel")
  @encode.key(writer, "attemptId")
  @encode.string_value(writer, attempt_id)
  @encode.end_object(writer)
}

///|
fn cancellation_receipt_kind(action : ClientRunCancellationAction) -> String {
  match action {
    AcceptCancellation => "accepted"
    AlreadyRequested => "already_requested"
    AlreadyTerminal => "already_terminal"
  }
}

///|
pub fn client_cancellation_attempt_kind(
  action : ClientRunCancellationAction,
) -> String {
  if action == AcceptCancellation {
    "accepted"
  } else {
    "already_satisfied"
  }
}

///|
fn cancellation_response_record(
  writer : @encode.Writer,
  original : ClientCancellationJournalEncoding,
) -> Unit raise @encode.EncodeFailure {
  @encode.key(writer, "cancellation")
  @encode.begin_object(writer)
  @encode.key(writer, "ref")
  cancellation_response_reference(writer, original.identity, false)
  @encode.key(writer, "cancelRef")
  cancellation_response_reference(writer, original.identity, true)
  @encode.key(writer, "kind")
  @encode.string_value(writer, cancellation_receipt_kind(original.action))
  @encode.key(writer, "revision")
  @encode.number_value(writer, original.observed_revision.to_double())
  @encode.end_object(writer)
}

///|
/// The existing immutable cancellation lookup returns only its retained record.
pub fn client_cancellation_lookup_wire(
  original : ClientCancellationJournalEncoding,
) -> String? {
  guard original.observed_revision >= 0L &&
    original.observed_revision <= 2147483647L else {
    return None
  }
  let writer = @encode.writer(8192, 40, 5) catch { _ => return None }
  try {
    @encode.begin_object(writer)
    @encode.key(writer, "kind")
    @encode.string_value(writer, "found")
    cancellation_response_record(writer, original)
    @encode.end_object(writer)
    Some(@encode.finish(writer))
  } catch {
    _ => None
  }
}

///|
pub fn client_cancellation_references(
  identity : ClientCancellationIdentity,
) -> (Json, Json) {
  let run_ref : Map[String, Json] = {
    "namespaceId": Json::string(identity.namespace_id),
    "authorityScopeCid": Json::string(identity.authority_scope_cid),
    "runDefinitionCid": Json::string(identity.run_definition_cid),
  }
  let cancel_ref = run_ref.copy()
  cancel_ref["cancelId"] = Json::string(identity.cancel_id)
  cancel_ref["expectedRevision"] = @json.to_json(identity.expected_revision)
  (Json::object(run_ref), Json::object(cancel_ref))
}

///|
fn cancellation_unknown_lookup_wire(
  identity : ClientCancellationIdentity,
) -> String {
  let (_, cancel_ref) = client_cancellation_references(identity)
  let view : Json = { "kind": "unknown", "cancelRef": cancel_ref }
  view.stringify()
}

///|
/// Project unresolved history for an already selected cancellation Run.
pub fn client_cancellation_unknown_lookup_wire(
  namespace_id : String,
  authority_scope_cid : String,
  run_definition_cid : String,
  cancel_id : String,
  expected_revision : Int32,
) -> String {
  cancellation_unknown_lookup_wire({
    namespace_id,
    authority_scope_cid,
    run_definition_cid,
    cancel_id,
    expected_revision,
  })
}

///|
/// Read-only cancellation evidence for the Native command presentation.
pub fn client_cancellation_observation_fields(
  reference : Json,
  cancel_ref : Json,
  kind : String,
  observed : ClientCancellationJournalEncoding?,
) -> Map[String, Json] {
  let fields : Map[String, Json] = {
    "kind": Json::string(kind),
    "ref": reference,
    "cancelRef": cancel_ref,
  }
  match observed {
    None => fields["history"] = Json::string("unresolved")
    Some(record) => {
      fields["history"] = Json::string("retained")
      fields["action"] = Json::string(
        match record.action {
          AcceptCancellation => "accepted"
          AlreadyRequested => "already_requested"
          AlreadyTerminal => "already_terminal"
        },
      )
      fields["recordedControlRevision"] = Json::string(
        record.observed_revision.to_string(),
      )
    }
  }
  fields
}

///|
/// Match the existing Host attempt envelope. Replaying an accepted original
/// remains accepted; it never becomes another recorded operation or stop.
pub fn client_cancellation_attempt_wire(
  original : ClientCancellationJournalEncoding,
  attempt_id : String,
) -> String? {
  if !valid_client_cancellation_text(attempt_id) ||
    original.observed_revision < 0L ||
    original.observed_revision > 2147483647L {
    return None
  }
  let requested = prepare_client_cancellation_identity(
    original.namespace_id,
    client_request_authority_scope_cid(original.request),
    original.cancel_id,
    original.definition,
    original.expected_revision,
  ).to_option()
  guard requested is Some(requested) &&
    client_cancellation_identity_relation(requested, original.identity) ==
    SameOperation else {
    return None
  }
  let writer = @encode.writer(8192, 40, 5) catch { _ => return None }
  try {
    @encode.begin_object(writer)
    @encode.key(writer, "kind")
    @encode.string_value(
      writer,
      client_cancellation_attempt_kind(original.action),
    )
    cancellation_response_attempt(writer, attempt_id)
    cancellation_response_record(writer, original)
    @encode.end_object(writer)
    Some(@encode.finish(writer))
  } catch {
    _ => None
  }
}

///|
pub const CLIENT_CANCELLATION_ATTEMPT_UNCONSUMED : String = "attempt_uncommitted_unconsumed"

///|
pub fn client_cancellation_attempt_rejection_kind(reason : String) -> String? {
  match reason {
    "authorization" | "admission_capacity" => Some("refused")
    "intent" | "control_revision" => Some("conflict")
    _ => None
  }
}

///|
/// Only a known pre-write decision has this closed refusal envelope. An I/O,
/// custody, encoding or COMMIT error is never converted to non-consumption.
pub fn[E] client_cancellation_rejection_wire(
  requested : ClientCancellationIdentity,
  attempt_id : String,
  issue : ClientCancellationJournalOperationIssue[E],
) -> String? {
  if !valid_client_cancellation_text(attempt_id) {
    return None
  }
  let reason = match issue {
    CapacityExceeded => "admission_capacity"
    AuthorizationDenied | Operation(AuthorizationDenied) => "authorization"
    ChangedIntent | Operation(ChangedIntent) | Operation(DifferentOperation) =>
      "intent"
    Operation(RevisionConflict) => "control_revision"
    _ => return None
  }
  guard client_cancellation_attempt_rejection_kind(reason) is Some(kind) else {
    return None
  }
  let writer = @encode.writer(8192, 32, 4) catch { _ => return None }
  try {
    @encode.begin_object(writer)
    @encode.key(writer, "kind")
    @encode.string_value(writer, kind)
    cancellation_response_attempt(writer, attempt_id)
    @encode.key(writer, "reason")
    @encode.string_value(writer, reason)
    if kind == "refused" {
      @encode.key(writer, "guarantee")
      @encode.string_value(writer, CLIENT_CANCELLATION_ATTEMPT_UNCONSUMED)
    }
    @encode.key(writer, "cancelRef")
    cancellation_response_reference(writer, requested, true)
    @encode.end_object(writer)
    Some(@encode.finish(writer))
  } catch {
    _ => None
  }
}

///|
/// Echo the attempted reference after a confirmed refusal before Run selection.
/// The echoed reference does not attest that the supplied Run exists.
pub fn client_cancellation_authorization_refusal_wire(
  namespace_id : String,
  authority_scope_cid : String,
  run_definition_cid : String,
  cancel_id : String,
  expected_revision : Int32,
  attempt_id : String,
) -> String? {
  guard valid_client_cancellation_text(namespace_id) &&
    valid_client_request_cid(authority_scope_cid) &&
    valid_client_request_cid(run_definition_cid) &&
    valid_client_cancellation_text(cancel_id) &&
    expected_revision >= 0 else {
    return None
  }
  let reason : ClientCancellationJournalOperationIssue[Unit] = AuthorizationDenied
  client_cancellation_rejection_wire(
    {
      namespace_id,
      authority_scope_cid,
      run_definition_cid,
      cancel_id,
      expected_revision,
    },
    attempt_id,
    reason,
  )
}
