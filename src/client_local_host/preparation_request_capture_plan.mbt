///|
pub suberror ClientRequestCapturePlanIssue {
  Plan(ClientInstalledManagedRunIssue)
  Limits(ClientRequestProgramPlanIssue)
  Module(ClientRequestProgramPlanIssue)
}

///|
pub type ClientInstalledCaptureInventory = (
  ClientInstalledCapturePlanSources,
  Array[Int64],
  Array[Int64],
)

///|
/// The accepted Run that supplies the evaluation time for captured Sources.
pub type ClientInstalledCaptureRun = (
  @publication_host.ClientRequestIdentity,
  @publication_host.ClientCompiledRun,
  @publication.PublicationContract,
)

///|
/// Retain the checked terminal consumer on the same Request before its
/// task module is installed.
pub fn[I] prepare_request_terminal_content_provider(
  owner : ClientRequestPreparation[I],
  input : I,
  prepared : @publication_host.PreparedClientProgram,
  original_run : ClientInstalledCaptureRun,
  contracts : ClientInstalledSequenceContracts,
  ports : ClientTerminalModelContentPorts,
) -> ClientInstalledContentProvider raise ClientRequestCapturePlanIssue {
  let (request, compiled, definition) = original_run
  guard owner.phase == ContentPlanReserved &&
    owner.program_domain_compilation_inputs
    is Some(RequestSerializationCompilation(_, _, selected_contracts, selected)) &&
    physical_equal(selected_contracts, contracts) &&
    @publication_host.client_compiled_run_serialization(compiled)
    is Some(component) &&
    physical_equal(selected, component) &&
    @publication_host.validate_client_run_binding(
      request, prepared, compiled, definition,
    )
    is Ok(_) else {
    raise Module(Preparation(ForeignOriginal))
  }
  let demand = match
    prepare_request_serialization_output_limits(
      owner,
      input,
      compiled,
      component,
      () => {
        client_terminal_serialization_workspace_limits(
          component,
          input_rows=component.max_rows,
        )
      },
      terminal=true,
    ) {
    Ok(value) => value
    Err(issue) => raise Module(Preparation(issue))
  }
  guard installed_terminal_content_provider(
      prepared, contracts, component, ports, demand,
    )
    is Some(provider) else {
    raise Plan(Unsupported)
  }
  owner.phase = ProgramPlanReserved
  provider
}

///|
/// Install the checked terminal task on the original source-free module.
/// The output provider uses the same preparation, quote and borrower as a
/// captured terminal task.
pub fn[I] prepare_request_source_free_terminal_module(
  owner : ClientRequestPreparation[I],
  input : I,
  original_run : ClientInstalledCaptureRun,
  contracts : ClientInstalledSequenceContracts,
  ports : ClientTerminalModelContentPorts,
  provider_factory : (@execution.ExecutionCapacity) -> Array[
    @local.ManagedProvider,
  ],
) -> Unit raise ClientRequestCapturePlanIssue {
  guard owner.compiled_program is Some(prepared) &&
    owner.program_source_free is None &&
    owner.program_captured is None &&
    !@publication_host.prepared_client_has_checked_sources(prepared) &&
    owner.program_domain_compilation_inputs
    is Some(
      RequestSerializationCompilation(manifests, compilation_limits, _, _),
    ) &&
    owner.program_compilation is Some(@publication_host.Tasks(compilation)) else {
    raise Module(Preparation(ForeignOriginal))
  }
  let terminal = prepare_request_terminal_content_provider(
    owner, input, prepared, original_run, contracts, ports,
  )
  let installed = contracts.original
  let original = prepare_installed_zero_acquisition_plan(
      Pure(prepared),
      contracts,
      installed.values_body,
      installed.fragment_body,
      installed.ordered_body,
      BuiltModels([]),
      BoundPureContent(terminal.output_bounds),
    )
    .map_err(issue => ClientRequestCapturePlanIssue::Plan(issue))
    .unwrap_or_error()
  let provider_factory = installed_content_provider_factory(
    provider_factory,
    Some(terminal),
  )
  let plan = attach_installed_compute_configuration(
      prepared,
      original,
      false,
      provider_factory,
      work_policy=SourceFreeInstallation,
    )
    .map_err(issue => ClientRequestCapturePlanIssue::Plan(issue))
    .unwrap_or_error()
  plan.compilation = Some(@publication_host.Tasks(compilation))
  owner.program_source_free = Some(plan)
  prepare_request_program_module_body(
    owner,
    input,
    contracts,
    manifests~,
    compilation_limits~,
    retained_output=false,
    provider_factory~,
  ) catch {
    issue => raise Module(issue)
  }
}

///|
/// Retain a provider's selected typed Source capacities under the original
/// Request, in the same reservation that owns the Query-time invocation.
pub fn[I] prepare_request_installed_capture_inventory(
  owner : ClientRequestPreparation[I],
  input : I,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  contracts : ClientInstalledSequenceContracts,
  values : String,
  fragment : String?,
  ordered : String?,
  selection : ClientInstalledSourceSelection,
  read_inventory : () -> Result[
    ClientInstalledCaptureInventory,
    ClientInstalledManagedRunIssue,
  ],
  manifests~ : @publication_host.ClientCompilationManifests,
  retained_output~ : Bool,
  provider_factory~ : (@execution.ExecutionCapacity) -> Array[
    @local.ManagedProvider,
  ],
  terminal_content~ : ClientInstalledContentProvider?,
  module_limits~ : @publication_host.ClientPureCompilationLimits? = None,
  original_run~ : ClientInstalledCaptureRun? = None,
  current~ : () -> Unit = () => (),
  dispatch_materials~ : ClientCapturedTaskMaterialsSelection? = None,
  compute_engine~ : @connector.CapabilityDescription? = None,
) -> Unit raise ClientRequestCapturePlanIssue {
  prepare_request_installed_capture_module(
    owner,
    input,
    contracts,
    invocation => {
      read_inventory().bind(inventory => {
        let (sources, transport, scratch) = inventory
        prepare_installed_capture_plan_for_sources_owned(
          prepared,
          request,
          selection,
          sources,
          transport,
          scratch,
          contracts,
          values,
          fragment,
          ordered,
          retained_output,
          provider_factory,
          invocation.map(parts => parts.0),
          invocation,
          compute_engine,
          terminal_content,
        )
      })
    },
    manifests~,
    retained_output~,
    provider_factory~,
    module_limits~,
    original_run~,
    current~,
    dispatch_materials~,
  )
}

///|
/// Prepare the captured module on its original Request. A timed invocation
/// and the physical Source inventory are constructed only after their existing
/// reservation. Partial preparation stays on this parent for cleanup.
pub fn[I] prepare_request_installed_capture_module(
  owner : ClientRequestPreparation[I],
  input : I,
  contracts : ClientInstalledSequenceContracts,
  construct_plan : (ClientInstalledCapturePlanInvocation?) -> Result[
    ClientInstalledManagedCapturePlan,
    ClientInstalledManagedRunIssue,
  ],
  manifests~ : @publication_host.ClientCompilationManifests,
  retained_output~ : Bool,
  provider_factory~ : (@execution.ExecutionCapacity) -> Array[
    @local.ManagedProvider,
  ],
  module_limits~ : @publication_host.ClientPureCompilationLimits? = None,
  original_run~ : ClientInstalledCaptureRun? = None,
  current~ : () -> Unit = () => (),
  dispatch_materials~ : ClientCapturedTaskMaterialsSelection? = None,
) -> Unit raise ClientRequestCapturePlanIssue {
  guard owner.input is Some(original) &&
    physical_equal(original, input) &&
    owner.compiled_program is Some(prepared) &&
    owner.program_captured is None else {
    raise Module(Preparation(ForeignOriginal))
  }
  if owner.phase != ProgramPlanReserved {
    match reserve_request_program_plan(owner, input) {
      Err(issue) => raise Module(Preparation(issue))
      Ok(_) => ()
    }
  }
  let invocation = match
    @publication_host.prepared_client_requires_query_time(prepared) {
    Err(issue) => raise Module(QueryTime(issue))
    Ok(false) => None
    Ok(true) => {
      guard original_run is Some((request, compiled, definition)) else {
        raise Module(QueryTime(ForeignRun))
      }
      current()
      let artifact = match request_program_compilation_original(owner, input) {
        Some(artifact) => artifact
        None =>
          prepare_request_program_compilation(
            owner,
            input,
            contracts,
            manifests~,
            compilation_limits=request_program_compilation_limits(owner, input),
            retained_output~,
            provider_factory~,
          ) catch {
            issue => raise Module(issue)
          }
      }
      current()
      reserve_request_query_time_invocation(owner, input, artifact) catch {
        issue => raise Module(issue)
      }
      current()
      guard owner.phase == ProgramPlanReserved else {
        raise Module(Preparation(WrongPhase))
      }
      owner.phase = Selecting
      let invoked : Result[
        ClientInstalledCapturePlanInvocation,
        ClientRequestCapturePlanIssue,
      ] = preparation_module_call(
        () => {
          guard @publication_host.client_compiled_run_matches_pure_compilation(
            compiled, prepared, artifact,
          ) else {
            return Err(Module(QueryTime(ForeignRun)))
          }
          @publication_host.restore_client_query_time_preparation(
            prepared, compiled, definition, request,
          )
          .map(time => {
            current()
            owner.phase = ProgramPlanReserved
            (time, request, compiled, definition)
          })
          .map_err(issue => Module(QueryTime(issue)))
        },
        () => if owner.phase == Selecting { owner.phase = ProgramBodyFailed },
      )
      Some(invoked.unwrap_or_error())
    }
  }
  guard owner.phase == ProgramPlanReserved else {
    raise Module(Preparation(WrongPhase))
  }
  owner.phase = Selecting
  let selected = preparation_module_call(
    () => {
      let plan = match construct_plan(invocation) {
        Err(issue) => return Err(ClientRequestCapturePlanIssue::Plan(issue))
        Ok(plan) => plan
      }
      guard physical_equal(plan.prepared, prepared) &&
        physical_equal(plan.installed_contracts, contracts) else {
        return Err(Module(Preparation(ForeignOriginal)))
      }
      // The Request remains the cleanup owner if current or compilation fails.
      owner.program_captured = Some(plan)
      current()
      owner.phase = ProgramPlanReserved
      Ok(plan)
    },
    () => if owner.phase == Selecting { owner.phase = ProgramBodyFailed },
  )
  let plan = match selected {
    Err(issue) => raise issue
    Ok(plan) => plan
  }
  let limits = match module_limits {
    Some(limits) => limits
    None =>
      request_program_compilation_limits(owner, input) catch {
        issue => raise Limits(issue)
      }
  }
  prepare_request_capture_module_body(
    owner,
    input,
    plan,
    manifests~,
    compilation_limits=limits,
    provider_factory~,
    invocation~,
    dispatch_materials~,
  ) catch {
    issue => raise Module(issue)
  }
}
