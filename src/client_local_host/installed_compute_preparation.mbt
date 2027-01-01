///|
/// Completed immutable Compute constructor data, not another Plan/resource
/// owner. Pure/Effect callers retain the same sequence/configuration originals.
priv struct ClientInstalledComputePreparation {
  sequences : Array[@execution.GeneratedSequence]
  capacity_plan : ClientLocalCapacityPlan
  configuration : ClientPreparedLocalConfiguration
  limits : @resources.LedgerLimits
  // Preserve the already computed tail envelope before capture peaks are
  // folded into limits. Later phase composition must not reconstruct a Plan
  // or try to recover this value by subtracting from an unrelated maximum.
  tail_execution_bytes : Int64
}

///|
// Additional resident scalar of the same transient constructor record. The
// original Request backs it before that record is built, on both entrances.
let installed_compute_tail_inventory_bytes : Int64 = @execution.preparation_representation_cost({
    record_headers: 0L,
    reference_slots: 0L,
    scalar_words: 1L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  },
).unwrap()

///|
fn installed_whole_source_input_rows(
  sources : Array[ClientInstalledWholeSourceCapacity],
) -> Int32 {
  sources.fold(init=0, (rows, source) => {
    Int32::max(
      rows,
      @row_source_host.row_input_acquisition_max_rows(source.acquisition),
    )
  })
}

///|
fn installed_complete_input_rows_for_task(
  graph : @strategy.CheckedDAG,
  task : Int32,
  inputs : Iter[(@sourceviews.SourceAcquisition, Int32)],
  registered_rows : ClientQueryRowBound?,
) -> Int32? {
  let mut rows = None
  for (source, maximum) in inputs {
    let stage = @sourceviews.declaration(
        @sourceviews.mode_input(@sourceviews.source_acquisition_mode(source)),
      ).stage_index
    if @strategy.graph_stage_operation_task(graph, stage, 0) == Some(task) {
      let admitted = registered_rows.bind(bound => {
        @planning.source_acquisition_evidence_facts(source).bind(facts => {
          installed_registered_source_rows(bound, facts.source_ref)
        })
      })
      let ceiling = Int32::min(maximum, admitted.unwrap_or(maximum))
      rows = Some(Int32::max(rows.unwrap_or(0), ceiling))
    }
  }
  rows
}

///|
fn installed_whole_input_rows_for_task(
  graph : @strategy.CheckedDAG,
  task : Int32,
  sources : Array[ClientInstalledWholeSourceCapacity],
  registered_rows : ClientQueryRowBound?,
) -> Int32? {
  installed_complete_input_rows_for_task(
    graph,
    task,
    sources
    .iter()
    .map(source => {
      (
        source.original,
        @row_source_host.row_input_acquisition_max_rows(source.acquisition),
      )
    }),
    registered_rows,
  )
}

///|
// The initial quote may cover only a page. Fragments consuming captured
// relations need the admitted execution domain, including later pages.
priv struct InstalledComputeRows {
  quote : Int32
  intermediate : Int32?
  metered : Int32?
}

///|
fn installed_compute_row_limits(
  owner : ClientLocalSequenceOwner,
  graph : @strategy.CheckedDAG,
  captures : Array[ClientInstalledCaptureCapacity],
  whole : Iter[@row_source_host.RowInputLimits],
) -> InstalledComputeRows {
  let mut max_rows = client_local_owner_sequence_limits(owner).max_rows
  for capture in captures {
    if capture.acquisition is Some(original) {
      max_rows = Int32::max(
        max_rows,
        @row_source_host.row_acquisition_max_rows(original),
      )
    } else if !capture.original_input {
      max_rows = Int32::max(
        max_rows,
        @planning.query_requirement_guards(capture.requirement).max_rows,
      )
    }
  }
  let mut input = max_rows
  let mut meter = false
  for limits in whole {
    input = Int32::max(input, limits.max_rows)
    meter = true
    max_rows = Int32::max(
      max_rows,
      Int32::min(limits.page.max_rows, limits.max_rows),
    )
  }
  // Only an edge produced by Compute can carry more than a Source read.
  // Its rows are funded as they materialize, not from the initial quote.
  // Keep the original Source and publication domains independent.
  let mut intermediate = None
  if meter || !captures.is_empty() {
    for index in 0..<@strategy.graph_data_count(graph) {
      if @strategy.graph_data_at(graph, index) is Some(edge) &&
        !graph.is_capture_task(@strategy.data_edge_producer(edge)) {
        intermediate = client_local_materialized_row_ceiling(
          client_local_resource_policy(),
        ).filter(bound => bound > input)
        break
      }
    }
  }
  {
    quote: max_rows,
    intermediate,
    metered: if meter || intermediate is Some(_) {
      Some(input)
    } else {
      None
    },
  }
}

///|
fn installed_capture_rows(
  prepared : @publication_host.PreparedClientProgram,
  graph : @strategy.CheckedDAG,
  captures : Array[ClientInstalledCaptureCapacity],
  whole : Array[ClientInstalledWholeSourceCapacity],
) -> InstalledComputeRows {
  installed_compute_row_limits(
    Pure(prepared),
    graph,
    captures,
    whole
    .iter()
    .map(source => {
      @row_source_host.row_input_acquisition_limits(source.acquisition)
    }),
  )
}

///|
priv enum InstalledSourcePlanRead {
  PlanQuery(ClientInstalledCaptureCapacity)
  PlanWhole(ClientInstalledWholeSourceCapacity)
}

///|
// Both capacity and binding walks follow the same checked Direct inventory.
// Match only the two next retained reads. Each vector is already in original
// order, and two reads claiming one occurrence are a foreign inventory.
fn installed_source_plan_read_at(
  direct : @publication_host.ClientDirectAcquisitionOccurrences,
  occurrence : Int32,
  query : ClientInstalledCaptureCapacity?,
  whole : ClientInstalledWholeSourceCapacity?,
) -> InstalledSourcePlanRead? {
  guard @publication_host.client_direct_acquisition_occurrence_subject(
      direct, occurrence,
    )
    is Some(subject) &&
    @context.program_identity_stage_requests(subject.owner, subject.stage)
    is Some(requests) else {
    return None
  }
  let query_matches = query is Some(source) &&
    physical_equal(
      @planning.query_requirement_program(source.requirement),
      subject.owner,
    ) &&
    @query.query_sequence_requirement(
      @planning.query_material_owner(
        @planning.query_requirement_material(source.requirement),
      ),
    )
    is original &&
    physical_equal(@sourceviews.query_acquisition_owner(original), requests) &&
    @sourceviews.query_acquisition_source_index(original) == subject.input
  let whole_matches = whole is Some(source) &&
    physical_equal(
      @sourceviews.source_acquisition_owner(source.original),
      requests,
    ) &&
    @sourceviews.source_acquisition_source_index(source.original) ==
    subject.input
  if query_matches && !whole_matches && query is Some(source) {
    Some(PlanQuery(source))
  } else if whole_matches && !query_matches && whole is Some(source) {
    Some(PlanWhole(source))
  } else {
    None
  }
}

///|
fn installed_source_plan_capacities(
  captures : Array[ClientInstalledCaptureCapacity],
  whole : Array[ClientInstalledWholeSourceCapacity],
  direct : @publication_host.ClientDirectAcquisitionOccurrences?,
) -> Result[Array[(Int64, Int64)], ClientInstalledManagedRunIssue] {
  let count = captures.length() + whole.length()
  if direct is Some(original) &&
    @publication_host.client_direct_acquisition_occurrence_count(original) !=
    count {
    return Err(ForeignOriginal)
  }
  let capacities = []
  let mut query_index = 0
  for index in 0..<count {
    let read = match direct {
      Some(original) =>
        installed_source_plan_read_at(
          original,
          index,
          captures.get(query_index),
          whole.get(index - query_index),
        )
      None if whole.is_empty() =>
        captures.get(query_index).map(source => PlanQuery(source))
      None if captures.is_empty() =>
        whole.get(index).map(source => PlanWhole(source))
      None => None
    }
    match read {
      Some(PlanQuery(source)) => {
        capacities.push((source.retained_bytes, source.execution_bytes))
        query_index += 1
      }
      Some(PlanWhole(source)) =>
        capacities.push(
          (
            @execution.execution_capacity_retained_bytes(source.complete),
            @execution.execution_capacity_execution_bytes(source.complete),
          ),
        )
      None => return Err(ForeignOriginal)
    }
  }
  guard query_index == captures.length() else { return Err(ForeignOriginal) }
  Ok(capacities)
}

///|
/// Quote the checked Compute tail under its existing budget. Dropping
/// captured tasks does not erase any receiving ports in the remaining tail.
fn quote_installed_compute(
  owner : ClientLocalSequenceOwner,
  graph : @strategy.CheckedDAG,
  sequences : Array[@execution.GeneratedSequence],
  max_rows : Int32,
  first : Int32,
  metered_rows~ : Int32? = None,
  content~ : ClientInstalledEffectContentPreparation? = None,
  source_free_max_work~ : Int32? = None,
) -> Result[
  (ClientLocalCapacityPlan, ClientLocalSequenceCapacity),
  ClientInstalledManagedRunIssue,
] {
  let inputs = Array::make(sequences.length(), 0)
  for index in 0..<sequences.length() {
    guard @strategy.graph_task_input_count(graph, first + index) is Some(count) else {
      return Err(Unsupported)
    }
    inputs[index] = count
  }
  let source_free = first == 0 &&
    @strategy.graph_source_free_inputs_complete(graph)
  let capacity_plan = client_local_capacity_plan(
    sequences,
    max_rows,
    scalar_values=true,
    graph=Some(graph),
    graph_offset=first,
    metered_rows~,
    content~,
    source_free_max_work~,
    meter_unbounded_inner_join=source_free &&
      owner is Pure(prepared) &&
      @publication_host.prepared_client_meters_inner_join(prepared),
  )
  if source_free && capacity_plan.metadata_quote is MetadataUnavailable {
    return Err(MetadataCapacityUnavailable)
  }
  guard client_local_sequence_capacity_original(
      sequences,
      @strategy.graph_task_count(graph),
      capacity_plan=Some(capacity_plan),
      retained_inputs=Some(inputs),
      max_rows~,
    )
    is Some(capacity) else {
    return Err(Unsupported)
  }
  Ok((capacity_plan, capacity))
}

///|
fn prepare_installed_compute_preparation(
  owner : ClientLocalSequenceOwner,
  source_free : ClientInstalledManagedSourceFreePreparation?,
  sequences : Array[@execution.GeneratedSequence],
  rows : InstalledComputeRows,
  source_capacities : Array[(Int64, Int64)],
  transport_bytes : Array[Int64],
  transport_execution_bytes : Array[Int64],
  retained_output : Bool,
  provider_factory : (@execution.ExecutionCapacity) -> Array[
    @local.ManagedProvider,
  ],
  physical_graph~ : @strategy.CheckedDAG? = None,
  whole_inputs~ : Bool,
  compute_engine~ : @connector.CapabilityDescription? = None,
  work_policy~ : @local_driver.LocalWorkPolicy = Unspecified,
) -> Result[ClientInstalledComputePreparation, ClientInstalledManagedRunIssue] {
  let graph = physical_graph.unwrap_or(installed_managed_owner_graph(owner))
  let (compute_sequences, capacity_plan, local_capacity) = match source_free {
    Some(original) =>
      (
        original.sequences,
        original.capacity_plan,
        {
          limits: original.limits,
          provider_retained: original.provider_retained_bytes,
          provider_execution: original.provider_execution_bytes,
          simultaneous: None,
        },
      )
    None => {
      let first = @strategy.graph_captured_prefix(graph)
      let tail = []
      for task in first..<sequences.length() {
        tail.push(sequences[task])
      }
      let (configuration, capacity) = match
        quote_installed_compute(
          owner,
          graph,
          tail,
          rows.quote,
          first,
          metered_rows=rows.metered,
        ) {
        Ok(quote) => quote
        Err(issue) => return Err(issue)
      }
      (tail, configuration, capacity)
    }
  }
  let compute_capabilities = match compute_engine {
    Some(engine) => [engine]
    None => []
  }
  let configuration = match
    prepare_client_local_configuration(
      graph,
      capacity_plan,
      local_capacity.provider_retained,
      local_capacity.provider_execution,
      retained_output,
      provider_factory,
      compute_capabilities~,
      intermediate_rows=rows.intermediate,
      work_policy~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let actual_local_capacity = match
    client_prepared_local_configuration_capacity(
      configuration,
      local_capacity.limits,
    ) {
    Some(value) => value
    None => return Err(Unsupported)
  }
  let compute_limits = match source_free {
    Some(_) => {
      if !source_capacities.is_empty() ||
        !transport_bytes.is_empty() ||
        !transport_execution_bytes.is_empty() {
        return Err(Unsupported)
      }
      actual_local_capacity.limits
    }
    None => {
      guard multi_captured_capacity_limits_selected(
          graph,
          source_capacities,
          transport_bytes,
          transport_execution_bytes,
          sequences,
          local_capacity=Some(actual_local_capacity),
          source_inputs=whole_inputs,
        )
        is Some(limits) else {
        return Err(Unsupported)
      }
      limits
    }
  }

  Ok({
    sequences: compute_sequences,
    capacity_plan,
    configuration,
    limits: compute_limits,
    tail_execution_bytes: actual_local_capacity.limits.execution_bytes,
  })
}

///|
fn prepare_installed_zero_acquisition_plan(
  owner : ClientLocalSequenceOwner,
  installed_contracts : ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  models : ClientInstalledModelShape,
  content : ClientInstalledContentShape,
  source_free_max_work~ : Int32? = None,
  query_time~ : (
    @publication_host.ClientQueryTimePreparation,
    @publication_host.ClientRequestIdentity,
  )? = None,
  compilation_limits~ : @publication_host.ClientPureCompilationLimits? = None,
) -> Result[
  ClientInstalledManagedSourceFreePreparation,
  ClientInstalledManagedRunIssue,
] {
  guard client_local_source_free_max_work(source_free_max_work) is Some(_) else {
    return Err(Unsupported)
  }

  let graph = installed_managed_owner_graph(owner)
  if !installed_managed_owner_shape_supported(owner, models, content) ||
    @strategy.graph_captured_prefix(graph) != 0 ||
    !@strategy.graph_source_free_inputs_complete(graph) {
    return Err(Unsupported)
  }
  let task_count = @strategy.graph_task_count(graph)
  if task_count < 1 {
    return Err(Unsupported)
  }
  let sequences = match
    prepare_client_local_sequences_owned(
      owner,
      installed_contracts,
      values_body,
      fragment_body,
      ordered_body,
      query_time~,
      source_free_max_work~,
      compilation_limits~,
      complete_input_rows=None,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if sequences.length() != task_count {
    return Err(Unsupported)
  }
  let (capacity_plan, capacity) = match
    quote_installed_compute(
      owner,
      graph,
      sequences,
      client_local_owner_sequence_limits(owner).max_rows,
      0,
      content=match content {
        BoundEffectContent(effect) => Some(effect)
        _ => None
      },
      source_free_max_work~,
    ) {
    Ok(quote) => quote
    Err(issue) => return Err(issue)
  }
  Ok({
    owner,
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    sequences,
    capacity_plan,
    configuration: None,
    compilation: None,
    _observed_query_time: query_time,
    limits: capacity.limits,
    provider_retained_bytes: capacity.provider_retained,
    provider_execution_bytes: capacity.provider_execution,
  })
}

///|
// Both fixed purposes configure their same original sequences once. This
// neither selects a purpose nor constructs a second Plan/Resource owner.
fn attach_installed_compute_configuration(
  prepared : @publication_host.PreparedClientProgram,
  original : ClientInstalledManagedSourceFreePreparation,
  retained_output : Bool,
  provider_factory : (@execution.ExecutionCapacity) -> Array[
    @local.ManagedProvider,
  ],
  work_policy~ : @local_driver.LocalWorkPolicy = Unspecified,
) -> Result[
  ClientInstalledManagedSourceFreePreparation,
  ClientInstalledManagedRunIssue,
] {
  let compute = prepare_installed_compute_preparation(
    Pure(prepared),
    Some(original),
    original.sequences,
    installed_capture_rows(
      prepared,
      @publication_host.prepared_client_graph(prepared),
      [],
      [],
    ),
    [],
    [],
    [],
    retained_output,
    provider_factory,
    whole_inputs=false,
    work_policy~,
  )
  // Keep the configured module on the admitted sequence original.
  compute.map(selected => {
    ..original,
    configuration: Some(selected.configuration),
    limits: selected.limits,
  })
}
