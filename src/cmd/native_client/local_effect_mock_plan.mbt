///|
// Retained by the SAME command before fallible Scope completion/adoption.
// This is a caller record, never a new Request, grant or resource owner.
priv struct LocalNativeMockEffectPlan {
  first : LocalEffectFirstCompilation
  _retained_prepared : @run_host.PreparedClientEffectComputation
  _retained_plan : @local_values.ClientInstalledEffectManagedPlan
  _retained_import_recipes : Array[Array[@execution.ExecutionCapacity]]
  mut source_start : @local_host.NativeClientWorkFirstStart?
  mut scope : @run_host.ClientModelReadScope?
  mut source_started_at : String?
  mut source_completed_at : String?
  mut prefix : @local_values.ClientOriginalComposedKeyedPrefix?
  mut lookup : @run_host.ClientKeyedLookupInput?
  mut model_read : LocalNativeMockModelRead?
  mut model_output : @execution.CompletedOutput?
  mut direct_sources : LocalNativeMockEffectDirectSources?
  mut _retained_local_model_observation : @publication.CapturedEffectDependencyBody?
  mut _retained_local_model_dependencies : Array[(String, String, String)]?
  mut model_use : @infer.OutputUse?
  mut effect_host : @builtin.ConfiguredComputeHost[@strategy.RunIssue]?
  mut effect_capture : @strategy.CapturedEffectRunDAG?
  mut suffix : @local_values.LocalValuesExecution?
  mut suffix_failure : @local_values.LocalValuesExecutionFailure?
  mut proposals : LocalNativeMockEffectProposals?
  mut preview : LocalNativeMockEffectPreview?
  mut computation : LocalNativeMockEffectComputation?
  mut source_review : @local_host.NativeMockEffectReview?
  read_lifetime : @checkpoint.EffectReadLifetime
  targets : Array[LocalNativeMockEffectTarget]
  keyed_reads : Array[
    @checkpoint.EffectReadGate[@local_values.ClientInstalledKeyedSourceRead],
  ]
  sources : Array[@row_file.NativeRelationFileCapture]
  source_failures : Array[@row_file.NativeRelationFileFailure]
  source_reads : Array[
    @checkpoint.EffectReadGate[@local_values.ClientInstalledSourceRead],
  ]
  captured_inputs : Array[@row_host.RowCapturedInput]
  input_originals : Array[LocalNativeMockEffectSourceOriginal]
}

///|
fn LocalNativeMockEffectPlan::model_graph(
  self : Self,
) -> @run_host.ClientInferPlanGraph {
  self.first._retained_models[0].graph
}

///|
fn retain_native_mock_effect_plan(
  first : LocalEffectFirstCompilation,
  prepared : @run_host.PreparedClientEffectComputation,
  plan : @local_values.ClientInstalledEffectManagedPlan,
  capture_recipes : Array[Array[@execution.ExecutionCapacity]],
) -> LocalNativeMockEffectPlan {
  {
    first,
    _retained_prepared: prepared,
    _retained_plan: plan,
    _retained_import_recipes: capture_recipes,
    source_start: None,
    scope: None,
    source_started_at: None,
    source_completed_at: None,
    prefix: None,
    lookup: None,
    model_read: None,
    model_output: None,
    direct_sources: None,
    _retained_local_model_observation: None,
    _retained_local_model_dependencies: None,
    model_use: None,
    effect_host: None,
    effect_capture: None,
    suffix: None,
    suffix_failure: None,
    proposals: None,
    preview: None,
    computation: None,
    source_review: None,
    read_lifetime: @checkpoint.EffectReadLifetime::open(),
    targets: [],
    keyed_reads: [],
    sources: [],
    source_failures: [],
    source_reads: [],
    captured_inputs: [],
    input_originals: [],
  }
}

///|
fn native_mock_effect_managed_plan(
  prepared : @run_host.PreparedClientEffectComputation,
  first : LocalEffectFirstCompilation,
  mock : LocalProjectMockDeclarations,
  contracts : @local_values.ClientInstalledSequenceContracts,
  provider : @local_compute.ManagedProvider,
  record_bytes : Int32,
  capture_recipes~ : Array[Array[@execution.ExecutionCapacity]] = [],
) -> @local_values.ClientInstalledEffectManagedPlan raise ClientStop {
  guard first._retained_models.length() == 1 else {
    stop("LocalOriginalEffectPlanUnavailable")
  }
  let selected = first._retained_models[0]
  let limits = selected._retained_limits
  let compiled = first.model_compiled.unwrap_or_else(() => {
    stop("LocalOriginalEffectPlanUnavailable")
  })
  let model = match
    @local_host.prepare_native_local_effect_model_demand(
      prepared,
      compiled,
      first.allowed.compilation,
      first.definition,
      selected.graph,
      limits,
    ) {
    Ok(demand) => demand
    Err(PublicationCapacity) =>
      stop("LocalOriginalModelPublicationCapacityUnavailable")
    Err(ExecutionCapacity) => stop("LocalOriginalEffectCapacityUnavailable")
    Err(Managed) => stop("LocalOriginalEffectPlanUnavailable")
  }
  native_mock_effect_source_plan(
    prepared,
    first,
    mock,
    contracts,
    limits.identity.wire,
    record_bytes,
    capture_recipes,
    model=Some(model),
    provider_factory=_ => [provider],
  )
}

///|
fn native_mock_effect_source_plan(
  prepared : @run_host.PreparedClientEffectComputation,
  first : LocalEffectFirstCompilation,
  mock : LocalProjectMockDeclarations,
  contracts : @local_values.ClientInstalledSequenceContracts,
  wire : @execution.RowWireLimits,
  record_bytes : Int32,
  capture_recipes : Array[Array[@execution.ExecutionCapacity]],
  model~ : @local_values.ClientInstalledEffectModelDemand? = None,
  query_contracts~ : (String, String)? = None,
  report~ : (@local_values.ClientInstalledManagedRunIssue) -> Unit = _ => (),
  provider_factory~ : (@execution.ExecutionCapacity) -> Array[
    @local_compute.ManagedProvider,
  ],
) -> @local_values.ClientInstalledEffectManagedPlan raise ClientStop {
  guard mock.write_installations is Some(installations) else {
    stop("LocalOriginalEffectImplementationUnavailable")
  }
  let operations = @local_host.prepare_native_local_file_effect_operation_demand(
    prepared,
    installations,
    wire,
    record_bytes,
    capture_recipes,
    values_create=first.is_mock_values_create(),
  ) catch {
    TargetUnavailable => stop("LocalOriginalEffectImplementationUnavailable")
    CapacityUnavailable => stop("LocalOriginalEffectCapacityUnavailable")
  }
  let assets = @run_host.client_local_product_assets()
  let sources = first._retained_sources
  // The checked occurrence chooses the route. Only the direct Source path
  // supplies the installed Runtime's Query protocol, and Whole inputs ignore it.
  let (query, evidence) = query_contracts.unwrap_or(("", ""))
  match
    @local_values.prepare_installed_effect_managed_source_plan(
      prepared,
      first.request,
      sources.map(value => value._retained_input),
      query,
      evidence,
      sources.map(value => {
        match value._retained_reader {
          Rows(row) => row.limits.page.max_bytes.to_int64()
          Files(_, _) =>
            @local_host.local_project_mock_file_limits().page.max_bytes.to_int64()
        }
      }),
      sources.map(value => {
        match value._retained_reader {
          Rows(row) => row.limits.page.max_bytes.to_int64()
          Files(_, _) =>
            @local_host.local_project_mock_file_limits().page.max_bytes.to_int64()
        }
      }),
      contracts,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
      operations,
      model~,
      runtime_admission=true,
      provider_factory~,
    ) {
    Ok(plan) => plan
    Err(issue) => {
      report(issue)
      stop("LocalOriginalEffectPlanUnavailable")
    }
  }
}

///|
// Borrow the exact ordered acquisition owned by this prepared Effect Plan.
// A typed row reader for another installed declaration cannot replace it.
fn native_http_effect_whole_source_matches(
  plan : @local_values.ClientInstalledEffectManagedPlan,
  index : Int32,
  source : LocalProjectMockEffectSourceInput,
) -> Bool {
  guard @local_values.prepared_installed_effect_managed_whole_source(
      plan, index,
    )
    is Ok((whole, acquisition, capacity)) else {
    return false
  }
  let provider = match source._retained_reader {
    Rows(row) => row.provider.capacity()
    Files(_, listing) => listing.capacity()
  }
  @local_values.check_installed_whole_source_capacity(
    capacity, acquisition, provider,
  ) &&
  @row_host.check_row_input_acquisition_original(
    acquisition,
    source._retained_source._retained_declaration,
    whole,
  )
  is Ok(_)
}

///|
fn LocalCommandBusinessPreparation::prepare_mock_effect_plan(
  self : LocalCommandBusinessPreparation,
  first : LocalEffectFirstCompilation,
  installation : LocalRunInstallation,
) -> Unit raise ClientStop {
  guard self.original.business is Some(business) &&
    self.original.journal is Some(journal) &&
    physical_equal(journal, self.capture) &&
    self.original.journal_read_open &&
    !business.active &&
    business.request_parent is Some(parent) &&
    business.request_input is Some(input) &&
    business.request_body is Some(body) &&
    body is @local_host.Effect(borrow) &&
    @initial_resources.preparation_body_borrow_value(borrow) is Some(prepared) &&
    business.request_run is None &&
    business.effect_model is None &&
    first.matches_model_work_before_store(business.model_work) &&
    (
      first._retained_models.length() == 1 ||
      (
        first._retained_models.is_empty() &&
        first.model_compiled is None &&
        (!first._retained_sources.is_empty() || first.is_mock_values_create())
      )
    ) &&
    self.original.project is Some(project) &&
    project.mock_declarations is Some(mock) else {
    stop("LocalOriginalEffectPlanUnavailable")
  }
  // Borrow the immutable protocol bodies while the original Journal Read is
  // entered. Request entry suspends that Read, so only the borrowed DATA may
  // cross into the Request. Common still selects the route from the Program.
  let query_contracts = if first._retained_models.is_empty() &&
    !first._retained_sources.is_empty() {
    guard self.original.runtime is Some(runtime) else {
      stop("PackagedLocalRuntimeChanged")
    }
    match runtime.query_contract_assets() {
      Ok(contracts) => contracts
      Err(issue) => {
        self.original.retain_primary(CommandRuntime(issue))
        stop("PackagedLocalRuntimeChanged")
      }
    }
  } else {
    None
  }
  self.original.with_business_request(self.capture, () => {
    let capture_recipes = []
    let plan = if first._retained_models.is_empty() {
      let file_limits = @local_host.local_project_mock_file_limits()
      native_mock_effect_source_plan(
        prepared,
        first,
        mock,
        self.installed_contracts,
        {
          max_columns: 100,
          max_order_work: file_limits.max_work,
          max_bytes: file_limits.page.max_bytes,
          max_nodes: file_limits.page.max_nodes,
          max_depth: file_limits.page.max_depth,
        },
        native_mock_effect_record_bytes(installation),
        capture_recipes,
        query_contracts~,
        report=issue => {
          self.original.retain_primary(
            CommandBusinessEffectProposals(Managed(issue)),
          )
        },
        provider_factory=native_request_provider_factory,
      )
    } else {
      let selected = first._retained_models[0]
      let limits = selected._retained_limits
      let provider = @infer.composed_local_provider(
        selected.graph.occurrence,
        limits,
        inputs => {
          // This Native root reads its captured inputs through the original
          // composed Source closure; unrelated external ports cannot replace it.
          if !inputs.is_empty() || business.model_work.length() != 1 {
            return Err(@infer.InvalidAdvance)
          }
          // The SAME command slot owns this original Work through its real
          // cleanup ACK. Retained provider metadata must not independently pin
          // the closed Work/Journal after that slot has retired.
          business.model_work[0]
          .borrow_opened_original_model()
          .map_err(_ => @infer.InvalidAdvance)
        },
        _ => @compute_sdk.ComputeUnsupported,
      )
      let plan = native_mock_effect_managed_plan(
        prepared,
        first,
        mock,
        self.installed_contracts,
        provider,
        native_mock_effect_record_bytes(installation),
        capture_recipes~,
      )
      // The finite Source plan selects Whole acquisition independently of
      // whether its exact installed File reader supplies typed rows or files.
      if selected.provider is HttpModel(_) {
        for index, source in first._retained_sources {
          if !native_http_effect_whole_source_matches(plan, index, source) {
            stop("LocalOriginalModelHttpEffectUnavailable")
          }
        }
      }
      plan
    }
    let state = retain_native_mock_effect_plan(
      first, prepared, plan, capture_recipes,
    )
    business.effect_model = Some(state)
    // The original input borrow precedes Plan construction; return it before
    // Scope/census growth and final completion, never reconstruct that input.
    @local_host.return_native_client_submitted_request_body(body).unwrap_or_else(() => {
        stop("LocalOriginalEffectPlanUnavailable")
      },
    )
    |> ignore
    business.request_body = None
    if first._retained_models is [selected] {
      let quantities = match selected.provider {
        MockModel(_, _) => None
        HttpModel(_) => Some(native_model_plan_quantities([selected.graph]))
      }
      state.scope = Some(
        @local_values.prepare_request_effect_model_read_scope(
          parent,
          input,
          plan,
          quantity_limits=quantities,
        ).unwrap_or_else(() => stop("LocalOriginalModelScopeUnavailable")),
      )
    }
    @local_values.complete_request_effect_preparation(parent, input, plan).unwrap_or_else(() => {
        stop("LocalOriginalEffectPlanUnavailable")
      },
    )
    let run = (match state.scope {
      Some(scope) =>
        @local_values.begin_request_effect_model_managed_run(
          parent,
          first.request,
          scope,
        )
      None =>
        @local_values.begin_request_effect_managed_run(parent, first.request)
    }).unwrap_or_else(() => stop("LocalOriginalEffectPlanUnavailable"))
    business.request_run = Some(run)
    business.request_parent = None
    business.request_initial = None
    business.request_input = None
    business.request_intent = None
  })
}
