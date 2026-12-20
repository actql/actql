///|
type LocalNativeMockEffectPlan = @local_host.NativeLocalFileEffectWork

///|
fn native_mock_effect_managed_plan(
  first : @local_host.NativeLocalEffectCompilation,
  mock : LocalProjectMockDeclarations,
  contracts : @local_values.ClientInstalledSequenceContracts,
  provider : @local_compute.ManagedProvider,
  record_bytes : Int32,
  capture_recipes~ : Array[Array[@execution.ExecutionCapacity]] = [],
) -> @local_values.ClientInstalledEffectManagedPlan raise ClientStop {
  guard first._retained_models.length() == 1 else {
    stop("LocalOriginalEffectPlanUnavailable")
  }
  let limits = first._retained_models[0]._retained_limits
  let model = match first.prepare_file_model_demand() {
    Ok(demand) => demand
    Err(PublicationCapacity) =>
      stop("LocalOriginalModelPublicationCapacityUnavailable")
    Err(ExecutionCapacity) => stop("LocalOriginalEffectCapacityUnavailable")
    Err(Managed) => stop("LocalOriginalEffectPlanUnavailable")
  }
  native_mock_effect_source_plan(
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
  first : @local_host.NativeLocalEffectCompilation,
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
  first.prepare_file_plan(
    installations,
    contracts,
    wire,
    record_bytes,
    capture_recipes,
    model~,
    query_contracts~,
    provider_factory~,
  ) catch {
    TargetUnavailable => stop("LocalOriginalEffectImplementationUnavailable")
    CapacityUnavailable => stop("LocalOriginalEffectCapacityUnavailable")
    Managed(issue) => {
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
  first : @local_host.NativeLocalEffectCompilation,
  installation : LocalRunInstallation,
) -> Unit raise ClientStop {
  guard self.original.business is Some(business) &&
    self.original.journal is Some(journal) &&
    physical_equal(journal, self.capture) &&
    self.original.journal_read_open &&
    !business.active &&
    business.request_parent is Some(parent) &&
    business.request_input is Some(input) &&
    business.request_body is Some(@local_host.Effect(borrow)) &&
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
    let adopted = if first._retained_models.is_empty() {
      guard mock.write_installations is Some(installations) else {
        stop("LocalOriginalEffectImplementationUnavailable")
      }
      let record_bytes = native_mock_effect_record_bytes(installation)
      first
      .adopt_direct_file_work(
        parent,
        input,
        borrow,
        installations,
        self.installed_contracts,
        record_bytes,
        state => business.effect_model = Some(state),
        () => business.request_body = None,
        query_contracts~,
      )
      .map(adopted => adopted.1) catch {
        TargetUnavailable =>
          stop("LocalOriginalEffectImplementationUnavailable")
        CapacityUnavailable => stop("LocalOriginalEffectCapacityUnavailable")
        Managed(issue) => {
          self.original.retain_primary(
            CommandBusinessEffectProposals(Managed(issue)),
          )
          stop("LocalOriginalEffectPlanUnavailable")
        }
      }
    } else {
      let capture_recipes = []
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
      let state = @local_host.NativeLocalFileEffectWork::new(
        first, prepared, plan, capture_recipes,
      )
      business.effect_model = Some(state)
      first.adopt_file_plan(
        parent,
        input,
        borrow,
        plan,
        () => business.request_body = None,
        scope => state.scope = Some(scope),
      )
    }
    match adopted {
      Ok(run) => business.request_run = Some(run)
      Err(Body(_) | Adoption(_)) => stop("LocalOriginalEffectPlanUnavailable")
      Err(ModelBounds) => stop("LocalOriginalModelBoundsUnavailable")
      Err(ModelScope(_)) => stop("LocalOriginalModelScopeUnavailable")
    }
    business.request_parent = None
    business.request_initial = None
    business.request_input = None
    business.request_intent = None
  })
}
