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
  let imports = native_mock_effect_import_construction(
    prepared,
    wire,
    values_create=first.is_mock_values_create(),
  )
  let operations = @local_host.prepare_native_local_file_effect_operation_demand(
    prepared, installations, wire, record_bytes, capture_recipes, imports,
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

///|
// Additional immutable producer/import metadata, before the actual SAME Plan
// capture operation is borrowed. The existing JSON constructor owns parser,
// Unicode and wire backing; zero here is its additive non-physical basis, not
// a Provider, a spare allowance or a claim of physical Source backing.
fn native_mock_effect_import_construction(
  prepared : @run_host.PreparedClientEffectComputation,
  wire : @execution.RowWireLimits,
  values_create~ : Bool = false,
) -> (@execution.ExecutionCapacity, @execution.ExecutionCapacity) raise ClientStop {
  let empty = @execution.execution_capacity(0L, 0L).unwrap()
  let candidate = @run_host.prepared_client_effect_computation_candidate(
    prepared,
  )
  let program = @checked.effect_program_static_checked_computation(candidate)
  let model = @run_host.prepared_client_effect_infer_occurrence(prepared)
  let unit = match model {
    Some(occurrence) =>
      @run_host.client_infer_occurrence_coordinates(occurrence).1
    None => {
      let headers = @checked.effect_program_static_headers(candidate)
      guard @syntax.effect_header_at(headers, 0) is Some(header) else {
        return (empty, empty)
      }
      @syntax.effect_header_stage(header)
    }
  }
  let imports = @checked.unit_result_import_count(program, unit)
    .unwrap_or(0)
    .to_int64()
  if model is Some(_) && imports == 0L {
    return (empty, empty)
  }
  let direct = @run_host.select_client_effect_direct_acquisition_occurrences(
    prepared, 1000000,
  ).unwrap_or_else(() => stop("LocalOriginalEffectCapacityUnavailable"))
  let units = @run_host.client_direct_acquisition_occurrence_count(direct).to_int64()
  if model is None && units == 0L && !values_create {
    return (empty, empty)
  }
  // The Model import route retains its existing composed reader admission.
  if model is Some(_) && (units == 0L || units > 2L) {
    stop("LocalOriginalEffectCapacityUnavailable")
  }
  let mut results = 0L
  let stages = @checked.checked_stage_results(program)
  if model is None {
    let declarations = @stage_results.stage_at(stages, unit).unwrap_or_else(() => {
      stop("LocalOriginalEffectCapacityUnavailable")
    })
    results = @results.count(declarations).to_int64()
    // The Source-only Query route can import a prior completed Source Unit.
    // Size the full producer Manifest and all its Results beside the Effect
    // Unit. The actual import proof still has to select that same producer.
    if imports == 1L &&
      units == 1L &&
      @run_host.client_direct_acquisition_occurrence_at(direct, 0)
      is Some((source_stage, _, _)) &&
      source_stage != unit &&
      @stage_results.stage_at(stages, source_stage) is Some(producer) {
      results += @results.count(producer).to_int64()
    }
  } else {
    for index in 0..<units.to_int() {
      let (stage, _, _) = @run_host.client_direct_acquisition_occurrence_at(
        direct, index,
      ).unwrap()
      let declarations = @stage_results.stage_at(stages, stage).unwrap_or_else(() => {
        stop("LocalOriginalEffectCapacityUnavailable")
      })
      results += @results.count(declarations).to_int64()
    }
  }
  // The Model path additionally retains its independent boundary Result.
  let extra_results = if model is Some(_) {
    native_mock_effect_extra_unit_results(prepared, unit).to_int64()
  } else {
    0L
  }
  results += extra_results
  // Per Result: Definition/Artifact/Derivation/Ordering. Per import: original
  // observation and derived Relation. Per producer: Invocation/full Manifest.
  // The imported combined scope and semantic Invocation add two bodies; the
  // once-selected original-observation retention projection adds one more.
  // Whole-input producers additionally retain their request, source policy,
  // Relation, Ordering and Scope; keyed callers borrow those same bodies.
  let documents = 4L * results + 2L * imports + 8L * units + 3L
  let json = @local_values.installed_json_effect_response_construction_capacity(
    empty, 16384, 1024, 20,
  ).unwrap_or_else(() => stop("LocalOriginalEffectCapacityUnavailable"))
  let r = @execution.checked_preparation_add_product(
    0L,
    @execution.execution_capacity_retained_bytes(json),
    Int64::max(6L, imports + 2L),
  ).unwrap_or_else(() => stop("LocalOriginalEffectCapacityUnavailable"))
  let arrays = @execution.preparation_array_representation(
    // Five additional public-evidence vectors retain borrowed original
    // contracts/schema/codec references; no second bodies or rows are made.
    3L * units + 8L,
    units + 8L * results + imports + extra_results,
    true,
  ).unwrap_or_else(() => stop("LocalOriginalEffectCapacityUnavailable"))
  let controls = @execution.preparation_representation_cost(
    @execution.compose_preparation_representation([
      arrays,
      {
        // The Source snapshot phase adds one bounded optional extent and
        // one local constructor closure. Also cover a transient emitted
        // usage tuple and the current body's extent and depth options.
        // The scoped Source copy adds its old and new optional counters and
        // the synchronous bridge callback's startup flag and captured slot.
        record_headers: 12L +
        extra_results +
        5L * units +
        5L * results +
        3L * imports +
        4L * 4096L * results,
        reference_slots: 27L +
        9L * extra_results +
        40L * units +
        24L * results +
        20L * imports +
        8L * 4096L * results,
        // A checked static dependency entry holds its three encoder
        // dimensions until that Result's complete static list is consumed.
        scalar_words: 2L * documents +
        extra_results +
        15L +
        3L * 4096L * results,
        // All static emitted Strings precede their parse callback. Their
        // existing shared byte budget bounds their total original text.
        owned_utf16_units: results * wire.max_bytes.to_int64(),
        owned_wire_bytes: results * wire.max_bytes.to_int64(),
      },
    ]).unwrap_or_else(() => stop("LocalOriginalEffectCapacityUnavailable")),
  ).unwrap_or_else(() => stop("LocalOriginalEffectCapacityUnavailable"))
  let retained = @execution.checked_preparation_add_product(r, controls, 1L).unwrap_or_else(() => {
      stop("LocalOriginalEffectCapacityUnavailable")
    },
  )
  let workspace = @execution.execution_capacity_execution_bytes(json) -
    @execution.execution_capacity_retained_bytes(json)
  let initial = @execution.execution_capacity(retained, retained + workspace).unwrap_or_else(() => {
      stop("LocalOriginalEffectCapacityUnavailable")
    },
  )
  // Each Result's complete dependency set shares max_bytes. Every parsed
  // node consumes a byte. The extra one-byte envelopes bound per-body fixed
  // parser controls/depth stacks (at most the existing 4096 body limit), not
  // another logical byte allowance. This ceiling is never reserved eagerly.
  let maximum_body = native_mock_effect_dependency_body_capacity(
    wire.max_bytes,
    wire.max_bytes,
    wire.max_depth,
  ).unwrap_or_else(() => stop("LocalOriginalEffectCapacityUnavailable"))
  let fixed_body = native_mock_effect_dependency_body_capacity(
    1,
    1,
    wire.max_depth,
  ).unwrap_or_else(() => stop("LocalOriginalEffectCapacityUnavailable"))
  let metadata = native_mock_effect_dependency_body_capacity(16384, 1024, 20).unwrap_or_else(() => {
      stop("LocalOriginalEffectCapacityUnavailable")
    },
  )
  let retained_max = @execution.checked_preparation_add_product(
    retained,
    @execution.execution_capacity_retained_bytes(metadata),
    documents,
  ).unwrap_or_else(() => stop("LocalOriginalEffectCapacityUnavailable"))
  let max_r = @execution.checked_preparation_add_product(
    retained_max,
    @execution.execution_capacity_retained_bytes(maximum_body) +
    4096L * @execution.execution_capacity_retained_bytes(fixed_body),
    2L * results,
  ).unwrap_or_else(() => stop("LocalOriginalEffectCapacityUnavailable"))
  let max_e = @execution.checked_preparation_add_product(
    max_r,
    @execution.execution_capacity_execution_bytes(maximum_body) -
    @execution.execution_capacity_retained_bytes(maximum_body) +
    workspace,
    1L,
  ).unwrap_or_else(() => stop("LocalOriginalEffectCapacityUnavailable"))
  let maximum = @execution.execution_capacity(max_r, max_e).unwrap_or_else(() => {
    stop("LocalOriginalEffectCapacityUnavailable")
  })
  let maximum = if values_create {
    // Source-free CREATE retains the original Invocation and every exported
    // Result's metadata together. Dependency bodies, snapshots and review
    // still use the shared direct capture geometry above.
    guard native_mock_values_invocation_metadata_capacity() is Some(invocation) &&
      native_mock_values_artifact_metadata_capacity() is Some(artifact) &&
      @execution.checked_preparation_add_product(
        @execution.execution_capacity_retained_bytes(invocation),
        @execution.execution_capacity_retained_bytes(artifact),
        results,
      )
      is Some(retained) &&
      @execution.execution_capacity(retained, retained) is Some(metadata) &&
      @execution.add_execution_capacity(maximum, metadata) is Some(maximum) else {
      stop("LocalOriginalEffectCapacityUnavailable")
    }
    maximum
  } else {
    maximum
  }
  // Direct starts with the existing warm recipe and grows on actual bodies.
  (if model is Some(_) { initial } else { empty }, maximum)
}
