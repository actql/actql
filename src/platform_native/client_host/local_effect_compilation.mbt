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
pub fn NativeLocalEffectCompilation::is_source_free_create(self : Self) -> Bool {
  self._retained_models.is_empty() &&
  self._retained_sources.is_empty() &&
  native_local_effect_source_free_operations(self.allowed, mutations=false)
}

///|
fn NativeLocalEffectCompilation::is_source_free_file_values(
  self : Self,
  plan : @local.ClientInstalledEffectManagedPlan,
) -> Bool {
  self._retained_models.is_empty() &&
  self._retained_sources.is_empty() &&
  native_local_effect_source_free_operations(
    self.allowed,
    mutations=@local.installed_effect_managed_plan_has_host_input(plan),
  )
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
  registered_mapping~ : Bool = false,
  values~ : @local.ClientLocalValuesInstallationData? = None,
) -> Result[NativeLocalEffectCompilation, NativeLocalEffectCompilationIssue] {
  guard native_client_submitted_preparation(preparation)
    is EffectComputation(prepared) else {
    return Err(PreparationRequired)
  }
  // Registered row Effects use the same checked mutation inventory as File
  // Effects. Their installed Mapping is verified when the managed plan is lent.
  let allow_file_mutation = match (models, infers) {
    ([], []) => registered_mapping || !source_inputs.is_empty()
    ([selected], [graph]) =>
      (registered_mapping || !source_inputs.is_empty()) &&
      physical_equal(selected.graph, graph) &&
      @host.client_infer_occurrence_matches_effect(graph.occurrence, prepared) &&
      @host.client_infer_occurrence_matches_plan(graph.occurrence, graph)
    _ => false
  }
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
      @host.prepared_client_effect_sequence_limits(prepared),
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
    let values = if @strategy.graph_source_free_inputs_complete(
        @strategy.checked_effect_computation_graph(
          @host.prepared_client_effect_computation_graph(prepared),
        ),
      ) {
      values
    } else {
      None
    }
    let compiled = match values {
      None => @host.client_effect_allowed_infer_run(allowed)
      Some(original) => {
        let wire = original.result_policy_wire
        // The selected policy is the canonical ASCII document already admitted
        // at installation. Its actual bytes also bound the node count and depth.
        let bytes = wire.length()
        @host.client_effect_allowed_infer_run_with_policy_body(
          allowed,
          Some(original.result_policy_cid),
          Some(wire),
          bytes,
          bytes,
          bytes,
        )
      }
    }
    guard compiled is Ok(original) else { return Err(ModelWorkUnavailable) }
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
/// Share the unit invocation only when every checked member can consume
/// the same source-free Values publication.
fn native_local_effect_source_free_operations(
  allowed : @host.ClientEffectAllowedRun,
  mutations~ : Bool,
) -> Bool {
  let prepared = @host.client_effect_compilation_owner(allowed.compilation)
  let candidate = @host.prepared_client_effect_computation_candidate(prepared)
  let program = @checked.effect_program_static_checked_computation(candidate)
  let headers = @checked.effect_program_static_headers(candidate)
  let count = @syntax.effect_header_count(headers)
  if count == 0 {
    return false
  }
  for index in 0..<count {
    guard @syntax.effect_header_at(headers, index) is Some(header) else {
      return false
    }
    match @syntax.effect_header_kind(header) {
      "create" => ()
      "update" | "upsert" | "delete" if mutations => ()
      _ => return false
    }
  }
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
  @host.prepared_client_effect_serialization_occurrences(prepared).is_empty()
}

///|
// Same domain inventories, before their actual constructors. Each selected
// provider/profile/Graph is borrowed.
// The first occurrence also backs selection, Graph projection and Native Work
// Arrays with their actual checked count. Every later occurrence adds only its
// own bounds and holder; prior debits survive all failures and parent cleanup.
pub fn native_local_effect_model_selection_storage(
  vector_count : Int32,
  mock_work~ : Bool = true,
) -> @execution.PreparationRepresentationUnits? {
  let holder : @execution.PreparationRepresentationUnits = {
    record_headers: 2L,
    reference_slots: if mock_work {
      5L
    } else {
      4L
    },
    scalar_words: 0L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
  guard @execution.preparation_array_representation(
      if vector_count > 0 {
        3L
      } else {
        0L
      },
      3L * vector_count.to_int64(),
      true,
    )
    is Some(arrays) else {
    return None
  }
  // One actual ClientCompiledRun record, Effects/Result/Some wrappers, and
  // their slots. This view is created once after the first compiler and kept
  // for all original Model children; no Run/admission or payload is copied.
  let compiled_view : @execution.PreparationRepresentationUnits = {
    record_headers: if vector_count > 0 {
      4L
    } else {
      0L
    },
    reference_slots: if vector_count > 0 {
      12L
    } else {
      0L
    },
    scalar_words: if vector_count > 0 {
      3L
    } else {
      0L
    },
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
  @execution.compose_preparation_representation([
    compiled_view,
    @infer.prepared_composed_bounds_construction(),
    if mock_work {
      native_client_mock_model_work_construction()
    } else {
      { ..holder, record_headers: 0L, reference_slots: 0L, }
    },
    holder,
    arrays,
  ])
}

///|
pub(all) enum NativeLocalFileEffectModelPlanIssue {
  Unsupported
  Configuration(NativeClientModelHttpIssue)
  Selection(NativeOriginalModelHttpExecutionIssue)
  Graph(@local.ClientRequestProgramPlanIssue)
  Bounds
}

///|
pub fn native_local_file_effect_http_occurrence(
  prepared : @host.PreparedClientEffectComputation,
  registered~ : NativeRegisteredEffectPlan? = None,
) -> Result[@host.ClientInferOccurrence, NativeLocalFileEffectModelPlanIssue] {
  guard @host.prepared_client_effect_infer_occurrences(prepared)
    is Some([occurrence]) &&
    @host.client_infer_occurrence_keyed_source_identity(occurrence) is None else {
    return Err(Unsupported)
  }
  if !@host.client_infer_occurrence_has_captured_sources(occurrence) &&
    !(registered is Some(_) &&
    @host.client_effect_direct_acquisition_count(
      prepared,
      @host.client_standard_effect_computation_limits().effects.max_work,
    )
    is Ok(0)) {
    return Err(Unsupported)
  }
  Ok(occurrence)
}

///|
/// Select the existing admitted HTTP provider on the original Read.
pub fn NativeLocalJournalCapture::select_file_effect_http_model(
  self : Self,
  runtime : NativeLocalPackagedRuntime,
  configured : ArrayView[LocalModelHttpInstallationSettings],
  occurrence : @host.ClientInferOccurrence,
  diagnostic_ceiling~ : Int32? = None,
) -> Result[
  (NativeModelHttpExecution, NativeModelHttpInstallation),
  NativeLocalFileEffectModelPlanIssue,
] {
  let limits = @host.client_local_model_task_limits()
  self
  .read_original_model_http_configurations(configured, limits)
  .map_err(issue => NativeLocalFileEffectModelPlanIssue::Configuration(issue))
  .bind(configurations => {
    let slots = configurations.length().to_int64()
    guard @execution.preparation_representation_cost({
        record_headers: 2L + slots,
        reference_slots: 2L * slots + 2L,
        scalar_words: 2L,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      })
      is Some(retained) else {
      return Err(Bounds)
    }
    self
    .fund_model_http_material_in_original_read(retained, retained)
    .map_err(issue => NativeLocalFileEffectModelPlanIssue::Configuration(issue))
    .bind(_ => {
      self
      .prepare_native_model_occurrence_in_original_read(
        runtime,
        configurations,
        occurrence,
        limits,
        diagnostic_ceiling~,
      )
      .map_err(issue => Selection(issue))
    })
  })
}

///|
/// Compile the admitted occurrence within the existing Effect Request.
pub fn[I] prepare_file_effect_http_model_graph(
  parent : @local.ClientRequestPreparation[I],
  input : I,
  occurrence : @host.ClientInferOccurrence,
  execution : NativeModelHttpExecution,
  installation : NativeModelHttpInstallation,
  contracts : @local.ClientInstalledSequenceContracts,
) -> Result[NativeLocalEffectModelInput, NativeLocalFileEffectModelPlanIssue] {
  prepare_file_effect_model_graph(
    parent,
    input,
    occurrence,
    execution.execution_contract(),
    HttpModel(installation),
    contracts,
  )
}

///|
pub fn[I] prepare_file_effect_model_graph(
  parent : @local.ClientRequestPreparation[I],
  input : I,
  occurrence : @host.ClientInferOccurrence,
  execution : @environment.ModelExecutionContract,
  provider : NativeLocalEffectModelProvider,
  contracts : @local.ClientInstalledSequenceContracts,
) -> Result[NativeLocalEffectModelInput, NativeLocalFileEffectModelPlanIssue] {
  guard native_local_effect_model_selection_storage(
      1,
      mock_work=provider is MockModel(_, _),
    )
    is Some(caller_material) else {
    return Err(Bounds)
  }
  let graph = @local.prepare_request_model_graph(
    parent,
    input,
    occurrence,
    execution,
    contracts,
    manifests=native_local_request_compilation_manifests(),
    compilation_limits=@host.client_standard_pure_compilation_limits(),
    caller_material=Some(caller_material),
  ) catch {
    issue => return Err(Graph(issue))
  }
  guard @infer.prepared_composed_bounds(occurrence, graph) is Ok(limits) else {
    return Err(Bounds)
  }
  Ok({ graph, provider, _retained_limits: limits, })
}
