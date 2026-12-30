///|
// Sequence/schema/Plan DATA already has the original request_program_plan_quote
// debit. Add only the actual module's snapshot/selection containers and the
// six simultaneous sequence/dispatch arrays. Fixed family constructor controls
// remain trusted installed Host work; no Provider payload or IO allowance is
// inferred from its count. Node supplies its compiled composition count, RelA0.
fn request_model_module_container_bytes(
  tasks : Int32,
  captures : Int32,
  installed_providers : Int32,
  provider_captures~ : Int32 = 0,
  input_segments~ : Int32 = 0,
  model_components~ : Int32 = 0,
  whole_inputs~ : Bool = false,
) -> Int64? {
  // A captured Stage can also own the serialized Model continuation. Its
  // Compute tail is then empty, but the module's fixed containers still exist.
  guard tasks > 0 &&
    (whole_inputs || tasks >= captures) &&
    captures >= 0 &&
    installed_providers >= 0 &&
    provider_captures >= 0 &&
    provider_captures <= captures &&
    input_segments >= 0 &&
    model_components >= 0 &&
    model_components <= tasks &&
    input_segments.to_int64() <= 2L * tasks.to_int64() &&
    @local.local_module_container_inventory(
      if whole_inputs {
        tasks
      } else {
        tasks - captures
      },
      installed_providers,
    )
    is Some(containers) &&
    @execution.compose_preparation_representation([
      containers,
      // Only the plural constructor owns this extra ordered Array and its
      // original prefix/suffix pair records. Singles keep their old fields.
      closed_values_program_arrays(
        if model_components > 1 {
          1L
        } else {
          0L
        },
        if model_components > 1 {
          model_components.to_int64()
        } else {
          0L
        },
        true,
      ),
      {
        record_headers: if model_components > 1 {
          model_components.to_int64() + 1L
        } else {
          0L
        },
        reference_slots: if model_components > 1 {
          2L * model_components.to_int64() + 1L
        } else {
          0L
        },
        scalar_words: 0L,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      },
      // The two actual optional module fields and each retained Some carrier.
      {
        record_headers: input_segments.to_int64(),
        reference_slots: (if captures == 0 { 0L } else { 2L }) +
        input_segments.to_int64(),
        scalar_words: 0L,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      },
      closed_values_program_arrays(6L, 6L * tasks.to_int64(), true),
      closed_values_program_arrays(
        if captures == 0 {
          0L
        } else {
          3L + (if provider_captures == 0 { 0L } else { 1L })
        },
        3L * captures.to_int64() + provider_captures.to_int64(),
        true,
      ),
    ])
    is Some(units) else {
    return None
  }
  @execution.preparation_representation_cost(units)
}

///|
fn[I] begin_request_model_module(
  owner : ClientRequestPreparation[I],
  input : I,
  request : @publication_host.ClientRequestIdentity,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  compilation : @publication_host.ClientTaskCompilation,
  contracts : ClientInstalledSequenceContracts,
  captures : Int32,
  installed_providers : Int32,
  query_time : @publication_host.ClientQueryTimePreparation?,
  provider_captures~ : Int32 = 0,
  component_inputs~ : Bool = false,
  whole_inputs~ : Bool = false,
) -> @publication_host.PreparedClientProgram raise ClientRequestProgramPlanIssue {
  let retained_graphs = match owner.program_domain_compilation_inputs {
    Some(RequestModelCompilation(_, _, original_contracts, original)) => {
      guard physical_equal(original_contracts, contracts) &&
        compilation.infers.length() == 1 &&
        physical_equal(compilation.infers[0], original) else {
        raise Preparation(ForeignOriginal)
      }
      compilation.infers
    }
    Some(RequestModelsCompilation(_, _, original_contracts, originals)) => {
      guard physical_equal(original_contracts, contracts) &&
        originals.length() > 1 &&
        originals.length() == compilation.infers.length() else {
        raise Preparation(ForeignOriginal)
      }
      for index, original in originals {
        if !physical_equal(original, compilation.infers[index]) {
          raise Preparation(ForeignOriginal)
        }
      }
      originals
    }
    _ => raise Preparation(ForeignOriginal)
  }
  guard retained_graphs.length() > 0 else { raise Preparation(ForeignOriginal) }
  let graph = retained_graphs[0]
  guard owner.phase == ModelPlanReserved &&
    owner.input is Some(original) &&
    physical_equal(original, input) &&
    owner.compiled_program is Some(prepared) &&
    owner.program_capacity is Some(capacity) &&
    owner.program_compilation is Some(@publication_host.Tasks(artifact)) &&
    physical_equal(artifact, compilation) &&
    owner.program_source_free is None &&
    owner.program_captured is None &&
    owner.program_model is None &&
    !owner.program_body_attempted &&
    @publication_host.client_compiled_run_matches_tasks(
      compiled, prepared, compilation,
    ) &&
    @publication_host.check_client_compiled_run_definition(compiled, definition)
    is Ok(_) else {
    raise Preparation(ForeignOriginal)
  }
  let identity = @publication_host.prepared_client_identity(prepared)
  guard identity.program_definition_cid ==
    @publication_host.client_request_program_cid(request) &&
    identity.parameter_values_cid ==
    @publication_host.client_request_parameters_cid(request) &&
    installed_mock_model_compilation_matches(prepared, compilation) else {
    raise Preparation(ForeignOriginal)
  }
  // A serialized Model cannot construct its module before the original
  // same-Request prefix has retained its compiler and constructor output.
  guard (match (graph.serialization, owner.program_content) {
    (None, NoContent) => true
    (Some(component), SerializationContent(prefix)) =>
      physical_equal(prefix.prepared, prepared) &&
      physical_equal(prefix.request, request) &&
      physical_equal(prefix._observed_compiled, compiled) &&
      physical_equal(prefix._observed_definition, definition) &&
      @publication_host.client_task_compilation_serialization(compilation)
      is Some(original) &&
      physical_equal(original, component)
    _ => false
  }) else {
    raise Preparation(ForeignOriginal)
  }
  if query_time is Some(original) {
    match
      @publication_host.client_query_time_preparation_context_for_run(
        original, prepared, compiled, definition, request,
      ) {
      Err(issue) => raise QueryTime(issue)
      Ok(_) => ()
    }
  }
  let dag = @publication_host.prepared_client_graph(prepared)
  let mut input_segments = 0L
  if component_inputs {
    for original in retained_graphs {
      if original.serialization is None {
        input_segments += if @publication_host.client_infer_occurrence_terminal(
            original.occurrence,
          ) {
          1L
        } else {
          2L
        }
      }
    }
  } else if captures == 1 && graph.serialization is None {
    input_segments = if @publication_host.client_infer_occurrence_terminal(
        graph.occurrence,
      ) {
      1L
    } else {
      2L
    }
  }
  if input_segments > 2147483647L {
    raise Preparation(Policy)
  }
  let captured_tasks = @strategy.graph_captured_prefix(dag)
  // Whole inputs can supply distinct original ports of the same checked
  // task. Query captures still occupy one task each.
  guard (if whole_inputs {
      captured_tasks > 0 && captured_tasks <= captures
    } else {
      captured_tasks == captures
    }) &&
    (captures == 0 || captures == 1 || captures == 2) &&
    owner.program_plan_quote is Some((quoted_r, quoted_e)) &&
    request_model_module_container_bytes(
      @strategy.graph_task_count(dag),
      captures,
      installed_providers,
      provider_captures~,
      whole_inputs~,
      input_segments=input_segments.to_int(),
      model_components=if component_inputs {
        retained_graphs.length()
      } else {
        0
      },
    )
    is Some(bytes) else {
    raise Installed(Unsupported)
  }
  let (r, e) = match
    @resources.preparation_capacity_working_extents(capacity, input) {
    Err(issue) => raise Preparation(Capacity(issue))
    Ok(value) => value
  }
  // Every earlier Graph/compiler/material grow is retained, including the
  // original variable Plan debit. Never apply that older absolute quote again.
  guard r >= quoted_r && e >= quoted_e else { raise Preparation(Policy) }
  owner.phase = Selecting
  reserve_request_domain_graph_construction(owner, input, prepared, bytes)
  prepared
}

///|
// Only the existing native protocol path needs these Source controls. Fund
// them before preflight, then dispose the cursor/tuple before returning this
// exact temporary debit on the SAME still-working original reservation.
fn[I] request_native_model_protocol_construction_bytes(
  owner : ClientRequestPreparation[I],
  input : I,
  prepared : @publication_host.PreparedClientProgram,
  query : String,
  evidence : String,
) -> Int64 raise ClientRequestProgramPlanIssue {
  guard owner.program_capacity is Some(capacity) else {
    raise Preparation(ForeignOriginal)
  }
  reserve_request_domain_graph_construction(
    owner, input, prepared, request_model_material_preflight_control_bytes,
  )
  // The checked grow retained its exact absolute target. Read that DATA,
  // not the same current callback again merely to recover the prior debit.
  guard owner.program_domain_quote is Some((quoted_r, quoted_e)) else {
    raise Preparation(ForeignOriginal)
  }
  let r = quoted_r - request_model_material_preflight_control_bytes
  let e = quoted_e - request_model_material_preflight_control_bytes
  let bytes = request_model_material_body_bytes(
    2,
    index => if index == 0 { query } else { evidence },
    source_geometry=true,
  )
  // Both contract cursors have returned; the Source owns no physical child.
  let returned = @resources.reconcile_working_preparation_phase(
    capacity, input, r, e,
  )
  guard owner.phase == Selecting &&
    owner.input is Some(original_input) &&
    physical_equal(original_input, input) &&
    owner.compiled_program is Some(original_prepared) &&
    physical_equal(original_prepared, prepared) &&
    owner.program_capacity is Some(original_capacity) &&
    physical_equal(original_capacity, capacity) &&
    owner.program_domain_quote == Some((quoted_r, quoted_e)) else {
    raise Preparation(ForeignOriginal)
  }
  match returned {
    Err(issue) => raise Preparation(Capacity(issue))
    Ok(_) => ()
  }
  owner.program_domain_quote = None
  match bytes {
    None => raise Preparation(Policy)
    Some(value) => value
  }
}

///|
// Native pending capacity retains only its original Query requirement and
// scalar capacity. Its protocol parse/admission/registry and all completed
// Query writer frames have returned before any module/provider callback.
// Keep every later Graph/input grow and all actual Query output backing.
fn[I] reconcile_request_native_model_construction(
  owner : ClientRequestPreparation[I],
  input : I,
  prepared : @publication_host.PreparedClientProgram,
  scratch : Int64,
) -> Unit raise ClientRequestProgramPlanIssue {
  guard owner.phase == Selecting &&
    owner.input is Some(original) &&
    physical_equal(original, input) &&
    owner.compiled_program is Some(body) &&
    physical_equal(body, prepared) &&
    owner.program_capacity is Some(capacity) &&
    owner.program_domain_quote is Some((r, e)) &&
    scratch >= 0L &&
    scratch < r &&
    scratch <= e else {
    raise Preparation(ForeignOriginal)
  }
  let result = @resources.reconcile_working_preparation_phase(
    capacity,
    input,
    r - scratch,
    e - scratch,
  )
  guard owner.phase == Selecting &&
    owner.input is Some(original) &&
    physical_equal(original, input) &&
    owner.compiled_program is Some(body) &&
    physical_equal(body, prepared) &&
    owner.program_capacity is Some(original_capacity) &&
    physical_equal(original_capacity, capacity) &&
    owner.program_domain_quote == Some((r, e)) else {
    raise Preparation(ForeignOriginal)
  }
  match result {
    Err(issue) => raise Preparation(Capacity(issue))
    Ok(_) => owner.program_domain_quote = Some((r - scratch, e - scratch))
  }
}

///|
// The actual existing input/suffix lowering, selected by the SAME checked
// occurrence. Each constructor grows the same Request before invoking it.
fn[I] construct_request_model_input(
  owner : ClientRequestPreparation[I],
  input : I,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  graph : @publication_host.ClientInferPlanGraph,
  contracts : ClientInstalledSequenceContracts,
  query_time : @publication_host.ClientQueryTimePreparation?,
  complete_input_rows~ : ((Int32) -> Int32?)?,
) -> (@execution.GeneratedSequence, @execution.GeneratedSequence?) raise ClientRequestProgramPlanIssue {
  guard graph.serialization is None else { raise Installed(Unsupported) }
  let input_calls = model_component_sequence_count(graph)
  guard owner.program_data is Some(data) &&
    program_check_data_extent_cost(data) is Some(variable) &&
    @execution.checked_preparation_add_product(0L, variable, input_calls)
    is Some(bytes) else {
    raise Preparation(Policy)
  }
  reserve_request_domain_graph_construction(owner, input, prepared, bytes)
  lower_request_model_component(
    prepared,
    request,
    graph,
    contracts,
    query_time,
    complete_input_rows~,
  )
}

///|
fn model_component_sequence_count(
  graph : @publication_host.ClientInferPlanGraph,
) -> Int64 {
  if @publication_host.client_infer_occurrence_terminal(graph.occurrence) {
    1L
  } else {
    2L
  }
}

///|
// After funding, fresh and recovered Work lower the same original component.
fn lower_request_model_component(
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  graph : @publication_host.ClientInferPlanGraph,
  contracts : ClientInstalledSequenceContracts,
  query_time : @publication_host.ClientQueryTimePreparation?,
  complete_input_rows~ : ((Int32) -> Int32?)?,
) -> (@execution.GeneratedSequence, @execution.GeneratedSequence?) raise ClientRequestProgramPlanIssue {
  guard graph.serialization is None else { raise Installed(Unsupported) }
  let input_calls = model_component_sequence_count(graph)
  let (task, _, step) = @publication_host.client_infer_occurrence_coordinates(
    graph.occurrence,
  )
  let prefix = match
    prepare_client_local_sequences_owned(
      Pure(prepared),
      contracts,
      contracts.original.values_body,
      contracts.original.fragment_body,
      contracts.original.ordered_body,
      selected_task=Some(task),
      infer_prefix=Some((task, step - 1)),
      complete_input_rows~,
      query_time=query_time.map(original => (original, request)),
    ) {
    Err(issue) => raise Installed(issue)
    Ok(value) => value
  }
  guard prefix.get(0) is Some(original_prefix) else {
    raise Installed(Unsupported)
  }
  let input_suffix = if input_calls == 2L {
    let suffix = match
      prepare_client_local_sequences_owned(
        Pure(prepared),
        contracts,
        contracts.original.values_body,
        contracts.original.fragment_body,
        contracts.original.ordered_body,
        selected_task=Some(task),
        infer_suffix=Some((task, step)),
        query_time=query_time.map(original => (original, request)),
        complete_input_rows=None,
      ) {
      Err(issue) => raise Installed(issue)
      Ok(value) => value
    }
    guard suffix.get(0) is Some(original_suffix) else {
      raise Installed(Unsupported)
    }
    Some(original_suffix)
  } else {
    None
  }
  (original_prefix, input_suffix)
}

///|
/// A checked Model module with no supported execution plan is a definite
/// refusal. Foreign originals and pending cleanup retain their own outcomes.
pub fn ClientRequestProgramPlanIssue::model_module_preparation_refusal(
  self : Self,
) -> (String, String)? {
  match self {
    Installed(Unsupported) => {
      let code = "ClientProgramUnsupported"
      Some((code, @publication_host.client_submit_problem_classification(code)))
    }
    Preparation(SerializationOutputLimit) =>
      Some(("ACTQL_E_EXECUTION_LIMIT", "implementation_limit"))
    _ => None
  }
}

///|
/// Construct the original configured module on this SAME Request, after its
/// variable Plan debit and actual module containers are backed. The returned
/// module is retained before any later Plan/Scope/current callback can fail.
pub fn[I] prepare_request_model_source_free_module(
  owner : ClientRequestPreparation[I],
  input : I,
  request : @publication_host.ClientRequestIdentity,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  compilation : @publication_host.ClientTaskCompilation,
  contracts : ClientInstalledSequenceContracts,
  retained_output : Bool,
  installed_providers : Int32,
  provider_factory : (@execution.ExecutionCapacity) -> Array[
    @local.ManagedProvider,
  ],
  terminal_content~ : ClientTerminalModelContentPorts?,
  query_time~ : @publication_host.ClientQueryTimePreparation? = None,
  component_factory~ : ((
    @execution.ExecutionCapacity,
    @execution.GeneratedSequence,
    @execution.GeneratedSequence?,
  ) -> @local.ManagedProvider)? = None,
  components_factory~ : ((
    Int32,
    @execution.ExecutionCapacity,
    @execution.GeneratedSequence,
    @execution.GeneratedSequence?,
  ) -> @local.ManagedProvider)? = None,
) -> ClientInstalledManagedSourceFreePreparation raise ClientRequestProgramPlanIssue {
  if (
      component_factory is Some(_) &&
      (compilation.infers.length() != 1 || components_factory is Some(_))
    ) ||
    (components_factory is Some(_) && compilation.infers.length() < 2) {
    raise Preparation(ForeignOriginal)
  }
  // The plural callback contributes one actual provider per compiler member.
  // Add that inventory HERE, once, beside its checked module construction;
  // the higher bridge supplies only its existing fixed family provider count.
  let installed_providers = if components_factory is Some(_) {
    guard request_model_provider_count(
        installed_providers,
        compilation.infers.length(),
      )
      is Some(total) else {
      raise Installed(InsufficientCapacity)
    }
    total
  } else {
    installed_providers
  }
  let content = prepare_request_model_terminal_content_demand(
    owner, input, compiled, compilation, terminal_content,
  )
  let installed_providers = count_request_model_content_provider(
    installed_providers,
    content is Some(_),
  )
  let result : Result[
    ClientInstalledManagedSourceFreePreparation,
    ClientRequestProgramPlanIssue,
  ] = preparation_module_call(
    () => {
      let prepared = begin_request_model_module(
        owner,
        input,
        request,
        compiled,
        definition,
        compilation,
        contracts,
        0,
        installed_providers,
        query_time,
        component_inputs=component_factory is Some(_) ||
          components_factory is Some(_),
      ) catch {
        issue => return Err(issue)
      }
      let mut input_prefix = None
      let mut input_suffix = None
      let mut component_inputs = None
      if component_factory is Some(_) {
        let (prefix, suffix) = construct_request_model_input(
          owner,
          input,
          prepared,
          request,
          compilation.infers[0],
          contracts,
          query_time,
          complete_input_rows=None,
        ) catch {
          issue => return Err(issue)
        }
        input_prefix = Some(prefix)
        input_suffix = suffix
      } else if components_factory is Some(_) {
        let inputs = []
        for graph in compilation.infers {
          let original = construct_request_model_input(
            owner,
            input,
            prepared,
            request,
            graph,
            contracts,
            query_time,
            complete_input_rows=None,
          ) catch {
            issue => return Err(issue)
          }
          inputs.push(original)
        }
        component_inputs = Some(inputs)
      }
      let provider = match content {
        None => None
        Some((component, ports, demand)) => {
          guard installed_model_terminal_content_provider(
              prepared, contracts, component, ports, demand,
            )
            is Some(provider) else {
            return Err(Installed(Unsupported))
          }
          Some(provider)
        }
      }
      let original = match
        prepare_installed_mock_model_source_free_with_contracts(
          prepared,
          compilation,
          contracts,
          contracts.original.values_body,
          contracts.original.fragment_body,
          contracts.original.ordered_body,
          retained_output~,
          terminal_content=provider,
          provider_factory=capacity => {
            let providers = provider_factory(capacity)
            if component_factory is Some(construct) &&
              input_prefix is Some(prefix) {
              providers.push(construct(capacity, prefix, input_suffix))
            } else if components_factory is Some(construct) &&
              component_inputs is Some(inputs) {
              for index, original in inputs {
                providers.push(
                  construct(index, capacity, original.0, original.1),
                )
              }
            }
            providers
          },
          query_time=query_time.map(value => (value, request)),
        ) {
        Err(issue) => return Err(Installed(issue))
        Ok(value) => value
      }
      // The existing parent owns this output even if an original callback has
      // invalidated the continuation. It has no physical child to acknowledge.
      owner.program_source_free = Some(original)
      guard owner.phase == Selecting &&
        owner.input is Some(same_input) &&
        physical_equal(same_input, input) &&
        owner.compiled_program is Some(same_prepared) &&
        physical_equal(same_prepared, prepared) else {
        return Err(Preparation(ForeignOriginal))
      }
      owner.program_domain_quote = None
      owner.phase = ModelPlanReserved
      Ok(original)
    },
    () => if owner.phase == Selecting { owner.phase = ProgramBodyFailed },
  )
  result.unwrap_or_error()
}

///|
/// Retain the actual Content child only when the checked DAG starts it.
pub(all) struct ClientTerminalModelContentPorts {
  physical : ClientLocalContentPhysicalPort
  retain : (ClientLocalContentStep, ClientSerializationOutputDemand) -> Bool
}

///|
fn[I] prepare_request_model_terminal_content_demand(
  owner : ClientRequestPreparation[I],
  input : I,
  compiled : @publication_host.ClientCompiledRun,
  compilation : @publication_host.ClientTaskCompilation,
  terminal_content : ClientTerminalModelContentPorts?,
) -> (
  @publication_host.ClientSerializationPlanGraph,
  ClientTerminalModelContentPorts,
  ClientSerializationOutputDemand,
)? raise ClientRequestProgramPlanIssue {
  match (terminal_model_content_component(compilation), terminal_content) {
    (None, None) => None
    (Some(component), Some(ports)) => {
      let demand = match
        prepare_request_serialization_output_limits(
          owner,
          input,
          compiled,
          component,
          component.max_rows,
          () => client_terminal_serialization_workspace_limits(component),
        ) {
        Ok(value) => value
        Err(Policy) => raise Installed(InsufficientCapacity)
        Err(issue) => raise Preparation(issue)
      }
      Some((component, ports, demand))
    }
    _ => raise Preparation(ForeignOriginal)
  }
}

///|
fn count_request_model_content_provider(
  installed_providers : Int32,
  content : Bool,
) -> Int32 raise ClientRequestProgramPlanIssue {
  guard request_model_provider_count(
      installed_providers,
      if content {
        1
      } else {
        0
      },
    )
    is Some(total) else {
    raise Installed(InsufficientCapacity)
  }
  total
}

///|
/// Build the same checked Content child for initial and recovered Model Work.
fn installed_model_terminal_content_provider(
  prepared : @publication_host.PreparedClientProgram,
  contracts : ClientInstalledSequenceContracts,
  component : @publication_host.ClientSerializationPlanGraph,
  ports : ClientTerminalModelContentPorts,
  demand : ClientSerializationOutputDemand,
) -> ClientInstalledModelContentProvider? {
  let installed = contracts.original
  guard physical_equal(prepared, component.owner) &&
    prepare_client_serialization_prefix_owned(
      Pure(prepared),
      component.task,
      component.step,
      contracts,
      installed.values_body,
      installed.fragment_body,
      installed.ordered_body,
    )
    is Some(prefix) else {
    return None
  }
  let (execution, measurement) = if @pipeline.serialization_sort(
      @lower.serialization_checked(component.barrier),
    )
    is Some(_) {
    let plan = client_local_capacity_plan(
      [prefix],
      demand.generation_rows,
      scalar_values=true,
      serialization_prefix=Some(component.barrier),
    )
    (plan.execution, plan.measurement)
  } else {
    let (_, execution, measurement) = client_local_execution_limits(
      max_rows=demand.generation_rows,
    )
    (execution, measurement)
  }
  client_content_local_provider_owned(
    component.barrier,
    prefix,
    component.task,
    execution,
    measurement,
    demand.limits,
    ports.physical,
    step => (ports.retain)(step, demand),
    None,
    true,
  ).map(provider => ClientInstalledModelContentProvider::{
    component,
    provider,
  })
}

///|
/// The actual Query originals, acquisitions and configured module are
/// constructed once inside the already held Request. No JS requirement or
/// provider is reconstructed later. Contract parses coexist with all captures
/// and their module, and their input-derived debit precedes the first parse.
pub fn[I] prepare_request_model_capture_module(
  owner : ClientRequestPreparation[I],
  input : I,
  request : @publication_host.ClientRequestIdentity,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  compilation : @publication_host.ClientTaskCompilation,
  declarations : Array[@row_source_host.RowDeclaration],
  query_contract_body : String,
  evidence_contract_body : String,
  transport_bytes : Array[Int64],
  transport_execution_bytes : Array[Int64],
  contracts : ClientInstalledSequenceContracts,
  retained_output : Bool,
  installed_providers : Int32,
  provider_factory : (@execution.ExecutionCapacity) -> Array[
    @local.ManagedProvider,
  ],
  query_time~ : @publication_host.ClientQueryTimePreparation? = None,
  providers~ : Array[@execution.ExecutionCapacity?]? = None,
  whole_sources~ : Array[ClientInstalledWholeSourceCapacity] = [],
  registered_source~ : ClientRegisteredQuerySource? = None,
  native_sources~ : ClientInstalledCapturePlanSources? = None,
  require_keyed_row~ : Bool = false,
  component_factory~ : ((
    @execution.ExecutionCapacity,
    @execution.GeneratedSequence,
    @execution.GeneratedSequence?,
  ) -> @local.ManagedProvider)? = None,
  components_factory~ : ((
    Int32,
    @execution.ExecutionCapacity,
    @execution.GeneratedSequence,
    @execution.GeneratedSequence?,
  ) -> @local.ManagedProvider)? = None,
  terminal_content~ : ClientTerminalModelContentPorts? = None,
) -> ClientInstalledManagedCapturePlan raise ClientRequestProgramPlanIssue {
  let registered = registered_source is Some(_)
  let native = native_sources is Some(_)
  let whole_sources = match native_sources {
    Some(sources) if whole_sources.is_empty() => sources.whole
    Some(_) => raise Installed(Unsupported)
    None => whole_sources
  }
  let whole = !whole_sources.is_empty()
  let count = if native_sources is Some(sources) {
    sources.whole.length() + sources.queries.length()
  } else if whole {
    whole_sources.length()
  } else if registered {
    1
  } else {
    declarations.length()
  }
  if ((whole || native) && registered) ||
    (
      (whole || registered || native) &&
      (!declarations.is_empty() || providers is Some(_))
    ) {
    raise Installed(Unsupported)
  }
  if (count != 1 && count != 2) ||
    transport_bytes.length() != count ||
    transport_execution_bytes.length() != count ||
    (
      providers is Some(originals) &&
      (originals.length() != count || originals.any(value => value is None))
    ) {
    raise Installed(Unsupported)
  }
  if (
      component_factory is Some(_) &&
      (compilation.infers.length() != 1 || components_factory is Some(_))
    ) ||
    (components_factory is Some(_) && compilation.infers.length() < 2) {
    raise Preparation(ForeignOriginal)
  }
  let installed_providers = if components_factory is Some(_) {
    guard request_model_provider_count(
        installed_providers,
        compilation.infers.length(),
      )
      is Some(total) else {
      raise Installed(InsufficientCapacity)
    }
    total
  } else {
    installed_providers
  }
  let content = prepare_request_model_terminal_content_demand(
    owner, input, compiled, compilation, terminal_content,
  )
  let installed_providers = count_request_model_content_provider(
    installed_providers,
    content is Some(_),
  )
  let result : Result[
    ClientInstalledManagedCapturePlan,
    ClientRequestProgramPlanIssue,
  ] = preparation_module_call(
    () => {
      let prepared = begin_request_model_module(
        owner,
        input,
        request,
        compiled,
        definition,
        compilation,
        contracts,
        count,
        installed_providers,
        query_time,
        provider_captures=if providers is Some(_) { count } else { 0 },
        component_inputs=component_factory is Some(_) ||
          components_factory is Some(_),
        whole_inputs=whole,
      ) catch {
        issue => return Err(issue)
      }
      if require_keyed_row &&
        !(@publication_host.select_client_single_keyed_acquisition(prepared)
        is Ok(Some(_))) {
        return Err(Installed(Unsupported))
      }
      let protocol_bytes = if whole || native {
        0L
      } else if registered {
        request_native_model_protocol_construction_bytes(
          owner, input, prepared, query_contract_body, evidence_contract_body,
        ) catch {
          issue => return Err(issue)
        }
      } else {
        match
          request_model_material_body_bytes(2, index => {
            if index == 0 {
              query_contract_body
            } else {
              evidence_contract_body
            }
          }) {
          None => return Err(Preparation(Policy))
          Some(value) => value
        }
      }
      let direct = match request_model_direct_occurrences_owned(owner, input) {
        Ok(value) => value
        Err(issue) => return Err(Installed(issue))
      }
      if @publication_host.client_direct_acquisition_occurrence_count(direct) !=
        count {
        return Err(Installed(ForeignOriginal))
      }
      let bytes = if whole || native {
        // Complete inputs construct no Query; their same Request keeps the
        // original Source capacities. Query paths retain measured demand.
        protocol_bytes
      } else {
        let mut query_bytes = 0L
        for index in 0..<count {
          guard @publication_host.client_direct_acquisition_occurrence_at(
              direct, index,
            )
            is Some((stage, source_input, task)) &&
            task == index &&
            request_local_original_query_construction_bytes(
              prepared, stage, source_input,
            )
            is Some(original_bytes) &&
            @execution.checked_preparation_add_product(
              query_bytes, original_bytes, 1L,
            )
            is Some(total) else {
            return Err(Preparation(Policy))
          }
          query_bytes = total
        }
        guard @execution.checked_preparation_add_product(
            protocol_bytes, query_bytes, 1L,
          )
          is Some(bytes) else {
          return Err(Preparation(Policy))
        }
        bytes
      }
      let model = compilation.infers[0]
      let input_calls = if components_factory is None &&
        (count == 1 || component_factory is Some(_)) &&
        model.serialization is None {
        if @publication_host.client_infer_occurrence_terminal(model.occurrence) {
          1L
        } else {
          2L
        }
      } else {
        0L
      }
      let sequence_count = input_calls +
        (if content is Some(_) { 1L } else { 0L })
      let bytes = if sequence_count == 0L {
        bytes
      } else {
        guard owner.program_data is Some(data) &&
          program_check_data_extent_cost(data) is Some(variable) &&
          @execution.checked_preparation_add_product(
            bytes, variable, sequence_count,
          )
          is Some(complete) else {
          return Err(Preparation(Policy))
        }
        complete
      }
      let execution = if content is Some((component, _, _)) &&
        @pipeline.serialization_sort(
          @lower.serialization_checked(component.barrier),
        )
        is Some(_) {
        guard client_local_value_node_proof_scratch_bytes() is Some(scratch) &&
          @execution.checked_preparation_add_product(bytes, scratch, 1L)
          is Some(total) else {
          return Err(Preparation(Policy))
        }
        total
      } else {
        bytes
      }
      reserve_request_domain_graph_construction(
        owner,
        input,
        prepared,
        execution,
        retained_bytes=bytes,
      ) catch {
        issue => return Err(issue)
      }
      // Lower the actual Model input once before its provider factory. This
      // pure output coexists with module/configuration and remains on that
      // same original. Pass the bound invocation, never sample another clock.
      let mut input_prefix = None
      let mut input_suffix = None
      let mut component_inputs = None
      let complete_input_rows = Some(task => {
        installed_whole_input_rows_for_task(
          @publication_host.prepared_client_graph(prepared),
          task,
          whole_sources,
        )
      })
      if components_factory is Some(_) {
        let inputs = []
        for graph in compilation.infers {
          let original = construct_request_model_input(
            owner,
            input,
            prepared,
            request,
            graph,
            contracts,
            query_time,
            complete_input_rows~,
          ) catch {
            issue => return Err(issue)
          }
          inputs.push(original)
        }
        component_inputs = Some(inputs)
      }
      if input_calls > 0L {
        let (task, _, step) = @publication_host.client_infer_occurrence_coordinates(
          model.occurrence,
        )
        let prefix = match
          prepare_client_local_sequences_owned(
            Pure(prepared),
            contracts,
            contracts.original.values_body,
            contracts.original.fragment_body,
            contracts.original.ordered_body,
            selected_task=Some(task),
            infer_prefix=Some((task, step - 1)),
            complete_input_rows~,
            query_time=query_time.map(original => (original, request)),
          ) {
          Err(issue) => return Err(Installed(issue))
          Ok(value) => value
        }
        guard prefix.get(0) is Some(original_prefix) else {
          return Err(Installed(Unsupported))
        }
        input_prefix = Some(original_prefix)
        if input_calls == 2L {
          let suffix = match
            prepare_client_local_sequences_owned(
              Pure(prepared),
              contracts,
              contracts.original.values_body,
              contracts.original.fragment_body,
              contracts.original.ordered_body,
              selected_task=Some(task),
              infer_suffix=Some((task, step)),
              query_time=query_time.map(original => (original, request)),
              complete_input_rows=None,
            ) {
            Err(issue) => return Err(Installed(issue))
            Ok(value) => value
          }
          guard suffix.get(0) is Some(original_suffix) else {
            return Err(Installed(Unsupported))
          }
          input_suffix = Some(original_suffix)
        }
      }
      if component_factory is Some(_) && input_prefix is None {
        return Err(Installed(Unsupported))
      }
      let terminal_content = match content {
        None => None
        Some((component, ports, demand)) => {
          guard installed_model_terminal_content_provider(
              prepared, contracts, component, ports, demand,
            )
            is Some(provider) else {
            return Err(Installed(Unsupported))
          }
          Some(provider)
        }
      }
      // The actual Query/material constructors and their protocol overlap
      // are backed before the first parse/Query call on this SAME Request.
      // Every acquisition borrows these SAME admitted protocol originals. Do
      // not parse/check the identical installation bodies for a second Source.
      let protocols = if registered || whole || native {
        None
      } else {
        match
          @row_source_host.admit_row_acquisition_contracts(
            query_contract_body, evidence_contract_body,
          ) {
          Err(issue) => return Err(ModelSource(issue))
          Ok(value) => Some(value)
        }
      }
      let captures = native_sources
        .map(sources => sources.queries)
        .unwrap_or([])
      // Native providers already issued these captures from the original checked
      // inventory. The shared Plan constructor below checks that same binding.
      for index in 0..<(if native { 0 } else { count }) {
        guard @publication_host.client_direct_acquisition_occurrence_at(
            direct, index,
          )
          is Some((stage, source_input, task)) else {
          return Err(Installed(ForeignOriginal))
        }
        if whole {
          let source = whole_sources[index]
          // The ordered occurrence owns the authored input and its receiving
          // task. The installed capture constructor binds the exact port and
          // checks it against the other supplied ports and data edges.
          guard @publication_host.client_source_acquisition_matches_program(
              prepared,
              stage,
              source_input,
              source.original,
            ) &&
            @sourceviews.source_acquisition_input(source.original)
            is @pipeline.Input(_) &&
            @strategy.graph_stage_operation_task(
              @publication_host.prepared_client_graph(prepared),
              stage,
              0,
            ) ==
            Some(task) else {
            return Err(Installed(ForeignOriginal))
          }
          continue
        }
        if task != index {
          return Err(Installed(ForeignOriginal))
        }
        let requirement = match
          (match query_time {
            Some(original) =>
              prepare_local_query_requirement_at_query_time(
                prepared,
                stage,
                source_input,
                original,
                request,
                contracts,
                contracts.original.values_body,
                contracts.original.fragment_body,
                contracts.original.ordered_body,
                registered_rows=registered_source.map(source => source.rows),
              )
            None =>
              prepare_local_query_requirement(
                prepared,
                stage,
                source_input,
                contracts,
                contracts.original.values_body,
                contracts.original.fragment_body,
                contracts.original.ordered_body,
                registered_rows=registered_source.map(source => source.rows),
              )
          }) {
          Err(issue) => return Err(ModelQuery(issue))
          Ok(value) => value
        }
        if registered_source is Some(source) {
          guard @planning.query_requirement_source(requirement).0 ==
            source.rows.source_ref else {
            return Err(Installed(ForeignOriginal))
          }
          guard installed_registered_query_capture_capacity(requirement, source)
            is Some(capacity) else {
            return Err(Installed(Unsupported))
          }
          captures.push(capacity)
          continue
        }
        let source = match
          @row_source_host.prepare_row_source(requirement, declarations[index]) {
          Err(issue) => return Err(ModelSource(@row_source_host.Source(issue)))
          Ok(value) => value
        }
        let acquisition = match
          @row_source_host.prepare_declared_row_acquisition_with_contracts(
            source,
            declarations[index].connector_registration,
            protocols.unwrap(),
            read_limits=None,
          ) {
          Err(issue) => return Err(ModelSource(issue))
          Ok(value) => value
        }
        let capacity = match
          (match providers {
            Some(originals) =>
              installed_provider_row_capture_capacity(
                acquisition,
                originals[index],
              )
            None => installed_row_capture_capacity(acquisition)
          }) {
          None => return Err(Installed(Unsupported))
          Some(value) => value
        }
        captures.push(capacity)
      }
      if registered {
        guard request_local_query_finished_writer_bytes() is Some(writers) &&
          @execution.checked_preparation_add_product(
            protocol_bytes,
            writers,
            count.to_int64(),
          )
          is Some(returned) else {
          return Err(Preparation(Policy))
        }
        reconcile_request_native_model_construction(
          owner, input, prepared, returned,
        ) catch {
          issue => return Err(issue)
        }
      }
      let source_capacities = match
        installed_source_plan_capacities(captures, whole_sources, Some(direct)) {
        Ok(value) => value
        Err(issue) => return Err(Installed(issue))
      }
      let original = match
        prepare_installed_mock_model_capture_plan(
          prepared,
          request,
          compilation,
          captures,
          transport_bytes,
          transport_execution_bytes,
          contracts,
          contracts.original.values_body,
          contracts.original.fragment_body,
          contracts.original.ordered_body,
          retained_output~,
          provider_factory=capacity => {
            let providers = provider_factory(capacity)
            if component_factory is Some(construct) &&
              input_prefix is Some(prefix) {
              providers.push(construct(capacity, prefix, input_suffix))
            } else if components_factory is Some(construct) &&
              component_inputs is Some(inputs) {
              for index, original in inputs {
                providers.push(
                  construct(index, capacity, original.0, original.1),
                )
              }
            }
            providers
          },
          query_time~,
          direct_occurrences=Some(direct),
          whole_sources~,
          terminal_content~,
          source_capacities~,
        ) {
        Err(issue) => return Err(Installed(issue))
        Ok(value) => value
      }
      original.model_input_prefix = input_prefix
      original.model_input_suffix = input_suffix
      owner.program_captured = Some(original)
      guard owner.phase == Selecting &&
        owner.input is Some(same_input) &&
        physical_equal(same_input, input) &&
        owner.compiled_program is Some(same_prepared) &&
        physical_equal(same_prepared, prepared) else {
        return Err(Preparation(ForeignOriginal))
      }
      owner.program_domain_quote = None
      owner.phase = ModelPlanReserved
      Ok(original)
    },
    () => if owner.phase == Selecting { owner.phase = ProgramBodyFailed },
  )
  result.unwrap_or_error()
}

///|
/// Pure reads of this exact Request module's retained input. They issue no
/// Scope, read, execution or reconstruction from an equal Graph/sequence.
pub fn prepared_request_model_input_prefix(
  original : ClientInstalledManagedCapturePlan,
) -> Result[@execution.GeneratedSequence, ClientInstalledManagedRunIssue] {
  guard original.compilation is Some(@publication_host.Tasks(compilation)) &&
    installed_mock_model_compilation_matches(original.prepared, compilation) &&
    compilation.infers[0].serialization is None &&
    original.model_input_prefix is Some(prefix) else {
    return Err(ForeignOriginal)
  }
  Ok(prefix)
}

///|
pub fn prepared_request_model_input_suffix(
  original : ClientInstalledManagedCapturePlan,
) -> Result[@execution.GeneratedSequence?, ClientInstalledManagedRunIssue] {
  match prepared_request_model_input_prefix(original) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  Ok(original.model_input_suffix)
}

///|
/// Select the checked Direct inventory once while this SAME Model Plan input
/// is retained. The module reuses the original; coordinates are only source
/// selection DATA, never a Source read, provider grant or a new owner.
pub fn[I] request_model_direct_occurrences(
  owner : ClientRequestPreparation[I],
  input : I,
) -> Result[
  @publication_host.ClientDirectAcquisitionOccurrences,
  ClientInstalledManagedRunIssue,
] {
  if owner.phase != ModelPlanReserved {
    return Err(ForeignOriginal)
  }
  request_model_direct_occurrences_owned(owner, input)
}

///|
fn[I] request_model_direct_occurrences_owned(
  owner : ClientRequestPreparation[I],
  input : I,
) -> Result[
  @publication_host.ClientDirectAcquisitionOccurrences,
  ClientInstalledManagedRunIssue,
] {
  guard (owner.phase == ModelPlanReserved || owner.phase == Selecting) &&
    owner.input is Some(original) &&
    physical_equal(original, input) &&
    owner.compiled_program is Some(prepared) &&
    owner.program_capacity is Some(_) else {
    return Err(ForeignOriginal)
  }
  if owner.program_model_direct is Some(original) {
    if !installed_direct_occurrences_match_owner(original, Pure(prepared)) {
      return Err(ForeignOriginal)
    }
    return Ok(original)
  }
  let selected = match installed_direct_occurrences_owned(Pure(prepared)) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  owner.program_model_direct = Some(selected)
  Ok(selected)
}

///|
fn request_model_provider_count(families : Int32, models : Int32) -> Int32? {
  guard families >= 0 &&
    models >= 0 &&
    @execution.checked_preparation_add_product(
      families.to_int64(),
      models.to_int64(),
      1L,
    )
    is Some(total) &&
    total <= 2147483647L else {
    return None
  }
  Some(total.to_int())
}
