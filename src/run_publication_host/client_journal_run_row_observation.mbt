///|
/// Both modes require the same original row and local checks. Only the
/// private wire extractor may defer admission of the publication policy.
pub(all) enum ClientJournalRunRowPolicyValidation {
  ValidatePublication
  DeferPublicationWire
}

///|
/// One admitted row and the validation applied to it. The Host retires this
/// observation with its operation and transaction; the value grants no Read.
pub struct ClientJournalRunRowObservation[Record] {
  key : String
  body : Bytes
  revision : Int64
  policy : ClientJournalRunRowPolicyValidation
  record : Record
}

///|
pub fn[Record] client_journal_run_row_observation(
  key : String,
  body : Bytes,
  revision : Int64,
  policy : ClientJournalRunRowPolicyValidation,
  record : Record,
) -> ClientJournalRunRowObservation[Record] {
  { key, body, revision, policy, record, }
}

///|
/// Locate just the requested row while the caller still owns the observation.
pub fn[Record] select_client_journal_run_row(
  original : ClientJournalRunRowObservation[Record]?,
  key : String,
) -> ClientJournalRunRowObservation[Record]? {
  if original is Some(value) && value.key == key {
    original
  } else {
    None
  }
}

///|
/// Reusing an admission after observing that row again requires all of its
/// original selector, generation and bytes under the still-entered snapshot.
pub fn[Record] match_client_journal_run_row(
  original : ClientJournalRunRowObservation[Record]?,
  snapshot_entered : Bool,
  key : String,
  body : Bytes,
  revision : Int64,
) -> ClientJournalRunRowObservation[Record]? {
  if snapshot_entered &&
    original is Some(value) &&
    value.key == key &&
    value.revision == revision &&
    (physical_equal(value.body, body) || value.body == body) {
    original
  } else {
    None
  }
}

///|
pub fn[Record] ClientJournalRunRowObservation::requires_publication_validation(
  self : ClientJournalRunRowObservation[Record],
  requested : ClientJournalRunRowPolicyValidation,
) -> Bool {
  self.policy is DeferPublicationWire && requested is ValidatePublication
}
