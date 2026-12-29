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
  runtime_admission : Bool,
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
    if runtime_admission {
      meter = true
      max_rows = Int32::max(
        max_rows,
        Int32::min(limits.page.max_rows, limits.max_rows),
      )
    } else {
      max_rows = input
    }
  }
  // Only an edge produced by Compute can carry more than a Source read.
  // Its rows are funded as they materialize, not from the initial quote.
  // Keep the original Source and publication domains independent.
  let mut intermediate = None
  if runtime_admission && (meter || !captures.is_empty()) {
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
  runtime_admission : Bool,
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
    runtime_admission,
  )
}

///|
fn prepare_installed_compute_preparation(
  owner : ClientLocalSequenceOwner,
  source_free : ClientInstalledManagedSourceFreePreparation?,
  sequences : Array[@execution.GeneratedSequence],
  rows : InstalledComputeRows,
  captures : Array[ClientInstalledCaptureCapacity],
  transport_bytes : Array[Int64],
  transport_execution_bytes : Array[Int64],
  retained_output : Bool,
  provider_factory : (@execution.ExecutionCapacity) -> Array[
    @local.ManagedProvider,
  ],
  runtime_admission~ : Bool = false,
  direct~ : @publication_host.ClientDirectAcquisitionOccurrences? = None,
  physical_graph~ : @strategy.CheckedDAG? = None,
  whole_capacities~ : Array[ClientInstalledWholeSourceCapacity] = [],
  compute_engine~ : @connector.CapabilityDescription? = None,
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
      let max_rows = rows.quote
      let configuration = client_local_capacity_plan(
        tail,
        max_rows,
        // Retain the same checked leaf proof for Compute and publication.
        // Source or Effect purpose does not erase immutable input schemas.
        // Nested/unproved fields still retain the existing general envelope.
        scalar_values=true,
        graph=Some(graph),
        graph_offset=first,
        // The original Run funds measured growth for every captured input.
        // Only the Whole page quote needs its full row bound restored here.
        runtime_admission~,
        metered_rows=rows.metered,
      )
      let inputs = Array::make(tail.length(), 0)
      for task in first..<sequences.length() {
        guard @strategy.graph_task_input_count(graph, task) is Some(count) else {
          return Err(Unsupported)
        }
        inputs[task - first] = count
      }
      guard client_local_sequence_capacity_original(
          tail,
          @strategy.graph_task_count(graph),
          capacity_plan=Some(configuration),
          retained_inputs=Some(inputs),
          max_rows~,
          // Preparation-owned Runs reserve each actual provider/import/output
          // on their original finite Ledger. A whole-Run maximum is only an
          // estimate; legacy quote callers keep their strict inventory.
          runtime_admission~,
        )
        is Some(capacity) else {
        return Err(Unsupported)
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
      ExecutionRows,
      local_capacity.provider_retained,
      local_capacity.provider_execution,
      retained_output,
      provider_factory,
      compute_capabilities~,
      intermediate_rows=rows.intermediate,
    ) {
    Some(value) => value
    None => return Err(Unsupported)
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
      if !captures.is_empty() ||
        !transport_bytes.is_empty() ||
        !transport_execution_bytes.is_empty() {
        return Err(Unsupported)
      }
      actual_local_capacity.limits
    }
    None => {
      if @strategy.graph_captured_prefix(graph) == 0 &&
        whole_capacities.is_empty() {
        return Err(Unsupported)
      }
      let capacities = []
      let mut query_index = 0
      for index in 0..<transport_bytes.length() {
        let query = if whole_capacities.is_empty() {
          true
        } else if captures.is_empty() {
          false
        } else {
          guard direct is Some(original) &&
            @publication_host.client_direct_acquisition_occurrence_at(
              original, index,
            )
            is Some((_, _, task)) else {
            return Err(ForeignOriginal)
          }
          graph.is_capture_task(task)
        }
        if query {
          guard captures.get(query_index) is Some(value) else {
            return Err(ForeignOriginal)
          }
          capacities.push((value.retained_bytes, value.execution_bytes))
          query_index += 1
        } else {
          guard whole_capacities.get(index - query_index) is Some(value) else {
            return Err(ForeignOriginal)
          }
          capacities.push(
            (
              @execution.execution_capacity_retained_bytes(value.complete),
              @execution.execution_capacity_execution_bytes(value.complete),
            ),
          )
        }
      }
      if query_index != captures.length() ||
        capacities.length() - query_index != whole_capacities.length() {
        return Err(ForeignOriginal)
      }
      guard multi_captured_capacity_limits_selected(
          graph,
          capacities,
          transport_bytes,
          transport_execution_bytes,
          sequences,
          local_capacity=Some(actual_local_capacity),
          source_inputs=!whole_capacities.is_empty(),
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
