///|
/// Nothing derived from the new authority escapes the original fresh Write.
#export_name("clientVisitNodeValuesGenesis")
pub fn client_visit_node_values_genesis(
  authentication_key : Bytes,
  max_records : Int,
  mutation : (String, String, Bool, Double, Double, Bytes) -> Bool,
) -> Bool {
  guard max_records > 0 &&
    @publication_host.client_journal_genesis_initial_writes(authentication_key)
    is Ok(rows) else {
    return false
  }
  for row in rows {
    if !client_visit_node_submission_mutation(
        row.target.namespace_name,
        row.target.key,
        row.expected_revision,
        row.body,
        mutation,
      ) {
      return false
    }
  }
  true
}
