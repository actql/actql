///|
pub const CLIENT_RUN_JOURNAL_BODY_BYTES : Int32 = 131072

///|
const CLIENT_SUBMITTED_JOURNAL_BODY_BYTES : Int32 = 262144

///|
// The funded row codec takes Int32 byte counts and uses the existing
// writer's addressable extent. This is not a retained-intent budget.
const CLIENT_FUNDED_SUBMITTED_JOURNAL_BODY_BYTES : Int32 = 2147483518

///|
/// The first Node admission retains the exact Preparing row and the
/// original compiler and Run facts. It has no public Submission outcome.
struct ClientLocalNodeValuesAdmission {
  preparing : ClientJournalPhysicalRow
  reference : ClientSubmissionReferenceRecord
  request : ClientRequestIdentity
  definition : @publication.PublicationContract
  intent : ClientSubmittedIntent
  submission_observed_at : Double
  observation : ClientRunObservationOriginals
  compiled : ClientCompiledRun
  infer_materials : ClientCapturedInferRunMaterials?
  captured_task_materials : ClientCapturedTaskRunMaterials?
}

///|
#derive(Eq, Debug)
pub(all) enum ClientLocalNodeValuesAdmissionIssue {
  ForeignValues
  ForeignPreparation
  InvalidRunClock
  InactiveSubmission
}

///|
pub fn client_local_node_values_preparing_point(
  reference : ClientSubmissionReferenceRecord,
) -> (ClientJournalPhysicalKey, Int64) {
  (
    {
      namespace_name: "client_submitted_intents",
      key: client_submission_reference_record_request_id(reference),
    },
    CLIENT_SUBMITTED_JOURNAL_BODY_BYTES.to_int64(),
  )
}

///|
/// Called before the first Run write with the held compilation and the original
/// Preparing and its accepted time selected by the authenticated Journal owner.
/// The current observation is separate from that persisted acceptance. Decoding
/// or comparing these facts does not accept a Run, dispatch or finalize a Submission.
pub fn prepare_client_local_node_values_admission(
  prepared : PreparedClientProgram,
  compiled : ClientCompiledRun,
  original_compilation : ClientRunCompilation?,
  definition : @publication.PublicationContract,
  request : ClientRequestIdentity,
  reference : ClientSubmissionReferenceRecord,
  intent : ClientSubmittedIntent,
  preparing : ClientJournalPhysicalRow,
  run_started_at : String,
  submission_observed_at : Double,
  before_construction : (ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  infer_materials~ : ClientCapturedInferRunMaterials? = None,
  captured_task_materials~ : ClientCapturedTaskRunMaterials? = None,
  terminal_content~ : ClientSerializationPlanGraph? = None,
  compiled_plan_view~ : String? = None,
) -> Result[ClientLocalNodeValuesAdmission, ClientLocalNodeValuesAdmissionIssue] {
  if !client_compiled_run_has_original_definition(compiled, definition) {
    return Err(ForeignValues)
  }
  let matches_materials = match (original_compilation, terminal_content) {
    (Some(original), None) if client_compiled_run_matches_pure_compilation(
        compiled, prepared, original,
      ) =>
      match (infer_materials, captured_task_materials) {
        (None, None) =>
          client_request_input_cid(request) ==
          source_free_caller_input_intent_cid() &&
          (
            original is Values(_) ||
            (
              original is Tasks(_) &&
              client_compiled_local_execution_owner(compiled, definition)
            )
          )
        (Some(material), None) =>
          original is Tasks(_) &&
          physical_equal(material.request, request) &&
          physical_equal(material.compiled, compiled) &&
          physical_equal(material.definition, definition) &&
          client_compiled_run_has_infers(compiled)
        (None, Some(material)) =>
          captured_task_input_matches_submission(request, intent) &&
          physical_equal(material.request, request) &&
          physical_equal(material.compiled, compiled) &&
          physical_equal(material.definition, definition)
        (Some(_), Some(_)) => false
      }
    (None, Some(content)) =>
      infer_materials is None &&
      compiled.compilation is Tasks(tasks) &&
      tasks.serialization is Some(selected) &&
      physical_equal(selected, content) &&
      (if @strategy.graph_source_free_inputs_complete(compiled.owner.graph) {
        captured_task_materials is None &&
        client_compiled_local_source_free(compiled) &&
        client_request_input_cid(request) ==
        source_free_caller_input_intent_cid()
      } else {
        prepared_client_acquisition_count(compiled.owner) > 0 &&
        !prepared_client_uses_graph_carrier(compiled.owner) &&
        !@strategy.graph_program_has_effects(compiled.owner.graph) &&
        tasks.infers.is_empty() &&
        captured_task_materials is Some(material) &&
        physical_equal(material.request, request) &&
        physical_equal(material.compiled, compiled) &&
        physical_equal(material.definition, definition) &&
        captured_task_input_matches_submission(request, intent)
      })
    _ => false
  }
  if !matches_materials ||
    validate_client_run_binding(request, prepared, compiled, definition)
    is Err(_) {
    return Err(ForeignValues)
  }
  if !client_local_node_values_run_lifetime(definition, run_started_at) {
    return Err(InvalidRunClock)
  }
  let (target, bound) = client_local_node_values_preparing_point(reference)
  if preparing.key != target.key ||
    preparing.revision < 0L ||
    preparing.body.length().to_int64() > bound ||
    !client_submission_reference_matches_request(reference, request) {
    return Err(ForeignPreparation)
  }
  let retained = match
    decode_client_submitted_journal_row(
      preparing.body,
      before_construction=Some(before_construction),
    ) {
    Ok(value) => value
    Err(_) => return Err(ForeignPreparation)
  }
  if client_submission_reference_record_wire(retained.reference) !=
    client_submission_reference_record_wire(reference) ||
    retained.run_admission is Some(_) ||
    retained.preparation_problem is Some(_) ||
    client_submitted_intent_wire(retained.intent) !=
    client_submitted_intent_wire(intent) {
    return Err(ForeignPreparation)
  }
  let epoch = client_submission_epoch_token_body(
    client_submission_reference_record_epoch(reference),
  )
  // Fresh insertion admits the epoch before storing Preparing. This exact
  // accepted row retains the authenticated reference as the floor advances.
  guard submission_epoch_validity(epoch, submission_observed_at)
    is Ok(Admissible | Expired) else {
    return Err(InactiveSubmission)
  }
  let observation = match
    capture_client_run_observation_originals(compiled, definition).bind(original => {
      match compiled_plan_view {
        None => Ok(original)
        Some(view) =>
          bind_client_run_observation_plan(
            original,
            { plan: client_compiled_run_plan(compiled), view, },
            definition,
            client_request_program_cid(request),
          )
      }
    }) {
    Ok(value) => value
    Err(_) => return Err(ForeignValues)
  }
  Ok({
    preparing,
    reference,
    request,
    definition,
    intent,
    submission_observed_at,
    observation,
    compiled,
    infer_materials,
    captured_task_materials,
  })
}

///|
/// This exact point guard and the immutable Run originals belong to one
/// proposed admission. Only the owning Write may confirm them together.
pub fn client_local_node_values_admission_originals(
  value : ClientLocalNodeValuesAdmission,
) -> (
  ClientJournalPhysicalRow,
  ClientSubmissionReferenceRecord,
  ClientRequestIdentity,
  @publication.PublicationContract,
  ClientSubmittedIntent,
  ClientRunObservationOriginals,
) {
  (
    value.preparing,
    value.reference,
    value.request,
    value.definition,
    value.intent,
    value.observation,
  )
}
