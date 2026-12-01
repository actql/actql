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
/// inspection and legacy indexing stay outside ordinary read/open. A caller
/// selecting immutable confirmation keeps the original row in this Read
/// through nested Run validation and then checks its initial revision.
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
  confirm_original_locator? : Bool = false,
) -> Result[ClientSavedSubmissionSnapshot, E] {
  read_client_saved_run_reference_for_original(
    namespace_id,
    authority_scope_cid,
    definition_cid,
    read,
    (_, row) => validate_run(row),
    custody_lost,
    read_task_slots~,
    confirm_original_locator~,
  )
}

///|
fn[E] read_client_saved_run_reference_for_original(
  namespace_id : String,
  authority_scope_cid : String,
  definition_cid : String,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  inspect : (ClientSubmissionReferenceRecord, ClientJournalPhysicalRow) -> Result[
    ClientRunJournalInspection,
    E,
  ],
  custody_lost : E,
  read_task_slots? : ((String, Int) -> Result[ClientJournalPhysicalRow?, E])? = None,
  confirm_original_locator? : Bool = false,
  before_construction? : ((ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
) -> Result[ClientSavedSubmissionSnapshot, E] {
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
  let validate_run = row => inspect(reference, row)
  let validate = match read_task_slots {
    None => validate_run
    Some(_) =>
      row => {
        // A selected physical batch may start only after the exact Run
        // scope, Definition and namespace have been matched.
        validate_run(row).bind(run => {
          if matches(run) {
            Ok(run)
          } else {
            Err(custody_lost)
          }
        })
      }
  }
  let snapshot = match
    read_client_saved_submission(
      reference,
      read,
      validate,
      custody_lost,
      read_task_slots~,
      before_construction~,
    ) {
    Ok(Some(value)) => value
    Err(issue) => return Err(issue)
    _ => return Err(custody_lost)
  }
  guard snapshot.inspection is Some(run) else { return Err(custody_lost) }
  if !matches(run) {
    return Err(custody_lost)
  }
  // Nested validation completed on the selected reference. Check that the
  // same physical row still has its initial revision and exact canonical wire.
  if confirm_original_locator &&
    (
      locator.revision != 0L ||
      wire != client_submission_reference_record_wire(reference)
    ) {
    return Err(custody_lost)
  }
  Ok(snapshot)
}
