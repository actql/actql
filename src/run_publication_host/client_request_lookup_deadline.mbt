///|
const CLIENT_REQUEST_LOOKUP_DEADLINE_NAMESPACE : String = "client_request_lookup_deadlines"

///|
// Two SHA-256 CIDs, two newline separators, and the canonical UTC instant.
const CLIENT_REQUEST_LOOKUP_DEADLINE_BODY_BYTES : Int32 = 168

///|
fn client_request_lookup_deadline_body(
  reference : ClientSubmissionReferenceRecord,
  definition_cid : String,
  expires_at : String,
) -> Bytes {
  let reference_cid = "sha256:" +
    @sha.hex(@utf8.encode(client_submission_reference_record_wire(reference)))
  @utf8.encode(reference_cid + "\n" + definition_cid + "\n" + expires_at)
}

///|
fn client_request_lookup_expires_at(observed_at : String) -> String? {
  @values.timestamp_epoch_milliseconds(observed_at).bind(at => {
    @values.epoch_milliseconds_timestamp(at + 604800000L)
  })
}

///|
pub fn prepare_client_request_lookup_deadline(
  reference : ClientSubmissionReferenceRecord,
  request : ClientRequestIdentity,
  definition_cid : String,
  observed_at : String,
  fund : (Int32, Int32, Int32) -> Result[Unit, ClientJournalEncodingIssue],
) -> Result[ClientJournalPhysicalMutation, ClientJournalEncodingIssue] {
  guard client_request_lookup_expires_at(observed_at) is Some(expires_at) else {
    return Err(Encoding)
  }
  match fund(CLIENT_REQUEST_LOOKUP_DEADLINE_BODY_BYTES, 1, 0) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  Ok({
    target: {
      namespace_name: CLIENT_REQUEST_LOOKUP_DEADLINE_NAMESPACE,
      key: client_request_scope_cid(request),
    },
    expected_revision: None,
    body: client_request_lookup_deadline_body(
      reference, definition_cid, expires_at,
    ),
  })
}

///|
/// Resolve an already accepted request in one current, authorized Journal
/// Read. An older accepted Run with no observed deadline has unknown history.
pub fn[E] read_client_request_lookup_deadline(
  namespace_id : String,
  authority_scope_cid : String,
  caller_request_id : String,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  fund_submission : (ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  fund_run : (ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  custody_lost : E,
  expected_intent~ : String? = None,
) -> Result[(String, String)?, E] {
  let scope = match
    @request_scope.prepare_logical_request_scope(
      authority_scope_cid, caller_request_id, 256,
    ) {
    Ok(value) => value
    Err(InvalidCallerRequest) => return Ok(None)
    Err(_) => return Err(custody_lost)
  }
  let key = @request_scope.logical_request_scope_cid(scope)
  let deadline = match
    read(
      CLIENT_REQUEST_LOOKUP_DEADLINE_NAMESPACE,
      key,
      CLIENT_REQUEST_LOOKUP_DEADLINE_BODY_BYTES.to_int64(),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let run_row = match
    read("client_runs", key, CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64()) {
    Ok(None) if deadline is None => return Ok(None)
    Ok(Some(row)) if row.key == key => row
    Err(issue) => return Err(issue)
    _ => return Err(custody_lost)
  }
  guard deadline is Some(row) &&
    row.key == key &&
    row.revision == 0L &&
    row.body.length() == CLIENT_REQUEST_LOOKUP_DEADLINE_BODY_BYTES else {
    return Err(custody_lost)
  }
  let submission = match
    read(
      "client_submitted_intents",
      caller_request_id,
      CLIENT_FUNDED_SUBMITTED_JOURNAL_BODY_BYTES.to_int64(),
    ) {
    Ok(Some(value)) => value
    Err(issue) => return Err(issue)
    Ok(None) => return Err(custody_lost)
  }
  guard submission.key == caller_request_id &&
    submission.revision >= 0L &&
    submission.body.length() <= CLIENT_FUNDED_SUBMITTED_JOURNAL_BODY_BYTES &&
    decode_client_submitted_journal_row(
      submission.body,
      before_construction=Some(fund_submission),
    )
    is Ok(saved) &&
    expected_intent
    .map(expected => client_submitted_intent_cid(saved.intent) == expected)
    .unwrap_or(true) &&
    saved.run_admission is Some(admission) else {
    return Err(custody_lost)
  }
  let original = match
    inspect_client_saved_run_original(
      saved.reference,
      run_row,
      custody_lost,
      before_construction=Some(fund_run),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let (run, revision, _) = client_saved_run_originals(original)
  guard client_request_authority_scope_cid(run.request) == authority_scope_cid &&
    client_request_caller_id(run.request) == caller_request_id &&
    validate_client_submitted_retained_run(
      saved.reference,
      admission,
      run.request,
      run.definition,
      revision,
    )
    is Ok(_) &&
    validate_client_saved_run_original_policy(original) is Ok(_) else {
    return Err(custody_lost)
  }
  if @publication.run_definition_namespace(run.definition) != Some(namespace_id) {
    return Ok(None)
  }
  let definition_cid = @publication.publication_contract_identity(
    run.definition,
  )
  guard client_request_lookup_deadline_expiry(
      saved.reference,
      definition_cid,
      row,
    )
    is Some(expires_at) else {
    return Err(custody_lost)
  }
  Ok(Some((definition_cid, expires_at)))
}

///|
fn client_request_lookup_deadline_expiry(
  reference : ClientSubmissionReferenceRecord,
  definition_cid : String,
  row : ClientJournalPhysicalRow,
) -> String? {
  let body = @utf8.decode(row.body) catch { _ => return None }
  let fields = body.split("\n").collect()
  guard fields is [_, _, expiry] &&
    @values.timestamp_epoch_milliseconds(expiry.to_owned()) is Some(at) &&
    @values.epoch_milliseconds_timestamp(at) is Some(expires_at) &&
    row.body ==
    client_request_lookup_deadline_body(reference, definition_cid, expires_at) else {
    return None
  }
  Some(expires_at)
}
