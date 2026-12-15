///|
/// Thin trusted assembly for an effect-free, source-free Run. Every checked Program,
/// compilation, admission, capacity and completion remains with its existing
/// Owner. This initial installation profile is not a language restriction.
pub(all) suberror WorkersFiniteFailure {
  InvalidInstallation
  UnsupportedProfile
  Preparation(@publication_host.ClientProgramPreparationIssue)
  Compilation(@publication_host.ClientValuesCompilationIssue)
  TaskCompilation(@publication_host.ClientTaskCompilationIssue)
  Materials(@publication_host.ClientValuesRunMaterialsIssue)
  TaskMaterials(@publication_host.ClientTaskRunMaterialsIssue)
  Binding(@publication_host.ClientValuesRunBindingIssue)
  TaskBinding(@publication_host.ClientTaskRunBindingIssue)
  Sequence(@publication_host.ClientTaskSequenceIssue)
  Registry(@execution.RegistryIssue)
  FragmentContract(@execution.FragmentContractIssue)
  OrderedContract(@execution.OrderedContractIssue)
  Fragments(@execution.SequenceFragmentIssue)
  Ledger(@resources.LedgerIssue)
  Run(@strategy.RunIssue)
  Local(@binding15.LocalDispatchIssue)
  Estimate(@binding15.LocalEstimateIssue)
  Search(@strategy.SearchIssue)
  Planning(@host_driver.AdaptiveEstimateIssue[@strategy.RunIssue])
  Host(@host_driver.ComputeHostIssue[@strategy.RunIssue])
}

///|
struct WorkersFiniteCompilation {
  original : @publication_host.ClientRunCompilation
  template : @publication.RunEvidenceValue
  compiled_plan : @publication.PublicationContract
}

///|
fn workers_finite_compilation(
  original : @publication_host.ClientRunCompilation,
) -> WorkersFiniteCompilation raise WorkersFiniteFailure {
  match original {
    Values(value) =>
      {
        original,
        template: @publication_host.client_values_compilation_template(value),
        compiled_plan: @publication_host.client_values_compilation_compiled_plan(
          value,
        ),
      }
    Tasks(value) =>
      {
        original,
        template: @publication_host.client_task_compilation_template(value),
        compiled_plan: @publication_host.client_task_compilation_compiled_plan(
          value,
        ),
      }
    Effects(_) => raise UnsupportedProfile
  }
}

///|
#export_name("workersFiniteEnvironment")
pub fn workers_finite_environment(
  wire : String,
  cid : String,
  expressions : @context.ExpressionProfiles,
  operations : @context.PureOperationProfiles,
  numeric_profile_cid : String?,
) -> @checked.CheckEnvironment raise WorkersFiniteFailure {
  match
    @publication_host.admit_client_check_environment(
      wire,
      cid,
      expressions,
      operations,
      numeric_profile_cid~,
    ) {
    Some(value) => value
    None => raise InvalidInstallation
  }
}

///|
fn workers_finite_contract_body(
  wire : String,
) -> @identity.CanonicalValue raise WorkersFiniteFailure {
  let source = match
    @source.parse_json(wire, {
      max_input_bytes: 100000,
      max_nodes: 10000,
      max_depth: 100,
    }) {
    Ok(value) => value
    Err(_) => raise InvalidInstallation
  }
  @identity.from_source(source, 10000, 100, 100000) catch {
    _ => raise InvalidInstallation
  }
}

///|
#export_name("workersFiniteContracts")
pub fn workers_finite_contracts(
  registry : String,
  values : String,
) -> @execution.RegisteredRelationContracts raise WorkersFiniteFailure {
  match
    @execution.admit_relation_registry(
      workers_finite_contract_body(registry),
      workers_finite_contract_body(values),
      { max_body_bytes: 100000, max_body_nodes: 10000, max_body_depth: 100, },
    ) {
    Ok(value) => value
    Err(issue) => raise Registry(issue)
  }
}

///|
/// Explicit installed expression contracts; a body/CID is admitted by the
/// common Owner before any expression context or physical task can be opened.
#export_name("workersFiniteFragmentContracts")
pub fn workers_finite_fragment_contracts(
  contracts : @execution.RegisteredRelationContracts,
  fragment : String,
  ordered : String?,
  physical : @execution.RegistryLimits,
) -> (@execution.FragmentContract, @execution.RegisteredOrderedContract?) raise WorkersFiniteFailure {
  let fragment = match
    @execution.admit_fragment_contract(
      contracts,
      workers_finite_contract_body(fragment),
      physical,
    ) {
    Ok(value) => value
    Err(issue) => raise FragmentContract(issue)
  }
  let ordered = match ordered {
    None => None
    Some(body) =>
      match
        @execution.admit_ordered_contract(
          contracts,
          workers_finite_contract_body(body),
          physical,
        ) {
        Ok(value) => Some(value)
        Err(issue) => raise OrderedContract(issue)
      }
  }
  (fragment, ordered)
}

///|
#export_name("workersFiniteManifests")
pub fn workers_finite_manifests(
  grammar : String,
  barriers : String,
) -> @publication_host.ClientCompilationManifests raise WorkersFiniteFailure {
  match
    @publication_host.admit_client_compilation_manifests(
      grammar, barriers, 100000, 10000, 100,
    ) {
    Ok(value) => value
    Err(_) => raise InvalidInstallation
  }
}

///|
fn workers_finite_profile(
  prepared : @publication_host.PreparedClientProgram,
) -> Unit raise WorkersFiniteFailure {
  let graph = @publication_host.prepared_client_graph(prepared)
  if !@strategy.graph_source_free_inputs_complete(graph) ||
    @strategy.graph_program_has_effects(graph) ||
    @publication_host.prepared_client_result_count(prepared) != 1 {
    raise UnsupportedProfile
  }
}

///|
/// Checking and lowering are pure and use the common bounded intake. No
/// source selector, provider, Ledger or Run is opened by preparation.
#export_name("workersFinitePrepare")
pub fn workers_finite_prepare(
  document : String,
  environment : @checked.CheckEnvironment,
) -> @publication_host.PreparedClientProgram raise WorkersFiniteFailure {
  let prepared = match
    @publication_host.prepare_effect_free_client_program(
      document,
      Json,
      environment,
      None,
      @publication_host.client_standard_program_preparation_limits(),
    ) {
    Ok(value) => value
    Err(issue) => raise Preparation(issue)
  }
  workers_finite_profile(prepared)
  prepared
}

///|
#export_name("workersFiniteCompile")
pub fn workers_finite_compile(
  prepared : @publication_host.PreparedClientProgram,
  manifests : @publication_host.ClientCompilationManifests,
  sequence : @lower.SequenceLimits,
  max_work : Int32,
  max_entries : Int32,
) -> WorkersFiniteCompilation raise WorkersFiniteFailure {
  workers_finite_profile(prepared)
  if @publication_host.client_run_uses_values_compilation(prepared) {
    match
      @publication_host.issue_prepared_client_values_compilation(
        prepared, manifests, sequence, max_entries, max_work, 100000, 10000, 100,
      ) {
      Ok(value) => workers_finite_compilation(Values(value))
      Err(issue) => raise Compilation(issue)
    }
  } else {
    match
      @publication_host.issue_prepared_client_task_compilation(
        prepared, manifests, sequence, max_entries, max_work, 100000, 10000, 100,
      ) {
      Ok(value) => workers_finite_compilation(Tasks(value))
      Err(issue) => raise TaskCompilation(issue)
    }
  }
}

///|
/// Reconstruct only the original serialized Run through its existing owner.
/// This does not issue authorization, extend lifetime, or open execution.
#export_name("workersFiniteAdmitMaterials")
pub fn workers_finite_admit_materials(
  body : String,
  expected_run_definition_cid : String,
  expressions : @context.ExpressionProfiles,
  operations : @context.PureOperationProfiles,
  manifests : @publication_host.ClientCompilationManifests,
  sequence : @lower.SequenceLimits,
  max_work : Int32,
  max_entries : Int32,
  numeric_profile_cid : String?,
) -> (
  @publication_host.PreparedClientProgram,
  WorkersFiniteCompilation,
  @publication.RunPublicationAdmission,
  @publication.PublicationContract,
) raise WorkersFiniteFailure {
  let materials = match
    @publication_host.admit_client_run_materials(
      body,
      expected_run_definition_cid,
      expressions,
      operations,
      manifests,
      {
        preparation: @publication_host.client_standard_program_preparation_limits(),
        sequence,
        max_sequence_steps: max_entries,
        max_sequence_work: max_work,
        max_evidence_bytes: 100000,
        max_evidence_nodes: 10000,
        max_evidence_depth: 100,
      },
      numeric_profile_cid~,
    ) {
    Ok(value) => value
    Err(Values(issue)) => raise Materials(issue)
    Err(Tasks(issue)) => raise TaskMaterials(issue)
  }
  workers_finite_profile(materials.prepared)
  (
    materials.prepared,
    workers_finite_compilation(materials.compilation),
    materials.admission,
    materials.run_definition,
  )
}

///|
/// Physical capacity comes only from the trusted installation. A new Ledger
/// cannot turn an existing Run into a retry or restart authorization.
#export_name("workersFiniteLedger")
pub fn workers_finite_ledger(
  limits : @resources.LedgerLimits,
) -> @resources.Ledger raise WorkersFiniteFailure {
  match @resources.create_ledger(limits) {
    Ok(value) => value
    Err(issue) => raise Ledger(issue)
  }
}

///|
#export_name("workersFiniteTemplate")
pub fn workers_finite_template(
  compilation : WorkersFiniteCompilation,
) -> @publication.RunEvidenceValue {
  compilation.template
}

///|
#export_name("workersFiniteCompiledPlan")
pub fn workers_finite_compiled_plan(
  compilation : WorkersFiniteCompilation,
) -> @publication.PublicationContract {
  compilation.compiled_plan
}

///|
/// The installing request Owner must already hold the original accepted Run
/// and current authority. This bridge cannot issue either. Binding is checked
/// before opening the caller's original Ledger or a physical task owner.
/// The JS entry additionally requires a protected, same-runtime Account gate.
#export_name("workersFiniteOpen")
pub fn workers_finite_open(
  prepared : @publication_host.PreparedClientProgram,
  compilation : WorkersFiniteCompilation,
  admission : @publication.RunPublicationAdmission,
  definition : @publication.PublicationContract,
  contracts : @execution.RegisteredRelationContracts,
  sequence_limits : @lower.SequenceLimits,
  execution : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
  capacity : @connector.FixedComputeCapacity,
  ledger : @resources.Ledger,
  search : @strategy.SearchLimits,
  milliseconds : Int64,
  max_work : Int32,
  max_entries : Int32,
  fragment : @execution.FragmentContract?,
  ordered : @execution.RegisteredOrderedContract?,
  fragment_limits : @execution.SequenceFragmentLimits?,
) -> @builtin.ConfiguredComputeHost[@strategy.RunIssue] raise WorkersFiniteFailure {
  workers_finite_profile(prepared)
  if milliseconds < 0L || max_work <= 0 || max_entries <= 0 {
    raise InvalidInstallation
  }
  match compilation.original {
    Values(value) =>
      match
        @publication_host.bind_source_free_client_values_run(
          prepared, value, admission, definition,
        ) {
        Ok(_) => ()
        Err(issue) => raise Binding(issue)
      }
    Tasks(value) =>
      match
        @publication_host.bind_client_task_run(
          prepared, value, admission, definition,
        ) {
        Ok(_) => ()
        Err(issue) => raise TaskBinding(issue)
      }
    Effects(_) => raise UnsupportedProfile
  }
  let graph = @publication_host.prepared_client_graph(prepared)
  let task_count = @strategy.graph_task_count(graph)
  let sequences = []
  for task in 0..<task_count {
    guard @strategy.graph_task_owner(graph, task) is Some(owner) else {
      raise UnsupportedProfile
    }
    let lowered = match @lower.prepare_sequence(owner, sequence_limits) {
      Ok(value) => value
      Err(issue) =>
        raise Sequence(
          @publication_host.ClientTaskSequenceIssue::Sequence(issue),
        )
    }
    let contexts = match fragment_limits {
      None => []
      Some(limits) =>
        match
          @execution.prepare_sequence_runtime_fragments(
            lowered, fragment, ordered, limits,
          ) {
          Ok(value) => value
          Err(issue) => raise Fragments(issue)
        }
    }
    let sequence = match
      @publication_host.prepare_client_task_sequence(
        prepared,
        task,
        contracts,
        contexts,
        sequence_limits,
        max_work,
        max_entries,
        prepared_sequence=Some(lowered),
      ) {
      Ok(value) => value
      Err(issue) => raise Sequence(issue)
    }
    // Keep the trusted installation's bounded execution requirements.
    guard @execution.generated_sequence_capacity(
        sequence, execution, measurement,
      )
      is Some(_) else {
      raise InvalidInstallation
    }
    sequences.push(sequence)
  }
  let declared = @builtin.local_compute_capability
  guard @connector.prepare_capability_registry([declared], 1, max_work)
    is Ok(registry) &&
    @connector.capability_registration_for_key(registry, declared.name)
    is Some(local_registration) else {
    raise InvalidInstallation
  }
  let dispatch = match
    @binding15.prepare_local_dispatch_plan(
      graph,
      registry,
      local_registration,
      sequences,
      execution,
      measurement,
      max_work,
      managed_capacity=capacity,
    ) {
    Ok(value) => value
    Err(issue) => raise Local(issue)
  }
  let run = match @strategy.open_source_free_dag(graph, ledger) {
    Ok(value) => value
    Err(issue) => raise Run(issue)
  }
  errdefer {
    // No task has started. Keep charged planning facts in the original Ledger.
    @strategy.stop_captured_dag(run)
    @strategy.refresh_captured_retention(run)
  }
  let driver = @host_driver.open_dispatch_driver(run)
  let local_module = match
    @binding15.bind_local_dispatch_plan(driver, dispatch) {
    Ok(value) => value
    Err(issue) => raise Local(issue)
  }
  let modules = match
    @builtin.assemble_configured_compute_modules(
      driver,
      registry,
      1,
      _ => @strategy.RunIssue::ForeignCandidate,
      with_local=Some(
        (
          local_module,
          issue => {
            @strategy.RunIssue::Implementation(
              WorkersFiniteFailure::Local(issue),
            )
          },
          issue => {
            @strategy.RunIssue::Implementation(
              WorkersFiniteFailure::Estimate(issue),
            )
          },
        ),
      ),
    ) {
    Ok(value) => value
    Err(_) => raise InvalidInstallation
  }
  match
    @binding15.install_local_task_rates(
      local_module, milliseconds, 0L, 0L, 0L, max_work, max_work,
    ) {
    Ok(_) => ()
    Err(issue) => raise Estimate(issue)
  }
  let host = match
    @builtin.open_configured_compute_host(
      modules, registry, capacity, max_entries, max_work, 1,
    ) {
    Ok(value) => value
    Err(issue) => raise Host(issue)
  }
  match
    @host_driver.configure_compute_host_estimates(
      @builtin.configured_host_runtime(host),
      Array::make(task_count, Some(1000)),
      search,
      0,
    ) {
    Ok(_) => host
    Err(Search(issue)) => raise Search(issue)
    Err(issue) => raise Planning(issue)
  }
}
