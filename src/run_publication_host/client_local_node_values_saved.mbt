///|
/// Exact retained Values metadata from the same physical Saved Read. The
/// publication chain, named Result authority and close still have their owners.
struct ClientLocalNodeValuesSaved {
  snapshot : ClientSavedSubmissionSnapshot
  policy : ClientLocalRunPolicyOriginal
  observation : ClientRunObservationOriginals
  publication_binding : String?
}

///|
/// Verify the selected Run with the canonical reference obtained from that
/// Read's own locator. The Host owns current authorization on this Read.
pub fn[E] read_client_local_node_values_saved(
  namespace_id : String,
  authority_scope_cid : String,
  definition_cid : String,
  selected_policy : ClientLocalNodeValuesInstalledPolicy,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  fund_submission : (ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  fund_run : (ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  custody_lost : E,
  missing_locator? : E? = None,
) -> Result[ClientLocalNodeValuesSaved, E] {
  fn read_original(
    namespace_name : String,
    key : String,
  ) -> Result[ClientJournalPhysicalRow?, E] {
    let limit = match namespace_name {
      "client_run_reference_index" => CLIENT_SUBMISSION_REFERENCE_RECORD_BYTES
      "client_submitted_intents" => CLIENT_SUBMITTED_JOURNAL_BODY_BYTES
      "client_runs" => CLIENT_RUN_JOURNAL_BODY_BYTES
      "client_cancellations" => CLIENT_CANCELLATION_JOURNAL_BODY_BYTES
      "client_cancel_originals" => 64
      _ => return Err(custody_lost)
    }
    match read(namespace_name, key, limit.to_int64()) {
      Ok(Some(row)) if row.body.length() > limit => Err(custody_lost)
      Ok(None) if namespace_name == "client_run_reference_index" =>
        match missing_locator {
          Some(issue) => Err(issue)
          None => Ok(None)
        }
      observed => observed
    }
  }
  let selected : Ref[ClientLocalRunPolicyOriginal?] = Ref(None)
  let retained : Ref[ClientRunObservationOriginals?] = Ref(None)
  let publication_binding : Ref[String?] = Ref(None)
  let snapshot = match
    read_client_saved_run_reference_for_original(
      namespace_id,
      authority_scope_cid,
      definition_cid,
      read_original,
      (reference, row) => {
        inspect_client_local_node_values_run(
          reference,
          row,
          fund_run,
          custody_lost,
          validate_policy=Some((body, request, definition) => {
            match admit_client_local_node_values_policy(
              body, selected_policy, reference, request, definition,
            ) {
              Ok(policy) => {
                selected.val = Some(policy)
                true
              }
              Err(_) => false
            }
          }),
          retain_publication_binding=Some(binding => {
            publication_binding.val = binding
          }),
        ).map(value => {
          let (inspection, observation) = value
          retained.val = Some(observation)
          inspection
        })
      },
      custody_lost,
      confirm_original_locator=true,
      before_construction=Some(fund_submission),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard selected.val is Some(policy) && retained.val is Some(observation) else {
    return Err(custody_lost)
  }
  match
    confirm_client_saved_submission_cancellation(
      snapshot, read_original, custody_lost,
    ) {
    Ok(true) =>
      Ok({
        snapshot,
        policy,
        observation,
        publication_binding: publication_binding.val,
      })
    Ok(false) => Err(custody_lost)
    Err(issue) => Err(issue)
  }
}

///|
pub fn client_local_node_values_saved_originals(
  value : ClientLocalNodeValuesSaved,
) -> (
  ClientSavedSubmissionSnapshot,
  ClientLocalRunPolicyOriginal,
  ClientRunObservationOriginals,
) {
  (value.snapshot, value.policy, value.observation)
}

///|
/// Exact binding decoded from this same authenticated Run row. The selected
/// publication namespace, authority and live physical Store remain separate.
pub fn client_local_node_values_saved_publication_binding(
  value : ClientLocalNodeValuesSaved,
) -> String? {
  value.publication_binding
}

///|
fn[E] inspect_client_local_node_values_run(
  reference : ClientSubmissionReferenceRecord,
  row : ClientJournalPhysicalRow,
  fund_run : (ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  custody_lost : E,
  validate_policy? : ((Bytes, ClientRequestIdentity, @publication.PublicationContract) -> Bool)? = None,
  retain_publication_binding? : ((String?) -> Unit)? = None,
) -> Result[
  (ClientRunJournalInspection, ClientRunObservationOriginals),
  E,
] {
  guard row.revision >= 0L &&
    row.body.length() <= CLIENT_RUN_JOURNAL_BODY_BYTES &&
    decode_client_run_journal_row_with_observation_originals(
      row.body,
      before_construction=Some(fund_run),
    )
    is Ok((run, Some(policy_wire), Some(observation_wire))) &&
    row.key == client_request_scope_cid(run.request) &&
    client_request_input_cid(run.request) ==
    source_free_caller_input_intent_cid() &&
    run.checkpoint is None &&
    run.task_materials_cid is None &&
    run.effect_material_originals is None &&
    client_submission_reference_matches_request(reference, run.request) &&
    restore_client_run_observation_originals_wire(
      run.definition,
      observation_wire,
      CLIENT_RUN_JOURNAL_BODY_BYTES,
      8192,
      64,
    )
    is Ok(observation) else {
    return Err(custody_lost)
  }
  let body = @utf8.encode(policy_wire)
  let admitted = match validate_policy {
    Some(validate) => validate(body, run.request, run.definition)
    None =>
      validate_client_local_run_policy_original_run(
        body, run.request, run.definition,
      ) is Ok(_)
  }
  guard admitted else { return Err(custody_lost) }
  let inspection : ClientRunJournalInspection = {
    request: run.request,
    definition: run.definition,
    checkpoint: None,
    cancellation_head: run.cancellation_head,
    task_materials_cid: None,
  }
  if retain_publication_binding is Some(retain) {
    retain(run.publication_binding)
  }
  Ok((inspection, observation))
}
