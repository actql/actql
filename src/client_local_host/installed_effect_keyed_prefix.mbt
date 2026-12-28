///|
struct ClientInstalledEffectKeyedPrefix {
  parent : @publication_host.ClientEffectKeyedOriginal
  host : @strategy.CapturedEffectRunDAG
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
  task_scope~ : LocalValuesTaskExecutionScope[LocalValuesExecution]? = None,
) -> Result[ClientInstalledEffectKeyedPrefix, ClientSerializationPrefixIssue] {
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
        (task, join) == (original_task, original_join) &&
        plan.sequences.get(task) is Some(full) &&
        @lower.node_at(
          @lower.bound_preparation(@execution.generated_sequence_owner(full)),
          join,
        )
        is Some(node) &&
        @lower.node_input_target(node, 0) is Some(@pipeline.Step(left)) &&
        @execution.select_generated_sequence_range(full, 0, left)
        is Some(sequence) else {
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
      let execution = plan.capacity_plan.execution
      let measurement = plan.capacity_plan.measurement
      let (prefix, provider, _, _) = match
        reserve_original_composed_keyed_host_prefix(
          owner, ledger, sequence, execution, measurement,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let inputs = match
        @publication_host.prepare_client_effect_keyed_prefix_inputs(
          parent,
          host,
          sequence,
          execution.rows.operation_entries,
          measurement.max_bytes,
          borrow_managed~,
        ) {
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
      ).map(_ => { parent, host, prefix, sequence, inputs, })
    },
    () => owner.source_free_opening = false,
  )
}

///|
pub fn advance_installed_effect_keyed_prefix(
  value : ClientInstalledEffectKeyedPrefix,
  quantum : Int32,
) -> Result[@local.ManagedProviderPoll, @connector.FixedComputeIssue] {
  advance_client_serialization_prefix(value.prefix, quantum)
}

///|
pub fn complete_installed_effect_keyed_prefix(
  value : ClientInstalledEffectKeyedPrefix,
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
  @publication_host.prepare_client_effect_keyed_prefix_left(
    value.parent,
    value.host,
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
      ignore(cancel_client_serialization_prefix(prefix))
      match cleanup_client_serialization_prefix(prefix) {
        Ok(true) => {
          owner.serialization_prefix = None
          true
        }
        _ => false
      }
    }
  }
}
