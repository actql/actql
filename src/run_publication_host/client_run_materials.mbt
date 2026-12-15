///|
/// The original Run and its ordinary checked compilation, rebuilt once from
/// the bounded materials codec. Selection adds no authority and never changes
/// the original Run or compiled-plan identity.
pub(all) struct ClientRunMaterials {
  prepared : PreparedClientProgram
  compilation : ClientRunCompilation
  admission : @publication.RunPublicationAdmission
  run_definition : @publication.PublicationContract
}

///|
pub(all) enum ClientRunMaterialsIssue {
  Values(ClientValuesRunMaterialsIssue)
  Tasks(ClientTaskRunMaterialsIssue)
}

///|
/// Select the compiler that can issue this checked Program's original Plan.
pub fn client_run_uses_values_compilation(
  prepared : PreparedClientProgram,
) -> Bool {
  prepared_client_acquisition_count(prepared) == 0 &&
  @strategy.graph_task_count(prepared_client_graph(prepared)) == 1
}

///|
/// A single source-free task keeps its Values identity. Acquired Runs and
/// source-free task graphs use the checked task compiler. Both are admitted
/// against the exact original evidence.
pub fn admit_client_run_materials(
  materials : String,
  expected_run_definition_cid : String,
  expressions : @context.ExpressionProfiles,
  operations : @context.PureOperationProfiles,
  manifests : ClientCompilationManifests,
  limits : ClientValuesRunMaterialsLimits,
  numeric_profile_cid~ : String? = None,
) -> Result[ClientRunMaterials, ClientRunMaterialsIssue] {
  let input = match
    read_client_run_materials_input(
      materials,
      expressions,
      operations,
      limits,
      numeric_profile_cid~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Values(issue))
  }
  if client_run_uses_values_compilation(input.prepared) {
    let values = match
      admit_client_values_run_materials_input(
        input, expected_run_definition_cid, manifests, limits,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Values(issue))
    }
    Ok({
      prepared: values.prepared,
      compilation: Values(values.compilation),
      admission: values.admission,
      run_definition: values.run_definition,
    })
  } else {
    let tasks = match
      admit_client_task_run_materials_input(
        input, expected_run_definition_cid, manifests, limits,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Tasks(issue))
    }
    Ok({
      prepared: tasks.prepared,
      compilation: Tasks(tasks.compilation),
      admission: tasks.admission,
      run_definition: tasks.run_definition,
    })
  }
}

///|
/// Syntactic owner selection, not Run admission or execution authority. Both
/// families use the existing bounded materials codec and ordinary parser.
/// The selected owner must subsequently admit the exact original Run CID,
/// invocation and authorization. Never retry semantic rejection in another
/// family or reinterpret an Effect computation as an Effect-free Program.
pub(all) enum ClientRunExecutionFamily {
  EffectFreeComputation
  EffectComputation
}

///|
pub fn inspect_client_run_materials_execution_family(
  materials : String,
  expressions : @context.ExpressionProfiles,
  operations : @context.PureOperationProfiles,
  limits : ClientProgramPreparationLimits,
) -> Result[ClientRunExecutionFamily, ClientValuesRunMaterialsIssue] {
  let body = match
    read_client_run_materials_body(materials, expressions, operations) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let parsed = match
    @syntax.parse(body.program, limits.checking.input, format=Json) {
    Ok(value) => value
    Err(issue) => return Err(MaterialsProgram(Syntax(issue)))
  }
  for stage in @syntax.stages(parsed) {
    if !@syntax.effect_names(stage).is_empty() {
      return Ok(EffectComputation)
    }
  }
  Ok(EffectFreeComputation)
}
