///|
/// Project the explicit policy already retained by this exact source-free
/// Content component. Source-derived policy closure and Model execution
/// originals have different owners and must not enter this alternative.
fn client_effect_original_source_free_policy_input(
  compilation : ClientEffectCompilation,
  before_body~ : ((String, Int32, Int32, Int32) -> Bool)? = None,
) -> Result[(String, String)?, ClientEffectRunMaterialsIssue] {
  let owner = compilation.compiled.owner
  let prepared = client_effect_program_view(compilation.owner)
  guard physical_equal(owner.graph, prepared.graph) &&
    physical_equal(owner.source, prepared.source) &&
    owner.check_environment_cid == prepared.check_environment_cid else {
    return Err(Compilation(Serialization(UnsupportedGraph)))
  }
  original_source_free_content_policy_input(
    owner,
    compilation.compiled.serialization,
    before_body,
  ).map_err(issue => Input(issue))
}

///|
/// Project the actual policy retained by the same checked Content compiler.
fn original_source_free_content_policy_input(
  owner : PreparedClientProgram,
  serialization : ClientSerializationPlanGraph?,
  before_body : ((String, Int32, Int32, Int32) -> Bool)?,
) -> Result[(String, String)?, ClientValuesRunMaterialsIssue] {
  if !checked_client_content_requires_source_free_policy(owner.graph) {
    return Ok(None)
  }
  guard serialization is Some(component) &&
    physical_equal(component.owner, owner) else {
    return Err(MaterialsEvidence("source_free_result_policy"))
  }
  let policy = component.policy
  let cid = @publication.captured_effect_dependency_body_cid(policy)
  let wire = @publication.captured_effect_dependency_body_json(policy)
  if !client_effect_material_read_funded(
      "source_free_policy_read", wire, 8192, 64, before_body,
    ) {
    return Err(MaterialsConstructionRefused("source_free_policy_read"))
  }
  if @publication.captured_effect_dependency_body_kind(policy) != "data_policy" ||
    admit_source_free_result_policy_body(cid, wire, 65536, 8192, 64) is Err(_) {
    return Err(MaterialsEvidence("source_free_result_policy"))
  }
  Ok(Some((cid, wire)))
}

///|
/// The two original fields are paired even on a Program that cannot use them.
/// Null, partial and non-string inputs are not absence.
fn read_original_source_free_content_policy_input(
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
/// Restore only the source-free serialization purpose on the same restored
/// checked Program. The enclosing reader must still verify its independently
/// selected Compiled Plan or Run and original request before use. This does
/// not select current Host policy or issue authority, a Source, or a Run.
fn restore_original_source_free_content_policy(
  prepared : PreparedClientProgram,
  input : (String, String)?,
) -> Result[
  @publication.CapturedEffectDependencyBody?,
  ClientValuesRunMaterialsIssue,
] {
  let required = checked_client_content_requires_source_free_policy(
    prepared.graph,
  )
  let missing = ClientValuesRunMaterialsIssue::MaterialsEvidence(
    "source_free_result_policy",
  )
  match (required, input) {
    (false, None) => Ok(None)
    (true, Some((cid, wire))) =>
      match admit_source_free_result_policy_body(cid, wire, 65536, 8192, 64) {
        Ok(policy) => Ok(Some(policy))
        Err(_) => Err(missing)
      }
    _ => Err(missing)
  }
}

///|
/// Select the Host policy purpose from the checked graph and original Content
/// occurrence. Effect, Task, initial execution and restoration share this cut.
pub fn checked_client_content_requires_source_free_policy(
  graph : @strategy.CheckedDAG,
) -> Bool {
  guard @strategy.graph_source_free_inputs_complete(graph) &&
    !client_graph_serialization_occurrences(graph).is_empty() else {
    return false
  }
  let mut count = 0
  let mut selected = None
  guard visit_checked_client_infer_occurrences(graph, (
    task,
    stage,
    step,
    preparation,
  ) => {
    count += 1
    selected = Some((task, stage, step, preparation))
  }) else {
    return false
  }
  match (count, selected) {
    (0, _) => true
    (1, Some((task, stage, step, preparation))) =>
      client_checked_terminal_model_content_coordinates(
        graph, task, stage, step, preparation,
      )
      is Some(_)
    _ => false
  }
}
