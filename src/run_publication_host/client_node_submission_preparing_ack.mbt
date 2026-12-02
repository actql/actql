///|
/// Observe a lost reply on the same original Store in a fresh authorized
/// Read. A successful insert returns its exact generation-zero Preparing.
/// An expired candidate confirms the clock-floor observation and absence.
pub fn[E] confirm_client_node_submission_preparing(
  value : ClientNodeSubmissionPreparing,
  reference : ClientSubmissionReferenceRecord,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
) -> Result[ClientJournalPhysicalRow?, E] {
  if !client_node_submission_preparing_matches_reference(value, reference) {
    return Err(custody_lost)
  }
  let request_id = client_submission_reference_record_request_id(
    value.reference,
  )
  let (authority_key, issued_key, usage_key) = client_node_submission_preparing_points()
  let (authority_bound, issued_bound, usage_bound) = client_node_submission_preparing_point_bounds(
    value.max_records,
  ).unwrap()
  fn original_point(
    target : ClientJournalPhysicalKey,
    bound : Int64,
  ) -> Result[ClientJournalPhysicalRow, E] {
    match read(target.namespace_name, target.key, bound) {
      Ok(Some(row)) if row.key == target.key &&
        row.revision >= 0L &&
        row.body.length().to_int64() <= bound => Ok(row)
      Err(issue) => Err(issue)
      _ => Err(custody_lost)
    }
  }
  let authority = match original_point(authority_key, authority_bound) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if !client_node_submission_epoch_floor_acknowledged(
      value.authority,
      value.next_authority,
      authority,
    ) {
    return Err(custody_lost)
  }
  let retained = match
    read(
      "client_submitted_intents",
      request_id,
      value.preparing
      .map(group => group.append.body.length().to_int64())
      .unwrap_or(0L),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard value.preparing is Some(group) else {
    return if retained is None { Ok(None) } else { Err(custody_lost) }
  }
  guard retained is Some(original) &&
    original.key == request_id &&
    original.revision == 0L &&
    original.body == group.append.body else {
    return Err(custody_lost)
  }
  if value.attempt is Some(attempt) {
    match original_point(attempt.target, attempt.body.length().to_int64()) {
      Ok(row) if row.revision == 0L && row.body == attempt.body => ()
      Err(issue) => return Err(issue)
      _ => return Err(custody_lost)
    }
  }
  let issued = match original_point(issued_key, issued_bound) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let usage = match original_point(usage_key, usage_bound) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let settled = group.issued.revision + 1L
  if issued.revision == settled &&
    usage.revision == group.usage.revision + 1L &&
    issued.body == group.append.issued_body &&
    usage.body == group.next_usage {
    return Ok(Some(original))
  }
  // Another authentic acceptance may advance the global counters after this
  // commit. The unchanged original Preparing is still required.
  guard issued.revision > settled &&
    issued.revision == usage.revision &&
    client_journal_issuance_count(group.append.issued_body, value.max_records)
    is Ok(expected_count) &&
    client_journal_issuance_count(issued.body, value.max_records) is Ok(count) &&
    count.to_int64() - expected_count.to_int64() == issued.revision - settled &&
    client_submitted_journal_usage(usage, count, value.max_records) is Ok(bytes) &&
    client_submitted_journal_usage(
      { key: usage_key.key, revision: settled, body: group.next_usage, },
      expected_count,
      value.max_records,
    )
    is Ok(expected_bytes) &&
    bytes >= expected_bytes else {
    return Err(custody_lost)
  }
  Ok(Some(original))
}
