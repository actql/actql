///|
// The startup caller omits the visitor. Only an active Host operation asks
// for the original inputs to its physical signing or verification facility.
#export_name("clientVisitSubmissionEpochCustody")
pub fn client_visit_submission_epoch_custody(
  body : Bytes,
  visit : ((
    @publication_host.ClientSubmissionEpochCustody,
    Bytes,
    Double,
    Double,
  ) -> Bool)?,
) -> Bool {
  guard @publication_host.admit_client_submission_epoch_custody(body)
    is Ok(original) else {
    return false
  }
  if visit is Some(accept) {
    let (key, observed_at) = @publication_host.client_submission_epoch_custody_originals(
      original,
    )
    let words = @publication_host.client_journal_physical_split_word64(
      observed_at.reinterpret_as_uint64(),
    )
    return accept(original, key, words.low.to_double(), words.high.to_double())
  }
  true
}

///|
#export_name("clientEncodeSubmissionEpochCustody")
pub fn client_encode_submission_epoch_custody(
  key : Bytes,
  observed_low : Double,
  observed_high : Double,
) -> Result[Bytes, Unit] {
  guard client_journal_read_stamp_word(observed_low) is Some(low) &&
    client_journal_read_stamp_word(observed_high) is Some(high) else {
    return Err(())
  }
  let observed_at = @publication_host.client_journal_physical_join_word64({
    low,
    high,
  }).reinterpret_as_int64()
  @publication_host.encode_client_submission_epoch_custody(key, observed_at).map_err(_ => {
      ()
    },
  )
}

///|
#export_name("clientSubmissionEpochCustodyBodyLimit")
pub fn client_submission_epoch_custody_body_limit() -> Int32 {
  @publication_host.client_submission_epoch_custody_body_limit()
}

///|
#export_name("clientPrepareNodeSubmissionEpochIssue")
pub fn client_prepare_node_submission_epoch_issue(
  custody : @publication_host.ClientSubmissionEpochCustody,
  scope : String,
  nonce : String,
  now_low : Double,
  now_high : Double,
  ttl : Int32,
  revision_low : Double,
  revision_high : Double,
) -> Result[(String, Double, Double, Bytes?), String] {
  guard client_journal_read_stamp_word(now_low) is Some(now_low) &&
    client_journal_read_stamp_word(now_high) is Some(now_high) else {
    return Err("ClientSubmissionEpochClockInvalid")
  }
  guard client_journal_read_stamp_word(revision_low) is Some(revision_low) &&
    client_journal_read_stamp_word(revision_high) is Some(revision_high) else {
    return Err("ClientSubmissionEpochCustodyLost")
  }
  let now = @publication_host.client_journal_physical_join_word64({
    low: now_low,
    high: now_high,
  }).reinterpret_as_int64()
  let revision = @publication_host.client_journal_physical_join_word64({
    low: revision_low,
    high: revision_high,
  }).reinterpret_as_int64()
  @publication_host.prepare_client_node_submission_epoch_issue(
    custody,
    scope,
    nonce,
    now,
    ttl.to_int64(),
    revision,
  ).map_err(issue => {
    match issue {
      @publication_host.SubmissionIdentityIssue::InvalidClock =>
        "ClientSubmissionEpochClockInvalid"
      @publication_host.SubmissionIdentityIssue::Encoding =>
        "ClientSubmissionEpochCustodyLost"
      _ => "InvalidClientSubmissionEpochOperation"
    }
  })
}

///|
/// The Host supplies its original synchronous HMAC facility. Only an
/// authenticated clock becomes available to the selected admission write.
#export_name("clientSelectAuthenticatedNodeSubmissionEpochClock")
pub fn client_select_authenticated_node_submission_epoch_clock(
  custody : @publication_host.ClientSubmissionEpochCustody,
  epoch_wire : String,
  authority_scope_cid : String,
  now_low : Double,
  now_high : Double,
  previous : @publication_host.ClientNodeSubmissionEpochClock?,
  authenticate : (String, Bytes) -> Bool,
) -> Result[
  (
    @publication_host.ClientNodeSubmissionEpochClock,
    Double,
    Double,
    Double,
    Double,
    String,
  ),
  String,
] {
  guard @publication_host.admit_client_submission_epoch_token(epoch_wire)
    is Ok(epoch) else {
    return Err("ClientSubmissionEpochUnverifiable")
  }
  match
    client_authenticate_node_submission_epoch(
      epoch, authority_scope_cid, authenticate,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  guard client_journal_read_stamp_word(now_low) is Some(low) &&
    client_journal_read_stamp_word(now_high) is Some(high) else {
    return Err("ClientSubmissionEpochClockInvalid")
  }
  let now = @publication_host.client_journal_physical_join_word64({ low, high, }).reinterpret_as_int64()
  let selected = match
    @publication_host.select_client_node_submission_epoch_clock(
      custody, epoch, now, previous,
    ) {
    Ok(value) => value
    Err(@publication_host.ChangedEpoch) =>
      return Err("ClientSubmissionEpochUnverifiable")
    Err(@publication_host.InvalidClock) =>
      return Err("ClientSubmissionEpochClockInvalid")
  }
  let (current, floor, validity) = @publication_host.client_node_submission_epoch_clock_values(
    selected,
  )
  let current = @publication_host.client_journal_physical_split_word64(
    current.reinterpret_as_uint64(),
  )
  let floor = @publication_host.client_journal_physical_split_word64(
    floor.reinterpret_as_uint64(),
  )
  let validity = match validity {
    Admissible => "admissible"
    NotYetValid => "not_yet_valid"
    Expired => "expired"
  }
  Ok(
    (
      selected,
      current.low.to_double(),
      current.high.to_double(),
      floor.low.to_double(),
      floor.high.to_double(),
      validity,
    ),
  )
}

///|
fn client_authenticate_node_submission_epoch(
  epoch : @publication_host.ClientSubmissionEpochToken,
  authority_scope_cid : String,
  authenticate : (String, Bytes) -> Bool,
) -> Result[Unit, String] {
  if !authenticate(
      @publication_host.submission_epoch_wire(
        @publication_host.client_submission_epoch_token_body(epoch),
      ),
      @publication_host.client_submission_epoch_token_tag(epoch),
    ) {
    return Err("ClientSubmissionEpochUnverifiable")
  }
  if @publication_host.client_submission_epoch_token_authority_scope_cid(epoch) !=
    authority_scope_cid {
    return Err("ClientSubmissionEpochScopeMismatch")
  }
  Ok(())
}
