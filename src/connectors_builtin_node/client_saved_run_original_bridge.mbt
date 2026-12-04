///|
pub enum ClientNodeSavedRunIssue {
  SavedRunNotCurrent
  SavedRunMissing
  SavedRunCustodyLost
  SavedRunPointReadFailed(@node_sqlite.SqlitePointIssue)
}

///|
type NodeSavedRunSelection = (
  @publication_host.ClientLocalSavedRunOriginal,
  @publication_host.ClientSavedSubmissionSnapshot,
  @publication.PublicationContract,
  Int64,
)

///|
/// Borrow the selected original through one current and funded Journal Read.
/// Common owns the identity, companion rows and retained policy.
#export_name("clientReadJournalSavedRunOriginal")
pub fn client_read_journal_saved_run_original(
  namespace_id : String,
  authority_scope_cid : String,
  definition_cid : String,
  selected_policy : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  physical_read : ClientNodePublicationRead,
  fund_submission : ClientNodeJournalDecodeFunding,
  fund_run : ClientNodeJournalDecodeFunding,
  fund_task_materials : (Int64) -> Bool,
  fund_nested : (Int32, Int32, Int32) -> Bool,
  current : () -> Bool,
) -> Result[NodeSavedRunSelection, ClientNodeSavedRunIssue] {
  guard current() else { return Err(SavedRunNotCurrent) }
  let installed = selected_policy.saved_policy()
  fn read(namespace_name, key) {
    guard @publication_host.client_saved_run_reference_point_extent(
        namespace_name,
        @publication_host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64(),
      )
      is Some(extent) else {
      return Err(SavedRunCustodyLost)
    }
    match physical_read.point(namespace_name, key, extent) {
      Ok(row) => Ok(row)
      Err(ReadRefused(issue)) => Err(SavedRunPointReadFailed(issue))
      Err(
        PublisherChanged
        | WriteRefused
        | DeliveryRecordWriteRefused
        | EvidenceReservationRefused,
      ) => Err(SavedRunCustodyLost)
    }
  }
  let original = @publication_host.read_client_saved_run_reference_for_original(
    namespace_id,
    authority_scope_cid,
    definition_cid,
    read,
    (reference, row, intent) => {
      @publication_host.inspect_client_local_saved_run_reference(
        reference,
        row,
        intent,
        installed,
        read,
        stage => client_fund_node_run_journal_decode(stage, fund_run),
        SavedRunCustodyLost,
        fund_nested=Some((bytes, nodes, depth) => {
          if fund_nested(bytes, nodes, depth) {
            Ok(())
          } else {
            Err(SavedRunCustodyLost)
          }
        }),
      )
    },
    SavedRunCustodyLost,
    before_construction=Some(stage => {
      client_fund_node_submitted_journal_decode(stage, fund_submission)
    }),
    fund_task_read=Some(peak => {
      if fund_task_materials(peak) {
        Ok(())
      } else {
        Err(SavedRunCustodyLost)
      }
    }),
    missing_locator=Some(SavedRunMissing),
  )
  if original is Err(SavedRunPointReadFailed(_) as issue) {
    return Err(issue)
  }
  guard current() else { return Err(SavedRunNotCurrent) }
  original.map(saved => {
    let (snapshot, _, _) = saved.originals()
    let (row, run) = saved.run()
    (saved, snapshot, run.definition, row.revision)
  })
}

///|
#export_name("clientNodeSavedRunReadError")
pub fn client_node_saved_run_read_error(
  issue : ClientNodeSavedRunIssue,
) -> @node_journal.HostError {
  match issue {
    SavedRunPointReadFailed(PointHeaderInvalid) =>
      node_publication_plain_error("LocalSqliteRecordHeaderUnavailable")
    SavedRunPointReadFailed(PointChanged) =>
      node_publication_plain_error("LocalSqliteRecordChanged")
    SavedRunPointReadFailed(PointUnfunded) => node_publication_capacity_error()
    SavedRunNotCurrent | SavedRunMissing | SavedRunCustodyLost =>
      node_saved_run_host_error(issue)
  }
}

///|
extern "js" fn node_saved_run_host_error(
  issue : ClientNodeSavedRunIssue,
) -> @node_journal.HostError = "(cause) => Object.assign(new Error('MoonBitHostFailure', {cause}), {code: 'MoonBitHostFailure'})"

///|
extern "js" fn node_saved_attach_lookup_unknown(
  cause : @node_journal.HostError,
) -> @node_journal.HostError = "(cause) => Object.assign(new Error('ClientRequestLookupUnknown', {cause}), {code: 'ClientRequestLookupUnknown'})"

///|
#export_name("clientNodeSavedRunLookupUnknown")
pub fn client_node_saved_run_lookup_unknown(
  cause : @node_journal.HostError,
) -> @node_journal.HostError {
  node_saved_attach_lookup_unknown(cause)
}

///|
#export_name("clientProjectNodeSavedRunAttachment")
pub fn client_project_node_saved_run_attachment(
  observed : Result[NodeSavedRunSelection, ClientNodeSavedRunIssue],
) -> Result[
  (@publication.PublicationContract, Double, Bool)?,
  @node_journal.HostError,
] {
  match observed {
    Err(SavedRunNotCurrent | SavedRunMissing) => Ok(None)
    Err(SavedRunCustodyLost) =>
      Err(node_publication_coded_error("ClientRequestJournalCorrupt"))
    Err(SavedRunPointReadFailed(_) as issue) =>
      Err(
        node_saved_attach_lookup_unknown(
          client_node_saved_run_read_error(issue),
        ),
      )
    Ok((saved, _, definition, revision)) if revision <= 9007199254740991L =>
      Ok(Some((definition, revision.to_double(), saved.support() is None)))
    Ok(_) => Err(node_publication_coded_error("ClientRequestJournalCorrupt"))
  }
}

///|
/// The Common selector classified this admitted original in the same Read.
#export_name("clientJournalSavedRunSupported")
pub fn client_journal_saved_run_supported(
  saved : @publication_host.ClientLocalSavedRunOriginal,
) -> Bool {
  saved.support() is None
}

///|
/// Project metadata from the same authenticated Saved original.
#export_name("clientJournalSavedRunMetadata")
pub fn client_journal_saved_run_metadata(
  saved : @publication_host.ClientLocalSavedRunOriginal,
) -> (String, String, String, String, (String, String)?) {
  let (_, run) = saved.run()
  let (_, _, observation) = saved.originals()
  let plan = observation
    .plan()
    .map(plan => (@publication.publication_contract_json(plan.plan), plan.view))
  (
    @publication.publication_contract_json(run.definition),
    @publication_host.client_request_program_cid(run.request),
    @publication.run_evidence_value_json(observation.prepared()),
    @publication.run_evidence_value_json(observation.authorization()),
    plan,
  )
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
