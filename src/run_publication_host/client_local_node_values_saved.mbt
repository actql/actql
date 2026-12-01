///|
/// Exact retained Run metadata from the same physical Saved Read. The
/// publication chain, named Result authority and close still have their owners.
struct ClientLocalNodeValuesSaved {
  snapshot : ClientSavedSubmissionSnapshot
  policy : ClientLocalRunPolicyOriginal
  observation : ClientRunObservationOriginals
  publication_binding : String?
  publication_policy_original : String?
}

///|
/// Verify the selected Run with the canonical reference obtained from that
/// Read's own locator. A retained task-material pointer selects its original
/// funded companion slots. The Host owns current authorization on this Read.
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
  fund_task_read~ : (Int64) -> Result[Unit, E],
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
      "client_task_run_materials" => CLIENT_TASK_MATERIAL_SLOT_BYTES
      "client_cancellations" => CLIENT_CANCELLATION_JOURNAL_BODY_BYTES
      "client_cancel_originals" => 64
      CLIENT_SUBMISSION_PREPARING_ATTEMPT_NAMESPACE =>
        CLIENT_SUBMISSION_PREPARING_ATTEMPT_BODY_BYTES
      CLIENT_REQUEST_CANCELLATION_NAMESPACE =>
        CLIENT_REQUEST_CANCELLATION_TRANSFER_BODY_BYTES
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
  let publication_policy_original : Ref[String?] = Ref(None)
  let snapshot = match
    read_client_saved_run_reference_for_original(
      namespace_id,
      authority_scope_cid,
      definition_cid,
      read_original,
      (reference, row) => {
        let original = inspect_client_saved_run_original(
          reference,
          row,
          custody_lost,
          before_construction=Some(fund_run),
        )
        original.bind(value => {
          let (run, _, observation) = client_saved_run_originals(value)
          if run.checkpoint is Some(_) ||
            run.effect_material_originals is Some(_) ||
            client_request_input_cid(run.request) !=
            source_free_caller_input_intent_cid() {
            return Err(custody_lost)
          }
          guard admit_client_saved_run_original_policy(
              value.policy_evidence(),
              selected_policy.profile,
              selected_policy.adoption_cid,
              @publication.local_sdk_result_read_selection_cid(
                selected_policy.read,
              ),
            )
            is Ok(policy) else {
            return Err(custody_lost)
          }
          selected.val = Some(policy)
          retained.val = Some(observation)
          publication_binding.val = run.publication_binding
          publication_policy_original.val = run.publication_policy_originals
          let inspection = client_saved_source_free_run_inspection(value)
          Ok({ ..inspection, task_materials_cid: run.task_materials_cid, })
        })
      },
      custody_lost,
      before_construction=Some(fund_submission),
      fund_task_read=Some(fund_task_read),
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
        publication_policy_original: publication_policy_original.val,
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
/// The retained Policy packet from the Run already decoded on this Saved Read.
pub fn client_local_node_values_saved_publication_policy(
  value : ClientLocalNodeValuesSaved,
) -> String? {
  value.publication_policy_original
}
