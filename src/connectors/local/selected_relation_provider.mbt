///|
/// Checked Relation execution shared by single-step and chained tasks.
/// Family providers do not reinterpret RelA after a Carrier bridge.
fn selected_binding_rows_supported(kernel : @lower.PreparedKernel) -> Bool {
  if @lower.kernel_json_pick(kernel) is Some(_) ||
    @lower.kernel_bindings(kernel) is Some(_) ||
    @lower.kernel_unique_keys(kernel) is Some(_) ||
    @lower.kernel_is_projection(kernel) {
    return true
  }
  match @lower.kernel_body(kernel) {
    @lower.AssertAll(_)
    | @lower.AssertUnique(_)
    | @lower.SnapshotMap(_)
    | @lower.OrderedBindings(_)
    | @lower.Filter(_)
    | @lower.JsonPick(_, _, _)
    | @lower.Select(_)
    | @lower.Watermark(_, _, _, _)
    | @lower.Lag(_, _)
    | @lower.DistinctRows
    | @lower.DedupeRows
    | @lower.StableSort(_)
    | @lower.TopK(_, _)
    | @lower.PartitionedTopK(_, _)
    | @lower.Limit(_, _, _) => true
    _ => false
  }
}

///|
/// A fixed numeric payload has a bounded JSON node count and no variable
/// text or nested children. The count is for JSON admission only. The
/// evaluator still reserves its own builder and measures DATA at commit.
pub fn fixed_numeric_json_nodes(contract : @contract.Contract) -> Int64? {
  match contract.shape {
    @contract.Number | @contract.Boolean => Some(1L)
    @contract.Vector(dimensions~) =>
      if dimensions >= 0.0 &&
        dimensions < 2147483647.0 &&
        dimensions.to_int().to_double() == dimensions {
        Some(1L + dimensions.to_int().to_int64())
      } else {
        None
      }
    _ => None
  }
}

///|
fn selected_binding_rows_issue(
  issue : @execution.BoundedBindingRowsIssue,
  step : Int32,
) -> @connector.FixedComputeIssue {
  match issue {
    @execution.InputLimit => @connector.Execution(@execution.InputLimit)
    @execution.UnsupportedDistinctField(name) =>
      @connector.Execution(@execution.UnsupportedRowComparison(step, name))
    @execution.Rows(row_issue) =>
      @connector.Execution(@execution.Rows(step, row_issue))
    @execution.Capture(capture_issue) =>
      @connector.Execution(@execution.Capture(step, capture_issue))
    @execution.InvalidExecution =>
      managed_bounded_provider_failure(step, InvalidExecution)
    @execution.Completion(cause) =>
      managed_bounded_provider_failure(step, Completion(cause))
    @execution.Execution(cause) =>
      managed_bounded_provider_failure(step, Execution(cause))
  }
}

///|
fn selected_binding_rows_execution(
  sequence : @execution.GeneratedSequence,
  input : ManagedProviderInput,
  execution : @execution.SequenceExecutionLimits,
  max_value_bytes : Int32,
  step : Int32,
) -> Result[ManagedProviderExecution, @connector.FixedComputeIssue] {
  guard managed_provider_trusted_relation(input) is Some(input) else {
    return Err(@connector.Execution(@execution.InputSet))
  }
  let control = @bounded.control()
  let started = @execution.start_bounded_binding_rows(
    control,
    sequence,
    input,
    execution.rows.max_rows,
    execution.rows.input_values,
    execution.rows.output_values,
    execution.max_work,
    execution.max_frames,
    execution.rows.operation_entries,
    max_value_bytes,
  )
  let active = match started {
    Ok(value) => value
    Err(issue) => return Err(selected_binding_rows_issue(issue, step))
  }
  let terminated = Ref(false)
  let reclaimed = Ref(false)
  let progress = Ref(0L)
  let work = Ref(0L)
  Ok(
    managed_provider_execution(
      quantum => {
        if quantum <= 0 || terminated.val {
          return Err(@connector.InvalidLimits)
        }
        let poll = match
          @execution.advance_bounded_binding_rows(active, quantum) {
          Ok(value) => value
          Err(issue) => {
            terminated.val = true
            return Ok(
              managed_provider_failed(
                selected_binding_rows_issue(issue, step),
                0L,
                0L,
              ),
            )
          }
        }
        let (next_progress, next_work, terminal) = match poll {
          @execution.BoundedBindingRowsContinue(progress~, work~) =>
            (progress, work, false)
          @execution.BoundedBindingRowsComplete(_, progress~, work~)
          | @execution.BoundedBindingRowsFailed(_, progress~, work~)
          | @execution.BoundedBindingRowsStopped(_, progress~, work~) =>
            (progress, work, true)
        }
        if next_progress < progress.val || next_work < work.val {
          terminated.val = true
          return Ok(
            managed_provider_failed(
              @connector.Execution(@execution.InputSet),
              0L,
              0L,
            ),
          )
        }
        let progress_delta = next_progress - progress.val
        let work_delta = next_work - work.val
        progress.val = next_progress
        work.val = next_work
        if terminal {
          terminated.val = true
        }
        match poll {
          @execution.BoundedBindingRowsContinue(_) =>
            Ok(managed_provider_continue(progress_delta, work_delta))
          @execution.BoundedBindingRowsComplete(output, ..) =>
            Ok(managed_provider_complete(output, progress_delta, work_delta))
          @execution.BoundedBindingRowsFailed(issue, ..) =>
            Ok(
              managed_provider_failed(
                selected_binding_rows_issue(issue, step),
                progress_delta,
                work_delta,
              ),
            )
          @execution.BoundedBindingRowsStopped(_, ..) =>
            Ok(managed_provider_stopped_poll(progress_delta, work_delta))
        }
      },
      fn() { @bounded.request_cancel(control) },
      fn() { terminated.val },
      fn() {
        if !terminated.val {
          return Ok(false)
        }
        if reclaimed.val {
          return Ok(true)
        }
        match @execution.cleanup_bounded_binding_rows(active) {
          Ok(_) => {
            reclaimed.val = !@execution.bounded_binding_rows_cleanup_pending(
              active,
            )
            Ok(reclaimed.val)
          }
          Err(issue) => Err(selected_binding_rows_issue(issue, step))
        }
      },
    ),
  ).map(owner => {
    owner.cleanup_continuation = Some(() => {
      @execution.bounded_binding_rows_cleanup_continuation(active)
    })
    owner
  })
}

///|
priv enum LocalRelationStepFunding {
  MeterBeforeRow
  PrepayFamilyOutput
}

///|
priv struct LocalRelationStepProvider {
  provider : ManagedProvider
  funding : LocalRelationStepFunding
}

///|
/// A selected step keeps the same typed owner and operation input as the
/// original sequence. Only already bounded Relation providers may join a
/// multi-step chain.
fn bounded_relation_step_provider(
  selected : @execution.GeneratedSequence,
  execution : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
  family~ : Array[ManagedProvider] = [],
) -> Result[LocalRelationStepProvider?, @connector.FixedComputeIssue] {
  let placement = @execution.generated_sequence_step_index_at(selected, 0)
    .bind(step => {
      @lower.node_at(
        @lower.bound_preparation(@execution.generated_sequence_owner(selected)),
        step,
      )
    })
    .map(node => @lower.node_managed_operation(node).placement)
  if placement is Some(FamilyRelationInterval) {
    return select_unique_managed_provider(family, selected).map(provider => {
      provider.map(value => { provider: value, funding: PrepayFamilyOutput, })
    })
  }
  select_unique_managed_provider(
    builtin_relation_providers(selected, execution, measurement),
    selected,
  ).map(provider => {
    provider.map(value => { provider: value, funding: MeterBeforeRow, })
  })
}

///|
// The checked step capability supplies the candidate set. The ordinary
// row owner and a specialized row owner still go through the same duplicate
// check when both could claim a generated RowStep.
fn builtin_relation_providers(
  sequence : @execution.GeneratedSequence,
  execution : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
) -> Array[ManagedProvider] {
  match @execution.generated_sequence_step_at(sequence, 0) {
    None | Some(@lower.JoinStep(_)) =>
      [selected_relation_provider(execution, measurement)]
    Some(@lower.RowStep(kernel)) => {
      let relation = selected_relation_provider(execution, measurement)
      match @lower.kernel_body(kernel) {
        @lower.CountGroups(_) =>
          [relation, global_count_provider(execution, measurement)]
        @lower.Groups(_) | @lower.AnalyticRows(_) | @lower.Pivot(_) =>
          [relation, group_provider(execution, measurement)]
        @lower.Unpivot(_, _, _, _) =>
          [relation, unpivot_provider(execution, measurement)]
        @lower.Unnest(_, _, _, _, _) =>
          [relation, unnest_provider(execution, measurement)]
        _ => [relation]
      }
    }
    Some(@lower.CrossJoinStep(_)) =>
      [cross_join_provider(execution, measurement)]
    Some(@lower.AppendStep(_)) => [append_provider(execution, measurement)]
    Some(@lower.SetStep(_)) => [set_provider(execution, measurement)]
    Some(@lower.NestStep(_)) => [nest_provider(execution, measurement)]
    Some(@lower.WindowStep(_)) => [row_window_provider(execution, measurement)]
    Some(@lower.ValuesStep(_)) => [values_provider(execution, measurement)]
    Some(_) => []
  }
}

///|
fn select_unique_managed_provider(
  providers : Array[ManagedProvider],
  sequence : @execution.GeneratedSequence,
) -> Result[ManagedProvider?, @connector.FixedComputeIssue] {
  let mut selected = None
  for provider in providers {
    if managed_provider_accepts(provider, sequence) {
      if selected is Some(_) {
        return Err(ForeignPreparation)
      }
      selected = Some(provider)
    }
  }
  Ok(selected)
}

///|
fn prepare_relation_children(
  sequence : @execution.GeneratedSequence,
  limits : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
  family : Array[ManagedProvider],
) -> Result[Array[LocalRelationStepProvider]?, @connector.FixedComputeIssue] {
  let children = []
  for index in 0..<@execution.generated_sequence_step_count(sequence) {
    guard @execution.generated_sequence_step_index_at(sequence, index).bind(step => {
        @execution.select_generated_sequence_step(sequence, step)
      })
      is Some(selected) else {
      return Err(ForeignPreparation)
    }
    match
      bounded_relation_step_provider(selected, limits, measurement, family~) {
      Ok(Some(child)) => children.push(child)
      Ok(None) => return Ok(None)
      Err(issue) => return Err(issue)
    }
  }
  Ok(Some(children))
}

///|
fn start_bounded_relation_step(
  selected : @execution.GeneratedSequence,
  inputs : Array[ManagedProviderInput],
  execution : @execution.SequenceExecutionLimits,
  max_value_bytes : Int32,
  remaining_work : Int32,
  numeric : @execution.NumericAggregateExecution?,
  child : LocalRelationStepProvider,
) -> Result[ManagedProviderExecution, @connector.FixedComputeIssue] {
  guard remaining_work > 0 else {
    return Err(@connector.Execution(@execution.InputSet))
  }
  let limited : @execution.SequenceExecutionLimits = {
    rows: {
      ..execution.rows,
      output_values: @execution.generated_prepaid_output_values(
        selected,
        execution.rows.output_values,
      ),
    },
    max_work: remaining_work,
    max_frames: execution.max_frames,
  }
  start_managed_provider_with_inputs_and_execution(
    child.provider,
    selected,
    inputs,
    execution.rows.max_rows,
    max_value_bytes,
    limited,
    numeric~,
  )
}

///|
/// Preserve each checked operation port when a bounded chain combines a
/// previous private completion with an external input. Repeated targets remain
/// separate input occurrences; the child provider checks their exact binding.
fn relation_chain_step_inputs(
  sequence : @execution.GeneratedSequence,
  position : Int32,
  inputs : Array[ManagedProviderInput],
  completed : Array[@execution.CompletedOutput?],
) -> Result[Array[ManagedProviderInput], @connector.FixedComputeIssue] {
  let cursor = match
    start_relation_chain_inputs(sequence, position, inputs, completed) {
    Ok(cursor) => cursor
    Err(issue) => return Err(issue)
  }
  drain_relation_chain_inputs(cursor)
}

///|
fn drain_relation_chain_inputs(
  cursor : RelationChainInputPreparation,
) -> Result[Array[ManagedProviderInput], @connector.FixedComputeIssue] {
  while true {
    match advance_relation_chain_inputs(cursor) {
      Ok(Some(inputs)) => return Ok(inputs)
      Ok(None) => ()
      Err(issue) => {
        cancel_relation_chain_inputs(cursor)
        return Err(issue)
      }
    }
  }
  Err(@connector.InvalidLimits)
}

///|
/// These bounded Relation kernels transfer an accepted completion independently
/// of their execution scratch. Their existing cleanup preserves that output.
/// A family joins only with its exact bounded-recipe receipt; other families
/// retain their original conservative lifecycle and capacity.
fn selected_relation_chain_reclaimed_prefix(
  sequence : @execution.GeneratedSequence,
  limits : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
  children : Array[LocalRelationStepProvider],
) -> Int32 {
  for index in 0..<@execution.generated_sequence_step_count(sequence) {
    match @execution.generated_sequence_step_at(sequence, index) {
      Some(@lower.JoinStep(_)) | Some(@lower.CrossJoinStep(_)) => ()
      // These built-ins detach their accepted completion before cleanup.
      // Cleanup releases only private scratch; downstream ports keep the
      // original output generation, including duplicate expansion rows.
      Some(@lower.ValuesStep(_)) => ()
      Some(@lower.AppendStep(_)) => ()
      // The bounded window child detaches its accepted output. Cleanup drops
      // its maps, membership array and recheck cursors before the next child.
      Some(@lower.WindowStep(_)) => ()
      Some(@lower.SetStep(_)) if @execution.generated_sequence_step_count(
          sequence,
        ) ==
        1 => ()
      Some(@lower.RowStep(kernel)) =>
        if !selected_binding_rows_supported(kernel) &&
          !(@lower.kernel_body(kernel) is @lower.Groups(_)) &&
          !(@lower.kernel_body(kernel) is @lower.CountGroups(_)) &&
          !(@lower.kernel_body(kernel) is @lower.AnalyticRows(_)) &&
          // PIVOT uses the same accepted bounded-group output buffer. Its
          // cleanup releases private scratch without revoking that output.
          !(@lower.kernel_pivot(kernel) is Some(_)) &&
          !(@lower.kernel_body(kernel) is @lower.Unpivot(_, _, _, _)) &&
          !(@lower.kernel_body(kernel) is @lower.Unnest(_, _, _, _, _)) {
          return index
        }
      _ => {
        guard @execution.generated_sequence_step_index_at(sequence, index)
          is Some(step) &&
          @execution.select_generated_sequence_step(sequence, step)
          is Some(selected) &&
          children.get(index) is Some(child) &&
          managed_provider_relation_quote(
            child.provider,
            selected,
            limits,
            measurement,
            observed_output=false,
          )
          is Some(_) else {
          return index
        }
      }
    }
  }
  @execution.generated_sequence_step_count(sequence)
}

///|
priv struct LocalPrepaidRelationPricing {
  original_limits : @execution.SequenceExecutionLimits
  original_measurement : @execution.FixedInputGuardMeasureLimits
  step_rows : Map[Int32, LocalPrepaidRelationStepRows]
}

///|
fn selected_relation_interval_capacity(
  sequence : @execution.GeneratedSequence,
  limits : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
  received_rows : Int32?,
) -> @execution.ExecutionCapacity? {
  let bounded_single = @execution.generated_sequence_step_count(sequence) == 1 &&
    (match @execution.generated_sequence_step_at(sequence, 0) {
      Some(@lower.RowStep(kernel)) => selected_binding_rows_supported(kernel)
      Some(@lower.JoinStep(_)) | Some(@lower.SetStep(_)) => true
      _ => false
    })
  if bounded_single {
    @execution.generated_bounded_sequence_capacity_for_input(
      sequence, limits, measurement, received_rows,
    )
  } else {
    @execution.generated_sequence_capacity(sequence, limits, measurement)
  }
}

///|
/// Completed output remains held for every exact downstream edge. An eligible
/// built-in-only chain confirms child cleanup and drops its execution before
/// the next child starts, so only one scratch envelope can be live at a time.
fn selected_relation_chain_capacity(
  sequence : @execution.GeneratedSequence,
  limits : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
  children : Array[LocalRelationStepProvider],
  pricing~ : LocalPrepaidRelationPricing? = None,
) -> @execution.ExecutionCapacity? {
  let quoted = selected_relation_interval_capacity(
    sequence,
    limits,
    measurement,
    None,
  )
  guard quoted is Some(base) else { return None }
  let count = @execution.generated_sequence_step_count(sequence)
  if count < 2 {
    return Some(base)
  }
  // The quote may use a proven smaller output, but the execution still
  // selects its cleanup prefix under the installed policy.
  let (original_limits, original_measurement) = match pricing {
    Some(proof) => (proof.original_limits, proof.original_measurement)
    None => (limits, measurement)
  }
  let reclaimed_prefix = selected_relation_chain_reclaimed_prefix(
    sequence, original_limits, original_measurement, children,
  )
  let trusted_string_chain = reclaimed_prefix == count &&
    @execution.bounded_literal_string_group_chain(sequence)
  let mut retained_children = 0L
  let mut scratch = 0L
  let mut prefix_peak = 0L
  let mut coheld_prefix_peak = 0L
  let mut bounded_prefix = false
  for index in 0..<count {
    guard @execution.generated_sequence_step_index_at(sequence, index)
      is Some(step) &&
      @execution.select_generated_sequence_step(sequence, step)
      is Some(selected) &&
      children.get(index) is Some(receiving) else {
      return None
    }
    let provider = receiving.provider
    let occurrence = pricing.bind(proof => proof.step_rows.get(step))
    let child_limits = match occurrence {
      Some(occurrence) => {
        let rows = limits.rows
        let output = rows.output_values
        {
          ..limits,
          rows: {
            ..rows,
            output_values: {
              ..output,
              max_text_bytes: Int32::min(
                output.max_text_bytes,
                occurrence.output_text_bytes,
              ),
            },
          },
        }
      }
      None => limits
    }
    let bounded = managed_provider_relation_quote(
      provider,
      selected,
      child_limits,
      measurement,
      observed_output=pricing is Some(_),
      received_rows=occurrence.bind(rows => rows.input),
    )
    let child = match bounded {
      Some(value) => value
      None =>
        match managed_provider_capacity(provider, selected) {
          Some(value) => value
          None => return None
        }
    }
    if index < reclaimed_prefix {
      guard @execution.checked_preparation_add_product(
          retained_children,
          child.execution_bytes,
          1L,
        )
        is Some(peak) else {
        return None
      }
      coheld_prefix_peak = Int64::max(coheld_prefix_peak, peak)
      bounded_prefix = bounded_prefix || bounded is Some(_)
      prefix_peak = Int64::max(prefix_peak, child.execution_bytes)
    } else {
      if scratch > 9223372036854775807L - child.execution_bytes {
        return None
      }
      scratch += child.execution_bytes
    }
    if retained_children > 9223372036854775807L - child.retained_bytes {
      return None
    }
    retained_children += child.retained_bytes
  }
  // An actual bounded family receipt or this exact built-in StringAgg chain
  // joins the existing ACK-qualified
  // serial prefix. Each current child coholds earlier accepted outputs and
  // its COMPLETE E; future outputs do not exist yet. Unknown suffixes keep
  // all their old output holding and complete execution overlap.
  let live_children = if bounded_prefix || trusted_string_chain {
    guard @execution.checked_preparation_add_product(
        retained_children, scratch, 1L,
      )
      is Some(suffix) else {
      return None
    }
    Int64::max(coheld_prefix_peak, suffix)
  } else {
    // Existing unprofiled families and generic chains retain their original
    // conservative composition, independent of the new optional recipe.
    scratch = Int64::max(prefix_peak, scratch)
    guard @execution.checked_preparation_add_product(
        retained_children, scratch, 1L,
      )
      is Some(live) else {
      return None
    }
    live
  }
  let handles = count.to_int64() * 256L
  // One input-selection cursor and one common read cursor may coexist.
  // Their mapping arrays are the same receiving views retained by the child;
  // reserve two additional fixed metadata-handle envelopes before execution.
  let preparation = if count > 1 {
    512L + local_provider_selection_recipe_field_bytes
  } else {
    0L
  }
  if handles > 9223372036854775807L - preparation ||
    live_children > 9223372036854775807L - handles - preparation {
    return None
  }
  @execution.execution_capacity(
    base.retained_bytes,
    // This audited chain constructs bounded children and exact-count handles,
    // not the generic sequence table/measurement workspace. Keep every child
    // output, the live scratch peak and the original output-copy retention.
    // Unreclaimed/family suffixes retain their complete generic floor.
    Int64::max(
      if reclaimed_prefix == count {
        base.retained_bytes
      } else {
        base.execution_bytes
      },
      live_children + handles + preparation,
    ),
  )
}

///|
/// Execute a checked Relation chain inside its original task. Every
/// intermediate result remains private and supplies its exact later checked edges.
fn selected_relation_chain_execution(
  sequence : @execution.GeneratedSequence,
  inputs : Array[ManagedProviderInput],
  execution : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
  max_value_bytes : Int32,
  numeric : @execution.NumericAggregateExecution?,
  selected_children : Array[LocalRelationStepProvider],
) -> Result[ManagedProviderExecution, @connector.FixedComputeIssue] {
  selected_relation_chain_execution_state(
    sequence, inputs, execution, measurement, max_value_bytes, numeric, selected_children,
  ).map(result => result.0)
}

///|
priv struct RelationChainExecutionState {
  mut children : Array[ManagedProviderExecution]
  mut current : ManagedProviderExecution?
  mut completed : Array[@execution.CompletedOutput?]
  mut position : Int32
  mut pending : Bool
  mut reclaiming : Bool
  mut input_preparation : RelationChainInputPreparation?
}

///|
/// Preserve pending cleanup custody until the same child confirms reclamation.
fn reclaim_relation_chain_child(
  state : RelationChainExecutionState,
) -> Result[Bool, @connector.FixedComputeIssue] {
  if !state.reclaiming {
    return Ok(true)
  }
  guard state.current is Some(active) && managed_provider_stopped(active) else {
    return Err(@connector.Execution(@execution.InputSet))
  }
  match cleanup_managed_provider(active) {
    Ok(true) => {
      // Output provenance retains exact identities, not the child execution.
      // Drop every execution reference, including immutable input captures.
      state.current = None
      state.children = []
      state.reclaiming = false
      Ok(true)
    }
    result => result
  }
}

///|
fn selected_relation_chain_execution_state(
  sequence : @execution.GeneratedSequence,
  inputs : Array[ManagedProviderInput],
  execution : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
  max_value_bytes : Int32,
  numeric : @execution.NumericAggregateExecution?,
  selected_children : Array[LocalRelationStepProvider],
) -> Result[
  (ManagedProviderExecution, RelationChainExecutionState),
  @connector.FixedComputeIssue,
] {
  let count = @execution.generated_sequence_step_count(sequence)
  guard count > 1 &&
    selected_children.length() == count &&
    @execution.generated_sequence_step_index_at(sequence, 0) is Some(first_step) &&
    @execution.select_generated_sequence_step(sequence, first_step)
    is Some(first) else {
    return Err(@connector.Execution(@execution.InputSet))
  }
  let state : RelationChainExecutionState = {
    children: [],
    current: None,
    completed: Array::make(count, None),
    position: 0,
    pending: false,
    reclaiming: false,
    input_preparation: None,
  }
  let first_inputs = match
    relation_chain_step_inputs(sequence, 0, inputs, state.completed) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let initial = match
    start_bounded_relation_step(
      first,
      first_inputs,
      execution,
      max_value_bytes,
      execution.max_work,
      numeric,
      selected_children[0],
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  state.children = [initial]
  state.current = Some(initial)
  let used = Ref(0L)
  // Productive admission only. The existing ManagedProviderExecution owner
  // separately sums all reported deltas, including mandatory stop work.
  let cancelled = Ref(false)
  let terminal = Ref(false)
  let reclaimed = Ref(false)
  let cleanup_index = Ref(-1)
  let reclaimed_prefix = selected_relation_chain_reclaimed_prefix(
    sequence, execution, measurement, selected_children,
  )
  let start_next = fn(
    next_inputs : Array[ManagedProviderInput],
  ) -> Result[Unit, @connector.FixedComputeIssue] {
    guard state.position > 0 &&
      state.position < count &&
      @execution.generated_sequence_step_index_at(sequence, state.position)
      is Some(step) &&
      @execution.select_generated_sequence_step(sequence, step)
      is Some(selected) else {
      return Err(@connector.Execution(@execution.InputSet))
    }
    let remaining = execution.max_work.to_int64() - used.val
    if remaining < 1L {
      return Err(@connector.Execution(@execution.InputLimit))
    }
    let next = match
      start_bounded_relation_step(
        selected,
        next_inputs,
        execution,
        max_value_bytes,
        remaining.to_int(),
        numeric,
        selected_children[state.position],
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    state.children.push(next)
    state.current = Some(next)
    state.pending = false
    state.input_preparation = None
    Ok(())
  }
  Ok(
    managed_provider_execution_with_child_work_issue(
      quantum => {
        if quantum <= 0 || terminal.val {
          return Err(@connector.InvalidLimits)
        }
        if cancelled.val && state.pending {
          terminal.val = true
          return Ok(managed_provider_stopped_poll(0L, 0L))
        }
        if state.pending {
          // Only an exact stopped child with a finite private-memory cursor
          // may continue cleanup internally. External/unknown custody keeps
          // its explicit pause; this never fabricates a cleanup acknowledgement.
          let finite = if state.reclaiming {
            state.current
            .map(managed_provider_cleanup_continuation)
            .unwrap_or(-1L)
          } else {
            -1L
          }
          if finite >= 0L {
            if used.val >= execution.max_work.to_int64() {
              terminal.val = true
              return Ok(
                managed_provider_failed(
                  @connector.Execution(@execution.InputLimit),
                  0L,
                  0L,
                ),
              )
            }
            used.val += 1L
            let child = state.current.unwrap()
            match reclaim_relation_chain_child(state) {
              Err(issue) => {
                terminal.val = true
                return Ok(managed_provider_failed(issue, 0L, 1L))
              }
              Ok(false) =>
                if managed_provider_cleanup_continuation(child) <= finite {
                  terminal.val = true
                  return Ok(
                    managed_provider_failed(
                      @connector.Execution(@execution.InputLimit),
                      0L,
                      1L,
                    ),
                  )
                }
              Ok(true) => ()
            }
            return Ok(managed_provider_continue(0L, 1L))
          }
          match reclaim_relation_chain_child(state) {
            Ok(true) => ()
            Ok(false) => return Ok(managed_provider_waiting(0L, 0L))
            Err(issue) => {
              terminal.val = true
              return Ok(managed_provider_failed(issue, 0L, 0L))
            }
          }
          if used.val >= execution.max_work.to_int64() {
            terminal.val = true
            return Ok(
              managed_provider_failed(
                @connector.Execution(@execution.InputLimit),
                0L,
                0L,
              ),
            )
          }
          used.val += 1L
          let next_inputs = if state.input_preparation is Some(cursor) {
            advance_relation_chain_inputs(cursor)
          } else {
            match
              start_relation_chain_inputs(
                sequence,
                state.position,
                inputs,
                state.completed,
              ) {
              Err(issue) => Err(issue)
              Ok(cursor) =>
                if relation_chain_inputs_are_small(cursor) {
                  match drain_relation_chain_inputs(cursor) {
                    Ok(selected) => Ok(Some(selected))
                    Err(issue) => Err(issue)
                  }
                } else {
                  state.input_preparation = Some(cursor)
                  Ok(None)
                }
            }
          }
          match next_inputs {
            Ok(None) => return Ok(managed_provider_continue(0L, 1L))
            Err(issue) => {
              terminal.val = true
              return Ok(managed_provider_failed(issue, 0L, 1L))
            }
            Ok(Some(selected)) =>
              match start_next(selected) {
                Ok(_) => return Ok(managed_provider_continue(0L, 1L))
                Err(issue) => {
                  terminal.val = true
                  return Ok(managed_provider_failed(issue, 0L, 1L))
                }
              }
          }
        }
        guard state.current is Some(active) else {
          terminal.val = true
          return Ok(
            managed_provider_failed(
              @connector.Execution(@execution.InputSet),
              0L,
              0L,
            ),
          )
        }
        if cancelled.val || used.val >= execution.max_work.to_int64() {
          // The exhausted budget must not authorize another compute step.
          // Confirm the active child's stop before exposing the limit error;
          // otherwise its private output remains owned by an active session.
          cancel_managed_provider(active) |> ignore
          let poll = match advance_managed_provider(active, 1) {
            Ok(value) => value
            Err(issue) => {
              if !managed_provider_stopped(active) {
                return Err(issue)
              }
              // An independently confirmed stop may reject further advance.
              // No new delta was reported: preserve the budget failure and
              // cleanup custody without inventing work or inferring stop
              // from the exception itself.
              managed_provider_stopped_poll(0L, 0L)
            }
          }
          let (progress, work) = match poll {
            Continue(progress~, work~)
            | AwaitIo(progress~, work~)
            | Waiting(progress~, work~)
            | Settling(_, progress~, work~)
            | Complete(_, progress~, work~)
            | CarrierComplete(_, progress~, work~)
            | Failed(_, progress~, work~)
            | Stopped(progress~, work~) => (progress, work)
          }
          if progress < 0L || work < 0L || work > 1L {
            return Err(@connector.InvalidLimits)
          }
          if !managed_provider_stopped(active) {
            // A child may retain Store/authority custody during stop. Preserve
            // its explicit pause rather than inventing zero-work Continue.
            return match poll {
              AwaitIo(..) | Waiting(..) | Settling(_, ..) => Ok(poll)
              _ => Ok(managed_provider_continue(progress, work))
            }
          }
          terminal.val = true
          if used.val < execution.max_work.to_int64() {
            return Ok(managed_provider_stopped_poll(progress, work))
          }
          return Ok(
            managed_provider_failed(
              @connector.Execution(@execution.InputLimit),
              progress,
              work,
            ),
          )
        }
        let remaining = execution.max_work.to_int64() - used.val
        let child_quantum = Int32::min(quantum, remaining.to_int())
        let poll = match advance_managed_provider(active, child_quantum) {
          Ok(value) => value
          Err(issue) => {
            terminal.val = true
            return Ok(managed_provider_failed(issue, 0L, 0L))
          }
        }
        if managed_provider_cumulative_work(active) is Err(_) {
          // The common child owner has already requested cancellation. Do
          // not declare physical stop from an accounting error; keep this
          // chain in its stop-only branch until that child confirms it.
          cancelled.val = true
          terminal.val = managed_provider_stopped(active)
          return Err(@connector.InvalidLimits)
        }
        let (progress, work) = match poll {
          Continue(progress~, work~)
          | AwaitIo(progress~, work~)
          | Waiting(progress~, work~)
          | Settling(_, progress~, work~)
          | Complete(_, progress~, work~)
          | CarrierComplete(_, progress~, work~)
          | Failed(_, progress~, work~)
          | Stopped(progress~, work~) => (progress, work)
        }
        if work < 0L ||
          work > child_quantum.to_int64() ||
          used.val > execution.max_work.to_int64() - work {
          terminal.val = true
          return Ok(
            managed_provider_failed(
              @connector.Execution(@execution.InputLimit),
              0L,
              0L,
            ),
          )
        }
        used.val += work
        match poll {
          Continue(..) => Ok(managed_provider_continue(progress, work))
          AwaitIo(..) | Waiting(..) | Settling(_, ..) => Ok(poll)
          Complete(output, ..) => {
            if state.position == count - 1 {
              terminal.val = true
              return Ok(managed_provider_complete(output, progress, work))
            }
            state.completed[state.position] = Some(output)
            state.position += 1
            state.pending = true
            let reclaims_scratch = state.position <= reclaimed_prefix
            if reclaims_scratch {
              state.reclaiming = true
              match reclaim_relation_chain_child(state) {
                Ok(_) => ()
                Err(issue) => {
                  terminal.val = true
                  return Ok(managed_provider_failed(issue, progress, work))
                }
              }
            } else {
              state.current = None
            }
            if work > 0L {
              Ok(managed_provider_continue(progress, work))
            } else if reclaims_scratch {
              // These kernels charge completion work. Preserve an explicit
              // cleanup pause if a future bounded implementation needs it.
              Ok(managed_provider_waiting(progress, work))
            } else if used.val < execution.max_work.to_int64() {
              used.val += 1L
              let cursor = match
                start_relation_chain_inputs(
                  sequence,
                  state.position,
                  inputs,
                  state.completed,
                ) {
                Ok(cursor) => cursor
                Err(issue) => {
                  terminal.val = true
                  return Ok(managed_provider_failed(issue, progress, 1L))
                }
              }
              if relation_chain_inputs_are_small(cursor) {
                let selected = match drain_relation_chain_inputs(cursor) {
                  Ok(selected) => selected
                  Err(issue) => {
                    terminal.val = true
                    return Ok(managed_provider_failed(issue, progress, 1L))
                  }
                }
                match start_next(selected) {
                  Ok(_) => Ok(managed_provider_continue(progress, 1L))
                  Err(issue) => {
                    terminal.val = true
                    Ok(managed_provider_failed(issue, progress, 1L))
                  }
                }
              } else {
                state.input_preparation = Some(cursor)
                Ok(managed_provider_continue(progress, 1L))
              }
            } else {
              terminal.val = true
              Ok(
                managed_provider_failed(
                  @connector.Execution(@execution.InputLimit),
                  progress,
                  0L,
                ),
              )
            }
          }
          Failed(issue, ..) => {
            terminal.val = true
            Ok(managed_provider_failed(issue, progress, work))
          }
          Stopped(..) => {
            terminal.val = true
            Ok(managed_provider_stopped_poll(progress, work))
          }
          CarrierComplete(_, ..) => {
            terminal.val = true
            Ok(
              managed_provider_failed(
                @connector.Execution(@execution.InputSet),
                progress,
                work,
              ),
            )
          }
        }
      },
      fn() {
        if cancelled.val || terminal.val {
          return false
        }
        cancelled.val = true
        if state.current is Some(active) {
          cancel_managed_provider(active) |> ignore
        }
        true
      },
      fn() { terminal.val },
      fn() {
        if reclaimed.val {
          return Ok(true)
        }
        if !terminal.val {
          return Ok(false)
        }
        if cleanup_index.val < 0 {
          cleanup_index.val = state.children.length() - 1
        }
        // Conservative chains still retain prior execution readers; release
        // them in reverse order. Eligible chains retain only the current child.
        // Completed output custody is cleared separately after reclamation.
        while cleanup_index.val >= 0 {
          match cleanup_managed_provider(state.children[cleanup_index.val]) {
            Ok(true) => cleanup_index.val -= 1
            Ok(false) => return Ok(false)
            Err(issue) => return Err(issue)
          }
        }
        state.current = None
        if state.input_preparation is Some(cursor) {
          cancel_relation_chain_inputs(cursor)
        }
        state.input_preparation = None
        state.completed = []
        state.children = []
        reclaimed.val = true
        Ok(true)
      },
      fn() {
        for child in state.children {
          if managed_provider_cumulative_work(child) is Err(issue) {
            return Some(issue)
          }
        }
        None
      },
    ),
  ).map(active => {
    active.cleanup_continuation = Some(fn() {
      // Only the existing reverse cleanup cursor selects a stopped child.
      // An active/pending input or an uninstrumented family remains blocked.
      if !terminal.val || reclaimed.val || cleanup_index.val < 0 {
        return -1L
      }
      state.children
      .get(cleanup_index.val)
      .map(managed_provider_cleanup_continuation)
      .unwrap_or(-1L)
    })
    (active, state)
  })
}

///|
fn selected_relation_ports_supported(
  sequence : @execution.GeneratedSequence,
) -> Bool {
  let count = @execution.generated_sequence_step_count(sequence)
  let owner = @execution.generated_sequence_owner(sequence)
  let prepared = @lower.bound_preparation(owner)
  if count < 1 {
    return @lower.node_count(prepared) == 0 &&
      @lower.preparation_input_count(prepared) == 1 &&
      @lower.preparation_carrier_at(prepared, @pipeline.Input(0))
      .map(carrier => @carrier.kind(carrier) == @carrier.RelationKind)
      .unwrap_or(false)
  }
  for index in 0..<count {
    guard @execution.generated_sequence_step_index_at(sequence, index)
      is Some(step) &&
      @execution.generated_sequence_step_at(sequence, index) is Some(operation) &&
      @lower.node_at(prepared, step) is Some(node) else {
      return false
    }
    let single_unsupported = if count == 1 {
      match operation {
        @lower.RowStep(kernel) => !selected_binding_rows_supported(kernel)
        @lower.JoinStep(_) => false
        _ => true
      }
    } else {
      false
    }
    let input_count = @lower.node_input_count(node)
    if single_unsupported {
      return false
    }
    for port in 0..<input_count {
      if !@lower.node_accepts_managed_relation_view(node, port) {
        return false
      }
      guard @lower.node_input_target(node, port) is Some(target) &&
        @lower.preparation_carrier_at(prepared, target) is Some(carrier) &&
        @carrier.kind(carrier) == @carrier.RelationKind else {
        return false
      }
      if count > 1 {
        match @lower.node_input_target(node, port) {
          Some(@pipeline.Input(source)) =>
            if source < 0 || source >= @lower.preparation_input_count(prepared) {
              return false
            }
          Some(@pipeline.Step(producer_step)) => {
            let first_step = @execution.generated_sequence_step_index_at(
              sequence, 0,
            ).unwrap()
            if producer_step < first_step {
              continue
            }
            let mut producer_position = -1
            for earlier in 0..<index {
              if @execution.generated_sequence_step_index_at(sequence, earlier) ==
                Some(producer_step) {
                producer_position = earlier
                break
              }
            }
            if producer_position < 0 {
              return false
            }
          }
          None => return false
        }
      }
    }
  }
  // Checked lowering may retain an unconsumed branch before the terminal
  // operation (for example the public projection beside STORE inputs).
  // This chain still executes every selected step: its capacity includes
  // every child, failures stop the task, and all child cleanup is retained.
  // Only producer edges must resolve to an earlier exact checked occurrence.
  match
    @execution.completion_preparation_selected_step(
      @execution.generated_completion_preparation(sequence),
    ) {
    Some(step) =>
      count == 1 &&
      @execution.generated_sequence_step_index_at(sequence, 0) == Some(step)
    None => true
  }
}

///|
fn selected_relation_provider(
  limits : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
  children~ : Array[LocalRelationStepProvider] = [],
) -> ManagedProvider {
  let capacity = if children.is_empty() {
    RelationCapacity(limits, measurement, selected_relation_interval_capacity)
  } else {
    FixedCapacity(sequence => {
      selected_relation_chain_capacity(sequence, limits, measurement, children)
    })
  }
  let provider = managed_provider_numeric_ports(
    sequence => {
      let count = @execution.generated_sequence_step_count(sequence)
      (count < 2 || count == children.length()) &&
      selected_relation_ports_supported(sequence)
    },
    capacity,
    (sequence, inputs, _max_rows, max_value_bytes, execution, numeric) => {
      if @execution.generated_sequence_step_count(sequence) == 0 {
        guard inputs is [input] else {
          return Err(@connector.Execution(@execution.InputSet))
        }
        return selected_binding_rows_execution(
          sequence, input, execution, max_value_bytes, -1,
        )
      }
      if @execution.generated_sequence_step_count(sequence) > 1 {
        return selected_relation_chain_execution(
          sequence, inputs, execution, measurement, max_value_bytes, numeric, children,
        )
      }
      guard @execution.generated_sequence_step_index_at(sequence, 0)
        is Some(step) else {
        return Err(@connector.Execution(@execution.InputSet))
      }
      if @execution.generated_sequence_step_at(sequence, 0)
        is Some(@lower.JoinStep(_)) {
        return selected_join_execution(
          sequence, inputs, execution, max_value_bytes, step,
        )
      }
      guard inputs is [input] &&
        @execution.generated_sequence_step_at(sequence, 0)
        is Some(@lower.RowStep(kernel)) else {
        return Err(@connector.Execution(@execution.InputSet))
      }
      if !selected_binding_rows_supported(kernel) {
        return Err(@connector.Execution(@execution.InputSet))
      }
      selected_binding_rows_execution(
        sequence, input, execution, max_value_bytes, step,
      )
    },
  )
  { ..provider, relation_children: children, }
}
