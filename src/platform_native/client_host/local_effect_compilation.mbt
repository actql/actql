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
pub struct NativeLocalEffectCompilation {
  request : @host.ClientRequestIdentity
  allowed : @host.ClientEffectAllowedRun
  definition : @publication.PublicationContract
  issued : @host.ClientEffectIssuedNormalizationMaterials
  materials : @host.ClientEffectRunMaterials
  bound : @host.PreparedClientEffectRun
  model_compiled : @host.ClientCompiledRun?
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
  allow_file_mutation~ : Bool = false,
) -> Result[NativeLocalEffectCompilation, NativeLocalEffectCompilationIssue] {
  guard native_client_submitted_preparation(preparation)
    is EffectComputation(prepared) else {
    return Err(PreparationRequired)
  }
  let allow_file_mutation = allow_file_mutation &&
    (match infers {
      [] => true
      [graph] =>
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
  guard @host.issue_client_effect_run_definition(
      allowed, namespace_id, request_id, now, until,
    )
    is Ok(definition) else {
    return Err(DefinitionUnavailable)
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
  guard @host.issue_prepared_client_effect_normalization_materials(
      allowed,
      definition,
      normalization,
      request=Some(request),
    )
    is Ok(issued) else {
    return Err(MaterialsUnavailable)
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
  guard @host.bind_client_effect_compiled_run(prepared, allowed, definition)
    is Ok(bound) else {
    return Err(RunUnavailable)
  }
  Ok({ request, allowed, definition, issued, materials, bound, model_compiled, })
}

///|
pub(all) enum NativeLocalEffectModelDemandIssue {
  PublicationCapacity
  ExecutionCapacity
  Managed
}

///|
/// Reserve the Model and its remaining Effect tasks from the selected bounds.
pub fn prepare_native_local_effect_model_demand(
  prepared : @host.PreparedClientEffectComputation,
  compiled : @host.ClientCompiledRun,
  effect : @host.ClientEffectCompilation,
  definition : @publication.PublicationContract,
  graph : @host.ClientInferPlanGraph,
  limits : @infer.Limits,
) -> Result[
  @local.ClientInstalledEffectModelDemand,
  NativeLocalEffectModelDemandIssue,
] {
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
    effect,
    definition,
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
pub fn native_local_effect_source_free_mock_create(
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
