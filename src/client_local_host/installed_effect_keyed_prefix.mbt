///|
priv enum InstalledSourceKeyedOrigin {
  EffectKeyed(
    @publication_host.ClientEffectKeyedOriginal,
    @strategy.CapturedEffectRunDAG,
  )
  QueryKeyed(
    @publication_host.PreparedClientProgram,
    @publication_host.ClientCompiledRun,
    @publication.PublicationContract,
    @publication_host.ClientKeyedAcquisition,
    @strategy.CapturedDAG,
    Int32,
  )
}

///|
struct ClientInstalledSourceKeyedPrefix {
  origin : InstalledSourceKeyedOrigin
  prefix : ClientSerializationPrefix
  sequence : @execution.GeneratedSequence
  inputs : Array[(Int32, Int32, @execution.ProducerRead)]
}

///|
pub fn start_installed_effect_keyed_prefix(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  host : @strategy.CapturedEffectRunDAG,
  keyed : @publication_host.ClientKeyedAcquisition,
  task_scope~ : LocalValuesTaskExecutionScope[LocalValuesExecution]?,
) -> Result[ClientInstalledSourceKeyedPrefix, ClientSerializationPrefixIssue] {
  if owner.source_free_opening || owner.serialization_prefix is Some(_) {
    return Err(Unavailable)
  }
  owner.source_free_opening = true
  preparation_module_call(
    () => {
      guard require_installed_effect_operation_plan(owner, prepared, request)
        is Ok((plan, ledger)) &&
        plan.model is None &&
        plan.keyed_original is Some(parent) &&
        owner.source_free_captured is Some(run) &&
        physical_equal(run, @strategy.captured_effect_run_dag(host)) &&
        @publication_host.client_keyed_acquisition_coordinates(keyed)
        is Some((_, task, join)) &&
        @publication_host.client_effect_keyed_original_coordinates(parent)
        is Some((_, original_task, original_join)) &&
        (task, join) == (original_task, original_join) else {
        return Err(Unavailable)
      }
      let borrow_managed = match task_scope {
        None => None
        Some(scope) => {
          guard scope.borrow_effect_predecessors(host) is Some(borrow) else {
            return Err(Unavailable)
          }
          Some(borrow)
        }
      }
      start_installed_source_keyed_prefix(
        owner,
        ledger,
        EffectKeyed(parent, host),
        keyed,
        plan.sequences,
        plan.capacity_plan,
        borrow_managed,
      )
    },
    () => owner.source_free_opening = false,
  )
}

///|
fn start_installed_query_keyed_prefix(
  owner : ClientInstalledManagedRun,
  plan : ClientInstalledManagedCapturePlan,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  run : @strategy.CapturedDAG,
  lookup_index : Int32,
  keyed : @publication_host.ClientKeyedAcquisition,
  borrow_managed : @strategy.CapturedManagedRelationRead,
) -> Result[ClientInstalledSourceKeyedPrefix, ClientSerializationPrefixIssue] {
  guard owner.source_free_captured is Some(original) &&
    physical_equal(original, run) &&
    owner.captured_preparation is Some(selected) &&
    physical_equal(selected, plan) &&
    @publication_host.client_keyed_acquisition_matches_program(
      keyed,
      plan.prepared,
    ) &&
    @publication_host.client_compiled_run_matches(compiled, plan.prepared) &&
    @publication_host.check_client_compiled_run_definition(compiled, definition)
    is Ok(_) &&
    !owner.source_free_opening &&
    owner.serialization_prefix is None else {
    return Err(Unavailable)
  }
  owner.source_free_opening = true
  defer {
    owner.source_free_opening = false
  }
  start_installed_source_keyed_prefix(
    owner,
    @strategy.captured_dag_ledger(run),
    QueryKeyed(plan.prepared, compiled, definition, keyed, run, lookup_index),
    keyed,
    plan.sequences,
    plan.capacity_plan,
    Some(borrow_managed),
  )
}

///|
fn start_installed_source_keyed_prefix(
  owner : ClientInstalledManagedRun,
  ledger : @resources.Ledger,
  origin : InstalledSourceKeyedOrigin,
  keyed : @publication_host.ClientKeyedAcquisition,
  sequences : Array[@execution.GeneratedSequence],
  capacity : ClientLocalCapacityPlan,
  borrow_managed : @strategy.CapturedManagedRelationRead?,
) -> Result[ClientInstalledSourceKeyedPrefix, ClientSerializationPrefixIssue] {
  guard @publication_host.client_keyed_acquisition_coordinates(keyed)
    is Some((_, task, join)) &&
    sequences.get(task) is Some(full) &&
    @lower.node_at(
      @lower.bound_preparation(@execution.generated_sequence_owner(full)),
      join,
    )
    is Some(node) &&
    @lower.node_input_target(node, 0) is Some(@pipeline.Step(left)) &&
    @execution.select_generated_sequence_range(full, 0, left) is Some(sequence) else {
    return Err(Unavailable)
  }
  let execution = capacity.execution
  let measurement = capacity.measurement
  let (prefix, provider, _, _) = match
    reserve_original_composed_keyed_host_prefix(
      owner, ledger, sequence, execution, measurement,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let inputs = match
    (match origin {
      EffectKeyed(parent, host) =>
        @publication_host.prepare_client_effect_keyed_prefix_inputs(
          parent,
          host,
          sequence,
          execution.rows.operation_entries,
          measurement.max_bytes,
          borrow_managed~,
        )
      QueryKeyed(_, _, _, _, run, lookup) =>
        @publication_host.prepare_client_source_keyed_prefix_inputs(
          keyed,
          run,
          lookup,
          sequence,
          execution.rows.operation_entries,
          measurement.max_bytes,
          borrow_managed~,
        )
    }) {
    Ok(value) => value
    Err(_) => {
      prefix.pending_start = false
      prefix.child_cleaned = true
      return Err(Unavailable)
    }
  }
  start_retained_serialization_prefix_provider(
    prefix,
    sequence,
    provider,
    inputs.map(input => @local.managed_provider_relation_input(input.2)),
    execution,
    measurement,
  ).map(_ => { origin, prefix, sequence, inputs, })
}

///|
pub fn advance_installed_source_keyed_prefix(
  value : ClientInstalledSourceKeyedPrefix,
  quantum : Int32,
) -> Result[@local.ManagedProviderPoll, @connector.FixedComputeIssue] {
  advance_client_serialization_prefix(value.prefix, quantum)
}

///|
pub fn installed_source_keyed_prefix_workspace_failure(
  value : ClientInstalledSourceKeyedPrefix,
) -> @local_driver.LocalDispatchIssue? {
  client_serialization_prefix_workspace_failure(value.prefix)
}

///|
pub fn complete_installed_source_keyed_prefix(
  value : ClientInstalledSourceKeyedPrefix,
  output : @execution.CompletedOutput,
  captures : Array[@row_source_host.RowCapturedInput],
  max_entries : Int32,
  max_name_bytes : Int32,
) -> Result[
  @publication_host.ClientKeyedLeftRead,
  @publication_host.ClientKeyedRequestIssue,
] {
  guard client_serialization_prefix_work(value.prefix) is Ok(work) else {
    return Err(Assembly("prefix_work_unavailable"))
  }
  match value.origin {
    EffectKeyed(parent, host) =>
      @publication_host.prepare_client_effect_keyed_prefix_left(
        parent,
        host,
        captures,
        value.sequence,
        value.inputs,
        output,
        value.prefix.reservation,
        work,
        max_entries,
        max_name_bytes,
      )
    QueryKeyed(prepared, compiled, definition, keyed, run, lookup_index) =>
      @publication_host.prepare_client_query_keyed_prefix_left(
        prepared,
        compiled,
        definition,
        keyed,
        run,
        lookup_index,
        captures,
        value.sequence,
        value.inputs,
        output,
        value.prefix.reservation,
        work,
        max_entries,
        max_name_bytes,
      )
  }
}

///|
pub fn cleanup_installed_effect_keyed_prefix(
  owner : ClientInstalledManagedRun,
) -> Bool {
  match owner.serialization_prefix {
    None => true
    Some(prefix) => {
      guard owner.preparation is Some(PlannedEffectManaged(_, plan)) &&
        plan.model is None &&
        plan.keyed_original is Some(_) else {
        return true
      }
      cleanup_installed_source_keyed_prefix(owner, prefix)
    }
  }
}

///|
fn cleanup_installed_source_keyed_prefix(
  owner : ClientInstalledManagedRun,
  prefix : ClientSerializationPrefix,
) -> Bool {
  ignore(cancel_client_serialization_prefix(prefix))
  match cleanup_client_serialization_prefix(prefix) {
    Ok(true) => {
      if owner.serialization_prefix is Some(current) &&
        physical_equal(current, prefix) {
        owner.serialization_prefix = None
      }
      true
    }
    _ => false
  }
}

///|
async fn drive_installed_query_keyed_prefix(
  owner : ClientInstalledManagedRun,
  plan : ClientInstalledManagedCapturePlan,
  run : @strategy.CapturedDAG,
  lookup_index : Int32,
  input : ClientInstalledPendingKeyedInput,
  captures : Array[@row_source_host.RowSourceCapture],
  borrow_managed : @strategy.CapturedManagedRelationRead,
  current : () -> Bool,
) -> Result[@publication_host.ClientKeyedLeftRead, LocalValuesExecutionIssue] noraise {
  guard current() else { return Err(Fenced) }
  let selected = start_installed_query_keyed_prefix(
    owner,
    plan,
    input.compiled,
    input.definition,
    run,
    lookup_index,
    input.acquisition,
    borrow_managed,
  )
  if owner.serialization_prefix is Some(prefix) {
    (input.retain_cleanup)(() => {
      cleanup_installed_source_keyed_prefix(owner, prefix)
    })
  }
  let prefix = match selected {
    Ok(prefix) => prefix
    Err(Physical(issue)) => return Err((input.refuse)(Physical(issue)))
    Err(Capture(issue)) => return Err((input.refuse)(Capture(issue)))
    Err(ProducerRead(issue)) => return Err((input.refuse)(Read(issue)))
    Err(_) => return Err(UnsupportedGraph)
  }
  let originals = captures.filter_map(@row_source_host.row_capture_input)
  guard captures.length() == originals.length() else {
    return Err(UnsupportedGraph)
  }
  while current() {
    match advance_installed_source_keyed_prefix(prefix, 1024) {
      Ok(@local.Continue(..)) => if !(input.yield_turn)() { return Err(Fenced) }
      Ok(@local.Complete(output, ..)) => {
        guard current() else { return Err(Fenced) }
        return complete_installed_source_keyed_prefix(
          prefix,
          output,
          originals,
          plan.capacity_plan.execution.rows.operation_entries,
          plan.capacity_plan.measurement.max_bytes,
        ).map_err(input.refuse)
      }
      _ => return Err(UnsupportedGraph)
    }
  }
  Err(Fenced)
}
