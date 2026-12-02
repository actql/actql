///|
/// One selected clock observation of a Node submission operation.
struct ClientNodeSubmissionEpochClock {
  custody : ClientSubmissionEpochCustody
  epoch : ClientSubmissionEpochToken
  operation_floor : Int64
  observed_at : Int64
  persisted_floor : Int64
  validity : SubmissionEpochValidity
}

///|
pub(all) enum ClientNodeSubmissionEpochClockIssue {
  InvalidClock
  ChangedEpoch
}

///|
/// Keep the existing Node operation floor within an epoch interval. Entering
/// another interval selects a new floor. The returned current observation and
/// the floor proposed for the exact same authority row remain independent.
pub fn select_client_node_submission_epoch_clock(
  custody : ClientSubmissionEpochCustody,
  epoch : ClientSubmissionEpochToken,
  now : Int64,
  previous : ClientNodeSubmissionEpochClock?,
) -> Result[ClientNodeSubmissionEpochClock, ClientNodeSubmissionEpochClockIssue] {
  if now < 0L || now > CLIENT_SUBMISSION_EPOCH_CUSTODY_CLOCK_MAX {
    return Err(InvalidClock)
  }
  // Public Node packets can spell the same authenticated token with a
  // different JSON key order. The retained Reference already canonicalizes it.
  guard canonical_client_submission_epoch_token(epoch) is Some(epoch) else {
    return Err(ChangedEpoch)
  }
  if previous is Some(original) &&
    client_submission_epoch_token_wire(original.epoch) !=
    client_submission_epoch_token_wire(epoch) {
    return Err(ChangedEpoch)
  }
  let observed_at = Int64::max(now, custody.observed_at)
  let observed_at = match previous {
    None => observed_at
    Some(original) => Int64::max(observed_at, original.operation_floor)
  }
  let validity = match
    submission_epoch_validity(
      client_submission_epoch_token_body(epoch),
      observed_at.to_double(),
    ) {
    Ok(validity) => validity
    Err(_) => return Err(InvalidClock)
  }
  let operation_floor = match previous {
    Some(original) if original.validity == validity => original.operation_floor
    _ => observed_at
  }
  Ok({
    custody,
    epoch,
    operation_floor,
    observed_at,
    persisted_floor: Int64::max(custody.observed_at, operation_floor),
    validity,
  })
}

///|
/// Current clock, selected durable floor and that clock's validity. A selected
/// mutation still needs the original authenticated Store write and its ACK.
pub fn client_node_submission_epoch_clock_values(
  value : ClientNodeSubmissionEpochClock,
) -> (Int64, Int64, SubmissionEpochValidity) {
  (value.observed_at, value.persisted_floor, value.validity)
}

///|
fn client_node_submission_epoch_clock_custody_matches(
  clock : ClientNodeSubmissionEpochClock,
  authority : ClientJournalPhysicalRow,
) -> Bool {
  let (target, _, _) = client_node_submission_preparing_points()
  authority.key == target.key &&
  authority.revision >= 0L &&
  authority.body.length() <= client_submission_epoch_custody_body_limit() &&
  encode_client_submission_epoch_custody(
    clock.custody.authentication_key,
    clock.custody.observed_at,
  )
  is Ok(body) &&
  body == authority.body
}

///|
fn client_node_submission_epoch_floor_body(
  clock : ClientNodeSubmissionEpochClock,
  revision : Int64,
) -> Result[Bytes?, ClientSubmissionEpochCustodyIssue] {
  if clock.persisted_floor == clock.custody.observed_at {
    return Ok(None)
  }
  if revision == 9223372036854775807L {
    return Err(Encoding)
  }
  encode_client_submission_epoch_custody(
    clock.custody.authentication_key,
    clock.persisted_floor,
  ).map(body => Some(body))
}

///|
/// Candidate for the existing authenticated epoch observation operation.
/// Match the supplied authority row exactly in its original Write, then
/// commit this optional floor advance at the same key and revision. The
/// read-only recovery path does not call this physical write operation.
pub fn prepare_client_node_submission_epoch_floor(
  clock : ClientNodeSubmissionEpochClock,
  authority : ClientJournalPhysicalRow,
) -> Result[Bytes?, ClientSubmissionEpochCustodyIssue] {
  if !client_node_submission_epoch_clock_custody_matches(clock, authority) {
    return Err(CustodyLost)
  }
  client_node_submission_epoch_floor_body(clock, authority.revision)
}

///|
/// Same exact authority successor, or a later authenticated floor of that
/// same custody. A substituted key, stale floor or changed same-gen body
/// cannot confirm the original observation.
fn client_node_submission_epoch_floor_acknowledged(
  before : ClientJournalPhysicalRow,
  next : Bytes?,
  actual : ClientJournalPhysicalRow,
) -> Bool {
  let expected_revision = before.revision +
    (if next is Some(_) { 1L } else { 0L })
  let expected_body = next.unwrap_or(before.body)
  actual.key == before.key &&
  (
    (actual.revision == expected_revision && actual.body == expected_body) ||
    (
      actual.revision > expected_revision &&
      admit_client_submission_epoch_custody(expected_body) is Ok(expected) &&
      admit_client_submission_epoch_custody(actual.body) is Ok(current) &&
      current.authentication_key == expected.authentication_key &&
      current.observed_at > expected.observed_at
    )
  )
}
