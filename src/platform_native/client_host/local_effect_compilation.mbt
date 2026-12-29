///|
pub const UNSUPPORTED_MODEL_PROFILE = "ClientProgramUnsupported"

///|
pub(all) enum NativeLocalEffectCompilationIssue {
  PreparationRequired
  RequestUnavailable
  NormalizationProfileNotInstalled
  ModelRegistrationConflict
  NormalizationUnavailable
  CompilationUnavailable
  RunUnavailable
  DefinitionUnavailable
  MaterialsUnavailable
  ModelWorkUnavailable
}

///|
/// Definite profile conflicts precede admission. Runtime and custody failures
/// do not establish that the checked Program is unsupported.
pub fn NativeLocalEffectCompilationIssue::submission_refusal(
  self : Self,
) -> (String, String)? {
  guard self is (NormalizationProfileNotInstalled | ModelRegistrationConflict) else {
    return None
  }
  let code = UNSUPPORTED_MODEL_PROFILE
  Some((code, @host.client_submit_problem_classification(code)))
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
  issued : @host.ClientEffectIssuedNormalizationMaterials?
  materials_wire : String
  materials : @host.ClientEffectRunMaterials
  bound : @host.PreparedClientEffectRun
  model_compiled : @host.ClientCompiledRun?
  _retained_sources : Array[LocalProjectMockEffectSourceInput]
  _retained_models : Array[NativeLocalEffectModelInput]
}

///|
/// Lend the already restored Effect compiler to its acknowledged Model Work.
/// There is no first-admission material on this continuation.
fn restore_native_local_effect_model_compilation(
  saved : @host.ClientModelResumePreparationOriginal,
  materials : @host.ClientEffectRunMaterials,
  continuation : NativeEffectModelResume,
  sources : Array[LocalProjectMockEffectSourceInput],
) -> Result[NativeLocalEffectCompilation, NativeLocalEffectCompilationIssue] {
  let work = continuation.claimed()
  let graphs = materials.compilation.compiled.infers
  let compiled = work.compiled
  let definition = saved.definition
  guard saved.effect is Some(effect) &&
    work.claimed_model_resume() is Some(_) &&
    physical_equal(materials.run_definition, definition) &&
    physical_equal(work.definition, definition) &&
    @host.client_request_identity_relation(work.request, saved.request)
    is SameRequest &&
    @host.client_compiled_run_matches_effect(
      compiled,
      materials.prepared,
      materials.compilation,
    ) &&
    graphs.length() == continuation.works.length() &&
    @host.client_effect_normalization_materials_cid(materials) ==
    Some(effect.materials.materials_cid) &&
    @host.bind_client_effect_compiled_run(
      materials.prepared,
      materials.allowed,
      definition,
    )
    is Ok(bound) else {
    return Err(ModelWorkUnavailable)
  }
  let retained = Array(capacity=graphs.length())
  for index, graph in graphs {
    let bound_work = continuation.works[index]
    guard physical_equal(bound_work.compiled, compiled) &&
      physical_equal(bound_work.capture, work.capture) &&
      physical_equal(bound_work.definition, definition) &&
      physical_equal(bound_work.graph, graph) &&
      bound_work.request == work.request &&
      bound_work.provider_role is PortableHttp(http) &&
      (bound_work.claimed_model_resume() is Some(_)) ==
      (index == continuation.active) else {
      return Err(ModelWorkUnavailable)
    }
    retained.push(NativeLocalEffectModelInput::{
      graph,
      provider: HttpModel(http.installation),
      _retained_limits: bound_work._retained_limits,
    })
  }
  Ok({
    request: work.request,
    allowed: materials.allowed,
    definition,
    issued: None,
    materials_wire: effect.materials.materials_wire,
    materials,
    bound,
    model_compiled: Some(compiled),
    _retained_sources: sources,
    _retained_models: retained,
  })
}

///|
pub fn NativeLocalEffectCompilation::matches_model_work_before_store(
  self : Self,
  works : Array[NativeClientMockModelWork],
) -> Bool {
  if self._retained_models.is_empty() {
    return works.is_empty()
  }
  guard self.model_compiled is Some(compiled) else { return false }
  if self._retained_models.all(selected => selected.provider is HttpModel(_)) {
    return works.is_empty()
  }
  works.length() == self._retained_models.length() &&
  (for index, selected in self._retained_models {
    if !(selected.provider is MockModel(_, _) &&
      works[index].matches_unopened_plan(
        self.request,
        compiled,
        self.definition,
        selected.graph,
        selected._retained_limits,
      )) {
      break false
    }
  } nobreak {
    true
  })
}

///|
/// Keep each checked Model Work with the original caller before preparing
/// its next sibling. The installed HTTP arm opens only after Store acceptance.
pub fn NativeLocalEffectCompilation::prepare_mock_effect_model_works(
  self : Self,
  capture : NativeLocalJournalCapture,
  works : Array[NativeClientMockModelWork],
  principal : String,
  namespace_id : String,
  clock : () -> String,
) -> Result[Unit, NativeClientMockModelIssue] {
  guard works.is_empty() else { return Err(ForeignOriginal) }
  if self._retained_models.is_empty() {
    return Ok(())
  }
  guard self.model_compiled is Some(compiled) else {
    return Err(ForeignOriginal)
  }
  if self._retained_models.all(selected => selected.provider is HttpModel(_)) {
    return Ok(())
  }
  for selected in self._retained_models {
    guard selected.provider is MockModel(profile, provider) else {
      return Err(ForeignOriginal)
    }
    match
      prepare_native_client_mock_model_work(
        capture,
        self.request,
        compiled,
        self.definition,
        selected.graph,
        profile,
        provider,
        selected._retained_limits,
        principal,
        namespace_id,
        clock,
      ) {
      Ok(work) => works.push(work)
      Err(issue) => return Err(issue)
    }
  }
  Ok(())
}

///|
pub fn NativeLocalEffectCompilation::is_source_free_create(self : Self) -> Bool {
  self._retained_models.is_empty() &&
  self._retained_sources.is_empty() &&
  native_local_effect_source_free_operations(self.allowed, mutations=false)
}

///|
fn NativeLocalEffectCompilation::is_source_free_store_content(
  self : Self,
  plan : @local.ClientInstalledEffectManagedPlan,
) -> Bool {
  self._retained_models.is_empty() &&
  self._retained_sources.is_empty() &&
  @local.installed_effect_managed_plan_has_content(plan) &&
  native_effect_source_free_store_content_run(self.allowed) is Some(_)
}

///|
/// The approved STORE preparation may borrow the real Content component from
/// its checked Run. This projection issues no new Plan, Policy or admission.
fn native_effect_source_free_store_content_run(
  allowed : @host.ClientEffectAllowedRun,
) -> @host.ClientCompiledRun? {
  guard @host.prepared_client_effect_published_store_selected(
      allowed.compilation.owner,
    ) &&
    allowed.compilation.compiled.infers.is_empty() &&
    @host.client_effect_allowed_serialization_run(allowed) is Ok(compiled) &&
    @host.client_compiled_run_source_free_result_policy_body(compiled)
    is Some(_) else {
    return None
  }
  Some(compiled)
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
    staged_create=@local.installed_effect_registered_capture_codec(plan)
      is Some(_),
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
  // Mapping and Command profiles audit their own original checked bindings.
  // Operation installation is still verified when the managed plan is lent.
  let matching_models = models.length() == infers.length() &&
    (
      models.all(model => model.provider is MockModel(_, _)) ||
      models.all(model => model.provider is HttpModel(_))
    ) &&
    (for index, model in models {
      let graph = infers[index]
      if !(physical_equal(model.graph, graph) &&
        @host.client_infer_occurrence_matches_effect(graph.occurrence, prepared) &&
        @host.client_infer_occurrence_matches_plan(graph.occurrence, graph)) {
        break false
      }
    } nobreak {
      true
    })
  let allow_file_mutation = matching_models &&
    (registered_mapping || !source_inputs.is_empty())
  let normalization = match
    @host.issue_prepared_client_effect_selected_normalization(
      prepared,
      allow_source_completion=true,
      allow_file_mutation~,
      allow_registered_command=registered_mapping && matching_models,
    ) {
    Ok(selected) => selected
    Err(Inventory(ProfileNotInstalled | CompletionObserved)) =>
      return Err(NormalizationProfileNotInstalled)
    Err(_) => return Err(NormalizationUnavailable)
  }
  let source_free_policy = if infers.is_empty() &&
    registered_mapping &&
    @host.prepared_client_effect_published_store_selected(prepared) &&
    !@host.prepared_client_effect_serialization_occurrences(prepared).is_empty() &&
    @strategy.graph_source_free_inputs_complete(
      @strategy.checked_effect_computation_graph(
        @host.prepared_client_effect_computation_graph(prepared),
      ),
    ) {
    guard values is Some(values) &&
      @host.admit_source_free_result_policy_body(
        values.result_policy_cid,
        values.result_policy_wire,
        8192,
        512,
        8,
      )
      is Ok(policy) else {
      return Err(CompilationUnavailable)
    }
    Some(policy)
  } else {
    None
  }
  guard @host.compile_selected_client_effect(
      prepared,
      native_local_request_compilation_manifests(),
      normalization,
      infers,
      source_free_policy~,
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
    issued: Some(issued),
    materials_wire: @host.client_effect_issued_normalization_materials_wire(
      issued,
    ),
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
  guard self.model_compiled is Some(compiled) &&
    self._retained_models is [first, ..] else {
    return Err(Managed)
  }
  let demand = self.prepare_file_model_component(
    compiled,
    first,
    include_suffix=true,
  )
  guard demand is Ok(component) else { return demand }
  let components = [component]
  for index in 1..<self._retained_models.length() {
    match
      self.prepare_file_model_component(
        compiled,
        self._retained_models[index],
        include_suffix=false,
      ) {
      Ok(component) => components.push(component)
      Err(issue) => return Err(issue)
    }
  }
  @local.prepare_installed_effect_models_demand(components).map_err(issue => {
    match issue {
      InsufficientCapacity => ExecutionCapacity
      _ => Managed
    }
  })
}

///|
fn NativeLocalEffectCompilation::prepare_file_model_component(
  self : Self,
  compiled : @host.ClientCompiledRun,
  selected : NativeLocalEffectModelInput,
  include_suffix~ : Bool,
) -> Result[
  @local.ClientInstalledEffectModelDemand,
  NativeLocalEffectModelDemandIssue,
] {
  let prepared = self.materials.prepared
  let graph = selected.graph
  let limits = selected._retained_limits
  let retained = limits.mapping.logical.max_live_value_bytes
  let execution = limits.identity.wire.max_bytes.to_int64()
  guard native_client_effect_model_publication_capacity(limits)
    is Some(publication) else {
    return Err(PublicationCapacity)
  }
  let combined = if include_suffix {
    guard @local.retained_effect_local_tasks_control_capacity(
        @strategy.checked_effect_computation_graph(
          @host.prepared_client_effect_computation_graph(prepared),
        ),
      )
      is Some(suffix) &&
      @execution.add_execution_capacity(publication, suffix) is Some(capacity) else {
      return Err(ExecutionCapacity)
    }
    capacity
  } else {
    publication
  }
  // The first physical component owns the original File Source envelope.
  // A grouped Read requires this exact partition before any child can open.
  let (read_retained, read_execution) = if include_suffix {
    guard @host.client_effect_direct_acquisition_count(
        prepared,
        @host.client_standard_effect_computation_limits().effects.max_work,
      )
      is Ok(source_count) &&
      model_effect_initial_read_extent(limits, source_count) is Some(extent) else {
      return Err(ExecutionCapacity)
    }
    extent
  } else {
    (retained, execution)
  }
  @local.prepare_installed_effect_model_demand(
    prepared,
    compiled,
    self.allowed.compilation,
    self.definition,
    graph.occurrence,
    graph,
    limits.model.ledger,
    read_retained,
    read_execution,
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
  staged_create~ : Bool = false,
) -> Bool {
  let prepared = @host.client_effect_compilation_owner(allowed.compilation)
  let candidate = @host.prepared_client_effect_computation_candidate(prepared)
  let program = @checked.effect_program_static_checked_computation(candidate)
  let headers = @checked.effect_program_static_headers(candidate)
  let count = @syntax.effect_header_count(headers)
  guard @syntax.effect_header_at(headers, 0) is Some(first) else {
    return false
  }
  let single = @checked.unit_count(program) == 1
  if !single && !staged_create {
    return false
  }
  // A later Values producer has its own checked Unit and Result ports.
  // Only mapped CREATE members pinned to that same Unit can share them.
  let unit = if single { 0 } else { @syntax.effect_header_stage(first) }
  for index in 0..<count {
    guard @syntax.effect_header_at(headers, index) is Some(header) else {
      return false
    }
    if @syntax.effect_header_stage(header) != unit {
      return false
    }
    match @syntax.effect_header_kind(header) {
      "create" if single ||
        (
          @syntax.effect_header_contract_ref(header).has_prefix("mapping:") &&
          @syntax.effect_header_source_result(header) is Some(_)
        ) => ()
      "update" | "upsert" | "delete" if single && mutations => ()
      _ => return false
    }
  }
  @checked.unit_result_import_count(program, unit) == Some(0) &&
  @checked.unit_import_cid_count(program, unit) == Some(0) &&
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
fn effect_model_holders(
  count : Int64,
  mock_work : Bool,
) -> @execution.PreparationRepresentationUnits {
  {
    record_headers: 2L * count,
    reference_slots: (if mock_work { 5L } else { 4L }) * count,
    scalar_words: 0L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
}

///|
/// Recovery borrows the compiled graphs, bounds and Works. Only the input
/// holders, scheduler references and continuation are constructed here.
fn recovered_effect_model_storage(
  count : Int32,
) -> @execution.ExecutionCapacity? {
  let n = count.to_int64()
  guard count > 0 &&
    @execution.preparation_array_representation(2L, 2L * n, true)
    is Some(arrays) &&
    @execution.compose_preparation_representation([
      arrays,
      effect_model_holders(n, false),
      // Active position, Works, approval and the saved/continuation pair.
      {
        record_headers: 2L,
        reference_slots: 4L,
        scalar_words: 1L,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      },
    ])
    is Some(controls) &&
    @execution.preparation_representation_cost(controls) is Some(bytes) else {
    return None
  }
  @execution.execution_capacity(bytes, bytes)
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
  let holder = effect_model_holders(1L, mock_work)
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
pub fn native_effect_accepts_source_free_model(
  prepared : @host.PreparedClientEffectComputation,
  registered : NativeRegisteredEffectPlan?,
) -> Bool {
  registered is Some(_) && native_effect_has_no_source_acquisitions(prepared)
}

///|
fn native_effect_has_no_source_acquisitions(
  prepared : @host.PreparedClientEffectComputation,
) -> Bool {
  @host.client_effect_direct_acquisition_count(
    prepared,
    @host.client_standard_effect_computation_limits().effects.max_work,
  )
  is Ok(0)
}

///|
fn NativeLocalListingOrigins::content_declaration(
  self : Self,
  reference : String,
  cid : String,
) -> @rows.RowDeclaration? {
  let mut selected = None
  let consider = (declaration : @rows.RowDeclaration) => {
    if @rows.row_declaration_view(declaration, reference) is Some(view) &&
      view.view_cid == cid &&
      @rows.row_declaration_file_read_profile(declaration, reference) is Some(_) {
      guard selected is None else { return false }
      selected = Some(declaration)
    }
    true
  }
  if self.project is Some(project) {
    for binding in project.catalogs {
      guard consider(binding.catalog.declaration) else { return None }
    }
  }
  if self.declared is Some(files) {
    for file in files {
      guard consider(file._retained_original._retained_declaration) else {
        return None
      }
    }
  }
  selected
}

///|
fn effect_lookup_selection(
  origins : NativeLocalListingOrigins,
) -> @host.ClientModelLookupSelection? {
  Some((left, l, right, r) => {
    guard origins.content_declaration(right, r) is Some(declaration) &&
      @rows.row_declaration_view(declaration, left) is Some(view) &&
      view.view_cid == l else {
      return false
    }
    if origins.declared is Some(files) {
      for file in files {
        if physical_equal(
            file._retained_original._retained_declaration,
            declaration,
          ) {
          return file._retained_listings.any(pair => {
            let binding = pair.1
            binding.listing.source_ref == left &&
            binding.listing.view_cid == l &&
            binding.content.source_ref == right &&
            binding.content.view_cid == r
          })
        }
      }
    }
    view.resource == "files"
  })
}

///|
pub fn native_local_file_effect_model_occurrences(
  prepared : @host.PreparedClientEffectComputation,
  registered : NativeRegisteredEffectPlan?,
  listings~ : NativeLocalListingOrigins,
) -> Result[
  Array[@host.ClientInferOccurrence],
  NativeLocalFileEffectModelPlanIssue,
] {
  guard @host.prepared_client_effect_infer_occurrences(prepared)
    is Some([first, ..] as occurrences) &&
    @host.client_model_sources_fit_direct_capture(
      occurrences[:],
      lookup=effect_lookup_selection(listings),
    ) else {
    return Err(Unsupported)
  }
  if !@host.client_infer_occurrence_has_captured_sources(first) &&
    !native_effect_accepts_source_free_model(prepared, registered) {
    return Err(Unsupported)
  }
  Ok(occurrences)
}

///|
/// Borrow the exact adopted file read profile for a checked keyed component.
/// An absent or ambiguous original cannot become an unkeyed Graph.
pub fn native_local_effect_keyed_model_profile(
  occurrence : @host.ClientInferOccurrence,
  listings : NativeLocalListingOrigins,
) -> Result[
  @publication.PublicationContract?,
  NativeLocalFileEffectModelPlanIssue,
] {
  guard @host.client_infer_occurrence_keyed_source_identity(occurrence)
    is Some((source_ref, view_cid)) else {
    return Ok(None)
  }
  guard listings.content_declaration(source_ref, view_cid) is Some(declaration) &&
    @rows.row_declaration_file_read_profile(declaration, source_ref)
    is Some(profile) else {
    return Err(Unsupported)
  }
  Ok(Some(profile))
}

///|
/// Use the same checked Model order and funds for the adopted Mock route.
/// Each opening lends its original provider; only Graph construction enters
/// the Request, as in the installed HTTP route.
pub fn[I, E] prepare_native_local_file_effect_mock_models(
  prepared : @host.PreparedClientEffectComputation,
  registered : NativeRegisteredEffectPlan?,
  listings : NativeLocalListingOrigins,
  parent : @local.ClientRequestPreparation[I],
  input : I,
  contracts : @local.ClientInstalledSequenceContracts,
  select_provider : (@host.ClientInferOccurrence) -> Result[
    (@environment.ModelExecutionContract, NativeLocalEffectModelProvider),
    E,
  ],
  in_preparation : (() -> Result[Unit, E]) -> Result[Unit, E],
  refuse : (NativeLocalFileEffectModelPlanIssue) -> E,
) -> Result[Array[NativeLocalEffectModelInput], E] {
  let mut occurrences = []
  if in_preparation(() => {
      native_local_file_effect_model_occurrences(
        prepared,
        registered,
        listings~,
      )
      .map_err(refuse)
      .map(selected => occurrences = selected)
    })
    is Err(issue) {
    return Err(issue)
  }
  let mut models : Array[NativeLocalEffectModelInput]? = None
  for index, occurrence in occurrences {
    let (execution, provider) = match select_provider(occurrence) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if in_preparation(() => {
        native_local_effect_keyed_model_profile(occurrence, listings)
        .bind(profile => {
          prepare_file_effect_model_graph(
            parent,
            input,
            occurrence,
            execution,
            provider,
            contracts,
            vector_count=if index == 0 { occurrences.length() } else { 0 },
            keyed_native_profile=profile,
          )
        })
        .map_err(refuse)
        .map(model => {
          if models is None {
            models = Some(Array(capacity=occurrences.length()))
          }
          models.unwrap().push(model)
        })
      })
      is Err(issue) {
      return Err(issue)
    }
  }
  guard models is Some(models) else { return Err(refuse(Unsupported)) }
  Ok(models)
}

///|
/// The CLI and SDK lend the same checked Graphs and installed HTTP settings.
/// Selection and policy validation use the current original Read. Only the
/// bounded graph constructor borrows the Request preparation scope.
pub fn[I, E] NativeLocalJournalCapture::prepare_file_effect_http_models(
  self : Self,
  runtime : NativeLocalPackagedRuntime,
  configured : ArrayView[LocalModelHttpInstallationSettings],
  prepared : @host.PreparedClientEffectComputation,
  parent : @local.ClientRequestPreparation[I],
  input : I,
  contracts : @local.ClientInstalledSequenceContracts,
  in_preparation : (() -> Result[Unit, E]) -> Result[Unit, E],
  refuse : (NativeLocalFileEffectModelPlanIssue) -> E,
  registered~ : NativeRegisteredEffectPlan? = None,
  listings~ : NativeLocalListingOrigins,
  diagnostic_ceiling~ : Int32? = None,
) -> Result[Array[NativeLocalEffectModelInput], E] {
  let mut occurrences = []
  match
    in_preparation(() => {
      native_local_file_effect_model_occurrences(
        prepared,
        registered,
        listings~,
      )
      .map_err(refuse)
      .map(selected => occurrences = selected)
    }) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let limits = @host.client_local_model_task_limits()
  let configurations = match
    self.read_original_model_http_configurations(configured, limits) {
    Ok(value) => value
    Err(issue) => return Err(refuse(Configuration(issue)))
  }
  let slots = configurations.length().to_int64()
  guard @execution.preparation_representation_cost({
      record_headers: 2L + slots,
      reference_slots: 2L * slots + 2L,
      scalar_words: 2L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(retained) else {
    return Err(refuse(Bounds))
  }
  match self.fund_model_http_material_in_original_read(retained, retained) {
    Ok(_) => ()
    Err(issue) => return Err(refuse(Configuration(issue)))
  }
  let originals : Array[NativeModelHttpExecution?] = Array::make(
    configurations.length(),
    None,
  )
  let mut models = None
  for index, occurrence in occurrences {
    let (execution, installation) = match
      self.prepare_native_model_occurrence_in_original_read(
        runtime,
        configurations,
        occurrence,
        limits,
        originals=Some(originals),
        diagnostic_ceiling~,
      ) {
      Ok(value) => value
      Err(issue) => return Err(refuse(Selection(issue)))
    }
    match
      in_preparation(() => {
        native_local_effect_keyed_model_profile(occurrence, listings)
        .bind(profile => {
          prepare_file_effect_model_graph(
            parent,
            input,
            occurrence,
            execution.execution_contract(),
            HttpModel(installation),
            contracts,
            vector_count=if index == 0 { occurrences.length() } else { 0 },
            keyed_native_profile=profile,
          )
        })
        .map_err(refuse)
        .map(model => {
          if models is None {
            models = Some(Array(capacity=occurrences.length()))
          }
          models.unwrap().push(model)
        })
      }) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  guard models is Some(models) else { return Err(refuse(Unsupported)) }
  let graphs = models.map(model => model.graph)
  let installations = Array(capacity=models.length())
  for model in models {
    guard model.provider is HttpModel(installation) else {
      return Err(refuse(Unsupported))
    }
    installations.push(installation)
  }
  if !native_model_http_output_policies_match(self, installations, graphs) {
    return Err(refuse(Configuration(ForeignOriginal)))
  }
  Ok(models)
}

///|
pub fn[I] prepare_file_effect_model_graph(
  parent : @local.ClientRequestPreparation[I],
  input : I,
  occurrence : @host.ClientInferOccurrence,
  execution : @environment.ModelExecutionContract,
  provider : NativeLocalEffectModelProvider,
  contracts : @local.ClientInstalledSequenceContracts,
  vector_count~ : Int32 = 1,
  keyed_native_profile~ : @publication.PublicationContract? = None,
) -> Result[NativeLocalEffectModelInput, NativeLocalFileEffectModelPlanIssue] {
  let route = if provider is MockModel(_, _) {
    MockRoute
  } else {
    OperatorRoute
  }
  prepare_file_effect_graph_and_bounds(
    parent, input, occurrence, execution, contracts, vector_count, route, keyed_native_profile,
  ).map(pair => { graph: pair.0, provider, _retained_limits: pair.1, })
}

///|
fn[I] prepare_file_effect_graph_and_bounds(
  parent : @local.ClientRequestPreparation[I],
  input : I,
  occurrence : @host.ClientInferOccurrence,
  execution : @environment.ModelExecutionContract,
  contracts : @local.ClientInstalledSequenceContracts,
  vector_count : Int32,
  route : NativeLocalModelRoute,
  keyed_native_profile : @publication.PublicationContract?,
) -> Result[
  (@host.ClientInferPlanGraph, @infer.Limits),
  NativeLocalFileEffectModelPlanIssue,
] {
  guard native_local_effect_model_selection_storage(
      vector_count,
      mock_work=route is MockRoute,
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
    keyed_native_profile~,
  ) catch {
    issue => return Err(Graph(issue))
  }
  guard @infer.prepared_composed_bounds(occurrence, graph) is Ok(limits) else {
    return Err(Bounds)
  }
  Ok((graph, limits))
}
