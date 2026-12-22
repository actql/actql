///|
pub(all) struct NativeJournalObservationKey {
  namespace_id : String
  authority_scope_cid : String
  definition_cid : String
}

///|
pub(all) struct NativeJournalObservationBudget {
  request_id : String
  scope : String
  revision : String
  context : String?
  records : Int64
  bytes : Int64
  owner_fact : String?
}

///|
/// Fixed statements on the existing pinned connection. The Journal supplies
/// the transaction, currentness, identity checks and custody decision.
pub(all) struct NativeJournalObservationPorts {
  format_current : () -> Bool
  request_wire : (NativeJournalObservationKey) -> Result[
    String?,
    NativeSqliteIssue,
  ]
  definition_wire : (NativeJournalObservationKey) -> Result[
    String?,
    NativeSqliteIssue,
  ]
  read : (NativeJournalObservationKey) -> Result[
    NativeJournalObservationBudget?,
    NativeSqliteIssue,
  ]
  insert : (NativeJournalObservationKey, NativeJournalObservationBudget, Int32) -> Result[
    Bool,
    NativeSqliteIssue,
  ]
  charge : (NativeJournalObservationKey, Int64, String?) -> Result[
    Bool,
    NativeSqliteIssue,
  ]
}

///|
pub fn Database::original_observation_ports(
  self : Database,
) -> NativeJournalObservationPorts? {
  match self {
    Pinned(journal) => Some(journal.connection.observation)
    Legacy(_) => None
  }
}
