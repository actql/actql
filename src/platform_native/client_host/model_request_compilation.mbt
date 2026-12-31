///|
pub enum NativeModelRequestGraphIssue {
  GraphCapacity
  GraphLookupProfile
  GraphPlan(@local.ClientRequestProgramPlanIssue)
  GraphBounds(@infer.Issue)
}

///|
pub(all) enum NativeLocalModelPlanningIssue {
  PlanGraph(NativeModelRequestGraphIssue)
  PlanTransport(NativeClientModelHttpIssue)
  PlanCompilation(@local.ClientRequestProgramPlanIssue)
}

///|
/// Preserve a refusal from the checked plan or selected execution only.
pub fn NativeLocalModelPlanningIssue::submission_refusal(
  self : Self,
) -> (String, String)? {
  match self {
    PlanGraph(GraphPlan(issue)) | PlanCompilation(issue) =>
      source_program_plan_refusal(issue)
    PlanTransport(issue) => issue.preparation_refusal_problem()
    PlanGraph(GraphCapacity | GraphLookupProfile | GraphBounds(_)) => None
  }
}

///|
/// Construct a checked occurrence and its bounds on the original Request.
/// Both entry points fund the same graph and retained caller materials.
pub fn[Input] prepare_native_model_request_graph(
  parent : @local.ClientRequestPreparation[Input],
  input : Input,
  occurrence : @host.ClientInferOccurrence,
  execution : @environment.ModelExecutionContract,
  contracts : @local.ClientInstalledSequenceContracts,
  new_occurrence_count : Int32,
  keyed_native_profile : @publication.PublicationContract?,
) -> Result[
  (@host.ClientInferPlanGraph, @infer.Limits),
  NativeModelRequestGraphIssue,
] {
  guard native_model_compilation_storage(
      new_occurrence_count,
      @host.prepared_client_has_checked_sources(occurrence.owner),
    )
    is Some(caller_material) else {
    return Err(GraphCapacity)
  }
  try {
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
  result_policy_wire : String,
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
        model_content_policy_wire=Some(result_policy_wire),
      )
    _ =>
      @local.prepare_request_models_compilation(
        parent,
        input,
        graphs,
        contracts,
        manifests~,
        compilation_limits~,
        model_content_policy_wire=Some(result_policy_wire),
      )
  }
}

///|
pub(all) struct NativeLocalModelCompilationPlan {
  occurrences : Array[@host.ClientInferOccurrence]
  graphs : Array[@host.ClientInferPlanGraph]
  bounds : Array[@infer.Limits]
  installations : Array[NativeModelHttpInstallation]
  mock_providers : Array[NativeLocalEffectModelProvider]?
  compilation : @host.ClientTaskCompilation
}

///|
/// Select every original occurrence and fund the whole compiler plan before
/// allocating its holders. Both entrances lend the same Request scope.
pub fn[Input, Issue] NativeLocalJournalCapture::prepare_original_model_compilation_plan(
  self : Self,
  parent : @local.ClientRequestPreparation[Input],
  input : Input,
  occurrences : Array[@host.ClientInferOccurrence],
  contracts : @local.ClientInstalledSequenceContracts,
  result_policy_wire : String,
  listings : NativeLocalListingOrigins,
  in_preparation : (() -> Result[Unit, Issue]) -> Result[Unit, Issue],
  bind : (NativeModelHttpPlan, @host.ClientInferOccurrence) -> Result[
    (@environment.ModelExecutionContract, NativeLocalEffectModelProvider),
    Issue,
  ],
  refuse : (NativeLocalModelPlanningIssue) -> Issue,
) -> Result[NativeLocalModelCompilationPlan, Issue] {
  let count = occurrences.length()
  let http_plan : NativeModelHttpPlan = { configurations: None, }
  let mut selected = None
  for index, occurrence in occurrences {
    let (execution, installation) = match bind(http_plan, occurrence) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let prepared = in_preparation(() => {
      let profile = match
        native_local_keyed_model_profile(occurrence, listings) {
        Ok(value) => value
        Err(_) => return Err(refuse(PlanGraph(GraphLookupProfile)))
      }
      prepare_native_model_request_graph(
        parent,
        input,
        occurrence,
        execution,
        contracts,
        if index == 0 {
          count
        } else {
          0
        },
        profile,
      )
      .map_err(issue => refuse(PlanGraph(issue)))
      .map(pair => {
        if selected is None {
          selected = Some(
            (
              Array(capacity=count),
              Array(capacity=count),
              Array(capacity=count),
            ),
          )
        }
        let (graphs, bounds, installations) = selected.unwrap()
        graphs.push(pair.0)
        bounds.push(pair.1)
        installations.push(installation)
      })
    })
    if prepared is Err(issue) {
      return Err(issue)
    }
  }
  guard selected is Some((graphs, bounds, providers)) else {
    return Err(refuse(PlanTransport(ForeignOriginal)))
  }
  let (installations, mock_providers) = if providers.all(provider => {
      provider is MockModel(_, _)
    }) {
    ([], Some(providers))
  } else {
    let http = Array(capacity=providers.length())
    for provider in providers {
      guard provider is HttpModel(installation) else {
        return Err(refuse(PlanTransport(ForeignOriginal)))
      }
      http.push(installation)
    }
    guard native_model_http_output_policies_match(self, http, graphs) else {
      return Err(refuse(PlanTransport(ForeignOriginal)))
    }
    (http, None)
  }
  let mut compilation = None
  in_preparation(() => {
    try {
      compilation = Some(
        compile_native_model_request(
          parent, input, graphs, contracts, result_policy_wire,
        ),
      )
      Ok(())
    } catch {
      issue => Err(refuse(PlanCompilation(issue)))
    }
  }).map(_ => {
    occurrences,
    graphs,
    bounds,
    installations,
    mock_providers,
    compilation: compilation.unwrap(),
  })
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
      8L * count.to_int64() + (if count == 1 { 1L } else { 0L }),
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
pub enum NativeLocalModelPlanBorrowIssue {
  ModelPlanBodyReturn(@resources.PreparationCapacityIssue)
  ModelPlanRequest(@local.ClientRequestPreparationIssue)
  ModelPlanUnavailable
}

///|
/// Exchange this Request's checked body for its original Model Plan borrow.
/// Record ownership immediately on either side of the fallible exchange.
pub fn[Input] borrow_original_local_model_plan(
  parent : @local.ClientRequestPreparation[Input],
  input : Input,
  body : NativeClientSubmittedRequestBody,
  prepared : @host.PreparedClientProgram,
  retain : (NativeClientSubmittedRequestBody?) -> Unit,
) -> Result[Array[@host.ClientInferOccurrence], NativeLocalModelPlanBorrowIssue] {
  return_native_client_submitted_request_body(body)
  .map_err(issue => ModelPlanBodyReturn(issue))
  .bind(_ => {
    retain(None)
    borrow_native_client_model_plan_input(parent, input).map_err(issue => {
      ModelPlanRequest(issue)
    })
  })
  .bind(plan => {
    retain(Some(plan))
    guard plan is Program(borrow) &&
      @resources.preparation_body_borrow_value(borrow) is Some(original) &&
      physical_equal(prepared, original) &&
      @host.prepared_client_composed_infer_occurrences(original)
      is Some(occurrences) else {
      return Err(ModelPlanUnavailable)
    }
    Ok(occurrences)
  })
}

///|
/// Read the configurations from the existing adopted Host under its Read.
pub fn NativeLocalJournalCapture::read_original_model_http_configurations(
  self : Self,
  descriptions : ArrayView[LocalModelHttpInstallationSettings],
  limits : @environment.ModelTaskLimits,
) -> Result[Array[NativeModelHttpConfiguration], NativeClientModelHttpIssue] {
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
    for entry in descriptions {
      match
        self.read_model_http_configuration_in_original_read(
          entry.files,
          entry.provider_id,
          entry.response_profile_cid,
          limits,
          execution_file=entry.execution_file,
          policy_file=entry.policy_file,
        ) {
        Err(issue) => return Err(issue)
        Ok(configuration) => configurations.push(configuration)
      }
    }
    Ok(configurations)
  })
}

///|
pub(all) enum NativeOriginalModelHttpExecutionIssue {
  ModelHttpOccurrence
  ModelHttpSelection
  ModelHttpBinding(NativeClientModelHttpIssue)
  ModelHttpInstallation(NativeClientModelHttpIssue)
}

///|
pub fn NativeOriginalModelHttpExecutionIssue::transport_issue(
  self : Self,
) -> NativeClientModelHttpIssue? {
  match self {
    ModelHttpBinding(issue) | ModelHttpInstallation(issue) => Some(issue)
    ModelHttpOccurrence | ModelHttpSelection => None
  }
}

///|
/// The plan owns one table for its original checked configurations. Each
/// occurrence still binds under the original Read and verifies its own Task.
struct NativeModelHttpPlan {
  mut configurations : (
    Array[NativeModelHttpConfiguration],
    Array[NativeModelHttpExecution?],
  )?
}

///|
fn NativeLocalJournalCapture::select_original_model_http_execution(
  self : Self,
  plan : NativeModelHttpPlan,
  occurrence : @host.ClientInferOccurrence,
  configurations : Array[NativeModelHttpConfiguration],
  limits : @environment.ModelTaskLimits,
) -> Result[NativeModelHttpExecution, NativeOriginalModelHttpExecutionIssue] {
  guard select_native_model_http_configuration(occurrence, configurations)
    is Some(index) else {
    return Err(ModelHttpSelection)
  }
  let executions = match plan.configurations {
    Some((original, executions)) => {
      guard physical_equal(original, configurations) else {
        return Err(ModelHttpBinding(ForeignOriginal))
      }
      executions
    }
    None => {
      let slots = configurations.length().to_int64()
      guard @execution.preparation_representation_cost({
          record_headers: 2L + slots,
          reference_slots: 2L * slots + 2L,
          scalar_words: 2L,
          owned_utf16_units: 0L,
          owned_wire_bytes: 0L,
        })
        is Some(retained) else {
        return Err(ModelHttpBinding(ForeignOriginal))
      }
      if self.fund_model_http_material_in_original_read(retained, retained)
        is Err(issue) {
        return Err(ModelHttpBinding(issue))
      }
      let executions = Array::make(configurations.length(), None)
      plan.configurations = Some((configurations, executions))
      executions
    }
  }
  let original = executions[index]
  self
  .prepare_model_http_execution_in_original_read(
    configurations[index],
    occurrence,
    limits,
    original~,
  )
  .map_err(issue => ModelHttpBinding(issue))
  .map(execution => {
    if original is None {
      executions[index] = Some(execution)
    }
    execution
  })
}

///|
/// Bind the selected Model and admit either its native or borrowed transport
/// under the same Local Read. Both use the original runtime and configuration.
pub fn NativeLocalJournalCapture::prepare_native_model_occurrence_in_original_read(
  self : Self,
  runtime : NativeLocalPackagedRuntime,
  plan : NativeModelHttpPlan,
  configurations : Array[NativeModelHttpConfiguration],
  occurrence : @host.ClientInferOccurrence,
  limits : @environment.ModelTaskLimits,
) -> Result[
  (NativeModelHttpExecution, NativeModelHttpInstallation),
  NativeOriginalModelHttpExecutionIssue,
] {
  guard @host.client_infer_occurrence_model_task_cid(occurrence) is Some(_) else {
    return Err(ModelHttpOccurrence)
  }
  self
  .select_original_model_http_execution(
    plan, occurrence, configurations, limits,
  )
  .bind(execution => {
    let admitted = match runtime.model_transport {
      NativeCommandModelTransport(ceiling) =>
        self.admit_model_http_installation_in_original_read(
          runtime,
          execution,
          occurrence,
          limits.bodies,
          ceiling,
        )
      RuntimeWithoutNativeModelTransport =>
        self.admit_saved_model_http_installation_in_original_read(
          runtime,
          execution,
          occurrence,
          limits.bodies,
        )
    }
    admitted
    .map(installation => (execution, installation))
    .map_err(issue => ModelHttpInstallation(issue))
  })
}
