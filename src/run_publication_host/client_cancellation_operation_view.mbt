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
pub fn parse_client_cancellation_receipt_kind(
  kind : String,
) -> ClientRunCancellationAction? {
  match kind {
    "accepted" => Some(AcceptCancellation)
    "already_requested" => Some(AlreadyRequested)
    "already_terminal" => Some(AlreadyTerminal)
    _ => None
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
fn retained_cancellation_receipt_wire(
  run_ref : Json,
  cancel_ref : Json,
  action : ClientRunCancellationAction,
  revision : Int32,
) -> String raise {
  let expected : Json = {
    "cancelRef": cancel_ref,
    "kind": cancellation_receipt_kind(action),
    "ref": run_ref,
    "revision": revision,
  }
  let canonical = @canonical.from_json(expected, 40, 4, 4096)
  @canonical.stringify_value(canonical, 4096, 40, 4)
}

///|
/// Read the receipt columns of the retained Request Journal under the owner's
/// current Run snapshot. The saved receipt remains a data observation.
pub fn read_retained_client_cancellation_lookup_wire(
  identity : ClientCancellationIdentity,
  intent_cid : String,
  outcome_wire : String?,
  outcome_cid : String?,
  current_revision : Int32,
  cancellation_requested : Bool,
) -> String? {
  guard intent_cid == client_cancellation_intent_cid(identity) else {
    return None
  }
  let (run_ref, cancel_ref) = client_cancellation_references(identity)
  try {
    match (outcome_wire, outcome_cid) {
      (None, None) => Some(cancellation_unknown_lookup_wire(identity))
      (Some(wire), Some(cid)) if wire.length() <= 4096 => {
        let bytes = @utf8.encode(wire)
        guard bytes.length() <= 4096 &&
          cid == "sha256:" + @sha.hex(bytes) &&
          @json.parse(wire, reject_duplicate_keys=true) is Object(fields) &&
          fields.get("kind") is Some(String(kind)) &&
          parse_client_cancellation_receipt_kind(kind) is Some(action) &&
          fields.get("revision") is Some(Number(revision, ..)) &&
          revision >= identity.expected_revision.to_double() &&
          revision <= current_revision.to_double() &&
          revision == revision.to_int().to_double() else {
          return None
        }
        guard (match action {
          AcceptCancellation =>
            cancellation_requested &&
            revision > identity.expected_revision.to_double()
          AlreadyRequested => cancellation_requested
          AlreadyTerminal => true
        }) else {
          return None
        }
        // An exact comparison with the closed receipt also checks both refs,
        // the canonical spelling and the absence of any extra members.
        guard retained_cancellation_receipt_wire(
            run_ref,
            cancel_ref,
            action,
            revision.to_int(),
          ) ==
          wire else {
          return None
        }
        Some("{\"kind\":\"found\",\"cancellation\":" + wire + "}")
      }
      _ => None
    }
  } catch {
    _ => None
  }
}

///|
struct ClientRetainedCancellationWrite {
  identity : ClientCancellationIdentity
  action : ClientRunCancellationAction
  revision : Int32
}

///|
/// Select the final write against the owner's current Run in its commit
/// transaction. The initial operation and any Model fence precede this plan.
pub fn prepare_client_retained_cancellation_write(
  identity : ClientCancellationIdentity,
  run_definition : @publication.PublicationContract,
  current_revision : Int32,
  current_authorization : Bool,
  terminal_observed : Bool,
  cancellation_requested : Bool,
) -> Result[ClientRetainedCancellationWrite, ClientCancellationOperationIssue] {
  let action = match
    prepare_client_run_cancellation(
      run_definition,
      identity.run_definition_cid,
      current_authorization,
      terminal_observed,
      cancellation_requested,
    ) {
    Ok(action) => action
    Err(AuthorizationDenied) => return Err(AuthorizationDenied)
    Err(_) => return Err(ForeignRunDefinition)
  }
  if action == AcceptCancellation && current_revision == 2147483647 {
    return Err(RevisionConflict)
  }
  let revision = current_revision +
    (if action == AcceptCancellation { 1 } else { 0 })
  Ok({ identity, action, revision, })
}

///|
pub fn client_retained_cancellation_write_advances(
  plan : ClientRetainedCancellationWrite,
) -> Bool {
  plan.action == AcceptCancellation
}

///|
/// The legacy SQLite receipt columns have their own established byte format.
pub fn encode_client_retained_cancellation_write(
  plan : ClientRetainedCancellationWrite,
) -> (String, String)? {
  let (run_ref, cancel_ref) = client_cancellation_references(plan.identity)
  let wire = retained_cancellation_receipt_wire(
    run_ref,
    cancel_ref,
    plan.action,
    plan.revision,
  ) catch {
    _ => return None
  }
  Some((wire, "sha256:" + @sha.hex(@utf8.encode(wire))))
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
