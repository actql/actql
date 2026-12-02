///|
/// Physical ceiling of one Run row. It carries the run observation originals,
/// so it keeps about 4x headroom over the 40-branch UNION ALL plan (a
/// 246,209-byte compiled plan, escaped twice into the row). Bounds remain
/// fixed; deriving them from the admitted request is left to the shared
/// operation layer.
pub const CLIENT_RUN_JOURNAL_BODY_BYTES : Int = 4194304

///|
/// Ceiling of the run observation originals (compiled plan, plan view and
/// interactive evidence) inside one Run row.
pub const CLIENT_RUN_OBSERVATION_BYTES : Int = 2097152

///|
/// Node ceiling of the same run observation originals.
pub const CLIENT_RUN_OBSERVATION_NODES : Int = 262144

///|
/// Physical ceiling of one submitted-intent row on the shared Local path. It
/// carries the admitted intent, so it is sized with about 4x headroom over the
/// documented 100,000-row numeric intent (a 1,489,827-byte row). Bounds remain
/// fixed; deriving them from the admitted request is left to the shared
/// operation layer.
const CLIENT_SUBMITTED_JOURNAL_BODY_BYTES : Int = 8388608

///|
/// The former 256 KiB row profile. Saved status updates keep it as their
/// reservation floor so small rows do not reserve the full row ceiling.
const CLIENT_SUBMITTED_JOURNAL_LEGACY_BODY_BYTES : Int = 262144

///|
/// Node ceiling of one restored submitted intent, about 4x the worst case
/// (744,914 nodes) of the documented 1,489,827-byte numeric row.
pub const CLIENT_SUBMITTED_INTENT_MAX_NODES : Int = 3000000

///|
/// The submitted-intent row ceiling for Host point readers.
pub fn client_submitted_journal_body_bytes() -> Int64 {
  CLIENT_SUBMITTED_JOURNAL_BODY_BYTES.to_int64()
}

///|
/// The first Node admission retains the exact Preparing row and the
/// original compiler and Run facts. It has no public Submission outcome.
struct ClientLocalNodeValuesAdmission {
  preparing : ClientJournalPhysicalRow
  reference : ClientSubmissionReferenceRecord
  request : ClientRequestIdentity
  definition : @publication.PublicationContract
  intent : ClientSubmittedIntent
  observation : ClientRunObservationOriginals
  result_policy : @publication.CapturedEffectDependencyBody?
  infer_materials : ClientCapturedInferRunMaterials?
  captured_task_materials : ClientCapturedTaskRunMaterials?
}

///|
pub(all) enum ClientLocalNodeValuesAdmissionIssue {
  ForeignValues
  ForeignPreparation
  InvalidRunClock
  InactiveSubmission
} derive(Eq, Debug)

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
  original_compilation : ClientRunCompilation,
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
  infer_materials? : ClientCapturedInferRunMaterials? = None,
  captured_task_materials? : ClientCapturedTaskRunMaterials? = None,
  compiled_plan_view? : String? = None,
  encode_construction? : ((Int, Int, Int) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ])? = None,
) -> Result[ClientLocalNodeValuesAdmission, ClientLocalNodeValuesAdmissionIssue] {
  if !client_compiled_run_matches_pure_compilation(
      compiled, prepared, original_compilation,
    ) ||
    !client_compiled_run_has_original_definition(compiled, definition) {
    return Err(ForeignValues)
  }
  let matches_materials = match (infer_materials, captured_task_materials) {
    (None, None) =>
      client_request_input_cid(request) == source_free_caller_input_intent_cid() &&
      (
        original_compilation is Values(_) ||
        (
          original_compilation is Tasks(_) &&
          client_compiled_local_execution_owner(compiled, definition)
        )
      )
    (Some(material), None) =>
      original_compilation is Tasks(_) &&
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
  match encode_construction {
    // A fresh Preparing row is exactly the canonical row of this reference
    // and held intent, with no admission or problem. Comparing its bytes with
    // that funded encoding checks the same fields as decoding it again,
    // without a second canonical tree of a large intent.
    Some(fund) => {
      // The encoder reports its running writer size. Reserve only the growth
      // over what is already funded so batches are not counted repeatedly;
      // the writer inventory is affine in bytes, so the deltas cover it.
      let funded = Ref(0)
      let grow = (bytes, nodes, depth) => {
        if bytes <= funded.val {
          Ok(())
        } else {
          fund(bytes - funded.val, nodes, depth).map(_ => funded.val = bytes)
        }
      }
      guard client_submitted_intent_journal_row_body(
          client_submission_reference_record_wire(reference),
          intent,
          before_construction=Some(grow),
        )
        is Ok(expected) &&
        expected == preparing.body else {
        return Err(ForeignPreparation)
      }
    }
    None => {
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
    }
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
    observation,
    result_policy: compiled.source_free_result_policy,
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
