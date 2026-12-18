///|
pub enum NativeModelRequestGraphIssue {
  GraphCapacity
  GraphPlan(@local.ClientRequestProgramPlanIssue)
  GraphBounds(@infer.Issue)
}

///|
/// Construct a checked occurrence and its bounds on the original Request.
/// Both entry points fund the same graph and retained caller materials.
pub fn[Input] prepare_native_model_request_graph(
  parent : @local.ClientRequestPreparation[Input],
  input : Input,
  occurrence : @host.ClientInferOccurrence,
  execution : NativeModelHttpExecution,
  contracts : @local.ClientInstalledSequenceContracts,
  new_occurrence_count : Int32,
  has_source : Bool,
) -> Result[
  (@host.ClientInferPlanGraph, @infer.Limits),
  NativeModelRequestGraphIssue,
] {
  guard native_model_compilation_storage(new_occurrence_count, has_source)
    is Some(caller_material) else {
    return Err(GraphCapacity)
  }
  try {
    let graph = @local.prepare_request_model_graph(
      parent,
      input,
      occurrence,
      execution.execution_contract(),
      contracts,
      manifests=native_local_request_compilation_manifests(),
      compilation_limits=@host.client_standard_pure_compilation_limits(),
      caller_material=Some(caller_material),
    )
    @infer.prepared_composed_bounds(occurrence, graph)
    .map_err(issue => GraphBounds(issue))
    .map(bounds => (graph, bounds))
  } catch {
    issue => Err(GraphPlan(issue))
  }
}

///|
/// Retain the compiler result used by Local Model admission.
pub fn[Input] compile_native_model_request(
  parent : @local.ClientRequestPreparation[Input],
  input : Input,
  graphs : Array[@host.ClientInferPlanGraph],
  contracts : @local.ClientInstalledSequenceContracts,
) -> @host.ClientTaskCompilation raise @local.ClientRequestProgramPlanIssue {
  let manifests = native_local_request_compilation_manifests()
  let compilation_limits = @host.client_standard_pure_compilation_limits()
  match graphs {
    [graph] =>
      @local.prepare_request_model_compilation(
        parent,
        input,
        graph,
        contracts,
        manifests~,
        compilation_limits~,
      )
    _ =>
      @local.prepare_request_models_compilation(
        parent,
        input,
        graphs,
        contracts,
        manifests~,
        compilation_limits~,
      )
  }
}

///|
// Fund the selected Native arrays and caller records before the first Graph
// returns. Each member separately funds the real Common bounds selection.
fn native_model_compilation_storage(
  count : Int32,
  has_source : Bool,
) -> @execution.PreparationRepresentationUnits? {
  let bounds = @infer.prepared_composed_bounds_construction()
  if count == 0 {
    return Some(bounds)
  }
  guard @execution.preparation_array_representation(
      if count == 1 {
        8L
      } else {
        7L
      },
      7L * count.to_int64() + (if count == 1 { 1L } else { 0L }),
      true,
    )
    is Some(arrays) else {
    return None
  }
  @execution.compose_preparation_representation([
    bounds,
    arrays,
    {
      // Compilation holder, member-selection tuple, Run Scope holder,
      // quantity record and their optional carriers. The grouped adoption
      // also passes the original Scope array in an optional argument. Each
      // provider owns open/retain/cleanup and two step callbacks, their tuple
      // and optional carriers, a retained Read slot and one OutputUse.
      // The configured Result limits retain the exact Plan, capacity, limits
      // and simultaneous extent pair. The Work vector and the simultaneous
      // publication constructor's original execution vector are funded above.
      // The task driver and physical cleanup callbacks coexist with one
      // synchronous Read-side action and its returned result. Whole File
      // adds the evidence receiver/map callbacks and retained Scope reference.
      // The publication handoff also retains its selected leader, the
      // Result Context builder's Read callback (compiled, definition,
      // publisher, installation, policy and inputs), and its scope return
      // result alongside the same issued pair and arrays.
      // Selected module case and optional requirements are live through Plan
      // selection. File selection also has a module/source pair and case.
      record_headers: 32L +
      11L * count.to_int64() +
      (if has_source { 5L } else { 0L }),
      reference_slots: 75L +
      24L * count.to_int64() +
      (if has_source { 8L } else { 0L }),
      scalar_words: 19L +
      6L * count.to_int64() +
      (if has_source { 2L } else { 0L }),
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    },
  ])
}

///|
/// Read the checked occurrence from the retained Model Plan borrow.
pub fn native_model_plan_occurrences(
  body : NativeClientSubmittedRequestBody,
) -> Array[@host.ClientInferOccurrence]? {
  guard body is Program(borrow) &&
    @resources.preparation_body_borrow_value(borrow) is Some(checked) else {
    return None
  }
  @host.prepared_client_composed_infer_occurrences(checked)
}

///|
/// Select the Provider from the already adopted Local installation. The
/// original Read still validates the Provider and output policy.
pub fn NativeLocalJournalCapture::prepare_native_model_occurrence_in_original_read(
  self : Self,
  runtime : NativeLocalPackagedRuntime,
  descriptions : ArrayView[LocalModelHttpInstallationSettings],
  occurrence : @host.ClientInferOccurrence,
  limits : @environment.ModelTaskLimits,
) -> Result[
  (NativeModelHttpExecution, NativeModelHttpInstallation),
  NativeClientModelHttpIssue,
] {
  let count = descriptions.length().to_int64()
  let inventory : @execution.PreparationRepresentationUnits = {
    record_headers: 2L,
    reference_slots: count + 1L,
    scalar_words: 3L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
  self
  .with_current_adoption_material_in_original_read((_, _, operations) => {
    fund_native_model_http_configuration(operations, inventory, inventory)
  })
  .map_err(issue => NativeClientModelHttpIssue::Original(issue))
  .bind(_ => {
    let configurations = Array(capacity=descriptions.length())
    for selected in descriptions {
      match
        self.read_model_http_configuration_in_original_read(
          selected.files,
          selected.provider_id,
          selected.response_profile_cid,
          limits,
          execution_file=selected.execution_file,
          policy_file=selected.policy_file,
        ) {
        Err(issue) => return Err(issue)
        Ok(configuration) => configurations.push(configuration)
      }
    }
    guard select_native_model_http_configuration(occurrence, configurations)
      is Some(index) else {
      return Err(ForeignOriginal)
    }
    self
    .prepare_model_http_execution_in_original_read(
      configurations[index],
      occurrence,
      limits,
    )
    .bind(execution => {
      self
      .admit_saved_model_http_installation_in_original_read(
        runtime,
        execution,
        occurrence,
        limits.bodies,
      )
      .map(installation => (execution, installation))
    })
  })
}
