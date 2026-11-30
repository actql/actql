///|
/// Recover the selected original in the existing current Saved Read. Node
/// borrows its physical rows; Common chooses what can be copied and validates
/// the retained Run, policy and observation before returning them together.
#export_name("clientReadNodeValuesSavedOriginal")
pub fn client_read_node_values_saved_original(
  namespace_id : String,
  authority_scope_cid : String,
  definition_cid : String,
  selected_policy : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  physical_read : ClientNodeSubmissionPhysicalRead,
  fund_submission : ClientNodeJournalDecodeFunding,
  fund_run : ClientNodeJournalDecodeFunding,
  current : () -> Bool,
) -> Result[
  (
    @publication_host.ClientSavedSubmissionSnapshot,
    @publication_host.ClientLocalRunPolicyOriginal,
    @publication_host.ClientRunObservationOriginals,
    @publication_host.ClientLocalNodeValuesSaved,
  ),
  Int,
] {
  if !current() {
    return Err(1)
  }
  let saved = @publication_host.read_client_local_node_values_saved(
    namespace_id,
    authority_scope_cid,
    definition_cid,
    selected_policy,
    (namespace_name, key, extent) => {
      client_node_submission_read_point(
        physical_read, namespace_name, key, extent,
      )
    },
    stage => client_fund_node_submitted_journal_decode(stage, fund_submission),
    stage => client_fund_node_run_journal_decode(stage, fund_run),
    2,
  )
  if !current() {
    return Err(1)
  }
  saved.map(value => {
    let (snapshot, policy, observation) = @publication_host.client_local_node_values_saved_originals(
      value,
    )
    (snapshot, policy, observation, value)
  })
}

///|
fn client_fund_node_run_journal_decode(
  stage : @publication_host.ClientRunJournalConstruction,
  fund : ClientNodeJournalDecodeFunding,
) -> Result[Unit, @publication_host.ClientJournalDecodingIssue] {
  let funded = match stage {
    @publication_host.RunJournalParse(bytes) =>
      fund("parse", bytes, 0.0, 0.0, 0, 0)
    @publication_host.RunJournalCanonical(bytes, retained, nodes, depth) =>
      client_fund_node_journal_decode(
        "canonical", bytes, retained, nodes, depth, fund,
      )
    @publication_host.RunJournalRetained(bytes, retained, nodes, depth) =>
      client_fund_node_journal_decode(
        "retained", bytes, retained, nodes, depth, fund,
      )
  }
  if funded {
    Ok(())
  } else {
    Err(@publication_host.CustodyLost)
  }
}
