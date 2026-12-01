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
  fund_task_materials : (Double, Double) -> Bool,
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
  read_node_values_saved_original(
    namespace_id,
    authority_scope_cid,
    definition_cid,
    selected_policy,
    physical_read,
    fund_submission,
    fund_run,
    fund_task_materials,
    current,
    None,
  ).map(value => {
    let (snapshot, policy, observation) = @publication_host.client_local_node_values_saved_originals(
      value,
    )
    (snapshot, policy, observation, value)
  })
}

///|
/// Project only the compiler and state evidence retained by the same Saved
/// Run. The physical Read and the current authorization still belong to the caller.
#export_name("clientNodeValuesSavedRunMetadata")
pub fn client_node_values_saved_run_metadata(
  value : @publication_host.ClientLocalNodeValuesSaved,
) -> Result[(String, String, String, String, (String, String)?), Int] {
  let (snapshot, _, observation) = @publication_host.client_local_node_values_saved_originals(
    value,
  )
  guard @publication_host.client_saved_submission_run_identity(snapshot)
    is Some((request, definition)) else {
    return Err(2)
  }
  let plan = observation
    .plan()
    .map(plan => (@publication.publication_contract_json(plan.plan), plan.view))
  Ok(
    (
      @publication.publication_contract_json(definition),
      @publication_host.client_request_program_cid(request),
      @publication.run_evidence_value_json(observation.prepared()),
      @publication.run_evidence_value_json(observation.authorization()),
      plan,
    ),
  )
}

///|
/// Attach returns the inspected Definition and current Run revision. Only
/// absence of the scoped locator can yield the missing outcome.
#export_name("clientReadNodeValuesAttachOriginal")
pub fn client_read_node_values_attach_original(
  namespace_id : String,
  authority_scope_cid : String,
  definition_cid : String,
  selected_policy : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  physical_read : ClientNodeSubmissionPhysicalRead,
  fund_submission : ClientNodeJournalDecodeFunding,
  fund_run : ClientNodeJournalDecodeFunding,
  fund_task_materials : (Double, Double) -> Bool,
  current : () -> Bool,
) -> Result[(@publication.PublicationContract, Double, Double), Int] {
  read_node_values_saved_original(
    namespace_id,
    authority_scope_cid,
    definition_cid,
    selected_policy,
    physical_read,
    fund_submission,
    fund_run,
    fund_task_materials,
    current,
    Some(3),
  ).bind(value => {
    let (snapshot, _, _) = @publication_host.client_local_node_values_saved_originals(
      value,
    )
    guard @publication_host.client_saved_submission_run_identity(snapshot)
      is Some((_, definition)) &&
      @publication_host.client_saved_submission_run_row(snapshot) is Some(row) else {
      return Err(2)
    }
    let revision = @publication_host.client_journal_physical_split_word64(
      row.revision.reinterpret_as_uint64(),
    )
    Ok((definition, revision.low.to_double(), revision.high.to_double()))
  })
}

///|
fn read_node_values_saved_original(
  namespace_id : String,
  authority_scope_cid : String,
  definition_cid : String,
  selected_policy : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  physical_read : ClientNodeSubmissionPhysicalRead,
  fund_submission : ClientNodeJournalDecodeFunding,
  fund_run : ClientNodeJournalDecodeFunding,
  fund_task_materials : (Double, Double) -> Bool,
  current : () -> Bool,
  missing_locator : Int?,
) -> Result[@publication_host.ClientLocalNodeValuesSaved, Int] {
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
    fund_task_read=peak => {
      let extent = @publication_host.client_journal_physical_split_word64(
        peak.reinterpret_as_uint64(),
      )
      if fund_task_materials(extent.low.to_double(), extent.high.to_double()) {
        Ok(())
      } else {
        Err(2)
      }
    },
    missing_locator~,
  )
  if !current() {
    return Err(1)
  }
  saved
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
