///|
/// Checked data from one retained Run row. A Host still owns the Read,
/// current authority, and admission of the installed policy and read selection.
pub struct ClientSavedRunOriginal {
  reference : ClientSubmissionReferenceRecord
  run : ClientRunJournalEncoding
  revision : Int64
  policy : Bytes
  observation : ClientRunObservationOriginals
}

///|
/// Verify the physical coordinate and signed Reference for an already decoded
/// Run. The caller owns decoding or borrows a decoded row in the same Read.
pub fn client_saved_run_reference_matches_row(
  reference : ClientSubmissionReferenceRecord,
  request : ClientRequestIdentity,
  key : String,
  revision : Int64,
  body_bytes : Int,
) -> Bool {
  revision >= 0L &&
  body_bytes > 0 &&
  body_bytes <= CLIENT_RUN_JOURNAL_BODY_BYTES &&
  key == client_request_scope_cid(request) &&
  client_submission_reference_matches_request(reference, request)
}

///|
/// Restore the existing row, scoped Reference and observation together. A
/// source-free caller retains its stricter shape. Task and Effect callers
/// still have to confirm their original companion material before exposure.
pub fn[E] inspect_client_saved_run_original(
  reference : ClientSubmissionReferenceRecord,
  row : ClientJournalPhysicalRow,
  custody_lost : E,
  before_construction? : ((ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
  retained_identity? : (ClientRequestIdentity, @publication.PublicationContract)? = None,
  source_free? : Bool = false,
  invalid_observation? : E? = None,
) -> Result[ClientSavedRunOriginal, E] {
  guard row.revision >= 0L && row.body.length() <= CLIENT_RUN_JOURNAL_BODY_BYTES else {
    return Err(custody_lost)
  }
  let decoded = match retained_identity {
    None =>
      decode_client_run_journal_row_with_observation_originals(
        row.body,
        before_construction~,
      )
    Some((request, definition)) =>
      decode_client_run_journal_row_with_retained_identity(
        row.body,
        request,
        definition,
        before_construction~,
      )
  }
  guard decoded is Ok((run, Some(policy), Some(observation_wire))) &&
    client_saved_run_reference_matches_row(
      reference,
      run.request,
      row.key,
      row.revision,
      row.body.length(),
    ) else {
    return Err(custody_lost)
  }
  if source_free &&
    (
      client_request_input_cid(run.request) !=
      source_free_caller_input_intent_cid() ||
      run.checkpoint is Some(_) ||
      run.task_materials_cid is Some(_) ||
      run.effect_material_originals is Some(_)
    ) {
    return Err(custody_lost)
  }
  guard restore_client_run_observation_originals_wire(
      run.definition,
      observation_wire,
      CLIENT_RUN_JOURNAL_BODY_BYTES,
      8192,
      64,
      program=Some(client_request_program_cid(run.request)),
    )
    is Ok(observation) else {
    return Err(invalid_observation.unwrap_or(custody_lost))
  }
  Ok({
    reference,
    run,
    revision: row.revision,
    policy: @utf8.encode(policy),
    observation,
  })
}

///|
pub fn client_saved_run_originals(
  original : ClientSavedRunOriginal,
) -> (ClientRunJournalEncoding, Int64, ClientRunObservationOriginals) {
  (original.run, original.revision, original.observation)
}

///|
/// Validate the retained policy's Run correspondence for an existing
/// Journal observation that does not select installed read authority.
pub fn validate_client_saved_run_original_policy(
  original : ClientSavedRunOriginal,
) -> Result[Unit, ClientLocalRunPolicyProfileIssue] {
  validate_client_local_run_policy_original_run(
    original.policy,
    original.run.request,
    original.run.definition,
  )
}

///|
/// Match the retained policy to the actual installed originals without a new
/// clock observation or policy issuance.
pub fn admit_client_saved_run_original_policy(
  original : ClientSavedRunOriginal,
  profile : ClientLocalRunPolicyProfile,
  adoption_cid : String,
  read_selection_cid : String,
  admit_alternate_read_selection? : ((String) -> Bool)? = None,
) -> Result[ClientLocalRunPolicyOriginal, ClientLocalRunPolicyProfileIssue] {
  admit_client_local_run_policy_original(
    original.policy,
    profile,
    original.reference,
    original.run.request,
    original.run.definition,
    adoption_cid,
    read_selection_cid,
    admit_alternate_read_selection~,
  )
}

///|
/// Inspection for the existing source-free paths. Other callers retain
/// their original Checkpoint and task-material companion selection.
fn client_saved_source_free_run_inspection(
  original : ClientSavedRunOriginal,
) -> ClientRunJournalInspection {
  let run = original.run
  {
    request: run.request,
    definition: run.definition,
    checkpoint: None,
    cancellation_head: run.cancellation_head,
    task_materials_cid: None,
  }
}

///|
fn[E] inspect_client_saved_source_free_run(
  reference : ClientSubmissionReferenceRecord,
  row : ClientJournalPhysicalRow,
  fund : (ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  custody_lost : E,
) -> Result[ClientRunJournalInspection, E] {
  inspect_client_saved_run_original(
    reference,
    row,
    custody_lost,
    before_construction=Some(fund),
    source_free=true,
  ).bind(original => {
    match validate_client_saved_run_original_policy(original) {
      Ok(_) => Ok(client_saved_source_free_run_inspection(original))
      Err(_) => Err(custody_lost)
    }
  })
}
