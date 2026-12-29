///|
pub const CLIENT_REQUEST_CANCELLATION_NAMESPACE : String = "client_request_cancellations"

///|
pub let client_cancelled_submission_problem : (String, String) = (
  "ClientRequestCancelled", "operation_failed",
)

///|
const CLIENT_REQUEST_CANCELLATION_VERSION : String = "actql-local-request-cancellation/0.1"

///|
// The exact version, two SHA-256 CIDs, the prepare-attempt row digest, and separators.
const CLIENT_REQUEST_CANCELLATION_BODY_BYTES : Int32 = 245

///|
/// The already accepted Submission, selected by the existing prepare owner
/// and authenticated for this operation. It is not a Run or a stop receipt.
pub struct ClientRequestCancellationTarget {
  submission : ClientJournalPhysicalRow
  attempt : ClientJournalPhysicalRow
  record : ClientSubmittedJournalEncoding
  namespace_id : String
  key : String
  body : Bytes
}

///|
pub(all) enum ClientRequestCancellationTargetIssue[E] {
  Observation(E)
  Unauthorized
  CustodyLost
  CapacityExceeded
}

///|
fn client_request_cancellation_body(
  reference : ClientSubmissionReferenceRecord,
  intent : ClientSubmittedIntent,
  attempt_body : Bytes,
) -> Bytes {
  let reference_cid = "sha256:" + @sha.hex(@utf8.encode(reference.wire))
  @utf8.encode(
    CLIENT_REQUEST_CANCELLATION_VERSION +
    "\n" +
    reference_cid +
    "\n" +
    client_submitted_intent_cid(intent) +
    "\n" +
    @sha.hex(attempt_body),
  )
}

///|
/// A decision taken under the same Journal Write that would admit or start
/// the original Run. An altered receipt cannot become either authorization
/// to start or a successful cancellation.
pub fn[E] observe_client_request_cancellation(
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  reference : ClientSubmissionReferenceRecord,
  intent : ClientSubmittedIntent,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
) -> Result[Bool, E] {
  guard @publication.run_definition_namespace(definition) is Some(namespace_id) else {
    return Err(custody_lost)
  }
  let key = client_request_scope_cid(request)
  observe_client_request_cancellation_receipt(
    key,
    Some(namespace_id),
    reference,
    intent,
    read,
    custody_lost,
  )
}

///|
/// The authenticated submission reference selects a pending cancellation
/// before it has a Run namespace. Its original attempt and receipt must agree.
pub fn[E] observe_client_submitted_request_cancellation(
  reference : ClientSubmissionReferenceRecord,
  intent : ClientSubmittedIntent,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
) -> Result[Bool, E] {
  guard client_preparing_attempt_point(reference) is Some(point) else {
    return Err(custody_lost)
  }
  observe_client_request_cancellation_receipt(
    point.key,
    None,
    reference,
    intent,
    read,
    custody_lost,
  )
}

///|
fn[E] observe_client_request_cancellation_receipt(
  key : String,
  namespace_id : String?,
  reference : ClientSubmissionReferenceRecord,
  intent : ClientSubmittedIntent,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
) -> Result[Bool, E] {
  match
    read(
      CLIENT_REQUEST_CANCELLATION_NAMESPACE,
      key,
      CLIENT_REQUEST_CANCELLATION_BODY_BYTES.to_int64(),
    ) {
    Ok(None) => Ok(false)
    Err(issue) => Err(issue)
    Ok(Some(row)) => {
      guard row.key == key &&
        row.revision == 0L &&
        row.body.length() == CLIENT_REQUEST_CANCELLATION_BODY_BYTES else {
        return Err(custody_lost)
      }
      match
        read_client_submission_preparing_attempt_original(
          namespace_id, reference, intent, read, custody_lost,
        ) {
        Ok(Some((_, attempt))) if row.body ==
          client_request_cancellation_body(reference, intent, attempt.body) =>
          ()
        Err(issue) => return Err(issue)
        _ => return Err(custody_lost)
      }
      Ok(true)
    }
  }
}

///|
/// Read the accepted original before offering a cancellation row. The Host
/// authenticates the retained Reference. Common reads the actual attempt
/// accepted in the same AQLB before offering an immutable cancellation.
pub fn[E] read_client_request_cancellation_target(
  namespace_id : String,
  authority_scope_cid : String,
  caller_request_id : String,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  fund_submission : (ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  fund_original : (Int32) -> Bool,
  authenticate : (ClientSubmissionReferenceRecord) -> Bool,
  current : () -> Bool,
) -> Result[
  ClientRequestCancellationTarget?,
  ClientRequestCancellationTargetIssue[E],
] {
  if !current() {
    return Err(Unauthorized)
  }
  let scope = match
    @request_scope.prepare_logical_request_scope(
      authority_scope_cid, caller_request_id, 256,
    ) {
    Ok(value) => value
    Err(InvalidCallerRequest) => return Ok(None)
    Err(_) => return Err(CustodyLost)
  }
  let submission = match
    read(
      "client_submitted_intents",
      caller_request_id,
      CLIENT_FUNDED_SUBMITTED_JOURNAL_BODY_BYTES.to_int64(),
    ) {
    Ok(None) => return Ok(None)
    Ok(Some(row)) => row
    Err(issue) => return Err(Observation(issue))
  }
  guard submission.key == caller_request_id &&
    submission.revision >= 0L &&
    submission.body.length() <= CLIENT_FUNDED_SUBMITTED_JOURNAL_BODY_BYTES &&
    decode_client_submitted_journal_row(
      submission.body,
      before_construction=Some(fund_submission),
    )
    is Ok(saved) &&
    saved.reference.epoch.authority_scope_cid == authority_scope_cid &&
    saved.reference.request_id == caller_request_id else {
    return Err(CustodyLost)
  }
  if !authenticate(saved.reference) || !current() {
    return Err(Unauthorized)
  }
  let attempt = match
    read_client_submission_preparing_attempt_original(
      Some(namespace_id),
      saved.reference,
      saved.intent,
      (table, key, extent) => {
        read(table, key, extent).map_err(issue => {
          ClientRequestCancellationTargetIssue::Observation(issue)
        })
      },
      ClientRequestCancellationTargetIssue::CustodyLost,
    ) {
    Ok(Some((_, row))) => row
    Ok(None) => return Err(CustodyLost)
    Err(issue) => return Err(issue)
  }
  if !fund_original(CLIENT_REQUEST_CANCELLATION_BODY_BYTES) {
    return Err(CapacityExceeded)
  }
  let body = client_request_cancellation_body(
    saved.reference,
    saved.intent,
    attempt.body,
  )
  guard body.length() == CLIENT_REQUEST_CANCELLATION_BODY_BYTES else {
    return Err(CustodyLost)
  }
  if !current() {
    return Err(Unauthorized)
  }
  Ok(
    Some({
      submission,
      attempt,
      record: saved,
      namespace_id,
      key: @request_scope.logical_request_scope_cid(scope),
      body,
    }),
  )
}

///|
/// Retained receipt read and first insertion plan use the same immutable row
/// shape. The caller must compare the selected Submission preimage and stage
/// any necessary Run cancellation in that same Write.
pub fn[E] inspect_client_request_cancellation_target(
  target : ClientRequestCancellationTarget,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  current : () -> Bool,
) -> Result[
  ClientJournalPhysicalMutation?,
  ClientRequestCancellationTargetIssue[E],
] {
  if !current() {
    return Err(Unauthorized)
  }
  let result = match
    read(
      CLIENT_REQUEST_CANCELLATION_NAMESPACE,
      target.key,
      CLIENT_REQUEST_CANCELLATION_BODY_BYTES.to_int64(),
    ) {
    Ok(None) =>
      Some({
        target: {
          namespace_name: CLIENT_REQUEST_CANCELLATION_NAMESPACE,
          key: target.key,
        },
        expected_revision: None,
        body: target.body,
      })
    Ok(Some(row)) if row.key == target.key &&
      row.revision == 0L &&
      row.body == target.body => None
    Ok(Some(_)) => return Err(CustodyLost)
    Err(issue) => return Err(Observation(issue))
  }
  if !current() {
    return Err(Unauthorized)
  }
  Ok(result)
}

///|
pub fn client_request_cancellation_target_submission(
  target : ClientRequestCancellationTarget,
) -> ClientJournalPhysicalRow {
  target.submission
}

///|
/// The authenticated Submission selected in the same Journal transaction.
pub fn client_request_cancellation_target_record(
  target : ClientRequestCancellationTarget,
) -> ClientSubmittedJournalEncoding {
  target.record
}
