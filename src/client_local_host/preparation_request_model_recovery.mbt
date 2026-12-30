///|
/// Fixed workspace for the saved wire preflight. Callers fund it on the
/// original Request or Read before lending the already-owned wire.
pub fn model_recovery_measurement_workspace() -> Int64 {
  request_model_material_preflight_control_bytes
}

///|
/// Inspect the saved wire once without decoding it. Literal bytes and
/// structural nodes feed their own inventory roles; no UTF-16 unit count
/// stands in for a value node.
pub fn measure_model_recovery_capacity(
  count : Int32,
  wire_at : (Int32) -> String,
  containers : Int32,
) -> @execution.ExecutionCapacity? {
  guard count >= 0 && containers >= 0 else { return None }
  let mut nodes = 0L
  let mut bytes = 0L
  for index in 0..<count {
    guard request_model_material_source_geometry(wire_at(index))
      is Some((wire_bytes, wire_nodes, _)) else {
      return None
    }
    nodes += wire_nodes.to_int64()
    bytes += wire_bytes.to_int64()
  }
  request_model_recovery_layout(nodes, bytes, containers)
}

///|
fn request_model_recovery_layout(
  nodes : Int64,
  bytes : Int64,
  containers : Int32,
) -> @execution.ExecutionCapacity? {
  @execution.execution_capacity_inventory(
    [
      { unit: ValueNodeSlots, count: nodes, copies: 6, },
      { unit: DecodedTextBytes, count: bytes, copies: 6, },
      { unit: CanonicalWireBytes, count: bytes, copies: 4, },
      { unit: ValueNodeSlots, count: containers.to_int64(), copies: 8, },
    ],
    [
      { unit: ValueNodeSlots, count: nodes, copies: 2, },
      { unit: CanonicalWireBytes, count: bytes, copies: 4, },
      { unit: CursorRootSlots, count: Int64::min(nodes, 100L), copies: 2, },
    ],
    RetainedAlongsideExecution,
  )
}

///|
/// Reserve each saved-material/dependency/binding constructor on the SAME
/// physical restoration Request. The Journal's original Request/Definition
/// pair stays nominal; no checked owner, compiler or Model permission is
/// issued. Completed constructor retention accumulates while scratch is a
/// sequential peak. Failure leaves all prior capacity and cleanup intact.
fn[I] reserve_request_model_recovery_materials(
  owner : ClientRequestPreparation[I],
  input : I,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  count : Int32,
  wire_at : (Int32) -> String,
  containers : Int32,
) -> Result[(Int64, Int64), ClientRequestPreparationIssue] {
  guard (owner.phase == Open || owner.phase == ModelRecovery) &&
    owner.input is Some(original) &&
    physical_equal(original, input) &&
    owner.program_capacity is None &&
    owner.effect_capacity is None &&
    @publication.publication_contract_name(definition) == "run_definition" &&
    count >= 0 &&
    containers >= 0 else {
    return Err(ForeignOriginal)
  }
  match owner.program_domain_compilation_inputs {
    None => {
      if owner.phase != Open ||
        owner.snapshot_base is Some(_) ||
        owner.submitted_intent is Some(_) ||
        owner.program_check is Some(_) ||
        owner.program_json is Some(_) {
        return Err(WrongPhase)
      }
      owner.program_domain_compilation_inputs = Some(
        RequestModelRecovery(request, definition),
      )
    }
    Some(RequestModelRecovery(old_request, old_definition)) =>
      if !physical_equal(old_request, request) ||
        !physical_equal(old_definition, definition) {
        return Err(ForeignOriginal)
      }
    _ => return Err(ForeignOriginal)
  }
  owner.phase = Selecting
  preparation_module_call(
    () => {
      // Current/capacity admission precedes the original wire callback. The
      // callback only reads immutable already-owned Strings, once each.
      let (old_r, old_e) = match
        @resources.preparation_capacity_working_extents(owner.capacity, input) {
        Err(issue) => return Err(Capacity(issue))
        Ok(value) => value
      }
      match
        @resources.check_working_preparation_capacity_current(
          owner.capacity,
          input,
        ) {
        Err(issue) => return Err(Capacity(issue))
        Ok(_) => ()
      }
      guard @execution.checked_preparation_add_product(
          old_r,
          model_recovery_measurement_workspace(),
          1L,
        )
        is Some(preflight_execution) else {
        return Err(Policy)
      }
      let preflight_peak = Int64::max(old_e, preflight_execution)
      if preflight_peak > old_e {
        match
          @resources.reserve_working_preparation_phase(
            owner.capacity,
            input,
            old_r,
            preflight_peak,
          ) {
          Err(issue) => return Err(Capacity(issue))
          Ok(_) => ()
        }
      }
      let measured = measure_model_recovery_capacity(count, wire_at, containers)
      if preflight_peak > old_e {
        match
          @resources.reconcile_working_preparation_phase(
            owner.capacity,
            input,
            old_r,
            old_e,
          ) {
          Err(issue) => return Err(Capacity(issue))
          Ok(_) => ()
        }
      }
      guard measured is Some(required) &&
        @execution.checked_preparation_add_product(
          old_r,
          @execution.execution_capacity_retained_bytes(required),
          1L,
        )
        is Some(r) &&
        @execution.checked_preparation_add_product(
          old_r,
          @execution.execution_capacity_execution_bytes(required),
          1L,
        )
        is Some(e) else {
        return Err(Policy)
      }
      let peak = Int64::max(old_e, e)
      let material_execution = peak - Int64::max(old_e, r)
      let result = @resources.reserve_working_preparation_phase(
        owner.capacity,
        input,
        r,
        peak,
      )
      guard owner.phase == Selecting &&
        owner.input is Some(original) &&
        physical_equal(original, input) &&
        owner.program_domain_compilation_inputs
        is Some(RequestModelRecovery(old_request, old_definition)) &&
        physical_equal(old_request, request) &&
        physical_equal(old_definition, definition) else {
        return Err(ForeignOriginal)
      }
      owner.phase = ModelRecovery
      result
      .map(_ => (old_e, material_execution))
      .map_err(issue => Capacity(issue))
    },
    () => if owner.phase == Selecting { owner.phase = ModelRecovery },
  )
}

///|
/// Borrow the SAME physical recovery Request ledger. Identity and currentness
/// do not issue a Source read, Model permission or an independent Run.
pub fn[I] request_model_recovery_ledger(
  owner : ClientRequestPreparation[I],
  input : I,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
) -> Result[@resources.Ledger, ClientRequestPreparationIssue] {
  guard owner.phase == ModelRecovery &&
    owner.input is Some(original) &&
    physical_equal(original, input) &&
    owner.program_domain_compilation_inputs
    is Some(RequestModelRecovery(old_request, old_definition)) &&
    physical_equal(old_request, request) &&
    physical_equal(old_definition, definition) else {
    return Err(ForeignOriginal)
  }
  match
    @resources.check_working_preparation_capacity_current(owner.capacity, input) {
    Err(issue) => return Err(Capacity(issue))
    Ok(_) => ()
  }
  guard owner.phase == ModelRecovery &&
    owner.input is Some(original) &&
    physical_equal(original, input) &&
    owner.program_domain_compilation_inputs
    is Some(RequestModelRecovery(old_request, old_definition)) &&
    physical_equal(old_request, request) &&
    physical_equal(old_definition, definition) else {
    return Err(ForeignOriginal)
  }
  Ok(owner.ledger)
}

///|
/// Bind the journal-restored compiler's complete Model set to the original
/// recovery Request census. No recovered_module, compiler, ledger or Run is recreated.
/// The caller retains the complete returned Scope array before any callback.
pub fn[I] prepare_request_model_recovery_read_scopes(
  owner : ClientRequestPreparation[I],
  input : I,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  prepared : @publication_host.PreparedClientProgram,
  compiled : @publication_host.ClientCompiledRun,
  graphs : Array[@publication_host.ClientInferPlanGraph],
  model_limits : @resources.LedgerLimits,
  read_retained_bytes : Array[Int64],
  read_execution_bytes : Array[Int64],
  max_reservations : Int32,
  max_holdings : Int32,
  max_delegations : Int32,
  quantity_limits~ : @resources.QuantityAmounts? = None,
) -> Result[
  Array[@publication_host.ClientModelReadScope],
  ClientInstalledManagedRunIssue,
] {
  let count = graphs.length()
  let program = @publication_host.prepared_client_identity(prepared)
  guard owner.phase == ModelRecovery &&
    owner.input is Some(original) &&
    physical_equal(original, input) &&
    owner.program_domain_compilation_inputs
    is Some(RequestModelRecovery(old_request, old_definition)) &&
    physical_equal(old_request, request) &&
    physical_equal(old_definition, definition) &&
    owner.program_capacity is None &&
    owner.effect_capacity is None &&
    @publication_host.client_compiled_run_matches(compiled, prepared) &&
    @publication_host.check_client_compiled_run_definition(compiled, definition)
    is Ok(_) &&
    program.program_definition_cid ==
    @publication_host.client_request_program_cid(request) &&
    program.parameter_values_cid ==
    @publication_host.client_request_parameters_cid(request) &&
    @publication_host.client_compiled_run_infer_originals_match(
      compiled, graphs,
    ) &&
    read_retained_bytes.length() == count &&
    read_execution_bytes.length() == count &&
    read_retained_bytes.all(value => value > 0L) &&
    read_execution_bytes.all(value => value > 0L) else {
    return Err(ForeignOriginal)
  }
  let available = match preparation_initial_limits(owner.initial, input) {
    Err(issue) => return Err(Resource(issue))
    Ok(value) => value
  }
  if !installed_effect_limits_fit(model_limits, available) {
    return Err(InsufficientCapacity)
  }
  let identity = match
    @resources.preparation_capacity_inventory_original(owner.capacity, input) {
    Err(issue) => return Err(Preparation(issue))
    Ok(value) => value
  }
  if !@resources.original_ledger_preparation_available(identity) {
    return Err(ForeignOriginal)
  }
  if owner.program_domain_quote is None {
    let (r, e) = match
      request_model_scope_construction_quote(
        owner.capacity,
        input,
        max_reservations,
        max_holdings,
        max_delegations,
        model_count=count,
      ) {
      Err(issue) => return Err(issue)
      Ok(value) => value
    }
    let array_bytes = if count == 1 {
      match
        @execution.preparation_array_representation(1L, 1L, true).bind(units => {
          @execution.preparation_representation_cost(units)
        }) {
        None => return Err(InsufficientCapacity)
        Some(value) => value
      }
    } else {
      0L
    }
    guard @execution.checked_preparation_add_product(r, array_bytes, 1L)
      is Some(r) &&
      @execution.checked_preparation_add_product(e, array_bytes, 1L) is Some(e) else {
      return Err(InsufficientCapacity)
    }
    owner.program_domain_quote = Some((r, e))
  }
  let (r, e) = owner.program_domain_quote.unwrap()
  owner.phase = Selecting
  let result : Result[
    Array[@publication_host.ClientModelReadScope],
    ClientInstalledManagedRunIssue,
  ] = preparation_module_call(
    () => {
      if quantity_limits is Some(installed) {
        let selected = match
          request_model_group_quantity_limits(
            graphs[0],
            None,
            installed,
            graphs=Some(graphs),
          ) {
          None => return Err(InsufficientCapacity)
          Some(value) => value
        }
        if !@resources.quantity_configuration_matches(
            owner.ledger,
            Some(selected),
          ) {
          match @resources.configure_quantities(owner.ledger, selected) {
            Err(issue) => return Err(Ledger(issue))
            Ok(_) => ()
          }
        }
      }
      match
        @resources.grow_preparation_capacity_inventory(
          owner.capacity,
          input,
          r,
          e,
          Int32::max(request_preparation_borrow_limit, max_reservations),
          max_holdings,
          max_delegations,
        ) {
        Err(issue) => return Err(Preparation(issue))
        Ok(_) => ()
      }
      guard owner.phase == Selecting &&
        owner.input is Some(original) &&
        physical_equal(original, input) &&
        owner.program_domain_compilation_inputs
        is Some(RequestModelRecovery(old_request, old_definition)) &&
        physical_equal(old_request, request) &&
        physical_equal(old_definition, definition) &&
        @publication_host.client_compiled_run_infer_originals_match(
          compiled, graphs,
        ) &&
        read_retained_bytes.length() == count &&
        read_execution_bytes.length() == count &&
        read_retained_bytes.all(value => value > 0L) &&
        read_execution_bytes.all(value => value > 0L) else {
        return Err(ForeignOriginal)
      }
      if count == 1 {
        @publication_host.bind_client_model_read_scope(
          compiled,
          definition,
          graphs[0],
          owner.ledger,
          identity,
          model_limits=Some(model_limits),
        )
        .map(scope => [scope])
        .map_err(issue => ModelRead(issue))
      } else {
        @publication_host.bind_client_model_read_scopes(
          compiled,
          definition,
          graphs,
          owner.ledger,
          identity,
          read_retained_bytes,
          read_execution_bytes,
        ).map_err(issue => ModelRead(issue))
      }
    },
    () => if owner.phase == Selecting { owner.phase = ModelRecovery },
  )
  if owner.phase == Selecting {
    owner.phase = ModelRecovery
  }
  if result is Ok(_) {
    owner.program_domain_quote = None
  }
  result
}

///|
/// Transfer the recovered source-free Plan to the existing managed scheduler.
/// The restored Program, scopes and recovered_module must share this original Request's
/// capacity and Ledger. No Source or Model is executed during this transfer.
pub fn[I] prepare_request_recovered_model_managed_run(
  owner : ClientRequestPreparation[I],
  input : I,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  materials : @publication_host.ClientTaskRunMaterials,
  compiled : @publication_host.ClientCompiledRun,
  contracts : ClientInstalledSequenceContracts,
  scopes : Array[@publication_host.ClientModelReadScope],
  installed_providers : Int32,
  provider_factory : (@execution.ExecutionCapacity) -> Array[
    @local.ManagedProvider,
  ],
  component_factory : (
    Int32,
    @execution.ExecutionCapacity,
    @execution.GeneratedSequence,
    @execution.GeneratedSequence?,
  ) -> @local.ManagedProvider,
  terminal_content~ : ClientTerminalModelContentPorts?,
) -> (ClientInstalledManagedRun, ClientLocalRequirements) raise ClientRequestProgramPlanIssue {
  let (managed, selected) = prepare_request_recovered_model_plan(
    owner,
    input,
    request,
    definition,
    materials,
    compiled,
    contracts,
    scopes,
    installed_providers,
    provider_factory,
    component_factory,
    None,
    terminal_content~,
  )
  guard selected is RecoveredModelValues(requirements) else {
    raise Installed(ForeignOriginal)
  }
  (managed, requirements)
}

///|
/// The checked receiver and authenticated snapshot at one original occurrence.
pub(all) enum ClientRecoveredModelInput {
  Whole(ClientInstalledWholeSourceCapacity, ClientWholeSourceSnapshot)
  Query(ClientInstalledCaptureCapacity, String, Array[String])
}

///|
pub(all) struct ClientRecoveredModelInputs {
  occurrences : @publication_host.ClientDirectAcquisitionOccurrences
  sources : Array[ClientRecoveredModelInput]
}

///|
/// Use the same recovered Model names, read ownership and provider setup.
/// The caller retains File source custody and opens the resulting captured DAG.
pub fn[I] prepare_request_recovered_file_model_managed_run(
  owner : ClientRequestPreparation[I],
  input : I,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  materials : @publication_host.ClientTaskRunMaterials,
  compiled : @publication_host.ClientCompiledRun,
  contracts : ClientInstalledSequenceContracts,
  scopes : Array[@publication_host.ClientModelReadScope],
  installed_providers : Int32,
  provider_factory : (@execution.ExecutionCapacity) -> Array[
    @local.ManagedProvider,
  ],
  component_factory : (
    Int32,
    @execution.ExecutionCapacity,
    @execution.GeneratedSequence,
    @execution.GeneratedSequence?,
  ) -> @local.ManagedProvider,
  whole : ClientRecoveredModelInputs,
  terminal_content~ : ClientTerminalModelContentPorts? = None,
) -> ClientInstalledManagedRun raise ClientRequestProgramPlanIssue {
  let (managed, _) = prepare_request_recovered_model_plan(
    owner,
    input,
    request,
    definition,
    materials,
    compiled,
    contracts,
    scopes,
    installed_providers,
    provider_factory,
    component_factory,
    Some(whole),
    terminal_content~,
  )
  managed
}

///|
priv enum ClientRecoveredModelPlan {
  RecoveredModelValues(ClientLocalRequirements)
  RecoveredModelFile
}

///|
fn[I] prepare_request_recovered_model_plan(
  owner : ClientRequestPreparation[I],
  input : I,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  materials : @publication_host.ClientTaskRunMaterials,
  compiled : @publication_host.ClientCompiledRun,
  contracts : ClientInstalledSequenceContracts,
  scopes : Array[@publication_host.ClientModelReadScope],
  installed_providers : Int32,
  provider_factory : (@execution.ExecutionCapacity) -> Array[
    @local.ManagedProvider,
  ],
  component_factory : (
    Int32,
    @execution.ExecutionCapacity,
    @execution.GeneratedSequence,
    @execution.GeneratedSequence?,
  ) -> @local.ManagedProvider,
  whole : ClientRecoveredModelInputs?,
  terminal_content~ : ClientTerminalModelContentPorts? = None,
) -> (ClientInstalledManagedRun, ClientRecoveredModelPlan) raise ClientRequestProgramPlanIssue {
  let prepared = materials.prepared
  let compilation = materials.compilation
  let graphs = compilation.infers
  let dag = @publication_host.prepared_client_graph(prepared)
  let captures = whole.map(value => value.sources.length()).unwrap_or(0)
  let captured_ok = match whole {
    None =>
      @strategy.graph_captured_prefix(dag) == 0 &&
      @strategy.graph_source_free_inputs_complete(dag)
    Some(inputs) =>
      captures > 0 &&
      @publication_host.client_direct_acquisition_occurrence_count(
        inputs.occurrences,
      ) ==
      captures
  }
  guard owner.phase == ModelRecovery &&
    owner.input is Some(original_input) &&
    physical_equal(original_input, input) &&
    owner.program_domain_compilation_inputs
    is Some(RequestModelRecovery(original_request, original_definition)) &&
    physical_equal(original_request, request) &&
    physical_equal(original_definition, definition) &&
    owner.program_authoring is Some(authoring) &&
    physical_equal(authoring.original, prepared) &&
    authoring.result is Some(Ok(_)) &&
    owner.program_capacity is None &&
    owner.effect_capacity is None &&
    owner.program_source_free is None &&
    captured_ok &&
    graphs.length() > 0 &&
    scopes.length() == graphs.length() &&
    @publication_host.client_compiled_run_matches_tasks(
      compiled, prepared, compilation,
    ) &&
    @publication_host.check_client_compiled_run_definition(compiled, definition)
    is Ok(_) else {
    raise Preparation(ForeignOriginal)
  }
  let inventory = match
    @resources.preparation_capacity_inventory_original(owner.capacity, input) {
    Err(issue) => raise Preparation(Capacity(issue))
    Ok(value) => value
  }
  let matching_scopes = if scopes.length() == 1 {
    @publication_host.client_model_read_scope_original_inventory(
      scopes[0],
      owner.ledger,
      inventory,
    ) &&
    @publication_host.client_model_read_scope_live(
      scopes[0],
      compiled,
      definition,
      graphs[0],
    )
  } else {
    @publication_host.client_model_read_scopes_match_originals(
      scopes,
      compiled,
      definition,
      owner.ledger,
      inventory,
    )
  }
  guard matching_scopes else { raise Preparation(ForeignOriginal) }
  let content = match
    (terminal_model_content_component(compilation), terminal_content) {
    (None, None) => None
    (Some(component), Some(ports)) => Some((component, ports))
    _ => raise Preparation(ForeignOriginal)
  }
  // Both routes lower the checked tasks and the same Model fragments.
  // Journal materials already belong to the recovery reservation. Their
  // encoded length does not measure a new component or a copy of the Catalog.
  let mut sequences = 1L
  for graph in graphs {
    guard graph.serialization is None else { raise Installed(Unsupported) }
    sequences += model_component_sequence_count(graph)
  }
  let layout = measure_recovered_model_layout(
    prepared,
    graphs,
    content=content is Some(_),
  )
  let tasks = @strategy.graph_task_count(dag)
  let sort_proof = if content is Some((component, _)) &&
    @pipeline.serialization_sort(
      @lower.serialization_checked(component.barrier),
    )
    is Some(_) {
    guard client_local_value_node_proof_scratch_bytes() is Some(bytes) else {
      raise Preparation(Policy)
    }
    bytes
  } else {
    0L
  }
  guard request_model_provider_count(
      installed_providers,
      graphs.length() + (if content is Some(_) { 1 } else { 0 }),
    )
    is Some(provider_count) &&
    sequences <= 2147483647L &&
    request_model_module_container_bytes(
      tasks,
      captures,
      provider_count,
      whole_inputs=whole is Some(_),
      input_segments=(sequences - 1L).to_int(),
      model_components=graphs.length(),
    )
    is Some(containers) &&
    layout is Some(layout) &&
    @execution.checked_preparation_add_product(
      containers,
      if content is Some(_) {
        1L
      } else {
        0L
      },
      request_serialization_output_retained_controls,
    )
    is Some(retained_controls) &&
    @execution.checked_preparation_add_product(
      containers,
      if content is Some(_) {
        1L
      } else {
        0L
      },
      Int64::max(request_serialization_output_execution_controls, sort_proof),
    )
    is Some(execution_controls) &&
    @execution.checked_preparation_add_product(
      retained_controls,
      @execution.execution_capacity_retained_bytes(layout),
      1L,
    )
    is Some(retained) &&
    @execution.checked_preparation_add_product(
      execution_controls,
      @execution.execution_capacity_execution_bytes(layout),
      1L,
    )
    is Some(execution) else {
    raise Preparation(Policy)
  }
  let capacity = owner.capacity
  let (base_r, base_e) = match
    @resources.preparation_capacity_working_extents(capacity, input) {
    Err(issue) => raise Preparation(Capacity(issue))
    Ok(extents) => extents
  }
  guard @execution.checked_preparation_add_product(base_r, retained, 1L)
    is Some(total_r) &&
    @execution.checked_preparation_add_product(base_e, execution, 1L)
    is Some(total_e) else {
    raise Preparation(Policy)
  }
  owner.phase = Selecting
  defer (if owner.phase == Selecting { owner.phase = ProgramBodyFailed })
  let current_original = () => {
    owner.phase == Selecting &&
    owner.input is Some(original) &&
    physical_equal(original, input) &&
    physical_equal(owner.capacity, capacity) &&
    owner.program_source_free is None
  }
  match
    @resources.reserve_working_preparation_phase(
      capacity, input, total_r, total_e,
    ) {
    Err(issue) => raise Preparation(Capacity(issue))
    Ok(_) => ()
  }
  guard current_original() else { raise Preparation(ForeignOriginal) }
  let components = Array(capacity=graphs.length())
  for graph in graphs {
    components.push(
      lower_request_model_component(prepared, request, graph, contracts, None),
    )
  }
  let installed = extent => {
    let providers = provider_factory(extent)
    for index, component in components {
      providers.push(component_factory(index, extent, component.0, component.1))
    }
    providers
  }
  let terminal_content = match content {
    None => None
    Some((component, ports)) => {
      let rows = component.max_rows
      guard client_terminal_serialization_workspace_limits(component)
        is Some(profile) &&
        client_serialization_output_limits(
          compilation, component, rows, profile,
        )
        is Some(limits) &&
        client_serialization_workspace_capacity(limits) is Some(capacity) else {
        raise Installed(InsufficientCapacity)
      }
      let demand : ClientSerializationOutputDemand = {
        limits,
        capacity,
        generation_rows: rows,
        result_limits: None,
      }
      guard installed_model_terminal_content_provider(
          prepared, contracts, component, ports, demand,
        )
        is Some(provider) else {
        raise Installed(Unsupported)
      }
      Some(provider)
    }
  }
  let (source_free, captured_plan, plan) = match whole {
    None => {
      let configured = match
        prepare_installed_mock_model_source_free_with_contracts(
          prepared,
          compilation,
          contracts,
          contracts.original.values_body,
          contracts.original.fragment_body,
          contracts.original.ordered_body,
          retained_output=true,
          provider_factory=installed,
          terminal_content~,
        ) {
        Err(issue) => raise Installed(issue)
        Ok(value) => value
      }
      guard configured.model_local_requirements(prepared) is Some(requirements) else {
        raise Installed(Unsupported)
      }
      (Some(configured), None, RecoveredModelValues(requirements))
    }
    Some(inputs) => {
      let receiving = Array(capacity=captures)
      let whole_sources = []
      let queries = []
      for source in inputs.sources {
        let amount = match source {
          Whole(capacity, snapshot) => {
            whole_sources.push(capacity)
            snapshot.restoration_capacity(capacity)
          }
          Query(capacity, descriptor, rows) => {
            queries.push(capacity)
            source_capture_restoration_capacity(descriptor, rows)
          }
        }
        guard amount is Some(capacity) else { raise Preparation(Policy) }
        receiving.push(
          (
            @execution.execution_capacity_retained_bytes(capacity),
            @execution.execution_capacity_execution_bytes(capacity),
          ),
        )
      }
      // The authenticated snapshots fund receiving input and workspace. They
      // do not open a physical reader or consume a transport allowance.
      let no_transport = Array::make(captures, 0L)
      let configured = match
        prepare_installed_mock_model_capture_plan(
          prepared,
          request,
          compilation,
          queries,
          no_transport,
          no_transport,
          contracts,
          contracts.original.values_body,
          contracts.original.fragment_body,
          contracts.original.ordered_body,
          retained_output=true,
          provider_factory=installed,
          direct_occurrences=Some(inputs.occurrences),
          whole_sources~,
          terminal_content~,
          source_capacities=receiving,
        ) {
        Err(issue) => raise Installed(issue)
        Ok(value) => value
      }
      (None, Some(configured), RecoveredModelFile)
    }
  }
  guard current_original() else { raise Preparation(ForeignOriginal) }
  let continued = match
    @resources.continue_preparation_capacity(capacity, input) {
    Err(issue) => raise Preparation(Capacity(issue))
    Ok(value) => value
  }
  owner.program_capacity = Some(continued)
  owner.compiled_program = Some(prepared)
  owner.phase = ProgramPlanReserved
  let completed = match (source_free, captured_plan) {
    (Some(configured), None) =>
      complete_request_program_preparation_owned(owner, input, configured)
    (None, Some(configured)) =>
      complete_request_capture_preparation(owner, input, configured)
    _ => Err(ForeignOriginal)
  }
  match completed {
    Err(issue) => raise Preparation(issue)
    Ok(_) => ()
  }
  match
    adopt_request_model_managed_work(
      owner, input, continued, prepared, request, source_free, captured_plan,
    ) {
    Err(issue) => raise Installed(issue)
    Ok(work) => (work, plan)
  }
}

///|
fn measure_recovered_model_layout(
  prepared : @publication_host.PreparedClientProgram,
  graphs : Array[@publication_host.ClientInferPlanGraph],
  content~ : Bool = false,
) -> @execution.ExecutionCapacity? {
  let graph = @publication_host.prepared_client_graph(prepared)
  let limits = @publication_host.prepared_client_values_sequence_limits(
    prepared,
  )
  let mut retained = 0L
  let mut execution = 0L
  for infer in graphs {
    // The checked downstream Content prefix shares this singleton Model's
    // bound pipeline; count the additional lowered prefix on the same Request.
    let copies = if content { 2L } else { 1L }
    // A Model's checked task includes the inference boundary. The pure-task
    // writer cannot measure it; use the original Model fragment construction.
    guard @publication_host.measure_installed_client_composed_infer_graph_construction(
        infer.occurrence,
        infer.execution,
        limits,
        100000,
        10000,
        100,
      )
      is Ok(geometry) &&
      model_graph_construction_cost(geometry) is Some(bytes) &&
      @execution.checked_preparation_add_product(retained, bytes, copies)
      is Some(next_retained) &&
      @execution.checked_preparation_add_product(execution, bytes, copies)
      is Some(next_execution) else {
      return None
    }
    retained = next_retained
    execution = next_execution
  }
  let mut nodes = 0L
  let mut bytes = 0L
  for task in 0..<@strategy.graph_task_count(graph) {
    guard @strategy.graph_task_owner(graph, task) is Some(owner) else {
      return None
    }
    // Split task ordinals from one Model share that checked lowering.
    if graphs.any(infer => {
        physical_equal(
          owner,
          @publication_host.client_infer_occurrence_preparation(
            infer.occurrence,
          ),
        )
      }) {
      continue
    }
    guard @publication_host.prepared_client_values_task_sequence_limits(
        prepared, task,
      )
      is Some(limits) &&
      @publication_host.measure_prepared_client_task_pipeline_input(
        prepared, task, limits, 100000, 10000, 100,
      )
      is Ok((wire, structural_nodes, _)) &&
      @execution.checked_preparation_add_product(
        nodes,
        structural_nodes.to_int64(),
        1L,
      )
      is Some(next_nodes) &&
      @execution.checked_preparation_add_product(bytes, wire.to_int64(), 1L)
      is Some(next_bytes) else {
      return None
    }
    nodes = next_nodes
    bytes = next_bytes
  }
  guard request_model_recovery_layout(nodes, bytes, 0) is Some(ordinary) &&
    @execution.checked_preparation_add_product(
      retained,
      @execution.execution_capacity_retained_bytes(ordinary),
      1L,
    )
    is Some(total_retained) &&
    @execution.checked_preparation_add_product(
      execution,
      @execution.execution_capacity_execution_bytes(ordinary),
      1L,
    )
    is Some(total_execution) else {
    return None
  }
  @execution.execution_capacity(total_retained, total_execution)
}

///|
/// Project the existing checked direct-source inventory for the retained
/// Program. The caller funds this metadata constructor before entry.
pub fn[I] request_model_recovery_direct_occurrences(
  owner : ClientRequestPreparation[I],
  input : I,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  prepared : @publication_host.PreparedClientProgram,
) -> Result[
  @publication_host.ClientDirectAcquisitionOccurrences,
  ClientInstalledManagedRunIssue,
] {
  let program = @publication_host.prepared_client_identity(prepared)
  guard program.program_definition_cid ==
    @publication_host.client_request_program_cid(request) &&
    program.parameter_values_cid ==
    @publication_host.client_request_parameters_cid(request) else {
    return Err(ForeignOriginal)
  }
  match request_model_recovery_ledger(owner, input, request, definition) {
    Err(_) => return Err(ForeignOriginal)
    Ok(_) => ()
  }
  installed_direct_occurrences_owned(Pure(prepared))
}

///|
/// Rebuild only the checked acquisition plan. A missing selection stays
/// distinct from a refusal to fund its bindings on the original Request.
pub fn[I] request_model_recovery_source_routes(
  owner : ClientRequestPreparation[I],
  input : I,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  prepared : @publication_host.PreparedClientProgram,
  occurrences : @publication_host.ClientDirectAcquisitionOccurrences,
  requirement_for : (
    @checked.SourceExecutionSubject,
    @planning.QuerySourceEvidenceFacts,
  ) -> ModelSourceRequirement?,
) -> (
  @publication_host.ClientDirectAcquisitionOccurrences,
  Array[@sourceviews.SourceAcquisitionRoute],
  Bool,
)? raise ClientRequestProgramPlanIssue {
  // The saved capture read may have called the Host since occurrence selection.
  guard request_model_recovery_ledger(owner, input, request, definition)
    is Ok(_) else {
    return None
  }
  let routes = collect_request_source_routes(
    prepared,
    request,
    occurrences,
    Some(requirement_for),
    _ => (),
    route => Some(route),
  ) catch {
    _ => return None
  }
  let count = model_source_query_count(routes)
  let bound = bind_request_model_source_routes(occurrences, routes, count, bytes => {
    match
      reserve_request_model_recovery_construction(
        owner,
        input,
        request,
        definition,
        () => @execution.execution_capacity(bytes, bytes),
      ) {
      Ok(_) => ()
      Err(issue) => raise Preparation(issue)
    }
  })
  Some(bound)
}

///|
/// Original Effect compiler construction DATA after its checker/Model graph
/// preparation and before artifact emission. This borrows the same geometry;
/// it never issues a Request, compiler, ledger, currentness or physical grant.
/// Native backing must project the wire/container facts separately, rather
/// than treating logical R/E bytes as raw allocation bytes.
pub fn request_model_recovery_effect_compiler_capacity(
  value : @publication_host.ClientEffectCompilationConstruction,
) -> @execution.ExecutionCapacity? {
  guard program_artifact_construction_extents(
      @publication_host.client_effect_compilation_construction_geometry(value),
    )
    is Some((retained, scratch)) else {
    return None
  }
  @execution.execution_capacity_inventory(
    [{ unit: QuotedBytes, count: retained, copies: 1, }],
    [{ unit: QuotedBytes, count: scratch, copies: 1, }],
    RetainedAlongsideExecution,
  )
}

///|
/// Geometry of an already admitted original material, not of compiled IR.
/// The caller retains the exact wire/index pair and supplies the SAME funded
/// decode.observe_subtree_construction_geometry result and admission depth.
/// Its work field remains with the existing caller's observation/work owner.
/// Unmeasured Program/SQL/AQL lowering still uses the existing conservative
/// recovery recipe; a JSON Text node never stands for a compiled syntax tree.
pub fn request_model_recovery_material_capacity(
  wire : String,
  geometry : @decode.SubtreeConstructionGeometry,
  depth : Int32,
  containers : Int32,
) -> @execution.ExecutionCapacity? {
  if depth < 0 ||
    geometry.nodes < 1 ||
    geometry.arrays < 0 ||
    geometry.objects < 0 ||
    geometry.fields < 0 ||
    geometry.texts < 0 ||
    geometry.total_utf16 < 0L ||
    geometry.arrays > geometry.nodes ||
    geometry.objects > geometry.nodes - geometry.arrays ||
    geometry.fields >= geometry.nodes ||
    geometry.texts > geometry.nodes ||
    containers < 0 {
    return None
  }
  // Keep the old simultaneous roles/multiplicities, substituting actual
  // admitted nodes only for Value slots, actual text only for decoded text.
  @execution.execution_capacity_inventory(
    [
      { unit: ValueNodeSlots, count: geometry.nodes.to_int64(), copies: 6, },
      { unit: DecodedTextBytes, count: geometry.total_utf16 * 3L, copies: 6, },
      {
        unit: CanonicalWireBytes,
        count: wire.length().to_int64() * 3L,
        copies: 4,
      },
      { unit: ValueNodeSlots, count: containers.to_int64(), copies: 8, },
    ],
    [
      { unit: ValueNodeSlots, count: geometry.nodes.to_int64(), copies: 2, },
      {
        unit: CanonicalWireBytes,
        count: wire.length().to_int64() * 3L,
        copies: 4,
      },
      { unit: CursorRootSlots, count: depth.to_int64(), copies: 2, },
    ],
    RetainedAlongsideExecution,
  )
}

///|
/// The structured Program decoder's existing original inventory, before its
/// typed constructor. SQL/AQL text without that inventory remains unmeasured;
/// no JSON envelope count is substituted for syntax/lowering nodes here.
/// Index ownership, observation work and later compiler roles remain separate.
pub fn request_model_recovery_program_capacity(
  inventory : @syntax.ProgramConstructorInventory,
  source_depth : Int32,
) -> @execution.ExecutionCapacity? {
  guard program_structure_generic_inventories(inventory, source_depth)
    is Some(value) &&
    @execution.compose_preparation_representation([
      value.containers_peak,
      value.carriers_peak,
      value.failure_peak,
    ])
    is Some(peak) &&
    @execution.preparation_representation_cost(value.retained) is Some(retained) &&
    @execution.preparation_representation_cost(peak) is Some(execution) else {
    return None
  }
  // These same three roles coexist in the original structured decoder. Keep
  // their sum, exactly as program_structure_construction_quote does; only
  // its separately owned Source index/base/controller are excluded here.
  @execution.execution_capacity(retained, Int64::max(retained, execution))
}

///|
/// Construct authoring evidence from the exact source admitted by this material
/// Read. The saved full Run and original compiler owner must already match.
/// All collection/path/writer overlap is admitted on the SAME recovery Request,
/// and partial state remains in its existing authoring slot through failure.
pub fn[I] prepare_request_model_recovery_authoring_context(
  owner : ClientRequestPreparation[I],
  input : I,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  prepared : @publication_host.PreparedClientProgram,
  compiled : @publication_host.ClientCompiledRun,
  compiler : @publication_host.ClientProgramPreparationLimits,
) -> @publication_host.ClientAuthoringContextPreparation raise ClientRequestAuthoringIssue {
  guard owner.phase == ModelRecovery &&
    owner.input is Some(original) &&
    physical_equal(original, input) &&
    owner.program_capacity is None &&
    owner.effect_capacity is None &&
    owner.program_domain_compilation_inputs
    is Some(RequestModelRecovery(old_request, old_definition)) &&
    physical_equal(old_request, request) &&
    physical_equal(old_definition, definition) &&
    @publication_host.client_compiled_run_matches(compiled, prepared) &&
    @publication_host.check_client_compiled_run_definition(compiled, definition)
    is Ok(_) &&
    @publication_host.client_request_program_cid(request) ==
    @publication_host.prepared_client_identity(prepared).program_definition_cid &&
    @publication_host.client_request_parameters_cid(request) ==
    @publication_host.prepared_client_identity(prepared).parameter_values_cid else {
    raise Preparation(ForeignOriginal)
  }
  prepare_request_authoring_in_capacity(
    owner,
    input,
    prepared,
    compiler,
    owner.capacity,
  )
}

///|
/// Admit the saved journal before the material compiler enters. The original
/// Request already owns raw/parsed material. Audit, measured saved evidence and
/// failed-child overlap use its existing normalization continuation and laws.
pub fn[I] prepare_request_model_recovery_normalization(
  owner : ClientRequestPreparation[I],
  input : I,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  prepared : @publication_host.PreparedClientProgram,
  wire : String,
  compiler : @publication_host.ClientProgramPreparationLimits,
) -> @publication_host.ClientLocalNormalization raise ClientRequestNormalizationIssue {
  guard owner.phase == ModelRecovery &&
    owner.input is Some(original) &&
    physical_equal(original, input) &&
    owner.program_capacity is None &&
    owner.effect_capacity is None &&
    owner.program_domain_compilation_inputs
    is Some(RequestModelRecovery(old_request, old_definition)) &&
    physical_equal(old_request, request) &&
    physical_equal(old_definition, definition) &&
    @publication_host.client_request_program_cid(request) ==
    @publication_host.prepared_client_identity(prepared).program_definition_cid &&
    @publication_host.client_request_parameters_cid(request) ==
    @publication_host.prepared_client_identity(prepared).parameter_values_cid else {
    raise Preparation(ForeignOriginal)
  }
  prepare_request_model_recovery_normalization_owned(
    owner, input, prepared, wire, compiler,
  )
}

///|
// Only the fixed public entry above or the same material Read below enters.
// Keeping Selecting across the whole inverse fences every Resource callback.
fn[I] prepare_request_model_recovery_normalization_owned(
  owner : ClientRequestPreparation[I],
  input : I,
  prepared : @publication_host.PreparedClientProgram,
  wire : String,
  compiler : @publication_host.ClientProgramPreparationLimits,
) -> @publication_host.ClientLocalNormalization raise ClientRequestNormalizationIssue {
  let phase = owner.phase
  owner.phase = Selecting
  defer {
    owner.phase = phase
  }
  let capacity = owner.capacity
  let state = request_program_normalization_state(
    owner, input, capacity, prepared, compiler,
  )
  if state.result is Some(result) {
    match result {
      Err(issue) => raise issue
      Ok(_) => {
        match
          @resources.check_working_preparation_capacity_current(capacity, input) {
          Err(issue) => raise Preparation(Capacity(issue))
          Ok(_) => ()
        }
        // Exact saved bytes still matter on a cached constructor retry.
        match
          @publication_host.admit_measured_prepared_client_local_normalization(
            state.audit.unwrap(),
            wire,
            state.construction.unwrap(),
          ) {
          Err(issue) => raise Normalization(issue)
          Ok(value) => return value
        }
      }
    }
  }
  prepare_request_program_normalization_owned(
    owner,
    input,
    state,
    capacity,
    restored_wire=Some(wire),
  )
}

///|
pub suberror ClientRequestModelRecoveryMaterialsIssue {
  Preparation(ClientRequestPreparationIssue)
  Normalization(ClientRequestNormalizationIssue)
  Authoring(ClientRequestAuthoringIssue)
  Materials(@publication_host.ClientTaskRunMaterialsIssue)
  Compilation(@publication_host.ClientCompiledRunIssue)
}

///|
/// Existing installed limits for Model recovery on either backend. The
/// original Request still reserves its measured body and compiler work.
pub fn client_installed_model_recovery_materials_limits() -> @publication_host.ClientValuesRunMaterialsLimits {
  {
    preparation: @publication_host.client_standard_program_preparation_limits(),
    sequence: @publication_host.client_standard_values_sequence_limits(),
    max_sequence_steps: 1000,
    max_sequence_work: 10000,
    max_evidence_bytes: 1000000,
    max_evidence_nodes: 100000,
    max_evidence_depth: 100,
  }
}

///|
/// Rebuild the saved body synchronously on its original Request. Only the
/// three wire decoders' workspace can return at this boundary. Their outputs,
/// older execution, and later construction sums stay on the same reservation.
pub fn[I, T, E] restore_client_model_recovery_original_bodies(
  owner : ClientRequestPreparation[I],
  input : I,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  material : String,
  policy : String,
  restore : () -> Result[T, E],
  discard : (T) -> Unit,
  refuse : (ClientRequestPreparationIssue) -> E,
) -> Result[T, E] {
  let (floor, workspace) = match
    reserve_request_model_recovery_materials(
      owner,
      input,
      request,
      definition,
      3,
      index => {
        match index {
          0 => material
          1 => policy
          _ => @publication.publication_contract_json(definition)
        }
      },
      4,
    ) {
    Ok(value) => value
    Err(issue) => return Err(refuse(issue))
  }
  let restored = match restore() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let capacity = owner.capacity
  let bound = () => {
    owner.input is Some(original) &&
    physical_equal(original, input) &&
    owner.program_domain_compilation_inputs
    is Some(RequestModelRecovery(old_request, old_definition)) &&
    physical_equal(old_request, request) &&
    physical_equal(old_definition, definition)
  }
  guard owner.phase == ModelRecovery && bound() else {
    discard(restored)
    return Err(refuse(ForeignOriginal))
  }
  owner.phase = Selecting
  defer (if owner.phase == Selecting { owner.phase = ModelRecovery })
  // Keep the recovery pair immutable across the callbackful reservation cut.
  let returned : Result[Unit, ClientRequestPreparationIssue] = @resources.preparation_capacity_working_extents(
      capacity, input,
    )
    .map_err(issue => ClientRequestPreparationIssue::Capacity(issue))
    .bind(extents => {
      let (retained, execution) = extents
      guard workspace <= execution else { return Err(ForeignOriginal) }
      let target = Int64::max(
        retained,
        Int64::max(floor, execution - workspace),
      )
      guard target <= execution else { return Err(ForeignOriginal) }
      @resources.reconcile_current_working_preparation_phase(
        capacity, input, retained, target,
      ).map_err(issue => Capacity(issue))
    })
  match returned {
    Ok(_) if owner.phase == Selecting && bound() => Ok(restored)
    Ok(_) => {
      discard(restored)
      Err(refuse(ForeignOriginal))
    }
    Err(issue) => {
      discard(restored)
      Err(refuse(issue))
    }
  }
}

///|
/// Restore an ordinary Model's compiler, authoring and policy from the same
/// retained Run. No current Program, Source or external call participates.
pub fn[I] prepare_installed_saved_model_recovery(
  owner : ClientRequestPreparation[I],
  input : I,
  request : @publication_host.ClientRequestIdentity,
  definition_cid : String,
  original : @publication_host.ClientModelResumePreparationOriginal,
  expressions : @context.ExpressionProfiles,
  operations : @context.PureOperationProfiles,
  manifests : @publication_host.ClientCompilationManifests,
  graph~ : Bool,
) -> (
  @publication_host.ClientTaskRunMaterials,
  @publication_host.ClientAuthoringContextPreparation,
  @publication_host.ClientCompiledRun,
) raise ClientRequestModelRecoveryMaterialsIssue {
  let definition = original.definition
  guard original.effect is None &&
    @publication.publication_contract_identity(definition) == definition_cid else {
    raise Preparation(ForeignOriginal)
  }
  let policy = original.result_policy
  let policy_wire = @publication.captured_effect_dependency_body_json(policy)
  let (materials, authoring) = restore_client_model_recovery_original_bodies(
    owner,
    input,
    request,
    definition,
    original.materials_wire,
    policy_wire,
    () => {
      Ok(
        admit_request_model_recovery_materials(
          owner,
          input,
          request,
          definition,
          original.materials_wire,
          expressions,
          operations,
          manifests,
          client_installed_model_recovery_materials_limits(),
          graph~,
        ),
      ) catch {
        issue => Err(issue)
      }
    },
    // The Request already retains the ordinary compiler's authoring original.
    _ => (),
    issue => Preparation(issue),
  ).unwrap_or_error()
  let compiled = match
    @publication_host.client_task_run_materials_compiled_original(materials).bind(compiled => {
        @publication_host.with_client_infer_result_policy(
          compiled,
          @publication.captured_effect_dependency_body_cid(policy),
          policy_wire,
          65536,
          8192,
          64,
        )
      },
    ) {
    Ok(value) => value
    Err(issue) => raise Compilation(issue)
  }
  (materials, authoring, compiled)
}

///|
/// One same-parent inverse, not a fresh preparation/Root or a second compiler.
/// The fixed callback retains typed normalization before the compiler; original
/// source annotations are constructed after the complete saved Run matches.
pub fn[I] admit_request_model_recovery_materials(
  owner : ClientRequestPreparation[I],
  input : I,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  wire : String,
  expressions : @context.ExpressionProfiles,
  operations : @context.PureOperationProfiles,
  manifests : @publication_host.ClientCompilationManifests,
  limits : @publication_host.ClientValuesRunMaterialsLimits,
  graph~ : Bool,
) -> (
  @publication_host.ClientTaskRunMaterials,
  @publication_host.ClientAuthoringContextPreparation,
) raise ClientRequestModelRecoveryMaterialsIssue {
  guard owner.phase == ModelRecovery &&
    owner.input is Some(original) &&
    physical_equal(original, input) &&
    owner.program_domain_compilation_inputs
    is Some(RequestModelRecovery(old_request, old_definition)) &&
    physical_equal(old_request, request) &&
    physical_equal(old_definition, definition) &&
    owner.program_capacity is None &&
    owner.effect_capacity is None else {
    raise Preparation(ForeignOriginal)
  }
  owner.phase = Selecting
  defer {
    owner.phase = ModelRecovery
  }
  match
    @resources.check_working_preparation_capacity_current(owner.capacity, input) {
    Err(issue) => raise Preparation(Capacity(issue))
    Ok(_) => ()
  }
  let normalization_issue : Ref[ClientRequestNormalizationIssue?] = Ref(None)
  let material = @publication_host.admit_client_infer_run_materials(
    wire,
    @publication.publication_contract_identity(definition),
    expressions,
    operations,
    manifests,
    limits,
    restore_normalization=Some((prepared, journal) => {
      let identity = @publication_host.prepared_client_identity(prepared)
      if identity.program_definition_cid !=
        @publication_host.client_request_program_cid(request) ||
        identity.parameter_values_cid !=
        @publication_host.client_request_parameters_cid(request) {
        normalization_issue.val = Some(Preparation(ForeignOriginal))
        return false
      }
      let _ = prepare_request_model_recovery_normalization_owned(
        owner,
        input,
        prepared,
        journal,
        limits.preparation,
      ) catch {
        issue => {
          normalization_issue.val = Some(issue)
          return false
        }
      }
      true
    }),
    graph~,
  )
  let material = match material {
    Err(issue) =>
      match normalization_issue.val {
        Some(original) => raise Normalization(original)
        None => raise Materials(issue)
      }
    // The codec matched the embedded definition to this verified Journal
    // definition. Bind the compiler to the same in-process object used by Work.
    Ok(value) => { ..value, run_definition: definition, }
  }
  let compiled = match
    @publication_host.client_task_run_materials_compiled_original(material) {
    Err(issue) => raise Compilation(issue)
    Ok(value) => value
  }
  if !@publication_host.client_compiled_run_matches(compiled, material.prepared) ||
    !(@publication_host.check_client_compiled_run_definition(
      compiled, definition,
    )
    is Ok(_)) {
    raise Preparation(ForeignOriginal)
  }
  let authoring = prepare_request_authoring_in_capacity(
    owner,
    input,
    material.prepared,
    limits.preparation,
    owner.capacity,
  ) catch {
    issue => raise Authoring(issue)
  }
  (material, authoring)
}

///|
/// Project the warm Model journal under the SAME original Request before its
/// serializer starts. Parameter DATA is borrowed from the retained checker
/// input; no caller wire, standalone capacity or current catalogue can replace it.
pub fn[I] issue_request_model_run_materials(
  owner : ClientRequestPreparation[I],
  input : I,
  request : @publication_host.ClientRequestIdentity,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
) -> @publication_host.ClientCapturedInferRunMaterials raise ClientRequestProgramPlanIssue {
  guard owner.phase == ModelPlanReserved &&
    owner.compiled_program is Some(prepared) &&
    @publication_host.validate_client_run_binding(
      request, prepared, compiled, definition,
    )
    is Ok(_) else {
    raise Preparation(ForeignOriginal)
  }
  // The Common material holder and its two-field Host projection coexist
  // with the already funded material wire.
  guard @execution.preparation_representation_cost({
      record_headers: 2L,
      reference_slots: 6L,
      scalar_words: 0L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(controls) else {
    raise Preparation(Policy)
  }
  construct_request_model_run_materials_on_request(
    owner,
    input,
    compiled,
    retained_aliases=1L,
    extra_control_bytes=controls,
    fund => {
      @publication_host.issue_original_client_captured_infer_run_materials(
        request,
        compiled,
        definition,
        owner.native_parameters,
        fund,
      ).map_err(issue => InferMaterials(issue))
    },
  )
}

///|
// Both callers select the exact compiled Run and Definition before entering.
fn[I, A] construct_request_model_run_materials_on_request(
  owner : ClientRequestPreparation[I],
  input : I,
  compiled : @publication_host.ClientCompiledRun,
  retained_aliases~ : Int64,
  extra_control_bytes~ : Int64,
  extra_scratch_bytes~ : Int64 = 0L,
  construct : ((String, Int32, Int32, Int32) -> Bool) -> Result[
    A,
    ClientRequestProgramPlanIssue,
  ],
) -> A raise ClientRequestProgramPlanIssue {
  guard owner.program_capacity is Some(capacity) &&
    owner.compiled_program is Some(prepared) &&
    owner.program_compilation is Some(original_compilation) &&
    @publication_host.client_compiled_run_matches_pure_compilation(
      compiled, prepared, original_compilation,
    ) &&
    owner.input is Some(original) &&
    physical_equal(original, input) else {
    raise Preparation(ForeignOriginal)
  }
  construct_request_original_materials_owned(
    owner,
    input,
    capacity,
    () => {
      owner.phase == Selecting &&
      owner.input is Some(original) &&
      physical_equal(original, input) &&
      owner.compiled_program is Some(current) &&
      physical_equal(current, prepared) &&
      owner.program_compilation is Some(current_compilation) &&
      @publication_host.client_compiled_run_matches_pure_compilation(
        compiled, current, current_compilation,
      )
    },
    retained_aliases~,
    extra_control_bytes~,
    extra_scratch_bytes~,
    construct,
  )
}
