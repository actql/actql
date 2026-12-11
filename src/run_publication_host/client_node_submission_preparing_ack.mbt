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
      CLIENT_SUBMITTED_JOURNAL_BODY_BYTES.to_int64(),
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
  for
    mutation in [
      group.append.restart,
      value.retirement.bind(plan => plan.archive),
    ] {
    if mutation is Some(expected) {
      match original_point(expected.target, expected.body.length().to_int64()) {
        Ok(row) if row.revision ==
          expected.expected_revision.unwrap_or(-1L) + 1L &&
          row.body == expected.body => ()
        Err(issue) => return Err(issue)
        _ => return Err(custody_lost)
      }
    }
  }
  if group.append.restart_custody is Some(expected) {
    guard original_point(expected.target, usage_bound) is Ok(actual) &&
      client_submitted_journal_restart_usage(
        Some(actual),
        value.max_records,
        value.max_records,
      )
      is Ok((actual_count, actual_bytes)) &&
      client_submitted_journal_restart_usage(
        Some({
          key: expected.target.key,
          revision: expected.expected_revision.unwrap_or(-1L) + 1L,
          body: expected.body,
        }),
        value.max_records,
        value.max_records,
      )
      is Ok((expected_count, expected_bytes)) &&
      actual_count >= expected_count &&
      actual_bytes >= expected_bytes &&
      (actual_count > expected_count || actual.body == expected.body) else {
      return Err(custody_lost)
    }
  }
  if value.retirement is Some(plan) {
    match
      read(
        "client_submitted_intents",
        plan.original.key,
        CLIENT_SUBMITTED_JOURNAL_BODY_BYTES.to_int64(),
      ) {
      Ok(None) => ()
      Err(issue) => return Err(issue)
      _ => return Err(custody_lost)
    }
  }
  let observed_retirement = match
    read(CLIENT_SUBMISSION_RETIREMENT_NAMESPACE, "retired", issued_bound) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard client_journal_issuance_count(
      group.append.issued_body,
      value.max_records,
    )
    is Ok(expected_count) &&
    client_journal_issuance_count(issued.body, value.max_records) is Ok(count) &&
    client_submitted_journal_counter(value.retired, "retired", expected_count)
    is Ok(prior_retired_count) &&
    client_submitted_journal_counter(observed_retirement, "retired", count)
    is Ok(retired_count) else {
    return Err(custody_lost)
  }
  let expected_retired = prior_retired_count +
    (if value.retirement is Some(_) { 1 } else { 0 })
  if retired_count < expected_retired {
    return Err(custody_lost)
  }
  let settled = group.issued.revision + 1L
  if issued.revision == settled &&
    usage.revision == group.usage.revision + 1L &&
    issued.body == group.append.issued_body &&
    usage.body == group.next_usage &&
    retired_count == expected_retired {
    return Ok(Some(original))
  }
  // Another authentic acceptance may advance the global counters after this
  // commit. The unchanged original Preparing is still required.
  guard issued.revision >= settled &&
    usage.revision >= group.usage.revision + 1L &&
    count.to_int64() - expected_count.to_int64() == issued.revision - settled &&
    usage.revision - (group.usage.revision + 1L) >= issued.revision - settled &&
    usage.revision - (group.usage.revision + 1L) - (issued.revision - settled) <=
    (retired_count - expected_retired).to_int64() &&
    (issued.revision > settled || retired_count > expected_retired) &&
    client_submitted_journal_usage(
      usage,
      count - retired_count,
      value.max_records,
    )
    is Ok(bytes) &&
    client_submitted_journal_usage(
      {
        key: usage_key.key,
        revision: group.usage.revision + 1L,
        body: group.next_usage,
      },
      expected_count - expected_retired,
      value.max_records,
    )
    is Ok(expected_bytes) &&
    (retired_count > expected_retired || bytes >= expected_bytes) else {
    return Err(custody_lost)
  }
  Ok(Some(original))
}
