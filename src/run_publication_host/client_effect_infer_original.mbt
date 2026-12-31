///|
/// Project only the execution contract retained by the original compilation.
/// The unique checked occurrence owns its coordinates; no saved selector,
/// current installation or caller-supplied replacement is introduced here.
fn client_effect_original_infer_input(
  compilation : ClientEffectCompilation,
  before_body~ : ((String, Int32, Int32, Int32) -> Bool)? = None,
) -> Result[(String, String)?, ClientEffectRunMaterialsIssue] {
  guard compilation.compiled.infer is Some(component) else { return Ok(None) }
  guard client_effect_compilation_infer_original(compilation) is Some(_) else {
    return Err(Compilation(ForeignInferOwner))
  }
  if before_body is Some(fund) {
    let wire = match
      client_effect_funded_execution_wire(component.execution, fund) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    return Ok(
      Some((@environment.model_execution_cid(component.execution), wire)),
    )
  }
  try {
    let writer = @encode.writer(65536, 4096, 64)
    @syntax.emit_admitted_source_value(
      @environment.model_execution_source(component.execution),
      writer,
    )
    Ok(
      Some(
        (
          @environment.model_execution_cid(component.execution),
          @encode.finish(writer),
        ),
      ),
    )
  } catch {
    _ => Err(Input(MaterialsEvidence("infer_execution_contract")))
  }
}

///|
// Preserve the selected implementation input of the same original keyed
// Graph. These bytes are compiler material, never a read or current grant.
fn client_effect_original_infer_native_read_profile(
  compilation : ClientEffectCompilation,
) -> Result[String?, ClientEffectRunMaterialsIssue] {
  guard compilation.compiled.infer is Some(component) else { return Ok(None) }
  guard client_effect_compilation_infer_original(compilation) is Some(_) else {
    return Err(Compilation(ForeignInferOwner))
  }
  Ok(
    client_infer_plan_native_keyed_read_profile(component).map(profile => {
      @publication.publication_contract_json(profile)
    }),
  )
}

///|
fn read_client_model_original_native_read_profile(
  cursor : @decode.Cursor?,
  infer : (String, String)?,
) -> Result[String?, ClientValuesRunMaterialsIssue] {
  match (cursor, infer) {
    (None, _) => Ok(None)
    (Some(value), Some(_)) =>
      @decode.text(value)
      .map(wire => Some(wire))
      .map_err(_ => MaterialsMalformed)
    _ => Err(MaterialsMalformed)
  }
}

///|
/// Pairing is checked before reconstruction. A half-present or non-string
/// execution original is malformed, including on a non-Model Program.
fn read_client_effect_original_infer_input(
  cid : @decode.Cursor?,
  wire : @decode.Cursor?,
) -> Result[(String, String)?, ClientValuesRunMaterialsIssue] {
  match (cid, wire) {
    (None, None) => Ok(None)
    (Some(cid), Some(wire)) =>
      match (@decode.text(cid), @decode.text(wire)) {
        (Ok(cid), Ok(wire)) => Ok(Some((cid, wire)))
        _ => Err(MaterialsMalformed)
      }
    _ => Err(MaterialsMalformed)
  }
}

///|
/// Reconstruct the existing component on this exact restored checked owner.
/// The contract reader rebinds the retained body to that owner's ModelTask;
/// the ordinary composed issuer preserves serialized Content dependencies.
/// This produces no invocation, request, Run, current authority or Provider I/O.
fn restore_client_effect_original_infer(
  prepared : PreparedClientEffectComputation,
  input : (String, String)?,
  limits : ClientValuesRunMaterialsLimits,
  native_read_profile~ : String? = None,
) -> Result[ClientInferPlanGraph?, ClientEffectRunMaterialsIssue] {
  let occurrence = prepared_client_effect_infer_occurrence(prepared)
  let missing = ClientEffectRunMaterialsIssue::Input(
    MaterialsEvidence("infer_execution_contract"),
  )
  match (occurrence, input) {
    (None, None) if native_read_profile is None => Ok(None)
    (Some(occurrence), Some((cid, wire))) => {
      let execution = match
        read_client_infer_occurrence_model_execution(
          occurrence,
          @utf8.encode(wire),
          cid,
          {
            max_bytes: 65536,
            max_nodes: 4096,
            max_depth: 64,
            max_members: 256,
          },
          1000000,
        ) {
        Ok(value) => value
        Err(_) => return Err(missing)
      }
      let keyed_native_read = match
        read_client_model_keyed_plan_input(
          KeyedEffect(prepared),
          occurrence,
          native_read_profile,
          limits,
        ) {
        Ok(value) => value
        Err(_) => return Err(missing)
      }
      match
        issue_installed_client_composed_infer_plan_graph(
          occurrence,
          execution,
          limits.sequence,
          limits.max_evidence_bytes,
          limits.max_evidence_nodes,
          limits.max_evidence_depth,
          keyed_native_read~,
        ) {
        Ok(value) => Ok(Some(value))
        Err(_) => Err(missing)
      }
    }
    _ => Err(missing)
  }
}

///|
/// Rebuild the checked Lookup component using its original serialized profile.
/// The Run material reader still verifies the reconstructed Run identity.
fn read_client_model_keyed_plan_input(
  owner : ClientKeyedProgramOwner,
  occurrence : ClientInferOccurrence,
  native_read_profile : String?,
  limits : ClientValuesRunMaterialsLimits,
) -> Result[
  (ClientKeyedAcquisition, @publication.PublicationContract)?,
  ClientInferPlanGraphIssue,
] {
  guard native_read_profile is Some(wire) else { return Ok(None) }
  guard @publication.admit_file_read_profile_contract(
      wire,
      limits.max_evidence_bytes,
      limits.max_evidence_nodes,
      limits.max_evidence_depth,
    )
    is Ok(profile) else {
    return Err(UnsupportedProgram)
  }
  let selected = match owner {
    KeyedPure(prepared) =>
      select_client_pure_model_keyed_acquisition(prepared, occurrence)
    KeyedEffect(prepared) =>
      select_client_effect_model_keyed_acquisition(prepared, occurrence)
  }
  guard selected is Ok(Some(keyed)) else { return Err(UnsupportedProgram) }
  Ok(Some((keyed, profile)))
}

///|
fn client_effect_original_infer_inputs(
  compilation : ClientEffectCompilation,
  before_body~ : ((String, Int32, Int32, Int32) -> Bool)? = None,
) -> Result[String?, ClientEffectRunMaterialsIssue] {
  if compilation.compiled.infers.length() <= 1 {
    return Ok(None)
  }
  if before_body is Some(fund) {
    return client_effect_funded_infer_inventory(compilation, fund).map(value => {
      Some(value)
    })
  }
  guard client_effect_compilation_infer_originals(compilation)
    is Some(originals) else {
    return Err(Compilation(ForeignInferOwner))
  }
  let limits : ClientValuesRunMaterialsLimits = {
    preparation: client_standard_program_preparation_limits(),
    sequence: client_standard_values_sequence_limits(),
    max_sequence_steps: 1000,
    max_sequence_work: 10000,
    max_evidence_bytes: 1000000,
    max_evidence_nodes: 100000,
    max_evidence_depth: 100,
  }
  encode_client_infer_original_inventory(
    originals.map(value => value.1),
    compilation.compiled.infers,
    limits,
  )
  .map(value => Some(value))
  .map_err(_ => Input(MaterialsEvidence("infer_execution_contracts")))
}
