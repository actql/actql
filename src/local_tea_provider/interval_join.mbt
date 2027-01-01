///|
priv struct IntervalProviderExecution {
  active : @execution.BoundedIntervalJoinExecution
  control : @bounded.Control
  mut progress : Int64
  mut work : Int64
  mut terminal : Bool
  mut reclaimed : Bool
}

///|
fn interval_provider_accepts(sequence : @execution.GeneratedSequence) -> Bool {
  let count = Ref(0)
  let accepted = @execution.generated_sequence_all_steps(sequence, fn(step) {
    count.val += 1
    step is @lower.IntervalJoinStep(_)
  })
  // The Host binds the selected search ceiling after provider installation
  // and before execution starts. Shape support must remain discoverable while
  // that request-specific evidence is still absent.
  accepted && count.val == 1
}

///|
fn interval_provider_issue() -> @connector.FixedComputeIssue {
  @connector.Execution(@execution.InputSet)
}

///|
fn interval_provider_delta(current : Int64, prior : Int64) -> Int64? {
  if current < prior {
    None
  } else {
    Some(current - prior)
  }
}

///|
fn interval_provider_poll(
  state : IntervalProviderExecution,
  quantum : Int32,
) -> Result[@local.ManagedProviderPoll, @connector.FixedComputeIssue] {
  if state.terminal || quantum <= 0 {
    return Err(@connector.InvalidLimits)
  }
  let poll = match
    @execution.advance_bounded_interval_join(state.active, quantum) {
    Ok(value) => value
    Err(_) => {
      state.terminal = true
      return Ok(
        @local.managed_provider_failed(interval_provider_issue(), 0L, 0L),
      )
    }
  }
  let (progress, work, terminal) = match poll {
    @execution.BoundedIntervalJoinContinue(progress~, work~) =>
      (progress, work, false)
    @execution.BoundedIntervalJoinComplete(_, progress~, work~) =>
      (progress, work, true)
    @execution.BoundedIntervalJoinFailed(_, progress~, work~) =>
      (progress, work, true)
    @execution.BoundedIntervalJoinStopped(_, progress~, work~) =>
      (progress, work, true)
  }
  guard interval_provider_delta(progress, state.progress)
    is Some(progress_delta) &&
    interval_provider_delta(work, state.work) is Some(work_delta) else {
    state.terminal = true
    return Ok(@local.managed_provider_failed(interval_provider_issue(), 0L, 0L))
  }
  state.progress = progress
  state.work = work
  if terminal {
    state.terminal = true
  }
  match poll {
    @execution.BoundedIntervalJoinContinue(_) =>
      Ok(@local.managed_provider_continue(progress_delta, work_delta))
    @execution.BoundedIntervalJoinComplete(output, ..) =>
      Ok(@local.managed_provider_complete(output, progress_delta, work_delta))
    @execution.BoundedIntervalJoinFailed(_, ..) =>
      Ok(
        @local.managed_provider_failed(
          interval_provider_issue(),
          progress_delta,
          work_delta,
        ),
      )
    @execution.BoundedIntervalJoinStopped(_, ..) =>
      Ok(@local.managed_provider_stopped_poll(progress_delta, work_delta))
  }
}

///|
fn cleanup_interval_provider(
  state : IntervalProviderExecution,
) -> Result[Bool, @connector.FixedComputeIssue] {
  if !state.terminal {
    return Ok(false)
  }
  if state.reclaimed {
    return Ok(true)
  }
  match @execution.cleanup_bounded_interval_join(state.active) {
    Ok(_) => {
      state.reclaimed = !@execution.bounded_interval_join_cleanup_pending(
        state.active,
      )
      Ok(state.reclaimed)
    }
    Err(_) => Err(interval_provider_issue())
  }
}

///|
pub fn interval_join_provider(
  limits : @storage.Limits,
  capacity : @execution.ExecutionCapacity,
  bounded_constructor~ : Bool = false,
) -> @local.ManagedProvider {
  let workspace_slots = limits.max_workspace_slots
  let construct = if bounded_constructor {
    fn(accepts, capacity, start) {
      @local.managed_provider_with_priced_relation_inputs(
        accepts,
        capacity,
        start,
        fn(sequence, execution, measurement, _) {
          @execution.generated_bounded_interval_capacity(
            sequence, execution, measurement, workspace_slots,
          )
        },
      )
    }
  } else {
    @local.managed_provider_with_inputs
  }
  construct(
    interval_provider_accepts,
    sequence => {
      if interval_provider_accepts(sequence) {
        Some(capacity)
      } else {
        None
      }
    },
    fn(sequence, inputs, max_rows, max_value_bytes, execution) {
      if !interval_provider_accepts(sequence) ||
        max_rows < 0 ||
        max_value_bytes < 0 ||
        execution.max_work <= 0 ||
        execution.max_frames < 0 {
        return Err(@connector.InvalidLimits)
      }
      guard inputs is [left, right] &&
        @local.managed_provider_trusted_relation(left) is Some(left) &&
        @local.managed_provider_trusted_relation(right) is Some(right) else {
        return Err(@connector.Execution(@execution.InputSet))
      }
      let control = @bounded.control()
      let active = match
        @execution.start_bounded_interval_join(
          control,
          sequence,
          left,
          right,
          max_rows,
          execution.rows.output_values,
          execution.max_work,
          execution.max_frames,
          limits.max_workspace_slots,
          max_value_bytes,
        ) {
        Ok(value) => value
        Err(_) => return Err(interval_provider_issue())
      }
      let state : IntervalProviderExecution = {
        active,
        control,
        progress: 0L,
        work: 0L,
        terminal: false,
        reclaimed: false,
      }
      Ok(
        @local.managed_provider_execution(
          quantum => interval_provider_poll(state, quantum),
          fn() { @bounded.request_cancel(state.control) },
          fn() { state.terminal },
          fn() { cleanup_interval_provider(state) },
        ),
      )
    },
  )
}
