///|
// Same-owner first-capture binding. The saved DATA reader cannot create this
// admission ticket or substitute metadata from another checked Run.
priv struct NativeClientCapturedRunPlan {
  program_cid : String
  definition_cid : String
  prepared : String
  authorization : String
  original : @host.ClientRunObservationPlan
  explanation_facts : Bytes?
}

///|
// LogicalMap/0.1 lacks SERIALIZE. Only the genuine terminal Content
// compiler makes its optional static view unavailable at Native admission.
// The caller still binds and retains the same checked Run and authorization.
fn native_terminal_content_omits_static_plan(
  prepared : @host.PreparedClientProgram,
  compiled : @host.ClientCompiledRun,
) -> Bool {
  @host.client_compiled_run_matches(compiled, prepared) &&
  compiled.compilation is @host.Tasks(original) &&
  physical_equal(original.owner, prepared) &&
  original.serialization is Some(content) &&
  physical_equal(content.owner, prepared) &&
  (
    original.infers.is_empty() ||
    native_file_model_content_task(original) is Some(_)
  )
}

///|
fn capture_native_run_plan_original(
  prepared : @host.PreparedClientProgram,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  before_construction~ : ((Int64, Int64, Int64) -> Result[
    Unit,
    NativeClientRunJournalIssue,
  ])? = None,
  try_explanation~ : ((Int64, Int64, Int64) -> Result[
    Bool,
    NativeClientRunJournalIssue,
  ])? = None,
) -> Result[NativeClientCapturedRunPlan, NativeClientRunJournalIssue] {
  if !@host.client_compiled_run_matches(compiled, prepared) ||
    @host.check_client_compiled_run_definition(compiled, definition) is Err(_) {
    return Err(ForeignRun)
  }
  let capture = match before_construction {
    Some(reserve) =>
      native_funded_static_compilation_plan_view(
        prepared,
        compiled.compilation,
        reserve,
        explanation=try_explanation.map(admit => (compiled, admit)),
      )
    // The unowned legacy API retains its finite codec profile. A larger view
    // is admitted only through the original Read constructor callback above.
    None =>
      @host.client_compiled_run_static_plan_view(
        compiled, prepared, 65536, 8192, 64,
      )
      .map(wire => (wire, None))
      .map_err(_ => UnsupportedPreparation)
  }
  let (view, explanation_facts) = match capture {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let original : @host.ClientRunObservationPlan = {
    plan: @host.client_compiled_run_plan(compiled),
    view,
  }
  // The immutable typed issuer already sealed keys/map and checked the final
  // shape from this SAME checked owner and compiled Plan. Keep its provenance
  // ticket; do not reparse the fresh view as if it were cold stored bytes.
  Ok({
    program_cid: @host.prepared_client_identity(prepared).program_definition_cid,
    definition_cid: @publication.publication_contract_identity(definition),
    prepared: @publication.run_evidence_value_json(
      @host.client_compiled_run_prepared(compiled),
    ),
    authorization: @publication.run_evidence_value_json(
      @host.client_compiled_run_authorization(compiled),
    ),
    original,
    explanation_facts,
  })
}

///|
// One Tasks variant (header/reference) plus its reservation closure
// (header/reference/two scalar words). This immutable quotation is prepared
// at module load, never allocated by the unbacked request constructor.
let native_effect_plan_projection_hold_bytes : Int64 = @execution.preparation_representation_cost({
    record_headers: 2L,
    reference_slots: 2L,
    scalar_words: 2L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  },
).unwrap()

///|
// Capture the SAME Effect compiler's computation Plan at first acceptance.
// Reading its original Task component issues no Effect-free Run, permission,
// authorization or replacement compiler. Saved can only read this stored view.
// Both callers first obtain the actual checked observation from the existing
// Core binding. Keep those SAME evidence objects; do not allocate another
// bound Effect Run merely to inspect metadata before its construction quote.
fn capture_native_effect_run_plan_original(
  prepared : @host.PreparedClientEffectComputation,
  allowed : @host.ClientEffectAllowedRun,
  definition : @publication.PublicationContract,
  observation : @host.ClientRunObservationOriginals,
  before_construction~ : ((Int64, Int64, Int64) -> Result[
    Unit,
    NativeClientRunJournalIssue,
  ])? = None,
) -> Result[NativeClientCapturedRunPlan, NativeClientRunJournalIssue] {
  let task = allowed.compilation.compiled
  if !physical_equal(allowed.compilation.owner, prepared) ||
    !physical_equal(observation.prepared(), allowed.prepared) ||
    !physical_equal(observation.authorization(), allowed.authorization) ||
    !@publication.saved_compiled_plan_matches_definition(
      task.compiled_plan,
      definition,
      None,
    ) {
    return Err(ForeignRun)
  }
  let view = match before_construction {
    None =>
      @host.client_task_static_plan_view(task.owner, task, 65536, 8192, 64).map_err(_ => {
          UnsupportedPreparation
        },
      )
    Some(reserve) => {
      let held = native_effect_plan_projection_hold_bytes
      match reserve(held, held, static_plan_quote_raw) {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
      let retain_variant = (r, e, raw) => {
        if r < 0L ||
          e < r ||
          r > 9223372036854775807L - held ||
          e > 9223372036854775807L - held {
          Err(CapacityExceeded)
        } else {
          reserve(r + held, e + held, raw)
        }
      }
      native_funded_static_compilation_plan_view(
        task.owner,
        @host.Tasks(task),
        retain_variant,
      ).map(value => value.0)
    }
  }
  let view = match view {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  Ok({
    program_cid: @host.prepared_client_effect_identity(prepared).program_definition_cid,
    definition_cid: @publication.publication_contract_identity(definition),
    prepared: @publication.run_evidence_value_json(
      @host.client_effect_allowed_run_prepared(allowed),
    ),
    authorization: @publication.run_evidence_value_json(
      @host.client_effect_allowed_run_authorization(allowed),
    ),
    explanation_facts: None,
    original: {
      plan: @host.client_effect_compilation_compiled_plan(allowed.compilation),
      view,
    },
  })
}
