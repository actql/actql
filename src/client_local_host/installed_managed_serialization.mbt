///|
// The same resident Content slot formerly held Option[KeyedPreparation].
// These are the two existing concrete Content purposes, not a generic mode or
// another cleanup owner. Each live case retains one original preparation.
priv enum ClientInstalledContentPreparation {
  NoContent
  KeyedContent(
    ClientInstalledManagedKeyedPreparation,
    @publication_host.ClientRunCompilation?,
  )
  SerializationContent(ClientInstalledManagedSerializationPreparation)
}

///|
/// The actual Content prefix and its original compilation. The
/// caller backs constructor/output coexistence before entry. Keeping these
/// originals eliminates the former capacity/start provider reconstruction;
/// neither the record nor its requirements projection is physical admission.
struct ClientInstalledManagedSerializationPreparation {
  prepared : @publication_host.PreparedClientProgram
  request : @publication_host.ClientRequestIdentity
  // The compiled original already retains its Task compiler and component.
  _observed_compiled : @publication_host.ClientCompiledRun
  _observed_definition : @publication.PublicationContract
  terminal_output : ClientSerializationOutputDemand?
  whole_plan : ClientInstalledManagedCapturePlan?
  upstream : Array[ClientSerializationUpstream]
  sequence : @execution.GeneratedSequence
  provider : @local.ManagedProvider
  capacity : @execution.ExecutionCapacity
  execution : @execution.SequenceExecutionLimits
  measurement : @execution.FixedInputGuardMeasureLimits
  limits : @resources.LedgerLimits
}

///|
fn prepare_installed_managed_serialization(
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  component : @publication_host.ClientSerializationPlanGraph,
  compilation : @publication_host.ClientTaskCompilation,
  contracts : ClientInstalledSequenceContracts,
  execution : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
  workspace : @execution.ExecutionCapacity?,
  terminal_output : ClientSerializationOutputDemand?,
  whole_plan~ : ClientInstalledManagedCapturePlan? = None,
  model~ : @publication_host.ClientInferPlanGraph? = None,
  query_time~ : @publication_host.ClientQueryTimePreparation? = None,
) -> Result[
  ClientInstalledManagedSerializationPreparation,
  ClientInstalledManagedRunIssue,
] {
  let whole_inputs = match whole_plan {
    None => 0
    Some(plan) => {
      guard model is None &&
        physical_equal(plan.prepared, prepared) &&
        physical_equal(plan.request, request) &&
        plan.serialization is Some(selected) &&
        physical_equal(selected, component) &&
        !plan.whole_sources.is_empty() &&
        plan.captures.is_empty() &&
        @publication_host.client_serialization_plan_direct_occurrences(
          component, prepared,
        )
        is Some(occurrences) &&
        @publication_host.client_direct_acquisition_occurrence_count(
          occurrences,
        ) ==
        plan.whole_sources.length() else {
        return Err(ForeignOriginal)
      }
      plan.whole_sources.length()
    }
  }
  guard physical_equal(component.owner, prepared) &&
    @publication_host.client_task_compilation_serialization(compilation)
    is Some(original_component) &&
    physical_equal(original_component, component) &&
    @publication_host.client_compiled_run_matches_tasks(
      compiled, prepared, compilation,
    ) &&
    (
      whole_inputs > 0 ||
      !@publication_host.prepared_client_has_checked_sources(prepared) ||
      (
        model is Some(_) &&
        @publication_host.prepared_client_captured_prefix_count(prepared) == 1
      )
    ) &&
    @publication_host.prepared_client_composed_infer_occurrences(prepared)
    is Some(infers) &&
    (match model {
      None => infers.is_empty()
      Some(graph) =>
        infers.length() == 1 &&
        physical_equal(graph.owner, prepared) &&
        compilation.infers.length() == 1 &&
        physical_equal(compilation.infers[0], graph) &&
        graph.serialization is Some(original) &&
        physical_equal(original, component)
    }) &&
    @publication_host.prepared_client_serialization_occurrences(prepared) ==
    [(component.task, component.step)] else {
    return Err(ForeignOriginal)
  }
  match
    @publication_host.validate_client_run_binding(
      request, prepared, compiled, definition,
    ) {
    Err(_) => return Err(ForeignOriginal)
    Ok(_) => ()
  }
  if query_time is Some(original) {
    match
      @publication_host.client_query_time_preparation_context_for_run(
        original, prepared, compiled, definition, request,
      ) {
      Err(_) => return Err(ForeignOriginal)
      Ok(_) => ()
    }
  }
  let installed = contracts.original
  let graph = @publication_host.prepared_client_graph(prepared)
  guard @publication_host.client_serialization_original_input(
      graph,
      component.task,
      component.barrier,
    )
    is Some((_, predecessor)) else {
    return Err(ForeignOriginal)
  }
  let original_time = query_time.map(original => (original, request))
  let sequence = if whole_inputs == 0 && predecessor is Some((_, source)) {
    prepare_bound_client_serialization_prefix(
      Pure(prepared),
      component.task,
      component.barrier,
      contracts,
      installed.values_body,
      installed.fragment_body,
      installed.ordered_body,
      CheckedRelationPredecessor(source),
      original_time,
    )
  } else {
    prepare_serialization_prefix_sequence(
      prepared,
      component.task,
      component.step,
      contracts,
      installed.values_body,
      installed.fragment_body,
      installed.ordered_body,
      @publication_host.prepared_client_captured_prefix_count(prepared) > 0,
      whole_inputs > 0,
      original_time,
    )
  }
  guard sequence is Some(sequence) else { return Err(Unsupported) }

  let (execution, measurement) = match terminal_output {
    Some(_) => {
      // The physical Source ceiling is an acquisition guard, not an upfront
      // claim on the Compute workspace. Settled inputs can grow this quote.
      let rows = @publication_host.prepared_client_values_max_rows(prepared)
      let plan = client_local_capacity_plan(
        [sequence],
        rows,
        scalar_values=true,
        metered_rows=whole_plan.map(_ => rows),
        serialization_prefix=Some(component.barrier),
        meter_unbounded_inner_join=@publication_host.prepared_client_meters_inner_join(
          prepared,
        ),
      )
      (plan.execution, plan.measurement)
    }
    None => (execution, measurement)
  }
  guard execution.max_work > 0 &&
    execution.rows.max_rows >= 0 &&
    measurement.max_bytes >= 0 &&
    @local.local_bounded_relation_provider(execution, measurement, sequence)
    is Some(provider) &&
    @local.managed_provider_capacity(provider, sequence)
    is Some(prefix_capacity) else {
    return Err(Unsupported)
  }
  let upstream = []
  if whole_inputs > 0 {
    guard whole_plan is Some(plan) && plan.direct_occurrences is Some(direct) else {
      return Err(ForeignOriginal)
    }
    guard @publication_host.client_direct_acquisition_occurrence_count(direct) ==
      whole_inputs else {
      return Err(ForeignOriginal)
    }
    guard @publication_host.client_serialization_plan_upstream_inputs(
        component, prepared,
      )
      is Some(inputs) else {
      return Err(ForeignOriginal)
    }
    for upstream_input in inputs {
      let (task, binding) = upstream_input
      let (input, target, _) = binding
      guard prepare_terminal_serialization_upstream(
          prepared,
          component.task,
          task,
          (input, target),
          contracts,
        )
        is Some(producer) else {
        return Err(Unsupported)
      }
      upstream.push(producer)
    }
    let terminal_owner = @execution.generated_sequence_owner(sequence)
    for index in 0..<whole_inputs {
      guard @publication_host.client_direct_acquisition_occurrence_at(
          direct, index,
        )
        is Some((_, _, source_task)) &&
        @strategy.graph_task_owner(plan.graph, source_task)
        is Some(source_owner) else {
        return Err(ForeignOriginal)
      }
      guard physical_equal(source_owner, terminal_owner) ||
        upstream.any(producer => producer.task == source_task) else {
        return Err(Unsupported)
      }
    }
  }
  let capacity = match workspace {
    None => prefix_capacity
    Some(workspace) =>
      match @execution.add_execution_capacity(prefix_capacity, workspace) {
        None => return Err(InsufficientCapacity)
        Some(capacity) => capacity
      }
  }
  let capacity = if whole_inputs == 0 {
    capacity
  } else {
    let preparation = @lower.bound_preparation(
      @execution.generated_sequence_owner(sequence),
    )
    let mut proof_steps = @lower.node_count(preparation)
    for source in upstream {
      let owner = @execution.generated_sequence_owner(source.sequence)
      proof_steps = Int32::max(
        proof_steps,
        @lower.node_count(@lower.bound_preparation(owner)),
      )
    }
    guard @row_source_host.row_captured_inputs_construction_inventory(
        whole_inputs,
      )
      is Some(inventory) &&
      @execution.preparation_representation_cost(inventory) is Some(borrowed) &&
      @execution.preparation_representation_cost({
        record_headers: 7L +
        3L * whole_inputs.to_int64() +
        upstream.length().to_int64(),
        reference_slots: 14L * whole_inputs.to_int64() +
        upstream.length().to_int64() +
        proof_steps.to_int64() +
        2L * @lower.preparation_input_count(preparation).to_int64(),
        scalar_words: 4L * whole_inputs.to_int64() +
        @execution.generated_sequence_step_count(sequence).to_int64(),
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      })
      is Some(bindings) &&
      @execution.checked_preparation_add_product(borrowed, bindings, 1L)
      is Some(bytes) &&
      @execution.execution_capacity(bytes, bytes) is Some(extra) &&
      @execution.add_execution_capacity(capacity, extra) is Some(combined) else {
      return Err(InsufficientCapacity)
    }
    combined
  }
  // Preserve the existing prefix's one attempt and its actual selected byte
  // envelope. This is not the total Host/Store/Request quote. Logical Content
  // work keeps its original execution owner; consumed parent work is not reset.
  let limits : @resources.LedgerLimits = {
    planning_work: 0,
    attempts: 1,
    holdings: 0,
    transfer_bytes: 0L,
    retained_bytes: @execution.execution_capacity_retained_bytes(capacity),
    execution_bytes: @execution.execution_capacity_execution_bytes(capacity),
  }
  Ok({
    prepared,
    request,
    _observed_compiled: compiled,
    _observed_definition: definition,
    terminal_output,
    whole_plan,
    upstream,
    sequence,
    provider,
    capacity,
    execution,
    measurement,
    limits,
  })
}

///|
fn terminal_serialization_prefix_row_bound(
  sequence : @execution.GeneratedSequence,
  input_rows : (Int32) -> Int32?,
  input_peak : Int32,
  output~ : @pipeline.Target? = None,
) -> (Int32, Bool, Int32?) {
  let prepared = @lower.bound_preparation(
    @execution.generated_sequence_owner(sequence),
  )
  let count = @lower.node_count(prepared)
  let mut work = client_local_schema_proof_work() - count
  guard work >= 0 else { return (input_peak, false, None) }
  let steps : Array[Int32?] = Array::make(count, None)
  let rows_at = target => {
    match target {
      @pipeline.Input(port) => input_rows(port)
      @pipeline.Step(step) => steps.get(step).bind(value => value)
    }
  }
  let mut peak = input_peak
  let mut complete = true
  for index in 0..<@execution.generated_sequence_step_count(sequence) {
    guard @execution.generated_sequence_step_index_at(sequence, index)
      is Some(step) &&
      @lower.node_at(prepared, step) is Some(node) else {
      return (peak, false, None)
    }
    let ports = @lower.node_input_count(node)
    guard ports <= work else { return (peak, false, None) }
    work -= ports
    // Downstream proofs can still use independent ports or a checked guard.
    // An unknown output never erases the rows already proven at other steps.
    match client_local_schema_step_row_bound(node, rows_at) {
      Some(bound) => {
        steps[step] = Some(bound)
        peak = Int32::max(peak, bound)
      }
      None => complete = false
    }
  }
  (peak, complete, output.bind(rows_at))
}

///|
/// Start this original retained prefix once. The managed Run holds the child
/// before a post-callback refusal can escape; cleanup can retrieve that same
/// original without acquiring another prefix or creating a Ledger.
pub fn start_installed_managed_serialization_prefix(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  selected : ClientInstalledManagedSerializationPreparation,
) -> Result[ClientSerializationPrefix, ClientInstalledManagedRunIssue] {
  guard owner.original is Some(original) &&
    physical_equal(original, owner) &&
    owner.content is SerializationContent(plan) &&
    physical_equal(plan, selected) &&
    physical_equal(selected.prepared, prepared) &&
    physical_equal(selected.request, owner.request) else {
    return Err(ForeignOriginal)
  }
  if owner.source_free_opening || owner.serialization_prefix is Some(_) {
    return Err(AlreadyBound)
  }
  owner.source_free_opening = true
  preparation_module_call(
    () => {
      guard owner.ledger is Some(ledger) &&
        owner.preparation is Some(preparation) &&
        owner.content is SerializationContent(current) &&
        physical_equal(current, selected) else {
        return Err(Retired)
      }
      // Both purposes retain the same Content prefix on this exact adopted
      // Run. A bare Pure preparation without that original cannot enter.
      let admission = match preparation {
        PreparationContentManaged(admission, original)
        | PureManaged(admission, original) => {
          guard physical_equal(original, prepared) else {
            return Err(ForeignOriginal)
          }
          admission
        }
        _ => return Err(ForeignOriginal)
      }
      guard selected.whole_plan is None &&
        !@publication_host.prepared_client_has_checked_sources(prepared) else {
        return Err(ForeignOriginal)
      }
      let reservation = match
        @resources.reserve_prepared_run_attempt(
          admission,
          prepared,
          ledger,
          0L,
          @execution.execution_capacity_retained_bytes(selected.capacity),
          @execution.execution_capacity_execution_bytes(selected.capacity),
          // This selected Content prefix consumes no Model quantities. The
          // SAME configured Ledger and ordinary reservation validate this DATA.
          quantities=@resources.quantity_neutral_amounts(ledger),
        ) {
        Err(@resources.Resource(issue)) =>
          return Err(SerializationPrefix(Physical(issue)))
        Err(issue) => return Err(Resource(issue))
        Ok(original) => original
      }
      let prefix = serialization_prefix_reservation(ledger, reservation)
      owner.serialization_prefix = Some(prefix)
      let provider_entered = Ref(false)
      preparation_module_call(
        () => {
          match
            check_installed_managed_run_original(owner, ledger, preparation) {
            Err(issue) => return Err(issue)
            Ok(_) => ()
          }
          let inputs : Array[Array[@local.ManagedProviderInput]] = [[]]
          let (priced, peak) = if selected.upstream.is_empty() {
            ([], selected.capacity)
          } else {
            guard price_terminal_serialization_upstreams(
                selected.upstream,
                inputs,
                selected.capacity,
                selected.execution,
                selected.measurement,
              )
              is Some(quote) else {
              return Err(InsufficientCapacity)
            }
            quote
          }
          if !physical_equal(peak, selected.capacity) {
            guard @execution.execution_capacity(
                Int64::max(
                  selected.capacity.retained_bytes,
                  peak.retained_bytes,
                ),
                Int64::max(
                  selected.capacity.execution_bytes,
                  peak.execution_bytes,
                ),
              )
              is Some(peak) else {
              return Err(InsufficientCapacity)
            }
            match
              @resources.grow_execution_reservation_capacity(
                ledger,
                reservation,
                @execution.execution_capacity_retained_bytes(peak),
                @execution.execution_capacity_execution_bytes(peak),
              ) {
              Err(issue) => return Err(SerializationPrefix(Physical(issue)))
              Ok(_) => ()
            }
          }
          match
            check_installed_managed_run_original(owner, ledger, preparation) {
            Err(issue) => return Err(issue)
            Ok(current) if physical_equal(current, ledger) => ()
            Ok(_) => return Err(ForeignOriginal)
          }
          guard owner.content is SerializationContent(original) &&
            physical_equal(original, selected) &&
            owner.serialization_prefix is Some(original_prefix) &&
            physical_equal(original_prefix, prefix) else {
            return Err(ForeignOriginal)
          }
          provider_entered.val = true
          let started = if selected.upstream.is_empty() {
            guard inputs is [direct] else { return Err(ForeignOriginal) }
            start_retained_serialization_prefix_provider(
              prefix,
              selected.sequence,
              selected.provider,
              direct,
              selected.execution,
              selected.measurement,
            ).map(_ => ())
          } else {
            start_retained_serialization_upstream(
              prefix,
              priced,
              selected.sequence,
              selected.provider,
              inputs,
              selected.execution,
              selected.measurement,
            )
          }
          match started {
            Err(issue) => return Err(SerializationPrefix(issue))
            Ok(_) => ()
          }
          match
            check_installed_managed_run_original(owner, ledger, preparation) {
            Err(issue) => return Err(issue)
            Ok(original_ledger) if physical_equal(original_ledger, ledger) =>
              Ok(prefix)
            Ok(_) => Err(ForeignOriginal)
          }
        },
        () => {
          // Before provider entry, only closed borrowed inputs exist. A throw
          // after entry keeps the same retained child/Unknown for its cleanup.
          if !provider_entered.val {
            prefix.child_cleaned = true
            ignore(cleanup_client_serialization_prefix(prefix))
          }
        },
      )
    },
    () => owner.source_free_opening = false,
  )
}

///|
/// Clean only this same retained prefix, including after a failed constructor
/// or current callback. No Option/tuple ABI or bare Ledger leaves the owner.
/// Other Host/Store children keep their separate actual cleanup obligations.
pub fn cleanup_installed_managed_serialization_prefix(
  owner : ClientInstalledManagedRun,
  selected : ClientInstalledManagedSerializationPreparation,
) -> Result[Bool, ClientInstalledManagedRunIssue] {
  guard owner.original is Some(original) &&
    physical_equal(original, owner) &&
    owner.content is SerializationContent(plan) &&
    physical_equal(plan, selected) else {
    return Err(ForeignOriginal)
  }
  if owner.source_free_opening {
    return Ok(false)
  }
  match owner.serialization_prefix {
    // The sole original prefix slot was never issued. This result does not
    // acknowledge physical cleanup of any other domain or original child.
    None => Ok(true)
    Some(prefix) => {
      ignore(cancel_client_serialization_prefix(prefix))
      cleanup_client_serialization_prefix(prefix).map_err(issue => {
        SerializationPrefix(issue)
      })
    }
  }
}

///|
/// Bind the serialization plan on the adopted Request and Run.
pub fn installed_managed_serialization_run_matches(
  owner : ClientInstalledManagedRun,
  request : @publication_host.ClientRequestIdentity,
  prepared : @publication_host.PreparedClientProgram,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
) -> Bool {
  guard owner.original is Some(original) &&
    physical_equal(owner, original) &&
    owner.preparation
    is Some(PreparationContentManaged(_, current) | PureManaged(_, current)) &&
    physical_equal(prepared, current) &&
    physical_equal(owner.request, request) else {
    return false
  }
  match owner.content {
    SerializationContent(plan) =>
      physical_equal(plan.prepared, prepared) &&
      physical_equal(plan.request, request) &&
      physical_equal(plan._observed_compiled, compiled) &&
      physical_equal(plan._observed_definition, definition)
    KeyedContent(plan, Some(@publication_host.Tasks(artifact))) =>
      owner.preparation is Some(PreparationContentManaged(_, _)) &&
      owner.ledger is Some(_) &&
      physical_equal(plan.prepared, prepared) &&
      @publication_host.client_compiled_run_matches_tasks(
        compiled, prepared, artifact,
      ) &&
      @publication_host.client_compiled_run_has_original_definition(
        compiled, definition,
      )
    _ => false
  }
}

///|
/// The Native terminal writer also borrows the original funded output demand.
pub fn terminal_serialization_run_matches(
  owner : ClientInstalledManagedRun,
  request : @publication_host.ClientRequestIdentity,
  prepared : @publication_host.PreparedClientProgram,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
) -> Bool {
  installed_managed_serialization_run_matches(
    owner, request, prepared, compiled, definition,
  ) &&
  owner.content is SerializationContent(plan) &&
  (
    owner.preparation is Some(PreparationContentManaged(_, _)) ||
    (owner.preparation is Some(PureManaged(_, _)) && plan.whole_plan is Some(_))
  ) &&
  plan.terminal_output is Some(demand) &&
  demand.result_limits is Some(_)
}
