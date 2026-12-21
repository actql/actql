///|
const CLIENT_SUBMISSION_PREPARING_ATTEMPT_NAMESPACE : String = "client_submission_preparing_attempt"

///|
const CLIENT_SUBMISSION_PREPARING_ATTEMPT_VERSION : String = "actql-local-submission-preparing-attempt/0.1"

///|
// A fixed header, Reference and intent CIDs, and at most 256 UTF-8 scalars.
const CLIENT_SUBMISSION_PREPARING_ATTEMPT_BODY_BYTES : Int32 = 1288

///|
fn valid_client_preparing_attempt_id(value : String) -> Bool {
  if value.is_empty() || value.length() > 512 {
    return false
  }
  let mut count = 0
  for unit in value {
    let code = unit.to_int()
    if code < 32 || code == 127 || (code >= 55296 && code <= 57343) {
      return false
    }
    count += 1
    if count > 256 {
      return false
    }
  }
  true
}

///|
fn client_preparing_attempt_point(
  reference : ClientSubmissionReferenceRecord,
) -> ClientJournalPhysicalKey? {
  let epoch = client_submission_reference_record_epoch(reference)
  guard @request_scope.prepare_logical_request_scope(
      client_submission_epoch_token_authority_scope_cid(epoch),
      client_submission_reference_record_request_id(reference),
      256,
    )
    is Ok(scope) else {
    return None
  }
  Some({
    namespace_name: CLIENT_SUBMISSION_PREPARING_ATTEMPT_NAMESPACE,
    key: @request_scope.logical_request_scope_cid(scope),
  })
}

///|
fn client_preparing_attempt_body(
  namespace_cid : String,
  reference : ClientSubmissionReferenceRecord,
  intent_cid : String,
  attempt_id : String,
) -> Bytes {
  let reference_cid = "sha256:" +
    @sha.hex(@utf8.encode(client_submission_reference_record_wire(reference)))
  @utf8.encode(
    CLIENT_SUBMISSION_PREPARING_ATTEMPT_VERSION +
    "\n" +
    namespace_cid +
    "\n" +
    reference_cid +
    "\n" +
    intent_cid +
    "\n" +
    attempt_id,
  )
}

///|
fn client_preparing_attempt_namespace_cid(namespace_id : String) -> String {
  "sha256:" + @sha.hex(@utf8.encode(namespace_id))
}

///|
/// Attach the actual submit attempt selected by the live ingress to the
/// original Preparing insert. A retained request never creates a new
/// attempt receipt. The unchanged Preparing body remains its own original.
pub fn bind_client_node_submission_preparing_attempt(
  plan : ClientNodeSubmissionPreparing,
  namespace_id : String,
  attempt_id : String,
  fund : (Int32, Int32, Int32) -> Result[Unit, ClientJournalEncodingIssue],
) -> Result[ClientNodeSubmissionPreparing, ClientJournalEncodingIssue] {
  guard plan.preparing is Some(group) && plan.attempt is None else {
    return Err(Encoding)
  }
  prepare_client_submission_preparing_attempt(
    namespace_id,
    plan.reference,
    group.intent_cid,
    attempt_id,
    fund,
  ).map(attempt => { ..plan, attempt: Some(attempt), })
}

///|
/// Bind the original ingress attempt to the same staged Submission insert.
pub fn prepare_client_submission_preparing_attempt(
  namespace_id : String,
  reference : ClientSubmissionReferenceRecord,
  intent_cid : String,
  attempt_id : String,
  fund : (Int32, Int32, Int32) -> Result[Unit, ClientJournalEncodingIssue],
) -> Result[ClientJournalPhysicalMutation, ClientJournalEncodingIssue] {
  guard valid_client_preparing_attempt_id(namespace_id) &&
    valid_client_preparing_attempt_id(attempt_id) &&
    client_preparing_attempt_point(reference) is Some(target) else {
    return Err(Encoding)
  }
  fund(CLIENT_SUBMISSION_PREPARING_ATTEMPT_BODY_BYTES, 1, 0).bind(_ => {
    let body = client_preparing_attempt_body(
      client_preparing_attempt_namespace_cid(namespace_id),
      reference,
      intent_cid,
      attempt_id,
    )
    if body.length() > CLIENT_SUBMISSION_PREPARING_ATTEMPT_BODY_BYTES {
      return Err(CapacityExceeded)
    }
    Ok({ target, expected_revision: None, body, })
  })
}

///|
/// Read the immutable attempt for the same original authenticated
/// Submission. Only the Host's live loan may supply the observed row.
pub fn[E] read_client_submission_preparing_attempt(
  namespace_id : String,
  reference : ClientSubmissionReferenceRecord,
  intent : ClientSubmittedIntent,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
) -> Result[String?, E] {
  read_client_submission_preparing_attempt_original(
    Some(namespace_id),
    reference,
    intent,
    read,
    custody_lost,
  ).map(observed => observed.map(value => value.0))
}

///|
fn[E] read_client_submission_preparing_attempt_original(
  namespace_id : String?,
  reference : ClientSubmissionReferenceRecord,
  intent : ClientSubmittedIntent,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
) -> Result[(String, ClientJournalPhysicalRow)?, E] {
  if namespace_id is Some(name) && !valid_client_preparing_attempt_id(name) {
    return Err(custody_lost)
  }
  guard client_preparing_attempt_point(reference) is Some(target) else {
    return Err(custody_lost)
  }
  let row = match
    read(
      target.namespace_name,
      target.key,
      CLIENT_SUBMISSION_PREPARING_ATTEMPT_BODY_BYTES.to_int64(),
    ) {
    Ok(None) => return Ok(None)
    Ok(Some(value)) if value.key == target.key &&
      value.revision == 0L &&
      value.body.length() <= CLIENT_SUBMISSION_PREPARING_ATTEMPT_BODY_BYTES =>
      value
    Ok(Some(_)) => return Err(custody_lost)
    Err(issue) => return Err(issue)
  }
  let text = @utf8.decode(row.body) catch { _ => return Err(custody_lost) }
  let parts = text.split("\n").collect()
  guard parts is [_, recorded_namespace, _, _, actual] else {
    return Err(custody_lost)
  }
  let namespace_cid = recorded_namespace.to_owned()
  match namespace_id {
    Some(name) =>
      if namespace_cid != client_preparing_attempt_namespace_cid(name) {
        return Err(custody_lost)
      }
    None =>
      if !@publication.valid_contract_cid(namespace_cid) {
        return Err(custody_lost)
      }
  }
  let attempt_id = actual.to_owned()
  if !valid_client_preparing_attempt_id(attempt_id) ||
    row.body !=
    client_preparing_attempt_body(
      namespace_cid,
      reference,
      client_submitted_intent_cid(intent),
      attempt_id,
    ) {
    return Err(custody_lost)
  }
  Ok(Some((attempt_id, row)))
}
