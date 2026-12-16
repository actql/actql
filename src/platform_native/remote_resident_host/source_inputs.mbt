///|
/// The original checked acquisition tasks paired with installed Source
/// configurations. The original Program and configuration own the bindings.
/// Preparation does not acquire the Source or grant access to it.
struct ResidentPreparedSourceInputs {
  prepared : @host.PreparedClientProgram
  configuration : ResidentSourceComputeConfiguration
  inputs : Array[ResidentBoundSourceInput]
}

///|
priv struct ResidentBoundSourceInput {
  task : Int32
  requirement : @planning.QueryRequirement
  source : ResidentSourceConfiguration
}

///|
priv struct ResidentPhysicalSourceInput {
  original : ResidentBoundSourceInput
  setup : @duckdb_host.NativeHostConfiguration
  binding : @duckdb_native.NativeReadOnlySourceBinding
  capacity : @duckdb_host.NativeCapacity
}

///|
priv struct ResidentOpenedSourceInput {
  evidence : ResidentAcquiredSourceCapture
  holding : @resources.Holding
  close : () -> Bool
}

///|
pub fn prepare_resident_source_inputs(
  prepared : @host.PreparedClientProgram,
  configuration : ResidentSourceComputeConfiguration,
  sources : Array[ResidentSourceConfiguration],
  requirements? : Array[@planning.QueryRequirement],
) -> Result[ResidentPreparedSourceInputs, ResidentSourceComputeIssue] {
  let graph = @host.prepared_client_graph(prepared)
  let count = @strategy.graph_captured_prefix(graph)
  guard count > 0 &&
    !@strategy.graph_program_has_effects(graph) &&
    @host.select_client_direct_acquisition_occurrences(prepared, 1000000)
    is Ok(occurrences) &&
    @host.client_direct_acquisition_occurrence_count(occurrences) == count else {
    return Err(UnsupportedGraph)
  }
  if requirements is Some(supplied) && supplied.length() != count {
    return Err(Source(ForeignInput))
  }
  let installed : Map[(String, String), ResidentSourceConfiguration] = Map([])
  for source in sources {
    let identity = (source.source_ref, source.source_contract_cid)
    if installed.contains(identity) {
      return Err(Source(ForeignInput))
    }
    installed[identity] = source
  }
  let inputs = []
  for index in 0..<count {
    guard @host.client_direct_acquisition_occurrence_at(occurrences, index)
      is Some((stage, source_index, task)) &&
      task == index else {
      return Err(UnsupportedGraph)
    }
    let supplied = requirements.map(items => items[index])
    let identity = match supplied {
      Some(requirement) => {
        if !@host.client_query_requirement_matches_program(
            prepared, stage, source_index, requirement,
          ) {
          return Err(Source(ForeignInput))
        }
        @planning.query_requirement_source(requirement)
      }
      None => {
        guard @host.prepared_client_source_evidence_facts(
            prepared, stage, source_index,
          )
          is Some(facts) else {
          return Err(UnsupportedGraph)
        }
        let identity = @planning.query_source_evidence_fact_values(facts)
        (identity[0], identity[1])
      }
    }
    guard installed.get(identity) is Some(source) else {
      return Err(Source(ForeignInput))
    }
    // The installed Run owns one Ledger. Joining configurations cannot
    // silently replace the budget of another Source with the default one.
    if source.ledger != configuration.source.ledger {
      return Err(Source(ForeignInput))
    }
    let requirement = match supplied {
      Some(value) => value
      None =>
        match
          @local.prepare_local_query_requirement(
            prepared,
            stage,
            source_index,
            configuration.installed_contracts,
            configuration.values_body,
            Some(source.fragment_contract_body),
            None,
            duckdb_source_ref=Some(source.source_ref),
            funded_duckdb=true,
          ) {
          Ok(value) => value
          Err(issue) => return Err(Source(Query(issue)))
        }
    }
    match
      require_resident_source_identity(
        requirement,
        source.source_ref,
        source.source_contract_cid,
      ) {
      Ok(_) => inputs.push({ task, requirement, source, })
      Err(issue) => return Err(Source(issue))
    }
  }
  Ok({ prepared, configuration, inputs, })
}

///|
fn prepare_resident_physical_source_input(
  input : ResidentBoundSourceInput,
  limits : @duckdb_host.NativeHostLimits?,
) -> Result[ResidentPhysicalSourceInput, ResidentSourceComputeIssue] {
  let source = input.source
  let setup = match
    @local.prepare_client_duckdb_acquisition(
      input.requirement,
      source.database_schema,
      source.table,
      source.query_contract_body,
      source.evidence_contract_body,
      limits?,
      funded_receipt=limits is None,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Source(Acquisition(issue)))
  }
  let binding = match
    @duckdb_native.prepare_native_read_only_source_binding(
      setup,
      source.database_path,
      source.memory_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Source(Binding(issue)))
  }
  guard @duckdb_host.configured_native_capacity(setup) is Some(capacity) else {
    return Err(UnsupportedGraph)
  }
  if source.memory_bytes > 9223372036854775807L - capacity.execution_bytes {
    return Err(Capacity(InvalidCharge))
  }
  Ok({ original: input, setup, binding, capacity, })
}

///|
fn open_resident_physical_source_input(
  input : ResidentPhysicalSourceInput,
  ledger : @resources.Ledger,
  occurrence : String,
  may_open : () -> Bool,
) -> Result[ResidentOpenedSourceInput, (ResidentSourceComputeIssue, () -> Bool)] {
  let source = input.original.source
  let capacity = input.capacity
  let reservation = match
    @resources.reserve_attempt(
      ledger,
      0L,
      capacity.retained_bytes,
      capacity.execution_bytes + source.memory_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err((Capacity(issue), () => true))
  }
  let settle = () => {
    !@resources.reservation_open(reservation) ||
    @resources.settle_reservation(ledger, reservation) is Ok(_)
  }
  if !may_open() {
    return Err((ObservationUnrecorded(AcquisitionEntered), settle))
  }
  // Retain the attempt charge once Source I/O may have started.
  match @resources.consume_reserved_attempt(ledger, reservation) {
    Ok(_) => ()
    Err(issue) => return Err((Capacity(issue), settle))
  }
  let acquisition = match
    @duckdb_native.open_native_read_only_source_acquisition(
      input.binding,
      input.setup,
      source.library,
      occurrence,
    ) {
    Ok(value) => value
    Err(issue) => return Err((Acquisition(issue), settle))
  }
  let closed = Ref(false)
  let close = () => {
    if !closed.val {
      @duckdb_native.close_native_acquisition_runtime(acquisition)
      closed.val = true
    }
    settle()
  }
  let receipt_reservation = if @duckdb_host.configured_native_host_funded_receipt(
      input.setup,
    ) {
    Some((ledger, reservation))
  } else {
    None
  }
  match
    @duckdb_native.execute_native_acquisition_runtime(
      acquisition,
      receipt_reservation?,
    ) {
    Ok(_) => ()
    Err({ primary: ReceiptCapacity(issue), .. }) =>
      return Err((Capacity(issue), close))
    Err(issue) => return Err((Execution(issue), close))
  }
  guard @duckdb_native.native_acquisition_runtime_source_capture(acquisition)
    is Ok(capture) &&
    @duckdb_host.native_host_source_capture_source(capture) is Ok(captured) else {
    return Err((Capture, close))
  }
  let retained_bytes = match
    @resources.reservation_capacity_amounts(ledger, reservation) {
    Ok((retained_bytes, _)) => retained_bytes
    Err(issue) => return Err((Capacity(issue), close))
  }
  let holding = match
    @resources.retain_allocation(ledger, reservation, retained_bytes) {
    Ok(value) => value
    Err(issue) => return Err((Capacity(issue), close))
  }
  Ok({
    evidence: {
      task: input.original.task,
      requirement: input.original.requirement,
      capture,
      source: captured,
    },
    holding,
    close,
  })
}
