///|
pub const CLIENT_RUN_CANCELLATION_TRANSFER_NAMESPACE : String = "client_run_cancellation_transfers"

///|
const CLIENT_REQUEST_CANCELLATION_TRANSFER_VERSION : String = "actql-local-request-cancellation-transfer/0.1"

///|
// Version, two CIDs, one raw SHA-256, four separators, and a bounded revision.
const CLIENT_REQUEST_CANCELLATION_TRANSFER_BODY_BYTES : Int32 = 265

///|
/// The exact admitted Run and locator of an authenticated cancellation target.
/// A Run can be admitted internally before its public Submission is Ready.
struct ClientRequestCancellationRun {
  record : ClientRunJournalEncoding
}

///|
pub fn client_request_cancellation_run_publication_originals(
  selected : ClientRequestCancellationRun,
) -> (ClientRequestIdentity, @publication.PublicationContract, String?) {
  let run = selected.record
  (run.request, run.definition, run.publication_binding)
}

///|
pub(all) enum ClientRequestCancellationTransferIssue[E] {
  Observation(E)
  Unauthorized
  CustodyLost
  Encoding(ClientJournalEncodingIssue)
}

///|
fn client_request_cancellation_transfer_body(
  key : String,
  request_receipt : Bytes,
  definition_cid : String,
  revision : Int64,
) -> Bytes {
  @utf8.encode(
    CLIENT_REQUEST_CANCELLATION_TRANSFER_VERSION +
    "\n" +
    key +
    "\n" +
    @sha.hex(request_receipt) +
    "\n" +
    definition_cid +
    "\n" +
    revision.to_string(),
  )
}

///|
fn[E] confirm_client_request_cancellation_transfer_head(
  head : ClientAcceptedCancellationHead,
  namespace_id : String,
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  revision : Int64,
  submitted : ClientSubmittedJournalEncoding,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
) -> Result[Unit, E] {
  guard head.observed_revision <= revision &&
    client_submission_reference_matches_request(submitted.reference, request) else {
    return Err(custody_lost)
  }
  let attempt = match
    read_client_submission_preparing_attempt_original(
      Some(namespace_id),
      submitted.reference,
      submitted.intent,
      (table, key, _) => read(table, key),
      custody_lost,
    ) {
    Ok(Some((_, row))) => row
    Ok(None) => return Err(custody_lost)
    Err(issue) => return Err(issue)
  }
  let request_key = client_request_scope_cid(request)
  let request_receipt = client_request_cancellation_body(
    submitted.reference,
    submitted.intent,
    attempt.body,
  )
  let expected_body = client_request_cancellation_transfer_body(
    request_key,
    request_receipt,
    @publication.publication_contract_identity(definition),
    head.observed_revision,
  )
  if @sha.hex(expected_body) != head.record_key {
    return Err(custody_lost)
  }
  for
    (namespace_name, key, body) in [
      (
        CLIENT_RUN_CANCELLATION_TRANSFER_NAMESPACE,
        head.record_key,
        expected_body,
      ),
      (CLIENT_REQUEST_CANCELLATION_NAMESPACE, request_key, request_receipt),
    ] {
    match read(namespace_name, key) {
      Ok(Some(row)) if row.key == key && row.revision == 0L && row.body == body =>
        ()
      Err(issue) => return Err(issue)
      _ => return Err(custody_lost)
    }
  }
  Ok(())
}

///|
/// Point/cursor bounds shared by Host cancellation inventory readers.
/// The underlying Submission and the two kinds of cancellation receipts
/// use the same existing physical namespaces on every Host.
pub fn client_request_cancellation_inventory_row_bound(
  namespace_name : String,
) -> Int64? {
  match namespace_name {
    CLIENT_REQUEST_CANCELLATION_NAMESPACE =>
      Some(CLIENT_REQUEST_CANCELLATION_BODY_BYTES.to_int64())
    CLIENT_RUN_CANCELLATION_TRANSFER_NAMESPACE =>
      Some(CLIENT_REQUEST_CANCELLATION_TRANSFER_BODY_BYTES.to_int64())
    "client_submitted_intents" =>
      Some(CLIENT_FUNDED_SUBMITTED_JOURNAL_BODY_BYTES.to_int64())
    CLIENT_SUBMISSION_PREPARING_ATTEMPT_NAMESPACE =>
      Some(CLIENT_SUBMISSION_PREPARING_ATTEMPT_BODY_BYTES.to_int64())
    _ => None
  }
}

///|
/// Each counted transfer points back to one exact current Run head. The
/// same borrowed transfer row is reused when verifying its immutable body.
fn[E] inspect_client_request_cancellation_run_inventory(
  max_records : Int32,
  max_transfers : Int32,
  scan : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  validate_run : (
    ClientJournalPhysicalRow,
    (ClientRequestIdentity, @publication.PublicationContract)?,
  ) -> Result[ClientCancellationRunJournalInspection, E],
  custody_lost : E,
) -> Result[Int32, E] {
  let mut cursor = ""
  let mut requests = 0
  while true {
    let row = match scan(CLIENT_REQUEST_CANCELLATION_NAMESPACE, cursor) {
      Ok(None) => break
      Ok(Some(value)) => value
      Err(issue) => return Err(issue)
    }
    // The targeted Control read authenticates the original Request and
    // attempt. Inventory also rejects any misplaced Run receipt.
    if requests >= max_records ||
      row.key <= cursor ||
      row.revision != 0L ||
      !valid_client_request_cid(row.key) ||
      row.body.length() != CLIENT_REQUEST_CANCELLATION_BODY_BYTES {
      return Err(custody_lost)
    }
    cursor = row.key
    requests += 1
  }
  let mut cursor = ""
  let mut transfers = 0
  while true {
    let row = match scan(CLIENT_RUN_CANCELLATION_TRANSFER_NAMESPACE, cursor) {
      Ok(None) => break
      Ok(Some(value)) => value
      Err(issue) => return Err(issue)
    }
    if transfers >= max_transfers ||
      row.key <= cursor ||
      row.revision != 0L ||
      !valid_sha256_hex_from(row.key, 0) ||
      row.body.length() == 0 ||
      row.body.length() > CLIENT_REQUEST_CANCELLATION_TRANSFER_BODY_BYTES {
      return Err(custody_lost)
    }
    cursor = row.key
    match
      confirm_client_request_cancellation_inventory_transfer(
        row, read, validate_run, custody_lost,
      ) {
      Ok(_) => transfers += 1
      Err(issue) => return Err(issue)
    }
  }
  Ok(transfers)
}

///|
fn[E] confirm_client_request_cancellation_inventory_transfer(
  row : ClientJournalPhysicalRow,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  validate_run : (
    ClientJournalPhysicalRow,
    (ClientRequestIdentity, @publication.PublicationContract)?,
  ) -> Result[ClientCancellationRunJournalInspection, E],
  custody_lost : E,
) -> Result[Unit, E] {
  let body = @utf8.decode(row.body) catch { _ => return Err(custody_lost) }
  let fields = body.split("\n").collect()
  guard fields is [version, request_key, _, _, _] &&
    version == CLIENT_REQUEST_CANCELLATION_TRANSFER_VERSION else {
    return Err(custody_lost)
  }
  let request_key = request_key.to_owned()
  guard valid_client_request_cid(request_key) else { return Err(custody_lost) }
  let run_row = match read("client_runs", request_key) {
    Ok(Some(value)) if value.key == request_key && value.revision >= 0L => value
    Ok(_) => return Err(custody_lost)
    Err(issue) => return Err(issue)
  }
  let run = match validate_run(run_row, None) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard run.cancellation_head is Some(head) &&
    head.record_key == row.key &&
    client_request_scope_cid(run.request) == request_key &&
    @publication.run_definition_namespace(run.definition) is Some(namespace_id) else {
    return Err(custody_lost)
  }
  let request_id = client_request_caller_id(run.request)
  let submitted = match read("client_submitted_intents", request_id) {
    Ok(Some(value)) if value.key == request_id &&
      value.revision >= 0L &&
      value.body.length() <= CLIENT_FUNDED_SUBMITTED_JOURNAL_BODY_BYTES => value
    Ok(_) => return Err(custody_lost)
    Err(issue) => return Err(issue)
  }
  guard decode_client_submitted_journal_row(submitted.body) is Ok(original) &&
    original.preparation_problem is None else {
    return Err(custody_lost)
  }
  if original.run_admission is Some(admission) &&
    validate_client_submitted_retained_run(
      original.reference,
      admission,
      run.request,
      run.definition,
      run_row.revision,
    )
    is Err(_) {
    return Err(custody_lost)
  }
  confirm_client_request_cancellation_transfer_head(
    head,
    namespace_id,
    run.request,
    run.definition,
    run_row.revision,
    original,
    (table, key) => {
      if table == CLIENT_RUN_CANCELLATION_TRANSFER_NAMESPACE && key == row.key {
        Ok(Some(row))
      } else {
        read(table, key)
      }
    },
    custody_lost,
  )
}
