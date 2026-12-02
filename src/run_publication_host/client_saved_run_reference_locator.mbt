///|
/// The same key used by the original writer and targeted reader. Deriving it
/// selects physical metadata only, without authenticating the stored locator.
pub fn client_saved_run_reference_locator_key(
  namespace_id : String,
  authority_scope_cid : String,
  definition_cid : String,
) -> String {
  @sha.hex(
    @utf8.encode(
      namespace_id +
      "\u{0000}" +
      authority_scope_cid +
      "\u{0000}" +
      definition_cid,
    ),
  )
}

///|
/// Subordinate Journal locator DATA. The physical caller writes this in the
/// same admission transaction, preserves ambiguity between distinct originals,
/// and authenticates epoch/current separately. No Run or permission is issued.
pub fn client_saved_run_reference_locator(
  reference : ClientSubmissionReferenceRecord,
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
) -> Result[(String, Bytes), ClientJournalEncodingIssue] {
  if !client_submission_reference_matches_request(reference, request) ||
    @publication.publication_contract_name(definition) != "run_definition" {
    return Err(Encoding)
  }
  guard @publication.run_definition_namespace(definition) is Some(namespace_id) else {
    return Err(Encoding)
  }
  Ok(
    (
      client_saved_run_reference_locator_key(
        namespace_id,
        client_request_authority_scope_cid(request),
        @publication.publication_contract_identity(definition),
      ),
      @utf8.encode(client_submission_reference_record_wire(reference)),
    ),
  )
}

///|
/// Targeted saved-original selection through a same-snapshot locator. Missing
/// coverage, ambiguity and corruption refuse; None cannot imply fresh work.
/// The original nested Run validator remains mandatory. Explicit integrity
/// inspection stays outside the ordinary read. The same original locator
/// must have its initial revision and byte-exact canonical Reference.
pub fn[E] read_client_saved_run_reference(
  namespace_id : String,
  authority_scope_cid : String,
  definition_cid : String,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  validate_run : (ClientJournalPhysicalRow) -> Result[
    ClientRunJournalInspection,
    E,
  ],
  custody_lost : E,
  read_task_slots? : ((String, Int) -> Result[ClientJournalPhysicalRow?, E])? = None,
) -> Result[ClientSavedSubmissionSnapshot, E] {
  read_client_saved_run_reference_for_original(
    namespace_id,
    authority_scope_cid,
    definition_cid,
    read,
    (_, row, _) => {
      validate_run(row).map(inspection => {
        inspection,
        complete: snapshot => Ok(snapshot),
      })
    },
    custody_lost,
    read_task_slots~,
  )
}

///|
/// The scoped selector is the only consumer of this completion callback.
struct ClientSavedRunInspection[Original, E] {
  inspection : ClientRunJournalInspection
  complete : (ClientSavedSubmissionSnapshot) -> Result[Original, E]
}

///|
/// Retain the same validator's typed original through the scoped Saved read.
/// The original is returned only after the locator, Run, Submission and any
/// funded material slots have passed the common selector.
pub fn[Original, E] read_client_saved_run_reference_for_original(
  namespace_id : String,
  authority_scope_cid : String,
  definition_cid : String,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  inspect : (
    ClientSubmissionReferenceRecord,
    ClientJournalPhysicalRow,
    ClientSubmittedIntent,
  ) -> Result[ClientSavedRunInspection[Original, E], E],
  custody_lost : E,
  read_task_slots? : ((String, Int) -> Result[ClientJournalPhysicalRow?, E])? = None,
  before_construction? : ((ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
  fund_task_read? : ((Int64) -> Result[Unit, E])? = None,
) -> Result[Original, E] {
  let key = client_saved_run_reference_locator_key(
    namespace_id, authority_scope_cid, definition_cid,
  )
  let locator = match read("client_run_reference_index", key) {
    Ok(Some(value)) if value.key == key && value.revision >= 0L => value
    Err(issue) => return Err(issue)
    _ => return Err(custody_lost)
  }
  let wire = @utf8.decode(locator.body) catch { _ => return Err(custody_lost) }
  let reference = match admit_client_submission_reference_record(wire) {
    Ok(value) => value
    Err(_) => return Err(custody_lost)
  }
  fn matches(run : ClientRunJournalInspection) -> Bool {
    client_request_authority_scope_cid(run.request) == authority_scope_cid &&
    @publication.publication_contract_identity(run.definition) == definition_cid &&
    @publication.run_definition_namespace(run.definition) == Some(namespace_id)
  }
  let locator_matches = locator.revision == 0L &&
    wire == client_submission_reference_record_wire(reference)
  let match_before_slots = read_task_slots is Some(_) ||
    fund_task_read is Some(_)
  let inspected : Ref[((ClientSavedSubmissionSnapshot) -> Result[Original, E])?] = Ref(
    None,
  )
  let validate = (row, intent) => {
    inspect(reference, row, intent).bind(value => {
      let run = value.inspection
      // Match the original locator and Run before acquiring any material
      // slots from the same physical Read.
      if match_before_slots && (!locator_matches || !matches(run)) {
        return Err(custody_lost)
      }
      inspected.val = Some(value.complete)
      Ok(run)
    })
  }
  let task_original : ClientTaskMaterialsOriginal[Unit]? = None
  let snapshot = match
    read_client_saved_submission_with_task_original_for_intent(
      reference,
      read,
      validate,
      custody_lost,
      task_original,
      read_task_slots~,
      before_construction~,
      fund_task_read~,
    ) {
    Ok(Some(value)) => value
    Err(issue) => return Err(issue)
    _ => return Err(custody_lost)
  }
  guard snapshot.inspection is Some(run) && inspected.val is Some(original) else {
    return Err(custody_lost)
  }
  if !match_before_slots && (!matches(run) || !locator_matches) {
    return Err(custody_lost)
  }
  original(snapshot)
}

///|
/// The common Saved selector supplies these limits to the local physical point
/// reader. The caller supplies the Run extent from its existing admitted loan.
pub fn client_saved_run_reference_point_extent(
  namespace_name : String,
  run_extent : Int64,
) -> Int64? {
  match namespace_name {
    "client_run_reference_index" =>
      Some(CLIENT_SUBMISSION_REFERENCE_RECORD_BYTES.to_int64())
    "client_submitted_intents" =>
      Some(CLIENT_SUBMITTED_JOURNAL_BODY_BYTES.to_int64())
    "client_runs" if run_extent > 0L => Some(run_extent)
    "client_task_run_materials" =>
      Some(CLIENT_TASK_MATERIAL_SLOT_BYTES.to_int64())
    "client_cancellations" =>
      Some(CLIENT_CANCELLATION_JOURNAL_BODY_BYTES.to_int64())
    "client_cancel_originals" => Some(64L)
    CLIENT_SUBMISSION_PREPARING_ATTEMPT_NAMESPACE =>
      Some(CLIENT_SUBMISSION_PREPARING_ATTEMPT_BODY_BYTES.to_int64())
    CLIENT_REQUEST_CANCELLATION_NAMESPACE =>
      Some(CLIENT_REQUEST_CANCELLATION_TRANSFER_BODY_BYTES.to_int64())
    _ => None
  }
}
