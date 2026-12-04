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
) -> Result[
  (
    @publication_host.ClientLocalSavedRunOriginal,
    @publication_host.ClientSavedSubmissionSnapshot,
    @publication.PublicationContract,
    Int64,
  ),
  Int32,
] {
  guard current() else { return Err(1) }
  let installed = selected_policy.saved_policy()
  fn read(namespace_name, key) {
    guard @publication_host.client_saved_run_reference_point_extent(
        namespace_name,
        @publication_host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64(),
      )
      is Some(extent) else {
      return Err(2)
    }
    match physical_read.point(namespace_name, key, extent) {
      Ok(None) if namespace_name == "client_run_reference_index" => Err(3)
      Ok(row) => Ok(row)
      Err(ReadRefused(PointHeaderInvalid)) =>
        node_saved_read_error("LocalSqliteRecordHeaderUnavailable")
      Err(ReadRefused(PointChanged)) =>
        node_saved_read_error("LocalSqliteRecordChanged")
      Err(ReadRefused(PointUnfunded)) => node_saved_capacity_error()
      Err(
        PublisherChanged
        | WriteRefused
        | DeliveryRecordWriteRefused
        | EvidenceReservationRefused,
      ) => Err(2)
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
        2,
        fund_nested=Some((bytes, nodes, depth) => {
          if fund_nested(bytes, nodes, depth) {
            Ok(())
          } else {
            Err(2)
          }
        }),
      )
    },
    2,
    before_construction=Some(stage => {
      client_fund_node_submitted_journal_decode(stage, fund_submission)
    }),
    fund_task_read=Some(peak => {
      if fund_task_materials(peak) {
        Ok(())
      } else {
        Err(2)
      }
    }),
  )
  guard current() else { return Err(1) }
  original.map(saved => {
    let (snapshot, _, _) = saved.originals()
    let (row, run) = saved.run()
    (saved, snapshot, run.definition, row.revision)
  })
}

///|
extern "js" fn node_saved_read_error(
  code : String,
) -> ClientNodeSubmissionPhysicalRowReply = "(code) => { throw new Error(code); }"

///|
extern "js" fn node_saved_capacity_error() -> ClientNodeSubmissionPhysicalRowReply = "() => { throw new RangeError('DeliveryStorageReadCapacityExceeded'); }"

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
