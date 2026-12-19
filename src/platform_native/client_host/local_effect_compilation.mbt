///|
pub(all) enum NativeLocalEffectCompilationIssue {
  PreparationRequired
  RequestUnavailable
  NormalizationProfileNotInstalled
  NormalizationUnavailable
  CompilationUnavailable
  RunUnavailable
  DefinitionUnavailable
  MaterialsUnavailable
  ModelWorkUnavailable
}

///|
// Per-invocation selection retained by the existing command, not another
// Model, Resource or cleanup owner. The Limits come from the same Graph.
pub(all) enum NativeLocalEffectModelProvider {
  MockModel(@environment.ModelMockProfile, @model.ModelProvider)
  HttpModel(NativeModelHttpInstallation)
}

///|
pub(all) struct NativeLocalEffectModelInput {
  graph : @host.ClientInferPlanGraph
  provider : NativeLocalEffectModelProvider
  _retained_limits : @infer.Limits
}

///|
pub struct NativeLocalEffectCompilation {
  request : @host.ClientRequestIdentity
  allowed : @host.ClientEffectAllowedRun
  definition : @publication.PublicationContract
  issued : @host.ClientEffectIssuedNormalizationMaterials
  materials : @host.ClientEffectRunMaterials
  bound : @host.PreparedClientEffectRun
  model_compiled : @host.ClientCompiledRun?
  _retained_sources : Array[LocalProjectMockEffectSourceInput]
  _retained_models : Array[NativeLocalEffectModelInput]
}

///|
pub fn NativeLocalEffectCompilation::matches_model_work_before_store(
  self : Self,
  works : Array[NativeClientMockModelWork],
) -> Bool {
  match self._retained_models {
    [] => works.is_empty()
    [{ provider: HttpModel(_), .. }] =>
      works.is_empty() && self.model_compiled is Some(_)
    [selected] =>
      self.model_compiled is Some(compiled) &&
      works is [work] &&
      work.matches_unopened_plan(
        self.request,
        compiled,
        self.definition,
        selected.graph,
        selected._retained_limits,
      )
    _ => false
  }
}

///|
pub fn NativeLocalEffectCompilation::is_mock_values_create(self : Self) -> Bool {
  self._retained_models.is_empty() &&
  self._retained_sources.is_empty() &&
  native_local_effect_source_free_mock_create(self.allowed)
}

///|
pub fn native_local_effect_request_identity(
  preparation : NativeClientSubmittedPreparation,
  scope : String,
  request_id : String,
  submitted_input_cid~ : String? = None,
) -> Result[@host.ClientRequestIdentity, NativeLocalEffectCompilationIssue] {
  guard native_client_submitted_preparation(preparation)
    is EffectComputation(prepared) else {
    return Err(PreparationRequired)
  }
  if submitted_input_cid is Some(expected) &&
    native_client_submitted_preparation_lowered_effect_query(preparation) {
    // Check the authored Submission before using the lowered material identity.
    guard native_client_submitted_preparation_intent_cid(preparation) ==
      expected &&
      @host.prepare_client_original_effect_request_identity(
        prepared, scope, request_id,
      )
      is Ok(original) else {
      return Err(RequestUnavailable)
    }
    let input = @host.client_request_input_cid(original)
    guard input == expected ||
      input == @host.source_free_caller_input_intent_cid() else {
      return Err(RequestUnavailable)
    }
    return Ok(original)
  }
  match
    @host.prepare_client_original_effect_request_identity(
      prepared,
      scope,
      request_id,
      submitted_input_cid~,
    ) {
    Ok(original) => Ok(original)
    Err(_) => Err(RequestUnavailable)
  }
}

///|
/// Issue the selected normalization, definition and material from a single
/// checked Request. The caller owns admission and the subsequent Work.
pub fn compile_native_local_effect(
  preparation : NativeClientSubmittedPreparation,
  scope : String,
  configuration_cid : String,
  namespace_id : String,
  request_id : String,
  now : String,
  until : String,
  request~ : @host.ClientRequestIdentity? = None,
  infers~ : Array[@host.ClientInferPlanGraph] = [],
  models~ : Array[NativeLocalEffectModelInput] = [],
  source_inputs~ : Array[LocalProjectMockEffectSourceInput] = [],
) -> Result[NativeLocalEffectCompilation, NativeLocalEffectCompilationIssue] {
  guard native_client_submitted_preparation(preparation)
    is EffectComputation(prepared) else {
    return Err(PreparationRequired)
  }
  let allow_file_mutation = !source_inputs.is_empty() &&
    (match (models, infers) {
      ([], []) => true
      ([selected], [graph]) =>
        physical_equal(selected.graph, graph) &&
        @host.client_infer_occurrence_matches_effect(graph.occurrence, prepared) &&
        @host.client_infer_occurrence_matches_plan(graph.occurrence, graph)
      _ => false
    })
  let normalization = match
    @host.issue_prepared_client_effect_selected_normalization(
      prepared,
      allow_source_completion=true,
      allow_file_mutation~,
    ) {
    Ok(selected) => selected
    Err(Inventory(ProfileNotInstalled)) =>
      return Err(NormalizationProfileNotInstalled)
    Err(_) => return Err(NormalizationUnavailable)
  }
  guard @host.issue_prepared_client_effect_compilation(
      prepared,
      native_local_request_compilation_manifests(),
      @host.client_standard_values_sequence_limits(),
      1000,
      1000,
      65536,
      8192,
      64,
      normalization=Some(normalization),
      infer=if infers.length() == 1 { Some(infers[0]) } else { None },
      infers=if infers.length() == 1 { [] } else { infers },
    )
    is Ok(compilation) else {
    return Err(CompilationUnavailable)
  }
  guard @host.issue_client_effect_allowed_run(
      compilation, scope, configuration_cid, until,
    )
    is Ok(allowed) else {
    return Err(RunUnavailable)
  }
  let request = match request {
    Some(original) => {
      guard @host.prepared_client_effect_request_scope(prepared, original)
        is Ok(_) else {
        return Err(RequestUnavailable)
      }
      original
    }
    None =>
      match
        native_local_effect_request_identity(preparation, scope, request_id) {
        Ok(original) => original
        Err(issue) => return Err(issue)
      }
  }
  let (definition, bound, issued) = match
    @host.issue_bound_client_effect_run_originals(
      allowed, namespace_id, request_id, now, until, normalization, request,
    ) {
    Ok(value) => value
    Err(Definition(_)) => return Err(DefinitionUnavailable)
    Err(Materials(_)) => return Err(MaterialsUnavailable)
  }
  let model_compiled = if infers.is_empty() {
    None
  } else {
    guard @host.client_effect_allowed_infer_run(allowed) is Ok(original) else {
      return Err(ModelWorkUnavailable)
    }
    Some(original)
  }
  guard @host.bind_prepared_client_effect_original_materials(
      allowed,
      definition,
      issued,
      request=Some(request),
    )
    is Ok(materials) else {
    return Err(MaterialsUnavailable)
  }
  Ok({
    request,
    allowed,
    definition,
    issued,
    materials,
    bound,
    model_compiled,
    _retained_sources: source_inputs,
    _retained_models: models,
  })
}

///|
pub(all) enum NativeLocalEffectModelDemandIssue {
  PublicationCapacity
  ExecutionCapacity
  Managed
}

///|
/// Reserve the Model and its remaining Effect tasks from the selected bounds.
pub fn NativeLocalEffectCompilation::prepare_file_model_demand(
  self : Self,
) -> Result[
  @local.ClientInstalledEffectModelDemand,
  NativeLocalEffectModelDemandIssue,
] {
  guard self._retained_models is [selected] &&
    self.model_compiled is Some(compiled) else {
    return Err(Managed)
  }
  let prepared = self.materials.prepared
  let graph = selected.graph
  let limits = selected._retained_limits
  let retained = limits.mapping.logical.max_live_value_bytes
  let execution = limits.identity.wire.max_bytes.to_int64()
  guard native_client_effect_model_publication_capacity(limits)
    is Some(publication) else {
    return Err(PublicationCapacity)
  }
  guard @local.retained_effect_local_tasks_control_capacity(
      @strategy.checked_effect_computation_graph(
        @host.prepared_client_effect_computation_graph(prepared),
      ),
    )
    is Some(suffix) &&
    @execution.add_execution_capacity(publication, suffix) is Some(combined) else {
    return Err(ExecutionCapacity)
  }
  @local.prepare_installed_effect_model_demand(
    prepared,
    compiled,
    self.allowed.compilation,
    self.definition,
    graph.occurrence,
    graph,
    limits.model.ledger,
    retained,
    execution,
    limits.input.rows.operation_entries,
    limits.input.rows.retained_entries,
    limits.input.rows.metadata_entries,
    bootstrap=Some((retained, execution)),
    publication=Some(combined),
  ).map_err(_ => Managed)
}

///|
/// Select the existing source-free mock create shape from the checked plan.
fn native_local_effect_source_free_mock_create(
  allowed : @host.ClientEffectAllowedRun,
) -> Bool {
  let prepared = @host.client_effect_compilation_owner(allowed.compilation)
  let candidate = @host.prepared_client_effect_computation_candidate(prepared)
  let program = @checked.effect_program_static_checked_computation(candidate)
  let headers = @checked.effect_program_static_headers(candidate)
  @checked.unit_count(program) == 1 &&
  @checked.unit_result_import_count(program, 0) == Some(0) &&
  @checked.unit_import_cid_count(program, 0) == Some(0) &&
  @host.client_effect_direct_acquisition_count(prepared, 100000) is Ok(0) &&
  @host.prepared_client_effect_infer_count(prepared) == Some(0) &&
  @strategy.graph_source_free_inputs_complete(
    @strategy.checked_effect_computation_graph(
      @host.prepared_client_effect_computation_graph(prepared),
    ),
  ) &&
  @host.prepared_client_effect_serialization_occurrences(prepared).is_empty() &&
  @syntax.effect_header_count(headers) == 1 &&
  @syntax.effect_header_at(headers, 0) is Some(header) &&
  @syntax.effect_header_kind(header) == "create"
}
