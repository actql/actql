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
struct ClientSavedRunLocatorsPlan {
  by_id : ClientSavedRunIdLocatorPlan
  by_definition : ClientJournalPhysicalMutation?
}

///|
/// Select both indexes for the same authenticated Run. A competing reference
/// must return through the caller's existing original Reader and epoch check.
pub fn[E] prepare_client_saved_run_locators(
  reference : ClientSubmissionReferenceRecord,
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  point_read : (ClientJournalPhysicalBodyTarget) -> Result[
    ClientJournalPhysicalRow?,
    E,
  ],
  inspect_original : (ClientSubmissionReferenceRecord) -> Result[
    (ClientRequestIdentity, @publication.PublicationContract),
    E,
  ],
) -> Result[ClientSavedRunLocatorsPlan, ClientSavedRunIdLocatorIssue[E]] {
  let competing : Ref[
    (String, (ClientRequestIdentity, @publication.PublicationContract))?,
  ] = Ref(None)
  let (by_id, body) = match
    prepare_client_saved_run_id_locator_with_body(
      reference,
      request,
      definition,
      point_read,
      original => {
        inspect_original(original).map(facts => {
          competing.val = Some(
            (client_submission_reference_record_wire(original), facts),
          )
          facts
        })
      },
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @publication.run_definition_namespace(definition) is Some(namespace_id) else {
    return Err(InvalidOriginal)
  }
  let scope = client_request_authority_scope_cid(request)
  let definition_cid = by_id.definition_cid
  let point : ClientJournalPhysicalBodyTarget = {
    key: {
      namespace_name: CLIENT_LOCAL_RUN_REFERENCE_INDEX_NAMESPACE,
      key: client_saved_run_reference_locator_key(
        namespace_id, scope, definition_cid,
      ),
    },
    max_body_bytes: CLIENT_SUBMISSION_REFERENCE_RECORD_BYTES.to_int64(),
  }
  prepare_client_saved_run_locator_mutation(
    point,
    scope,
    body,
    client_local_run_reference_index_ambiguous_body(),
    point_read,
    original => {
      if competing.val is Some((observed, facts)) &&
        client_submission_reference_record_wire(original) == observed {
        Ok(facts)
      } else {
        inspect_original(original)
      }
    },
    (original, earlier_request, earlier_definition) => {
      client_submission_reference_matches_request(original, earlier_request) &&
      client_request_authority_scope_cid(earlier_request) == scope &&
      @publication.run_definition_namespace(earlier_definition) ==
      Some(namespace_id) &&
      @publication.publication_contract_identity(earlier_definition) ==
      definition_cid
    },
  ).map(parts => { by_id, by_definition: parts.1, })
}

///|
/// Apply the selected mutations in the original Journal Write. The physical
/// caller owns the transaction and returns its actual acknowledgement.
pub fn ClientSavedRunLocatorsPlan::mutations(
  self : ClientSavedRunLocatorsPlan,
) -> Array[ClientJournalPhysicalMutation] {
  let rows : Array[ClientJournalPhysicalMutation] = []
  if self.by_id.mutation is Some(row) {
    rows.push(row)
  }
  if self.by_definition is Some(row) {
    rows.push(row)
  }
  rows
}

///|
/// Borrow both initial insertions when the original Write requires both
/// locators to be unoccupied.
pub fn ClientSavedRunLocatorsPlan::first_insertions(
  self : ClientSavedRunLocatorsPlan,
) -> (
  ClientSavedRunIdLocatorPlan,
  ClientJournalPhysicalMutation,
  ClientJournalPhysicalMutation,
)? {
  guard self.by_id.mutation is Some(by_id) &&
    by_id.expected_revision is None &&
    self.by_definition is Some(by_definition) &&
    by_definition.expected_revision is None else {
    return None
  }
  Some((self.by_id, by_id, by_definition))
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
  read_task_slots~ : ((String, Int32) -> Result[ClientJournalPhysicalRow?, E])? = None,
  fund_task_read~ : ((Int64) -> Result[Unit, E])? = None,
  before_construction~ : ((ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
  missing_locator~ : E? = None,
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
    fund_task_read~,
    before_construction~,
    missing_locator~,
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
  read_task_slots~ : ((String, Int32) -> Result[ClientJournalPhysicalRow?, E])? = None,
  before_construction~ : ((ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
  fund_task_read~ : ((Int64) -> Result[Unit, E])? = None,
  missing_locator~ : E? = None,
) -> Result[Original, E] {
  let key = client_saved_run_reference_locator_key(
    namespace_id, authority_scope_cid, definition_cid,
  )
  let locator = match read(CLIENT_LOCAL_RUN_REFERENCE_INDEX_NAMESPACE, key) {
    Ok(None) => return Err(missing_locator.unwrap_or(custody_lost))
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
    read_client_saved_submission_at(
      client_submission_reference_record_request_id(reference),
      read,
      validate,
      custody_lost,
      task_original,
      expected_reference=Some(reference),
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
    CLIENT_LOCAL_RUN_REFERENCE_INDEX_NAMESPACE =>
      Some(CLIENT_SUBMISSION_REFERENCE_RECORD_BYTES.to_int64())
    "client_submitted_intents" =>
      Some(CLIENT_SUBMITTED_JOURNAL_BODY_BYTES.to_int64())
    "client_runs" if run_extent > 0L => Some(run_extent)
    "client_task_run_materials" =>
      Some(CLIENT_TASK_MATERIAL_SLOT_BYTES.to_int64())
    CLIENT_EFFECT_LEDGER_ENTRY_NAMESPACE =>
      Some(client_effect_ledger_wire_limits().max_wire_bytes.to_int64())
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
