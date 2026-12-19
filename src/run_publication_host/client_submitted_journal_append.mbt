///|
/// Existing submitted-intent journal decision over one original transaction.
/// This is a physical write candidate, never admission, dispatch or COMMIT ACK.
pub struct ClientSubmittedJournalAppend {
  key : String
  body : Bytes
  issued_revision : Int64
  issued_body : Bytes
  usage : (Int64, Bytes)?
  restart_cid : String?
  restart : ClientJournalPhysicalMutation?
  restart_custody : ClientJournalPhysicalMutation?
}

///|
pub(all) enum ClientSubmittedJournalAppendPlan {
  Retained(ClientSavedSubmissionSnapshot)
  Append(ClientSubmittedJournalAppend)
}

///|
pub(all) enum ClientSubmittedJournalAppendIssue[E] {
  Observation(E)
  ChangedIntent
  EpochRejected(SubmissionEpochValidity)
  CapacityExceeded
  Encoding(ClientJournalEncodingIssue)
}

///|
/// Project the same original issued-row CAS and preparing-row insertion.
/// Both writes must share the original physical transaction and current fence.
pub fn client_submitted_journal_append_rows(
  value : ClientSubmittedJournalAppend,
) -> (String, Bytes, Int64, Bytes) {
  (value.key, value.body, value.issued_revision, value.issued_body)
}

///|
/// The optional usage CAS belongs to the same transaction as the issued CAS
/// and intent insertion. It is neither a new admission nor a COMMIT ACK.
pub fn client_submitted_journal_append_usage(
  value : ClientSubmittedJournalAppend,
) -> (Int64, Bytes)? {
  value.usage
}

///|
pub fn ClientSubmittedJournalAppend::restart_rows(
  self : Self,
) -> (String, ClientJournalPhysicalMutation, ClientJournalPhysicalMutation)? {
  match (self.restart_cid, self.restart_custody, self.restart) {
    (Some(cid), Some(custody), Some(link)) => Some((cid, custody, link))
    _ => None
  }
}

///|
/// Canonical cumulative retained-intent usage within the existing Journal.
/// A compatibility indexer must derive these values from the original bounded
/// inventory; ordinary append may only advance its retained original.
pub fn client_submitted_journal_usage_body(
  count : Int32,
  retained_bytes : Int64,
  max_records : Int32,
) -> Result[Bytes, ClientJournalDecodingIssue] {
  if max_records < 1 ||
    count < 0 ||
    count > max_records ||
    retained_bytes < 0L ||
    (count == 0 && retained_bytes != 0L) {
    return Err(CustodyLost)
  }
  Ok(@utf8.encode(count.to_string() + ":" + retained_bytes.to_string()))
}

///|
/// Read the canonical retained usage against the same issuance count. This
/// projection neither adopts missing metadata nor commits a quota update.
pub fn client_submitted_journal_usage(
  row : ClientJournalPhysicalRow,
  count : Int32,
  max_records : Int32,
) -> Result[Int64, ClientJournalDecodingIssue] {
  // Same count:bytes spelling; the selected Int count and nonnegative Int64
  // usage bound the text before decoding, independently of fresh admission.
  if max_records < 1 ||
    count < 0 ||
    count > max_records ||
    row.key != "retained" ||
    row.revision < 0L ||
    row.body.length() > max_records.to_string().length() + 1 + 19 {
    return Err(CustodyLost)
  }
  let text = @utf8.decode(row.body) catch { _ => return Err(CustodyLost) }
  let prefix = count.to_string() + ":"
  if !text.has_prefix(prefix) {
    return Err(CustodyLost)
  }
  let mut bytes = 0L
  for unit in text[prefix.length():].to_owned() {
    let digit = unit.to_int() - 48
    if digit < 0 ||
      digit > 9 ||
      bytes > (9223372036854775807L - digit.to_int64()) / 10L {
      return Err(CustodyLost)
    }
    bytes = bytes * 10L + digit.to_int64()
  }
  match client_submitted_journal_usage_body(count, bytes, max_records) {
    Ok(body) if body == row.body => Ok(bytes)
    _ => Err(CustodyLost)
  }
}

///|
/// Delegate the original Native record_submitted_intent decision. The Host
/// authenticates the original epoch/current scope before entering its same
/// transaction. Ports observe actual original rows; query failure is Err, not
/// NotFound. No input checking, Run preparation, write, resend or execution runs.
pub fn[E] prepare_client_submitted_journal_append(
  reference : ClientSubmissionReferenceRecord,
  intent : ClientSubmittedIntent,
  validity : SubmissionEpochValidity,
  max_records : Int32,
  scan : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  validate_submission : (ClientJournalPhysicalRow) -> Result[
    ClientSubmittedJournalEncoding,
    E,
  ],
  validate_run : (ClientJournalPhysicalRow) -> Result[
    ClientRunJournalInspection,
    E,
  ],
  custody_lost : E,
  before_decode_construction~ : ((ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
  usage~ : (() -> Result[ClientJournalPhysicalRow?, E])? = None,
  before_construction~ : ((Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ])? = None,
  max_retained_intent_bytes~ : Int64 = 67108864L,
  retired~ : ClientJournalPhysicalRow? = None,
  check_restart_usage~ : Bool = false,
  restart~ : ClientSubmittedJournalRestart? = None,
  preparation_problem~ : (String, String)? = None,
) -> Result[
  ClientSubmittedJournalAppendPlan,
  ClientSubmittedJournalAppendIssue[E],
] {
  let original : ClientTaskMaterialsOriginal[Unit]? = None
  prepare_client_submitted_journal_append_with_task_original(
    reference,
    intent,
    validity,
    max_records,
    scan,
    read,
    validate_submission,
    validate_run,
    custody_lost,
    original,
    before_decode_construction~,
    usage~,
    before_construction~,
    max_retained_intent_bytes~,
    retired~,
    check_restart_usage~,
    restart~,
    preparation_problem~,
  )
}

///|
/// The same journal decision with an existing pure material original. The
/// early retained branch must keep this original just like inventory reads;
/// all physical rows, nested validators and construction fences still run.
pub fn[Plan, E] prepare_client_submitted_journal_append_with_task_original(
  reference : ClientSubmissionReferenceRecord,
  intent : ClientSubmittedIntent,
  validity : SubmissionEpochValidity,
  max_records : Int32,
  scan : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  validate_submission : (ClientJournalPhysicalRow) -> Result[
    ClientSubmittedJournalEncoding,
    E,
  ],
  validate_run : (ClientJournalPhysicalRow) -> Result[
    ClientRunJournalInspection,
    E,
  ],
  custody_lost : E,
  task_original : ClientTaskMaterialsOriginal[Plan]?,
  before_decode_construction~ : ((ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
  usage~ : (() -> Result[ClientJournalPhysicalRow?, E])? = None,
  before_construction~ : ((Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ])? = None,
  max_retained_intent_bytes~ : Int64 = 67108864L,
  missing_observation~ : E? = None,
  fresh_store_usage~ : Bool = false,
  retired~ : ClientJournalPhysicalRow? = None,
  check_restart_usage~ : Bool = false,
  restart~ : ClientSubmittedJournalRestart? = None,
  retired_intent_bytes~ : Int64? = None,
  preparation_problem~ : (String, String)? = None,
) -> Result[
  ClientSubmittedJournalAppendPlan,
  ClientSubmittedJournalAppendIssue[E],
] {
  let issuance = match
    journal_issuance_anchor(
      "client_submitted_intent_custody", max_records, read, custody_lost,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Observation(issue))
  }
  let binding = match restart {
    None => None
    Some(value) => {
      if value.fresh.wire != reference.wire ||
        value.intent_cid != client_submitted_intent_cid(intent) {
        return Err(Observation(custody_lost))
      }
      if before_construction is Some(reserve) {
        let text_units = value.previous.wire.length().to_int64() +
          value.fresh.wire.length().to_int64() +
          value.actor.length().to_int64() +
          value.intent_cid.length().to_int64() +
          value.acknowledgement.length().to_int64()
        let bound = Int64::min(
          CLIENT_SUBMITTED_JOURNAL_BODY_BYTES.to_int64(),
          80L + text_units * 6L,
        )
        if reserve(bound.to_int(), 16, 2) is Err(issue) {
          return Err(Encoding(issue))
        }
      }
      match client_submitted_journal_restart_body(value) {
        Ok(body) => Some(body)
        Err(issue) => return Err(Encoding(issue))
      }
    }
  }
  let restart_cid = binding.map(client_submitted_journal_restart_cid)
  match
    read_client_saved_submission_with_task_original(
      reference,
      read,
      validate_run,
      custody_lost,
      task_original,
      before_construction=before_decode_construction,
    ) {
    Ok(Some(snapshot)) => {
      if snapshot.record.restart_cid != restart_cid ||
        client_submitted_intent_cid(snapshot.record.intent) !=
        client_submitted_intent_cid(intent) ||
        (
          missing_observation is Some(_) &&
          client_submitted_intent_wire(snapshot.record.intent) !=
          client_submitted_intent_wire(intent)
        ) {
        return Err(ChangedIntent)
      }
      return Ok(Retained(snapshot))
    }
    Ok(None) => ()
    Err(issue) => return Err(Observation(issue))
  }
  if missing_observation is Some(issue) {
    return Err(Observation(issue))
  }
  let retired_count = match
    client_submitted_journal_counter(retired, "retired", issuance.0) {
    Ok(count) => count
    Err(_) => return Err(Observation(custody_lost))
  }
  let live = issuance.0 - retired_count
  let observed_usage = match usage {
    None if fresh_store_usage => return Err(Observation(custody_lost))
    None => None
    Some(observe) =>
      match observe() {
        // Fresh stores advance both physical revisions on every accounting
        // mutation. Native's explicit migration can have a different origin.
        Ok(Some(row)) if !fresh_store_usage || row.revision == issuance.1 =>
          Some(row)
        Ok(_) => return Err(Observation(custody_lost))
        Err(issue) => return Err(Observation(issue))
      }
  }
  let (count, retained_bytes, revision, usage_revision) = match observed_usage {
    Some(row) => {
      let bytes = match client_submitted_journal_usage(row, live, max_records) {
        Ok(value) => value
        Err(_) => return Err(Observation(custody_lost))
      }
      (live, bytes, issuance.1, Some(row.revision))
    }
    // Existing unindexed callers retain their explicit inventory algorithm.
    // They do not acquire indexed completeness from an absent usage original.
    None =>
      match
        inspect_client_submitted_journal_inventory(
          max_records, scan, read, validate_submission, custody_lost,
        ) {
        Ok((count, bytes, revision)) => (count, bytes, revision, None)
        Err(issue) => return Err(Observation(issue))
      }
  }
  // The original Native order preserves retained identity after expiry; only
  // an actually missing original intent may reach this fresh-insertion check.
  if validity != @request_scope.Admissible {
    return Err(EpochRejected(validity))
  }
  let reclaimed = retired_intent_bytes.unwrap_or(0L)
  guard reclaimed >= 0L &&
    reclaimed <= retained_bytes &&
    (retired_intent_bytes is None || (binding is Some(_) && count > 0)) else {
    return Err(Observation(custody_lost))
  }
  let retained_bytes = retained_bytes - reclaimed
  let count = count - (if retired_intent_bytes is Some(_) { 1 } else { 0 })
  let restart_usage = if check_restart_usage || binding is Some(_) {
    match read(CLIENT_SUBMISSION_RESTART_NAMESPACE, "issued") {
      Ok(value) => value
      Err(issue) => return Err(Observation(issue))
    }
  } else {
    None
  }
  guard client_submitted_journal_restart_usage(
      restart_usage,
      issuance.0,
      max_records,
    )
    is Ok((link_count, link_bytes)) else {
    return Err(Observation(custody_lost))
  }
  let binding_bytes = binding
    .map(body => body.length().to_int64())
    .unwrap_or(0L)
  let bytes = intent.wire_bytes.to_int64()
  if max_retained_intent_bytes < 0L || link_bytes > max_retained_intent_bytes {
    return Err(CapacityExceeded)
  }
  let available = max_retained_intent_bytes - link_bytes
  if issuance.0 == max_records ||
    count == max_records ||
    retained_bytes > available ||
    binding_bytes > available - retained_bytes ||
    bytes > available - retained_bytes - binding_bytes {
    return Err(CapacityExceeded)
  }
  let restart_custody = if binding is Some(_) {
    guard client_submitted_journal_usage_body(
        link_count + 1,
        link_bytes + binding_bytes,
        max_records,
      )
      is Ok(body) else {
      return Err(Observation(custody_lost))
    }
    Some({
      target: {
        namespace_name: CLIENT_SUBMISSION_RESTART_NAMESPACE,
        key: "issued",
      },
      expected_revision: restart_usage.map(row => row.revision),
      body,
    })
  } else {
    None
  }
  let body = match
    client_submitted_intent_journal_row_body(
      client_submission_reference_record_wire(reference),
      intent,
      preparation_problem~,
      restart_cid~,
      before_construction~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Encoding(issue))
  }
  Ok(
    Append({
      key: client_submission_reference_record_request_id(reference),
      body,
      issued_revision: revision,
      issued_body: @utf8.encode((issuance.0 + 1).to_string()),
      restart_cid,
      restart_custody,
      restart: binding.map(body => {
        target: {
          namespace_name: CLIENT_SUBMISSION_RESTART_NAMESPACE,
          key: reference.request_id,
        },
        expected_revision: None,
        body,
      }),
      usage: usage_revision.map(original => {
        (
          original,
          @utf8.encode(
            (count + 1).to_string() + ":" + (retained_bytes + bytes).to_string(),
          ),
        )
      }),
    }),
  )
}
